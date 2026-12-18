import AppKit
import Testing
import SyncKit
@testable import Fast

// Lucide's icons, the picker's third kind (LucideIcons.swift): every one
// packed and drawn, found by name and by its words, kept as "lucide:<name>"
// through Spaces.read, a tab's or folder's mark and sync, and drawn as big
// as an emoji beside it (MarkSize).
@MainActor
struct LucideIconsTests {
    @Test func thePackedCatalogLoadsWithUniqueNames() throws {
        let all = LucideIcons.all
        #expect(all.count > 2000)
        #expect(!LucideIcons.version.isEmpty)
        #expect(Set(all.map(\.name)).count == all.count)
        #expect(all.map(\.name) == all.map(\.name).sorted())
        for name in ["star", "rocket", "shopping-bag", "house", "folder", "heart"] {
            #expect(LucideIcons.icon(name) != nil, "\(name)")
            #expect(LucideIcons.icon("lucide:" + name)?.name == name)
        }
        #expect(all.allSatisfy { !$0.body.isEmpty && !$0.body.contains("currentColor") })
    }

    @Test func everyIconParsesAsATemplate() throws {
        for icon in LucideIcons.all {
            let image = try #require(LucideIcons.art(icon.name), "\(icon.name)")
            #expect(image.isTemplate)
            #expect(image.size == NSSize(width: 24, height: 24))
        }
        #expect(LucideIcons.art("lucide:rocket") === LucideIcons.art("rocket"))
        #expect(LucideIcons.art("lucide:no-such-icon") == nil)
    }

    @Test func iconsDrawInkAtSidebarSize() throws {
        for name in ["star", "rocket", "circle-dot", "grip-vertical", "house"] {
            let image = try #require(LucideIcons.art(name))
            let small = NSImage(size: NSSize(width: 16, height: 16))
            small.lockFocus()
            image.draw(in: NSRect(x: 0, y: 0, width: 16, height: 16))
            small.unlockFocus()
            let pixels = try #require(small.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            let inked = (0..<pixels.pixelsHigh).contains { y in
                (0..<pixels.pixelsWide).contains { x in (pixels.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 }
            }
            #expect(inked, "\(name) must draw ink at 16 points")
        }
    }

    @Test func marksAreLettersAndNamesReadAsWords() {
        #expect(LucideIcons.isMark("lucide:star"))
        #expect(!LucideIcons.isMark("lucide:"))
        #expect(!LucideIcons.isMark("star.fill"))
        #expect(!LucideIcons.isMark("⭐️"))
        #expect(LucideIcons.mark("star") == "lucide:star")
        #expect(LucideIcons.name("lucide:shopping-bag") == "shopping-bag")
        #expect(LucideIcons.label("lucide:shopping-bag") == "shopping bag")
        // Plain letters: never taken for an emoji, a symbol to sync.
        #expect(!Spaces.isEmoji("lucide:star"))
        #expect(SpaceSymbols.isSymbol("lucide:star"))
    }

    @Test func searchFindsByNameFirstThenByWords() {
        #expect(LucideIcons.search("").count == LucideIcons.all.count)
        #expect(LucideIcons.search("star").first == "star")
        #expect(LucideIcons.search("Shopping Bag").first == "shopping-bag")
        #expect(LucideIcons.search("shopping-bag").first == "shopping-bag")
        #expect(LucideIcons.search("cart").contains("shopping-cart"))
        // Lucide's words: "favourite" is one of the star's.
        #expect(LucideIcons.search("favourite").contains("star"))
        #expect(LucideIcons.search("zzqx-nothing").isEmpty)
        // Every word has to find it.
        let both = LucideIcons.search("arrow up")
        #expect(!both.isEmpty)
        #expect(both.allSatisfy { name in
            let icon = LucideIcons.icon(name)!
            let all = name.split(separator: "-").map(String.init) + icon.words
            return ["arrow", "up"].allSatisfy { needle in all.contains { $0.hasPrefix(needle) || $0.split(separator: " ").contains { $0.hasPrefix(needle) } } }
        })
    }

    @Test func searchRanksAWholeNameOverAWord() {
        let icons = [
            LucideIcons.Icon(name: "bag", words: ["shopping"], body: "<path d=\"M0 0\"/>"),
            LucideIcons.Icon(name: "shopping-cart", words: [], body: "<path d=\"M0 0\"/>"),
            LucideIcons.Icon(name: "shopping", words: [], body: "<path d=\"M0 0\"/>"),
        ]
        #expect(LucideIcons.search("shopping", in: icons) == ["shopping", "shopping-cart", "bag"])
        #expect(LucideIcons.search("shop", in: icons) == ["shopping", "shopping-cart", "bag"])
        #expect(LucideIcons.search("", in: icons) == ["bag", "shopping-cart", "shopping"])
    }

    @Test func theFileFormatParses() {
        let text = "#lucide 9.9.9\nstar\tfavorite|rating\t<path d=\"M1 1\"/>\nbroken line\nstar\tagain\t<path/>\nempty\t\t<circle r=\"1\"/>"
        let catalog = LucideIcons.parse(text)
        #expect(catalog.version == "9.9.9")
        #expect(catalog.icons.map(\.name) == ["star", "empty"])
        #expect(catalog.icons.first?.words == ["favorite", "rating"])
        #expect(catalog.icons.last?.words == [])
        #expect(catalog.byName["empty"] == 1)
        #expect(LucideIcons.svg("<path/>").contains(##"stroke="#000""##))
        #expect(LucideIcons.svg("<path/>").contains(#"viewBox="0 0 24 24""#))
    }

    @Test func tabsAndFoldersKeepALucideMark() throws {
        let kept = try #require(CustomMarks.image("lucide:rocket"))
        #expect(kept.isTemplate)
        #expect(kept === LucideIcons.art("rocket"))
        #expect(CustomMarks.image("lucide:no-such-icon") == nil)
    }

    @Test func aDeviceThatDrawsOnlyEmojiKeepsTheMark() {
        let mark = "lucide:rocket"
        let shown = SpaceSymbols.emoji(mark)
        #expect(shown == "📁")
        #expect(SpaceSymbols.wire(shown: shown, synced: mark) == mark)
        #expect(SpaceSymbols.kept(incoming: shown, had: mark) == mark)
        // A deliberate pick there still wins.
        #expect(SpaceSymbols.kept(incoming: "🚀", had: mark) == "🚀")
    }

    @Test func readingSpacesKeepsALucideIconAndStillMendsOldSymbols() throws {
        try #require(Store.testing, "This writes spaces.json: Store's isolated test world only")
        let file = Store.file("spaces.json")
        let before = try? Data(contentsOf: file)
        defer {
            if let before { try? before.write(to: file, options: .atomic) } else { try? FileManager.default.removeItem(at: file) }
        }
        let lucide = Space(id: UUID(), name: "Lucide", icon: "lucide:rocket", ownSignIns: false)
        let old = Space(id: UUID(), name: "Old", icon: "globe", ownSignIns: false)
        Spaces.write([Space(id: Space.firstID, name: "Personal", icon: "🏠", ownSignIns: false), lucide, old])
        let read = Spaces.read()
        #expect(read.first { $0.id == lucide.id }?.icon == "lucide:rocket")
        #expect(read.first { $0.id == old.id }?.icon == "🌐")
    }

    @Test func iconsAreDrawnAsBigAsTheEmojiBesideThem() {
        let point: CGFloat = 13
        let emoji = point * MarkSize.emojiPerPoint * MarkSize.emojiInk
        for icon in ["lucide:rocket", "star.fill", "flag.fill"] {
            let side = MarkSize.side(for: icon, emojiPoint: point)
            // Its ink, not its square, matches the emoji's picture.
            #expect(abs(side * MarkSize.ink(icon) - emoji) <= 0.75, "\(icon)")
            // Bigger than the old frame, which was the point size less one.
            #expect(side > point - 1, "\(icon)")
        }
        #expect(MarkSize.ink("lucide:rocket") < MarkSize.ink("flag.fill"))
        #expect(MarkSize.emojiPerPoint >= 0.6 && MarkSize.emojiPerPoint <= 1.6)
        #expect(MarkSize.art("lucide:rocket") === LucideIcons.art("rocket"))
        #expect(MarkSize.art("star.fill") === SpaceIconArt.art("star.fill"))
        #expect(MarkSize.label("lucide:shopping-bag") == "shopping bag")
        #expect(MarkSize.label("flag.fill") == "flag")
    }

    @Test func emojiMeasureFallsBackWhenTheBoxIsNotAnEmojis() {
        #expect(MarkSize.perPoint(box: CGRect(x: 0, y: 0, width: 118, height: 110), advance: 125, at: 100) == 1.18)
        #expect(MarkSize.perPoint(box: .zero, advance: 125, at: 100) == 1.25)
        #expect(MarkSize.perPoint(box: .zero, advance: 0, at: 100) == 1)
        #expect(MarkSize.perPoint(box: CGRect(x: 0, y: 0, width: 400, height: 400), advance: 900, at: 100) == 1)
    }

    @Test func aMenuDrawsALucideIconInsideItsSide() throws {
        let picture = Spaces.picture(emoji: "lucide:rocket", side: 20)
        #expect(picture.isTemplate)
        #expect(picture.size.width <= 20)
        #expect(picture.size.width == min(20, MarkSize.side(for: "lucide:rocket", emojiPoint: 20 * 0.86)))
        #expect(LucideIcons.art("rocket")?.size == NSSize(width: 24, height: 24))
    }
}
