import Foundation

extension HistoryVisits {
    /// `entry` once its last visit is taken back: the page's script sent the tab on in its place (location.replace), so
    /// the visit goes on to the next page, as Chromium's does (HistoryBackend::AddPage). nil when nothing is left of it.
    /// An address typed in the bar keeps its entry, for the completion of what was typed (TypedCompletion).
    public static func takingBackVisit(_ entry: HistoryEntry) -> HistoryEntry? {
        var e = entry
        e.visitCount = max(0, e.visitCount - 1)
        return e.visitCount == 0 && (e.typedCount ?? 0) == 0 ? nil : e
    }
}

extension HistoryEntry {
    /// Whether ⌘T lists this address among the visited pages. One typed in the bar has its entry before it loads; when it
    /// only sent the page on, or answered with an error, it never was a page. A site's own address stays: "youtu.be"
    /// typed again is wanted, wherever it leads.
    public var listsAsPage: Bool {
        if visitCount > 0 { return true }
        guard let c = URLComponents(string: url) else { return false }
        return (c.path.isEmpty || c.path == "/") && c.query == nil
    }
}
