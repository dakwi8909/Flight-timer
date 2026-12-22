import SwiftUI
import UserNotifications
import FamilyControls
import UIKit

/// One focus flight, from boarding to arrival: starts the plane, the cabin sound and app
/// blocking, counts every time you leave the app, and writes the logbook entry at the end.
@MainActor
@Observable
final class FocusSession {
    private(set) var booking: Booking?
    private(set) var startedAt: Date?
    /// Times the app was left during this flight.
    private(set) var distractions = 0
    /// Set when a flight ends; drives the arrival screen.
    var summary: LogEntry?

    var isFlying: Bool { booking != nil }

    private var lastAudioUpdate = Date.distantPast
    private var leftAt: Date?
    private static let reminderID = "focus-return-reminder"

    // MARK: Settings (same keys and defaults as the settings screen)

    private func setting(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    // MARK: Flight

    func board(_ booking: Booking, model: FlightModel, blocker: AppBlocker) {
        model.resetFlight()
        self.booking = booking
        startedAt = Date()
        distractions = 0
        summary = nil
        model.start()
        saveFlight()
        startCabin(booking, blocker: blocker)
    }

    /// Sound, app blocking and the screen lock, for a new flight or a resumed one.
    private func startCabin(_ booking: Booking, blocker: AppBlocker) {
        let audio = CabinAudio.shared
        audio.soundOn = setting(SettingsKey.cabinSound)
        audio.beginFlight(booking)

        if setting(SettingsKey.blockApps) { blocker.startBlocking() }
        UIApplication.shared.isIdleTimerDisabled = setting(SettingsKey.keepScreenAwake)
    }

    // MARK: Surviving a closed app

    /// The flight in progress, so it isn't lost when iOS closes the app in the background.
    private struct SavedFlight: Codable {
        var booking: Booking
        var startedAt: Date
        var distractions: Int
    }

    private static let savedFlightKey = "flightInProgress"

    private func saveFlight() {
        guard let booking, let startedAt else { return }
        let flight = SavedFlight(booking: booking, startedAt: startedAt, distractions: distractions)
        guard let data = try? JSONEncoder().encode(flight) else { return }
        UserDefaults.standard.set(data, forKey: Self.savedFlightKey)
    }

    /// Picks up a flight that was in the air when the app closed. If it has landed since, the
    /// next tick writes it in the logbook and shows the arrival. Needs the full airport list.
    /// Returns false when there is nothing to pick up.
    func resumeSavedFlight(model: FlightModel, airports: AirportStore, logbook: Logbook,
                           blocker: AppBlocker) -> Bool {
        guard booking == nil else { return false }
        guard let data = UserDefaults.standard.data(forKey: Self.savedFlightKey) else {
            blocker.stopBlocking()          // nothing in the air, so nothing should be blocked
            return false
        }
        guard !airports.loadFailed else { return false }
        guard let saved = try? JSONDecoder().decode(SavedFlight.self, from: data),
              !logbook.entries.contains(where: { $0.booking.id == saved.booking.id }),
              let origin = airports.airport(ident: saved.booking.originIdent),
              let destination = airports.airport(ident: saved.booking.destinationIdent),
              let plane = Plane.all.first(where: { $0.name == saved.booking.planeName }),
              origin != destination else {
            UserDefaults.standard.removeObject(forKey: Self.savedFlightKey)
            blocker.stopBlocking()
            return false
        }
        model.plane = plane
        model.origin = origin
        model.destination = destination
        booking = saved.booking
        startedAt = saved.startedAt
        distractions = saved.distractions
        summary = nil
        let flown = Date().timeIntervalSince(saved.startedAt)
        model.resume(at: flown)
        if flown < model.flightSeconds { startCabin(saved.booking, blocker: blocker) }
        return true
    }

    /// Call often (every frame is fine): keeps the cabin sound in step and spots the arrival.
    func tick(model: FlightModel, altitudeFraction: Double, logbook: Logbook, blocker: AppBlocker) {
        guard booking != nil else { return }
        let now = Date()
        if now.timeIntervalSince(lastAudioUpdate) >= 1 {
            lastAudioUpdate = now
            let audio = CabinAudio.shared
            audio.soundOn = setting(SettingsKey.cabinSound)
            let s = model.state
            audio.update(phase: s.phase, speedKmh: s.speedKmh, altitudeFraction: altitudeFraction)
        }
        if model.hasLanded {
            finish(model: model, completed: true, logbook: logbook, blocker: blocker)
        }
    }

    /// Ends the flight before it reaches the gate.
    func endEarly(model: FlightModel, logbook: Logbook, blocker: AppBlocker) {
        guard booking != nil else { return }
        model.pause()
        finish(model: model, completed: false, logbook: logbook, blocker: blocker)
    }

    private func finish(model: FlightModel, completed: Bool, logbook: Logbook, blocker: AppBlocker) {
        guard let booking else { return }
        let flown = completed ? model.flightSeconds : model.elapsed
        let start = startedAt ?? booking.departure
        // The app may only be opened again long after the landing.
        let end = completed ? min(Date(), start.addingTimeInterval(flown)) : Date()
        let entry = LogEntry(booking: booking, startedAt: start, endedAt: end,
                             flownSeconds: flown, completed: completed, distractions: distractions)
        logbook.record(entry)
        UserDefaults.standard.removeObject(forKey: Self.savedFlightKey)
        CabinAudio.shared.endFlight()
        blocker.stopBlocking()
        UIApplication.shared.isIdleTimerDisabled = false
        cancelReminder()
        self.booking = nil
        summary = entry
    }

    // MARK: Leaving the app

    /// The app went to the background mid-flight.
    func appLeft() {
        guard let booking, leftAt == nil else { return }
        leftAt = Date()
        distractions += 1
        saveFlight()
        scheduleReminder(booking)
    }

    /// The app came back.
    func appReturned() {
        leftAt = nil
        cancelReminder()
    }

    private static var notificationCenter: UNUserNotificationCenter? {
        guard Bundle.main.bundleIdentifier != nil, Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return UNUserNotificationCenter.current()
    }

    private func scheduleReminder(_ booking: Booking) {
        guard let center = Self.notificationCenter else { return }
        let content = UNMutableNotificationContent()
        content.title = "Please return to your seat"
        let task = booking.activity?.phrase ?? "keep focusing"
        content.body = "Flight \(booking.flightNumber) to \(booking.destinationCity) is still in the air. Come back to \(task)."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        center.add(UNNotificationRequest(identifier: Self.reminderID, content: content, trigger: trigger))
    }

    private func cancelReminder() {
        Self.notificationCenter?.removePendingNotificationRequests(withIdentifiers: [Self.reminderID])
    }
}

// MARK: - In-flight display

/// The panel over the picture while a focus flight is in the air: what you're doing, a big
/// countdown and the route. Tap the arrow for the instruments.
@MainActor
struct FocusHUD: View {
    let session: FocusSession
    let model: FlightModel
    let blocker: AppBlocker
    let onEnd: () -> Void

    @State private var confirmEnd = false
    @AppStorage("showInstruments") private var showInstruments = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(session: FocusSession, model: FlightModel, blocker: AppBlocker, onEnd: @escaping () -> Void) {
        self.session = session
        self.model = model
        self.blocker = blocker
        self.onEnd = onEnd
    }

    private var isLandscapePhone: Bool { verticalSizeClass == .compact }
    /// The panel shares the height with the map here, so it keeps to the essentials.
    private var isNarrow: Bool { horizontalSizeClass != .regular && !isLandscapePhone }

    private var arrivalTime: String {
        Date.now.addingTimeInterval(model.remainingSeconds).formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        Group {
            if isLandscapePhone {
                // Scrolls only when the open instruments don't fit.
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }.scrollIndicators(.hidden)
                }
            } else {
                content
            }
        }
        .foregroundStyle(.white)
        .darkPanel()
        .dynamicTypeSize(UIStyle.overMapType)
        .sensoryFeedback(.impact(weight: .light), trigger: model.state.phase)
        .confirmationDialog("End this flight early?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End flight", role: .destructive) { onEnd() }
            Button("Keep flying", role: .cancel) {}
        } message: {
            Text("It will be saved in your logbook as ended early.")
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            countdown
            FlightTrack(progress: model.progress, from: model.origin.code, to: model.destination.code)
            if showInstruments { instruments }
            footer
        }
        .padding(18)
    }

    // MARK: Always visible

    private var header: some View {
        HStack(spacing: 8) {
            if let activity = session.booking?.activity {
                ActivityBadge(activity: activity)
            } else {
                Text(session.booking?.flightNumber ?? "").font(.subheadline.weight(.bold))
            }
            if session.distractions > 0 { interruptions }
            Spacer(minLength: 4)
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { showInstruments.toggle() }
            } label: {
                Image(systemName: showInstruments ? "chevron.down" : "chevron.up")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 44, height: 36)
                    .background(Palette.fill, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showInstruments ? "Hide the instruments" : "Show the instruments")
        }
    }

    private var interruptions: some View {
        Label("\(session.distractions)", systemImage: "bell.badge.fill")
            .font(.caption.weight(.bold).monospacedDigit())
            .foregroundStyle(Palette.amber)
            .accessibilityLabel(session.distractions == 1 ? "1 interruption" : "\(session.distractions) interruptions")
    }

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Format.clock(model.remainingSeconds))
                .font(.system(size: isLandscapePhone ? 54 : 68, weight: .heavy).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("until \(model.destination.place), \(arrivalTime)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        let phase = model.state.phase
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Label(stageText(phase), systemImage: phase.symbol)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                gearLights
            }
            Spacer(minLength: 4)
            Button("End", role: .destructive) { confirmEnd = true }
                .buttonStyle(QuietButtonStyle(color: Palette.badText, height: 44))
                .accessibilityLabel("End flight early")
        }
    }

    private func stageText(_ phase: FlightPhase) -> String {
        switch phase {
        case .taxiOut, .takeoff:
            return model.path.departureRunway.map { "\(phase.rawValue) · \($0)" } ?? phase.rawValue
        case .landing:
            return model.path.arrivalRunway.map { "\(phase.rawValue) · \($0)" } ?? phase.rawValue
        default:
            return phase.rawValue
        }
    }

    /// Three lights, as on a real flight deck: green = down and locked, amber = moving, dark = up.
    private var gearLights: some View {
        let gear = Aircraft3D.hasFixedGear(model.plane) ? 1 : model.gearAmount
        let color: Color = gear >= 1 ? Palette.goodText : (gear > 0 ? Palette.amber : Color.white.opacity(0.25))
        return HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { _ in
                Circle()
                    .fill(color)
                    .frame(width: 9, height: 9)
                    .shadow(color: gear > 0 ? color.opacity(0.9) : Color.clear, radius: 4)
            }
            Text(gear >= 1 ? "Gear down" : (gear > 0 ? "Gear moving" : "Gear up"))
                .font(.caption)
                .foregroundStyle(Palette.inkSoft)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Instruments

    private var instruments: some View {
        let state = model.state
        return VStack(alignment: .leading, spacing: 14) {
            if !isNarrow { PhaseSteps(phase: state.phase) }
            HStack(spacing: 10) {
                StatTile(label: "Altitude", value: state.altitudeM < 15 ? "Ground" : Format.altitude(state.altitudeM))
                StatTile(label: "Speed", value: "\(Int(state.speedKmh.rounded()).formatted()) km/h")
            }
            HStack(spacing: 10) {
                StatTile(label: "Flight", value: session.booking?.flightNumber ?? "—")
                StatTile(label: "Seat", value: seatText)
            }
            if !isNarrow { StatTile(label: "Aircraft", value: model.plane.name) }
            focusStatus
        }
        .transition(.opacity)
    }

    private var seatText: String {
        guard let seat = session.booking?.seat, !seat.isEmpty else { return "—" }
        return seat
    }

    private var focusStatus: some View {
        Label(blocker.isShielding ? "Distracting apps are blocked" : "Stay in the app to keep focusing",
              systemImage: blocker.isShielding ? "lock.shield.fill" : "moon.fill")
            .font(.caption)
            .foregroundStyle(Palette.inkSoft)
            .lineLimit(2)
    }
}

/// The route as a line, with the plane sliding along it.
struct FlightTrack: View {
    let progress: Double
    let from: String
    let to: String

    var body: some View {
        HStack(spacing: 10) {
            Text(from)
            GeometryReader { geo in
                let x = geo.size.width * min(1, max(0, progress))
                let y = geo.size.height / 2
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25)).frame(height: 4)
                    Capsule().fill(Palette.amber).frame(width: max(4, x), height: 4)
                    Image(systemName: "airplane")
                        .font(.system(size: 18, weight: .bold))
                        .position(x: min(max(x, 9), max(9, geo.size.width - 9)), y: y)
                }
            }
            .frame(height: 24)
            Text(to)
        }
        .font(.headline.weight(.heavy))
        .foregroundStyle(.white)
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel("\(from) to \(to), \(Int(progress * 100)) percent of the way")
    }
}

/// The stages of the flight, with the current one lit up.
struct PhaseSteps: View {
    let phase: FlightPhase

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let steps: [(name: String, symbol: String)] = [
        ("Taxi", "road.lanes"), ("Takeoff", "airplane.departure"), ("Climb", "arrow.up.right"),
        ("Cruise", "airplane"), ("Descent", "arrow.down.right"), ("Landing", "airplane.arrival")]

    private var current: Int {
        switch phase {
        case .atGate, .taxiOut: return 0
        case .takeoff: return 1
        case .climb: return 2
        case .cruise: return 3
        case .descent: return 4
        case .landing, .taxiIn, .arrived: return 5
        }
    }

    init(phase: FlightPhase) {
        self.phase = phase
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<PhaseSteps.steps.count, id: \.self) { i in
                stepView(i)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel("Stage: \(PhaseSteps.steps[current].name)")
    }

    private func stepView(_ i: Int) -> some View {
        let step = PhaseSteps.steps[i]
        let isCurrent = i == current
        return VStack(spacing: 5) {
            Image(systemName: i < current ? "checkmark" : step.symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(isCurrent ? Palette.onAmber : Color.white)
                .frame(width: 34, height: 34)
                .background(isCurrent ? Palette.amber : Color.white.opacity(i < current ? 0.22 : 0.08), in: Circle())
            Text(step.name)
                .font(.caption2.weight(isCurrent ? .bold : .regular))
                .foregroundStyle(isCurrent ? Color.white : Palette.inkSoft)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Settings

@MainActor
struct FocusSettingsSheet: View {
    @Bindable var blocker: AppBlocker

    @AppStorage(SettingsKey.passengerName) private var passengerName = ""
    @AppStorage(SettingsKey.cabinSound) private var cabinSound = true
    @AppStorage(SettingsKey.keepScreenAwake) private var keepAwake = true
    @AppStorage(SettingsKey.blockApps) private var blockApps = true

    @Environment(\.dismiss) private var dismiss
    @State private var showPicker = false
    @State private var asking = false

    init(blocker: AppBlocker) {
        self.blocker = blocker
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: SectionTitle("Passenger")) {
                    TextField("Your name for the boarding pass", text: $passengerName)
                        .textContentType(.name)
                }
                .listRowBackground(Palette.card)

                Section {
                    Toggle(isOn: $cabinSound) { Label("Cabin sound", systemImage: "speaker.wave.2.fill") }
                        .tint(Palette.amber)
                    Toggle(isOn: $keepAwake) { Label("Keep screen on during flights", systemImage: "sun.max.fill") }
                        .tint(Palette.amber)
                } header: {
                    SectionTitle("In flight")
                } footer: {
                    Text("Cabin sound is a soft engine hum with seatbelt chimes. It mixes with your own music.")
                        .foregroundStyle(Palette.inkSoft)
                }
                .listRowBackground(Palette.card)

                Section {
                    Toggle(isOn: $blockApps) { Label("Block apps during flights", systemImage: "lock.shield.fill") }
                        .tint(Palette.amber)
                    switch blocker.status {
                    case .approved:
                        Button {
                            showPicker = true
                        } label: {
                            LabeledContent("Apps and websites to block",
                                           value: blocker.hasSelection ? "\(blocker.selectionCount) chosen" : "None")
                        }
                    case .notAsked:
                        Button {
                            asking = true
                            Task {
                                await blocker.requestAuthorization()
                                asking = false
                            }
                        } label: {
                            HStack {
                                Text("Allow Screen Time access").fontWeight(.semibold)
                                if asking { Spacer(); ProgressView() }
                            }
                        }
                    case .denied:
                        Label("Screen Time access isn't available", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.badText)
                        Button("Try again") {
                            Task { await blocker.requestAuthorization() }
                        }
                    }
                } header: {
                    SectionTitle("App blocking")
                } footer: {
                    Text(blockingFooter).foregroundStyle(Palette.inkSoft)
                }
                .listRowBackground(Palette.card)
            }
            .sheetStyle("Settings", large: true)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .familyActivityPicker(isPresented: $showPicker, selection: $blocker.selection)
        }
    }

    private var blockingFooter: String {
        switch blocker.status {
        case .approved:
            return "The apps you choose are blocked from boarding until you reach the gate."
        case .notAsked:
            return "Uses Screen Time to block distracting apps while you fly."
        case .denied:
            return "Blocking apps needs Apple's Family Controls permission, which Swift Playgrounds can't give an app. "
                + "Build the app with Xcode and add the Family Controls capability to use it. Until then, every time "
                + "you leave the app mid-flight counts as an interruption and you get a reminder to come back."
        }
    }
}
