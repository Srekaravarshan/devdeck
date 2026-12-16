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
        for p in Palette.allCases where p != .standard {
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


    @Test func photoColoursKeepTextAndAccentReadable() {
        // A bright yellow photo (Zenitsu-like) and a dark purple one.
        for c in [PhotoColors(average: 0xD8C050, vivid: 0xFFE040), PhotoColors(average: 0x201030, vivid: 0x9040FF)] {
            for p in Palette.allCases where p != .standard {
                let seeds = ThemeSeed.seeds[p]!
                for (seed, dark) in [(seeds.light, false), (seeds.dark, true)] {
                    let s = seed.tinted(by: c, dark: dark)
                    #expect(ThemeSeed.contrast(s.accent, s.page) >= 3, "\(p) accent")
                    #expect(ThemeSeed.contrast(s.ink, s.page) >= 4.5, "\(p) ink")
                }
            }
        }
    }
}
