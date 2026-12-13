//
//  ConsoleGlyphs.swift
//  Moonlight
//
//  Shared Backbone-style controller button badges and glass surface modifiers.
//

import GameController
import SwiftUI

// MARK: - Brand Emblems (Backbone, Xbox, PlayStation, 8BitDo, Nintendo, Generic)

private struct BackboneBridgeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        // Left & right angled winged grips + central circular Backbone mark
        let gripW = w * 0.24
        let gripH = h * 0.72
        let gripY = (h - gripH) * 0.5
        path.addRoundedRect(in: CGRect(x: w * 0.04, y: gripY, width: gripW, height: gripH), cornerSize: CGSize(width: gripW * 0.45, height: gripW * 0.45))
        path.addRoundedRect(in: CGRect(x: w * 0.72, y: gripY, width: gripW, height: gripH), cornerSize: CGSize(width: gripW * 0.45, height: gripW * 0.45))

        // Central connecting bridge beam
        let beamH = h * 0.34
        path.addRoundedRect(in: CGRect(x: w * 0.22, y: (h - beamH) * 0.5, width: w * 0.56, height: beamH), cornerSize: CGSize(width: beamH * 0.45, height: beamH * 0.45))
        return path
    }
}

private struct EightBitDoEmblemShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        // Classic compact rounded rectangle body
        let bodyRect = CGRect(x: w * 0.06, y: h * 0.22, width: w * 0.88, height: h * 0.56)
        path.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: h * 0.26, height: h * 0.26))
        return path
    }
}

private struct NintendoJoyConEmblemShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()

        // Left Joy-Con silhouette
        path.addRoundedRect(
            in: CGRect(x: w * 0.14, y: h * 0.14, width: w * 0.30, height: h * 0.72),
            cornerSize: CGSize(width: w * 0.14, height: w * 0.14)
        )
        // Right Joy-Con silhouette
        path.addRoundedRect(
            in: CGRect(x: w * 0.56, y: h * 0.14, width: w * 0.30, height: h * 0.72),
            cornerSize: CGSize(width: w * 0.14, height: w * 0.14)
        )
        return path
    }
}

struct BluetoothRuneShape: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let top = rect.minY + rect.height * 0.1
        let bot = rect.maxY - rect.height * 0.1
        let midY = rect.midY
        let dx = rect.width * 0.28
        let upperWingY = rect.minY + rect.height * 0.30
        let lowerWingY = rect.maxY - rect.height * 0.30

        var p = Path()
        // Spine
        p.move(to: CGPoint(x: cx, y: top))
        p.addLine(to: CGPoint(x: cx, y: bot))
        // Upper diamond
        p.move(to: CGPoint(x: cx, y: top))
        p.addLine(to: CGPoint(x: cx + dx, y: upperWingY))
        p.addLine(to: CGPoint(x: cx - dx, y: lowerWingY))
        // Lower diamond
        p.move(to: CGPoint(x: cx, y: bot))
        p.addLine(to: CGPoint(x: cx + dx, y: lowerWingY))
        p.addLine(to: CGPoint(x: cx - dx, y: upperWingY))
        // Cross through midY -> right wings already connected via diagonals from left
        let _ = midY
        return p
    }
}

struct ControllerBrandEmblem: View {
    let brand: ControllerBrand
    var size: CGFloat = 14
    var tintColor: Color? = nil

    private var resolvedColor: Color {
        tintColor ?? brand.brandAccentColor
    }

    var body: some View {
        Group {
            switch brand {
            case .backbone:
                ZStack {
                    BackboneBridgeShape()
                        .fill(resolvedColor)
                    Circle()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: size * 0.34, height: size * 0.34)
                }
                .frame(width: size * 1.15, height: size)

            case .xbox:
                Image(systemName: "xbox.logo")
                    .font(.system(size: size, weight: .bold))
                    .foregroundColor(resolvedColor)

            case .playstation:
                Image(systemName: "playstation.logo")
                    .font(.system(size: size, weight: .bold))
                    .foregroundColor(resolvedColor)

            case .eightBitDo:
                ZStack {
                    EightBitDoEmblemShape()
                        .fill(resolvedColor.opacity(0.24))
                        .overlay(
                            EightBitDoEmblemShape()
                                .stroke(resolvedColor, lineWidth: max(1.1, size * 0.08))
                        )
                    HStack(spacing: size * 0.22) {
                        Image(systemName: "plus")
                            .font(.system(size: size * 0.42, weight: .black))
                            .foregroundColor(.white)
                        HStack(spacing: size * 0.06) {
                            Circle().fill(.white).frame(width: size * 0.14, height: size * 0.14)
                            Circle().fill(.white).frame(width: size * 0.14, height: size * 0.14)
                                .offset(y: -size * 0.1)
                        }
                    }
                }
                .frame(width: size * 1.25, height: size)

            case .nintendo:
                NintendoJoyConEmblemShape()
                    .fill(resolvedColor)
                    .frame(width: size, height: size)

            case .generic:
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: size * 0.92, weight: .bold))
                    .foregroundColor(resolvedColor)
            }
        }
    }
}

struct ControllerConnectionBadge: View {
    let connectionType: ControllerConnectionType
    var accentColor: Color = .white

    var body: some View {
        switch connectionType {
        case .wiredDirect:
            Image(systemName: "cable.connector")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(accentColor.opacity(0.88))
        case .bluetooth:
            BluetoothRuneShape()
                .stroke(Color(red: 0.44, green: 0.72, blue: 1.0), style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
                .frame(width: 9.5, height: 11.5)
        }
    }
}

struct ControllerBatteryView: View {
    let batteryLevel: Float?
    let batteryState: GCDeviceBattery.State
    let connectionType: ControllerConnectionType
    let theme: ConsoleThemeDefinition

    var body: some View {
        if let level = batteryLevel {
            let pct = max(0, min(100, Int(round(level * 100))))
            HStack(spacing: 3) {
                Image(systemName: batterySymbolName(level: level, state: batteryState))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(batteryTintColor(level: level, state: batteryState))
                Text("\(pct)%")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(theme.textSecondaryColor)
            }
        } else if connectionType == .wiredDirect {
            Text("직결")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(theme.onlineColor)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(theme.onlineColor.opacity(0.16), in: Capsule())
        }
    }

    private func batterySymbolName(level: Float, state: GCDeviceBattery.State) -> String {
        if state == .charging {
            return "battery.100percent.bolt"
        }
        if level >= 0.875 { return "battery.100percent" }
        if level >= 0.625 { return "battery.75percent" }
        if level >= 0.375 { return "battery.50percent" }
        if level >= 0.15 { return "battery.25percent" }
        return "battery.0percent"
    }

    private func batteryTintColor(level: Float, state: GCDeviceBattery.State) -> Color {
        if state == .charging {
            return theme.onlineColor
        }
        if level <= 0.20 {
            return theme.offlineColor
        }
        return theme.textSecondaryColor
    }
}

struct ControllerButtonGlyph: View {
    enum ButtonKind {
        case a, b, x, y, l1, r1, menu, dpadUp
    }

    let kind: ButtonKind
    let usesPlayStation: Bool
    let swapABXY: Bool
    let theme: ConsoleThemeDefinition

    private var symbolName: String {
        switch kind {
        case .a:
            if usesPlayStation { return swapABXY ? "circle.circle.fill" : "xmark.circle.fill" }
            return swapABXY ? "b.circle.fill" : "a.circle.fill"
        case .b:
            if usesPlayStation { return swapABXY ? "xmark.circle.fill" : "circle.circle.fill" }
            return swapABXY ? "a.circle.fill" : "b.circle.fill"
        case .x:
            if usesPlayStation { return swapABXY ? "triangle.circle.fill" : "square.circle.fill" }
            return swapABXY ? "y.circle.fill" : "x.circle.fill"
        case .y:
            if usesPlayStation { return swapABXY ? "square.circle.fill" : "triangle.circle.fill" }
            return swapABXY ? "x.circle.fill" : "y.circle.fill"
        case .l1: return "l1.rectangle.roundedbottom.fill"
        case .r1: return "r1.rectangle.roundedbottom.fill"
        case .menu: return "line.3.horizontal.circle.fill"
        case .dpadUp: return "dpad.up.filled"
        }
    }

    private var isWide: Bool {
        kind == .l1 || kind == .r1
    }

    private var badgeFill: Color {
        switch kind {
        case .a: return theme.brandAccentColor
        case .l1, .r1: return Color.white.opacity(0.24)
        default: return Color.white.opacity(0.18)
        }
    }

    var body: some View {
        ZStack {
            Image(systemName: symbolName)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, badgeFill)
                .font(.system(size: isWide ? 16 : 18, weight: .semibold))

            if !isWide && kind != .dpadUp {
                Image(systemName: "circle")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(Color.white.opacity(kind == .a ? 0.22 : 0.30))
            }
        }
        .frame(width: isWide ? 24 : 19, height: 19, alignment: .center)
    }
}

struct PromptHintItem: View {
    let kind: ControllerButtonGlyph.ButtonKind
    let title: String
    let usesPlayStation: Bool
    let swapABXY: Bool
    let theme: ConsoleThemeDefinition
    var action: (() -> Void)? = nil

    var body: some View {
        Button {
            action?()
        } label: {
            HStack(alignment: .center, spacing: 6) {
                ControllerButtonGlyph(
                    kind: kind,
                    usesPlayStation: usesPlayStation,
                    swapABXY: swapABXY,
                    theme: theme
                )
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(theme.textSecondaryColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
