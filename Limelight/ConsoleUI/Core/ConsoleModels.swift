//
//  ConsoleModels.swift
//  Moonlight
//
//  State models for the Backbone Moonlight console launcher.
//

import Foundation
import Security
import SwiftUI
import UIKit

enum ConsoleL10n {
    static var isKorean: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("ko") ?? true
    }

    static func t(_ ko: String, _ en: String) -> String {
        isKorean ? ko : en
    }
}

struct ConsoleDeviceProfile {
    let fullWidth: Int
    let fullHeight: Int
    let targetFPS: Int
    let supportsHDR: Bool
    let preferredCodecLabel: String

    static var current: ConsoleDeviceProfile {
        let dims = ConsoleSettingsState.dimensions(for: .fullScreen, customWidth: 0, customHeight: 0)
        let maxFPS = ConsoleStreamHelper.maximumDisplayFPS()
        let targetFPS = maxFPS >= 120 ? 120 : 60
        let supportsHDR = ConsoleStreamHelper.supportsHDR10()
        let codec: String
        if ConsoleStreamHelper.supportsHardwareAV1() {
            codec = "AV1"
        } else if ConsoleStreamHelper.supportsHardwareHEVC() {
            codec = "HEVC"
        } else {
            codec = "H.264"
        }
        return ConsoleDeviceProfile(
            fullWidth: dims.0,
            fullHeight: dims.1,
            targetFPS: targetFPS,
            supportsHDR: supportsHDR,
            preferredCodecLabel: codec
        )
    }

    var shortTitle: String {
        ConsoleL10n.t("내 기기 최적 프리셋", "Optimal Device Preset")
    }

    var rowTitle: String {
        ConsoleL10n.t("내 기기 자동 최적화 원클릭 프리셋", "Auto-Detected Device Optimal Preset")
    }

    var rowSubtitle: String {
        var parts = ["Full (\(fullWidth)×\(fullHeight))", "\(targetFPS) FPS", preferredCodecLabel]
        if supportsHDR {
            parts.append("HDR10")
        }
        parts.append(ConsoleL10n.t("최저 지연", "Low Latency"))
        parts.append(ConsoleL10n.t("온스크린 패드 끔", "OSC Off"))
        return parts.joined(separator: " · ")
    }

    var toastSummary: String {
        var parts = ["Full", "\(targetFPS)FPS"]
        if supportsHDR {
            parts.append("HDR10")
        }
        parts.append(preferredCodecLabel)
        return ConsoleL10n.t(
            "내 기기 최적 프리셋 적용 (\(parts.joined(separator: " · ")))",
            "Device Preset Applied (\(parts.joined(separator: " · ")))"
        )
    }
}

enum ConsolePinKeychain {
    private static let service = "kr.sldev.moonlight.hostpin"

    static func hasPIN(for hostUUID: String) -> Bool {
        guard let pin = loadPIN(for: hostUUID) else { return false }
        return !pin.isEmpty
    }

    static func loadPIN(for hostUUID: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: hostUUID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let pin = String(data: data, encoding: .utf8),
              !pin.isEmpty else {
            return nil
        }
        return pin
    }

    static func savePIN(_ pin: String, for hostUUID: String) {
        if pin.isEmpty {
            deletePIN(for: hostUUID)
            return
        }
        guard let data = pin.data(using: .utf8) else { return }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: hostUUID
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery.merge(attributes) { _, new in new }
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    static func deletePIN(for hostUUID: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: hostUUID
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum ConsoleSteamGridDBKeychain {
    private static let service = "kr.sldev.moonlight.steamgriddb"
    private static let account = "apiKey"

    static func hasAPIKey() -> Bool {
        guard let key = loadAPIKey() else { return false }
        return !key.isEmpty
    }

    static func loadAPIKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else {
            return nil
        }
        return key
    }

    static func saveAPIKey(_ apiKey: String) {
        if apiKey.isEmpty {
            deleteAPIKey()
            return
        }
        guard let data = apiKey.data(using: .utf8) else { return }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery.merge(attributes) { _, new in new }
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    static func deleteAPIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum LibraryFilterTab: String, CaseIterable, Identifiable {
    case all = "전체"
    case recent = "최근 플레이"
    case favorites = "즐겨찾기"
    case hidden = "숨긴 게임"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .recent: return "clock.fill"
        case .favorites: return "star.fill"
        case .hidden: return "eye.slash.fill"
        }
    }
}

enum HostConnectionState: Equatable {
    case unknown
    case offline
    case online

    var label: String {
        switch self {
        case .unknown: return "연결 확인 중"
        case .offline: return "오프라인"
        case .online: return "온라인"
        }
    }
}

enum HostPairStatus: Equatable {
    case unknown
    case unpaired
    case paired
}

enum HostHTTPActionKind: Equatable {
    case wol
    case shutdown

    var defaultsKey: String {
        switch self {
        case .wol: return "console.customWolURLByHost"
        case .shutdown: return "console.customShutdownURLByHost"
        }
    }

    var label: String {
        switch self {
        case .wol: return "HTTP WOL URL"
        case .shutdown: return "HTTP 종료 URL"
        }
    }

    var promptTitle: String {
        "\(label) 설정"
    }

    var promptPlaceholder: String {
        switch self {
        case .wol: return "https://example.com/wol?token=..."
        case .shutdown: return "https://example.com/off?token=..."
        }
    }

    var promptMessage: String {
        switch self {
        case .wol:
            return "PC가 꺼져 있을 때 X 버튼으로 호출할 HTTP WOL URL을 입력해 주세요. (기기에만 로컬 저장됩니다)"
        case .shutdown:
            return "원격으로 PC를 끌 때 호출할 HTTP 종료 URL을 입력해 주세요. (기기에만 로컬 저장됩니다)"
        }
    }

    var actionDisplayName: String {
        switch self {
        case .wol: return "HTTP WOL"
        case .shutdown: return "HTTP 원격 종료"
        }
    }

    var iconName: String {
        switch self {
        case .wol: return "bolt.fill"
        case .shutdown: return "power"
        }
    }
}

struct HostSnapshot: Identifiable, Equatable {
    let uuid: String
    let name: String
    let state: HostConnectionState
    let pairStatus: HostPairStatus
    let activeAddress: String
    let mac: String?
    let currentGameID: String?
    let appCount: Int
    let isNvidia: Bool
    let customWolURL: String?
    let customShutdownURL: String?
    let hasSavedPIN: Bool

    var id: String { uuid }

    var isOnline: Bool { state == .online }
    var isPaired: Bool { pairStatus == .paired }
    var hasValidMAC: Bool {
        guard let mac = mac?.trimmingCharacters(in: .whitespacesAndNewlines),
              !mac.isEmpty,
              mac != "00:00:00:00:00:00" else {
            return false
        }
        return true
    }

    private static func isValidHTTPURL(_ rawValue: String?) -> Bool {
        guard let raw = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              url.host != nil else {
            return false
        }
        return true
    }

    private static func maskedHTTPURLDisplay(_ rawValue: String?) -> String {
        guard let raw = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return "미설정"
        }
        guard var components = URLComponents(string: raw) else {
            return "설정됨"
        }
        if let items = components.queryItems, !items.isEmpty {
            components.queryItems = items.map { item in
                URLQueryItem(name: item.name, value: "••••")
            }
        }
        return components.string ?? raw
    }

    var hasCustomWolURL: Bool {
        Self.isValidHTTPURL(customWolURL)
    }

    var hasCustomShutdownURL: Bool {
        Self.isValidHTTPURL(customShutdownURL)
    }

    var canWakeOnLAN: Bool {
        hasValidMAC || hasCustomWolURL
    }

    var maskedWolURLDisplay: String {
        Self.maskedHTTPURLDisplay(customWolURL)
    }

    var maskedShutdownURLDisplay: String {
        Self.maskedHTTPURLDisplay(customShutdownURL)
    }

    init(host: TemporaryHost, customWolURL: String? = nil, customShutdownURL: String? = nil, hasSavedPIN: Bool = false) {
        self.uuid = host.uuid
        self.name = host.name
        switch host.state {
        case .online:
            self.state = .online
        case .offline:
            self.state = .offline
        default:
            self.state = .unknown
        }
        switch host.pairState {
        case .paired:
            self.pairStatus = .paired
        case .unpaired:
            self.pairStatus = .unpaired
        default:
            self.pairStatus = .unknown
        }
        self.activeAddress = host.activeAddress ?? host.localAddress ?? host.address ?? host.externalAddress ?? ""
        self.mac = host.mac
        self.currentGameID = host.currentGame
        self.appCount = host.appList.count
        self.isNvidia = host.isNvidiaServerSoftware
        self.customWolURL = customWolURL
        self.customShutdownURL = customShutdownURL
        self.hasSavedPIN = hasSavedPIN
    }
}

struct AppItem: Identifiable, Equatable {
    let id: String
    let name: String
    let hostUUID: String
    let hdrSupported: Bool
    let isHidden: Bool
    let isRunning: Bool
    let isFavorite: Bool
    let lastPlayedAt: TimeInterval

    var compositeKey: String { "\(hostUUID):\(id)" }
}

enum ConsoleOverlayMode: Equatable {
    case none
    case hostSwitcher
    case settings
}

struct ConsoleModalAction: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let systemImage: String
    let isDestructive: Bool
    let actionID: String

    static func == (lhs: ConsoleModalAction, rhs: ConsoleModalAction) -> Bool {
        lhs.id == rhs.id &&
        lhs.title == rhs.title &&
        lhs.subtitle == rhs.subtitle &&
        lhs.isDestructive == rhs.isDestructive &&
        lhs.actionID == rhs.actionID
    }
}

enum ConsoleModalState: Equatable {
    case actionSheet(title: String, subtitle: String?, items: [ConsoleModalAction], selectedIndex: Int)
    case pairingPIN(hostName: String, pin: String)
    case alert(title: String, message: String)
}

struct ConsoleToast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let systemImage: String
    let isAccent: Bool
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case video = "비디오 & 화질"
    case inputAudio = "입력 & 오디오"
    case theme = "테마 & 콘솔"

    var id: String { rawValue }
}

struct ConsoleSettingsState: Equatable {
    static let bitrateTableKbps: [Int] = [
        500, 1000, 1500, 2000, 2500, 3000, 4000, 5000, 6000, 7000,
        8000, 9000, 10000, 12000, 15000, 18000, 20000, 30000, 40000,
        50000, 60000, 70000, 80000, 100000, 120000, 150000
    ]

    enum ResolutionPreset: Int, CaseIterable, Identifiable {
        case r360p = 0
        case r720p = 1
        case r1080p = 2
        case r4K = 3
        case safeArea = 4
        case fullScreen = 5
        case custom = 6

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .r360p: return "360p"
            case .r720p: return "720p"
            case .r1080p: return "1080p"
            case .r4K: return "4K"
            case .safeArea: return "Safe Area"
            case .fullScreen: return "Full"
            case .custom: return "Custom"
            }
        }
    }

    enum CodecChoice: UInt32, CaseIterable, Identifiable {
        case auto = 0
        case h264 = 1
        case hevc = 2
        case av1 = 3

        var id: UInt32 { rawValue }

        var label: String {
            switch self {
            case .auto: return "Auto"
            case .h264: return "H.264"
            case .hevc: return "HEVC"
            case .av1: return "AV1"
            }
        }
    }

    enum VideoScalingChoice: UInt32, CaseIterable, Identifiable {
        case fit = 0
        case fill = 1
        case stretch = 2

        var id: UInt32 { rawValue }

        var label: String {
            switch self {
            case .fit: return ConsoleL10n.t("화면 맞춤 (Fit)", "Fit")
            case .fill: return ConsoleL10n.t("화면 채움 (Fill)", "Fill")
            case .stretch: return ConsoleL10n.t("화면 늘림 (Stretch)", "Stretch")
            }
        }
    }

    var width: Int
    var height: Int
    var resolutionPreset: ResolutionPreset
    var framerate: Int
    var bitrateKbps: Int
    var preferredCodec: CodecChoice
    var videoScalingMode: VideoScalingChoice
    var enableHdr: Bool
    var useFramePacing: Bool
    var optimizeGames: Bool
    var playAudioOnPC: Bool
    var multiController: Bool
    var swapABXYButtons: Bool
    var onscreenControls: Int
    var absoluteTouchMode: Bool
    var statsOverlay: Bool
    var audioConfig: Int

    static func screenMetrics() -> (safeWidth: Int, fullWidth: Int, fullHeight: Int) {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?.windows.first
        if let window, window.bounds.width >= window.bounds.height {
            let safeSize = Utils.getDisplayResolution(for: window, safeArea: true)
            let fullSize = Utils.getDisplayResolution(for: window, safeArea: false)
            return (Int(safeSize.width), Int(fullSize.width), Int(fullSize.height))
        }
        let screen = window?.windowScene?.screen ?? window?.screen ?? UIScreen.main
        let bounds = window?.bounds ?? screen.bounds
        let landscapeW = max(bounds.width, bounds.height)
        let landscapeH = min(bounds.width, bounds.height)
        let insets = window?.safeAreaInsets ?? .zero
        let maxSideInset = landscapeW == bounds.width
            ? max(insets.left, insets.right)
            : max(insets.left, insets.right, insets.top, insets.bottom)
        let safeW = landscapeW - 2.0 * maxSideInset
        let nativeScale = screen.nativeScale > 0 ? screen.nativeScale : screen.scale
        let pixelSafeW = max(256, Int(round(safeW * nativeScale)) & ~1)
        let pixelFullW = max(256, Int(round(landscapeW * nativeScale)) & ~1)
        let pixelFullH = max(256, Int(round(landscapeH * nativeScale)) & ~1)
        return (pixelSafeW, pixelFullW, pixelFullH)
    }

    static func dimensions(for preset: ResolutionPreset, customWidth: Int, customHeight: Int) -> (Int, Int) {
        let screen = screenMetrics()
        switch preset {
        case .r360p: return (640, 360)
        case .r720p: return (1280, 720)
        case .r1080p: return (1920, 1080)
        case .r4K: return (3840, 2160)
        case .safeArea: return (screen.safeWidth, screen.fullHeight)
        case .fullScreen: return (screen.fullWidth, screen.fullHeight)
        case .custom: return (max(256, customWidth & ~1), max(256, customHeight & ~1))
        }
    }

    static func loadFromDataManager() -> ConsoleSettingsState {
        let settings = DataManager().getSettings()!
        let screen = screenMetrics()
        var width = settings.width.intValue
        var height = settings.height.intValue

        let preset: ResolutionPreset
        switch settings.resolutionMode.rawValue {
        case 1: // RESOLUTION_MODE_SAFE_AREA
            preset = .safeArea
            width = screen.safeWidth
            height = screen.fullHeight
        case 2: // RESOLUTION_MODE_FULL
            preset = .fullScreen
            width = screen.fullWidth
            height = screen.fullHeight
        default:
            if width == 640 && height == 360 { preset = .r360p }
            else if width == 1280 && height == 720 { preset = .r720p }
            else if width == 1920 && height == 1080 { preset = .r1080p }
            else if width == 3840 && height == 2160 { preset = .r4K }
            else if width == screen.safeWidth && height == screen.fullHeight { preset = .safeArea }
            else if width == screen.fullWidth && height == screen.fullHeight { preset = .fullScreen }
            else {
                preset = .custom
                width = max(width, 640)
                height = max(height, 360)
            }
        }

        let rawCodec = ConsoleStreamHelper.preferredCodec(for: settings)
        let codec = CodecChoice(rawValue: rawCodec) ?? .auto

        let rawScaling = ConsoleStreamHelper.videoScalingMode(for: settings)
        let scaling = VideoScalingChoice(rawValue: rawScaling) ?? .fit

        let rawBitrate = settings.bitrate.intValue
        let snappedBitrate = bitrateTableKbps.first(where: { rawBitrate <= $0 }) ?? bitrateTableKbps.last ?? 20000

        return ConsoleSettingsState(
            width: width,
            height: height,
            resolutionPreset: preset,
            framerate: settings.framerate.intValue,
            bitrateKbps: snappedBitrate,
            preferredCodec: codec,
            videoScalingMode: scaling,
            enableHdr: settings.enableHdr,
            useFramePacing: settings.useFramePacing,
            optimizeGames: settings.optimizeGames,
            playAudioOnPC: settings.playAudioOnPC,
            multiController: settings.multiController,
            swapABXYButtons: settings.swapABXYButtons,
            onscreenControls: settings.onscreenControls.intValue,
            absoluteTouchMode: settings.absoluteTouchMode,
            statsOverlay: settings.statsOverlay,
            audioConfig: settings.audioConfig.intValue
        )
    }

    func saveToDataManager() {
        let rawMode: Int32
        switch resolutionPreset {
        case .safeArea: rawMode = 1 // RESOLUTION_MODE_SAFE_AREA
        case .fullScreen: rawMode = 2 // RESOLUTION_MODE_FULL
        default: rawMode = 0 // RESOLUTION_MODE_FIXED
        }
        let mode = ResolutionMode(rawValue: rawMode) ?? ResolutionMode(rawValue: 0)!

        DataManager().saveSettings(
            withBitrate: bitrateKbps,
            framerate: framerate,
            height: height,
            width: width,
            resolutionMode: mode,
            audioConfig: max(audioConfig, 2),
            onscreenControls: onscreenControls,
            optimizeGames: optimizeGames,
            multiController: multiController,
            swapABXYButtons: swapABXYButtons,
            audioOnPC: playAudioOnPC,
            preferredCodec: preferredCodec.rawValue,
            useFramePacing: useFramePacing,
            enableHdr: enableHdr,
            absoluteTouchMode: absoluteTouchMode,
            statsOverlay: statsOverlay,
            videoScalingMode: videoScalingMode.rawValue
        )
    }

    var compactSummaryText: String {
        let resText: String
        switch resolutionPreset {
        case .r360p, .r720p, .r1080p, .r4K, .fullScreen, .safeArea:
            resText = resolutionPreset.label
        case .custom:
            resText = "\(width)×\(height)"
        }
        var parts = [resText, "\(framerate)FPS"]
        if enableHdr && ConsoleStreamHelper.supportsHDR10() {
            parts.append("HDR")
        }
        return parts.joined(separator: " · ")
    }

    var bitrateDisplayText: String {
        let mbps = Double(bitrateKbps) / 1000.0
        if mbps.truncatingRemainder(dividingBy: 1.0) == 0 {
            return String(format: "%.0f Mbps", mbps)
        }
        return String(format: "%.1f Mbps", mbps)
    }
}
