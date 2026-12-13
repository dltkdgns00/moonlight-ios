//
//  LauncherGamepadManager.swift
//  Moonlight
//
//  Backbone Pro & MFi physical controller navigation engine with strict streaming handoff isolation.
//

import Foundation
import GameController
import SwiftUI
import UIKit

enum ControllerBrand: String, Equatable {
    case backbone
    case xbox
    case playstation
    case eightBitDo
    case nintendo
    case generic

    static func detect(from controller: GCController) -> ControllerBrand {
        let vendor = (controller.vendorName ?? "").lowercased()
        let category = controller.productCategory.lowercased()
        let combined = "\(vendor) \(category)"

        // Check specific hardware vendor/category before GCXboxGamepad/GCDualSenseGamepad emulation classes
        if combined.contains("backbone") {
            return .backbone
        }
        if combined.contains("8bitdo") || combined.contains("ultimate 2") {
            return .eightBitDo
        }

        if let gamepad = controller.extendedGamepad {
            if (gamepad is GCDualSenseGamepad) || (gamepad is GCDualShockGamepad) {
                return .playstation
            }
            if gamepad is GCXboxGamepad {
                return .xbox
            }
        }

        if combined.contains("dualsense") || combined.contains("dualshock") || combined.contains("playstation") || combined.contains("sony") {
            return .playstation
        }
        if combined.contains("xbox") || combined.contains("microsoft") {
            return .xbox
        }
        if combined.contains("nintendo") || combined.contains("joy-con") || combined.contains("pro controller") || combined.contains("switch") {
            return .nintendo
        }
        return .generic
    }

    var shortName: String {
        switch self {
        case .backbone: return "Backbone"
        case .xbox: return "Xbox"
        case .playstation: return "PlayStation"
        case .eightBitDo: return "8BitDo"
        case .nintendo: return "Nintendo"
        case .generic: return "Controller"
        }
    }

    var brandAccentColor: Color {
        switch self {
        case .backbone: return Color(red: 1.0, green: 0.353, blue: 0.122)      // #FF5A1F
        case .xbox: return Color(red: 0.063, green: 0.65, blue: 0.19)        // Xbox Green
        case .playstation: return Color(red: 0.15, green: 0.56, blue: 0.98)  // PlayStation Blue
        case .eightBitDo: return Color(red: 0.89, green: 0.24, blue: 0.22)   // 8BitDo Red
        case .nintendo: return Color(red: 0.92, green: 0.12, blue: 0.16)     // Nintendo Red
        case .generic: return Color.white
        }
    }
}

enum ControllerConnectionType: Equatable {
    case wiredDirect
    case bluetooth

    static func detect(from controller: GCController) -> ControllerConnectionType {
        controller.isAttachedToDevice ? .wiredDirect : .bluetooth
    }

    var label: String {
        switch self {
        case .wiredDirect: return "직결"
        case .bluetooth: return "Bluetooth"
        }
    }
}

struct ControllerHardwareSnapshot: Equatable {
    let isConnected: Bool
    let brand: ControllerBrand
    let displayName: String
    let connectionType: ControllerConnectionType
    let batteryLevel: Float?
    let batteryState: GCDeviceBattery.State
    let usesPlayStationGlyphs: Bool

    static let disconnected = ControllerHardwareSnapshot(
        isConnected: false,
        brand: .generic,
        displayName: "컨트롤러 대기 중",
        connectionType: .bluetooth,
        batteryLevel: nil,
        batteryState: .unknown,
        usesPlayStationGlyphs: false
    )

    static func capture(from controller: GCController?) -> ControllerHardwareSnapshot {
        guard let controller else { return .disconnected }
        let brand = ControllerBrand.detect(from: controller)
        let vendor = controller.vendorName ?? ""
        let category = controller.productCategory
        let combined = "\(vendor) \(category)".lowercased()

        let displayName: String
        if brand == .backbone {
            displayName = combined.contains("pro") ? "Backbone Pro" : (vendor.isEmpty ? "Backbone" : vendor)
        } else {
            displayName = vendor.isEmpty ? brand.shortName : vendor
        }

        let psGlyphs: Bool
        if let pad = controller.extendedGamepad {
            psGlyphs = (pad is GCDualSenseGamepad) || (pad is GCDualShockGamepad)
        } else {
            psGlyphs = (brand == .playstation)
        }

        let level: Float?
        let bState: GCDeviceBattery.State
        if let battery = controller.battery, battery.batteryState != .unknown {
            level = battery.batteryLevel
            bState = battery.batteryState
        } else {
            level = nil
            bState = .unknown
        }

        return ControllerHardwareSnapshot(
            isConnected: true,
            brand: brand,
            displayName: displayName,
            connectionType: ControllerConnectionType.detect(from: controller),
            batteryLevel: level,
            batteryState: bState,
            usesPlayStationGlyphs: psGlyphs
        )
    }
}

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
    case jumpBackward     // L2 / LT
    case jumpForward      // R2 / RT
    case toggleViewMode   // L3 (Left Stick Click)
    case powerMenu        // R3 (Right Stick Click)
    case toggleSettings   // Menu (Options / ≡)
    case openHostSwitcher // Select / Options
}

final class LauncherGamepadManager: ObservableObject {
    @Published private(set) var hasConnectedGamepad: Bool = false
    @Published private(set) var isBackboneController: Bool = false
    @Published private(set) var controllerBrand: ControllerBrand = .generic
    @Published private(set) var controllerDisplayName: String = "컨트롤러 대기 중"
    @Published private(set) var connectionType: ControllerConnectionType = .bluetooth
    @Published private(set) var batteryFraction: Float? = nil
    @Published private(set) var batteryState: GCDeviceBattery.State = .unknown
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
    private var prevL2 = false
    private var prevR2 = false
    private var prevL3 = false
    private var prevR3 = false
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
    private var batteryPollTimer: Timer?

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
        batteryPollTimer?.invalidate()
        if let connectObserver { NotificationCenter.default.removeObserver(connectObserver) }
        if let disconnectObserver { NotificationCenter.default.removeObserver(disconnectObserver) }
        detachAllControllerHandlers()
    }

    // MARK: - Strict Session Isolation

    func suspendForStreaming() {
        isSuspended = true
        stopRepeatTimer()
        batteryPollTimer?.invalidate()
        batteryPollTimer = nil
        resetEdgeStates()
        detachAllControllerHandlers()
        ConsoleSoundEngine.shared.setStreamingMode(true)
    }

    func resumeFromStreaming() {
        guard isSuspended else { return }
        isSuspended = false
        ConsoleSoundEngine.shared.setStreamingMode(false)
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
        let snapshot = ControllerHardwareSnapshot.capture(from: supported.first)

        hasConnectedGamepad = snapshot.isConnected
        controllerBrand = snapshot.brand
        isBackboneController = (snapshot.brand == .backbone)
        controllerDisplayName = snapshot.displayName
        connectionType = snapshot.connectionType
        batteryFraction = snapshot.batteryLevel
        batteryState = snapshot.batteryState
        usesPlayStationGlyphs = snapshot.usesPlayStationGlyphs

        if !isSuspended {
            for controller in supported {
                attachHandlers(to: controller)
            }
            startBatteryPollingIfNeeded(connected: snapshot.isConnected)
        }
        onPresenceChanged?()
    }

    private func startBatteryPollingIfNeeded(connected: Bool) {
        batteryPollTimer?.invalidate()
        batteryPollTimer = nil
        guard connected, !isSuspended else { return }

        batteryPollTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            guard let self, !self.isSuspended else { return }
            self.refreshControllerBatteryAndConnection()
        }
    }

    private func refreshControllerBatteryAndConnection() {
        guard let primary = GCController.controllers().first(where: { $0.extendedGamepad != nil }) else { return }
        let snapshot = ControllerHardwareSnapshot.capture(from: primary)
        connectionType = snapshot.connectionType
        batteryFraction = snapshot.batteryLevel
        batteryState = snapshot.batteryState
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
                (pad.leftThumbstickButton?.isPressed ?? false) ||
                (pad.rightThumbstickButton?.isPressed ?? false) ||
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

        // Update battery/connection info lazily if available
        if let primary = pad.controller {
            connectionType = ControllerConnectionType.detect(from: primary)
            if let battery = primary.battery, battery.batteryState != .unknown {
                batteryFraction = battery.batteryLevel
                batteryState = battery.batteryState
            } else {
                batteryFraction = nil
                batteryState = .unknown
            }
        }

        // Edge-triggered face & shoulder buttons
        let nowA = swapABXYButtons ? pad.buttonB.isPressed : pad.buttonA.isPressed
        let nowB = swapABXYButtons ? pad.buttonA.isPressed : pad.buttonB.isPressed
        let nowX = swapABXYButtons ? pad.buttonY.isPressed : pad.buttonX.isPressed
        let nowY = swapABXYButtons ? pad.buttonX.isPressed : pad.buttonY.isPressed
        let nowL1 = pad.leftShoulder.isPressed
        let nowR1 = pad.rightShoulder.isPressed
        let nowL2 = pad.leftTrigger.value > (prevL2 ? 0.25 : 0.65)
        let nowR2 = pad.rightTrigger.value > (prevR2 ? 0.25 : 0.65)
        let nowL3 = pad.leftThumbstickButton?.isPressed ?? false
        let nowR3 = pad.rightThumbstickButton?.isPressed ?? false
        let nowMenu = pad.buttonMenu.isPressed
        let nowOptions = pad.buttonOptions?.isPressed ?? false

        if nowA && !prevA { emitCommand(.confirm, hapticStyle: .impact) }
        if nowB && !prevB { emitCommand(.cancelOrBack, hapticStyle: .impact) }
        if nowX && !prevX { emitCommand(.secondaryAction, hapticStyle: .impact) }
        if nowY && !prevY { emitCommand(.tertiaryAction, hapticStyle: .impact) }
        if nowL1 && !prevL1 { emitCommand(.previousTab, hapticStyle: .selection) }
        if nowR1 && !prevR1 { emitCommand(.nextTab, hapticStyle: .selection) }
        if nowL2 && !prevL2 { emitCommand(.jumpBackward, hapticStyle: .selection) }
        if nowR2 && !prevR2 { emitCommand(.jumpForward, hapticStyle: .selection) }
        if nowL3 && !prevL3 { emitCommand(.toggleViewMode, hapticStyle: .impact) }
        if nowR3 && !prevR3 { emitCommand(.powerMenu, hapticStyle: .impact) }
        if nowMenu && !prevMenu { emitCommand(.toggleSettings, hapticStyle: .impact) }
        if nowOptions && !prevOptions { emitCommand(.openHostSwitcher, hapticStyle: .impact) }

        prevA = nowA
        prevB = nowB
        prevX = nowX
        prevY = nowY
        prevL1 = nowL1
        prevR1 = nowR1
        prevL2 = nowL2
        prevR2 = nowR2
        prevL3 = nowL3
        prevR3 = nowR3
        prevMenu = nowMenu
        prevOptions = nowOptions

        // Directional state (D-Pad + Left Stick with sticky hysteresis)
        let dir = resolvedDirection(from: pad)
        if dir != activeDirection {
            activeDirection = dir
            stopRepeatTimer()
            if let dir {
                emitCommand(.move(dir), hapticStyle: .selection)
                scheduleRepeatTimer(direction: dir, delay: 0.22)
            }
        }
    }

    private func isDpadPressed(_ pad: GCExtendedGamepad, for dir: GamepadDirection) -> Bool {
        switch dir {
        case .left: return pad.dpad.left.isPressed || pad.dpad.xAxis.value < -0.35
        case .right: return pad.dpad.right.isPressed || pad.dpad.xAxis.value > 0.35
        case .up: return pad.dpad.up.isPressed || pad.dpad.yAxis.value > 0.35
        case .down: return pad.dpad.down.isPressed || pad.dpad.yAxis.value < -0.35
        }
    }

    private func resolvedDirection(from pad: GCExtendedGamepad) -> GamepadDirection? {
        if let current = activeDirection, isDpadPressed(pad, for: current) {
            return current
        }

        let dx = pad.dpad.xAxis.value
        let dy = pad.dpad.yAxis.value
        if abs(dx) > 0.25 || abs(dy) > 0.25 {
            if abs(dx) >= abs(dy) {
                return dx < 0 ? .left : .right
            } else {
                return dy > 0 ? .up : .down
            }
        }
        if pad.dpad.left.isPressed { return .left }
        if pad.dpad.right.isPressed { return .right }
        if pad.dpad.up.isPressed { return .up }
        if pad.dpad.down.isPressed { return .down }

        let x = pad.leftThumbstick.xAxis.value
        let y = pad.leftThumbstick.yAxis.value
        let threshold = (activeDirection == nil) ? stickEngageThreshold : stickReleaseThreshold

        if let current = activeDirection {
            switch current {
            case .left where x < -threshold && abs(x) >= abs(y) * 0.7: return .left
            case .right where x > threshold && abs(x) >= abs(y) * 0.7: return .right
            case .up where y > threshold && abs(y) >= abs(x) * 0.7: return .up
            case .down where y < -threshold && abs(y) >= abs(x) * 0.7: return .down
            default: break
            }
        }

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
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.fireRepeatStep(direction: direction)
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func fireRepeatStep(direction: GamepadDirection) {
        guard !isSuspended, activeDirection == direction else {
            stopRepeatTimer()
            return
        }
        if let livePad = GCController.controllers().first(where: { $0.extendedGamepad != nil })?.extendedGamepad,
           resolvedDirection(from: livePad) != direction {
            activeDirection = nil
            stopRepeatTimer()
            return
        }

        repeatStepCount += 1
        emitCommand(.move(direction), hapticStyle: .selection)

        let nextInterval: TimeInterval = repeatStepCount >= 5 ? 0.065 : 0.095
        let timer = Timer(timeInterval: nextInterval, repeats: false) { [weak self] _ in
            self?.fireRepeatStep(direction: direction)
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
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
        prevL2 = false
        prevR2 = false
        prevL3 = false
        prevR3 = false
        prevMenu = false
        prevOptions = false
        activeDirection = nil
    }

    private enum HapticStyle {
        case selection, impact
    }

    private func emitCommand(_ command: GamepadCommand, hapticStyle: HapticStyle) {
        switch command {
        case .move, .jumpBackward, .jumpForward:
            ConsoleSoundEngine.shared.play(.navigate)
        case .previousTab, .nextTab:
            ConsoleSoundEngine.shared.play(.tab)
        case .confirm:
            ConsoleSoundEngine.shared.play(.confirm)
        case .cancelOrBack:
            ConsoleSoundEngine.shared.play(.cancel)
        case .secondaryAction, .tertiaryAction, .toggleViewMode, .powerMenu, .toggleSettings, .openHostSwitcher:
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
