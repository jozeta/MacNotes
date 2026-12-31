import ServiceManagement
import XCTest
@testable import MacNotes

/// Stands in for macOS, so that the tests never change the login items of this Mac.
@MainActor
private final class FakeService: LoginService {
    var status = SMAppService.Status.notRegistered
    var statusAfterRegistering = SMAppService.Status.enabled
    var error: Error?

    func register() throws {
        if let error { throw error }
        status = statusAfterRegistering
    }

    func unregister() throws {
        if let error { throw error }
        status = .notRegistered
    }
}

@MainActor
final class LoginItemTests: XCTestCase {
    private let service = FakeService()

    func testTheSwitchShowsWhatMacOSSays() {
        let item = LoginItem(service: service, isInstalled: true)
        XCTAssertFalse(item.isOn)
        item.set(true)
        XCTAssertTrue(item.isOn)
        XCTAssertNil(item.message)
        service.status = .notRegistered // turned off in System Settings
        item.refresh()
        XCTAssertFalse(item.isOn)
        item.set(true)
        item.set(false)
        XCTAssertFalse(item.isOn)
    }

    func testWaitingForApproval() {
        service.statusAfterRegistering = .requiresApproval
        let item = LoginItem(service: service, isInstalled: true)
        item.set(true)
        XCTAssertTrue(item.isOn)
        XCTAssertTrue(item.needsApproval)
        XCTAssertEqual(item.message, "Allow MacNotes under Login Items in System Settings to finish turning this on.")
        item.set(false)
        XCTAssertFalse(item.needsApproval)
        XCTAssertNil(item.message)
    }

    func testAFailureIsShownAndTheSwitchGoesBack() {
        service.error = CocoaError(.fileNoSuchFile)
        let item = LoginItem(service: service, isInstalled: true)
        item.set(true)
        XCTAssertFalse(item.isOn)
        XCTAssertTrue(item.message?.hasPrefix("This could not be changed: ") == true)
        service.error = nil
        item.set(true)
        XCTAssertNil(item.message)
    }

    func testADevelopmentBuildNeverBecomesALoginItem() {
        let item = LoginItem(service: service, isInstalled: false)
        item.set(true)
        XCTAssertEqual(service.status, .notRegistered)
        XCTAssertFalse(item.isAvailable)
        XCTAssertEqual(item.message, "Available when MacNotes is installed in the Applications folder.")
    }

    func testAboutIsTheLastSettingsPage() throws {
        let name = "macnotes-test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let window = SettingsWindow.make(
            preferences: Preferences(defaults: try XCTUnwrap(UserDefaults(suiteName: name))), hotKeys: HotKeys(),
            loginItem: LoginItem(service: service, isInstalled: false), notesFolder: URL(filePath: "/tmp"), chooseColor: {})
        let tabs = try XCTUnwrap(window.contentViewController as? NSTabViewController)
        XCTAssertEqual(tabs.tabViewItems.map(\.label), ["General", "Note Style", "Groups", "Labels", "Shortcuts", "About"])
        SettingsWindow.selectAbout(in: window)
        XCTAssertEqual(tabs.selectedTabViewItemIndex, 5)
        SettingsWindow.select(SettingsWindow.labels, in: window)
        XCTAssertEqual(tabs.selectedTabViewItemIndex, 3)
    }
}
