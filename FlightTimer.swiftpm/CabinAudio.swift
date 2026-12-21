import Foundation
import AVFoundation

/// Cabin sound for a focus flight: a synthesized engine/cabin ambience that follows the
/// flight phase, a two-tone seatbelt chime, and spoken captain/crew announcements.
///
/// Everything is generated in code (no audio files).
///
/// Threading: call every method from the main thread. The only work done off the main
/// thread is the audio render block, which reads plain stored `Float`s from `CabinSynth`
/// (written from the main thread). That is a benign race for audio parameters and keeps the
/// render block free of locks and allocation.
final class CabinAudio: @unchecked Sendable {
    static let shared = CabinAudio()

    /// Engine/cabin ambience and chimes. Changing it mid-flight fades in/out on the next `update`.
    var soundOn: Bool = true
    /// Spoken captain/crew announcements (independent of `soundOn`).
    var announcementsOn: Bool = true

    // MARK: - Audio graph

    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var chimePlayer: AVAudioPlayerNode?
    private var chimeBuffer: AVAudioPCMBuffer?
    private let synth = CabinSynth()
    private var sampleRate: Double = 44_100

    // MARK: - Speech

    private let speech = AVSpeechSynthesizer()

    // MARK: - Flight state

    private var booking: Booking?
    private var flightStartedAt = Date()
    private var inFlight = false
    private var isProp = false
    private var lastPhase: FlightPhase?
    private var landingStartSpeed: Double = 0
    private var spoken: Set<CabinCue> = []
    private var lastChimeAt = Date.distantPast
    private var lastRestartAttempt = Date.distantPast
    /// Bumped whenever a flight begins or everything stops, so delayed work from an older
    /// flight (the fade-out stop after `endFlight`) never touches a newer one.
    private var generation = 0

    private init() {}

    // MARK: - Public API

    /// Configures the audio session, starts the ambience at gate level and plays the boarding
    /// chime + welcome announcement.
    func beginFlight(_ booking: Booking) {
        generation += 1
        self.booking = booking
        flightStartedAt = Date()
        inFlight = true
        isProp = CabinAudio.isPropeller(booking.planeName)
        lastPhase = nil
        landingStartSpeed = 0
        spoken = []
        lastChimeAt = .distantPast

        activateSession()

        synth.isProp = isProp
        applyTargets(phase: .atGate, speedKmh: 0, altitudeFraction: 0)
        if soundOn { _ = startEngineIfNeeded() }

        chime()
        say(.welcome, welcomeText(booking), essential: true)
    }

    /// Call about once a second while the flight runs. Adapts the sound to the phase and plays
    /// each chime/announcement once, on the matching phase transition.
    func update(phase: FlightPhase, speedKmh: Double, altitudeFraction: Double) {
        guard inFlight else { return }

        if phase == .landing {
            if lastPhase != .landing || landingStartSpeed <= 0 { landingStartSpeed = max(speedKmh, 1) }
        }
        applyTargets(phase: phase, speedKmh: speedKmh, altitudeFraction: altitudeFraction)

        // Engine running state follows `soundOn` (fade in / fade out then pause).
        if soundOn {
            _ = startEngineIfNeeded()
        } else if let engine, engine.isRunning, synth.master < 0.0005, !speech.isSpeaking {
            engine.pause()
        }

        if let previous = lastPhase, previous != phase {
            handleTransition(from: previous, to: phase)
        }
        lastPhase = phase
    }

    /// Arrival (completed) or diversion (ended early) announcement, then fades out and stops the engine.
    func endFlight(_ booking: Booking, completed: Bool) {
        inFlight = false
        self.booking = booking

        chime()
        if completed {
            if !spoken.contains(.landing) {
                say(.landing, landingText(booking), essential: true)
            }
            say(.gate, "We have arrived at the gate. Thank you for flying with us, and well done on a focused flight.",
                essential: true)
        } else if !spoken.contains(.diversion) {
            if speech.isSpeaking { speech.stopSpeaking(at: .word) }
            say(.diversion, "This is your captain speaking. We are diverting and will be landing shortly.",
                essential: true)
        }

        // Fade the ambience out; stop the engine once the chime has rung out.
        synth.targetMaster = 0
        let token = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.generation == token, !self.inFlight else { return }
            self.chimePlayer?.stop()
            self.engine?.stop()
            self.synth.resetLevels()
            self.deactivateWhenQuiet(token: token, attemptsLeft: 30)
        }
    }

    /// Immediate silence: stops speech, chimes and the engine, and deactivates the audio session.
    func stopAll() {
        generation += 1
        inFlight = false
        if speech.isSpeaking { speech.stopSpeaking(at: .immediate) }
        chimePlayer?.stop()
        engine?.stop()
        synth.targetMaster = 0
        synth.resetLevels()
        deactivateSession()
    }

    /// Two-tone seatbelt "bing-bong". Silent when `soundOn` is false.
    func chime() {
        guard soundOn else { return }
        let now = Date()
        guard now.timeIntervalSince(lastChimeAt) > 3 else { return }   // never double-chime
        guard startEngineIfNeeded(), let player = chimePlayer, let buffer = chimeBuffer else { return }
        lastChimeAt = now
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    // MARK: - Phase handling

    private func handleTransition(from previous: FlightPhase, to phase: FlightPhase) {
        guard let booking else { return }
        switch phase {
        case .takeoff:
            if previous == .atGate || previous == .taxiOut {
                chime()
                say(.takeoff, "Cabin crew, prepare for take-off.", essential: false)
            }
        case .cruise:
            if previous == .climb { chime() }   // seatbelt sign off
        case .descent:
            chime()
            say(.descent, descentText(booking), essential: false)
        case .taxiIn, .arrived:
            if previous == .landing || previous == .descent {
                say(.landing, landingText(booking), essential: true)
            }
        default:
            break
        }
    }

    /// Maps the flight phase to ambience targets. `thrust` 0...1 drives level, brightness and pitch.
    private func applyTargets(phase: FlightPhase, speedKmh: Double, altitudeFraction: Double) {
        let alt = min(1, max(0, altitudeFraction))
        var thrust: Double
        var levelScale = 1.0
        switch phase {
        case .atGate:
            thrust = 0.08
        case .taxiOut, .taxiIn:
            thrust = 0.2
        case .takeoff:
            let rotate = isProp ? 150.0 : 280.0
            thrust = 0.78 + 0.22 * min(1, max(0, speedKmh / rotate))
        case .climb:
            thrust = 0.92 - 0.37 * alt
        case .cruise:
            thrust = 0.45
            levelScale = 0.9   // calm, focus-friendly hum
        case .descent:
            thrust = 0.28
        case .landing:
            // Reverse thrust roar while fast, then quiet as the plane slows.
            let ratio = landingStartSpeed > 0 ? speedKmh / landingStartSpeed : 0
            let roar = min(1, max(0, (ratio - 0.35) / 0.5))
            thrust = 0.22 + 0.6 * roar
        case .arrived:
            thrust = 0.05
            levelScale = 0.7
        }
        thrust = min(1, max(0, thrust))

        var master = (0.09 + 0.22 * thrust) * levelScale
        if !soundOn || !inFlight { master = 0 }
        if speech.isSpeaking { master *= 0.6 }   // duck the cabin under announcements

        let cutoff = 220 + 2600 * thrust * thrust
        let toneGain = isProp ? (0.5 + 0.3 * thrust) : (0.22 + 0.3 * thrust)
        let toneFreq = isProp ? (55 + 45 * thrust) : (40 + 50 * thrust)

        synth.isProp = isProp
        synth.targetMaster = Float(master)
        synth.targetCoef = Float(CabinSynth.lowpassCoefficient(cutoff: cutoff, sampleRate: sampleRate))
        synth.targetTone = Float(toneGain)
        synth.targetFreq = Float(toneFreq)
        synth.targetBrown = Float(0.8 - 0.4 * thrust)
    }

    // MARK: - Engine

    /// Builds the graph on first use and (re)starts the engine. Returns true if it is running.
    private func startEngineIfNeeded() -> Bool {
        if engine == nil { buildEngine() }
        guard let engine else { return false }
        if engine.isRunning { return true }
        // After an interruption or route change the engine stops; retry, but not too often.
        let now = Date()
        guard now.timeIntervalSince(lastRestartAttempt) > 2 else { return false }
        lastRestartAttempt = now
        activateSession()
        do {
            try engine.start()
            lastRestartAttempt = .distantPast
            return true
        } catch {
            return false
        }
    }

    private func buildEngine() {
        let engine = AVAudioEngine()
        var rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        if rate <= 0 { rate = AVAudioSession.sharedInstance().sampleRate }
        if rate <= 0 { rate = 44_100 }
        sampleRate = rate
        synth.configure(sampleRate: rate)

        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }

        let synth = self.synth
        let source = AVAudioSourceNode(format: format, renderBlock: {
            (_: UnsafeMutablePointer<ObjCBool>, _: UnsafePointer<AudioTimeStamp>,
             frameCount: AVAudioFrameCount, audioBufferList: UnsafeMutablePointer<AudioBufferList>) -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            guard buffers.count > 0,
                  let first = buffers[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            synth.render(into: first, frames: frames)
            if buffers.count > 1 {
                for b in 1..<buffers.count {
                    guard let out = buffers[b].mData?.assumingMemoryBound(to: Float.self) else { continue }
                    for i in 0..<frames { out[i] = first[i] }
                }
            }
            return noErr
        })

        let player = AVAudioPlayerNode()
        engine.attach(source)
        engine.attach(player)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        player.volume = 0.8
        engine.prepare()

        self.engine = engine
        self.sourceNode = source
        self.chimePlayer = player
        self.chimeBuffer = CabinAudio.makeChimeBuffer(format: format)
    }

    /// Bing (880 Hz) then bong (660 Hz): soft attack, bell-like exponential decay.
    private static func makeChimeBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let frames = Int(rate * 2.4)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)

        func tone(_ t: Double, _ freq: Double) -> Double {
            guard t >= 0 else { return 0 }
            let env = (1 - exp(-t / 0.006)) * exp(-t / 0.55)
            let w = 2 * Double.pi * freq * t
            return env * (sin(w) + 0.15 * sin(2 * w) + 0.04 * sin(3 * w))
        }
        for i in 0..<frames {
            let t = Double(i) / rate
            var s = 0.22 * tone(t, 880) + 0.22 * tone(t - 0.6, 660)
            // Short fade at the very end so the buffer never ends on a step.
            let tail = Double(frames - i) / (rate * 0.05)
            if tail < 1 { s *= tail }
            data[i] = Float(s)
        }
        return buffer
    }

    // MARK: - Session

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    private func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// After a flight ends, release the session once the last announcement has finished.
    private func deactivateWhenQuiet(token: Int, attemptsLeft: Int) {
        guard generation == token, !inFlight else { return }
        if speech.isSpeaking && attemptsLeft > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.deactivateWhenQuiet(token: token, attemptsLeft: attemptsLeft - 1)
            }
            return
        }
        deactivateSession()
    }

    // MARK: - Announcements

    /// Speaks a cue once per flight. Non-essential cues are skipped if something is still being
    /// said (very short flights), so announcements never pile up behind each other.
    private func say(_ cue: CabinCue, _ text: String, essential: Bool) {
        guard !spoken.contains(cue) else { return }
        spoken.insert(cue)
        guard announcementsOn else { return }
        if !essential && speech.isSpeaking { return }
        if !soundOn { activateSession() }   // speech still needs an active playback session

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = CabinAudio.voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.pitchMultiplier = 0.95
        utterance.volume = 1
        utterance.preUtteranceDelay = 0.7    // let the chime ring first
        utterance.postUtteranceDelay = 0.3
        speech.speak(utterance)              // the synthesizer queues; utterances never overlap
    }

    private static let voice: AVSpeechSynthesisVoice? = {
        let code = AVSpeechSynthesisVoice.currentLanguageCode()
        if code.lowercased().hasPrefix("en"), let v = AVSpeechSynthesisVoice(language: code) { return v }
        return AVSpeechSynthesisVoice(language: "en-US")
    }()

    private func welcomeText(_ b: Booking) -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        let greeting = hour < 12 ? "Good morning" : (hour < 18 ? "Good afternoon" : "Good evening")
        var text = "\(greeting), this is your captain speaking. Welcome aboard flight \(CabinAudio.spell(b.flightNumber)) "
            + "from \(CabinAudio.city(b.originCity, b.originCode)) to \(CabinAudio.city(b.destinationCity, b.destinationCode)). "
        if b.plannedSeconds >= 60 {
            text += "Our flight time today is \(CabinAudio.duration(b.plannedSeconds)). "
        }
        text += "Please sit back, relax and focus."
        return text
    }

    private func descentText(_ b: Booking) -> String {
        let city = CabinAudio.city(b.destinationCity, b.destinationCode)
        let remaining = b.plannedSeconds - Date().timeIntervalSince(flightStartedAt)
        let minutes = Int((remaining / 60).rounded())
        let when: String
        if remaining <= 0 || minutes < 2 {
            when = "We'll be on the ground in just a couple of minutes."
        } else {
            when = "We'll be on the ground in about \(CabinAudio.duration(Double(minutes) * 60))."
        }
        return "We've started our descent into \(city). \(when)"
    }

    private func landingText(_ b: Booking) -> String {
        "Welcome to \(CabinAudio.city(b.destinationCity, b.destinationCode)). Please remain seated until the seatbelt sign is off."
    }

    // MARK: - Helpers

    private static func isPropeller(_ planeName: String) -> Bool {
        let name = planeName.lowercased()
        if name.hasPrefix("atr") { return true }
        return ["cessna", "pilatus", "pc-12", "dash 8", "king air", "turboprop"].contains { name.contains($0) }
    }

    private static func city(_ city: String, _ code: String) -> String {
        let c = city.trimmingCharacters(in: .whitespaces)
        return c.isEmpty ? code : c
    }

    /// "FT 482" -> "F T 4 8 2" so it is read letter by letter, digit by digit.
    private static func spell(_ flightNumber: String) -> String {
        flightNumber.filter { $0.isLetter || $0.isNumber }.map { String($0) }.joined(separator: " ")
    }

    /// 23280 s -> "6 hours 28 minutes".
    private static func duration(_ seconds: Double) -> String {
        let total = max(1, Int((seconds / 60).rounded()))
        let h = total / 60, m = total % 60
        var parts: [String] = []
        if h > 0 { parts.append(h == 1 ? "1 hour" : "\(h) hours") }
        if m > 0 { parts.append(m == 1 ? "1 minute" : "\(m) minutes") }
        return parts.joined(separator: " ")
    }
}

/// The announcements/cues spoken at most once per flight.
private enum CabinCue: Hashable {
    case welcome, takeoff, descent, landing, gate, diversion
}

/// Real-time noise + engine tone generator. Targets are written from the main thread; the
/// render block smooths every parameter per sample, so changes never click.
private final class CabinSynth: @unchecked Sendable {
    // Targets (main thread writes).
    var targetMaster: Float = 0
    var targetCoef: Float = 0.03
    var targetTone: Float = 0.3
    var targetFreq: Float = 45
    var targetBrown: Float = 0.75
    var isProp = false

    // Current, smoothed values (render thread).
    private(set) var master: Float = 0
    private var coef: Float = 0.03
    private var tone: Float = 0.3
    private var freq: Float = 45
    private var brownMix: Float = 0.75

    // Generator state (render thread).
    private var sampleRate: Float = 44_100
    private var smooth: Float = 0.00003
    private var rng: UInt32 = 0x9E37_79B9
    private var brown: Float = 0
    private var p0: Float = 0, p1: Float = 0, p2: Float = 0
    private var lp1: Float = 0, lp2: Float = 0
    private var wobble: Float = 0
    private var ph1: Float = 0, ph2: Float = 0, ph3: Float = 0, phPulse: Float = 0

    func configure(sampleRate rate: Double) {
        sampleRate = Float(rate)
        // ~0.9 s time constant for every parameter.
        smooth = Float(1 - exp(-1 / (0.9 * rate)))
        targetCoef = Float(CabinSynth.lowpassCoefficient(cutoff: 400, sampleRate: rate))
        coef = targetCoef
    }

    /// Called from the main thread while the engine is stopped, so a restart fades in from silence.
    func resetLevels() {
        master = 0
    }

    static func lowpassCoefficient(cutoff: Double, sampleRate: Double) -> Double {
        let rate = sampleRate > 0 ? sampleRate : 44_100
        return 1 - exp(-2 * Double.pi * min(cutoff, rate * 0.45) / rate)
    }

    func render(into out: UnsafeMutablePointer<Float>, frames: Int) {
        // Copy to locals: fast, and no class property accesses inside the loop.
        let tMaster = targetMaster, tCoef = targetCoef, tTone = targetTone
        let tFreq = targetFreq, tBrown = targetBrown, prop = isProp
        let k = smooth, invRate = 1 / sampleRate, twoPi = 2 * Float.pi
        var master = self.master, coef = self.coef, tone = self.tone, freq = self.freq, brownMix = self.brownMix
        var rng = self.rng, brown = self.brown, p0 = self.p0, p1 = self.p1, p2 = self.p2
        var lp1 = self.lp1, lp2 = self.lp2, wobble = self.wobble
        var ph1 = self.ph1, ph2 = self.ph2, ph3 = self.ph3, phPulse = self.phPulse

        for i in 0..<frames {
            master += (tMaster - master) * k
            coef += (tCoef - coef) * k
            tone += (tTone - tone) * k
            freq += (tFreq - freq) * k
            brownMix += (tBrown - brownMix) * k

            // White noise (xorshift32), -1...1.
            rng ^= rng << 13
            rng ^= rng >> 17
            rng ^= rng << 5
            let w = Float(Int32(bitPattern: rng)) * (1.0 / 2_147_483_648.0)

            // Brown (integrated) and pink (Paul Kellet, economy) noise.
            brown = (brown + 0.02 * w) / 1.02
            p0 = 0.99765 * p0 + w * 0.0990460
            p1 = 0.96300 * p1 + w * 0.2965164
            p2 = 0.57000 * p2 + w * 1.0526913
            let pink = (p0 + p1 + p2 + w * 0.1848) * 0.11
            var noise = brownMix * brown * 3.5 + (1 - brownMix) * pink

            // Very slow random wobble for the engine tone (~0.3 Hz).
            wobble += (w * 40 - wobble) * 0.00004
            let wob = max(-1, min(1, wobble))

            // Engine tone.
            let f = freq * (1 + 0.012 * wob)
            ph1 += f * invRate; if ph1 >= 1 { ph1 -= 1 }
            ph2 += f * 2.01 * invRate; if ph2 >= 1 { ph2 -= 1 }
            ph3 += f * 3.02 * invRate; if ph3 >= 1 { ph3 -= 1 }
            let s1 = sin(twoPi * ph1)
            var engine = 0.6 * s1 + 0.3 * sin(twoPi * ph2) + 0.15 * sin(twoPi * ph3)
            if prop {
                // Propeller: slow beat between the two engines plus a blade-rate thrum in the noise.
                phPulse += 1.6 * invRate; if phPulse >= 1 { phPulse -= 1 }
                engine *= 0.7 + 0.3 * sin(twoPi * phPulse)
                noise *= 1 + 0.25 * s1
            } else {
                engine *= 1 + 0.15 * wob
            }

            // Two-pole low-pass on the noise bed (brightness follows thrust).
            lp1 += coef * (noise - lp1)
            lp2 += coef * (lp1 - lp2)

            var sample = master * (1.6 * lp2 + tone * engine)
            if sample > 1 { sample = 1 } else if sample < -1 { sample = -1 }
            out[i] = sample
        }

        self.master = master; self.coef = coef; self.tone = tone; self.freq = freq; self.brownMix = brownMix
        self.rng = rng; self.brown = brown; self.p0 = p0; self.p1 = p1; self.p2 = p2
        self.lp1 = lp1; self.lp2 = lp2; self.wobble = wobble
        self.ph1 = ph1; self.ph2 = ph2; self.ph3 = ph3; self.phPulse = phPulse
    }
}
