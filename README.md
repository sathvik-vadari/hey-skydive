# Hey Skydive

A small menu-bar app. When you say **"Hey Skydive"**, it presses Skydive's **Open Skydive** shortcut, **Control-Space**.

- Speech recognition runs **on this Mac only** (`requiresOnDeviceRecognition`). If on-device recognition isn't available, the app **refuses to listen** and shows "Off: on-device recognition unavailable". It never falls back to Apple's servers.
- It **saves no audio and no transcripts**. Nothing is written to disk or logged.
- Menu-bar icon: 👂 listening · ⏸ paused (the microphone is fully released) · ⚠️ off or waiting · ✋ listening, but missing Accessibility permission.
- Menu: status line, **Pause/Resume Listening** (⌘P), **Quit** (⌘Q).

## Build

Needs Xcode Command Line Tools (`swiftc`) only. Nothing is downloaded.

```sh
./build.sh
```

This runs the wake-phrase tests (no microphone), compiles `Hey Skydive.app` in this folder, and gives it an ad-hoc signature. It does not launch the app.

## Run and permissions

Open with `open "Hey Skydive.app"`. On first launch macOS asks for:

| Permission | Why | Where to change it |
|---|---|---|
| Speech Recognition | on-device transcription | System Settings › Privacy & Security › Speech Recognition |
| Microphone | to hear the phrase | … › Microphone |
| Accessibility | to send Control-Space to Skydive | … › Accessibility (add or enable "Hey Skydive") |

If Accessibility is missing, the app still listens, shows ✋, and does nothing when it hears the phrase. After granting it, choose Pause and then Resume, or relaunch the app.

## How it behaves

- A trigger fires **once per recognition session**. The session is then thrown away and a fresh one starts. There is also a 3-second cooldown, so one utterance can't trigger twice.
- Matches "hey skydive", "hey sky dive" and "hay skydive" as whole words. "hey skydiver" does not match.
- Recognition restarts automatically: every 50 s, after silence or errors, and when the audio device changes. Sessions that keep failing back off up to 30 s, and after 10 failures in a row the app turns itself off (fail closed). Use **Retry** in the menu to start again.

## Limitations

- English (en-US) only. Accuracy depends on your microphone and the room. False triggers and missed phrases are possible.
- It only sends the keystroke. If Skydive isn't running, or its shortcut isn't Control-Space, nothing happens. If you change the shortcut, edit `triggerSkydive()` in `Sources/main.swift` and rebuild.
- macOS also uses Control-Space by default for "Select the previous input source". If that is enabled, it may react too.
- The microphone indicator (orange dot) is on whenever the app is listening.
- Ad-hoc signed. If you rebuild, macOS may ask for the permissions again.
- Not a login item. It runs only when you launch it.

## Stop and uninstall

- Stop: menu-bar icon › **Quit Hey Skydive**, or run `pkill -x HeySkydive`.
- Uninstall: quit it, then delete this folder. Optionally remove the permissions in the System Settings panes above, or run `tccutil reset All local.heyskydive`.

## Files

- `Sources/main.swift`: menu bar, audio, recognition, restarts, keystroke
- `Sources/WakeDetector.swift`: phrase matching and debounce (pure logic)
- `Tests/main.swift`: tests for the matching and debounce logic
- `Info.plist`, `build.sh`
