import AppKit
import NimbusCore
import SwiftUI

@main
struct NimbusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var clipboard = ClipboardController()
    @ObservedObject private var settings = AppSettings.shared

    var body: some Scene {
        MenuBarExtra {
            HistoryView(controller: clipboard, chrome: .ribbon)
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.window)
        .commands {
            NimbusCommands(controller: clipboard, settings: settings)
        }

        Settings {
            SettingsView(settings: settings)
                .onAppear { AppDockPolicy.settingsDidOpen() }
                .onDisappear { AppDockPolicy.settingsDidClose() }
        }
    }
}

/// App menu items (visible when Nimbus is `.regular` — Settings / floating / Dock).
private struct NimbusCommands: Commands {
    @ObservedObject var controller: ClipboardController
    @ObservedObject var settings: AppSettings

    private var hasClearableItems: Bool {
        !controller.store.items.filter { !$0.isPinned }.isEmpty
    }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(settings.pauseCapture ? settings.t(.resumeCapture) : settings.t(.pauseCapture)) {
                controller.togglePause()
            }
            Divider()
            Button(settings.t(.clearHistory), role: .destructive) {
                controller.clearAll()
            }
            .disabled(!hasClearableItems)
            Divider()
            Button(settings.t(.showFloatingHistory)) {
                AppDockPolicy.preferAccessoryUnlessSettingsOpen()
                controller.showHistoryPanel()
            }
        }

        CommandGroup(replacing: .appSettings) {
            Button(settings.t(.settings)) {
                AppDockPolicy.requestOpenSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
        }

        CommandGroup(replacing: .appTermination) {
            Button(settings.t(.quit)) {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}

/// Template NN mark — system tints it from the menu bar appearance
/// (follows wallpaper brightness behind the bar, not only Light/Dark preference).
private struct MenuBarLabel: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            if let image = Self.templateImage {
                Image(nsImage: image)
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .accessibilityLabel("Nimbus")
            } else {
                Text("NN")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .accessibilityLabel("Nimbus")
            }
        }
        // Keep this mounted so first-launch / Dock reopen can use openSettings (not showSettingsWindow:).
        .onReceive(NotificationCenter.default.publisher(for: .nimbusOpenSettings)) { _ in
            openSettings()
        }
    }

    private static let templateImage: NSImage? = {
        guard let image = NSImage(named: "MenuBarIcon") else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        return image
    }()
}
