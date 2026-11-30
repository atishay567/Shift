// Views/SettingsView.swift
// Shift
// Full settings window: General, Drop Card, Conversion, About tabs.
// Every control is backed by @AppStorage and immediately affects behavior.

import SwiftUI
import ServiceManagement
import CoreGraphics

// MARK: - Root container for the settings window

struct SettingsRootView: View {
    var body: some View {
        SettingsView()
            .frame(width: 460)
    }
}

// MARK: - Main SettingsView (tab host)

struct SettingsView: View {

    @State private var selectedTab: SettingsTab = .general

    enum SettingsTab: String, CaseIterable, Identifiable {
        case general    = "General"
        case dropCard   = "Drop Card"
        case conversion = "Conversion"
        case about      = "About"

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .general:    return "gearshape"
            case .dropCard:   return "arrow.down.to.line.compact"
            case .conversion: return "arrow.2.squarepath"
            case .about:      return "info.circle"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)

            DropCardSettingsTab()
                .tabItem { Label("Drop Card", systemImage: "arrow.down.to.line.compact") }
                .tag(SettingsTab.dropCard)

            ConversionSettingsTab()
                .tabItem { Label("Conversion", systemImage: "arrow.2.squarepath") }
                .tag(SettingsTab.conversion)

            AboutSettingsTab()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        .tint(Color(red: 0xEF / 255.0, green: 0xE6 / 255.0, blue: 0xD2 / 255.0))
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeInOut(duration: 0.2), value: selectedTab)
    }
}

// MARK: - General Tab

private struct GeneralSettingsTab: View {

    @AppStorage(SettingsKeys.playCompletionSound) private var playSound = true
    @AppStorage(SettingsKeys.hapticFeedback)      private var haptic    = true

    @State private var loginItemStatus: SMAppService.Status = SMAppService.mainApp.status
    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @State private var loginErrorMessage: String? = nil
    @State private var showLoginItemApprovalHint = false

    var body: some View {
        Form {
            // Launch at Login
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        setLaunchAtLogin(newValue)
                    }
                    .accessibilityLabel("Launch Shift automatically when you log in")

                if showLoginItemApprovalHint {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Approve Shift in System Settings › General › Login Items")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Open Login Items Settings…") {
                            if #available(macOS 13.0, *) {
                                SMAppService.openSystemSettingsLoginItems()
                            } else {
                                NSWorkspace.shared.open(
                                    URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.Extension")!
                                )
                            }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }

                if let err = loginErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Label("Login", systemImage: "person.crop.circle")
            }

            // Feedback
            Section {
                Toggle("Play a sound when conversion finishes", isOn: $playSound)
                    .accessibilityLabel("Play completion sound")

                Toggle("Haptic feedback on completion", isOn: $haptic)
                    .accessibilityLabel("Haptic feedback")
            } header: {
                Label("Feedback", systemImage: "speaker.wave.2")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .onAppear { refreshLoginStatus() }
        .onReceive(NotificationCenter.default.publisher(for: .settingsWindowDidBecomeKey)) { _ in
            refreshLoginStatus()
        }
    }

    private func refreshLoginStatus() {
        loginItemStatus = SMAppService.mainApp.status
        launchAtLogin = loginItemStatus == .enabled
        showLoginItemApprovalHint = loginItemStatus == .requiresApproval
        loginErrorMessage = nil
    }

    private func setLaunchAtLogin(_ enable: Bool) {
        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginErrorMessage = nil
        } catch {
            loginErrorMessage = error.localizedDescription
            launchAtLogin = !enable   // revert
        }
        loginItemStatus = SMAppService.mainApp.status
        showLoginItemApprovalHint = loginItemStatus == .requiresApproval
    }
}

// MARK: - Drop Card Tab

private struct DropCardSettingsTab: View {

    @AppStorage(SettingsKeys.showOnDrag)         private var showOnDrag        = true
    @AppStorage(SettingsKeys.onlySupportedFiles) private var onlySupported     = true
    @AppStorage(SettingsKeys.optionAtCursor)     private var optionAtCursor    = true
    @AppStorage(SettingsKeys.escDismiss)         private var escDismiss        = true
    @AppStorage(SettingsKeys.defaultCardPosition) private var positionRaw      = CardPosition.rightEdge.rawValue
    @AppStorage(SettingsKeys.autoCloseAfter)     private var autoCloseRaw      = AutoCloseDuration.never.rawValue

    @State private var inputMonitoringGranted = CGPreflightListenEventAccess()

    private var cardPosition: Binding<CardPosition> {
        Binding(
            get: { CardPosition(rawValue: positionRaw) ?? .rightEdge },
            set: { positionRaw = $0.rawValue }
        )
    }
    private var autoClose: Binding<AutoCloseDuration> {
        Binding(
            get: { AutoCloseDuration(rawValue: autoCloseRaw) ?? .never },
            set: { autoCloseRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            // Drag trigger
            Section {
                Toggle("Show drop card when I drag a file", isOn: $showOnDrag)
                    .accessibilityLabel("Show drop card when dragging")
                Toggle("Only for files Shift can convert", isOn: $onlySupported)
                    .accessibilityLabel("Only supported file types trigger the card")
            } header: {
                Label("Trigger", systemImage: "cursorarrow.and.square.on.square.dashed")
            }

            // Keyboard modifiers
            Section {
                Toggle("Hold Option to move the card to the cursor", isOn: $optionAtCursor)
                    .accessibilityLabel("Option key moves card to cursor")

                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Press Esc to dismiss the card", isOn: $escDismiss)
                        .accessibilityLabel("Escape key dismisses card")

                    HStack(spacing: 6) {
                        Image(systemName: inputMonitoringGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(inputMonitoringGranted ? .green : .orange)
                            .imageScale(.small)
                        Text("Permission: \(inputMonitoringGranted ? "Granted" : "Needed")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !inputMonitoringGranted {
                            Button("Open Input Monitoring…") {
                                NSWorkspace.shared.open(
                                    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
                                )
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }
                    }
                }
            } header: {
                Label("Shortcuts", systemImage: "keyboard")
            }

            // Position
            Section {
                Picker("Default position", selection: cardPosition) {
                    ForEach(CardPosition.allCases) { pos in
                        Text(pos.rawValue).tag(pos)
                    }
                }
                .accessibilityLabel("Default drop card position")
            } header: {
                Label("Position", systemImage: "rectangle.on.rectangle")
            }

            // Auto-close
            Section {
                Picker("Close the card after a conversion", selection: autoClose) {
                    ForEach(AutoCloseDuration.allCases) { dur in
                        Text(dur.rawValue).tag(dur)
                    }
                }
                .accessibilityLabel("Auto-close delay after conversion")
                if autoClose.wrappedValue != .never {
                    Text("Timer is cancelled if you interact with the card or start a new drop.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("Auto-close", systemImage: "timer")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .onAppear { inputMonitoringGranted = CGPreflightListenEventAccess() }
        .onReceive(NotificationCenter.default.publisher(for: .settingsWindowDidBecomeKey)) { _ in
            inputMonitoringGranted = CGPreflightListenEventAccess()
        }
    }
}

// MARK: - Conversion Tab

private struct ConversionSettingsTab: View {

    @ObservedObject private var folderManager = OutputFolderManager.shared

    @AppStorage(SettingsKeys.convertedSuffix)    private var convertedSuffix  = "-converted"
    @AppStorage(SettingsKeys.resizedSuffix)      private var resizedSuffix    = "-resized"
    @AppStorage(SettingsKeys.revealInFinder)     private var revealInFinder   = false
    @AppStorage(SettingsKeys.defaultImageQuality) private var imageQuality    = 0.9
    @AppStorage(SettingsKeys.stripMetadataDefault) private var stripMeta      = false
    @AppStorage(SettingsKeys.audioDefaultKbps)   private var audioKbps        = 192
    @AppStorage(SettingsKeys.pdfCompression)     private var pdfCompressionRaw = PDFCompression.balanced.rawValue

    // Local validation state
    @State private var convertedEdit  = ""
    @State private var resizedEdit    = ""
    @State private var convertedError = false
    @State private var resizedError   = false

    private let validKbps = [128, 192, 256, 320]

    private var pdfCompressionBinding: Binding<PDFCompression> {
        Binding(
            get: { PDFCompression(rawValue: pdfCompressionRaw) ?? .balanced },
            set: { pdfCompressionRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            // Output folder
            Section {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let path = folderManager.savedFolderPath {
                            Text(path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("Not set — will ask on first conversion")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Change…") {
                        folderManager.promptForOutputFolder()
                    }
                    .accessibilityLabel("Change output folder")
                    if folderManager.savedFolderPath != nil {
                        Button("Show in Finder") {
                            if let path = folderManager.savedFolderPath {
                                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
                            }
                        }
                        .accessibilityLabel("Reveal output folder in Finder")
                    }
                }
            } header: {
                Label("Output Folder", systemImage: "folder")
            }

            // File names
            Section {
                HStack {
                    Text("Converted files end with")
                    Spacer()
                    TextField("-converted", text: $convertedEdit)
                        .frame(width: 120)
                        .multilineTextAlignment(.trailing)
                        .onSubmit { commitConvertedSuffix() }
                        .onChange(of: convertedEdit) { _, _ in convertedError = false }
                        .foregroundStyle(convertedError ? .red : .primary)
                        .accessibilityLabel("Converted file name suffix")
                }
                if convertedError {
                    Text("Cannot contain / or : and must be ≤ 20 characters")
                        .font(.caption).foregroundStyle(.red)
                }

                HStack {
                    Text("Resized files end with")
                    Spacer()
                    TextField("-resized", text: $resizedEdit)
                        .frame(width: 120)
                        .multilineTextAlignment(.trailing)
                        .onSubmit { commitResizedSuffix() }
                        .onChange(of: resizedEdit) { _, _ in resizedError = false }
                        .foregroundStyle(resizedError ? .red : .primary)
                        .accessibilityLabel("Resized file name suffix")
                }
                if resizedError {
                    Text("Cannot contain / or : and must be ≤ 20 characters")
                        .font(.caption).foregroundStyle(.red)
                }
            } header: {
                Label("File Names", systemImage: "textformat")
            }

            // Post-convert
            Section {
                Toggle("Reveal the file in Finder automatically", isOn: $revealInFinder)
                    .accessibilityLabel("Reveal in Finder after conversion")
            } header: {
                Label("After Converting", systemImage: "checkmark.circle")
            }

            // Images
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Default quality")
                        Spacer()
                        Text("\(Int((imageQuality * 100).rounded()))%")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $imageQuality, in: 0.6...1.0, step: 0.05)
                        .accessibilityLabel("Default image quality")
                }
                Text("Used for JPEG, HEIC, and WebP when no target size is set.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Remove location and camera info (metadata)", isOn: $stripMeta)
                    .accessibilityLabel("Strip metadata by default")
            } header: {
                Label("Images", systemImage: "photo")
            }

            // Audio
            Section {
                Picker("Default AAC/M4A quality", selection: Binding(
                    get: { audioKbps },
                    set: { audioKbps = $0 }
                )) {
                    ForEach(validKbps, id: \.self) { kbps in
                        Text("\(kbps) kbps").tag(kbps)
                    }
                }
                .accessibilityLabel("Default audio bitrate")
                Text("Used for M4A conversions when no target size is set.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Label("Audio", systemImage: "waveform")
            }

            // PDF
            Section {
                Picker("Compression", selection: pdfCompressionBinding) {
                    ForEach(PDFCompression.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .accessibilityLabel("PDF compression mode")
                if pdfCompressionBinding.wrappedValue == .maximum {
                    Text("Text won't be selectable in the output file.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Label("PDF", systemImage: "doc.richtext")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .onAppear {
            // Seed text fields with stored values
            convertedEdit = AppSettings.convertedSuffix
            resizedEdit   = AppSettings.resizedSuffix
        }
        .onChange(of: convertedSuffix) { _, newValue in
            if convertedEdit != newValue { convertedEdit = newValue }
        }
        .onChange(of: resizedSuffix) { _, newValue in
            if resizedEdit != newValue { resizedEdit = newValue }
        }
        .onDisappear {
            commitConvertedSuffix()
            commitResizedSuffix()
        }
    }

    // MARK: Suffix Validation

    private static let invalidChars = CharacterSet(charactersIn: "/:")

    private func isValidSuffix(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 20 else { return false }
        return trimmed.rangeOfCharacter(from: Self.invalidChars) == nil
    }

    private func commitConvertedSuffix() {
        let trimmed = convertedEdit.trimmingCharacters(in: .whitespaces)
        if isValidSuffix(trimmed) {
            convertedSuffix = trimmed
            convertedError = false
        } else if trimmed.isEmpty {
            convertedSuffix = "-converted"
            convertedEdit = "-converted"
            convertedError = false
        } else {
            convertedError = true
        }
    }

    private func commitResizedSuffix() {
        let trimmed = resizedEdit.trimmingCharacters(in: .whitespaces)
        if isValidSuffix(trimmed) {
            resizedSuffix = trimmed
            resizedError = false
        } else if trimmed.isEmpty {
            resizedSuffix = "-resized"
            resizedEdit = "-resized"
            resizedError = false
        } else {
            resizedError = true
        }
    }
}

// MARK: - About Tab

private struct AboutSettingsTab: View {

    @State private var showResetConfirm = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 64, height: 64)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Shift")
                            .font(.title2)
                        Text("Version \(appVersion) (\(buildNumber))")
                            .foregroundStyle(.secondary)
                        Text("Everything is processed on your Mac. Your files are never uploaded.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("Reset all settings…", systemImage: "arrow.counterclockwise")
                }
                .accessibilityLabel("Reset all settings to defaults")
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .confirmationDialog(
            "Reset All Settings?",
            isPresented: $showResetConfirm,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive) {
                AppSettings.resetAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All settings will return to their defaults. Your saved output folder and converted files are not affected.")
        }
    }
}
