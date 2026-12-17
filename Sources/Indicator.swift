import Foundation

/// The compact menu-bar glyph for each helper state. It shows this app's own state only;
/// the macOS microphone indicator is separate and untouched.
enum Indicator: CaseIterable {
    case listening, paused, attention, off

    var symbol: String {
        switch self {
        case .listening: return "waveform"
        case .paused: return "pause.fill"
        case .attention: return "exclamationmark.triangle"
        case .off: return "xmark"
        }
    }

    /// Leads the accessibility label and tooltip, so the state is clear without seeing the glyph.
    var word: String {
        switch self {
        case .listening: return "Listening"
        case .paused: return "Paused"
        case .attention: return "Needs attention"
        case .off: return "Off"
        }
    }

    func accessibilityLabel(_ detail: String) -> String { "Hey Skydive, \(word): \(detail)" }
}
