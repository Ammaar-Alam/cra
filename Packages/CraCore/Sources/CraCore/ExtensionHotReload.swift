import Foundation

/// Persisted auto-reload configuration for local unpacked extensions (`extension-hot-reload.json`).
/// Kept separate from `settings.json` so local filesystem paths stay on this Mac and never sync.
public struct ExtensionHotReloadConfig: Codable, Equatable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
        /// A copy in Cra's Extensions/<folderName>, updated from `sourcePath` via atomic staging swap.
        case unpackedCopy(sourcePath: String, folderName: String)
        /// An extension loaded directly in place via chrome://extensions ("Load unpacked", location 4).
        case chromeUnpacked(sourcePath: String)

        public var sourcePath: String {
            switch self {
            case .unpackedCopy(let path, _), .chromeUnpacked(let path): return path
            }
        }

        public var isCommandLineCopy: Bool {
            if case .unpackedCopy = self { return true }
            return false
        }

        public var folderName: String? {
            if case .unpackedCopy(_, let folder) = self { return folder }
            return nil
        }
    }

    public struct Entry: Codable, Equatable, Sendable {
        public var enabled: Bool
        public var kind: Kind

        public init(enabled: Bool, kind: Kind) {
            self.enabled = enabled
            self.kind = kind
        }
    }

    public var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var hasEnabledTargets: Bool { entries.values.contains(where: \.enabled) }

    public func isEnabled(id: String) -> Bool { entries[id]?.enabled == true }

    public func entry(for id: String) -> Entry? { entries[id] }

    /// Records the original source folder of a copy added through Settings ▸ Extensions ▸ Add Unpacked Extension….
    /// Defaults to disabled so adding an extension starts no background watcher.
    @discardableResult
    public mutating func recordUnpackedCopy(id: String, folderName: String, sourcePath: String) -> Bool {
        let wasEnabled = entries[id]?.enabled ?? false
        let next = Entry(enabled: wasEnabled, kind: .unpackedCopy(sourcePath: sourcePath, folderName: folderName))
        guard entries[id] != next else { return false }
        entries[id] = next
        return true
    }

    /// Toggles auto-reload for `id`. Disabling a `.chromeUnpacked` entry drops it from the file because Chromium
    /// already persists its source path; disabling an `.unpackedCopy` keeps its recorded `sourcePath`.
    @discardableResult
    public mutating func setEnabled(_ enabled: Bool, id: String, kind: Kind) -> Bool {
        if !enabled, case .chromeUnpacked = kind {
            return entries.removeValue(forKey: id) != nil
        }
        let next = Entry(enabled: enabled, kind: kind)
        guard entries[id] != next else { return false }
        entries[id] = next
        return true
    }

    @discardableResult
    public mutating func remove(id: String) -> Bool {
        entries.removeValue(forKey: id) != nil
    }

    /// Drops entries whose extensions are no longer installed in any profile.
    @discardableResult
    public mutating func prune(keeping installedIDs: Set<String>) -> Bool {
        let before = entries.count
        entries = entries.filter { installedIDs.contains($0.key) }
        return entries.count != before
    }
}

/// Filters VCS, package-manager, and editor temporary paths out of recursive file-watch events and staging copies.
public enum HotReloadIgnorePolicy {
    private static let ignoredNames: Set<String> = [".git", "node_modules", ".DS_Store", "Thumbs.db"]
    private static let ignoredSuffixes = [".swp", ".swo", ".tmp", ".part", "~"]

    /// Whether a path relative to an extension root should be ignored.
    public static func shouldIgnore(relativePath: String) -> Bool {
        let trimmed = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return false }
        for component in trimmed.split(separator: "/") {
            let name = String(component)
            if name == ".." { return true }
            if ignoredNames.contains(name) { return true }
            if name.hasPrefix(".#") { return true }
            if ignoredSuffixes.contains(where: { name.hasSuffix($0) }) { return true }
        }
        return false
    }

    /// Whether an absolute filesystem event path under `root` should be ignored.
    public static func shouldIgnore(absolutePath: String, root: String) -> Bool {
        let normRoot = HotReloadSyncLimits.normalizedPath(root)
        let normPath = HotReloadSyncLimits.normalizedPath(absolutePath)
        if normPath == normRoot { return false }
        let prefix = normRoot == "/" ? "/" : normRoot + "/"
        guard normPath.hasPrefix(prefix) else { return true }
        return shouldIgnore(relativePath: String(normPath.dropFirst(prefix.count)))
    }
}

/// Fast pre-flight validation of `manifest.json` before invoking Chromium's installer or swapping a staged copy.
public enum ManifestSanityCheck {
    public enum Reason: Equatable, Sendable {
        case missingManifest
        case invalidJSON
        case unsupportedManifestVersion
        case missingName
        case missingVersion

        public var message: String {
            switch self {
            case .missingManifest: return L10n.tr("manifest.json is missing.")
            case .invalidJSON: return L10n.tr("manifest.json is not valid JSON.")
            case .unsupportedManifestVersion: return L10n.tr("manifest_version must be 2 or 3.")
            case .missingName: return L10n.tr("manifest.json has no name.")
            case .missingVersion: return L10n.tr("manifest.json has no version.")
            }
        }
    }

    public enum Outcome: Equatable, Sendable {
        case valid(name: String, version: String, manifestVersion: Int)
        case invalid(Reason)
    }

    public static func validate(data: Data) -> Outcome {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .invalid(.invalidJSON)
        }
        guard let versionNumber = object["manifest_version"] as? Int, versionNumber == 2 || versionNumber == 3 else {
            return .invalid(.unsupportedManifestVersion)
        }
        guard let name = object["name"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .invalid(.missingName)
        }
        guard let version = object["version"] as? String, !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .invalid(.missingVersion)
        }
        return .valid(name: name, version: version, manifestVersion: versionNumber)
    }

    public static func validate(folder: URL, fileManager: FileManager = .default) -> Outcome {
        let manifestURL = folder.appendingPathComponent("manifest.json")
        guard fileManager.fileExists(atPath: manifestURL.path), let data = try? Data(contentsOf: manifestURL) else {
            return .invalid(.missingManifest)
        }
        return validate(data: data)
    }
}

/// Current live auto-reload status shown on an extension row when enabled or errored.
public enum HotReloadStatus: Equatable, Sendable {
    case idle
    case watching
    case reloading
    case reloaded
    case failed(String)

    public var errorMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// Pure debounce and single-slot in-flight coalescing state machine for one watched extension.
/// Keeps rapid bundler bursts to one reload plus at most one trailing retry after an in-flight reload ends.
public struct HotReloadCoalescer: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case debouncing
        case reloading
        case reloadingWithPending
    }

    public enum Action: Equatable, Sendable {
        case none
        case scheduleDebounce
        case startReload
    }

    public static let defaultDebounceInterval: TimeInterval = 0.3

    public private(set) var phase: Phase = .idle

    public init(phase: Phase = .idle) {
        self.phase = phase
    }

    public mutating func eventReceived() -> Action {
        switch phase {
        case .idle, .debouncing:
            phase = .debouncing
            return .scheduleDebounce
        case .reloading, .reloadingWithPending:
            phase = .reloadingWithPending
            return .none
        }
    }

    public mutating func debounceFired() -> Action {
        guard phase == .debouncing else { return .none }
        phase = .reloading
        return .startReload
    }

    public mutating func reloadFinished() -> Action {
        switch phase {
        case .reloadingWithPending:
            phase = .debouncing
            return .scheduleDebounce
        case .reloading:
            phase = .idle
            return .none
        case .idle, .debouncing:
            return .none
        }
    }

    public mutating func reset() {
        phase = .idle
    }
}

/// Security and crash-recovery helpers for staging a Cra-managed unpacked copy.
public enum HotReloadSyncLimits {
    public static let maxFiles = 5_000
    public static let maxTotalBytes: UInt64 = 100 * 1024 * 1024
    public static let maxDepth = 64

    public enum Failure: Error, Equatable, Sendable {
        case sourceMissing
        case symlinkEscapesRoot(String)
        case symlinkLoop(String)
        case tooManyFiles(Int)
        case tooLarge(UInt64)

        public var message: String {
            switch self {
            case .sourceMissing: return L10n.tr("The source folder is no longer available.")
            case .symlinkEscapesRoot(let name): return L10n.tr("Symlink “\(name)” points outside the extension folder.")
            case .symlinkLoop(let name): return L10n.tr("Symlink “\(name)” forms a folder loop.")
            case .tooManyFiles: return L10n.tr("The extension folder has too many files to copy safely.")
            case .tooLarge: return L10n.tr("The extension folder is too large to copy safely.")
            }
        }
    }

    public static func normalizedPath(_ path: String) -> String {
        var result = URL(fileURLWithPath: path).standardizedFileURL.path
        while result.count > 1 && result.hasSuffix("/") { result.removeLast() }
        return result
    }

    /// True when `candidatePath` is `rootPath` or inside it (boundary-safe: `/tmp/ext2` is not inside `/tmp/ext`).
    public static func isWithinRoot(_ candidatePath: String, rootPath: String) -> Bool {
        let root = normalizedPath(rootPath)
        let candidate = normalizedPath(candidatePath)
        if candidate == root { return true }
        let prefix = root == "/" ? "/" : root + "/"
        return candidate.hasPrefix(prefix)
    }

    /// Copies `source` into `destination`, skipping ignored paths, rejecting symlinks whose targets escape
    /// `source`, and enforcing file count and total byte caps.
    public static func copyFiltered(from source: URL, to destination: URL,
                                    maxFiles: Int = maxFiles, maxTotalBytes: UInt64 = maxTotalBytes,
                                    fileManager: FileManager = .default) throws {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: source.path, isDirectory: &isDir), isDir.boolValue else {
            throw Failure.sourceMissing
        }
        let realRoot = normalizedPath(source.resolvingSymlinksInPath().path)
        try? fileManager.removeItem(at: destination)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        var fileCount = 0
        var totalBytes: UInt64 = 0

        func walk(currentSource: URL, currentDest: URL, relativePrefix: String,
                  visitedDirs: Set<String>, depth: Int) throws {
            let names = try fileManager.contentsOfDirectory(atPath: currentSource.path).sorted()
            for name in names {
                let relative = relativePrefix.isEmpty ? name : "\(relativePrefix)/\(name)"
                if HotReloadIgnorePolicy.shouldIgnore(relativePath: relative) { continue }
                let srcItem = currentSource.appendingPathComponent(name)
                let dstItem = currentDest.appendingPathComponent(name)
                let attrs = try fileManager.attributesOfItem(atPath: srcItem.path)
                let type = attrs[.type] as? FileAttributeType
                if type == .typeSymbolicLink {
                    let resolved = normalizedPath(srcItem.resolvingSymlinksInPath().path)
                    guard isWithinRoot(resolved, rootPath: realRoot) else {
                        throw Failure.symlinkEscapesRoot(relative)
                    }
                    var targetIsDir: ObjCBool = false
                    guard fileManager.fileExists(atPath: resolved, isDirectory: &targetIsDir) else {
                        throw Failure.symlinkEscapesRoot(relative)
                    }
                    if targetIsDir.boolValue {
                        guard depth < maxDepth, !visitedDirs.contains(resolved) else {
                            throw Failure.symlinkLoop(relative)
                        }
                        try fileManager.createDirectory(at: dstItem, withIntermediateDirectories: true)
                        try walk(currentSource: URL(fileURLWithPath: resolved, isDirectory: true),
                                 currentDest: dstItem, relativePrefix: relative,
                                 visitedDirs: visitedDirs.union([resolved]), depth: depth + 1)
                    } else {
                        try copyRegularFile(at: URL(fileURLWithPath: resolved), to: dstItem)
                    }
                } else if type == .typeDirectory {
                    let canonical = normalizedPath(srcItem.resolvingSymlinksInPath().path)
                    guard depth < maxDepth, !visitedDirs.contains(canonical) else {
                        throw Failure.symlinkLoop(relative)
                    }
                    try fileManager.createDirectory(at: dstItem, withIntermediateDirectories: true)
                    try walk(currentSource: srcItem, currentDest: dstItem, relativePrefix: relative,
                             visitedDirs: visitedDirs.union([canonical]), depth: depth + 1)
                } else if type == .typeRegular {
                    try copyRegularFile(at: srcItem, to: dstItem)
                }
            }
        }

        func copyRegularFile(at src: URL, to dst: URL) throws {
            fileCount += 1
            if fileCount > maxFiles { throw Failure.tooManyFiles(fileCount) }
            let attrs = try fileManager.attributesOfItem(atPath: src.path)
            let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
            totalBytes &+= size
            if totalBytes > maxTotalBytes { throw Failure.tooLarge(totalBytes) }
            try fileManager.copyItem(at: src, to: dst)
        }

        do {
            try walk(currentSource: source, currentDest: destination, relativePrefix: "",
                     visitedDirs: [realRoot], depth: 0)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    /// Restores any `.backup` folder in `stagingDir` whose active counterpart in `extensionsDir` went missing
    /// (for example if Cra crashed mid-swap), then removes leftover temporary staging/backup directories.
    @discardableResult
    public static func recoverStagingIfNeeded(extensionsDir: URL, stagingDir: URL,
                                              fileManager: FileManager = .default) -> [String] {
        guard let names = try? fileManager.contentsOfDirectory(atPath: stagingDir.path) else { return [] }
        var restored: [String] = []
        for name in names.sorted() {
            let item = stagingDir.appendingPathComponent(name)
            if name.hasSuffix(".backup") {
                let folderName = String(name.dropLast(".backup".count))
                let active = extensionsDir.appendingPathComponent(folderName, isDirectory: true)
                if !folderName.isEmpty, !fileManager.fileExists(atPath: active.path) {
                    try? fileManager.createDirectory(at: extensionsDir, withIntermediateDirectories: true)
                    if (try? fileManager.moveItem(at: item, to: active)) != nil {
                        restored.append(folderName)
                        continue
                    }
                }
                try? fileManager.removeItem(at: item)
            } else if name.hasSuffix(".staging") || name.hasSuffix(".failed") {
                try? fileManager.removeItem(at: item)
            }
        }
        return restored
    }
}
