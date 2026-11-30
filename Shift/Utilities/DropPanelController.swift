// Utilities/DropPanelController.swift
// Shift
// Floating non-activating NSPanel and controller for menu bar & drag-to-drop workflows.

import SwiftUI
import AppKit
import Combine
import QuartzCore

// MARK: - DropPanel

final class DropPanel: NSPanel {

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovableByWindowBackground = true
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - DropPanelController

@MainActor
final class DropPanelController: NSObject, ObservableObject, NSWindowDelegate {

    enum PanelMode: Equatable {
        case hidden
        case drag
        case manual
        case firstLaunch
    }

    @Published private(set) var isVisible: Bool = false
    private(set) var mode: PanelMode = .hidden

    let panel: DropPanel
    private let hostingView: NSHostingView<AnyView>
    private weak var vm: DropViewModel?

    private var sizeCancellable: AnyCancellable?
    private var hideWorkItem: DispatchWorkItem?
    private var isProgrammaticFrameChange = false
    private var currentSize: CGSize

    private static let posKeyPrefix = "panelTopCenter_"

    init(viewModel: DropViewModel) {
        self.vm = viewModel
        self.currentSize = viewModel.targetWindowSize

        let initialRect = NSRect(origin: .zero, size: viewModel.targetWindowSize)
        self.panel = DropPanel(contentRect: initialRect)

        let root = AnyView(ContentView().environmentObject(viewModel))
        self.hostingView = NSHostingView(rootView: root)
        self.hostingView.wantsLayer = true
        self.hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.hostingView.autoresizingMask = [.width, .height]

        super.init()

        self.panel.contentView = self.hostingView
        self.panel.delegate = self
        viewModel.mainWindow = self.panel

        // Keep panel frame synced with DropViewModel.targetWindowSize
        self.sizeCancellable = viewModel.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, let vm = self.vm else { return }
                    self.resize(to: vm.targetWindowSize)
                }
            }
    }

    // MARK: - Show / Hide / Toggle

    func showForDrag(atCursor: Bool) {
        cancelScheduledHide()
        vm?.showFirstLaunchCaption = false
        vm?.isDragSessionCard = true
        vm?.showReleaseToDropHint = atCursor
        mode = .drag

        let size = vm?.targetWindowSize ?? currentSize
        currentSize = size

        let cursor = NSEvent.mouseLocation
        let screen = screen(containing: cursor)
        let origin = atCursor
            ? cursorOrigin(for: size, cursor: cursor, on: screen)
            : defaultOrigin(for: size, on: screen)

        showPanel(frame: NSRect(origin: origin, size: size))
    }

    func showManual() {
        cancelScheduledHide()
        vm?.showFirstLaunchCaption = false
        vm?.isDragSessionCard = false
        vm?.showReleaseToDropHint = false
        mode = .manual

        if isVisible {
            panel.orderFrontRegardless()
            return
        }

        let size = vm?.targetWindowSize ?? currentSize
        currentSize = size
        let screen = screen(containing: NSEvent.mouseLocation)
        let origin = defaultOrigin(for: size, on: screen)
        showPanel(frame: NSRect(origin: origin, size: size))
    }

    func toggleManual() {
        if isVisible && vm?.phase == .idle {
            hide()
        } else {
            showManual()
        }
    }

    func showFirstLaunchHint() {
        cancelScheduledHide()
        vm?.showFirstLaunchCaption = true
        vm?.isDragSessionCard = false
        vm?.showReleaseToDropHint = false
        mode = .firstLaunch

        let size = vm?.targetWindowSize ?? currentSize
        currentSize = size
        let screen = NSScreen.main ?? NSScreen.screens.first
        let origin: NSPoint
        if let vf = screen?.visibleFrame {
            origin = NSPoint(
                x: vf.midX - size.width / 2.0,
                y: vf.midY - size.height / 2.0
            )
        } else {
            origin = NSPoint(x: 400, y: 400)
        }

        showPanel(frame: NSRect(origin: origin, size: size))

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.mode == .firstLaunch, self.vm?.phase == .idle else { return }
            self.hide()
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: work)
    }

    func promoteDragToAcceptedDrop() {
        cancelScheduledHide()
        if mode == .drag || mode == .firstLaunch {
            mode = .manual
        }
    }

    func scheduleAutoHideAfterDragRelease(delay: TimeInterval = 0.4) {
        cancelScheduledHide()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.mode == .drag, self.vm?.phase == .idle else { return }
            self.hide()
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func jumpToCursor() {
        guard isVisible else { return }
        vm?.showReleaseToDropHint = true
        let size = panel.frame.size
        let cursor = NSEvent.mouseLocation
        let screen = screen(containing: cursor)
        let targetOrigin = cursorOrigin(for: size, cursor: cursor, on: screen)
        let targetFrame = NSRect(origin: targetOrigin, size: size)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        isProgrammaticFrameChange = true
        if reduceMotion {
            panel.setFrame(targetFrame, display: true)
            isProgrammaticFrameChange = false
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
            } completionHandler: { [weak self] in
                let weakSelf = self
                Task { @MainActor in
                    weakSelf?.isProgrammaticFrameChange = false
                }
            }
        }
    }

    func makeKeyForInput() {
        guard isVisible else { return }
        panel.makeKey()
    }

    func hide(animated: Bool = true) {
        cancelScheduledHide()
        mode = .hidden
        vm?.audioPlayer.stopAndRelease()
        vm?.showFirstLaunchCaption = false
        vm?.isDragSessionCard = false
        vm?.showReleaseToDropHint = false

        guard isVisible else {
            panel.orderOut(nil)
            return
        }

        isVisible = false
        vm?.isPanelVisible = false

        if !animated {
            panel.orderOut(nil)
            panel.alphaValue = 1.0
            return
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0.0
        } completionHandler: { [weak self] in
            let weakSelf = self
            Task { @MainActor in
                guard let weakSelf else { return }
                if !weakSelf.isVisible {
                    weakSelf.panel.orderOut(nil)
                    weakSelf.panel.alphaValue = 1.0
                }
            }
        }
    }

    // MARK: - Resizing (top-center anchored)

    func resize(to newSize: CGSize) {
        guard currentSize != newSize else { return }
        currentSize = newSize

        let oldFrame = panel.frame
        let screen = panel.screen ?? screen(containing: NSPoint(x: oldFrame.midX, y: oldFrame.midY))
        var targetOrigin = NSPoint(
            x: oldFrame.midX - newSize.width / 2.0,
            y: oldFrame.maxY - newSize.height
        )
        if let screen {
            targetOrigin = clamp(origin: targetOrigin, size: newSize, to: screen.visibleFrame)
        }
        let targetFrame = NSRect(origin: targetOrigin, size: newSize)

        let animate = isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        isProgrammaticFrameChange = true
        panel.setFrame(targetFrame, display: true, animate: animate)
        DispatchQueue.main.asyncAfter(deadline: .now() + (animate ? 0.35 : 0.02)) { [weak self] in
            self?.isProgrammaticFrameChange = false
        }
    }

    // MARK: - NSWindowDelegate (remember user-moved position per screen)

    func windowDidMove(_ notification: Notification) {
        guard isVisible, !isProgrammaticFrameChange, mode != .firstLaunch else { return }
        guard let screen = panel.screen ?? screen(containing: NSPoint(x: panel.frame.midX, y: panel.frame.midY)) else {
            return
        }
        let key = Self.posKeyPrefix + screenID(for: screen)
        let f = panel.frame
        UserDefaults.standard.set([Double(f.midX), Double(f.maxY)], forKey: key)
    }

    // MARK: - Private Helpers

    private func showPanel(frame: NSRect) {
        isProgrammaticFrameChange = true
        panel.setFrame(frame, display: true)
        isProgrammaticFrameChange = false

        let wasVisible = isVisible
        isVisible = true
        vm?.isPanelVisible = true

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !wasVisible {
            if reduceMotion {
                // No animation — show immediately at full opacity
                panel.alphaValue = 1.0
                panel.orderFrontRegardless()
            } else {
                panel.alphaValue = 0.0
                panel.orderFrontRegardless()

                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.20
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1.0
                } completionHandler: { [weak self] in
                    // Guarantee alpha is 1.0 even if the animation was cut short
                    self?.panel.alphaValue = 1.0
                }

                if let layer = hostingView.layer {
                    let bounds = hostingView.bounds
                    layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                    layer.position = CGPoint(x: bounds.midX, y: bounds.midY)

                    let spring = CASpringAnimation(keyPath: "transform.scale")
                    spring.fromValue = 0.92
                    spring.toValue = 1.0
                    spring.damping = 18
                    spring.stiffness = 280
                    spring.mass = 1.0
                    spring.duration = 0.24
                    layer.add(spring, forKey: "showScale")
                }
            }
        } else {
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
        }
    }

    private func cancelScheduledHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.contains(point) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func screenID(for screen: NSScreen) -> String {
        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return num.stringValue
        }
        return "main"
    }

    private func defaultOrigin(for size: CGSize, on screen: NSScreen?) -> NSPoint {
        guard let screen else { return NSPoint(x: 400, y: 400) }
        let vf = screen.visibleFrame

        let position = AppSettings.defaultCardPosition

        // "Remember last position" uses the saved top-centre per screen
        if position == .rememberLast {
            let key = Self.posKeyPrefix + screenID(for: screen)
            if let coords = UserDefaults.standard.array(forKey: key) as? [Double], coords.count == 2 {
                let origin = NSPoint(
                    x: CGFloat(coords[0]) - size.width / 2.0,
                    y: CGFloat(coords[1]) - size.height
                )
                return clamp(origin: origin, size: size, to: vf)
            }
        }

        let origin: NSPoint
        switch position {
        case .rightEdge, .rememberLast:
            origin = NSPoint(x: vf.maxX - size.width - 20, y: vf.midY - size.height / 2.0)
        case .leftEdge:
            origin = NSPoint(x: vf.minX + 20, y: vf.midY - size.height / 2.0)
        case .bottomCenter:
            origin = NSPoint(x: vf.midX - size.width / 2.0, y: vf.minY + 20)
        }
        return clamp(origin: origin, size: size, to: vf)
    }

    private func cursorOrigin(for size: CGSize, cursor: NSPoint, on screen: NSScreen?) -> NSPoint {
        let origin = NSPoint(
            x: cursor.x - size.width / 2.0,
            y: cursor.y - size.height / 2.0
        )
        guard let vf = screen?.visibleFrame else { return origin }
        return clamp(origin: origin, size: size, to: vf)
    }

    private func clamp(origin: NSPoint, size: CGSize, to visibleFrame: NSRect) -> NSPoint {
        let minX = visibleFrame.minX
        let maxX = max(minX, visibleFrame.maxX - size.width)
        let minY = visibleFrame.minY
        let maxY = max(minY, visibleFrame.maxY - size.height)
        return NSPoint(
            x: min(max(origin.x, minX), maxX),
            y: min(max(origin.y, minY), maxY)
        )
    }
}
