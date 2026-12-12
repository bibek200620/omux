import AppKit
import Observation
import Sparkle

@MainActor
@Observable
final class DesktopUpdates: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private static let pendingUpdateKey = "DesktopUpdatePendingForBuild"
    private static let releasesURL = URL(string: "https://github.com/Omnix-hq/omux/releases")!

    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    private let defaults = UserDefaults.standard
    private(set) var updateAvailable = false
    private(set) var canCheck = true

    @ObservationIgnored private lazy var controller: SPUStandardUpdaterController? = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32 else { return nil }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }()
    @ObservationIgnored private var checkObservation: NSKeyValueObservation?

    func start() {
        guard checkObservation == nil, let controller else { return }
        updateAvailable = build.map { defaults.string(forKey: Self.pendingUpdateKey) == $0 } ?? false
        if !updateAvailable { defaults.removeObject(forKey: Self.pendingUpdateKey) }
        checkObservation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            MainActor.assumeIsolated {
                self?.canCheck = updater.canCheckForUpdates
            }
        }
    }

    func check() {
        if let controller {
            if controller.updater.canCheckForUpdates { controller.checkForUpdates(nil) }
        } else {
            let alert = NSAlert()
            alert.messageText = "Updates are unavailable for this build."
            alert.informativeText = "Install an update-enabled release to receive future updates in Omux."
            alert.addButton(withTitle: "Done")
            alert.addButton(withTitle: "View Releases")
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.open(Self.releasesURL)
            }
        }
    }

    let supportsGentleScheduledUpdateReminders = true

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus: Bool) -> Bool {
        // Let Sparkle present informational updates and handle feed signing recovery.
        !canOfferDownload(update)
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        setAvailable(canOfferDownload(update))
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        setAvailable(false)
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip { setAvailable(false) }
    }

    private func canOfferDownload(_ update: SUAppcastItem) -> Bool {
        !update.isInformationOnlyUpdate && update.signingValidationStatus != .failed
    }

    private func setAvailable(_ available: Bool) {
        updateAvailable = available
        if available, let build {
            defaults.set(build, forKey: Self.pendingUpdateKey)
        } else {
            defaults.removeObject(forKey: Self.pendingUpdateKey)
        }
    }
}
