import UIKit
import AVFoundation

/// Physical feedback: a tap from the vibration motor together with a short, generated sound.
///
/// iPads have no vibration motor, so there the sound (and the movement on screen) carries the
/// effect; on iPhone you get both. The sounds follow the silent switch.
@MainActor
final class Feel {
    static let shared = Feel()

    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let soft = UIImpactFeedbackGenerator(style: .soft)

    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var pops: [AVAudioPCMBuffer] = []
    private var thump: AVAudioPCMBuffer?
    private var rip: AVAudioPCMBuffer?

    private init() {}

    /// Call when the ticket appears, so the first bump has no delay.
    func prepare() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        startEngine()
        rigid.prepare()
        heavy.prepare()
    }

    /// One hole of the perforation giving way. The bumps grow as the cut goes on, and
    /// every fourth one lands harder.
    func perforation(_ step: Int, of count: Int) {
        let progress = min(max(Double(step) / Double(max(count, 1)), 0), 1)
        let strong = step % 4 == 0
        if strong {
            heavy.impactOccurred(intensity: CGFloat(0.65 + 0.35 * progress))
        } else {
            rigid.impactOccurred(intensity: CGFloat(0.45 + 0.4 * progress))
        }
        let volume = Float(0.35 + 0.4 * progress)
        if !pops.isEmpty { play(pops[step % pops.count], volume: volume) }
        if strong, let thump { play(thump, volume: volume * 0.7) }
        rigid.prepare()
        heavy.prepare()
    }

    /// The stub comes off: a rip, then boom, boom, boom.
    func tear() {
        if let rip { play(rip, volume: 0.8) }
        boom(after: 0, strength: 1)
        boom(after: 0.12, strength: 0.75)
        boom(after: 0.27, strength: 1)
    }

    /// A small, solid click, for choosing a seat.
    func click() {
        soft.impactOccurred(intensity: 0.9)
        if let pop = pops.first { play(pop, volume: 0.4) }
    }

    /// The passport stamp coming down after an arrival.
    func stamp(after delay: Double) {
        startEngine()
        boom(after: delay, strength: 1)
        stop(after: delay + 1.5)
    }

    private func boom(after delay: Double, strength: Double) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            heavy.impactOccurred(intensity: CGFloat(strength))
            if let thump { play(thump, volume: Float(strength)) }
        }
    }

    // MARK: Sound

    private func play(_ buffer: AVAudioPCMBuffer, volume: Float) {
        startEngine()
        guard let engine, engine.isRunning, !players.isEmpty else { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        player.play()
    }

    private func startEngine() {
        if engine == nil { build() }
        guard let engine, !engine.isRunning else { return }
        try? engine.start()
    }

    /// Lets go of the audio hardware once the last boom has rung out.
    func stop(after delay: Double) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            engine?.pause()
        }
    }

    private func build() {
        let rate = 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        let engine = AVAudioEngine()
        for _ in 0..<6 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }
        engine.prepare()
        self.engine = engine

        // Paper pops at slightly different pitches, so a run of them never sounds mechanical.
        for pitch in [1.0, 1.12, 0.94, 1.06] {
            if let pop = Self.makeBuffer(format, seconds: 0.07, sample: { t, noise in
                let snap: Double = noise * exp(-t / 0.006) * 0.55
                let angle: Double = 1319.47 * pitch * t            // 210 Hz
                let body: Double = sin(angle) * exp(-t / 0.016) * 0.6
                return snap + body
            }) { pops.append(pop) }
        }
        // A deep, soft drum: the pitch drops from 150 to 55 Hz.
        thump = Self.makeBuffer(format, seconds: 0.4) { t, noise in
            let glide: Double = 1 - exp(-t / 0.035)
            let cycles: Double = 55 * t + 3.325 * glide
            let phase: Double = 2 * Double.pi * cycles
            let attack = 1 - exp(-t / 0.002)
            let body = sin(phase) * exp(-t / 0.09)
            // The overtone keeps it audible on small speakers.
            let overtone = sin(phase * 2) * exp(-t / 0.05) * 0.35
            let tap: Double = noise * exp(-t / 0.004) * 0.2
            let drum: Double = attack * (body + overtone) * 0.75
            return drum + tap
        }
        // Tearing paper: crackling noise that swells and dies away.
        rip = Self.makeBuffer(format, seconds: 0.3) { t, noise in
            let swell = sin(Double.pi * min(t / 0.3, 1))
            let crackle = 0.55 + 0.45 * sin(2 * Double.pi * 85 * t)
            return noise * swell * crackle * 0.4
        }
    }

    private static func makeBuffer(_ format: AVAudioFormat, seconds: Double,
                                   sample: (Double, Double) -> Double) -> AVAudioPCMBuffer? {
        let frames = Int(format.sampleRate * seconds)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames {
            let t = Double(i) / format.sampleRate
            let value = sample(t, Double.random(in: -1...1))
            // Fade the last few milliseconds so it never ends on a click.
            let tail = min(1, Double(frames - i) / 200)
            data[i] = Float(max(-1, min(1, value * tail)))
        }
        return buffer
    }
}
