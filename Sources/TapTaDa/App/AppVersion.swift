import Foundation

enum AppVersion {
    static let current = displayName(from: Bundle.main.infoDictionary)

    static func displayName(from info: [String: Any]?) -> String {
        guard let version = info?["CFBundleShortVersionString"] as? String,
              !version.isEmpty else { return "开发版" }
        guard let beta = info?["TapTaDaBeta"] as? Int, beta > 0 else { return version }
        return "\(version) beta \(beta)"
    }
}
