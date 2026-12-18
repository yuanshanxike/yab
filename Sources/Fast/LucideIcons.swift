import AppKit

/// Lucide's icons (https://lucide.dev, ISC), the third kind of mark beside
/// emoji and the Icon tab's drawings: all of them, found by name and by
/// Lucide's own words for each (Resources/lucide.dat, packed by
/// Resources/lucide-pack.py from lucide-static). A space, a pinned tab and a
/// folder keep one as "lucide:<name>", which is plain letters: to sync it is
/// a symbol, and a device that draws only emoji shows its stand-in
/// (SpaceSymbols.emoji) and writes the mark back as it was.
enum LucideIcons {
    static let prefix = "lucide:"

    struct Icon {
        let name: String
        /// Lucide's tags, lowercased; the name's own parts are searched too.
        let words: [String]
        /// The elements inside the 24-point drawing (`svg`).
        let body: String
    }

    struct Catalog {
        var version = ""
        var icons: [Icon] = []
        var byName: [String: Int] = [:]
    }

    /// A Lucide mark, "lucide:<name>".
    static func isMark(_ mark: String) -> Bool { mark.hasPrefix(prefix) && mark.count > prefix.count }

    /// The icon's name in a mark, or a bare name as it is.
    static func name(_ mark: String) -> String { isMark(mark) ? String(mark.dropFirst(prefix.count)) : mark }

    static func mark(_ name: String) -> String { prefix + name }

    static var version: String { catalog.version }
    static var all: [Icon] { catalog.icons }

    static func icon(_ mark: String) -> Icon? {
        let catalog = self.catalog
        return catalog.byName[name(mark)].map { catalog.icons[$0] }
    }

    /// Its name as words: "shopping-bag" is "shopping bag".
    static func label(_ mark: String) -> String { name(mark).replacingOccurrences(of: "-", with: " ") }

    /// The whole drawing: Lucide's own frame, stroked 2 with round ends,
    /// black for a template the ink around it fills.
    static func svg(_ body: String) -> String {
        ##"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">"##
            + body + "</svg>"
    }

    @MainActor private static var made: [String: NSImage] = [:]

    /// An icon, by mark or bare name, as a 24-point template image.
    @MainActor static func art(_ mark: String) -> NSImage? {
        let name = self.name(mark)
        if let hit = made[name] { return hit }
        guard let icon = icon(name), let image = NSImage(data: Data(svg(icon.body).utf8)) else { return nil }
        image.isTemplate = true
        made[name] = image
        return image
    }

    /// The names the words find, best first: every word has to find the
    /// icon, by its name, a part of its name or one of its words. A whole
    /// name first, then names that start with the words, then a part of the
    /// name, then Lucide's words. No words, all of them by name.
    static func search(_ words: String) -> [String] {
        search(words, in: catalog.icons)
    }

    static func search(_ words: String, in icons: [Icon]) -> [String] {
        let typed = words.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let needles = typed.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init)
        guard !needles.isEmpty else { return icons.map(\.name) }
        let joined = needles.joined(separator: "-")
        var scored: [(score: Int, at: Int, name: String)] = []
        for (at, icon) in icons.enumerated() {
            let parts = icon.name.split(separator: "-").map(String.init)
            var total = 0
            var found = true
            for needle in needles {
                var best = 0
                if parts.contains(needle) { best = 4 }
                else if parts.contains(where: { $0.hasPrefix(needle) }) { best = 3 }
                else if icon.words.contains(needle) { best = 2 }
                else if icon.words.contains(where: { word in
                    word.hasPrefix(needle) || word.split(separator: " ").contains { $0.hasPrefix(needle) }
                }) { best = 1 }
                if best == 0 { found = false; break }
                total += best
            }
            guard found else { continue }
            if icon.name == joined { total += 100 }
            else if icon.name.hasPrefix(joined) { total += 50 }
            scored.append((total, at, icon.name))
        }
        // A tie goes to the shorter name, "shopping" before "shopping-cart".
        return scored.sorted {
            $0.score != $1.score ? $0.score > $1.score
                : $0.name.count != $1.name.count ? $0.name.count < $1.name.count : $0.at < $1.at
        }.map(\.name)
    }

    // MARK: the file

    private static let catalog: Catalog = {
        let repo = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let places = [Bundle.main.resourceURL?.appendingPathComponent("lucide.dat"), repo.appendingPathComponent("Resources/lucide.dat")]
        guard let file = places.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let packed = try? Data(contentsOf: file),
              let raw = try? (packed as NSData).decompressed(using: .zlib) as Data,
              let text = String(data: raw, encoding: .utf8)
        else { return Catalog() }
        return parse(text)
    }()

    /// lucide.dat unpacked: "#lucide <version>", then a line an icon of its
    /// name, its words "|" apart and its drawing, tab apart.
    static func parse(_ text: String) -> Catalog {
        var catalog = Catalog()
        for line in text.split(separator: "\n") {
            if line.hasPrefix("#lucide ") {
                catalog.version = String(line.dropFirst(8))
                continue
            }
            let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3, !fields[0].isEmpty, !fields[2].isEmpty else { continue }
            let name = String(fields[0])
            guard catalog.byName[name] == nil else { continue }
            catalog.byName[name] = catalog.icons.count
            catalog.icons.append(Icon(name: name, words: fields[1].split(separator: "|").map(String.init), body: String(fields[2])))
        }
        return catalog
    }
}
