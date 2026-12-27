import CraCore
import Foundation
import Testing

/// A manifest with only the fields an update decision reads. Shared with the other plugin-update tests.
func manifest(id: String = "example", version: String, origins: [String] = [], setting: String? = nil) -> LiveFolderPluginManifest {
    var object: [String: Any] = ["id": id, "name": "Example", "version": version, "apiVersion": 1, "entry": "main.js",
                                 "sessionOrigins": origins]
    object["sessionSetting"] = setting
    return try! JSONDecoder().decode(LiveFolderPluginManifest.self, from: JSONSerialization.data(withJSONObject: object))
}

struct LiveFolderPluginInstallPlanTests {
    @Test(arguments: [
        ("1", "1", ComparisonResult.orderedSame), ("1.2", "1.2.0", .orderedSame), ("1.10", "1.9", .orderedDescending),
        ("1.0.1", "1.1", .orderedAscending), ("2", "10", .orderedAscending), ("0.9.9", "1", .orderedAscending),
    ])
    func comparesVersionsAsNumbers(a: String, b: String, expected: ComparisonResult) {
        #expect(LiveFolderPluginInstallPlan.compareVersions(a, b) == expected)
    }

    @Test(arguments: ["", "1.", ".1", "1..2", "01", "1.02", "1.0-beta", "v1", "1.a", " 1"])
    func refusesToCompareOtherVersionForms(version: String) {
        #expect(LiveFolderPluginInstallPlan.compareVersions(version, "1") == nil)
        #expect(LiveFolderPluginInstallPlan.compareVersions("1", version) == nil)
    }

    @Test func plansEachCase() {
        let old = manifest(version: "1.0.0", origins: ["https://github.com"])
        #expect(LiveFolderPluginInstallPlan(installing: old, installed: nil, installedIsBuiltIn: false) == .install)
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "1.1.0", origins: ["https://github.com"]),
            installed: old, installedIsBuiltIn: false) == .update(addedOrigins: []))
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "1.1.0", origins: ["https://github.com:443", "https://api.github.com"]),
            installed: old, installedIsBuiltIn: false) == .update(addedOrigins: ["https://api.github.com"]))
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "1.1.0", origins: []),
            installed: old, installedIsBuiltIn: false) == .update(addedOrigins: []))
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "2"), installed: old, installedIsBuiltIn: true) == .builtIn)
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "1.0"), installed: old, installedIsBuiltIn: false) == .sameVersion)
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "0.9"), installed: old, installedIsBuiltIn: false) == .olderVersion)
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "1.1-beta"), installed: old, installedIsBuiltIn: false) == .incomparable)
    }

    @Test func treatsAnAddedOrRenamedSetupAsChanged() {
        let none = manifest(version: "1")
        let server = manifest(version: "1", setting: "server")
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "2", setting: "server"), installed: none, installedIsBuiltIn: false) == .setupChanged)
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "2", setting: "host"), installed: server, installedIsBuiltIn: false) == .setupChanged)
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "2", setting: "server"), installed: server, installedIsBuiltIn: false) == .update(addedOrigins: []))
        #expect(LiveFolderPluginInstallPlan(installing: manifest(version: "2"), installed: server, installedIsBuiltIn: false) == .update(addedOrigins: []))
    }

    @Test func refusalsSayWhatToDo() {
        let older = LiveFolderPluginInstallPlan.olderVersion.refusal(name: "GitHub Search", version: "1.0.0", installedVersion: "1.1.0")
        #expect(older?.message == "Version 1.1.0 of “GitHub Search” is already installed, which is newer. To use version 1.0.0 instead, remove the plugin, then add this version.")
        let incomparable = LiveFolderPluginInstallPlan.incomparable.refusal(name: "GitHub Search", version: "1.0-beta", installedVersion: "1.0.0")
        #expect(incomparable?.message == "Cra can’t tell whether version 1.0-beta of “GitHub Search” is newer than the installed 1.0.0. To use it anyway, remove the plugin, then add this version.")
        let setup = LiveFolderPluginInstallPlan.setupChanged.refusal(name: "GitHub Search", version: "1.1.0", installedVersion: "1.0.0")
        #expect(setup?.title == "Can’t update “GitHub Search”")
        #expect(setup?.message == "Version 1.1.0 sets up its folders differently, so your current “GitHub Search” folders wouldn’t work with it. To use it, delete those folders, remove the plugin, add version 1.1.0, and create the folders again.")
        #expect(LiveFolderPluginInstallPlan.sameVersion.refusal(name: "GitHub Search", version: "1.0.0", installedVersion: "1.0.0")?.message
            == "Version 1.0.0 of “GitHub Search” is already installed.")
        #expect(LiveFolderPluginInstallPlan.builtIn.refusal(name: "GitHub", version: "2", installedVersion: "1.0.1")?.message
            == "“GitHub” comes with Cra and can’t be replaced.")
        #expect(LiveFolderPluginInstallPlan.builtIn.refusal(name: "GitHub", version: "2", installedVersion: "1.0.1")?.title
            == "Can’t update “GitHub”")
        #expect(LiveFolderPluginInstallPlan.install.refusal(name: "X", version: "1", installedVersion: "1") == nil)
        #expect(LiveFolderPluginInstallPlan.update(addedOrigins: []).refusal(name: "X", version: "2", installedVersion: "1") == nil)
    }
}
