// Settings/SettingsWindowController.swift
// Shift
// Owns the single Settings NSWindow and ensures it appears in front even
// though Shift is an agent (menu-bar-only) app with no Dock icon.

import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {

    static let shared = SettingsWindowController()

    private var window: NSWindow?

    private override init() { super.init() }

    // MARK: - Public API

    /// Opens the Settings window, or brings it to front if already open.
    func show() {
        if let win = window, win.isVisible {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let win = makeWindow()
        self.window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        // Keep the window object alive (isReleasedWhenClosed = false) so we can
        // reuse it. Setting self.window = nil would force a full rebuild next time.
        // We intentionally do NOT quit the app or touch the drop panel here.
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Post a notification so SettingsView can refresh permission status.
        NotificationCenter.default.post(name: .settingsWindowDidBecomeKey, object: nil)
    }

    // MARK: - Private

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsRootView())
        hosting.sizingOptions = [.preferredContentSize]

        let win = NSWindow(contentViewController: hosting)
        win.title = "Shift Settings"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.level = .normal
        win.delegate = self

        win.center()
        return win
    }
}

extension Notification.Name {
    static let settingsWindowDidBecomeKey = Notification.Name("ShiftSettingsWindowDidBecomeKey")
}
