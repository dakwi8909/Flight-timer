import SwiftUI

/// Top-down outline of a real aircraft, in a unit space where the fuselage runs
/// from the nose at y = 0 to the tail at y = 1 and x is across the wings.
/// All sizes are fractions of the aircraft's length, taken from real dimensions.
struct AircraftShapeSpec {
    enum Wing { case straight, swept, delta }

    struct Engine {
        /// Distance from the centre line.
        var x: Double
        /// Centre of the engine along the fuselage; nil = hung on the wing.
        var y: Double? = nil
    }

    var span: Double
    var fuselageWidth: Double
    var noseLength: Double
    var pointedNose = false
    var wing: Wing
    var wingRootY: Double
    var wingRootChord: Double
    var wingTipChord: Double
    var sweepDeg: Double
    var tailSpan: Double
    var tailRootY: Double
    var tailRootChord: Double
    var tailTipChord: Double
    var tailSweepDeg: Double
    var engines: [Engine] = []
    var engineLength = 0.1
    var engineWidth = 0.04
    /// Turboprop propellers on the engines.
    var propellers = false
    /// Single propeller on the nose.
    var noseProp = false
    var propRadius = 0.08

    /// Leading edge of the wing at distance x from the centre line.
    func wingLeadingEdge(atX x: Double) -> Double {
        wingRootY + max(0, x - fuselageWidth / 2) * tan(sweepDeg * .pi / 180)
    }
}

extension AircraftShapeSpec {
    static let cessna172 = AircraftShapeSpec(
        span: 1.33, fuselageWidth: 0.13, noseLength: 0.08, wing: .straight,
        wingRootY: 0.25, wingRootChord: 0.18, wingTipChord: 0.14, sweepDeg: 0,
        tailSpan: 0.41, tailRootY: 0.83, tailRootChord: 0.15, tailTipChord: 0.09, tailSweepDeg: 6,
        noseProp: true, propRadius: 0.11)

    static let pc12 = AircraftShapeSpec(
        span: 1.13, fuselageWidth: 0.11, noseLength: 0.09, wing: .straight,
        wingRootY: 0.33, wingRootChord: 0.15, wingTipChord: 0.07, sweepDeg: 2,
        tailSpan: 0.36, tailRootY: 0.86, tailRootChord: 0.11, tailTipChord: 0.06, tailSweepDeg: 15,
        noseProp: true, propRadius: 0.09)

    static let atr72 = AircraftShapeSpec(
        span: 1.0, fuselageWidth: 0.10, noseLength: 0.06, wing: .straight,
        wingRootY: 0.40, wingRootChord: 0.10, wingTipChord: 0.055, sweepDeg: 0,
        tailSpan: 0.27, tailRootY: 0.87, tailRootChord: 0.09, tailTipChord: 0.05, tailSweepDeg: 12,
        engines: [.init(x: 0.15)], engineLength: 0.13, engineWidth: 0.035,
        propellers: true, propRadius: 0.07)

    static let learjet75 = AircraftShapeSpec(
        span: 0.88, fuselageWidth: 0.09, noseLength: 0.12, wing: .swept,
        wingRootY: 0.40, wingRootChord: 0.17, wingTipChord: 0.06, sweepDeg: 14,
        tailSpan: 0.30, tailRootY: 0.87, tailRootChord: 0.09, tailTipChord: 0.05, tailSweepDeg: 30,
        engines: [.init(x: 0.075, y: 0.71)], engineLength: 0.15, engineWidth: 0.05)

    static let b737 = AircraftShapeSpec(
        span: 0.91, fuselageWidth: 0.095, noseLength: 0.06, wing: .swept,
        wingRootY: 0.36, wingRootChord: 0.19, wingTipChord: 0.04, sweepDeg: 25,
        tailSpan: 0.36, tailRootY: 0.83, tailRootChord: 0.12, tailTipChord: 0.04, tailSweepDeg: 30,
        engines: [.init(x: 0.13)], engineLength: 0.11, engineWidth: 0.05)

    static let a320 = AircraftShapeSpec(
        span: 0.95, fuselageWidth: 0.105, noseLength: 0.06, wing: .swept,
        wingRootY: 0.36, wingRootChord: 0.19, wingTipChord: 0.045, sweepDeg: 25,
        tailSpan: 0.33, tailRootY: 0.83, tailRootChord: 0.12, tailTipChord: 0.045, tailSweepDeg: 29,
        engines: [.init(x: 0.155)], engineLength: 0.12, engineWidth: 0.058)

    static let b787 = AircraftShapeSpec(
        span: 0.96, fuselageWidth: 0.09, noseLength: 0.05, wing: .swept,
        wingRootY: 0.34, wingRootChord: 0.17, wingTipChord: 0.035, sweepDeg: 32,
        tailSpan: 0.31, tailRootY: 0.84, tailRootChord: 0.10, tailTipChord: 0.04, tailSweepDeg: 35,
        engines: [.init(x: 0.155)], engineLength: 0.10, engineWidth: 0.05)

    static let a350 = AircraftShapeSpec(
        span: 0.97, fuselageWidth: 0.09, noseLength: 0.05, wing: .swept,
        wingRootY: 0.34, wingRootChord: 0.18, wingTipChord: 0.035, sweepDeg: 31,
        tailSpan: 0.30, tailRootY: 0.84, tailRootChord: 0.10, tailTipChord: 0.04, tailSweepDeg: 34,
        engines: [.init(x: 0.15)], engineLength: 0.10, engineWidth: 0.05)

    static let b747 = AircraftShapeSpec(
        span: 0.90, fuselageWidth: 0.085, noseLength: 0.06, wing: .swept,
        wingRootY: 0.33, wingRootChord: 0.19, wingTipChord: 0.04, sweepDeg: 37.5,
        tailSpan: 0.33, tailRootY: 0.83, tailRootChord: 0.11, tailTipChord: 0.04, tailSweepDeg: 37,
        engines: [.init(x: 0.14), .init(x: 0.27)], engineLength: 0.075, engineWidth: 0.035)

    static let a380 = AircraftShapeSpec(
        span: 1.10, fuselageWidth: 0.10, noseLength: 0.06, wing: .swept,
        wingRootY: 0.33, wingRootChord: 0.24, wingTipChord: 0.05, sweepDeg: 33.5,
        tailSpan: 0.42, tailRootY: 0.80, tailRootChord: 0.13, tailTipChord: 0.05, tailSweepDeg: 33,
        engines: [.init(x: 0.14), .init(x: 0.27)], engineLength: 0.08, engineWidth: 0.04)

    static let concorde = AircraftShapeSpec(
        span: 0.41, fuselageWidth: 0.05, noseLength: 0.16, pointedNose: true, wing: .delta,
        wingRootY: 0.32, wingRootChord: 0.65, wingTipChord: 0.05, sweepDeg: 0,
        tailSpan: 0, tailRootY: 0.9, tailRootChord: 0, tailTipChord: 0, tailSweepDeg: 0,
        engines: [.init(x: 0.05, y: 0.86), .init(x: 0.085, y: 0.87)],
        engineLength: 0.13, engineWidth: 0.03)
}

/// Draws the aircraft pointing up (north). Rotate it to the plane's heading.
struct AircraftView: View {
    let spec: AircraftShapeSpec
    var tint: Color = .blue

    var body: some View {
        Canvas { ctx, size in
            let s = spec
            let extent = max(s.span, 1.0)
            let scale = min(size.width, size.height) / extent
            let line = max(0.6, scale * 0.006)

            func p(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: size.width / 2 + x * scale, y: size.height / 2 + (y - 0.5) * scale)
            }
            /// Polygon for the right side, plus its mirror image on the left.
            func mirrored(_ pts: [(Double, Double)]) -> Path {
                var path = Path()
                for sign in [1.0, -1.0] {
                    path.move(to: p(sign * pts[0].0, pts[0].1))
                    for pt in pts.dropFirst() { path.addLine(to: p(sign * pt.0, pt.1)) }
                    path.closeSubpath()
                }
                return path
            }
            func draw(_ path: Path, fill: Color) {
                ctx.fill(path, with: .color(fill))
                ctx.stroke(path, with: .color(.black.opacity(0.45)), lineWidth: line)
            }

            let fw = s.fuselageWidth
            let wingColor = Color(white: 0.82)
            let bodyColor = Color(white: 0.97)
            let engineColor = Color(white: 0.4)

            // Horizontal tail.
            if s.tailSpan > 0 {
                let rootX = fw * 0.25
                let tipX = s.tailSpan / 2
                let tipLE = s.tailRootY + (tipX - rootX) * tan(s.tailSweepDeg * .pi / 180)
                draw(mirrored([(rootX, s.tailRootY), (tipX, tipLE),
                               (tipX, tipLE + s.tailTipChord), (rootX, s.tailRootY + s.tailRootChord)]),
                     fill: wingColor)
            }

            // Wings.
            let half = s.span / 2
            switch s.wing {
            case .straight, .swept:
                let tipLE = s.wingLeadingEdge(atX: half)
                draw(mirrored([(fw / 2, s.wingRootY), (half, tipLE),
                               (half, tipLE + s.wingTipChord), (fw / 2, s.wingRootY + s.wingRootChord)]),
                     fill: wingColor)
            case .delta:
                var path = Path()
                for sign in [1.0, -1.0] {
                    path.move(to: p(sign * fw / 2, s.wingRootY))
                    path.addQuadCurve(to: p(sign * half * 0.55, 0.70), control: p(sign * fw * 0.9, 0.52))
                    path.addQuadCurve(to: p(sign * half, 0.91), control: p(sign * half * 0.9, 0.80))
                    path.addLine(to: p(sign * half, 0.95))
                    path.addLine(to: p(sign * fw / 2, 0.97))
                    path.closeSubpath()
                }
                draw(path, fill: wingColor)
            }

            // Engines and propellers.
            for engine in s.engines {
                let centreY = engine.y
                    ?? s.wingLeadingEdge(atX: engine.x) + (s.propellers ? 0.1 : -0.1) * s.engineLength
                for sign in [1.0, -1.0] {
                    let c = p(sign * engine.x, centreY)
                    let rect = CGRect(x: c.x - s.engineWidth * scale / 2,
                                      y: c.y - s.engineLength * scale / 2,
                                      width: s.engineWidth * scale, height: s.engineLength * scale)
                    draw(Path(roundedRect: rect, cornerRadius: s.engineWidth * scale / 2), fill: engineColor)
                    if s.propellers {
                        let frontY = centreY - s.engineLength / 2 - 0.01
                        var blade = Path()
                        blade.move(to: p(sign * engine.x - s.propRadius, frontY))
                        blade.addLine(to: p(sign * engine.x + s.propRadius, frontY))
                        ctx.stroke(blade, with: .color(.black.opacity(0.7)), lineWidth: line * 2.5)
                    }
                }
            }

            // Fuselage.
            var fuselage = Path()
            let tailW = fw * 0.12
            fuselage.move(to: p(0, 0))
            if s.pointedNose {
                fuselage.addLine(to: p(fw / 2, s.noseLength))
            } else {
                fuselage.addQuadCurve(to: p(fw / 2, s.noseLength), control: p(fw / 2, 0))
            }
            fuselage.addLine(to: p(fw / 2, 0.70))
            fuselage.addQuadCurve(to: p(tailW, 1.0), control: p(fw / 2, 0.92))
            fuselage.addLine(to: p(-tailW, 1.0))
            fuselage.addQuadCurve(to: p(-fw / 2, 0.70), control: p(-fw / 2, 0.92))
            fuselage.addLine(to: p(-fw / 2, s.noseLength))
            if s.pointedNose {
                fuselage.addLine(to: p(0, 0))
            } else {
                fuselage.addQuadCurve(to: p(0, 0), control: p(-fw / 2, 0))
            }
            fuselage.closeSubpath()
            draw(fuselage, fill: bodyColor)

            // Livery stripe along the top of the fuselage.
            let stripe = Path(CGRect(x: p(-fw * 0.12, 0).x, y: p(0, s.noseLength + 0.04).y,
                                     width: fw * 0.24 * scale, height: (0.9 - s.noseLength - 0.04) * scale))
            ctx.fill(stripe, with: .color(tint))

            // Fin (vertical tail) seen from above.
            let finTop = s.wing == .delta ? 0.74 : s.tailRootY - 0.06
            let fin = Path(roundedRect: CGRect(x: p(-fw * 0.14, 0).x, y: p(0, finTop).y,
                                               width: fw * 0.28 * scale, height: (1.0 - finTop) * scale),
                           cornerRadius: fw * 0.14 * scale)
            draw(fin, fill: tint)

            // Cockpit windows.
            let cockpitY = s.pointedNose ? s.noseLength + 0.01 : s.noseLength * 0.55
            let windows = Path(roundedRect: CGRect(x: p(-fw * 0.32, 0).x, y: p(0, cockpitY).y,
                                                   width: fw * 0.64 * scale, height: max(1, 0.022 * scale)),
                               cornerRadius: 1)
            ctx.fill(windows, with: .color(Color(red: 0.1, green: 0.15, blue: 0.25)))

            // Nose propeller.
            if s.noseProp {
                var blade = Path()
                blade.move(to: p(-s.propRadius, -0.01))
                blade.addLine(to: p(s.propRadius, -0.01))
                ctx.stroke(blade, with: .color(.black.opacity(0.7)), lineWidth: line * 2.5)
                let spinner = CGRect(x: p(-0.02, 0).x, y: p(0, -0.025).y, width: 0.04 * scale, height: 0.04 * scale)
                ctx.fill(Path(ellipseIn: spinner), with: .color(tint))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))]) {
        ForEach(Plane.all) { plane in
            VStack {
                AircraftView(spec: plane.shape, tint: plane.tint).frame(width: 100, height: 100)
                Text(plane.name).font(.caption)
            }
        }
    }
    .padding()
}
