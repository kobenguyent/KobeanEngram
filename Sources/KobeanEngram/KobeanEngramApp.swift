import AppKit
import KobeanEngramCore
import SwiftUI

final class KobeanEngramAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct KobeanEngramApp: App {
    @NSApplicationDelegateAdaptor(KobeanEngramAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup("KobeanEngram") {
            RootView()
                .environmentObject(appState)
                .frame(minWidth: 1020, minHeight: 680)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New AI Session") {
                    appState.createNewSession()
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    Task { await appState.checkForUpdates(userInitiated: true) }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
            }

            CommandMenu("Memory") {
                Button("Open Vault in Finder") {
                    appState.openVaultInFinder()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Reload Memory Index") {
                    appState.reloadVault()
                    appState.flashStatus("Reloaded Markdown vault & BM25 index")
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Distill Daily Logbooks into Topics") {
                    Task { await appState.distillRecentLogbooks() }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(appState.isDistilling)

                Button("Auto-Discover & Import Past AI History…") {
                    appState.selectedDestination = .importHistory
                    Task { await appState.runHistoricalAutoDiscovery() }
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Divider()

                Button("Export External CLI Bridge (ENGRAM_CONTEXT.md)") {
                    _ = appState.exportExternalBridge()
                }
            }
        }
    }
}
