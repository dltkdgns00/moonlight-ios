//
//  ConsoleActionModalView.swift
//  Moonlight
//
//  Zero-Touch console modals (Action Sheet, Sunshine/GFE Pairing PIN, Alerts).
//

import SwiftUI

struct ConsoleActionModalView: View {
    let modal: ConsoleModalState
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
                    if case .pairingPIN = modal {
                        sessionVM.cancelPairingModal()
                    } else {
                        sessionVM.modalState = nil
                    }
                }

            VStack(spacing: 12) {
                switch modal {
                case .actionSheet(let title, let subtitle, let items, let selectedIndex):
                    VStack(spacing: 3) {
                        Text(title)
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundColor(theme.textPrimaryColor)
                            .lineLimit(1)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(theme.textSecondaryColor)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                    }

                    ViewThatFits(in: .vertical) {
                        actionItemsStack(items: items, selectedIndex: selectedIndex)

                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: true) {
                                actionItemsStack(items: items, selectedIndex: selectedIndex)
                            }
                            .onAppear {
                                proxy.scrollTo(selectedIndex, anchor: .center)
                            }
                            .onChange(of: selectedIndex) { newIdx in
                                withAnimation(.easeOut(duration: 0.14)) {
                                    proxy.scrollTo(newIdx, anchor: .center)
                                }
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        PromptHintItem(kind: .a, title: "확인", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                            if items.indices.contains(selectedIndex) {
                                sessionVM.executeModalAction(items[selectedIndex])
                            }
                        }
                        Spacer()
                        PromptHintItem(kind: .b, title: "취소", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                            sessionVM.modalState = nil
                        }
                    }

                case .pairingPIN(let hostName, let pin):
                    VStack(spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 28))
                            .foregroundColor(theme.brandAccentColor)

                        Text("\(hostName) 페어링")
                            .font(.system(size: 18, weight: .heavy))
                            .foregroundColor(theme.textPrimaryColor)

                        Text("호스트 PC의 Sunshine 웹 UI 또는 NVIDIA 창에 아래 PIN 번호를 입력해 주세요.")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(theme.textSecondaryColor)
                            .multilineTextAlignment(.center)

                        Text(pin)
                            .font(.system(size: 40, weight: .black, design: .monospaced))
                            .tracking(10)
                            .foregroundColor(.white)
                            .padding(.horizontal, 26)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(theme.surfaceElevatedColor)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(theme.brandAccentColor.opacity(0.8), lineWidth: 1.5)
                            )
                    }

                    HStack {
                        Spacer()
                        PromptHintItem(kind: .b, title: "페어링 취소", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                            sessionVM.cancelPairingModal()
                        }
                        Spacer()
                    }

                case .alert(let title, let message):
                    VStack(spacing: 10) {
                        Text(title)
                            .font(.system(size: 18, weight: .heavy))
                            .foregroundColor(theme.textPrimaryColor)

                        ScrollView {
                            Text(message)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(theme.textSecondaryColor)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxHeight: 150)
                    }

                    HStack {
                        Spacer()
                        PromptHintItem(kind: .a, title: "확인", usesPlayStation: ps, swapABXY: swap, theme: theme) {
                            sessionVM.modalState = nil
                        }
                        Spacer()
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: 460)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(theme.surfaceColor.opacity(0.97))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(theme.glassStrokeColor, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.7), radius: 28, y: 12)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
    }

    @ViewBuilder
    private func actionItemsStack(items: [ConsoleModalAction], selectedIndex: Int) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                let focused = (idx == selectedIndex)
                Button {
                    sessionVM.executeModalAction(item)
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(
                                item.isDestructive ? .red : (focused ? .white : theme.brandAccentColor)
                            )
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(item.title)
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(item.isDestructive && !focused ? .red : theme.textPrimaryColor)
                                .lineLimit(1)
                            if let sub = item.subtitle {
                                Text(sub)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundColor(theme.textMutedColor)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8.5)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(focused ? theme.surfaceElevatedColor : theme.surfaceElevatedColor.opacity(0.45))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(focused ? theme.focusRingColor : Color.clear, lineWidth: 2)
                    )
                }
                .buttonStyle(.plain)
                .id(idx)
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
    }
}
