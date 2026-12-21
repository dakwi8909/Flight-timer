import SwiftUI

/// What you plan to do during the flight. Chosen before booking, printed on the ticket
/// and kept in the logbook.
enum FocusActivity: String, CaseIterable, Identifiable {
    case study, work, read, write, code, design
    case research, exercise, meditate, cook, music, tidy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .study: return "Study"
        case .work: return "Work"
        case .read: return "Read"
        case .write: return "Write"
        case .code: return "Code"
        case .design: return "Design"
        case .research: return "Research"
        case .exercise: return "Exercise"
        case .meditate: return "Meditate"
        case .cook: return "Cook"
        case .music: return "Music"
        case .tidy: return "Tidy up"
        }
    }

    /// For the middle of a sentence: "25 min to study".
    var phrase: String {
        switch self {
        case .music: return "practise music"
        case .tidy: return "tidy up"
        default: return title.lowercased()
        }
    }

    var symbol: String {
        switch self {
        case .study: return "graduationcap.fill"
        case .work: return "laptopcomputer"
        case .read: return "book.fill"
        case .write: return "pencil"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .design: return "paintpalette.fill"
        case .research: return "lightbulb.fill"
        case .exercise: return "figure.run"
        case .meditate: return "figure.mind.and.body"
        case .cook: return "frying.pan.fill"
        case .music: return "music.note"
        case .tidy: return "house.fill"
        }
    }

    var color: Color {
        switch self {
        case .study: return Color(red: 0.20, green: 0.62, blue: 0.36)
        case .work: return Color(red: 0.16, green: 0.42, blue: 0.80)
        case .read: return Color(red: 0.05, green: 0.52, blue: 0.50)
        case .write: return Color(red: 0.45, green: 0.56, blue: 0.16)
        case .code: return Color(red: 0.78, green: 0.22, blue: 0.27)
        case .design: return Color(red: 0.80, green: 0.56, blue: 0.05)
        case .research: return Color(red: 0.10, green: 0.52, blue: 0.70)
        case .exercise: return Color(red: 0.90, green: 0.42, blue: 0.12)
        case .meditate: return Color(red: 0.55, green: 0.32, blue: 0.75)
        case .cook: return Color(red: 0.66, green: 0.38, blue: 0.20)
        case .music: return Color(red: 0.80, green: 0.27, blue: 0.55)
        case .tidy: return Color(red: 0.36, green: 0.44, blue: 0.56)
        }
    }
}
