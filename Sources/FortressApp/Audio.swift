import AVFoundation
import Foundation
import FortressCore

/// Dual-mode real-time audio engine:
///   - In BBC MICRO mode (F12 off): crisp TI SN76489 chip SFX (matching data/audio.json).
///   - In HI-RES mode (F12 on): stereo sci-fi arcade SFX + driving 2027 synthwave soundtrack (F4).
final class AudioEngine {
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode!
    private let sampleRate: Double = 44_100
    private let lock = NSLock()

    var soundEnabled = true
    var musicEnabled = true
    var hiResAudio = true

    private var engineActive = false
    private var enginePitchReg: Double = 0x11
    private var enginePhase = 0.0
    private var currentPhase: GamePhase = .title
    private var currentSector: SectorKind = .fortress1
    private var mechBossActive = false

    // SFX voices
    private var fireTimer = 0.0
    private var fireDuration = 0.0
    private var firePhase = 0.0
    private var expTimer = 0.0
    private var expFreq = 15.0
    private var expVol = 0.0
    private var subPhase = 0.0
    private var lfsr: UInt16 = 0xACE1
    private var noiseSample = 1.0
    private var noiseAccum = 0.0
    private var warnTimer = 0.0
    private var warnPhase = 0.0
    private var elecTimer = 0.0
    private var elecPhase = 0.0
    private var deathTimer = 0.0
    private var deathFreq = 20.0
    private var deathPhase = 0.0
    private var clearTimer = 0.0
    private var clearPhase = 0.0
    private var shieldTimer = 0.0
    private var shieldPhase = 0.0

    // Synthwave sequencer state (stereo)
    private var musicTime = 0.0
    private var bassPhase = 0.0
    private var arpPhase = 0.0
    private var leadPhase = 0.0
    private var kickTimer = 0.0
    private var kickPhase = 0.0
    private var snareTimer = 0.0
    private var lastStep = -1
    private var delayL = [Float](repeating: 0, count: 11_025) // 250 ms
    private var delayR = [Float](repeating: 0, count: 14_700) // 333 ms
    private var delayIdxL = 0
    private var delayIdxR = 0

    func start() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let outL = abl[0].mData!.assumingMemoryBound(to: Float.self)
            let outR = abl[1].mData!.assumingMemoryBound(to: Float.self)
            self.render(left: outL, right: outR, count: Int(frameCount))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 0.38
        try? engine.start()
    }

    func update(phase: GamePhase, sector: SectorKind, mechBoss: Bool, hiRes: Bool, enginePitch: Int, events: [AudioEvent]) {
        lock.lock()
        defer { lock.unlock() }
        currentPhase = phase
        currentSector = sector
        mechBossActive = mechBoss
        hiResAudio = hiRes
        engineActive = (phase == .playing)
        enginePitchReg = Double(max(4, min(64, enginePitch)))

        for ev in events {
            switch ev {
            case .fire:
                fireTimer = 0.16
                fireDuration = 0x20
            case .explosion:
                expTimer = hiRes ? 0.52 : 0.38
                expFreq = 15
                expVol = 1.0
            case .lowFuelWarning:
                warnTimer = 0.12
            case .playerDeath:
                deathTimer = 1.15
                deathFreq = 24
            case .electricFenceActivated:
                elecTimer = 0.65
            case .bossHit:
                expTimer = 0.25
                expFreq = 10
                expVol = 0.85
            case .shieldHit:
                shieldTimer = 0.22
                expTimer = 0.22
                expFreq = 12
                expVol = 0.7
            case .spaceClear, .levelComplete:
                clearTimer = 1.05
            }
        }
    }

    private func noteHz(_ midi: Int) -> Double {
        440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    private func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, count: Int) {
        lock.lock()
        let sfxOn = soundEnabled
        let musOn = musicEnabled && currentPhase != .paused
        let hiRes = hiResAudio
        let engOn = engineActive
        let engReg = enginePitchReg
        let sector = currentSector
        let boss = mechBossActive
        let isTitle = (currentPhase == .title)
        lock.unlock()

        let dt = 1.0 / sampleRate
        for i in 0..<count {
            var sfx = 0.0
            var musL = 0.0, musR = 0.0

            // -------- Sound Effects
            if sfxOn {
                if engOn {
                    let hz = hiRes ? (68.0 + (48.0 - engReg) * 1.45) : (95.0 + (48.0 - engReg) * 2.2)
                    enginePhase += hz * dt
                    if enginePhase >= 1.0 { enginePhase -= 1.0 }
                    if hiRes {
                        let saw = (enginePhase * 2.0 - 1.0) * 0.5 + sin(enginePhase * 6.28318) * 0.5
                        sfx += saw * 0.042
                    } else {
                        sfx += (enginePhase < 0.5 ? 0.05 : -0.05)
                    }
                }
                if fireTimer > 0 {
                    fireTimer -= dt
                    fireDuration = max(2, fireDuration - dt * 140)
                    let hz = hiRes ? (1420.0 - (0x20 - fireDuration) * 34.0) : (1100.0 - (0x20 - fireDuration) * 24.0)
                    firePhase += max(180, hz) * dt
                    if firePhase >= 1.0 { firePhase -= 1.0 }
                    let amp = (hiRes ? 0.14 : 0.15) * min(1.0, fireTimer / 0.16)
                    sfx += (hiRes ? (sin(firePhase * 6.28318) * 0.65 + (firePhase < 0.5 ? 0.35 : -0.35)) : (firePhase < 0.5 ? 1 : -1)) * amp
                }
                if expTimer > 0 {
                    expTimer -= dt
                    expFreq = max(1.5, expFreq - dt * (hiRes ? 28.0 : 36.0))
                    noiseAccum += dt * (400.0 + expFreq * 115.0)
                    if noiseAccum >= 1.0 {
                        noiseAccum -= 1.0
                        let bit = ((lfsr >> 0) ^ (lfsr >> 2) ^ (lfsr >> 3) ^ (lfsr >> 5)) & 1
                        lfsr = (lfsr >> 1) | (bit << 15)
                        noiseSample = (lfsr & 1) == 0 ? 1.0 : -1.0
                    }
                    let env = expVol * max(0.0, expTimer / (hiRes ? 0.52 : 0.38))
                    sfx += noiseSample * (hiRes ? 0.22 : 0.24) * env
                    if hiRes {
                        subPhase += (46.0 + expFreq * 3.5) * dt
                        if subPhase >= 1.0 { subPhase -= 1.0 }
                        sfx += sin(subPhase * 6.28318) * 0.24 * env
                    }
                }
                if shieldTimer > 0 {
                    shieldTimer -= dt
                    shieldPhase += (560.0 + shieldTimer * 1200.0) * dt
                    if shieldPhase >= 1.0 { shieldPhase -= 1.0 }
                    sfx += sin(shieldPhase * 6.28318) * 0.16 * (shieldTimer / 0.22)
                }
                if warnTimer > 0 {
                    warnTimer -= dt
                    warnPhase += 880.0 * dt
                    if warnPhase >= 1.0 { warnPhase -= 1.0 }
                    sfx += (warnPhase < 0.5 ? 0.10 : -0.10)
                }
                if elecTimer > 0 {
                    elecTimer -= dt
                    let mod = sin(elecTimer * 48.0) > 0 ? 220.0 : 310.0
                    elecPhase += mod * dt
                    if elecPhase >= 1.0 { elecPhase -= 1.0 }
                    sfx += (elecPhase < 0.5 ? 0.12 : -0.12) * min(1.0, elecTimer / 0.2)
                }
                if deathTimer > 0 {
                    deathTimer -= dt
                    deathFreq += dt * 45.0
                    let hz = max(55.0, 520.0 - deathFreq * 6.5)
                    deathPhase += hz * dt
                    if deathPhase >= 1.0 { deathPhase -= 1.0 }
                    sfx += (deathPhase < 0.5 ? 0.20 : -0.20) * max(0.0, deathTimer / 1.15)
                }
                if clearTimer > 0 {
                    clearTimer -= dt
                    let step = Int((1.05 - clearTimer) * 8.0) % 5
                    let notes = [440.0, 554.37, 659.25, 880.0, 1108.73]
                    clearPhase += notes[step] * dt
                    if clearPhase >= 1.0 { clearPhase -= 1.0 }
                    sfx += sin(clearPhase * 6.28318) * 0.15 * max(0.0, clearTimer / 1.05)
                }
            }

            // -------- Procedural 2027 Synthwave / Arcade Soundtrack (F4)
            if musOn {
                let bpm = boss ? 136.0 : (sector == .space ? 128.0 : (isTitle ? 104.0 : 120.0))
                let stepDur = 60.0 / (bpm * 4.0) // 16th notes
                musicTime += dt
                let stepIdx = Int(musicTime / stepDur)
                let stepPhase = (musicTime.truncatingRemainder(dividingBy: stepDur)) / stepDur
                if stepIdx != lastStep {
                    lastStep = stepIdx
                    let beat16 = stepIdx % 16
                    if beat16 % 4 == 0 && !isTitle { kickTimer = 0.14; kickPhase = 0 }
                    if (beat16 == 4 || beat16 == 12) && !isTitle { snareTimer = 0.08 }
                }

                let bar = (stepIdx / 16) % 4
                let bassRoots: [Int] = boss ? [38, 38, 36, 37] : (sector == .fortress2 ? [40, 38, 36, 35] : [33, 33, 29, 31])
                let root = bassRoots[bar]
                let bassOct = (stepIdx % 2 == 0) ? 0 : 12
                let bHz = noteHz(root + bassOct)
                bassPhase += bHz * dt
                if bassPhase >= 1.0 { bassPhase -= 1.0 }
                let bEnv = exp(-stepPhase * 4.5)
                let bass = (bassPhase * 2.0 - 1.0) * 0.085 * bEnv

                // Shimmering stereo arpeggio
                let arpOffsets = [0, 7, 12, 15, 19, 15, 12, 7]
                let arpMidi = root + 24 + arpOffsets[(stepIdx) % arpOffsets.count]
                arpPhase += noteHz(arpMidi) * dt
                if arpPhase >= 1.0 { arpPhase -= 1.0 }
                let arpEnv = exp(-stepPhase * 6.0)
                let arp = (arpPhase < 0.35 ? 1.0 : -1.0) * 0.042 * arpEnv
                let pan = 0.5 + 0.45 * sin(Double(stepIdx) * 0.6)

                // Heroic melody lead on alternating bars
                let leadSeq: [Int] = isTitle ? [69, 72, 76, 79, 76, 74, 72, 69] : (boss ? [74, 77, 81, 80, 77, 74, 72, 74] : [69, 72, 74, 76, 79, 76, 74, 72])
                let leadMidi = leadSeq[(stepIdx / 2) % leadSeq.count]
                leadPhase += noteHz(leadMidi) * dt
                if leadPhase >= 1.0 { leadPhase -= 1.0 }
                let lEnv = (bar % 2 == 0 || isTitle) ? 0.032 : 0.015
                let lead = sin(leadPhase * 6.28318) * lEnv

                // Kick / snare pulse
                var drum = 0.0
                if kickTimer > 0 {
                    kickTimer -= dt
                    let khz = 52.0 + (kickTimer / 0.14) * 110.0
                    kickPhase += khz * dt
                    if kickPhase >= 1.0 { kickPhase -= 1.0 }
                    drum += sin(kickPhase * 6.28318) * 0.13 * (kickTimer / 0.14)
                }
                if snareTimer > 0 {
                    snareTimer -= dt
                    drum += noiseSample * 0.065 * (snareTimer / 0.08)
                }

                musL = bass + drum + arp * (1.0 - pan) + lead * 0.7
                musR = bass + drum + arp * pan + lead * 0.9

                // Subtle stereo ping-pong delay tail
                let dL = Double(delayL[delayIdxL])
                let dR = Double(delayR[delayIdxR])
                delayL[delayIdxL] = Float(musL + dR * 0.28)
                delayR[delayIdxR] = Float(musR + dL * 0.28)
                delayIdxL = (delayIdxL + 1) % delayL.count
                delayIdxR = (delayIdxR + 1) % delayR.count
                musL += dL * 0.24
                musR += dR * 0.24
            }

            left[i] = Float(max(-0.92, min(0.92, sfx + musL)))
            right[i] = Float(max(-0.92, min(0.92, sfx + musR)))
        }
    }
}
