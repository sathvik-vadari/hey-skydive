import Foundation

/// How to get Skydive running when it isn't, as pure transitions (tested without launching anything).
enum StartAttempt: Equatable {
    case openSkydive   // LaunchServices: open Skydive by bundle id
    case viaChatGPT    // open ChatGPT and press its Skydive button, like the manual steps
}

enum StartStep: Equatable {
    case attempt(StartAttempt)
    case wait
    case ready          // Skydive is running and answers Accessibility queries
    case fail(String)
}

enum StartPlan {
    static let order: [StartAttempt] = [.openSkydive, .viaChatGPT]

    static func begin(skydiveRunning: Bool) -> StartStep {
        skydiveRunning ? .ready : .attempt(order[0])
    }

    /// `error`: the attempt itself failed (app not found, launch error, no button). Each attempt runs once.
    static func step(current: StartAttempt, error: String?, skydiveReady: Bool, elapsed: Double, timeout: Double) -> StartStep {
        if skydiveReady { return .ready }
        if error == nil && elapsed < timeout { return .wait }
        if let i = order.firstIndex(of: current), i + 1 < order.count { return .attempt(order[i + 1]) }
        return .fail("Couldn't start Skydive: \(error ?? "it didn't become ready in time")")
    }
}

enum EntryChoice: Equatable { case press(Int), none, ambiguous(Int) }
enum EntryStep: Equatable { case press(Int), wait, fail(String) }

/// Finds ChatGPT's control that opens Skydive. Only an exact "Skydive" label (optionally with
/// open/launch/start) counts, so "Stop Skydive" or "Skydive settings" never match.
enum SkydiveEntry {
    static let roles: Set = ["AXButton", "AXLink", "AXRadioButton"]
    static let fillerWords: Set = ["open", "launch", "start"]

    /// `preferred` (defaults key ChatGPTSkydiveLabel) replaces the built-in rule with an exact label.
    static func choose(_ controls: [UIControl], preferred: String? = nil) -> EntryChoice {
        let pref = preferred.map(TalkControl.words).flatMap { $0.isEmpty ? nil : $0 }
        var candidates: [Int] = []
        for (i, c) in controls.enumerated() where roles.contains(c.role) && c.enabled {
            let w = TalkControl.words(c.label)
            guard Set(w).isDisjoint(with: TalkControl.stopWords) else { continue }
            let match = pref.map { w == $0 } ?? (w.contains("skydive") && Set(w).isSubset(of: fillerWords.union(["skydive"])))
            if match { candidates.append(i) }
        }
        candidates = TalkControl.distinct(candidates, in: controls)
        switch candidates.count {
        case 0: return .none
        case 1: return .press(candidates[0])
        default: return .ambiguous(candidates.count)
        }
    }

    static func step(_ choice: EntryChoice, elapsed: Double, timeout: Double) -> EntryStep {
        switch choice {
        case .press(let i): return .press(i)
        case .ambiguous: return .fail("several Skydive buttons in ChatGPT, did not press")
        case .none: return elapsed < timeout ? .wait : .fail("no Skydive button found in ChatGPT")
        }
    }
}
