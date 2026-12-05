import Foundation
import Testing
@testable import SysbarCore

@Suite struct ExtensionManifestTests {
    private func parse(_ json: String) throws(ExtensionManifest.Problem) -> ExtensionManifest {
        try ExtensionManifest.parse(Data(json.utf8))
    }

    private let minimal = #"{"id": "dev.you.hello", "name": "Hello", "version": "1.0", "apiVersion": 1}"#

    @Test func aMinimalManifestAsksForNothingAndRunsMainJS() throws {
        let manifest = try parse(minimal)
        #expect(manifest.id == "dev.you.hello")
        #expect(manifest.main == "main.js")
        #expect(manifest.askedPermissions.isEmpty)
        #expect(!manifest.allows(host: "example.com"))
    }

    @Test func permissionsComeWithTheirReasonsInAFixedOrder() throws {
        let manifest = try parse(#"""
        {"id": "dev.you.news", "name": "News", "version": "2", "apiVersion": 1,
         "permissions": {"notifications": "Says when", "network": "Reads stories"},
         "network": ["api.example.com", "*.cdn.example.com"]}
        """#)
        #expect(manifest.askedPermissions == [.network, .notifications])
        #expect(manifest.permissions[.network] == "Reads stories")
    }

    @Test func requestsReachOnlyTheListedHosts() throws {
        let manifest = try parse(#"""
        {"id": "dev.you.news", "name": "News", "version": "2", "apiVersion": 1,
         "permissions": {"network": "Reads stories"}, "network": ["API.example.com", "*.cdn.example.com"]}
        """#)
        #expect(manifest.allows(host: "api.example.com"))
        #expect(manifest.allows(host: "Api.Example.com"))
        #expect(manifest.allows(host: "a.cdn.example.com"))
        #expect(!manifest.allows(host: "cdn.example.com"))
        #expect(!manifest.allows(host: "example.com"))
        #expect(!manifest.allows(host: "api.example.com.evil.net"))
        #expect(!manifest.allows(host: "evilcdn.example.com"))
    }

    @Test func listingHostsWithoutAskingForTheNetworkReachesNothing() throws {
        let manifest = try parse(#"{"id": "dev.you.a", "name": "A", "version": "1", "apiVersion": 1, "network": ["example.com"]}"#)
        #expect(!manifest.allows(host: "example.com"))
    }

    @Test func badManifestsSayWhatIsWrong() {
        #expect(throws: ExtensionManifest.Problem.missing("id")) { try parse(#"{"name": "A", "version": "1", "apiVersion": 1}"#) }
        #expect(throws: ExtensionManifest.Problem.invalidID("Dev.You")) { try parse(#"{"id": "Dev.You", "name": "A", "version": "1", "apiVersion": 1}"#) }
        #expect(throws: ExtensionManifest.Problem.missing("apiVersion")) { try parse(#"{"id": "dev.you.a", "name": "A", "version": "1"}"#) }
        #expect(throws: ExtensionManifest.Problem.newerAPI(2)) { try parse(#"{"id": "dev.you.a", "name": "A", "version": "1", "apiVersion": 2}"#) }
        #expect(throws: ExtensionManifest.Problem.unknownPermission("files")) {
            try parse(#"{"id": "dev.you.a", "name": "A", "version": "1", "apiVersion": 1, "permissions": {"files": "x"}}"#)
        }
        #expect(throws: ExtensionManifest.Problem.noHosts) {
            try parse(#"{"id": "dev.you.a", "name": "A", "version": "1", "apiVersion": 1, "permissions": {"network": "x"}}"#)
        }
        #expect(throws: ExtensionManifest.Problem.invalidHost("https://example.com")) {
            try parse(#"{"id": "dev.you.a", "name": "A", "version": "1", "apiVersion": 1, "permissions": {"network": "x"}, "network": ["https://example.com"]}"#)
        }
        #expect(throws: ExtensionManifest.Problem.invalidMain("../escape.js")) {
            try parse(#"{"id": "dev.you.a", "name": "A", "version": "1", "apiVersion": 1, "main": "../escape.js"}"#)
        }
        #expect(throws: ExtensionManifest.Problem.self) { try parse("not json") }
    }

    @Test func idsAreLowercaseAndDotted() {
        #expect(ExtensionManifest.isValidID("dev.you.weather"))
        #expect(ExtensionManifest.isValidID("weather-2"))
        #expect(!ExtensionManifest.isValidID("1weather"))
        #expect(!ExtensionManifest.isValidID("we"))
        #expect(!ExtensionManifest.isValidID("dev..you"))
        #expect(!ExtensionManifest.isValidID("dev/you"))
        #expect(!ExtensionManifest.isValidID("dev.you."))
    }

    @Test func theExamplesInTheRepositoryAreValid() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for folder in ["Examples/hello", "Examples/hacker-news", "Template"] {
            let url = root.appendingPathComponent("Extensions/\(folder)/manifest.json")
            let manifest = try ExtensionManifest.parse(try Data(contentsOf: url))
            #expect(manifest.id.hasPrefix("dev."))
        }
    }

    @Test func theTemplateCarriesTheSameTypesAsTheGuide() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let guide = try Data(contentsOf: root.appendingPathComponent("Extensions/sysbar.d.ts"))
        let template = try Data(contentsOf: root.appendingPathComponent("Extensions/Template/sysbar.d.ts"))
        #expect(guide == template, "copy Extensions/sysbar.d.ts into Extensions/Template")
    }
}
