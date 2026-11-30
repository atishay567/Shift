// Views/Theme.swift
// Shift
// Single source of truth for design tokens, layout Metrics, colours, radii, spacing and fonts.

import SwiftUI

// MARK: - Layout & Size Metrics

struct Metrics {
    // Window margin (transparent border for shadows & floating controls)
    static let windowMargin: CGFloat = 16

    // Card dimensions
    static let idleCardWidth:     CGFloat = 200
    static let idleCardHeight:    CGFloat = 150
    static let detailsCardWidth:  CGFloat = 236
    static let detailsCardHeight: CGFloat = 170
    static let audioCardHeight:   CGFloat = 206
    static let cardRadius:        CGFloat = 20

    // Symbols
    static let idleSymbolSize:       CGFloat = 64
    static let convertingSymbolSize: CGFloat = 64

    // Card top badges
    static let badgeHeight:      CGFloat = 24
    static let badgeCornerInset: CGFloat = 8
    static let minHitTarget:     CGFloat = 24

    // Dimension pill inside details card
    static let dimensionPillHeight:   CGFloat = 18
    static let dimensionPillHPadding: CGFloat = 8

    // Format chips straddling card bottom
    static let chipHeight:  CGFloat = 26
    static let chipOverlap: CGFloat = 13
    static let chipHPadding: CGFloat = 10
    static let chipGap:     CGFloat = 6

    // Primary action button & spacing below chips
    static let actionButtonGap:    CGFloat = 14
    static let actionButtonSize:   CGFloat = 40
    static let chevronWidth:       CGFloat = 10
    static let chevronHeight:      CGFloat = 15
    static let captionGap:         CGFloat = 8

    // Resize controls
    static let resizeGap:           CGFloat = 8
    static let resizeCapsuleHeight: CGFloat = 22
    static let resizeInfoIconSize:  CGFloat = 14
    static let resizeBarWidth:      CGFloat = 220
    static let resizeBarHeight:     CGFloat = 36

    // Success / Failure floating capsules
    static let resultActionHeight: CGFloat = 26

    // Window controls
    static let windowControlSize: CGFloat = 10

    // Audio player (compact inside 236 pt card)
    static let audioArtworkSize:          CGFloat = 56
    static let audioArtworkRadius:        CGFloat = 12
    static let audioScrubTrackHeight:     CGFloat = 3
    static let audioScrubThumbSize:       CGFloat = 8
    static let audioScrubThumbHoverSize:  CGFloat = 10
    static let audioPlayButtonSize:       CGFloat = 34
    static let audioSkipIconSize:         CGFloat = 16
    static let audioTransportSpacing:     CGFloat = 16

    // Typography sizes
    static let primaryFontSize:     CGFloat = 15
    static let secondaryFontSize:   CGFloat = 11
    static let captionFontSize:     CGFloat = 10
    static let resizeFieldFontSize: CGFloat = 12
}

// MARK: - Theme Colours, Fonts & Gradients

enum Theme {
    // Card gradient (taupe / olive)
    static let backgroundTopLeft     = Color(red: 0x2A / 255.0, green: 0x22 / 255.0, blue: 0x1B / 255.0)
    static let backgroundMid         = Color(red: 0x8A / 255.0, green: 0x7F / 255.0, blue: 0x6E / 255.0)
    static let backgroundBottomRight = Color(red: 0x2E / 255.0, green: 0x3A / 255.0, blue: 0x2B / 255.0)

    // Cream & Dark Taupe accents
    static let creamLight   = Color(red: 0xEF / 255.0, green: 0xE6 / 255.0, blue: 0xD2 / 255.0)
    static let creamDark    = Color(red: 0xD9 / 255.0, green: 0xCD / 255.0, blue: 0xB4 / 255.0)
    static let espressoText = Color(red: 0x24 / 255.0, green: 0x1D / 255.0, blue: 0x17 / 255.0)

    // Size-line accent colours
    static let coral = Color(red: 0xFF / 255.0, green: 0x6B / 255.0, blue: 0x5E / 255.0)
    static let amber = Color(red: 0xFF / 255.0, green: 0xC1 / 255.0, blue: 0x5A / 255.0)

    // Chip & floating capsule colours
    static let chipUnselectedFill = Color(red: 0xF3 / 255.0, green: 0xEB / 255.0, blue: 0xDD / 255.0)
    static let chipSelectedFill   = Color(red: 0x11 / 255.0, green: 0x11 / 255.0, blue: 0x11 / 255.0)
    static let floatingDarkFill   = Color.black.opacity(0.45)

    // Dimension pill
    static let dimensionPillBg = Color(red: 0x1C / 255.0, green: 0x1A / 255.0, blue: 0x18 / 255.0).opacity(0.85)

    // Fonts (strictly regular, medium, semibold — no bold/heavy/black)
    static let primaryFont: Font = .system(size: Metrics.primaryFontSize, weight: .semibold, design: .rounded).monospacedDigit()
    static let secondaryFont: Font = .system(size: Metrics.secondaryFontSize, weight: .medium)
    static let secondaryRegularFont: Font = .system(size: Metrics.secondaryFontSize, weight: .regular)
    static let captionFont: Font = .system(size: Metrics.captionFontSize, weight: .regular).monospacedDigit()
    static let captionMediumFont: Font = .system(size: Metrics.captionFontSize, weight: .medium)
    static let resizeFieldFont: Font = .system(size: Metrics.resizeFieldFontSize, weight: .regular).monospacedDigit()

    // Gradient helpers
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
