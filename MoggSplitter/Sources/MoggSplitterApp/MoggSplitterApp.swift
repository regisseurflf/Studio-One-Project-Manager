import AppKit
import SwiftUI

@main
struct MoggSplitterApp: App {
    init() {
        // Permet de lancer l'exécutable SwiftPM directement (`swift run`) avec fenêtre et menu.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("MoggSplitter") {
            ContentView()
                .frame(minWidth: 620, minHeight: 560)
        }
        .windowResizability(.contentMinSize)
    }
}
