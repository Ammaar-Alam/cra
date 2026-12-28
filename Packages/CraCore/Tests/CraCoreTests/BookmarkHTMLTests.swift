import CraCore
import Testing

struct BookmarkHTMLTests {
    @Test func whitespaceAndQuotesKeepTheFolderAndItsLinks() {
        let html = """
            <dt> <h3 personal_toolbar_folder = 'TRUE'>Bar</H3>
            <dl><p>
            <DT>
                <a title='1 > 0' data-href="other" HREF = 'https://example.com/a?x=1&amp;y=2'>One</a>
            <DT><A
                href = "https://example.com/b" ICON="icon">Two</A>
            </dl>
            """
        #expect(BookmarkHTML.entries(in: html) == [
            .folder("Bar", toolbar: true),
            .bookmark("One", url: "https://example.com/a?x=1&amp;y=2"),
            .bookmark("Two", url: "https://example.com/b"),
            .endFolder,
        ])
    }

    @Test func onlyTheNamedAttributeCounts() {
        let html = """
            <DT><H3 DATA-PERSONAL_TOOLBAR_FOLDER="true">Folder</H3>
            <DT><A DATA-HREF="other">No address</A>
            <DT><A TITLE='the HREF="wrong" one'>No address either</A>
            <DT><A HREF="right" DATA-HREF="other">Keep</A>
            """
        #expect(BookmarkHTML.entries(in: html) == [.folder("Folder", toolbar: false), .bookmark("Keep", url: "right")])
    }
}
