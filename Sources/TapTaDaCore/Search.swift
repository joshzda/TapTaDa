import Foundation

public struct SearchIndex: Sendable {
    private struct Entry: Sendable {
        let id: String
        let keys: [String]
        let order: Int
    }
    private let entries: [Entry]
    public init(_ library: Library, transliterate: Bool = true) {
        entries = library.visibleApps.enumerated().compactMap { order, id in
            guard let app = library.applications[id] else { return nil }
            let file = app.url.deletingPathExtension().lastPathComponent
            var keys = [Self.normalize(app.name), Self.normalize(file)]
            if transliterate && app.name.unicodeScalars.contains(where: { $0.properties.isIdeographic }),
               let latin = app.name.applyingTransform(.mandarinToLatin, reverse: false) {
                let initials = latin.split(separator: " ").compactMap(\.first)
                keys += [Self.normalize(latin), Self.normalize(String(initials))]
            }
            return Entry(id: id, keys: keys, order: order)
        }
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
        return folded.filter { !$0.isWhitespace && !"-_.".contains($0) }
    }

    public func matches(_ text: String) -> [String] {
        let query = Self.normalize(text)
        guard !query.isEmpty else { return [] }
        var hits: [(score: Int, entry: Entry)] = []
        for entry in entries {
            var score = Int.max
            for (n, key) in entry.keys.enumerated() {
                if key == query { score = min(score, n) }
                else if key.hasPrefix(query) { score = min(score, 4 + n) }
                else if key.contains(query) { score = min(score, 8 + n) }
            }
            if score != Int.max { hits.append((score, entry)) }
        }
        hits.sort { ($0.score, $0.entry.order) < ($1.score, $1.entry.order) }
        return hits.map(\.entry.id)
    }
}
