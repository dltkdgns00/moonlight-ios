//
//  LauncherGamepadManager.swift
//  Moonlight
//
//  Backbone Pro & MFi physical controller navigation engine with strict streaming handoff isolation.
//

import Foundation
import GameController
import UIKit

enum GamepadDirection: Equatable {
    case left, right, up, down
}

enum GamepadCommand {
    case move(GamepadDirection)
    case confirm          // A (bottom face button)
    case cancelOrBack     // B (right face button)
    case secondaryAction  // X (left face button)
    case tertiaryAction   // Y (top face button)
    case previousTab      // L1 / LB
    case nextTab          // R1 / RB
    case toggleSettings   // Menu (Options / ≡)
    case openHostSwitcher // Select / Options
}

final class LauncherGamepadManager: ObservableObject {
    @Published private(set) var hasConnectedGamepad: Bool = false
    @Published private(set) var isBackboneController: Bool = false
    @Published private(set) var controllerDisplayName: String = "컨트롤러 대기 중"
    @Published private(set) var batteryFraction: Float? = nil
    @Published private(set) var usesPlayStationGlyphs: Bool = false

    var onCommand: ((GamepadCommand) -> Void)?
    var onPresenceChanged: (() -> Void)?
    var swapABXYButtons: Bool = false

    private var isSuspended: Bool = false
    private var awaitingNeutralRelease: Bool = false

    // Edge-trigger state tracking
    private var prevA = false
    private var prevB = false
    private var prevX = false
    private var prevY = false
    private var prevL1 = false
    private var prevR1 = false
    private var prevMenu = false
    private var prevOptions = false

    // Continuous repeat scroll tracking
    private var activeDirection: GamepadDirection?
    private var repeatTimer: Timer?
    private var repeatStepCount: Int = 0

    // Haptics
    private let selectionHaptic = UISelectionFeedbackGenerator()
    private let impactHaptic = UIImpactFeedbackGenerator(style: .light)

    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?

    private let stickEngageThreshold: Float = 0.48
    private let stickReleaseThreshold: Float = 0.30

    init() {
        selectionHaptic.prepare()
        impactHaptic.prepare()

        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, !self.isSuspended else { return }
            self.refreshControllerPresenceAndAttach()
        }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, !self.isSuspended else { return }
            self.stopRepeatTimer()
            self.refreshControllerPresenceAndAttach()
        }

        refreshControllerPresenceAndAttach()
    }

    deinit {
        stopRepeatTimer()
        if let connectObserver { NotificationCenter.default.removeObserver(connectObserver) }
        if let disconnectObserver { NotificationCenter.default.removeObserver(disconnectObserver) }
        detachAllControllerHandlers()
    }

    // MARK: - Strict Session Isolation

    func suspendForStreaming() {
        isSuspended = true
        stopRepeatTimer()
        resetEdgeStates()
        detachAllControllerHandlers()
        ConsoleSoundEngine.shared.stopAll()
    }

    func resumeFromStreaming() {
        guard isSuspended else { return }
        isSuspended = false
        stopRepeatTimer()
        resetEdgeStates()
        refreshControllerPresenceAndAttach()

        // Neutral Input Gate: ignore held buttons (e.g. Start+Select+L1+R1 quit combo) until released
        if anyInputCurrentlyPressed() {
            awaitingNeutralRelease = true
        }
    }

    // MARK: - Controller Attachment & Hardware Identification

    func refreshControllerPresenceAndAttach() {
        let supported = GCController.controllers().filter { $0.extendedGamepad != nil }
        hasConnectedGamepad = !supported.isEmpty

        if let primary = supported.first {
            let vendor = primary.vendorName ?? ""
            let category = primary.productCategory
            let combined = "\(vendor) \(category)".lowercased()
            let backboneDetected = combined.contains("backbone")
            isBackboneController = backboneDetected

            if backboneDetected {
                if combined.contains("pro") {
                    controllerDisplayName = "Backbone Pro"
                } else {
                    controllerDisplayName = vendor.isEmpty ? "Backbone" : vendor
                }
            } else {
                controllerDisplayName = vendor.isEmpty ? "게임패드 연결됨" : vendor
            }

            if let gamepad = primary.extendedGamepad {
                usesPlayStationGlyphs = (gamepad is GCDualSenseGamepad) || (gamepad is GCDualShockGamepad)
            } else {
                usesPlayStationGlyphs = false
            }

            if let battery = primary.battery, battery.batteryState != .unknown {
                batteryFraction = battery.batteryLevel
            } else {
                batteryFraction = nil
            }
        } else {
            isBackboneController = false
            controllerDisplayName = "컨트롤러 대기 중"
            batteryFraction = nil
            usesPlayStationGlyphs = false
        }

        if !isSuspended {
            for controller in supported {
                attachHandlers(to: controller)
            }
        }
        onPresenceChanged?()
    }

    private func detachAllControllerHandlers() {
        for controller in GCController.controllers() {
            controller.controllerPausedHandler = nil
            controller.extendedGamepad?.valueChangedHandler = nil
        }
    }

    private func attachHandlers(to controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }

        if gamepad.buttonOptions == nil {
            controller.controllerPausedHandler = { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, !self.isSuspended else { return }
                    self.emitCommand(.toggleSettings, hapticStyle: .impact)
                }
            }
        } else {
            controller.controllerPausedHandler = nil
        }

        gamepad.valueChangedHandler = { [weak self] pad, _ in
            DispatchQueue.main.async {
                self?.processGamepadState(pad)
            }
        }
    }

    // MARK: - Input Processing & Repeat Engine

    private func anyInputCurrentlyPressed() -> Bool {
        for controller in GCController.controllers() {
            guard let pad = controller.extendedGamepad else { continue }
            if pad.buttonA.isPressed || pad.buttonB.isPressed ||
                pad.buttonX.isPressed || pad.buttonY.isPressed ||
                pad.leftShoulder.isPressed || pad.rightShoulder.isPressed ||
                pad.buttonMenu.isPressed || (pad.buttonOptions?.isPressed ?? false) ||
                pad.dpad.up.isPressed || pad.dpad.down.isPressed ||
                pad.dpad.left.isPressed || pad.dpad.right.isPressed ||
                abs(pad.leftThumbstick.xAxis.value) > stickReleaseThreshold ||
                abs(pad.leftThumbstick.yAxis.value) > stickReleaseThreshold {
                return true
            }
        }
        return false
    }

    private func processGamepadState(_ pad: GCExtendedGamepad) {
        guard !isSuspended else { return }

        if awaitingNeutralRelease {
            if !anyInputCurrentlyPressed() {
                awaitingNeutralRelease = false
                resetEdgeStates()
            }
            return
        }

        // Update battery info lazily if available
        if let battery = pad.controller?.battery, battery.batteryState != .unknown {
            batteryFraction = battery.batteryLevel
        }

        // Edge-triggered face & shoulder buttons
        let nowA = swapABXYButtons ? pad.buttonB.isPressed : pad.buttonA.isPressed
        let nowB = swapABXYButtons ? pad.buttonA.isPressed : pad.buttonB.isPressed
        let nowX = swapABXYButtons ? pad.buttonY.isPressed : pad.buttonX.isPressed
        let nowY = swapABXYButtons ? pad.buttonX.isPressed : pad.buttonY.isPressed
        let nowL1 = pad.leftShoulder.isPressed
        let nowR1 = pad.rightShoulder.isPressed
        let nowMenu = pad.buttonMenu.isPressed
        let nowOptions = pad.buttonOptions?.isPressed ?? false

        if nowA && !prevA { emitCommand(.confirm, hapticStyle: .impact) }
        if nowB && !prevB { emitCommand(.cancelOrBack, hapticStyle: .impact) }
        if nowX && !prevX { emitCommand(.secondaryAction, hapticStyle: .impact) }
        if nowY && !prevY { emitCommand(.tertiaryAction, hapticStyle: .impact) }
        if nowL1 && !prevL1 { emitCommand(.previousTab, hapticStyle: .selection) }
        if nowR1 && !prevR1 { emitCommand(.nextTab, hapticStyle: .selection) }
        if nowMenu && !prevMenu { emitCommand(.toggleSettings, hapticStyle: .impact) }
        if nowOptions && !prevOptions { emitCommand(.openHostSwitcher, hapticStyle: .impact) }

        prevA = nowA
        prevB = nowB
        prevX = nowX
        prevY = nowY
        prevL1 = nowL1
        prevR1 = nowR1
        prevMenu = nowMenu
        prevOptions = nowOptions

        // Directional state (D-Pad + Left Stick with hysteresis)
        let dir = resolvedDirection(from: pad)
        if dir != activeDirection {
            activeDirection = dir
            stopRepeatTimer()
            if let dir {
                emitCommand(.move(dir), hapticStyle: .selection)
                scheduleRepeatTimer(direction: dir, delay: 0.26)
            }
        }
    }

    private func resolvedDirection(from pad: GCExtendedGamepad) -> GamepadDirection? {
        if pad.dpad.left.isPressed { return .left }
        if pad.dpad.right.isPressed { return .right }
        if pad.dpad.up.isPressed { return .up }
        if pad.dpad.down.isPressed { return .down }

        let x = pad.leftThumbstick.xAxis.value
        let y = pad.leftThumbstick.yAxis.value
        let threshold = (activeDirection == nil) ? stickEngageThreshold : stickReleaseThreshold

        if abs(x) >= abs(y) {
            if x < -threshold { return .left }
            if x > threshold { return .right }
        } else {
            if y > threshold { return .up }
            if y < -threshold { return .down }
        }
        return nil
    }

    private func scheduleRepeatTimer(direction: GamepadDirection, delay: TimeInterval) {
        repeatStepCount = 0
        repeatTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.fireRepeatStep(direction: direction)
        }
    }

    private func fireRepeatStep(direction: GamepadDirection) {
        guard !isSuspended, activeDirection == direction else {
            stopRepeatTimer()
            return
        }
        repeatStepCount += 1
        emitCommand(.move(direction), hapticStyle: .selection)

        let nextInterval: TimeInterval = repeatStepCount >= 5 ? 0.065 : 0.105
        repeatTimer = Timer.scheduledTimer(withTimeInterval: nextInterval, repeats: false) { [weak self] _ in
            self?.fireRepeatStep(direction: direction)
        }
    }

    private func stopRepeatTimer() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        repeatStepCount = 0
    }

    private func resetEdgeStates() {
        prevA = false
        prevB = false
        prevX = false
        prevY = false
        prevL1 = false
        prevR1 = false
        prevMenu = false
        prevOptions = false
        activeDirection = nil
    }

    private enum HapticStyle {
        case selection, impact
    }

    private func emitCommand(_ command: GamepadCommand, hapticStyle: HapticStyle) {
        switch command {
        case .move:
            ConsoleSoundEngine.shared.play(.navigate)
        case .previousTab, .nextTab:
            ConsoleSoundEngine.shared.play(.tab)
        case .confirm:
            ConsoleSoundEngine.shared.play(.confirm)
        case .cancelOrBack:
            ConsoleSoundEngine.shared.play(.cancel)
        case .secondaryAction, .tertiaryAction, .toggleSettings, .openHostSwitcher:
            ConsoleSoundEngine.shared.play(.action)
        }

        switch hapticStyle {
        case .selection:
            selectionHaptic.selectionChanged()
            selectionHaptic.prepare()
        case .impact:
            impactHaptic.impactOccurred(intensity: 0.7)
            impactHaptic.prepare()
        }
        onCommand?(command)
    }
}
