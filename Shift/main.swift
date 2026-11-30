// main.swift
// Shift
// True app entry point (top-level Swift executable file).
//
// Bypasses SwiftUI's @main / Scene lifecycle entirely so that:
//   • NSApp.setActivationPolicy(.accessory) can NEVER be overridden by SwiftUI.
//   • No SwiftUI Settings scene steals Cmd+, or creates hidden windows.
//   • No extra MenuBarExtra status item appears alongside our NSStatusItem.
//
// We set up NSApp manually: create the application, attach AppDelegate,
// and call run().  No nib, no @NSApplicationMain, no SwiftUI App protocol.

import AppKit

// 1. Create the shared application object.
let app = NSApplication.shared

// 2. Instantiate and attach our delegate BEFORE run() — this is the
//    correct order so applicationDidFinishLaunching fires properly.
let delegate = AppDelegate()
app.delegate = delegate

// 3. Run the event loop.  This call never returns.
app.run()
