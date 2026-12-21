import SwiftUI
import Charts
import Observation

// MARK: - Model

/// Every flight you have flown (or ended early), newest first, saved as JSON in Documents.
@Observable
final class Logbook {
    private(set) var entries: [LogEntry]

    init() {
        entries = Logbook.load()
    }

    /// Adds a flight at the top of the logbook and saves.
    func record(_ entry: LogEntry) {
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
        save()
    }

    func delete(_ entry: LogEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    // MARK: Totals

    var totalFocusSeconds: Double {
        entries.reduce(0) { $0 + max(0, $1.flownSeconds) }
    }

    var completedCount: Int {
        entries.filter { $0.completed }.count
    }

    var totalDistanceKm: Double {
        entries.reduce(0) { sum, entry in
            if entry.completed { return sum + entry.booking.distanceKm }
            let planned = entry.booking.plannedSeconds
            guard planned > 0 else { return sum }
            let fraction = min(max(entry.flownSeconds / planned, 0), 1)
            return sum + entry.booking.distanceKm * fraction
        }
    }

    /// Consecutive days, ending today (or yesterday), with at least one completed flight.
    var currentStreakDays: Int {
        let calendar = Calendar.current
        var days = Set<Date>()
        for entry in entries where entry.completed {
            days.insert(calendar.startOfDay(for: entry.endedAt))
        }
        guard !days.isEmpty else { return 0 }
        var day = calendar.startOfDay(for: Date())
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day),
                  days.contains(yesterday) else { return 0 }
            day = yesterday
        }
        var streak = 0
        while days.contains(day) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    /// Focused time per activity, most first. Flights without an activity are left out.
    var secondsByActivity: [(activity: FocusActivity, seconds: Double)] {
        var totals: [FocusActivity: Double] = [:]
        for entry in entries {
            guard let activity = entry.booking.activity else { continue }
            totals[activity, default: 0] += max(0, entry.flownSeconds)
        }
        return totals.map { (activity: $0.key, seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
    }

    // MARK: Persistence

    private static var fileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("logbook.json")
    }

    private static func load() -> [LogEntry] {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([LogEntry].self, from: data) else { return [] }
        return decoded.sorted { $0.startedAt > $1.startedAt }
    }

    private func save() {
        guard let url = Logbook.fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Formatting helpers

private enum LogbookFormat {
    /// "45 s", "25 min", "1 h 05 min".
    static func duration(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded())
        if total < 60 { return "\(total) s" }
        let minutes = total / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest < 10 ? "\(hours) h 0\(rest) min" : "\(hours) h \(rest) min"
    }

    static func distance(_ km: Double) -> String {
        "\(Int(max(0, km).rounded()).formatted()) km"
    }

    static func interruptions(_ count: Int) -> String {
        count == 1 ? "1 interruption" : "\(count) interruptions"
    }

    static func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    static let stampTints: [Color] = [Palette.ink, Palette.goodText, Palette.accentText, Palette.badText]

    /// A stable small number derived from a string, so stamps keep their tilt and ink.
    static func seed(_ text: String) -> Int {
        text.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
    }
}

// MARK: - Logbook sheet

struct LogbookView: View {
    let logbook: Logbook
    @Environment(\.dismiss) private var dismiss

    init(logbook: Logbook) {
        self.logbook = logbook
    }

    var body: some View {
        NavigationStack {
            Group {
                if logbook.entries.isEmpty {
                    ContentUnavailableView("No flights yet",
                                           systemImage: "airplane.departure",
                                           description: Text("Book a flight to start focusing."))
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .sheetStyle("Logbook", large: true)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var content: some View {
        List {
            Section {
                LogbookStatsGrid(logbook: logbook)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            }

            Section(header: SectionTitle("This week")) {
                LogbookWeekChart(entries: logbook.entries)
                    .frame(height: 160)
                    .padding(.vertical, 6)
            }
            .listRowBackground(Palette.card)

            let activityTimes = activityList
            if !activityTimes.isEmpty {
                Section(header: SectionTitle("Time by activity")) {
                    ForEach(activityTimes) { item in
                        LogbookActivityRow(item: item, longest: activityTimes.first?.seconds ?? 1)
                    }
                }
                .listRowBackground(Palette.card)
                .listRowSeparator(.hidden)
            }

            let stamps = stampList
            if !stamps.isEmpty {
                Section(header: SectionTitle("Passport stamps")) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(stamps) { stamp in
                                LogbookStampBadge(code: stamp.code, date: stamp.date)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Palette.card)
                }
            }

            ForEach(dayGroups) { group in
                Section(header: SectionTitle(LogbookFormat.dayTitle(group.day))) {
                    ForEach(group.entries) { entry in
                        LogbookFlightRow(entry: entry)
                            .listRowBackground(Palette.card)
                    }
                    .onDelete { offsets in
                        let doomed = offsets.compactMap { index in
                            index < group.entries.count ? group.entries[index] : nil
                        }
                        withAnimation {
                            for entry in doomed { logbook.delete(entry) }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var dayGroups: [LogbookDayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: logbook.entries) { calendar.startOfDay(for: $0.startedAt) }
        return grouped.keys.sorted(by: >).map { day in
            LogbookDayGroup(day: day,
                            entries: (grouped[day] ?? []).sorted { $0.startedAt > $1.startedAt })
        }
    }

    private var activityList: [LogbookActivityTime] {
        logbook.secondsByActivity.map { LogbookActivityTime(activity: $0.activity, seconds: $0.seconds) }
    }

    /// Distinct destinations of completed flights, most recent visit first.
    private var stampList: [LogbookStamp] {
        var seen = Set<String>()
        var result: [LogbookStamp] = []
        for entry in logbook.entries where entry.completed {
            let code = entry.booking.destinationCode
            if code.isEmpty || seen.contains(code) { continue }
            seen.insert(code)
            result.append(LogbookStamp(code: code, date: entry.endedAt))
        }
        return result
    }
}

private struct LogbookDayGroup: Identifiable {
    let day: Date
    let entries: [LogEntry]
    var id: Date { day }
}

private struct LogbookActivityTime: Identifiable {
    let activity: FocusActivity
    let seconds: Double
    var id: String { activity.id }
}

private struct LogbookStamp: Identifiable {
    let code: String
    let date: Date
    var id: String { code }
}

// MARK: Stats

private struct LogbookStatsGrid: View {
    let logbook: Logbook

    private var streak: String {
        logbook.currentStreakDays == 1 ? "1 day" : "\(logbook.currentStreakDays) days"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                Text(LogbookFormat.duration(logbook.totalFocusSeconds))
                    .font(.system(size: 50, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text("of focus so far")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.inkSoft)
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top, spacing: 12) {
                StatTile(label: "Flights", value: "\(logbook.completedCount)")
                StatTile(label: "Distance", value: LogbookFormat.distance(logbook.totalDistanceKm))
                StatTile(label: "Streak", value: streak)
            }
        }
    }
}

// MARK: Time by activity

/// One activity with a bar, as long as its share of the biggest one.
private struct LogbookActivityRow: View {
    let item: LogbookActivityTime
    let longest: Double

    private var share: Double { min(1, max(0.02, item.seconds / max(longest, 1))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(item.activity.emoji).accessibilityHidden(true)
                Text(item.activity.title).fontWeight(.semibold)
                Spacer(minLength: 8)
                Text(LogbookFormat.duration(item.seconds))
                    .fontWeight(.bold)
                    .monospacedDigit()
            }
            .font(.subheadline)
            GeometryReader { geo in
                Capsule()
                    .fill(item.activity.color)
                    .frame(width: geo.size.width * share)
            }
            .frame(height: 8)
            .background(Palette.fill, in: Capsule())
            .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Week chart

private struct LogbookChartDay: Identifiable {
    let id: Int
    let label: String
    let minutes: Double
}

private struct LogbookWeekChart: View {
    let entries: [LogEntry]

    private var days: [LogbookChartDay] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var result: [LogbookChartDay] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let seconds = entries
                .filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
                .reduce(0.0) { $0 + max(0, $1.flownSeconds) }
            let label = offset == 0 ? "Today" : day.formatted(.dateTime.weekday(.abbreviated))
            result.append(LogbookChartDay(id: offset, label: label, minutes: seconds / 60))
        }
        return result
    }

    var body: some View {
        Chart(days) { day in
            BarMark(x: .value("Day", day.label),
                    y: .value("Minutes", day.minutes))
                .foregroundStyle(day.id == 0 ? Palette.amber : Palette.ink.opacity(0.8))
                .cornerRadius(4)
        }
        .chartYAxisLabel("min")
    }
}

// MARK: Passport stamp

private struct LogbookStampBadge: View {
    let code: String
    let date: Date

    private var seed: Int { LogbookFormat.seed(code) }
    private var tint: Color { LogbookFormat.stampTints[seed % LogbookFormat.stampTints.count] }
    private var tilt: Double { Double(seed % 31) - 15 }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(tint, lineWidth: 3)
            Circle()
                .strokeBorder(tint.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .padding(6)
            VStack(spacing: 1) {
                Image(systemName: "airplane")
                    .font(.system(size: 10, weight: .bold))
                Text(code)
                    .font(.system(size: 20, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(date.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)).uppercased())
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(12)
            .foregroundStyle(tint)
        }
        .frame(width: 84, height: 84)
        .opacity(0.88)
        .rotationEffect(.degrees(tilt))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Visited \(code)")
    }
}

// MARK: Flight row

private struct LogbookFlightRow: View {
    let entry: LogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            topLine
            route
            details
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var topLine: some View {
        HStack(spacing: 8) {
            if let activity = entry.booking.activity { ActivityBadge(activity: activity) }
            Spacer(minLength: 4)
            StatusTag(text: entry.completed ? "Landed" : "Ended early",
                      fill: entry.completed ? Palette.good : Palette.live)
        }
    }

    private var route: some View {
        let booking = entry.booking
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(booking.originCode)
            Image(systemName: "airplane")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Palette.inkSoft)
            Text(booking.destinationCode)
            Spacer(minLength: 8)
            Text(LogbookFormat.duration(entry.flownSeconds)).monospacedDigit()
        }
        .font(.title2.weight(.heavy))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(cities)
            if entry.distractions > 0 {
                Label(LogbookFormat.interruptions(entry.distractions), systemImage: "bell.badge")
                    .foregroundStyle(Palette.badText)
            }
        }
        .font(.footnote)
        .foregroundStyle(Palette.inkSoft)
        .lineLimit(2)
    }

    private var cities: String {
        let booking = entry.booking
        var text = "\(booking.originCity) to \(booking.destinationCity), \(booking.planeName)"
        if !booking.seat.isEmpty { text += ", seat \(booking.seat)" }
        if !entry.completed { text += ", \(LogbookFormat.duration(booking.plannedSeconds)) planned" }
        return text
    }
}

// MARK: - Arrival summary

struct ArrivalSummaryView: View {
    let entry: LogEntry
    let logbook: Logbook
    let onDone: () -> Void

    @State private var stampDown = false
    @State private var cardShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(entry: LogEntry, logbook: Logbook, onDone: @escaping () -> Void) {
        self.entry = entry
        self.logbook = logbook
        self.onDone = onDone
    }

    private var accent: Color { entry.completed ? Palette.goodText : Palette.badText }

    private var flownDistance: Double {
        if entry.completed { return entry.booking.distanceKm }
        let planned = entry.booking.plannedSeconds
        guard planned > 0 else { return 0 }
        return entry.booking.distanceKm * min(max(entry.flownSeconds / planned, 0), 1)
    }

    var body: some View {
        let booking = entry.booking
        ZStack {
            Palette.paper.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    stamp
                        .padding(.top, 24)

                    headline
                    flightCard
                    totalsCard

                    Button(action: onDone) {
                        Text("Done")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
                .frame(maxWidth: .infinity)
                .opacity(cardShown ? 1 : 0)
                .offset(y: cardShown ? 0 : 24)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .onAppear {
            Feel.shared.stamp(after: reduceMotion ? 0 : 0.6)   // as the stamp lands
            if reduceMotion {
                cardShown = true
                stampDown = true
                return
            }
            withAnimation(.easeOut(duration: 0.4)) { cardShown = true }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55).delay(0.35)) { stampDown = true }
        }
    }

    private var headline: some View {
        let booking = entry.booking
        return VStack(spacing: 8) {
            Text(entry.completed ? "Welcome to \(booking.destinationCity)" : "Flight ended early")
                .font(.largeTitle.weight(.heavy))
                .multilineTextAlignment(.center)
            Text(focusText)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.inkSoft)
                .multilineTextAlignment(.center)
        }
    }

    /// "25 min to study", or what was managed of it.
    private var focusText: String {
        let time = LogbookFormat.duration(entry.flownSeconds)
        guard let activity = entry.booking.activity else { return "\(time) of focus" }
        return "\(time) to \(activity.phrase)"
    }

    private var stamp: some View {
        ZStack {
            Circle()
                .strokeBorder(accent, lineWidth: 5)
            Circle()
                .strokeBorder(accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .padding(10)
            VStack(spacing: 2) {
                Text(entry.completed ? "ARRIVED" : "DIVERTED")
                    .font(.system(size: 22, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(entry.booking.destinationCode)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                Text(entry.endedAt.formatted(.dateTime.day().month(.abbreviated).year()).uppercased())
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
            }
            .foregroundStyle(accent)
            .padding(16)
        }
        .frame(width: 150, height: 150)
        .rotationEffect(.degrees(stampDown ? -12 : -40))
        .scaleEffect(stampDown ? 1 : 2.2)
        .opacity(stampDown ? 0.92 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.completed ? "Arrived" : "Diverted")
    }

    private var flightCard: some View {
        let booking = entry.booking
        return VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text(booking.originCode)
                Image(systemName: "airplane")
                    .font(.title3)
                    .foregroundStyle(Palette.inkSoft)
                Text(booking.destinationCode)
                Spacer(minLength: 8)
                StatusTag(text: entry.completed ? "Landed" : "Ended early",
                          fill: entry.completed ? Palette.good : Palette.live)
            }
            .font(.title.weight(.heavy))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if let activity = booking.activity {
                HStack {
                    Text("Activity").foregroundStyle(Palette.inkSoft)
                    Spacer(minLength: 8)
                    ActivityBadge(activity: activity)
                }
            }
            LogbookSummaryRow(title: "Focused", value: entry.completed
                              ? LogbookFormat.duration(entry.flownSeconds)
                              : "\(LogbookFormat.duration(entry.flownSeconds)) of \(LogbookFormat.duration(booking.plannedSeconds))",
                              symbol: "timer")
            LogbookSummaryRow(title: "Distance", value: LogbookFormat.distance(flownDistance), symbol: "map")
            LogbookSummaryRow(title: "Interruptions",
                              value: entry.distractions == 0 ? "None" : "\(entry.distractions)",
                              symbol: "bell.slash")
            LogbookSummaryRow(title: "Aircraft", value: booking.planeName, symbol: "airplane")
            if !booking.seat.isEmpty {
                LogbookSummaryRow(title: "Seat", value: booking.seat, symbol: "carseat.right.fill")
            }
        }
        .padding(20)
        .surface(Palette.card, radius: UIStyle.cardRadius)
    }

    private var totalsCard: some View {
        HStack(spacing: 0) {
            LogbookTotalCell(value: LogbookFormat.duration(logbook.totalFocusSeconds), caption: "Total focus")
            Divider().frame(height: 36)
            LogbookTotalCell(value: "\(logbook.completedCount)", caption: "Flights")
            Divider().frame(height: 36)
            LogbookTotalCell(value: "\(logbook.currentStreakDays)", caption: "Day streak", symbol: "flame.fill")
        }
        .padding(.vertical, 14)
        .surface(Palette.card, radius: UIStyle.cardRadius)
    }
}

private struct LogbookSummaryRow: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
                .foregroundStyle(Palette.inkSoft)
            Spacer(minLength: 8)
            Text(value)
                .fontWeight(.semibold)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .font(.body)
    }
}

private struct LogbookTotalCell: View {
    let value: String
    let caption: String
    var symbol: String? = nil

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).foregroundStyle(Palette.accentText)
                }
                Text(value)
                    .font(.headline.weight(.heavy).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(Palette.inkSoft)
        }
        .frame(maxWidth: .infinity)
    }
}
