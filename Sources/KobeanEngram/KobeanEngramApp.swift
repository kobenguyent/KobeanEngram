import AppKit
import KobeanEngramCore
import SwiftUI

@MainActor
final class KobeanEngramAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // End any open window-modal sheets (e.g. UpdateSheetView) so AppKit never vetoes Cmd+Q or update quits.
        for win in NSApp.windows {
            for sheet in win.sheets {
                win.endSheet(sheet, returnCode: .cancel)
                sheet.orderOut(nil)
            }
        }
        return .terminateNow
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
                .frame(minWidth: 1040, minHeight: 680)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1340, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New AI Session") {
                    appState.createNewSession()
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    appState.showUpdateSheet = true
                    Task { await appState.checkForUpdates(userInitiated: true) }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
            }

            CommandMenu("Navigate") {
                Button("AI Workspace") {
                    appState.selectedDestination = .chat
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Memory Logbook") {
                    appState.selectedDestination = .vault
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Import & Migrate") {
                    appState.selectedDestination = .importHistory
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("AI Providers") {
                    appState.selectedDestination = .providers
                }
                .keyboardShortcut("4", modifiers: .command)

                Button("Settings & Brain") {
                    appState.selectedDestination = .settings
                }
                .keyboardShortcut("5", modifiers: .command)

                Divider()

                Button("Toggle Recall Inspector") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        appState.showRecallInspector.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: .command)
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

                Divider()

                Button("Open Harness & LLM Config File…") {
                    appState.openConfigFileInEditor()
                }

                Button("Reload Harness & LLM Config File") {
                    appState.reloadExternalConfigFile()
                }
                .keyboardShortcut(",", modifiers: [.command, .shift])
            }
        }
    }
}
