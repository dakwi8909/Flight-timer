import CoreLocation

/// The actual track the plane follows, gate to gate:
/// taxi to the runway, take off along it, climb straight out, turn towards the
/// destination, fly the great circle, turn onto a long final lined up with the
/// landing runway, touch down at the threshold, roll out, and taxi in.
struct FlightPath {
    let points: [CLLocationCoordinate2D]
    /// Distance (km) from the start to each point.
    let cumulative: [Double]
    var lengthKm: Double { cumulative.last ?? 0 }
    /// Distance of the taxi before the takeoff run and after the landing run.
    let taxiOutKm: Double
    let taxiInKm: Double
    let departureRunway: String?
    let arrivalRunway: String?
    /// Runway lengths in km, 0 if we don't know them.
    let departureRunwayKm: Double
    let arrivalRunwayKm: Double
    /// Where each runway starts and the way it points, in compass degrees.
    let departureThreshold: CLLocationCoordinate2D
    let departureHeading: Double
    let arrivalThreshold: CLLocationCoordinate2D
    let arrivalHeading: Double

    init(from origin: Airport, to destination: Airport, plane: Plane) {
        let perf = plane.performance
        let small = plane.cruiseKmh < 600
        // Short hops get a shorter straight climb-out, final approach and tighter turns.
        let direct = Geo.distanceKm(origin.coordinate, destination.coordinate)
        let climbOutKm = min(small ? 1.5 : 4.0, max(0.5, direct * 0.15))  // straight ahead after lift-off
        let finalKm = min(small ? 3.0 : 12.0, max(1.5, direct * 0.25))    // length of the final approach
        let turnRadiusKm = min(small ? 0.6 : 3.0, max(0.3, direct * 0.08))

        let course = Geo.bearing(origin.coordinate, destination.coordinate)
        let arrivalCourse = (Geo.bearing(destination.coordinate, origin.coordinate) + 180)
            .truncatingRemainder(dividingBy: 360)

        // Departure runway (or a made-up one lined up with the course if we don't know the runways).
        let dep = origin.bestRunway(forCourse: course)
        let depThreshold = dep?.threshold ?? origin.coordinate
        let depHeading = dep?.heading ?? course
        let gateOut = FlightPath.gate(near: origin.coordinate, runwayPoint: depThreshold, runwayHeading: depHeading)

        // Arrival runway.
        let arr = destination.bestRunway(forCourse: arrivalCourse)
        let arrThreshold = arr?.threshold ?? destination.coordinate
        let arrHeading = arr?.heading ?? arrivalCourse
        let rollOutEnd = Geo.destination(from: arrThreshold, bearing: arrHeading, km: perf.landingRollKm)
        let gateIn = FlightPath.gate(near: destination.coordinate, runwayPoint: rollOutEnd, runwayHeading: arrHeading)

        // Airborne part: straight out along the runway, then to the start of the final approach.
        let climbOut = Geo.destination(from: depThreshold, bearing: depHeading,
                                       km: perf.takeoffRollKm + climbOutKm)
        let finalFix = Geo.destination(from: arrThreshold, bearing: arrHeading + 180, km: finalKm)

        // Departure turn: from the climb-out, turn at a steady rate until pointing where we're going.
        // Arrival turn: worked out backwards from the final approach so we end up lined up
        // with the runway. A few rounds make the two turns point at each other.
        var departureTurn: [CLLocationCoordinate2D] = []
        var arrivalTurn: [CLLocationCoordinate2D] = []
        var departureTarget = finalFix, arrivalTarget = climbOut
        for _ in 0..<3 {
            departureTurn = FlightPath.turn(from: climbOut, heading: depHeading,
                                            toward: departureTarget, radiusKm: turnRadiusKm)
            arrivalTurn = FlightPath.turn(from: finalFix, heading: arrHeading + 180,
                                          toward: arrivalTarget, radiusKm: turnRadiusKm).reversed()
            departureTarget = arrivalTurn.first ?? finalFix
            arrivalTarget = departureTurn.last ?? climbOut
        }

        // Cruise along the great circle between the two turns.
        let cruiseStart = departureTurn.last ?? climbOut
        let cruiseEnd = arrivalTurn.first ?? finalFix
        var cruise: [CLLocationCoordinate2D] = []
        let steps = min(200, max(1, Int(Geo.distanceKm(cruiseStart, cruiseEnd) / 50)))
        for i in 1..<max(steps, 1) {
            cruise.append(Geo.intermediate(cruiseStart, cruiseEnd, fraction: Double(i) / Double(steps)))
        }

        var pts: [CLLocationCoordinate2D] = [gateOut, depThreshold, climbOut]
        pts += departureTurn
        pts += cruise
        pts += arrivalTurn
        pts += [finalFix, arrThreshold, rollOutEnd, gateIn]

        // Drop points that are on top of each other.
        var cleaned: [CLLocationCoordinate2D] = []
        for p in pts {
            if let last = cleaned.last, Geo.distanceKm(last, p) < 0.001 { continue }
            cleaned.append(p)
        }
        var cum: [Double] = [0]
        for i in 1..<max(1, cleaned.count) {
            cum.append(cum[i - 1] + Geo.distanceKm(cleaned[i - 1], cleaned[i]))
        }

        points = cleaned
        cumulative = cum
        taxiOutKm = Geo.distanceKm(gateOut, depThreshold)
        taxiInKm = Geo.distanceKm(rollOutEnd, gateIn)
        departureRunway = dep?.ident
        arrivalRunway = arr?.ident
        departureRunwayKm = dep?.lengthKm ?? 0
        arrivalRunwayKm = arr?.lengthKm ?? 0
        departureThreshold = depThreshold
        departureHeading = depHeading
        arrivalThreshold = arrThreshold
        arrivalHeading = arrHeading
    }

    /// Where the plane waits before taxiing: the airport's reference point, but no
    /// more than 400 m from the runway so a 30-second taxi stays believable.
    private static func gate(near airport: CLLocationCoordinate2D, runwayPoint: CLLocationCoordinate2D,
                             runwayHeading: Double) -> CLLocationCoordinate2D {
        let d = Geo.distanceKm(airport, runwayPoint)
        if d < 0.05 {
            // No useful reference point: wait beside the runway.
            return Geo.destination(from: runwayPoint, bearing: runwayHeading + 90, km: 0.25)
        }
        if d <= 0.4 { return airport }
        return Geo.intermediate(runwayPoint, airport, fraction: 0.4 / d)
    }

    /// A steady turn (constant radius) starting at `start` on `heading`, continuing until the
    /// plane points at `target`. Returns the points along the turn, or none if no turn is needed
    /// or the target is too close to turn towards.
    private static func turn(from start: CLLocationCoordinate2D, heading: Double,
                             toward target: CLLocationCoordinate2D, radiusKm r: Double) -> [CLLocationCoordinate2D] {
        let t = Geo.toLocal(target, around: start)       // x east, y north, km
        var x = 0.0, y = 0.0
        var θ = heading * .pi / 180
        let step = 3.0 * .pi / 180
        // Turn left if the target is to the left of the nose.
        let cross = sin(θ) * t.y - cos(θ) * t.x
        let direction = cross > 0 ? -1.0 : 1.0
        var result: [CLLocationCoordinate2D] = []
        for _ in 0..<120 {
            let toTarget = atan2(t.x - x, t.y - y)
            if abs(remainder(toTarget - θ, 2 * .pi)) <= step { return result }
            let mid = θ + direction * step / 2
            x += r * step * sin(mid)
            y += r * step * cos(mid)
            θ += direction * step
            result.append(Geo.fromLocal(x, y, around: start))
        }
        return [] // target inside the turn circle: fly straight at it instead
    }

    /// Index of the segment containing a distance along the path.
    private func segmentIndex(atKm d: Double) -> Int {
        var lo = 0, hi = cumulative.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= d { lo = mid } else { hi = mid }
        }
        return lo
    }

    func coordinate(atKm d: Double) -> CLLocationCoordinate2D {
        guard points.count > 1 else { return points.first ?? CLLocationCoordinate2D() }
        let d = min(max(d, 0), lengthKm)
        let i = segmentIndex(atKm: d)
        let segLen = cumulative[i + 1] - cumulative[i]
        let f = segLen > 0 ? (d - cumulative[i]) / segLen : 0
        return Geo.intermediate(points[i], points[i + 1], fraction: f)
    }

    /// Direction of travel at a distance along the path.
    func heading(atKm d: Double) -> Double {
        let step = 0.02
        let a = max(0, min(d - step, lengthKm - 2 * step))
        let b = min(lengthKm, a + 2 * step)
        return Geo.bearing(coordinate(atKm: a), coordinate(atKm: b))
    }

    /// The part already travelled, for drawing.
    func points(upToKm d: Double) -> [CLLocationCoordinate2D] {
        guard points.count > 1, d > 0 else { return [] }
        let i = segmentIndex(atKm: min(d, lengthKm))
        return Array(points[0...i]) + [coordinate(atKm: d)]
    }
}

extension Performance {
    /// Distance from brake release to lift-off (accelerating from standstill).
    var takeoffRollKm: Double { takeoffKmh / 3600 / 2 * takeoffRollSeconds }
    /// Distance from touchdown to stopping.
    var landingRollKm: Double { approachKmh / 3600 / 2 * landingRollSeconds }
}
