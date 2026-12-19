import AppKit
import FortressCore
import GameController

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
    private var prevPauseButton = false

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
        controller = GCController.current.flatMap { c in pads.contains(c) ? c : nil } ?? pads.first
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
        if controllerEnabled, let pad = controller?.extendedGamepad {
            let now = pad.buttonMenu.isPressed
            if now && !prevPauseButton { paused = true }
            prevPauseButton = now
        }
        return paused
    }

    func consumeStart() -> Bool {
        var go = consumePress(K.space) || consumePress(K.ret)
        if controllerEnabled, let pad = controller?.extendedGamepad {
            if pad.buttonA.isPressed { go = true }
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

        if controllerEnabled, let pad = controller?.extendedGamepad {
            let x = pad.leftThumbstick.xAxis.value
            let y = pad.leftThumbstick.yAxis.value
            if x < -0.25 || pad.dpad.left.isPressed { state.left = true }
            if x > 0.25 || pad.dpad.right.isPressed { state.right = true }
            if y > 0.25 || pad.dpad.up.isPressed { state.up = true }
            if y < -0.25 || pad.dpad.down.isPressed { state.down = true }
            if pad.buttonA.isPressed || pad.rightTrigger.isPressed || pad.rightShoulder.isPressed {
                state.fireHeld = true
            }
        }

        pressedThisFrame.removeAll()
        mouseLeftJustPressed = false
        return state
    }
}
