import SwiftUI
import MapKit
import Combine

struct ContentView: View {
    @State private var model = FlightModel()
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var mapHeading: Double = 0
    @State private var followPlane = false
    @State private var satellite = false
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
                if followPlane { centerOnPlane() }
            }
            .onChange(of: model.origin) { fitRoute() }
            .onChange(of: model.destination) { fitRoute() }
            .onAppear { FlightModel.requestNotificationPermission() }
    }

    // MARK: Layout

    @ViewBuilder
    private var layout: some View {
        if useSidebar {
            map.safeAreaInset(edge: .leading, spacing: 0) {
                ScrollView {
                    ControlPanel(model: model, isSidebar: true)
                        .padding(.vertical, 10)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: horizontalSizeClass == .regular ? 400 : 360)
            }
        } else {
            map.safeAreaInset(edge: .bottom) { ControlPanel(model: model) }
        }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $cameraPosition) {
            if model.isValidRoute {
                // Planned great-circle route.
                MapPolyline(coordinates: [model.origin.coordinate, model.destination.coordinate],
                            contourStyle: .geodesic)
                    .stroke(.white.opacity(0.8),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [8, 6]))

                // Part already flown.
                if model.progress > 0 {
                    MapPolyline(coordinates: [model.origin.coordinate, model.planeCoordinate],
                                contourStyle: .geodesic)
                        .stroke(model.plane.tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }

            Marker(model.origin.code, systemImage: "airplane.departure", coordinate: model.origin.coordinate)
                .tint(.green)
            Marker(model.destination.code, systemImage: "airplane.arrival", coordinate: model.destination.coordinate)
                .tint(.red)

            if model.isValidRoute {
                Annotation(model.plane.name, coordinate: model.planeCoordinate, anchor: .center) {
                    PlaneIcon(tint: model.plane.tint,
                              // The SF Symbol points east, so subtract 90°; also undo any map rotation.
                              rotation: model.planeHeading - 90 - mapHeading)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .continuous) { context in
            mapHeading = context.camera.heading
        }
    }

    private var mapButtons: some View {
        VStack(spacing: 0) {
            Button {
                satellite.toggle()
            } label: {
                Image(systemName: satellite ? "map" : "globe.americas.fill")
                    .frame(width: 44, height: 44)
            }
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
        if model.hasLanded {
            Label("Landed in \(model.destination.city) (\(model.destination.code))",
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
        cameraPosition = .camera(MapCamera(centerCoordinate: model.planeCoordinate,
                                           distance: 3_000_000,
                                           heading: mapHeading,
                                           pitch: 0))
    }

    private func fitRoute() {
        followPlane = false
        withAnimation { cameraPosition = .automatic }
    }
}

struct PlaneIcon: View {
    let tint: Color
    let rotation: Double

    var body: some View {
        Image(systemName: "airplane")
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(tint)
            .shadow(color: .black.opacity(0.5), radius: 2, x: 1, y: 1)
            .rotationEffect(.degrees(rotation))
            .padding(6)
            .background(Circle().fill(.white.opacity(0.85)))
            .overlay(Circle().stroke(tint, lineWidth: 2))
    }
}

// MARK: - Bottom panel

struct ControlPanel: View {
    @Bindable var model: FlightModel
    var isSidebar = false

    var body: some View {
        VStack(spacing: 12) {
            routePickers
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
    }

    private var routePickers: some View {
        HStack {
            airportMenu(title: "From", selection: $model.origin)
            Button {
                model.swapAirports()
            } label: {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .font(.title2)
            }
            airportMenu(title: "To", selection: $model.destination)
        }
    }

    private func airportMenu(title: String, selection: Binding<Airport>) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(Airport.all) { airport in
                    Text("\(airport.city) (\(airport.code))").tag(airport)
                }
            }
        } label: {
            VStack(spacing: 2) {
                Text(title.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(selection.wrappedValue.code)
                    .font(.title.weight(.bold).monospaced())
                Text(selection.wrappedValue.city)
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
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "airplane")
                        .foregroundStyle(plane.tint)
                    Text(plane.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Text("\(plane.kind) · \(Int(plane.cruiseKmh)) km/h")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: isSidebar ? .infinity : nil, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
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

    private var stats: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top) {
                stat("Distance", model.isValidRoute ? Format.distance(model.distanceKm) : "—")
                stat("Flight time", model.isValidRoute ? Format.hoursMinutes(model.flightHours) : "—")
            }
            HStack(alignment: .top) {
                stat("Time left", model.isValidRoute ? Format.clock(model.remainingRealSeconds) : "—",
                     big: true)
                stat("Lands at", model.isValidRoute
                     ? Date.now.addingTimeInterval(model.remainingRealSeconds)
                        .formatted(date: .omitted, time: .shortened)
                     : "—",
                     big: true)
            }
            if !model.isValidRoute {
                note("Pick two different airports.", color: .orange)
            } else if model.isBeyondRange {
                note("Beyond the \(model.plane.name)'s range (\(Int(model.plane.rangeKm)) km) — it would need fuel stops.",
                     color: .orange)
            } else {
                note("Includes ~30 min for taxi, takeoff and landing. Timer runs at \(Format.scale(model.timeScale)) speed.",
                     color: .secondary)
            }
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

    private var controls: some View {
        VStack(spacing: 10) {
            Picker("Speed", selection: $model.timeScale) {
                ForEach(FlightModel.timeScales, id: \.self) { s in
                    Text(Format.scale(s)).tag(s)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                Button {
                    if model.isRunning { model.pause() } else { model.start() }
                } label: {
                    Label(model.isRunning ? "Pause" : (model.progress > 0 && !model.hasLanded ? "Resume" : "Take off"),
                          systemImage: model.isRunning ? "pause.fill" : "airplane.departure")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(model.plane.tint)
                .disabled(!model.isValidRoute)

                Button {
                    model.resetFlight()
                } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                .disabled(model.progress == 0)
            }
            .controlSize(.large)
        }
    }
}
