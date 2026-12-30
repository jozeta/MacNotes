import Observation
import ServiceManagement

/// The part of the system's login item service that is used here.
@MainActor
protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

private struct SystemLoginService: LoginService {
    var status: SMAppService.Status { SMAppService.mainApp.status }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}

/// Opening at login. macOS keeps the setting, and the user can also change it in System Settings.
@MainActor @Observable
final class LoginItem {
    /// Only for the installed app: a development build would leave a login item that points into the source folder.
    let isAvailable: Bool
    private var status = SMAppService.Status.notRegistered
    private var failure: String?
    @ObservationIgnored private let service: LoginService

    init(service: LoginService, isInstalled: Bool) {
        self.service = service
        isAvailable = isInstalled
        refresh()
    }

    convenience init() { self.init(service: SystemLoginService(), isInstalled: DataFolder.isInstalledApp) }

    var needsApproval: Bool { status == .requiresApproval }
    var isOn: Bool { status == .enabled || needsApproval }

    var message: String? {
        if !isAvailable { return "Available when MacNotes is installed in the Applications folder." }
        if let failure { return "This could not be changed: \(failure)" }
        return needsApproval ? "Allow MacNotes under Login Items in System Settings to finish turning this on." : nil
    }

    func refresh() {
        if isAvailable { status = service.status }
    }

    func set(_ isOn: Bool) {
        guard isAvailable else { return }
        failure = nil
        do {
            if isOn { try service.register() } else { try service.unregister() }
        } catch {
            failure = error.localizedDescription
        }
        refresh()
        // Registering an app that waits for approval can report an error, although it worked.
        if isOn, needsApproval { failure = nil }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
