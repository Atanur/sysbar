import Testing
@testable import SysbarCore

@Suite struct FeatureManifestTests {
    @Test func everyFeatureOpensItsOwnSettingsPageOrADisplayPage() {
        let pages = FeatureID.allCases.map(\.settingsPage)
        #expect(Set(pages).count == pages.count)
        let featurePages = SettingsSection.features.pages(deviceIDs: []).filter { $0 != .extensions }
        #expect(FeatureID.system.settingsPage == .system)
        for page in featurePages {
            #expect(pages.contains(page), "no feature opens \(page)")
        }
    }

    @Test func onlyTheReadoutsAndDevicesAreAlwaysOn() {
        #expect(FeatureID.allCases.filter(\.isAlwaysOn) == [.system, .devices])
    }

    @Test func featuresThatTouchWhatYouDoSayOrSeeAreSensitive() {
        #expect(FeatureID.dictation.requiredAccess == [.microphone, .accessibility, .internet])
        #expect(FeatureID.meetings.requiredAccess.contains(.systemAudio))
        #expect(FeatureID.switcher.requiredAccess == [.accessibility])
        #expect(FeatureID.fans.requiredAccess == [.privilegedHelper])
        for access in [FeatureAccess.accessibility, .screenRecording, .microphone, .systemAudio, .privilegedHelper, .clipboard] {
            #expect(access.isSensitive)
        }
        #expect(!FeatureAccess.internet.isSensitive)
    }

    @Test func optionalAccessIsLeftOutOfWhatIsRequired() {
        #expect(FeatureID.keepAwake.requiredAccess.isEmpty)
        #expect(FeatureID.keepAwake.uses.count == 2)
        #expect(FeatureID.commandBar.requiredAccess == [.files])
    }

    @Test func eachFeatureNamesAnAccessOnlyOnceAndSaysWhatFor() {
        for feature in FeatureID.allCases {
            let accesses = feature.uses.map(\.access)
            #expect(Set(accesses).count == accesses.count, "\(feature) repeats an access")
            #expect(feature.uses.allSatisfy { !$0.reason.isEmpty })
        }
    }

    @Test func agentUsageRunsYourOwnToolsAndReadsTheirFilesAndNeedsNeitherToWork() {
        let uses = FeatureID.agentUsage.uses
        #expect(uses.map(\.access) == [.runsCommands, .files, .savedKeys])
        #expect(uses.allSatisfy { $0.isOptional })
        #expect(FeatureID.agentUsage.requiredAccess.isEmpty)
        #expect(FeatureID.agentUsage.settingsPage == .agentUsage)
        #expect(!FeatureID.agentUsage.isAlwaysOn)
    }

    @Test func textRecognitionNeedsScreenRecordingToSeeTheRegionAndNothingElse() {
        #expect(FeatureID.textRecognition.uses.map(\.access) == [.screenRecording])
        #expect(FeatureID.textRecognition.requiredAccess == [.screenRecording])
        #expect(FeatureID.textRecognition.settingsPage == .textRecognition)
        #expect(!FeatureID.textRecognition.isAlwaysOn)
    }

    @Test func runningACommandIsSensitiveAccess() {
        #expect(FeatureAccess.runsCommands.isSensitive)
    }

    @Test func readingASavedKeyIsSensitiveAndNeverRequired() {
        #expect(FeatureAccess.savedKeys.isSensitive)
        #expect(!FeatureID.allCases.contains { $0.requiredAccess.contains(.savedKeys) })
        let use = FeatureID.agentUsage.uses.first { $0.access == .savedKeys }
        #expect(use?.isOptional == true)
        #expect(use?.reason.isEmpty == false)
    }

    @Test func theExtensionsSectionStartsWithTheListOfThemAll() {
        #expect(SettingsSection.features.pages(deviceIDs: []).first == .extensions)
        #expect(!SettingsSection.app.pages(deviceIDs: []).contains(.extensions))
    }
}
