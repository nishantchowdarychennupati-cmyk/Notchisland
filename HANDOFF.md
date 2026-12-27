# NotchIsland: briefing for the next AI (or developer)

**How to use this, for the owner:** paste this whole file into the other AI first. Then give it the source: upload `NotchIsland-10.4-source.zip`, or, if it can't open a zip, the text files for the part you want changed (the table at the end says which). Then say what you want, for example: *"Here is how 10.4 behaves on my Mac: … Fix that first."*

---

You are taking over a finished, working codebase. Read this before changing anything.

## 1. The app and what the owner wants

NotchIsland is a Dynamic-Island-style app for Macs with a notch (built around a 15" MacBook Air; other Macs and displays get a virtual notch). It sits over the notch, opens with spring animations, shows live activities (music, timers, calls, downloads, Claude Code…) and holds about 20 tabs called modules. It also has a full-screen "desk display", a lock-screen player, paper over the screen, and a browser extension for web players.

- Swift 5 mode, SwiftUI plus AppKit, macOS 14 or later, Apple silicon and Intel. No Xcode project: Swift Package Manager, `build.sh`, one dependency (SkyLightWindow), and a small Objective-C helper in `ThirdParty/`.
- 147 Swift files, about 41,600 lines. Bundle id `local.notchisland.app`. Menu-bar app without a Dock icon.

The owner's standing wishes, in order: **no glitches; very smooth animations; everything works, permissions above all; more useful features; a DMG they can download.** They can't lend their Mac for tests, and GitHub Actions refuses to run for them (billing), so builds have to happen somewhere else. Section 6 shows how.

## 2. Where things stand

- Version **10.4 (build 46)**, branch **`release104`** of the owner's private GitHub repository. `main` is still at 10.2.
- **Do not push to `main` unless the owner wants a public release.** The workflow there publishes a release, and the app's own updater offers it to everyone who has it installed.
- It compiles with 0 errors and 0 warnings. 252 logic checks pass (`Tests/logic/run.sh`). The DMG's signature is complete, and it needs nothing newer than macOS 14.
- **10.4 was built on Linux and has never run on a Mac.** Its animations, buttons and permission flows haven't been seen by anyone. That is the first thing to find out (section 7).

## 3. How it's put together

| What | Where |
|---|---|
| Start-up, menus, global shortcuts, windows | `App/NotchIslandApp.swift` |
| The panel over the notch: pointer, gestures, when to open and close, clicks passing through | `App/IslandWindowController.swift` (`evaluate()` decides) |
| The state of everything: open or closed, tab, alerts, live activities, sizes, and the wiring between services | `Model/IslandModel.swift` |
| Every setting | `Model/Preferences.swift` |
| How the island is drawn and moves | `Views/IslandView.swift` (closed, background, album art in flight), `Views/ExpandedView.swift` (open: header and tabs), `Views/Components.swift`, `Views/Motion.swift` |
| Modules | `Views/Tabs/*` |
| Everything that talks to macOS or the internet | `Services/*` |
| Desk display, breaks, jobs, record rooms, paper | `Desk/*` |
| Settings window | `Settings/*` |

**Opening.** The pointer nears the notch → `prime()` builds the open view out of sight → `open()` flips `isOpen` → springs run. Closing keeps the view for 0.8 s.
**Alerts** are a `Peek`. `showPeek(_:for:)` shows one; `isCard` ones drop down as a card (`Views/AlertCard.swift`), the others sit beside the notch. For an alert with its own words and buttons use `notify(Notice(…), for:) { pressedIndex in … }`. No new `Peek` case is needed.
**Live activities** are `CompactContent`; `activities` sorts them, `bubbles` shows the second one.
**Music.** `MediaController` merges Music and Spotify (AppleScript), the browser extension, and everything else through MediaRemote (`SystemNowPlaying`, via `/usr/bin/perl` and the helper, because Apple closed the direct way). macOS reports only one player at a time; `players`, `other`, `show(_:)`, `playOnly(_:)` and `pauseAll()` handle several.
**Permissions.** Always go through `PermissionCenter.shared.ask(.accessibility)` and the like, never straight to Apple's functions. macOS ties permissions to the app's signature, and this app is signed ad hoc, so every new build has to be allowed again. `PermissionRepair` clears stale entries.
**Claude Code.** `AgentMonitor` gets hook events over a local server (`BrowserBridge`, 127.0.0.1:52741). `AgentQuestions` holds a permission question open until the owner answers.

## 4. Rules that keep it smooth

1. Nothing slow on the main thread, least of all while the island opens: read files, icons and AppleScript in the background, publish on main.
2. Publish only when something changed (`if x != new { x = new }`). Each change redraws the island.
3. Never insert a view while the island opens: it appears at its final size, ahead of the spring. Keep it in place and change its opacity.
4. Use `islandSpring`, `islandCloseSpring` and `islandSpreadSpring` for the island itself; they follow the owner's chosen style and Reduce Motion.
5. Anything that moves all the time belongs in Core Animation, not in SwiftUI (see `LayerBars`, `GlidingBar`, `SweepLine`).
6. No chains of `asyncAfter` for motion: a second event cuts the first one short. Use springs or keyframes.
7. No polling. Use macOS's notifications, and give every timer a tolerance.

**Style.** Comments are short, in plain British English, and say *why*. A new setting is one `@Published var x: T = d { didSet { save(x, "x") } }` plus one line in `load()`; personal data also goes into `personalKeys`. A missing SF Symbol draws nothing, so use `Symbol.first("new.name", "old.name")` when unsure. Shortcuts are registered in `registerHotKeys()`. A new module is a case in `IslandTab` and in `ModuleContent`. When the version changes, change `Info.plist`, `WhatsNewView.version`, `README.md`, `RELEASE_NOTES.md` and the User-Agent in `LyricsService`.

## 5. What 10.4 added and fixed

New, with the file to look in:
- **Two players at once**: `MediaController`, `PlayerSwitcher` in `NowPlayingView`
- **Type to the island**, ⌃⌥K: `App/TypeBar.swift`, `Assistant.understand(typed:)`, `Assistant.preview(of:typed:)`. Also the ＋ buttons in Agenda and Notes
- **Pin a part of the screen**, ⌃⌥⇧S: `App/PinBoard.swift`
- **QR codes from the screen**, ⌃⌥T: `ScreenCaptureService.readCode`, `ScannedCode` in `TextTools`
- **Windows with ⌃⌥ and the arrow keys**: `WindowSnapper.press(_:)`
- **Answer Claude Code from the notch**, off by default: `Services/AgentQuestions.swift`, switch in Settings → Code & AI
- **Pause when headphones disconnect** (`SystemAudio.onHeadphonesGone`), **charged alert** (`checkCharged`), **daily app limits** (`ScreenTimeTracker.checkLimit`), **make a PDF** (`DropAction.combine`), **speed test** (`SpeedTest`)
- **Several timers, better lyrics, a Permissions page**

Motion: cards cascade in when the island really opens (`StaggerIn` and `\.islandIsOpen`); the song's progress glides (`GlidingBar`); the alert glow and wobble use keyframes (`IslandView`); alerts can be flicked away (`flickAway`); the window-layout strip drops out of the notch (`SnapOverlay`).

About 40 faults were fixed; `RELEASE_NOTES.md` lists the main ones and the commit messages the rest. One matters for building: 10.3 was marked as made for macOS 14, which put it in macOS's compatibility mode (no Liquid Glass, older behaviour). `build.sh` now corrects that mark.

## 6. Building and testing

- **On a Mac with Xcode 26 or later:** `./build.sh` makes `build/NotchIsland.app` and `build/NotchIsland.dmg`.
- **On Linux, with no Mac and no GitHub** (how 10.4 was made): `Scripts/linux-build/setup.sh` once, then `Scripts/linux-build/build.sh`. `check.sh arm64` finds mistakes in about 10 seconds; run it after every edit. Apple's licence only allows its SDK on Apple computers; that's the owner's call.
- **GitHub Actions:** `.github/workflows/build.yml` works once billing is sorted out.
- **Logic tests:** `Tests/logic/run.sh`, on Linux or a Mac, about half a minute.

You can't see the app on Linux. Say so plainly rather than claiming an animation looks right.

## 7. What's left to do

**First: try 10.4 on a Mac.** Ask the owner for these, ideally as a screen recording:

1. It opens (first time: System Settings → Privacy & Security → Open Anyway), and Settings → Permissions leads to the right switches.
2. Hover the notch: the island opens, and in Agenda, Controls or Notes the cards come in one after another.
3. Play a song: the progress bar fills smoothly, follows a drag, and jumps when you skip. Start a film as well: a bubble appears, and a click swaps the two.
4. ⌃⌥K, type `tea 4 min timer`, Return. Then `18% of 250`.
5. ⌃⌥⇧S, drag over something: it stays on top. Scroll on it, right-click it, double-click it.
6. ⌃⌥← twice, then ⌃⌥↓: the window goes to half, a third, and back.
7. Unplug or disconnect headphones while music plays: it pauses, and the notch says so.
8. Optional: switch on Settings → Code & AI → Answer Claude's questions, restart Claude Code, let it run a command while another app is in front, and press Allow.

**If something is wrong, look here first**

| What you see | Likely place | Quick way out |
|---|---|---|
| Open island, empty cards | `StaggerIn` in `Components.swift`; `islandIsOpen` in `ExpandedView` | `let shown = true` |
| Progress bar empty or stuck | `GlidingBar.BarView` in `Components.swift` | Put back `Capsule().fill(accent).frame(width: geo.size.width * clamped)` in `ScrubBar` |
| Island jumps or flickers when an alert comes | The two keyframe blocks in `IslandView` | Remove `.keyframeAnimator(… trigger: wobbles)` |
| ⌃⌥K opens the line, but typing goes elsewhere | `TypeBar.show()`: the panel must become key | `NSApp.activate()` before `makeKeyAndOrderFront` |
| Arrow keys do nothing | Accessibility isn't allowed, or another window app is running (`otherManager`) | Settings → Permissions |
| Captures say "Allow Screen Recording" again and again | `ScreenCaptureService.isAllowed` | Quit and reopen the app |
| The app won't open at all | `python3 Scripts/linux-build/sigcheck.py NotchIsland.app`; Console, filter "NotchIsland" | Build with `build.sh` on a Mac |

**Then, in this order**

1. Tune the motion after seeing it: the cascade's `0.036` s per card and `12` points, the wobble's `0.06`, the notice card's size in `cardSize`.
2. **A fixed signing certificate**, so permissions survive updates. Make a self-signed code-signing certificate once, keep the private key out of the repository, and sign every build with it (`NOTCH_SIGN_ID` in `build.sh`; `SIGN_ARGS="--p12-file … --p12-password-file …"` for `package.sh`). Test on a Mac that the app still opens before relying on it.
3. Release: merge `release104` into `main` when the owner is happy.
4. Not read closely in the last review: `DeskClocks`, `DeskPages`, `WidgetViews`, `DeskBackdrops`, `DeskWidgets`, `PaperMill`, `Intelligence`, `WelcomeView`, `OverviewPane` and most settings panes.
5. Ideas that weren't built: playback speed for podcasts and web videos (few players accept the system command; the browser extension could do it), pasting several copied things in a row, and a certificate and notarisation from Apple (99 dollars a year), which would end the "Open Anyway" step.

**Be careful with:** `~/.claude/settings.json` (only change it through `AgentMonitor.changeHooks`, which keeps a backup); the Allow button for Claude (only offered when the whole command is readable, see `AgentQuestions.fits`); links in QR codes (never opened without asking); and anything personal in logs, commits or requests to outside services.

