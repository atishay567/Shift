// Views/Theme.swift
// Shift
// Design tokens for the Shift UI.  Single source of truth for colours, radii, spacing and fonts.
// All views should import this via the same module; no third-party dependency.

import SwiftUI

enum Theme {
    // MARK: - Background gradient (keep existing app palette)
    static let backgroundTopLeft     = Color(red: 0x2A / 255.0, green: 0x22 / 255.0, blue: 0x1B / 255.0)
    static let backgroundMid         = Color(red: 0x8A / 255.0, green: 0x7F / 255.0, blue: 0x6E / 255.0)
    static let backgroundBottomRight = Color(red: 0x2E / 255.0, green: 0x3A / 255.0, blue: 0x2B / 255.0)

    // MARK: - Cream tones
    static let creamLight    = Color(red: 0xEF / 255.0, green: 0xE6 / 255.0, blue: 0xD2 / 255.0)
    static let creamDark     = Color(red: 0xD9 / 255.0, green: 0xCD / 255.0, blue: 0xB4 / 255.0)
    static let espressoText  = Color(red: 0x24 / 255.0, green: 0x1D / 255.0, blue: 0x17 / 255.0)

    // MARK: - Size-line accent colours
    static let coralStart = Color(red: 0xFF / 255.0, green: 0x6B / 255.0, blue: 0x5E / 255.0)
    static let coralEnd   = Color(red: 0xFF / 255.0, green: 0x8A / 255.0, blue: 0x5C / 255.0)
    static let amberStart = Color(red: 0xFF / 255.0, green: 0xC1 / 255.0, blue: 0x5A / 255.0)
    static let amberEnd   = Color(red: 0xFF / 255.0, green: 0xE0 / 255.0, blue: 0x8A / 255.0)

    // MARK: - Chip colours
    static let chipUnselectedFill = Color(red: 0xF3 / 255.0, green: 0xEB / 255.0, blue: 0xDD / 255.0, opacity: 0.90)
    static let chipSelectedFill   = Color(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x11 / 255.0)

    // MARK: - Dimension pill
    static let dimensionPillBg = Color(red: 0x1C / 255.0, green: 0x1A / 255.0, blue: 0x18 / 255.0).opacity(0.85)

    // MARK: - Radii
    static let cardRadius:    CGFloat = 28
    static let previewRadius: CGFloat = 22
    static let chipRadius:    CGFloat = 16   // capsule

    // MARK: - Spacing
    static let outerPadding: CGFloat = 28
    static let sectionGap:   CGFloat = 24
    static let itemGap:      CGFloat = 12
    static let chipOverlap:  CGFloat = 16   // chips overlap card bottom by this amount

    // MARK: - Fonts
    /// Bold rounded monospaced size-label used in the "4.3 MB → 887 KB" line
    static let sizeLabelFont: Font = .system(size: 28, weight: .bold, design: .rounded).monospacedDigit()
    /// Medium label used on format chips
    static let chipFont: Font = .system(size: 13, weight: .medium)
    /// Semibold monospaced font used in the dimension pill
    static let pillFont: Font = .system(size: 13, weight: .semibold).monospacedDigit()

    // MARK: - Gradient helpers
    static var coralGradient: LinearGradient {
        LinearGradient(colors: [coralStart, coralEnd], startPoint: .leading, endPoint: .trailing)
    }
    static var amberGradient: LinearGradient {
        LinearGradient(colors: [amberStart, amberEnd], startPoint: .leading, endPoint: .trailing)
    }
    static var creamGradient: LinearGradient {
        LinearGradient(colors: [creamLight, creamDark], startPoint: .top, endPoint: .bottom)
    }
}

// ShimmerModifier is defined in ContentView.swift (it uses @State macro,
// so it must live in a file that is only -parse checked, not -typecheck checked).
