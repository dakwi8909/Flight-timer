import Foundation

/// A booked flight: everything printed on the boarding pass.
/// Shared by the boarding pass, the focus session, the cabin announcements and the logbook.
struct Booking: Identifiable, Codable, Equatable {
    var id = UUID()
    /// e.g. "FT 482".
    var flightNumber: String
    var passengerName: String
    /// e.g. "14A". Empty until a seat is chosen.
    var seat: String
    /// e.g. "B12".
    var gate: String
    /// e.g. "2".
    var boardingGroup: String

    var originIdent: String
    var originCode: String
    var originCity: String
    var destinationIdent: String
    var destinationCode: String
    var destinationCity: String

    var planeName: String
    /// Planned gate-to-gate time in seconds.
    var plannedSeconds: Double
    /// Great-circle distance in km.
    var distanceKm: Double
    /// When the flight leaves (the moment you tap Board).
    var departure: Date

    var arrival: Date { departure.addingTimeInterval(plannedSeconds) }

    /// Makes a booking for the route and plane currently chosen in the model.
    static func draft(origin: Airport, destination: Airport, plane: Plane,
                      plannedSeconds: Double, passengerName: String) -> Booking {
        let number = Int.random(in: 100...999)
        let gateLetter = ["A", "B", "C", "D", "E"].randomElement() ?? "A"
        return Booking(
            flightNumber: "FT \(number)",
            passengerName: passengerName.trimmingCharacters(in: .whitespaces).isEmpty ? "Passenger" : passengerName,
            seat: "",
            gate: "\(gateLetter)\(Int.random(in: 1...40))",
            boardingGroup: "\(Int.random(in: 1...5))",
            originIdent: origin.ident, originCode: origin.code, originCity: origin.place,
            destinationIdent: destination.ident, destinationCode: destination.code, destinationCity: destination.place,
            planeName: plane.name,
            plannedSeconds: plannedSeconds,
            distanceKm: Geo.distanceKm(origin.coordinate, destination.coordinate),
            departure: Date())
    }
}

/// One finished (or abandoned) flight in the logbook.
struct LogEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var booking: Booking
    var startedAt: Date
    var endedAt: Date
    /// Seconds actually flown (focused).
    var flownSeconds: Double
    /// True if the plane reached the gate; false if the flight was ended early.
    var completed: Bool
    /// How many times the app was left during the flight.
    var distractions: Int
}

/// Settings shared across the app (stored with @AppStorage using these keys).
enum SettingsKey {
    static let passengerName = "passengerName"
    static let cabinSound = "cabinSoundOn"
    static let announcements = "announcementsOn"
    static let keepScreenAwake = "keepScreenAwake"
    static let blockApps = "blockAppsOn"
}
