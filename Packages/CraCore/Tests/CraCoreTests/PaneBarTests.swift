import CraCore
import Testing

/// The bar over each page's card, as Arc 1.177 draws it in a split with the toolbar on (#1829).
struct PaneBarTests {
    /// giladgd's recording looked like Arc's pane bars were about 34 pt; measured in Arc 1.177 itself they are 32,
    /// the same as the bar over a page shown alone, and the developer bar stays taller.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1829"))
    func eachPaneBarIsArcs32Points() {
        #expect(PaneBar.height == 32)
        #expect(PaneBar.developerHeight == 40)
        #expect(PaneBar.developerHeight > PaneBar.height)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/685"))
    func spaceForADoubleClickBesideTheLastButton() {
        #expect(PaneBar.trailingInset(developer: false, inSplit: false, atWindowEdge: true) == 6)
        #expect(PaneBar.trailingInset(developer: false, inSplit: false, atWindowEdge: false) == 5)
        for edge in [true, false] {
            #expect(PaneBar.trailingInset(developer: false, inSplit: true, atWindowEdge: edge) == 5)
            #expect(PaneBar.trailingInset(developer: true, inSplit: false, atWindowEdge: edge) == 5.5)
        }
    }

    @Test func aSplitButtonGetsOnlyOneActionPerClickSequence() {
        var click = PaneBar.SplitButtonClick()
        func keeps(_ count: Int) -> Bool { click.keepsPress(clickCount: count) }

        #expect(!keeps(1))
        click.performed()
        #expect(keeps(2))
        #expect(keeps(3))
        // A fresh gesture gets through, including both clicks on Back or the empty toolbar.
        #expect(!keeps(1))
        #expect(!keeps(2))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/2711"))
    func onlyASplitPanesBarExcludesTitlebarWindowDrag() {
        #expect(PaneBar.excludesTitlebarWindowDrag(inSplit: true))
        #expect(!PaneBar.excludesTitlebarWindowDrag(inSplit: false))
    }
}
