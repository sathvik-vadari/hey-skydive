import Foundation

func check(_ cond: Bool, _ msg: String) {
    if !cond { print("FAIL: \(msg)"); exit(1) }
}

// Matching
check(WakeDetector.matches("Hey Skydive"), "plain")
check(WakeDetector.matches("hey, skydive."), "punctuation")
check(WakeDetector.matches("okay so hey sky dive please"), "split word, mid sentence")
check(WakeDetector.matches("Hay Skydive"), "homophone")
check(!WakeDetector.matches("hey skydiver"), "no partial-word match")
check(!WakeDetector.matches("skydive"), "needs 'hey'")
check(!WakeDetector.matches("they skydive"), "no 'they'")
check(!WakeDetector.matches(""), "empty")

// Debounce
let t0 = Date(timeIntervalSince1970: 1000)
var d = WakeDetector()
check(d.process("hey skydive", task: 1, now: t0), "first fires")
check(!d.process("hey skydive open", task: 1, now: t0.addingTimeInterval(10)), "same task never refires")
check(!d.process("hey skydive", task: 2, now: t0.addingTimeInterval(1)), "cooldown blocks new task")
check(!d.process("hey skydive", task: 2, now: t0.addingTimeInterval(10)), "task consumed during cooldown stays consumed")
check(d.process("hey skydive", task: 3, now: t0.addingTimeInterval(10)), "new task after cooldown fires")
check(!d.process("hello there", task: 4, now: t0.addingTimeInterval(20)), "non-match")
check(d.process("hey skydive", task: 4, now: t0.addingTimeInterval(21)), "non-match does not consume task")

print("All WakeDetector tests passed")
