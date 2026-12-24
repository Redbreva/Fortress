import AppKit
import BBCAppShell
import BBCFrame
import FortressCore
import MetalKit

final class GameView: MTKView {
    weak var inputManager: InputManager?
    weak var scene: GameScene?
    var layout = FrameLayout.fit(FrameLayout.logical)

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .cursorUpdate],
            owner: self, userInfo: nil
        ))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.arrow.set() }
    override func mouseExited(with event: NSEvent) { scene?.stripHover = nil }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) { super.keyDown(with: event); return }
        if event.isARepeat { return }   // a key still held is not a new press
        inputManager?.keyDown(event.keyCode, characters: event.charactersIgnoringModifiers)
    }

    override func keyUp(with event: NSEvent) { inputManager?.keyUp(event.keyCode) }
    override func flagsChanged(with event: NSEvent) { inputManager?.flagsChanged(event.modifierFlags) }

    private func viewPoint(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    private func picturePoint(_ e: NSEvent) -> CGPoint {
        let p = viewPoint(e)
        return CGPoint(x: p.x - layout.picture.minX, y: p.y - layout.picture.minY)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = viewPoint(event)
        scene?.stripHover = KeyStrip.hit(layout.strip, p)
        if layout.strip.contains(p) { return }
        inputManager?.mouseMoved(to: picturePoint(event))
    }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseDown(with event: NSEvent) {
        let vp = viewPoint(event)
        if layout.strip.contains(vp) {
            if let f = KeyStrip.fKeyNumber(at: vp, in: layout.strip) { scene?.pressKey(f) }
            return
        }
        inputManager?.mouseMoved(to: picturePoint(event))
        inputManager?.mouseButton(0, down: true)
    }
    override func mouseUp(with event: NSEvent) {
        inputManager?.mouseButton(0, down: false)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, MTKViewDelegate, GameSceneHost, NSWindowDelegate {
    var window: NSWindow!
    var view: GameView!
    var renderer: Renderer!
    var scene: GameScene!
    let input = InputManager()
    let audio = AudioEngine()
    let frame = FrameData()
    var lastTime = CACurrentMediaTime()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(), let r = Renderer(device: device) else {
            let alert = NSAlert()
            alert.messageText = "FORTRESS needs a Metal graphics device."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        renderer = r
        buildMenu()

        window = BBCAppShell.makeWindow(BBCWindowConfig(title: "Fortress"), delegate: self)
        let rect = window.contentRect(forFrameRect: window.frame)

        view = GameView(frame: NSRect(origin: .zero, size: rect.size), device: device)
        view.colorPixelFormat = r.outputFormat
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.delegate = self
        view.inputManager = input
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)

        scene = GameScene(renderer: r, audio: audio, input: input)
        scene.host = self
        view.scene = scene
        audio.start()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidResignActive(_ notification: Notification) {
        scene?.pauseIfPlaying()
        input.clearAll()
    }

    private func buildMenu() {
        BBCAppShell.installStandardMenu(BBCMenuConfig(
            appName: "Fortress",
            onPauseResume: { [weak self] in self?.scene?.pressKey(2) },
            onEndGame: { [weak self] in self?.scene?.pressKey(11) },
            onToggleDisplayMode: { [weak self] in self?.scene?.cycleDisplayMode() },
            onToggleFullScreen: { [weak self] in self?.toggleFullScreen() }
        ))
    }

    func toggleFullScreen() { window.toggleFullScreen(nil) }
    func updateDisplayModeMenu() {}

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in mtkView: MTKView) {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0, now - lastTime))
        lastTime = now

        guard let drawable = mtkView.currentDrawable,
              let cb = renderer.queue.makeCommandBuffer() else { return }

        let viewSize = mtkView.bounds.size
        let layout = FrameLayout.fit(viewSize)
        view.layout = layout
        scene.hostViewSize = viewSize
        scene.stripRect = layout.strip

        scene.update(dt: dt, pictureSize: layout.picture.size, into: frame)
        frame.picturePx = layout.picturePixels(viewSize: viewSize, targetWidth: drawable.texture.width, targetHeight: drawable.texture.height)
        renderer.render(frame: frame, to: drawable.texture, commandBuffer: cb)
        cb.present(drawable)
        cb.commit()
    }
}

// CLI modes: --icon <png> and --snapshot <dir>
if BBCAppShell.handleStandardCLI(
    onIcon: { IconRenderer.renderPNG(to: $0) },
    onSnapshot: { SnapshotRunner.run(outputDir: $0) }
) {
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
