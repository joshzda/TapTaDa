import Foundation

public struct Application: Codable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var path: String
    public var modified: TimeInterval
    public var url: URL { URL(fileURLWithPath: path) }

    public init(id: String, name: String, path: String, modified: TimeInterval = 0) {
        self.id = id
        self.name = name
        self.path = path
        self.modified = modified
    }
}

public struct Folder: Codable, Equatable, Sendable {
    public var name: String
    public var pages: [[String]]
    public init(name: String, pages: [[String]]) {
        self.name = name
        self.pages = pages
    }
}

public struct Location: Equatable, Sendable {
    public var folder: String?
    public var page: Int
    public init(_ folder: String? = nil, _ page: Int = 0) {
        self.folder = folder
        self.page = page
    }
}

public struct GridSize: Codable, Equatable, Sendable {
    public static let columnRange = 5...10
    public static let rowRange = 4...7
    public static let standard = GridSize(columns: 7, rows: 5)
    public let columns: Int
    public let rows: Int
    public var capacity: Int { columns * rows }
    public var valid: Bool { Self.columnRange.contains(columns) && Self.rowRange.contains(rows) }

    public init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }

    public func paginate(_ ids: [String]) -> [[String]] {
        guard valid else { return Self.standard.paginate(ids) }
        return stride(from: 0, to: ids.count, by: capacity).map {
            Array(ids[$0..<min($0 + capacity, ids.count)])
        }
    }
}

/// A page boundary represents a deliberate user choice, even on a half-full page.
public struct Library: Codable, Equatable, Sendable {
    // Optional so the original, unversioned 7 x 5 snapshots remain readable.
    private var customGrid: GridSize?
    private var automaticBreaks: Set<String>?
    public var grid: GridSize { customGrid ?? .standard }
    public var pages: [[String]]
    public var folders: [String: Folder]
    public var applications: [String: Application]
    public var hidden: Set<String>
    public var excluded: Set<String>

    public init(pages: [[String]] = [], folders: [String: Folder] = [:],
                applications: [String: Application] = [:]) {
        self.pages = pages
        self.folders = folders
        self.applications = applications
        self.hidden = []
        self.excluded = []
    }

    public var visibleApps: [String] {
        pages.joined().flatMap { id in folders[id].map { Array($0.pages.joined()) } ?? [id] }
    }

    public func pages(in folder: String?) -> [[String]] {
        guard let folder else { return pages }
        return folders[folder]?.pages ?? []
    }

    public func title(_ id: String) -> String {
        applications[id]?.name ?? folders[id]?.name ?? ""
    }

    /// Preserve intentional page boundaries. A page split by a smaller grid is
    /// joined back to its parent when space allows, even across a relaunch.
    public mutating func resizeGrid(_ size: GridSize) {
        guard size.valid, size != grid else { return }
        let previous = automaticBreaks ?? []
        var next = Set<String>()
        func reflow(_ pages: [[String]]) -> [[String]] {
            var groups: [[String]] = []
            for page in pages {
                if let first = page.first, previous.contains(first), !groups.isEmpty {
                    groups[groups.count - 1] += page
                } else {
                    groups.append(page)
                }
            }
            return groups.flatMap { ids in
                let split = size.paginate(ids)
                next.formUnion(split.dropFirst().compactMap(\.first))
                return split
            }
        }
        pages = reflow(pages)
        for key in Array(folders.keys) {
            if let group = folders[key] { folders[key]?.pages = reflow(group.pages) }
        }
        automaticBreaks = next.isEmpty ? nil : next
        customGrid = size == .standard ? nil : size
    }

    public func location(of id: String) -> Location? {
        for (page, ids) in pages.enumerated() {
            if ids.contains(id) { return Location(nil, page) }
            for parent in ids {
                if let child = folders[parent]?.pages.firstIndex(where: { $0.contains(id) }) {
                    return Location(parent, child)
                }
            }
        }
        return nil
    }

    /// Insertions spill forward. Never backfill gaps on earlier pages.
    private static func insert(_ id: String, into pages: inout [[String]], page: Int, index: Int, capacity: Int) {
        var p = min(max(0, page), pages.count)
        if p == pages.count { pages.append([]) }
        pages[p].insert(id, at: min(max(0, index), pages[p].count))
        while pages[p].count > capacity {
            let displaced = pages[p].removeLast()
            p += 1
            if p == pages.count { pages.append([]) }
            pages[p].insert(displaced, at: 0)
        }
    }

    private mutating func detach(_ id: String, at source: Location) {
        if let parent = source.folder {
            folders[parent]?.pages[source.page].removeAll { $0 == id }
        } else {
            pages[source.page].removeAll { $0 == id }
        }
    }

    private mutating func compact() {
        for id in Array(folders.keys) {
            folders[id]?.pages.removeAll(where: \.isEmpty)
            if folders[id]?.pages.isEmpty == true {
                folders.removeValue(forKey: id)
                for index in pages.indices { pages[index].removeAll { $0 == id } }
            }
        }
        pages.removeAll(where: \.isEmpty)
        if var breaks = automaticBreaks {
            let boundaries = (pages + folders.values.flatMap(\.pages)).compactMap(\.first)
            breaks.formIntersection(boundaries)
            automaticBreaks = breaks.isEmpty ? nil : breaks
        }
    }

    /// Index refers to the destination after removing the dragged icon.
    public mutating func move(_ id: String, to destination: Location, index: Int) {
        guard let source = location(of: id) else { return }
        if let parent = destination.folder {
            guard folders[parent] != nil, applications[id] != nil else { return }
            detach(id, at: source)
            Self.insert(id, into: &folders[parent]!.pages, page: destination.page, index: index, capacity: grid.capacity)
        } else {
            detach(id, at: source)
            Self.insert(id, into: &pages, page: destination.page, index: index, capacity: grid.capacity)
        }
        compact()
    }

    @discardableResult
    public mutating func group(_ id: String, with target: String, name: String = "未命名文件夹") -> String? {
        guard id != target, applications[id] != nil, let from = location(of: id),
              let dest = location(of: target), dest.folder == nil else { return nil }
        if let folder = folders[target] {
            move(id, to: Location(target, max(0, folder.pages.count - 1)), index: .max)
            return target
        }
        let key = "folder-" + UUID().uuidString
        guard let slot = pages[dest.page].firstIndex(of: target) else { return nil }
        pages[dest.page][slot] = key
        folders[key] = Folder(name: name, pages: [[target, id]])
        detach(id, at: from)
        compact()
        return key
    }

    public mutating func rename(_ folder: String, _ newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { folders[folder]?.name = String(trimmed.prefix(80)) }
    }

    public mutating func hide(_ id: String) {
        guard applications[id] != nil, let at = location(of: id) else { return }
        detach(id, at: at)
        hidden.insert(id)
        compact()
    }

    public mutating func restoreHidden(_ item: String? = nil) {
        if let item {
            if hidden.remove(item) != nil, applications[item] != nil { append(item) }
            return
        }
        for id in hidden.sorted(by: { title($0).localizedStandardCompare(title($1)) == .orderedAscending }) {
            if applications[id] != nil { append(id) }
        }
        hidden.removeAll()
    }

    private mutating func append(_ id: String) {
        Self.insert(id, into: &pages, page: max(0, pages.count - 1), index: .max, capacity: grid.capacity)
    }

    /// Only the baseline scan excludes apps absent from the system's curated layout.
    /// New installs after the baseline are appended, including after an OS upgrade.
    public mutating func reconcile(_ installed: [Application], baseline: Bool = false) {
        let found = Set(installed.map(\.id))
        if baseline { excluded.formUnion(found.subtracting(applications.keys)) }
        excluded.formIntersection(found)
        for id in Array(applications.keys) where !found.contains(id) {
            if let source = location(of: id) { detach(id, at: source) }
            applications.removeValue(forKey: id)
            hidden.remove(id)
        }
        compact()
        for item in installed where !excluded.contains(item.id) {
            if var old = applications[item.id] {
                old.path = item.path
                old.modified = item.modified
                applications[item.id] = old
            } else {
                applications[item.id] = item
                append(item.id)
            }
        }
    }

    public var valid: Bool {
        let roots = Array(pages.joined())
        let ids = visibleApps
        let subpages = folders.values.flatMap(\.pages)
        return grid.valid && Set(roots).count == roots.count
            && Set(folders.keys).isSubset(of: roots)
            && Set(folders.keys).isDisjoint(with: applications.keys)
            && !folders.values.contains(where: { $0.pages.isEmpty })
            && (pages + subpages).allSatisfy { !$0.isEmpty && $0.count <= grid.capacity }
            && Set(ids).count == ids.count
            && Set(ids).isDisjoint(with: hidden)
            && Set(ids).union(hidden) == Set(applications.keys)
            && applications.allSatisfy { $0.key == $0.value.id && !$0.key.isEmpty }
    }
}
