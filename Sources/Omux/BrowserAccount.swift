import AppKit
import Observation
import Security
import OmuxSessions

@Observable
final class BrowserAccount {
    enum Phase: Equatable {
        case signedOut, checking, waitingForChrome, waitingForLocalChrome, confirming, signedIn, signedInLocally, signingOut

        var busy: Bool { self != .signedOut && self != .signedIn && self != .signedInLocally }
    }

    struct SessionAccess {
        var read: (SupabaseProject, Bool) throws -> SupabaseAccountSession? = {
            try AccountKeychain(project: $0).read(allowInteraction: $1)
        }
        var write: (SupabaseProject, SupabaseAccountSession, Bool) throws -> Void = {
            try AccountKeychain(project: $0).write($1, allowInteraction: $2)
        }
        var refresh: (SupabaseProject, SupabaseAccountSession) async throws -> SupabaseAccountSession = {
            try await SupabaseAuthAPI(project: $0).refresh($1)
        }
    }

    private(set) var phase = Phase.signedOut
    private(set) var project: SupabaseProject?
    private(set) var identity: SupabaseIdentity?
    private(set) var message: String?
    private(set) var canRetrySession = false
    private(set) var needsKeychainAccess = false
    private(set) var needsSessionSave = false
    private(set) var needsAuthorization = false
    private(set) var avatar: CGImage?

    @ObservationIgnored private var pending: BrowserSignInAttempt?
    @ObservationIgnored private var pendingLocal: LocalBrowserSignIn?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var session: SupabaseAccountSession?
    @ObservationIgnored private var refreshing: Task<SupabaseAccountSession, any Error>?
    @ObservationIgnored private var avatarRequest: UUID?
    @ObservationIgnored var onSignOut: ((SupabaseProject, SupabaseAccountSession) async -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let sessionAccess: SessionAccess
    private static let projectKey = "SupabaseProject.v1"

    init(defaults: UserDefaults = .standard, sessionAccess: SessionAccess = .init()) {
        self.defaults = defaults
        self.sessionAccess = sessionAccess
        if let data = defaults.data(forKey: Self.projectKey) {
            project = try? JSONDecoder().decode(SupabaseProject.self, from: data)
        }
        if project == nil { project = SupabaseProject.omnix }
    }

    func saveProject(url: String, publicKey: String) {
        guard phase == .signedOut else { return }
        do {
            let updated = try SupabaseProject(url: url, publicKey: publicKey)
            if let project, project != updated { try AccountKeychain(project: project).remove() }
            defaults.set(try JSONEncoder().encode(updated), forKey: Self.projectKey)
            project = updated
            canRetrySession = false
            needsKeychainAccess = false
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    func restore(allowInteraction: Bool = false) async {
        guard phase == .signedOut, let project else { return }
        // Once a quiet lookup finds a protected session, wait for the user to unlock it.
        guard allowInteraction || !needsKeychainAccess else { return }
        phase = .checking
        message = nil
        canRetrySession = false
        do {
            guard let stored = try sessionAccess.read(project, allowInteraction) else {
                needsKeychainAccess = false
                phase = .signedOut
                return
            }
            needsKeychainAccess = false
            session = stored
            identity = stored.identity
            phase = .signedIn
            Task { await refreshAvatar() }
            do {
                _ = try await validSession()
            } catch {
                if phase == .signedIn, !needsAuthorization {
                    message = "Account access is temporarily unavailable. Your sign-in is saved."
                }
            }
        } catch AccountKeychain.AccessError.authorizationRequired {
            needsKeychainAccess = true
            message = "Unlock your saved sign-in to reconnect your Omnix devices."
            phase = .signedOut
        } catch {
            canRetrySession = true
            message = "Couldn’t verify your saved session. \(error.localizedDescription)"
            phase = .signedOut
        }
    }

    func validSession() async throws -> SupabaseAccountSession {
        guard phase == .signedIn, let project, let session else { throw BrowserAuthError.http(401) }
        guard session.expiresAt.timeIntervalSinceNow <= 60 else { return session }
        guard !needsAuthorization else { throw BrowserAuthError.sessionEnded }
        if needsSessionSave {
            // Supabase can recover the parent of the latest token. A second
            // unsaved rotation would make the saved token too old to recover.
            saveSession(session, project: project, allowInteraction: false)
            if needsSessionSave {
                if session.expiresAt > .now { return session }
                throw BrowserAuthError.keychain
            }
        }
        if let refreshing { return try await refreshing.value }
        let refresh = Task { try await sessionAccess.refresh(project, session) }
        refreshing = refresh
        defer { refreshing = nil }
        let updated: SupabaseAccountSession
        do {
            updated = try await refresh.value
        } catch BrowserAuthError.sessionEnded {
            guard phase == .signedIn else { throw CancellationError() }
            needsAuthorization = true
            message = "Verify your Omnix account again to restore access."
            throw BrowserAuthError.sessionEnded
        }
        guard phase == .signedIn, self.session?.refreshToken == session.refreshToken else { throw CancellationError() }
        self.session = updated
        needsAuthorization = false
        saveSession(updated, project: project, allowInteraction: false)
        return updated
    }

    func saveCurrentSession() {
        guard phase == .signedIn, needsSessionSave, let project, let session else { return }
        saveSession(session, project: project, allowInteraction: true)
    }

    private func saveSession(_ session: SupabaseAccountSession, project: SupabaseProject, allowInteraction: Bool) {
        do {
            try sessionAccess.write(project, session, allowInteraction)
            needsSessionSave = false
            message = nil
        } catch {
            needsSessionSave = true
            message = "Couldn’t save your updated sign-in. You can keep using this session and save it again from Account."
        }
    }

    func startSignIn() async {
        guard (phase == .signedOut || (phase == .signedIn && needsAuthorization)), let project else { return }
        guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            message = BrowserAuthError.chromeMissing.localizedDescription
            return
        }

        let attempt = BrowserSignInAttempt()
        pending = attempt
        phase = .waitingForChrome
        message = nil
        canRetrySession = false
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(BrowserSignInAttempt.lifetime))
            guard !Task.isCancelled, let self, self.pending?.id == attempt.id else { return }
            self.cancelSignIn()
            self.message = "Sign-in timed out. Start again when you’re ready."
        }
        do {
            _ = try await NSWorkspace.shared.open([attempt.authorizationURL(for: project)],
                                                 withApplicationAt: chrome, configuration: .init())
        } catch {
            guard pending?.id == attempt.id else { return }
            cancelSignIn()
            message = "Couldn’t open Google Chrome."
        }
    }

    func startLocalSignIn() async {
        guard phase == .signedOut else { return }
        guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            message = BrowserAuthError.chromeMissing.localizedDescription
            return
        }
        let attempt: LocalBrowserSignIn
        do {
            attempt = try LocalBrowserSignIn()
        } catch {
            message = "Couldn’t prepare the local sign-in page."
            return
        }
        pendingLocal = attempt
        phase = .waitingForLocalChrome
        message = nil
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(LocalBrowserSignIn.lifetime))
            guard !Task.isCancelled, let self, self.pendingLocal?.callback == attempt.callback else { return }
            self.cancelSignIn()
            self.message = "Sign-in timed out. Start again when you’re ready."
        }
        do {
            // Chrome receives a private local file and returns to omux through its URL scheme.
            _ = try await NSWorkspace.shared.open([attempt.page], withApplicationAt: chrome, configuration: .init())
        } catch {
            guard pendingLocal?.callback == attempt.callback else { return }
            cancelSignIn()
            message = "Couldn’t open the local sign-in page in Chrome."
        }
    }

    func cancelSignIn() {
        guard phase == .waitingForChrome || phase == .waitingForLocalChrome else { return }
        clearPending()
        phase = session == nil ? .signedOut : .signedIn
    }

    func handleCallback(_ url: URL) async {
        if phase == .waitingForLocalChrome, let pendingLocal, pendingLocal.accepts(url) {
            clearPending()
            phase = .signedInLocally
            message = nil
            return
        }
        guard phase == .waitingForChrome, let attempt = pending, let project,
              let result = attempt.result(from: url) else { return }
        clearPending()
        guard case .code(let code) = result else {
            phase = session == nil ? .signedOut : .signedIn
            message = "Sign-in wasn’t completed in Chrome."
            return
        }
        phase = .confirming
        do {
            let session = try await SupabaseAuthAPI(project: project).exchange(code: code, verifier: attempt.verifier)
            try sessionAccess.write(project, session, true)
            if identity?.id != session.identity.id { avatar = nil }
            self.session = session
            identity = session.identity
            needsAuthorization = false
            needsKeychainAccess = false
            needsSessionSave = false
            message = nil
            phase = .signedIn
            Task { await refreshAvatar() }
        } catch {
            phase = session == nil ? .signedOut : .signedIn
            message = "Couldn’t confirm sign-in. \(error.localizedDescription)"
        }
    }

    func signOut() async {
        if phase == .signedInLocally {
            phase = .signedOut
            message = nil
            return
        }
        guard phase == .signedIn, let project, let session else { return }
        phase = .signingOut
        message = nil
        do {
            try AccountKeychain(project: project).remove()
        } catch {
            phase = .signedIn
            message = error.localizedDescription
            return
        }
        self.session = nil
        identity = nil
        avatar = nil
        needsAuthorization = false
        needsSessionSave = false
        do {
            let api = SupabaseAuthAPI(project: project)
            let current = if let refreshing, let updated = try? await refreshing.value { updated }
                else if session.expiresAt <= .now { try await api.refresh(session) }
                else { session }
            await onSignOut?(project, current)
            try await api.signOut(current)
        } catch BrowserAuthError.sessionEnded {
            // The remote session is already unavailable.
        } catch BrowserAuthError.http(let status) where [400, 401, 403, 404].contains(status) {
            // The remote session is already unavailable.
        } catch {
            message = "Signed out of omux. Supabase couldn’t confirm remote sign-out."
        }
        phase = .signedOut
    }

    private func clearPending() {
        pending = nil
        pendingLocal?.removePage()
        pendingLocal = nil
        timeout?.cancel()
        timeout = nil
    }

    func refreshAvatar() async {
        guard phase == .signedIn, let project, let id = identity?.id, avatarRequest != id else { return }
        avatarRequest = id
        defer { if avatarRequest == id { avatarRequest = nil } }
        guard let current = try? await validSession(), current.identity.id == id else { return }
        let image = await OmnixAvatar.image(for: current, project: project)
        guard phase == .signedIn, session?.identity.id == current.identity.id, self.project == project else { return }
        if let image { avatar = image }
    }
}
