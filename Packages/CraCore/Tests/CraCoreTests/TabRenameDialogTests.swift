import CraCore
import Testing

struct TabRenameDialogTests {
    /// GitHub #1372: Rename… on a favorite did nothing, as its tile has no name field. Arc asks in its Rename Tab… card.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1372"))
    func aFavoriteIsRenamedInArcsDialog() {
        #expect(TabRenameDialog.asks(isFavorite: true))
        #expect(!TabRenameDialog.asks(isFavorite: false), "a row renames in place")
        #expect(TabRenameDialog.title == "Rename Tab…")
        #expect(TabRenameDialog.actions.map(\.title) == ["Rename", "Cancel"])
    }

    /// What Rename saves: a new name, trimmed; nothing for the name it opened on; the page's title again for an empty field.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1372"))
    func renameSavesOnlyANewName() {
        #expect(TabRenameDialog.outcome("  Mail  ", shown: "Inbox (3) - Gmail", hasOwnName: false) == .rename("Mail"))
        #expect(TabRenameDialog.outcome("Inbox (3) - Gmail", shown: "Inbox (3) - Gmail", hasOwnName: false) == .keep)
        #expect(TabRenameDialog.outcome("Mail", shown: "Mail", hasOwnName: true) == .keep)
        #expect(TabRenameDialog.outcome("  ", shown: "Mail", hasOwnName: true) == .rename(nil))
        #expect(TabRenameDialog.outcome("", shown: "Inbox", hasOwnName: false) == .keep)
    }

    /// GitHub #3127: a rename ended with nothing typed made a live title (a price) the tab's own name, and it stood still.
    /// The space around a page's title isn't something the user typed.
    @Test(.bug("https://github.com/crabrowser/cra/issues/3127"))
    func anUntouchedTitleIsNeverTheTabsOwnName() {
        for shown in ["BTCUSD 45,175 ▲ +0.4%", " BTCUSD 45,175 ▲ +0.4% "] {
            #expect(TabRenameDialog.outcome(shown, shown: shown, hasOwnName: false) == .keep)
        }
        #expect(TabRenameDialog.outcome("BTCUSD", shown: "BTCUSD 45,175 ▲ +0.4%", hasOwnName: false) == .rename("BTCUSD"))
    }
}
