import Foundation

private let fixtureFolder = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!

private enum FixtureError: Error {
    case beginFailed
    case confirmationChanged
    case loadFailed
    case rollbackFailed
    case saveFailed
}

private final class ConfirmationFixture {
    let installed: URL
    let journalURL: URL
    let root: URL
    let source: URL
    var currentOrigins: [UUID: [String]]
    var settings: [UUID: [String: String]]

    let oldOrigins: [UUID: [String]]

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cra-plugin-confirmation-tests-\(UUID().uuidString)")
        installed = root.appendingPathComponent("installed")
        source = root.appendingPathComponent("source")
        journalURL = root.appendingPathComponent("update.json")
        oldOrigins = [fixtureFolder: ["https://old.example"]]
        currentOrigins = oldOrigins
        settings = [fixtureFolder: ["server": "https://folder.example/path"]]
        try writePackage(at: installed, version: "1", script: "old")
        try writePackage(at: source, version: "2", script: "new")
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func confirmation() throws -> LiveFolderPluginInstallConfirmation {
        try makeConfirmation()
    }

    func reconfirm(_ confirmed: LiveFolderPluginInstallConfirmation) throws {
        guard try makeConfirmation() == confirmed else { throw FixtureError.confirmationChanged }
    }

    func installedContents() throws -> String {
        try String(contentsOf: installed.appendingPathComponent("main.js"), encoding: .utf8)
    }

    func writeIncomingScript(_ script: String) throws {
        try script.write(to: source.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
    }

    func writeInstalledScript(_ script: String) throws {
        try script.write(to: installed.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
    }

    private func makeConfirmation() throws -> LiveFolderPluginInstallConfirmation {
        let configurations = Dictionary(uniqueKeysWithValues: settings.map { id, values in
            (id, LiveFolderPluginConfiguration(
                id: "example.plugin",
                settings: values,
                filters: ["open"],
                sessionOrigins: currentOrigins[id] ?? []
            ))
        })
        return try LiveFolderPluginInstallConfirmation(
            installingAt: source,
            installedAt: installed,
            installedIsBuiltIn: false,
            folders: configurations
        )
    }

    private func writePackage(at directory: URL, version: String, script: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "apiVersion": 1,
            "entry": "main.js",
            "id": "example.plugin",
            "name": "Example",
            "sessionOrigins": ["https://old.example"],
            "sessionSetting": "server",
            "version": version,
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(
            to: directory.appendingPathComponent("manifest.json")
        )
        try script.write(to: directory.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
    }
}

private final class StoreFixture {
    struct FolderState: Equatable {
        let filters: [String]
        let settings: [String: String]
        let snapshot: LiveFolderPluginSnapshot?
        let state: [String: String]
        let tabs: [String]
    }

    typealias Origins = [UUID: [String]]

    let installed: URL
    let journalURL: URL
    let source: URL
    let expectedNewOrigins: [String]
    private(set) var oldOrigins: Origins
    var disabled: Bool
    var failLoadNew: Bool

    private let confirmed: LiveFolderPluginInstallConfirmation
    private var configurations: [UUID: LiveFolderPluginConfiguration]
    private var persisted: Origins
    private let root: URL
    private var tabs: [UUID: [String]]

    init(disabled: Bool = false, failLoadNew: Bool = false, malformedSecondFolder: Bool = false) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cra-plugin-store-tests-\(UUID().uuidString)")
        installed = root.appendingPathComponent("installed")
        source = root.appendingPathComponent("source")
        journalURL = root.appendingPathComponent("update.json")
        expectedNewOrigins = ["https://old.example", "https://new.example", "https://folder.example"]
        oldOrigins = [fixtureFolder: ["https://old.example"]]
        self.disabled = disabled
        self.failLoadNew = failLoadNew
        tabs = [fixtureFolder: ["tab-1", "tab-2"]]

        try Self.writePackage(
            at: installed,
            version: "1",
            origins: ["https://old.example"],
            script: "old"
        )
        try Self.writePackage(
            at: source,
            version: "2",
            origins: ["https://old.example", "https://new.example"],
            script: "new"
        )

        var configuration = LiveFolderPluginConfiguration(
            id: "example.plugin",
            settings: ["server": "https://folder.example/path"],
            filters: ["open"],
            state: ["cursor": "next"],
            sessionOrigins: oldOrigins[fixtureFolder]!
        )
        configuration.snapshot = LiveFolderPluginSnapshot(items: [], state: ["snapshot": "kept"])
        configurations = [fixtureFolder: configuration]
        if malformedSecondFolder {
            let second = UUID(uuidString: "BBBBBBBB-CCCC-DDDD-EEEE-FFFFFFFFFFFF")!
            configurations[second] = LiveFolderPluginConfiguration(
                id: "example.plugin",
                settings: ["server": "https://second.example/path"],
                filters: ["review"],
                sessionOrigins: ["https://old.example"]
            )
            oldOrigins[second] = ["https://old.example"]
            tabs[second] = ["tab-3"]
        }
        persisted = oldOrigins
        confirmed = try LiveFolderPluginInstallConfirmation(
            installingAt: source,
            installedAt: installed,
            installedIsBuiltIn: false,
            folders: configurations
        )

        if malformedSecondFolder {
            let second = UUID(uuidString: "BBBBBBBB-CCCC-DDDD-EEEE-FFFFFFFFFFFF")!
            configurations[second]?.settings = [:]
        }
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    static func withFolderAndTabs() throws -> StoreFixture { try StoreFixture() }

    static func withMalformedSecondFolder() throws -> StoreFixture {
        try StoreFixture(malformedSecondFolder: true)
    }

    var currentOrigins: Origins {
        Dictionary(uniqueKeysWithValues: configurations.map { ($0.key, $0.value.sessionOrigins) })
    }

    var folderStateExceptOrigins: [UUID: FolderState] {
        Dictionary(uniqueKeysWithValues: configurations.map { id, configuration in
            (id, FolderState(
                filters: configuration.filters,
                settings: configuration.settings,
                snapshot: configuration.snapshot,
                state: configuration.state,
                tabs: tabs[id] ?? []
            ))
        })
    }

    func installedContents() throws -> String {
        try String(contentsOf: installed.appendingPathComponent("main.js"), encoding: .utf8)
    }

    func persistedOrigins() throws -> Origins { persisted }

    func update() async throws {
        let fresh = try LiveFolderPluginInstallConfirmation(
            installingAt: source,
            installedAt: installed,
            installedIsBuiltIn: false,
            folders: configurations
        )
        guard fresh == confirmed, case .update(let update) = fresh.decision else {
            throw FixtureError.confirmationChanged
        }

        let operation = LiveFolderPluginUpdateOperation(
            pluginID: fresh.installing.manifest.id,
            installed: installed,
            source: source,
            journalURL: journalURL,
            readOrigins: { [unowned self] in currentOrigins },
            applyOrigins: { [unowned self] in applyOrigins($0) },
            saveOrigins: { [unowned self] in try saveOrigins() },
            loadNew: { [unowned self] in
                if failLoadNew { throw FixtureError.loadFailed }
                let loaded = try LiveFolderPluginPackage(directory: installed)
                guard loaded.manifest == confirmed.installing.manifest,
                      loaded.script == confirmed.installing.script else {
                    throw FixtureError.loadFailed
                }
            },
            loadOld: {}
        )
        try await operation.run(newOrigins: update.sessionOrigins)
    }

    private func applyOrigins(_ origins: Origins) {
        for (id, value) in origins { configurations[id]?.sessionOrigins = value }
    }

    private func saveOrigins() throws { persisted = currentOrigins }

    private static func writePackage(
        at directory: URL,
        version: String,
        origins: [String],
        script: String
    ) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "apiVersion": 1,
            "entry": "main.js",
            "id": "example.plugin",
            "name": "Example",
            "sessionOrigins": origins,
            "sessionSetting": "server",
            "version": version,
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(
            to: directory.appendingPathComponent("manifest.json")
        )
        try script.write(to: directory.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
    }
}

private final class Fixture {
    typealias Origins = [UUID: [String]]

    enum BeginFailure {
        case none
        case cleanupBlocked
        case rollback
    }

    let installed: URL
    let journalURL: URL
    let pluginRoot: URL
    let source: URL
    var blockJournalRemovalOnNextSave = false
    var failLoadNew = false
    var failLoadOld = false
    var failNextSave = false
    private(set) var loadOldCount = 0

    private let beginFailure: BeginFailure
    private let failRollback: Bool
    private let journalDirectory: URL
    private let originsURL: URL
    private var origins: Origins

    lazy var operation = makeOperation()

    init(
        oldOrigins: Origins,
        failRollback: Bool = false,
        beginFailure: BeginFailure = .none
    ) throws {
        pluginRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("cra-plugin-update-tests-\(UUID().uuidString)")
        installed = pluginRoot.appendingPathComponent("installed")
        source = pluginRoot.appendingPathComponent("source")
        journalDirectory = pluginRoot.appendingPathComponent("state")
        journalURL = journalDirectory.appendingPathComponent("update.json")
        originsURL = pluginRoot.appendingPathComponent("origins.json")
        origins = oldOrigins
        self.beginFailure = beginFailure
        self.failRollback = failRollback

        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: journalDirectory, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: installed.appendingPathComponent("main.js"))
        try Data("new".utf8).write(to: source.appendingPathComponent("main.js"))
        try writeOrigins()
    }

    deinit {
        try? setJournalDirectoryWritable(true)
        try? FileManager.default.removeItem(at: pluginRoot)
    }

    static func interruptedAfterReplacement(oldOrigins: Origins, newOrigins: Origins) throws -> Fixture {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        try fixture.writeJournal(oldOrigins: oldOrigins)
        _ = try LiveFolderPluginInstaller.beginReplacing(installed: fixture.installed, with: fixture.source)
        fixture.origins = newOrigins
        try fixture.writeOrigins()
        return fixture
    }

    static func interruptedAfterJournalRemoval(oldOrigins: Origins, newOrigins: Origins) throws -> Fixture {
        let fixture = try interruptedAfterReplacement(oldOrigins: oldOrigins, newOrigins: newOrigins)
        try FileManager.default.removeItem(at: fixture.journalURL)
        return fixture
    }

    var currentOrigins: Origins { origins }

    func installedContents() throws -> String {
        try String(contentsOf: installed.appendingPathComponent("main.js"), encoding: .utf8)
    }

    func sourceContents() throws -> String {
        try String(contentsOf: source.appendingPathComponent("main.js"), encoding: .utf8)
    }

    func persistedOrigins() throws -> Origins {
        try JSONDecoder().decode(Origins.self, from: Data(contentsOf: originsURL))
    }

    func leftovers() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: pluginRoot.path)
            .filter {
                $0.hasPrefix(".install-")
                    || $0.hasPrefix(".replaced-")
                    || $0.hasPrefix(".replacement-")
            }
            .sorted()
    }

    func removeJournalDirectory() throws {
        try FileManager.default.removeItem(at: journalDirectory)
    }

    func setJournalDirectoryWritable(_ writable: Bool) throws {
        guard FileManager.default.fileExists(atPath: journalDirectory.path) else { return }
        try FileManager.default.setAttributes(
            [.posixPermissions: writable ? 0o700 : 0o500],
            ofItemAtPath: journalDirectory.path
        )
    }

    func writeCorruptJournal() throws {
        try Data("not json".utf8).write(to: journalURL, options: .atomic)
    }

    func writeJournal(
        pluginID: String = "example.plugin",
        installedDirectory: URL? = nil,
        oldOrigins: Origins
    ) throws {
        let journal = LiveFolderPluginUpdateJournal(
            pluginID: pluginID,
            installedDirectory: installedDirectory ?? installed,
            oldSessionOrigins: oldOrigins
        )
        try JSONEncoder().encode(journal).write(to: journalURL, options: .atomic)
    }

    private func makeOperation() -> LiveFolderPluginUpdateOperation {
        let readOrigins: LiveFolderPluginUpdateOperation.ReadOrigins = { [unowned self] in origins }
        let applyOrigins: LiveFolderPluginUpdateOperation.ApplyOrigins = { [unowned self] in origins = $0 }
        let saveOrigins: LiveFolderPluginUpdateOperation.SaveOrigins = { [unowned self] in
            if failNextSave {
                failNextSave = false
                throw FixtureError.saveFailed
            }
            try writeOrigins()
            if blockJournalRemovalOnNextSave {
                blockJournalRemovalOnNextSave = false
                try setJournalDirectoryWritable(false)
            }
        }
        let loadNew: LiveFolderPluginUpdateOperation.Load = { [unowned self] in
            if failLoadNew { throw FixtureError.loadFailed }
        }
        let loadOld: LiveFolderPluginUpdateOperation.Load = { [unowned self] in
            loadOldCount += 1
            if failLoadOld { throw FixtureError.loadFailed }
        }

        switch beginFailure {
        case .cleanupBlocked:
            return operation(
                readOrigins: readOrigins,
                applyOrigins: applyOrigins,
                saveOrigins: saveOrigins,
                loadNew: loadNew,
                loadOld: loadOld,
                beginReplacement: { [unowned self] _, _ in
                    try setJournalDirectoryWritable(false)
                    throw FixtureError.beginFailed
                }
            )
        case .rollback:
            return operation(
                readOrigins: readOrigins,
                applyOrigins: applyOrigins,
                saveOrigins: saveOrigins,
                loadNew: loadNew,
                loadOld: loadOld,
                beginReplacement: { installed, source in
                    var moves = 0
                    return try LiveFolderPluginInstaller.beginReplacing(installed: installed, with: source) { from, to in
                        moves += 1
                        if moves > 1 { throw FixtureError.rollbackFailed }
                        try FileManager.default.moveItem(at: from, to: to)
                    }
                }
            )
        case .none where failRollback:
            return operation(
                readOrigins: readOrigins,
                applyOrigins: applyOrigins,
                saveOrigins: saveOrigins,
                loadNew: loadNew,
                loadOld: loadOld,
                beginReplacement: { installed, source in
                    try LiveFolderPluginInstaller.beginReplacing(installed: installed, with: source) { from, to in
                        if from.lastPathComponent.hasPrefix(".replaced-"),
                           to.standardizedFileURL.path == installed.standardizedFileURL.path
                        {
                            throw FixtureError.rollbackFailed
                        }
                        try FileManager.default.moveItem(at: from, to: to)
                    }
                }
            )
        case .none:
            return operation(
                readOrigins: readOrigins,
                applyOrigins: applyOrigins,
                saveOrigins: saveOrigins,
                loadNew: loadNew,
                loadOld: loadOld
            )
        }
    }

    private func operation(
        readOrigins: @escaping LiveFolderPluginUpdateOperation.ReadOrigins,
        applyOrigins: @escaping LiveFolderPluginUpdateOperation.ApplyOrigins,
        saveOrigins: @escaping LiveFolderPluginUpdateOperation.SaveOrigins,
        loadNew: @escaping LiveFolderPluginUpdateOperation.Load,
        loadOld: @escaping LiveFolderPluginUpdateOperation.Load,
        beginReplacement: LiveFolderPluginUpdateOperation.BeginReplacement? = nil
    ) -> LiveFolderPluginUpdateOperation {
        if let beginReplacement {
            return LiveFolderPluginUpdateOperation(
                pluginID: "example.plugin",
                installed: installed,
                source: source,
                journalURL: journalURL,
                readOrigins: readOrigins,
                applyOrigins: applyOrigins,
                saveOrigins: saveOrigins,
                loadNew: loadNew,
                loadOld: loadOld,
                beginReplacement: beginReplacement
            )
        }
        return LiveFolderPluginUpdateOperation(
            pluginID: "example.plugin",
            installed: installed,
            source: source,
            journalURL: journalURL,
            readOrigins: readOrigins,
            applyOrigins: applyOrigins,
            saveOrigins: saveOrigins,
            loadNew: loadNew,
            loadOld: loadOld
        )
    }

    private func writeOrigins() throws {
        try JSONEncoder().encode(origins).write(to: originsURL, options: .atomic)
    }
}

@main
private enum LiveFolderPluginUpdateTests {
    typealias Origins = Fixture.Origins
    typealias Test = () async throws -> Void

    private static let oldOrigins = [fixtureFolder: ["https://a.example"]]
    private static let newOrigins = [fixtureFolder: ["https://b.example"]]
    private static var failures = 0

    static func main() async {
        let tests: [(String, Test)] = [
            ("confirmation-installed-script", changingTheInstalledScriptAfterConfirmationRefusesBeforeReplacement),
            ("confirmation-incoming-script", changingTheIncomingScriptAfterConfirmationRefusesBeforeReplacement),
            ("confirmation-folder-settings", changingFolderSettingsAfterConfirmationRefusesBeforeReplacement),
            ("confirmation-saved-consent", changingSavedConsentAfterConfirmationRefusesBeforeReplacement),
            ("store-preserves-folder-state", storeUpdatePreservesSettingsFiltersSnapshotsAndTabs),
            ("store-rejects-malformed-folder", storeUpdateRejectsOneMalformedFolderBeforeMovingFiles),
            ("store-preserves-disabled-state", disabledPluginStaysDisabledAfterUpdate),
            ("store-load-failure-rollback", loadedPackageFailureRollsBackTheStoreState),
            ("success", successfulUpdateCommitsFilesAndOrigins),
            ("load-new-failure", loadFailureRestoresFilesAndOrigins),
            ("save-failure", saveFailureRestoresFilesAndOrigins),
            ("rollback-failure", rollbackFailureKeepsRecoveryFilesAndNamesTheirLocation),
            ("startup-recovery", aJournalLeftBeforeCommitRestoresFilesAndOrigins),
            ("committed-marker-recovery", aMarkerLeftAfterJournalRemovalCommitsTheNewFiles),
            ("rollback-load-old-failure", rollbackLoadOldFailureRetainsJournalAndOrigins),
            ("startup-load-old-failure", startupRecoveryLoadOldFailureRetainsJournalForRetry),
            ("journal-write-failure", journalWriteFailureDoesNotTouchState),
            ("journal-removal-failure", journalRemovalFailureRollsBackAndRetainsJournal),
            ("corrupt-journal", corruptJournalDoesNotTouchState),
            ("mismatched-plugin-id", mismatchedPluginIDDoesNotTouchState),
            ("mismatched-installed-path", mismatchedInstalledPathDoesNotTouchState),
            ("begin-replacement-failure", beginReplacementFailureRemovesJournalAndLocalizesRecoveryError),
            ("begin-cleanup-failure", beginReplacementCleanupFailureReportsJournal),
        ]
        let requested = Set(CommandLine.arguments.dropFirst())
        if !requested.isEmpty {
            let known = Set(tests.map(\.0))
            for unknown in requested.subtracting(known).sorted() {
                failures += 1
                fputs("FAIL: unknown test \(unknown)\n", stderr)
            }
        }
        for (name, test) in tests where requested.isEmpty || requested.contains(name) {
            await run(name, test)
        }
        guard failures == 0 else { exit(1) }
        print("PASS: LiveFolderPluginUpdateTests")
    }

    private static func run(_ name: String, _ test: Test) async {
        do {
            try await test()
        } catch {
            failures += 1
            fputs("FAIL: \(name): \(error)\n", stderr)
        }
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard !condition() else { return }
        failures += 1
        fputs("FAIL: \(message)\n", stderr)
    }

    private static func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
        expect(actual == expected, "\(message): got \(actual), expected \(expected)")
    }

    private static func expectError(_ operation: () async throws -> Void) async -> any Error {
        do {
            try await operation()
            expect(false, "expected an error")
            return FixtureError.loadFailed
        } catch {
            return error
        }
    }

    private static func expectThrows(_ operation: () async throws -> Void) async {
        _ = await expectError(operation)
    }

    private static func assertOrigins(_ fixture: Fixture, _ expected: Origins, _ context: String) throws {
        expectEqual(fixture.currentOrigins, expected, "in-memory origins \(context)")
        expectEqual(try fixture.persistedOrigins(), expected, "persisted origins \(context)")
    }

    private static func assertPackagesUnchanged(_ fixture: Fixture, _ context: String) throws {
        expectEqual(try fixture.installedContents(), "old", "installed package \(context)")
        expectEqual(try fixture.sourceContents(), "new", "source package \(context)")
    }

    private static func assertFullyClean(_ fixture: Fixture) throws {
        expectEqual(try fixture.leftovers(), [], "replacement files")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal remains")
    }

    private static func assertLocalizedRecoveryError(_ error: any Error, at expectedURL: URL) {
        guard let updateError = error as? LiveFolderPluginUpdateError else {
            expect(false, "expected LiveFolderPluginUpdateError, got \(type(of: error))")
            return
        }
        switch updateError {
        case .cleanupFailed(_, _, let recoveryURL),
             .recoveryFailed(_, _, let recoveryURL):
            expectEqual(recoveryURL.standardizedFileURL.path, expectedURL.standardizedFileURL.path, "recovery URL")
        }
        expect(L10nPseudo.isPseudo(error.localizedDescription), "recovery error bypasses localization")
        expect(error.localizedDescription.contains(expectedURL.path), "error omits recovery location")
    }

    private static func withPseudoLocalization(_ operation: () async throws -> Void) async rethrows {
        L10n.install(L10nCatalog(language: L10nCatalog.pseudoLanguage, strings: [:]))
        defer { L10n.install(.english) }
        try await operation()
    }

    private static func changingTheInstalledScriptAfterConfirmationRefusesBeforeReplacement() async throws {
        let fixture = try ConfirmationFixture()
        let confirmation = try fixture.confirmation()
        try fixture.writeInstalledScript("changed")
        await expectThrows { try fixture.reconfirm(confirmation) }
        expectEqual(try fixture.installedContents(), "changed", "installed package after changed installed script")
        expectEqual(fixture.currentOrigins, fixture.oldOrigins, "origins after changed installed script")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal after changed installed script")
    }

    private static func changingTheIncomingScriptAfterConfirmationRefusesBeforeReplacement() async throws {
        let fixture = try ConfirmationFixture()
        let confirmation = try fixture.confirmation()
        try fixture.writeIncomingScript("changed")
        await expectThrows { try fixture.reconfirm(confirmation) }
        expectEqual(try fixture.installedContents(), "old", "installed package after changed incoming script")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal after changed incoming script")
    }

    private static func changingFolderSettingsAfterConfirmationRefusesBeforeReplacement() async throws {
        let fixture = try ConfirmationFixture()
        let confirmation = try fixture.confirmation()
        fixture.settings[fixtureFolder] = ["server": "https://changed.example"]
        await expectThrows { try fixture.reconfirm(confirmation) }
        expectEqual(try fixture.installedContents(), "old", "installed package after changed folder settings")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal after changed folder settings")
    }

    private static func changingSavedConsentAfterConfirmationRefusesBeforeReplacement() async throws {
        let fixture = try ConfirmationFixture()
        let confirmation = try fixture.confirmation()
        fixture.currentOrigins[fixtureFolder] = ["https://changed.example"]
        await expectThrows { try fixture.reconfirm(confirmation) }
        expectEqual(try fixture.installedContents(), "old", "installed package after changed saved consent")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal after changed saved consent")
    }

    private static func storeUpdatePreservesSettingsFiltersSnapshotsAndTabs() async throws {
        let fixture = try StoreFixture.withFolderAndTabs()
        let before = fixture.folderStateExceptOrigins
        try await fixture.update()
        expectEqual(fixture.folderStateExceptOrigins, before, "folder state after update")
        expectEqual(fixture.currentOrigins[fixtureFolder], fixture.expectedNewOrigins, "folder origins after update")
    }

    private static func storeUpdateRejectsOneMalformedFolderBeforeMovingFiles() async throws {
        let fixture = try StoreFixture.withMalformedSecondFolder()
        await expectThrows { try await fixture.update() }
        expectEqual(try fixture.installedContents(), "old", "installed package after malformed folder")
        expectEqual(fixture.currentOrigins, fixture.oldOrigins, "origins after malformed folder")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal after malformed folder")
    }

    private static func disabledPluginStaysDisabledAfterUpdate() async throws {
        let fixture = try StoreFixture(disabled: true)
        try await fixture.update()
        expect(fixture.disabled, "disabled plugin was enabled")
        expectEqual(try fixture.installedContents(), "new", "installed package after disabled update")
    }

    private static func loadedPackageFailureRollsBackTheStoreState() async throws {
        let fixture = try StoreFixture(failLoadNew: true)
        await expectThrows { try await fixture.update() }
        expectEqual(try fixture.installedContents(), "old", "installed package after load failure")
        expectEqual(fixture.currentOrigins, fixture.oldOrigins, "origins after load failure")
        expectEqual(try fixture.persistedOrigins(), fixture.oldOrigins, "persisted origins after load failure")
    }

    private static func successfulUpdateCommitsFilesAndOrigins() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        try await fixture.operation.run(newOrigins: newOrigins)
        expectEqual(try fixture.installedContents(), "new", "installed package after success")
        expectEqual(try fixture.sourceContents(), "new", "source package after success")
        try assertOrigins(fixture, newOrigins, "after success")
        try assertFullyClean(fixture)
    }

    private static func loadFailureRestoresFilesAndOrigins() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        fixture.failLoadNew = true
        await expectThrows { try await fixture.operation.run(newOrigins: newOrigins) }
        try assertPackagesUnchanged(fixture, "after load failure")
        try assertOrigins(fixture, oldOrigins, "after load failure")
        expectEqual(fixture.loadOldCount, 1, "old package reload count after load failure")
        try assertFullyClean(fixture)
    }

    private static func saveFailureRestoresFilesAndOrigins() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        fixture.failNextSave = true
        await expectThrows { try await fixture.operation.run(newOrigins: newOrigins) }
        try assertPackagesUnchanged(fixture, "after save failure")
        try assertOrigins(fixture, oldOrigins, "after save failure")
        expectEqual(fixture.loadOldCount, 1, "old package reload count after save failure")
        try assertFullyClean(fixture)
    }

    private static func rollbackFailureKeepsRecoveryFilesAndNamesTheirLocation() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins, failRollback: true)
        fixture.failLoadNew = true
        try await withPseudoLocalization {
            let error = await expectError { try await fixture.operation.run(newOrigins: newOrigins) }
            let leftovers = try fixture.leftovers()
            guard let backup = leftovers.first(where: { $0.hasPrefix(".replaced-") }) else {
                expect(false, "backup is missing")
                return
            }
            assertLocalizedRecoveryError(error, at: fixture.pluginRoot.appendingPathComponent(backup))
            expectEqual(leftovers.filter { $0.hasPrefix(".replacement-") }.count, 1, "marker count")
            expectEqual(leftovers.filter { $0.hasPrefix(".install-") }.count, 0, "staging count")
            expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal was removed")
            try assertOrigins(fixture, oldOrigins, "after rollback failure")
        }
    }

    private static func aJournalLeftBeforeCommitRestoresFilesAndOrigins() async throws {
        let fixture = try Fixture.interruptedAfterReplacement(oldOrigins: oldOrigins, newOrigins: newOrigins)
        try await fixture.operation.recoverIfNeeded()
        try assertPackagesUnchanged(fixture, "after startup recovery")
        try assertOrigins(fixture, oldOrigins, "after startup recovery")
        expectEqual(fixture.loadOldCount, 1, "old package reload count after recovery")
        try assertFullyClean(fixture)
    }

    private static func aMarkerLeftAfterJournalRemovalCommitsTheNewFiles() async throws {
        let fixture = try Fixture.interruptedAfterJournalRemoval(oldOrigins: oldOrigins, newOrigins: newOrigins)
        try await fixture.operation.recoverIfNeeded()
        expectEqual(try fixture.installedContents(), "new", "installed package after commit recovery")
        expectEqual(try fixture.sourceContents(), "new", "source package after commit recovery")
        try assertOrigins(fixture, newOrigins, "after commit recovery")
        expectEqual(fixture.loadOldCount, 0, "old package reload count after commit recovery")
        try assertFullyClean(fixture)
    }

    private static func rollbackLoadOldFailureRetainsJournalAndOrigins() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        fixture.failLoadNew = true
        fixture.failLoadOld = true
        await withPseudoLocalization {
            let error = await expectError { try await fixture.operation.run(newOrigins: newOrigins) }
            assertLocalizedRecoveryError(error, at: fixture.journalURL)
        }
        try assertPackagesUnchanged(fixture, "after rollback old-load failure")
        try assertOrigins(fixture, oldOrigins, "after rollback old-load failure")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal was removed after old-load failure")
        expectEqual(try fixture.leftovers(), [], "replacement files after old-load failure")
    }

    private static func startupRecoveryLoadOldFailureRetainsJournalForRetry() async throws {
        let fixture = try Fixture.interruptedAfterReplacement(oldOrigins: oldOrigins, newOrigins: newOrigins)
        fixture.failLoadOld = true
        await expectThrows { try await fixture.operation.recoverIfNeeded() }
        try assertPackagesUnchanged(fixture, "after startup old-load failure")
        try assertOrigins(fixture, oldOrigins, "after startup old-load failure")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal was removed after startup old-load failure")
        expectEqual(try fixture.leftovers(), [], "replacement files after startup old-load failure")

        fixture.failLoadOld = false
        try await fixture.operation.recoverIfNeeded()
        try assertPackagesUnchanged(fixture, "after startup retry")
        try assertOrigins(fixture, oldOrigins, "after startup retry")
        try assertFullyClean(fixture)
    }

    private static func journalWriteFailureDoesNotTouchState() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        try fixture.removeJournalDirectory()
        let error = await expectError { try await fixture.operation.run(newOrigins: newOrigins) }
        expect(!(error is LiveFolderPluginUpdateError), "journal creation failure claimed recovery artifacts")
        try assertPackagesUnchanged(fixture, "after journal write failure")
        try assertOrigins(fixture, oldOrigins, "after journal write failure")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal artifact exists")
        expectEqual(try fixture.leftovers(), [], "replacement files after journal write failure")
    }

    private static func journalRemovalFailureRollsBackAndRetainsJournal() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        fixture.blockJournalRemovalOnNextSave = true
        await withPseudoLocalization {
            let error = await expectError { try await fixture.operation.run(newOrigins: newOrigins) }
            assertLocalizedRecoveryError(error, at: fixture.journalURL)
        }
        try assertPackagesUnchanged(fixture, "after journal removal failure")
        try assertOrigins(fixture, oldOrigins, "after journal removal failure")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal disappeared after removal failure")
        expectEqual(try fixture.leftovers(), [], "replacement files after journal removal failure")
        try fixture.setJournalDirectoryWritable(true)
    }

    private static func corruptJournalDoesNotTouchState() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        try fixture.writeCorruptJournal()
        await expectThrows { try await fixture.operation.recoverIfNeeded() }
        try assertPackagesUnchanged(fixture, "after corrupt journal")
        try assertOrigins(fixture, oldOrigins, "after corrupt journal")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "corrupt journal was removed")
        expectEqual(try fixture.leftovers(), [], "replacement files after corrupt journal")
    }

    private static func mismatchedPluginIDDoesNotTouchState() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        try fixture.writeJournal(pluginID: "other.plugin", oldOrigins: newOrigins)
        await expectThrows { try await fixture.operation.recoverIfNeeded() }
        try assertPackagesUnchanged(fixture, "after plugin ID mismatch")
        try assertOrigins(fixture, oldOrigins, "after plugin ID mismatch")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "mismatched journal was removed")
        expectEqual(try fixture.leftovers(), [], "replacement files after plugin ID mismatch")
    }

    private static func mismatchedInstalledPathDoesNotTouchState() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins)
        let other = fixture.pluginRoot.appendingPathComponent("other-installed")
        try fixture.writeJournal(installedDirectory: other, oldOrigins: newOrigins)
        await expectThrows { try await fixture.operation.recoverIfNeeded() }
        try assertPackagesUnchanged(fixture, "after installed path mismatch")
        try assertOrigins(fixture, oldOrigins, "after installed path mismatch")
        expect(!FileManager.default.fileExists(atPath: other.path), "mismatched installed path was touched")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "mismatched journal was removed")
        expectEqual(try fixture.leftovers(), [], "replacement files after installed path mismatch")
    }

    private static func beginReplacementFailureRemovesJournalAndLocalizesRecoveryError() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins, beginFailure: .rollback)
        try await withPseudoLocalization {
            let error = await expectError { try await fixture.operation.run(newOrigins: newOrigins) }
            let leftovers = try fixture.leftovers()
            guard let backup = leftovers.first(where: { $0.hasPrefix(".replaced-") }) else {
                expect(false, "begin failure backup is missing")
                return
            }
            assertLocalizedRecoveryError(error, at: fixture.pluginRoot.appendingPathComponent(backup))
            expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal remains after begin failure")
        }
        try assertOrigins(fixture, oldOrigins, "after begin failure")
    }

    private static func beginReplacementCleanupFailureReportsJournal() async throws {
        let fixture = try Fixture(oldOrigins: oldOrigins, beginFailure: .cleanupBlocked)
        await withPseudoLocalization {
            let error = await expectError { try await fixture.operation.run(newOrigins: newOrigins) }
            assertLocalizedRecoveryError(error, at: fixture.journalURL)
        }
        try assertPackagesUnchanged(fixture, "after begin cleanup failure")
        try assertOrigins(fixture, oldOrigins, "after begin cleanup failure")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal does not remain after cleanup failure")
        expectEqual(try fixture.leftovers(), [], "replacement files after begin cleanup failure")
        try fixture.setJournalDirectoryWritable(true)
    }
}
