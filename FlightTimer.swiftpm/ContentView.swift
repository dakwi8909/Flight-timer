import SwiftUI
import MapKit
import Combine

@MainActor
struct ContentView: View {
    @State private var model = FlightModel()
    @State private var airports = AirportStore()

    // Map camera.
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var mapHeading: Double = 0
    @State private var mapDistance: Double = 10_000_000
    @State private var mapPitch: Double = 0
    @State private var followPlane = false
    /// Closer (below 1) or further (above 1) than the usual follow distance.
    @State private var followZoom = 1.0
    @State private var pinchStart: Double?
    @AppStorage("mapLook") private var mapLook: MapLook = .satelliteClean

    // Booking.
    @State private var step: BookingStep = .task
    @AppStorage(SettingsKey.passengerName) private var passengerName = ""
    @AppStorage(SettingsKey.activity) private var activityID = ""
    // The last route and plane, so the app opens where you left off.
    @AppStorage("lastOrigin") private var lastOrigin = ""
    @AppStorage("lastDestination") private var lastDestination = ""
    @AppStorage("lastPlane") private var lastPlane = ""

    // In flight.
    /// Live 3D cam or map while flying.
    @State private var showCam = true
    @State private var camAngle: CamAngle = .auto
    /// Where the small live window sits on the map. Drag it to another corner to move it.
    @AppStorage("camCorner") private var camCorner: CamCorner = .bottomTrailing
    @GestureState(resetTransaction: Transaction(animation: .snappy)) private var camDrag = CGSize.zero
    /// The panel's instruments, opened with its arrow.
    @AppStorage("showInstruments") private var showInstruments = false
    /// Hides the panel for a clean full-screen view.
    @State private var panelHidden = false
    @State private var session = FocusSession()
    @State private var logbook = Logbook()
    @State private var blocker = AppBlocker()

    // Sheets.
    @State private var bookingDraft: Booking?
    @State private var choosing: RouteEnd?
    @State private var showSuggestions = false
    @State private var showLogbook = false
    @State private var showSettings = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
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
        case satelliteClean = "Satellite, no labels"
        case satellite = "Satellite"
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
        /// On the home screen the satellite looks show the round Earth when zoomed out.
        func style(globe: Bool) -> MapStyle {
            let elevation: MapStyle.Elevation = globe ? .realistic : .flat
            switch self {
            case .satellite: return .hybrid(elevation: elevation, pointsOfInterest: .excludingAll)
            case .satelliteClean: return .imagery(elevation: elevation)
            case .standard: return .standard(elevation: .flat, pointsOfInterest: .excludingAll)
            case .standard3D: return .standard(elevation: .realistic)
            }
        }
        var showsText: Bool { self != .satelliteClean }
    }

    private let ticker = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    // MARK: Body

    var body: some View {
        screen
            .statusBarHidden(true)
            .persistentSystemOverlays(hidesPanel ? .hidden : .automatic)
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
            .onChange(of: model.origin) { routeChanged() }
            .onChange(of: model.destination) { routeChanged() }
            .onChange(of: model.plane) { _, plane in lastPlane = plane.name }
            .onChange(of: step) { old, new in
                // Zoom out from home to the whole route, or back.
                if (old == .task) != (new == .task) { fitRoute() }
            }
            .onChange(of: session.isFlying) { _, flying in
                if flying { flightStarted() } else { flightEnded() }
            }
            .task { await loadAirports() }
    }

    /// Everything over the map is dark; the sheets, attached outside, follow the system setting.
    private var screen: some View {
        layout
            .background { sizeReader }
            .environment(\.colorScheme, .dark)
            .tint(.white)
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
            .sheet(item: $choosing) { which in
                AirportPickerSheet(title: which == .from ? "Fly from" : "Fly to",
                                   store: airports,
                                   selection: which == .from ? $model.origin : $model.destination)
            }
            .sheet(isPresented: $showSuggestions) {
                TimerSuggestionsSheet(model: model, store: airports)
            }
            .sheet(isPresented: $showLogbook) { LogbookView(logbook: logbook) }
            .sheet(isPresented: $showSettings) { FocusSettingsSheet(blocker: blocker) }
    }

    private var sizeReader: some View {
        GeometryReader { geo in
            Color.clear
                .onAppear { available = geo.size }
                .onChange(of: geo.size) { _, size in available = size }
        }
        // The keyboard in a sheet mustn't look like a smaller screen.
        .ignoresSafeArea(.keyboard)
    }

    // MARK: Start and end

    private func loadAirports() async {
        guard !airports.isLoaded else { return }
        if let plane = Plane.all.first(where: { $0.name == lastPlane }) { model.plane = plane }
        // Read before anything saves over them.
        let from = lastOrigin, to = lastDestination
        fitRoute()
        await airports.load()
        // The starting airports get their runways once the full list is in.
        model.refreshAirports(from: airports)
        guard !session.isFlying else { return }
        if session.resumeSavedFlight(model: model, airports: airports, logbook: logbook, blocker: blocker) {
            // Anything opened while the list was loading would change the route under the flight.
            choosing = nil
            showSuggestions = false
            showLogbook = false
            showSettings = false
            // Already landed? Then straight to the arrival, without opening the 3D view.
            session.tick(model: model, altitudeFraction: altitudeFraction, logbook: logbook, blocker: blocker)
            return
        }
        if let origin = airports.airport(ident: from), let destination = airports.airport(ident: to),
           origin != destination {
            model.origin = origin
            model.destination = destination
        }
    }

    private func routeChanged() {
        lastOrigin = model.origin.ident
        lastDestination = model.destination.ident
        if !session.isFlying { fitRoute() }          // a resumed flight sets the route itself
    }

    private func flightStarted() {
        // Follow the plane from pushback so you can watch the taxi and takeoff.
        followPlane = true
        followZoom = 1
        showCam = true
        camAngle = .auto
        panelHidden = false
    }

    private func flightEnded() {
        step = .task
        fitRoute()
    }

    private func bookFlight() {
        guard model.isValidRoute, airports.isLoaded else { return }
        GroundPhotos.prefetch(model.path, busy: FlightSceneController.photoStart)
        bookingDraft = Booking.draft(origin: model.origin, destination: model.destination, plane: model.plane,
                                     plannedSeconds: model.flightSeconds, passengerName: passengerName,
                                     activity: FocusActivity(rawValue: activityID))
    }

    private func endFlightEarly() {
        session.endEarly(model: model, logbook: logbook, blocker: blocker)
    }

    // MARK: Layout

    /// iPhone held upright, or a narrow Split View: panels sit along the bottom, full width.
    private var isNarrow: Bool { horizontalSizeClass != .regular && verticalSizeClass != .compact }
    /// iPhone on its side: no room for a panel under the map.
    private var isLandscapePhone: Bool { verticalSizeClass == .compact }
    /// Little height for controls stacked on top of each other.
    private var isShort: Bool { available.height > 0 && available.height < 700 }

    private var hidesPanel: Bool { panelHidden && session.isFlying }
    private var camIsOn: Bool { showCam && session.isFlying }
    private var motion: Animation? { reduceMotion ? nil : .snappy }

    @ViewBuilder
    private var layout: some View {
        if session.isFlying {
            flightLayout
        } else {
            homeLayout
        }
    }

    // MARK: Home

    /// The map with the booking controls on it. The title and controls are safe area insets,
    /// so MapKit keeps the route and its own labels out from under them.
    @ViewBuilder
    private var homeLayout: some View {
        if isLandscapePhone {
            homeMap.safeAreaInset(edge: .leading, spacing: 0) {
                ScrollView {
                    dock.padding(12)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 360)
            }
        } else {
            homeMap.safeAreaInset(edge: .bottom, spacing: 0) {
                dock
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var homeMap: some View {
        map
            .overlay {
                MapShade(isDeep: step == .task, isSideways: isLandscapePhone)
                    .ignoresSafeArea()
            }
            .safeAreaInset(edge: .top, spacing: 0) { homeHeader }
    }

    private var dock: some View {
        BookingDock(model: model, airports: airports, step: $step,
                    choosing: $choosing, showSuggestions: $showSuggestions, onBook: bookFlight)
    }

    private var homeHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            HomeTitle(model: model, activity: FocusActivity(rawValue: activityID), step: step,
                      isCompact: isLandscapePhone || (isNarrow && isShort))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                roundButton("book.closed.fill", "Logbook") { showLogbook = true }
                moreMenu
            }
            .buttonStyle(.plain)
            .glassSurface(Capsule(), tint: Color.black.opacity(0.45))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var moreMenu: some View {
        Menu {
            Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            mapLookPicker
        } label: {
            Image(systemName: "ellipsis")
                .font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Settings and map style")
    }

    private var mapLookPicker: some View {
        Picker("Map", selection: $mapLook) {
            ForEach(MapLook.allCases) { look in
                Label(look.rawValue, systemImage: look.symbol).tag(look)
            }
        }
    }

    // MARK: In flight

    /// Narrow screens: the panel sits below the picture. Wide ones: it floats in the bottom
    /// left corner and the picture fills the whole screen.
    @ViewBuilder
    private var flightLayout: some View {
        if isNarrow {
            stage
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !hidesPanel {
                        hud
                            .padding(.horizontal, 10)
                            .padding(.bottom, 8)
                            .transition(panelTransition(.bottom))
                    }
                }
                .overlay(alignment: .topTrailing) { flightButtons }
        } else {
            stage
                .overlay(alignment: .bottomLeading) {
                    if !hidesPanel {
                        hud
                            .frame(width: hudWidth)
                            .padding(.leading, 14)
                            .padding(.top, 14)
                            // On the map, leave the Apple Maps logo and legal link visible.
                            .padding(.bottom, camIsOn ? 12 : 34)
                            .transition(panelTransition(.leading))
                    }
                }
                .overlay(alignment: .topTrailing) { flightButtons }
        }
    }

    private var hudWidth: CGFloat { isLandscapePhone ? 300 : 350 }

    private var hud: some View {
        FocusHUD(session: session, model: model, blocker: blocker, onEnd: endFlightEarly)
    }

    private func panelTransition(_ edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    /// On narrow screens the live view stops at the panel, so the plane stays in the middle.
    private var camEdges: Edge.Set {
        isNarrow && !hidesPanel ? [.top, .horizontal] : .all
    }

    /// The big picture: the live 3D cam, or the map.
    @ViewBuilder
    private var stage: some View {
        if camIsOn {
            Color.black
                .ignoresSafeArea()
                .overlay {
                    FlightSceneView(model: model, angle: camAngle, seat: session.booking?.seat ?? "")
                        .ignoresSafeArea(edges: camEdges)
                }
                .overlay(alignment: .topLeading) { imageryCredit }
                .overlay(alignment: .bottom) { camBar }
                .overlay(alignment: .top) { miniCountdown }
        } else {
            map
                .overlay { camWindow }
                .overlay(alignment: .top) { miniCountdown }
        }
    }

    /// The ground in the 3D view is Apple's satellite imagery.
    private var imageryCredit: some View {
        Text("Imagery: Apple Maps")
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.8))
            .shadow(color: .black.opacity(0.6), radius: 2)
            .padding(.leading, 16)
            .padding(.top, 14)
            .allowsHitTesting(false)
    }

    /// Camera angles, along the bottom of the live cam and beside the floating panel.
    private var camBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(CamAngle.allCases) { angle in
                    camChip(angle)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
        }
        .sensoryFeedback(.selection, trigger: camAngle)
        .padding(.leading, isNarrow || hidesPanel ? 0 : hudWidth + 14)
        .padding(.bottom, 10)
    }

    private func camChip(_ angle: CamAngle) -> some View {
        let on = angle == camAngle
        return Button {
            camAngle = angle
        } label: {
            Label(angle.rawValue, systemImage: angle.symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(on ? Color.black : Color.white)
                .padding(.horizontal, 13)
                .frame(minHeight: 40)
                .background(on ? Color.white : Color.clear, in: Capsule())
                .glassSurface(Capsule(), tint: Color.black.opacity(0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The time left, when the panel is hidden.
    @ViewBuilder
    private var miniCountdown: some View {
        if hidesPanel {
            HStack(spacing: 10) {
                Text(session.booking?.activity?.emoji ?? "✈️")
                    .accessibilityHidden(true)
                Text(Format.clock(model.remainingSeconds))
                    .font(.title3.weight(.heavy).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .glassSurface(Capsule(), tint: Color.black.opacity(0.6))
            .accessibilityElement(children: .combine)
            .padding(.top, 12)
        }
    }

    // MARK: Small live window

    private var camCardSize: CGSize {
        isNarrow || isLandscapePhone ? CGSize(width: 156, height: 96) : CGSize(width: 260, height: 156)
    }

    /// Bottom edge of the map buttons, measured from the top of the map.
    private var mapButtonsBottom: CGFloat { followPlane && !isShort ? 264 : 160 }

    /// Whether the window can rest on the right without touching the map buttons.
    private func fitsRight(top: Bool, in size: CGSize) -> Bool {
        let cardHeight = camCardSize.height
        let y = top ? mapButtonsBottom + 10 : size.height - 32 - cardHeight
        return y >= mapButtonsBottom + 8 && y + cardHeight + 32 <= size.height + 1
    }

    /// The chosen corner, or the nearest one that isn't under the panel or the map buttons.
    private func usableCorner(_ corner: CamCorner, in size: CGSize) -> CamCorner {
        if corner.isLeading {
            // On narrow screens the panel is below the map, so both left corners are free.
            if isNarrow || hidesPanel { return corner }
            // On wide ones it floats in the bottom left; on a phone it takes the whole left side.
            // An open panel on a small iPad reaches up to the window, so then it goes right.
            if !isLandscapePhone && !(showInstruments && size.height < 820) { return .topLeading }
        }
        if fitsRight(top: corner.isTop, in: size) { return CamCorner(top: corner.isTop, leading: false) }
        if fitsRight(top: !corner.isTop, in: size) { return CamCorner(top: !corner.isTop, leading: false) }
        return isNarrow || hidesPanel ? .bottomLeading : .bottomTrailing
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
    private var camWindow: some View {
        GeometryReader { geo in
            let home = camCenter(camCorner, in: geo.size)
            camCard
                .gesture(camDragGesture(home: home, size: geo.size))
                .position(x: home.x + camDrag.width, y: home.y + camDrag.height)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: camCorner)
    }

    private func camDragGesture(home: CGPoint, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($camDrag) { value, state, _ in state = value.translation }
            .onEnded { value in
                let x = home.x + value.predictedEndTranslation.width
                let y = home.y + value.predictedEndTranslation.height
                withAnimation(motion) {
                    camCorner = CamCorner(top: y < size.height / 2, leading: x < size.width / 2)
                }
            }
    }

    /// Small live picture of the plane on the map. Tap it to go full screen.
    private var camCard: some View {
        let shape = RoundedRectangle(cornerRadius: UIStyle.cardRadius, style: .continuous)
        return FlightSceneView(model: model, angle: .auto, interactive: false)
            .allowsHitTesting(false)
            .frame(width: camCardSize.width, height: camCardSize.height)
            .clipShape(shape)
            .overlay { GlassEdge(shape: shape) }
            .overlay(alignment: .topLeading) { StatusTag(text: "Live", fill: Palette.live).padding(9) }
            .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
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

    // MARK: Buttons over the picture

    private var flightButtons: some View {
        // Side by side, so they never reach down to the panel or the small live view.
        HStack(alignment: .top, spacing: 8) {
            buttonGroup {
                roundButton(showCam ? "map.fill" : "video.fill", showCam ? "Show the map" : "Show the live 3D view") {
                    withAnimation(motion) { showCam.toggle() }
                }
                roundButton(panelHidden ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                            panelHidden ? "Show the panel" : "Full screen") {
                    withAnimation(motion) { panelHidden.toggle() }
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
        .foregroundStyle(.white)
        .padding(.trailing, 12)
        .padding(.top, camIsOn ? 12 : 60)          // the map's compass sits above
        .sensoryFeedback(.selection, trigger: showCam)
        .sensoryFeedback(.selection, trigger: panelHidden)
        .sensoryFeedback(.selection, trigger: followPlane)
    }

    private var mapGroup: some View {
        buttonGroup {
            Menu {
                mapLookPicker
            } label: {
                Image(systemName: mapLook.symbol)
                    .font(.title3)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Map style")
            roundButton(followPlane ? "location.fill" : "location", "Follow the plane") {
                if followPlane {
                    fitRoute()
                } else {
                    followPlane = true
                    centerOnPlane()
                }
            }
        }
    }

    private var zoomButtons: some View {
        buttonGroup {
            roundButton("plus", "Zoom in") { zoomFollow(by: 0.6) }
            roundButton("minus", "Zoom out") { zoomFollow(by: 1.7) }
        }
    }

    private func buttonGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .buttonStyle(.plain)
            .glassSurface(Capsule(), tint: Color.black.opacity(0.45))
    }

    private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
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

    /// While choosing a task the map is only a backdrop: no tags for the pills to cover.
    private var showsRoute: Bool { session.isFlying || step != .task }

    private var map: some View {
        Map(position: $cameraPosition, interactionModes: followPlane ? [.rotate, .pitch] : .all) {
            if showsRoute {
                routeLines
                airportTags
            }
            if session.isFlying { planeOnMap }
        }
        .mapStyle(mapLook.style(globe: !session.isFlying))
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

    @MapContentBuilder
    private var routeLines: some MapContent {
        if model.isValidRoute {
            // Planned track: runway, turns, great circle, final approach.
            MapPolyline(coordinates: model.path.points, contourStyle: .geodesic)
                .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            // Part already flown.
            if model.progress > 0 {
                MapPolyline(coordinates: model.path.points(upToKm: model.pathDistanceKm),
                            contourStyle: .geodesic)
                    .stroke(Palette.amber, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            }
        }
    }

    @MapContentBuilder
    private var airportTags: some MapContent {
        Annotation(model.origin.name, coordinate: model.origin.coordinate, anchor: .bottom) {
            AirportTag(code: model.origin.code)
        }
        .annotationTitles(.hidden)
        Annotation(model.destination.name, coordinate: model.destination.coordinate, anchor: .bottom) {
            AirportTag(code: model.destination.code)
        }
        .annotationTitles(.hidden)
    }

    @MapContentBuilder
    private var planeOnMap: some MapContent {
        Annotation(model.plane.name, coordinate: model.planeCoordinate, anchor: .center) {
            planeIcon
        }
        .annotationTitles(.hidden)
    }

    private var planeIcon: some View {
        let height = altitudeFraction
        let size = planeIconSize
        let yaw = model.planeHeading - mapHeading
        return ZStack {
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

    private func setFollowZoom(_ value: Double) {
        followZoom = min(12, max(0.35, value))
    }

    private func zoomFollow(by factor: Double) {
        setFollowZoom(followZoom * factor)
        centerOnPlane()
    }

    private func centerOnPlane() {
        // Close in on the runway for taxi, takeoff and landing; pull back as it climbs.
        let distance = (650 + model.state.altitudeM * 28) * followZoom
        cameraPosition = .camera(MapCamera(centerCoordinate: model.planeCoordinate,
                                           distance: distance,
                                           heading: mapHeading,
                                           pitch: mapPitch))
    }

    /// Shows the whole route, or just the land around home while you choose a task.
    private func fitRoute() {
        followPlane = false
        let rect = showsRoute ? routeRect : homeRect
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.8)) { cameraPosition = .rect(rect) }
    }

    private var homeRect: MKMapRect {
        let center = MKMapPoint(model.origin.coordinate)
        let side = 1_400_000 * MKMapPointsPerMeterAtLatitude(min(65, abs(model.origin.latitude)))
        return MKMapRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    /// The whole route, with room round it for the airport tags, which stand above their airports.
    private var routeRect: MKMapRect {
        let world = MKMapSize.world.width
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        var lastX: Double?
        let ends = [model.origin.coordinate, model.destination.coordinate]
        let coordinates = model.isValidRoute ? model.path.points : ends
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            var x = point.x
            // Keep going past the date line instead of jumping round the world.
            if let lastX {
                if x - lastX > world / 2 { x -= world } else if lastX - x > world / 2 { x += world }
            }
            lastX = x
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        let width = maxX - minX, height = maxY - minY
        // At least 3 km across, however short the hop.
        let perMeter = MKMapPointsPerMeterAtLatitude(model.origin.latitude)
        let side = max(width, height, 3_000 * perMeter)
        let padX = max(width * 0.24, side * 0.2)
        let padTop = max(height * 0.4, side * 0.25)
        let padBottom = max(height * 0.18, side * 0.14)
        return MKMapRect(x: minX - padX, y: minY - padTop,
                         width: width + padX * 2, height: height + padTop + padBottom)
    }
}

/// Darkens the map behind the title and the controls, so white text stays readable over snow
/// and desert. Deeper while the pills are out.
private struct MapShade: View {
    let isDeep: Bool
    let isSideways: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(isDeep ? 0.3 : 0)
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.5), .black.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: isSideways ? 130 : 220)
                Spacer(minLength: 0)
                if !isSideways {
                    LinearGradient(colors: [.black.opacity(0), .black.opacity(0.75)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 380)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The headline over the map: the question first, then how long the flight takes.
private struct HomeTitle: View {
    let model: FlightModel
    let activity: FocusActivity?
    let step: BookingStep
    let isCompact: Bool

    private var headline: String {
        if step == .task { return "What are\nyou doing?" }
        return model.isValidRoute ? SuggestionFormat.duration(model.flightSeconds) : "Where to?"
    }

    private var detail: String {
        if step == .task { return "Your logbook keeps the total" }
        guard model.isValidRoute else { return "Pick two different airports" }
        let time = Date.now.addingTimeInterval(model.flightSeconds).formatted(date: .omitted, time: .shortened)
        let landing = "in \(model.destination.place) at \(time)"
        if let activity { return "to \(activity.phrase), landing \(landing)" }
        return "Landing \(landing)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(headline)
                .font(.system(size: isCompact ? 30 : 42, weight: .heavy))
                .monospacedDigit()
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text(detail)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 6)
        .dynamicTypeSize(UIStyle.overMapType)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .allowsHitTesting(false)
    }
}

// MARK: - Booking

enum RouteEnd: String, Identifiable {
    case from = "From", to = "To"
    var id: String { rawValue }
}

enum BookingStep: Int, CaseIterable, Identifiable {
    case task, route, plane

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .task: "Task"
        case .route: "Route"
        case .plane: "Plane"
        }
    }
}

/// The controls at the bottom of the home screen: what you'll do, where you'll fly, and in
/// what. One question at a time, with tabs to jump straight to any of them.
@MainActor
struct BookingDock: View {
    let model: FlightModel
    let airports: AirportStore
    @Binding var step: BookingStep
    @Binding var choosing: RouteEnd?
    @Binding var showSuggestions: Bool
    let onBook: () -> Void

    @State private var gearDown = true
    @State private var isFinding = false
    @AppStorage(SettingsKey.activity) private var activityID = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: FlightModel, airports: AirportStore, step: Binding<BookingStep>,
         choosing: Binding<RouteEnd?>, showSuggestions: Binding<Bool>, onBook: @escaping () -> Void) {
        self.model = model
        self.airports = airports
        self._step = step
        self._choosing = choosing
        self._showSuggestions = showSuggestions
        self.onBook = onBook
    }

    private var activity: FocusActivity? { FocusActivity(rawValue: activityID) }

    private func isDone(_ step: BookingStep) -> Bool {
        switch step {
        case .task: activity != nil
        case .route: model.isValidRoute
        case .plane: true
        }
    }

    private func go(to next: BookingStep) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { step = next }
    }

    var body: some View {
        VStack(spacing: 12) {
            topRow
            content
            mainButton
        }
        .foregroundStyle(.white)
        .dynamicTypeSize(UIStyle.overMapType)
        .sensoryFeedback(.selection, trigger: step)
        .sensoryFeedback(.selection, trigger: model.plane)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .task: taskStep
        case .route: stepPanel { routeStep }
        case .plane: stepPanel { planeStep }
        }
    }

    /// The same height for route and plane, so the map behind stays still between them.
    private func stepPanel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, minHeight: 200, alignment: .top)
            .padding(16)
            .darkPanel()
    }

    // MARK: Tabs

    private var topRow: some View {
        HStack(spacing: 8) {
            if let previous = BookingStep(rawValue: step.rawValue - 1) {
                roundGlass("chevron.left", "Back") { go(to: previous) }
            }
            tabs
            if step != .plane && activity != nil && model.isValidRoute && airports.isLoaded && !isFinding {
                // For anyone happy with last time's choices.
                roundGlass("ticket.fill", "Skip to the ticket", action: onBook)
                    .accessibilityHint("Books with the task, route and plane already chosen")
            }
        }
    }

    private func roundGlass(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(width: 50, height: 50)
                .glassSurface(Circle(), tint: Color.black.opacity(0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(BookingStep.allCases) { item in
                tab(item)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .glassSurface(Capsule(), tint: Color.black.opacity(0.68))
    }

    /// The bar under each tab shows progress: amber for this step, white once it's answered.
    private func tab(_ item: BookingStep) -> some View {
        let isOn = item == step
        let done = isDone(item)
        return Button {
            go(to: item)
        } label: {
            VStack(spacing: 5) {
                Text(item.title)
                    .font(.subheadline.weight(isOn ? .bold : .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Capsule()
                    .fill(isOn ? Palette.amber : Color.white.opacity(done ? 0.8 : 0.25))
                    .frame(width: 34, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title), step \(item.rawValue + 1) of \(BookingStep.allCases.count)")
        .accessibilityValue(done ? "Chosen" : "Not chosen yet")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Task

    /// Two columns of pills straight on the map.
    private var taskStep: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 9) {
            ForEach(FocusActivity.allCases) { item in
                ActivityPill(activity: item, isSelected: item == activity) {
                    choose(item)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func choose(_ item: FocusActivity) {
        activityID = item.rawValue
        Feel.shared.prepare()
        Feel.shared.click()
        Feel.shared.stop(after: 1.5)
    }

    // MARK: Route

    private var routeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                airportButton(.from, model.origin)
                swapButton
                airportButton(.to, model.destination)
            }
            timeChips
            routeNote
        }
    }

    private func airportButton(_ which: RouteEnd, _ airport: Airport) -> some View {
        Button {
            choosing = which
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(which.rawValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSoft)
                Text(airport.code)
                    .font(.system(.title, weight: .heavy))
                    .minimumScaleFactor(0.5)
                Text(airport.place)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .surface(Palette.fill, radius: UIStyle.tileRadius)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose another airport")
    }

    private var swapButton: some View {
        Button {
            model.swapAirports()
        } label: {
            Image(systemName: "arrow.left.arrow.right")
                .font(.headline)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Swap airports")
        .sensoryFeedback(.impact(weight: .light), trigger: model.origin)
    }

    private var timeChips: some View {
        HStack(spacing: 6) {
            ForEach([25, 30, 45, 60], id: \.self) { minutes in
                timeChip(minutes)
            }
            Button {
                showSuggestions = true
            } label: {
                chipLabel("More", isOn: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More flight times and destinations")
        }
        .disabled(isFinding || !airports.isLoaded)
        .opacity(isFinding || !airports.isLoaded ? 0.5 : 1)
    }

    private func timeChip(_ minutes: Int) -> some View {
        let isOn = isClose(model.flightSeconds, to: Double(minutes) * 60)
        return Button {
            findFlight(minutes: minutes)
        } label: {
            chipLabel("\(minutes) min", isOn: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Find a \(minutes) minute flight")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func chipLabel(_ text: String, isOn: Bool) -> some View {
        Text(text)
            .font(.subheadline.weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isOn ? Palette.onAmber : Color.white)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isOn ? Palette.amber : Palette.fill, in: Capsule())
            .contentShape(Capsule())
    }

    private func isClose(_ seconds: Double, to target: Double) -> Bool {
        abs(seconds - target) <= max(90, target * 0.05)
    }

    /// Picks a destination about this long away. Tap again for a different one.
    private func findFlight(minutes: Int) {
        guard airports.isLoaded, !isFinding else { return }
        isFinding = true
        let target = Double(minutes) * 60
        let origin = model.origin
        let plane = model.plane
        let current = model.destination
        let all = airports.airports
        Task { @MainActor in
            let found = await Task.detached(priority: .userInitiated) {
                SuggestionEngine.suggestions(from: origin, plane: plane, targetSeconds: target,
                                             airports: all, sizes: [.large, .medium])
            }.value
            isFinding = false
            // Ignore the answer if a flight started or the question changed meanwhile.
            guard !model.isRunning, model.origin == origin, model.plane == plane else { return }
            let good = found.filter { isClose($0.seconds, to: target) && $0.destination != current }
            if let pick = good.prefix(6).randomElement() {
                model.destination = pick.destination
            } else if !isClose(model.flightSeconds, to: target) {
                // Nothing the right length: the full sheet explains why and offers other choices.
                showSuggestions = true
            }
        }
    }

    @ViewBuilder
    private var routeNote: some View {
        if !model.isValidRoute {
            warning("Pick two different airports.")
        } else if model.isBeyondRange {
            warning("Too far for the \(model.plane.name), which flies \(Int(model.plane.rangeKm).formatted()) km.")
        } else {
            Text("\(Int(model.distanceKm.rounded()).formatted()) km in the \(model.plane.name)")
                .font(.footnote)
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(2)
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.amber)
            .lineLimit(2)
    }

    // MARK: Plane

    private var planeStep: some View {
        VStack(spacing: 10) {
            showroom
            planePicker
        }
        .animation(nil, value: model.plane)          // a new plane appears at once
    }

    /// The plane on a turntable: drag to spin, pinch to zoom, and a lever for the landing gear.
    private var showroom: some View {
        HangarSceneView(plane: model.plane, gearDown: gearDown)
            .frame(height: 130)
            .background {
                RadialGradient(colors: [.white.opacity(0.26), .white.opacity(0)],
                               center: .center, startRadius: 10, endRadius: 190)
            }
            .overlay(alignment: .bottomLeading) { planeFacts }
            .overlay(alignment: .topTrailing) {
                if !Aircraft3D.hasFixedGear(model.plane) { gearLever }
            }
    }

    @ViewBuilder
    private var planeFacts: some View {
        VStack(alignment: .leading, spacing: 1) {
            if model.isBeyondRange {
                warning("Too far for this plane")
            }
            Text("\(model.plane.seats) seats · \(Int(model.plane.cruiseKmh).formatted()) km/h")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Palette.inkSoft)
        }
        .allowsHitTesting(false)
    }

    private var gearLever: some View {
        Button {
            gearDown.toggle()
        } label: {
            Label(gearDown ? "Gear up" : "Gear down",
                  systemImage: gearDown ? "arrow.up.to.line" : "arrow.down.to.line")
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(Palette.fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .medium), trigger: gearDown)
    }

    private var planePicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Plane.all) { plane in
                        planeCard(plane).id(plane.id)
                    }
                }
                .padding(.horizontal, 16)
            }
            .onAppear { proxy.scrollTo(model.plane.id, anchor: .center) }
        }
        .padding(.horizontal, -16)          // cards run to the edges of the panel
    }

    private func planeCard(_ plane: Plane) -> some View {
        let selected = plane == model.plane
        let shape = RoundedRectangle(cornerRadius: UIStyle.tileRadius, style: .continuous)
        return Button {
            model.plane = plane
        } label: {
            HStack(spacing: 8) {
                AircraftPicture(plane: plane)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(plane.name).font(.subheadline.weight(.bold))
                    Text(plane.kind)
                        .font(.caption)
                        .foregroundStyle(selected ? Palette.onAmber : Palette.inkSoft)
                }
                .lineLimit(1)
            }
            .foregroundStyle(selected ? Palette.onAmber : Color.white)
            .padding(.leading, 8)
            .padding(.trailing, 14)
            .frame(minHeight: 60)
            .background(selected ? Palette.amber : Palette.fill, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Main button

    @ViewBuilder
    private var mainButton: some View {
        if let next = BookingStep(rawValue: step.rawValue + 1) {
            Button(isDone(step) ? "Continue to \(next.title.lowercased())" : waitingTitle) { go(to: next) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!isDone(step))
        } else {
            Button(finalTitle, action: finish)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!airports.isLoaded || isFinding)
        }
    }

    private var waitingTitle: String {
        step == .task ? "Pick one to continue" : "Pick two airports"
    }

    private var finalTitle: String {
        if activity == nil { return "Choose a task first" }
        if !model.isValidRoute { return "Fix the route first" }
        return "Get my ticket"
    }

    private func finish() {
        if activity == nil {
            go(to: .task)
        } else if !model.isValidRoute {
            go(to: .route)
        } else {
            onBook()
        }
    }
}

/// A coloured glass capsule for one activity.
private struct ActivityPill: View {
    let activity: FocusActivity
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(activity.emoji).font(.title3)
                Text(activity.title)
                    .font(.headline)
                    .minimumScaleFactor(0.7)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill").font(.subheadline.weight(.bold))
                }
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 46)
            .glassSurface(Capsule(), tint: activity.color.strongFill.opacity(isSelected ? 1 : 0.72))
            .overlay {
                Capsule()
                    .strokeBorder(.white.opacity(isSelected ? 1 : 0.4), lineWidth: isSelected ? 3 : 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(activity.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
                            .foregroundStyle(Palette.badText)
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
            .sheetStyle(title)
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
                .font(.headline.weight(.heavy))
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
                Image(systemName: "checkmark").foregroundStyle(Palette.accentText)
            }
        }
    }
}
