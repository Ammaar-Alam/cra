import CraCore
import Foundation
import Testing

/// Which folders get new session origins when their plugin is updated, and what the origins are.
struct LiveFolderPluginSessionOriginsTests {
    private struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        let folderPlugin: String
        let settings: [String: String]
        /// The folder's new origins, or nil when the folder isn't touched or can't be worked out.
        let expected: [String]?
        let fails: Bool
        var testDescription: String { name }
    }

    private static let cases: [Case] = [
        Case(name: "another plugin's folder is left alone", folderPlugin: "other",
             settings: ["server": "https://jira.example.com"], expected: nil, fails: false),
        Case(name: "the typed address keeps its origin while manifest origins change", folderPlugin: "example",
             settings: ["server": "https://jira.example.com:8443/jira"],
             expected: ["https://api.example.com", "https://jira.example.com:8443"], fails: false),
        Case(name: "a folder without its setup address is reported and gets no value", folderPlugin: "example",
             settings: [:], expected: nil, fails: true),
        Case(name: "a setup address that is not a site is reported and gets no value", folderPlugin: "example",
             settings: ["server": "ftp://jira.example.com"], expected: nil, fails: true),
    ]

    @Test(arguments: cases)
    private func refreshesOneFolder(_ testCase: Case) {
        let id = UUID()
        let manifest = manifest(version: "2", origins: ["https://api.example.com"], setting: "server")
        let folder = LiveFolderPluginConfiguration(id: testCase.folderPlugin, settings: testCase.settings, filters: [],
                                                   sessionOrigins: ["https://old.example.com", "https://jira.example.com:8443"])

        let refresh = LiveFolderPluginConfiguration.refreshedSessionOrigins(pluginID: "example", manifest: manifest, folders: [id: folder])

        #expect(refresh.origins[id] == testCase.expected)
        #expect(refresh.failures.keys.contains(id) == testCase.fails)
    }

    @Test func refreshesEachFolderOnItsOwn() {
        let (plain, typed, broken, other) = (UUID(), UUID(), UUID(), UUID())
        let manifest = manifest(version: "2", origins: ["https://api.example.com"], setting: "server")
        func folder(_ id: String, _ settings: [String: String]) -> LiveFolderPluginConfiguration {
            LiveFolderPluginConfiguration(id: id, settings: settings, filters: [], sessionOrigins: ["https://old.example.com"])
        }

        let refresh = LiveFolderPluginConfiguration.refreshedSessionOrigins(pluginID: "example", manifest: manifest, folders: [
            plain: folder("example", ["server": "https://a.example.com"]),
            typed: folder("example", ["server": "https://b.example.com:9000/path"]),
            broken: folder("example", [:]),
            other: folder("other", ["server": "https://c.example.com"]),
        ])

        #expect(refresh.origins == [plain: ["https://api.example.com", "https://a.example.com"],
                                    typed: ["https://api.example.com", "https://b.example.com:9000"]])
        #expect(Set(refresh.failures.keys) == [broken])
    }

    @Test func aPluginWithoutASetupValueTakesTheManifestOrigins() {
        let id = UUID()
        let manifest = manifest(version: "2", origins: ["https://github.com", "https://api.github.com"])
        let folder = LiveFolderPluginConfiguration(id: "example", settings: ["query": "is:open"], filters: [],
                                                   sessionOrigins: ["https://github.com", "https://gist.github.com"])

        let refresh = LiveFolderPluginConfiguration.refreshedSessionOrigins(pluginID: "example", manifest: manifest, folders: [id: folder])

        #expect(refresh.origins == [id: ["https://github.com", "https://api.github.com"]])
        #expect(refresh.failures.isEmpty)
    }
}
