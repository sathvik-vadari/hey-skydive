import AppKit
import AVFoundation
import Speech

/// The current request, shared with the realtime audio thread.
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); request = r; lock.unlock() }
    func append(_ b: AVAudioPCMBuffer) { lock.lock(); request?.append(b); lock.unlock() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, SFSpeechRecognizerDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let stateItem = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "Pause Listening", action: #selector(toggle), keyEquivalent: "p")
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var taskID = 0
    private var taskStarted = Date()
    private var quickFailures = 0
    private var detector = WakeDetector()
    private var paused = false
    private var failedClosed = false
    private var pending: DispatchWorkItem?
    private let launcher = SkydiveLauncher()
    private let lastItem = NSMenuItem(title: "Last trigger: none yet", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ note: Notification) {
        let menu = NSMenu()
        stateItem.isEnabled = false
        menu.addItem(stateItem)
        lastItem.isEnabled = false
        menu.addItem(lastItem)
        menu.addItem(.separator())
        toggleItem.target = self
        menu.addItem(toggleItem)
        let showItem = NSMenuItem(title: "Show Skydive Controls…", action: #selector(showControls), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)
        menu.addItem(NSMenuItem(title: "Quit Hey Skydive", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        recognizer?.delegate = self
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.audioConfigChanged() }
        }
        launcher.onResult = { [weak self] msg in self?.lastItem.title = "Last trigger: \(msg)" }
        if !SkydiveLauncher.permitted {  // shows the system prompt only; the user decides in System Settings
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
        setState("Requesting permissions…", .attention)
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard status == .authorized else { self?.failClosed("Speech Recognition permission denied"); return }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async { ok ? self?.start() : self?.failClosed("Microphone permission denied") }
                }
            }
        }
    }

    // MARK: UI

    /// Compact state glyph (no ear). The text goes in the menu, tooltip and VoiceOver label.
    private func setState(_ text: String, _ indicator: Indicator) {
        stateItem.title = text
        let label = indicator.accessibilityLabel(text)
        let image = NSImage(systemSymbolName: indicator.symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        image?.isTemplate = true   // follows light/dark menu bar
        statusItem.button?.image = image
        statusItem.button?.toolTip = label
        statusItem.button?.setAccessibilityLabel(label)
    }

    private func failClosed(_ reason: String) {
        failedClosed = true
        stopAll()
        setState("Off: \(reason)", .off)
        toggleItem.title = "Retry"
    }

    @objc private func toggle() {
        if paused || failedClosed {
            paused = false; failedClosed = false
            toggleItem.title = "Pause Listening"
            start()
        } else {
            paused = true
            stopAll()
            toggleItem.title = "Resume Listening"
            setState("Paused (microphone off)", .paused)
        }
    }

    // MARK: Listening

    private func start() {
        guard !paused, !failedClosed else { return }
        guard let r = recognizer, r.supportsOnDeviceRecognition else {
            failClosed("on-device recognition unavailable"); return
        }
        guard r.isAvailable else {
            setState("Waiting for recognizer…", .attention)
            schedule(after: 5) { $0.start() }
            return
        }
        do { try startEngineIfNeeded() } catch {
            setState("Microphone unavailable, retrying…", .attention)
            schedule(after: 5) { $0.start() }
            return
        }
        startTask(r)
    }

    private func startEngineIfNeeded() throws {
        guard !engine.isRunning else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
        input.removeTap(onBus: 0)
        let box = self.box
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in box.append(buffer) }
        engine.prepare()
        try engine.start()
    }

    private func startTask(_ r: SFSpeechRecognizer) {
        endTask()
        let id = taskID
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true  // never send audio to a server
        req.shouldReportPartialResults = true
        req.contextualStrings = ["Hey Skydive", "Skydive"]
        box.set(req)
        taskStarted = Date()
        task = r.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            DispatchQueue.main.async {
                self?.handle(id: id, text: text, final: final, failed: error != nil)
            }
        }
        if SkydiveLauncher.permitted {
            setState("Listening for “Hey Skydive”", .listening)
        } else {
            setState("Listening, but can’t open Skydive: grant Accessibility", .attention)
        }
        // ponytail: fixed 50 s rotation keeps transcripts short; tune if recognition cuts off mid-phrase.
        schedule(after: 50) { me in if me.taskID == id { me.start() } }
    }

    private func handle(id: Int, text: String?, final: Bool, failed: Bool) {
        guard id == taskID, !paused, !failedClosed else { return }  // stale callback
        if let text, detector.process(text, task: id, now: Date()) {
            launcher.trigger()
            schedule(after: 0.3) { $0.start() }  // drop the rest of this utterance
            endTask()
            return
        }
        guard final || failed else { return }
        endTask()
        // Silence ends tasks with an error routinely; only back off when tasks die immediately.
        quickFailures = (failed && Date().timeIntervalSince(taskStarted) < 2) ? quickFailures + 1 : 0
        if quickFailures >= 10 { failClosed("recognition keeps failing"); return }
        schedule(after: quickFailures == 0 ? 0.2 : Double(min(30, 1 << quickFailures))) { $0.start() }
    }

    private func endTask() {
        taskID += 1  // invalidates callbacks from the old task
        box.set(nil)
        task?.cancel()
        task = nil
    }

    private func stopAll() {
        pending?.cancel()
        endTask()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }

    private func audioConfigChanged() {
        guard !paused, !failedClosed else { return }
        stopAll()
        schedule(after: 1) { $0.start() }
    }

    private func schedule(after s: Double, _ f: @escaping @MainActor (AppDelegate) -> Void) {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { if let self { f(self) } } }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }

    nonisolated func speechRecognizer(_ r: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, available, !self.paused, !self.failedClosed, self.task == nil else { return }
            self.start()
        }
    }

    // MARK: Diagnostics

    /// Lists Skydive's button/toggle labels so TalkButtonLabel can be set. Nothing is saved.
    @objc private func showControls() {
        let labels = launcher.controlLabels()
        let alert = NSAlert()
        alert.messageText = "Skydive controls visible to Accessibility"
        alert.informativeText = labels.isEmpty
            ? "None found. Skydive may not be running, its panel may be closed, or Accessibility isn't granted."
            : labels.prefix(40).joined(separator: "\n")
        NSApp.activate()
        alert.runModal()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
