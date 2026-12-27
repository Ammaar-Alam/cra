import Foundation

private let fixtureFolder = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!

private enum FixtureError: Error {
    case loadFailed
    case rollbackFailed
    case saveFailed
}

private final class Fixture {
    typealias Origins = [UUID: [String]]

    let installed: URL
    let journalURL: URL
    let pluginRoot: URL
    let source: URL
    var failLoadNew = false
    var failNextSave = false
    private(set) var loadOldCount = 0

    private let failRollback: Bool
    private let originsURL: URL
    private var origins: Origins

    lazy var operation = makeOperation()

    init(oldOrigins: Origins, failRollback: Bool = false) throws {
        pluginRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("cra-plugin-update-tests-\(UUID().uuidString)")
        installed = pluginRoot.appendingPathComponent("installed")
        source = pluginRoot.appendingPathComponent("source")
        originsURL = pluginRoot.appendingPathComponent("origins.json")
        journalURL = pluginRoot.appendingPathComponent("update.json")
        origins = oldOrigins
        self.failRollback = failRollback

        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: installed.appendingPathComponent("main.js"))
        try Data("new".utf8).write(to: source.appendingPathComponent("main.js"))
        try writeOrigins()
    }

    deinit {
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

    func installedContents() throws -> String {
        try String(contentsOf: installed.appendingPathComponent("main.js"), encoding: .utf8)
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

    private func makeOperation() -> LiveFolderPluginUpdateOperation {
        let readOrigins: LiveFolderPluginUpdateOperation.ReadOrigins = { [unowned self] in origins }
        let applyOrigins: LiveFolderPluginUpdateOperation.ApplyOrigins = { [unowned self] in origins = $0 }
        let saveOrigins: LiveFolderPluginUpdateOperation.SaveOrigins = { [unowned self] in
            if failNextSave {
                failNextSave = false
                throw FixtureError.saveFailed
            }
            try writeOrigins()
        }
        let loadNew: LiveFolderPluginUpdateOperation.Load = { [unowned self] in
            if failLoadNew { throw FixtureError.loadFailed }
        }
        let loadOld: LiveFolderPluginUpdateOperation.Load = { [unowned self] in loadOldCount += 1 }

        if failRollback {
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

    private func writeJournal(oldOrigins: Origins) throws {
        let journal = LiveFolderPluginUpdateJournal(
            pluginID: "example.plugin",
            installedDirectory: installed,
            oldSessionOrigins: oldOrigins
        )
        try JSONEncoder().encode(journal).write(to: journalURL, options: .atomic)
    }

    private func writeOrigins() throws {
        try JSONEncoder().encode(origins).write(to: originsURL, options: .atomic)
    }
}

@main
private enum LiveFolderPluginUpdateTests {
    private static var failures = 0

    static func main() async {
        await run("successful update commits files and origins", successfulUpdateCommitsFilesAndOrigins)
        await run("load failure restores files and origins", loadFailureRestoresFilesAndOrigins)
        await run("save failure restores files and origins", saveFailureRestoresFilesAndOrigins)
        await run("rollback failure keeps recovery files and names their location", rollbackFailureKeepsRecoveryFilesAndNamesTheirLocation)
        await run("journal before commit restores files and origins", aJournalLeftBeforeCommitRestoresFilesAndOrigins)
        await run("marker after journal removal commits new files", aMarkerLeftAfterJournalRemovalCommitsTheNewFiles)
        guard failures == 0 else { exit(1) }
        print("PASS: LiveFolderPluginUpdateTests")
    }

    private static func run(_ name: String, _ test: () async throws -> Void) async {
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

    private static func assertFullyClean(_ fixture: Fixture) throws {
        expectEqual(try fixture.leftovers(), [], "replacement files")
        expect(!FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal remains")
    }

    private static func successfulUpdateCommitsFilesAndOrigins() async throws {
        let oldOrigins = [fixtureFolder: ["https://a.example"]]
        let fixture = try Fixture(oldOrigins: oldOrigins)
        let newOrigins = [fixtureFolder: ["https://a.example", "https://b.example"]]

        try await fixture.operation.run(newOrigins: newOrigins)

        expectEqual(try fixture.installedContents(), "new", "installed package")
        expectEqual(try fixture.persistedOrigins(), newOrigins, "persisted origins")
        try assertFullyClean(fixture)
    }

    private static func loadFailureRestoresFilesAndOrigins() async throws {
        let oldOrigins = [fixtureFolder: ["https://a.example"]]
        let newOrigins = [fixtureFolder: ["https://b.example"]]
        let fixture = try Fixture(oldOrigins: oldOrigins)
        fixture.failLoadNew = true

        await expectThrows { try await fixture.operation.run(newOrigins: newOrigins) }

        expectEqual(try fixture.installedContents(), "old", "installed package after load failure")
        expectEqual(try fixture.persistedOrigins(), oldOrigins, "origins after load failure")
        expectEqual(fixture.loadOldCount, 1, "old package reload count after load failure")
        try assertFullyClean(fixture)
    }

    private static func saveFailureRestoresFilesAndOrigins() async throws {
        let oldOrigins = [fixtureFolder: ["https://a.example"]]
        let newOrigins = [fixtureFolder: ["https://b.example"]]
        let fixture = try Fixture(oldOrigins: oldOrigins)
        fixture.failNextSave = true

        await expectThrows { try await fixture.operation.run(newOrigins: newOrigins) }

        expectEqual(try fixture.installedContents(), "old", "installed package after save failure")
        expectEqual(try fixture.persistedOrigins(), oldOrigins, "origins after save failure")
        expectEqual(fixture.loadOldCount, 1, "old package reload count after save failure")
        try assertFullyClean(fixture)
    }

    private static func rollbackFailureKeepsRecoveryFilesAndNamesTheirLocation() async throws {
        let oldOrigins = [fixtureFolder: ["https://a.example"]]
        let newOrigins = [fixtureFolder: ["https://b.example"]]
        let fixture = try Fixture(oldOrigins: oldOrigins, failRollback: true)
        fixture.failLoadNew = true
        L10n.install(L10nCatalog(language: L10nCatalog.pseudoLanguage, strings: [:]))
        defer { L10n.install(.english) }

        let error = await expectError { try await fixture.operation.run(newOrigins: newOrigins) }
        let leftovers = try fixture.leftovers()

        expect(L10nPseudo.isPseudo(error.localizedDescription), "recovery error bypasses localization")
        expect(error.localizedDescription.contains(fixture.pluginRoot.path), "error omits recovery location")
        expectEqual(leftovers.filter { $0.hasPrefix(".replaced-") }.count, 1, "backup count")
        expectEqual(leftovers.filter { $0.hasPrefix(".replacement-") }.count, 1, "marker count")
        expectEqual(leftovers.filter { $0.hasPrefix(".install-") }.count, 0, "staging count")
        expect(FileManager.default.fileExists(atPath: fixture.journalURL.path), "journal was removed")
    }

    private static func aJournalLeftBeforeCommitRestoresFilesAndOrigins() async throws {
        let oldOrigins = [fixtureFolder: ["https://a.example"]]
        let newOrigins = [fixtureFolder: ["https://b.example"]]
        let fixture = try Fixture.interruptedAfterReplacement(oldOrigins: oldOrigins, newOrigins: newOrigins)

        try await fixture.operation.recoverIfNeeded()

        expectEqual(try fixture.installedContents(), "old", "recovered installed package")
        expectEqual(try fixture.persistedOrigins(), oldOrigins, "recovered origins")
        expectEqual(fixture.loadOldCount, 1, "old package reload count after recovery")
        try assertFullyClean(fixture)
    }

    private static func aMarkerLeftAfterJournalRemovalCommitsTheNewFiles() async throws {
        let oldOrigins = [fixtureFolder: ["https://a.example"]]
        let newOrigins = [fixtureFolder: ["https://b.example"]]
        let fixture = try Fixture.interruptedAfterJournalRemoval(oldOrigins: oldOrigins, newOrigins: newOrigins)

        try await fixture.operation.recoverIfNeeded()

        expectEqual(try fixture.installedContents(), "new", "committed installed package")
        expectEqual(try fixture.persistedOrigins(), newOrigins, "committed origins")
        expectEqual(fixture.loadOldCount, 0, "old package reload count after commit recovery")
        try assertFullyClean(fixture)
    }
}
