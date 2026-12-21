import SwiftUI

// MARK: - Boarding pass sheet

/// Shown as a sheet right before a focus flight starts.
/// Lets the passenger check their name, pick a seat and board.
struct BoardingPassSheet: View {
    let plane: Plane
    let onBoard: (Booking) -> Void

    @State private var booking: Booking
    @AppStorage(SettingsKey.passengerName) private var savedName = ""
    @Environment(\.dismiss) private var dismiss

    @State private var showSeatMap = false
    @State private var stubTorn = false
    @State private var isBoarding = false
    @State private var cutProgress: CGFloat = 0

    init(booking: Booking, plane: Plane, onBoard: @escaping (Booking) -> Void) {
        self._booking = State(initialValue: booking)
        self.plane = plane
        self.onBoard = onBoard
    }

    private var layout: SeatCabinLayout { SeatCabinLayout.forPlane(plane) }

    private var seatButtonTitle: String {
        booking.seat.isEmpty ? "Choose seat" : "Change seat · \(booking.seat)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    BoardingPassCard(booking: $booking, plane: plane, stubTorn: stubTorn,
                                     cutProgress: $cutProgress,
                                     canCut: !booking.seat.isEmpty && !isBoarding,
                                     onCut: board)
                        .frame(maxWidth: 520)

                    Button {
                        showSeatMap = true
                    } label: {
                        Label(seatButtonTitle, systemImage: "carseat.right.fill")
                            .frame(maxWidth: 520)
                    }
                    .buttonStyle(QuietButtonStyle())
                    .disabled(isBoarding)

                    Text("Phones in focus mode. The flight lasts \(BoardingPassFormat.duration(booking.plannedSeconds)).")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSoft)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .houseSheet("Check-in")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isBoarding)
                }
            }
            .safeAreaInset(edge: .bottom) {
                cutHint
            }
            .sheet(isPresented: $showSeatMap) {
                SeatMapSheet(plane: plane, layout: layout,
                             seed: booking.id.uuidString, selected: $booking.seat)
            }
        }
        .interactiveDismissDisabled(isBoarding)
        .onDisappear { Feel.shared.stop(after: 1.2) }
        .onAppear {
            Feel.shared.prepare()
            booking.departure = Date()
            if booking.seat.isEmpty {
                // Choosing a seat comes first.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    showSeatMap = true
                }
            }
        }
        .onChange(of: booking.passengerName) { _, newValue in
            savedName = newValue.trimmingCharacters(in: .whitespaces)
        }
    }

    private var cutHint: some View {
        VStack(spacing: 6) {
            if booking.seat.isEmpty {
                Button {
                    showSeatMap = true
                } label: {
                    Label("Choose your seat to board", systemImage: "carseat.right.fill")
                        .font(.headline)
                        .frame(maxWidth: 520)
                        .padding(.vertical, 6)
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Label(isBoarding ? "Boarding…" : "Slide your finger along the dotted line to tear off the stub and board",
                      systemImage: isBoarding ? "airplane.departure" : "hand.draw")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(plane.tint.legible)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
                    .padding(.vertical, 10)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background { Palette.paper.ignoresSafeArea() }
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .accessibilityAction(named: "Board") { board() }
    }

    private func board() {
        guard !booking.seat.isEmpty, !isBoarding else { return }
        isBoarding = true
        let trimmed = booking.passengerName.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            booking.passengerName = "Passenger"
        } else {
            booking.passengerName = trimmed
            savedName = trimmed
        }
        booking.departure = Date()
        Task { @MainActor in Feel.shared.tear() }
        cutProgress = 1
        withAnimation(.easeIn(duration: 0.6)) {
            stubTorn = true
        }
        let finished = booking
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            onBoard(finished)
        }
    }
}

// MARK: - The paper card

private enum BoardingPassPalette {
    static let paper = Color(red: 0.99, green: 0.97, blue: 0.92)
    static let ink = Color(red: 0.11, green: 0.12, blue: 0.16)
    static let faded = Color(red: 0.36, green: 0.33, blue: 0.27)
    static let rule = Color(red: 0.74, green: 0.61, blue: 0.36)
}

private struct BoardingPassCard: View {
    @Binding var booking: Booking
    let plane: Plane
    let stubTorn: Bool
    @Binding var cutProgress: CGFloat
    let canCut: Bool
    let onCut: () -> Void

    let notch: CGFloat = 14
    let corner: CGFloat = 20
    let cutSteps = 16
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    /// How many holes of the perforation have given way.
    var cutStep: Int { Int(cutProgress * CGFloat(cutSteps)) }

    var body: some View {
        VStack(spacing: 0) {
            mainPart
                .overlay(alignment: .bottom) {
                    if stubTorn && !reduceMotion { PaperScraps() }
                }
                // The card jumps up when the stub lets go.
                .animation(.spring(response: 0.25, dampingFraction: 0.35)) { content in
                    content.offset(y: stubTorn && !reduceMotion ? -9 : 0)
                }
            stubPart
                // A small jolt for every hole of the perforation.
                .animation(.spring(response: 0.12, dampingFraction: 0.4)) { content in
                    content.offset(y: cutStep % 2 == 1 && !reduceMotion ? 3 : 0)
                }
                // As the cut goes left to right the stub sags from the uncut end.
                .rotationEffect(.degrees(stubTorn && !reduceMotion ? 9 : Double(cutProgress) * 2.5), anchor: .topTrailing)
                .offset(x: stubTorn && !reduceMotion ? 50 : 0,
                        y: stubTorn && !reduceMotion ? 220 : cutProgress * 6)
                .opacity(stubTorn ? 0 : 1)
        }
        // A bump you feel and hear as each bit of the perforation gives way.
        .onChange(of: cutStep) { old, new in
            if new > old && !stubTorn { Feel.shared.perforation(new, of: cutSteps) }
        }
        // The card is printed paper: keep it light in dark mode too.
        .environment(\.colorScheme, .light)
    }

    // MARK: Main part

    private var mainPart: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 18) {
                route
                passengerField
                fieldsGrid
                aircraftRow
            }
            .padding(18)
        }
        .background(BoardingPassPalette.paper)
        .clipShape(BoardingPassPieceShape(cornerRadius: corner, notchRadius: notch,
                                          notchTop: false, notchBottom: true))
        .background(
            BoardingPassPieceShape(cornerRadius: corner, notchRadius: notch,
                                   notchTop: false, notchBottom: true)
                .fill(BoardingPassPalette.paper)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        )
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "airplane.circle.fill")
                .font(.title)
                .symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 2) {
                Text("BOARDING PASS")
                    .font(.caption.weight(.heavy))
                    .tracking(2)
                Text(plane.kind.uppercased())
                    .font(.caption2.weight(.semibold))
                    .opacity(0.85)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("FLIGHT")
                    .font(.caption2.weight(.semibold))
                    .opacity(0.85)
                Text(booking.flightNumber)
                    .font(.system(.title3, design: .serif, weight: .bold))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                plane.tint.strongFill
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.28)],
                               startPoint: .top, endPoint: .bottom)
            }
        )
    }

    private var route: some View {
        HStack(alignment: .center, spacing: 8) {
            BoardingPassAirportLabel(code: booking.originCode, city: booking.originCity,
                                     alignment: .leading)
            ZStack(alignment: .top) {
                BoardingPassRouteArc()
                    .stroke(BoardingPassPalette.faded,
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
                    .padding(.top, 10)
                Image(systemName: "airplane")
                    .font(.title3)
                    .foregroundStyle(plane.tint.legible)
                    .background(Circle().fill(BoardingPassPalette.paper).padding(-4))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .accessibilityHidden(true)
            BoardingPassAirportLabel(code: booking.destinationCode, city: booking.destinationCity,
                                     alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var passengerField: some View {
        VStack(alignment: .leading, spacing: 3) {
            BoardingPassFieldLabel(text: "PASSENGER")
            HStack {
                TextField("Your name", text: $booking.passengerName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .foregroundStyle(BoardingPassPalette.ink)
                Image(systemName: "pencil")
                    .foregroundStyle(BoardingPassPalette.faded)
                    .accessibilityHidden(true)
            }
            .padding(.bottom, 4)
            .overlay(alignment: .bottom) {
                Rectangle().fill(BoardingPassPalette.rule).frame(height: 1)
            }
        }
    }

    private var fieldsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12, alignment: .topLeading)],
                  alignment: .leading, spacing: 14) {
            BoardingPassField(label: "FLIGHT", value: booking.flightNumber)
            BoardingPassField(label: "DATE", value: BoardingPassFormat.day(booking.departure))
            BoardingPassField(label: "GATE", value: booking.gate)
            BoardingPassField(label: "BOARDING", value: "Group \(booking.boardingGroup)")
            BoardingPassField(label: "SEAT", value: booking.seat.isEmpty ? "—" : booking.seat,
                              highlight: plane.tint.legible)
            BoardingPassField(label: "DEPARTS", value: BoardingPassFormat.time(booking.departure))
            BoardingPassField(label: "ARRIVES", value: BoardingPassFormat.time(booking.arrival))
            BoardingPassField(label: "FLIGHT TIME", value: BoardingPassFormat.duration(booking.plannedSeconds))
        }
    }

    private var aircraftRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                BoardingPassFieldLabel(text: "AIRCRAFT")
                Text(booking.planeName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BoardingPassPalette.ink)
                Text("\(Int(booking.distanceKm.rounded()).formatted()) km")
                    .font(.caption)
                    .foregroundStyle(BoardingPassPalette.faded)
            }
            Spacer(minLength: 8)
            AircraftPicture(plane: plane)
                .frame(width: 92, height: 60)
                .accessibilityHidden(true)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: UIStyle.tileRadius, style: .continuous)
                .fill(plane.tint.opacity(0.08))
        )
    }

    // MARK: Stub

    private var stubPart: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                BoardingPassBarcode(seed: "\(booking.id.uuidString)|\(booking.flightNumber)|\(booking.seat)")
                    .frame(height: 54)
                Text("\(booking.originCode) → \(booking.destinationCode)  ·  \(booking.flightNumber)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(BoardingPassPalette.faded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            VStack(spacing: 0) {
                BoardingPassFieldLabel(text: "SEAT")
                Text(booking.seat.isEmpty ? "—" : booking.seat)
                    .font(.system(.largeTitle, design: .serif, weight: .heavy))
                    .foregroundStyle(plane.tint.legible)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: booking.seat)
            }
            .frame(minWidth: 70)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .background(
            BoardingPassPieceShape(cornerRadius: corner, notchRadius: notch,
                                   notchTop: true, notchBottom: false)
                .fill(BoardingPassPalette.paper)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        )
        .overlay(alignment: .top) {
            BoardingPassTearLine()
                .stroke(BoardingPassPalette.faded.opacity(0.8),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [5, 5]))
                .frame(height: 1)
                .padding(.horizontal, notch + 6)
        }
        .overlay(alignment: .top) {
            cutter
                .frame(height: 56)
                .offset(y: -28)
        }
    }

    /// The perforation you slide your finger along. The cut part turns into a clean gap
    /// as the finger moves.
    private var cutter: some View {
        GeometryReader { geo in
            let inset = notch + 6
            let width = max(geo.size.width - inset * 2, 1)
            let midY = geo.size.height / 2
            ZStack(alignment: .topLeading) {
                Color.clear
                Rectangle()
                    .fill(BoardingPassPalette.ink.opacity(0.55))
                    .frame(width: width * cutProgress, height: 2)
                    .position(x: inset + width * cutProgress / 2, y: midY)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard canCut else { return }
                        let p = min(max((value.location.x - inset) / width, 0), 1)
                        // Cut forward only, following the finger from where the cut is.
                        if p > cutProgress, p - cutProgress < 0.35 {
                            cutProgress = p
                        }
                        if cutProgress > 0.97 { onCut() }
                    }
                    .onEnded { _ in
                        guard canCut, cutProgress <= 0.97 else { return }
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            cutProgress = 0
                        }
                    },
                including: canCut ? .all : .none
            )
        }
    }
}

/// Bits of paper that fly off the perforation when the stub comes away.
private struct PaperScraps: View {
    @State private var flying = false

    private struct Scrap: Identifiable {
        let id: Int
        let start: CGFloat      // 0...1 along the tear
        let drift: CGFloat
        let drop: CGFloat
        let size: CGFloat
        let turn: Double
    }

    private static let scraps: [Scrap] = (0..<26).map { i in
        Scrap(id: i,
              start: (CGFloat(i) + 0.5) / 26,
              drift: CGFloat.random(in: -50...50),
              drop: CGFloat.random(in: -70...130),
              size: CGFloat.random(in: 3...7),
              turn: Double.random(in: -400...400))
    }

    var body: some View {
        GeometryReader { geo in
            ForEach(Self.scraps) { scrap in
                RoundedRectangle(cornerRadius: 1)
                    .fill(BoardingPassPalette.paper)
                    .shadow(color: .black.opacity(0.35), radius: 1)
                    .frame(width: scrap.size, height: scrap.size * 0.7)
                    .rotationEffect(.degrees(flying ? scrap.turn : 0))
                    .position(x: scrap.start * geo.size.width + (flying ? scrap.drift : 0),
                              y: flying ? scrap.drop : 0)
                    .opacity(flying ? 0 : 1)
            }
        }
        .frame(height: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeOut(duration: 0.9)) { flying = true }
        }
    }
}

private struct BoardingPassAirportLabel: View {
    let code: String
    let city: String
    let alignment: HorizontalAlignment

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(code)
                .font(.system(.largeTitle, design: .serif, weight: .heavy))
                .foregroundStyle(BoardingPassPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(city)
                .font(.caption)
                .foregroundStyle(BoardingPassPalette.faded)
                .lineLimit(2)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        }
        .frame(minWidth: 80, alignment: alignment == .leading ? .leading : .trailing)
    }
}

private struct BoardingPassFieldLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(BoardingPassPalette.faded)
    }
}

private struct BoardingPassField: View {
    let label: String
    let value: String
    var highlight: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            BoardingPassFieldLabel(text: label)
            Text(value)
                .font(.system(.body, design: .serif, weight: .bold))
                .foregroundStyle(highlight ?? BoardingPassPalette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Formatting

private enum BoardingPassFormat {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated)).uppercased()
    }

    /// "1 h 05 min" or "25 min".
    static func duration(_ seconds: Double) -> String {
        let totalMinutes = max(0, Int((seconds / 60).rounded()))
        let h = totalMinutes / 60
        let m = totalMinutes % 60
        if h > 0 {
            return "\(h) h " + String(format: "%02d", m) + " min"
        }
        return "\(m) min"
    }
}

// MARK: - Shapes

/// A rounded ticket piece. With a notch, that edge gets two concave quarter circles at its
/// corners, so two pieces stacked together show half-circle notches at the tear line.
private struct BoardingPassPieceShape: Shape {
    var cornerRadius: CGFloat
    var notchRadius: CGFloat
    var notchTop: Bool
    var notchBottom: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width, h = rect.height
        let x0 = rect.minX, y0 = rect.minY
        let cr = min(cornerRadius, w / 2, h / 2)
        let nr = min(notchRadius, w / 2, h / 2)
        var started = false

        // Angles in screen space (y points down): 0° right, 90° down.
        func arc(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ fromDeg: Double, _ toDeg: Double) {
            let steps = 14
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let a = (fromDeg + (toDeg - fromDeg) * t) * Double.pi / 180
                let p = CGPoint(x: x0 + cx + r * CGFloat(cos(a)), y: y0 + cy + r * CGFloat(sin(a)))
                if started {
                    path.addLine(to: p)
                } else {
                    path.move(to: p)
                    started = true
                }
            }
        }

        // Top-left
        if notchTop { arc(0, 0, nr, 90, 0) } else { arc(cr, cr, cr, 180, 270) }
        // Top-right
        if notchTop { arc(w, 0, nr, 180, 90) } else { arc(w - cr, cr, cr, 270, 360) }
        // Bottom-right
        if notchBottom { arc(w, h, nr, 270, 180) } else { arc(w - cr, h - cr, cr, 0, 90) }
        // Bottom-left
        if notchBottom { arc(0, h, nr, 0, -90) } else { arc(cr, h - cr, cr, 90, 180) }
        path.closeSubpath()
        return path
    }
}

private struct BoardingPassTearLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// A gentle arc from the bottom-left to the bottom-right, peaking at the top centre.
private struct BoardingPassRouteArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                       control: CGPoint(x: rect.midX, y: rect.minY - rect.height))
        return p
    }
}

private struct BoardingPassBarcode: View {
    let seed: String

    var body: some View {
        Canvas { context, size in
            var rng = SeatRandom(seed: SeatRandom.stableHash(seed))
            var x: CGFloat = 0
            while x < size.width {
                let barWidth = CGFloat(1 + Int(rng.next() % 3))
                let gap = CGFloat(1 + Int(rng.next() % 3))
                if x + barWidth > size.width { break }
                let rect = CGRect(x: x, y: 0, width: barWidth, height: size.height)
                context.fill(Path(rect), with: .color(BoardingPassPalette.ink))
                x += barWidth + gap
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Deterministic randomness

/// SplitMix64: small, fast and the same on every launch (unlike `Hasher`).
private struct SeatRandom {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A number in 0..<1.
    mutating func nextUnit() -> Double {
        Double(next() >> 11) / Double(UInt64(1) << 53)
    }

    /// FNV-1a hash of a string.
    static func stableHash(_ text: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x0000_0100_0000_01B3
        }
        return h
    }
}

// MARK: - Cabin layout

/// Seat letters split into blocks (aisles between blocks) and a number of rows.
private struct SeatCabinLayout {
    let blocks: [[String]]
    let rows: Int
    let exitRows: Set<Int>
    let note: String

    var letters: [String] { blocks.flatMap { $0 } }

    func isWindow(_ letter: String) -> Bool {
        letter == blocks.first?.first || letter == blocks.last?.last
    }

    var allSeats: [String] {
        var seats: [String] = []
        for row in 1...max(rows, 1) {
            for letter in letters { seats.append("\(row)\(letter)") }
        }
        return seats
    }

    static func forPlane(_ plane: Plane) -> SeatCabinLayout {
        let name = plane.name
        if name.contains("Cessna") {
            return SeatCabinLayout(blocks: [["A"], ["B"]], rows: 2, exitRows: [], note: "Four seats, two doors")
        }
        if name.contains("PC-12") {
            return SeatCabinLayout(blocks: [["A"], ["D"]], rows: 4, exitRows: [4], note: "Single seats either side")
        }
        if name.contains("Learjet") {
            return SeatCabinLayout(blocks: [["A"], ["D"]], rows: 4, exitRows: [2], note: "Club seating")
        }
        if name.contains("ATR") {
            return SeatCabinLayout(blocks: [["A", "B"], ["C", "D"]], rows: 18, exitRows: [1, 18], note: "2–2 regional cabin")
        }
        if name.contains("Concorde") {
            return SeatCabinLayout(blocks: [["A", "B"], ["C", "D"]], rows: 25, exitRows: [13], note: "2–2 supersonic cabin")
        }
        if name.contains("737") || name.contains("A320") {
            return SeatCabinLayout(blocks: [["A", "B", "C"], ["D", "E", "F"]], rows: 30, exitRows: [12, 13],
                                   note: "3–3 single-aisle cabin")
        }
        if name.contains("787") || name.contains("A350") {
            return SeatCabinLayout(blocks: [["A", "B", "C"], ["D", "E", "F"], ["G", "H", "J"]], rows: 36,
                                   exitRows: [10, 24], note: "3–3–3 twin-aisle cabin")
        }
        if name.contains("747") || name.contains("A380") {
            return SeatCabinLayout(blocks: [["A", "B", "C"], ["D", "E", "F", "G"], ["H", "J", "K"]], rows: 45,
                                   exitRows: [10, 25, 38], note: "3–4–3 twin-aisle cabin")
        }
        // Fallback from the seat count.
        let seats = max(plane.seats, 1)
        if seats <= 4 {
            return SeatCabinLayout(blocks: [["A"], ["B"]], rows: 2, exitRows: [], note: "Small cabin")
        }
        if seats <= 12 {
            return SeatCabinLayout(blocks: [["A"], ["D"]], rows: (seats + 1) / 2, exitRows: [], note: "Small cabin")
        }
        if seats <= 100 {
            let rows = min((seats + 3) / 4, 30)
            return SeatCabinLayout(blocks: [["A", "B"], ["C", "D"]], rows: rows, exitRows: [rows / 2], note: "2–2 cabin")
        }
        if seats <= 220 {
            let rows = min((seats + 5) / 6, 36)
            return SeatCabinLayout(blocks: [["A", "B", "C"], ["D", "E", "F"]], rows: rows,
                                   exitRows: [rows / 2], note: "3–3 cabin")
        }
        if seats <= 350 {
            let rows = min((seats + 8) / 9, 40)
            return SeatCabinLayout(blocks: [["A", "B", "C"], ["D", "E", "F"], ["G", "H", "J"]], rows: rows,
                                   exitRows: [rows / 3, 2 * rows / 3], note: "3–3–3 cabin")
        }
        let rows = min((seats + 9) / 10, 50)
        return SeatCabinLayout(blocks: [["A", "B", "C"], ["D", "E", "F", "G"], ["H", "J", "K"]], rows: rows,
                               exitRows: [rows / 4, rows / 2, 3 * rows / 4], note: "3–4–3 cabin")
    }

    /// Seats other passengers already hold: the same for the same booking.
    func takenSeats(seed: String) -> Set<String> {
        var rng = SeatRandom(seed: SeatRandom.stableHash("taken|" + seed))
        let seats = allSeats
        let fraction = seats.count <= 10 ? 0.25 : 0.38
        var taken = Set<String>()
        for seat in seats {
            if rng.nextUnit() < fraction {
                taken.insert(seat)
            }
        }
        // Always leave at least one window seat free.
        let freeWindows = seats.filter { isWindow(Self.letter(of: $0)) && !taken.contains($0) }
        if freeWindows.isEmpty, let firstWindow = seats.first(where: { isWindow(Self.letter(of: $0)) }) {
            taken.remove(firstWindow)
        }
        // And at least one seat overall.
        if taken.count >= seats.count, let first = seats.first {
            taken.remove(first)
        }
        return taken
    }

    func suggestedWindowSeat(seed: String) -> String? {
        let taken = takenSeats(seed: seed)
        let free = allSeats.filter { !taken.contains($0) }
        let windows = free.filter { isWindow(Self.letter(of: $0)) }
        let pool = windows.isEmpty ? free : windows
        guard !pool.isEmpty else { return nil }
        var rng = SeatRandom(seed: SeatRandom.stableHash("pick|" + seed))
        let index = Int(rng.next() % UInt64(pool.count))
        return pool[index]
    }

    static func letter(of seat: String) -> String {
        String(seat.filter { $0.isLetter })
    }

    static func row(of seat: String) -> Int? {
        Int(String(seat.filter { $0.isNumber }))
    }
}

// MARK: - Seat map

private struct SeatMapSheet: View {
    let plane: Plane
    let layout: SeatCabinLayout
    let seed: String
    @Binding var selected: String

    // Not `private`: a private stored property would make the memberwise initializer private.
    @Environment(\.dismiss) var dismiss
    @State var taken: Set<String> = []

    let rowLabelWidth: CGFloat = 24
    let aisleWidth: CGFloat = 16
    let seatSpacing: CGFloat = 4
    let sidePadding: CGFloat = 12

    var selectionTitle: String {
        selected.isEmpty ? "Tap a free seat" : "Seat \(selected)"
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(spacing: 16) {
                            summary
                            legend
                            ScrollView(.horizontal, showsIndicators: false) {
                                cabin(seatSize: seatSize(for: geo.size.width))
                                    .padding(.horizontal, 16)
                                    .frame(minWidth: geo.size.width)
                            }
                        }
                        .padding(.vertical, 16)
                    }
                    .onAppear {
                        if let row = SeatCabinLayout.row(of: selected), row > 3 {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                withAnimation {
                                    proxy.scrollTo(Self.rowID(row), anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
            .houseSheet("Choose your seat")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") { dismiss() }
                        .disabled(selected.isEmpty)
                }
            }
            .onChange(of: selected) { Feel.shared.click() }
        }
        .onAppear {
            var t = layout.takenSeats(seed: seed)
            t.remove(selected)
            taken = t
        }
    }

    private static func rowID(_ row: Int) -> String { "seatrow-\(row)" }

    private func seatSize(for width: CGFloat) -> CGFloat {
        let count = CGFloat(layout.letters.count)
        let aisles = CGFloat(max(layout.blocks.count - 1, 0))
        let available = min(width, 600) - 32
        let fixed = sidePadding * 2 + rowLabelWidth + aisles * aisleWidth + (count - 1) * seatSpacing
        let size = (available - fixed) / max(count, 1)
        return min(max(size, 30), 48)
    }

    private var summary: some View {
        VStack(spacing: 4) {
            Text(plane.name)
                .font(.system(.headline, design: .serif, weight: .bold))
            Text(layout.note)
                .font(.subheadline)
                .foregroundStyle(Palette.inkSoft)
            Text(selectionTitle)
                .font(.system(.title2, design: .serif, weight: .bold))
                .foregroundStyle(plane.tint.legible)
                .padding(.top, 4)
        }
        .padding(.horizontal)
    }

    private var legend: some View {
        HStack(spacing: 14) {
            SeatLegendItem(color: plane.tint.opacity(0.18), stroke: plane.tint.opacity(0.6), title: "Free")
            SeatLegendItem(color: plane.tint.strongFill, stroke: plane.tint.strongFill, title: "Yours")
            SeatLegendItem(color: Palette.inkSoft.opacity(0.3), stroke: .clear, title: "Taken")
            SeatLegendItem(color: Palette.greenText.opacity(0.18), stroke: .clear, title: "Exit row")
        }
        .font(.caption)
        .padding(.horizontal)
    }

    private func cabin(seatSize: CGFloat) -> some View {
        let count = CGFloat(layout.letters.count)
        let aisles = CGFloat(max(layout.blocks.count - 1, 0))
        let bodyWidth = sidePadding * 2 + rowLabelWidth + aisles * aisleWidth
            + (count - 1) * seatSpacing + count * seatSize

        return VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                SeatCabinNoseShape()
                    .fill(Palette.camel.opacity(0.2))
                VStack(spacing: 4) {
                    Image(systemName: "steeringwheel")
                        .font(.caption)
                    Text("FLIGHT DECK")
                        .font(.caption2.weight(.bold))
                        .tracking(1)
                }
                .foregroundStyle(Palette.inkSoft)
                .padding(.bottom, 10)
            }
            .frame(width: bodyWidth, height: max(70, bodyWidth * 0.38))

            VStack(spacing: 6) {
                headerRow(seatSize: seatSize)
                ForEach(1...max(layout.rows, 1), id: \.self) { row in
                    seatRow(row, seatSize: seatSize)
                        .id(Self.rowID(row))
                }
            }
            .padding(.horizontal, sidePadding)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(width: bodyWidth)
            .background(
                UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36)
                    .fill(Palette.camel.opacity(0.2))
            )
        }
    }

    private func headerRow(seatSize: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: rowLabelWidth, height: 1)
            ForEach(Array(layout.blocks.enumerated()), id: \.offset) { index, block in
                HStack(spacing: seatSpacing) {
                    ForEach(block, id: \.self) { letter in
                        Text(letter)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.inkSoft)
                            .frame(width: seatSize)
                    }
                }
                if index < layout.blocks.count - 1 {
                    Color.clear.frame(width: aisleWidth, height: 1)
                }
            }
        }
    }

    private func seatRow(_ row: Int, seatSize: CGFloat) -> some View {
        let isExit = layout.exitRows.contains(row)
        return VStack(spacing: 2) {
            if isExit {
                HStack {
                    Label("EXIT", systemImage: "arrow.left")
                    Spacer()
                    Label("EXIT", systemImage: "arrow.right")
                        .labelStyle(SeatTrailingIconLabelStyle())
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(Palette.greenText)
                .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                Text("\(row)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.inkSoft)
                    .frame(width: rowLabelWidth, alignment: .leading)
                ForEach(Array(layout.blocks.enumerated()), id: \.offset) { index, block in
                    HStack(spacing: seatSpacing) {
                        ForEach(block, id: \.self) { letter in
                            seatButton("\(row)\(letter)", letter: letter, exit: isExit, size: seatSize)
                        }
                    }
                    if index < layout.blocks.count - 1 {
                        Color.clear.frame(width: aisleWidth, height: 1)
                    }
                }
            }
        }
        .padding(.vertical, isExit ? 4 : 0)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isExit ? Palette.greenText.opacity(0.14) : Color.clear)
                .padding(.horizontal, -6)
        )
    }

    private func seatButton(_ seat: String, letter: String, exit: Bool, size: CGFloat) -> some View {
        let isTaken = taken.contains(seat)
        let isSelected = seat == selected
        let isWindow = layout.isWindow(letter)
        let isLeftWindow = isWindow && letter == layout.blocks.first?.first
        let fill: Color = isSelected ? plane.tint.strongFill : (isTaken ? Palette.inkSoft.opacity(0.3) : plane.tint.opacity(0.18))
        let stroke: Color = isSelected ? plane.tint.strongFill : (isTaken ? Color.clear : plane.tint.opacity(0.6))

        var description = "Seat \(seat)"
        if isWindow { description += ", window" }
        if exit { description += ", exit row" }
        description += isTaken ? ", taken" : (isSelected ? ", selected" : ", free")

        return Button {
            if !isTaken {
                withAnimation(.snappy) { selected = seat }
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(fill)
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .stroke(stroke, lineWidth: 1)
                if isTaken {
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.38))
                        .foregroundStyle(Palette.inkSoft)
                } else {
                    Text(letter)
                        .font(.system(size: size * 0.38, weight: .bold, design: .serif))
                        .foregroundStyle(isSelected ? Color.white : plane.tint.legible)
                }
            }
            .frame(width: size, height: size)
            .overlay(alignment: isLeftWindow ? .leading : .trailing) {
                if isWindow {
                    Capsule()
                        .fill(Palette.brass)
                        .frame(width: 3, height: size * 0.5)
                        .offset(x: isLeftWindow ? -5 : 5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isTaken)
        .accessibilityLabel(description)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SeatLegendItem: View {
    let color: Color
    let stroke: Color
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(stroke, lineWidth: 1))
                .frame(width: 14, height: 14)
            Text(title)
                .foregroundStyle(Palette.inkSoft)
        }
    }
}

private struct SeatTrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

/// Rounded aircraft nose, open at the bottom where the cabin continues.
private struct SeatCabinNoseShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.minY),
                   control1: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.35),
                   control2: CGPoint(x: rect.minX + rect.width * 0.22, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                   control1: CGPoint(x: rect.maxX - rect.width * 0.22, y: rect.minY),
                   control2: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.35))
        return p
    }
}
