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

        let audio = CabinAudio.shared
        audio.soundOn = setting(SettingsKey.cabinSound)
        audio.beginFlight(booking)

        if setting(SettingsKey.blockApps) { blocker.startBlocking() }
        UIApplication.shared.isIdleTimerDisabled = setting(SettingsKey.keepScreenAwake)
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
        let entry = LogEntry(booking: booking, startedAt: startedAt ?? booking.departure, endedAt: Date(),
                             flownSeconds: flown, completed: completed, distractions: distractions)
        logbook.record(entry)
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
        content.body = "Flight \(booking.flightNumber) to \(booking.destinationCity) is still in the air. Come back to keep focusing."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        center.add(UNNotificationRequest(identifier: Self.reminderID, content: content, trigger: trigger))
    }

    private func cancelReminder() {
        Self.notificationCenter?.removePendingNotificationRequests(withIdentifiers: [Self.reminderID])
    }
}

// MARK: - In-flight display

/// Replaces the setup panel while a focus flight is in the air: big countdown, stage, progress.
@MainActor
struct FocusHUD: View {
    let session: FocusSession
    let model: FlightModel
    let blocker: AppBlocker
    var isSidebar = false
    let onEnd: () -> Void

    @State private var confirmEnd = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isRoomy: Bool { isSidebar && verticalSizeClass != .compact }
    private var tint: Color { model.plane.tint }
    private var arrivalTime: String {
        Date.now.addingTimeInterval(model.remainingSeconds).formatted(date: .omitted, time: .shortened)
    }

    init(session: FocusSession, model: FlightModel, blocker: AppBlocker, isSidebar: Bool = false,
         onEnd: @escaping () -> Void) {
        self.session = session
        self.model = model
        self.blocker = blocker
        self.isSidebar = isSidebar
        self.onEnd = onEnd
    }

    var body: some View {
        let state = model.state
        VStack(alignment: .leading, spacing: isRoomy ? 18 : 12) {
            header
            countdown
            FlightTrack(progress: model.progress, tint: tint.legible,
                        from: model.origin.code, to: model.destination.code)
            if isSidebar { PhaseSteps(phase: state.phase, tint: tint.strongFill) }
            instruments(state)
            if isSidebar {
                focusStatus
                endButton
            } else {
                // One row on iPhone: the picture needs the height.
                HStack(spacing: 10) {
                    focusStatus
                    endButton
                }
            }
        }
        .padding(isRoomy ? 22 : 16)
        .panelSurface(isSidebar: isSidebar)
        .dynamicTypeSize(UIStyle.typeLimit(sidebar: isSidebar))
        .padding(.horizontal, isSidebar ? 14 : 10)
        .padding(.bottom, 4)
        .environment(\.colorScheme, .dark)          // dim, like a flight deck
        .sensoryFeedback(.impact(weight: .light), trigger: state.phase)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(session.booking?.flightNumber ?? "")
                .font(.system(.subheadline, design: .serif, weight: .bold))
                .foregroundStyle(Palette.cream)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(tint.strongFill, in: Capsule())
            Text(model.plane.name)
                .font(.subheadline)
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(1)
            Spacer()
            if let seat = session.booking?.seat, !seat.isEmpty {
                Label(seat, systemImage: "carseat.right.fill")
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private var countdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("TIME TO GATE")
                .font(.caption2.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(Palette.inkSoft)
            Text(Format.clock(model.remainingSeconds))
                .font(.system(size: isRoomy ? 72 : 50, weight: .bold, design: .serif).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("\(model.destination.place) at \(arrivalTime)")
                .font(.subheadline)
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func instruments(_ state: FlightProfile.State) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(stageText(state.phase), systemImage: state.phase.symbol)
                .font(.system(.headline, design: .serif, weight: .bold))
                .foregroundStyle(tint.legible)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                StatTile(label: "Altitude", value: state.altitudeM < 15 ? "Ground" : Format.altitude(state.altitudeM))
                StatTile(label: "Speed", value: "\(Int(state.speedKmh.rounded()).formatted()) km/h")
                gearLights
            }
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
        let fixed = Aircraft3D.hasFixedGear(model.plane)
        let gear = fixed ? 1 : model.gearAmount
        let color: Color = gear >= 1 ? Color(red: 0.45, green: 0.80, blue: 0.55)
            : (gear > 0 ? Color(red: 0.93, green: 0.68, blue: 0.32) : Palette.cream.opacity(0.18))
        return VStack(alignment: .leading, spacing: 4) {
            Text("Gear")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Palette.inkSoft)
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(color).frame(width: 11, height: 11)
                        .shadow(color: gear > 0 ? color.opacity(0.9) : .clear, radius: 4)
                }
            }
            .frame(height: 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .tileSurface()
        .accessibilityElement()
        .accessibilityLabel(gear >= 1 ? "Landing gear down" : (gear > 0 ? "Landing gear moving" : "Landing gear up"))
    }

    private var focusStatus: some View {
        HStack(spacing: 8) {
            Image(systemName: blocker.isShielding ? "lock.shield.fill" : "moon.fill")
                .foregroundStyle(blocker.isShielding ? Palette.greenText : Palette.inkSoft)
            Text(blocker.isShielding ? "Distracting apps are blocked" : "Stay in the app to keep focusing")
                .font(.caption)
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(2)
            Spacer(minLength: 4)
            if session.distractions > 0 {
                Label("\(session.distractions)", systemImage: "bell.badge.fill")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .accessibilityLabel(session.distractions == 1 ? "1 interruption" : "\(session.distractions) interruptions")
                    .foregroundStyle(Palette.brassText)
            }
        }
    }

    private var endButton: some View {
        Button(role: .destructive) {
            confirmEnd = true
        } label: {
            Text(isSidebar ? "End flight early" : "End early")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: isSidebar ? .infinity : nil)
        }
        .buttonStyle(QuietButtonStyle(color: Palette.burgundyText))
        .confirmationDialog("End this flight early?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End flight", role: .destructive) { onEnd() }
            Button("Keep flying", role: .cancel) {}
        } message: {
            Text("It will be saved in your logbook as ended early.")
        }
    }
}

/// The route as a line, with the plane sliding along it.
struct FlightTrack: View {
    let progress: Double
    let tint: Color
    let from: String
    let to: String

    var body: some View {
        HStack(spacing: 10) {
            Text(from).font(.system(.headline, design: .serif, weight: .bold))
            GeometryReader { geo in
                let x = geo.size.width * min(1, max(0, progress))
                let y = geo.size.height / 2
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.cream.opacity(0.2)).frame(height: 4)
                    Capsule().fill(tint).frame(width: max(4, x), height: 4)
                    Image(systemName: "airplane")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Palette.cream)
                        .shadow(color: tint, radius: 6)
                        .position(x: min(max(x, 9), max(9, geo.size.width - 9)), y: y)
                }
            }
            .frame(height: 24)
            Text(to).font(.system(.headline, design: .serif, weight: .bold))
        }
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel("\(from) to \(to), \(Int(progress * 100)) percent of the way")
    }
}

/// The stages of the flight, with the current one lit up.
struct PhaseSteps: View {
    let phase: FlightPhase
    let tint: Color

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

    init(phase: FlightPhase, tint: Color) {
        self.phase = phase
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<PhaseSteps.steps.count, id: \.self) { i in
                let step = PhaseSteps.steps[i]
                VStack(spacing: 5) {
                    Image(systemName: i < current ? "checkmark" : step.symbol)
                        .font(.footnote.weight(.bold))
                        .frame(width: 34, height: 34)
                        .background(i == current ? tint : Palette.cream.opacity(i < current ? 0.2 : 0.07), in: Circle())
                        .overlay { Circle().strokeBorder(i == current ? Palette.brass : Color.clear, lineWidth: 1) }
                    Text(step.name)
                        .font(.caption2.weight(i == current ? .bold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(i <= current ? Palette.ink : Palette.inkSoft)
                .frame(maxWidth: .infinity)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: current)
        .accessibilityElement()
        .accessibilityLabel("Stage: \(PhaseSteps.steps[current].name)")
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
                    Toggle(isOn: $keepAwake) { Label("Keep screen on during flights", systemImage: "sun.max.fill") }
                } header: {
                    SectionTitle("In flight")
                } footer: {
                    Text("Cabin sound is a soft engine hum with seatbelt chimes. It mixes with your own music.")
                        .foregroundStyle(Palette.inkSoft)
                }
                .listRowBackground(Palette.card)

                Section {
                    Toggle(isOn: $blockApps) { Label("Block apps during flights", systemImage: "lock.shield.fill") }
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
                                Text("Allow Screen Time access")
                                if asking { Spacer(); ProgressView() }
                            }
                        }
                    case .denied:
                        Label("Screen Time access isn't available", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.burgundyText)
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
            .houseSheet("Settings")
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
