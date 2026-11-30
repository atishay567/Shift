// Utilities/WindowAccessor.swift
// Shift
// NSViewRepresentable that configures the real SwiftUI-created NSWindow
// and smoothly resizes it keeping the top-centre anchor fixed.

import SwiftUI
import AppKit

struct WindowAccessor: NSViewRepresentable {

    let targetSize: CGSize
    var onWindowReady: ((NSWindow) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        DispatchQueue.main.async {
            guard let window = view.window, !context.coordinator.hasConfigured else { return }
            context.coordinator.hasConfigured = true
            Self.configure(window: window, initialSize: targetSize)
            context.coordinator.lastSize = targetSize
            onWindowReady?(window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }

            if !context.coordinator.hasConfigured {
                context.coordinator.hasConfigured = true
                Self.configure(window: window, initialSize: targetSize)
                context.coordinator.lastSize = targetSize
                onWindowReady?(window)
                return
            }

            guard context.coordinator.lastSize != targetSize else { return }
            context.coordinator.lastSize = targetSize
            Self.resize(window: window, to: targetSize)
        }
    }

    // MARK: Configuration (runs once per window)

    static func configure(window: NSWindow, initialSize: CGSize) {
        // DropPanel is already fully configured by DropPanelController — skip.
        guard !(window is DropPanel) else { return }

        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask = [.titled, .fullSizeContentView, .closable, .miniaturizable]

        window.isMovableByWindowBackground = true
        window.hasShadow = false
        window.isOpaque = false
        window.backgroundColor = .clear

        // Hide native traffic lights (custom ones drawn in SwiftUI)
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true

        // Size & centre using frameRect(forContentRect:) so no extra titlebar height is added
        let targetFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: initialSize)).size
        var frame = window.frame
        frame.size = targetFrameSize
        window.setFrame(frame, display: true)
        window.center()
        window.invalidateShadow()
    }

    // MARK: Animated resize (keeps top-centre fixed)

    static func resize(window: NSWindow, to contentSize: CGSize) {
        // DropPanel resizing is managed by DropPanelController — skip.
        guard !(window is DropPanel) else { return }

        let targetFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: contentSize)).size
        let oldFrame = window.frame
        let newOrigin = NSPoint(
            x: oldFrame.midX - targetFrameSize.width / 2.0,
            y: oldFrame.maxY - targetFrameSize.height
        )
        let newFrame = NSRect(origin: newOrigin, size: targetFrameSize)
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        window.setFrame(newFrame, display: true, animate: animate)
        window.invalidateShadow()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            window.invalidateShadow()
        }
    }

    // MARK: Coordinator

    final class Coordinator {
        var hasConfigured = false
        var lastSize: CGSize = .zero
    }
}
