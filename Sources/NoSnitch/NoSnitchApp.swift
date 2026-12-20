import AppKit
import NoSnitchCore
import SwiftUI

extension Notification.Name {
    static let noSnitchOpenMainWindow = Notification.Name("com.nosnitch.openMainWindow")
}

final class NoSnitchAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Stay out of the Dock when running as a menu bar utility; main audit window still activates cleanly.
        NSApp.setActivationPolicy(.accessory)

        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL)
        {
            NSApp.applicationIconImage = iconImage
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NotificationCenter.default.post(name: .noSnitchOpenMainWindow, object: nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

private struct MenuBarStatusLabel: View {
    var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @State private var didHandleInitialOpen = false

    var body: some View {
        let activeCategories = appState.activeDistinctSensorCategories
        let activeCount = appState.visibleActiveSessions.count

        HStack(spacing: 3) {
            if activeCategories.isEmpty {
                Image(systemName: "shield.lefthalf.filled")
                    .symbolRenderingMode(.hierarchical)
            } else {
                ForEach(activeCategories.prefix(2)) { category in
                    Image(systemName: category.sfSymbol)
                        .symbolRenderingMode(.hierarchical)
                }
                Text("\(activeCount)")
                    .font(.caption2.weight(.bold).monospacedDigit())
            }
        }
        .onAppear {
            appState.startIfNeeded()
            if !didHandleInitialOpen {
                didHandleInitialOpen = true
                if !CommandLine.arguments.contains("--background") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        openWindow(id: "main")
                        NSApplication.shared.activate(ignoringOtherApps: true)
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .noSnitchOpenMainWindow)) { _ in
            openWindow(id: "main")
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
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
            MenuBarStatusLabel(appState: appState)
        }
        .menuBarExtraStyle(.window)

        Window("No Snitch", id: "main") {
            MainWindowView(appState: appState)
        }
        .defaultSize(width: 1120, height: 720)
    }
}
