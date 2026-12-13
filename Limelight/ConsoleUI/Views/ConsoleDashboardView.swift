//
//  ConsoleDashboardView.swift
//  Moonlight
//
//  Backbone-style landscape-only full-bleed console dashboard for iPhone 16 Pro & Backbone Pro.
//

import SwiftUI

struct ConsoleDashboardRootView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    @ObservedObject var gamepadManager: LauncherGamepadManager
    @ObservedObject var themeManager: ConsoleThemeManager

    @State private var manualHostIP: String = ""
    @State private var customResWidthText: String = ""
    @State private var customResHeightText: String = ""
    @State private var customHostURLText: String = ""
    @State private var hostPINText: String = ""
    @State private var librarySearchText: String = ""
    @State private var steamGridDBKeyText: String = ""

    private var theme: ConsoleThemeDefinition { themeManager.currentTheme }

    var body: some View {
        ZStack {
            // 1. Main Console Dashboard
            VStack(spacing: 0) {
                ConsoleTopHUDView(
                    sessionVM: sessionVM,
                    gamepadManager: gamepadManager,
                    theme: theme
                )
                .padding(.top, 8)

                if !sessionVM.isGridView {
                    Spacer(minLength: 4)

                    ConsoleHeroSpotlightView(
                        sessionVM: sessionVM,
                        theme: theme
                    )
                    .padding(.bottom, 4)

                    ConsoleCarouselView(
                        sessionVM: sessionVM,
                        theme: theme
                    )
                } else {
                    ConsoleAppGridView(
                        sessionVM: sessionVM,
                        theme: theme
                    )
                    .padding(.top, 8)
                }

                ConsoleBottomPromptBarView(
                    sessionVM: sessionVM,
                    gamepadManager: gamepadManager,
                    theme: theme
                )
                .padding(.bottom, 4)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 3. Overlays (Host Switcher / Settings)
            if sessionVM.overlayMode == .hostSwitcher {
                ConsoleHostOverlayView(
                    sessionVM: sessionVM,
                    gamepadManager: gamepadManager,
                    theme: theme
                )
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else if sessionVM.overlayMode == .settings {
                ConsoleSettingsOverlayView(
                    sessionVM: sessionVM,
                    gamepadManager: gamepadManager,
                    themeManager: themeManager
                )
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }

            // 4. Zero-Touch Action / PIN / Alert Modal
            if let modal = sessionVM.modalState {
                ConsoleActionModalView(
                    modal: modal,
                    sessionVM: sessionVM,
                    gamepadManager: gamepadManager,
                    theme: theme
                )
                .transition(.opacity)
            }

            // 5. Busy Spinner Overlay
            if sessionVM.isBusyOverlay {
                ZStack {
                    Color.black.opacity(0.65).ignoresSafeArea()
                    HStack(spacing: 14) {
                        ProgressView()
                            .tint(theme.brandAccentColor)
                            .scaleEffect(1.1)
                        Text(sessionVM.busyMessage)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(theme.textPrimaryColor)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(theme.surfaceElevatedColor.opacity(0.95))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(theme.glassStrokeColor, lineWidth: 1)
                    )
                }
            }

            // 6. Floating Console Toast
            if let toast = sessionVM.toast {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: toast.systemImage)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(toast.isAccent ? theme.brandAccentColor : theme.textPrimaryColor)
                        Text(toast.message)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(theme.textPrimaryColor)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(toast.isAccent ? theme.brandAccentColor.opacity(0.65) : theme.glassStrokeColor, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                    .padding(.top, 14)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ConsoleBackdropView(
                sessionVM: sessionVM,
                theme: theme
            )
        }
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.2), value: sessionVM.overlayMode)
        .animation(.easeOut(duration: 0.18), value: sessionVM.modalState)
        .alert("수동으로 PC 추가", isPresented: $sessionVM.isPresentingAddHostPrompt) {
            TextField("PC의 로컬 IP 주소 입력 (예: 192.168.0.10)", text: $manualHostIP)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("취소", role: .cancel) {
                manualHostIP = ""
            }
            Button("연결") {
                let ip = manualHostIP
                manualHostIP = ""
                sessionVM.addHostManually(address: ip)
            }
        } message: {
            Text("자동으로 검색되지 않는 경우 게임 PC의 로컬 IP 주소를 입력해 주세요.")
        }
        .alert("커스텀 해상도 입력", isPresented: $sessionVM.isPresentingCustomResolutionPrompt) {
            TextField("가로 (Width, 예: 2622)", text: $customResWidthText)
                .keyboardType(.numberPad)
            TextField("세로 (Height, 예: 1206)", text: $customResHeightText)
                .keyboardType(.numberPad)
            Button("취소", role: .cancel) { }
            Button("적용") {
                if let w = Int(customResWidthText), let h = Int(customResHeightText), w > 0, h > 0 {
                    sessionVM.applyCustomResolution(width: w, height: h)
                }
            }
        } message: {
            Text("스트리밍할 가로 × 세로 픽셀 해상도를 입력해 주세요.")
        }
        .onChange(of: sessionVM.isPresentingCustomResolutionPrompt) { presented in
            if presented {
                customResWidthText = "\(sessionVM.settingsState.width)"
                customResHeightText = "\(sessionVM.settingsState.height)"
            }
        }
        .alert(sessionVM.customHostURLEditingKind.promptTitle, isPresented: $sessionVM.isPresentingCustomHostURLPrompt) {
            TextField(sessionVM.customHostURLEditingKind.promptPlaceholder, text: $customHostURLText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("취소", role: .cancel) {
                customHostURLText = ""
            }
            Button("삭제", role: .destructive) {
                if let uuid = sessionVM.customHostURLEditingHostUUID {
                    sessionVM.setCustomHostURL("", for: uuid, kind: sessionVM.customHostURLEditingKind)
                }
                customHostURLText = ""
            }
            Button("저장") {
                if let uuid = sessionVM.customHostURLEditingHostUUID {
                    sessionVM.setCustomHostURL(customHostURLText, for: uuid, kind: sessionVM.customHostURLEditingKind)
                }
                customHostURLText = ""
            }
        } message: {
            Text(sessionVM.customHostURLEditingKind.promptMessage)
        }
        .onChange(of: sessionVM.isPresentingCustomHostURLPrompt) { presented in
            if presented, let uuid = sessionVM.customHostURLEditingHostUUID {
                customHostURLText = sessionVM.customHostURL(for: uuid, kind: sessionVM.customHostURLEditingKind) ?? ""
            }
        }
        .alert("Windows PIN 설정", isPresented: $sessionVM.isPresentingHostPINPrompt) {
            SecureField("Windows PIN 입력", text: $hostPINText)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("취소", role: .cancel) {
                hostPINText = ""
                sessionVM.cancelHostPINPrompt()
            }
            Button("삭제", role: .destructive) {
                if let uuid = sessionVM.hostPINEditingHostUUID {
                    sessionVM.saveHostPIN("", for: uuid)
                }
                hostPINText = ""
            }
            Button("저장") {
                if let uuid = sessionVM.hostPINEditingHostUUID {
                    sessionVM.saveHostPIN(hostPINText, for: uuid)
                }
                hostPINText = ""
            }
        } message: {
            Text("잠금 화면 해제에 사용할 PIN을 입력해 주세요. iPhone Keychain에만 안전하게 저장됩니다.")
        }
        .onChange(of: sessionVM.isPresentingHostPINPrompt) { presented in
            if presented {
                hostPINText = ""
            }
        }
        .alert("게임 라이브러리 검색", isPresented: $sessionVM.isPresentingSearchPrompt) {
            TextField("게임 이름 입력", text: $librarySearchText)
                .autocorrectionDisabled()
            Button("취소", role: .cancel) { }
            if !sessionVM.searchQuery.isEmpty {
                Button("초기화", role: .destructive) {
                    librarySearchText = ""
                    sessionVM.clearSearchQuery()
                }
            }
            Button("검색") {
                sessionVM.setSearchQuery(librarySearchText)
            }
        } message: {
            Text("표시할 게임 이름의 일부를 입력해 주세요.")
        }
        .onChange(of: sessionVM.isPresentingSearchPrompt) { presented in
            if presented {
                librarySearchText = sessionVM.searchQuery
            }
        }
        .alert("SteamGridDB API 키 설정", isPresented: $sessionVM.isPresentingSteamGridDBKeyPrompt) {
            SecureField("API 키 입력", text: $steamGridDBKeyText)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("취소", role: .cancel) {
                steamGridDBKeyText = ""
            }
            Button("삭제", role: .destructive) {
                steamGridDBKeyText = ""
                sessionVM.saveSteamGridDBKey("")
            }
            Button("저장") {
                let key = steamGridDBKeyText
                steamGridDBKeyText = ""
                sessionVM.saveSteamGridDBKey(key)
            }
        } message: {
            Text("고해상도 커버와 히어로 배너를 자동으로 불러옵니다. 키는 기기 Keychain에만 안전하게 저장됩니다.")
        }
        .onChange(of: sessionVM.isPresentingSteamGridDBKeyPrompt) { presented in
            if presented {
                steamGridDBKeyText = ""
            }
        }
    }
}

// MARK: - 1. Dynamic Full-Bleed Backdrop

struct ConsoleBackdropView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    let theme: ConsoleThemeDefinition

    var body: some View {
        let focused = sessionVM.focusedApp
        let heroImage = focused.flatMap { sessionVM.cachedHeroArt(for: $0) }
        let artworkImage = heroImage ?? focused.flatMap { sessionVM.cachedBoxArt(for: $0) }
        let hasHero = (heroImage != nil)
        let ambient = theme.resolvedAmbientColor(artworkColor: sessionVM.ambientColor)
        let fallbackAccent = focused.map { Color.deterministicAccent(for: $0.name) } ?? theme.brandAccentColor

        GeometryReader { proxy in
            ZStack {
                theme.canvasColor

                if let artworkImage {
                    Image(uiImage: artworkImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: hasHero ? 3 : theme.backdropBlurRadius, opaque: true)
                        .scaleEffect(hasHero ? 1.02 : 1.08)
                        .opacity(hasHero ? 0.78 : 0.62)
                        .id("\(focused?.compositeKey ?? "none")-\(sessionVM.boxArtRevision)-\(sessionVM.heroArtRevision)")
                        .transition(.opacity.animation(.easeInOut(duration: 0.38)))
                } else {
                    RadialGradient(
                        colors: [fallbackAccent.opacity(0.45), theme.canvasColor],
                        center: .topTrailing,
                        startRadius: 20,
                        endRadius: 520
                    )
                }

                // Ambient Cover-Art Glow
                RadialGradient(
                    colors: [
                        ambient.opacity(artworkImage != nil ? 0.42 : 0.25),
                        ambient.opacity(0.10),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.68, y: 0.28),
                    startRadius: 10,
                    endRadius: 460
                )
                .animation(.easeInOut(duration: 0.45), value: sessionVM.ambientColor)

                // Cinematic Vignettes for high-contrast typography & bottom card floor
                LinearGradient(
                    colors: [
                        theme.canvasColor.opacity(0.75 * theme.vignetteOpacity),
                        theme.canvasColor.opacity(0.28 * theme.vignetteOpacity),
                        theme.canvasColor.opacity(0.95 * theme.vignetteOpacity)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                LinearGradient(
                    colors: [
                        theme.canvasColor.opacity(0.85 * theme.vignetteOpacity),
                        Color.clear
                    ],
                    startPoint: .leading,
                    endPoint: UnitPoint(x: 0.62, y: 0.5)
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }
}

// MARK: - 2. Minimal Top Status HUD

struct ConsoleTopHUDView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    @ObservedObject var gamepadManager: LauncherGamepadManager
    let theme: ConsoleThemeDefinition

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Row 1: Branding + Host Status (Left) | Backbone Pro + Settings (Right)
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text(theme.brandPrimaryText)
                            .font(.system(size: 10.5, weight: .black))
                            .tracking(0.8)
                            .foregroundColor(theme.textPrimaryColor)
                        Circle()
                            .fill(theme.brandAccentColor)
                            .frame(width: 5, height: 5)
                        Text(theme.brandSecondaryText)
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundColor(theme.textSecondaryColor)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(theme.surfaceColor.opacity(theme.surfaceOpacity), in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.glassStrokeColor, lineWidth: 0.8))

                    Button {
                        sessionVM.overlayMode = .hostSwitcher
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(hostStatusColor)
                                .frame(width: 7.5, height: 7.5)
                                .shadow(color: hostStatusColor.opacity(0.8), radius: 4)

                            Text(sessionVM.selectedHost?.name ?? "호스트 선택")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(theme.textPrimaryColor)
                                .lineLimit(1)

                            if sessionVM.wakingHostUUID == sessionVM.selectedHost?.uuid {
                                HStack(spacing: 4) {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 9))
                                    Text("깨우는 중 \(sessionVM.wakingElapsedSeconds)s")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                }
                                .foregroundColor(theme.brandAccentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.brandAccentColor.opacity(0.18), in: Capsule())
                            } else if sessionVM.isSyncingHost {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(theme.textSecondaryColor)
                                    .frame(width: 12, height: 12)
                            } else if let host = sessionVM.selectedHost, host.state == .offline {
                                Text("오프라인")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(theme.offlineColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(theme.offlineColor.opacity(0.18), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(theme.surfaceColor.opacity(theme.surfaceOpacity), in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.glassStrokeColor, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 8)

                // Right: Controller Brand + Wired/Bluetooth + Battery Badge + Stream Spec & Settings
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        if gamepadManager.hasConnectedGamepad {
                            ControllerBrandEmblem(
                                brand: gamepadManager.controllerBrand,
                                size: 13.5,
                                tintColor: gamepadManager.controllerBrand == .generic ? theme.onlineColor : nil
                            )
                        } else {
                            Image(systemName: "gamecontroller")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(theme.textMutedColor)
                        }

                        Text(gamepadManager.controllerDisplayName)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(gamepadManager.hasConnectedGamepad ? theme.textPrimaryColor : theme.textMutedColor)
                            .lineLimit(1)

                        if gamepadManager.hasConnectedGamepad {
                            ControllerConnectionBadge(
                                connectionType: gamepadManager.connectionType,
                                accentColor: gamepadManager.isBackboneController ? theme.brandAccentColor : theme.textSecondaryColor
                            )

                            ControllerBatteryView(
                                batteryLevel: gamepadManager.batteryFraction,
                                batteryState: gamepadManager.batteryState,
                                connectionType: gamepadManager.connectionType,
                                theme: theme
                            )
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(theme.surfaceColor.opacity(theme.surfaceOpacity), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            gamepadManager.hasConnectedGamepad
                            ? gamepadManager.controllerBrand.brandAccentColor.opacity(gamepadManager.controllerBrand == .generic ? 0.32 : 0.55)
                            : theme.glassStrokeColor,
                            lineWidth: 0.9
                        )
                    )

                    Button {
                        sessionVM.overlayMode = .settings
                    } label: {
                        HStack(spacing: 6) {
                            Text(sessionVM.settingsState.compactSummaryText)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(theme.textSecondaryColor)
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(theme.textPrimaryColor)
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(theme.surfaceColor.opacity(theme.surfaceOpacity), in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.glassStrokeColor, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)

                    if sessionVM.selectedHost?.state == .online {
                        Button {
                            sessionVM.requestShutdownConfirmation()
                        } label: {
                            Image(systemName: "power")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(theme.offlineColor)
                                .frame(width: 28, height: 28)
                                .background(theme.surfaceColor.opacity(theme.surfaceOpacity), in: Circle())
                                .overlay(Circle().strokeBorder(theme.offlineColor.opacity(0.5), lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Row 2: Compact Library Filter Tabs (L1 / R1) + Search & Grid Toggle
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ControllerButtonGlyph(
                        kind: .l1,
                        usesPlayStation: gamepadManager.usesPlayStationGlyphs,
                        swapABXY: sessionVM.settingsState.swapABXYButtons,
                        theme: theme
                    )
                    .opacity(0.78)

                    ForEach(sessionVM.availableFilterTabs) { tab in
                        let isActive = (sessionVM.selectedTab == tab)
                        Button {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                sessionVM.selectFilterTab(tab)
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: isActive ? .bold : .medium))
                                .foregroundColor(isActive ? .white : theme.textMutedColor)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(
                                    Group {
                                        if isActive {
                                            Capsule().fill(theme.brandAccentColor)
                                        } else {
                                            Capsule().fill(Color.clear)
                                        }
                                    }
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    ControllerButtonGlyph(
                        kind: .r1,
                        usesPlayStation: gamepadManager.usesPlayStationGlyphs,
                        swapABXY: sessionVM.settingsState.swapABXYButtons,
                        theme: theme
                    )
                    .opacity(0.78)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(theme.surfaceColor.opacity(theme.surfaceOpacity * 0.85), in: Capsule())
                .overlay(Capsule().strokeBorder(theme.glassStrokeColor, lineWidth: 0.8))

                // Search Pill
                Button {
                    sessionVM.isPresentingSearchPrompt = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5, weight: .bold))
                        if !sessionVM.searchQuery.isEmpty {
                            Text(sessionVM.searchQuery)
                                .font(.system(size: 10.5, weight: .bold))
                                .lineLimit(1)
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .onTapGesture {
                                    sessionVM.clearSearchQuery()
                                }
                        }
                    }
                    .foregroundColor(!sessionVM.searchQuery.isEmpty ? .white : theme.textSecondaryColor)
                    .padding(.horizontal, 9)
                    .frame(height: 25)
                    .background(
                        (!sessionVM.searchQuery.isEmpty ? theme.brandAccentColor.opacity(0.85) : theme.surfaceColor.opacity(theme.surfaceOpacity * 0.85)),
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(theme.glassStrokeColor, lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                // Carousel <-> Grid View Toggle
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        sessionVM.toggleLibraryLayout()
                    }
                } label: {
                    Image(systemName: sessionVM.isGridView ? "rectangle.grid.1x2.fill" : "square.grid.2x2.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(sessionVM.isGridView ? theme.brandAccentColor : theme.textSecondaryColor)
                        .frame(width: 28, height: 25)
                        .background(theme.surfaceColor.opacity(theme.surfaceOpacity * 0.85), in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.glassStrokeColor, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var hostStatusColor: Color {
        guard let host = sessionVM.selectedHost else { return theme.textMutedColor }
        if sessionVM.wakingHostUUID == host.uuid {
            return theme.brandAccentColor
        }
        switch host.state {
        case .online: return theme.onlineColor
        case .offline: return theme.offlineColor
        case .unknown: return theme.textMutedColor
        }
    }
}

// MARK: - 3. Middle-Left Hero Game Spotlight

struct ConsoleHeroSpotlightView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    let theme: ConsoleThemeDefinition

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                if let app = sessionVM.focusedApp {
                    HStack(spacing: 7) {
                        if app.isRunning {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(theme.onlineColor)
                                    .frame(width: 6, height: 6)
                                Text("실행 중")
                            }
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(theme.onlineColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.onlineColor.opacity(0.16), in: Capsule())
                        }

                        if app.hdrSupported && sessionVM.settingsState.enableHdr {
                            Text("HDR10")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundColor(theme.textPrimaryColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }

                        if app.isFavorite {
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 9))
                                Text("즐겨찾기")
                            }
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(theme.brandAccentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(theme.brandAccentColor.opacity(0.18), in: Capsule())
                        }
                    }

                    Text(app.name)
                        .font(.system(size: 24, weight: .heavy))
                        .foregroundColor(theme.textPrimaryColor)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.55), radius: 10, y: 3)

                    HStack(spacing: 8) {
                        if let host = sessionVM.selectedHost {
                            if sessionVM.wakingHostUUID == host.uuid {
                                HStack(spacing: 8) {
                                    Text(
                                        sessionVM.pendingAutoLaunchAppName.map {
                                            "\(host.name) 깨우는 중 (\(sessionVM.wakingElapsedSeconds)s) · '\($0)' 자동 실행 대기"
                                        } ?? "\(host.name) 깨우는 중 (\(sessionVM.wakingElapsedSeconds)s)..."
                                    )
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(theme.brandAccentColor)

                                    Button {
                                        sessionVM.cancelWakingAutoLaunch()
                                    } label: {
                                        Text("취소")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2.5)
                                            .background(Color.white.opacity(0.18), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            } else {
                                Text(host.state == .offline
                                     ? "\(host.name) 오프라인 · [A] 또는 [X] 버튼으로 PC 켜기 확인"
                                     : "\(host.name) · \(sessionVM.settingsState.compactSummaryText)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(host.state == .offline ? theme.offlineColor : theme.textSecondaryColor)
                            }
                        }
                    }
                } else {
                    Text(emptyHeadline)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(theme.textPrimaryColor)
                    Text(emptySubtitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.textSecondaryColor)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .animation(.easeOut(duration: 0.16), value: sessionVM.focusedAppID)
    }

    private var emptyHeadline: String {
        if sessionVM.selectedHost == nil {
            return "연결된 게이밍 PC가 없습니다"
        }
        switch sessionVM.selectedTab {
        case .all: return "표시할 게임이 없습니다"
        case .recent: return "최근 플레이 기록이 없습니다"
        case .favorites: return "즐겨찾기한 게임이 없습니다"
        case .hidden: return "숨긴 게임이 없습니다"
        }
    }

    private var emptySubtitle: String {
        if sessionVM.selectedHost == nil {
            return "[B] 버튼을 눌러 로컬 네트워크 PC를 선택하거나 새로 페어링하세요."
        }
        return "[L1 / R1] 버튼으로 다른 필터 탭으로 이동하거나 [Y]로 앱 목록을 새로고침하세요."
    }
}

// MARK: - 4. Bottom Horizontal Card Carousel

struct ConsoleCarouselView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    let theme: ConsoleThemeDefinition

    var body: some View {
        let apps = sessionVM.visibleApps
        if apps.isEmpty {
            HStack {
                Button {
                    if sessionVM.selectedHost == nil {
                        sessionVM.overlayMode = .hostSwitcher
                    } else {
                        sessionVM.selectFilterTab(.all)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: sessionVM.selectedHost == nil ? "desktopcomputer" : "square.grid.2x2")
                        Text(sessionVM.selectedHost == nil ? "호스트 PC 연결하기" : "전체 게임 보기")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(theme.brandAccentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .frame(height: theme.cardHeight * theme.focusedCardScale + 24)
            .padding(.horizontal, 12)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(apps) { app in
                            let isFocused = (app.id == sessionVM.focusedApp?.id)
                            ConsoleGameCardView(
                                app: app,
                                artwork: sessionVM.cachedBoxArt(for: app),
                                isFocused: isFocused,
                                theme: theme
                            )
                            .id(app.id)
                            .onTapGesture {
                                if isFocused {
                                    sessionVM.launchFocusedApp()
                                } else {
                                    withAnimation(.spring(response: theme.springResponse, dampingFraction: theme.springDamping)) {
                                        sessionVM.setFocusedApp(id: app.id)
                                    }
                                }
                            }
                            .onLongPressGesture(minimumDuration: 0.45) {
                                sessionVM.setFocusedApp(id: app.id)
                                sessionVM.openQuickActionsForFocusedApp()
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .scrollClipDisabled(true)
                .frame(height: theme.cardHeight * theme.focusedCardScale + 24)
                .onAppear {
                    if let targetID = sessionVM.focusedApp?.id {
                        proxy.scrollTo(targetID, anchor: .center)
                    }
                }
                .onChange(of: sessionVM.focusedAppID) { newID in
                    guard let newID else { return }
                    withAnimation(.spring(response: theme.springResponse, dampingFraction: theme.springDamping)) {
                        proxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
    }
}

struct ConsoleAppGridView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    let theme: ConsoleThemeDefinition

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 5)

    var body: some View {
        let apps = sessionVM.visibleApps
        VStack(alignment: .leading, spacing: 6) {
            if let focused = sessionVM.focusedApp {
                HStack(spacing: 8) {
                    Text(focused.name)
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundColor(theme.textPrimaryColor)
                        .lineLimit(1)
                    if let host = sessionVM.selectedHost {
                        Text(sessionVM.wakingHostUUID == host.uuid
                             ? "깨우는 중 (\(sessionVM.wakingElapsedSeconds)s)"
                             : (host.state == .offline ? "오프라인" : sessionVM.settingsState.compactSummaryText))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(host.state == .offline ? theme.offlineColor : theme.textSecondaryColor)
                    }
                    Spacer()
                    Text("\(apps.count)개 게임")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(theme.textMutedColor)
                }
                .padding(.horizontal, 12)
            }

            if apps.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Text(sessionVM.searchQuery.isEmpty ? "표시할 게임이 없습니다" : "'\(sessionVM.searchQuery)' 검색 결과가 없습니다")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(theme.textPrimaryColor)
                        if !sessionVM.searchQuery.isEmpty {
                            Button("검색 초기화") {
                                sessionVM.clearSearchQuery()
                            }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(theme.brandAccentColor, in: Capsule())
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                }
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(apps) { app in
                                let isFocused = (app.id == sessionVM.focusedApp?.id)
                                ConsoleGameCardView(
                                    app: app,
                                    artwork: sessionVM.cachedBoxArt(for: app),
                                    isFocused: isFocused,
                                    theme: theme
                                )
                                .id(app.id)
                                .onTapGesture {
                                    if isFocused {
                                        sessionVM.launchFocusedApp()
                                    } else {
                                        withAnimation(.spring(response: theme.springResponse, dampingFraction: theme.springDamping)) {
                                            sessionVM.setFocusedApp(id: app.id)
                                        }
                                    }
                                }
                                .onLongPressGesture(minimumDuration: 0.45) {
                                    sessionVM.setFocusedApp(id: app.id)
                                    sessionVM.openQuickActionsForFocusedApp()
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .onAppear {
                        if let targetID = sessionVM.focusedApp?.id {
                            proxy.scrollTo(targetID, anchor: .center)
                        }
                    }
                    .onChange(of: sessionVM.focusedAppID) { newID in
                        guard let newID else { return }
                        withAnimation(.spring(response: theme.springResponse, dampingFraction: theme.springDamping)) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ConsoleGameCardView: View {
    let app: AppItem
    let artwork: UIImage?
    let isFocused: Bool
    let theme: ConsoleThemeDefinition

    var body: some View {
        let scale = isFocused ? theme.focusedCardScale : 1.0
        let accent = Color.deterministicAccent(for: app.name)

        ZStack(alignment: .bottomLeading) {
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: theme.cardWidth, height: theme.cardHeight)
                    .clipped()
            } else {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: [accent.opacity(0.85), theme.surfaceElevatedColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundColor(.white.opacity(0.18))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(12)

                    Text(app.name)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(3)
                        .padding(10)
                }
                .frame(width: theme.cardWidth, height: theme.cardHeight)
            }

            // Bottom subtle title bar only on focused or artwork-less cards
            if artwork != nil && isFocused {
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.75)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .frame(width: theme.cardWidth, height: theme.cardHeight)
            }

            // Top badges
            VStack {
                HStack {
                    if app.isRunning {
                        Text("LIVE")
                            .font(.system(size: 9, weight: .black))
                            .foregroundColor(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.onlineColor, in: Capsule())
                    }
                    Spacer()
                    if app.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundColor(theme.brandAccentColor)
                            .padding(4)
                            .background(Color.black.opacity(0.55), in: Circle())
                    }
                }
                .padding(7)
                Spacer()
            }
        }
        .frame(width: theme.cardWidth, height: theme.cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous)
                .strokeBorder(
                    isFocused ? theme.focusRingColor : Color.white.opacity(0.14),
                    lineWidth: isFocused ? theme.focusRingWidth : 1
                )
        )
        .shadow(
            color: Color.black.opacity(isFocused ? 0.65 : 0.40),
            radius: isFocused ? 16 : 6,
            y: isFocused ? 10 : 3
        )
        .shadow(
            color: isFocused ? theme.focusGlowColor.opacity(0.24) : .clear,
            radius: 8,
            y: 0
        )
        .opacity(isFocused ? 1.0 : theme.unfocusedCardOpacity)
        .scaleEffect(scale)
        .offset(y: isFocused ? -4 : 0)
        .zIndex(isFocused ? 2 : 0)
        .animation(.spring(response: theme.springResponse, dampingFraction: theme.springDamping), value: isFocused)
    }
}

// MARK: - 5. Bottom Controller Prompt Bar

struct ConsoleBottomPromptBarView: View {
    @ObservedObject var sessionVM: ConsoleSessionViewModel
    @ObservedObject var gamepadManager: LauncherGamepadManager
    let theme: ConsoleThemeDefinition

    var body: some View {
        let ps = gamepadManager.usesPlayStationGlyphs
        let swap = sessionVM.settingsState.swapABXYButtons
        let isOffline = sessionVM.selectedHost?.state == .offline

        HStack(spacing: 10) {
            PromptHintItem(
                kind: .a,
                title: (sessionVM.focusedApp?.isRunning == true) ? "이어하기" : "플레이",
                usesPlayStation: ps,
                swapABXY: swap,
                theme: theme
            ) {
                sessionVM.launchFocusedApp()
            }

            PromptHintItem(
                kind: .b,
                title: "호스트 전환",
                usesPlayStation: ps,
                swapABXY: swap,
                theme: theme
            ) {
                sessionVM.overlayMode = .hostSwitcher
            }

            PromptHintItem(
                kind: .x,
                title: isOffline ? "PC 깨우기 (WOL)" : "옵션",
                usesPlayStation: ps,
                swapABXY: swap,
                theme: theme
            ) {
                sessionVM.openQuickActionsForFocusedApp()
            }

            PromptHintItem(
                kind: .y,
                title: "새로고침",
                usesPlayStation: ps,
                swapABXY: swap,
                theme: theme
            ) {
                sessionVM.refreshSelectedHost(showToastOnComplete: true)
            }

            Spacer()

            PromptHintItem(
                kind: .l3,
                title: sessionVM.isGridView ? "캐러셀" : "그리드",
                usesPlayStation: ps,
                swapABXY: swap,
                theme: theme
            ) {
                sessionVM.toggleLibraryLayout()
            }

            if sessionVM.selectedHost?.state == .online {
                PromptHintItem(
                    kind: .r3,
                    title: "PC 종료",
                    usesPlayStation: ps,
                    swapABXY: swap,
                    theme: theme
                ) {
                    sessionVM.requestShutdownConfirmation()
                }
            }

            PromptHintItem(
                kind: .menu,
                title: "설정",
                usesPlayStation: ps,
                swapABXY: swap,
                theme: theme
            ) {
                sessionVM.overlayMode = .settings
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(theme.surfaceColor.opacity(theme.surfaceOpacity * 0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(theme.glassStrokeColor, lineWidth: 0.8))
    }
}
