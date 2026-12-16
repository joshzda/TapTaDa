import AppKit
import TapTaDaCore

/// Disk I/O is serialized and incoming scans are merged into the latest edited
/// layout on the main thread. A running scan can never revert a drag or rename.
final class LibraryController {
    private let io = DispatchQueue(label: "taptada.library", qos: .userInitiated)
    private let store: LayoutStorage
    private var indexRevision = 0
    private var watchers: [DispatchSourceFileSystemObject] = []
    private var delayedScan: DispatchWorkItem?
    private var lastScan: Date = .distantPast
    private(set) var library = Library()
    private(set) var index = SearchIndex(Library())
    private(set) var ready = false
    var changed: (() -> Void)?
    var layoutUpdated: (() -> Void)?
    var indexed: (() -> Void)?
    var errorHandler: ((Error) -> Void)?

    init(store: LayoutStorage = .standard) { self.store = store }

    func start() {
        if let saved = store.load() {
            apply(saved, save: false)
            refresh()
        } else {
            io.async { [self] in
                do {
                    let first = try store.initial()
                    DispatchQueue.main.async { self.apply(first, save: false) }
                } catch {
                    DispatchQueue.main.async { self.errorHandler?(error) }
                }
            }
        }
        for root in Catalog.roots {
            let descriptor = open(root.path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                eventMask: [.write, .rename, .delete], queue: .main)
            source.setEventHandler { [weak self] in self?.scheduleRefresh() }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            watchers.append(source)
        }
    }

    private func scheduleRefresh() {
        delayedScan?.cancel()
        let refresh = DispatchWorkItem { [weak self] in self?.refresh(force: true) }
        delayedScan = refresh
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: refresh)
    }

    func refresh(force: Bool = false, completion: (() -> Void)? = nil) {
        guard ready, force || Date().timeIntervalSince(lastScan) > 30 else { return }
        lastScan = Date()
        let known = library.applications
        io.async { [self] in
            let items = Catalog.scan(known: known)
            DispatchQueue.main.async {
                var next = self.library
                next.reconcile(items)
                if next != self.library { self.apply(next) }
                completion?()
            }
        }
    }

    func restoreOriginal() {
        guard let original = store.read(store.original) else { NSSound.beep(); return }
        apply(original)
        refresh(force: true)
    }

    func apply(_ layout: Library, save: Bool = true) {
        guard layout.valid else { errorHandler?(CocoaError(.fileReadCorruptFile)); return }
        // Moving icons only changes tie-breaking order. Reuse normalized
        // names and pinyin, even if the first full index is still in flight.
        let reindex = !ready || library.applications != layout.applications || library.hidden != layout.hidden
        if reindex {
            indexRevision += 1
            index = SearchIndex(layout, transliterate: false)
        } else {
            index.updateOrder(in: layout)
        }
        let sequence = indexRevision
        ready = true
        library = layout
        changed?()
        layoutUpdated?()
        io.async { [self] in
            if save {
                do { try store.save(layout) }
                catch { DispatchQueue.main.async { self.errorHandler?(error) } }
            }
            guard reindex else { return }
            let full = SearchIndex(layout)
            DispatchQueue.main.async {
                if sequence == self.indexRevision {
                    self.index = full
                    self.index.updateOrder(in: self.library)
                    self.indexed?()
                }
            }
        }
    }

    func flush() { io.sync {} }

    deinit { watchers.forEach { $0.cancel() } }
}
