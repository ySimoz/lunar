import AVFoundation
import Foundation

/// Subtle studio-acoustic audio cues for study transitions and feedback.
public enum AudioCue: String, CaseIterable, Sendable {
    case flip
    case step
    case correct
    case wrong
    case chime
    case tick
}

/// Abstraction allowing ViewModels to trigger audio cues without requiring hardware output in tests.
public protocol AudioCuePlaying: Sendable {
    func play(_ cue: AudioCue, enabled: Bool)
}

/// Lightweight 48 kHz stereo `AVAudioEngine` acoustic synthesizer with round-robin polyphony
/// and lazily cached buffers so study interactions sound warm, tactile, and latency-free.
public final class AudioCueManager: AudioCuePlaying, @unchecked Sendable {
    public static let shared = AudioCueManager()

    private static let sampleRate: Double = 48_000.0
    private static let voiceCount: Int = 3

    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var nextVoiceIndex: Int = 0
    private var format: AVAudioFormat?
    private var bufferCache: [AudioCue: AVAudioPCMBuffer] = [:]

    private init() {}

    public func play(_ cue: AudioCue, enabled: Bool) {
        guard enabled else { return }
        lock.lock()
        defer { lock.unlock() }

        guard ensureEngineStarted(),
              !players.isEmpty,
              let format,
              let buffer = cachedBuffer(for: cue, format: format) else {
            return
        }

        let player = players[nextVoiceIndex]
        nextVoiceIndex = (nextVoiceIndex + 1) % players.count

        if !player.isPlaying {
            player.play()
        }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    private func ensureEngineStarted() -> Bool {
        if let engine, engine.isRunning, !players.isEmpty, format != nil {
            return true
        }

        guard let stereoFormat = AVAudioFormat(
            standardFormatWithSampleRate: Self.sampleRate,
            channels: 2
        ) else {
            return false
        }

        let newEngine = AVAudioEngine()
        var newPlayers: [AVAudioPlayerNode] = []
        newPlayers.reserveCapacity(Self.voiceCount)

        for _ in 0..<Self.voiceCount {
            let node = AVAudioPlayerNode()
            newEngine.attach(node)
            newEngine.connect(node, to: newEngine.mainMixerNode, format: stereoFormat)
            newPlayers.append(node)
        }

        do {
            try newEngine.start()
            self.engine = newEngine
            self.players = newPlayers
            self.format = stereoFormat
            return true
        } catch {
            return false
        }
    }

    private func cachedBuffer(for cue: AudioCue, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if let cached = bufferCache[cue] {
            return cached
        }
        guard let rendered = synthesizeBuffer(for: cue, format: format) else {
            return nil
        }
        bufferCache[cue] = rendered
        return rendered
    }

    private func synthesizeBuffer(for cue: AudioCue, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let (left, right) = Self.renderStereoSamples(for: cue, sampleRate: format.sampleRate)
        let total = min(left.count, right.count)
        guard total > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)),
              let channels = buffer.floatChannelData else {
            return nil
        }

        buffer.frameLength = AVAudioFrameCount(total)
        let leftPtr = channels[0]
        let rightPtr = channels[1]
        for i in 0..<total {
            leftPtr[i] = left[i]
            rightPtr[i] = right[i]
        }
        return buffer
    }

    // MARK: - Stereo Acoustic Synthesis

    private struct PartialSpec {
        let ratio: Double
        let amplitude: Double
        let decayMultiplier: Double
    }

    /// Renders deterministic, stereo-panned acoustic samples for a cue (exposed `internal` for unit tests).
    internal static func renderStereoSamples(
        for cue: AudioCue,
        sampleRate: Double = 48_000.0
    ) -> (left: [Float], right: [Float]) {
        switch cue {
        case .flip:
            return renderFlipCue(sampleRate: sampleRate)
        case .step:
            return renderStepCue(sampleRate: sampleRate)
        case .correct:
            return renderCorrectCue(sampleRate: sampleRate)
        case .wrong:
            return renderWrongCue(sampleRate: sampleRate)
        case .chime:
            return renderChimeCue(sampleRate: sampleRate)
        case .tick:
            return renderTickCue(sampleRate: sampleRate)
        }
    }

    /// Archival folio turn: soft filtered paper air transient + warm G3 felt/wood body.
    private static func renderFlipCue(sampleRate: Double) -> (left: [Float], right: [Float]) {
        let duration = 0.18
        let total = max(1, Int(sampleRate * duration))
        var left = [Double](repeating: 0, count: total)
        var right = [Double](repeating: 0, count: total)

        mixFilteredNoiseBurst(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.036,
            startCutoffHz: 950.0,
            endCutoffHz: 1_550.0,
            q: 1.4,
            bandpass: true,
            amplitude: 0.16,
            panStart: -0.22,
            panEnd: 0.22,
            seed: 0x4C55_4E41_5201
        )

        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.004,
            duration: 0.15,
            baseFreq: 196.00, // G3
            pitchDropFraction: 0.005,
            attackMs: 5.0,
            decayRate: 24.0,
            partials: [
                PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
                PartialSpec(ratio: 2.0, amplitude: 0.28, decayMultiplier: 1.8),
                PartialSpec(ratio: 3.0, amplitude: 0.09, decayMultiplier: 2.8)
            ],
            amplitude: 0.15,
            pan: 0.04
        )

        applyStudioRoom(left: &left, right: &right, sampleRate: sampleRate, wetMix: 0.10)
        return finalizeStereoBuffers(left: left, right: right, sampleRate: sampleRate)
    }

    /// Precision mechanical detent & muted marimba tap in D4/A4.
    private static func renderStepCue(sampleRate: Double) -> (left: [Float], right: [Float]) {
        let duration = 0.17
        let total = max(1, Int(sampleRate * duration))
        var left = [Double](repeating: 0, count: total)
        var right = [Double](repeating: 0, count: total)

        mixFilteredNoiseBurst(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.009,
            startCutoffHz: 2_300.0,
            endCutoffHz: 1_900.0,
            q: 2.1,
            bandpass: true,
            amplitude: 0.09,
            panStart: -0.05,
            panEnd: 0.05,
            seed: 0x4C55_4E41_5202
        )

        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.15,
            baseFreq: 293.66, // D4
            pitchDropFraction: 0.004,
            attackMs: 3.0,
            decayRate: 21.0,
            partials: [
                PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
                PartialSpec(ratio: 1.5, amplitude: 0.24, decayMultiplier: 1.5),
                PartialSpec(ratio: 2.0, amplitude: 0.14, decayMultiplier: 2.4)
            ],
            amplitude: 0.18,
            pan: 0.06
        )

        applyStudioRoom(left: &left, right: &right, sampleRate: sampleRate, wetMix: 0.12)
        return finalizeStereoBuffers(left: left, right: right, sampleRate: sampleRate)
    }

    /// Warm felt-piano / marimba open-fifth dyad (D3 foundation + rolled D4 -> A4 + gentle F#4 warmth).
    private static func renderCorrectCue(sampleRate: Double) -> (left: [Float], right: [Float]) {
        let duration = 0.46
        let total = max(1, Int(sampleRate * duration))
        var left = [Double](repeating: 0, count: total)
        var right = [Double](repeating: 0, count: total)

        let warmPianoPartials: [PartialSpec] = [
            PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
            PartialSpec(ratio: 2.0, amplitude: 0.30, decayMultiplier: 1.8),
            PartialSpec(ratio: 3.0, amplitude: 0.10, decayMultiplier: 2.9),
            PartialSpec(ratio: 4.0, amplitude: 0.03, decayMultiplier: 4.2)
        ]

        // Quiet D3 acoustic sub-body for grounding warmth
        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.38,
            baseFreq: 146.83, // D3
            pitchDropFraction: 0.002,
            attackMs: 6.0,
            decayRate: 9.5,
            partials: [
                PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
                PartialSpec(ratio: 2.0, amplitude: 0.18, decayMultiplier: 2.0)
            ],
            amplitude: 0.09,
            pan: -0.05
        )

        // D4 root
        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.38,
            baseFreq: 293.66, // D4
            pitchDropFraction: 0.003,
            attackMs: 4.5,
            decayRate: 10.5,
            partials: warmPianoPartials,
            amplitude: 0.18,
            pan: -0.14
        )

        // Rolled A4 fifth (+28 ms)
        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.028,
            duration: 0.40,
            baseFreq: 440.00, // A4
            pitchDropFraction: 0.002,
            attackMs: 4.5,
            decayRate: 9.8,
            partials: warmPianoPartials,
            amplitude: 0.16,
            pan: 0.16
        )

        // Subtle F#4 resonance (+52 ms)
        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.052,
            duration: 0.36,
            baseFreq: 369.99, // F#4
            pitchDropFraction: 0.0,
            attackMs: 8.0,
            decayRate: 12.0,
            partials: [
                PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
                PartialSpec(ratio: 2.0, amplitude: 0.12, decayMultiplier: 2.5)
            ],
            amplitude: 0.06,
            pan: 0.05
        )

        applyStudioRoom(left: &left, right: &right, sampleRate: sampleRate, wetMix: 0.15)
        return finalizeStereoBuffers(left: left, right: right, sampleRate: sampleRate)
    }

    /// Grounded, calm low wooden settle (E3 -> D3) for "Again" / miss without buzzer harshness.
    private static func renderWrongCue(sampleRate: Double) -> (left: [Float], right: [Float]) {
        let duration = 0.32
        let total = max(1, Int(sampleRate * duration))
        var left = [Double](repeating: 0, count: total)
        var right = [Double](repeating: 0, count: total)

        let mutedWoodPartials: [PartialSpec] = [
            PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
            PartialSpec(ratio: 2.0, amplitude: 0.22, decayMultiplier: 2.4),
            PartialSpec(ratio: 3.0, amplitude: 0.05, decayMultiplier: 4.0)
        ]

        mixFilteredNoiseBurst(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.014,
            startCutoffHz: 520.0,
            endCutoffHz: 340.0,
            q: 1.0,
            bandpass: false,
            amplitude: 0.07,
            panStart: 0.0,
            panEnd: 0.0,
            seed: 0x4C55_4E41_5204
        )

        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.18,
            baseFreq: 164.81, // E3
            pitchDropFraction: 0.004,
            attackMs: 6.0,
            decayRate: 18.0,
            partials: mutedWoodPartials,
            amplitude: 0.17,
            pan: -0.10
        )

        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.055,
            duration: 0.25,
            baseFreq: 146.83, // D3
            pitchDropFraction: 0.004,
            attackMs: 7.0,
            decayRate: 13.0,
            partials: mutedWoodPartials,
            amplitude: 0.19,
            pan: 0.08
        )

        applyStudioRoom(left: &left, right: &right, sampleRate: sampleRate, wetMix: 0.12)
        return finalizeStereoBuffers(left: left, right: right, sampleRate: sampleRate)
    }

    /// Serene Dmaj9 rolled studio chord (D3 -> A3 -> E4 -> F#4) for Pomodoro / session completion.
    private static func renderChimeCue(sampleRate: Double) -> (left: [Float], right: [Float]) {
        let duration = 1.40
        let total = max(1, Int(sampleRate * duration))
        var left = [Double](repeating: 0, count: total)
        var right = [Double](repeating: 0, count: total)

        let chimePartials: [PartialSpec] = [
            PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
            PartialSpec(ratio: 2.0, amplitude: 0.32, decayMultiplier: 1.7),
            PartialSpec(ratio: 3.0, amplitude: 0.12, decayMultiplier: 2.8),
            PartialSpec(ratio: 4.0, amplitude: 0.04, decayMultiplier: 4.5)
        ]

        let notes: [(freq: Double, start: Double, dur: Double, amp: Double, decay: Double, pan: Double)] = [
            (146.83, 0.000, 1.32, 0.15, 3.0, -0.22), // D3
            (220.00, 0.062, 1.26, 0.14, 3.2, -0.06), // A3
            (329.63, 0.124, 1.20, 0.12, 3.6, 0.10),  // E4
            (369.99, 0.186, 1.14, 0.11, 3.8, 0.24)   // F#4
        ]

        for note in notes {
            mixHarmonicVoice(
                left: &left,
                right: &right,
                sampleRate: sampleRate,
                start: note.start,
                duration: note.dur,
                baseFreq: note.freq,
                pitchDropFraction: 0.0015,
                attackMs: 7.0,
                decayRate: note.decay,
                partials: chimePartials,
                amplitude: note.amp,
                pan: note.pan
            )
        }

        applyStudioRoom(left: &left, right: &right, sampleRate: sampleRate, wetMix: 0.18)
        return finalizeStereoBuffers(left: left, right: right, sampleRate: sampleRate)
    }

    /// Crisp Swiss mechanical escapement click: damped impulse + tight wooden resonance.
    private static func renderTickCue(sampleRate: Double) -> (left: [Float], right: [Float]) {
        let duration = 0.032
        let total = max(1, Int(sampleRate * duration))
        var left = [Double](repeating: 0, count: total)
        var right = [Double](repeating: 0, count: total)

        mixFilteredNoiseBurst(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.005,
            startCutoffHz: 1_950.0,
            endCutoffHz: 1_650.0,
            q: 2.6,
            bandpass: true,
            amplitude: 0.14,
            panStart: 0.0,
            panEnd: 0.0,
            seed: 0x4C55_4E41_5206
        )

        mixHarmonicVoice(
            left: &left,
            right: &right,
            sampleRate: sampleRate,
            start: 0.0,
            duration: 0.026,
            baseFreq: 420.0,
            pitchDropFraction: 0.008,
            attackMs: 1.5,
            decayRate: 130.0,
            partials: [
                PartialSpec(ratio: 1.0, amplitude: 1.0, decayMultiplier: 1.0),
                PartialSpec(ratio: 2.2, amplitude: 0.25, decayMultiplier: 1.8)
            ],
            amplitude: 0.10,
            pan: 0.0
        )

        return finalizeStereoBuffers(left: left, right: right, sampleRate: sampleRate)
    }

    // MARK: - DSP Primitives

    private static func mixHarmonicVoice(
        left: inout [Double],
        right: inout [Double],
        sampleRate: Double,
        start: Double,
        duration: Double,
        baseFreq: Double,
        pitchDropFraction: Double,
        attackMs: Double,
        decayRate: Double,
        partials: [PartialSpec],
        amplitude: Double,
        pan: Double
    ) {
        let startIdx = max(0, Int(start * sampleRate))
        let noteFrames = max(1, Int(duration * sampleRate))
        let endIdx = min(left.count, startIdx + noteFrames)
        guard startIdx < endIdx else { return }

        let (panL, panR) = constantPowerPan(pan)
        let attackSamples = max(1.0, (attackMs / 1000.0) * sampleRate)
        let releaseSamples = max(1.0, 0.012 * sampleRate)

        var phases = [Double](repeating: 0.0, count: partials.count)

        for offset in 0..<(endIdx - startIdx) {
            let idx = startIdx + offset
            let t = Double(offset) / sampleRate
            let pitchBend = 1.0 + pitchDropFraction * exp(-t * 85.0)
            let freq = baseFreq * pitchBend

            let attack = offset < Int(attackSamples)
                ? 0.5 * (1.0 - cos(.pi * Double(offset) / attackSamples))
                : 1.0
            let remaining = (endIdx - startIdx) - 1 - offset
            let tailFade = remaining < Int(releaseSamples)
                ? 0.5 * (1.0 - cos(.pi * Double(remaining) / releaseSamples))
                : 1.0

            var sum = 0.0
            for pIndex in partials.indices {
                let partial = partials[pIndex]
                phases[pIndex] += 2.0 * .pi * (freq * partial.ratio) / sampleRate
                let env = exp(-decayRate * partial.decayMultiplier * t)
                sum += sin(phases[pIndex]) * partial.amplitude * env
            }

            let sample = sum * amplitude * attack * tailFade
            left[idx] += sample * panL
            right[idx] += sample * panR
        }
    }

    private static func mixFilteredNoiseBurst(
        left: inout [Double],
        right: inout [Double],
        sampleRate: Double,
        start: Double,
        duration: Double,
        startCutoffHz: Double,
        endCutoffHz: Double,
        q: Double,
        bandpass: Bool,
        amplitude: Double,
        panStart: Double,
        panEnd: Double,
        seed: UInt64
    ) {
        let startIdx = max(0, Int(start * sampleRate))
        let burstFrames = max(1, Int(duration * sampleRate))
        let endIdx = min(left.count, startIdx + burstFrames)
        guard startIdx < endIdx else { return }

        var rng = seed == 0 ? 1 : seed
        var low = 0.0
        var band = 0.0

        for offset in 0..<(endIdx - startIdx) {
            let idx = startIdx + offset
            let progress = Double(offset) / Double(max(1, burstFrames - 1))

            // Deterministic xorshift64 white noise in [-1, 1]
            rng ^= rng << 13
            rng ^= rng >> 7
            rng ^= rng << 17
            let white = (Double(rng & 0xFFFF_FFFF) / Double(0x8000_0000)) - 1.0

            let cutoff = startCutoffHz * pow(endCutoffHz / startCutoffHz, progress)
            let f = min(0.85, 2.0 * sin(.pi * cutoff / sampleRate))
            let damp = 1.0 / max(0.5, q)

            low += f * band
            let high = white - low - damp * band
            band += f * high

            let shaped = bandpass ? band : low
            // Raised-cosine window shaped with a fast exponential decay
            let window = 0.5 * (1.0 - cos(.pi * min(1.0, progress * 3.0))) * pow(1.0 - progress, 1.8)
            let pan = panStart + (panEnd - panStart) * progress
            let (panL, panR) = constantPowerPan(pan)

            let val = shaped * amplitude * window
            left[idx] += val * panL
            right[idx] += val * panR
        }
    }

    /// 4-tap decorrelated early reflections with ~2.8 kHz one-pole air damping.
    private static func applyStudioRoom(
        left: inout [Double],
        right: inout [Double],
        sampleRate: Double,
        wetMix: Double
    ) {
        let total = left.count
        let dryLeft = left
        let dryRight = right

        let leftTaps: [(ms: Double, gain: Double)] = [
            (11.3, 0.36), (19.7, 0.24), (29.3, 0.16), (43.1, 0.10)
        ]
        let rightTaps: [(ms: Double, gain: Double)] = [
            (13.1, 0.34), (22.9, 0.23), (31.7, 0.15), (46.3, 0.10)
        ]

        var wetL = [Double](repeating: 0, count: total)
        var wetR = [Double](repeating: 0, count: total)

        for tap in leftTaps {
            let delay = Int((tap.ms / 1000.0) * sampleRate)
            guard delay > 0, delay < total else { continue }
            for i in delay..<total {
                wetL[i] += dryLeft[i - delay] * tap.gain + dryRight[i - delay] * (tap.gain * 0.25)
            }
        }
        for tap in rightTaps {
            let delay = Int((tap.ms / 1000.0) * sampleRate)
            guard delay > 0, delay < total else { continue }
            for i in delay..<total {
                wetR[i] += dryRight[i - delay] * tap.gain + dryLeft[i - delay] * (tap.gain * 0.25)
            }
        }

        // Gentle ~2.8 kHz one-pole lowpass damping on early reflections
        let lpAlpha = min(0.95, (2.0 * .pi * 2_800.0 / sampleRate) / (1.0 + 2.0 * .pi * 2_800.0 / sampleRate))
        var stateL = 0.0
        var stateR = 0.0
        for i in 0..<total {
            stateL += lpAlpha * (wetL[i] - stateL)
            stateR += lpAlpha * (wetR[i] - stateR)
            left[i] = dryLeft[i] + stateL * wetMix
            right[i] = dryRight[i] + stateR * wetMix
        }
    }

    private static func constantPowerPan(_ pan: Double) -> (Double, Double) {
        let clamped = max(-1.0, min(1.0, pan))
        let angle = (clamped + 1.0) * (.pi / 4.0)
        return (cos(angle), sin(angle))
    }

    /// Applies a subtle 2ms edge fade and soft-saturation ceiling so start/end are strictly click-free.
    private static func finalizeStereoBuffers(
        left: [Double],
        right: [Double],
        sampleRate: Double
    ) -> (left: [Float], right: [Float]) {
        let total = min(left.count, right.count)
        let fadeInCount = max(2, min(total / 4, Int(0.002 * sampleRate)))
        let fadeOutCount = max(2, min(total / 3, Int(0.008 * sampleRate)))

        var outL = [Float](repeating: 0, count: total)
        var outR = [Float](repeating: 0, count: total)

        for i in 0..<total {
            var env = 1.0
            if i < fadeInCount {
                env *= 0.5 * (1.0 - cos(.pi * Double(i) / Double(fadeInCount)))
            }
            let fromEnd = total - 1 - i
            if fromEnd < fadeOutCount {
                env *= 0.5 * (1.0 - cos(.pi * Double(fromEnd) / Double(fadeOutCount)))
            }

            // Soft ceiling via tanh around 0.85
            let valL = 0.85 * tanh((left[i] * env) / 0.85)
            let valR = 0.85 * tanh((right[i] * env) / 0.85)
            outL[i] = Float(valL)
            outR[i] = Float(valR)
        }
        return (outL, outR)
    }
}
