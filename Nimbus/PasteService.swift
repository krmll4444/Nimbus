import AppKit
import ApplicationServices

enum PasteService {
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Path of the running app bundle (for “+” in Accessibility when the list is empty).
    static var runningAppURL: URL {
        Bundle.main.bundleURL
    }

    /// Asks macOS to register Nimbus for Accessibility and show the system prompt.
    /// Apps cannot flip the Accessibility toggle themselves — only the user can.
    /// Opening System Settings too early often cancels registration, so we wait.
    static func requestAccess() {
        // Accessory / LSUIElement apps often never show the AX dialog unless briefly `.regular`.
        let restoreAccessory = NSApp.activationPolicy() == .accessory
        if restoreAccessory {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)

        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)

        // Touch AX once so TCC associates this bundle path with Accessibility.
        _ = AXUIElementCreateSystemWide()

        // Give the system sheet time to register the app before we leave Nimbus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            if !isTrusted {
                openAccessibilitySettings()
                presentManualAddHelpIfNeeded()
            }
            if restoreAccessory {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    AppDockPolicy.preferAccessoryUnlessSettingsOpen()
                }
            }
        }
    }

    static func openAccessibilitySettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        ]

        for string in candidates {
            if let url = URL(string: string), NSWorkspace.shared.open(url) {
                return
            }
        }

        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
    }

    static func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([runningAppURL])
    }

    private static func presentManualAddHelpIfNeeded() {
        // Avoid stacking alerts if Settings / paste both call requestAccess.
        guard NSApp.modalWindow == nil else { return }

        let alert = NSAlert()
        alert.messageText = AppSettings.shared.t(.accessibilityMissingTitle)
        alert.informativeText = AppSettings.shared.t(.accessibilityMissingBody)
        alert.alertStyle = .informational
        alert.addButton(withTitle: AppSettings.shared.t(.revealInFinder))
        alert.addButton(withTitle: AppSettings.shared.t(.cancel))
        if alert.runModal() == .alertFirstButtonReturn {
            revealAppInFinder()
        }
    }

    /// Hides our UI, then synthesizes ⌘V into the previously frontmost app.
    static func pasteCommandV() {
        guard isTrusted else {
            requestAccess()
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let source = CGEventSource(stateID: .hidSystemState)

            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true) // V
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
            keyDown?.flags = .maskCommand
            keyUp?.flags = .maskCommand
            keyDown?.post(tap: .cghidEventTap)
            keyUp?.post(tap: .cghidEventTap)
        }
    }
}
