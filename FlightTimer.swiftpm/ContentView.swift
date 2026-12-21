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
    /// Where the small live window sits on the map. Drag it to another corner to move it.
    @AppStorage("camCorner") private var camCorner: CamCorner = .bottomTrailing
    @State private var camDrag = CGSize.zero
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

    enum CamCorner: String {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        init(top: Bool, leading: Bool) {
            if top {
                self = leading ? .topLeading : .topTrailing
            } else {
                self = leading ? .bottomLeading : .bottomTrailing
            }
        }

        var isTop: Bool { self == .topLeading || self == .topTrailing }
        var isLeading: Bool { self == .topLeading || self == .bottomLeading }
    }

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
            .tint(Palette.greenText)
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
                .overlay { camWindow }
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
                            .foregroundStyle(Palette.cream)
                            .glassSurface(Capsule(), tint: on ? Palette.green : Palette.paper.opacity(0.6))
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
        useSidebar && verticalSizeClass != .compact ? CGSize(width: 260, height: 156) : CGSize(width: 156, height: 96)
    }

    /// Bottom edge of the map buttons, measured from the top of the map.
    private var mapButtonsBottom: CGFloat { followPlane && !isShort ? 256 : 156 }

    /// Whether the window can rest on the right without touching the map buttons.
    private func fitsRight(top: Bool, in size: CGSize) -> Bool {
        let cardHeight = camCardSize.height
        let y = top ? mapButtonsBottom + 10 : size.height - 32 - cardHeight
        return y >= mapButtonsBottom + 8 && y + cardHeight + 32 <= size.height + 1
    }

    /// The chosen corner; if the map buttons are in the way, the other end of the right side,
    /// and only then the left.
    private func usableCorner(_ corner: CamCorner, in size: CGSize) -> CamCorner {
        if corner.isLeading || fitsRight(top: corner.isTop, in: size) { return corner }
        if fitsRight(top: !corner.isTop, in: size) { return CamCorner(top: !corner.isTop, leading: false) }
        return CamCorner(top: corner.isTop, leading: true)
    }

    /// Middle of the live window when it rests in a corner.
    private func camCenter(_ wanted: CamCorner, in size: CGSize) -> CGPoint {
        let corner = usableCorner(wanted, in: size)
        let card = camCardSize
        let x = corner.isLeading ? 14 + card.width / 2 : size.width - 14 - card.width / 2
        let y: CGFloat
        if corner.isTop {
            y = (corner.isLeading ? 60 : mapButtonsBottom + 10) + card.height / 2
        } else {
            y = size.height - 32 - card.height / 2        // clear of the Apple Maps logo and legal link
        }
        return CGPoint(x: x, y: y)
    }

    /// The small live window. It snaps to whichever corner you throw it at.
    @ViewBuilder
    private var camWindow: some View {
        if session.isFlying {
            GeometryReader { geo in
                let home = camCenter(camCorner, in: geo.size)
                camCard
                    .gesture(camDragGesture(home: home, size: geo.size))
                    .position(x: home.x + camDrag.width, y: home.y + camDrag.height)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: camCorner)
        }
    }

    private func camDragGesture(home: CGPoint, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { camDrag = $0.translation }
            .onEnded { value in
                let x = home.x + value.predictedEndTranslation.width
                let y = home.y + value.predictedEndTranslation.height
                withAnimation(motion) {
                    camCorner = CamCorner(top: y < size.height / 2, leading: x < size.width / 2)
                    camDrag = .zero
                }
            }
    }

    /// Small live picture of the plane on the map. Tap it to go full screen.
    private var camCard: some View {
        FlightSceneView(model: model, angle: .auto, interactive: false)
            .allowsHitTesting(false)
            .frame(width: camCardSize.width, height: camCardSize.height)
            .clipShape(RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous).strokeBorder(Palette.brass, lineWidth: 1.5))
            .overlay(alignment: .topLeading) {
                Label("LIVE", systemImage: "circle.fill")
                    .font(.caption2.weight(.heavy))
                    .imageScale(.small)
                    .foregroundStyle(Palette.cream)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Palette.burgundy, in: Capsule())
                    .padding(8)
            }
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(motion) { showCam = true } }
            .accessibilityElement()
            .accessibilityLabel("Open the live 3D view")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { showCam = true }
            .accessibilityAction(named: "Move to the other side") {
                camCorner = CamCorner(top: camCorner.isTop, leading: !camCorner.isLeading)
            }
    }

    /// The time left, when the panel is hidden.
    @ViewBuilder
    private var miniCountdown: some View {
        if hidesPanel {
            HStack(spacing: 10) {
                Image(systemName: model.state.phase.symbol).foregroundStyle(model.plane.tint.legible)
                Text(Format.clock(model.remainingSeconds)).font(.system(.title3, design: .serif, weight: .bold).monospacedDigit())
                Text(model.destination.code).font(.system(.subheadline, design: .serif, weight: .semibold)).foregroundStyle(Palette.inkSoft)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .foregroundStyle(Palette.ink)
            .background(Palette.paper, in: Capsule())
            .overlay { Capsule().strokeBorder(Palette.hairline, lineWidth: 1) }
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
                    .stroke(Color(red: 1, green: 0.97, blue: 0.9).opacity(0.9),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [8, 6]))

                // Part already flown.
                if model.progress > 0 {
                    MapPolyline(coordinates: model.path.points(upToKm: model.pathDistanceKm),
                                contourStyle: .geodesic)
                        .stroke(model.plane.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }

            Marker(mapLook.showsText ? model.origin.code : "", systemImage: "airplane.departure", coordinate: model.origin.coordinate)
                .tint(Palette.green)
            Marker(mapLook.showsText ? model.destination.code : "", systemImage: "airplane.arrival", coordinate: model.destination.coordinate)
                .tint(Palette.burgundy)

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
                // Zoom goes under the map group, or beside it on short screens.
                if followPlane && isShort { zoomButtons }
                VStack(spacing: 8) {
                    mapGroup
                    if followPlane && !isShort { zoomButtons }
                }
            }
        }
        .font(.title3)
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .padding(.trailing, 12)
        .padding(.top, camIsOn ? 8 : 60)          // the map's compass sits above
        .sensoryFeedback(.selection, trigger: showCam)
        .sensoryFeedback(.selection, trigger: panelHidden)
        .sensoryFeedback(.selection, trigger: followPlane)
    }

    private var mapGroup: some View {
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
        }
    }

    private var zoomButtons: some View {
        buttonGroup {
            roundButton("plus.magnifyingglass", "Zoom in") { zoomFollow(by: 0.6) }
            Divider().frame(width: 44)
            roundButton("minus.magnifyingglass", "Zoom out") { zoomFollow(by: 1.7) }
        }
    }

    private func zoomFollow(by factor: Double) {
        setFollowZoom(followZoom * factor)
        centerOnPlane()
    }

    private func buttonGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .buttonStyle(.plain)
            .glassSurface(RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous),
                          tint: Palette.card.opacity(0.62))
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
                .font(.system(.headline, design: .serif, weight: .bold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .lineLimit(2)
                .background(Palette.green, in: Capsule())
                .overlay { Capsule().strokeBorder(Palette.brass, lineWidth: 1) }
                .foregroundStyle(Palette.cream)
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
        .tint(Palette.greenText)
        .animation(nil, value: model.plane)          // a new plane appears at once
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
                    .foregroundStyle(Palette.brassText)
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
                    .foregroundStyle(Palette.inkSoft)
                Text(airport.code)
                    .font(.system(.title, design: .serif, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(airport.place)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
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
                    LinearGradient(colors: [Palette.card, plane.tint.opacity(0.38)],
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
                        .font(.system(isSidebar ? .title2 : .headline, design: .serif, weight: .bold))
                    Text(plane.kind)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.inkSoft)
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
                            .foregroundStyle(Palette.ink)
                            .glassSurface(Capsule(), tint: Palette.card.opacity(0.4))
                            .contentShape(Capsule())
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
            .overlay {
                RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    private func planeFacts(_ plane: Plane) -> some View {
        HStack(spacing: 14) {
            Label("\(Int(plane.cruiseKmh).formatted()) km/h", systemImage: "speedometer")
            Label("\(plane.seats)", systemImage: "person.2.fill")
            Label("\(Int(plane.rangeKm).formatted()) km", systemImage: "fuelpump.fill")
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Palette.ink)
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
            .padding(8)
            .background { pickerTray }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Plane.all) { plane in
                            planeCard(plane).id(plane.id)
                        }
                    }
                    .padding(6)
                }
                .background { pickerTray }
                .clipShape(RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous))
                .onAppear { proxy.scrollTo(model.plane.id, anchor: .center) }
            }
        }
    }

    /// Warm camel and green behind the glass plane cards, so the glass has something to catch.
    private var pickerTray: some View {
        RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous)
            .fill(LinearGradient(colors: [Palette.camel.opacity(0.5), Palette.brass.opacity(0.22), Palette.greenText.opacity(0.32)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func planeCard(_ plane: Plane) -> some View {
        let selected = plane == model.plane
        let shape = RoundedRectangle(cornerRadius: UIStyle.tileRadius, style: .continuous)
        return Button {
            model.plane = plane
        } label: {
            HStack(spacing: 6) {
                AircraftPicture(plane: plane)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(plane.name)
                        .font(.system(.subheadline, design: .serif, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("\(plane.kind) · \(Int(plane.cruiseKmh)) km/h")
                        .font(.caption2)
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: isSidebar ? .infinity : nil, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .glassSurface(shape, tint: Palette.card.opacity(selected ? 0.85 : 0.45))
            .overlay {
                shape.strokeBorder(selected ? Palette.brass : Color.clear, lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .contentShape(shape)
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
                note("Pick two different airports.", color: Palette.burgundyText)
            } else if model.isBeyondRange {
                note("Beyond the \(model.plane.name)'s range (\(Int(model.plane.rangeKm).formatted()) km) — it would need fuel stops.",
                     color: Palette.burgundyText)
            } else if let out = model.path.departureRunway, let arrive = model.path.arrivalRunway, isSidebar {
                note("Departs runway \(out), lands on runway \(arrive).", color: Palette.inkSoft)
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
        .buttonStyle(QuietButtonStyle())
    }

    private var bookButton: some View {
        Button(action: onBook) {
            Label("Book flight", systemImage: "ticket.fill")
                .font(.system(.headline, design: .serif, weight: .bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
        }
        .buttonStyle(PrimaryButtonStyle())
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
        .foregroundStyle(Palette.ink)
        .listRowBackground(Palette.card)
    }

    @ViewBuilder
    private var airportSections: some View {
        if showsQuickPicks {
            if !recent.isEmpty {
                Section(header: SectionTitle("Recent")) {
                    ForEach(recent) { airportButton($0) }
                }
            }
            if !popular.isEmpty {
                Section(header: SectionTitle("Popular")) {
                    ForEach(popular) { airportButton($0) }
                }
            }
        }
        let found = results
        if found.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            Section(header: SectionTitle(showsQuickPicks ? "All airports" : "Results")) {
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
                            .foregroundStyle(Palette.burgundyText)
                    } else if store.isLoaded {
                        Text("\(store.count(size: size).formatted()) airports. Search by name, city, country or code.")
                            .foregroundStyle(Palette.inkSoft)
                    }
                }

                if !store.isLoaded {
                    HStack {
                        ProgressView()
                        Text("Loading airports…").foregroundStyle(Palette.inkSoft)
                    }
                    .listRowBackground(Palette.card)
                } else {
                    airportSections
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name, city, country or code")
            .autocorrectionDisabled()
            .task(id: store.isLoaded) { findQuickPicks() }
            .houseSheet(title)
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
                .font(.system(.headline, design: .serif, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 70, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(airport.name).lineLimit(1)
                Text([airport.city, airport.countryName].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            AirportSizeBadge(size: airport.size)
            if selected {
                Image(systemName: "checkmark").foregroundStyle(Palette.greenText)
            }
        }
    }
}
