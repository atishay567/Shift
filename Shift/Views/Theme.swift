// Views/Theme.swift
// Shift
// Design tokens for the Shift UI. Single source of truth for colours, radii, spacing and fonts.

import SwiftUI

enum Theme {
    // MARK: - Card gradient (taupe / olive)
    static let backgroundTopLeft     = Color(red: 0x2A / 255.0, green: 0x22 / 255.0, blue: 0x1B / 255.0)
    static let backgroundMid         = Color(red: 0x8A / 255.0, green: 0x7F / 255.0, blue: 0x6E / 255.0)
    static let backgroundBottomRight = Color(red: 0x2E / 255.0, green: 0x3A / 255.0, blue: 0x2B / 255.0)

    // MARK: - Cream & Dark Taupe accents
    static let creamLight   = Color(red: 0xEF / 255.0, green: 0xE6 / 255.0, blue: 0xD2 / 255.0)
    static let creamDark    = Color(red: 0xD9 / 255.0, green: 0xCD / 255.0, blue: 0xB4 / 255.0)
    static let espressoText = Color(red: 0x24 / 255.0, green: 0x1D / 255.0, blue: 0x17 / 255.0)

    // MARK: - Size-line accent colours
    static let coral = Color(red: 0xFF / 255.0, green: 0x6B / 255.0, blue: 0x5E / 255.0)
    static let amber = Color(red: 0xFF / 255.0, green: 0xC1 / 255.0, blue: 0x5A / 255.0)

    // MARK: - Chip & floating capsule colours
    static let chipUnselectedFill = Color(red: 0xF3 / 255.0, green: 0xEB / 255.0, blue: 0xDD / 255.0)
    static let chipSelectedFill   = Color(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x11 / 255.0)
    static let floatingDarkFill   = Color.black.opacity(0.45)

    // MARK: - Dimension pill
    static let dimensionPillBg = Color(red: 0x1C / 255.0, green: 0x1A / 255.0, blue: 0x18 / 255.0).opacity(0.85)

    // MARK: - Radii
    static let cardRadius: CGFloat = 28

    // MARK: - Card & Control Dimensions
    static let idleCardSize:    CGFloat = 340
    static let cardWidth:       CGFloat = 356
    static let cardHeight:      CGFloat = 300
    static let audioCardHeight: CGFloat = 380
    static let chipHeight:      CGFloat = 34
    static let chipOverlap:     CGFloat = 17

    // MARK: - Spacing
    static let windowMargin: CGFloat = 24
    static let chipGap:      CGFloat = 8

    // MARK: - Fonts (3 text sizes: 26 pt, 13 pt, 12 pt)
    static let sizeLabelFont: Font = .system(size: 26, weight: .bold, design: .rounded).monospacedDigit()
    static let buttonFont:    Font = .system(size: 13, weight: .medium)
    static let captionFont:   Font = .system(size: 12, weight: .medium).monospacedDigit()

    // MARK: - Gradient helpers
    static var creamGradient: LinearGradient {
        LinearGradient(colors: [creamLight, creamDark], startPoint: .top, endPoint: .bottom)
    }

    static var cardBackgroundGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: backgroundTopLeft,     location: 0.0),
                .init(color: backgroundMid,         location: 0.50),
                .init(color: backgroundBottomRight, location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint:   .bottomTrailing
        )
    }
}
