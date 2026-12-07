//
//  ConsoleRootViewController.swift
//  Moonlight
//
//  GCEventViewController container that isolates UIKit Focus Engine interference
//  and coordinates strict controller handoff to StreamFrameViewController.
//

import Foundation
import GameController
import SwiftUI
import UIKit

@objc final class ConsoleBootstrap: NSObject {
    @objc static func makeRootViewController() -> UIViewController {
        let root = ConsoleRootViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.isNavigationBarHidden = true
        nav.interactivePopGestureRecognizer?.isEnabled = false
        return nav
    }
}

@objc(ConsoleSceneDelegate)
final class ConsoleSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        if let shortcutItem = connectionOptions.shortcutItem,
           let uuid = shortcutItem.userInfo?["UUID"] as? String {
            (UIApplication.shared.delegate as? AppDelegate)?.pcUuidToLoad = uuid
        }

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = ConsoleBootstrap.makeRootViewController()
        self.window = window
        (UIApplication.shared.delegate as? AppDelegate)?.window = window
        window.makeKeyAndVisible()
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
            appDelegate.pcUuidToLoad = shortcutItem.userInfo?["UUID"] as? String
            appDelegate.shortcutCompletionHandler = completionHandler
        }
        NotificationCenter.default.post(name: NSNotification.Name("ConsoleShortcutHostRequested"), object: nil)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        (UIApplication.shared.delegate as? AppDelegate)?.saveContext()
    }
}

final class ConsoleRootViewController: GCEventViewController {
    private let themeManager = ConsoleThemeManager()
    private let sessionVM = ConsoleSessionViewModel()
    private let gamepadManager = LauncherGamepadManager()

    private var hostingController: UIHostingController<ConsoleDashboardRootView>?

    override func viewDidLoad() {
        super.viewDidLoad()

        // Suppress UIKit's default controller focus boxes so our custom 120Hz gamepad router owns 100% of inputs
        self.controllerUserInteractionEnabled = false
        view.backgroundColor = .black

        wireSessionAndGamepad()
        embedSwiftUIRoot()
        registerLifecycleObservers()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        gamepadManager.swapABXYButtons = sessionVM.settingsState.swapABXYButtons
        gamepadManager.resumeFromStreaming()
        sessionVM.handleReturnFromStreaming()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - System Appearance & iPhone 16 Pro Landscape Constraints

    override var prefersStatusBarHidden: Bool {
        true
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        gamepadManager.hasConnectedGamepad
    }

    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        .all
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        .landscape
    }

    // MARK: - Wiring & Stream Handoff

    private func wireSessionAndGamepad() {
        gamepadManager.swapABXYButtons = sessionVM.settingsState.swapABXYButtons

        gamepadManager.onCommand = { [weak self] command in
            guard let self else { return }
            ConsoleInputRouter.handle(
                command: command,
                sessionVM: self.sessionVM,
                themeManager: self.themeManager
            )
            self.gamepadManager.swapABXYButtons = self.sessionVM.settingsState.swapABXYButtons
        }

        gamepadManager.onPresenceChanged = { [weak self] in
            self?.setNeedsUpdateOfHomeIndicatorAutoHidden()
        }

        sessionVM.onLaunchStream = { [weak self] config in
            self?.launchStream(with: config)
        }
    }

    private func embedSwiftUIRoot() {
        let rootView = ConsoleDashboardRootView(
            sessionVM: sessionVM,
            gamepadManager: gamepadManager,
            themeManager: themeManager
        )
        let hostVC = UIHostingController(rootView: rootView)
        hostVC.view.backgroundColor = .clear
        hostVC.view.translatesAutoresizingMaskIntoConstraints = false

        addChild(hostVC)
        view.addSubview(hostVC.view)
        NSLayoutConstraint.activate([
            hostVC.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostVC.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hostVC.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostVC.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hostVC.didMove(toParent: self)
        self.hostingController = hostVC
    }

    private func launchStream(with config: StreamConfiguration) {
        guard let nav = navigationController, nav.topViewController === self else {
            return
        }

        // Strict session isolation BEFORE creating StreamFrameViewController
        gamepadManager.suspendForStreaming()
        sessionVM.prepareForStreamingTransition()

        let streamVC = ConsoleStreamHelper.makeStreamViewController(withConfig: config)
        nav.pushViewController(streamVC, animated: true)
    }

    // MARK: - App Lifecycle Observers

    private func registerLifecycleObservers() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.sessionVM.handleBecomeActive()
            self?.gamepadManager.refreshControllerPresenceAndAttach()
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.sessionVM.handleResignActive()
        }

        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("ConsoleShortcutHostRequested"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.sessionVM.handleShortcutNotification()
        }
    }
}
