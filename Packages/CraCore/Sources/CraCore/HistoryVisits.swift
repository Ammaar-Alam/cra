import Foundation

/// Which addresses Cra's own history (history.json) keeps as pages for ⌘T, as Chromium's does for the profile's (#2928).
/// A link opened from Gmail goes through https://www.google.com/url?q=…, which only sends the page on: ⌘T offered that
/// address beside the page it led to. The engine leaves such addresses out of its search (engine/chromium/cra/history.mm).
public enum HistoryVisits {
    /// Whether a load that ended with HTTP `statusCode` (0: no HTTP) is a visit. Chromium hides an address that answered
    /// with an error from the omnibox until it loads well (HistoryTabHelper::CreateHistoryAddPageArgs).
    public static func counts(statusCode: Int) -> Bool {
        !(400..<600).contains(statusCode)
    }
}
