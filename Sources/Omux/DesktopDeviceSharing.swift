import Foundation
import OmuxSessions
import Observation

@Observable
final class DesktopDeviceSharing {
    private(set) var status: String?
    @ObservationIgnored private let id: UUID
    @ObservationIgnored private var publishedOwner: UUID?

    init(defaults: UserDefaults = .standard) {
        let key = "AccountDeviceID"
        let id = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(id.uuidString, forKey: key)
        self.id = id
    }

    func run(account: BrowserAccount, host: RemoteSessionHost, sessions: SessionHub) async {
        guard let project = account.project, let owner = account.identity?.id else { return }
        let directory = AccountDevices(project: project)
        var announced: Set<UUID> = []
        while !Task.isCancelled, account.identity?.id == owner {
            if host.isAvailable {
                do {
                    let session = try await account.validSession()
                    try Task.checkCancellation()
                    guard host.isAvailable, account.identity?.id == owner else { continue }
                    let name = String((Host.current().localizedName ?? "Mac").prefix(120))
                    try await directory.publish(AccountDevice(id: id, name: name.isEmpty ? "Mac" : name),
                                                session: session)
                    publishedOwner = owner
                    if !host.isAvailable { continue }
                    status = "Visible in your Omnix account. Paired phones can reconnect."
                    // Only publish activity for workspaces with full-control access.
                    let active = sessions.sessions.filter { session in
                        session.isRunning && session.attentionID != nil && host.devices.contains {
                            !$0.access.readOnly && ($0.access.workspaceID == nil || $0.access.workspaceID == session.workspaceID)
                        }
                    }
                    announced.formIntersection(active.compactMap(\.attentionID))
                    for terminal in active {
                        guard host.isAvailable, !Task.isCancelled, account.identity?.id == owner else { break }
                        guard let event = terminal.attentionID, !announced.contains(event) else { continue }
                        if (try? await directory.publishAttention(terminal, deviceID: id, token: session.accessToken)) != nil {
                            announced.insert(event)
                        }
                    }
                } catch is CancellationError {
                    return
                } catch {
                    if host.isAvailable { status = "Couldn’t update account discovery. Pairing invitations are still available." }
                }
            } else {
                status = nil
                if publishedOwner == owner, let session = try? await account.validSession(),
                   !Task.isCancelled, !host.isAvailable {
                    if (try? await directory.remove(id: id, token: session.accessToken)) != nil, !Task.isCancelled {
                        publishedOwner = nil
                    }
                }
            }
            try? await Task.sleep(for: .seconds(10))
        }
    }

    func unpublish(project: SupabaseProject, session: SupabaseAccountSession) async {
        try? await AccountDevices(project: project).remove(id: id, token: session.accessToken)
    }
}
