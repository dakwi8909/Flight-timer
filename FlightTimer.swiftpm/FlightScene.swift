import SwiftUI
import SceneKit
import CoreLocation
import UIKit
import QuartzCore
import simd

// MARK: - Camera angles

enum CamAngle: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case chase = "Chase"
    case gear = "Gear"
    case side = "Side"
    case front = "Front"
    case window = "Window"
    case pilot = "Pilot"
    case tower = "Tower"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .auto: "sparkles.tv"
        case .chase: "airplane"
        case .gear: "arrow.down.to.line"
        case .side: "arrow.left.and.right"
        case .front: "arrow.up.left.and.arrow.down.right"
        case .window: "rectangle.portrait"
        case .pilot: "scope"
        case .tower: "binoculars"
        }
    }
}

/// Where the camera is, relative to the plane. Lengths are in plane lengths.
private struct CamShot {
    /// Degrees round the plane: 0 = behind, 90 = off the right wing, 180 = ahead.
    var azimuth: Double
    var elevation: Double
    var distance: Double
    var target = SIMD3<Double>(0, 0.08, 0)
    var fov: Double = 42

    mutating func ease(to goal: CamShot, _ k: Double) {
        var turn = (goal.azimuth - azimuth).truncatingRemainder(dividingBy: 360)
        if turn > 180 { turn -= 360 } else if turn < -180 { turn += 360 }
        azimuth += turn * k
        elevation += (goal.elevation - elevation) * k
        distance += (goal.distance - distance) * k
        target += (goal.target - target) * k
        fov += (goal.fov - fov) * k
    }
}

// MARK: - Live 3D view of the flight

/// Shows the real flight in 3D: the runway, taxiway, lights, sky for the local time of day,
/// clouds and the plane with its gear, driven by the same timer as the map.
struct FlightSceneView: UIViewRepresentable {
    let model: FlightModel
    let angle: CamAngle
    var seat: String = ""
    var interactive = true

    func makeCoordinator() -> FlightSceneController { FlightSceneController(model: model) }

    func makeUIView(context: Context) -> SCNView {
        context.coordinator.start(interactive: interactive)
        return context.coordinator.view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.choose(angle, seat: seat)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: FlightSceneController) {
        coordinator.stop()
    }
}

@MainActor
final class FlightSceneController: NSObject {
    let view = SCNView(frame: .zero, options: nil)
    private let model: FlightModel

    private let scene = SCNScene()
    private let world = SCNNode()          // metres, scaled down to plane lengths
    private let ground = FlightWorld.makeGround()
    private let clouds = SCNNode()
    /// The small window over the map does without the sharpest pictures.
    private var detailed = true
    private lazy var photos = GroundPhotos(world: world, view: view, detailed: detailed)
    private let holder = SCNNode()         // turns about the main wheels
    private let camera = SCNNode()
    private let sun = SCNNode()
    private let ambient = SCNNode()
    private let blob = SCNNode()
    private let trails = SCNNode()

    private var airport: SCNNode?
    private var airportKey = ""
    private var planeName = ""
    private var planeNode = SCNNode()
    private var wheels: [SCNNode] = []
    private var wheelAngle = 0.0
    /// Which way the scene faces, in compass degrees, eased through the turns.
    private var facing: Double?
    /// Metres flown east and north, for the painted countryside and the clouds.
    private var drift = (east: 0.0, north: 0.0)
    private var lastTravelled: Double?
    private var lastSpot: (along: Double, across: Double)?
    private var gearShown = -1.0
    private var wingShown = (flaps: -1.0, spoilers: -1.0)
    private var cloudData: [(node: SCNNode, x: Double, y: Double, z: Double, span: Double, wisp: Bool)] = []

    private var link: CADisplayLink?
    private var lastFrame = CACurrentMediaTime()
    private var clock = 0.0
    private var lightKey = Int.min
    private var lightCheck = -100.0

    private var angle = CamAngle.auto
    private var seat = ""
    private var shot = CamShot(azimuth: 150, elevation: 10, distance: 2.2)
    private var snapNext = true
    private var dragAzimuth = 0.0
    private var dragElevation = 0.0
    private var zoom = 1.0
    private var pinchStart = 1.0
    private var shownPitch = 0.0
    private var shownBank = 0.0
    private var lastPhase = FlightPhase.atGate
    private var shake = 0.0

    init(model: FlightModel) {
        self.model = model
        super.init()
        buildScene()
    }

    // MARK: Life cycle

    func start(interactive: Bool) {
        detailed = interactive        // before anything touches `photos`
        view.scene = scene
        view.pointOfView = camera
        view.backgroundColor = .black
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.isUserInteractionEnabled = interactive
        if interactive {
            view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
            view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
            let double = UITapGestureRecognizer(target: self, action: #selector(resetView))
            double.numberOfTapsRequired = 2
            view.addGestureRecognizer(double)
        }
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        self.link = link
        // Made now, while the view is still opening, rather than on the way in to land.
        for plane in FlightWorld.parkedModels(big: model.destination.size == .large) {
            _ = FlightWorld.parkedPlane(plane)
        }
        update(dt: 0)
    }

    func stop() {
        link?.invalidate()       // also lets go of this controller
        link = nil
        photos.stop()
        view.scene = nil
    }

    func choose(_ angle: CamAngle, seat: String) {
        self.seat = seat
        guard angle != self.angle else { return }
        // Cutting is right for cameras inside the plane or on the ground; others glide.
        let fixed: Set<CamAngle> = [.window, .pilot, .tower]
        if fixed.contains(angle) || fixed.contains(self.angle) { snapNext = true }
        self.angle = angle
        resetView()
    }

    @objc private func resetView() {
        dragAzimuth = 0
        dragElevation = 0
        zoom = 1
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: view)
        g.setTranslation(.zero, in: view)
        dragAzimuth -= Double(t.x) * 0.35
        dragElevation = min(85, max(-40, dragElevation + Double(t.y) * 0.25))
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        if g.state == .began { pinchStart = zoom }
        zoom = min(4, max(0.3, pinchStart / Double(max(g.scale, 0.05))))
    }

    @objc private func frame() {
        let now = CACurrentMediaTime()
        let dt = min(0.1, max(0, now - lastFrame))
        lastFrame = now
        update(dt: dt)
    }

    // MARK: Building

    private func buildScene() {
        scene.rootNode.addChildNode(world)
        world.addChildNode(ground)
        scene.rootNode.addChildNode(holder)
        scene.rootNode.addChildNode(trails)

        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.castsShadow = true
        sun.light?.shadowMode = .forward
        sun.light?.shadowMapSize = CGSize(width: 2048, height: 2048)
        sun.light?.shadowSampleCount = 8
        sun.light?.shadowRadius = 3
        sun.light?.shadowColor = UIColor(white: 0, alpha: 0.55)
        sun.light?.automaticallyAdjustsShadowProjection = false
        sun.light?.orthographicScale = 1.6
        sun.light?.zNear = 0.1
        sun.light?.zFar = 14
        scene.rootNode.addChildNode(sun)

        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        scene.rootNode.addChildNode(ambient)

        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.02
        camera.camera?.projectionDirection = .vertical
        scene.rootNode.addChildNode(camera)

        // Soft contact shadow right under the plane.
        var pad = MeshBuilder()
        pad.flat(x: 0, z: 0, width: 1.5, length: 1.5)
        let shade = SCNMaterial()
        shade.lightingModel = .constant
        shade.diffuse.contents = Self.blobImage
        shade.blendMode = .alpha
        let padNode = FlightWorld.layer(pad.node(shade), -80)
        blob.addChildNode(padNode)
        scene.rootNode.addChildNode(blob)

        // Clouds: a broken layer to climb through, and thin wisps up high.
        world.addChildNode(clouds)
        let looks = (0..<4).map { FlightWorld.cloudMaterial(seed: UInt64(31 + $0 * 17)) }
        var rng = SceneryRandom(77)
        for i in 0..<110 {
            let wisp = i >= 80
            let span = wisp ? 6_000.0 : 24_000.0
            let width = wisp ? rng.next(300, 900) : rng.next(900, 3_200)
            let plane = SCNPlane(width: CGFloat(width), height: CGFloat(width * (wisp ? 0.16 : 0.42)))
            plane.materials = [looks[i % looks.count]]
            let node = SCNNode(geometry: plane)
            node.castsShadow = false
            node.renderingOrder = 10
            node.opacity = wisp ? 0.35 : 0.9
            clouds.addChildNode(node)
            let x = rng.next(-span, span)
            let y = wisp ? rng.next(-420, 260) : rng.next(1_500, 2_700)
            cloudData.append((node: node, x: x, y: y, z: rng.next(-span, span), span: span, wisp: wisp))
        }
    }

    private static let blobImage: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128), format: format).image { ctx in
            let colors = [UIColor(white: 0, alpha: 0.5).cgColor, UIColor(white: 0, alpha: 0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                let c = CGPoint(x: 64, y: 64)
                ctx.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: 62, options: [])
            }
        }
    }()

    private func usePlane(_ plane: Plane) {
        guard plane.name != planeName else { return }
        planeName = plane.name
        planeNode.removeFromParentNode()
        planeNode = Aircraft3D.node(for: plane)
        let contact = Aircraft3D.gearContact(for: plane)
        planeNode.position = SCNVector3(0, Float(-contact.y), Float(-contact.z))
        holder.addChildNode(planeNode)
        wheels = Aircraft3D.wheels(in: planeNode)
        gearShown = -1
        wingShown = (flaps: -1, spoilers: -1)
        airportKey = ""
        snapNext = true

        // Vapour trails behind each engine, only seen high up.
        trails.childNodes.forEach { $0.removeFromParentNode() }
        let vapour = SCNMaterial()
        vapour.lightingModel = .constant
        vapour.diffuse.contents = Self.trailImage
        vapour.blendMode = .alpha
        vapour.writesToDepthBuffer = false
        vapour.isDoubleSided = true
        for engine in plane.shape.engines where !plane.shape.propellers {
            for side in [1.0, -1.0] {
                let tube = SCNCylinder(radius: 0.02, height: 14)
                tube.materials = [vapour]
                let node = SCNNode(geometry: tube)
                node.eulerAngles.x = .pi / 2
                node.position = SCNVector3(Float(side * engine.x), Float(-contact.y - 0.05), 7.9)
                node.castsShadow = false
                node.renderingOrder = 5
                trails.addChildNode(node)
            }
        }
    }

    /// Fades out at both ends.
    private static let trailImage: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 4, height: 256), format: format).image { ctx in
            let colors = [UIColor(white: 1, alpha: 0).cgColor, UIColor(white: 1, alpha: 0.4).cgColor,
                          UIColor(white: 1, alpha: 0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
            }
        }
    }()

    // MARK: Where the plane is

    private struct Place {
        /// Metres along the runway from its start, sideways to the right, and up.
        var along = 0.0
        /// The same, but counted from the departure runway all the way, for the countryside and clouds.
        var travelled = 0.0
        var across = 0.0
        var height = 0.0
        var yaw = 0.0
        var arriving = false
        var nearAirport = true
        /// The real spot this is on the globe (on the runway's centre line when on the ground).
        var spot = CLLocationCoordinate2D()
        var heading = 0.0
    }

    private static let lineUp = 25.0          // the taxiway joins this far along the runway
    private static let touchdown = 300.0      // wheels touch down this far along

    private func turnRadius(_ plane: Plane) -> Double { max(28, plane.lengthM * 0.8) }

    /// Position along the taxi curve: `f` 0 = on the apron, 1 = lined up on the runway.
    private func taxiPoint(_ f: Double, radius r: Double) -> (across: Double, ahead: Double, yaw: Double) {
        let straight = 180.0
        let arc = r * .pi / 2
        let d = f * (straight + arc)
        if d < straight { return (r + straight - d, 0, -90) }
        let a = (d - straight) / r
        return (r * (1 - sin(a)), r * (1 - cos(a)), -90 + a * 180 / .pi)
    }

    private func place(at time: Double, _ s: FlightProfile.State) -> Place {
        var p = Place()
        p.height = s.altitudeM
        let r = turnRadius(model.plane)
        let start = Self.lineUp + r
        let rollKm = model.plane.performance.landingRollKm
        let flown = (s.distanceKm - model.path.taxiOutKm) * 1000
        let toTouchdown = (model.profile.totalDistanceKm - model.path.taxiInKm - rollKm - s.distanceKm) * 1000
        switch s.phase {
        case .atGate, .taxiOut:
            let t = s.phase == .atGate ? 0 : s.phaseProgress
            let f = t * t * (3 - 2 * t)                       // pulls away gently, stops gently
            let c = taxiPoint(f, radius: r)
            p.along = Self.lineUp + c.ahead
            let sd = side(arriving: false)
            p.across = c.across * sd
            p.yaw = c.yaw * sd
        case .taxiIn, .arrived:
            let t = s.phase == .arrived ? 1 : s.phaseProgress
            let f = t * t * (3 - 2 * t)
            let c = taxiPoint(1 - f, radius: r)               // the same curve, driven the other way
            p.along = Self.touchdown + rollKm * 1000 + (r - c.ahead)
            let sd = side(arriving: true)
            p.across = c.across * sd
            p.yaw = -c.yaw * sd
            p.arriving = true
        case .landing:
            p.along = Self.touchdown - toTouchdown
            p.arriving = true
        case .descent:
            p.along = Self.touchdown - toTouchdown
            p.arriving = true
            p.nearAirport = toTouchdown < 45_000
        default:
            p.along = start + flown
            p.nearAirport = flown < 45_000
        }
        // The arrival runway has its own zero; keep the countryside continuous.
        let airKm: Double = model.profile.totalDistanceKm - model.path.taxiOutKm - model.path.taxiInKm - rollKm
        p.travelled = p.arriving ? p.along + start - Self.touchdown + airKm * 1000 : p.along

        // On the globe. The painted runway starts at the real threshold, but the path measures
        // from where the takeoff run begins or the wheels touch, so shift by the difference;
        // far from the airport it no longer matters and fades away.
        let path = model.path
        let runwayStart = p.arriving ? path.arrivalThreshold : path.departureThreshold
        let runwayHeading = p.arriving ? path.arrivalHeading : path.departureHeading
        if s.phase.isOnGround {
            p.heading = runwayHeading
            p.spot = Geo.destination(from: runwayStart, bearing: runwayHeading, km: p.along / 1000)
        } else {
            let km = s.fraction * path.lengthKm
            let away = p.arriving ? toTouchdown : flown
            let fade = min(1, max(0, 1 - (away - 10_000) / 35_000))
            let shift = (p.arriving ? Self.touchdown : start) * fade
            p.heading = path.heading(atKm: km)
            p.spot = Geo.destination(from: path.coordinate(atKm: km), bearing: runwayHeading, km: shift / 1000)
        }
        return p
    }

    /// The side of the runway the real airport is on: 1 = right, -1 = left.
    private func side(arriving: Bool) -> Double {
        let path = model.path
        let start = arriving ? path.arrivalThreshold : path.departureThreshold
        let heading = (arriving ? path.arrivalHeading : path.departureHeading) * Double.pi / 180
        let middle = Geo.toLocal((arriving ? model.destination : model.origin).coordinate, around: start)
        let right: Double = middle.x * cos(heading) - middle.y * sin(heading)
        return right < -0.05 ? -1 : 1
    }

    private func useAirport(_ p: Place) {
        let plane = model.plane
        let path = model.path
        let key = p.nearAirport ? "\(p.arriving)|\(model.origin.ident)|\(model.destination.ident)|\(plane.name)" : ""
        guard key != airportKey else { return }
        airportKey = key
        if airport != nil { snapNext = true }          // cut to the new airport, never glide
        airport?.removeFromParentNode()
        airport = nil
        guard p.nearAirport else { return }
        let r = turnRadius(plane)
        let perf = plane.performance
        let known = (p.arriving ? path.arrivalRunwayKm : path.departureRunwayKm) * 1000
        let ident = (p.arriving ? path.arrivalRunway : path.departureRunway) ?? ""
        let rollOut = Self.touchdown + perf.landingRollKm * 1000 + r
        let needed = p.arriving ? rollOut + 250 : Self.lineUp + r + perf.takeoffRollKm * 1000 + 500
        let size = (p.arriving ? model.destination : model.origin).size
        let width: Double = size == .large ? 45 : (plane.seats > 60 ? 40 : 24)
        let spec = RunwaySpec(length: max(known, needed), width: width, ident: ident,
                              otherIdent: RunwaySpec.opposite(of: ident),
                              taxiwayAt: p.arriving ? rollOut : Self.lineUp, turnRadius: r,
                              side: side(arriving: p.arriving))
        let node = FlightWorld.makeAirport(spec, arrival: p.arriving)
        airport = node
        if p.arriving && p.height > 300 {
            // Handed to the graphics chip in the background, so the flight doesn't stutter.
            view.prepare([node]) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.airport === node else { return }
                    self.world.addChildNode(node)
                }
            }
        } else {
            world.addChildNode(node)
        }
        photos.dress(node, threshold: p.arriving ? path.arrivalThreshold : path.departureThreshold,
                     heading: p.arriving ? path.arrivalHeading : path.departureHeading,
                     length: known > 0 ? known : spec.length, busy: p.arriving ? rollOut : Self.photoStart)
    }

    /// Middle of the sharpest picture at the departure airport, metres along the runway.
    static let photoStart = 450.0

    /// Turns the scene with the plane's course, and puts the airport, the satellite pictures
    /// and the painted fields where they belong.
    private func placeWorld(_ p: Place, onGround: Bool, dt: Double) {
        var heading = facing ?? p.heading
        var turn = (p.heading - heading).truncatingRemainder(dividingBy: 360)
        if turn > 180 { turn -= 360 } else if turn < -180 { turn += 360 }
        if onGround || dt == 0 || abs(turn) > 45 {
            heading = p.heading
        } else {
            heading += turn * (1 - exp(-dt * 2))          // the path turns in small steps
        }
        facing = heading

        if let airport {
            if onGround {
                airport.position = SCNVector3(0, 0, Float(p.along))
                airport.eulerAngles.y = 0
            } else {
                let path = model.path
                GroundPhotos.put(airport, at: p.arriving ? path.arrivalThreshold : path.departureThreshold,
                                 facing: p.arriving ? path.arrivalHeading : path.departureHeading,
                                 seenFrom: p.spot, heading: heading)
            }
        }
        photos.update(place: p.spot, heading: heading, height: p.height, clock: clock,
                      longFlight: model.flightSeconds > 90 * 60)

        // The painted fields and clouds repeat, so only the distance matters. 48 km is a whole
        // number of every pattern: nothing jumps when it wraps.
        let h: Double = heading * Double.pi / 180
        let moved = p.travelled - (lastTravelled ?? p.travelled)
        lastTravelled = p.travelled
        drift.east = (drift.east + moved * sin(h)).truncatingRemainder(dividingBy: 48_000)
        drift.north = (drift.north + moved * cos(h)).truncatingRemainder(dividingBy: 48_000)
        let e: Double = drift.east.truncatingRemainder(dividingBy: FlightWorld.fieldTile)
        let n: Double = drift.north.truncatingRemainder(dividingBy: FlightWorld.fieldTile)
        let sh: Double = sin(h), ch: Double = cos(h)
        let gx: Double = n * sh - e * ch
        let gz: Double = e * sh + n * ch
        ground.position = SCNVector3(Float(gx), 0, Float(gz))
        ground.eulerAngles.y = Float(h)
    }

    // MARK: Every frame

    private func update(dt: Double) {
        clock += dt
        let plane = model.plane
        usePlane(plane)
        let time = model.liveElapsed
        let state = model.state(at: time)
        let p = place(at: time, state)
        useAirport(p)

        let L = plane.lengthM
        let k = Float(1 / L)
        world.scale = SCNVector3(k, k, k)
        // The plane stays put and the world moves past it, so nothing jitters far from home.
        world.position = SCNVector3(Float(-p.across / L), Float(-p.height / L), 0)
        placeWorld(p, onGround: state.phase.isOnGround, dt: dt)

        // Attitude, eased so changes of phase never jump.
        let ease = dt == 0 ? 1 : 1 - exp(-dt * 3)
        shownPitch += (model.pitch(at: time) - shownPitch) * ease
        shownBank += (model.bank(at: time) - shownBank) * ease
        let airborne = !state.phase.isOnGround
        let bob = airborne ? sin(clock * 0.7) * 0.5 : 0
        Aircraft3D.orient(holder, yawDeg: p.yaw, pitchDeg: shownPitch + bob * 0.4, bankDeg: airborne ? shownBank + bob : 0)

        let gear = model.gear(at: time)
        if abs(gear - gearShown) > 0.0005 {
            Aircraft3D.setGear(planeNode, plane: plane, amount: gear)
            gearShown = gear
        }
        let flaps = model.flaps(at: time), spoilers = model.spoilers(at: time)
        if abs(flaps - wingShown.flaps) > 0.002 || abs(spoilers - wingShown.spoilers) > 0.002 {
            Aircraft3D.setWing(planeNode, flaps: flaps, spoilers: spoilers)
            wingShown = (flaps: flaps, spoilers: spoilers)
        }
        // Wheels turn with the distance really covered.
        if state.phase.isOnGround, gear > 0.5, dt > 0, let last = lastSpot {
            let ahead: Double = p.along - last.along, sideways: Double = p.across - last.across
            let moved: Double = (ahead * ahead + sideways * sideways).squareRoot()
            wheelAngle += min(moved / max(L * 0.012, 0.25), 28 * dt)
            Aircraft3D.setWheels(wheels, angle: wheelAngle)
        }
        lastSpot = (along: p.along, across: p.across)

        if state.phase == .landing, lastPhase == .descent, dt > 0 { touchDownSmoke() }
        lastPhase = state.phase

        blob.position = SCNVector3(0, Float(-p.height / L), 0)
        blob.opacity = CGFloat(max(0, 1 - p.height / (L * 1.5)))
        trails.opacity = CGFloat(min(1, max(0, (p.height - 8_000) / 1_500)))
        trails.isHidden = p.height < 8_000

        moveClouds(height: p.height)
        updateLight(height: p.height, length: L)
        aim(p, state: state, time: time, gear: gear, dt: dt)
    }

    private func moveClouds(height: Double) {
        let h: Double = (facing ?? 0) * Double.pi / 180
        let ch: Double = cos(h), sh: Double = sin(h)
        func wrapped(_ v: Double, _ span: Double) -> Double {
            var w = v.truncatingRemainder(dividingBy: span * 2)
            if w > span { w -= span * 2 } else if w < -span { w += span * 2 }
            return w
        }
        for c in cloudData {
            // East and north of the plane, then turned to the way the scene faces.
            let east = wrapped(c.x - drift.east, c.span), north = wrapped(c.z - drift.north, c.span)
            let x: Double = east * ch - north * sh
            let z: Double = -(east * sh + north * ch)
            let y = c.wisp ? height + c.y : c.y
            c.node.position = SCNVector3(Float(x), Float(y), Float(z))
            // Turn the flat puff towards the plane, tipping it back when seen from above.
            let reach: Double = (x * x + z * z).squareRoot()
            let tip = Float(max(-1.2, min(1.2, atan2(height - y, max(reach, 1)))))
            let turn = Float(atan2(-x, -z))
            let upright = simd_quatf(angle: turn, axis: SIMD3<Float>(0, 1, 0))
            c.node.simdOrientation = upright * simd_quatf(angle: -tip, axis: SIMD3<Float>(1, 0, 0))
            if c.wisp {
                c.node.isHidden = height < 3_500
            }
            // Fade in and out at the ends so they never pop.
            let edge = 1 - max(abs(east), abs(north)) / c.span
            // Wisps fade before they'd go straight through the cabin.
            let near = c.wisp ? min(1, max(0, (reach - 250) / 300)) : 1
            c.node.opacity = CGFloat(min(1, max(0, edge * 5)) * near * (c.wisp ? 0.35 : 0.9))
        }
    }

    private func updateLight(height: Double, length L: Double) {
        let haze = CGFloat((2_500 + height * 1.3) / L)
        scene.fogStartDistance = haze
        scene.fogEndDistance = CGFloat(min(60_000, 15_000 + height * 3.6) / L)
        camera.camera?.zFar = 75_000 / L
        guard clock - lightCheck > 5 else { return }
        lightCheck = clock
        let light = DayLight(sunElevation: DayLight.sunElevation(at: model.planeCoordinate, date: .now))
        let key = Int((light.sunElevation / 1.5).rounded())
        guard key != lightKey else { return }
        lightKey = key
        scene.background.contents = light.skyImage()
        scene.lightingEnvironment.contents = light.skyImage(groundColor: UIColor(red: 0.26, green: 0.30, blue: 0.24, alpha: 1))
        scene.lightingEnvironment.intensity = light.environmentIntensity
        scene.fogColor = light.horizon
        scene.fogDensityExponent = 1.4
        sun.light?.color = light.sun
        sun.light?.intensity = light.sunIntensity
        ambient.light?.intensity = light.ambientIntensity
        // At night the moon takes over, high up.
        let up = light.sunElevation > 2 ? min(70, light.sunElevation) : 35
        let e = max(14, up) * .pi / 180
        let from = SCNVector3(Float(cos(e) * 0.75), Float(sin(e)), Float(cos(e) * 0.65))
        sun.position = SCNVector3(from.x * 6, from.y * 6, from.z * 6)
        sun.look(at: SCNVector3(0, 0, 0))
        for c in cloudData { c.node.geometry?.firstMaterial?.multiply.contents = light.cloud }
    }

    /// Puffs of burnt rubber when the main wheels touch.
    private func touchDownSmoke() {
        shake = 1
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        let smoke = SCNParticleSystem()
        smoke.loops = false
        smoke.emissionDuration = 0.5
        smoke.birthRate = 140
        smoke.particleLifeSpan = 1.3
        smoke.particleLifeSpanVariation = 0.5
        smoke.particleSize = 0.05
        smoke.particleSizeVariation = 0.03
        smoke.particleImage = FlightWorld.cloudImage(seed: 9)
        smoke.particleColor = UIColor(white: 0.92, alpha: 0.5)
        smoke.particleVelocity = 0.9
        smoke.particleVelocityVariation = 0.5
        smoke.emittingDirection = SCNVector3(0, 0.25, 1)
        smoke.spreadingAngle = 22
        smoke.blendMode = .alpha
        let source = SCNNode()
        source.position = SCNVector3(0, 0.02, 0.02)
        scene.rootNode.addChildNode(source)
        source.addParticleSystem(smoke)
        source.runAction(.sequence([.wait(duration: 4), .removeFromParentNode()]))
    }

    // MARK: Camera

    /// The director: picks the most interesting view for what's happening.
    private func autoAngle(_ s: FlightProfile.State, time: Double, gear: Double) -> CamAngle {
        guard let seg = model.profile.segment(at: time) else { return .front }
        let into = time - seg.start, left = seg.start + seg.duration - time
        switch s.phase {
        case .taxiOut: return into < 17 ? .front : .chase
        case .takeoff: return into < 7 ? .chase : (left > 6 ? .side : .gear)
        case .climb:
            if into < 13 { return .gear }
            return into < 40 ? .side : .chase
        case .descent:
            if gear > 0, gear < 1 || left > 48 { return .gear }
            return left < 9 ? .side : .chase
        case .landing: return into < 6 ? .gear : (into < 14 ? .side : .chase)
        case .taxiIn: return .front
        default: return .chase
        }
    }

    private func goal(for angle: CamAngle, inCruise: Bool) -> CamShot {
        switch angle {
        case .gear: return CamShot(azimuth: 128, elevation: 3, distance: 0.72, target: SIMD3(0, 0.07, -0.08), fov: 44)
        case .side: return CamShot(azimuth: 82, elevation: 5, distance: 1.45, target: SIMD3(0, 0.1, -0.05), fov: 42)
        case .front: return CamShot(azimuth: 146, elevation: 9, distance: 1.45, target: SIMD3(0, 0.09, -0.05), fov: 42)
        default:
            // In the cruise the chase camera drifts slowly round the plane.
            if inCruise {
                return CamShot(azimuth: 35 + sin(clock * 0.03) * 75, elevation: 13 + sin(clock * 0.021) * 9, distance: 1.7,
                               target: SIMD3(0, 0.08, 0), fov: 42)
            }
            return CamShot(azimuth: 14, elevation: 11, distance: 1.65, target: SIMD3(0, 0.12, -0.25), fov: 46)
        }
    }

    private func aim(_ p: Place, state: FlightProfile.State, time: Double, gear: Double, dt: Double) {
        let plane = model.plane
        let L = plane.lengthM
        var chosen = angle == .auto ? autoAngle(state, time: time, gear: gear) : angle
        let groundY = -p.height / L
        let yaw = -p.yaw * .pi / 180
        let contact = Aircraft3D.gearContact(for: plane)
        let shape = plane.shape

        // Inside the plane: looks out of a passenger window or the flight deck.
        if chosen == .window || chosen == .pilot {
            snapNext = true
            let eye: SCNVector3, look: SCNVector3
            if chosen == .pilot {
                eye = SCNVector3(0, 0.02, -0.53)
                let aside: Double = sin(-dragAzimuth * Double.pi / 180) * 1.5
                let down: Double = -0.13 - dragElevation * 0.01
                look = SCNVector3(Float(aside), Float(down), -2)
            } else {
                // Your own side of the plane, with the wing just ahead of the window.
                let leftLetters = plane.seats <= 19 ? "A" : (plane.seats <= 100 ? "AB" : "ABC")
                let left = seat.isEmpty || leftLetters.contains(String(seat.suffix(1)))
                let side: Float = left ? -1 : 1
                let half = Float(shape.fuselageWidth / 2)
                eye = SCNVector3(side * half * 1.12, half * 0.55, Float(min(0.3, shape.wingRootY + shape.wingRootChord + 0.05 - 0.5)))
                let turn = Float(dragAzimuth * 0.012)
                let lookY: Float = half * 0.55 - 0.07 - Float(dragElevation * 0.01)
                let lookZ: Float = eye.z - 0.42 + turn
                look = SCNVector3(side, lookY, lookZ)
            }
            camera.position = planeNode.convertPosition(eye, to: nil)
            let up = planeNode.convertVector(SCNVector3(0, 1, 0), to: nil)
            camera.look(at: planeNode.convertPosition(look, to: nil), up: up, localFront: SCNVector3(0, 0, -1))
            camera.camera?.fieldOfView = CGFloat(min(80, max(20, 55 * zoom)))
            return
        }

        // On the ground beside the runway, following the plane with a long lens.
        if chosen == .tower, p.nearAirport, p.height < 1_200 {
            snapNext = true
            let postAlong = p.arriving ? Self.touchdown + 250 : 1_100.0
            let eye: SCNVector3
            let post = Float(-130 * side(arriving: p.arriving))         // across from the terminal
            if let airport, airport.parent != nil {
                eye = airport.convertPosition(SCNVector3(post, 7, Float(-postAlong)), to: nil)
            } else {
                eye = SCNVector3(Float((Double(post) - p.across) / L), Float((7 - p.height) / L), Float((p.along - postAlong) / L))
            }
            camera.position = eye
            let target = SCNVector3(0, 0.08, 0)
            camera.look(at: target, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
            let away = Double(sqrt(eye.x * eye.x + eye.y * eye.y + eye.z * eye.z))
            let halfAngle: Double = atan(0.75 / max(away, 0.1))
            let towerFov: Double = halfAngle * 360 / Double.pi * zoom
            camera.camera?.fieldOfView = CGFloat(min(70.0, max(1.2, towerFov)))
            return
        }
        if chosen == .tower { chosen = .chase }

        var next = goal(for: chosen, inCruise: state.phase == .cruise || (state.phase == .climb && p.height > 4_000))
        if chosen == .gear {
            // Look at the wheels: from low down, and closer.
            next.target = SIMD3(0, -contact.y * 0.55, -0.12)
            next.elevation = p.height > L * 0.4 ? -9 : 2.5
        }
        next.distance *= max(1, shape.span * 0.95)
        if snapNext || dt == 0 {
            shot = next
            snapNext = false
        } else {
            shot.ease(to: next, 1 - exp(-dt * 1.7))
        }

        let size = view.bounds.size
        let aspect = size.height > 0 ? Double(size.width / size.height) : 1.5
        let fit = max(1, min(2.2, 1.35 / max(aspect, 0.2)))          // step back on tall, narrow screens
        let az = (shot.azimuth + dragAzimuth) * .pi / 180
        let el = min(88, max(-40, shot.elevation + dragElevation)) * .pi / 180
        let d = shot.distance * zoom * fit
        // Round the plane, then turned with its heading.
        func turned(_ v: SIMD3<Double>) -> SIMD3<Double> {
            let c: Double = cos(yaw), s: Double = sin(yaw)
            let x: Double = v.x * c + v.z * s
            let z: Double = v.z * c - v.x * s
            return SIMD3<Double>(x, v.y, z)
        }
        let target = turned(shot.target)
        let flatD: Double = cos(el) * d
        let offset = SIMD3<Double>(sin(az) * flatD, sin(el) * d, cos(az) * flatD)
        var eye: SIMD3<Double> = target + turned(offset)
        eye.y = max(eye.y, groundY + 0.035)                           // never under the grass
        // Rumble on the takeoff and landing run, and a bump at touchdown.
        shake = max(0, shake - dt * 1.2)
        let rolling = state.phase == .takeoff || state.phase == .landing
        let rumble = (rolling ? min(1, state.speedKmh / 260) * 0.0011 : 0) + shake * 0.006
        eye.y += sin(clock * 47) * rumble
        eye.x += sin(clock * 39) * rumble * 0.6
        camera.position = SCNVector3(Float(eye.x), Float(eye.y), Float(eye.z))
        camera.look(at: SCNVector3(Float(target.x), Float(target.y), Float(target.z)),
                    up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        camera.camera?.fieldOfView = CGFloat(shot.fov)
    }
}

// MARK: - Showroom

/// The chosen plane on a turntable: drag to spin it, pinch to zoom, and work the landing gear.
struct HangarSceneView: UIViewRepresentable {
    let plane: Plane
    let gearDown: Bool

    @MainActor
    final class Coordinator: NSObject {
        let view = SCNView(frame: .zero, options: nil)
        let scene: SCNScene
        let holder: SCNNode
        let camera: SCNNode
        var planeName = ""
        var span = 1.0
        var gear = 1.0
        var gearGoal = 1.0
        var yaw = -125.0
        var elevation = 14.0
        var zoom = 1.0
        var pinchStart = 1.0
        var touching = false
        var link: CADisplayLink?
        var last = CACurrentMediaTime()
        var plane: Plane?

        override init() {
            let made = Aircraft3D.makeScene()
            scene = made.scene
            holder = made.holder
            camera = made.camera
            super.init()
        }

        func start() {
            view.scene = scene
            view.pointOfView = camera
            view.backgroundColor = .clear
            view.isOpaque = false
            view.antialiasingMode = .multisampling4X
            view.preferredFramesPerSecond = 60
            view.rendersContinuously = true
            let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
            pan.delegate = self
            view.addGestureRecognizer(pan)
            view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
            let link = CADisplayLink(target: self, selector: #selector(frame))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        func show(_ plane: Plane) {
            guard plane.name != planeName else { return }
            planeName = plane.name
            self.plane = plane
            span = max(1, plane.shape.span)
            holder.childNodes.forEach { $0.removeFromParentNode() }
            holder.addChildNode(Aircraft3D.node(for: plane))
            Aircraft3D.setGear(holder, plane: plane, amount: gear)
        }

        @objc func dragged(_ g: UIPanGestureRecognizer) {
            touching = g.state == .began || g.state == .changed
            let t = g.translation(in: view)
            g.setTranslation(.zero, in: view)
            yaw += Double(t.x) * 0.5
            elevation = min(80, max(-25, elevation + Double(t.y) * 0.3))
        }

        @objc func pinched(_ g: UIPinchGestureRecognizer) {
            if g.state == .began { pinchStart = zoom }
            zoom = min(1.4, max(0.35, pinchStart / Double(max(g.scale, 0.05))))
        }

        @objc func frame() {
            let now = CACurrentMediaTime()
            let dt = min(0.1, now - last)
            last = now
            if !touching { yaw += dt * 9 }
            if abs(gearGoal - gear) > 0.001, let plane {
                let step = dt / 3.5
                gear = gear < gearGoal ? min(gearGoal, gear + step) : max(gearGoal, gear - step)
                Aircraft3D.setGear(holder, plane: plane, amount: gear)
            }
            Aircraft3D.orient(holder, yawDeg: yaw, pitchDeg: 0, bankDeg: 0)
            // Orthographic scale is half the height of the view; leave room for the wings on wide panels.
            let size = view.bounds.size
            let aspect = size.height > 0 ? Double(size.width / size.height) : 1.6
            Aircraft3D.aim(camera, elevationDeg: elevation, scale: max(0.3, 0.56 * span / max(aspect, 0.5)) * zoom)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        context.coordinator.start()
        return context.coordinator.view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.show(plane)
        context.coordinator.gearGoal = gearDown ? 1 : 0
    }

    static func dismantleUIView(_ view: SCNView, coordinator: Coordinator) {
        coordinator.stop()
    }
}

extension HangarSceneView.Coordinator: UIGestureRecognizerDelegate {
    /// Only sideways drags spin the plane, so the panel around it still scrolls.
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let pan = g as? UIPanGestureRecognizer else { return true }
        let v = pan.velocity(in: view)
        return abs(v.x) > abs(v.y)
    }
}
