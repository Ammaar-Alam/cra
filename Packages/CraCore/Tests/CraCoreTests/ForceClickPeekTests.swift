import CoreGraphics
import CraCore
import Testing

struct ForceClickPeekTests {
    static let link = "https://example.com/a"
    static let at = CGPoint(x: 100, y: 100)
    static let shift: UInt = 1 << 17, option: UInt = 1 << 19, command: UInt = 1 << 20, capsLock: UInt = 1 << 16

    static func answers(_ steps: [ForceClickPeek.Step]) -> [ForceClickPeek.Answer] {
        var click = ForceClickPeek()
        return steps.map { click.answer($0) }
    }

    @Test func aDeepPressOnALinkIsOneShiftClickAndTheFingersReleaseIsKept() {
        #expect(Self.answers([.press(link: Self.link, at: Self.at), .pressure, .deep(link: Self.link),
                              // The Look Up macOS sends for the same force click, before and after the click's release.
                              .deep(link: Self.link), .release, .deep(link: Self.link), .pressure,
                              .drag(to: CGPoint(x: 200, y: 100)), .release])
            == [.pass, .pass, .shiftClick, .keep, .pass, .keep, .keep, .keep, .keep])
    }

    @Test func theNextClickIsAnOrdinaryOne() {
        #expect(Self.answers([.press(link: Self.link, at: Self.at), .deep(link: Self.link), .release, .release,
                              .press(link: Self.link, at: Self.at), .pressure, .release]).suffix(3) == [.pass, .pass, .pass])
        // A release that never came (the window lost the mouse) doesn't hold on to the next press.
        #expect(Self.answers([.press(link: Self.link, at: Self.at), .deep(link: Self.link), .release,
                              .press(link: Self.link, at: Self.at), .release]).suffix(2) == [.pass, .pass])
    }

    @Test func aLightClickAndAForceClickOffALinkAreThePages() {
        #expect(Self.answers([.press(link: Self.link, at: Self.at), .pressure, .release]) == [.pass, .pass, .pass])
        #expect(Self.answers([.press(link: nil, at: Self.at), .deep(link: Self.link), .release]) == [.pass, .pass, .pass])
        #expect(Self.answers([.press(link: Self.link, at: Self.at), .deep(link: nil), .release]) == [.pass, .pass, .pass])
        // A three-finger tap's Look Up comes with no press.
        #expect(Self.answers([.deep(link: Self.link)]) == [.pass])
    }

    @Test func aDragThatTurnsDeepStaysADrag() {
        #expect(Self.answers([.press(link: Self.link, at: Self.at), .drag(to: CGPoint(x: 105, y: 100)), .deep(link: Self.link), .release])
            == [.pass, .pass, .pass, .pass])
        // A finger slips a little as it presses.
        #expect(Self.answers([.press(link: Self.link, at: Self.at), .drag(to: CGPoint(x: 104, y: 100)), .deep(link: Self.link)])
            == [.pass, .pass, .shiftClick])
    }

    @Test func onlyWhereAShiftClickPeeks() {
        func link(_ status: String = Self.link, _ modifiers: UInt = 0, _ surface: LinkPreview.Surface = .tab, on: Bool = true) -> String? {
            ForceClickPeek.link(status, modifiers: modifiers, surface: surface, peekOnShiftClick: on)
        }
        #expect(link() == Self.link)
        #expect(link(Self.link, Self.capsLock) == Self.link)
        #expect(link(Self.link, 0, .webKitFrame) == Self.link)
        #expect(link(on: false) == nil)
        #expect(link("") == nil)
        #expect(link("mailto:a@example.com") == nil)
        for keys in [Self.shift, Self.option, Self.command] { #expect(link(Self.link, keys) == nil) }
        for surface in [LinkPreview.Surface.peek, .littleWindow] { #expect(link(Self.link, 0, surface) == nil) }
    }
}
