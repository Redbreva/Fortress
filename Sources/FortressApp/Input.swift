import AppKit
import CoreHaptics
import FortressCore
import GameController
import simd

enum ControlMode: String, CaseIterable {
    case keys, mouse, joystick

    var title: String {
        switch self {
        case .keys: return "KEYS"
        case .mouse: return "MOUSE"
        case .joystick: return "JOYSTICK"
        }
    }
}

enum K {
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let down: UInt16 = 125
    static let up: UInt16 = 126
    static let a: UInt16 = 0
    static let s: UInt16 = 1
    static let d: UInt16 = 2
    static let w: UInt16 = 13
    static let z: UInt16 = 6
    static let j: UInt16 = 38
    static let p: UInt16 = 35
    static let m: UInt16 = 46
    static let space: UInt16 = 49
    static let ret: UInt16 = 36
    static let esc: UInt16 = 53
    static let del: UInt16 = 51
    static let shift: UInt16 = 56
    static let ctrl: UInt16 = 59
}

/// Merges keyboard (always active), optional mouse/trackpad (F8), and optional game controller (F8).
final class InputManager {
    private var keys = Set<UInt16>()
    private var pressedThisFrame = Set<UInt16>()
    var typedCharacters: [Character] = []

    var mousePoint: CGPoint?
    var mouseLeft = false
    private var mouseLeftJustPressed = false
    private(set) var mouseEnabled = false
    private(set) var controllerEnabled = false
    private var controller: GCController?
    private var haptics: CHHapticEngine?
    private var prevButtons: [String: Bool] = [:]
    private var lastLight = SIMD3<Float>(-1, -1, -1)
    private var lastTriggerMode = -1

    func updateControllerFeedback(fuelFraction: Float, lowFuel: Bool, active: Bool, time: Double) {
        guard controllerEnabled, let c = controller else { return }
        // DualSense light bar reflects fuel (cyan/green -> amber -> flashing red)
        let col: SIMD3<Float>
        if lowFuel && active {
            col = Int(time * 6) % 2 == 0 ? SIMD3(1, 0, 0) : SIMD3(0.2, 0, 0)
        } else if fuelFraction > 0.5 {
            col = SIMD3(0.05, 0.85, 1.0)
        } else if fuelFraction > 0.25 {
            col = SIMD3(1.0, 0.62, 0.05)
        } else {
            col = SIMD3(1.0, 0.08, 0.05)
        }
        if simd_distance(col, lastLight) > 0.06, let light = c.light {
            light.color = GCColor(red: col.x, green: col.y, blue: col.z)
            lastLight = col
        }
        if let ds = c.extendedGamepad as? GCDualSenseGamepad {
            let mode = !active ? 0 : (fuelFraction > 0 ? 1 : 2)
            if mode != lastTriggerMode {
                lastTriggerMode = mode
                switch mode {
                case 1: ds.rightTrigger.setModeWeaponWithStartPosition(0.15, endPosition: 0.35, resistiveStrength: 0.50)
                case 2: ds.rightTrigger.setModeVibrationWithStartPosition(0.1, amplitude: 0.28, frequency: 0.22)
                default: ds.rightTrigger.setModeOff()
                }
            }
        }
    }

    func playQuickKick(intensity: Float = 0.4, sharpness: Float = 0.7) {
        guard controllerEnabled, let h = haptics else { return }
        let e = CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: 0)
        if let p = try? CHHapticPattern(events: [e], parameters: []), let pl = try? h.makePlayer(with: p) {
            try? pl.start(atTime: CHHapticTimeImmediate)
        }
    }

    init() {
        NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.pickController()
        }
        GCController.shouldMonitorBackgroundEvents = false
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        pickController()
    }

    private func pickController() {
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        let pick = GCController.current.flatMap { c in pads.contains(c) ? c : nil } ?? pads.first
        if pick !== controller {
            controller = pick
            prevButtons.removeAll()
            setupHaptics()
        }
    }

    private func ensureController() {
        if controller == nil {
            pickController()
        }
    }

    private func setupHaptics() {
        haptics?.stop()
        haptics = nil
        guard let c = controller,
              let h = c.haptics?.createEngine(withLocality: .default) ?? c.haptics?.createEngine(withLocality: .handles) else {
            return
        }
        h.isAutoShutdownEnabled = false
        h.resetHandler = { [weak h] in try? h?.start() }
        do {
            try h.start()
            haptics = h
        } catch {
            haptics = nil
        }
    }

    /// Heavy impact transient followed by a decaying explosion rumble when the player crashes or is blown up.
    func playCrashRumble() {
        guard controllerEnabled else { return }
        ensureController()
        if haptics == nil { setupHaptics() }
        guard let h = haptics else { return }
        try? h.start()

        let impact = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.95),
            ],
            relativeTime: 0
        )
        let boom = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.95),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.25),
            ],
            relativeTime: 0.04,
            duration: 0.70
        )
        let decay = CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
                CHHapticParameterCurve.ControlPoint(relativeTime: 0.04, value: 1.0),
                CHHapticParameterCurve.ControlPoint(relativeTime: 0.25, value: 0.75),
                CHHapticParameterCurve.ControlPoint(relativeTime: 0.55, value: 0.30),
                CHHapticParameterCurve.ControlPoint(relativeTime: 0.74, value: 0.0),
            ],
            relativeTime: 0
        )
        guard let pattern = try? CHHapticPattern(events: [impact, boom], parameterCurves: [decay]),
              let player = try? h.makePlayer(with: pattern) else {
            return
        }
        try? player.start(atTime: CHHapticTimeImmediate)
    }

    private func edge(_ key: String, _ now: Bool) -> Bool {
        let was = prevButtons[key] ?? false
        prevButtons[key] = now
        return now && !was
    }

    func setDevices(mouse: Bool, controller enable: Bool) {
        guard mouse != mouseEnabled || enable != controllerEnabled else { return }
        mouseEnabled = mouse
        controllerEnabled = enable
        mousePoint = nil
        mouseLeft = false
        mouseLeftJustPressed = false
    }

    func keyDown(_ code: UInt16, characters: String?) {
        if !keys.contains(code) { pressedThisFrame.insert(code) }
        keys.insert(code)
        if let chars = characters { typedCharacters.append(contentsOf: chars) }
    }

    func keyUp(_ code: UInt16) { keys.remove(code) }

    func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        if flags.contains(.control) {
            if !keys.contains(K.ctrl) { pressedThisFrame.insert(K.ctrl) }
            keys.insert(K.ctrl)
        } else {
            keys.remove(K.ctrl)
        }
    }

    func mouseMoved(to p: CGPoint) {
        guard mouseEnabled else { return }
        mousePoint = p
    }

    func mouseButton(_ which: Int, down: Bool) {
        guard mouseEnabled || !down else { return }
        if which == 0 {
            if down && !mouseLeft { mouseLeftJustPressed = true }
            mouseLeft = down
        }
    }

    func clearAll() {
        keys.removeAll()
        pressedThisFrame.removeAll()
        typedCharacters.removeAll()
        mouseLeft = false
        mouseLeftJustPressed = false
    }

    func clearFramePresses() {
        pressedThisFrame.removeAll()
        mouseLeftJustPressed = false
    }

    func syncControllerEdges() {
        guard let pad = controller?.extendedGamepad else { return }
        prevButtons["a"] = pad.buttonA.isPressed
        prevButtons["b"] = pad.buttonB.isPressed
        prevButtons["menu"] = pad.buttonMenu.isPressed
        prevButtons["options"] = (pad.buttonOptions?.isPressed == true)
    }

    func consumePress(_ code: UInt16) -> Bool {
        if pressedThisFrame.contains(code) {
            pressedThisFrame.remove(code)
            return true
        }
        return false
    }

    func consumeTyped() -> [Character] {
        defer { typedCharacters.removeAll() }
        return typedCharacters
    }

    func consumePause() -> Bool {
        var paused = consumePress(K.esc) || consumePress(K.p)
        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad {
                if edge("menu", pad.buttonMenu.isPressed) || edge("options", pad.buttonOptions?.isPressed == true) {
                    paused = true
                }
            }
        }
        return paused
    }

    func consumeBack() -> Bool {
        var back = consumePress(K.esc)
        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad, edge("b", pad.buttonB.isPressed) {
                back = true
            }
        }
        return back
    }

    func consumeStart() -> Bool {
        var go = consumePress(K.space) || consumePress(K.ret)
        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad, edge("a", pad.buttonA.isPressed) {
                go = true
            }
        }
        return go
    }

    func pollGameInput(pictureSize: CGSize, mouseTargetMapper: ((CGPoint, CGSize) -> (Int, Int)?)?) -> InputState {
        var state = InputState(
            left: keys.contains(K.left) || keys.contains(K.a),
            right: keys.contains(K.right) || keys.contains(K.d),
            up: keys.contains(K.up) || keys.contains(K.w),
            down: keys.contains(K.down) || keys.contains(K.s),
            fireHeld: keys.contains(K.space) || keys.contains(K.ret) || keys.contains(K.z) || keys.contains(K.j) || keys.contains(K.ctrl),
            firePressed: pressedThisFrame.contains(K.space) || pressedThisFrame.contains(K.ret) || pressedThisFrame.contains(K.z) || pressedThisFrame.contains(K.j) || pressedThisFrame.contains(K.ctrl)
        )

        if mouseEnabled {
            if let mp = mousePoint, let target = mouseTargetMapper?(mp, pictureSize) {
                state.targetWorldX = target.0
                state.targetWorldY = target.1
            }
            if mouseLeft { state.fireHeld = true }
            if mouseLeftJustPressed { state.firePressed = true }
        }

        if controllerEnabled {
            ensureController()
            if let pad = controller?.extendedGamepad {
                let x = pad.leftThumbstick.xAxis.value
                let y = pad.leftThumbstick.yAxis.value
                if x < -0.25 || pad.dpad.left.isPressed { state.left = true }
                if x > 0.25 || pad.dpad.right.isPressed { state.right = true }
                if y > 0.25 || pad.dpad.up.isPressed { state.up = true }
                if y < -0.25 || pad.dpad.down.isPressed { state.down = true }
                if pad.buttonA.isPressed || pad.rightTrigger.value > 0.25 || pad.rightShoulder.isPressed {
                    state.fireHeld = true
                }
            }
        }

        pressedThisFrame.removeAll()
        mouseLeftJustPressed = false
        return state
    }
}
