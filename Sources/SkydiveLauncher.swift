import AppKit
@preconcurrency import ApplicationServices

/// Gets Skydive running if needed (LaunchServices, else ChatGPT's Skydive button), then opens it
/// with its documented shortcut and starts talking mode through the macOS Accessibility API
/// (AXPress on a labelled control). No coordinate clicks.
@MainActor
final class SkydiveLauncher {
    static let bundleID = "com.openai.sky.dive"
    static let chatGPTBundleID = "com.openai.codex"
    // ponytail: fixed timings; raise them if a slow Mac launches Skydive or ChatGPT more slowly.
    static let launchTimeout = 10.0, chatGPTTimeout = 15.0, settle = 1.0, watchdog = 45.0

    var onResult: (String) -> Void = { _ in }
    private var busy = false
    private var seq = 0                 // bumps per sequence; stale callbacks compare and drop out
    private var attemptError: String?   // set by async launch callbacks for the current attempt

    /// Accessibility trust covers reading controls, pressing them and posting the shortcut.
    static var permitted: Bool { AXIsProcessTrusted() && CGPreflightPostEventAccess() }

    func trigger() {
        guard !busy else { return }  // one sequence at a time
        guard Self.permitted else { onResult("Needs Accessibility permission; did nothing"); return }
        busy = true
        seq += 1
        let mine = seq
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.watchdog) { [weak self] in
            MainActor.assumeIsolated { if let self, self.busy, self.seq == mine { self.finish("Timed out; did nothing more") } }
        }
        advance(StartPlan.begin(skydiveRunning: running(Self.bundleID) != nil), fresh: false)
    }

    /// Labels of Skydive's buttons and toggles only, for tuning TalkButtonLabel. Shown, never stored.
    func controlLabels() -> [String] {
        guard Self.permitted, let app = running(Self.bundleID) else { return [] }
        return Self.snapshot(axApp(app)).controls
            .filter { $0.role == "AXButton" || $0.isToggle }
            .map { "#\($0.id) \($0.role.dropFirst(2)): \($0.label)\($0.value.map { " [\($0)]" } ?? "")\($0.enabled ? "" : " (disabled)")" }
    }

    // MARK: Getting Skydive running

    private func advance(_ step: StartStep, fresh: Bool) {
        guard busy else { return }
        switch step {
        case .wait:
            break  // only produced inside polls
        case .fail(let msg):
            finish(msg)
        case .ready:
            guard let app = running(Self.bundleID) else { finish("Skydive quit before it was ready"); return }
            if fresh {
                onResult("Skydive started; getting ready…")
                later(Self.settle) { $0.talk(app, shortcutTimeout: 5) }   // let it register its shortcut
            } else {
                talk(app, shortcutTimeout: 2)
            }
        case .attempt(.openSkydive):
            openSkydive()
        case .attempt(.viaChatGPT):
            openViaChatGPT()
        }
    }

    private func attemptFailed(_ a: StartAttempt, _ why: String) {
        advance(StartPlan.step(current: a, error: why, skydiveReady: false, elapsed: 0, timeout: 0), fresh: true)
    }

    private func openSkydive() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else {
            attemptFailed(.openSkydive, "Skydive app not found"); return
        }
        onResult("Starting Skydive…")
        launch(url, activates: false)
        waitForSkydive(.openSkydive, since: Date())
    }

    private func openViaChatGPT() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.chatGPTBundleID) else {
            attemptFailed(.viaChatGPT, "ChatGPT app not found"); return
        }
        onResult("Opening ChatGPT to start Skydive…")
        launch(url, activates: true)   // launches it, or reopens its window if it's already running
        findChatGPTEntry(since: Date())
    }

    private func launch(_ url: URL, activates: Bool) {
        attemptError = nil
        let mine = seq
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = activates
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { [weak self] _, error in
            guard let msg = error?.localizedDescription else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { if let self, self.seq == mine { self.attemptError = msg } }
            }
        }
    }

    private func waitForSkydive(_ a: StartAttempt, since: Date) {
        later(0.25) { me in
            let step = StartPlan.step(current: a, error: me.attemptError, skydiveReady: me.skydiveReady(),
                                      elapsed: Date().timeIntervalSince(since), timeout: Self.launchTimeout)
            if step == .wait { me.waitForSkydive(a, since: since) } else { me.advance(step, fresh: true) }
        }
    }

    /// Polls ChatGPT's accessibility tree for its Skydive button. The tree is large web content,
    /// so it is read off the main thread.
    private func findChatGPTEntry(since: Date) {
        later(1.0) { me in
            if let e = me.attemptError { me.attemptFailed(.viaChatGPT, e); return }
            if me.skydiveReady() { me.advance(.ready, fresh: true); return }   // started on its own
            guard let chat = me.running(Self.chatGPTBundleID) else {
                me.continueEntrySearch(.none, since: since); return
            }
            let ax = me.axApp(chat)
            // Electron/Chromium apps expose their UI to assistive tools when this documented attribute is set.
            AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            let preferred = UserDefaults.standard.string(forKey: "ChatGPTSkydiveLabel")
            let mine = me.seq
            DispatchQueue.global(qos: .userInitiated).async { [weak me] in
                let snap = Self.snapshot(ax, maxNodes: 8000, maxDepth: 60)
                let choice = SkydiveEntry.choose(snap.controls, preferred: preferred)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let me, me.busy, me.seq == mine else { return }
                        me.continueEntrySearch(choice, since: since, snap: snap)
                    }
                }
            }
        }
    }

    private func continueEntrySearch(_ choice: EntryChoice, since: Date, snap: Snapshot? = nil) {
        switch SkydiveEntry.step(choice, elapsed: Date().timeIntervalSince(since), timeout: Self.chatGPTTimeout) {
        case .wait:
            findChatGPTEntry(since: since)
        case .fail(let why):
            attemptFailed(.viaChatGPT, why)
        case .press(let i):
            guard let snap, AXUIElementPerformAction(snap.elements[i], kAXPressAction as CFString) == .success else {
                attemptFailed(.viaChatGPT, "couldn't press ChatGPT's Skydive button"); return
            }
            onResult("Pressed ChatGPT's Skydive button; waiting for Skydive…")
            attemptError = nil
            waitForSkydive(.viaChatGPT, since: Date())
        }
    }

    // MARK: Talking mode (Skydive is running)

    private func talk(_ app: NSRunningApplication, shortcutTimeout: Double) {
        guard busy else { return }
        let ax = axApp(app)
        let snap = Self.snapshot(ax)
        apply(LaunchPlan.before(assess(snap.controls)), ax: ax, snap: snap, shortcutTimeout: shortcutTimeout)
    }

    private func assess(_ c: [UIControl]) -> TalkState {
        TalkControl.assess(c, preferred: UserDefaults.standard.string(forKey: "TalkButtonLabel"))
    }

    private func apply(_ step: LaunchStep, ax: AXUIElement, snap: Snapshot, shortcutTimeout: Double) {
        guard busy else { return }
        switch step {
        case .done(let msg):
            finish(msg)
        case .press(let i):
            guard TalkControl.isSafeToPress(snap.controls[i]) else { finish("Refused to press “\(snap.controls[i].label)”"); return }
            guard AXUIElementPerformAction(snap.elements[i], kAXPressAction as CFString) == .success else {
                finish("Couldn't press Skydive's talk control"); return
            }
            poll(ax, since: Date(), shortcutTimeout: shortcutTimeout) { LaunchPlan.afterPress($0, elapsed: $1, timeout: 2) }
        case .sendShortcut:
            postControlSpace()
            poll(ax, since: Date(), shortcutTimeout: shortcutTimeout) {
                LaunchPlan.afterShortcut($0, elapsed: $1, timeout: shortcutTimeout)
            }
        case .wait:
            break  // only produced inside poll
        }
    }

    private func poll(_ ax: AXUIElement, since: Date, shortcutTimeout: Double, _ next: @escaping (TalkState, Double) -> LaunchStep) {
        later(0.15) { me in
            let snap = Self.snapshot(ax)
            let step = next(me.assess(snap.controls), Date().timeIntervalSince(since))
            if step == .wait { me.poll(ax, since: since, shortcutTimeout: shortcutTimeout, next) }
            else { me.apply(step, ax: ax, snap: snap, shortcutTimeout: shortcutTimeout) }
        }
    }

    private func finish(_ msg: String) {
        busy = false
        seq += 1   // cancels anything still scheduled for this sequence
        onResult(msg)
    }

    private func postControlSpace() {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: down)  // 49 = Space
            e?.flags = .maskControl
            e?.post(tap: .cghidEventTap)
        }
    }

    // MARK: Helpers

    /// Runs `f` later on the main thread, unless this sequence has finished or been replaced.
    private func later(_ s: Double, _ f: @escaping @MainActor (SkydiveLauncher) -> Void) {
        let mine = seq
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in
            MainActor.assumeIsolated { if let self, self.busy, self.seq == mine { f(self) } }
        }
    }

    private func running(_ id: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }
    }

    /// Ready = launched and answering Accessibility queries.
    private func skydiveReady() -> Bool {
        guard let app = running(Self.bundleID), app.isFinishedLaunching else { return false }
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(axApp(app), kAXRoleAttribute as CFString, &v) == .success
    }

    private func axApp(_ app: NSRunningApplication) -> AXUIElement {
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 0.5)
        return ax
    }

    // MARK: Accessibility tree

    typealias Snapshot = (controls: [UIControl], elements: [AXUIElement])

    /// Walks an app's windows only. The menu bar is skipped on purpose (e.g. Edit › Start Dictation).
    /// Each control gets an id from CFEqual identity, so repeats of one element can be told from look-alikes.
    /// ponytail: node/depth caps bound the time per scan; raise them if controls deep in a big tree are missed.
    nonisolated static func snapshot(_ app: AXUIElement, maxNodes: Int = 3000, maxDepth: Int = 30) -> Snapshot {
        var controls: [UIControl] = [], elements: [AXUIElement] = []
        var known: [CFHashCode: [(AXUIElement, Int)]] = [:]
        var nextID = 0
        var stack = (attr(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).map { ($0, 0) }
        var visited = 0
        while visited < maxNodes, case let (e, depth)? = stack.popLast() {
            visited += 1
            let prior = known[CFHash(e), default: []].first { CFEqual($0.0, e) }?.1
            let id = prior ?? nextID
            if prior == nil { known[CFHash(e), default: []].append((e, id)); nextID += 1 }
            let role = attr(e, kAXRoleAttribute) as? String ?? ""
            var parts = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXIdentifierAttribute]
                .compactMap { attr(e, $0) as? String }.filter { !$0.isEmpty }
            if role == kAXStaticTextRole, let v = attr(e, kAXValueAttribute) as? String { parts.append(v) }
            var unique: [String] = []
            for p in parts where !unique.contains(p) { unique.append(p) }  // title == description is common
            if !unique.isEmpty {
                controls.append(UIControl(role: role, label: unique.joined(separator: " "),
                                          enabled: attr(e, kAXEnabledAttribute) as? Bool ?? true,
                                          value: (attr(e, kAXValueAttribute) as? NSNumber)?.intValue, id: id))
                elements.append(e)
            }
            if prior == nil, depth < maxDepth { stack += (attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).map { ($0, depth + 1) } }
        }
        return (controls, elements)
    }

    nonisolated private static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
}
