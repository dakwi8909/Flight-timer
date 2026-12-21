import SwiftUI
import SceneKit
import UIKit
import Metal
import simd

// MARK: - Extra 3D details per aircraft

/// Details the top-down outline doesn't capture: tail height and layout,
/// where the wings attach, fuselage height, the 747 hump, and so on.
struct Aircraft3DDetails {
    enum WingMount { case low, mid, high }
    enum EngineStyle { case underWingPod, rearFuselage, wingNacelleProp, concordeBox, none }

    var wingMount: WingMount = .low
    var dihedralDeg: Double = 5
    var engineStyle: EngineStyle = .underWingPod
    /// Fuselage height divided by width.
    var heightRatio: Double = 1.05
    /// 747 upper deck: how far back (fraction of length) the hump goes; 0 = none.
    var humpEnd: Double = 0
    var tTail = false
    /// Vertical fin height above the fuselage, fraction of length.
    var finHeight: Double = 0.17
    var finSweepDeg: Double = 40
    /// Number of propeller blades (0 = jet).
    var bladeCount = 0
    /// Few big windows (light aircraft) instead of a row of small ones.
    var bigWindows = false
    /// Where the tail cone starts to taper (fraction of the length from the nose).
    var tailStart: Double = 0.66
    /// Winglet height, fraction of length; 0 = none.
    var wingletHeight: Double = 0
    /// Bracing struts under a high wing (Cessna).
    var wingStruts = false
    /// Wing-to-body fairing bulge under a low wing (airliners).
    var bellyFairing = true

    static func forPlane(_ name: String) -> Aircraft3DDetails {
        var d = Aircraft3DDetails()
        switch name {
        case "Cessna 172":
            d.wingMount = .high; d.dihedralDeg = 1.7; d.engineStyle = .none; d.heightRatio = 1.25
            d.finHeight = 0.17; d.finSweepDeg = 35; d.bladeCount = 2; d.bigWindows = true
            d.tailStart = 0.42; d.wingStruts = true; d.bellyFairing = false
        case "Pilatus PC-12":
            d.wingMount = .low; d.dihedralDeg = 4; d.engineStyle = .none; d.heightRatio = 1.15
            d.tTail = true; d.finHeight = 0.15; d.finSweepDeg = 35; d.bladeCount = 5; d.bigWindows = true
            d.tailStart = 0.5; d.wingletHeight = 0.025; d.bellyFairing = false
        case "ATR 72":
            d.wingMount = .high; d.dihedralDeg = 1; d.engineStyle = .wingNacelleProp; d.heightRatio = 1.1
            d.tTail = true; d.finHeight = 0.15; d.finSweepDeg = 30; d.bladeCount = 6; d.bellyFairing = false
        case "Learjet 75":
            d.wingMount = .low; d.dihedralDeg = 3; d.engineStyle = .rearFuselage
            d.tTail = true; d.finHeight = 0.14; d.finSweepDeg = 42; d.tailStart = 0.62; d.wingletHeight = 0.03
        case "Boeing 737 MAX 8":
            d.wingletHeight = 0.035
        case "Airbus A320neo", "Airbus A350-900":
            d.wingletHeight = 0.03
        case "Boeing 747-8":
            d.humpEnd = 0.36; d.finHeight = 0.19
        case "Airbus A380":
            d.heightRatio = 1.32; d.finHeight = 0.19; d.wingletHeight = 0.015
        case "Concorde":
            d.wingMount = .low; d.dihedralDeg = 0; d.engineStyle = .concordeBox
            d.finHeight = 0.12; d.finSweepDeg = 55; d.tailStart = 0.75; d.bellyFairing = false
        default:
            break
        }
        return d
    }
}

// MARK: - Building the model

/// Builds a detailed 3D aircraft from its real proportions using SceneKit.
/// Model space: length 1, nose at z = -0.5, tail at z = +0.5, x to the right wing, y up.
enum Aircraft3D {
    private static var templates: [String: SCNNode] = [:]

    /// A fresh copy of the plane's model (geometry is shared, so this is cheap).
    static func node(for plane: Plane) -> SCNNode {
        let template: SCNNode
        if let cached = templates[plane.name] {
            template = cached
        } else {
            template = build(plane)
            templates[plane.name] = template
        }
        let copy = template.clone()
        startAnimations(in: copy)
        setWing(copy, flaps: 0, spoilers: 0)
        return copy
    }

    /// Flashing lights and spinning propellers. Started on each copy, because a clone
    /// isn't guaranteed to carry over actions running on the template.
    private static func startAnimations(in node: SCNNode) {
        node.enumerateHierarchy { child, _ in
            let name = child.name ?? ""
            if name == strobeName {
                child.removeAllActions()
                child.runAction(.repeatForever(.sequence([
                    .fadeIn(duration: 0.02), .wait(duration: 0.06), .fadeOut(duration: 0.02), .wait(duration: 1.1)
                ])))
            } else if name == beaconName {
                child.removeAllActions()
                child.runAction(.repeatForever(.sequence([
                    .fadeIn(duration: 0.1), .wait(duration: 0.15), .fadeOut(duration: 0.25), .wait(duration: 0.6)
                ])))
            } else if name == spinName {
                child.removeAllActions()
                child.runAction(.repeatForever(.rotateBy(x: 0, y: 0, z: CGFloat.pi * 2, duration: 0.35)))
            }
        }
    }

    private static let strobeName = "strobe"
    private static let beaconName = "beacon"
    private static let spinName = "spin"

    // Names of parts the view animates.
    static let gearName = "gear"
    static let propName = "prop"

    private static func build(_ plane: Plane) -> SCNNode {
        let s = plane.shape
        let d = Aircraft3DDetails.forPlane(plane.name)
        let tint = UIColor(plane.tint)
        let root = SCNNode()
        root.name = plane.name

        let R = s.fuselageWidth / 2
        let profile = FuselageProfile(spec: s, details: d)

        // Materials.
        // Glossy clear-coated paint on the body and livery, bare grey metal on the wings.
        let body = glossy(UIColor(white: 0.96, alpha: 1))
        let bellyMat = pbr(diffuse: UIColor(white: 0.84, alpha: 1), metalness: 0.25, roughness: 0.4)
        let windowMat = glossy(UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1))
        windowMat.metalness.contents = NSNumber(value: 0.2)
        windowMat.roughness.contents = NSNumber(value: 0.08)
        windowMat.clearCoat.contents = NSNumber(value: 1.0)
        let wingMat = pbr(diffuse: UIColor(white: 0.78, alpha: 1), metalness: 0.4, roughness: 0.42)
        let tintMat = glossy(tint)
        let engineMat: SCNMaterial
        if plane.name == "Concorde" {
            engineMat = pbr(diffuse: UIColor(white: 0.7, alpha: 1), metalness: 0.6, roughness: 0.35)
        } else {
            engineMat = glossy(tint.blended(with: .white, 0.1))
        }
        let darkMat = pbr(diffuse: UIColor(white: 0.06, alpha: 1), metalness: 0.3, roughness: 0.55)
        let metalMat = pbr(diffuse: UIColor(white: 0.75, alpha: 1), metalness: 0.95, roughness: 0.22)
        let tyreMat = pbr(diffuse: UIColor(white: 0.07, alpha: 1), metalness: 0, roughness: 0.85)
        let doorMat = pbr(diffuse: UIColor(white: 0.82, alpha: 1), metalness: 0.1, roughness: 0.4)

        // Fuselage.
        let fuselage = SCNNode(geometry: fuselageGeometry(profile))
        fuselage.geometry?.materials = [body]
        root.addChildNode(fuselage)

        // Livery painted on as thin layers that follow the fuselage surface.
        // Angles: 0 = right side, π/2 = top, π = left side, 3π/2 = belly.
        let nose = profile.noseLength
        func paint(_ t0: Double, _ t1: Double, _ a0: Double, _ a1: Double, _ material: SCNMaterial, lift: Double = 1.004) {
            let strip = SCNNode(geometry: surfaceStrip(profile, t0: t0, t1: t1, angle0: a0, angle1: a1, lift: lift))
            strip.geometry?.materials = [material]
            root.addChildNode(strip)
        }
        func addPart(_ geometry: SCNGeometry, _ material: SCNMaterial) {
            root.addChildNode(part(geometry, material))
        }
        let airliner = !d.bigWindows && !s.pointedNose
        paint(nose * 0.9, d.tailStart + 0.1, .pi + 0.95, 2 * .pi - 0.95, bellyMat, lift: 1.003)   // grey belly
        if airliner {
            // Tail swoosh rising from the belly to the crown under the fin, as on many real liveries.
            let swooshTop: (Double) -> Double = { t in
                -Double.pi / 2 + Double.pi * Aircraft3D.smoothstep(0.5, 0.93, t)
            }
            addPart(surfaceBand(profile, t0: 0.5, t1: 0.995,
                                angle0: { _ in -Double.pi / 2 - 0.001 }, angle1: swooshTop, lift: 1.008), tintMat)
            addPart(surfaceBand(profile, t0: 0.5, t1: 0.995,
                                angle0: { t in Double.pi - swooshTop(t) }, angle1: { _ in 1.5 * Double.pi + 0.001 },
                                lift: 1.008), tintMat)
            paint(nose * 1.2, 0.6, -0.16, -0.1, tintMat, lift: 1.006)                    // cheat-line, right
            paint(nose * 1.2, 0.6, .pi + 0.1, .pi + 0.16, tintMat, lift: 1.006)          // cheat-line, left
        } else {
            let lineStart = nose * 0.75
            paint(lineStart, 0.9, -0.16, -0.06, tintMat, lift: 1.006)                    // cheat-line, right
            paint(lineStart, 0.9, .pi + 0.06, .pi + 0.16, tintMat, lift: 1.006)          // cheat-line, left
            paint(0.86, 0.995, 0.1, .pi - 0.1, tintMat, lift: 1.005)                     // tail cone
        }
        if d.bigWindows {
            let k = d.tailStart / 0.5
            for (t0, t1) in [(0.25 * k, 0.33 * k), (0.345 * k, 0.43 * k)] {
                paint(t0, t1, 0.12, 0.62, windowMat, lift: 1.008)
                paint(t0, t1, .pi - 0.62, .pi - 0.12, windowMat, lift: 1.008)
            }
        } else {
            // Passenger windows as separate panes, with the doors at either end.
            let windowsEnd = s.pointedNose ? 0.78 : d.tailStart + 0.08
            let pitch = 0.0105, pane = 0.0055
            addPart(windowRow(profile, t0: nose + 0.035, t1: windowsEnd, pitch: pitch, width: pane,
                              angle0: 0.16, angle1: 0.34, lift: 1.008), windowMat)
            addPart(windowRow(profile, t0: nose + 0.035, t1: windowsEnd, pitch: pitch, width: pane,
                              angle0: .pi - 0.34, angle1: .pi - 0.16, lift: 1.008), windowMat)
            for t in [nose + 0.012, windowsEnd + 0.012] {
                paint(t, t + 0.012, -0.5, 0.45, doorMat, lift: 1.005)
                paint(t, t + 0.012, .pi - 0.45, .pi + 0.5, doorMat, lift: 1.005)
            }
            if d.humpEnd > 0 {                                                            // 747 upper deck
                addPart(windowRow(profile, t0: nose * 1.4, t1: d.humpEnd - 0.07, pitch: pitch, width: pane,
                                  angle0: 0.8, angle1: 0.95, lift: 1.008), windowMat)
                addPart(windowRow(profile, t0: nose * 1.4, t1: d.humpEnd - 0.07, pitch: pitch, width: pane,
                                  angle0: .pi - 0.95, angle1: .pi - 0.8, lift: 1.008), windowMat)
            }
            if plane.name == "Airbus A380" {                                              // A380 upper deck
                addPart(windowRow(profile, t0: nose + 0.05, t1: 0.72, pitch: pitch, width: pane,
                                  angle0: 0.72, angle1: 0.86, lift: 1.008), windowMat)
                addPart(windowRow(profile, t0: nose + 0.05, t1: 0.72, pitch: pitch, width: pane,
                                  angle0: .pi - 0.86, angle1: .pi - 0.72, lift: 1.008), windowMat)
            }
        }
        // Cockpit: windscreen wrapping round the front, then the side windows.
        if s.pointedNose {
            paint(nose * 0.82, nose, .pi / 2 - 0.7, .pi / 2 + 0.7, windowMat, lift: 1.008)
        } else if d.bigWindows {
            paint(nose * 0.95, nose * 1.25, .pi / 2 - 1.0, .pi / 2 + 1.0, windowMat, lift: 1.008)
        } else {
            let w0 = nose * 0.58, w1 = nose * 0.74
            paint(w0, w1, 0.42, .pi - 0.42, windowMat, lift: 1.008)
            paint(w1 + nose * 0.02, nose * 0.86, 0.38, 0.8, windowMat, lift: 1.008)
            paint(w1 + nose * 0.02, nose * 0.86, .pi - 0.8, .pi - 0.38, windowMat, lift: 1.008)
        }

        // Wings.
        let wingY: Double
        switch d.wingMount {
        case .low: wingY = -profile.height(atZ: 0) * 0.62
        case .mid: wingY = 0
        case .high: wingY = profile.height(atZ: 0) * 0.86
        }
        let half = s.span / 2
        let wingRootX = R * 0.3          // root buried inside the fuselage
        var deltaOutline: [(Double, Double)] = []   // (x, z) for Concorde's right wing
        if s.wing == .delta {
            // Concorde's curved (ogival) delta, sampled.
            var pts: [(Double, Double)] = [(R * 0.5, s.wingRootY)]
            pts.append(contentsOf: quadCurve((R * 0.5, s.wingRootY), (s.fuselageWidth * 0.9, 0.52), (half * 0.55, 0.70)))
            pts.append(contentsOf: quadCurve((half * 0.55, 0.70), (half * 0.9, 0.80), (half, 0.91)))
            pts.append((half, 0.95))
            pts.append((R * 0.5, 0.97))
            deltaOutline = pts
        }
        for side in [1.0, -1.0] {
            let pivot = SCNNode()
            pivot.position = SCNVector3(0, Float(wingY), 0)
            pivot.eulerAngles.z = Float(side * d.dihedralDeg * .pi / 180)
            root.addChildNode(pivot)
            if s.wing == .delta {
                let wing = slab(outline: deltaOutline.map { (side * $0.0, $0.1 - 0.5) }, thickness: 0.012)
                wing.geometry?.materials = [wingMat]
                pivot.addChildNode(wing)
            } else {
                // Tapered wing with a real aerofoil section: thick at the root, thin at the tip.
                let tipLE = s.wingLeadingEdge(atX: half)
                let wing = part(wingGeometry(side: side, x0: wingRootX, le0: s.wingRootY - 0.5, chord0: s.wingRootChord,
                                             x1: half, le1: tipLE - 0.5, chord1: s.wingTipChord,
                                             thickness0: 0.14, thickness1: 0.10), wingMat)
                pivot.addChildNode(wing)
                addMovingSurfaces(to: pivot, side: side, spec: s, rootX: R * 1.25, half: half,
                                  spoilers: plane.seats > 60 && !s.propellers, material: wingMat)
                if d.wingletHeight > 0 {
                    let c = s.wingTipChord
                    let winglet = part(wingGeometry(side: 1, x0: 0, le0: tipLE - 0.5, chord0: c,
                                                    x1: d.wingletHeight, le1: tipLE - 0.5 + c * 0.75, chord1: c * 0.35,
                                                    thickness0: 0.09, thickness1: 0.08), wingMat)
                    winglet.position = SCNVector3(Float(side * half * 0.998), 0, 0)
                    winglet.eulerAngles.z = Float(Double.pi / 2 - side * 0.2)   // standing up, canted outwards
                    pivot.addChildNode(winglet)
                }
            }

            // Wingtip navigation light: green on the right, red on the left; white strobe.
            let tipZ = (s.wing == .delta ? 0.93 : s.wingLeadingEdge(atX: half) + s.wingTipChord * 0.5) - 0.5
            let light = SCNNode(geometry: SCNSphere(radius: 0.008))
            light.geometry?.materials = [emissive(side > 0 ? .green : .red)]
            light.position = SCNVector3(Float(side * half), 0, Float(tipZ))
            pivot.addChildNode(light)
            let strobe = SCNNode(geometry: SCNSphere(radius: 0.007))
            strobe.geometry?.materials = [emissive(.white)]
            strobe.position = SCNVector3(Float(side * half), 0, Float(tipZ + 0.012))
            strobe.name = strobeName
            pivot.addChildNode(strobe)
        }
        /// Height of the wing's centre plane at x (the wing pivots about the centre line).
        func wingHeight(atX x: Double) -> Double {
            wingY + abs(x) * tan(d.dihedralDeg * .pi / 180)
        }
        /// Half the wing's thickness at x.
        func wingHalfThickness(atX x: Double) -> Double {
            let f = min(1, max(0, (abs(x) - wingRootX) / (half - wingRootX)))
            let chord = s.wingRootChord + (s.wingTipChord - s.wingRootChord) * f
            return chord * (0.14 - 0.04 * f) / 2
        }

        // Wing-to-body fairing: the bulge under the centre of a low-winged airliner.
        if d.bellyFairing && d.wingMount == .low && s.wing != .delta {
            let fairing = part(SCNSphere(radius: 1), body)
            fairing.scale = SCNVector3(Float(R), Float(profile.height(atZ: 0) * 0.42), Float(s.wingRootChord * 0.75))
            fairing.position = SCNVector3(0, Float(wingY + 0.002), Float(s.wingRootY + s.wingRootChord * 0.45 - 0.5))
            root.addChildNode(fairing)
        }
        // Bracing struts under a high wing.
        if d.wingStruts {
            let strutZ = s.wingRootY + s.wingRootChord * 0.3 - 0.5
            let strutX = half * 0.48
            for side in [1.0, -1.0] {
                let from = SCNVector3(Float(side * R * 0.8), Float(-profile.height(atZ: strutZ) * 0.55), Float(strutZ))
                let to = SCNVector3(Float(side * strutX), Float(wingHeight(atX: strutX) - wingHalfThickness(atX: strutX)),
                                    Float(strutZ))
                root.addChildNode(rod(from: from, to: to, radius: 0.0035, material: wingMat))
            }
        }

        // Vertical fin: a tapered aerofoil stood upright, with a dorsal fillet.
        let finH = d.finHeight
        let finSweepTan = tan(d.finSweepDeg * .pi / 180)
        var finRootChord: Double = max(0.1, s.tailRootChord * 1.5, s.wing == .delta ? 0.22 : 0)
        var finRootZ: Double = 0.5 - finRootChord - 0.01
        var finTipChord: Double = finRootChord * (d.tTail ? 0.75 : 0.42)
        var finSweep: Double = finH * finSweepTan
        if d.tTail {
            // The tip sits right under the tailplane, which stays where the top-down outline has it.
            let tipLE = s.tailRootY - 0.5 - s.tailRootChord * 0.05
            finTipChord = s.tailRootChord * 1.1
            finRootZ = max(0.2, tipLE - finH * finSweepTan)
            finRootChord = 0.49 - finRootZ
            finSweep = tipLE - finRootZ
        }
        let finBaseY = profile.top(atZ: finRootZ + finRootChord / 2) - 0.012
        let fin = part(wingGeometry(side: 1, x0: finBaseY - 0.01, le0: finRootZ, chord0: finRootChord,
                                    x1: finBaseY + finH, le1: finRootZ + finSweep, chord1: finTipChord,
                                    thickness0: 0.12, thickness1: 0.10), tintMat)
        fin.eulerAngles.z = .pi / 2          // span axis x becomes y
        root.addChildNode(fin)
        let filletZ = finRootZ - finRootChord * 0.45
        let filletOutline: [(Double, Double)] = [   // (z, y)
            (filletZ, profile.top(atZ: filletZ) - 0.003),
            (finRootZ + finRootChord * 0.25, finBaseY + finH * 0.22),
            (finRootZ + finRootChord * 0.4, finBaseY)
        ]
        let fillet = verticalSlab(outline: filletOutline, thickness: max(0.006, s.fuselageWidth * 0.08))
        fillet.geometry?.materials = [tintMat]
        root.addChildNode(fillet)

        // Red beacon on top of the fuselage.
        let beacon = SCNNode(geometry: SCNSphere(radius: 0.007))
        beacon.geometry?.materials = [emissive(.red)]
        beacon.position = SCNVector3(0, Float(profile.top(atZ: -0.05) + 0.004), -0.05)
        beacon.name = beaconName
        root.addChildNode(beacon)

        // Horizontal tail.
        if s.tailSpan > 0 {
            let sweepTan = tan(s.tailSweepDeg * .pi / 180)
            let outlineRootX = s.fuselageWidth * 0.25
            let tailRootX = d.tTail ? 0 : s.fuselageWidth * 0.15
            let tipX = s.tailSpan / 2
            let tipLE = s.tailRootY + (tipX - outlineRootX) * sweepTan
            let rootLE = s.tailRootY - (outlineRootX - tailRootX) * sweepTan
            let y = d.tTail ? finBaseY + finH : profile.centre(atZ: s.tailRootY + s.tailRootChord * 0.5 - 0.5)
            let tailDihedral: Double = (d.tTail ? 1.0 : 6.0) * .pi / 180
            for side in [1.0, -1.0] {
                // Dihedral goes on a pivot: setting eulerAngles.z on the laid-flat slab itself
                // turned the tailplane within its own plane instead of tilting it up.
                let pivot = SCNNode()
                pivot.position = SCNVector3(0, Float(y), 0)
                pivot.eulerAngles.z = Float(side * tailDihedral)
                let tail = part(wingGeometry(side: side, x0: tailRootX, le0: rootLE - 0.5, chord0: s.tailRootChord,
                                             x1: tipX, le1: tipLE - 0.5, chord1: s.tailTipChord,
                                             thickness0: 0.11, thickness1: 0.09), d.tTail ? tintMat : wingMat)
                pivot.addChildNode(tail)
                root.addChildNode(pivot)
            }
        }

        // Engines.
        let er = s.engineWidth / 2
        for engine in s.engines {
            // Jet pods hang well ahead of the wing; prop nacelles sit on it.
            let engineShift: Double = (s.propellers ? 0.1 : -0.22) * s.engineLength
            let wingEngineY: Double = s.wingLeadingEdge(atX: engine.x) + engineShift
            let zCentre: Double = (engine.y ?? wingEngineY) - 0.5
            for side in [1.0, -1.0] {
                let x = side * engine.x
                let y: Double
                switch d.engineStyle {
                case .underWingPod: y = wingHeight(atX: x) - wingHalfThickness(atX: x) * 0.6 - er * 1.12
                case .wingNacelleProp: y = wingHeight(atX: x) - er * 0.35
                case .rearFuselage: y = profile.centre(atZ: zCentre) + profile.height(atZ: zCentre) * 0.35
                case .concordeBox: y = wingHeight(atX: x) - er * 0.9
                case .none: y = wingY
                }
                let nacelle: SCNNode
                if d.engineStyle == .concordeBox {
                    let box = SCNBox(width: CGFloat(s.engineWidth), height: CGFloat(s.engineWidth * 0.9),
                                     length: CGFloat(s.engineLength), chamferRadius: CGFloat(er * 0.3))
                    box.materials = [engineMat]
                    nacelle = SCNNode(geometry: box)
                } else {
                    nacelle = SCNNode()
                    fillPod(nacelle, radius: er, length: s.engineLength, isProp: s.propellers,
                            paint: engineMat, metal: metalMat, dark: darkMat)
                }
                nacelle.position = SCNVector3(Float(x), Float(y), Float(zCentre))
                root.addChildNode(nacelle)

                // Pylon joining the pod to the wing.
                if d.engineStyle == .underWingPod {
                    let pylon = SCNNode(geometry: SCNBox(width: CGFloat(er * 0.35), height: CGFloat(er * 1.2),
                                                         length: CGFloat(s.engineLength * 0.7), chamferRadius: 0.001))
                    pylon.geometry?.materials = [wingMat]
                    pylon.position = SCNVector3(Float(x), Float(y + er * 0.9), Float(zCentre + s.engineLength * 0.1))
                    root.addChildNode(pylon)
                }
                if d.engineStyle == .rearFuselage {
                    let pylon = SCNNode(geometry: SCNBox(width: CGFloat(abs(engine.x)), height: CGFloat(er * 0.4),
                                                         length: CGFloat(s.engineLength * 0.5), chamferRadius: 0.001))
                    pylon.geometry?.materials = [wingMat]
                    pylon.position = SCNVector3(Float(x / 2), Float(y), Float(zCentre))
                    root.addChildNode(pylon)
                }
                if s.propellers {
                    let prop = propeller(blades: d.bladeCount, radius: s.propRadius, hub: er * 0.7,
                                         spinner: tintMat, blade: darkMat)
                    prop.position = SCNVector3(Float(x), Float(y), Float(zCentre - s.engineLength / 2 - 0.006))
                    root.addChildNode(prop)
                }
            }
        }
        if s.noseProp {
            let prop = propeller(blades: d.bladeCount, radius: s.propRadius, hub: R * 0.35,
                                 spinner: tintMat, blade: darkMat)
            prop.position = SCNVector3(0, Float(profile.centre(atZ: -0.5)), -0.507)
            root.addChildNode(prop)
        }

        addLandingGear(to: root, plane: plane, details: d, profile: profile, wingY: wingY,
                       metal: metalMat, tyre: tyreMat, panel: body)

        return root
    }

    // MARK: Landing gear

    static let wheelName = "wheel"
    static let noseLegName = "legNose"
    static let rightLegName = "legRight"
    static let leftLegName = "legLeft"
    static let rightDoorName = "doorRight"
    static let leftDoorName = "doorLeft"

    /// Where the main wheels touch the ground, in model space.
    struct GearContact {
        var y: Double
        var z: Double
    }
    private static var contacts: [String: GearContact] = [:]

    static func gearContact(for plane: Plane) -> GearContact {
        if contacts[plane.name] == nil { _ = node(for: plane) }
        return contacts[plane.name] ?? GearContact(y: -0.09, z: 0.05)
    }

    /// Light aircraft keep their wheels down all the time.
    static func hasFixedGear(_ plane: Plane) -> Bool { plane.name == "Cessna 172" }

    /// Each leg hangs from a hinge, so it can really swing up into the plane.
    private static func addLandingGear(to root: SCNNode, plane: Plane, details d: Aircraft3DDetails,
                                       profile: FuselageProfile, wingY: Double,
                                       metal: SCNMaterial, tyre: SCNMaterial, panel: SCNMaterial) {
        let s = plane.shape
        let R: Double = s.fuselageWidth / 2
        let gear = SCNNode()
        gear.name = gearName
        root.addChildNode(gear)
        let wheelR: Double = max(0.012, s.fuselageWidth * 0.145)

        // Long enough to keep the belly, engines and propellers off the ground.
        var lowest: Double = profile.centre(atZ: 0) - profile.height(atZ: 0) - wheelR * 1.5
        let er: Double = s.engineWidth / 2
        for engine in s.engines {
            let rise: Double = engine.x * tan(d.dihedralDeg * .pi / 180)
            if d.engineStyle == .underWingPod {
                lowest = min(lowest, wingY + rise - er * 2.4 - 0.022)
            } else if d.engineStyle == .wingNacelleProp {
                lowest = min(lowest, wingY + rise - s.propRadius - 0.02)
            }
        }
        if s.wing == .delta { lowest = min(lowest, wingY - s.engineWidth - 0.05) }     // Concorde stands tall
        if s.noseProp { lowest = min(lowest, profile.centre(atZ: -0.5) - s.propRadius - 0.02) }
        let groundY: Double = lowest

        let chrome = pbr(diffuse: UIColor(white: 0.92, alpha: 1), metalness: 1, roughness: 0.12)
        let hubMat = pbr(diffuse: UIColor(white: 0.62, alpha: 1), metalness: 0.7, roughness: 0.35)

        /// `axles` along the leg's truck, two wheels on each axle when `twin`.
        func leg(name: String, hinge: SCNVector3, footX: Double, axles: Int, twin: Bool, scale k: Double, door: Double) {
            let pivot = SCNNode()
            pivot.name = name
            pivot.position = hinge
            gear.addChildNode(pivot)
            let r: Double = wheelR * k
            let foot = SCNVector3(Float(footX) - hinge.x, Float(groundY + r) - hinge.y, 0)
            let knee = SCNVector3(foot.x * 0.55, foot.y * 0.55, 0)
            pivot.addChildNode(rod(from: SCNVector3(0, 0, 0), to: knee, radius: r * 0.24, material: metal))
            pivot.addChildNode(rod(from: knee, to: foot, radius: r * 0.15, material: chrome))
            // Drag brace and torque link.
            pivot.addChildNode(rod(from: SCNVector3(0, foot.y * 0.05, Float(r * 1.9)), to: knee, radius: r * 0.09, material: metal))
            let elbow = SCNVector3(foot.x * 0.8, foot.y * 0.8, Float(r * 0.5))
            pivot.addChildNode(rod(from: knee, to: elbow, radius: r * 0.07, material: metal))
            pivot.addChildNode(rod(from: elbow, to: foot, radius: r * 0.07, material: metal))
            let track: Double = twin ? r * 0.62 : 0
            for a in 0..<axles {
                let z: Double = (Double(a) - Double(axles - 1) / 2) * r * 2.25
                if twin {
                    pivot.addChildNode(rod(from: SCNVector3(foot.x - Float(track), foot.y, Float(z)),
                                           to: SCNVector3(foot.x + Float(track), foot.y, Float(z)),
                                           radius: r * 0.16, material: metal))
                }
                for side in (twin ? [1.0, -1.0] : [0.0]) {
                    let wheel = SCNNode()
                    wheel.name = wheelName
                    wheel.position = SCNVector3(foot.x + Float(side * track), foot.y, Float(z))
                    let width: Double = r * (twin ? 0.62 : 0.72)
                    let rubber = SCNCylinder(radius: CGFloat(r), height: CGFloat(width))
                    let rubberNode = part(rubber, tyre)
                    rubberNode.eulerAngles.z = .pi / 2
                    wheel.addChildNode(rubberNode)
                    let hub = part(SCNCylinder(radius: CGFloat(r * 0.55), height: CGFloat(width * 1.06)), hubMat)
                    hub.eulerAngles.z = .pi / 2
                    wheel.addChildNode(hub)
                    // Bolts, so you can see the wheel turning.
                    for b in 0..<5 {
                        let angle: Double = Double(b) / 5 * 2 * Double.pi
                        let bolt = part(SCNCylinder(radius: CGFloat(r * 0.09), height: CGFloat(width * 1.12)), tyre)
                        bolt.eulerAngles.z = .pi / 2
                        bolt.position = SCNVector3(0, Float(cos(angle) * r * 0.34), Float(sin(angle) * r * 0.34))
                        wheel.addChildNode(bolt)
                    }
                    pivot.addChildNode(wheel)
                }
            }
            if axles > 1 {
                let half = Float(Double(axles - 1) / 2 * r * 2.25)
                pivot.addChildNode(rod(from: SCNVector3(foot.x, foot.y, -half), to: SCNVector3(foot.x, foot.y, half),
                                       radius: r * 0.2, material: metal))
            }
            // Door panel carried on the outside of the main legs.
            if door != 0 {
                let height: Double = Double(abs(foot.y)) * 0.5
                let panelNode = part(SCNBox(width: CGFloat(r * 0.12), height: CGFloat(height),
                                            length: CGFloat(r * 1.9), chamferRadius: CGFloat(r * 0.05)), panel)
                panelNode.position = SCNVector3(foot.x * 0.3 + Float(door * r * 0.45), foot.y * 0.32, 0)
                pivot.addChildNode(panelNode)
            }
        }

        let big = plane.seats > 60
        let noseZ: Double = -0.5 + max(0.08, s.noseLength * (s.pointedNose ? 1.9 : 1.6))
        let noseBelly: Double = profile.centre(atZ: noseZ) - profile.height(atZ: noseZ)
        leg(name: noseLegName, hinge: SCNVector3(0, Float(noseBelly + wheelR * 0.5), Float(noseZ)),
            footX: 0, axles: 1, twin: big, scale: 0.82, door: 0)
        // Landing and taxi light on the nose leg's hinge line.
        let lamp = part(SCNSphere(radius: CGFloat(wheelR * 0.22)), emissive(UIColor(red: 1, green: 0.97, blue: 0.85, alpha: 1)))
        gear.childNode(withName: noseLegName, recursively: false)?.addChildNode(lamp)
        lamp.position = SCNVector3(0, Float(-wheelR * 1.0), Float(-wheelR * 0.35))

        let mainZ: Double = (s.wing == .delta ? 0.66 : s.wingRootY + s.wingRootChord * 0.8) - 0.5
        let high = d.wingMount == .high
        let mainX: Double = high ? R * 1.75 : max(R * 1.25, s.span * 0.085)
        let hingeX: Double = high ? R * 0.75 : mainX
        let hingeY: Double = high ? profile.centre(atZ: mainZ) - profile.height(atZ: mainZ) * 0.55
                                  : wingY + mainX * tan(d.dihedralDeg * .pi / 180)
        let axles = plane.seats > 500 ? 3 : (plane.seats > 250 || plane.name == "Concorde" ? 2 : 1)
        let fixed = hasFixedGear(plane)
        for side in [1.0, -1.0] {
            leg(name: side > 0 ? rightLegName : leftLegName,
                hinge: SCNVector3(Float(side * hingeX), Float(hingeY), Float(mainZ)),
                footX: side * mainX, axles: axles, twin: big, scale: 1, door: fixed ? 0 : side)
        }
        if plane.name == "Airbus A380" || plane.name == "Boeing 747-8" {
            for side in [1.0, -1.0] {
                leg(name: side > 0 ? rightLegName : leftLegName,
                    hinge: SCNVector3(Float(side * R * 0.5), Float(-profile.height(atZ: mainZ) * 0.8), Float(mainZ + 0.055)),
                    footX: side * R * 0.5, axles: 2, twin: true, scale: 1, door: 0)
            }
        }
        // Nose-wheel doors, hinged along each side of the bay.
        if !fixed {
            for side in [1.0, -1.0] {
                let hinge = SCNNode()
                hinge.name = side > 0 ? rightDoorName : leftDoorName
                hinge.position = SCNVector3(Float(side * wheelR * 0.75), Float(noseBelly + wheelR * 0.12), Float(noseZ))
                let doorNode = part(SCNBox(width: CGFloat(wheelR * 0.75), height: CGFloat(wheelR * 0.08),
                                           length: CGFloat(wheelR * 2.6), chamferRadius: CGFloat(wheelR * 0.03)), panel)
                doorNode.position = SCNVector3(Float(-side * wheelR * 0.37), 0, 0)
                hinge.addChildNode(doorNode)
                gear.addChildNode(hinge)
            }
        }
        contacts[plane.name] = GearContact(y: groundY, z: mainZ)
    }

    /// Moves the landing gear: 1 = down and locked, 0 = stowed behind closed doors.
    static func setGear(_ root: SCNNode, plane: Plane, amount: Double) {
        let a = hasFixedGear(plane) ? 1 : min(1, max(0, amount))
        guard let gear = root.childNode(withName: gearName, recursively: true) else { return }
        let swing = Float((1 - smoothstep(0, 1, a)) * 1.5)
        let size = Float(0.55 + 0.45 * smoothstep(0, 0.4, a))       // tucks in as it reaches the bay
        let door = Float(1.5 * smoothstep(0, 0.2, a))
        for child in gear.childNodes {
            switch child.name ?? "" {
            case noseLegName: child.eulerAngles.x = swing            // swings forwards
            case rightLegName: child.eulerAngles.z = -swing          // main legs fold inwards
            case leftLegName: child.eulerAngles.z = swing
            case rightDoorName:
                child.eulerAngles.z = door
                continue
            case leftDoorName:
                child.eulerAngles.z = -door
                continue
            default: continue
            }
            child.scale = SCNVector3(size, size, size)
            child.isHidden = a < 0.03
        }
    }

    /// Rolls every wheel to the given angle (radians).
    static func setWheels(_ wheels: [SCNNode], angle: Double) {
        for wheel in wheels { wheel.eulerAngles.x = Float(-angle.truncatingRemainder(dividingBy: 2 * .pi)) }
    }

    static func wheels(in root: SCNNode) -> [SCNNode] {
        root.childNodes(passingTest: { node, _ in node.name == wheelName })
    }

    // MARK: Flaps and spoilers

    private static let flapName = "flap"
    private static let spoilerName = "spoiler"

    /// Flaps that slide back and down from the trailing edge, and spoilers on top of the wing.
    private static func addMovingSurfaces(to pivot: SCNNode, side: Double, spec s: AircraftShapeSpec, rootX: Double,
                                          half: Double, spoilers: Bool, material: SCNMaterial) {
        /// Leading edge and chord of the wing at x, in model space.
        func section(_ x: Double) -> (le: Double, chord: Double) {
            let f = min(1, max(0, x / half))
            return (s.wingLeadingEdge(atX: x) - 0.5, s.wingRootChord + (s.wingTipChord - s.wingRootChord) * f)
        }
        func surface(_ name: String, x0: Double, x1: Double, at: Double, size: Double, y: Double, thickness: Double) {
            let a = section(x0), b = section(x1)
            let z0: Double = a.le + a.chord * at
            let z1: Double = b.le + b.chord * at
            let hinge = SCNNode()                          // lined up with the swept hinge line
            hinge.position = SCNVector3(Float(side * x0), Float(a.chord * y), Float(z0))
            hinge.eulerAngles.y = Float(-side * atan((z1 - z0) / (x1 - x0)))
            let length: Double = sqrt((x1 - x0) * (x1 - x0) + (z1 - z0) * (z1 - z0))
            let panel = part(wingGeometry(side: side, x0: 0, le0: 0, chord0: a.chord * size,
                                          x1: length, le1: 0, chord1: b.chord * size,
                                          thickness0: thickness, thickness1: thickness), material)
            panel.name = name
            hinge.addChildNode(panel)
            pivot.addChildNode(hinge)
        }
        surface(flapName, x0: rootX, x1: half * 0.38, at: 0.74, size: 0.25, y: -0.004, thickness: 0.1)
        surface(flapName, x0: half * 0.42, x1: half * 0.7, at: 0.74, size: 0.25, y: -0.004, thickness: 0.1)
        if spoilers {
            surface(spoilerName, x0: half * 0.3, x1: half * 0.62, at: 0.58, size: 0.15, y: 0.03, thickness: 0.04)
        }
    }

    /// `flaps` and `spoilers` run from 0 (tucked away) to 1 (fully out).
    static func setWing(_ root: SCNNode, flaps: Double, spoilers: Double) {
        root.enumerateHierarchy { node, _ in
            if node.name == flapName {
                node.eulerAngles.x = Float(flaps * 0.6)
                node.position.z = Float(flaps * 0.014)
            } else if node.name == spoilerName {
                node.eulerAngles.x = Float(-spoilers * 0.85)
                node.isHidden = spoilers < 0.01
            }
        }
    }

    // MARK: Engine pods

    /// A pod turned on a lathe: rounded intake lip, bulging cowl, exhaust and a spinning fan.
    private static func fillPod(_ pod: SCNNode, radius r: Double, length L: Double, isProp: Bool,
                                paint: SCNMaterial, metal: SCNMaterial, dark: SCNMaterial) {
        func ring(_ points: [(Double, Double)], _ material: SCNMaterial) {
            pod.addChildNode(part(lathe(points.map { (-L / 2 + $0.0 * L, $0.1 * r) }), material))
        }
        if isProp {
            ring([(0, 0.5), (0.04, 0.78), (0.14, 0.96), (0.35, 1.0), (0.65, 0.92), (0.9, 0.6), (1.0, 0.3), (1.02, 0)], paint)
            return
        }
        ring([(0.025, 0.95), (0.08, 1.0), (0.25, 1.03), (0.55, 0.98), (0.8, 0.86), (1.0, 0.68), (0.97, 0.6)], paint)
        ring([(0.16, 0.8), (0.1, 0.8), (0.03, 0.82), (0, 0.88), (0.025, 0.95)], metal)                  // intake lip
        ring([(0.95, 0.62), (1.0, 0.5), (1.14, 0.12), (1.17, 0)], metal)                                // exhaust cone
        let back = part(SCNCylinder(radius: CGFloat(r * 0.82), height: 0.001), dark)
        back.eulerAngles.x = .pi / 2
        back.position = SCNVector3(0, 0, Float(-L / 2 + 0.17 * L))
        pod.addChildNode(back)
        // Fan: twisted blades round a spinner, turning all the time.
        let fan = SCNNode()
        fan.name = spinName
        fan.position = SCNVector3(0, 0, Float(-L / 2 + 0.13 * L))
        for i in 0..<14 {
            let arm = SCNNode()
            arm.eulerAngles.z = Float(Double(i) / 14 * 2 * .pi)
            let blade = part(SCNBox(width: CGFloat(r * 0.2), height: CGFloat(r * 0.72), length: CGFloat(r * 0.02), chamferRadius: 0), metal)
            blade.position = SCNVector3(0, Float(r * 0.42), 0)
            blade.eulerAngles.y = 0.6
            arm.addChildNode(blade)
            fan.addChildNode(arm)
        }
        let spinner = part(SCNCone(topRadius: 0, bottomRadius: CGFloat(r * 0.24), height: CGFloat(r * 0.4)), dark)
        spinner.eulerAngles.x = -.pi / 2
        spinner.position = SCNVector3(0, 0, Float(-r * 0.15))
        fan.addChildNode(spinner)
        pod.addChildNode(fan)
    }

    /// Surface of revolution round the z axis from (z, radius) points.
    private static func lathe(_ points: [(Double, Double)]) -> SCNGeometry {
        let around = 32
        var positions: [SCNVector3] = []
        for (z, r) in points {
            for j in 0..<around {
                let a = Double(j) / Double(around) * 2 * Double.pi
                positions.append(SCNVector3(Float(max(r, 0.00001) * cos(a)), Float(max(r, 0.00001) * sin(a)), Float(z)))
            }
        }
        var indices: [Int32] = []
        for i in 0..<(points.count - 1) {
            for j in 0..<around {
                let k = (j + 1) % around
                let a = Int32(i * around + j), b = Int32(i * around + k)
                let c = Int32((i + 1) * around + j), e = Int32((i + 1) * around + k)
                indices += [a, b, c, b, e, c]
            }
        }
        return meshGeometry(positions, indices)
    }

    // MARK: Geometry helpers

    /// A node showing `geometry` in `material`.
    private static func part(_ geometry: SCNGeometry, _ material: SCNMaterial) -> SCNNode {
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// Triangle mesh with smooth normals averaged from the faces round each vertex.
    private static func meshGeometry(_ positions: [SCNVector3], _ indices: [Int32]) -> SCNGeometry {
        var normals = [SCNVector3](repeating: SCNVector3(0, 0, 0), count: positions.count)
        var k = 0
        while k + 2 < indices.count {
            let i0 = Int(indices[k]), i1 = Int(indices[k + 1]), i2 = Int(indices[k + 2])
            let e1: SCNVector3 = positions[i1] - positions[i0]
            let e2: SCNVector3 = positions[i2] - positions[i0]
            let n: SCNVector3 = e1.cross(e2)
            normals[i0] = normals[i0] + n
            normals[i1] = normals[i1] + n
            normals[i2] = normals[i2] + n
            k += 3
        }
        let unit: [SCNVector3] = normals.map { $0.normalized }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: unit)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    /// A tapered wing, tailplane or fin with a real aerofoil section (NACA 4-digit thickness).
    /// Span runs along x from x0 to x1 (mirrored when `side` is -1), chord along z from the
    /// leading edge, thickness along y. Thickness values are fractions of the local chord.
    private static func wingGeometry(side: Double, x0: Double, le0: Double, chord0: Double,
                                     x1: Double, le1: Double, chord1: Double,
                                     thickness0: Double, thickness1: Double) -> SCNGeometry {
        let m = 14, stations = 8
        var cs: [Double] = []
        for k in 0...m { cs.append(0.5 - 0.5 * cos(Double(k) / Double(m) * Double.pi)) }
        func halfThickness(_ c: Double, _ th: Double) -> Double {
            let c2: Double = c * c
            let poly: Double = 0.2969 * sqrt(c) - 0.126 * c - 0.3516 * c2 + 0.2843 * c2 * c - 0.1036 * c2 * c2
            return 5 * th * poly
        }
        let ring = 2 * m
        var positions: [SCNVector3] = []
        for i in 0...stations {
            let f = Double(i) / Double(stations)
            let x: Double = side * (x0 + (x1 - x0) * f)
            let le: Double = le0 + (le1 - le0) * f
            let chord: Double = chord0 + (chord1 - chord0) * f
            let th: Double = thickness0 + (thickness1 - thickness0) * f
            for k in 0...m {                                       // upper surface, front to back
                let c = cs[k]
                let camber: Double = 0.012 * th * chord * sin(c * Double.pi)
                let y: Double = halfThickness(c, th) * chord + camber
                positions.append(SCNVector3(Float(x), Float(y), Float(le + c * chord)))
            }
            for k in stride(from: m - 1, through: 1, by: -1) {     // lower surface, back to front
                let c = cs[k]
                let camber: Double = 0.012 * th * chord * sin(c * Double.pi)
                let y: Double = -halfThickness(c, th) * chord + camber
                positions.append(SCNVector3(Float(x), Float(y), Float(le + c * chord)))
            }
        }
        var indices: [Int32] = []
        let flip = side < 0     // mirroring reverses the winding; keep faces pointing outwards
        func tri(_ a: Int, _ b: Int, _ c: Int) {
            if flip {
                indices += [Int32(a), Int32(c), Int32(b)]
            } else {
                indices += [Int32(a), Int32(b), Int32(c)]
            }
        }
        for i in 0..<stations {
            for k in 0..<ring {
                let a = i * ring + k
                let b = i * ring + (k + 1) % ring
                tri(a, b, a + ring)
                tri(b, b + ring, a + ring)
            }
        }
        // Tip cap, with its own vertices so it is shaded flat.
        let base = positions.count
        let tip = stations * ring
        for k in 0..<ring { positions.append(positions[tip + k]) }
        for k in 0..<m {
            let u0 = base + k, u1 = base + k + 1
            let l0 = base + (ring - k) % ring, l1 = base + (ring - k - 1) % ring
            tri(u0, u1, l0)
            tri(u1, l1, l0)
        }
        return meshGeometry(positions, indices)
    }

    /// A thin round bar between two points.
    private static func rod(from a: SCNVector3, to b: SCNVector3, radius: Double, material: SCNMaterial) -> SCNNode {
        let dir: SCNVector3 = b - a
        let node = part(SCNCylinder(radius: CGFloat(radius), height: CGFloat(dir.length)), material)
        node.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
        // A bar looks the same both ways up, so always point it upwards: turning "up" into
        // exactly "down" has no single answer.
        let sign: Float = dir.y < 0 ? -1 : 1
        let axis = simd_normalize(simd_float3(dir.x * sign, dir.y * sign, dir.z * sign))
        node.simdOrientation = simd_quatf(from: simd_float3(0, 1, 0), to: axis)
        return node
    }

    private static func quadCurve(_ a: (Double, Double), _ c: (Double, Double), _ b: (Double, Double)) -> [(Double, Double)] {
        (1...10).map { (i: Int) -> (Double, Double) in
            let t = Double(i) / 10
            let x = (1 - t) * (1 - t) * a.0 + 2 * (1 - t) * t * c.0 + t * t * b.0
            let y = (1 - t) * (1 - t) * a.1 + 2 * (1 - t) * t * c.1 + t * t * b.1
            return (x, y)
        }
    }

    /// A flat part (wing, tailplane) from its outline in the x/z plane, with rounded edges.
    private static func slab(outline: [(Double, Double)], thickness: Double) -> SCNNode {
        let path = UIBezierPath()
        for (i, p) in outline.enumerated() {
            let pt = CGPoint(x: p.0, y: -p.1)      // path y = -z
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.close()
        path.flatness = 0.0005
        let shape = SCNShape(path: path, extrusionDepth: CGFloat(thickness))
        shape.chamferRadius = CGFloat(thickness * 0.45)
        let node = SCNNode(geometry: shape)
        node.eulerAngles.x = -.pi / 2                  // lay it flat: extrusion becomes vertical
        return node
    }

    /// An upright part (fin) from its outline in the z/y plane.
    private static func verticalSlab(outline: [(Double, Double)], thickness: Double) -> SCNNode {
        let path = UIBezierPath()
        for (i, p) in outline.enumerated() {
            let pt = CGPoint(x: -p.0, y: p.1)      // path x = -z, path y = y
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.close()
        path.flatness = 0.0005
        let shape = SCNShape(path: path, extrusionDepth: CGFloat(thickness))
        shape.chamferRadius = CGFloat(thickness * 0.45)
        let node = SCNNode(geometry: shape)
        node.eulerAngles.y = .pi / 2                   // stand it up: extrusion becomes sideways
        return node
    }

    private static func propeller(blades: Int, radius: Double, hub: Double,
                                  spinner: SCNMaterial, blade: SCNMaterial) -> SCNNode {
        let prop = SCNNode()
        prop.name = propName
        let cone = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: CGFloat(hub), height: CGFloat(hub * 2)))
        cone.geometry?.materials = [spinner]
        cone.eulerAngles.x = -.pi / 2                  // point forward (-z)
        prop.addChildNode(cone)
        let spin = SCNNode()
        for i in 0..<max(blades, 2) {
            let b = SCNNode(geometry: SCNBox(width: CGFloat(radius * 0.13), height: CGFloat(radius),
                                             length: 0.002, chamferRadius: 0.001))
            b.geometry?.materials = [blade]
            b.pivot = SCNMatrix4MakeTranslation(0, Float(-radius / 2), 0)
            b.eulerAngles.z = Float(Double(i) / Double(max(blades, 2)) * 2 * .pi)
            spin.addChildNode(b)
        }
        // Faint disc so the spinning prop reads as a blur, like on camera.
        let disc = SCNNode(geometry: SCNCylinder(radius: CGFloat(radius), height: 0.001))
        let discMat = SCNMaterial()
        discMat.diffuse.contents = UIColor(white: 0.1, alpha: 0.18)
        discMat.lightingModel = .constant
        disc.geometry?.materials = [discMat]
        disc.eulerAngles.x = .pi / 2
        prop.addChildNode(disc)
        spin.name = spinName
        prop.addChildNode(spin)
        return prop
    }

    // MARK: Fuselage

    /// Width, height and centre-line of the fuselage along its length.
    struct FuselageProfile {
        let spec: AircraftShapeSpec
        let details: Aircraft3DDetails

        var radius: Double { spec.fuselageWidth / 2 }
        /// Length of the curved nose section (fraction of the length).
        var noseLength: Double { spec.pointedNose ? spec.noseLength * 1.2 : spec.noseLength * 1.8 }

        /// t = 0 at the nose, 1 at the tail. Returns (half width, half height, centre y).
        func at(_ t: Double) -> (Double, Double, Double) {
            let R = radius
            let H = R * details.heightRatio
            let nose = noseLength
            var hw: Double = R
            var top: Double = H
            var bottom: Double = -H
            if t < nose {
                let s = t / nose
                if spec.pointedNose {
                    let f = pow(s, 0.85)
                    hw = R * f; top = H * f; bottom = -H * f
                } else {
                    // Airliner nose: the tip sits low, the top slopes back gently to the
                    // windscreen and the chin is fuller.
                    let tipY = -H * 0.3
                    hw = R * ellipse(s * 1.05)
                    top = tipY + (H - tipY) * pow(ellipse(s), 1.35)
                    bottom = tipY - (H + tipY) * ellipse(s * 1.25)
                }
            }
            let tailStart = details.tailStart
            if t > tailStart {
                // Tail cone: the belly sweeps up, the crown stays nearly level, ending in a small APU cone.
                let s = (t - tailStart) / (1 - tailStart)
                hw = R * (1 - 0.86 * pow(s, 1.5))
                top = H * (1 - 0.48 * s * s)
                bottom = -H + H * 1.32 * pow(s, 1.3)
            }
            var hh: Double = (top - bottom) / 2
            var cy: Double = (top + bottom) / 2
            // 747 upper deck hump.
            if details.humpEnd > 0 && t < details.humpEnd {
                let rise = smoothstep(nose * 0.6, nose * 1.6, t) * (1 - smoothstep(details.humpEnd - 0.1, details.humpEnd, t))
                hh += R * 0.42 * rise
                cy += R * 0.42 * rise
                hw = max(hw, 0)
            }
            if t <= 0 || t >= 1 { hw = 0; hh = 0 }   // closed at both ends
            return (max(hw, 0.0001), max(hh, 0.0001), cy)
        }

        private func ellipse(_ s: Double) -> Double {
            let c = min(1, max(0, s))
            return sqrt(max(0, 1 - (1 - c) * (1 - c)))
        }

        private func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
            let t = min(1, max(0, (x - a) / (b - a)))
            return t * t * (3 - 2 * t)
        }

        func t(forZ z: Double) -> Double { min(1, max(0, z + 0.5)) }
        func height(atZ z: Double) -> Double { at(t(forZ: z)).1 }
        func centre(atZ z: Double) -> Double { at(t(forZ: z)).2 }
        func top(atZ z: Double) -> Double { let p = at(t(forZ: z)); return p.2 + p.1 }
    }

    private static func fuselageGeometry(_ profile: FuselageProfile) -> SCNGeometry {
        let rings = 90, around = 40
        var positions: [SCNVector3] = []
        positions.reserveCapacity((rings + 1) * (around + 1))
        for i in 0...rings {
            // More rings near the nose and tail where the shape changes fastest.
            let u = Double(i) / Double(rings)
            let t = u < 0.5 ? 0.5 * pow(u * 2, 1.4) : 1 - 0.5 * pow((1 - u) * 2, 1.2)
            let (hw, hh, cy) = profile.at(t)
            for j in 0...around {
                let φ = Double(j) / Double(around) * 2 * .pi
                let px = Float(hw * cos(φ)), py = Float(cy + hh * sin(φ)), pz = Float(t - 0.5)
                positions.append(SCNVector3(px, py, pz))
            }
        }
        // Normals from neighbouring points.
        var normals = [SCNVector3](repeating: SCNVector3(0, 0, -1), count: positions.count)
        let w = around + 1
        for i in 0...rings {
            for j in 0...around {
                let jp = j == around ? 1 : j + 1, jm = j == 0 ? around - 1 : j - 1
                let ip = min(rings, i + 1), im = max(0, i - 1)
                let a = positions[i * w + jp] - positions[i * w + jm]
                let b = positions[ip * w + j] - positions[im * w + j]
                let n = a.cross(b)
                if n.length > 1e-9 { normals[i * w + j] = n.normalized }
            }
        }
        var indices: [Int32] = []
        indices.reserveCapacity(rings * around * 6)
        for i in 0..<rings {
            for j in 0..<around {
                let a = Int32(i * w + j), b = Int32((i + 1) * w + j)
                indices += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions),
                                             SCNGeometrySource(normals: normals)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        return geometry
    }

    /// A patch of paint lying just above the fuselage surface, between two
    /// positions along the length (t, 0 = nose) and two angles around it.
    private static func surfaceStrip(_ profile: FuselageProfile, t0: Double, t1: Double,
                                     angle0: Double, angle1: Double, lift: Double) -> SCNGeometry {
        let along = max(2, Int((t1 - t0) * 120)), around = max(2, Int(abs(angle1 - angle0) * 10))
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        for i in 0...along {
            let t = t0 + (t1 - t0) * Double(i) / Double(along)
            let (hw, hh, cy) = profile.at(t)
            for j in 0...around {
                let a = angle0 + (angle1 - angle0) * Double(j) / Double(around)
                let px = Float(hw * lift * cos(a)), py = Float(cy + hh * lift * sin(a)), pz = Float(t - 0.5)
                positions.append(SCNVector3(px, py, pz))
                let nx = Float(cos(a) / hw), ny = Float(sin(a) / hh)
                normals.append(SCNVector3(nx, ny, Float(0)).normalized)
            }
        }
        var indices: [Int32] = []
        let w = around + 1
        for i in 0..<along {
            for j in 0..<around {
                let a = Int32(i * w + j), b = Int32((i + 1) * w + j)
                indices += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    /// Like `surfaceStrip`, but the angle limits may change along the length (for swooshes).
    private static func surfaceBand(_ profile: FuselageProfile, t0: Double, t1: Double,
                                    angle0: (Double) -> Double, angle1: (Double) -> Double,
                                    lift: Double) -> SCNGeometry {
        let along = max(2, Int((t1 - t0) * 160))
        let mid = (t0 + t1) / 2
        let w0: Double = abs(angle1(t0) - angle0(t0))
        let w1: Double = abs(angle1(mid) - angle0(mid))
        let w2: Double = abs(angle1(t1) - angle0(t1))
        // Dense enough round the body that the paint never dips under the fuselage's facets.
        let around = max(2, Int((max(w0, w1, w2) * 8).rounded(.up)))
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        for i in 0...along {
            let t = t0 + (t1 - t0) * Double(i) / Double(along)
            let (hw, hh, cy) = profile.at(t)
            let a0 = angle0(t), a1 = angle1(t)
            for j in 0...around {
                let a = a0 + (a1 - a0) * Double(j) / Double(around)
                let px = Float(hw * lift * cos(a)), py = Float(cy + hh * lift * sin(a)), pz = Float(t - 0.5)
                positions.append(SCNVector3(px, py, pz))
                let nx = Float(cos(a) / hw), ny = Float(sin(a) / hh)
                normals.append(SCNVector3(nx, ny, Float(0)).normalized)
            }
        }
        var indices: [Int32] = []
        let w = around + 1
        for i in 0..<along {
            for j in 0..<around {
                let a = Int32(i * w + j), b = Int32((i + 1) * w + j)
                indices += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    /// A row of separate window panes on the fuselage, as one geometry.
    private static func windowRow(_ profile: FuselageProfile, t0: Double, t1: Double, pitch: Double, width: Double,
                                  angle0: Double, angle1: Double, lift: Double) -> SCNGeometry {
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var indices: [Int32] = []
        var t = t0
        while t + width <= t1 {
            let corners: [(Double, Double)] = [(t, angle0), (t + width, angle0), (t, angle1), (t + width, angle1)]
            let first = Int32(positions.count)
            for (tt, a) in corners {
                let (hw, hh, cy) = profile.at(tt)
                let px = Float(hw * lift * cos(a)), py = Float(cy + hh * lift * sin(a)), pz = Float(tt - 0.5)
                positions.append(SCNVector3(px, py, pz))
                let nx = Float(cos(a) / hw), ny = Float(sin(a) / hh)
                normals.append(SCNVector3(nx, ny, Float(0)).normalized)
            }
            indices += [first, first + 2, first + 1, first + 1, first + 2, first + 3]
            t += pitch
        }
        if indices.isEmpty { return SCNGeometry() }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    // MARK: Materials

    /// Glossy clear-coated paint.
    private static func glossy(_ color: UIColor) -> SCNMaterial {
        let m = pbr(diffuse: color, metalness: 0.0, roughness: 0.32)
        m.clearCoat.contents = NSNumber(value: 0.7)
        m.clearCoatRoughness.contents = NSNumber(value: 0.12)
        return m
    }

    static func pbr(diffuse: Any, metalness: Double, roughness: Double) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = diffuse
        m.metalness.contents = NSNumber(value: metalness)
        m.roughness.contents = NSNumber(value: roughness)
        m.isDoubleSided = true
        return m
    }

    static func emissive(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.emission.contents = color
        return m
    }

    // MARK: Scene

    /// A scene with sky lighting, ready for one aircraft.
    static func makeScene() -> (scene: SCNScene, holder: SCNNode, camera: SCNNode) {
        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        scene.lightingEnvironment.contents = skyImage
        scene.lightingEnvironment.intensity = 0.75   // was 1.4: sun + sky + ambient clipped the white paint flat

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1000
        sun.light?.color = UIColor(white: 1, alpha: 1)
        sun.eulerAngles = SCNVector3(-1.0, 0.6, 0)
        scene.rootNode.addChildNode(sun)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 60
        scene.rootNode.addChildNode(ambient)

        let holder = SCNNode()
        scene.rootNode.addChildNode(holder)

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = 0.75
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 20
        scene.rootNode.addChildNode(camera)
        return (scene, holder, camera)
    }

    /// Soft sky gradient used for reflections on the metal and paint.
    private static let skyImage: UIImage = {
        let size = CGSize(width: 256, height: 128)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            // Blue sky, bright horizon, darker ground so bellies and undersides read as shaded.
            let colors = [UIColor(red: 0.40, green: 0.60, blue: 0.92, alpha: 1).cgColor,
                          UIColor(red: 0.94, green: 0.96, blue: 0.98, alpha: 1).cgColor,
                          UIColor(red: 0.67, green: 0.67, blue: 0.63, alpha: 1).cgColor,
                          UIColor(red: 0.25, green: 0.28, blue: 0.25, alpha: 1).cgColor] as CFArray
            let stops: [CGFloat] = [0, 0.48, 0.55, 1]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: stops) {
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
        }
    }()

    /// Points the camera at the plane: `elevationDeg` 90 = straight down (map not tilted).
    static func aim(_ camera: SCNNode, elevationDeg: Double, scale: Double) {
        let e = elevationDeg * .pi / 180
        camera.position = SCNVector3(0, Float(5 * sin(e)), Float(5 * cos(e)))
        camera.eulerAngles = SCNVector3(Float(-e), 0, 0)
        camera.camera?.orthographicScale = scale
    }

    /// Turns the plane: yaw relative to the screen's up direction, nose-up pitch, bank (right wing down).
    static func orient(_ node: SCNNode, yawDeg: Double, pitchDeg: Double, bankDeg: Double) {
        let yaw = SCNMatrix4MakeRotation(Float(-yawDeg * .pi / 180), 0, 1, 0)
        let pitch = SCNMatrix4MakeRotation(Float(pitchDeg * .pi / 180), 1, 0, 0)
        let bank = SCNMatrix4MakeRotation(Float(-bankDeg * .pi / 180), 0, 0, 1)
        // Apply bank, then pitch, then yaw.
        node.transform = SCNMatrix4Mult(SCNMatrix4Mult(bank, pitch), yaw)
    }

    // MARK: Pictures for the plane list

    private static var snapshots: [String: UIImage] = [:]

    /// A rendered 3/4 view of the plane, cached.
    static func snapshot(for plane: Plane, size: CGFloat = 180) -> UIImage? {
        if let image = snapshots[plane.name] { return image }
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let (scene, holder, camera) = makeScene()
        let model = node(for: plane)
        holder.addChildNode(model)
        orient(holder, yawDeg: -120, pitchDeg: 0, bankDeg: 0)
        aim(camera, elevationDeg: 28, scale: 0.62 * max(1, plane.shape.span))
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let image = renderer.snapshot(atTime: 0, with: CGSize(width: size, height: size),
                                      antialiasingMode: .multisampling4X)
        snapshots[plane.name] = image
        return image
    }
}

// MARK: - SwiftUI views

/// The live 3D plane on the map.
struct Aircraft3DView: UIViewRepresentable {
    let plane: Plane
    /// Heading relative to the top of the screen, degrees.
    let yawDeg: Double
    let pitchDeg: Double
    let bankDeg: Double
    /// Map tilt: 0 = looking straight down.
    let mapPitchDeg: Double
    /// 1 = wheels down, 0 = stowed.
    let gear: Double

    final class Coordinator {
        let scene: SCNScene
        let holder: SCNNode
        let camera: SCNNode
        var planeName = ""
        var gear = -1.0

        init() {
            let made = Aircraft3D.makeScene()
            scene = made.scene
            holder = made.holder
            camera = made.camera
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: nil)
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.camera
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.isUserInteractionEnabled = false
        view.rendersContinuously = true
        view.preferredFramesPerSecond = 30
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let c = context.coordinator
        if c.planeName != plane.name {
            c.holder.childNodes.forEach { $0.removeFromParentNode() }
            c.holder.addChildNode(Aircraft3D.node(for: plane))
            c.planeName = plane.name
            c.gear = -1
        }
        Aircraft3D.orient(c.holder, yawDeg: yawDeg, pitchDeg: pitchDeg, bankDeg: bankDeg)
        Aircraft3D.aim(c.camera, elevationDeg: 90 - mapPitchDeg, scale: 0.62 * max(1, plane.shape.span))
        if abs(gear - c.gear) > 0.001 {
            Aircraft3D.setGear(c.holder, plane: plane, amount: gear)
            c.gear = gear
        }
    }
}

/// Rendered picture of a plane for lists; falls back to the 2D drawing.
struct AircraftPicture: View {
    let plane: Plane
    @State private var image: UIImage?

    // Explicit so other files can create it: a `private` stored property
    // (the @State) would make the synthesized memberwise initializer private.
    init(plane: Plane) {
        self.plane = plane
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                AircraftView(spec: plane.shape, tint: plane.tint).rotationEffect(.degrees(90))
            }
        }
        .task(id: plane.name) { @MainActor in
            // SceneKit caches in Aircraft3D aren't thread-safe: always render on the main actor.
            image = Aircraft3D.snapshot(for: plane)
        }
    }
}

// MARK: - Small vector maths

private extension SCNVector3 {
    static func - (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
    func cross(_ b: SCNVector3) -> SCNVector3 {
        SCNVector3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x)
    }
    var length: Float { sqrt(x * x + y * y + z * z) }
    var normalized: SCNVector3 { let l = max(length, 1e-6); return SCNVector3(x / l, y / l, z / l) }
}

private extension UIColor {
    func blended(with other: UIColor, _ amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * amount, green: g1 + (g2 - g1) * amount,
                       blue: b1 + (b2 - b1) * amount, alpha: a1)
    }
}
