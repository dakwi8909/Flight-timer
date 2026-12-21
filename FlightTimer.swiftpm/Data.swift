import SwiftUI
import CoreLocation

struct Airport: Identifiable, Hashable {
    let code: String
    let name: String
    let city: String
    let latitude: Double
    let longitude: Double

    var id: String { code }
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static let all: [Airport] = [
        // North America
        Airport(code: "JFK", name: "John F. Kennedy Intl", city: "New York", latitude: 40.6413, longitude: -73.7781),
        Airport(code: "LAX", name: "Los Angeles Intl", city: "Los Angeles", latitude: 33.9416, longitude: -118.4085),
        Airport(code: "ORD", name: "O'Hare Intl", city: "Chicago", latitude: 41.9742, longitude: -87.9073),
        Airport(code: "ATL", name: "Hartsfield–Jackson", city: "Atlanta", latitude: 33.6407, longitude: -84.4277),
        Airport(code: "SFO", name: "San Francisco Intl", city: "San Francisco", latitude: 37.6213, longitude: -122.3790),
        Airport(code: "MIA", name: "Miami Intl", city: "Miami", latitude: 25.7959, longitude: -80.2870),
        Airport(code: "SEA", name: "Seattle–Tacoma Intl", city: "Seattle", latitude: 47.4502, longitude: -122.3088),
        Airport(code: "DFW", name: "Dallas/Fort Worth Intl", city: "Dallas", latitude: 32.8998, longitude: -97.0403),
        Airport(code: "DEN", name: "Denver Intl", city: "Denver", latitude: 39.8561, longitude: -104.6737),
        Airport(code: "BOS", name: "Logan Intl", city: "Boston", latitude: 42.3656, longitude: -71.0096),
        Airport(code: "LAS", name: "Harry Reid Intl", city: "Las Vegas", latitude: 36.0840, longitude: -115.1537),
        Airport(code: "HNL", name: "Daniel K. Inouye Intl", city: "Honolulu", latitude: 21.3245, longitude: -157.9251),
        Airport(code: "ANC", name: "Ted Stevens Anchorage", city: "Anchorage", latitude: 61.1743, longitude: -149.9963),
        Airport(code: "YYZ", name: "Toronto Pearson", city: "Toronto", latitude: 43.6777, longitude: -79.6248),
        Airport(code: "YVR", name: "Vancouver Intl", city: "Vancouver", latitude: 49.1967, longitude: -123.1815),
        Airport(code: "MEX", name: "Benito Juárez Intl", city: "Mexico City", latitude: 19.4361, longitude: -99.0719),
        // South America
        Airport(code: "GRU", name: "São Paulo/Guarulhos", city: "São Paulo", latitude: -23.4356, longitude: -46.4731),
        Airport(code: "EZE", name: "Ministro Pistarini", city: "Buenos Aires", latitude: -34.8222, longitude: -58.5358),
        // Europe
        Airport(code: "LHR", name: "Heathrow", city: "London", latitude: 51.4700, longitude: -0.4543),
        Airport(code: "CDG", name: "Charles de Gaulle", city: "Paris", latitude: 49.0097, longitude: 2.5479),
        Airport(code: "AMS", name: "Schiphol", city: "Amsterdam", latitude: 52.3105, longitude: 4.7683),
        Airport(code: "FRA", name: "Frankfurt", city: "Frankfurt", latitude: 50.0379, longitude: 8.5622),
        Airport(code: "MAD", name: "Barajas", city: "Madrid", latitude: 40.4983, longitude: -3.5676),
        Airport(code: "FCO", name: "Fiumicino", city: "Rome", latitude: 41.8003, longitude: 12.2389),
        Airport(code: "IST", name: "Istanbul", city: "Istanbul", latitude: 41.2753, longitude: 28.7519),
        Airport(code: "KEF", name: "Keflavík Intl", city: "Reykjavík", latitude: 63.9850, longitude: -22.6056),
        // Africa & Middle East
        Airport(code: "DXB", name: "Dubai Intl", city: "Dubai", latitude: 25.2532, longitude: 55.3657),
        Airport(code: "DOH", name: "Hamad Intl", city: "Doha", latitude: 25.2731, longitude: 51.6081),
        Airport(code: "CAI", name: "Cairo Intl", city: "Cairo", latitude: 30.1219, longitude: 31.4056),
        Airport(code: "JNB", name: "O. R. Tambo Intl", city: "Johannesburg", latitude: -26.1392, longitude: 28.2460),
        // Asia & Oceania
        Airport(code: "DEL", name: "Indira Gandhi Intl", city: "Delhi", latitude: 28.5562, longitude: 77.1000),
        Airport(code: "BOM", name: "Chhatrapati Shivaji", city: "Mumbai", latitude: 19.0896, longitude: 72.8656),
        Airport(code: "SIN", name: "Changi", city: "Singapore", latitude: 1.3644, longitude: 103.9915),
        Airport(code: "HKG", name: "Hong Kong Intl", city: "Hong Kong", latitude: 22.3080, longitude: 113.9185),
        Airport(code: "PEK", name: "Beijing Capital", city: "Beijing", latitude: 40.0799, longitude: 116.6031),
        Airport(code: "ICN", name: "Incheon Intl", city: "Seoul", latitude: 37.4602, longitude: 126.4407),
        Airport(code: "HND", name: "Haneda", city: "Tokyo", latitude: 35.5494, longitude: 139.7798),
        Airport(code: "SYD", name: "Kingsford Smith", city: "Sydney", latitude: -33.9399, longitude: 151.1753),
        Airport(code: "MEL", name: "Melbourne", city: "Melbourne", latitude: -37.6690, longitude: 144.8410),
        Airport(code: "AKL", name: "Auckland", city: "Auckland", latitude: -37.0082, longitude: 174.7850),
    ].sorted { $0.city < $1.city }

    static func code(_ c: String) -> Airport { all.first { $0.code == c }! }
}

struct Plane: Identifiable, Hashable {
    let name: String
    let kind: String
    /// Typical cruise speed in km/h.
    let cruiseKmh: Double
    /// Typical maximum range in km.
    let rangeKm: Double
    let seats: Int
    let tint: Color

    var id: String { name }

    static let all: [Plane] = [
        Plane(name: "Cessna 172", kind: "Light aircraft", cruiseKmh: 226, rangeKm: 1_289, seats: 4, tint: .orange),
        Plane(name: "Pilatus PC-12", kind: "Turboprop", cruiseKmh: 528, rangeKm: 3_417, seats: 9, tint: .teal),
        Plane(name: "ATR 72", kind: "Regional turboprop", cruiseKmh: 510, rangeKm: 1_528, seats: 72, tint: .mint),
        Plane(name: "Learjet 75", kind: "Business jet", cruiseKmh: 861, rangeKm: 3_778, seats: 9, tint: .indigo),
        Plane(name: "Boeing 737 MAX 8", kind: "Narrow-body jet", cruiseKmh: 839, rangeKm: 6_570, seats: 178, tint: .blue),
        Plane(name: "Airbus A320neo", kind: "Narrow-body jet", cruiseKmh: 833, rangeKm: 6_300, seats: 180, tint: .cyan),
        Plane(name: "Boeing 787-9", kind: "Wide-body jet", cruiseKmh: 903, rangeKm: 14_140, seats: 290, tint: .purple),
        Plane(name: "Airbus A350-900", kind: "Wide-body jet", cruiseKmh: 903, rangeKm: 15_000, seats: 315, tint: .pink),
        Plane(name: "Boeing 747-8", kind: "Jumbo jet", cruiseKmh: 917, rangeKm: 14_320, seats: 410, tint: .brown),
        Plane(name: "Airbus A380", kind: "Double-decker jet", cruiseKmh: 903, rangeKm: 15_200, seats: 555, tint: .red),
        Plane(name: "Concorde", kind: "Supersonic jet", cruiseKmh: 2_179, rangeKm: 7_222, seats: 100, tint: .gray),
    ]
}
