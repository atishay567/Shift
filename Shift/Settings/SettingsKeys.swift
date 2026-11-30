// Settings/SettingsKeys.swift
// Shift
// Single source of truth for every UserDefaults key and default value used by
// the Settings window, the status menu, the converters, and the drop panel.

import Foundation
import CoreGraphics

// MARK: - Keys

nonisolated enum SettingsKeys {
    // General
    static let playCompletionSound  = "playCompletionSound"
    static let hapticFeedback       = "hapticFeedback"

    // Drop Card
    static let showOnDrag           = "showOnDrag"
    static let onlySupportedFiles   = "onlySupportedFiles"
    static let optionAtCursor       = "optionAtCursor"
    static let escDismiss           = "escDismiss"
    static let defaultCardPosition  = "defaultCardPosition"   // CardPosition.rawValue
    static let autoCloseAfter       = "autoCloseAfter"        // AutoCloseDuration.rawValue

    // Conversion – file names
    static let convertedSuffix      = "convertedSuffix"
    static let resizedSuffix        = "resizedSuffix"

    // Conversion – post-convert
    static let revealInFinder       = "revealInFinder"

    // Conversion – images
    static let defaultImageQuality  = "defaultImageQuality"   // Double 0.6-1.0
    static let stripMetadataDefault = "stripMetadataDefault"

    // Conversion – audio
    static let audioDefaultKbps     = "audioDefaultKbps"      // Int: 128/192/256/320

    // Conversion – PDF
    static let pdfCompression       = "pdfCompression"        // PDFCompression.rawValue
}

// MARK: - Enumerations stored as raw string values

nonisolated enum CardPosition: String, CaseIterable, Identifiable {
    case rightEdge      = "Right edge"
    case leftEdge       = "Left edge"
    case bottomCenter   = "Bottom center"
    case rememberLast   = "Remember last position"

    var id: String { rawValue }
}

nonisolated enum AutoCloseDuration: String, CaseIterable, Identifiable {
    case never     = "Never"
    case after5    = "After 5 seconds"
    case after15   = "After 15 seconds"
    case after30   = "After 30 seconds"

    var id: String { rawValue }

    var seconds: Double? {
        switch self {
        case .never:   return nil
        case .after5:  return 5
        case .after15: return 15
        case .after30: return 30
        }
    }
}

nonisolated enum PDFCompression: String, CaseIterable, Identifiable {
    case balanced = "Balanced"
    case smaller  = "Smaller"
    case maximum  = "Maximum"

    var id: String { rawValue }

    /// Maps to the PDFQuality enum used by PDFConverter.
    var pdfQuality: PDFQuality {
        switch self {
        case .balanced: return .ebook
        case .smaller:  return .screen
        case .maximum:  return .screen   // maximum renders images, handled by custom path
        }
    }
}

// MARK: - AppSettings (non-view helper)

/// Non-view code (converters, controllers) reads settings via these static computed properties.
/// They always reflect the current UserDefaults value and the documented default.
nonisolated enum AppSettings {

    // MARK: General
    static var playCompletionSound: Bool {
        bool(SettingsKeys.playCompletionSound, default: true)
    }
    static var hapticFeedback: Bool {
        bool(SettingsKeys.hapticFeedback, default: true)
    }

    // MARK: Drop Card
    static var showOnDrag: Bool        { bool(SettingsKeys.showOnDrag, default: true) }
    static var onlySupportedFiles: Bool { bool(SettingsKeys.onlySupportedFiles, default: true) }
    static var optionAtCursor: Bool    { bool(SettingsKeys.optionAtCursor, default: true) }
    static var escDismiss: Bool        { bool(SettingsKeys.escDismiss, default: true) }

    static var defaultCardPosition: CardPosition {
        guard let raw = UserDefaults.standard.string(forKey: SettingsKeys.defaultCardPosition),
              let v = CardPosition(rawValue: raw) else { return .rightEdge }
        return v
    }

    static var autoCloseDuration: AutoCloseDuration {
        guard let raw = UserDefaults.standard.string(forKey: SettingsKeys.autoCloseAfter),
              let v = AutoCloseDuration(rawValue: raw) else { return .never }
        return v
    }

    // MARK: Conversion – File Names
    static var convertedSuffix: String {
        let v = (UserDefaults.standard.string(forKey: SettingsKeys.convertedSuffix) ?? "").trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? "-converted" : v
    }
    static var resizedSuffix: String {
        let v = (UserDefaults.standard.string(forKey: SettingsKeys.resizedSuffix) ?? "").trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? "-resized" : v
    }

    // MARK: Conversion – Post-Convert
    static var revealInFinder: Bool { bool(SettingsKeys.revealInFinder, default: false) }

    // MARK: Conversion – Images
    static var defaultImageQuality: Double {
        let v = UserDefaults.standard.double(forKey: SettingsKeys.defaultImageQuality)
        return v == 0 ? 0.9 : max(0.6, min(1.0, v))
    }
    static var stripMetadata: Bool { bool(SettingsKeys.stripMetadataDefault, default: false) }

    // MARK: Conversion – Audio
    static var audioDefaultKbps: Int {
        let v = UserDefaults.standard.integer(forKey: SettingsKeys.audioDefaultKbps)
        return v == 0 ? 192 : v
    }

    // MARK: Conversion – PDF
    static var pdfCompression: PDFCompression {
        guard let raw = UserDefaults.standard.string(forKey: SettingsKeys.pdfCompression),
              let v = PDFCompression(rawValue: raw) else { return .balanced }
        return v
    }

    // MARK: Reset all (keeps output folder bookmark)
    static func resetAll() {
        let keys: [String] = [
            SettingsKeys.playCompletionSound,
            SettingsKeys.hapticFeedback,
            SettingsKeys.showOnDrag,
            SettingsKeys.onlySupportedFiles,
            SettingsKeys.optionAtCursor,
            SettingsKeys.escDismiss,
            SettingsKeys.defaultCardPosition,
            SettingsKeys.autoCloseAfter,
            SettingsKeys.convertedSuffix,
            SettingsKeys.resizedSuffix,
            SettingsKeys.revealInFinder,
            SettingsKeys.defaultImageQuality,
            SettingsKeys.stripMetadataDefault,
            SettingsKeys.audioDefaultKbps,
            SettingsKeys.pdfCompression,
            // Legacy keys that existed before SettingsKeys
            "hasSeenResizeTip",
            "hasRequestedInputMonitoring",
        ]
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    // MARK: Private helpers
    private static func bool(_ key: String, default def: Bool) -> Bool {
        guard UserDefaults.standard.object(forKey: key) != nil else { return def }
        return UserDefaults.standard.bool(forKey: key)
    }
}
