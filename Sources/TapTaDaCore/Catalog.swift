import Foundation

public enum Catalog {
    public static let selfID = "com.joshzda.taptada"
    public static let previousID = "local.taptada.launcher"
    public static let legacyID = "local.plano.launcher"
    static let launcherIDs: Set<String> = [selfID, previousID, legacyID]

    public static var roots: [URL] {
        [URL(fileURLWithPath: "/System/Applications"), URL(fileURLWithPath: "/Applications"),
         FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    }

    public static func timestamp(_ url: URL) -> TimeInterval {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?
            .timeIntervalSinceReferenceDate ?? 0
    }

    /// Reuse stable identifiers for updates, aliases, and apps outside the usual directories.
    public static func scan(known: [String: Application], roots: [URL] = roots) -> [Application] {
        let fm = FileManager.default
        var result = [String: Application]()
        var byPath = [String: String]()
        for var item in known.values where !launcherIDs.contains(item.id) && fm.fileExists(atPath: item.path) {
            item.modified = timestamp(item.url)
            result[item.id] = item
            byPath[item.path] = item.id
        }
        let blocked = launcherIDs.union(["com.apple.launchpad.launcher", "com.apple.apps.launcher"])
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        func collect(_ directory: URL, depth: Int) {
            guard let children = try? fm.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return }
            for url in children {
                if byPath[url.path] != nil { continue }
                let values = try? url.resourceValues(forKeys: keys)
                if url.pathExtension.lowercased() == "app" {
                    guard let bundle = Bundle(url: url), bundle.executableURL != nil else { continue }
                    let id = bundle.bundleIdentifier ?? url.path
                    guard result[id] == nil, !blocked.contains(id),
                          bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true else { continue }
                    let name = (fm.displayName(atPath: url.path) as NSString).deletingAppExtension
                    guard !name.lowercased().contains("uninstall"), !name.hasPrefix("卸载 ") else { continue }
                    result[id] = Application(id: id, name: name, path: url.path, modified: timestamp(url))
                } else if depth < 4, values?.isDirectory == true, values?.isPackage != true,
                          values?.isSymbolicLink != true {
                    collect(url, depth: depth + 1)
                }
            }
        }
        for root in roots { collect(root, depth: 0) }
        return result.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public static func fresh(_ installed: [Application]) -> Library {
        let preferred = [
            "AppStore", "Safari", "mail", "AddressBook", "iCal", "Reminders", "Notes",
            "FaceTime", "MobileSMS", "Maps", "findmy", "PhotoBooth", "Photos", "Music",
            "podcasts", "TV", "VoiceMemos", "iWork.Keynote", "iWork.Numbers", "iWork.Pages", "weather",
            "news", "stocks", "iBooksX", "clock", "calculator", "freeform", "Home",
            "siri.launcher", "ScreenContinuity", "Passwords", "systempreferences"
        ].map { "com.apple." + $0 }
        let apps = Dictionary(uniqueKeysWithValues: installed.map { ($0.id, $0) })
        var main = preferred.filter { apps[$0] != nil }
        let rest = installed.filter { !main.contains($0.id) }
        let utilities = rest.filter { $0.path.hasPrefix("/System/Applications/") }.map(\.id)
        var folders = [String: Folder]()
        if !utilities.isEmpty {
            main.append("folder-utilities")
            folders["folder-utilities"] = Folder(name: "其他", pages: GridSize.standard.paginate(utilities))
        }
        let remaining = rest.map(\.id).filter { !utilities.contains($0) }
        return Library(pages: GridSize.standard.paginate(main) + GridSize.standard.paginate(remaining),
                       folders: folders, applications: apps)
    }
}

private extension NSString {
    var deletingAppExtension: String { pathExtension.lowercased() == "app" ? deletingPathExtension : self as String }
}
