import SwiftUI
import CoreLocation

// MARK: - Suggestion

/// An airport you could fly to from the current origin in about the time you want.
struct TimerSuggestion: Identifiable {
    /// The destination's ident.
    let id: String
    let destination: Airport
    /// Real gate-to-gate time along the actual flight path.
    let seconds: Double
    /// Great-circle distance from the origin.
    let distanceKm: Double
    /// Initial compass bearing from the origin, degrees (0 = north).
    let bearing: Double
}

// MARK: - Engine

/// Finds destinations whose real gate-to-gate time is close to a wanted duration.
/// Uses only value types, so it is safe to run off the main thread.
enum SuggestionEngine {
    /// Rough gate-to-gate time for a hop of a given great-circle distance
    /// (adds a little for turns and the approach, and 400 m of taxi at each end).
    static func estimatedSeconds(distanceKm: Double, plane: Plane) -> Double {
        let d = max(0, distanceKm)
        return FlightProfile(performance: plane.performance, cruiseKmh: plane.cruiseKmh,
                             pathKm: d * 1.03 + 2, taxiOutKm: 0.4, taxiInKm: 0.4).totalSeconds
    }

    /// The shortest possible flight: taxi out, takeoff roll, landing roll, taxi in.
    static func shortestSeconds(for plane: Plane) -> Double {
        estimatedSeconds(distanceKm: 0, plane: plane)
    }

    /// About the longest flight the plane can make (at its maximum range).
    static func longestSeconds(for plane: Plane) -> Double {
        estimatedSeconds(distanceKm: plane.rangeKm, plane: plane)
    }

    /// Great-circle distance whose estimated time matches the target, or nil if the
    /// target is shorter than the shortest hop or longer than the plane's range allows.
    static func targetDistanceKm(forSeconds target: Double, plane: Plane) -> Double? {
        guard target.isFinite, plane.rangeKm > 0 else { return nil }
        guard target >= shortestSeconds(for: plane), target <= longestSeconds(for: plane) else { return nil }
        // Time only grows with distance, so bisection finds it.
        var lo = 0.0, hi = plane.rangeKm
        for _ in 0..<50 {
            let mid = (lo + hi) / 2
            if estimatedSeconds(distanceKm: mid, plane: plane) < target { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    static func suggestions(from origin: Airport, plane: Plane, targetSeconds: Double,
                            airports: [Airport], sizes: Set<Airport.Size>, limit: Int = 12) -> [TimerSuggestion] {
        guard limit > 0, !sizes.isEmpty,
              let targetKm = targetDistanceKm(forSeconds: targetSeconds, plane: plane) else { return [] }
        let narrow = search(from: origin, plane: plane, targetSeconds: targetSeconds, targetKm: targetKm,
                            airports: airports, sizes: sizes, limit: limit,
                            marginFraction: 0.15, minimumMarginKm: 3)
        if narrow.count >= limit { return narrow }
        // Few airports at that distance: look a bit wider.
        let wide = search(from: origin, plane: plane, targetSeconds: targetSeconds, targetKm: targetKm,
                          airports: airports, sizes: sizes, limit: limit,
                          marginFraction: 0.30, minimumMarginKm: 5)
        return wide.count > narrow.count ? wide : narrow
    }

    // MARK: Internals

    private struct Candidate {
        let airport: Airport
        let distanceKm: Double
        let bearing: Double
        /// Rough mismatch in seconds, plus a penalty for smaller airports.
        let score: Double
    }

    private struct Refined {
        let candidate: Candidate
        let seconds: Double
        let error: Double
        let score: Double
    }

    private static let sectorCount = 8
    private static let perSectorRefine = 8
    private static let maxRefine = 64

    /// Bigger airports win when times are within about a minute of each other.
    private static func sizePenalty(_ size: Airport.Size) -> Double {
        switch size {
        case .large: return 0
        case .medium: return 60
        case .small: return 120
        }
    }

    /// Compass sector 0...7 (N, NE, E, SE, S, SW, W, NW).
    private static func sector(_ bearing: Double) -> Int {
        guard bearing.isFinite else { return 0 }
        let b = (bearing.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let s = Int((b + 22.5) / 45) % sectorCount
        return min(max(s, 0), sectorCount - 1)
    }

    private static func search(from origin: Airport, plane: Plane, targetSeconds: Double, targetKm: Double,
                               airports: [Airport], sizes: Set<Airport.Size>, limit: Int,
                               marginFraction: Double, minimumMarginKm: Double) -> [TimerSuggestion] {
        let margin = max(minimumMarginKm, targetKm * marginFraction)
        let minKm = max(0, targetKm - margin)
        let maxKm = min(targetKm + margin, plane.rangeKm)
        guard maxKm > minKm else { return [] }

        // 1. Cheap latitude band, then great-circle distance.
        let bandDegrees = maxKm / Geo.earthRadiusKm * 180 / .pi + 0.01
        let originCoordinate = origin.coordinate
        let cruiseKmh = max(plane.cruiseKmh, 1)
        var candidates: [Candidate] = []
        for airport in airports {
            guard abs(airport.latitude - origin.latitude) <= bandDegrees,
                  sizes.contains(airport.size),
                  airport.ident != origin.ident else { continue }
            let coordinate = airport.coordinate
            let km = Geo.distanceKm(originCoordinate, coordinate)
            guard km >= minKm, km <= maxKm else { continue }
            let score = abs(km - targetKm) / cruiseKmh * 3600 + sizePenalty(airport.size)
            candidates.append(Candidate(airport: airport, distanceKm: km,
                                        bearing: Geo.bearing(originCoordinate, coordinate), score: score))
        }
        guard !candidates.isEmpty else { return [] }
        candidates.sort { $0.score < $1.score }

        // 2. Pick a spread of candidates to time for real: the best few in every direction, then the best overall.
        var perSector = [Int](repeating: 0, count: sectorCount)
        var chosen: [Candidate] = []
        var chosenIDs = Set<String>()
        for c in candidates {
            if chosen.count >= maxRefine { break }
            let s = sector(c.bearing)
            if perSector[s] < perSectorRefine {
                perSector[s] += 1
                chosen.append(c)
                chosenIDs.insert(c.airport.ident)
            }
        }
        for c in candidates {
            if chosen.count >= maxRefine { break }
            if !chosenIDs.contains(c.airport.ident) {
                chosen.append(c)
                chosenIDs.insert(c.airport.ident)
            }
        }

        // 3. Real time along the real path (runways, turns, approach).
        let maxError = max(300, targetSeconds * 0.25)
        var refined: [Refined] = []
        refined.reserveCapacity(chosen.count)
        for c in chosen {
            let path = FlightPath(from: origin, to: c.airport, plane: plane)
            let seconds = FlightProfile(performance: plane.performance, cruiseKmh: plane.cruiseKmh,
                                        pathKm: path.lengthKm, taxiOutKm: path.taxiOutKm,
                                        taxiInKm: path.taxiInKm).totalSeconds
            let error = abs(seconds - targetSeconds)
            guard seconds.isFinite, error <= maxError else { continue }
            refined.append(Refined(candidate: c, seconds: seconds, error: error,
                                   score: error + sizePenalty(c.airport.size)))
        }
        refined.sort { $0.score < $1.score }

        // 4. One good match in each direction first, then the closest of the rest.
        let tolerance = max(90, targetSeconds * 0.04)
        var picked: [Refined] = []
        var pickedIDs = Set<String>()
        for s in 0..<sectorCount {
            if picked.count >= limit { break }
            if let best = refined.first(where: { sector($0.candidate.bearing) == s && $0.error <= tolerance }) {
                picked.append(best)
                pickedIDs.insert(best.candidate.airport.ident)
            }
        }
        for r in refined {
            if picked.count >= limit { break }
            if !pickedIDs.contains(r.candidate.airport.ident) {
                picked.append(r)
                pickedIDs.insert(r.candidate.airport.ident)
            }
        }
        picked.sort { $0.error < $1.error }

        return picked.map { r in
            TimerSuggestion(id: r.candidate.airport.ident, destination: r.candidate.airport,
                            seconds: r.seconds, distanceKm: r.candidate.distanceKm,
                            bearing: r.candidate.bearing)
        }
    }
}

// MARK: - Sheet

struct TimerSuggestionsSheet: View {
    @Bindable var model: FlightModel
    let store: AirportStore
    @Environment(\.dismiss) private var dismiss

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var minutes: Int = 25
    @State private var sizes: Set<Airport.Size> = [.large, .medium]
    @State private var results: [TimerSuggestion] = []
    @State private var isComputing = false
    @State private var hasComputed = false
    @State private var addedSmall = false

    init(model: FlightModel, store: AirportStore) {
        self.model = model
        self.store = store
    }

    private static let quickMinutes = [5, 10, 15, 20, 25, 30, 45, 60, 90, 120, 180]

    private var targetSeconds: Double { Double(minutes) * 60 }
    private var shortest: Double { SuggestionEngine.shortestSeconds(for: model.plane) }
    private var longest: Double { SuggestionEngine.longestSeconds(for: model.plane) }

    /// Bigger steps for longer timers so 1...900 minutes stays reachable.
    private var stepSize: Int { minutes < 60 ? 1 : (minutes < 180 ? 5 : 15) }

    private var requestKey: SuggestionRequestKey {
        SuggestionRequestKey(minutes: minutes, sizes: sizes, originID: model.origin.ident,
                             planeName: model.plane.name, loaded: store.isLoaded)
    }

    var body: some View {
        NavigationStack {
            List {
                durationSection.listRowBackground(Palette.card)
                sizeSection.listRowBackground(Palette.card)
                resultsSection.listRowBackground(Palette.card)
            }
            .houseSheet("Timer suggestions")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: requestKey) {
                await compute()
            }
            .sensoryFeedback(.selection, trigger: minutes)
            .sensoryFeedback(.selection, trigger: sizes)
        }
    }

    // MARK: Sections

    private var durationSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("From \(model.origin.code) · \(model.plane.name)")
                    .font(.headline)
                Text(model.origin.name)
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("I have")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSoft)
                Text(SuggestionFormat.duration(targetSeconds))
                    .font(.system(size: 50, weight: .bold, design: .serif))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.quickMinutes, id: \.self) { m in
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) { minutes = m }
                        } label: {
                            Text(SuggestionFormat.chip(m))
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(m == minutes ? Palette.green : Palette.camel.opacity(0.18),
                                            in: Capsule())
                                .foregroundStyle(m == minutes ? Palette.cream : Palette.ink)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(m == minutes ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }

            Stepper("Custom: \(minutes) min", value: $minutes, in: 1...900, step: stepSize)
        }
    }

    private var sizeSection: some View {
        Section {
            HStack(spacing: 8) {
                ForEach(Airport.Size.allCases) { size in
                    let on = sizes.contains(size)
                    Button {
                        toggle(size)
                    } label: {
                        Label(size.label, systemImage: on ? "checkmark.circle.fill" : "circle")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                            .background(on ? size.houseColor.opacity(0.14) : Palette.camel.opacity(0.1),
                                        in: Capsule())
                            .foregroundStyle(on ? size.houseColor : Palette.inkSoft)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        } header: {
            SectionTitle("Airports")
        }
    }

    private var resultsSection: some View {
        Section {
            if !store.isLoaded {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading airports…").foregroundStyle(Palette.inkSoft)
                }
            } else if targetSeconds < shortest {
                tooShortView
            } else if targetSeconds > longest {
                tooLongView
            } else if results.isEmpty && (isComputing || !hasComputed) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Finding airports…").foregroundStyle(Palette.inkSoft)
                }
            } else if results.isEmpty {
                nothingFoundView
            } else {
                if addedSmall {
                    Label("Few large or medium airports are that far away, so small airfields are included.",
                          systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSoft)
                }
                ForEach(results) { suggestion in
                    Button {
                        model.destination = suggestion.destination
                        dismiss()
                    } label: {
                        SuggestionRowView(suggestion: suggestion, targetSeconds: targetSeconds, tint: model.plane.tint)
                    }
                    .buttonStyle(.plain)
                }
                .opacity(isComputing ? 0.45 : 1)
            }
        } header: {
            HStack(spacing: 6) {
                SectionTitle("Fly about \(SuggestionFormat.duration(targetSeconds))")
                if isComputing && !results.isEmpty {
                    ProgressView().controlSize(.mini)
                }
            }
        } footer: {
            Text("Times include 30 s taxi each way, takeoff, climb, cruise, descent and landing.")
                .foregroundStyle(Palette.inkSoft)
        }
    }

    private var tooShortView: some View {
        let minimumMinutes = Int((shortest / 60).rounded(.up))
        return ContentUnavailableView {
            Label("Too short for this plane", systemImage: "timer")
        } description: {
            Text("Even the shortest hop in a \(model.plane.name) takes about \(SuggestionFormat.clock(shortest)) — 30 s of taxi at each end plus the takeoff and landing.")
        } actions: {
            Button("Use \(minimumMinutes) min") { minutes = max(1, minimumMinutes) }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    private var tooLongView: some View {
        ContentUnavailableView {
            Label("Beyond this plane's range", systemImage: "fuelpump.exclamationmark")
        } description: {
            Text("A \(model.plane.name) can fly for about \(SuggestionFormat.duration(longest)) at most (\(Int(model.plane.rangeKm).formatted()) km). Pick a shorter time or a longer-range plane.")
        } actions: {
            planeMenu
        }
    }

    private var nothingFoundView: some View {
        ContentUnavailableView {
            Label("No airports found", systemImage: "mappin.slash")
        } description: {
            Text(sizes.contains(.small)
                 ? "There are no airports about that far from \(model.origin.code) — it may be all ocean. Try another time or another plane."
                 : "There are no airports about that far from \(model.origin.code). Include small airports, or try another time or another plane.")
        } actions: {
            planeMenu
        }
    }

    private var planeMenu: some View {
        Menu {
            Picker("Plane", selection: $model.plane) {
                ForEach(Plane.all) { plane in
                    Text(plane.name).tag(plane)
                }
            }
        } label: {
            Label("Try another plane", systemImage: "airplane")
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
    }

    // MARK: Actions

    private func toggle(_ size: Airport.Size) {
        if sizes.contains(size) {
            // Always keep at least one size selected.
            if sizes.count > 1 { sizes.remove(size) }
        } else {
            sizes.insert(size)
        }
    }

    @MainActor
    private func compute() async {
        guard store.isLoaded else { return }
        let target = targetSeconds
        let origin = model.origin
        let plane = model.plane
        let chosen = sizes
        guard target >= SuggestionEngine.shortestSeconds(for: plane),
              target <= SuggestionEngine.longestSeconds(for: plane) else {
            results = []
            addedSmall = false
            isComputing = false
            hasComputed = true
            return
        }
        isComputing = true
        // Let quick taps on the stepper settle before searching.
        try? await Task.sleep(nanoseconds: 200_000_000)
        if Task.isCancelled { return }

        let airports = store.airports
        let found = await Task.detached(priority: .userInitiated) { () -> SuggestionSearchResult in
            let first = SuggestionEngine.suggestions(from: origin, plane: plane, targetSeconds: target,
                                                     airports: airports, sizes: chosen)
            if first.count < 3 && !chosen.contains(.small) {
                var withSmall = chosen
                withSmall.insert(.small)
                let more = SuggestionEngine.suggestions(from: origin, plane: plane, targetSeconds: target,
                                                        airports: airports, sizes: withSmall)
                if more.count > first.count {
                    return SuggestionSearchResult(list: more, addedSmall: true)
                }
            }
            return SuggestionSearchResult(list: first, addedSmall: false)
        }.value
        if Task.isCancelled { return }

        withAnimation(.easeInOut(duration: 0.2)) {
            results = found.list
            addedSmall = found.addedSmall
            isComputing = false
            hasComputed = true
        }
    }
}

private struct SuggestionRequestKey: Equatable {
    let minutes: Int
    let sizes: Set<Airport.Size>
    let originID: String
    let planeName: String
    let loaded: Bool
}

private struct SuggestionSearchResult {
    let list: [TimerSuggestion]
    let addedSmall: Bool
}

// MARK: - Row

private struct SuggestionRowView: View {
    let suggestion: TimerSuggestion
    let targetSeconds: Double
    let tint: Color

    private var airport: Airport { suggestion.destination }
    private var difference: Double { suggestion.seconds - targetSeconds }

    private var differenceColor: Color {
        let d = abs(difference)
        if d <= 60 { return Palette.greenText }
        if d <= 180 { return Palette.brassText }
        return Palette.inkSoft
    }

    private var place: String {
        airport.city.isEmpty ? airport.countryName : "\(airport.city), \(airport.countryName)"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "location.north.fill")
                .font(.system(size: 15, weight: .semibold))
                .rotationEffect(.degrees(suggestion.bearing))
                .foregroundStyle(tint.legible)
                .frame(width: 34, height: 34)
                .background(Circle().fill(tint.opacity(0.15)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(airport.code)
                        .font(.system(.headline, design: .serif, weight: .bold))
                    AirportSizeBadge(size: airport.size)
                }
                Text(airport.name)
                    .font(.subheadline)
                    .lineLimit(1)
                Text(place)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(SuggestionFormat.duration(suggestion.seconds))
                    .font(.headline)
                    .monospacedDigit()
                Text(SuggestionFormat.difference(difference))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(differenceColor)
                Text("\(Int(suggestion.distanceKm.rounded()).formatted()) km")
                    .font(.caption)
                    .foregroundStyle(Palette.inkSoft)
                    .monospacedDigit()
            }
            .layoutPriority(1)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Sets \(airport.code) as the destination")
    }
}

// MARK: - Formatting

private enum SuggestionFormat {
    /// "25 min", "1 h 05 min", "2 h".
    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--" }
        let total = Int((seconds / 60).rounded())
        if total < 60 { return "\(total) min" }
        let h = total / 60, m = total % 60
        return m == 0 ? "\(h) h" : "\(h) h \(String(format: "%02d", m)) min"
    }

    /// "+0:40", "−1:10", "±0:00"; hours are added when needed.
    static func difference(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "" }
        let s = Int(seconds.rounded())
        let sign = s > 0 ? "+" : (s < 0 ? "\u{2212}" : "±")
        let a = abs(s)
        if a >= 3600 {
            return "\(sign)\(a / 3600):\(String(format: "%02d", (a % 3600) / 60)):\(String(format: "%02d", a % 60))"
        }
        return "\(sign)\(a / 60):\(String(format: "%02d", a % 60))"
    }

    /// "2 min 10 s" style for short times.
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--" }
        let s = Int(seconds.rounded())
        if s < 60 { return "\(s) s" }
        return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60) min \(s % 60) s"
    }

    /// Quick-pick chip label: "25 min", "90 min", "2 h".
    static func chip(_ minutes: Int) -> String {
        minutes >= 120 && minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes) min"
    }
}
