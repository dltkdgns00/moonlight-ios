//
//  ConsoleSessionViewModel.swift
//  Moonlight
//
//  Quick Resume session orchestrator, host/app state manager, and artwork/ambient cache.
//

import Foundation
import SwiftUI
import UIKit

@objc private final class ConsoleDiscoveryBridgeProxy: NSObject, DiscoveryCallback, PairCallback, AppAssetCallback {
    weak var owner: ConsoleSessionViewModel?

    func updateAllHosts(_ hosts: [Any]!) {
        let hostArray = (hosts as? [TemporaryHost]) ?? []
        owner?.handleDiscoveryUpdatedHosts(hostArray)
    }

    func startPairing(_ PIN: String!) {
        owner?.handlePairingStarted(pin: PIN ?? "0000")
    }

    func pairSuccessful(_ serverCert: Data!) {
        owner?.handlePairingSucceeded(serverCert: serverCert)
    }

    func pairFailed(_ message: String!) {
        owner?.handlePairingFailed(message: message ?? "페어링에 실패했습니다.")
    }

    func alreadyPaired() {
        owner?.handleAlreadyPaired()
    }

    func receivedAsset(for app: TemporaryApp!) {
        guard let app else { return }
        owner?.handleReceivedAsset(for: app)
    }
}

final class ConsoleSessionViewModel: ObservableObject {
    // MARK: - Published UI State
    @Published private(set) var hosts: [HostSnapshot] = []
    @Published private(set) var selectedHost: HostSnapshot?
    @Published private(set) var visibleApps: [AppItem] = []
    @Published var focusedAppID: String?
    @Published var selectedTab: LibraryFilterTab = .all
    @Published var overlayMode: ConsoleOverlayMode = .none
    @Published var modalState: ConsoleModalState?
    @Published var toast: ConsoleToast?
    @Published var isSyncingHost: Bool = false
    @Published var isBusyOverlay: Bool = false
    @Published var busyMessage: String = ""
    @Published var showHiddenApps: Bool = false
    @Published var settingsState: ConsoleSettingsState
    @Published private(set) var boxArtRevision: Int = 0
    @Published private(set) var ambientColor: UIColor?

    // Overlay selection indices for 100% Zero-Touch navigation
    @Published var hostOverlayIndex: Int = 0
    @Published var settingsCategory: SettingsCategory = .video
    @Published var settingsRowIndex: Int = 0
    @Published var isPresentingAddHostPrompt: Bool = false
    @Published var isPresentingCustomResolutionPrompt: Bool = false
    @Published var isPresentingCustomWolURLPrompt: Bool = false
    @Published var customWolEditingHostUUID: String? = nil
    @Published var uiSoundEnabled: Bool = ConsoleSoundEngine.shared.isEnabled

    // Stream launch callback wired by ConsoleRootViewController
    var onLaunchStream: ((StreamConfiguration) -> Void)?

    // MARK: - Internal Objective-C Core Managers
    private let bridgeProxy = ConsoleDiscoveryBridgeProxy()
    private var discoveryManager: DiscoveryManager!
    private var appAssetManager: AppAssetManager!
    private let operationQueue = OperationQueue()
    private var rawHostsByUUID: [String: TemporaryHost] = [:]
    private var rawAppsByKey: [String: TemporaryApp] = [:]
    private var pairingHost: TemporaryHost?

    private let boxArtCache = NSCache<NSString, UIImage>()
    private let ambientColorCache = NSCache<NSString, UIColor>()
    private var stateSyncTimer: Timer?
    private var toastDismissWorkItem: DispatchWorkItem?
    private var isBackgrounded: Bool = false
    private var isStreamingActive: Bool = false
    private var previousHostStates: [String: HostConnectionState] = [:]

    // MARK: - UserDefaults Keys
    private enum Keys {
        static let lastHostUUID = "console.lastSelectedHostUUID"
        static let lastFocusedAppByHost = "console.lastFocusedAppIDByHost"
        static let recentPlayed = "console.recentPlayedTimestamps"
        static let favorites = "console.favoriteAppKeys"
        static let showHidden = "console.showHiddenApps"
        static let customWolURLByHost = "console.customWolURLByHost"
    }

    init() {
        self.settingsState = ConsoleSettingsState.loadFromDataManager()
        self.showHiddenApps = UserDefaults.standard.bool(forKey: Keys.showHidden)
        self.bridgeProxy.owner = self

        CryptoManager.generateKeyPairUsingSSL()
        _ = IdManager.getUniqueId()

        self.appAssetManager = AppAssetManager(callback: bridgeProxy)

        let savedHosts = (DataManager().getHosts() as? [TemporaryHost]) ?? []
        for host in savedHosts {
            if host.activeAddress == nil { host.activeAddress = host.localAddress }
            if host.activeAddress == nil { host.activeAddress = host.externalAddress }
            if host.activeAddress == nil { host.activeAddress = host.address }
            if host.activeAddress == nil { host.activeAddress = host.ipv6Address }
            rawHostsByUUID[host.uuid] = host
        }

        self.discoveryManager = DiscoveryManager(hosts: savedHosts, andCallback: bridgeProxy)
        rebuildHostSnapshots()
        performQuickResumeBoot()
        startPollingAndSync()
    }

    deinit {
        stateSyncTimer?.invalidate()
        discoveryManager?.stopDiscovery()
        appAssetManager?.stopRetrieving()
    }

    // MARK: - Quick Resume & Lifecycle

    private func performQuickResumeBoot() {
        // 1. Check iOS Home Screen Quick Action shortcut if present
        if let appDelegate = UIApplication.shared.delegate as? AppDelegate,
           let shortcutUUID = appDelegate.pcUuidToLoad,
           let targetHost = rawHostsByUUID[shortcutUUID] {
            appDelegate.pcUuidToLoad = nil
            appDelegate.shortcutCompletionHandler?(true)
            appDelegate.shortcutCompletionHandler = nil
            selectHost(uuid: targetHost.uuid, autoEnter: true)
            return
        }

        // 2. Last connected host
        if let lastUUID = UserDefaults.standard.string(forKey: Keys.lastHostUUID),
           let lastHost = rawHostsByUUID[lastUUID],
           (lastHost.pairState == .paired || !lastHost.appList.isEmpty) {
            selectHost(uuid: lastHost.uuid, autoEnter: true)
            return
        }

        // 3. Any single paired/cached host
        let candidates = rawHostsByUUID.values
            .filter { $0.pairState == .paired || !$0.appList.isEmpty }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        if let first = candidates.first {
            selectHost(uuid: first.uuid, autoEnter: true)
            return
        }

        // 4. First-time user with no paired PCs: open Host Switcher / Onboarding
        overlayMode = .hostSwitcher
        hostOverlayIndex = 0
    }

    func handleShortcutNotification() {
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate,
              let shortcutUUID = appDelegate.pcUuidToLoad else { return }
        let matched = rawHostsByUUID[shortcutUUID]
        appDelegate.pcUuidToLoad = nil
        appDelegate.shortcutCompletionHandler?(matched != nil)
        appDelegate.shortcutCompletionHandler = nil
        if let matched {
            overlayMode = .none
            selectHost(uuid: matched.uuid, autoEnter: true)
        }
    }

    func handleBecomeActive() {
        isBackgrounded = false
        guard !isStreamingActive else { return }
        startPollingAndSync()
        if let current = selectedHost, current.isPaired {
            refreshSelectedHost(showToastOnComplete: false)
        }
    }

    func handleResignActive() {
        isBackgrounded = true
        stateSyncTimer?.invalidate()
        stateSyncTimer = nil
        discoveryManager.stopDiscovery()
    }

    func prepareForStreamingTransition() {
        isStreamingActive = true
        stateSyncTimer?.invalidate()
        stateSyncTimer = nil
        appAssetManager.stopRetrieving()
        discoveryManager.stopDiscovery()
    }

    func handleReturnFromStreaming() {
        guard isStreamingActive else { return }
        isStreamingActive = false
        isBackgrounded = false
        settingsState = ConsoleSettingsState.loadFromDataManager()
        startPollingAndSync()
        if selectedHost != nil {
            refreshSelectedHost(showToastOnComplete: false)
        }
    }

    private func startPollingAndSync() {
        discoveryManager.resetDiscoveryState()
        discoveryManager.startDiscovery()

        stateSyncTimer?.invalidate()
        stateSyncTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.syncObservedHostStates()
        }
    }

    private func syncObservedHostStates() {
        guard !isBackgrounded && !isStreamingActive else { return }
        rebuildHostSnapshots()

        // Auto-enter if user started with no paired host and a paired online host appears
        if selectedHost == nil {
            let pairedOnline = hosts.filter { $0.isPaired && $0.isOnline }
            if pairedOnline.count == 1, let onlyHost = pairedOnline.first {
                overlayMode = .none
                selectHost(uuid: onlyHost.uuid, autoEnter: true)
                return
            }
        }

        // Detect offline -> online transition (e.g., after WOL wake-up)
        if let active = selectedHost,
           let previous = previousHostStates[active.uuid],
           previous != .online,
           active.state == .online {
            showToast("'\(active.name)' PC가 온라인 상태가 되었습니다", icon: "checkmark.circle.fill", accent: true)
            refreshSelectedHost(showToastOnComplete: false)
        }

        for host in hosts {
            previousHostStates[host.uuid] = host.state
        }
    }

    // MARK: - Discovery & Host Management

    fileprivate func handleDiscoveryUpdatedHosts(_ discovered: [TemporaryHost]) {
        DispatchQueue.main.async {
            for host in discovered {
                if self.rawHostsByUUID[host.uuid] == nil {
                    self.rawHostsByUUID[host.uuid] = host
                }
            }
            self.rebuildHostSnapshots()

            // Pre-decode cached art in background
            for host in discovered {
                for case let app as TemporaryApp in host.appList {
                    self.predecodeBoxArtIfNeeded(for: app)
                }
            }
        }
    }

    private func rebuildHostSnapshots() {
        let sorted = rawHostsByUUID.values
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { HostSnapshot(host: $0, customWolURL: customWolURL(for: $0.uuid)) }
        hosts = sorted

        if let currentUUID = selectedHost?.uuid {
            selectedHost = sorted.first(where: { $0.uuid == currentUUID })
        }
        updateHomeScreenShortcuts()
    }

    func selectHost(uuid: String, autoEnter: Bool = false) {
        guard let host = rawHostsByUUID[uuid] else { return }
        UserDefaults.standard.set(host.uuid, forKey: Keys.lastHostUUID)
        selectedHost = HostSnapshot(host: host)
        previousHostStates[host.uuid] = selectedHost?.state

        // 0-second cached app display
        rebuildAppList(for: host, preserveFocus: false)

        if !autoEnter {
            overlayMode = .none
        }

        // Sync fresh serverinfo & applist asynchronously
        refreshHost(host, initiatePairIfUnpaired: !autoEnter, showToastOnComplete: false)
    }

    func activateHostFromOverlay(at index: Int) {
        if index < hosts.count {
            let snapshot = hosts[index]
            guard let rawHost = rawHostsByUUID[snapshot.uuid] else { return }

            if snapshot.state == .offline && !snapshot.isPaired {
                showToast("오프라인 상태의 페어링되지 않은 PC입니다", icon: "wifi.slash", accent: false)
                return
            }

            if snapshot.state == .online && !snapshot.isPaired {
                overlayMode = .none
                selectHost(uuid: snapshot.uuid, autoEnter: false)
                return
            }

            // Paired host (online or offline cached): switch straight to its library!
            overlayMode = .none
            selectHost(uuid: rawHost.uuid, autoEnter: true)
            if snapshot.state == .offline {
                showToast("\(snapshot.name) 오프라인 · [X] 버튼으로 PC를 깨울 수 있습니다", icon: "moon.zzz.fill", accent: true)
            }
        } else if index == hosts.count {
            // Manual IP entry
            isPresentingAddHostPrompt = true
        } else {
            // Network Test
            runNetworkDiagnostics()
        }
    }

    func refreshSelectedHost(showToastOnComplete: Bool = true) {
        guard let uuid = selectedHost?.uuid, let host = rawHostsByUUID[uuid] else {
            discoveryManager.resetDiscoveryState()
            discoveryManager.startDiscovery()
            if showToastOnComplete {
                showToast("네트워크에서 PC를 다시 탐색합니다", icon: "arrow.clockwise", accent: false)
            }
            return
        }
        refreshHost(host, initiatePairIfUnpaired: false, showToastOnComplete: showToastOnComplete)
    }

    private func refreshHost(_ host: TemporaryHost, initiatePairIfUnpaired: Bool, showToastOnComplete: Bool) {
        isSyncingHost = true
        ConsoleStreamHelper.fetchServerInfo(for: host, discoveryManager: discoveryManager) { [weak self] ok, errorMsg in
            guard let self else { return }
            self.rebuildHostSnapshots()
            if !ok {
                self.isSyncingHost = false
                if initiatePairIfUnpaired {
                    self.modalState = .alert(
                        title: "연결 실패",
                        message: errorMsg ?? "호스트에 연결할 수 없습니다."
                    )
                } else if showToastOnComplete {
                    self.showToast("PC가 현재 응답하지 않습니다 (캐시 목록 표시 중)", icon: "wifi.exclamationmark", accent: false)
                }
                return
            }

            if host.pairState == .paired {
                self.fetchAppsForPairedHost(host, showToastOnComplete: showToastOnComplete)
            } else if initiatePairIfUnpaired {
                self.isSyncingHost = false
                self.beginPairing(with: host)
            } else {
                self.isSyncingHost = false
            }
        }
    }

    private func fetchAppsForPairedHost(_ host: TemporaryHost, showToastOnComplete: Bool) {
        ConsoleStreamHelper.fetchAppList(for: host, discoveryManager: discoveryManager) { [weak self] ok, apps, _ in
            guard let self else { return }
            self.isSyncingHost = false

            if !ok || apps == nil {
                if showToastOnComplete {
                    self.showToast("앱 목록을 새로고침하지 못했습니다", icon: "exclamationmark.triangle.fill", accent: false)
                }
                return
            }

            self.mergeAppList(apps!, for: host)
            if self.selectedHost?.uuid == host.uuid {
                self.rebuildAppList(for: host, preserveFocus: true)
                self.appAssetManager.stopRetrieving()
                self.appAssetManager.retrieveAssets(from: host)
            }
            if showToastOnComplete {
                self.showToast("라이브러리를 최신 상태로 업데이트했습니다", icon: "checkmark.circle.fill", accent: true)
            }
        }
    }

    private func mergeAppList(_ newApps: Set<TemporaryApp>, for host: TemporaryHost) {
        let database = DataManager()
        var merged = (host.appList as? Set<TemporaryApp>) ?? Set<TemporaryApp>()

        for newApp in newApps {
            if let existing = merged.first(where: { $0.id == newApp.id }) {
                existing.name = newApp.name
                existing.hdrSupported = newApp.hdrSupported
            } else {
                newApp.host = host
                merged.insert(newApp)
            }
        }

        let newIDs = Set(newApps.compactMap { $0.id })
        let removed = merged.filter { app in
            guard let id = app.id else { return true }
            return !newIDs.contains(id)
        }
        for app in removed {
            merged.remove(app)
            database.remove(app)
        }

        host.appList = merged
        database.updateApps(forExisting: host)
        updateHomeScreenShortcuts()
    }

    // MARK: - Pairing

    private func beginPairing(with host: TemporaryHost) {
        pairingHost = host
        isBusyOverlay = true
        busyMessage = "\(host.name) 페어링 준비 중..."

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.discoveryManager.stopDiscoveryBlocking()
            let hMan = HttpManager(host: host)!
            let cert = CryptoManager.readCertFromFile()!
            let pairMan = PairManager(manager: hMan, clientCert: cert, callback: self.bridgeProxy)!
            DispatchQueue.main.async {
                self.isBusyOverlay = false
                self.operationQueue.addOperation(pairMan)
            }
        }
    }

    func cancelPairingModal() {
        operationQueue.cancelAllOperations()
        pairingHost = nil
        modalState = nil
        discoveryManager.startDiscovery()
    }

    fileprivate func handlePairingStarted(pin: String) {
        DispatchQueue.main.async {
            let name = self.pairingHost?.name ?? "PC"
            self.modalState = .pairingPIN(hostName: name, pin: pin)
        }
    }

    fileprivate func handlePairingSucceeded(serverCert: Data?) {
        DispatchQueue.main.async {
            if let host = self.pairingHost {
                host.serverCert = serverCert
                host.pairState = .paired
                DataManager().update(host)
                self.selectedHost = HostSnapshot(host: host)
                self.fetchAppsForPairedHost(host, showToastOnComplete: false)
            }
            self.pairingHost = nil
            self.modalState = nil
            self.discoveryManager.startDiscovery()
            self.rebuildHostSnapshots()
            self.showToast("PC 페어링이 완료되었습니다!", icon: "checkmark.seal.fill", accent: true)
        }
    }

    fileprivate func handlePairingFailed(message: String) {
        DispatchQueue.main.async {
            self.pairingHost = nil
            self.discoveryManager.startDiscovery()
            self.modalState = .alert(title: "페어링 실패", message: message)
        }
    }

    fileprivate func handleAlreadyPaired() {
        DispatchQueue.main.async {
            if let host = self.pairingHost {
                self.fetchAppsForPairedHost(host, showToastOnComplete: false)
            }
            self.pairingHost = nil
            self.modalState = nil
            self.discoveryManager.startDiscovery()
        }
    }

    // MARK: - Manual Host Add, WOL, Remove, Network Test

    func addHostManually(address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isBusyOverlay = true
        busyMessage = "\(trimmed) 탐색 중..."

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.discoveryManager.discoverHost(trimmed) { discoveredHost, errorMsg in
                DispatchQueue.main.async {
                    self.isBusyOverlay = false
                    if let host = discoveredHost {
                        self.rawHostsByUUID[host.uuid] = host
                        DataManager().update(host)
                        self.rebuildHostSnapshots()
                        self.overlayMode = .none
                        self.selectHost(uuid: host.uuid, autoEnter: false)
                    } else {
                        self.modalState = .alert(
                            title: "PC를 찾을 수 없음",
                            message: errorMsg ?? "입력한 IP 주소의 호스트에 연결할 수 없습니다."
                        )
                    }
                }
            }
        }
    }

    func customWolURL(for hostUUID: String) -> String? {
        let map = (UserDefaults.standard.dictionary(forKey: Keys.customWolURLByHost) as? [String: String]) ?? [:]
        guard let url = map[hostUUID]?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
            return nil
        }
        return url
    }

    func setCustomWolURL(_ rawURL: String, for hostUUID: String) {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        var map = (UserDefaults.standard.dictionary(forKey: Keys.customWolURLByHost) as? [String: String]) ?? [:]

        if trimmed.isEmpty {
            map.removeValue(forKey: hostUUID)
            UserDefaults.standard.set(map, forKey: Keys.customWolURLByHost)
            rebuildHostSnapshots()
            showToast("HTTP WOL URL을 삭제했습니다", icon: "bolt.slash", accent: false)
            return
        }

        guard let parsed = URL(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              parsed.host != nil else {
            modalState = .alert(
                title: "잘못된 URL 형식",
                message: "http:// 또는 https://로 시작하는 올바른 WOL URL을 입력해 주세요."
            )
            return
        }

        map[hostUUID] = trimmed
        UserDefaults.standard.set(map, forKey: Keys.customWolURLByHost)
        rebuildHostSnapshots()
        showToast("HTTP WOL URL을 저장했습니다", icon: "bolt.fill", accent: true)
    }

    func beginEditingCustomWolURL(for hostUUID: String? = nil) {
        let targetUUID = hostUUID ?? selectedHost?.uuid ?? hosts.first?.uuid
        guard let targetUUID else {
            showToast("먼저 호스트 PC를 선택하거나 추가해 주세요", icon: "desktopcomputer", accent: false)
            return
        }
        customWolEditingHostUUID = targetUUID
        isPresentingCustomWolURLPrompt = true
    }

    func toggleUISoundEffects() {
        uiSoundEnabled.toggle()
        ConsoleSoundEngine.shared.isEnabled = uiSoundEnabled
        if uiSoundEnabled {
            ConsoleSoundEngine.shared.play(.action)
        }
        showToast(uiSoundEnabled ? "런처 UI 효과음 켜짐" : "런처 UI 효과음 꺼짐", icon: uiSoundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill", accent: uiSoundEnabled)
    }

    func sendWakeOnLAN(to hostSnapshot: HostSnapshot? = nil) {
        let targetSnapshot = hostSnapshot ?? selectedHost
        guard let targetSnapshot, let rawHost = rawHostsByUUID[targetSnapshot.uuid] else { return }

        guard targetSnapshot.canWakeOnLAN else {
            modalState = .alert(
                title: "Wake-on-LAN 불가",
                message: "MAC 주소 또는 HTTP WOL URL이 설정되어 있지 않습니다. 호스트 관리 또는 설정에서 HTTP WOL URL을 등록해 주세요."
            )
            return
        }

        if targetSnapshot.hasValidMAC {
            DispatchQueue.global(qos: .userInitiated).async {
                WakeOnLanManager.wake(rawHost)
            }
        }

        if let urlString = customWolURL(for: targetSnapshot.uuid), let url = URL(string: urlString) {
            showToast("\(rawHost.name) HTTP WOL 요청 전송 중...", icon: "bolt.fill", accent: true)
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.httpMethod = "GET"
            URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let error {
                        self.showToast("HTTP WOL 요청 실패: \(error.localizedDescription)", icon: "exclamationmark.triangle.fill", accent: false)
                        return
                    }
                    let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
                    if (200...299).contains(statusCode) {
                        self.showToast("\(rawHost.name) HTTP WOL 완료 (HTTP \(statusCode))", icon: "bolt.fill", accent: true)
                    } else {
                        self.showToast("HTTP WOL 응답 오류 (HTTP \(statusCode))", icon: "exclamationmark.triangle.fill", accent: false)
                    }
                }
            }.resume()
        } else {
            showToast("\(rawHost.name)에 WOL 깨우기 신호를 전송했습니다", icon: "bolt.fill", accent: true)
        }
    }

    func removeHost(uuid: String) {
        guard let host = rawHostsByUUID[uuid] else { return }
        discoveryManager.removeHost(fromDiscovery: host)
        DataManager().remove(host)
        rawHostsByUUID.removeValue(forKey: uuid)

        if selectedHost?.uuid == uuid {
            selectedHost = nil
            visibleApps = []
            focusedAppID = nil
            ambientColor = nil
            if UserDefaults.standard.string(forKey: Keys.lastHostUUID) == uuid {
                UserDefaults.standard.removeObject(forKey: Keys.lastHostUUID)
            }
        }
        rebuildHostSnapshots()
        hostOverlayIndex = min(hostOverlayIndex, max(0, hosts.count - 1))
        showToast("'\(host.name)' 호스트를 삭제했습니다", icon: "trash.fill", accent: false)
    }

    func runNetworkDiagnostics() {
        isBusyOverlay = true
        busyMessage = "네트워크 포트 연결 상태 진단 중..."
        ConsoleStreamHelper.runNetworkTest { [weak self] _, _, message in
            guard let self else { return }
            self.isBusyOverlay = false
            self.modalState = .alert(title: "네트워크 진단 완료", message: message)
        }
    }

    // MARK: - App List Filtering, Sorting & Box Art Cache

    var availableFilterTabs: [LibraryFilterTab] {
        var tabs: [LibraryFilterTab] = [.all, .recent, .favorites]
        if showHiddenApps {
            tabs.append(.hidden)
        }
        return tabs
    }

    func cycleFilterTab(forward: Bool) {
        let tabs = availableFilterTabs
        guard !tabs.isEmpty else { return }
        let idx = tabs.firstIndex(of: selectedTab) ?? 0
        let nextIdx = (idx + (forward ? 1 : -1) + tabs.count) % tabs.count
        selectFilterTab(tabs[nextIdx])
    }

    func selectFilterTab(_ tab: LibraryFilterTab) {
        selectedTab = tab
        if let uuid = selectedHost?.uuid, let host = rawHostsByUUID[uuid] {
            rebuildAppList(for: host, preserveFocus: true)
        }
    }

    func toggleShowHiddenApps() {
        showHiddenApps.toggle()
        UserDefaults.standard.set(showHiddenApps, forKey: Keys.showHidden)
        if !showHiddenApps && selectedTab == .hidden {
            selectedTab = .all
        }
        if let uuid = selectedHost?.uuid, let host = rawHostsByUUID[uuid] {
            rebuildAppList(for: host, preserveFocus: true)
        }
        showToast(showHiddenApps ? "숨긴 게임 탭이 활성화되었습니다" : "숨긴 게임이 숨겨졌습니다", icon: "eye.fill", accent: false)
    }

    private func rebuildAppList(for host: TemporaryHost, preserveFocus: Bool) {
        let recents = recentTimestamps()
        let favorites = favoriteKeys()
        let runningID = host.currentGame

        let allRaw = (host.appList as? Set<TemporaryApp>) ?? Set<TemporaryApp>()
        var items: [AppItem] = []

        for app in allRaw {
            guard let appID = app.id, let name = app.name else { continue }
            let key = "\(host.uuid):\(appID)"
            rawAppsByKey[key] = app

            let isRunning = (runningID != nil && runningID != "0" && runningID == appID)
            let item = AppItem(
                id: appID,
                name: name,
                hostUUID: host.uuid,
                hdrSupported: app.hdrSupported,
                isHidden: app.hidden,
                isRunning: isRunning,
                isFavorite: favorites.contains(key),
                lastPlayedAt: recents[key] ?? 0
            )

            switch selectedTab {
            case .all:
                if !item.isHidden { items.append(item) }
            case .recent:
                if !item.isHidden && (item.lastPlayedAt > 0 || item.isRunning) { items.append(item) }
            case .favorites:
                if !item.isHidden && item.isFavorite { items.append(item) }
            case .hidden:
                if item.isHidden { items.append(item) }
            }

            predecodeBoxArtIfNeeded(for: app)
        }

        items.sort { lhs, rhs in
            if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
            if selectedTab == .recent || (selectedTab == .all && (lhs.lastPlayedAt > 0 || rhs.lastPlayedAt > 0)) {
                if lhs.lastPlayedAt != rhs.lastPlayedAt {
                    return lhs.lastPlayedAt > rhs.lastPlayedAt
                }
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        visibleApps = items

        // Restore focus cleanly
        if preserveFocus, let currentFocus = focusedAppID, items.contains(where: { $0.id == currentFocus }) {
            updateAmbientColorForFocusedApp()
            return
        }

        if let running = items.first(where: { $0.isRunning }) {
            focusedAppID = running.id
        } else if let savedMap = UserDefaults.standard.dictionary(forKey: Keys.lastFocusedAppByHost) as? [String: String],
                  let savedAppID = savedMap[host.uuid],
                  items.contains(where: { $0.id == savedAppID }) {
            focusedAppID = savedAppID
        } else {
            focusedAppID = items.first?.id
        }

        updateAmbientColorForFocusedApp()
    }

    var focusedApp: AppItem? {
        guard let focusedAppID else { return visibleApps.first }
        return visibleApps.first(where: { $0.id == focusedAppID }) ?? visibleApps.first
    }

    func setFocusedApp(id: String) {
        guard focusedAppID != id else { return }
        focusedAppID = id
        if let hostUUID = selectedHost?.uuid {
            var map = (UserDefaults.standard.dictionary(forKey: Keys.lastFocusedAppByHost) as? [String: String]) ?? [:]
            map[hostUUID] = id
            UserDefaults.standard.set(map, forKey: Keys.lastFocusedAppByHost)
        }
        updateAmbientColorForFocusedApp()
    }

    func moveFocus(delta: Int) {
        guard !visibleApps.isEmpty else { return }
        let currentIndex = visibleApps.firstIndex(where: { $0.id == focusedAppID }) ?? 0
        let nextIndex = max(0, min(visibleApps.count - 1, currentIndex + delta))
        guard nextIndex != currentIndex || focusedAppID == nil else { return }
        setFocusedApp(id: visibleApps[nextIndex].id)
    }

    func cachedBoxArt(for app: AppItem) -> UIImage? {
        let key = app.compositeKey as NSString
        if let cached = boxArtCache.object(forKey: key) {
            return cached
        }
        if let rawApp = rawAppsByKey[app.compositeKey],
           let decoded = ConsoleStreamHelper.decodeBoxArt(for: rawApp) {
            boxArtCache.setObject(decoded, forKey: key)
            if let extracted = UIColor.extractAmbientAccent(from: decoded) {
                ambientColorCache.setObject(extracted, forKey: key)
            }
            return decoded
        }
        return nil
    }

    private func predecodeBoxArtIfNeeded(for app: TemporaryApp) {
        guard let hostUUID = app.host?.uuid, let appID = app.id else { return }
        let key = "\(hostUUID):\(appID)" as NSString
        if boxArtCache.object(forKey: key) != nil { return }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self,
                  let decoded = ConsoleStreamHelper.decodeBoxArt(for: app) else { return }
            let extracted = UIColor.extractAmbientAccent(from: decoded)
            DispatchQueue.main.async {
                self.boxArtCache.setObject(decoded, forKey: key)
                if let extracted {
                    self.ambientColorCache.setObject(extracted, forKey: key)
                }
                if self.focusedApp?.compositeKey == (key as String) {
                    self.ambientColor = extracted
                }
            }
        }
    }

    fileprivate func handleReceivedAsset(for app: TemporaryApp) {
        guard let hostUUID = app.host?.uuid, let appID = app.id else { return }
        let key = "\(hostUUID):\(appID)" as NSString
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            if let decoded = ConsoleStreamHelper.decodeBoxArt(for: app) {
                let extracted = UIColor.extractAmbientAccent(from: decoded)
                DispatchQueue.main.async {
                    self.boxArtCache.setObject(decoded, forKey: key)
                    if let extracted {
                        self.ambientColorCache.setObject(extracted, forKey: key)
                    }
                    self.boxArtRevision += 1
                    if self.focusedApp?.compositeKey == (key as String) {
                        self.ambientColor = extracted
                    }
                }
            }
        }
    }

    private func updateAmbientColorForFocusedApp() {
        guard let app = focusedApp else {
            ambientColor = nil
            return
        }
        let key = app.compositeKey as NSString
        if let cached = ambientColorCache.object(forKey: key) {
            ambientColor = cached
        } else if let image = boxArtCache.object(forKey: key),
                  let extracted = UIColor.extractAmbientAccent(from: image) {
            ambientColorCache.setObject(extracted, forKey: key)
            ambientColor = extracted
        } else {
            ambientColor = nil
        }
    }

    // MARK: - Launch, Running Game Options, Favorites, Hide

    func launchFocusedApp() {
        guard let app = focusedApp else {
            if let host = selectedHost, host.state == .offline {
                sendWakeOnLAN(to: host)
            } else {
                overlayMode = .hostSwitcher
            }
            return
        }

        if let host = selectedHost, host.state == .offline {
            showToast("PC가 오프라인입니다 · [X] 버튼으로 WOL 깨우기 신호를 보내세요", icon: "bolt.slash.fill", accent: true)
            return
        }

        guard let rawApp = rawAppsByKey[app.compositeKey],
              let rawHost = rawApp.host else { return }

        appAssetManager.stopRetrieving()

        if let running = findRunningApp(on: rawHost), running.id != rawApp.id {
            modalState = .actionSheet(
                title: rawApp.name ?? app.name,
                subtitle: "현재 '\(running.name ?? "다른 게임")'이(가) 실행 중입니다",
                items: [
                    ConsoleModalAction(
                        id: "quit_and_launch",
                        title: "기존 게임 종료 후 새로 시작",
                        subtitle: "\(running.name ?? "실행 중인 앱") 종료 후 \(app.name) 실행",
                        systemImage: "play.fill",
                        isDestructive: true,
                        actionID: "quit_and_launch:\(app.compositeKey)"
                    ),
                    ConsoleModalAction(
                        id: "resume_running",
                        title: "실행 중인 \(running.name ?? "게임") 이어하기",
                        subtitle: "진행 중인 스트림 세션으로 바로 복귀",
                        systemImage: "arrow.uturn.forward.circle.fill",
                        isDestructive: false,
                        actionID: "resume_running:\(rawHost.uuid):\(running.id ?? "")"
                    ),
                    ConsoleModalAction(
                        id: "cancel",
                        title: "취소",
                        subtitle: nil,
                        systemImage: "xmark.circle",
                        isDestructive: false,
                        actionID: "dismiss"
                    )
                ],
                selectedIndex: 0
            )
            return
        }

        performStreamLaunch(rawApp: rawApp)
    }

    func openQuickActionsForFocusedApp() {
        guard let host = selectedHost else { return }

        if host.state == .offline {
            sendWakeOnLAN(to: host)
            return
        }

        guard let app = focusedApp,
              let rawApp = rawAppsByKey[app.compositeKey],
              let rawHost = rawApp.host else { return }

        var actions: [ConsoleModalAction] = [
            ConsoleModalAction(
                id: "toggle_fav",
                title: app.isFavorite ? "즐겨찾기에서 제거" : "즐겨찾기에 추가",
                subtitle: nil,
                systemImage: app.isFavorite ? "star.slash.fill" : "star.fill",
                isDestructive: false,
                actionID: "toggle_fav:\(app.compositeKey)"
            )
        ]

        if let running = findRunningApp(on: rawHost) {
            actions.append(
                ConsoleModalAction(
                    id: "quit_running",
                    title: "실행 중인 '\(running.name ?? "앱")' 종료",
                    subtitle: "호스트 PC의 현재 세션을 종료합니다",
                    systemImage: "stop.circle.fill",
                    isDestructive: true,
                    actionID: "quit_only:\(rawHost.uuid)"
                )
            )
        }

        actions.append(
            ConsoleModalAction(
                id: "toggle_hide",
                title: app.isHidden ? "숨김 해제" : "라이브러리에서 숨기기",
                subtitle: nil,
                systemImage: app.isHidden ? "eye.fill" : "eye.slash.fill",
                isDestructive: !app.isHidden,
                actionID: "toggle_hide:\(app.compositeKey)"
            )
        )

        actions.append(
            ConsoleModalAction(
                id: "cancel",
                title: "닫기",
                subtitle: nil,
                systemImage: "xmark.circle",
                isDestructive: false,
                actionID: "dismiss"
            )
        )

        modalState = .actionSheet(
            title: app.name,
            subtitle: host.name,
            items: actions,
            selectedIndex: 0
        )
    }

    func openHostActionsInOverlay(at index: Int) {
        guard index < hosts.count else { return }
        let host = hosts[index]

        var actions: [ConsoleModalAction] = []
        if host.state != .online {
            actions.append(
                ConsoleModalAction(
                    id: "wol",
                    title: "Wake-on-LAN PC 깨우기",
                    subtitle: host.hasCustomWolURL ? "HTTP WOL + 로컬 패킷" : (host.mac ?? "MAC 주소 미확인"),
                    systemImage: "bolt.fill",
                    isDestructive: false,
                    actionID: "wol:\(host.uuid)"
                )
            )
        }
        actions.append(
            ConsoleModalAction(
                id: "edit_wol_url",
                title: "HTTP WOL URL 설정",
                subtitle: host.maskedWolURLDisplay,
                systemImage: "link",
                isDestructive: false,
                actionID: "edit_wol_url:\(host.uuid)"
            )
        )
        actions.append(
            ConsoleModalAction(
                id: "toggle_hidden_apps",
                title: showHiddenApps ? "숨긴 게임 탭 끄기" : "숨긴 게임 모두 보기",
                subtitle: "라이브러리 필터에 숨긴 게임 탭을 표시합니다",
                systemImage: showHiddenApps ? "eye.slash" : "eye.fill",
                isDestructive: false,
                actionID: "toggle_hidden_tab"
            )
        )
        actions.append(
            ConsoleModalAction(
                id: "remove_host",
                title: "이 PC 삭제",
                subtitle: "\(host.name) 저장 정보 제거",
                systemImage: "trash.fill",
                isDestructive: true,
                actionID: "remove_host:\(host.uuid)"
            )
        )
        actions.append(
            ConsoleModalAction(
                id: "cancel",
                title: "닫기",
                subtitle: nil,
                systemImage: "xmark.circle",
                isDestructive: false,
                actionID: "dismiss"
            )
        )

        modalState = .actionSheet(
            title: host.name,
            subtitle: host.state.label,
            items: actions,
            selectedIndex: 0
        )
    }

    func executeModalAction(_ action: ConsoleModalAction) {
        let command = action.actionID
        modalState = nil

        if command == "dismiss" {
            return
        }
        if command == "toggle_hidden_tab" {
            toggleShowHiddenApps()
            return
        }
        if command.hasPrefix("wol:") {
            let uuid = String(command.dropFirst(4))
            if let snap = hosts.first(where: { $0.uuid == uuid }) {
                sendWakeOnLAN(to: snap)
            }
            return
        }
        if command.hasPrefix("edit_wol_url:") {
            let uuid = String(command.dropFirst("edit_wol_url:".count))
            beginEditingCustomWolURL(for: uuid)
            return
        }
        if command.hasPrefix("remove_host:") {
            let uuid = String(command.dropFirst("remove_host:".count))
            removeHost(uuid: uuid)
            return
        }
        if command.hasPrefix("toggle_fav:") {
            let key = String(command.dropFirst("toggle_fav:".count))
            toggleFavorite(compositeKey: key)
            return
        }
        if command.hasPrefix("toggle_hide:") {
            let key = String(command.dropFirst("toggle_hide:".count))
            toggleHidden(compositeKey: key)
            return
        }
        if command.hasPrefix("quit_only:") {
            let hostUUID = String(command.dropFirst("quit_only:".count))
            quitRunningApp(hostUUID: hostUUID, thenLaunch: nil)
            return
        }
        if command.hasPrefix("quit_and_launch:") {
            let key = String(command.dropFirst("quit_and_launch:".count))
            if let rawApp = rawAppsByKey[key], let hostUUID = rawApp.host?.uuid {
                quitRunningApp(hostUUID: hostUUID, thenLaunch: rawApp)
            }
            return
        }
        if command.hasPrefix("resume_running:") {
            let key = String(command.dropFirst("resume_running:".count))
            if let rawApp = rawAppsByKey[key] {
                performStreamLaunch(rawApp: rawApp)
            }
        }
    }

    private func quitRunningApp(hostUUID: String, thenLaunch nextApp: TemporaryApp?) {
        guard let host = rawHostsByUUID[hostUUID] else { return }
        isBusyOverlay = true
        busyMessage = "실행 중인 게임 종료 중..."

        ConsoleStreamHelper.quitRunningApp(for: host, discoveryManager: discoveryManager) { [weak self] success, errorMsg in
            guard let self else { return }
            self.isBusyOverlay = false
            self.rebuildHostSnapshots()
            self.rebuildAppList(for: host, preserveFocus: true)

            if !success {
                self.modalState = .alert(title: "앱 종료 실패", message: errorMsg ?? "실행 중인 앱을 종료하지 못했습니다.")
                return
            }

            if let nextApp {
                self.performStreamLaunch(rawApp: nextApp)
            } else {
                self.showToast("실행 중인 게임을 종료했습니다", icon: "stop.circle.fill", accent: true)
            }
        }
    }

    private func performStreamLaunch(rawApp: TemporaryApp) {
        if let hostUUID = rawApp.host?.uuid, let appID = rawApp.id {
            recordPlayed(compositeKey: "\(hostUUID):\(appID)")
            var map = (UserDefaults.standard.dictionary(forKey: Keys.lastFocusedAppByHost) as? [String: String]) ?? [:]
            map[hostUUID] = appID
            UserDefaults.standard.set(map, forKey: Keys.lastFocusedAppByHost)
        }
        let config = ConsoleStreamHelper.buildStreamConfiguration(for: rawApp)
        onLaunchStream?(config)
    }

    private func findRunningApp(on host: TemporaryHost) -> TemporaryApp? {
        guard let runningID = host.currentGame, runningID != "0" else { return nil }
        for case let app as TemporaryApp in host.appList where app.id == runningID {
            return app
        }
        return nil
    }

    private func toggleFavorite(compositeKey: String) {
        var set = favoriteKeys()
        let added: Bool
        if set.contains(compositeKey) {
            set.remove(compositeKey)
            added = false
        } else {
            set.insert(compositeKey)
            added = true
        }
        UserDefaults.standard.set(Array(set), forKey: Keys.favorites)
        if let uuid = selectedHost?.uuid, let host = rawHostsByUUID[uuid] {
            rebuildAppList(for: host, preserveFocus: true)
        }
        showToast(added ? "즐겨찾기에 추가했습니다" : "즐겨찾기에서 제거했습니다", icon: added ? "star.fill" : "star.slash", accent: added)
    }

    private func toggleHidden(compositeKey: String) {
        guard let rawApp = rawAppsByKey[compositeKey], let host = rawApp.host else { return }
        rawApp.hidden.toggle()
        DataManager().updateApps(forExisting: host)
        rebuildAppList(for: host, preserveFocus: false)
        showToast(rawApp.hidden ? "게임을 숨김 처리했습니다" : "게임 숨김을 해제했습니다", icon: rawApp.hidden ? "eye.slash.fill" : "eye.fill", accent: false)
    }

    // MARK: - Persistence Helpers

    private func recentTimestamps() -> [String: TimeInterval] {
        (UserDefaults.standard.dictionary(forKey: Keys.recentPlayed) as? [String: TimeInterval]) ?? [:]
    }

    private func recordPlayed(compositeKey: String) {
        var recents = recentTimestamps()
        recents[compositeKey] = Date().timeIntervalSince1970
        UserDefaults.standard.set(recents, forKey: Keys.recentPlayed)
    }

    private func favoriteKeys() -> Set<String> {
        let array = UserDefaults.standard.stringArray(forKey: Keys.favorites) ?? []
        return Set(array)
    }

    private func updateHomeScreenShortcuts() {
        var quickActions: [UIApplicationShortcutItem] = []
        for host in rawHostsByUUID.values where host.appList.count > 0 {
            let item = UIApplicationShortcutItem(
                type: "PC",
                localizedTitle: host.name,
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(type: .play),
                userInfo: ["UUID": host.uuid as NSSecureCoding]
            )
            quickActions.append(item)
        }
        UIApplication.shared.shortcutItems = quickActions
    }

    // MARK: - Settings Actions

    func saveSettingsAndClose() {
        settingsState.saveToDataManager()
        overlayMode = .none
        showToast("스트리밍 설정이 저장되었습니다", icon: "checkmark.circle.fill", accent: true)
    }

    func applyiPhone16ProOptimalPreset() {
        let maxFPS = min(120, ConsoleStreamHelper.maximumDisplayFPS())
        let dims = ConsoleSettingsState.dimensions(for: .fullScreen, customWidth: 0, customHeight: 0)
        settingsState.resolutionPreset = .fullScreen
        settingsState.width = dims.0
        settingsState.height = dims.1
        settingsState.framerate = maxFPS >= 120 ? 120 : 60
        settingsState.bitrateKbps = ConsoleStreamHelper.recommendedBitrateKbps(
            forWidth: dims.0,
            height: dims.1,
            fps: settingsState.framerate
        )
        // Snap to bitrate table
        settingsState.bitrateKbps = ConsoleSettingsState.bitrateTableKbps.first(where: { settingsState.bitrateKbps <= $0 }) ?? 60000
        settingsState.enableHdr = ConsoleStreamHelper.supportsHDR10()
        settingsState.preferredCodec = ConsoleStreamHelper.supportsHardwareAV1() ? .av1 : (ConsoleStreamHelper.supportsHardwareHEVC() ? .hevc : .auto)
        settingsState.onscreenControls = 0 // Off for Backbone Pro physical play
        settingsState.useFramePacing = false // Lowest latency
        showToast("iPhone 16 Pro + Backbone Pro 최적 프리셋 적용", icon: "sparkles", accent: true)
    }

    func applyCustomResolution(width: Int, height: Int) {
        let maxDim = ConsoleStreamHelper.supportsHardwareHEVC() ? 8192 : 4096
        let clampedW = max(256, min(width, maxDim))
        let clampedH = max(256, min(height, maxDim))
        settingsState.resolutionPreset = .custom
        settingsState.width = clampedW
        settingsState.height = clampedH
        let rec = ConsoleStreamHelper.recommendedBitrateKbps(forWidth: clampedW, height: clampedH, fps: settingsState.framerate)
        settingsState.bitrateKbps = ConsoleSettingsState.bitrateTableKbps.first(where: { rec <= $0 }) ?? 20000
    }

    // MARK: - Toast Feedback

    func showToast(_ message: String, icon: String, accent: Bool) {
        toastDismissWorkItem?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toast = ConsoleToast(message: message, systemImage: icon, isAccent: accent)
        }
        let item = DispatchWorkItem { [weak self] in
            withAnimation(.easeIn(duration: 0.2)) {
                self?.toast = nil
            }
        }
        toastDismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: item)
    }
}
