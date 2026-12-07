//
//  ConsoleHostOverlayView.swift
//  Moonlight
//
//  Zero-Touch Host Switcher, Onboarding, Manual IP, WOL, and Network Test overlay.
//

import SwiftUI

struct ConsoleHostOverlayView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    @ObservedObject var gamepadManager: LauncherGamepadManager
    let theme: ConsoleThemeDefinition

    var body: some View {
        let ps = gamepadManager.usesPlayStationGlyphs
        let swap = sessionVM.settingsState.swapABXYButtons

        ZStack {
            Color.black.opacity(0.76)
                .ignoresSafeArea()
                .onTapGesture {
                    if sessionVM.selectedHost != nil {
                        sessionVM.overlayMode = .none
                    }
                }

            VStack(spacing: 16) {
                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("게이밍 PC 선택")
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundColor(theme.textPrimaryColor)
                        Text("로컬 네트워크의 Sunshine / GameStream 호스트를 선택하거나 새 PC를 연결하세요.")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(theme.textSecondaryColor)
                    }
                    Spacer()
                    if sessionVM.selectedHost != nil {
                        Button {
                            sessionVM.overlayMode = .none
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 22))
                                .foregroundColor(theme.textSecondaryColor)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Horizontal Host + Utility Cards
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(Array(sessionVM.hosts.enumerated()), id: \.element.uuid) { idx, host in
                                HostTileCard(
                                    host: host,
                                    isSelectedHost: sessionVM.selectedHost?.uuid == host.uuid,
                                    isFocused: sessionVM.hostOverlayIndex == idx,
                                    theme: theme
                                )
                                .id(idx)
                                .onTapGesture {
                                    sessionVM.hostOverlayIndex = idx
                                    sessionVM.activateHostFromOverlay(at: idx)
                                }
                                .onLongPressGesture(minimumDuration: 0.4) {
                                    sessionVM.hostOverlayIndex = idx
                                    sessionVM.openHostActionsInOverlay(at: idx)
                                }
                            }

                            // Utility 1: Add Host Manually
                            let addIndex = sessionVM.hosts.count
                            HostUtilityCard(
                                title: "수동으로 PC 추가",
                                subtitle: "IP 주소 직접 입력",
                                systemImage: "plus.circle.fill",
                                isFocused: sessionVM.hostOverlayIndex == addIndex,
                                theme: theme
                            )
                            .id(addIndex)
                            .onTapGesture {
                                sessionVM.hostOverlayIndex = addIndex
                                sessionVM.activateHostFromOverlay(at: addIndex)
                            }

                            // Utility 2: Network Test
                            let netIndex = sessionVM.hosts.count + 1
                            HostUtilityCard(
                                title: "네트워크 포트 진단",
                                subtitle: "스트리밍 포트 차단 점검",
                                systemImage: "antenna.radiowaves.left.and.right",
                                isFocused: sessionVM.hostOverlayIndex == netIndex,
                                theme: theme
                            )
                            .id(netIndex)
                            .onTapGesture {
                                sessionVM.hostOverlayIndex = netIndex
                                sessionVM.activateHostFromOverlay(at: netIndex)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 10)
                    }
                    .onChange(of: sessionVM.hostOverlayIndex) { newIdx in
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }

                // Footer Prompts
                HStack(spacing: 12) {
                    PromptHintItem(kind: .a, title: "선택 / 연결", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                        sessionVM.activateHostFromOverlay(at: sessionVM.hostOverlayIndex)
                    }
                    if sessionVM.hostOverlayIndex < sessionVM.hosts.count {
                        PromptHintItem(kind: .x, title: "WOL · 관리", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                            sessionVM.openHostActionsInOverlay(at: sessionVM.hostOverlayIndex)
                        }
                    }
                    PromptHintItem(kind: .y, title: "다시 스캔", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                        sessionVM.refreshSelectedHost(showToastOnComplete: true)
                    }
                    Spacer()
                    if sessionVM.selectedHost != nil {
                        PromptHintItem(kind: .b, title: "닫기", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                            sessionVM.overlayMode = .none
                        }
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: 740)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(theme.surfaceColor.opacity(0.95))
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

private struct HostTileCard: View {
    let host: HostSnapshot
    let isSelectedHost: Bool
    let isFocused: Bool
    let theme: ConsoleThemeDefinition

    private var stateColor: Color {
        switch host.state {
        case .online: return theme.onlineColor
        case .offline: return theme.offlineColor
        case .unknown: return theme.textMutedColor
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ZStack {
                    Circle()
                        .fill(stateColor.opacity(0.18))
                        .frame(width: 38, height: 38)
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(stateColor)
                }
                Spacer()
                if isSelectedHost {
                    Text("현재 선택")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(theme.brandAccentColor, in: Capsule())
                }
            }

            Spacer(minLength: 4)

            Text(host.name)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(theme.textPrimaryColor)
                .lineLimit(1)

            HStack(spacing: 5) {
                Circle()
                    .fill(stateColor)
                    .frame(width: 7, height: 7)
                Text(host.state.label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.textSecondaryColor)
                if host.state == .online && !host.isPaired {
                    Text("· 페어링 필요")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(theme.brandAccentColor)
                }
            }

            Text(host.appCount > 0 ? "앱 \(host.appCount)개 캐시됨" : (host.activeAddress.isEmpty ? "주소 확인 중" : host.activeAddress))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundColor(theme.textMutedColor)
                .lineLimit(1)
        }
        .padding(14)
        .frame(width: 196, height: 146)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.surfaceElevatedColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isFocused ? theme.focusRingColor : theme.glassStrokeColor, lineWidth: isFocused ? 2.4 : 1)
        )
        .scaleEffect(isFocused ? 1.05 : 1.0)
        .shadow(color: isFocused ? theme.focusGlowColor.opacity(0.35) : .black.opacity(0.3), radius: isFocused ? 12 : 4)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: isFocused)
    }
}

private struct HostUtilityCard: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let isFocused: Bool
    let theme: ConsoleThemeDefinition

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Circle()
                    .fill(theme.brandAccentColor.opacity(0.16))
                    .frame(width: 38, height: 38)
                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(theme.brandAccentColor)
            }
            Spacer()
            Text(title)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundColor(theme.textPrimaryColor)
            Text(subtitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.textMutedColor)
        }
        .padding(14)
        .frame(width: 180, height: 146)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.surfaceElevatedColor.opacity(0.8))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isFocused ? theme.focusRingColor : theme.glassStrokeColor, lineWidth: isFocused ? 2.4 : 1)
        )
        .scaleEffect(isFocused ? 1.05 : 1.0)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: isFocused)
    }
}
