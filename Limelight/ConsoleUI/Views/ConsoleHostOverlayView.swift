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
                        HStack(spacing: 16) {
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
                                systemImage: "plus",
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
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                    }
                    .scrollClipDisabled(true)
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
                        PromptHintItem(kind: .x, title: "전원 · 관리", usesPlayStation: ps, swapABXY: swap, theme: theme) {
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

    private var subtitleText: String {
        if host.state == .online && !host.isPaired {
            return "페어링 필요"
        }
        if host.appCount > 0 {
            return "앱 \(host.appCount)개 · \(host.isPaired ? "페어링됨" : "미연결")"
        }
        return host.activeAddress.isEmpty ? "주소 확인 중" : host.activeAddress
    }

    var body: some View {
        ZStack {
            VStack(spacing: 7) {
                Spacer(minLength: 14)

                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(stateColor.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(stateColor)
                }

                Text(host.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(theme.textPrimaryColor)
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(host.state == .online && !host.isPaired ? theme.brandAccentColor : theme.textMutedColor)
                    .lineLimit(1)

                Spacer(minLength: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Top status & active badge
            VStack {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(stateColor)
                            .frame(width: 6.5, height: 6.5)
                        Text(host.state.label)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(theme.textSecondaryColor)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.08), in: Capsule())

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
                Spacer()
            }
        }
        .padding(12)
        .frame(width: 204, height: 144)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.surfaceElevatedColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isFocused ? theme.focusRingColor : theme.glassStrokeColor, lineWidth: isFocused ? 2.4 : 1)
        )
        .scaleEffect(isFocused ? 1.04 : 1.0)
        .shadow(
            color: Color.black.opacity(isFocused ? 0.58 : 0.30),
            radius: isFocused ? 14 : 5,
            y: isFocused ? 8 : 2
        )
        .shadow(
            color: isFocused ? theme.focusGlowColor.opacity(0.20) : .clear,
            radius: 7,
            y: 0
        )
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
        VStack(spacing: 8) {
            Spacer(minLength: 4)

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.brandAccentColor.opacity(0.16))
                    .frame(width: 44, height: 44)
                Image(systemName: systemImage)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(theme.brandAccentColor)
            }

            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(theme.textPrimaryColor)
                .multilineTextAlignment(.center)
                .lineLimit(1)

            Text(subtitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.textMutedColor)
                .multilineTextAlignment(.center)
                .lineLimit(1)

            Spacer(minLength: 4)
        }
        .padding(12)
        .frame(width: 184, height: 144)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(theme.surfaceElevatedColor.opacity(0.84))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isFocused ? theme.focusRingColor : theme.glassStrokeColor, lineWidth: isFocused ? 2.4 : 1)
        )
        .scaleEffect(isFocused ? 1.04 : 1.0)
        .shadow(
            color: Color.black.opacity(isFocused ? 0.58 : 0.28),
            radius: isFocused ? 14 : 5,
            y: isFocused ? 8 : 2
        )
        .shadow(
            color: isFocused ? theme.focusGlowColor.opacity(0.20) : .clear,
            radius: 7,
            y: 0
        )
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: isFocused)
    }
}
