import AppKit
import SwiftUI

final class NoSnitchAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Stay out of the Dock when running purely in the menu bar; window still activates cleanly when opened.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct NoSnitchApp: App {
    @NSApplicationDelegateAdaptor(NoSnitchAppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(appState: appState)
        } label: {
            let activeCount = appState.visibleActiveSessions.count
            HStack(spacing: 3) {
                Image(systemName: activeCount > 0 ? "eye.trianglebadge.exclamationmark.fill" : "shield.lefthalf.filled")
                    .symbolRenderingMode(.hierarchical)
                if activeCount > 0 {
                    Text("\(activeCount)")
                        .font(.caption2.monospacedDigit())
                }
            }
            .onAppear {
                appState.startIfNeeded()
            }
        }
        .menuBarExtraStyle(.window)

        Window("No Snitch", id: "main") {
            MainWindowView(appState: appState)
        }
        .defaultSize(width: 980, height: 640)
    }
}
