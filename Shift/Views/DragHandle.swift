// Views/DragHandle.swift
// Shift
// A transparent NSView whose mouseDownCanMoveWindow = true lets AppKit
// drag the window when the user presses on it.
//
// CRITICAL: do NOT set .allowsHitTesting(false) on the SwiftUI side —
// that prevents the view from receiving mouse events, defeating the whole point.
// Instead, the view is sized to cover only "empty" areas; interactive controls
// sit above it in the ZStack and naturally receive events first because they
// are hit-tested in reverse ZStack order (frontmost wins).

import SwiftUI
import AppKit

// MARK: - Underlying NSView

final class DragHandleNSView: NSView {

    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        print("[DragHandle] mouseDown — initiating window drag")
        window?.performDrag(with: event)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Do NOT override hitTest — we want normal hit testing so events arrive.
}

// MARK: - SwiftUI Wrapper

/// An invisible view that makes the window draggable wherever it is placed.
/// Do NOT apply .allowsHitTesting(false) to this view — it must receive events.
struct WindowDragHandle: NSViewRepresentable {

    func makeNSView(context: Context) -> DragHandleNSView {
        let v = DragHandleNSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.clear.cgColor
        return v    
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {}
}
