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
//
// MainActor.assumeIsolated is required because:
//   • AppDelegate is @MainActor-isolated (init + NSApplicationDelegate conformance).
//   • Top-level main.swift code is nonisolated under Swift 6's strict concurrency.
//   • main.swift IS guaranteed to run on the main thread, so assumeIsolated is safe.

import AppKit

MainActor.assumeIsolated {
    // 1. Create the shared application object (must happen before setting the delegate).
    let app = NSApplication.shared

    // 2. Instantiate and attach our delegate BEFORE run().
    //    app.delegate holds a weak reference, so the delegate variable below
    //    stays alive for the program's lifetime because it is at module scope.
    let delegate = AppDelegate()
    app.delegate = delegate

    // 3. Run the event loop.  This call never returns.
    app.run()
}
