import CoreLocation

/// Great-circle math on a spherical Earth.
enum Geo {
    static let earthRadiusKm = 6371.0

    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Central angle between two points, in radians (haversine).
    static func angularDistance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let φ1 = rad(a.latitude), φ2 = rad(b.latitude)
        let dφ = φ2 - φ1
        let dλ = rad(b.longitude - a.longitude)
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * atan2(sqrt(h), sqrt(max(0, 1 - h)))
    }

    static func distanceKm(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        angularDistance(a, b) * earthRadiusKm
    }

    /// Point a given fraction (0...1) of the way along the great circle from a to b.
    static func intermediate(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, fraction f: Double) -> CLLocationCoordinate2D {
        let δ = angularDistance(a, b)
        guard δ > 1e-9 else { return a }
        let f = min(max(f, 0), 1)
        let φ1 = rad(a.latitude), λ1 = rad(a.longitude)
        let φ2 = rad(b.latitude), λ2 = rad(b.longitude)
        let A = sin((1 - f) * δ) / sin(δ)
        let B = sin(f * δ) / sin(δ)
        let x = A * cos(φ1) * cos(λ1) + B * cos(φ2) * cos(λ2)
        let y = A * cos(φ1) * sin(λ1) + B * cos(φ2) * sin(λ2)
        let z = A * sin(φ1) + B * sin(φ2)
        let φ = atan2(z, sqrt(x * x + y * y))
        let λ = atan2(y, x)
        return CLLocationCoordinate2D(latitude: deg(φ), longitude: deg(λ))
    }

    /// Initial compass bearing from a to b, in degrees (0 = north, 90 = east).
    static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let φ1 = rad(a.latitude), φ2 = rad(b.latitude)
        let dλ = rad(b.longitude - a.longitude)
        let y = sin(dλ) * cos(φ2)
        let x = cos(φ1) * sin(φ2) - sin(φ1) * cos(φ2) * cos(dλ)
        return (deg(atan2(y, x)) + 360).truncatingRemainder(dividingBy: 360)
    }
}
