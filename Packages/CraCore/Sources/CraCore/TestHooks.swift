import Foundation

/// The ways a test drives Cra from outside (`CRA_COMMAND_FILE`, the `scriptingURLs` default). They run scripts in any
/// page and DevTools commands with no question, so they work only in a Cra with a data folder of its own
/// (`CRA_DATA_DIR`), never on the folder that holds a person's tabs and sign-ins.
public enum TestHooks {
    /// `dataFolder` and `chromiumFolder` are what this Cra runs on. Neither may be the everyday folder, be inside it or
    /// hold it, whatever link or upper and lower case names it.
    public static func areAllowed(dataFolder: URL, chromiumFolder: URL, everydayFolder: URL) -> Bool {
        let everyday = parts(everydayFolder)
        return [dataFolder, chromiumFolder].allSatisfy { folder in
            let own = parts(folder)
            return !own.starts(with: everyday) && !everyday.starts(with: own)
        }
    }

    private static func parts(_ folder: URL) -> [String] {
        DataFolderPath.resolved(folder.standardizedFileURL).pathComponents.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    }
}
