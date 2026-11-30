// Views/ShiftSymbol.swift
// Shift
// Native SwiftUI Shift logo mark with independently animatable arrow, rings, and glow.

import SwiftUI

struct ShiftSymbol: View, @MainActor Animatable {
    var ringRotation: Double = 0      // degrees
    var arrowOffset: CGFloat = 0      // horizontal offset in points
    var arrowScale: CGFloat = 1.0
    var ringScale: CGFloat = 1.0
    var glow: Double = 0.0            // 0.0 ... 1.0
    var ringSpread: CGFloat = 0.0     // extra radial spread (e.g. on drag-over)
    var ringOpacity: Double = 1.0
    var isSuccessCheck: Bool = false
    var determinateProgress: Double? = nil
    var ringCompletion: Double = 0.0    // 0 = 200° arcs, 1 = closed full circle
    var checkTrim: CGFloat = 1.0          // 0...1 trim for checkmark draw animation
    var isTemplateMonochrome: Bool = false

    var animatableData: AnimatablePair<
        AnimatablePair<Double, CGFloat>,
        AnimatablePair<AnimatablePair<CGFloat, CGFloat>, Double>
    > {
        get {
            AnimatablePair(
                AnimatablePair(ringRotation, arrowOffset),
                AnimatablePair(AnimatablePair(arrowScale, ringScale), glow)
            )
        }
        set {
            ringRotation = newValue.first.first
            arrowOffset = newValue.first.second
            arrowScale = newValue.second.first.first
            ringScale = newValue.second.first.second
            glow = newValue.second.second
        }
    }

    private static let ivoryTop = Color(red: 0xEF / 255.0, green: 0xE6 / 255.0, blue: 0xD2 / 255.0)
    private static let ivoryBottom = Color(red: 0xD9 / 255.0, green: 0xCD / 255.0, blue: 0xB4 / 255.0)

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let ringLineWidth = size * (isTemplateMonochrome ? 0.105 : 0.07)
            let chevronLineWidth = size * (isTemplateMonochrome ? 0.115 : 0.08)
            let baseRadius = size * 0.39 + ringSpread
            let tailFlare = size * 0.012

            ZStack {
                // Soft ambient glow when active / dragging
                if !isTemplateMonochrome {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Self.ivoryTop.opacity(0.28 * glow),
                                    .clear
                                ],
                                center: .center,
                                startRadius: size * 0.1,
                                endRadius: size * 0.65
                            )
                        )
                        .allowsHitTesting(false)
                }

                // Optional subtle determinate progress track when converting
                if let progress = determinateProgress {
                    Circle()
                        .trim(from: 0, to: CGFloat(max(0, min(1, progress))))
                        .stroke(
                            Self.ivoryTop.opacity(0.35),
                            style: StrokeStyle(lineWidth: max(1.5, size * 0.025), lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .frame(width: size * 0.94, height: size * 0.94)
                }

                // Two ~200-degree embossed cream arc rings with trailing fades
                ZStack {
                    // Ring 1: sweeps ~200° (or closes to 360° as ringCompletion -> 1)
                    ringLayer(
                        size: size,
                        lineWidth: ringLineWidth,
                        radius: baseRadius,
                        tailFlare: tailFlare * CGFloat(max(0, 1.0 - ringCompletion)),
                        startDeg: 146 - 160 * ringCompletion,
                        endDeg: 346
                    )

                    // Ring 2: sweeps ~200° (or closes to 360° as ringCompletion -> 1)
                    ringLayer(
                        size: size,
                        lineWidth: ringLineWidth,
                        radius: baseRadius,
                        tailFlare: tailFlare * CGFloat(max(0, 1.0 - ringCompletion)),
                        startDeg: -34 - 160 * ringCompletion,
                        endDeg: 166
                    )
                }
                .scaleEffect(ringScale)
                .rotationEffect(.degrees(ringRotation))
                .opacity(ringOpacity)

                // Center chevron arrow (">") or success checkmark
                ZStack {
                    if isSuccessCheck {
                        embossedMark(
                            shape: CheckmarkShape().trim(from: 0, to: checkTrim),
                            size: size,
                            lineWidth: chevronLineWidth
                        )
                        .frame(width: size * 0.34, height: size * 0.28)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    } else {
                        embossedMark(
                            shape: ChevronRightShape(),
                            size: size,
                            lineWidth: chevronLineWidth
                        )
                        .frame(width: size * 0.22, height: size * 0.32)
                        .offset(x: size * 0.02 + arrowOffset)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .scaleEffect(arrowScale)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder
    private func ringLayer(
        size: CGFloat,
        lineWidth: CGFloat,
        radius: CGFloat,
        tailFlare: CGFloat,
        startDeg: Double,
        endDeg: Double
    ) -> some View {
        let arc = SpiralArcShape(
            startDegrees: startDeg,
            endDegrees: endDeg,
            radius: radius,
            tailFlare: tailFlare
        )

        let sweepGradient = AngularGradient(
            gradient: Gradient(stops: [
                .init(color: .clear, location: 0.0),
                .init(color: Self.ivoryBottom.opacity(0.25), location: 0.20),
                .init(color: Self.ivoryBottom.opacity(0.85), location: 0.58),
                .init(color: Self.ivoryTop, location: 1.0)
            ]),
            center: .center,
            startAngle: .degrees(startDeg),
            endAngle: .degrees(endDeg)
        )

        let highlightGradient = AngularGradient(
            gradient: Gradient(stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .white.opacity(0.18), location: 0.45),
                .init(color: .white.opacity(0.55), location: 1.0)
            ]),
            center: .center,
            startAngle: .degrees(startDeg),
            endAngle: .degrees(endDeg)
        )

        ZStack {
            if isTemplateMonochrome {
                arc
                    .stroke(
                        Color.black,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
            } else {
                arc
                    .stroke(
                        sweepGradient,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(color: .black.opacity(0.42), radius: size * 0.055, x: 0, y: size * 0.03)
                    .shadow(color: Self.ivoryTop.opacity(0.45 * glow), radius: size * 0.08)

                // Subtle inner top-edge glass highlight
                arc
                    .stroke(
                        highlightGradient,
                        style: StrokeStyle(lineWidth: max(1.5, lineWidth * 0.22), lineCap: .round)
                    )
                    .offset(y: -lineWidth * 0.24)
                    .mask {
                        arc.stroke(
                            style: StrokeStyle(lineWidth: lineWidth * 0.92, lineCap: .round)
                        )
                    }
            }
        }
    }

    @ViewBuilder
    private func embossedMark<S: Shape>(
        shape: S,
        size: CGFloat,
        lineWidth: CGFloat
    ) -> some View {
        let fillGradient = LinearGradient(
            colors: [Self.ivoryTop, Self.ivoryBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        ZStack {
            if isTemplateMonochrome {
                shape
                    .stroke(
                        Color.black,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
            } else {
                shape
                    .stroke(
                        fillGradient,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(color: .black.opacity(0.48), radius: size * 0.045, x: 0, y: size * 0.03)
                    .shadow(color: Self.ivoryTop.opacity(0.5 * glow), radius: size * 0.07)

                // Subtle top-edge highlight
                shape
                    .stroke(
                        Color.white.opacity(0.52),
                        style: StrokeStyle(lineWidth: max(1.5, lineWidth * 0.20), lineCap: .round, lineJoin: .round)
                    )
                    .offset(y: -lineWidth * 0.22)
                    .mask {
                        shape.stroke(
                            style: StrokeStyle(lineWidth: lineWidth * 0.92, lineCap: .round, lineJoin: .round)
                        )
                    }
            }
        }
    }
}

// MARK: - Supporting Shapes

private struct SpiralArcShape: Shape {
    let startDegrees: Double
    let endDegrees: Double
    let radius: CGFloat
    let tailFlare: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let steps = 64

        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let deg = startDegrees + (endDegrees - startDegrees) * t
            let rad = deg * .pi / 180.0
            // Slight radial flare at the fading tail (t = 0) tapering cleanly to base radius at cap (t = 1)
            let currentRadius = radius + tailFlare * CGFloat(pow(1.0 - t, 1.8))
            let pt = CGPoint(
                x: center.x + cos(rad) * currentRadius,
                y: center.y + sin(rad) * currentRadius
            )
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        return path
    }
}

private struct ChevronRightShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

private struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.height * 0.56))
        path.addLine(to: CGPoint(x: rect.width * 0.38, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
