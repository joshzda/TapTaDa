import AppKit
import TapTaDaCore

if Bundle.main.bundleIdentifier == Catalog.selfID {
    LayoutStorage.migrateLegacyArchive()
    LauncherOptions.migrateSettings(into: .standard)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
// Start as an agent so a hidden Dock icon never flashes during login.
let options = LauncherOptions.shared
if !application.setActivationPolicy(options.showDockIcon ? .regular : .accessory) {
    options.showDockIcon = application.activationPolicy() == .regular
}
application.run()
