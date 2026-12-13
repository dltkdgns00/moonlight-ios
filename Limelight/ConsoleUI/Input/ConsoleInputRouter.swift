//
//  ConsoleInputRouter.swift
//  Moonlight
//
//  Unified Zero-Touch input routing across Dashboard, Modals, Host Switcher, and Settings.
//

import Foundation
import SwiftUI

enum SettingsRowID: Equatable, Identifiable {
    // Video & Quality
    case optimalPreset
    case resolution
    case framerate
    case bitrate
    case codec
    case videoScaling
    case hdr
    case framePacing
    case optimizeGames

    // Input & Audio
    case playAudioOnPC
    case onscreenControls
    case touchMode
    case multiController
    case swapABXY
    case statsOverlay

    // Theme & Console
    case themeSelector
    case reloadCustomThemes
    case uiSoundEffects
    case customWolURL
    case customShutdownURL
    case windowsPin
    case steamGridDBKey
    case showHiddenApps

    var id: String {
        switch self {
        case .optimalPreset: return "optimalPreset"
        case .resolution: return "resolution"
        case .framerate: return "framerate"
        case .bitrate: return "bitrate"
        case .codec: return "codec"
        case .videoScaling: return "videoScaling"
        case .hdr: return "hdr"
        case .framePacing: return "framePacing"
        case .optimizeGames: return "optimizeGames"
        case .playAudioOnPC: return "playAudioOnPC"
        case .onscreenControls: return "onscreenControls"
        case .touchMode: return "touchMode"
        case .multiController: return "multiController"
        case .swapABXY: return "swapABXY"
        case .statsOverlay: return "statsOverlay"
        case .themeSelector: return "themeSelector"
        case .reloadCustomThemes: return "reloadCustomThemes"
        case .uiSoundEffects: return "uiSoundEffects"
        case .customWolURL: return "customWolURL"
        case .customShutdownURL: return "customShutdownURL"
        case .windowsPin: return "windowsPin"
        case .steamGridDBKey: return "steamGridDBKey"
        case .showHiddenApps: return "showHiddenApps"
        }
    }

    static func rows(for category: SettingsCategory) -> [SettingsRowID] {
        switch category {
        case .video:
            return [.optimalPreset, .resolution, .framerate, .bitrate, .codec, .videoScaling, .hdr, .framePacing, .optimizeGames]
        case .inputAudio:
            return [.playAudioOnPC, .onscreenControls, .touchMode, .multiController, .swapABXY, .statsOverlay]
        case .theme:
            return [.themeSelector, .reloadCustomThemes, .uiSoundEffects, .customWolURL, .customShutdownURL, .windowsPin, .steamGridDBKey, .showHiddenApps]
        }
    }
}

final class ConsoleInputRouter {
    static func handle(
        command: GamepadCommand,
        sessionVM: ConsoleSessionViewModel,
        themeManager: ConsoleThemeManager
    ) {
        if sessionVM.isBusyOverlay {
            return
        }

        // 1. Text prompt active
        if sessionVM.isPresentingAddHostPrompt ||
           sessionVM.isPresentingCustomResolutionPrompt ||
           sessionVM.isPresentingCustomHostURLPrompt ||
           sessionVM.isPresentingHostPINPrompt ||
           sessionVM.isPresentingSearchPrompt ||
           sessionVM.isPresentingSteamGridDBKeyPrompt {
            if case .cancelOrBack = command {
                sessionVM.isPresentingAddHostPrompt = false
                sessionVM.isPresentingCustomResolutionPrompt = false
                sessionVM.isPresentingCustomHostURLPrompt = false
                sessionVM.isPresentingSearchPrompt = false
                sessionVM.isPresentingSteamGridDBKeyPrompt = false
                sessionVM.cancelHostPINPrompt()
            }
            return
        }

        // 2. Topmost Modal (Action Sheet / Pairing PIN / Alert)
        if let modal = sessionVM.modalState {
            handleModal(command: command, modal: modal, sessionVM: sessionVM)
            return
        }

        // 3. Overlays (Settings / Host Switcher)
        switch sessionVM.overlayMode {
        case .settings:
            handleSettings(command: command, sessionVM: sessionVM, themeManager: themeManager)
            return
        case .hostSwitcher:
            handleHostSwitcher(command: command, sessionVM: sessionVM)
            return
        case .none:
            break
        }

        // 4. Main Console Dashboard
        handleDashboard(command: command, sessionVM: sessionVM)
    }

    // MARK: - Context 1: Modal

    private static func handleModal(
        command: GamepadCommand,
        modal: ConsoleModalState,
        sessionVM: ConsoleSessionViewModel
    ) {
        switch modal {
        case .actionSheet(let title, let subtitle, let items, let selectedIndex):
            switch command {
            case .move(.up):
                let next = max(0, selectedIndex - 1)
                sessionVM.modalState = .actionSheet(title: title, subtitle: subtitle, items: items, selectedIndex: next)
            case .move(.down):
                let next = min(max(0, items.count - 1), selectedIndex + 1)
                sessionVM.modalState = .actionSheet(title: title, subtitle: subtitle, items: items, selectedIndex: next)
            case .confirm:
                if items.indices.contains(selectedIndex) {
                    sessionVM.executeModalAction(items[selectedIndex])
                }
            case .cancelOrBack:
                sessionVM.modalState = nil
            default:
                break
            }

        case .pairingPIN:
            if case .cancelOrBack = command {
                sessionVM.cancelPairingModal()
            }

        case .alert:
            switch command {
            case .confirm, .cancelOrBack:
                sessionVM.modalState = nil
            default:
                break
            }
        }
    }

    // MARK: - Context 2: Settings Overlay

    private static func handleSettings(
        command: GamepadCommand,
        sessionVM: ConsoleSessionViewModel,
        themeManager: ConsoleThemeManager
    ) {
        let categories = SettingsCategory.allCases
        let rows = SettingsRowID.rows(for: sessionVM.settingsCategory)

        switch command {
        case .previousTab:
            let idx = categories.firstIndex(of: sessionVM.settingsCategory) ?? 0
            let prev = (idx - 1 + categories.count) % categories.count
            sessionVM.settingsCategory = categories[prev]
            sessionVM.settingsRowIndex = 0

        case .nextTab:
            let idx = categories.firstIndex(of: sessionVM.settingsCategory) ?? 0
            let next = (idx + 1) % categories.count
            sessionVM.settingsCategory = categories[next]
            sessionVM.settingsRowIndex = 0

        case .move(.up):
            sessionVM.settingsRowIndex = max(0, sessionVM.settingsRowIndex - 1)

        case .move(.down):
            sessionVM.settingsRowIndex = min(max(0, rows.count - 1), sessionVM.settingsRowIndex + 1)

        case .move(.left):
            if rows.indices.contains(sessionVM.settingsRowIndex) {
                adjustSetting(row: rows[sessionVM.settingsRowIndex], delta: -1, sessionVM: sessionVM, themeManager: themeManager)
            }

        case .move(.right):
            if rows.indices.contains(sessionVM.settingsRowIndex) {
                adjustSetting(row: rows[sessionVM.settingsRowIndex], delta: 1, sessionVM: sessionVM, themeManager: themeManager)
            }

        case .confirm:
            if rows.indices.contains(sessionVM.settingsRowIndex) {
                activateSetting(row: rows[sessionVM.settingsRowIndex], sessionVM: sessionVM, themeManager: themeManager)
            }

        case .cancelOrBack, .toggleSettings:
            sessionVM.saveSettingsAndClose()

        case .tertiaryAction:
            sessionVM.applyDeviceOptimalPreset()

        default:
            break
        }
    }

    static func adjustSetting(
        row: SettingsRowID,
        delta: Int,
        sessionVM: ConsoleSessionViewModel,
        themeManager: ConsoleThemeManager
    ) {
        switch row {
        case .optimalPreset:
            if delta != 0 { sessionVM.applyDeviceOptimalPreset() }

        case .resolution:
            var available = ConsoleSettingsState.ResolutionPreset.allCases
            if !ConsoleStreamHelper.supportsHardwareHEVC() {
                available.removeAll(where: { $0 == .r4K })
            }
            let idx = available.firstIndex(of: sessionVM.settingsState.resolutionPreset) ?? 0
            let nextIdx = (idx + delta + available.count) % available.count
            let chosen = available[nextIdx]
            if chosen == .custom {
                sessionVM.isPresentingCustomResolutionPrompt = true
            } else {
                let dims = ConsoleSettingsState.dimensions(for: chosen, customWidth: sessionVM.settingsState.width, customHeight: sessionVM.settingsState.height)
                sessionVM.settingsState.resolutionPreset = chosen
                sessionVM.settingsState.width = dims.0
                sessionVM.settingsState.height = dims.1
                let rec = ConsoleStreamHelper.recommendedBitrateKbps(forWidth: dims.0, height: dims.1, fps: sessionVM.settingsState.framerate)
                sessionVM.settingsState.bitrateKbps = ConsoleSettingsState.bitrateTableKbps.first(where: { rec <= $0 }) ?? sessionVM.settingsState.bitrateKbps
            }

        case .framerate:
            var fpsOptions = [30, 60]
            if ConsoleStreamHelper.maximumDisplayFPS() > 62 {
                fpsOptions.append(120)
            }
            let idx = fpsOptions.firstIndex(of: sessionVM.settingsState.framerate) ?? (fpsOptions.count - 1)
            let nextIdx = (idx + delta + fpsOptions.count) % fpsOptions.count
            sessionVM.settingsState.framerate = fpsOptions[nextIdx]
            let rec = ConsoleStreamHelper.recommendedBitrateKbps(forWidth: sessionVM.settingsState.width, height: sessionVM.settingsState.height, fps: sessionVM.settingsState.framerate)
            sessionVM.settingsState.bitrateKbps = ConsoleSettingsState.bitrateTableKbps.first(where: { rec <= $0 }) ?? sessionVM.settingsState.bitrateKbps

        case .bitrate:
            let table = ConsoleSettingsState.bitrateTableKbps
            let idx = table.firstIndex(where: { sessionVM.settingsState.bitrateKbps <= $0 }) ?? 0
            let nextIdx = max(0, min(table.count - 1, idx + delta))
            sessionVM.settingsState.bitrateKbps = table[nextIdx]

        case .codec:
            var codecs: [ConsoleSettingsState.CodecChoice] = [.h264]
            if ConsoleStreamHelper.supportsHardwareHEVC() { codecs.append(.hevc) }
            if ConsoleStreamHelper.supportsHardwareAV1() { codecs.append(.av1) }
            codecs.append(.auto)
            let idx = codecs.firstIndex(of: sessionVM.settingsState.preferredCodec) ?? (codecs.count - 1)
            let nextIdx = (idx + delta + codecs.count) % codecs.count
            sessionVM.settingsState.preferredCodec = codecs[nextIdx]

        case .videoScaling:
            let modes = ConsoleSettingsState.VideoScalingChoice.allCases
            let idx = modes.firstIndex(of: sessionVM.settingsState.videoScalingMode) ?? 0
            let nextIdx = (idx + delta + modes.count) % modes.count
            sessionVM.settingsState.videoScalingMode = modes[nextIdx]

        case .hdr:
            if ConsoleStreamHelper.supportsHDR10() {
                sessionVM.settingsState.enableHdr.toggle()
            }

        case .framePacing:
            sessionVM.settingsState.useFramePacing.toggle()

        case .optimizeGames:
            sessionVM.settingsState.optimizeGames.toggle()

        case .playAudioOnPC:
            sessionVM.settingsState.playAudioOnPC.toggle()

        case .onscreenControls:
            let next = (sessionVM.settingsState.onscreenControls + delta + 4) % 4
            sessionVM.settingsState.onscreenControls = next

        case .touchMode:
            sessionVM.settingsState.absoluteTouchMode.toggle()

        case .multiController:
            sessionVM.settingsState.multiController.toggle()

        case .swapABXY:
            sessionVM.settingsState.swapABXYButtons.toggle()

        case .statsOverlay:
            sessionVM.settingsState.statsOverlay.toggle()

        case .themeSelector:
            themeManager.cycleTheme(forward: delta >= 0)
            sessionVM.showToast("테마: \(themeManager.currentTheme.name)", icon: "paintpalette.fill", accent: true)

        case .reloadCustomThemes:
            themeManager.reloadThemes()
            sessionVM.showToast("테마 폴더를 다시 불러왔습니다 (\(themeManager.availableThemes.count)개)", icon: "arrow.clockwise", accent: false)

        case .uiSoundEffects:
            sessionVM.toggleUISoundEffects()

        case .customWolURL:
            if delta == 0 {
                sessionVM.beginEditingCustomHostURL(kind: .wol)
            }

        case .customShutdownURL:
            if delta == 0 {
                sessionVM.beginEditingCustomHostURL(kind: .shutdown)
            }

        case .windowsPin:
            if delta == 0 {
                sessionVM.beginEditingHostPIN()
            }

        case .steamGridDBKey:
            if delta == 0 {
                sessionVM.beginEditingSteamGridDBKey()
            }

        case .showHiddenApps:
            sessionVM.toggleShowHiddenApps()
        }
    }

    static func activateSetting(
        row: SettingsRowID,
        sessionVM: ConsoleSessionViewModel,
        themeManager: ConsoleThemeManager
    ) {
        switch row {
        case .optimalPreset:
            sessionVM.applyDeviceOptimalPreset()
        case .resolution:
            if sessionVM.settingsState.resolutionPreset == .custom {
                sessionVM.isPresentingCustomResolutionPrompt = true
            } else {
                adjustSetting(row: row, delta: 1, sessionVM: sessionVM, themeManager: themeManager)
            }
        case .customWolURL:
            sessionVM.beginEditingCustomHostURL(kind: .wol)
        case .customShutdownURL:
            sessionVM.beginEditingCustomHostURL(kind: .shutdown)
        case .windowsPin:
            sessionVM.beginEditingHostPIN()
        case .steamGridDBKey:
            sessionVM.beginEditingSteamGridDBKey()
        default:
            adjustSetting(row: row, delta: 1, sessionVM: sessionVM, themeManager: themeManager)
        }
    }

    // MARK: - Context 3: Host Switcher Overlay

    private static func handleHostSwitcher(
        command: GamepadCommand,
        sessionVM: ConsoleSessionViewModel
    ) {
        // Total items: hosts + 2 utility rows ("수동으로 PC 추가", "네트워크 진단")
        let totalCount = sessionVM.hosts.count + 2

        switch command {
        case .move(.left), .move(.up):
            sessionVM.hostOverlayIndex = max(0, sessionVM.hostOverlayIndex - 1)
        case .move(.right), .move(.down):
            sessionVM.hostOverlayIndex = min(max(0, totalCount - 1), sessionVM.hostOverlayIndex + 1)
        case .confirm:
            sessionVM.activateHostFromOverlay(at: sessionVM.hostOverlayIndex)
        case .secondaryAction:
            if sessionVM.hostOverlayIndex < sessionVM.hosts.count {
                sessionVM.openHostActionsInOverlay(at: sessionVM.hostOverlayIndex)
            }
        case .tertiaryAction:
            sessionVM.refreshSelectedHost(showToastOnComplete: true)
        case .cancelOrBack, .openHostSwitcher:
            if sessionVM.selectedHost != nil {
                sessionVM.overlayMode = .none
            }
        case .toggleSettings:
            sessionVM.overlayMode = .settings
        default:
            break
        }
    }

    // MARK: - Context 4: Main Dashboard

    private static func handleDashboard(
        command: GamepadCommand,
        sessionVM: ConsoleSessionViewModel
    ) {
        switch command {
        case .move(.left):
            sessionVM.moveFocus(delta: -1)
        case .move(.right):
            sessionVM.moveFocus(delta: 1)
        case .jumpBackward:
            sessionVM.moveFocus(delta: -5)
        case .jumpForward:
            sessionVM.moveFocus(delta: 5)
        case .previousTab:
            sessionVM.cycleFilterTab(forward: false)
        case .nextTab:
            sessionVM.cycleFilterTab(forward: true)
        case .confirm:
            sessionVM.launchFocusedApp()
        case .cancelOrBack, .openHostSwitcher:
            if let activeUUID = sessionVM.selectedHost?.uuid,
               let idx = sessionVM.hosts.firstIndex(where: { $0.uuid == activeUUID }) {
                sessionVM.hostOverlayIndex = idx
            } else {
                sessionVM.hostOverlayIndex = 0
            }
            sessionVM.overlayMode = .hostSwitcher
        case .secondaryAction:
            sessionVM.openQuickActionsForFocusedApp()
        case .tertiaryAction:
            sessionVM.refreshSelectedHost(showToastOnComplete: true)
        case .toggleSettings:
            sessionVM.overlayMode = .settings
        case .toggleViewMode:
            sessionVM.toggleLibraryLayout()
        case .powerMenu:
            if sessionVM.selectedHost?.state == .online {
                sessionVM.requestShutdownConfirmation()
            }
        case .move(.up):
            if sessionVM.isGridView {
                _ = sessionVM.moveGridRow(delta: -1)
            }
        case .move(.down):
            if sessionVM.isGridView {
                _ = sessionVM.moveGridRow(delta: 1)
            }
        }
    }
}
