import SwiftUI
import CoreLocation
import Observation

// MARK: - Airports

struct Airport: Identifiable, Hashable {
    enum Size: String, CaseIterable, Identifiable {
        case large = "L", medium = "M", small = "S"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .large: "Large"
            case .medium: "Medium"
            case .small: "Small"
            }
        }
        var color: Color {
            switch self {
            case .large: Color(red: 0.13, green: 0.23, blue: 0.38)
            case .medium: Color(red: 0.18, green: 0.36, blue: 0.28)
            case .small: Color(red: 0.55, green: 0.40, blue: 0.20)
            }
        }
    }

    /// Unique identifier (ICAO code or local ident).
    let ident: String
    /// Code shown to people: IATA if it has one, otherwise ICAO/local code.
    let code: String
    let name: String
    let city: String
    /// ISO country code, e.g. "US".
    let country: String
    let size: Size
    let latitude: Double
    let longitude: Double
    /// Lower-cased text used for searching.
    let searchKey: String
    let runways: [Runway]

    var id: String { ident }
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    var place: String { city.isEmpty ? name : city }
    var countryName: String { Airport.countryName(country) }

    static func == (a: Airport, b: Airport) -> Bool { a.ident == b.ident }
    func hash(into h: inout Hasher) { h.combine(ident) }

    init(ident: String, code: String, name: String, city: String, country: String,
         size: Size, latitude: Double, longitude: Double, runways: [Runway] = []) {
        self.ident = ident
        self.code = code
        self.name = name
        self.city = city
        self.country = country
        self.size = size
        self.latitude = latitude
        self.longitude = longitude
        self.runways = runways
        self.searchKey = Airport.fold("\(code) \(ident) \(name) \(city) \(country) \(Airport.countryName(country))")
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static let english = Locale(identifier: "en_US")
    static func countryName(_ code: String) -> String {
        english.localizedString(forRegionCode: code) ?? code
    }

    // Starting route, available before the full list has loaded.
    static let jfk = Airport(ident: "KJFK", code: "JFK", name: "John F. Kennedy International Airport",
                             city: "New York", country: "US", size: .large,
                             latitude: 40.63945, longitude: -73.77932)
    static let lhr = Airport(ident: "EGLL", code: "LHR", name: "London Heathrow Airport",
                             city: "London", country: "GB", size: .large,
                             latitude: 51.47075, longitude: -0.45991)
}

/// Every airport in the world (large, medium and small), from OurAirports' public-domain data.
@MainActor
@Observable
final class AirportStore {
    private(set) var airports: [Airport] = []
    private(set) var isLoaded = false
    private(set) var loadFailed = false

    func load() async {
        guard !isLoaded else { return }
        let loaded = await Task.detached(priority: .userInitiated) { AirportStore.readBundledFile() }.value
        // If the file can't be found, still offer the starting airports rather than nothing.
        airports = loaded.isEmpty ? [Airport.jfk, Airport.lhr] : loaded
        loadFailed = loaded.isEmpty
        isLoaded = true
    }

    /// Finds airports.tsv without using `Bundle.module`, which stops the app
    /// if Swift Playgrounds put the resource somewhere it doesn't expect.
    nonisolated private static func airportsFileURL() -> URL? {
        let name = "airports", ext = "tsv"
        if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Resources") { return url }
        // Resource bundles that Swift packages place inside the app.
        let nested = Bundle.main.urls(forResourcesWithExtension: "bundle", subdirectory: nil) ?? []
        for bundleURL in nested {
            if let bundle = Bundle(url: bundleURL),
               let url = bundle.url(forResource: name, withExtension: ext)
                   ?? bundle.url(forResource: name, withExtension: ext, subdirectory: "Resources") {
                return url
            }
        }
        for bundle in Bundle.allBundles + Bundle.allFrameworks {
            if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        }
        // Last resort: search the app folder.
        if let walker = FileManager.default.enumerator(at: Bundle.main.bundleURL, includingPropertiesForKeys: nil) {
            for case let url as URL in walker where url.lastPathComponent == "\(name).\(ext)" {
                return url
            }
        }
        return nil
    }

    nonisolated private static func readBundledFile() -> [Airport] {
        guard let url = airportsFileURL(),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var result: [Airport] = []
        result.reserveCapacity(50_000)
        for line in text.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count >= 8,
                  let size = Airport.Size(rawValue: String(f[0])),
                  let lat = Double(f[6]), let lon = Double(f[7]) else { continue }
            result.append(Airport(ident: String(f[2]), code: String(f[1]), name: String(f[3]),
                                  city: String(f[4]), country: String(f[5]), size: size,
                                  latitude: lat, longitude: lon,
                                  runways: f.count > 8 ? Runway.parseList(f[8]) : []))
        }
        return result // already sorted: large, then medium, then small; by name
    }

    func airport(ident: String) -> Airport? {
        airports.first { $0.ident == ident }
    }

    /// Exact code matches first, then anything whose name, city, country or code contains the text.
    func search(_ query: String, size: Airport.Size?, limit: Int = 200) -> [Airport] {
        let q = Airport.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        var exact: [Airport] = []
        var partial: [Airport] = []
        for airport in airports {
            if let size, airport.size != size { continue }
            if q.isEmpty {
                partial.append(airport)
                if partial.count >= limit { break }
                continue
            }
            if Airport.fold(airport.code) == q || Airport.fold(airport.ident) == q {
                exact.append(airport)
            } else if partial.count < limit, airport.searchKey.contains(q) {
                partial.append(airport)
            }
        }
        return Array((exact + partial).prefix(limit))
    }

    func count(size: Airport.Size?) -> Int {
        guard let size else { return airports.count }
        return airports.reduce(0) { $0 + ($1.size == size ? 1 : 0) }
    }
}

// MARK: - Runways

struct Runway: Hashable {
    let lengthM: Double
    /// Threshold at the "A" end; taking off from A heads towards B.
    let latA, lonA, latB, lonB: Double
    let identA, identB: String

    var a: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latA, longitude: lonA) }
    var b: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latB, longitude: lonB) }

    /// The runway used in one direction: start at `threshold`, roll towards `end`.
    struct Direction {
        let ident: String
        let threshold: CLLocationCoordinate2D
        let end: CLLocationCoordinate2D
        let heading: Double
        let lengthKm: Double
    }

    var directions: [Direction] {
        let km = max(lengthM / 1000, Geo.distanceKm(a, b))
        return [
            Direction(ident: identA, threshold: a, end: b, heading: Geo.bearing(a, b), lengthKm: km),
            Direction(ident: identB, threshold: b, end: a, heading: Geo.bearing(b, a), lengthKm: km),
        ]
    }

    /// Parses "lengthM,latA,lonA,latB,lonB,identA,identB;..." from airports.tsv.
    static func parseList(_ text: Substring) -> [Runway] {
        guard !text.isEmpty else { return [] }
        return text.split(separator: ";").compactMap { item in
            let f = item.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count == 7, let len = Double(f[0]),
                  let la = Double(f[1]), let lo = Double(f[2]),
                  let lb = Double(f[3]), let lob = Double(f[4]) else { return nil }
            return Runway(lengthM: len, latA: la, lonA: lo, latB: lb, lonB: lob,
                          identA: String(f[5]), identB: String(f[6]))
        }
    }
}

extension Airport {
    /// Picks the runway and direction that best line up with a course,
    /// preferring the longer runways (like real airliners do).
    func bestRunway(forCourse course: Double) -> Runway.Direction? {
        guard let longest = runways.map(\.lengthM).max() else { return nil }
        let usable = runways.filter { $0.lengthM >= longest * 0.6 }
        return usable.flatMap(\.directions).min {
            Geo.angleBetween($0.heading, course) < Geo.angleBetween($1.heading, course)
        }
    }
}

// MARK: - Planes

struct Plane: Identifiable, Hashable {
    let name: String
    let kind: String
    /// Typical cruise speed in km/h.
    let cruiseKmh: Double
    /// Typical maximum range in km.
    let rangeKm: Double
    let seats: Int
    /// Real length in metres, used to size the plane on the map.
    let lengthM: Double
    let tint: Color
    /// Top-down shape of the real aircraft.
    let shape: AircraftShapeSpec
    /// Takeoff, climb, descent and landing numbers.
    let performance: Performance

    var id: String { name }

    static func == (a: Plane, b: Plane) -> Bool { a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(name) }

    static let all: [Plane] = [
        Plane(name: "Cessna 172", kind: "Light aircraft", cruiseKmh: 226, rangeKm: 1_289, seats: 4,
              lengthM: 8.3, tint: Color(red: 0.85, green: 0.20, blue: 0.16), shape: .cessna172,  // signal red
              performance: Performance(takeoffKmh: 100, approachKmh: 120, takeoffRollSeconds: 15, landingRollSeconds: 12,
                                       climbMinutes: 12, descentMinutes: 10, cruiseAltitudeM: 2_600)),
        Plane(name: "Pilatus PC-12", kind: "Turboprop", cruiseKmh: 528, rangeKm: 3_417, seats: 9,
              lengthM: 14.4, tint: Color(red: 0.02, green: 0.45, blue: 0.50), shape: .pc12,  // teal
              performance: Performance(takeoffKmh: 160, approachKmh: 180, takeoffRollSeconds: 20, landingRollSeconds: 15,
                                       climbMinutes: 25, descentMinutes: 20, cruiseAltitudeM: 9_000)),
        Plane(name: "ATR 72", kind: "Regional turboprop", cruiseKmh: 510, rangeKm: 1_528, seats: 72,
              lengthM: 27.2, tint: Color(red: 0.10, green: 0.55, blue: 0.36), shape: .atr72,  // emerald
              performance: Performance(takeoffKmh: 210, approachKmh: 210, takeoffRollSeconds: 30, landingRollSeconds: 20,
                                       climbMinutes: 18, descentMinutes: 18, cruiseAltitudeM: 7_000)),
        Plane(name: "Learjet 75", kind: "Business jet", cruiseKmh: 861, rangeKm: 3_778, seats: 9,
              lengthM: 17.7, tint: Color(red: 0.13, green: 0.15, blue: 0.22), shape: .learjet75,  // graphite
              performance: Performance(takeoffKmh: 230, approachKmh: 230, takeoffRollSeconds: 25, landingRollSeconds: 20,
                                       climbMinutes: 20, descentMinutes: 20, cruiseAltitudeM: 13_700)),
        Plane(name: "Boeing 737 MAX 8", kind: "Narrow-body jet", cruiseKmh: 839, rangeKm: 6_570, seats: 178,
              lengthM: 39.5, tint: Color(red: 0.05, green: 0.22, blue: 0.55), shape: .b737,  // royal blue
              performance: Performance(takeoffKmh: 270, approachKmh: 260, takeoffRollSeconds: 35, landingRollSeconds: 25,
                                       climbMinutes: 20, descentMinutes: 25, cruiseAltitudeM: 11_000)),
        Plane(name: "Airbus A320neo", kind: "Narrow-body jet", cruiseKmh: 833, rangeKm: 6_300, seats: 180,
              lengthM: 37.6, tint: Color(red: 0.10, green: 0.50, blue: 0.82), shape: .a320,  // sky blue
              performance: Performance(takeoffKmh: 270, approachKmh: 255, takeoffRollSeconds: 35, landingRollSeconds: 25,
                                       climbMinutes: 20, descentMinutes: 25, cruiseAltitudeM: 11_000)),
        Plane(name: "Boeing 787-9", kind: "Wide-body jet", cruiseKmh: 903, rangeKm: 14_140, seats: 290,
              lengthM: 62.8, tint: Color(red: 0.33, green: 0.18, blue: 0.58), shape: .b787,  // violet
              performance: Performance(takeoffKmh: 290, approachKmh: 270, takeoffRollSeconds: 40, landingRollSeconds: 30,
                                       climbMinutes: 25, descentMinutes: 28, cruiseAltitudeM: 12_000)),
        Plane(name: "Airbus A350-900", kind: "Wide-body jet", cruiseKmh: 903, rangeKm: 15_000, seats: 315,
              lengthM: 66.8, tint: Color(red: 0.86, green: 0.30, blue: 0.42), shape: .a350,  // coral
              performance: Performance(takeoffKmh: 290, approachKmh: 265, takeoffRollSeconds: 40, landingRollSeconds: 30,
                                       climbMinutes: 25, descentMinutes: 28, cruiseAltitudeM: 12_000)),
        Plane(name: "Boeing 747-8", kind: "Jumbo jet", cruiseKmh: 917, rangeKm: 14_320, seats: 410,
              lengthM: 76.3, tint: Color(red: 0.96, green: 0.62, blue: 0.05), shape: .b747,  // amber
              performance: Performance(takeoffKmh: 300, approachKmh: 285, takeoffRollSeconds: 50, landingRollSeconds: 35,
                                       climbMinutes: 25, descentMinutes: 28, cruiseAltitudeM: 11_000)),
        Plane(name: "Airbus A380", kind: "Double-decker jet", cruiseKmh: 903, rangeKm: 15_200, seats: 555,
              lengthM: 72.7, tint: Color(red: 0.68, green: 0.07, blue: 0.14), shape: .a380,  // crimson
              performance: Performance(takeoffKmh: 280, approachKmh: 260, takeoffRollSeconds: 50, landingRollSeconds: 35,
                                       climbMinutes: 30, descentMinutes: 30, cruiseAltitudeM: 12_000)),
        Plane(name: "Concorde", kind: "Supersonic jet", cruiseKmh: 2_179, rangeKm: 7_222, seats: 100,
              lengthM: 61.7, tint: Color(red: 0.08, green: 0.28, blue: 0.52), shape: .concorde,  // steel blue
              performance: Performance(takeoffKmh: 400, approachKmh: 300, takeoffRollSeconds: 35, landingRollSeconds: 30,
                                       climbMinutes: 40, descentMinutes: 35, cruiseAltitudeM: 18_000)),
    ]
}
