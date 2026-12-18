import Foundation
import Testing
@testable import SysbarCore

@Suite struct SettingsPageTests {
    private let first = UUID()
    private let second = UUID()

    @Test func theSidebarHasSixFixedRows() {
        #expect(SettingsPage.sidebar == [.general, .notch, .extensions, .profiles, .devices, .about])
    }

    @Test func theSidebarDoesNotGrowWithExtensionsOrDevices() {
        let pages = SettingsPage.all(deviceIDs: [first, second])
        #expect(Set(pages.map(\.sidebarRow)) == Set(SettingsPage.sidebar))
    }

    @Test func everyExtensionsPageBelongsToTheExtensionsRow() {
        for page in SettingsPage.features + [.addedExtension("com.example.hello")] {
            #expect(page.sidebarRow == .extensions)
            #expect(page.parent == .extensions)
        }
    }

    @Test func everyDevicePageBelongsToTheDevicesRow() {
        for page in [SettingsPage.thisMac, .device(first), .findDevices] {
            #expect(page.sidebarRow == .devices)
            #expect(page.parent == .devices)
        }
    }

    @Test func sidebarPagesHaveNoBackButton() {
        #expect(SettingsPage.sidebar.allSatisfy { $0.parent == nil && $0.sidebarRow == $0 })
    }

    @Test func aRemovedDevicesPageFallsBackToTheDevicesList() {
        #expect(SettingsPage.device(first).resolved(deviceIDs: [second]) == .devices)
    }

    @Test func pagesThatStillExistAreKept() {
        #expect(SettingsPage.device(first).resolved(deviceIDs: [first]) == .device(first))
        #expect(SettingsPage.about.resolved(deviceIDs: []) == .about)
        #expect(SettingsPage.findDevices.resolved(deviceIDs: []) == .findDevices)
    }

    @Test func everyPageIsReachableExactlyOnce() {
        let pages = SettingsPage.all(deviceIDs: [first])
        #expect(Set(pages).count == pages.count)
        let expected: [SettingsPage] = [
            .general, .notch, .extensions, .profiles, .devices, .about,
            .system, .fans, .keepAwake, .shelf, .clipboard, .timer, .switcher, .commandBar, .arrange, .dictation, .meetings, .agentUsage, .textRecognition, .keyboardLight,
            .thisMac, .device(first), .findDevices,
        ]
        #expect(Set(pages) == Set(expected))
    }

    @Test func everyFeatureHasItsPageInTheExtensionsListOrItsOwnSidebarRow() {
        for feature in FeatureID.allCases where feature != .devices {
            let page = feature.settingsPage
            #expect(SettingsPage.features.contains(page) || SettingsPage.sidebar.contains(page))
        }
        #expect(SettingsPage.sidebar.contains(.profiles))
        #expect(!SettingsPage.features.contains(.profiles))
    }

    @Test func profilesIsASidebarPageWithNoBackButton() {
        #expect(SettingsPage.profiles.sidebarRow == .profiles)
        #expect(SettingsPage.profiles.parent == nil)
    }

    @Test func theWindowOpensOnTheFirstRowOfTheSidebar() {
        #expect(SettingsPage.start == SettingsPage.sidebar.first)
    }
}

@Suite struct DeviceConnectionChangeTests {
    private let device = RemoteDevice(name: "nas", host: "nas.local", user: "me", port: nil, identityFile: "")

    @Test func aNewNameKeepsTheConnection() {
        let renamed = RemoteDevice(id: device.id, name: "Storage", host: "nas.local", user: "me", port: nil, identityFile: "")
        #expect(!renamed.connectsDifferently(from: device))
    }

    @Test func cardsAndSamplingKeepTheConnection() {
        let tuned = RemoteDevice(
            id: device.id, name: "nas", host: "nas.local", user: "me", port: nil, identityFile: "",
            cards: [.cpu], interval: 10, keepMonitoring: .always
        )
        #expect(!tuned.connectsDifferently(from: device))
    }

    @Test(arguments: [
        RemoteDevice(name: "nas", host: "10.0.0.2", user: "me", port: nil, identityFile: ""),
        RemoteDevice(name: "nas", host: "nas.local", user: "root", port: nil, identityFile: ""),
        RemoteDevice(name: "nas", host: "nas.local", user: "me", port: 2222, identityFile: ""),
        RemoteDevice(name: "nas", host: "nas.local", user: "me", port: nil, identityFile: "~/.ssh/nas"),
    ])
    func anotherAddressUserPortOrKeyConnectsAnew(_ changed: RemoteDevice) {
        #expect(changed.connectsDifferently(from: device))
    }
}
