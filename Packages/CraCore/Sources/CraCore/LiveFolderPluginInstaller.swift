import Foundation

/// Swaps an installed live folder plugin's directory for a new version, and puts the old one back when the swap fails.
public enum LiveFolderPluginInstaller {
    /// Replaces the directory at `installed`, which must exist, with a copy of `source`. `installed` holds a complete
    /// version, the old one or the new one, whatever fails, unless putting the old version back fails too (see below).
    /// Working copies sit next to `installed` as `.install-<UUID>` (the new version
    /// before it is moved in) and `.replaced-<UUID>` (the old version while the swap runs).
    ///
    /// The steps: copy `source` to `.install-*`; move `installed` to `.replaced-*`; move `.install-*` to `installed`,
    /// or move `.replaced-*` back and throw the error when that fails; remove `.replaced-*`. When putting the old
    /// version back fails too, `.replaced-*` stays, as the only copy of it, and the first error is thrown.
    ///
    /// `move` does the three moves in that order, so a test can fail any of them.
    public static func replace(
        installed: URL,
        with source: URL,
        move: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }
    ) throws {
        let fileManager = FileManager.default
        let parent = installed.deletingLastPathComponent()
        let staged = parent.appendingPathComponent(".install-\(UUID().uuidString)")
        let replaced = parent.appendingPathComponent(".replaced-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: staged) }

        try fileManager.copyItem(at: source, to: staged)
        try move(installed, replaced)
        do {
            try move(staged, installed)
        } catch {
            // Only the first error is thrown. If the old version can't be put back, it stays in `replaced`.
            try? move(replaced, installed)
            throw error
        }
        // The new version is in place, so a leftover old copy that can't be removed is harmless.
        try? fileManager.removeItem(at: replaced)
    }
}
