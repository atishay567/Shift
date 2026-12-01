// ShiftApp.swift
// Shift
// App Delegate and all AppKit-owned objects.
// Entry point is in main.swift — no @main here.
// No SwiftUI Scene system: all UI is owned by AppDelegate via NSStatusItem,
// DropPanelController, and SettingsWindowController.

import AppKit
import ServiceManagement
import os
import SwiftUI

private let appLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app",
    category: "ShiftApp"
)

// MARK: - App Delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    // Shared singletons owned by the delegate
    let vm = DropViewModel()
    private(set) lazy var panelController = DropPanelController(viewModel: vm)
    let dragMonitor = DragMonitorManager()

    // Strong reference to the status item so it is never deallocated
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!

    // Menu items updated in menuNeedsUpdate(_:)
    private var showOnDragItem: NSMenuItem!
    private var optionAtCursorItem: NSMenuItem!
    private var escDismissItem: NSMenuItem!
    private var enableEscItem: NSMenuItem!
    private var onlySupportedItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!

    private static let hasLaunchedBeforeKey = "hasLaunchedBefore"
    private static let didRestoreShowOnDragKey = "didRestoreShowOnDragDefaultV1"

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Must be .accessory: no Dock icon, no App Switcher entry.
        // Because we bypass SwiftUI's scene system entirely, nothing can
        // override this back to .regular or .prohibited.
        NSApp.setActivationPolicy(.accessory)

        // One-time recovery if an earlier build left showOnDrag=false in sandbox defaults
        if !UserDefaults.standard.bool(forKey: Self.didRestoreShowOnDragKey) {
            UserDefaults.standard.set(true, forKey: Self.didRestoreShowOnDragKey)
            UserDefaults.standard.set(true, forKey: SettingsKeys.showOnDrag)
        }

        // Wire ViewModel callbacks -> panel controller
        vm.onAcceptDrop = { [weak self] in
            self?.panelController.promoteDragToAcceptedDrop()
        }
        vm.onRequestHide = { [weak self] in
            self?.panelController.hide()
        }
        vm.onRequestKeyWindow = { [weak self] in
            self?.panelController.makeKeyForInput()
        }

        // Create and configure the AppKit menu bar status item
        setupStatusItem()

        // Start global drag + key monitoring
        dragMonitor.start(viewModel: vm, panelController: panelController)

        // Show first-launch hint on the very first run
        let hasLaunched = UserDefaults.standard.bool(forKey: Self.hasLaunchedBeforeKey)
        if !hasLaunched {
            UserDefaults.standard.set(true, forKey: Self.hasLaunchedBeforeKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.panelController.showFirstLaunchHint()
            }
        }

        appLogger.notice("AppDelegate: applicationDidFinishLaunching complete. showOnDrag=\(AppSettings.showOnDrag), onlySupported=\(AppSettings.onlySupportedFiles)")
        print("[Shift] applicationDidFinishLaunching — setup complete.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        dragMonitor.stop()
        vm.audioPlayer.stopAndRelease()
        vm.endOutputFolderAccess()
        appLogger.info("AppDelegate: applicationWillTerminate, cleaned up.")
    }

    // Handle files opened via Finder (Open With, etc.)
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        panelController.showManual()
        Task { @MainActor in
            vm.handleDroppedURLs(urls)
        }
    }

    // MARK: - Status Item & Menu Setup

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.isVisible = true

        let icon = makeMenuBarIcon()
        if let button = statusItem.button {
            button.image = icon
            button.imagePosition = .imageOnly
            button.toolTip = "Shift"
            button.target = self
            button.action = #selector(statusBarButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp, .otherMouseUp])
        }

        statusMenu = buildStatusMenu()

        let hasStatusItem = (statusItem != nil)
        let imgSize = statusItem.button?.image?.size ?? .zero
        appLogger.info("StatusItem initialized: exists=\(hasStatusItem), buttonImageSize=\(imgSize.width)x\(imgSize.height)")
        print("[Shift] StatusItem exists=\(hasStatusItem), buttonImageSize=\(imgSize.width)x\(imgSize.height)")

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, let item = self.statusItem else { return }
            let winFrame = item.button?.window?.frame ?? .zero
            print("[Shift] StatusItem after 1s: isVisible=\(item.isVisible), length=\(item.length), windowFrame=\(NSStringFromRect(winFrame))")
        }
    }

    private func buildStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let showItem = NSMenuItem(title: "Show Shift", action: #selector(toggleShowShift), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        menu.addItem(.separator())

        showOnDragItem = NSMenuItem(
            title: "Show drop card when dragging a file",
            action: #selector(toggleShowOnDrag),
            keyEquivalent: ""
        )
        showOnDragItem.target = self
        menu.addItem(showOnDragItem)

        optionAtCursorItem = NSMenuItem(
            title: "Option: show card at cursor",
            action: #selector(toggleOptionAtCursor),
            keyEquivalent: ""
        )
        optionAtCursorItem.target = self
        menu.addItem(optionAtCursorItem)

        escDismissItem = NSMenuItem(
            title: "Esc: dismiss card",
            action: #selector(toggleEscDismiss),
            keyEquivalent: ""
        )
        escDismissItem.target = self
        menu.addItem(escDismissItem)

        enableEscItem = NSMenuItem(
            title: "Enable Esc in System Settings…",
            action: #selector(openInputMonitoringSettings),
            keyEquivalent: ""
        )
        enableEscItem.target = self
        menu.addItem(enableEscItem)

        onlySupportedItem = NSMenuItem(
            title: "Only show for supported files",
            action: #selector(toggleOnlySupportedFiles),
            keyEquivalent: ""
        )
        onlySupportedItem.target = self
        menu.addItem(onlySupportedItem)

        menu.addItem(.separator())

        launchAtLoginItem = NSMenuItem(
            title: "Launch at login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        menu.addItem(.separator())

        let outputFolderItem = NSMenuItem(
            title: "Output folder…",
            action: #selector(chooseOutputFolder),
            keyEquivalent: ""
        )
        outputFolderItem.target = self
        menu.addItem(outputFolderItem)

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Shift",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        showOnDragItem.state = AppSettings.showOnDrag ? .on : .off
        optionAtCursorItem.state = AppSettings.optionAtCursor ? .on : .off
        escDismissItem.state = AppSettings.escDismiss ? .on : .off
        onlySupportedItem.state = AppSettings.onlySupportedFiles ? .on : .off

        dragMonitor.refreshInputMonitoringStatus()
        enableEscItem.isHidden = !dragMonitor.needsInputMonitoringNotice

        launchAtLoginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
    }

    func menuDidClose(_ menu: NSMenu) {
        // Clear menu so Option-click and middle-click continue to trigger statusBarButtonClicked
        statusItem.menu = nil
    }

    // MARK: - Status Item Actions

    @objc private func statusBarButtonClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isMiddleClick = event?.type == .otherMouseUp
        let isOptionClick = event?.modifierFlags.contains(.option) == true

        if isMiddleClick || isOptionClick {
            panelController.toggleManual()
            return
        }

        statusItem.menu = statusMenu
        statusItem.button?.performClick(nil)
    }

    @objc private func toggleShowShift() {
        panelController.toggleManual()
    }

    @objc private func toggleShowOnDrag() {
        UserDefaults.standard.set(!AppSettings.showOnDrag, forKey: SettingsKeys.showOnDrag)
    }

    @objc private func toggleOptionAtCursor() {
        UserDefaults.standard.set(!AppSettings.optionAtCursor, forKey: SettingsKeys.optionAtCursor)
    }

    @objc private func toggleEscDismiss() {
        UserDefaults.standard.set(!AppSettings.escDismiss, forKey: SettingsKeys.escDismiss)
        dragMonitor.refreshInputMonitoringStatus()
    }

    @objc private func toggleOnlySupportedFiles() {
        UserDefaults.standard.set(!AppSettings.onlySupportedFiles, forKey: SettingsKeys.onlySupportedFiles)
    }

    @objc private func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let currentlyEnabled = SMAppService.mainApp.status == .enabled
        do {
            if currentlyEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            appLogger.error("LaunchAtLogin toggle failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    @objc private func chooseOutputFolder() {
        OutputFolderManager.shared.promptForOutputFolder()
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Menu Bar Icon Drawing (NSBezierPath, 18x18 template)

    private func makeMenuBarIcon() -> NSImage {
        let targetSize = NSSize(width: 18, height: 18)

        let drawn = NSImage(size: targetSize, flipped: false) { rect in
            let size = min(rect.width, rect.height)
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius = size * 0.37
            let ringWidth = size * 0.125
            let chevronWidth = size * 0.13

            NSColor.black.setStroke()

            // Top arc (sweeps from ~22° counter-clockwise to ~198° in AppKit non-flipped coords)
            let topArc = NSBezierPath()
            topArc.lineWidth = ringWidth
            topArc.lineCapStyle = .round
            topArc.appendArc(withCenter: center, radius: radius, startAngle: 22, endAngle: 198, clockwise: false)
            topArc.stroke()

            // Bottom arc (sweeps from ~202° counter-clockwise to ~18°)
            let bottomArc = NSBezierPath()
            bottomArc.lineWidth = ringWidth
            bottomArc.lineCapStyle = .round
            bottomArc.appendArc(withCenter: center, radius: radius, startAngle: 202, endAngle: 18, clockwise: false)
            bottomArc.stroke()

            // Center right-pointing chevron (">") matching the Shift logo proportions
            let chevron = NSBezierPath()
            chevron.lineWidth = chevronWidth
            chevron.lineCapStyle = .round
            chevron.lineJoinStyle = .round
            let leftX = center.x - size * 0.075
            let tipX = center.x + size * 0.105
            let halfH = size * 0.165
            chevron.move(to: NSPoint(x: leftX, y: center.y + halfH))
            chevron.line(to: NSPoint(x: tipX, y: center.y))
            chevron.line(to: NSPoint(x: leftX, y: center.y - halfH))
            chevron.stroke()

            return true
        }

        // Safety fallback if drawn image is empty or zero-sized
        if drawn.size.width > 0, drawn.size.height > 0, !drawn.representations.isEmpty {
            drawn.isTemplate = true
            return drawn
        }

        let fallback = NSImage(
            systemSymbolName: "arrow.triangle.2.circlepath",
            accessibilityDescription: "Shift"
        ) ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }
}
