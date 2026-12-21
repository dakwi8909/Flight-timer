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
        audio.announcementsOn = setting(SettingsKey.announcements)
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
            audio.announcementsOn = setting(SettingsKey.announcements)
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
        CabinAudio.shared.endFlight(booking, completed: completed)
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
struct FocusHUD: View {
    let session: FocusSession
    let model: FlightModel
    let blocker: AppBlocker
    var isSidebar = false
    let onEnd: () -> Void

    @State private var confirmEnd = false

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
        let booking = session.booking
        VStack(alignment: .leading, spacing: isSidebar ? 16 : 10) {
            // Flight and route.
            HStack {
                Label(booking?.flightNumber ?? "", systemImage: "airplane")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.plane.tint)
                Spacer()
                if let seat = booking?.seat, !seat.isEmpty {
                    Text("Seat \(seat)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(model.origin.code).font(.title2.weight(.bold).monospaced())
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                Text(model.destination.code).font(.title2.weight(.bold).monospaced())
                Spacer()
                Text(model.destination.place).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }

            // Countdown.
            VStack(alignment: .leading, spacing: 2) {
                Text("TIME TO GATE")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(Format.clock(model.remainingSeconds))
                    .font(.system(size: isSidebar ? 64 : 48, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("Arrives \(Date.now.addingTimeInterval(model.remainingSeconds).formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: model.progress)
                .tint(model.plane.tint)

            // Stage of the flight.
            HStack(spacing: 10) {
                Image(systemName: state.phase.symbol)
                    .foregroundStyle(model.plane.tint)
                    .frame(width: 24)
                Text(state.phase.rawValue).font(.headline)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Format.altitude(state.altitudeM))
                    Text("\(Int(state.speedKmh.rounded())) km/h")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            // Focus status.
            HStack(spacing: 8) {
                Image(systemName: blocker.isShielding ? "lock.shield.fill" : "iphone.slash")
                    .foregroundStyle(blocker.isShielding ? .green : .secondary)
                Text(blocker.isShielding ? "Distracting apps are blocked"
                                         : "Stay in the app to keep focusing")
                    .font(.caption)
                Spacer()
                if session.distractions > 0 {
                    Text(session.distractions == 1 ? "1 interruption" : "\(session.distractions) interruptions")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }

            Button(role: .destructive) {
                confirmEnd = true
            } label: {
                Label("End flight early", systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .confirmationDialog("End this flight early?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End flight", role: .destructive) { onEnd() }
                Button("Keep flying", role: .cancel) {}
            } message: {
                Text("It will be saved in your logbook as ended early.")
            }
        }
        .padding(isSidebar ? 20 : 16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(isSidebar ? 0.15 : 0), radius: 10)
        .padding(.horizontal, isSidebar ? 14 : 10)
        .padding(.bottom, 4)
    }
}

// MARK: - Settings

@MainActor
struct FocusSettingsSheet: View {
    @Bindable var blocker: AppBlocker

    @AppStorage(SettingsKey.passengerName) private var passengerName = ""
    @AppStorage(SettingsKey.cabinSound) private var cabinSound = true
    @AppStorage(SettingsKey.announcements) private var announcements = true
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
                Section("Passenger") {
                    TextField("Your name for the boarding pass", text: $passengerName)
                        .textContentType(.name)
                }

                Section {
                    Toggle("Cabin sound", isOn: $cabinSound)
                    Toggle("Captain announcements", isOn: $announcements)
                    Toggle("Keep screen on during flights", isOn: $keepAwake)
                } header: {
                    Text("In flight")
                } footer: {
                    Text("Cabin sound is a soft engine hum with seatbelt chimes. It mixes with your own music.")
                }

                Section {
                    Toggle("Block apps during flights", isOn: $blockApps)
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
                            .foregroundStyle(.orange)
                        Button("Try again") {
                            Task { await blocker.requestAuthorization() }
                        }
                    }
                } header: {
                    Text("App blocking")
                } footer: {
                    Text(blockingFooter)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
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
