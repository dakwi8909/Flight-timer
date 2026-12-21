import SwiftUI
import CoreLocation
import Observation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

@Observable
final class FlightModel {
    /// Taxi, takeoff, climb, descent and landing, added on top of cruise time.
    static let groundAndClimbHours = 0.5

    var origin: Airport { didSet { resetFlight() } }
    var destination: Airport { didSet { resetFlight() } }
    /// Changing the plane mid-flight keeps the plane where it is and recomputes the time left.
    var plane: Plane { didSet { rescheduleNotification() } }

    private(set) var progress: Double = 0
    private(set) var isRunning = false
    private(set) var hasLanded = false
    private var lastTick: Date?

    init() {
        origin = Airport.jfk
        destination = Airport.lhr
        plane = Plane.all.first { $0.name == "Boeing 787-9" }!
    }

    // MARK: Derived values

    var isValidRoute: Bool { origin != destination }

    var distanceKm: Double { Geo.distanceKm(origin.coordinate, destination.coordinate) }

    /// Total gate-to-gate flight time in hours for the current plane.
    var flightHours: Double {
        guard isValidRoute else { return 0 }
        return distanceKm / plane.cruiseKmh + Self.groundAndClimbHours
    }

    var flightSeconds: Double { flightHours * 3600 }

    /// Seconds until landing. The timer always runs in real time.
    var remainingSeconds: Double { max(0, (1 - progress) * flightSeconds) }

    var isBeyondRange: Bool { distanceKm > plane.rangeKm }

    var planeCoordinate: CLLocationCoordinate2D {
        Geo.intermediate(origin.coordinate, destination.coordinate, fraction: progress)
    }

    /// Compass heading of the plane along the great circle.
    var planeHeading: Double {
        if progress < 0.999 {
            return Geo.bearing(planeCoordinate, destination.coordinate)
        }
        // Right at the destination, use the heading we arrived on.
        let justBefore = Geo.intermediate(origin.coordinate, destination.coordinate, fraction: 0.995)
        return Geo.bearing(justBefore, destination.coordinate)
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
        progress = 0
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
        let dt = now.timeIntervalSince(last)
        progress = min(1, progress + dt / total)
        if progress >= 1 { land() }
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
        content.title = "Landed in \(destination.place)"
        content.body = "Your \(plane.name) from \(origin.code) has arrived at \(destination.code)."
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

    static func distance(_ km: Double) -> String {
        let n = NumberFormatter()
        n.numberStyle = .decimal
        n.maximumFractionDigits = 0
        let kmText = n.string(from: NSNumber(value: km)) ?? "\(Int(km))"
        let miText = n.string(from: NSNumber(value: km * 0.621371)) ?? ""
        return "\(kmText) km · \(miText) mi"
    }
}
