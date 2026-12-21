import Foundation

/// How a particular aircraft takes off, climbs, descends and lands.
struct Performance {
    /// Speed when the wheels leave the runway.
    var takeoffKmh: Double
    /// Speed when the wheels touch the runway.
    var approachKmh: Double
    /// Time from starting the takeoff run to lift-off.
    var takeoffRollSeconds: Double
    /// Time from touchdown to slowing to taxi speed.
    var landingRollSeconds: Double
    var climbMinutes: Double
    var descentMinutes: Double
    /// Typical cruising altitude in metres.
    var cruiseAltitudeM: Double
}

enum FlightPhase: String {
    case atGate = "At the gate"
    case taxiOut = "Taxiing to the runway"
    case takeoff = "Taking off"
    case climb = "Climbing"
    case cruise = "Cruising"
    case descent = "Descending"
    case landing = "Landing"
    case taxiIn = "Taxiing to the gate"
    case arrived = "Arrived"

    var symbol: String {
        switch self {
        case .atGate, .arrived: "door.left.hand.open"
        case .taxiOut, .taxiIn: "road.lanes"
        case .takeoff, .climb: "airplane.departure"
        case .cruise: "airplane"
        case .descent, .landing: "airplane.arrival"
        }
    }

    var isOnGround: Bool {
        switch self {
        case .atGate, .taxiOut, .takeoff, .landing, .taxiIn, .arrived: true
        case .climb, .cruise, .descent: false
        }
    }
}

/// Time-based flight plan: taxi out, takeoff roll, climb, cruise, descent,
/// landing roll and taxi in. Speeds change smoothly between phases.
struct FlightProfile {
    static let taxiSeconds = 30.0

    struct Segment {
        let phase: FlightPhase
        let start: Double          // seconds since pushback
        let duration: Double       // seconds
        let startDistance: Double  // km
        let v0: Double             // km/s
        let v1: Double             // km/s
        let alt0: Double           // m
        let alt1: Double           // m

        var acceleration: Double { (v1 - v0) / duration }
        var distance: Double { (v0 + v1) / 2 * duration }
    }

    struct State {
        let phase: FlightPhase
        /// Fraction of the route covered, 0...1.
        let fraction: Double
        /// Distance travelled along the path, km.
        let distanceKm: Double
        let speedKmh: Double
        let altitudeM: Double
        /// How far through the current phase, 0...1.
        /// (Declared last so the memberwise initializer takes it after `altitudeM`.)
        var phaseProgress: Double = 0
    }

    let segments: [Segment]
    let totalSeconds: Double
    let totalDistanceKm: Double
    let cruiseAltitudeM: Double

    /// - Parameters:
    ///   - pathKm: total length of the gate-to-gate path.
    ///   - taxiOutKm / taxiInKm: taxi distances at each end (each takes 30 seconds).
    init(performance p: Performance, cruiseKmh: Double, pathKm: Double, taxiOutKm: Double, taxiInKm: Double) {
        let kms = { (kmh: Double) in kmh / 3600 }
        let vr = kms(p.takeoffKmh), vc = kms(cruiseKmh), va = kms(p.approachKmh)
        let taxiOut = taxiOutKm / Self.taxiSeconds
        let taxiIn = taxiInKm / Self.taxiSeconds

        let rollDist = p.takeoffRollKm
        let landDist = p.landingRollKm
        let climbSec = p.climbMinutes * 60, descentSec = p.descentMinutes * 60
        let climbDist = (vr + vc) / 2 * climbSec
        let descentDist = (vc + va) / 2 * descentSec

        // Short hops don't reach full cruising height: shorten climb and descent to fit.
        let available = pathKm - taxiOutKm - taxiInKm - rollDist - landDist
        let k: Double
        if available <= 0 { k = 0 }
        else if available < climbDist + descentDist { k = available / (climbDist + descentDist) }
        else { k = 1 }
        let peak = p.cruiseAltitudeM * k
        let cruiseDist = max(0, available - k * (climbDist + descentDist))
        let cruiseSec = cruiseDist / vc

        var list: [Segment] = []
        var t = 0.0, d = 0.0
        func add(_ phase: FlightPhase, _ duration: Double, _ v0: Double, _ v1: Double, _ a0: Double, _ a1: Double) {
            guard duration > 0.001 else { return }
            let s = Segment(phase: phase, start: t, duration: duration, startDistance: d,
                            v0: v0, v1: v1, alt0: a0, alt1: a1)
            list.append(s)
            t += duration
            d += s.distance
        }
        add(.taxiOut, Self.taxiSeconds, taxiOut, taxiOut, 0, 0)
        add(.takeoff, p.takeoffRollSeconds, 0, vr, 0, 0)           // from standstill on the runway
        add(.climb, climbSec * k, vr, vc, 0, peak)
        add(.cruise, cruiseSec, vc, vc, peak, peak)
        add(.descent, descentSec * k, vc, va, peak, 0)              // ends touching down on the threshold
        add(.landing, p.landingRollSeconds, va, 0, 0, 0)
        add(.taxiIn, Self.taxiSeconds, taxiIn, taxiIn, 0, 0)

        segments = list
        totalSeconds = t
        totalDistanceKm = max(d, 0.001)
        cruiseAltitudeM = max(peak, 1)
    }

    func state(at time: Double) -> State {
        if time <= 0 {
            return State(phase: .atGate, fraction: 0, distanceKm: 0, speedKmh: 0, altitudeM: 0)
        }
        guard let seg = segments.last(where: { $0.start <= time }), time < totalSeconds else {
            return State(phase: .arrived, fraction: 1, distanceKm: totalDistanceKm, speedKmh: 0, altitudeM: 0)
        }
        let τ = time - seg.start
        let distance = seg.startDistance + seg.v0 * τ + 0.5 * seg.acceleration * τ * τ
        let speed = seg.v0 + seg.acceleration * τ
        let altitude = seg.alt0 + (seg.alt1 - seg.alt0) * (τ / seg.duration)
        return State(phase: seg.phase,
                     fraction: min(1, max(0, distance / totalDistanceKm)),
                     distanceKm: distance,
                     speedKmh: speed * 3600,
                     altitudeM: altitude,
                     phaseProgress: min(1, max(0, τ / seg.duration)))
    }

    /// The stage being flown at a given time; nil before pushback and after arrival.
    func segment(at time: Double) -> Segment? {
        guard time > 0, time < totalSeconds else { return nil }
        return segments.last { $0.start <= time }
    }

    /// The time at which the plane has covered a given fraction of the route.
    func time(forFraction f: Double) -> Double {
        guard f > 0 else { return 0 }
        guard f < 1 else { return totalSeconds }
        var lo = 0.0, hi = totalSeconds
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if state(at: mid).fraction < f { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }
}
