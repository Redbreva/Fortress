import AVFoundation
import Foundation
import FortressCore

/// Real-time TI SN76489-style chip synthesizer reproducing all 6 authentic BBC Micro
/// Fortress sound effects documented in Fortress_BBC_Disassembly/data/audio.json.
final class AudioEngine {
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode!
    private let sampleRate: Double = 44_100
    private let lock = NSLock()

    var soundEnabled = true

    // Engine hum state (channel 1 tone + channel 0 vol)
    private var engineActive = false
    private var enginePitchReg: Double = 0x11
    private var enginePhase: Double = 0

    // Firing laser sweep (channel 2)
    private var fireTimer = 0.0
    private var fireDuration = 0.0
    private var firePhase = 0.0

    // Explosion noise/tone decay (channel 1 + 0)
    private var expTimer = 0.0
    private var expFreq = 15.0
    private var expVol = 0.0
    private var lfsr: UInt16 = 0xACE1
    private var noiseSample: Double = 1.0
    private var noiseAccum = 0.0

    // Low fuel warning beep (channel 3)
    private var warnTimer = 0.0
    private var warnPhase = 0.0

    // Electric fence buzz (channel 3)
    private var elecTimer = 0.0
    private var elecPhase = 0.0

    // Death sweep
    private var deathTimer = 0.0
    private var deathFreq = 20.0
    private var deathPhase = 0.0

    // Level complete fanfare blip
    private var clearTimer = 0.0
    private var clearPhase = 0.0

    func start() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let ptr = abl[0].mData!.assumingMemoryBound(to: Float.self)
            self.render(into: ptr, count: Int(frameCount))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 0.35
        try? engine.start()
    }

    func update(phase: GamePhase, enginePitch: Int, events: [AudioEvent]) {
        lock.lock()
        defer { lock.unlock() }
        engineActive = (phase == .playing)
        enginePitchReg = Double(max(4, min(64, enginePitch)))

        for ev in events {
            switch ev {
            case .fire:
                fireTimer = 0.16
                fireDuration = 0x20
            case .explosion:
                expTimer = 0.38
                expFreq = 15
                expVol = 1.0
            case .lowFuelWarning:
                warnTimer = 0.12
            case .playerDeath:
                deathTimer = 1.1
                deathFreq = 24
            case .electricFenceActivated:
                elecTimer = 0.65
            case .bossHit:
                expTimer = 0.25
                expFreq = 10
                expVol = 0.85
            case .levelComplete:
                clearTimer = 0.9
            }
        }
    }

    private func render(into ptr: UnsafeMutablePointer<Float>, count: Int) {
        lock.lock()
        let enabled = soundEnabled
        let engOn = engineActive
        let engReg = enginePitchReg
        lock.unlock()

        guard enabled else {
            for i in 0..<count { ptr[i] = 0 }
            return
        }

        let dt = 1.0 / sampleRate
        for i in 0..<count {
            var mix = 0.0

            // Continuous background engine hum
            if engOn {
                let hz = 95.0 + (48.0 - engReg) * 2.2
                enginePhase += hz * dt
                if enginePhase >= 1.0 { enginePhase -= 1.0 }
                mix += (enginePhase < 0.5 ? 0.055 : -0.055)
            }

            // Firing sweep
            if fireTimer > 0 {
                fireTimer -= dt
                fireDuration = max(2, fireDuration - dt * 140)
                let hz = 1100.0 - (0x20 - fireDuration) * 24.0
                firePhase += max(180, hz) * dt
                if firePhase >= 1.0 { firePhase -= 1.0 }
                let amp = 0.16 * min(1.0, fireTimer / 0.16)
                mix += (firePhase < 0.5 ? amp : -amp)
            }

            // Explosion LFSR noise
            if expTimer > 0 {
                expTimer -= dt
                expFreq = max(1.5, expFreq - dt * 36.0)
                noiseAccum += dt * (420.0 + expFreq * 110.0)
                if noiseAccum >= 1.0 {
                    noiseAccum -= 1.0
                    let bit = ((lfsr >> 0) ^ (lfsr >> 2) ^ (lfsr >> 3) ^ (lfsr >> 5)) & 1
                    lfsr = (lfsr >> 1) | (bit << 15)
                    noiseSample = (lfsr & 1) == 0 ? 1.0 : -1.0
                }
                let amp = 0.24 * expVol * max(0.0, expTimer / 0.38)
                mix += noiseSample * amp
            }

            // Low-fuel warning beep
            if warnTimer > 0 {
                warnTimer -= dt
                warnPhase += 880.0 * dt
                if warnPhase >= 1.0 { warnPhase -= 1.0 }
                mix += (warnPhase < 0.5 ? 0.12 : -0.12)
            }

            // Electric fence warble
            if elecTimer > 0 {
                elecTimer -= dt
                let mod = sin(elecTimer * 48.0) > 0 ? 220.0 : 310.0
                elecPhase += mod * dt
                if elecPhase >= 1.0 { elecPhase -= 1.0 }
                let amp = 0.14 * min(1.0, elecTimer / 0.2)
                mix += (elecPhase < 0.5 ? amp : -amp)
            }

            // Player death sweep
            if deathTimer > 0 {
                deathTimer -= dt
                deathFreq += dt * 45.0
                let hz = max(65.0, 520.0 - deathFreq * 6.5)
                deathPhase += hz * dt
                if deathPhase >= 1.0 { deathPhase -= 1.0 }
                let amp = 0.22 * max(0.0, deathTimer / 1.1)
                mix += (deathPhase < 0.5 ? amp : -amp)
            }

            // Level complete arpeggio
            if clearTimer > 0 {
                clearTimer -= dt
                let step = Int((0.9 - clearTimer) * 8.0) % 4
                let notes = [440.0, 554.37, 659.25, 880.0]
                clearPhase += notes[step] * dt
                if clearPhase >= 1.0 { clearPhase -= 1.0 }
                let amp = 0.14 * max(0.0, clearTimer / 0.9)
                mix += (clearPhase < 0.5 ? amp : -amp)
            }

            ptr[i] = Float(max(-0.9, min(0.9, mix)))
        }
    }
}
