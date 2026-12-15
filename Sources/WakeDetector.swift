import Foundation

/// Pure wake-phrase logic, no audio. Fires at most once per recognition task
/// and never twice within `cooldown` seconds.
struct WakeDetector {
    var cooldown: TimeInterval = 3
    private var lastFire: Date?
    private var consumedTask: Int?

    static let phrases = ["hey skydive", "hey sky dive", "hay skydive", "hay sky dive"]

    static func matches(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.joined(separator: " ")
        let padded = " \(words) "
        return phrases.contains { padded.contains(" \($0) ") }
    }

    mutating func process(_ text: String, task: Int, now: Date) -> Bool {
        guard consumedTask != task, Self.matches(text) else { return false }
        consumedTask = task  // one utterance/task can only ever count once, even if blocked by cooldown
        if let last = lastFire, now.timeIntervalSince(last) < cooldown { return false }
        lastFire = now
        return true
    }
}
