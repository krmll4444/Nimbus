import SwiftUI

/// Floating-panel host for shared history content (Dock / ⌘⇧V).
struct HistoryPanel: View {
    @ObservedObject var controller: ClipboardController

    var body: some View {
        HistoryView(controller: controller, chrome: .floating)
    }
}
