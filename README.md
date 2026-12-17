# Hey Skydive

A small menu-bar app. When you say **"Hey Skydive"**, it opens Skydive in **talking mode**, starting Skydive first if needed.

**If Skydive isn't running**, it starts Skydive without your manual steps:

1. It opens Skydive through macOS LaunchServices by its bundle id (`com.openai.sky.dive`), without bringing it to the front. It waits up to 10 s until Skydive is running and answers Accessibility queries.
2. If that fails or times out, it opens ChatGPT (`com.openai.codex`) the normal way. ChatGPT launches if needed, or brings back its window if it's already running. It then looks up to 15 s for **exactly one** button or link labelled **Skydive** (or "Open Skydive"), presses it once with `AXPress`, and waits up to 10 s for Skydive. This is the same as opening ChatGPT and clicking Skydive yourself.
3. Once Skydive is ready, it waits 1 s for Skydive to register its shortcut, then runs the steps below.

Each step runs at most once per wake phrase. Whole sequences have a 45 s limit. If nothing works, "Last trigger" says what failed, for example "Couldn't start Skydive: no Skydive button found in ChatGPT". Wake phrases heard while a sequence is running are ignored.

**Once Skydive is running:**

1. If a Skydive session is already active, it does nothing, so a session is never toggled off. Any visible **Stop Skydive** button counts as an active session.
2. If Skydive's panel is already open and shows one talk control, it presses that control without sending the shortcut. If the panel is open but shows no control that starts talking, it does nothing, because the shortcut could close it.
3. Otherwise it sends Skydive's **Open Skydive** shortcut, **Control-Space**. It then waits up to 2 s for the panel's talk control and presses it once.

It presses controls through the standard macOS Accessibility API (`AXPress`), like VoiceOver does. It does not click screen coordinates. Skydive documents no URL scheme, AppleScript dictionary or Shortcuts action for talking mode, and its shortcut list has only Open Skydive. So pressing the labelled control is the only supported route.

- Speech recognition runs **on this Mac only** (`requiresOnDeviceRecognition`). If on-device recognition isn't available, the app **refuses to listen** and shows "Off: on-device recognition unavailable". It never falls back to Apple's servers.
- It **saves no audio and no transcripts**. Nothing is written to disk or logged.
- **Menu-bar indicator:** one compact glyph that shows this helper's real state:
  - waveform: actively listening for the phrase
  - pause: paused, microphone fully released
  - ⚠ triangle: needs attention (waiting for the recognizer or microphone, asking for permissions, or listening without Accessibility so it can't open Skydive)
  - ✕: off (failed closed)

  It adapts to light and dark menu bars. Its tooltip and VoiceOver label read, for example, "Hey Skydive, Listening: Listening for 'Hey Skydive'". Click it for the menu. This is separate from macOS's own orange microphone indicator, which the app doesn't touch or hide.
- Menu: status line, **Last trigger** result, **Pause/Resume Listening** (⌘P), **Show Skydive Controls…**, **Quit** (⌘Q).

## Build

Needs Xcode Command Line Tools (`swiftc`) only. Nothing is downloaded.

```sh
./build.sh
```

This runs the tests (wake phrase, talk-control rules, trigger sequence; no microphone, no Skydive). It then draws the app icon from source and builds `build/staging/Hey Skydive.app` with an ad-hoc signature. It never touches `./Hey Skydive.app`, so a running copy isn't overwritten, and it launches nothing.

To install the new build:

1. Quit the running copy from its menu.
2. Run `rm -rf "Hey Skydive.app" && cp -R "build/staging/Hey Skydive.app" .`
3. Open the new copy.

A rebuilt ad-hoc app has a new signature, so macOS will probably ask for Accessibility again. If the old "Hey Skydive" entry is still listed, remove it and add the new one.

## Run and permissions

Open with `open "Hey Skydive.app"`. On first launch macOS asks for:

| Permission | Why | Where to change it |
|---|---|---|
| Speech Recognition | on-device transcription | System Settings › Privacy & Security › Speech Recognition |
| Microphone | to hear the phrase | … › Microphone |
| Accessibility | to send Control-Space, and to find and press Skydive's talk control and ChatGPT's Skydive button | … › Accessibility (add or enable "Hey Skydive") |

If Accessibility is missing, the app still listens and shows the ⚠ triangle. When it hears the phrase it does nothing and reports why under "Last trigger". After granting it, choose Pause and then Resume, or relaunch the app.

## How it behaves

- A trigger fires **once per recognition session**. The session is then thrown away and a fresh one starts. There is also a 3-second cooldown, so one utterance can't trigger twice.
- Matches "hey skydive", "hey sky dive" and "hay skydive" as whole words. "hey skydiver" does not match.
- Recognition restarts automatically: every 50 s, after silence or errors, and when the audio device changes. Sessions that keep failing back off up to 30 s, and after 10 failures in a row the app turns itself off (fail closed). Use **Retry** in the menu to start again.

## How the talk control is recognised

It reads labels only from Skydive's windows, never the menu bar: title, description, help, identifier, plus status text.

- **Talk control:** an enabled button, or a toggle that is off, whose label has *talk, voice, speak, mic, microphone* or *dictate*. Buttons that only adjust the voice UI are skipped, e.g. *expand, collapse, settings, options, more, show, hide*. So **Expand voice input** is never treated as a start button.
- **Session active:** a stop word (*stop / end / mute / cancel / close / pause / quit / …*) together with a talk word or with *Skydive / session / conversation / call*, e.g. **Stop Skydive**. Also a talk toggle that is on, or visible text with *listening* or *recording*. This check always wins.
- **Never pressed:** a control whose label has a stop word. This is checked again right before every press, even for a label you name yourself.
- **Duplicates:** two matching controls count as one only if the Accessibility API says they are the same element (`CFEqual`). Look-alikes with the same label are treated as separate controls, so the helper refuses to guess. **Show Skydive Controls…** shows an element number (`#n`) for each control, so you can tell which case you have.
- **Unsure:** several distinct talk controls, or none. It presses nothing. "Last trigger" says why.

If Skydive's real start control is skipped by the rules above, or several controls match, open Skydive's panel yourself and choose **Show Skydive Controls…**. It lists the button labels. Nothing is saved. Then name the control's label. That label must still pick out exactly one element, and it can never override an active session or a stop control. For example:

```sh
defaults write local.heyskydive TalkButtonLabel "Start talking"   # use the exact words shown
```

This only changes this helper's own preferences. Remove it with `defaults delete local.heyskydive TalkButtonLabel`.

If ChatGPT's Skydive control isn't labelled plainly "Skydive" (for example, the helper reports "no Skydive button found in ChatGPT"), set its exact label the same way. Stop or close labels are still refused, and the label must match exactly one element:

```sh
defaults write local.heyskydive ChatGPTSkydiveLabel "Skydive"
```

ChatGPT is built on Chromium, which only exposes its interface to assistive tools on request. The helper makes that request with Electron's documented `AXManualAccessibility` attribute, the way screen readers do. This changes only how ChatGPT reports its UI while it runs. It changes no setting.

## Limitations

- English (en-US) only. Accuracy depends on your microphone and the room. False triggers and missed phrases are possible.
- **Talking mode depends on Skydive's accessibility labels.** These are untested against the real Skydive UI. If its talk control has no label, or uses words not listed above, you get the chat bar only. That fails safe, but it isn't talking mode. If a Skydive update renames the control, it can stop working.
- **Labels seen so far (active session):** two **Expand voice input** buttons and one **Stop Skydive**. Saying the phrase now does nothing ("session already active"). This is intended.
- **Not yet seen:** the labels shown when Skydive is open but idle. The start control there may be named in a way these rules don't recognise. If so, you get "open but no talk-start control" or "talk control not found", and you can fix it with `TalkButtonLabel`.
- **Stop Skydive while idle:** if Skydive also shows **Stop Skydive** when no session is running, the helper always does nothing. That fails safe, but you won't get talking mode.
- **Two Expand voice input buttons:** if these are separate elements (different `#n`), naming them with `TalkButtonLabel` still refuses to guess. Only the same element seen twice is merged.
- **Panel open, nothing recognised:** if the panel is open but shows no voice-related control at all, the helper can't tell it's open. It sends Control-Space, which may close the panel.
- **Starting Skydive is untested live.** It's unknown whether Skydive opened by LaunchServices works on its own, or needs ChatGPT to start it. If it starts but doesn't work properly on its own, the helper won't notice and won't try ChatGPT. It only falls back if Skydive fails to launch or answer within 10 s.
- **ChatGPT's Skydive control is unseen.** If it isn't a button or link labelled "Skydive", or sits deeper than the scan reaches (8000 elements), the ChatGPT route fails safely with a message. If a sidebar must be expanded first, the helper won't do that.
- **Visible side effects:** the ChatGPT route brings ChatGPT's window to the front, and it may launch ChatGPT. That's intended, but it's visible.
- **Fixed timings:** 10 s, 15 s, 1 s settle and 45 s overall. On a slow Mac, raise them in `SkydiveLauncher.swift`.
- If the Open Skydive shortcut isn't Control-Space, edit `postControlSpace()` in `Sources/SkydiveLauncher.swift` and rebuild.
- While Skydive is talking, this helper keeps listening too. Saying "Hey Skydive" again is ignored, because Skydive is already talking.
- macOS also uses Control-Space by default for "Select the previous input source". If that is enabled, it may react too.
- The microphone indicator (orange dot) is on whenever the app is listening.
- Ad-hoc signed. If you rebuild, macOS may ask for the permissions again.
- Not a login item. It runs only when you launch it.

## Icon

`Icon/make-icon.swift` draws an original icon: a parachute whose lines carry a microphone with voice waves, on a blue sky tile. It uses CoreGraphics only, all vector. `build.sh` compiles the script, renders every size from 16 px to 1024 px, packs them with `iconutil` into `AppIcon.icns`, and copies that into the bundle (`CFBundleIconFile`). The output is byte-identical between runs. Edit the script and rebuild to change the icon. Finder and the Dock may show the old icon until the new copy replaces the old one. The menu bar shows the small state glyph described above, not this icon.

## Stop and uninstall

- Stop: menu-bar icon › **Quit Hey Skydive**, or run `pkill -x HeySkydive`.
- Uninstall: quit it, then delete this folder. Also run `defaults delete local.heyskydive` if you set a label. Optionally remove the permissions in the System Settings panes above, or run `tccutil reset All local.heyskydive`.

## Files

- `Sources/main.swift`: menu bar, audio, recognition, restarts
- `Sources/WakeDetector.swift`: phrase matching and debounce (pure logic)
- `Sources/TalkControl.swift`: talk-control rules and trigger sequence (pure logic)
- `Sources/StartPlan.swift`: starting Skydive and choosing ChatGPT's Skydive button (pure logic)
- `Sources/Indicator.swift`: menu-bar state glyphs and their spoken labels
- `Sources/SkydiveLauncher.swift`: launching apps, shortcut, Accessibility lookup and press
- `Tests/main.swift`: tests for the pure logic and the indicator symbols
- `Icon/make-icon.swift`: icon source
- `Info.plist`, `build.sh`
