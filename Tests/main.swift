import AppKit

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


// Label splitting
check(TalkControl.words("voiceModeButton") == ["voice", "mode", "button"], "camelCase")
check(TalkControl.words("Start Talking…") == ["start", "talking"], "punctuation")
check(!Set(TalkControl.words("Desktop")).contains("stop"), "no substring match")

// Talk-control assessment
let send = UIControl(role: "AXButton", label: "Send")
let talk = UIControl(role: "AXButton", label: "Talk to Skydive")
check(TalkControl.assess([send, talk]) == .startable(1), "single talk button")
check(TalkControl.assess([send]) == .none, "no talk control")
check(TalkControl.assess([send, UIControl(role: "AXButton", label: "Stop talking")]) == .talking, "stop button means talking")
check(TalkControl.assess([talk, UIControl(role: "AXButton", label: "Mute microphone")]) == .talking, "talking wins over start")
check(TalkControl.assess([UIControl(role: "AXStaticText", label: "Listening…")]) == .talking, "status text")
check(TalkControl.assess([UIControl(role: "AXCheckBox", label: "Voice", value: 1)]) == .talking, "toggle on")
check(TalkControl.assess([UIControl(role: "AXCheckBox", label: "Voice", value: 0)]) == .startable(0), "toggle off")
check(TalkControl.assess([UIControl(role: "AXButton", label: "Talk", enabled: false)]) == .openNoStart, "disabled: panel open, never pressed")
check(TalkControl.assess([UIControl(role: "AXTextField", label: "Type or talk")]) == .none, "text field is not a control")
check(TalkControl.assess([UIControl(role: "AXButton", label: "micButton")]) == .startable(0), "identifier only")
let two = [UIControl(role: "AXButton", label: "Voice settings"), UIControl(role: "AXButton", label: "Start voice")]
check(TalkControl.assess(two) == .startable(1), "settings control is skipped")
check(TalkControl.assess([talk, UIControl(role: "AXButton", label: "Start voice")]) == .ambiguous(2), "two distinct starts: refuse")
check(TalkControl.assess(two, preferred: "start voice") == .startable(1), "preferred label settles it")
check(TalkControl.assess(two, preferred: "voice") == .ambiguous(2), "preferred must narrow to one")

// Launch plan safety
if case .done = LaunchPlan.before(.talking) {} else { check(false, "never toggle off an active session") }
check(LaunchPlan.before(.startable(3)) == .press(3), "open panel: press, no shortcut")
if case .done = LaunchPlan.before(.ambiguous(2)) {} else { check(false, "ambiguous before: do nothing") }
check(LaunchPlan.before(.none) == .sendShortcut, "closed: send shortcut")
check(LaunchPlan.afterShortcut(.none, elapsed: 0.5, timeout: 2) == .wait, "keep waiting for panel")
if case .done = LaunchPlan.afterShortcut(.none, elapsed: 2, timeout: 2) {} else { check(false, "give up, no second shortcut") }
check(LaunchPlan.afterShortcut(.startable(1), elapsed: 0.3, timeout: 2) == .press(1), "press once panel appears")
if case .done = LaunchPlan.afterShortcut(.talking, elapsed: 0.3, timeout: 2) {} else { check(false, "already talking after open") }
check(LaunchPlan.afterPress(.startable(1), elapsed: 0.5, timeout: 2) == .wait, "wait for confirmation, no re-press")
if case .done = LaunchPlan.afterPress(.startable(1), elapsed: 2, timeout: 2) {} else { check(false, "never press twice") }
if case .done = LaunchPlan.afterPress(.talking, elapsed: 0.2, timeout: 2) {} else { check(false, "confirmed") }

// Real labels reported from an active Skydive session
let expandA = UIControl(role: "AXButton", label: "Expand voice input", id: 7)
let expandB = UIControl(role: "AXButton", label: "Expand voice input", id: 9)
let stopSky = UIControl(role: "AXButton", label: "Stop Skydive", id: 12)
check(TalkControl.assess([expandA, expandB, stopSky]) == .talking, "Stop Skydive marks the session active")
check(TalkControl.assess([stopSky, expandA, expandB]) == .talking, "order does not matter")
check(TalkControl.assess([expandA, expandB, stopSky], preferred: "Expand voice input") == .talking, "a preferred label can't override an active session")
check(TalkControl.assess([expandA, expandB, stopSky], preferred: "Stop Skydive") == .talking, "a preferred label can't target Stop")
if case .done = LaunchPlan.before(TalkControl.assess([expandA, expandB, stopSky])) {} else { check(false, "active session: do nothing") }
check(!TalkControl.isSafeToPress(stopSky), "Stop Skydive is never pressable")
check(!TalkControl.isSafeToPress(UIControl(role: "AXButton", label: "Close")), "Close is never pressable")
check(TalkControl.isSafeToPress(talk), "ordinary talk button is pressable")

// Without Stop Skydive: expand controls are UI adjusters, not start buttons; the panel is open, so no shortcut
check(TalkControl.assess([expandA, expandB]) == .openNoStart, "expand is not a start control")
check(LaunchPlan.before(.openNoStart) == .done("Skydive is open but shows no talk-start control; did nothing"), "open panel: no shortcut")
check(LaunchPlan.afterShortcut(.openNoStart, elapsed: 0.5, timeout: 2) == .wait, "after shortcut, keep looking")

// Duplicates merge only when proven to be the same AX element
check(TalkControl.assess([expandA, expandB], preferred: "Expand voice input") == .ambiguous(2), "look-alike elements: refuse")
check(TalkControl.assess([expandA, expandA], preferred: "Expand voice input") == .startable(0), "same element seen twice: merge")
let anonA = UIControl(role: "AXButton", label: "Start voice"), anonB = UIControl(role: "AXButton", label: "Start voice")
check(TalkControl.assess([anonA, anonB]) == .ambiguous(2), "unknown identity (-1) never merges")
check(TalkControl.assess([UIControl(role: "AXButton", label: "Start voice", id: 3),
                          UIControl(role: "AXButton", label: "Start voice", id: 3)]) == .startable(0), "proven same element merges")

// Starting Skydive when it isn't running
check(StartPlan.begin(skydiveRunning: true) == .ready, "running: go straight to talk flow (active-session check runs there)")
check(StartPlan.begin(skydiveRunning: false) == .attempt(.openSkydive), "not running: LaunchServices first")
check(StartPlan.step(current: .openSkydive, error: nil, skydiveReady: false, elapsed: 3, timeout: 10) == .wait, "wait for launch")
check(StartPlan.step(current: .openSkydive, error: nil, skydiveReady: true, elapsed: 3, timeout: 10) == .ready, "ready")
check(StartPlan.step(current: .openSkydive, error: nil, skydiveReady: false, elapsed: 10, timeout: 10) == .attempt(.viaChatGPT), "timeout: fall back to ChatGPT")
check(StartPlan.step(current: .openSkydive, error: "not found", skydiveReady: false, elapsed: 0, timeout: 10) == .attempt(.viaChatGPT), "launch error: fall back at once")
if case .fail = StartPlan.step(current: .viaChatGPT, error: nil, skydiveReady: false, elapsed: 10, timeout: 10) {} else { check(false, "last attempt times out: fail") }
if case .fail = StartPlan.step(current: .viaChatGPT, error: "no button", skydiveReady: false, elapsed: 0, timeout: 10) {} else { check(false, "last attempt errors: fail") }
check(StartPlan.step(current: .viaChatGPT, error: "late error", skydiveReady: true, elapsed: 0, timeout: 10) == .ready, "ready wins over a late error")

// Finding ChatGPT's Skydive button
let skyBtn = UIControl(role: "AXButton", label: "Skydive", id: 1)
check(SkydiveEntry.choose([skyBtn]) == .press(0), "exact Skydive button")
check(SkydiveEntry.choose([UIControl(role: "AXLink", label: "Open Skydive", id: 2)]) == .press(0), "link with filler word")
check(SkydiveEntry.choose([UIControl(role: "AXButton", label: "Stop Skydive", id: 3)]) == .none, "never Stop Skydive")
check(SkydiveEntry.choose([UIControl(role: "AXButton", label: "Close Skydive", id: 3)]) == .none, "never Close Skydive")
check(SkydiveEntry.choose([UIControl(role: "AXButton", label: "Skydive settings", id: 4)]) == .none, "extra words don't match")
check(SkydiveEntry.choose([UIControl(role: "AXStaticText", label: "Skydive", id: 5)]) == .none, "text is not pressable")
check(SkydiveEntry.choose([UIControl(role: "AXButton", label: "Skydive", enabled: false, id: 6)]) == .none, "disabled ignored")
check(SkydiveEntry.choose([skyBtn, UIControl(role: "AXButton", label: "Skydive", id: 7)]) == .ambiguous(2), "two distinct: refuse")
check(SkydiveEntry.choose([skyBtn, skyBtn]) == .press(0), "same element twice: one")
check(SkydiveEntry.choose([UIControl(role: "AXButton", label: "Voice agent", id: 8)], preferred: "Voice agent") == .press(0), "custom label")
check(SkydiveEntry.choose([UIControl(role: "AXButton", label: "Stop voice agent", id: 9)], preferred: "Stop voice agent") == .none, "custom label can't be a stop control")
check(SkydiveEntry.choose([skyBtn], preferred: "Voice agent") == .none, "custom label replaces the default rule")
check(SkydiveEntry.step(.none, elapsed: 3, timeout: 15) == .wait, "keep looking while ChatGPT loads")
if case .fail = SkydiveEntry.step(.none, elapsed: 15, timeout: 15) {} else { check(false, "give up after timeout") }
if case .fail = SkydiveEntry.step(.ambiguous(2), elapsed: 0, timeout: 15) {} else { check(false, "ambiguous fails at once") }

// Menu-bar indicator: compact, no ear, every state distinct, real SF Symbols, accessible text
let symbols = Indicator.allCases.map(\.symbol)
check(Set(symbols).count == Indicator.allCases.count, "distinct glyph per state")
check(!symbols.contains { $0.split(separator: ".").contains("ear") }, "no ear glyph")
for i in Indicator.allCases {
    check(NSImage(systemSymbolName: i.symbol, accessibilityDescription: nil) != nil, "SF Symbol exists: \(i.symbol)")
}
check(Indicator.listening.accessibilityLabel("Listening for “Hey Skydive”").hasPrefix("Hey Skydive, Listening"), "listening is spoken")
check(Indicator.paused.accessibilityLabel("x").contains("Paused"), "paused is spoken")

print("All tests passed")
