import CraCore
import Foundation
import Testing

/// Replacing an installed plugin's folder with a new version, or putting the old one back.
struct LiveFolderPluginInstallerTests {
    /// A temporary folder holding `plugins/<id>` (main.js "old") and `new/<id>` (main.js "new").
    private struct Fixture {
        let root: URL
        let parent: URL
        let installed: URL
        let source: URL

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("cra-installer-\(UUID().uuidString)")
            parent = root.appendingPathComponent("plugins")
            installed = parent.appendingPathComponent("example")
            source = root.appendingPathComponent("new").appendingPathComponent("example")
            for (directory, text) in [(installed, "old"), (source, "new")] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try text.write(to: directory.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
            }
        }

        func remove() { try? FileManager.default.removeItem(at: root) }

        func text(of directory: URL) throws -> String {
            try String(contentsOf: directory.appendingPathComponent("main.js"), encoding: .utf8)
        }

        /// The working copies the installer leaves next to the plugin.
        func leftovers() throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: parent.path)
                .filter { $0.hasPrefix(".install-") || $0.hasPrefix(".replaced-") }
                .sorted()
        }
    }

    @Test func replacesThePluginAndLeavesNoWorkingCopies() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        try LiveFolderPluginInstaller.replace(installed: fixture.installed, with: fixture.source)

        #expect(try fixture.text(of: fixture.installed) == "new")
        #expect(try fixture.leftovers() == [])
        #expect(FileManager.default.fileExists(atPath: fixture.source.path))  // copied, not moved
    }

    @Test func keepsTheOldPluginWhenTheNewOneCannotBeMovedIn() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var calls = 0

        #expect(throws: (any Error).self) {
            try LiveFolderPluginInstaller.replace(installed: fixture.installed, with: fixture.source, move: { from, to in
                calls += 1
                if to == fixture.installed && from.lastPathComponent.hasPrefix(".install-") {
                    throw CocoaError(.fileWriteUnknown)
                }
                try FileManager.default.moveItem(at: from, to: to)
            })
        }

        #expect(calls == 3)  // the old one out, the new one failing in, the old one back
        #expect(try fixture.text(of: fixture.installed) == "old")
        #expect(try fixture.leftovers() == [])
    }

    @Test func keepsTheOldPluginWhenItCannotBeMovedOut() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(throws: (any Error).self) {
            try LiveFolderPluginInstaller.replace(installed: fixture.installed, with: fixture.source, move: { _, _ in
                throw CocoaError(.fileWriteUnknown)
            })
        }

        #expect(try fixture.text(of: fixture.installed) == "old")
        #expect(try fixture.leftovers() == [])
    }

    @Test func keepsTheOldPluginWhenTheSourceIsMissing() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }

        #expect(throws: (any Error).self) {
            try LiveFolderPluginInstaller.replace(installed: fixture.installed, with: fixture.source.appendingPathComponent("missing"))
        }

        #expect(try fixture.text(of: fixture.installed) == "old")
        #expect(try fixture.leftovers() == [])
    }

    @Test func leavesTheOldPluginInItsWorkingCopyWhenPuttingItBackFails() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        var calls = 0

        let thrown = #expect(throws: CocoaError.self) {
            try LiveFolderPluginInstaller.replace(installed: fixture.installed, with: fixture.source, move: { from, to in
                calls += 1
                if calls == 2 { throw CocoaError(.fileWriteUnknown) }  // the new version in
                if calls == 3 { throw CocoaError(.fileWriteNoPermission) }  // the old version back
                try FileManager.default.moveItem(at: from, to: to)
            })
        }

        #expect(calls == 3)
        #expect(thrown?.code == .fileWriteUnknown)  // the first error, not the put-back's
        let kept = try fixture.leftovers()
        #expect(kept.count == 1)
        #expect(kept.first?.hasPrefix(".replaced-") == true)
        if let name = kept.first {
            #expect(try fixture.text(of: fixture.parent.appendingPathComponent(name)) == "old")
        }
    }
}
