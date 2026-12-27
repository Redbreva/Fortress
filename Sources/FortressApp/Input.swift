import AppKit
import BBCController
import FortressCore
import GameController
import simd

typealias ControlMode = BBCControlMode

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

    let controllerMonitor = BBCControllerMonitor()
    private var lastTriggerMode = -1

    var hasController: Bool { controllerMonitor.hasController }
    var controllerBattery: BBCControllerBattery? { controllerMonitor.battery }

    func updateControllerFeedback(fuelFraction: Float, lowFuel: Bool, active: Bool, time: Double) {
        guard controllerEnabled, controllerMonitor.hasController else { return }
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
        controllerMonitor.setLightColor(col, threshold: 0.06)

        if let ds = controllerMonitor.extendedGamepad as? GCDualSenseGamepad {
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
        guard controllerEnabled else { return }
        controllerMonitor.playKick(intensity: intensity, sharpness: sharpness)
    }

    /// Heavy impact transient followed by a decaying explosion rumble when the player crashes or is blown up.
    func playCrashRumble() {
        guard controllerEnabled else { return }
        controllerMonitor.playRumble(
            impactIntensity: 1.0,
            impactSharpness: 0.95,
            continuousIntensity: 0.95,
            continuousSharpness: 0.25,
            duration: 0.70,
            decayTail: true
        )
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

    /// Space, Return, A or a click has just started the game, and must be let go before it does anything in it.
    func dropStartKeys() {
        for k in [K.space, K.ret] {
            keys.remove(k)
            pressedThisFrame.remove(k)
        }
        mouseLeft = false
        mouseLeftJustPressed = false
        startHeld = true
    }

    private var startHeld = false
    private func padA(_ pad: GCExtendedGamepad) -> Bool {
        if !pad.buttonA.isPressed { startHeld = false }
        return pad.buttonA.isPressed && !startHeld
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
        controllerMonitor.syncStandardEdges()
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
        if controllerEnabled && controllerMonitor.consumePauseEdge() {
            paused = true
        }
        return paused
    }

    func consumeBack() -> Bool {
        var back = consumePress(K.esc)
        if controllerEnabled && controllerMonitor.consumeBackEdge() {
            back = true
        }
        return back
    }

    func consumeStart() -> Bool {
        var go = consumePress(K.space) || consumePress(K.ret)
        if controllerEnabled && controllerMonitor.consumeStartEdge() {
            go = true
        }
        return go
    }

    /// A click on the picture since the last frame; only ever true with MOUSE chosen on F8. It starts a game.
    func consumeClick() -> Bool {
        defer { mouseLeftJustPressed = false }
        return mouseLeftJustPressed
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

        if controllerEnabled, let pad = controllerMonitor.extendedGamepad {
            let x = pad.leftThumbstick.xAxis.value
            let y = pad.leftThumbstick.yAxis.value
            if x < -0.25 || pad.dpad.left.isPressed { state.left = true }
            if x > 0.25 || pad.dpad.right.isPressed { state.right = true }
            if y > 0.25 || pad.dpad.up.isPressed { state.up = true }
            if y < -0.25 || pad.dpad.down.isPressed { state.down = true }
            if padA(pad) || pad.rightTrigger.value > 0.25 || pad.rightShoulder.isPressed {
                state.fireHeld = true
            }
        }

        pressedThisFrame.removeAll()
        mouseLeftJustPressed = false
        return state
    }
}
