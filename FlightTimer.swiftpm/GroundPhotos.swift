import MapKit
import SceneKit
import UIKit

/// One square satellite picture, north up, and how it lies on the ground.
final class GroundPhoto {
    let image: UIImage
    /// Metres from the middle of the place asked for to the picture's edges.
    let west: Double, east: Double, north: Double, south: Double

    init(image: UIImage, west: Double, east: Double, north: Double, south: Double) {
        self.image = image
        self.west = west
        self.east = east
        self.north = north
        self.south = south
    }
}

/// Real Apple Maps satellite pictures laid on the ground of the 3D view: the actual airport,
/// and the land the plane is crossing. The painted countryside stays underneath, so without a
/// connection (or before a picture has arrived) nothing is missing.
@MainActor
final class GroundPhotos {
    /// Pictures of airports are kept, so opening the 3D view again doesn't fetch them again.
    private static let cache: NSCache<NSString, GroundPhoto> = {
        let cache = NSCache<NSString, GroundPhoto>()
        cache.countLimit = 3
        return cache
    }()

    /// One layer of the land under the route: a wide coarse one and a sharper one on top.
    private final class Layer {
        let side: Double
        let order: Int
        var node: SCNNode?
        var center: CLLocationCoordinate2D?
        var isLoading = false
        var retryAt = 0.0
        var failures = 0

        init(side: Double, order: Int) {
            self.side = side
            self.order = order
        }
    }

    private let world: SCNNode
    private weak var view: SCNView?
    private let wide = Layer(side: 160_000, order: -118)
    private let sharp = Layer(side: 56_000, order: -116)
    private let detailed: Bool
    private var isStopped = false

    init(world: SCNNode, view: SCNView, detailed: Bool) {
        self.detailed = detailed
        self.world = world
        self.view = view
    }

    func stop() { isStopped = true }

    // MARK: The land under the route

    /// Call every frame. `place` is right under the plane, `heading` is the way the scene faces.
    func update(place: CLLocationCoordinate2D, heading: Double, height: Double, clock: Double, longFlight: Bool) {
        refresh(wide, place: place, heading: heading, clock: clock)
        // On long flights the wide pictures do, to save data.
        if detailed && height > 600 && !(longFlight && height > 6_000) {
            refresh(sharp, place: place, heading: heading, clock: clock)
        }
        for layer in [wide, sharp] {
            guard let node = layer.node, let center = layer.center else { continue }
            Self.put(node, at: center, facing: 0, seenFrom: place, heading: heading)
        }
    }

    /// Moves a node that belongs at `spot`, with its -z axis towards the compass bearing
    /// `facing`, to where it is seen from `place` looking along `heading`.
    static func put(_ node: SCNNode, at spot: CLLocationCoordinate2D, facing: Double,
                    seenFrom place: CLLocationCoordinate2D, heading: Double) {
        let local = Geo.toLocal(spot, around: place)
        let h: Double = heading * Double.pi / 180
        let east: Double = local.x * 1000, north: Double = local.y * 1000
        let right: Double = east * cos(h) - north * sin(h)
        let ahead: Double = east * sin(h) + north * cos(h)
        node.position = SCNVector3(Float(right), 0, Float(-ahead))
        node.eulerAngles.y = Float((heading - facing) * Double.pi / 180)
    }

    private func refresh(_ layer: Layer, place: CLLocationCoordinate2D, heading: Double, clock: Double) {
        guard !layer.isLoading, clock >= layer.retryAt else { return }
        if let center = layer.center, layer.node != nil,
           Geo.distanceKm(center, place) * 1000 < layer.side * 0.22 { return }
        layer.isLoading = true
        // Centred a little ahead, so the picture lasts longer.
        let target = Geo.destination(from: place, bearing: heading, km: layer.side * 0.18 / 1000)
        Task { @MainActor [weak self] in
            let found = await Self.fetch(target, side: layer.side, keep: false)
            guard let self, !self.isStopped else { return }
            guard let photo = found else {
                layer.isLoading = false
                layer.failures += 1
                layer.retryAt = clock + (layer.failures < 4 ? 8 : 90)
                return
            }
            layer.failures = 0
            let node = Self.node(for: photo, order: layer.order)
            self.whenReady(node) { [weak self] in
                layer.isLoading = false
                guard let self, !self.isStopped else { return }
                layer.node?.removeFromParentNode()
                layer.node = node
                layer.center = target
                self.world.addChildNode(node)
            }
        }
    }

    // MARK: The airport

    /// Lays pictures of the real airport under a runway built by `FlightWorld.makeAirport`.
    /// The runway starts at `threshold` and runs towards `heading`; `busy` is how far along
    /// it the taxiing happens, where the sharpest picture goes.
    func dress(_ airport: SCNNode, threshold: CLLocationCoordinate2D, heading: Double, length: Double, busy: Double) {
        let views: [(side: Double, along: Double, order: Int)] = [
            (26_000, length / 2, -114), (6_000, length / 2, -112), (1_800, busy, -110),
        ]
        for look in views {
            let spot = Geo.destination(from: threshold, bearing: heading, km: look.along / 1000)
            Task { @MainActor [weak self, weak airport] in
                var found: GroundPhoto?
                for attempt in 0..<4 {
                    if attempt > 0 { try? await Task.sleep(for: .seconds(8)) }
                    guard let self, !self.isStopped, airport != nil else { return }
                    found = await Self.fetch(spot, side: look.side, keep: true)
                    if found != nil { break }
                }
                guard let photo = found, let self, !self.isStopped else { return }
                let node = Self.node(for: photo, order: look.order)
                node.position = SCNVector3(0, 0, Float(-look.along))
                node.eulerAngles.y = Float(heading * Double.pi / 180)
                self.whenReady(node) {
                    guard let airport else { return }
                    airport.addChildNode(node)
                    // The made-up grass and trees make way for the real thing.
                    if look.side == 6_000 { FlightWorld.usePhotoGround(airport) }
                }
            }
        }
    }

    /// Fetches the departure airport early, while the ticket is on screen.
    static func prefetch(_ path: FlightPath, busy: Double) {
        let length = path.departureRunwayKm * 1000
        guard length > 0 else { return }
        for (side, along) in [(26_000.0, length / 2), (6_000.0, length / 2), (1_800.0, busy)] {
            let spot = Geo.destination(from: path.departureThreshold, bearing: path.departureHeading, km: along / 1000)
            Task { @MainActor in _ = await fetch(spot, side: side, keep: true) }
        }
    }

    // MARK: Pictures

    private static func fetch(_ center: CLLocationCoordinate2D, side: Double, keep: Bool) async -> GroundPhoto? {
        guard abs(center.latitude) < 78 else { return nil }
        let key = String(format: "%.4f %.4f %.0f", center.latitude, center.longitude, side) as NSString
        if keep, let known = cache.object(forKey: key) { return known }

        let perMeter = MKMapPointsPerMeterAtLatitude(center.latitude)
        let middle = MKMapPoint(center)
        let size = side * perMeter
        let rect = MKMapRect(x: middle.x - size / 2, y: middle.y - size / 2, width: size, height: size)
        guard MKMapRect.world.contains(rect) else { return nil }

        let options = MKMapSnapshotter.Options()
        options.mapType = .satellite
        options.mapRect = rect
        options.size = CGSize(width: 1024, height: 1024)
        options.traitCollection = UITraitCollection(displayScale: 2)
        let snapshotter = MKMapSnapshotter(options: options)
        guard let shot = try? await snapshotter.start() else { return nil }

        // MapKit may show a little more than asked for, so measure where the ground really is.
        let probe = Geo.destination(from: center, bearing: 90, km: side / 4000)
        let c = shot.point(for: center), e = shot.point(for: probe)
        let pointsAcross = Double(e.x - c.x)
        guard pointsAcross > 1 else { return nil }
        let metres = side / 4 / pointsAcross
        let width = Double(shot.image.size.width), height = Double(shot.image.size.height)
        let photo = GroundPhoto(image: shot.image,
                                west: -Double(c.x) * metres, east: (width - Double(c.x)) * metres,
                                north: Double(c.y) * metres, south: -(height - Double(c.y)) * metres)
        if keep { cache.setObject(photo, forKey: key) }
        return photo
    }

    /// A flat square with north towards -z.
    private static func node(for photo: GroundPhoto, order: Int) -> SCNNode {
        let w = Float(photo.west), e = Float(photo.east)
        let n = Float(-photo.north), s = Float(-photo.south)
        let positions = [SCNVector3(w, 0, s), SCNVector3(e, 0, s), SCNVector3(e, 0, n), SCNVector3(w, 0, n)]
        let up = [SCNVector3](repeating: SCNVector3(0, 1, 0), count: 4)
        let uvs = [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 0)]
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: up),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: [Int32]([0, 1, 2, 0, 2, 3]), primitiveType: .triangles)])
        let material = Aircraft3D.pbr(diffuse: photo.image, metalness: 0, roughness: 1)
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 8
        geometry.materials = [material]
        return FlightWorld.layer(SCNNode(geometry: geometry), order)
    }

    /// Hands the picture to the graphics chip in the background, so showing it doesn't stutter.
    private func whenReady(_ node: SCNNode, _ show: @escaping @MainActor () -> Void) {
        guard let view else { return }
        view.prepare([node]) { _ in
            Task { @MainActor in show() }
        }
    }
}
