import Foundation
import Testing
@testable import DevDeck

/// Every theme must build and keep body text readable (WCAG AA, 4.5:1).
struct ThemeTests {
    private func luminance(_ hex: UInt32) -> Double {
        func ch(_ v: UInt32) -> Double {
            let c = Double(v & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * ch(hex >> 16) + 0.7152 * ch(hex >> 8) + 0.0722 * ch(hex)
    }
    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test func everyGeneratedThemeHasLightAndDarkSeeds() {
        for p in Palette.allCases where p != .standard && p != .dusk {
            #expect(ThemeSeed.seeds[p] != nil, "\(p) has no seed")
        }
    }

    @Test func textIsReadableOnPageAndSidebar() {
        for (p, s) in ThemeSeed.seeds {
            for (mode, seed) in [("light", s.light), ("dark", s.dark)] {
                #expect(contrast(seed.ink, seed.page) >= 4.5, "\(p) \(mode) ink on page")
                #expect(contrast(seed.ink, seed.side) >= 4.5, "\(p) \(mode) ink on sidebar")
            }
        }
    }

    @Test func railSidebarAndPaneAreDistinctAndReadable() {
        for p in ThemeSeed.seeds.keys {
            for dark in [false, true] {
                let t = ThemeTokens.of(p, dark: dark)
                #expect(Set([t.rail, t.side, t.page]).count == 3, "\(p) dark=\(dark): rail, sidebar and pane share a colour")
                #expect(contrast(t.ink, t.rail) >= 4.5, "\(p) dark=\(dark): ink on rail")
                #expect(contrast(t.ink, t.side) >= 4.5, "\(p) dark=\(dark): ink on sidebar")
                #expect(contrast(t.ink, t.page) >= 4.5, "\(p) dark=\(dark): ink on pane")
            }
        }
    }

    @Test func onlyPatternThemesHaveDecor() {
        #expect(Palette.allCases.filter { $0.decor != nil } == [.graffiti, .blueprint, .terminal, .confetti, .galaxy])
    }

    @Test func seededRandomRepeats() {
        var a = SeededRandom(5), b = SeededRandom(5)
        #expect((0..<10).map { _ in a.next() } == (0..<10).map { _ in b.next() })
    }
}
