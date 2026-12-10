import AppKit
import SafariServices

// The container Safari needs around a web extension. Launching it registers (or updates) the extension with Safari;
// it prints whether Safari has it enabled and, when not, opens Safari's Extensions settings on it. Then it quits.
let extensionId = "net.devolutions.dpm.safaridev.extension"

SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: extensionId) { state, error in
    if let state, state.isEnabled {
        print("enabled")
        exit(0)
    }

    print(error.map { "state unknown: \($0)" } ?? "not enabled: opening Safari > Settings > Extensions")
    SFSafariApplication.showPreferencesForExtension(withIdentifier: extensionId) { error in
        if let error {
            print("showPreferencesForExtension: \(error)")
        }
        exit(0)
    }
}

RunLoop.main.run(until: Date(timeIntervalSinceNow: 15))
