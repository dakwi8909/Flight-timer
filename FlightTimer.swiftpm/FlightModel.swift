import SwiftUI
import CoreLocation
import Observation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

@Observable
final class FlightModel {
    var origin: Airport { didSet { rebuild(); resetFlight() } }
    var destination: Airport { didSet { rebuild(); resetFlight() } }
    /// Changing the plane mid-flight keeps the plane where it is and recomputes the time left.
    var plane: Plane {
        didSet {
            let oldFraction = profile.state(at: elapsed).fraction
            rebuild()
            // Keep the plane where it is on the route; the new plane's profile decides the rest.
            if elapsed > 0 && !hasLanded {
                elapsed = profile.time(forFraction: oldFraction)
            }
            rescheduleNotification()
        }
    }

    /// Real seconds since pushback.
    private(set) var elapsed: Double = 0
    private(set) var isRunning = false
    private(set) var hasLanded = false
    private var lastTick: Date?

    /// The track on the map: runways, turns and great circle. Rebuilt when the route or plane changes.
    private(set) var path: FlightPath
    /// Speeds and altitudes over time along that path.
    private(set) var profile: FlightProfile

    init() {
        let o = Airport.jfk, d = Airport.lhr
        let p = Plane.all.first { $0.name == "Boeing 787-9" }!
        origin = o
        destination = d
        plane = p
        let built = FlightModel.build(o, d, p)
        path = built.path
        profile = built.profile
    }

    private static func build(_ o: Airport, _ d: Airport, _ p: Plane) -> (path: FlightPath, profile: FlightProfile) {
        let path = FlightPath(from: o, to: d, plane: p)
        let profile = FlightProfile(performance: p.performance, cruiseKmh: p.cruiseKmh,
                                    pathKm: path.lengthKm, taxiOutKm: path.taxiOutKm, taxiInKm: path.taxiInKm)
        return (path, profile)
    }

    private func rebuild() {
        let built = Self.build(origin, destination, plane)
        path = built.path
        profile = built.profile
    }

    /// Swaps in versions of the airports that include runway data, once the full list has loaded.
    @MainActor
    func refreshAirports(from store: AirportStore) {
        if let o = store.airport(ident: origin.ident), o.runways != origin.runways { origin = o }
        if let d = store.airport(ident: destination.ident), d.runways != destination.runways { destination = d }
    }

    // MARK: Derived values

    var isValidRoute: Bool { origin != destination }

    /// Straight-line (great-circle) distance between the airports.
    var distanceKm: Double { Geo.distanceKm(origin.coordinate, destination.coordinate) }

    /// Where the plane is right now: phase, speed, altitude and how far along.
    var state: FlightProfile.State {
        if hasLanded {
            return FlightProfile.State(phase: .arrived, fraction: 1, distanceKm: path.lengthKm,
                                       speedKmh: 0, altitudeM: 0)
        }
        return profile.state(at: elapsed)
    }

    var progress: Double { state.fraction }

    /// Distance travelled along the path.
    var pathDistanceKm: Double { progress * path.lengthKm }

    /// Total gate-to-gate flight time in seconds for the current plane.
    var flightSeconds: Double { isValidRoute ? profile.totalSeconds : 0 }
    var flightHours: Double { flightSeconds / 3600 }

    /// Seconds until arriving at the gate. The timer always runs in real time.
    var remainingSeconds: Double { max(0, flightSeconds - elapsed) }

    var isBeyondRange: Bool { distanceKm > plane.rangeKm }

    var planeCoordinate: CLLocationCoordinate2D { path.coordinate(atKm: pathDistanceKm) }

    /// Direction the plane is pointing along its path.
    var planeHeading: Double { path.heading(atKm: pathDistanceKm) }

    /// Nose-up angle in degrees: rotation at the end of the takeoff run, climb attitude,
    /// level cruise, slight nose-up on the approach and flare.
    var planePitch: Double {
        let s = state
        switch s.phase {
        case .takeoff: return s.phaseProgress > 0.8 ? (s.phaseProgress - 0.8) / 0.2 * 10 : 0
        case .climb: return s.phaseProgress < 0.15 ? 12 : 12 - 7 * min(1, (s.phaseProgress - 0.15) / 0.85)
        case .cruise: return 2
        case .descent: return s.phaseProgress > 0.9 ? 4 : 0.5
        case .landing: return s.phaseProgress < 0.15 ? 4 * (1 - s.phaseProgress / 0.15) : 0
        default: return 0
        }
    }

    /// Bank angle in degrees (positive = right wing down), from how fast the path is turning.
    var planeBank: Double {
        let s = state
        guard !s.phase.isOnGround, s.speedKmh > 1 else { return 0 }
        let v = s.speedKmh / 3.6                           // m/s
        let ahead = max(0.2, v * 2 / 1000)                 // look ~2 s ahead, km
        let h0 = path.heading(atKm: pathDistanceKm)
        let h1 = path.heading(atKm: min(path.lengthKm, pathDistanceKm + ahead))
        var dh = (h1 - h0).truncatingRemainder(dividingBy: 360)
        if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 }
        let omega = dh * .pi / 180 / (ahead * 1000 / v)    // rad/s
        let bank = atan(v * omega / 9.81) * 180 / .pi
        return min(30, max(-30, bank))
    }

    /// Wheels down on the ground, just after lift-off and on short final.
    var gearDown: Bool {
        let s = state
        switch s.phase {
        case .climb: return s.phaseProgress < 0.04
        case .descent: return s.phaseProgress > 0.85
        case .cruise: return false
        default: return true
        }
    }

    // MARK: Controls

    func start() {
        guard isValidRoute else { return }
        if hasLanded { resetFlight() }
        isRunning = true
        lastTick = .now
        Self.requestNotificationPermission()
        rescheduleNotification()
    }

    func pause() {
        tick()
        isRunning = false
        lastTick = nil
        cancelNotification()
    }

    func resetFlight() {
        isRunning = false
        hasLanded = false
        elapsed = 0
        lastTick = nil
        cancelNotification()
    }

    func swapAirports() {
        let o = origin
        origin = destination
        destination = o
    }

    /// Advances the flight using real elapsed time, so it stays correct even
    /// if the app was in the background.
    func tick(_ now: Date = .now) {
        guard isRunning, let last = lastTick else { return }
        lastTick = now
        let total = flightSeconds
        guard total > 0 else { return }
        elapsed = min(total, elapsed + max(0, now.timeIntervalSince(last)))
        if elapsed >= total { land() }
    }

    private func land() {
        isRunning = false
        hasLanded = true
        lastTick = nil
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    // MARK: Landing notification

    private static let notificationID = "flight-landing"

    /// Notifications only work when running as a proper app with a bundle identifier.
    private static var notificationCenter: UNUserNotificationCenter? {
        guard Bundle.main.bundleIdentifier != nil,
              Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return UNUserNotificationCenter.current()
    }

    private static var askedPermission = false

    private static func requestNotificationPermission() {
        guard !askedPermission else { return }
        askedPermission = true
        notificationCenter?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func cancelNotification() {
        Self.notificationCenter?.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }

    private func rescheduleNotification() {
        cancelNotification()
        guard isRunning else { return }
        tick()
        let seconds = remainingSeconds
        guard seconds > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Arrived in \(destination.place)"
        content.body = "Your \(plane.name) from \(origin.code) has arrived at the gate at \(destination.code)."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        Self.notificationCenter?.add(
            UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger)
        )
    }
}

// MARK: Formatting

enum Format {
    static func hoursMinutes(_ hours: Double) -> String {
        let totalMinutes = Int((hours * 60).rounded())
        return "\(totalMinutes / 60)h \(totalMinutes % 60)m"
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let s = Int(seconds.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, sec)
            : String(format: "%02d:%02d", m, sec)
    }

    static func altitude(_ metres: Double) -> String {
        let feet = Int((metres * 3.28084 / 100).rounded()) * 100
        return feet <= 0 ? "On the ground" : "\(feet.formatted()) ft"
    }

    static func distance(_ km: Double) -> String {
        let n = NumberFormatter()
        n.numberStyle = .decimal
        n.maximumFractionDigits = 0
        let kmText = n.string(from: NSNumber(value: km)) ?? "\(Int(km))"
        let miText = n.string(from: NSNumber(value: km * 0.621371)) ?? ""
        return "\(kmText) km · \(miText) mi"
    }
}
