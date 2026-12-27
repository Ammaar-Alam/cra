import CraCore
import Foundation
import Testing

/// ⌘T doesn't suggest an address that only sent the page on, nor one that answered with an error (#2928).
struct HistoryVisitsTests {
    private func entry(_ url: String, visits: Int, typed: Int? = nil) -> HistoryEntry {
        var e = HistoryEntry(url: url, title: "Page", lastVisit: Date(timeIntervalSince1970: 1_760_000_000), visitCount: visits)
        e.typedCount = typed
        return e
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/2928"), arguments: [
        (0, true), (200, true), (204, true), (304, true), (399, true), (400, false), (404, false), (503, false), (599, false),
    ])
    func anErrorIsNoVisit(status: Int, counts: Bool) {
        #expect(HistoryVisits.counts(statusCode: status) == counts)
    }

    /// The only visit takes the entry with it; other visits and a typed address stay, with everything else as it was.
    @Test(.bug("https://github.com/crabrowser/cra/issues/2928"))
    func aPageThatSentTheTabOnLosesThatVisit() {
        let hop = "https://www.google.com/url?q=https://github.com/crabrowser/cra"
        #expect(HistoryVisits.takingBackVisit(entry(hop, visits: 1)) == nil)
        #expect(HistoryVisits.takingBackVisit(entry(hop, visits: 0)) == nil)
        #expect(HistoryVisits.takingBackVisit(entry(hop, visits: 4)) == entry(hop, visits: 3))
        #expect(HistoryVisits.takingBackVisit(entry(hop, visits: 1, typed: 2)) == entry(hop, visits: 0, typed: 2))
    }

    /// A typed address that never was a page isn't listed; a site's own address is, and so is every visited page.
    @Test(.bug("https://github.com/crabrowser/cra/issues/2928"), arguments: [
        ("https://www.google.com/url?q=https://github.com/crabrowser/cra", 0, false),
        ("https://example.com/gone", 0, false),
        ("https://example.com/?next=%2Fhome", 0, false),
        ("https://youtu.be/", 0, true),
        ("https://youtu.be", 0, true),
        ("https://www.google.com/url?q=https://github.com/crabrowser/cra", 1, true),
        ("https://example.com/page", 3, true),
    ])
    func onlyPagesAreListed(url: String, visits: Int, listed: Bool) {
        #expect(entry(url, visits: visits, typed: 1).listsAsPage == listed)
    }
}
