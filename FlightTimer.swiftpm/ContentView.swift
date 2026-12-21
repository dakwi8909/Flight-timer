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
    // Focus flights.
    @State private var session = FocusSession()
    @State private var logbook = Logbook()
    @State private var blocker = AppBlocker()
    @State private var bookingDraft: Booking?
    @State private var showLogbook = false
    @State private var showSettings = false
    @AppStorage(SettingsKey.passengerName) private var passengerName = ""
    @Environment(\.scenePhase) private var scenePhase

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
                if running && model.elapsed < 1 { followPlane = true }
            }
            .task {
                await airports.load()
                // The starting airports get their runways once the full list is in.
                model.refreshAirports(from: airports)
            }
    }

    // MARK: Layout

    @ViewBuilder
    private var layout: some View {
        if useSidebar {
            map.safeAreaInset(edge: .leading, spacing: 0) {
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
                .frame(width: horizontalSizeClass == .regular ? 400 : 360)
            }
        } else {
            map.safeAreaInset(edge: .bottom) {
                if session.isFlying {
                    FocusHUD(session: session, model: model, blocker: blocker, onEnd: endFlightEarly)
                } else {
                    ControlPanel(model: model, airports: airports, onBook: bookFlight)
                }
            }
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

    /// Size of the plane on screen: bigger aircraft look bigger, and it grows a little as you zoom in.
    private var planeIconSize: Double {
        let byLength = 24 + 0.45 * model.plane.lengthM
        let zoomBoost = min(2.2, max(1, 2_000_000 / max(mapDistance, 1)))
        return byLength * zoomBoost
    }

    /// 0 on the ground, 1 at this plane's cruising altitude.
    private var altitudeFraction: Double {
        min(1, model.state.altitudeM / max(1, model.plane.performance.cruiseAltitudeM))
    }

    private var map: some View {
        Map(position: $cameraPosition) {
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
                                       bankDeg: model.planeBank, mapPitchDeg: mapPitch, gearDown: model.gearDown)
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
    }

    private var mapButtons: some View {
        VStack(spacing: 0) {
            Menu {
                Picker("Map", selection: $mapLook) {
                    ForEach(MapLook.allCases) { look in
                        Label(look.rawValue, systemImage: look.symbol).tag(look)
                    }
                }
            } label: {
                Image(systemName: mapLook.symbol)
                    .frame(width: 44, height: 44)
            }
            Divider().frame(width: 44)
            Button {
                showLogbook = true
            } label: {
                Image(systemName: "book.closed")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Logbook")
            Divider().frame(width: 44)
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings")
            Divider().frame(width: 44)
            Button {
                followPlane.toggle()
                if followPlane { centerOnPlane() } else { fitRoute() }
            } label: {
                Image(systemName: followPlane ? "location.fill" : "location")
                    .frame(width: 44, height: 44)
            }
        }
        .font(.title3)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .padding(.trailing, 12)
        .padding(.top, 60)
    }

    @ViewBuilder
    private var landedBanner: some View {
        if model.hasLanded && !session.isFlying && session.summary == nil {
            Label("Arrived at the gate in \(model.destination.place) (\(model.destination.code))",
                  systemImage: "airplane.arrival")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.green, in: Capsule())
                .foregroundStyle(.white)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func centerOnPlane() {
        // Close in on the runway for taxi, takeoff and landing; pull back as it climbs.
        let distance = 4_000 + model.state.altitudeM * 110
        cameraPosition = .camera(MapCamera(centerCoordinate: model.planeCoordinate,
                                           distance: distance,
                                           heading: mapHeading,
                                           pitch: mapPitch))
    }

    private func fitRoute() {
        followPlane = false
        withAnimation { cameraPosition = .automatic }
    }
}

// MARK: - Bottom / side panel

struct ControlPanel: View {
    @Bindable var model: FlightModel
    let airports: AirportStore
    var isSidebar = false
    /// Opens the boarding pass for the chosen route and plane.
    var onBook: () -> Void = {}

    @State private var choosing: Choosing?
    @State private var showSuggestions = false

    enum Choosing: String, Identifiable {
        case from = "From", to = "To"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 12) {
            routePickers
            Button {
                showSuggestions = true
            } label: {
                Label("Suggest a flight for my timer", systemImage: "timer")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            if isSidebar { currentPlane }
            planePicker
            stats
            ProgressView(value: model.progress)
                .tint(model.plane.tint)
            controls
        }
        .padding(isSidebar ? 20 : 16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(isSidebar ? 0.15 : 0), radius: 10)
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
                    .font(.title2)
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
            .background(Color(.systemBackground).opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        }
        .foregroundStyle(.primary)
    }

    // MARK: Planes

    private var currentPlane: some View {
        HStack(spacing: 14) {
            AircraftPicture(plane: model.plane)
                .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.plane.name).font(.headline)
                Text(model.plane.kind).font(.subheadline).foregroundStyle(.secondary)
                Text("\(Int(model.plane.cruiseKmh)) km/h · \(model.plane.seats) seats · \(Int(model.plane.rangeKm).formatted()) km range")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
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
            withAnimation { model.plane = plane }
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
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? plane.tint.opacity(0.25) : Color.secondary.opacity(0.1))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? plane.tint : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: Stats

    private var stats: some View {
        VStack(spacing: 6) {
            phaseRow
            HStack(alignment: .top) {
                stat("Distance", model.isValidRoute ? Format.distance(model.distanceKm) : "—")
                stat("Gate to gate", model.isValidRoute ? Format.hoursMinutes(model.flightHours) : "—")
            }
            HStack(alignment: .top) {
                stat("Time left", model.isValidRoute ? Format.clock(model.remainingSeconds) : "—",
                     big: true)
                stat("Lands at", model.isValidRoute
                     ? Date.now.addingTimeInterval(model.remainingSeconds)
                        .formatted(date: .omitted, time: .shortened)
                     : "—",
                     big: true)
            }
            if !model.isValidRoute {
                note("Pick two different airports.", color: .orange)
            } else if model.isBeyondRange {
                note("Beyond the \(model.plane.name)'s range (\(Int(model.plane.rangeKm).formatted()) km) — it would need fuel stops.",
                     color: .orange)
            } else {
                note("Real time: 30 s taxi each way, takeoff, climb, cruise, descent and landing.",
                     color: .secondary)
            }
        }
    }

    private var phaseRow: some View {
        let state = model.state
        return HStack(spacing: 10) {
            Image(systemName: state.phase.symbol)
                .font(.title3)
                .foregroundStyle(model.plane.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(state.phase.rawValue)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let runway = runwayText(for: state.phase) {
                    Text(runway)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Format.altitude(state.altitudeM))
                Text("\(Int(state.speedKmh.rounded())) km/h")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(model.plane.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func runwayText(for phase: FlightPhase) -> String? {
        switch phase {
        case .atGate, .taxiOut, .takeoff, .climb:
            model.path.departureRunway.map { "\(model.origin.code) runway \($0)" }
        case .descent, .landing, .taxiIn, .arrived:
            model.path.arrivalRunway.map { "\(model.destination.code) runway \($0)" }
        case .cruise:
            nil
        }
    }

    private func stat(_ label: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(big ? .title2.weight(.bold).monospacedDigit() : .subheadline.weight(.semibold))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Controls

    private var controls: some View {
        Button {
            onBook()
        } label: {
            Label("Book flight", systemImage: "ticket")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(model.plane.tint)
        .controlSize(.large)
        .disabled(!model.isValidRoute)
    }
}

// MARK: - Airport search

struct AirportPickerSheet: View {
    let title: String
    let store: AirportStore
    @Binding var selection: Airport

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var size: Airport.Size?

    private var results: [Airport] { store.search(query, size: size) }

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
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ForEach(results) { airport in
                        Button {
                            selection = airport
                            dismiss()
                        } label: {
                            AirportRow(airport: airport, selected: airport == selection)
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name, city, country or code")
            .autocorrectionDisabled()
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
            Text(airport.size.label)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(airport.size.color.opacity(0.2), in: Capsule())
                .foregroundStyle(airport.size.color)
            if selected {
                Image(systemName: "checkmark").foregroundStyle(.tint)
            }
        }
    }
}
