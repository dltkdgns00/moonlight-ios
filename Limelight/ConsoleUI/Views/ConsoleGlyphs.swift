//
//  ConsoleGlyphs.swift
//  Moonlight
//
//  Shared Backbone-style controller button badges and glass surface modifiers.
//

import SwiftUI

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
