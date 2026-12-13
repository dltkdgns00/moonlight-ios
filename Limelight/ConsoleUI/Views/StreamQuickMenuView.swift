//
//  StreamQuickMenuView.swift
//  Moonlight
//
//  In-stream Home button radial hold gauge & Zero-Touch Console Quick Menu overlay.
//

import GameController
import SwiftUI
import UIKit

// MARK: - Quick Menu Observable State

enum QuickMenuActionKind: Equatable {
    case resumeGame
    case toggleStats
    case toggleKeyboard
    case sendSavedPIN
    case cycleOSC
    case sendHostGuide
    case disconnectToLauncher
    case quitAppAndDisconnect
    case shutdownPCAndDisconnect
}

struct QuickMenuItem: Identifiable, Equatable {
    let id: String
    let kind: QuickMenuActionKind
    let title: String
    let subtitle: String?
    let badgeText: String?
    let systemImage: String
    let isDestructive: Bool
}

struct StreamStatsSnapshot: Equatable {
    let resolution: String
    let fpsText: String
    let codecBadge: String
    let rttMs: Int?
    let varianceMs: Int?
    let dropText: String?
    let hostAvgText: String?
    let rawFallback: String

    static func parse(from rawText: String) -> StreamStatsSnapshot {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var resolution = ""
        var fpsText = ""
        var codecBadge = ""
        var rttMs: Int? = nil
        var varianceMs: Int? = nil
        var dropText: String? = nil
        var hostAvgText: String? = nil

        for line in lines {
            if line.hasPrefix("Video stream:") {
                if let match = firstMatch(#"(\d+x\d+)\s+([0-9.]+)\s+FPS\s+\(Codec:\s*([^)]+)\)"#, in: line) {
                    resolution = match[1].replacingOccurrences(of: "x", with: "×")
                    if let fpsVal = Double(match[2]) {
                        fpsText = "\(Int(round(fpsVal))) FPS"
                    } else {
                        fpsText = "\(match[2]) FPS"
                    }
                    codecBadge = shortenCodec(match[3])
                }
            } else if line.contains("Frames dropped") {
                if let match = firstMatch(#"([0-9.]+)%"#, in: line) {
                    if let pct = Double(match[1]) {
                        dropText = String(format: "%.1f%%", pct)
                    } else {
                        dropText = "\(match[1])%"
                    }
                }
            } else if line.contains("Average network latency:") {
                if let match = firstMatch(#"(\d+)\s*ms"#, in: line), let rtt = Int(match[1]) {
                    rttMs = rtt
                }
                if let varMatch = firstMatch(#"variance:\s*(\d+)\s*ms"#, in: line), let variance = Int(varMatch[1]) {
                    varianceMs = variance
                }
            } else if line.contains("Host processing latency") {
                if let match = firstMatch(#"([0-9.]+)/([0-9.]+)/([0-9.]+)\s*ms"#, in: line) {
                    hostAvgText = "\(match[3])ms"
                }
            }
        }

        return StreamStatsSnapshot(
            resolution: resolution,
            fpsText: fpsText,
            codecBadge: codecBadge,
            rttMs: rttMs,
            varianceMs: varianceMs,
            dropText: dropText,
            hostAvgText: hostAvgText,
            rawFallback: rawText
        )
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange) else { return nil }
        var groups: [String] = []
        for idx in 0..<match.numberOfRanges {
            let r = match.range(at: idx)
            if r.location != NSNotFound, let swiftRange = Range(r, in: text) {
                groups.append(String(text[swiftRange]))
            } else {
                groups.append("")
            }
        }
        return groups
    }

    private static func shortenCodec(_ raw: String) -> String {
        let lower = raw.lowercased()
        let isHDR = lower.contains("hdr")
        let is10Bit = lower.contains("main 10") || lower.contains("10-bit")
        if lower.contains("av1") {
            if isHDR { return "AV1 HDR" }
            return is10Bit ? "AV1 10b" : "AV1"
        }
        if lower.contains("hevc") || lower.contains("h265") || lower.contains("h.265") {
            if isHDR { return "HEVC HDR" }
            return is10Bit ? "HEVC 10b" : "HEVC"
        }
        if lower.contains("264") || lower.contains("avc") {
            return "H.264"
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class StreamQuickMenuState: ObservableObject {
    @Published var appName: String
    @Published var isHoldingHome: Bool = false
    @Published var holdProgress: Double = 0.0
    @Published var isMenuOpen: Bool = false
    @Published var selectedIndex: Int = 0
    @Published var statsEnabled: Bool
    @Published var statsSnapshot: StreamStatsSnapshot? = nil
    @Published var connectionWarning: String? = nil
    @Published var keyboardVisible: Bool = false
    @Published var oscLevelRaw: Int
    @Published var swapABXY: Bool
    @Published var controllerSnapshot: ControllerHardwareSnapshot
    @Published var hasSavedPIN: Bool
    @Published var hasShutdownURL: Bool
    @Published var confirmingShutdown: Bool = false
    @Published var statusBanner: String? = nil

    init(
        appName: String,
        statsEnabled: Bool,
        oscLevelRaw: Int,
        swapABXY: Bool,
        hostUUID: String?
    ) {
        self.appName = appName
        self.statsEnabled = statsEnabled
        self.oscLevelRaw = oscLevelRaw
        self.swapABXY = swapABXY

        let primary = GCController.controllers().first(where: { $0.extendedGamepad != nil })
        self.controllerSnapshot = ControllerHardwareSnapshot.capture(from: primary)

        if let hostUUID {
            self.hasSavedPIN = ConsolePinKeychain.hasPIN(for: hostUUID)
            let shutdownMap = (UserDefaults.standard.dictionary(forKey: HostHTTPActionKind.shutdown.defaultsKey) as? [String: String]) ?? [:]
            if let raw = shutdownMap[hostUUID]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let url = URL(string: raw),
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               url.host != nil {
                self.hasShutdownURL = true
            } else {
                self.hasShutdownURL = false
            }
        } else {
            self.hasSavedPIN = false
            self.hasShutdownURL = false
        }
    }

    var oscDisplayLabel: String {
        switch oscLevelRaw {
        case 0: return "꺼짐"
        case 2: return "간단히"
        case 3: return "전체"
        default: return "자동"
        }
    }

    var menuItems: [QuickMenuItem] {
        var items: [QuickMenuItem] = [
            QuickMenuItem(
                id: "resume",
                kind: .resumeGame,
                title: "게임으로 돌아가기",
                subtitle: nil,
                badgeText: nil,
                systemImage: "play.fill",
                isDestructive: false
            ),
            QuickMenuItem(
                id: "stats",
                kind: .toggleStats,
                title: "성능 통계 오버레이",
                subtitle: "해상도 · FPS · 네트워크 RTT",
                badgeText: statsEnabled ? "켜짐" : "꺼짐",
                systemImage: "waveform.path.ecg",
                isDestructive: false
            ),
            QuickMenuItem(
                id: "keyboard",
                kind: .toggleKeyboard,
                title: "소프트 키보드",
                subtitle: "가상 키보드 및 툴바 열기/닫기",
                badgeText: keyboardVisible ? "열림" : "꺼짐",
                systemImage: "keyboard",
                isDestructive: false
            )
        ]

        if hasSavedPIN {
            items.append(
                QuickMenuItem(
                    id: "pin",
                    kind: .sendSavedPIN,
                    title: "Windows PIN 바로 입력",
                    subtitle: "저장된 PIN + Enter 전송",
                    badgeText: "PIN",
                    systemImage: "lock.open.fill",
                    isDestructive: false
                )
            )
        }

        items.append(
            QuickMenuItem(
                id: "osc",
                kind: .cycleOSC,
                title: "온스크린 터치 컨트롤",
                subtitle: "패드 오버레이 단계 전환",
                badgeText: oscDisplayLabel,
                systemImage: "gamecontroller",
                isDestructive: false
            )
        )

        items.append(
            QuickMenuItem(
                id: "guide",
                kind: .sendHostGuide,
                title: "호스트 Guide 버튼 전송",
                subtitle: "Steam 오버레이 / Xbox Game Bar",
                badgeText: nil,
                systemImage: "dot.radiowaves.left.and.right",
                isDestructive: false
            )
        )

        items.append(
            QuickMenuItem(
                id: "disconnect",
                kind: .disconnectToLauncher,
                title: "스트리밍 연결 해제",
                subtitle: "BB Moonlight 런처로 복귀",
                badgeText: nil,
                systemImage: "rectangle.portrait.and.arrow.right",
                isDestructive: false
            )
        )

        items.append(
            QuickMenuItem(
                id: "quit_app",
                kind: .quitAppAndDisconnect,
                title: "실행 중인 앱 종료 후 복귀",
                subtitle: "호스트 게임을 완전히 종료",
                badgeText: nil,
                systemImage: "xmark.octagon.fill",
                isDestructive: true
            )
        )

        if hasShutdownURL {
            items.append(
                QuickMenuItem(
                    id: "shutdown",
                    kind: .shutdownPCAndDisconnect,
                    title: confirmingShutdown ? "정말 PC를 원격 종료할까요?" : "호스트 PC 원격 종료 (HTTP)",
                    subtitle: confirmingShutdown ? "한 번 더 선택하면 즉시 종료합니다" : "등록된 HTTP 종료 요청 실행",
                    badgeText: confirmingShutdown ? "확인" : nil,
                    systemImage: "power",
                    isDestructive: true
                )
            )
        }

        return items
    }
}

// MARK: - Home Button Circular Hold Gauge UI

struct StreamHomeHoldGaugeView: View {
    @ObservedObject var state: StreamQuickMenuState

    var body: some View {
        let brandColor = state.controllerSnapshot.brand.brandAccentColor

        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.black.opacity(0.76))
                    .frame(width: 86, height: 86)
                    .shadow(color: .black.opacity(0.65), radius: 18, y: 6)

                Circle()
                    .stroke(Color.white.opacity(0.16), lineWidth: 5)
                    .frame(width: 78, height: 78)

                Circle()
                    .trim(from: 0, to: CGFloat(max(0.02, min(1.0, state.holdProgress))))
                    .stroke(
                        AngularGradient(
                            colors: [brandColor.opacity(0.75), brandColor, .white.opacity(0.95)],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                    )
                    .frame(width: 78, height: 78)
                    .rotationEffect(.degrees(-90))

                ControllerBrandEmblem(
                    brand: state.controllerSnapshot.brand,
                    size: 34,
                    tintColor: state.controllerSnapshot.brand == .generic ? .white : nil
                )
                .shadow(color: brandColor.opacity(0.45), radius: 6)
                .scaleEffect(0.96 + 0.08 * state.holdProgress)
            }

            Text(state.holdProgress >= 0.98 ? "퀵 메뉴 열림" : "퀵 메뉴 열기...")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.74), in: Capsule())
                .overlay(Capsule().strokeBorder(brandColor.opacity(0.55), lineWidth: 0.9))
        }
        .transition(.scale(scale: 0.88).combined(with: .opacity))
    }
}

// MARK: - Top-Left Sleek Stats & Connection HUD

struct StreamStatsHUDView: View {
    let stats: StreamStatsSnapshot?
    let warning: String?

    private var rttDotColor: Color {
        guard let rtt = stats?.rttMs else { return Color.gray }
        if rtt <= 15 { return Color(red: 0.22, green: 0.86, blue: 0.45) }
        if rtt <= 35 { return Color(red: 1.0, green: 0.72, blue: 0.18) }
        return Color(red: 1.0, green: 0.34, blue: 0.34)
    }

    var body: some View {
        if let stats {
            if stats.resolution.isEmpty && stats.fpsText.isEmpty {
                Text(stats.rawFallback)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                    )
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(rttDotColor)
                                .frame(width: 6.5, height: 6.5)
                            Text(stats.rttMs.map { "\($0)ms" } ?? "--")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                        }

                        if !stats.fpsText.isEmpty {
                            Text("·")
                                .foregroundColor(.white.opacity(0.35))
                            Text(stats.fpsText)
                                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                .foregroundColor(.white)
                        }

                        if !stats.resolution.isEmpty {
                            Text("·")
                                .foregroundColor(.white.opacity(0.35))
                            Text(stats.resolution)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.84))
                        }

                        if !stats.codecBadge.isEmpty {
                            Text(stats.codecBadge)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(Color(red: 1.0, green: 0.48, blue: 0.25))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color(red: 1.0, green: 0.353, blue: 0.122).opacity(0.18), in: Capsule())
                        }
                    }

                    let secondaryParts = buildSecondaryParts(stats)
                    if !secondaryParts.isEmpty {
                        Text(secondaryParts.joined(separator: " · "))
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundColor(.white.opacity(0.64))
                    }
                }
                .padding(.horizontal, 10.5)
                .padding(.vertical, 6.5)
                .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )
            }
        } else if let warning, !warning.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Color(red: 1.0, green: 0.72, blue: 0.18))
                Text(warning.replacingOccurrences(of: "\n", with: " · "))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.white.opacity(0.94))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.72), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color(red: 1.0, green: 0.72, blue: 0.18).opacity(0.5), lineWidth: 0.8)
            )
        }
    }

    private func buildSecondaryParts(_ stats: StreamStatsSnapshot) -> [String] {
        var parts: [String] = []
        if let host = stats.hostAvgText {
            parts.append("Host \(host)")
        }
        if let jitter = stats.varianceMs {
            parts.append("Jitter \(jitter)ms")
        }
        if let drop = stats.dropText {
            parts.append("Drop \(drop)")
        }
        return parts
    }
}

// MARK: - Right-Edge Console Quick Menu Sidebar

struct StreamQuickMenuOverlayView: View {
    @ObservedObject var state: StreamQuickMenuState
    let onSelectAction: (QuickMenuActionKind) -> Void
    let onClose: () -> Void

    private let theme = ConsoleThemeDefinition.backboneMoonlight

    var body: some View {
        let items = state.menuItems
        let ps = state.controllerSnapshot.usesPlayStationGlyphs
        let swap = state.swapABXY

        ZStack {
            if state.statsSnapshot != nil || state.connectionWarning != nil {
                StreamStatsHUDView(
                    stats: state.statsSnapshot,
                    warning: state.connectionWarning
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.top, 12)
                .padding(.leading, 14)
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if state.isHoldingHome && !state.isMenuOpen {
                StreamHomeHoldGaugeView(state: state)
            }

            if state.isMenuOpen {
                Color.black.opacity(0.46)
                    .ignoresSafeArea()
                    .onTapGesture {
                        onClose()
                    }
                    .transition(.opacity)

                HStack(spacing: 0) {
                    Spacer()

                    VStack(alignment: .leading, spacing: 10) {
                        // Header: App Name + Hardware Pill
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text("QUICK MENU")
                                    .font(.system(size: 10, weight: .black))
                                    .tracking(1.0)
                                    .foregroundColor(theme.brandAccentColor)

                                Spacer()

                                Button {
                                    onClose()
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 18))
                                        .foregroundColor(theme.textSecondaryColor)
                                }
                                .buttonStyle(.plain)
                            }

                            Text(state.appName)
                                .font(.system(size: 16.5, weight: .heavy))
                                .foregroundColor(.white)
                                .lineLimit(1)

                            if state.controllerSnapshot.isConnected {
                                HStack(spacing: 6) {
                                    ControllerBrandEmblem(
                                        brand: state.controllerSnapshot.brand,
                                        size: 13,
                                        tintColor: state.controllerSnapshot.brand == .generic ? theme.onlineColor : nil
                                    )
                                    Text(state.controllerSnapshot.displayName)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(theme.textPrimaryColor)
                                        .lineLimit(1)

                                    ControllerConnectionBadge(
                                        connectionType: state.controllerSnapshot.connectionType,
                                        accentColor: state.controllerSnapshot.brand.brandAccentColor
                                    )

                                    ControllerBatteryView(
                                        batteryLevel: state.controllerSnapshot.batteryLevel,
                                        batteryState: state.controllerSnapshot.batteryState,
                                        connectionType: state.controllerSnapshot.connectionType,
                                        theme: theme
                                    )
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }

                        if let banner = state.statusBanner {
                            Text(banner)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.brandAccentColor.opacity(0.24), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(theme.brandAccentColor.opacity(0.6), lineWidth: 0.8)
                                )
                        }

                        Divider()
                            .background(Color.white.opacity(0.14))

                        // Zero-Touch Scrollable Action List
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(spacing: 6) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                        let isFocused = (idx == state.selectedIndex)
                                        QuickMenuRowView(
                                            item: item,
                                            isFocused: isFocused,
                                            theme: theme
                                        )
                                        .id(item.id)
                                        .onTapGesture {
                                            state.selectedIndex = idx
                                            onSelectAction(item.kind)
                                        }
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .onChange(of: state.selectedIndex) { newIdx in
                                if items.indices.contains(newIdx) {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        proxy.scrollTo(items[newIdx].id, anchor: .center)
                                    }
                                }
                            }
                        }

                        // Footer Button Prompts
                        HStack(spacing: 12) {
                            PromptHintItem(kind: .a, title: "실행", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                                if items.indices.contains(state.selectedIndex) {
                                    onSelectAction(items[state.selectedIndex].kind)
                                }
                            }
                            Spacer()
                            PromptHintItem(kind: .b, title: "닫기", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                                onClose()
                            }
                        }
                        .padding(.top, 2)
                    }
                    .padding(16)
                    .frame(width: 318)
                    .frame(maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.94))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.72), radius: 28, x: -6)
                    .padding(.vertical, 12)
                    .padding(.trailing, 14)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: state.isMenuOpen)
        .animation(.easeOut(duration: 0.14), value: state.isHoldingHome)
    }
}

private struct QuickMenuRowView: View {
    let item: QuickMenuItem
    let isFocused: Bool
    let theme: ConsoleThemeDefinition

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.systemImage)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundColor(item.isDestructive ? theme.offlineColor : (isFocused ? theme.brandAccentColor : theme.textSecondaryColor))
                .frame(width: 22, alignment: .center)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(item.title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(item.isDestructive ? theme.offlineColor : .white)
                    .lineLimit(1)
                if let sub = item.subtitle {
                    Text(sub)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(theme.textMutedColor)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let badge = item.badgeText {
                Text(badge)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(item.isDestructive ? .white : theme.textPrimaryColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule().fill(
                            item.isDestructive
                            ? theme.offlineColor
                            : (isFocused ? theme.brandAccentColor : Color.white.opacity(0.12))
                        )
                    )
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8.5)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isFocused ? Color.white.opacity(0.14) : Color.white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isFocused ? (item.isDestructive ? theme.offlineColor : Color.white) : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
    }
}

// MARK: - PassThrough Hosting View (0% touch interference when closed)

private final class PassThroughHostingView: UIView {
    var shouldInterceptTouches: (() -> Bool)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard shouldInterceptTouches?() == true else {
            return nil
        }
        return super.hitTest(point, with: event)
    }
}

// MARK: - Objective-C Coordinator Bridge for StreamFrameViewController

@objc final class StreamQuickMenuCoordinator: NSObject {
    @objc static var activeHostUUID: String?

    @objc let containerView: UIView
    private let state: StreamQuickMenuState
    private let hostingController: UIHostingController<StreamQuickMenuOverlayView>

    private var holdTimer: Timer?
    private var holdStartDate: Date?
    private var holdFromHomeButton: Bool = false
    private var midpointHapticFired: Bool = false
    private var holdTriggeredOpen: Bool = false
    private let holdDurationSeconds: TimeInterval = 0.72

    private var navRepeatDirection: Int = 0
    private var navRepeatTimer: Timer?
    private var navRepeatStepCount: Int = 0

    private let selectionHaptic = UISelectionFeedbackGenerator()
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)

    @objc var onMenuActiveChanged: ((Bool) -> Void)?
    @objc var onShortHomeTap: (() -> Void)?
    @objc var onToggleStats: ((Bool) -> Void)?
    @objc var onToggleKeyboard: (() -> Bool)?
    @objc var onSendSavedPIN: ((String) -> Void)?
    @objc var onCycleOSC: (() -> Int)?
    @objc var onDisconnect: (() -> Void)?
    @objc var onQuitAppAndDisconnect: (() -> Void)?
    @objc var onShutdownPCAndDisconnect: (() -> Void)?

    @objc init(
        appName: String,
        statsEnabled: Bool,
        oscLevelRaw: Int,
        swapABXY: Bool
    ) {
        let state = StreamQuickMenuState(
            appName: appName,
            statsEnabled: statsEnabled,
            oscLevelRaw: oscLevelRaw,
            swapABXY: swapABXY,
            hostUUID: StreamQuickMenuCoordinator.activeHostUUID
        )
        self.state = state

        let passThrough = PassThroughHostingView(frame: .zero)
        passThrough.backgroundColor = .clear
        passThrough.translatesAutoresizingMaskIntoConstraints = false
        self.containerView = passThrough

        var coordinatorRef: StreamQuickMenuCoordinator?
        let rootView = StreamQuickMenuOverlayView(
            state: state,
            onSelectAction: { kind in
                coordinatorRef?.performAction(kind)
            },
            onClose: {
                coordinatorRef?.closeMenu()
            }
        )
        self.hostingController = UIHostingController(rootView: rootView)
        self.hostingController.view.backgroundColor = .clear
        self.hostingController.view.translatesAutoresizingMaskIntoConstraints = false

        super.init()
        coordinatorRef = self

        passThrough.shouldInterceptTouches = { [weak self] in
            self?.state.isMenuOpen == true
        }

        passThrough.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: passThrough.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: passThrough.bottomAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: passThrough.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: passThrough.trailingAnchor)
        ])

        selectionHaptic.prepare()
        lightImpact.prepare()
        mediumImpact.prepare()
    }

    @objc func attach(to parentViewController: UIViewController) {
        parentViewController.addChild(hostingController)
        parentViewController.view.addSubview(containerView)
        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: parentViewController.view.topAnchor),
            containerView.bottomAnchor.constraint(equalTo: parentViewController.view.bottomAnchor),
            containerView.leadingAnchor.constraint(equalTo: parentViewController.view.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: parentViewController.view.trailingAnchor)
        ])
        hostingController.didMove(toParent: parentViewController)
    }

    @objc func updateHoldState(_ holding: Bool, controller: GCController?, fromHomeButton: Bool) {
        if let controller {
            state.controllerSnapshot = ControllerHardwareSnapshot.capture(from: controller)
        } else if let primary = GCController.controllers().first(where: { $0.extendedGamepad != nil }) {
            state.controllerSnapshot = ControllerHardwareSnapshot.capture(from: primary)
        }

        if holding {
            if state.isMenuOpen {
                return
            }
            guard !state.isHoldingHome else { return }

            holdFromHomeButton = fromHomeButton
            holdTriggeredOpen = false
            midpointHapticFired = false
            holdStartDate = Date()
            state.holdProgress = 0.02
            state.isHoldingHome = true

            holdTimer?.invalidate()
            holdTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                self?.tickHoldGauge()
            }
        } else {
            let releasedProgress = state.holdProgress
            let wasFromHome = holdFromHomeButton
            let didOpen = holdTriggeredOpen

            stopHoldGauge()

            if !didOpen && wasFromHome && releasedProgress < 0.58 && !state.isMenuOpen {
                onShortHomeTap?()
            }
        }
    }

    private func tickHoldGauge() {
        guard let start = holdStartDate else {
            stopHoldGauge()
            return
        }
        let elapsed = Date().timeIntervalSince(start)
        let progress = min(1.0, elapsed / holdDurationSeconds)
        state.holdProgress = progress

        if progress >= 0.45 && !midpointHapticFired {
            midpointHapticFired = true
            lightImpact.impactOccurred()
        }

        if progress >= 1.0 {
            holdTriggeredOpen = true
            stopHoldGauge()
            openMenu()
        }
    }

    private func stopHoldGauge() {
        holdTimer?.invalidate()
        holdTimer = nil
        holdStartDate = nil
        state.isHoldingHome = false
        state.holdProgress = 0.0
    }

    @objc func openMenu() {
        stopNavRepeat()
        if let primary = GCController.controllers().first(where: { $0.extendedGamepad != nil }) {
            state.controllerSnapshot = ControllerHardwareSnapshot.capture(from: primary)
        }
        state.confirmingShutdown = false
        state.statusBanner = nil
        state.selectedIndex = 0
        state.isMenuOpen = true
        mediumImpact.impactOccurred()
        ConsoleSoundEngine.shared.play(.confirm)
        onMenuActiveChanged?(true)
    }

    @objc func closeMenu() {
        stopNavRepeat()
        guard state.isMenuOpen else { return }
        state.confirmingShutdown = false
        state.statusBanner = nil
        state.isMenuOpen = false
        ConsoleSoundEngine.shared.play(.cancel)
        onMenuActiveChanged?(false)
    }

    @objc func syncKeyboardVisible(_ visible: Bool) {
        state.keyboardVisible = visible
    }

    @objc func updateOverlayText(_ text: String?, isStats: Bool) {
        guard let text, !text.isEmpty else {
            state.statsSnapshot = nil
            state.connectionWarning = nil
            return
        }
        if isStats {
            state.statsSnapshot = StreamStatsSnapshot.parse(from: text)
            state.connectionWarning = nil
        } else {
            state.connectionWarning = text
        }
    }

    @objc func updateVerticalHoldDirection(_ direction: Int) {
        guard state.isMenuOpen else {
            stopNavRepeat()
            return
        }
        guard direction != navRepeatDirection else { return }

        stopNavRepeat()
        navRepeatDirection = direction
        guard direction != 0 else { return }

        handleGamepadCommand(direction < 0 ? 0 : 1)
        scheduleNavRepeat(direction: direction, delay: 0.22)
    }

    private func scheduleNavRepeat(direction: Int, delay: TimeInterval) {
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.fireNavRepeatStep(direction: direction)
        }
        RunLoop.main.add(timer, forMode: .common)
        navRepeatTimer = timer
    }

    private func fireNavRepeatStep(direction: Int) {
        guard state.isMenuOpen, navRepeatDirection == direction, direction != 0 else {
            stopNavRepeat()
            return
        }
        if let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil })?.extendedGamepad {
            let stickY = pad.leftThumbstick.yAxis.value
            let holdingUp = pad.dpad.up.isPressed || pad.dpad.yAxis.value > 0.35 || stickY > 0.30
            let holdingDown = pad.dpad.down.isPressed || pad.dpad.yAxis.value < -0.35 || stickY < -0.30
            if (direction < 0 && !holdingUp) || (direction > 0 && !holdingDown) {
                stopNavRepeat()
                return
            }
        }

        navRepeatStepCount += 1
        handleGamepadCommand(direction < 0 ? 0 : 1)

        let nextInterval: TimeInterval = navRepeatStepCount >= 5 ? 0.065 : 0.095
        scheduleNavRepeat(direction: direction, delay: nextInterval)
    }

    private func stopNavRepeat() {
        navRepeatTimer?.invalidate()
        navRepeatTimer = nil
        navRepeatDirection = 0
        navRepeatStepCount = 0
    }

    @objc func handleGamepadCommand(_ code: Int) {
        guard state.isMenuOpen else { return }
        let items = state.menuItems
        guard !items.isEmpty else { return }

        switch code {
        case 0: // Up
            if state.selectedIndex > 0 {
                state.selectedIndex -= 1
                state.confirmingShutdown = false
                selectionHaptic.selectionChanged()
                ConsoleSoundEngine.shared.play(.navigate)
            }
        case 1: // Down
            if state.selectedIndex < items.count - 1 {
                state.selectedIndex += 1
                state.confirmingShutdown = false
                selectionHaptic.selectionChanged()
                ConsoleSoundEngine.shared.play(.navigate)
            }
        case 4: // Confirm (A)
            if items.indices.contains(state.selectedIndex) {
                performAction(items[state.selectedIndex].kind)
            }
        case 5: // Cancel / Close (B / Menu)
            closeMenu()
        default:
            break
        }
    }

    private func performAction(_ kind: QuickMenuActionKind) {
        if kind != .shutdownPCAndDisconnect {
            state.confirmingShutdown = false
        }

        switch kind {
        case .resumeGame:
            closeMenu()

        case .toggleStats:
            state.statsEnabled.toggle()
            ConsoleSoundEngine.shared.play(.action)
            onToggleStats?(state.statsEnabled)

        case .toggleKeyboard:
            let nowVisible = onToggleKeyboard?() ?? !state.keyboardVisible
            state.keyboardVisible = nowVisible
            closeMenu()

        case .sendSavedPIN:
            guard let uuid = StreamQuickMenuCoordinator.activeHostUUID,
                  let pin = ConsolePinKeychain.loadPIN(for: uuid),
                  !pin.isEmpty else {
                state.statusBanner = "저장된 Windows PIN이 없습니다."
                return
            }
            ConsoleSoundEngine.shared.play(.confirm)
            closeMenu()
            onSendSavedPIN?(pin)

        case .cycleOSC:
            if let nextLevel = onCycleOSC?() {
                state.oscLevelRaw = nextLevel
            }
            ConsoleSoundEngine.shared.play(.action)

        case .sendHostGuide:
            ConsoleSoundEngine.shared.play(.action)
            closeMenu()
            onShortHomeTap?()

        case .disconnectToLauncher:
            ConsoleSoundEngine.shared.play(.cancel)
            closeMenu()
            onDisconnect?()

        case .quitAppAndDisconnect:
            ConsoleSoundEngine.shared.play(.action)
            state.statusBanner = "호스트 게임을 종료하고 복귀하는 중..."
            onQuitAppAndDisconnect?()

        case .shutdownPCAndDisconnect:
            if !state.confirmingShutdown {
                state.confirmingShutdown = true
                lightImpact.impactOccurred()
                ConsoleSoundEngine.shared.play(.action)
                return
            }
            executeHTTPShutdownAndDisconnect()
        }
    }

    private func executeHTTPShutdownAndDisconnect() {
        guard let uuid = StreamQuickMenuCoordinator.activeHostUUID,
              let map = UserDefaults.standard.dictionary(forKey: HostHTTPActionKind.shutdown.defaultsKey) as? [String: String],
              let urlString = map[uuid]?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: urlString) else {
            state.statusBanner = "HTTP 종료 URL을 찾을 수 없습니다."
            return
        }

        state.statusBanner = "원격 종료 요청 전송 중..."
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "GET"

        URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.state.statusBanner = "종료 요청 실패: \(error.localizedDescription)"
                    return
                }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 200
                if (200...299).contains(code) {
                    self.closeMenu()
                    self.onShutdownPCAndDisconnect?()
                } else {
                    self.state.statusBanner = "원격 종료 응답 오류 (HTTP \(code))"
                }
            }
        }.resume()
    }

    @objc func cleanup() {
        stopHoldGauge()
        stopNavRepeat()
        state.isMenuOpen = false
        onMenuActiveChanged = nil
        onShortHomeTap = nil
        onToggleStats = nil
        onToggleKeyboard = nil
        onSendSavedPIN = nil
        onCycleOSC = nil
        onDisconnect = nil
        onQuitAppAndDisconnect = nil
        onShutdownPCAndDisconnect = nil
        if hostingController.parent != nil {
            hostingController.willMove(toParent: nil)
            hostingController.view.removeFromSuperview()
            hostingController.removeFromParent()
        }
        containerView.removeFromSuperview()
    }
}
