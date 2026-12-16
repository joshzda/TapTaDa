import Foundation
@testable import TapTaDaCore

func app(_ id: String, name: String? = nil, file: String? = nil) -> Application {
    Application(id: id, name: name ?? id, path: "/Applications/\(file ?? id).app")
}

func sample(_ count: Int = 40) -> Library {
    var library = Library()
    library.reconcile((0..<count).map { app("a\($0)") })
    return library
}

func scratch() throws -> LayoutStorage {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return LayoutStorage(directory: directory)
}
