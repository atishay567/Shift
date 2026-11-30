// ShiftApp.swift
// Shift
// App entry point: menu-bar agent mode.
// No Dock icon (LSUIElement = YES in build settings).
// A floating DropPanel shows on global drag or via the menu bar icon.

import SwiftUI
import AppKit
import ServiceManagement
import os

private let appLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app",
    category: "ShiftApp"
)

// MARK: - App Entry Point

@main
struct ShiftApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Menu bar icon (renders ShiftSymbol as a template image)
        MenuBarExtra {
            AppMenu()
                .environmentObject(appDelegate.vm)
                .environmentObject(appDelegate.dragMonitor)
                .environmentObject(appDelegate.panelController)
        } label: {
            MenuBarIconView()
        }
        .menuBarExtraStyle(.menu)

        // Settings window (Cmd+,) — hidden from Dock/switcher because LSUIElement = YES
        Settings {
            SettingsView()
        }
    }
}

// MARK: - Menu Bar Icon

/// Renders ShiftSymbol in monochrome so the OS can tint it for light/dark menu bars.
private struct MenuBarIconView: NSViewRepresentable {

    func makeNSView(context: Context) -> NSImageView {
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.image = Self.makeTemplateImage()
        return imageView
    }

    func updateNSView(_ nsView: NSImageView, context: Context) {}

    static func makeTemplateImage() -> NSImage {
        let size = CGSize(width: 18, height: 18)
        let symbolView = ShiftSymbol(isTemplateMonochrome: true)
            .frame(width: size.width, height: size.height)

        let renderer = ImageRenderer(content: symbolView)
        renderer.scale = 2.0
        renderer.proposedSize = .init(size)

        if let cgImage = renderer.cgImage {
            let img = NSImage(cgImage: cgImage, size: size)
            img.isTemplate = true
            return img
        }
        // Fallback to a system symbol
        return NSImage(
            systemSymbolName: "arrow.2.squarepath",
            accessibilityDescription: "Shift"
        ) ?? NSImage()
    }
}

// MARK: - App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate {

    // Shared singletons owned by the delegate
    let vm = DropViewModel()
    private(set) lazy var panelController = DropPanelController(viewModel: vm)
    let dragMonitor = DragMonitorManager()

    private static let hasLaunchedBeforeKey = "hasLaunchedBefore"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Belt-and-suspenders: also set via INFOPLIST_KEY_LSUIElement in build settings
        NSApp.setActivationPolicy(.accessory)

        // Wire ViewModel callbacks → panel controller
        vm.onAcceptDrop = { [weak self] in
            self?.panelController.promoteDragToAcceptedDrop()
        }
        vm.onRequestHide = { [weak self] in
            self?.panelController.hide()
        }
        vm.onRequestKeyWindow = { [weak self] in
            self?.panelController.makeKeyForInput()
        }

        // Start global drag + key monitoring
        dragMonitor.start(viewModel: vm, panelController: panelController)

        // Show first-launch hint on the very first run
        let hasLaunched = UserDefaults.standard.bool(forKey: Self.hasLaunchedBeforeKey)
        if !hasLaunched {
            UserDefaults.standard.set(true, forKey: Self.hasLaunchedBeforeKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.panelController.showFirstLaunchHint()
            }
        }

        appLogger.info("AppDelegate: applicationDidFinishLaunching complete.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        dragMonitor.stop()
        vm.audioPlayer.stopAndRelease()
        vm.endOutputFolderAccess()
        appLogger.info("AppDelegate: applicationWillTerminate, cleaned up.")
    }

    // Handle files opened via Finder (Drag to Dock, Open With, etc.)
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        panelController.showManual()
        Task { @MainActor in
            vm.handleDroppedURLs(urls)
        }
    }
}

// MARK: - App Menu (SwiftUI menu shown by MenuBarExtra)

struct AppMenu: View {

    @EnvironmentObject var vm: DropViewModel
    @EnvironmentObject var panelController: DropPanelController
    @EnvironmentObject var dragMonitor: DragMonitorManager

    @AppStorage("showOnDrag")        private var showOnDrag        = true
    @AppStorage("optionAtCursor")    private var optionAtCursor    = true
    @AppStorage("escDismiss")        private var escDismiss        = true
    @AppStorage("onlySupportedFiles") private var onlySupportedFiles = true

    var body: some View {
        // Primary action
        Button("Show Shift") {
            panelController.toggleManual()
        }

        Divider()

        // Drag-trigger preferences
        Toggle("Show drop card when dragging a file", isOn: $showOnDrag)
        Toggle("Option: show card at cursor", isOn: $optionAtCursor)

        Toggle("Esc: dismiss card", isOn: $escDismiss)
            .onChange(of: escDismiss) { _, _ in
                dragMonitor.refreshInputMonitoringStatus()
            }

        if dragMonitor.needsInputMonitoringNotice {
            Button("Enable Esc in System Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                    NSWorkspace.shared.open(url)
                }
            }
        }

        Toggle("Only show for supported files", isOn: $onlySupportedFiles)

        Divider()

        // Launch at login
        LaunchAtLoginToggle()

        Divider()

        // Output folder
        Button("Output Folder…") {
            OutputFolderManager.shared.promptForOutputFolder()
        }

        // Settings window
        Button("Settings…") {
            // Activate so the Settings window can come to front
            NSApp.activate(ignoringOtherApps: true)
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }

        Divider()

        Button("Quit Shift") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}

// MARK: - Launch at Login Toggle

private struct LaunchAtLoginToggle: View {

    @State private var isEnabled: Bool = false

    var body: some View {
        Toggle("Launch at Login", isOn: $isEnabled)
            .onAppear {
                isEnabled = SMAppService.mainApp.status == .enabled
            }
            .onChange(of: isEnabled) { _, newValue in
                do {
                    if newValue {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    // Revert on failure (e.g. sandboxing restriction)
                    isEnabled = !newValue
                    appLogger.error("LaunchAtLogin toggle failed: \(error.localizedDescription, privacy: .public)")
                }
            }
    }
}
