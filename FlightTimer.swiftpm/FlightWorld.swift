import SceneKit
import UIKit
import CoreLocation

// MARK: - Merged meshes

/// Collects many small boxes and flat rectangles into one geometry, so a runway with
/// hundreds of markings and lights costs a single draw call.
struct MeshBuilder {
    private var positions: [SCNVector3] = []
    private var normals: [SCNVector3] = []
    private var uvs: [CGPoint] = []
    private var indices: [Int32] = []

    /// A four-sided face. Corners go anticlockwise seen from outside.
    mutating func quad(_ a: SCNVector3, _ b: SCNVector3, _ c: SCNVector3, _ d: SCNVector3, normal n: SCNVector3) {
        let first = Int32(positions.count)
        positions += [a, b, c, d]
        normals += [n, n, n, n]
        uvs += [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 0)]
        indices += [first, first + 1, first + 2, first, first + 2, first + 3]
    }

    /// Flat on the ground, centred on (x, z). `width` runs along x and `length` along z.
    mutating func flat(x: Double, z: Double, width: Double, length: Double, y: Double = 0) {
        let x0 = Float(x - width / 2), x1 = Float(x + width / 2)
        let z0 = Float(z - length / 2), z1 = Float(z + length / 2)
        let h = Float(y)
        quad(SCNVector3(x0, h, z1), SCNVector3(x1, h, z1), SCNVector3(x1, h, z0), SCNVector3(x0, h, z0),
             normal: SCNVector3(0, 1, 0))
    }

    /// A box standing on height `y`.
    mutating func box(x: Double, y: Double, z: Double, width: Double, height: Double, length: Double) {
        let x0 = Float(x - width / 2), x1 = Float(x + width / 2)
        let y0 = Float(y), y1 = Float(y + height)
        let z0 = Float(z - length / 2), z1 = Float(z + length / 2)
        quad(SCNVector3(x0, y1, z1), SCNVector3(x1, y1, z1), SCNVector3(x1, y1, z0), SCNVector3(x0, y1, z0), normal: SCNVector3(0, 1, 0))
        quad(SCNVector3(x0, y0, z1), SCNVector3(x1, y0, z1), SCNVector3(x1, y1, z1), SCNVector3(x0, y1, z1), normal: SCNVector3(0, 0, 1))
        quad(SCNVector3(x1, y0, z0), SCNVector3(x0, y0, z0), SCNVector3(x0, y1, z0), SCNVector3(x1, y1, z0), normal: SCNVector3(0, 0, -1))
        quad(SCNVector3(x1, y0, z1), SCNVector3(x1, y0, z0), SCNVector3(x1, y1, z0), SCNVector3(x1, y1, z1), normal: SCNVector3(1, 0, 0))
        quad(SCNVector3(x0, y0, z0), SCNVector3(x0, y0, z1), SCNVector3(x0, y1, z1), SCNVector3(x0, y1, z0), normal: SCNVector3(-1, 0, 0))
    }

    /// A ribbon along a curve on the ground (taxiway edges and centre lines).
    mutating func ribbon(_ points: [(x: Double, z: Double)], width: Double) {
        guard points.count > 1 else { return }
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dz = b.z - a.z
            let length = max(sqrt(dx * dx + dz * dz), 0.0001)
            let nx = -dz / length * width / 2, nz = dx / length * width / 2
            quad(SCNVector3(Float(a.x + nx), 0, Float(a.z + nz)), SCNVector3(Float(b.x + nx), 0, Float(b.z + nz)),
                 SCNVector3(Float(b.x - nx), 0, Float(b.z - nz)), SCNVector3(Float(a.x - nx), 0, Float(a.z - nz)),
                 normal: SCNVector3(0, 1, 0))
        }
    }

    func node(_ material: SCNMaterial) -> SCNNode {
        guard !indices.isEmpty else { return SCNNode() }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions),
                                             SCNGeometrySource(normals: normals),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }
}

/// Same sequence every launch, so the scenery doesn't change between flights.
struct SceneryRandom {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next(_ low: Double, _ high: Double) -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return low + (high - low) * Double(state >> 33) / Double(UInt64(1) << 31)
    }
}

// MARK: - Light

/// Colours of the sky and sun for the time of day where the plane is.
struct DayLight {
    /// 0 = night, 1 = full day.
    let day: Double
    /// 1 around sunrise and sunset.
    let glow: Double
    let sunElevation: Double

    init(sunElevation e: Double) {
        sunElevation = e
        day = min(1, max(0, (e + 6) / 16))
        glow = max(0, 1 - abs(e - 1) / 10)
    }

    /// How high the sun is, in degrees, from the date and position (good to about a degree).
    static func sunElevation(at c: CLLocationCoordinate2D, date: Date) -> Double {
        let days = date.timeIntervalSince1970 / 86_400 - 10_957.5            // since noon, 1 January 2000
        let rad = Double.pi / 180
        let mean = (357.529 + 0.98560028 * days) * rad
        let wobble: Double = 1.915 * sin(mean) + 0.02 * sin(2 * mean)
        let longitudeDeg: Double = 280.459 + 0.98564736 * days + wobble
        let longitude: Double = longitudeDeg * rad
        let tilt = 23.439 * rad
        let declination = asin(sin(tilt) * sin(longitude))
        let rightAscension = atan2(cos(tilt) * sin(longitude), cos(longitude))
        let sidereal = (280.46062 + 360.98564737 * days + c.longitude) * rad
        let hourAngle = sidereal - rightAscension
        let lat = c.latitude * rad
        let a: Double = sin(lat) * sin(declination)
        let b: Double = cos(lat) * cos(declination) * cos(hourAngle)
        return asin(min(1, max(-1, a + b))) / rad
    }

    private static func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> (Double, Double, Double) {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }
    private static func color(_ c: (Double, Double, Double)) -> UIColor {
        UIColor(red: CGFloat(c.0), green: CGFloat(c.1), blue: CGFloat(c.2), alpha: 1)
    }

    var zenith: UIColor {
        Self.color(Self.mix((0.02, 0.03, 0.09), (0.16, 0.38, 0.74), day))
    }
    var middle: UIColor {
        let base = Self.mix((0.05, 0.07, 0.17), (0.45, 0.67, 0.92), day)
        return Self.color(Self.mix(base, (0.62, 0.45, 0.58), glow * 0.55))
    }
    var horizon: UIColor {
        let base = Self.mix((0.09, 0.11, 0.21), (0.80, 0.88, 0.95), day)
        return Self.color(Self.mix(base, (0.98, 0.66, 0.42), glow * 0.75))
    }
    var sun: UIColor {
        let base = Self.mix((0.60, 0.70, 1.0), (1.0, 0.98, 0.94), day)
        return Self.color(Self.mix(base, (1.0, 0.72, 0.46), glow * 0.8))
    }
    var cloud: UIColor {
        let base = Self.mix((0.20, 0.23, 0.34), (1.0, 1.0, 1.0), day)
        return Self.color(Self.mix(base, (1.0, 0.80, 0.70), glow * 0.6))
    }
    var sunIntensity: CGFloat { CGFloat(460 + 640 * day) }
    var ambientIntensity: CGFloat { CGFloat(260 - 60 * day) }
    var environmentIntensity: CGFloat { CGFloat(0.6 + 0.3 * day) }

    /// Wrap-around picture of the sky. The lower half is the horizon colour, so the hazy
    /// edge of the ground melts into it.
    func skyImage(groundColor: UIColor? = nil) -> UIImage {
        let size = CGSize(width: 1024, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let colors = [zenith.cgColor, middle.cgColor, horizon.cgColor, horizon.cgColor,
                          (groundColor ?? horizon).cgColor, (groundColor ?? horizon).cgColor] as CFArray
            let stops: [CGFloat] = [0, 0.33, 0.47, 0.51, 0.56, 1]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: stops) {
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            if day < 0.45 {                       // stars
                var rng = SceneryRandom(42)
                for _ in 0..<420 {
                    let x = rng.next(0, 1024), y = rng.next(0, 215), r = rng.next(0.4, 1.3)
                    let alpha = rng.next(0.3, 1) * (1 - day / 0.45)
                    UIColor(white: 1, alpha: CGFloat(alpha)).setFill()
                    ctx.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                }
            }
        }
    }
}

// MARK: - Airport

/// What an airport needs to know to be built. Distances in metres.
struct RunwaySpec: Equatable {
    var length: Double
    var width: Double
    /// e.g. "27L": painted on the end we take off from or land over.
    var ident: String
    var otherIdent: String
    /// Distance from the start of the runway to where the taxiway joins.
    var taxiwayAt: Double
    var turnRadius: Double
    /// Which side of the runway the terminal is on: 1 = right, -1 = left.
    var side = 1.0

    static func opposite(of ident: String) -> String {
        guard let number = Int(ident.prefix { $0.isNumber }) else { return "" }
        let other = (number + 17) % 36 + 1
        let side = ident.drop { $0.isNumber }
        let swapped = side == "L" ? "R" : (side == "R" ? "L" : String(side))
        return String(format: "%02d", other) + swapped
    }
}

/// Builds the world the plane flies through. Everything is in metres: x to the right of the
/// runway, y up, and the runway running from z = 0 towards -z.
enum FlightWorld {
    /// Flat things are painted in order, without depth: no flicker between the grass,
    /// the tarmac and the paint, however far away the camera is.
    static func layer(_ node: SCNNode, _ order: Int) -> SCNNode {
        node.renderingOrder = order
        node.castsShadow = false
        node.geometry?.materials.forEach {
            $0.writesToDepthBuffer = false
            $0.readsFromDepthBuffer = false
        }
        return node
    }

    private static func matte(_ contents: Any, roughness: Double = 0.95) -> SCNMaterial {
        Aircraft3D.pbr(diffuse: contents, metalness: 0, roughness: roughness)
    }

    private static func glowing(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        return m
    }

    // MARK: Ground

    static let fieldTile = 8_000.0
    private static let groundHalf = 64_000.0

    /// Farmland as seen from the air: a patchwork that repeats every 8 km.
    static func makeGround() -> SCNNode {
        let half = Float(groundHalf)
        let repeats = CGFloat(groundHalf * 2 / fieldTile)
        let positions = [SCNVector3(-half, 0, half), SCNVector3(half, 0, half), SCNVector3(half, 0, -half), SCNVector3(-half, 0, -half)]
        let up = [SCNVector3](repeating: SCNVector3(0, 1, 0), count: 4)
        let uvs = [CGPoint(x: 0, y: repeats), CGPoint(x: repeats, y: repeats), CGPoint(x: repeats, y: 0), CGPoint(x: 0, y: 0)]
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: up),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: [Int32]([0, 1, 2, 0, 2, 3]), primitiveType: .triangles)])
        let material = matte(fieldsImage())
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 8
        geometry.materials = [material]
        let node = layer(SCNNode(geometry: geometry), -120)
        // The bottom layer does fill the depth buffer, so the sky can never cover it.
        material.writesToDepthBuffer = true
        return node
    }

    private static func fieldsImage() -> UIImage {
        let side = 1024.0
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { ctx in
            var rng = SceneryRandom(7)
            UIColor(red: 0.30, green: 0.42, blue: 0.22, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let greens: [(Double, Double, Double)] = [(0.33, 0.46, 0.23), (0.27, 0.40, 0.19), (0.42, 0.50, 0.27),
                                                      (0.56, 0.53, 0.33), (0.24, 0.34, 0.18), (0.48, 0.45, 0.29)]
            // Rows of fields with uneven widths, separated by hedges.
            var y = 0.0
            while y < side {
                let rowHeight = min(side - y, rng.next(40, 105))
                var x = 0.0
                while x < side {
                    let width = min(side - x, rng.next(45, 170))
                    let c = greens[min(greens.count - 1, Int(rng.next(0, Double(greens.count))))]
                    let k = rng.next(0.9, 1.1)
                    UIColor(red: CGFloat(c.0 * k), green: CGFloat(c.1 * k), blue: CGFloat(c.2 * k), alpha: 1).setFill()
                    ctx.fill(CGRect(x: x + 1, y: y + 1, width: width - 1.5, height: rowHeight - 1.5))
                    // Plough lines.
                    UIColor(white: 0, alpha: 0.05).setFill()
                    var line = x + 4
                    while line < x + width - 4 {
                        ctx.fill(CGRect(x: line, y: y + 3, width: 1.5, height: rowHeight - 6))
                        line += 5
                    }
                    x += width
                }
                y += rowHeight
            }
            // Woods.
            for _ in 0..<26 {
                let cx = rng.next(30, side - 30), cy = rng.next(30, side - 30)
                for _ in 0..<40 {
                    let r = rng.next(3, 9)
                    UIColor(red: 0.13, green: CGFloat(rng.next(0.22, 0.30)), blue: 0.12, alpha: 1).setFill()
                    ctx.cgContext.fillEllipse(in: CGRect(x: cx + rng.next(-24, 24), y: cy + rng.next(-16, 16), width: r, height: r))
                }
            }
            // A road each way.
            UIColor(white: 0.55, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 700, width: side, height: 2))
            ctx.fill(CGRect(x: 300, y: 0, width: 2, height: side))
        }
    }

    /// Mown grass round the runway, with stripes and speckles so you can feel the speed.
    private static func grassImage() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).image { ctx in
            var rng = SceneryRandom(3)
            UIColor(red: 0.31, green: 0.44, blue: 0.21, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
            UIColor(red: 0.35, green: 0.48, blue: 0.24, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 256))
            for _ in 0..<5_000 {
                let light = rng.next(0, 1) > 0.5
                UIColor(red: light ? 0.45 : 0.20, green: light ? 0.55 : 0.32, blue: light ? 0.28 : 0.14, alpha: 0.35).setFill()
                ctx.fill(CGRect(x: rng.next(0, 512), y: rng.next(0, 512), width: rng.next(1, 4), height: rng.next(1, 4)))
            }
        }
    }

    private static func asphaltImage(base: Double) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { ctx in
            var rng = SceneryRandom(11)
            UIColor(white: CGFloat(base), alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            for _ in 0..<3_000 {
                UIColor(white: CGFloat(rng.next(base - 0.08, base + 0.1)), alpha: 0.5).setFill()
                ctx.fill(CGRect(x: rng.next(0, 256), y: rng.next(0, 256), width: rng.next(1, 3), height: rng.next(1, 3)))
            }
            UIColor(white: 0.05, alpha: 0.35).setFill()            // slab joints
            ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 2))
        }
    }

    // Drawn once and kept: making them mid-flight would cause a stutter.
    private static let grass = grassImage()
    private static let asphalt = asphaltImage(base: 0.22)

    /// A rectangle with a repeating texture, `tile` metres per repeat.
    private static func tiled(x: Double, z: Double, width: Double, length: Double, tile: Double, material: SCNMaterial) -> SCNNode {
        let x0 = Float(x - width / 2), x1 = Float(x + width / 2)
        let z0 = Float(z - length / 2), z1 = Float(z + length / 2)
        let u = CGFloat(width / tile), v = CGFloat(length / tile)
        let positions = [SCNVector3(x0, 0, z1), SCNVector3(x1, 0, z1), SCNVector3(x1, 0, z0), SCNVector3(x0, 0, z0)]
        let up = [SCNVector3](repeating: SCNVector3(0, 1, 0), count: 4)
        let uvs = [CGPoint(x: 0, y: v), CGPoint(x: u, y: v), CGPoint(x: u, y: 0), CGPoint(x: 0, y: 0)]
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: up),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: [Int32]([0, 1, 2, 0, 2, 3]), primitiveType: .triangles)])
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        material.diffuse.mipFilter = .linear
        material.diffuse.maxAnisotropy = 8
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    // MARK: Airport

    /// Swaps the made-up grass and trees for a faint grain over the satellite picture, so the
    /// ground still rushes past close to the wheels, where the picture is soft.
    static func usePhotoGround(_ airport: SCNNode) {
        for name in ["trees", "parallel"] {
            airport.childNode(withName: name, recursively: false)?.isHidden = true
        }
        guard let lawn = airport.childNode(withName: "lawn", recursively: false),
              let material = lawn.geometry?.firstMaterial else { return }
        material.diffuse.contents = grain
        material.blendMode = .alpha
    }

    private static let grain: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512), format: format).image { ctx in
            var rng = SceneryRandom(13)
            for _ in 0..<7_000 {
                let light = rng.next(0, 1) > 0.5
                UIColor(white: light ? 1 : 0, alpha: CGFloat(rng.next(0.03, 0.14))).setFill()
                ctx.fill(CGRect(x: rng.next(0, 508), y: rng.next(0, 508), width: rng.next(1, 5), height: rng.next(1, 5)))
            }
        }
    }()

    /// The curve the plane taxis along, as (x, z) points: off the apron, then onto the runway
    /// (or the same thing in reverse after landing). Always worked out for the right-hand side.
    static func taxiCurve(_ s: RunwaySpec, straight: Double = 260) -> [(x: Double, z: Double)] {
        var points: [(x: Double, z: Double)] = [(s.turnRadius + straight, -s.taxiwayAt), (s.turnRadius, -s.taxiwayAt)]
        for i in 1...16 {
            let a = Double(i) / 16 * Double.pi / 2
            points.append((s.turnRadius * (1 - sin(a)), -s.taxiwayAt - s.turnRadius * (1 - cos(a))))
        }
        return points
    }

    /// `arrival` flips the taxi curve, because the plane leaves the runway instead of joining it.
    static func makeAirport(_ s: RunwaySpec, arrival: Bool) -> SCNNode {
        let root = SCNNode()
        let len = s.length, half = s.width / 2
        let mid = -len / 2

        // Grass, tarmac and shoulders.
        let lawn = layer(tiled(x: 0, z: mid, width: 1_500, length: len + 1_600, tile: 60, material: matte(grass)), -98)
        lawn.name = "lawn"
        root.addChildNode(lawn)
        var shoulder = MeshBuilder()
        shoulder.flat(x: 0, z: mid, width: s.width + 14, length: len + 120)
        root.addChildNode(layer(shoulder.node(matte(UIColor(white: 0.30, alpha: 1))), -96))

        // Taxiway and apron.
        let straight = 260.0
        var curve = taxiCurve(s, straight: straight)
        if arrival {
            // Mirrored along the runway: rolls out first, then turns off to the right.
            curve = curve.map { (x: $0.x, z: -2 * s.taxiwayAt - $0.z) }
        }
        let sd = s.side
        curve = curve.map { (x: $0.x * sd, z: $0.z) }
        let taxiWidth = max(15, s.width * 0.5)
        let apronX = s.turnRadius + straight + 120
        var taxi = MeshBuilder()
        taxi.flat(x: sd * (apronX + half) / 2, z: -s.taxiwayAt, width: apronX - half + 30, length: taxiWidth)
        taxi.flat(x: sd * (apronX + 60), z: -s.taxiwayAt, width: 260, length: 560)
        taxi.ribbon(curve, width: taxiWidth)
        root.addChildNode(layer(taxi.node(matte(UIColor(white: 0.40, alpha: 1))), -95))
        // A long parallel taxiway joins everything up. The satellite picture has the real ones.
        var parallel = MeshBuilder()
        parallel.flat(x: sd * (s.turnRadius + 130), z: mid, width: taxiWidth, length: len)
        let madeUp = layer(parallel.node(matte(UIColor(white: 0.40, alpha: 1))), -96)
        madeUp.name = "parallel"
        root.addChildNode(madeUp)
        root.addChildNode(layer(tiled(x: 0, z: mid, width: s.width, length: len, tile: 24, material: matte(asphalt)), -94))

        // Rubber marks where planes touch down.
        var rubber = MeshBuilder()
        var rng = SceneryRandom(5)
        for _ in 0..<40 {
            let side = rng.next(0, 1) > 0.5 ? 1.0 : -1.0
            rubber.flat(x: side * rng.next(2.5, 6.5), z: -rng.next(270, 560), width: 0.7, length: rng.next(40, 110))
        }
        root.addChildNode(layer(rubber.node(matte(UIColor(white: 0.11, alpha: 1))), -93))

        // White paint.
        var paint = MeshBuilder()
        for side in [1.0, -1.0] { paint.flat(x: side * (half - 1.2), z: mid, width: 0.9, length: len) }
        var z = 90.0
        while z < len - 90 {
            paint.flat(x: 0, z: -z - 15, width: 0.9, length: 30)                     // centre line
            z += 50
        }
        let stripes = s.width > 40 ? 6 : (s.width > 25 ? 4 : 3)
        for end in [1.0, -1.0] {
            let at: (Double) -> Double = { end > 0 ? -$0 : -(len - $0) }
            for i in 0..<stripes {                                                     // "piano keys"
                let x = 2.2 + Double(i) * (half - 4) / Double(stripes)
                for side in [1.0, -1.0] { paint.flat(x: side * x, z: at(21), width: 1.8, length: 30) }
            }
            if len > 1_200 {
                for side in [1.0, -1.0] {
                    paint.flat(x: side * half * 0.45, z: at(320), width: half * 0.3, length: 45)        // aiming point
                    for i in 0..<3 {                                                                     // touchdown zone
                        paint.flat(x: side * (half * 0.35 + Double(i) * 2.6), z: at(165), width: 1.6, length: 22)
                        if i < 2 { paint.flat(x: side * (half * 0.35 + Double(i) * 2.6), z: at(480), width: 1.6, length: 22) }
                    }
                }
            }
        }
        root.addChildNode(layer(paint.node(matte(UIColor(white: 0.93, alpha: 1))), -92))

        // Runway numbers.
        for (text, end) in [(s.ident, 1.0), (s.otherIdent, -1.0)] where !text.isEmpty {
            var plate = MeshBuilder()
            let w = min(18, s.width * 0.5)
            plate.flat(x: 0, z: 0, width: w, length: w * 1.25)
            let node = layer(plate.node(matte(numberImage(text))), -91)
            node.position = SCNVector3(0, 0, Float(end > 0 ? -52 : -(len - 52)))
            node.eulerAngles.y = end > 0 ? 0 : .pi
            root.addChildNode(node)
        }

        // Yellow taxi line.
        var yellow = MeshBuilder()
        yellow.ribbon(curve, width: 0.8)
        root.addChildNode(layer(yellow.node(matte(UIColor(red: 0.98, green: 0.78, blue: 0.10, alpha: 1))), -90))

        addLights(to: root, spec: s, curve: curve)
        addBuildings(to: root, spec: s, apronX: apronX)
        return root
    }

    private static func numberImage(_ text: String) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 256, height: 320)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(white: 0.22, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let digits = String(text.prefix { $0.isNumber }), letter = String(text.drop { $0.isNumber })
            func draw(_ string: String, in rect: CGRect) {
                let font = UIFont.systemFont(ofSize: rect.height * 0.95, weight: .bold)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 0.95, alpha: 1)]
                let line = NSAttributedString(string: string, attributes: attributes)
                let s = line.size()
                line.draw(at: CGPoint(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2))
            }
            if letter.isEmpty {
                draw(digits, in: CGRect(x: 0, y: 60, width: 256, height: 200))
            } else {
                draw(digits, in: CGRect(x: 0, y: 5, width: 256, height: 160))
                draw(letter, in: CGRect(x: 0, y: 160, width: 256, height: 155))
            }
        }
    }

    private static func addLights(to root: SCNNode, spec s: RunwaySpec, curve: [(x: Double, z: Double)]) {
        let half = s.width / 2
        var white = MeshBuilder(), amber = MeshBuilder(), green = MeshBuilder(), red = MeshBuilder(), blue = MeshBuilder()
        var z = 0.0
        while z <= s.length {
            for side in [1.0, -1.0] {
                if z > s.length - 600 {
                    amber.box(x: side * (half + 1.5), y: 0.1, z: -z, width: 0.5, height: 0.45, length: 0.5)
                } else {
                    white.box(x: side * (half + 1.5), y: 0.1, z: -z, width: 0.5, height: 0.45, length: 0.5)
                }
            }
            z += 50
        }
        var x = -half
        while x <= half {
            green.box(x: x, y: 0.1, z: 3, width: 0.5, height: 0.4, length: 0.5)
            red.box(x: x, y: 0.1, z: -s.length - 3, width: 0.5, height: 0.4, length: 0.5)
            x += 3
        }
        // Approach lights leading in to the threshold.
        for i in 1...14 {
            let d = Double(i) * 30
            for k in -2...2 { white.box(x: Double(k) * 1.4, y: 0.6, z: d, width: 0.45, height: 0.4, length: 0.45) }
            if i == 10 { for k in -9...9 { white.box(x: Double(k) * 1.8, y: 0.6, z: d, width: 0.45, height: 0.4, length: 0.45) } }
        }
        // Glide-path lights beside the touchdown point: two white, two red.
        for i in 0..<4 {
            let px = -s.side * (half + 14 + Double(i) * 6)
            if i < 2 { white.box(x: px, y: 0.4, z: -300, width: 1.4, height: 0.9, length: 0.8) }
            else { red.box(x: px, y: 0.4, z: -300, width: 1.4, height: 0.9, length: 0.8) }
        }
        let edge = max(15, s.width * 0.5) / 2 + 1
        var tx = half + 25
        while tx < s.turnRadius + 260 {
            for side in [1.0, -1.0] { blue.box(x: s.side * tx, y: 0.1, z: -s.taxiwayAt + side * edge, width: 0.4, height: 0.4, length: 0.4) }
            tx += 22
        }
        let lights: [(MeshBuilder, UIColor)] = [
            (white, UIColor(red: 1, green: 0.98, blue: 0.88, alpha: 1)), (amber, UIColor(red: 1, green: 0.72, blue: 0.2, alpha: 1)),
            (green, UIColor(red: 0.2, green: 1, blue: 0.45, alpha: 1)), (red, UIColor(red: 1, green: 0.2, blue: 0.15, alpha: 1)),
            (blue, UIColor(red: 0.25, green: 0.45, blue: 1, alpha: 1))]
        for (mesh, color) in lights {
            let node = mesh.node(glowing(color))
            node.castsShadow = false
            root.addChildNode(node)
        }
    }

    private static var parked: [String: SCNNode] = [:]

    static func parkedModels(big: Bool) -> [Plane] {
        let names = big ? ["Airbus A320neo", "Boeing 737 MAX 8"] : ["Cessna 172", "Pilatus PC-12"]
        return names.compactMap { name in Plane.all.first { $0.name == name } }
    }

    /// One mesh per plane, made once and shared by every airport.
    static func parkedPlane(_ plane: Plane) -> SCNNode {
        if let known = parked[plane.name] { return known.clone() }
        let model = Aircraft3D.node(for: plane)
        Aircraft3D.setGear(model, plane: plane, amount: 1)
        let still = model.flattenedClone()
        parked[plane.name] = still
        return still.clone()
    }

    private static func addBuildings(to root: SCNNode, spec s: RunwaySpec, apronX: Double) {
        let wall = matte(UIColor(red: 0.80, green: 0.82, blue: 0.84, alpha: 1), roughness: 0.7)
        let roof = matte(UIColor(white: 0.52, alpha: 1))
        let glass = Aircraft3D.pbr(diffuse: UIColor(red: 0.18, green: 0.30, blue: 0.42, alpha: 1), metalness: 0.7, roughness: 0.12)
        let big = s.width > 40
        let sd = s.side
        let cx = apronX + 130, cz = -s.taxiwayAt
        var walls = MeshBuilder(), roofs = MeshBuilder(), windows = MeshBuilder()
        // Terminal with a glass front and a control tower.
        let tl = big ? 420.0 : 90.0, th = big ? 22.0 : 9.0
        walls.box(x: sd * (cx + 60), y: 0, z: cz, width: 70, height: th, length: tl)
        windows.box(x: sd * (cx + 24), y: th * 0.25, z: cz, width: 3, height: th * 0.5, length: tl * 0.96)
        roofs.box(x: sd * (cx + 58), y: th, z: cz, width: 84, height: 2, length: tl + 16)
        let towerZ = cz - tl / 2 - 70, towerH = big ? 62.0 : 20.0
        walls.box(x: sd * (cx + 40), y: 0, z: towerZ, width: 9, height: towerH, length: 9)
        windows.box(x: sd * (cx + 40), y: towerH, z: towerZ, width: 17, height: 6, length: 17)
        roofs.box(x: sd * (cx + 40), y: towerH + 6, z: towerZ, width: 20, height: 1.6, length: 20)
        // Hangars further along.
        for i in 0..<4 {
            let z = cz - tl / 2 - 190 - Double(i) * 105
            walls.box(x: sd * (cx + 50), y: 0, z: z, width: 70, height: big ? 24 : 11, length: 80)
            roofs.box(x: sd * (cx + 50), y: big ? 24 : 11, z: z, width: 74, height: 2.5, length: 84)
        }
        // Other planes at the gates, noses to the terminal, with covered bridges to the big ones.
        for (i, plane) in parkedModels(big: big).enumerated() {
            let L = plane.lengthM
            let gate: Double = big ? 75 + Double(i) * 68 : 24 + Double(i) * 20
            for way in [1.0, -1.0] {
                let copy = parkedPlane(plane)
                let gap = gate * way
                copy.scale = SCNVector3(Float(L), Float(L), Float(L))
                copy.position = SCNVector3(Float(sd * (cx + 14 - L / 2)),
                                           Float(-Aircraft3D.gearContact(for: plane).y * L), Float(cz + gap))
                copy.eulerAngles.y = Float(-sd * Double.pi / 2)
                root.addChildNode(copy)
                if big { walls.box(x: sd * (cx + 17), y: 4, z: cz + gap - 3.6 * sd, width: 14, height: 3, length: 3.4) }
            }
        }
        root.addChildNode(walls.node(wall))
        root.addChildNode(roofs.node(roof))
        root.addChildNode(windows.node(glass))

        // Trees along the far side of the runway and beyond the buildings.
        let leaf = SCNCone(topRadius: 0, bottomRadius: 5, height: 14)
        leaf.radialSegmentCount = 7
        leaf.materials = [matte(UIColor(red: 0.15, green: 0.29, blue: 0.14, alpha: 1))]
        let trees = SCNNode()
        var rng = SceneryRandom(21)
        for i in 0..<220 {
            let tree = SCNNode(geometry: leaf)
            let k = rng.next(0.6, 1.5)
            let x = i % 3 == 0 ? cx + rng.next(150, 420) : -rng.next(230, 620)
            tree.position = SCNVector3(Float(sd * x), Float(7 * k), Float(-rng.next(-500, s.length + 500)))
            tree.scale = SCNVector3(Float(k), Float(k), Float(k))
            trees.addChildNode(tree)
        }
        let wood = trees.flattenedClone()
        wood.name = "trees"
        root.addChildNode(wood)
    }

    // MARK: Clouds

    /// Soft, uneven puff made of overlapping blobs that fade to nothing.
    static func cloudImage(seed: UInt64) -> UIImage {
        let size = CGSize(width: 256, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            var rng = SceneryRandom(seed)
            let space = CGColorSpaceCreateDeviceRGB()
            for _ in 0..<34 {
                let x = rng.next(60, 196), r = rng.next(16, 40) * (1 - abs(x - 128) / 190)
                let y = rng.next(56, 82)
                let colors = [UIColor(white: 1, alpha: 0.30).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray
                if let g = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
                    let c = CGPoint(x: x, y: y)
                    ctx.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
                }
            }
        }
    }

    static func cloudMaterial(seed: UInt64) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = cloudImage(seed: seed)
        m.isDoubleSided = true
        m.writesToDepthBuffer = false
        m.blendMode = .alpha
        return m
    }
}
