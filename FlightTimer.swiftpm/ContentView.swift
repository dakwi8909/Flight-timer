import SwiftUI
import MapKit
import Combine

@MainActor
struct ContentView: View {
    @State private var model = FlightModel()
    @State private var airports = AirportStore()
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var mapHeading: Double = 0
    @State private var mapDistance: Double = 10_000_000
    @State private var followPlane = false
    @State private var mapPitch: Double = 0
    @AppStorage("mapLook") private var mapLook: MapLook = .satellite
    /// Closer (below 1) or further (above 1) than the usual follow distance.
    @State private var followZoom = 1.0
    @State private var pinchStart: Double?
    /// Live 3D cam or map while flying.
    @State private var showCam = true
    @State private var camAngle: CamAngle = .auto
    /// Hides the panel for a clean full-screen view.
    @State private var panelHidden = false
    // Focus flights.
    @State private var session = FocusSession()
    @State private var logbook = Logbook()
    @State private var blocker = AppBlocker()
    @State private var bookingDraft: Booking?
    @State private var showLogbook = false
    @State private var showSettings = false
    @AppStorage(SettingsKey.passengerName) private var passengerName = ""
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Room for the whole layout, inside the safe area.
    @State private var available = CGSize.zero

    enum MapLook: String, CaseIterable, Identifiable {
        case satellite = "Satellite"
        case satelliteClean = "Satellite, no labels"
        case standard = "Map"
        case standard3D = "3D map"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .satellite: "globe.americas.fill"
            case .satelliteClean: "globe.americas"
            case .standard: "map"
            case .standard3D: "view.3d"
            }
        }
        var style: MapStyle {
            switch self {
            case .satellite: .hybrid(elevation: .flat, pointsOfInterest: .excludingAll)
            case .satelliteClean: .imagery(elevation: .flat)
            case .standard: .standard(elevation: .flat, pointsOfInterest: .excludingAll)
            case .standard3D: .standard(elevation: .realistic)
            }
        }
        var showsText: Bool { self != .satelliteClean }
    }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// iPad (and iPhone in landscape) gets a side panel so the map keeps its height.
    private var useSidebar: Bool {
        horizontalSizeClass == .regular || verticalSizeClass == .compact
    }

    private let ticker = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        layout
            .background { sizeReader }
            .overlay(alignment: .topTrailing) { mapButtons }
            .overlay(alignment: .top) { landedBanner }
            .onReceive(ticker) { now in
                model.tick(now)
                session.tick(model: model, altitudeFraction: altitudeFraction, logbook: logbook, blocker: blocker)
                if followPlane { centerOnPlane() }
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background: session.appLeft()
                case .active: session.appReturned()
                default: break
                }
            }
            .sheet(item: $bookingDraft) { draft in
                BoardingPassSheet(booking: draft, plane: model.plane) { booked in
                    bookingDraft = nil
                    session.board(booked, model: model, blocker: blocker)
                }
            }
            .sheet(item: $session.summary, onDismiss: { model.resetFlight() }) { entry in
                ArrivalSummaryView(entry: entry, logbook: logbook) {
                    session.summary = nil
                }
            }
            .sheet(isPresented: $showLogbook) { LogbookView(logbook: logbook) }
            .sheet(isPresented: $showSettings) { FocusSettingsSheet(blocker: blocker) }
            .onChange(of: model.origin) { fitRoute() }
            .onChange(of: model.destination) { fitRoute() }
            .onChange(of: model.isRunning) { _, running in
                // Follow the plane from pushback so you can watch the taxi and takeoff.
                if running && model.elapsed < 1 {
                    followPlane = true
                    followZoom = 1
                    showCam = true
                    camAngle = .auto
                    panelHidden = false
                }
            }
            .task {
                await airports.load()
                // The starting airports get their runways once the full list is in.
                model.refreshAirports(from: airports)
            }
    }

    // MARK: Layout

    private var sizeReader: some View {
        GeometryReader { geo in
            Color.clear
                .onAppear { available = geo.size }
                .onChange(of: geo.size) { _, size in available = size }
        }
        // The keyboard in a sheet mustn't look like a smaller screen.
        .ignoresSafeArea(.keyboard)
    }

    /// Up to 400 points, less in Split View and on iPhone so the map keeps more than half.
    private var sidebarWidth: CGFloat { min(400, max(320, available.width * 0.42)) }

    /// Small iPhones: the panel drops the turntable so the map stays useful.
    private var isShort: Bool { available.height > 0 && available.height < 700 }

    private var motion: Animation? { reduceMotion ? nil : .snappy }

    private func panelTransition(_ edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    /// The live view stops at the panel, so the plane sits in the middle of what you can see.
    private var camEdges: Edge.Set {
        if hidesPanel { return .all }
        return useSidebar ? [.vertical, .trailing] : [.top, .horizontal]
    }

    @ViewBuilder
    private var layout: some View {
        if useSidebar {
            stage.safeAreaInset(edge: .leading, spacing: 0) {
                if !hidesPanel {
                    ScrollView {
                        if session.isFlying {
                            FocusHUD(session: session, model: model, blocker: blocker, isSidebar: true, onEnd: endFlightEarly)
                                .padding(.vertical, 10)
                        } else {
                            ControlPanel(model: model, airports: airports, isSidebar: true, onBook: bookFlight)
                                .padding(.vertical, 10)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                    .frame(width: sidebarWidth)
                    .transition(panelTransition(.leading))
                }
            }
        } else {
            stage.safeAreaInset(edge: .bottom) {
                if hidesPanel {
                    EmptyView()
                } else if session.isFlying {
                    FocusHUD(session: session, model: model, blocker: blocker, onEnd: endFlightEarly)
                        .transition(panelTransition(.bottom))
                } else {
                    ControlPanel(model: model, airports: airports, showsPlane: !isShort, onBook: bookFlight)
                }
            }
        }
    }

    private var hidesPanel: Bool { panelHidden && session.isFlying }
    private var camIsOn: Bool { showCam && session.isFlying }

    /// The big picture: the map, or the live 3D cam during a flight.
    @ViewBuilder
    private var stage: some View {
        if camIsOn {
            Color.black
                .ignoresSafeArea()
                .overlay {
                    FlightSceneView(model: model, angle: camAngle, seat: session.booking?.seat ?? "")
                        .ignoresSafeArea(edges: camEdges)
                }
                .overlay(alignment: .bottom) { camBar }
                .overlay(alignment: .top) { miniCountdown }
        } else {
            map
                .overlay(alignment: .bottomLeading) { camCard }
                .overlay(alignment: .top) { miniCountdown }
        }
    }

    /// Camera angles, along the bottom of the live cam.
    private var camBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(CamAngle.allCases) { angle in
                    let on = angle == camAngle
                    Button {
                        camAngle = angle
                    } label: {
                        Label(angle.rawValue, systemImage: angle.symbol)
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(on ? AnyShapeStyle(model.plane.tint.strongFill) : AnyShapeStyle(.regularMaterial), in: Capsule())
                            .foregroundStyle(.white)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 14)
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.selection, trigger: camAngle)
        .padding(.bottom, 10)
    }

    private var camCardSize: CGSize {
        useSidebar && verticalSizeClass != .compact ? CGSize(width: 280, height: 168) : CGSize(width: 168, height: 104)
    }

    /// Small live picture of the plane on the map. Tap it to go full screen.
    @ViewBuilder
    private var camCard: some View {
        if session.isFlying {
            FlightSceneView(model: model, angle: .auto, interactive: false)
                .frame(width: camCardSize.width, height: camCardSize.height)
                .clipShape(RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous).strokeBorder(.white.opacity(0.7), lineWidth: 1.5))
                .overlay(alignment: .topLeading) {
                    Label("LIVE", systemImage: "circle.fill")
                        .font(.caption2.weight(.heavy))
                        .imageScale(.small)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.red.strongFill, in: Capsule())
                        .padding(8)
                }
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(motion) { showCam = true } }
                .accessibilityElement()
                .accessibilityLabel("Open the live 3D view")
                .accessibilityAddTraits(.isButton)
                .padding(.leading, 14)
                .padding(.bottom, 32)          // clear of the Apple Maps logo and legal link
        }
    }

    /// The time left, when the panel is hidden.
    @ViewBuilder
    private var miniCountdown: some View {
        if hidesPanel {
            HStack(spacing: 10) {
                Image(systemName: model.state.phase.symbol).foregroundStyle(model.plane.tint.legible)
                Text(Format.clock(model.remainingSeconds)).font(.title3.weight(.bold).monospacedDigit())
                Text(model.destination.code).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .accessibilityElement(children: .combine)
            .environment(\.colorScheme, .dark)
            .padding(.top, 8)
        }
    }

    // MARK: Focus flights

    private func bookFlight() {
        guard model.isValidRoute else { return }
        bookingDraft = Booking.draft(origin: model.origin, destination: model.destination, plane: model.plane,
                                     plannedSeconds: model.flightSeconds, passengerName: passengerName)
    }

    private func endFlightEarly() {
        session.endEarly(model: model, logbook: logbook, blocker: blocker)
    }

    // MARK: Map

    /// Size of the plane on screen. Zoomed right in it's drawn at its true size on the
    /// runway; further out it stays big enough to see.
    private var planeIconSize: Double {
        let byLength = 30 + 0.5 * model.plane.lengthM
        let trueSize = model.plane.lengthM * 1_850 / max(mapDistance, 1)
        return min(420, max(byLength, trueSize))
    }

    /// 0 on the ground, 1 at this plane's cruising altitude.
    private var altitudeFraction: Double {
        min(1, model.state.altitudeM / max(1, model.plane.performance.cruiseAltitudeM))
    }

    private var map: some View {
        Map(position: $cameraPosition, interactionModes: followPlane ? [.rotate, .pitch] : .all) {
            if model.isValidRoute {
                // Planned track: runway, turns, great circle, final approach.
                MapPolyline(coordinates: model.path.points, contourStyle: .geodesic)
                    .stroke(.white.opacity(0.85),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [8, 6]))

                // Part already flown.
                if model.progress > 0 {
                    MapPolyline(coordinates: model.path.points(upToKm: model.pathDistanceKm),
                                contourStyle: .geodesic)
                        .stroke(model.plane.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }

            Marker(mapLook.showsText ? model.origin.code : "", systemImage: "airplane.departure", coordinate: model.origin.coordinate)
                .tint(.green)
            Marker(mapLook.showsText ? model.destination.code : "", systemImage: "airplane.arrival", coordinate: model.destination.coordinate)
                .tint(.red)

            if model.isValidRoute {
                Annotation(model.plane.name, coordinate: model.planeCoordinate, anchor: .center) {
                    let height = altitudeFraction
                    let size = planeIconSize
                    let yaw = model.planeHeading - mapHeading
                    ZStack {
                        // Shadow on the ground: further away and softer the higher it flies.
                        AircraftView(spec: model.plane.shape, tint: .black)
                            .frame(width: size, height: size)
                            .rotationEffect(.degrees(yaw))
                            .colorMultiply(.black)
                            .opacity(0.32 - 0.12 * height)
                            .blur(radius: 1 + 3 * height)
                            .offset(x: 3 + 16 * height, y: 4 + 22 * height)
                        // The 3D plane, turned, pitched and banked like the real thing.
                        Aircraft3DView(plane: model.plane, yawDeg: yaw, pitchDeg: model.planePitch,
                                       bankDeg: model.planeBank, mapPitchDeg: mapPitch, gear: model.gearAmount)
                            .frame(width: size * 1.3, height: size * 1.3)
                            .scaleEffect(0.9 + 0.2 * height)
                    }
                    .allowsHitTesting(false)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(mapLook.style)
        .mapControls {
            MapCompass()
            if mapLook.showsText { MapScaleView() }
        }
        .onMapCameraChange(frequency: .continuous) { context in
            mapHeading = context.camera.heading
            mapDistance = context.camera.distance
            mapPitch = context.camera.pitch
        }
        // While following, pinching changes the follow distance instead of fighting the camera.
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    guard followPlane else { return }
                    let start = pinchStart ?? followZoom
                    pinchStart = start
                    setFollowZoom(start / max(value.magnification, 0.05))
                }
                .onEnded { _ in pinchStart = nil }
        )
    }

    private func setFollowZoom(_ value: Double) {
        followZoom = min(12, max(0.35, value))
    }

    private var mapButtons: some View {
        // Side by side, so they never reach down to the panel or the small live view.
        HStack(alignment: .top, spacing: 8) {
            if session.isFlying {
                buttonGroup {
                    roundButton(showCam ? "map" : "video.fill", showCam ? "Show the map" : "Show the live 3D view") {
                        withAnimation(motion) { showCam.toggle() }
                    }
                    Divider().frame(width: 44)
                    roundButton(panelHidden ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                panelHidden ? "Show the panel" : "Full screen") {
                        withAnimation(motion) { panelHidden.toggle() }
                    }
                }
            } else {
                buttonGroup {
                    roundButton("book.closed", "Logbook") { showLogbook = true }
                    Divider().frame(width: 44)
                    roundButton("gearshape", "Settings") { showSettings = true }
                }
            }
            if !camIsOn {
                buttonGroup {
                    Menu {
                        Picker("Map", selection: $mapLook) {
                            ForEach(MapLook.allCases) { look in
                                Label(look.rawValue, systemImage: look.symbol).tag(look)
                            }
                        }
                    } label: {
                        Image(systemName: mapLook.symbol).frame(width: 46, height: 46)
                    }
                    .accessibilityLabel("Map style")
                    Divider().frame(width: 44)
                    roundButton(followPlane ? "location.fill" : "location", "Follow the plane") {
                        followPlane.toggle()
                        if followPlane { centerOnPlane() } else { fitRoute() }
                    }
                    if followPlane {
                        Divider().frame(width: 44)
                        roundButton("plus.magnifyingglass", "Zoom in") { zoomFollow(by: 0.6) }
                        Divider().frame(width: 44)
                        roundButton("minus.magnifyingglass", "Zoom out") { zoomFollow(by: 1.7) }
                    }
                }
            }
        }
        .font(.title3)
        .padding(.trailing, 12)
        .padding(.top, camIsOn ? 8 : 60)          // the map's compass sits above
        .sensoryFeedback(.selection, trigger: showCam)
        .sensoryFeedback(.selection, trigger: panelHidden)
        .sensoryFeedback(.selection, trigger: followPlane)
    }

    private func zoomFollow(by factor: Double) {
        setFollowZoom(followZoom * factor)
        centerOnPlane()
    }

    private func buttonGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
    }

    private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var landedBanner: some View {
        if model.hasLanded && !session.isFlying && session.summary == nil {
            Label("Arrived at the gate in \(model.destination.place) (\(model.destination.code))",
                  systemImage: "airplane.arrival")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .lineLimit(2)
                .background(Color.green.strongFill, in: Capsule())
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func centerOnPlane() {
        // Close in on the runway for taxi, takeoff and landing; pull back as it climbs.
        let distance = (650 + model.state.altitudeM * 28) * followZoom
        cameraPosition = .camera(MapCamera(centerCoordinate: model.planeCoordinate,
                                           distance: distance,
                                           heading: mapHeading,
                                           pitch: mapPitch))
    }

    private func fitRoute() {
        followPlane = false
        withAnimation(reduceMotion ? nil : .default) { cameraPosition = .automatic }
    }
}

// MARK: - Bottom / side panel

struct ControlPanel: View {
    @Bindable var model: FlightModel
    let airports: AirportStore
    var isSidebar = false
    /// Off on small iPhones, where the turntable would push the map away.
    var showsPlane = true
    /// Opens the boarding pass for the chosen route and plane.
    var onBook: () -> Void = {}

    @State private var choosing: Choosing?
    @State private var showSuggestions = false
    @State private var gearDown = true
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { model.plane.tint }

    private var showroomHeight: CGFloat {
        guard isSidebar else { return 116 }
        return verticalSizeClass == .compact ? 150 : 220
    }

    enum Choosing: String, Identifiable {
        case from = "From", to = "To"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: isSidebar ? 14 : 10) {
            if showsPlane { showroom }
            planePicker
            routePickers
            stats
            controls
        }
        .padding(isSidebar ? 18 : 14)
        .panelSurface(isSidebar: isSidebar)
        .dynamicTypeSize(UIStyle.typeLimit(sidebar: isSidebar))
        .tint(tint.legible)
        .sensoryFeedback(.selection, trigger: model.plane)
        .sensoryFeedback(.impact(weight: .light), trigger: model.origin)
        .padding(.horizontal, isSidebar ? 14 : 10)
        .padding(.bottom, 4)
        .sheet(isPresented: $showSuggestions) {
            TimerSuggestionsSheet(model: model, store: airports)
                .presentationDetents([.large])
        }
        .sheet(item: $choosing) { which in
            AirportPickerSheet(title: which == .from ? "Fly from" : "Fly to",
                               store: airports,
                               selection: which == .from ? $model.origin : $model.destination)
        }
    }

    // MARK: Route

    private var routePickers: some View {
        HStack {
            airportButton(.from, model.origin)
            Button {
                model.swapAirports()
            } label: {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .font(.title)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Swap airports")
            airportButton(.to, model.destination)
        }
    }

    private func airportButton(_ which: Choosing, _ airport: Airport) -> some View {
        Button {
            choosing = which
        } label: {
            VStack(spacing: 2) {
                Text(which.rawValue.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(airport.code)
                    .font(.title.weight(.bold).monospaced())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(airport.place)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .tileSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Choose another airport")
    }

    // MARK: Planes

    /// The plane on a turntable: drag to spin, pinch to zoom, and a lever for the landing gear.
    private var showroom: some View {
        let plane = model.plane
        return HangarSceneView(plane: plane, gearDown: gearDown)
            .frame(height: showroomHeight)
            .background {
                ZStack {
                    LinearGradient(colors: [plane.tint.opacity(0.45), plane.tint.opacity(0.08)],
                                   startPoint: .top, endPoint: .bottom)
                    Ellipse()
                        .fill(.black.opacity(0.16))
                        .blur(radius: 14)
                        .frame(height: isSidebar ? 34 : 20)
                        .padding(.horizontal, 50)
                        .offset(y: showroomHeight * 0.27)
                }
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(plane.name)
                        .font(isSidebar ? .title2.weight(.bold) : .headline)
                    Text(plane.kind)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                if !Aircraft3D.hasFixedGear(plane) {
                    Button {
                        gearDown.toggle()
                    } label: {
                        Label(gearDown ? "Gear up" : "Gear down",
                              systemImage: gearDown ? "arrow.up.to.line" : "arrow.down.to.line")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(.thinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.impact(weight: .medium), trigger: gearDown)
                    .padding(10)
                }
            }
            .overlay(alignment: .bottom) {
                if isSidebar { planeFacts(plane) }
            }
            .clipShape(RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: plane.name)
    }

    private func planeFacts(_ plane: Plane) -> some View {
        HStack(spacing: 14) {
            Label("\(Int(plane.cruiseKmh).formatted()) km/h", systemImage: "speedometer")
            Label("\(plane.seats)", systemImage: "person.2.fill")
            Label("\(Int(plane.rangeKm).formatted()) km", systemImage: "fuelpump.fill")
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.bottom, 8)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var planePicker: some View {
        if isSidebar {
            // iPad: every plane visible at once.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                      spacing: 8) {
                ForEach(Plane.all) { plane in
                    planeCard(plane)
                }
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Plane.all) { plane in
                            planeCard(plane).id(plane.id)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(model.plane.id, anchor: .center) }
            }
        }
    }

    private func planeCard(_ plane: Plane) -> some View {
        let selected = plane == model.plane
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) { model.plane = plane }
        } label: {
            HStack(spacing: 6) {
                AircraftPicture(plane: plane)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(plane.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("\(plane.kind) · \(Int(plane.cruiseKmh)) km/h")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: isSidebar ? .infinity : nil, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: UIStyle.tileRadius, style: .continuous)
                    .fill(selected ? plane.tint.opacity(0.22) : Color.primary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: UIStyle.tileRadius, style: .continuous)
                    .strokeBorder(selected ? plane.tint : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Stats

    private var stats: some View {
        let ok = model.isValidRoute
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                StatTile(label: "Flight time", value: ok ? Format.hoursMinutes(model.flightHours) : "—", symbol: "clock.fill")
                StatTile(label: "Distance", value: ok ? "\(Int(model.distanceKm.rounded()).formatted()) km" : "—", symbol: "ruler")
                StatTile(label: "Arrives", value: ok ? arrivalTime : "—", symbol: "airplane.arrival")
            }
            if !ok {
                note("Pick two different airports.", color: Color.orange.legible)
            } else if model.isBeyondRange {
                note("Beyond the \(model.plane.name)'s range (\(Int(model.plane.rangeKm).formatted()) km) — it would need fuel stops.",
                     color: Color.orange.legible)
            } else if let out = model.path.departureRunway, let arrive = model.path.arrivalRunway, isSidebar {
                note("Departs runway \(out), lands on runway \(arrive).", color: .secondary)
            }
        }
    }

    private var arrivalTime: String {
        Date.now.addingTimeInterval(model.flightSeconds).formatted(date: .omitted, time: .shortened)
    }

    private func note(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Controls

    @ViewBuilder
    private var controls: some View {
        if isSidebar {
            VStack(spacing: 10) {
                suggestButton("Suggest a flight for my timer")
                bookButton
            }
        } else {
            // One row on iPhone: the map needs the height.
            HStack(spacing: 8) {
                suggestButton("Timer")
                    .fixedSize()
                    .accessibilityLabel("Suggest a flight for my timer")
                bookButton
            }
        }
    }

    private func suggestButton(_ title: String) -> some View {
        Button {
            showSuggestions = true
        } label: {
            Label(title, systemImage: "timer")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: isSidebar ? .infinity : nil)
                .padding(.vertical, 3)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }

    private var bookButton: some View {
        Button(action: onBook) {
            Label("Book flight", systemImage: "ticket.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(tint.strongFill)
        .controlSize(.large)
        .disabled(!model.isValidRoute)
    }
}

// MARK: - Airport search

@MainActor
struct AirportPickerSheet: View {
    let title: String
    let store: AirportStore
    @Binding var selection: Airport

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var size: Airport.Size?
    @State private var recent: [Airport] = []
    @State private var popular: [Airport] = []
    /// Idents of the last airports picked, newest first, separated by commas.
    @AppStorage("recentAirports") private var recentIdents = ""

    private static let popularIdents = ["EGLL", "KJFK", "LFPG", "OMDB", "RJTT", "WSSS", "KLAX", "YSSY"]

    private var results: [Airport] { store.search(query, size: size) }
    private var showsQuickPicks: Bool {
        size == nil && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func findQuickPicks() {
        guard store.isLoaded else { return }
        recent = recentIdents.split(separator: ",").compactMap { store.airport(ident: String($0)) }
        let shown = Set(recent.map(\.ident))
        popular = Self.popularIdents.filter { !shown.contains($0) }.compactMap { store.airport(ident: $0) }
    }

    private func choose(_ airport: Airport) {
        var idents = recentIdents.split(separator: ",").map(String.init)
        idents.removeAll { $0 == airport.ident }
        idents.insert(airport.ident, at: 0)
        recentIdents = idents.prefix(5).joined(separator: ",")
        selection = airport
        dismiss()
    }

    private func airportButton(_ airport: Airport) -> some View {
        Button {
            choose(airport)
        } label: {
            AirportRow(airport: airport, selected: airport == selection)
        }
        .foregroundStyle(.primary)
    }

    @ViewBuilder
    private var airportSections: some View {
        if showsQuickPicks {
            if !recent.isEmpty {
                Section("Recent") {
                    ForEach(recent) { airportButton($0) }
                }
            }
            if !popular.isEmpty {
                Section("Popular") {
                    ForEach(popular) { airportButton($0) }
                }
            }
        }
        let found = results
        if found.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            Section(showsQuickPicks ? "All airports" : "Results") {
                ForEach(found) { airportButton($0) }
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Size", selection: $size) {
                        Text("All").tag(Airport.Size?.none)
                        ForEach(Airport.Size.allCases) { s in
                            Text(s.label).tag(Airport.Size?.some(s))
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                } footer: {
                    if store.loadFailed {
                        Text("Couldn't load the airport list. Please report this.")
                            .foregroundStyle(.red)
                    } else if store.isLoaded {
                        Text("\(store.count(size: size).formatted()) airports. Search by name, city, country or code.")
                    }
                }

                if !store.isLoaded {
                    HStack {
                        ProgressView()
                        Text("Loading airports…").foregroundStyle(.secondary)
                    }
                } else {
                    airportSections
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name, city, country or code")
            .autocorrectionDisabled()
            .task(id: store.isLoaded) { findQuickPicks() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct AirportRow: View {
    let airport: Airport
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(airport.code)
                .font(.headline.monospaced())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 70, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(airport.name).lineLimit(1)
                Text([airport.city, airport.countryName].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            AirportSizeBadge(size: airport.size)
            if selected {
                Image(systemName: "checkmark").foregroundStyle(.tint)
            }
        }
    }
}
