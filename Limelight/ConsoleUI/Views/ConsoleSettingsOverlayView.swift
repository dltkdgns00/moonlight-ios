//
//  ConsoleSettingsOverlayView.swift
//  Moonlight
//
//  Zero-Touch console settings panel (Video/Quality, Input/Audio, Playnite-Style Theme Engine).
//

import SwiftUI

struct ConsoleSettingsOverlayView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    @ObservedObject var gamepadManager: LauncherGamepadManager
    @ObservedObject var themeManager: ConsoleThemeManager

    private var theme: ConsoleThemeDefinition { themeManager.currentTheme }

    var body: some View {
        let rows = SettingsRowID.rows(for: sessionVM.settingsCategory)
        let ps = gamepadManager.usesPlayStationGlyphs
        let swap = sessionVM.settingsState.swapABXYButtons

        ZStack {
            Color.black.opacity(0.76)
                .ignoresSafeArea()
                .onTapGesture {
                    sessionVM.saveSettingsAndClose()
                }

            VStack(spacing: 12) {
                // Header + Category Tabs
                HStack(spacing: 12) {
                    Text("설정")
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundColor(theme.textPrimaryColor)

                    Spacer()

                    HStack(spacing: 4) {
                        ControllerButtonGlyph(kind: .l1, usesPlayStation: ps, swapABXY: swap, theme: theme)
                        ForEach(SettingsCategory.allCases) { category in
                            let active = (sessionVM.settingsCategory == category)
                            Button {
                                sessionVM.settingsCategory = category
                                sessionVM.settingsRowIndex = 0
                            } label: {
                                Text(category.rawValue)
                                    .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                    .foregroundColor(active ? .white : theme.textSecondaryColor)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(active ? theme.brandAccentColor : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        ControllerButtonGlyph(kind: .r1, usesPlayStation: ps, swapABXY: swap, theme: theme)
                    }
                    .padding(4)
                    .background(theme.surfaceElevatedColor, in: Capsule())

                    Button {
                        sessionVM.saveSettingsAndClose()
                    } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundColor(theme.brandAccentColor)
                    }
                    .buttonStyle(.plain)
                }

                // Scrollable Setting Rows (aligned 1:1 with SettingsRowID)
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 7) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                                let isFocused = (sessionVM.settingsRowIndex == idx)
                                SettingsRowView(
                                    row: row,
                                    isFocused: isFocused,
                                    sessionVM: sessionVM,
                                    themeManager: themeManager
                                )
                                .id(row.id)
                                .onTapGesture {
                                    sessionVM.settingsRowIndex = idx
                                    ConsoleInputRouter.activateSetting(
                                        row: row,
                                        sessionVM: sessionVM,
                                        themeManager: themeManager
                                    )
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onChange(of: sessionVM.settingsRowIndex) { newIdx in
                        if rows.indices.contains(newIdx) {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo(rows[newIdx].id, anchor: .center)
                            }
                        }
                    }
                }

                // Footer Prompts
                HStack(spacing: 12) {
                    PromptHintItem(kind: .a, title: "변경 / 실행", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                        if rows.indices.contains(sessionVM.settingsRowIndex) {
                            ConsoleInputRouter.activateSetting(
                                row: rows[sessionVM.settingsRowIndex],
                                sessionVM: sessionVM,
                                themeManager: themeManager
                            )
                        }
                    }
                    PromptHintItem(kind: .y, title: ConsoleDeviceProfile.current.shortTitle, usesPlayStation: ps, swapABXY: swap, theme: theme) {
                        sessionVM.applyDeviceOptimalPreset()
                    }
                    Spacer()
                    PromptHintItem(kind: .b, title: "저장 및 닫기", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                        sessionVM.saveSettingsAndClose()
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 740, maxHeight: 350)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(theme.surfaceColor.opacity(0.96))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(theme.glassStrokeColor, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.65), radius: 28, y: 10)
            .padding(.horizontal, 24)
        }
    }
}

private struct SettingsRowView: View {
    let row: SettingsRowID
    let isFocused: Bool
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    @ObservedObject var themeManager: ConsoleThemeManager

    private var theme: ConsoleThemeDefinition { themeManager.currentTheme }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titleText)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(theme.textPrimaryColor)
                if let sub = subtitleText {
                    Text(sub)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.textMutedColor)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                if row == .themeSelector {
                    HStack(spacing: 4) {
                        Circle().fill(theme.canvasColor).frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.5))
                        Circle().fill(theme.brandAccentColor).frame(width: 10, height: 10)
                        Circle().fill(theme.focusRingColor).frame(width: 10, height: 10)
                    }
                }

                if isFocused && row != .customWolURL && row != .customShutdownURL && row != .windowsPin && row != .steamGridDBKey {
                    Button {
                        ConsoleInputRouter.adjustSetting(row: row, delta: -1, sessionVM: sessionVM, themeManager: themeManager)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(theme.textSecondaryColor)
                    }
                    .buttonStyle(.plain)
                }

                Text(valueText)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(isHighlightedValue ? .white : theme.textPrimaryColor)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isHighlightedValue ? theme.brandAccentColor : Color.white.opacity(0.10))
                    )

                if isFocused && row != .customWolURL && row != .customShutdownURL && row != .windowsPin && row != .steamGridDBKey {
                    Button {
                        ConsoleInputRouter.adjustSetting(row: row, delta: 1, sessionVM: sessionVM, themeManager: themeManager)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(theme.textSecondaryColor)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isFocused ? theme.surfaceElevatedColor : theme.surfaceElevatedColor.opacity(0.45))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isFocused ? theme.focusRingColor : Color.clear, lineWidth: 1.8)
        )
    }

    private var titleText: String {
        switch row {
        case .optimalPreset: return ConsoleDeviceProfile.current.rowTitle
        case .resolution: return "스트리밍 해상도"
        case .framerate: return "프레임레이트 (FPS)"
        case .bitrate: return "비디오 비트레이트"
        case .codec: return "선호 비디오 코덱"
        case .videoScaling: return "비디오 화면 비율"
        case .hdr: return "HDR10 출력"
        case .framePacing: return "프레임 페이싱"
        case .optimizeGames: return "게임 설정 자동 최적화"
        case .playAudioOnPC: return "호스트 PC에서도 사운드 재생"
        case .onscreenControls: return "온스크린 터치 컨트롤"
        case .touchMode: return "화면 터치 입력 방식"
        case .multiController: return "멀티 컨트롤러 모드"
        case .swapABXY: return "A/B 및 X/Y 버튼 스왑"
        case .statsOverlay: return "실시간 성능 통계 오버레이"
        case .themeSelector: return "콘솔 런처 테마"
        case .reloadCustomThemes: return "외부 JSON 테마 다시 불러오기"
        case .uiSoundEffects: return "런처 UI 효과음"
        case .customWolURL: return "HTTP WOL URL 설정"
        case .customShutdownURL: return "HTTP 종료 URL 설정"
        case .windowsPin: return "Windows PIN 설정"
        case .steamGridDBKey: return "고해상도 아트 (SteamGridDB)"
        case .showHiddenApps: return "라이브러리에 숨긴 게임 탭 표시"
        }
    }

    private var subtitleText: String? {
        let s = sessionVM.settingsState
        switch row {
        case .optimalPreset: return ConsoleDeviceProfile.current.rowSubtitle
        case .resolution: return "현재 출력: \(s.width) × \(s.height)"
        case .bitrate: return "좌/우 방향키로 0.5 ~ 150 Mbps 단계 조절"
        case .videoScaling: return "Fit (비율 유지) · Fill (꽉 채움) · Stretch (화면 늘림)"
        case .hdr: return ConsoleStreamHelper.supportsHDR10() ? nil : "현재 기기에서 HDR10을 지원하지 않습니다"
        case .themeSelector: return "\(theme.subtitle) (\(theme.author))"
        case .reloadCustomThemes: return "파일 앱 > Moonlight > Themes/*.json 추가 가능 (Playnite 방식)"
        case .uiSoundEffects: return "패드 탐색·실행 시 콘솔 사운드 피드백 재생"
        case .customWolURL:
            if let host = sessionVM.selectedHost {
                return "\(host.name): \(host.maskedWolURLDisplay)"
            }
            return "선택된 호스트 PC의 외부 HTTP WOL 요청 URL"
        case .customShutdownURL:
            if let host = sessionVM.selectedHost {
                return "\(host.name): \(host.maskedShutdownURLDisplay)"
            }
            return "선택된 호스트 PC의 외부 HTTP 원격 종료 URL"
        case .windowsPin:
            if let host = sessionVM.selectedHost {
                return "\(host.name): Keychain 안전 저장 (잠금 해제 매크로용)"
            }
            return "잠금 해제 후 실행 시 자동 입력할 Windows PIN (기기에만 저장)"
        case .steamGridDBKey:
            return "API 키 등록 또는 파일 앱 > Moonlight > BoxArt / HeroArt 폴더 사용"
        default: return nil
        }
    }

    private var valueText: String {
        let s = sessionVM.settingsState
        switch row {
        case .optimalPreset: return "지금 적용"
        case .resolution: return "\(s.resolutionPreset.label) (\(s.width)×\(s.height))"
        case .framerate: return "\(s.framerate) FPS"
        case .bitrate: return s.bitrateDisplayText
        case .codec: return s.preferredCodec.label
        case .videoScaling: return s.videoScalingMode.label
        case .hdr:
            if !ConsoleStreamHelper.supportsHDR10() { return "미지원" }
            return s.enableHdr ? "켜짐" : "꺼짐"
        case .framePacing: return s.useFramePacing ? "부드러운 영상 우선" : "최저 지연 시간"
        case .optimizeGames: return s.optimizeGames ? "켜짐" : "꺼짐"
        case .playAudioOnPC: return s.playAudioOnPC ? "켜짐" : "꺼짐"
        case .onscreenControls:
            switch s.onscreenControls {
            case 0: return "꺼짐 (패드 전용)"
            case 1: return "자동"
            case 2: return "간단히"
            default: return "전체"
            }
        case .touchMode: return s.absoluteTouchMode ? "직접 터치스크린" : "터치패드"
        case .multiController: return s.multiController ? "자동 (멀티)" : "단일 컨트롤러"
        case .swapABXY: return s.swapABXYButtons ? "스왑 (Nintendo 배열)" : "기본 (Xbox 배열)"
        case .statsOverlay: return s.statsOverlay ? "켜짐" : "꺼짐"
        case .themeSelector: return theme.name
        case .reloadCustomThemes: return "스캔 (\(themeManager.availableThemes.count)개)"
        case .uiSoundEffects: return sessionVM.uiSoundEnabled ? "켜짐" : "꺼짐"
        case .customWolURL:
            return (sessionVM.selectedHost?.hasCustomWolURL == true) ? "편집" : "등록"
        case .customShutdownURL:
            return (sessionVM.selectedHost?.hasCustomShutdownURL == true) ? "편집" : "등록"
        case .windowsPin:
            return (sessionVM.selectedHost?.hasSavedPIN == true) ? "변경" : "등록"
        case .steamGridDBKey:
            return sessionVM.hasSteamGridDBKey ? "변경" : "등록"
        case .showHiddenApps: return sessionVM.showHiddenApps ? "표시 중" : "숨김"
        }
    }

    private var isHighlightedValue: Bool {
        let s = sessionVM.settingsState
        switch row {
        case .optimalPreset, .themeSelector: return true
        case .hdr: return s.enableHdr && ConsoleStreamHelper.supportsHDR10()
        case .statsOverlay: return s.statsOverlay
        case .uiSoundEffects: return sessionVM.uiSoundEnabled
        case .customWolURL: return sessionVM.selectedHost?.hasCustomWolURL == true
        case .customShutdownURL: return sessionVM.selectedHost?.hasCustomShutdownURL == true
        case .windowsPin: return sessionVM.selectedHost?.hasSavedPIN == true
        case .steamGridDBKey: return sessionVM.hasSteamGridDBKey
        case .showHiddenApps: return sessionVM.showHiddenApps
        default: return isFocused
        }
    }
}
