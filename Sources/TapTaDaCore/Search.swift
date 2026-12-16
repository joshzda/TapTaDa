import Foundation

public struct SearchIndex: Sendable {
    private var order: [String]
    private let keysByID: [String: [String]]

    public init(_ library: Library, transliterate: Bool = true) {
        order = library.visibleApps
        var entries = [String: [String]]()
        for id in order {
            guard let app = library.applications[id] else { continue }
            let file = app.url.deletingPathExtension().lastPathComponent
            var keys = [Self.normalize(app.name), Self.normalize(file)]
            if transliterate && app.name.unicodeScalars.contains(where: { $0.properties.isIdeographic }),
               let latin = app.name.applyingTransform(.mandarinToLatin, reverse: false) {
                let initials = latin.split(separator: " ").compactMap(\.first)
                keys += [Self.normalize(latin), Self.normalize(String(initials))]
            }
            entries[id] = keys
        }
        keysByID = entries
    }

    /// Only for layouts with the same visible applications and metadata.
    public mutating func updateOrder(in library: Library) {
        order = library.visibleApps
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
        return folded.filter { !$0.isWhitespace && !"-_.".contains($0) }
    }

    public func matches(_ text: String) -> [String] {
        let query = Self.normalize(text)
        guard !query.isEmpty else { return [] }
        var hits: [(score: Int, rank: Int, id: String)] = []
        for (rank, id) in order.enumerated() {
            guard let keys = keysByID[id] else { continue }
            var score = Int.max
            for (n, key) in keys.enumerated() {
                if key == query { score = min(score, n) }
                else if key.hasPrefix(query) { score = min(score, 4 + n) }
                else if key.contains(query) { score = min(score, 8 + n) }
            }
            if score != Int.max { hits.append((score, rank, id)) }
        }
        hits.sort { ($0.score, $0.rank) < ($1.score, $1.rank) }
        return hits.map(\.id)
    }
}
