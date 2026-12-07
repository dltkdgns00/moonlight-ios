//
//  ConsoleTheme.swift
//  Moonlight
//
//  Playnite-style token-driven, Codable theme engine for Backbone Moonlight.
//  Supports built-in console themes plus external JSON manifests in Documents/Themes/.
//

import Foundation
import SwiftUI
import UIKit

// MARK: - Color Utilities

extension UIColor {
    convenience init?(hexString: String) {
        var sanitized = hexString.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if sanitized.hasPrefix("#") {
            sanitized.removeFirst()
        }

        var value: UInt64 = 0
        guard Scanner(string: sanitized).scanHexInt64(&value) else {
            return nil
        }

        switch sanitized.count {
        case 6:
            let r = CGFloat((value & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((value & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(value & 0x0000FF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: 1.0)
        case 8:
            let r = CGFloat((value & 0xFF000000) >> 24) / 255.0
            let g = CGFloat((value & 0x00FF0000) >> 16) / 255.0
            let b = CGFloat((value & 0x0000FF00) >> 8) / 255.0
            let a = CGFloat(value & 0x000000FF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: a)
        default:
            return nil
        }
    }

    func blended(with other: UIColor, amount: CGFloat) -> UIColor {
        let clamped = max(0, min(1, amount))
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 + (r2 - r1) * clamped,
            green: g1 + (g2 - g1) * clamped,
            blue: b1 + (b2 - b1) * clamped,
            alpha: a1 + (a2 - a1) * clamped
        )
    }

    /// Extracts a vivid ambient accent color from game cover artwork via 16x16 downsampling.
    static func extractAmbientAccent(from image: UIImage) -> UIColor? {
        guard let cgImage = image.cgImage else { return nil }
        let width = 16
        let height = 16
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var rawData = [UInt8](repeating: 0, count: width * height * bytesPerPixel)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &rawData,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var weightedR: Double = 0
        var weightedG: Double = 0
        var weightedB: Double = 0
        var totalWeight: Double = 0

        for idx in stride(from: 0, to: rawData.count, by: 4) {
            let alpha = Double(rawData[idx + 3]) / 255.0
            if alpha < 0.25 { continue }

            let r = Double(rawData[idx]) / 255.0
            let g = Double(rawData[idx + 1]) / 255.0
            let b = Double(rawData[idx + 2]) / 255.0

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0

            // Favor saturated, non-pitch-black pixels so ambient glow stays rich
            let weight = (0.2 + saturation * 1.8) * (0.25 + maxC * 0.75) * alpha
            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }

        guard totalWeight > 0 else { return nil }
        let avgColor = UIColor(
            red: CGFloat(weightedR / totalWeight),
            green: CGFloat(weightedG / totalWeight),
            blue: CGFloat(weightedB / totalWeight),
            alpha: 1.0
        )

        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alp: CGFloat = 1
        avgColor.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alp)

        return UIColor(
            hue: hue,
            saturation: min(1.0, max(sat * 1.18, 0.35)),
            brightness: min(0.88, max(bri, 0.48)),
            alpha: 1.0
        )
    }
}

extension Color {
    init(hex: String, fallback: Color = .white) {
        if let uiColor = UIColor(hexString: hex) {
            self.init(uiColor: uiColor)
        } else {
            self = fallback
        }
    }

    static func deterministicAccent(for seed: String) -> Color {
        var hash: UInt64 = 5381
        for byte in seed.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        let hue = Double(hash % 360) / 360.0
        return Color(hue: hue, saturation: 0.62, brightness: 0.72)
    }
}

// MARK: - Theme Schema (Playnite-Style Extensible Manifest)

struct ConsoleThemeDefinition: Codable, Identifiable, Equatable {
    // Metadata
    let id: String
    let name: String
    let subtitle: String
    let author: String
    let brandPrimaryText: String
    let brandSecondaryText: String

    // Palette Tokens (Hex Strings)
    let canvasHex: String
    let surfaceHex: String
    let surfaceElevatedHex: String
    let glassStrokeHex: String
    let brandAccentHex: String
    let focusRingHex: String
    let focusGlowHex: String
    let onlineHex: String
    let offlineHex: String
    let textPrimaryHex: String
    let textSecondaryHex: String
    let textMutedHex: String

    // Atmosphere Tokens
    let backdropBlurRadius: CGFloat
    let ambientColorBlend: Double
    let vignetteOpacity: Double
    let surfaceOpacity: Double

    // Layout & Motion Metrics
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let cardCornerRadius: CGFloat
    let focusedCardScale: CGFloat
    let unfocusedCardOpacity: Double
    let focusRingWidth: CGFloat
    let springResponse: Double
    let springDamping: Double

    var canvasColor: Color { Color(hex: canvasHex, fallback: Color(red: 0.03, green: 0.03, blue: 0.04)) }
    var surfaceColor: Color { Color(hex: surfaceHex, fallback: Color(red: 0.08, green: 0.09, blue: 0.11)) }
    var surfaceElevatedColor: Color { Color(hex: surfaceElevatedHex, fallback: Color(red: 0.12, green: 0.13, blue: 0.17)) }
    var glassStrokeColor: Color { Color(hex: glassStrokeHex, fallback: Color.white.opacity(0.14)) }
    var brandAccentColor: Color { Color(hex: brandAccentHex, fallback: .orange) }
    var focusRingColor: Color { Color(hex: focusRingHex, fallback: .white) }
    var focusGlowColor: Color { Color(hex: focusGlowHex, fallback: .orange) }
    var onlineColor: Color { Color(hex: onlineHex, fallback: .green) }
    var offlineColor: Color { Color(hex: offlineHex, fallback: .orange) }
    var textPrimaryColor: Color { Color(hex: textPrimaryHex, fallback: .white) }
    var textSecondaryColor: Color { Color(hex: textSecondaryHex, fallback: Color.white.opacity(0.75)) }
    var textMutedColor: Color { Color(hex: textMutedHex, fallback: Color.white.opacity(0.45)) }

    func resolvedAmbientColor(artworkColor: UIColor?) -> Color {
        let baseUI = UIColor(hexString: brandAccentHex) ?? .systemOrange
        guard let artworkColor else {
            return Color(uiColor: baseUI)
        }
        return Color(uiColor: baseUI.blended(with: artworkColor, amount: CGFloat(ambientColorBlend)))
    }
}

// MARK: - Built-in Themes & External Loader

extension ConsoleThemeDefinition {
    static let backboneMoonlight = ConsoleThemeDefinition(
        id: "backbone-moonlight",
        name: "Backbone Moonlight",
        subtitle: "딥 옵시디언 + 백본 오렌지 시그니처 + 화이트 포커스 링",
        author: "Built-in",
        brandPrimaryText: "BACKBONE",
        brandSecondaryText: "MOONLIGHT",
        canvasHex: "#07080B",
        surfaceHex: "#14161D",
        surfaceElevatedHex: "#1D202A",
        glassStrokeHex: "#FFFFFF24",
        brandAccentHex: "#FF5500",
        focusRingHex: "#FFFFFF",
        focusGlowHex: "#FF6A1A",
        onlineHex: "#22C55E",
        offlineHex: "#F59E0B",
        textPrimaryHex: "#F9FAFB",
        textSecondaryHex: "#CBD5E1",
        textMutedHex: "#94A3B8",
        backdropBlurRadius: 34,
        ambientColorBlend: 0.48,
        vignetteOpacity: 0.84,
        surfaceOpacity: 0.78,
        cardWidth: 104,
        cardHeight: 138,
        cardCornerRadius: 15,
        focusedCardScale: 1.13,
        unfocusedCardOpacity: 0.78,
        focusRingWidth: 2.5,
        springResponse: 0.28,
        springDamping: 0.82
    )

    static let pureAmbient = ConsoleThemeDefinition(
        id: "pure-ambient",
        name: "Moonlight Pure Ambient",
        subtitle: "아트워크 중심의 앰비언트 글로우 + 미드나잇 글래스",
        author: "Built-in",
        brandPrimaryText: "BACKBONE",
        brandSecondaryText: "MOONLIGHT",
        canvasHex: "#05070E",
        surfaceHex: "#111827",
        surfaceElevatedHex: "#1E293B",
        glassStrokeHex: "#E2E8F028",
        brandAccentHex: "#38BDF8",
        focusRingHex: "#F8FAFC",
        focusGlowHex: "#38BDF8",
        onlineHex: "#34D399",
        offlineHex: "#FBBF24",
        textPrimaryHex: "#F8FAFC",
        textSecondaryHex: "#CBD5E1",
        textMutedHex: "#94A3B8",
        backdropBlurRadius: 40,
        ambientColorBlend: 0.80,
        vignetteOpacity: 0.78,
        surfaceOpacity: 0.74,
        cardWidth: 104,
        cardHeight: 138,
        cardCornerRadius: 16,
        focusedCardScale: 1.13,
        unfocusedCardOpacity: 0.76,
        focusRingWidth: 2.5,
        springResponse: 0.30,
        springDamping: 0.84
    )

    static let oledStealth = ConsoleThemeDefinition(
        id: "oled-stealth",
        name: "OLED Pitch Black",
        subtitle: "iPhone 16 Pro OLED 트루 블랙 하이 콘트라스트",
        author: "Built-in",
        brandPrimaryText: "BACKBONE",
        brandSecondaryText: "MOONLIGHT",
        canvasHex: "#000000",
        surfaceHex: "#0B0C10",
        surfaceElevatedHex: "#151821",
        glassStrokeHex: "#FFFFFF1E",
        brandAccentHex: "#FF5500",
        focusRingHex: "#FFFFFF",
        focusGlowHex: "#FFFFFF",
        onlineHex: "#22C55E",
        offlineHex: "#F59E0B",
        textPrimaryHex: "#FFFFFF",
        textSecondaryHex: "#D1D5DB",
        textMutedHex: "#9CA3AF",
        backdropBlurRadius: 24,
        ambientColorBlend: 0.32,
        vignetteOpacity: 0.92,
        surfaceOpacity: 0.86,
        cardWidth: 104,
        cardHeight: 138,
        cardCornerRadius: 14,
        focusedCardScale: 1.13,
        unfocusedCardOpacity: 0.74,
        focusRingWidth: 2.2,
        springResponse: 0.25,
        springDamping: 0.85
    )

    static let builtInThemes: [ConsoleThemeDefinition] = [
        .backboneMoonlight,
        .pureAmbient,
        .oledStealth
    ]
}

final class ConsoleThemeManager: ObservableObject {
    @Published private(set) var availableThemes: [ConsoleThemeDefinition] = ConsoleThemeDefinition.builtInThemes
    @Published var currentTheme: ConsoleThemeDefinition

    private let selectedThemeIDKey = "console.selectedThemeID"
    private let fileManager = FileManager.default

    init() {
        let savedID = UserDefaults.standard.string(forKey: "console.selectedThemeID")
        self.currentTheme = ConsoleThemeDefinition.builtInThemes.first(where: { $0.id == savedID })
            ?? .backboneMoonlight
        ensureThemesDirectoryAndSample()
        reloadThemes()
    }

    var themesDirectoryURL: URL? {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Themes", isDirectory: true)
    }

    func selectTheme(id: String) {
        guard let theme = availableThemes.first(where: { $0.id == id }) else { return }
        currentTheme = theme
        UserDefaults.standard.set(theme.id, forKey: selectedThemeIDKey)
    }

    func cycleTheme(forward: Bool = true) {
        guard !availableThemes.isEmpty else { return }
        let currentIndex = availableThemes.firstIndex(where: { $0.id == currentTheme.id }) ?? 0
        let delta = forward ? 1 : -1
        let nextIndex = (currentIndex + delta + availableThemes.count) % availableThemes.count
        selectTheme(id: availableThemes[nextIndex].id)
    }

    func reloadThemes() {
        var loaded = ConsoleThemeDefinition.builtInThemes
        if let dirURL = themesDirectoryURL,
           let urls = try? fileManager.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil) {
            let decoder = JSONDecoder()
            for url in urls where url.pathExtension.lowercased() == "json" {
                // Skip schema reference file
                if url.lastPathComponent.hasPrefix("README") { continue }
                guard let data = try? Data(contentsOf: url),
                      let customTheme = try? decoder.decode(ConsoleThemeDefinition.self, from: data) else {
                    continue
                }
                if let existingIndex = loaded.firstIndex(where: { $0.id == customTheme.id }) {
                    loaded[existingIndex] = customTheme
                } else {
                    loaded.append(customTheme)
                }
            }
        }

        availableThemes = loaded
        let savedID = UserDefaults.standard.string(forKey: selectedThemeIDKey) ?? currentTheme.id
        if let matched = loaded.first(where: { $0.id == savedID }) {
            currentTheme = matched
        } else {
            currentTheme = .backboneMoonlight
        }
    }

    private func ensureThemesDirectoryAndSample() {
        guard let dirURL = themesDirectoryURL else { return }
        if !fileManager.fileExists(atPath: dirURL.path) {
            try? fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
        }
        let sampleURL = dirURL.appendingPathComponent("README-ThemeSchema.json.example")
        if !fileManager.fileExists(atPath: sampleURL.path) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let sampleData = try? encoder.encode(ConsoleThemeDefinition.backboneMoonlight) {
                try? sampleData.write(to: sampleURL, options: .atomic)
            }
        }
    }
}
