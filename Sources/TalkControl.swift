import Foundation

/// One element from Skydive's accessibility tree, reduced to what the policy needs.
struct UIControl: Equatable {
    var role: String          // AX role, e.g. "AXButton"
    var label: String         // title + description + help + identifier (+ text for static text), duplicates removed
    var enabled = true
    var value: Int? = nil     // on/off state for toggles
    var id = -1               // AX element identity (CFEqual) from the snapshot; -1 = unknown, never merged

    var isToggle: Bool { role == "AXCheckBox" || role == "AXSwitch" }
    var isPressable: Bool { role == "AXButton" || isToggle }
}

enum TalkState: Equatable {
    case talking              // a Skydive session is active: never touch it
    case startable(Int)       // exactly one enabled control that starts talking (index into controls)
    case ambiguous(Int)       // several distinct candidates: refuse to guess
    case openNoStart          // Skydive's voice UI is visible but nothing in it starts talking: panel is open
    case none                 // no voice UI visible
}

/// Decides from accessibility labels alone. Every unclear case resolves toward "do nothing".
enum TalkControl {
    static let startWords: Set = ["talk", "talking", "voice", "speak", "microphone", "mic", "dictate", "dictation"]
    static let stopWords: Set = ["stop", "end", "mute", "unmute", "cancel", "hang", "leave", "close", "pause", "finish", "done", "exit", "quit"]
    /// A stop word next to one of these marks an active session, e.g. "Stop Skydive".
    static let sessionWords: Set = ["skydive", "session", "conversation", "call"]
    /// Controls that adjust voice UI rather than start it, e.g. "Expand voice input".
    static let nonStartWords: Set = ["expand", "collapse", "settings", "options", "preferences", "more", "menu", "show", "hide"]
    static let activeWords: Set = ["listening", "recording"]

    /// Lowercased words, also splitting camelCase identifiers ("voiceModeButton" → voice mode button).
    static func words(_ s: String) -> [String] {
        var out: [String] = [], cur = ""
        var prevLower = false
        for ch in s {
            if !ch.isLetter {
                if !cur.isEmpty { out.append(cur) }; cur = ""; prevLower = false; continue
            }
            if ch.isUppercase && prevLower { out.append(cur); cur = "" }
            cur.append(Character(ch.lowercased()))
            prevLower = ch.isLowercase
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private static func phrase(_ s: String) -> String { " " + words(s).joined(separator: " ") + " " }

    /// Merges repeats only when the snapshot proved they are the same AX element (same id ≥ 0).
    static func distinct(_ indices: [Int], in controls: [UIControl]) -> [Int] {
        var seen = Set<Int>()
        return indices.filter { controls[$0].id < 0 || seen.insert(controls[$0].id).inserted }
    }

    /// Last check before AXPress: nothing that could stop or close anything is ever pressed.
    static func isSafeToPress(_ c: UIControl) -> Bool {
        c.isPressable && c.enabled && Set(words(c.label)).isDisjoint(with: stopWords)
    }

    /// `preferred` is the user's own label (defaults key TalkButtonLabel). It may name a control the
    /// built-in rules skip, but never a stop control, and it still has to pick out exactly one element.
    static func assess(_ controls: [UIControl], preferred: String? = nil) -> TalkState {
        let pref = preferred.map(phrase).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        var candidates: [Int] = []
        var voiceUIVisible = false
        for (i, c) in controls.enumerated() {
            let w = Set(words(c.label))
            let talky = !w.isDisjoint(with: startWords)
            let stoppy = !w.isDisjoint(with: stopWords)
            if !w.isDisjoint(with: activeWords) { return .talking }
            if stoppy && (talky || !w.isDisjoint(with: sessionWords)) { return .talking }
            if c.isToggle && talky && c.value == 1 { return .talking }
            guard c.isPressable else { continue }
            if talky { voiceUIVisible = true }
            guard isSafeToPress(c) else { continue }
            let builtIn = talky && w.isDisjoint(with: nonStartWords) && (!c.isToggle || c.value == 0)
            let named = pref.map { phrase(c.label).contains($0) } ?? false
            if builtIn || named { candidates.append(i) }
        }
        candidates = distinct(candidates, in: controls)
        if candidates.count > 1, let p = pref {
            let narrowed = candidates.filter { phrase(controls[$0].label).contains(p) }
            if narrowed.count == 1 { return .startable(narrowed[0]) }
        }
        switch candidates.count {
        case 0: return voiceUIVisible ? .openNoStart : .none
        case 1: return .startable(candidates[0])
        default: return .ambiguous(candidates.count)
        }
    }
}

enum LaunchStep: Equatable {
    case press(Int)
    case sendShortcut
    case wait
    case done(String)
}

/// The trigger sequence as pure transitions, so the safety rules are testable without Skydive.
enum LaunchPlan {
    static func before(_ s: TalkState) -> LaunchStep {
        switch s {
        case .talking: return .done("Skydive session already active; did nothing")    // never toggle it off
        case .startable(let i): return .press(i)                                     // panel already open: no shortcut
        case .ambiguous: return .done("Several possible talk controls; did nothing")
        case .openNoStart: return .done("Skydive is open but shows no talk-start control; did nothing")  // shortcut could close it
        case .none: return .sendShortcut
        }
    }

    static func afterShortcut(_ s: TalkState, elapsed: Double, timeout: Double) -> LaunchStep {
        switch s {
        case .talking: return .done("Skydive opened with a session active")
        case .startable(let i): return .press(i)
        case .ambiguous: return .done("Opened Skydive; several possible talk controls, did not press")
        case .openNoStart, .none:
            return elapsed < timeout ? .wait : .done("Opened Skydive; talk control not found")
        }
    }

    static func afterPress(_ s: TalkState, elapsed: Double, timeout: Double) -> LaunchStep {
        if s == .talking { return .done("Skydive talking mode started") }
        return elapsed < timeout ? .wait : .done("Pressed talk control; couldn't confirm talking mode")  // no second press
    }
}
