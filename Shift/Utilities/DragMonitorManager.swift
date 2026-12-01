// Utilities/DragMonitorManager.swift
// Shift
// Global mouse drag detection, Option-at-cursor tracking, and Escape-to-dismiss monitors.

import Foundation
import AppKit
import Combine
import UniformTypeIdentifiers
import CoreGraphics
import os

private let dragMonitorLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app",
    category: "DragMonitor"
)

@MainActor
final class DragMonitorManager: ObservableObject {

    @Published var needsInputMonitoringNotice: Bool = false

    private weak var vm: DropViewModel?
    private weak var panelController: DropPanelController?

    private var globalMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var dragPollTimer: Timer?

    private var lastDragPasteboardChangeCount: Int = 0
    private var dragStartedInsideShift: Bool = false
    private var dragSessionActive: Bool = false
    private var dragTriggeredPanel: Bool = false
    private var dragDismissedThisDrag: Bool = false
    private var hasJumpedToCursorThisDrag: Bool = false
    private var optionWasDown: Bool = false
    private var escWasDown: Bool = false

    private static let requestedInputMonitoringKey = "hasRequestedInputMonitoring"

    // MARK: - Preferences

    private var showOnDrag: Bool         { AppSettings.showOnDrag }
    private var onlySupportedFiles: Bool { AppSettings.onlySupportedFiles }
    private var optionAtCursor: Bool     { AppSettings.optionAtCursor }
    private var escDismiss: Bool         { AppSettings.escDismiss }

    // MARK: - Start / Stop

    func start(viewModel: DropViewModel, panelController: DropPanelController) {
        stop()
        self.vm = viewModel
        self.panelController = panelController

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleGlobalMouseEvent(event)
            }
        }

        // Local key monitor handles Esc and Cmd+, when Shift's panel is key
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               event.charactersIgnoringModifiers == "," {
                SettingsWindowController.shared.show()
                return nil
            }
            guard event.keyCode == 53 else { return event }
            guard let self else { return event }
            if self.handleEscapePressed() {
                return nil
            }
            return event
        }

        if CGPreflightListenEventAccess() {
            installGlobalKeyMonitorIfNeeded()
        }

        dragMonitorLogger.notice("DragMonitorManager started. globalMouse=\(self.globalMouseMonitor != nil), showOnDrag=\(AppSettings.showOnDrag), onlySupported=\(AppSettings.onlySupportedFiles)")
    }

    func stop() {
        stopDragPollTimer()
        if let m = globalMouseMonitor {
            NSEvent.removeMonitor(m)
            globalMouseMonitor = nil
        }
        if let m = globalKeyMonitor {
            NSEvent.removeMonitor(m)
            globalKeyMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
        dragMonitorLogger.info("DragMonitorManager stopped and cleaned up all monitors.")
    }

    func refreshInputMonitoringStatus() {
        if CGPreflightListenEventAccess() {
            needsInputMonitoringNotice = false
            installGlobalKeyMonitorIfNeeded()
        }
    }

    // MARK: - Global Mouse Handling

    private func handleGlobalMouseEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            lastDragPasteboardChangeCount = NSPasteboard(name: .drag).changeCount
            let cursor = NSEvent.mouseLocation
            dragStartedInsideShift = NSApp.windows.contains { $0.isVisible && $0.frame.contains(cursor) }
            dragMonitorLogger.notice("leftMouseDown: pbChangeCount=\(self.lastDragPasteboardChangeCount), insideShift=\(self.dragStartedInsideShift)")
            dragSessionActive = false
            dragTriggeredPanel = false
            dragDismissedThisDrag = false
            hasJumpedToCursorThisDrag = false
            optionWasDown = event.modifierFlags.contains(.option)
            escWasDown = false
            startDragPollTimer()

        case .leftMouseDragged:
            guard showOnDrag, !dragStartedInsideShift, !dragDismissedThisDrag else { return }

            if !dragTriggeredPanel {
                tryTriggerDragPanelIfNeeded(isOptionDown: event.modifierFlags.contains(.option))
            } else if dragSessionActive {
                let isOptionDown = event.modifierFlags.contains(.option)
                if optionAtCursor && isOptionDown && !optionWasDown {
                    hasJumpedToCursorThisDrag = true
                    panelController?.jumpToCursor()
                }
                vm?.showReleaseToDropHint = isOptionDown || hasJumpedToCursorThisDrag
                optionWasDown = isOptionDown
            }

        case .leftMouseUp:
            stopDragPollTimer()
            let wasActive = dragSessionActive
            dragSessionActive = false
            dragTriggeredPanel = false
            dragDismissedThisDrag = false
            dragStartedInsideShift = false
            hasJumpedToCursorThisDrag = false
            optionWasDown = false
            escWasDown = false

            if wasActive {
                vm?.isDragSessionCard = false
                vm?.showReleaseToDropHint = false
                panelController?.scheduleAutoHideAfterDragRelease(delay: 0.4)
            }

        default:
            break
        }
    }

    // MARK: - Pasteboard File Inspection

    private func containsValidDraggedFile(in pasteboard: NSPasteboard) -> Bool {
        // 1. Check NSFilenamesPboardType first — Finder always provides real paths here,
        //    whereas .fileURL may contain a file:///.file/id=... reference URL whose
        //    pathExtension is a numeric inode rather than the real file extension.
        let filenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let paths = pasteboard.propertyList(forType: filenamesType) as? [String], !paths.isEmpty {
            if !onlySupportedFiles {
                return true
            }
            return paths.contains { path in
                let ext = (path as NSString).pathExtension
                let utType = UTType(filenameExtension: ext) ?? .data
                return FileCategory.classify(utType) != .unsupported
            }
        }

        // 2. Fallback to .fileURL objects
        guard let types = pasteboard.types, types.contains(.fileURL) else {
            return false
        }
        guard let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return false
        }

        if !onlySupportedFiles {
            return true
        }

        return urls.contains { (url: URL) -> Bool in
            // Resolve file:///.file/id=... reference URLs if possible
            let resolvedURL = (url as NSURL).filePathURL ?? url
            let ext = resolvedURL.pathExtension
            if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
                if FileCategory.classify(utType) != .unsupported {
                    return true
                }
            }
            if let contentType = try? resolvedURL.resourceValues(forKeys: [.contentTypeKey]).contentType {
                return FileCategory.classify(contentType) != .unsupported
            }
            // If sandbox prevented resolving a file reference URL, allow the card to appear
            // so the drop target can inspect the dropped item directly.
            return (url as NSURL).isFileReferenceURL()
        }
    }

    // MARK: - Escape Handling & 30 Hz Timer Fallback

    private func ensureInputMonitoringIfNeeded() {
        guard escDismiss else { return }
        if CGPreflightListenEventAccess() {
            needsInputMonitoringNotice = false
            installGlobalKeyMonitorIfNeeded()
            return
        }

        let alreadyRequested = UserDefaults.standard.bool(forKey: Self.requestedInputMonitoringKey)
        if !alreadyRequested {
            UserDefaults.standard.set(true, forKey: Self.requestedInputMonitoringKey)
            CGRequestListenEventAccess()
            needsInputMonitoringNotice = !CGPreflightListenEventAccess()
        } else {
            needsInputMonitoringNotice = true
        }
    }

    private func installGlobalKeyMonitorIfNeeded() {
        guard globalKeyMonitor == nil else { return }

        // Note: A global NSEvent monitor can observe Escape but cannot swallow it,
        // so the source app (e.g. Finder) will also cancel the drag; that is standard macOS behavior.
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            Task { @MainActor [weak self] in
                _ = self?.handleEscapePressed()
            }
        }
    }

    private func startDragPollTimer() {
        stopDragPollTimer()
        dragPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollDragModifiersAndEscape()
            }
        }
    }

    private func stopDragPollTimer() {
        dragPollTimer?.invalidate()
        dragPollTimer = nil
    }

    private func tryTriggerDragPanelIfNeeded(isOptionDown: Bool) {
        guard showOnDrag, !dragStartedInsideShift, !dragDismissedThisDrag, !dragTriggeredPanel else { return }
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != lastDragPasteboardChangeCount else { return }
        let isValid = containsValidDraggedFile(in: pb)
        dragMonitorLogger.notice("drag pasteboard changed: count=\(pb.changeCount), validFile=\(isValid)")
        print("[DragMonitor] drag pasteboard changed (count=\(pb.changeCount)), validFile=\(isValid)")
        guard isValid else { return }

        dragSessionActive = true
        dragTriggeredPanel = true
        optionWasDown = isOptionDown

        ensureInputMonitoringIfNeeded()

        let jumpToCursor = optionAtCursor && optionWasDown
        hasJumpedToCursorThisDrag = jumpToCursor
        panelController?.showForDrag(atCursor: jumpToCursor)
        if optionWasDown {
            vm?.showReleaseToDropHint = true
        }
    }

    private func pollDragModifiersAndEscape() {
        // Safety: if mouse button was released without us seeing .leftMouseUp, clean up.
        if (NSEvent.pressedMouseButtons & 1) == 0 {
            stopDragPollTimer()
            if dragSessionActive {
                dragSessionActive = false
                dragTriggeredPanel = false
                dragDismissedThisDrag = false
                dragStartedInsideShift = false
                hasJumpedToCursorThisDrag = false
                optionWasDown = false
                escWasDown = false
                vm?.isDragSessionCard = false
                vm?.showReleaseToDropHint = false
                panelController?.scheduleAutoHideAfterDragRelease(delay: 0.4)
            }
            return
        }

        if !dragTriggeredPanel {
            tryTriggerDragPanelIfNeeded(isOptionDown: NSEvent.modifierFlags.contains(.option))
            return
        }

        guard dragSessionActive, !dragDismissedThisDrag else { return }

        // Backup Option-key detection at 30 Hz
        let isOptionDown = NSEvent.modifierFlags.contains(.option)
        if optionAtCursor && isOptionDown && !optionWasDown {
            hasJumpedToCursorThisDrag = true
            panelController?.jumpToCursor()
        }
        vm?.showReleaseToDropHint = isOptionDown || hasJumpedToCursorThisDrag
        optionWasDown = isOptionDown

        // Fallback Escape polling when global key monitor is unavailable
        if escDismiss && globalKeyMonitor == nil {
            let isEscDown = CGEventSource.keyState(.combinedSessionState, key: 0x35)
            if isEscDown && !escWasDown {
                _ = handleEscapePressed()
            }
            escWasDown = isEscDown
        }
    }

    @discardableResult
    private func handleEscapePressed() -> Bool {
        guard escDismiss,
              let panelController,
              panelController.isVisible,
              let vm else {
            return false
        }

        if dragSessionActive && vm.phase == .idle {
            dragDismissedThisDrag = true
            panelController.hide()
            return true
        }

        if vm.phase == .idle {
            panelController.hide()
            return true
        }

        return false
    }
}
