// ShiftApp.swift
// Shift
// App entry point. Handles Dock drops, keyboard commands, and Settings window.

import SwiftUI
import AppKit

// MARK: - App Delegate (Dock icon drops)
final class ShiftAppDelegate: NSObject, NSApplicationDelegate {
    var dropViewModel: DropViewModel?

    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { @MainActor in
            self.dropViewModel?.handleDroppedURLs(urls)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        dropViewModel?.audioPlayer.stopAndRelease()
        dropViewModel?.endOutputFolderAccess()
    }
}

// MARK: - Main App
@main
struct ShiftApp: App {

    @NSApplicationDelegateAdaptor(ShiftAppDelegate.self) var appDelegate
    @StateObject private var vm = DropViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .onAppear {
                    appDelegate.dropViewModel = vm
                }
        }
        // hiddenTitleBar so SwiftUI doesn't fight our borderless style;
        // WindowAccessor then applies the full borderless configuration.
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            // Replace "New" with "Open File…"
            CommandGroup(replacing: .newItem) {
                Button("Open File…") {
                    vm.openBrowsePanel()
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            // Window management (no native traffic lights in borderless mode)
            CommandGroup(after: .windowArrangement) {
                Button("Close Window") {
                    NSApp.keyWindow?.close()
                }
                .keyboardShortcut("w", modifiers: .command)

                Button("Minimize") {
                    NSApp.keyWindow?.miniaturize(nil)
                }
                .keyboardShortcut("m", modifiers: .command)
            }
        }

        // Settings window (Cmd+,)
        Settings {
            SettingsView()
        }
    }
}
