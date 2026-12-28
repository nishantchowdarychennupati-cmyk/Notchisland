# NotchIsland: briefing for the next AI (or developer)

**How to use this, for the owner:** paste this whole file into the other AI first. Then give it the source: upload `NotchIsland-11.0-source.zip`, or, if it can't open a zip, the text file for the part you want changed (section 9 says which). Then say what you want, for example: *"Here is how 11.0 behaves on my Mac: … Fix that first."*

---

You are taking over a finished, working codebase. Read this before changing anything.

## 1. The app and what the owner wants

NotchIsland is a Dynamic-Island-style app for Macs with a notch (built around a 15" MacBook Air; other Macs and displays get a virtual notch). It sits over the notch, opens with spring animations, shows live activities (music, timers, calls, downloads, conversions, Claude Code…) and holds twenty modules. Files dragged to the notch meet a ring of formats and come out as something else. It also has a full-screen "desk display", a lock-screen player, paper over the screen, and a browser extension for web players.

- Swift 5 mode, SwiftUI plus AppKit, macOS 14 or later, Apple silicon and Intel. No Xcode project: Swift Package Manager, `build.sh`, one package (SkyLightWindow), Google's WebP encoder in C (`ThirdParty/libwebp`, target `CWebP`), and a small Objective-C helper (`ThirdParty/mediaremote-adapter`).
- 193 Swift files, about 52,300 lines. Bundle id `local.notchisland.app`. Menu-bar app without a Dock icon.

The owner's standing wishes, in order: **no glitches; very smooth animations; every button and every permission works; nothing cluttered, a premium look; more useful features; a DMG they can download.** Nothing may run on the owner's own Mac: "run everything somewhere else". Section 6 shows how.

## 2. Where things stand

- Version **11.0 (build 48)**, branch **`release11`** of the owner's GitHub repository, which is public. `main` is still at 10.2.
- **Do not push to `main` or push a tag unless the owner wants a public release.** The workflow there publishes one, and the app's own updater offers it to everyone who has it installed.
- 11.0 (build 48) is finished and delivered as a DMG. It was built on Linux (`Scripts/linux-build`); Apple's own tools build the same source (GitHub's `build.yml`, Xcode 26.3, last tried a few small changes before the end). **Tried on GitHub's Macs (macOS 26, much of it on 15 too):** the finished DMG installed over 10.4 while music plays, welcome and What's New, all twenty modules, the ring under a real drag, 972 controls pressed one by one (286 in the island, 686 in the settings) without a crash, menus, sliders and baskets with the real mouse, light and dark mode, 211 of 219 conversions (the other eight are refusals that are right, such as "It's JPG already"), and the island opening at 50 to 60 frames a second. Pasting in order was right in nine of ten rounds; the miss was the first paste into an app that had just started and took longer than the next ⌘V. **Not tried, because those Macs are virtual:** a real notch, camera, speakers, microphone, trackpad, Bluetooth, battery, the lock screen, live dictation; the BetterDisplay link only with an imitated message. **On a virtual Intel Mac** it runs too, but Apple's own drawing code aborts there now and then (RenderBox, Metal: "Target device architecture is nil"), because that machine has no real graphics chip; none of our code is in those crash reports, and 10.4 fails there the same way. On GitHub, the branches `look*`, `press*`, `probe*`, `zoo*`, `clicks` and `intel` only hold test material and can be deleted.

## 3. How it's put together

| What | Where |
|---|---|
| Start-up, menus, global shortcuts, windows, `notchisland://` links | `App/NotchIslandApp.swift` |
| The panel over the notch: pointer, gestures, when to open and close, clicks passing through | `App/IslandWindowController.swift` (`evaluate()` decides) |
| The state of everything: open or closed, tab, alerts, live activities, sizes, and the wiring between services | `Model/IslandModel.swift` |
| Every setting | `Model/Preferences.swift` |
| How the island is drawn and moves | `Views/IslandView.swift` (closed, background, album art in flight), `Views/ExpandedView.swift` (open: header, row of modules, the page of all modules), `Views/Components.swift`, `Views/Motion.swift` |
| Modules | `Views/Tabs/*` |
| The ring | `Model/RingModel.swift` (what's on offer), `Views/ConvertRing.swift` (how it looks), `DropZones` in `ShelfView.swift` (dragging), `Views/Tabs/ConvertView.swift` (clicking) |
| The converter | `Convert/*`; section 4 |
| Everything that talks to macOS or the internet | `Services/*` |
| Desk display, breaks, jobs, record rooms, paper | `Desk/*` |
| Settings window | `Settings/*`; the sidebar's subjects are `Subject` in `SettingsView.swift` |
| Welcome and What's New | `Views/WelcomeView.swift`, `WhatsNewView.swift`, and the notch at their top, `NotchStage.swift` |

**Opening.** The pointer nears the notch → `prime()` builds the open view out of sight → `open()` flips `isOpen` → springs run. Closing keeps the view for 0.8 s.
**The row of modules** is `model.rowTabs`: the ones you keep (`prefs.enabledTabs`), plus the one that's open if it isn't among them. ⋯ sets `showsAllModules`.
**Alerts** are a `Peek`. `showPeek(_:for:)` shows one; `isCard` ones drop down as a card (`Views/AlertCard.swift`), the others sit beside the notch. For an alert with its own words, buttons or files use `notify(Notice(…), for:) { pressedIndex in … }`. No new `Peek` case is needed.
**Live activities** are `CompactContent`; `activities` sorts them, `bubbles` shows the second one.
**Music.** `MediaController` merges Music and Spotify (AppleScript), the browser extension, and everything else through MediaRemote (`SystemNowPlaying`, via `/usr/bin/perl` and the helper, because Apple closed the direct way). macOS reports only one player at a time; `players`, `other`, `show(_:)`, `playOnly(_:)` and `pauseAll()` handle several.
**Permissions.** Always go through `PermissionCenter.shared.ask(.accessibility)` and the like, never straight to Apple's functions, and never ask before the person uses what needs it. macOS ties permissions to the app's signature, and this app is signed ad hoc, so every new build has to be allowed again. `PermissionRepair` clears stale entries.
**Claude Code.** `AgentMonitor` gets hook events over a local server (`BrowserBridge`, 127.0.0.1:52741). `AgentQuestions` holds a permission question open until the owner answers.

## 4. The converter

`Recipe` is one thing that can be made of files; `Recipe.all` lists them, `Ring.first` and `Ring.inner` arrange them, and `Converter.cook` makes them. `Converter.shared.make(recipe, of: files)` does it all: a place beside the original with a name that's free, progress, cancelling, undo (into the Trash). To add a format: one line in `Recipe.all`, one in `cook`, one in a ring.

- **Pictures:** ImageIO and Core Image; WebP through `CWebP`; ICO, QOI, PPM, Radiance by hand (`RarePictures`). AVIF only from macOS 26.
- **Documents:** everything becomes a `Prose` (headings, paragraphs, lists, tables, code) and is written from there. Word, PowerPoint and Excel files go to PDF through Quick Look's own web page of them (`qlmanage -p -o`) and WebKit (`PagePrinter`), with LibreOffice first where it's installed. `OfficePage` puts back what Quick Look leaves out: the file's standard font, stand-ins for missing fonts, the width of columns.
- **Data:** `Tree` (JSON, YAML, TOML, XML) and `DataTable` (CSV, Excel, SQL…), both keep the order and never round a number.
- **Sound and film:** AVFoundation and `afconvert`; MP3 by our own encoder (`MP3Encoder`, after ISO 11172-3); MKV, WebM, AVI, FLV, OGG, Opus and WMA with ffmpeg if it's there.
- **Speech:** `SpeechTranscriber` on macOS 26, `SFSpeechRecognizer` in pieces of 50 seconds before that. It begins anew after every pause and forgets what came before, so `Stretches` keeps each part (dictation uses it too). It only works with Dictation switched on in System Settings → Keyboard, and says so.
- **Archives:** `tar` (it knows 7z, xz, zst and RAR), and `LockedZip` for ZIP passwords.
- **From the command line:** `NotchIsland convert <recipe> <files>`, `NotchIsland convert list`. That is how all of it is tested on a real Mac.

## 5. Rules that keep it smooth

1. Nothing slow on the main thread, least of all while the island opens: read files, icons and AppleScript in the background, publish on main.
2. Publish only when something changed (`if x != new { x = new }`). Each change redraws the island.
3. Never insert a view while the island opens: it appears at its final size, ahead of the spring. Keep it in place and change its opacity.
4. Use `islandSpring`, `islandCloseSpring` and `islandSpreadSpring` for the island itself; they follow the owner's chosen style and Reduce Motion.
5. Anything that moves all the time belongs in Core Animation, not in SwiftUI (see `LayerBars`, `GlidingBar`, `SweepLine`, `CardLight`).
6. No chains of `asyncAfter` for motion: a second event cuts the first one short. Use springs or keyframes.
7. No polling. Use macOS's notifications, and give every timer a tolerance.

8. **Menus, lists and sliders in the island** are `MenuButton`, `ChoiceButton` and `IslandSlider`. SwiftUI's own work with the mouse, but they come up white in light mode, and menus with `.menuStyle(.button)` stay shut for VoiceOver there. A `TextField` can't work in the island, because it never takes the keyboard: typing goes through `TypeBar`. Try new controls with a real click (part `clicks` of `Scripts/mac-tests/tour.py`), and make sure the test lets go of ⌘ first: while ⌘ is held, the island lets clicks through to what's underneath.

**Style.** Comments are short, in plain British English, and say *why*. A new setting is one `@Published var x: T = d { didSet { save(x, "x") } }` plus one line in `load()`; personal data also goes into `personalKeys`. A missing SF Symbol draws nothing, so use `Symbol.first("new.name", "old.name")` when unsure. A button that is only a picture gets `.hint("What it does")`, which also names it for VoiceOver. An empty module says what belongs there and offers the button that gets you there (`EmptyHint`). Shortcuts are registered in `registerHotKeys()`. A new module is a case in `IslandTab` and in `ModuleContent`. When the version changes, change `Info.plist`, `WhatsNewView.version`, `RELEASE_NOTES.md` and the User-Agent in `LyricsService`.

## 6. Building and testing

- **On a Mac with Xcode 26 or later:** `./build.sh` makes `build/NotchIsland.app` and `build/NotchIsland.dmg`.
- **On Linux, without a Mac** (how 10.4 and 11.0 were made): `Scripts/linux-build/setup.sh` once, then `Scripts/linux-build/build.sh`. After every edit `check.sh arm64` (10 to 20 seconds), and `sil.sh File.swift` for mistakes the first one can't see. `trial.sh out.dmg` builds one for trying things out in about two minutes. `slow.sh` lists long expressions: Apple's own compiler is older than the one here and gives up on them, so keep sums of texts and numbers short, or give the parts a type. Apple's licence only allows its SDK on Apple computers; that's the owner's call.
- **Logic tests:** `Tests/logic/run.sh`, on Linux or a Mac, about a quarter of a minute, 317 checks.
- **On a real Mac, free of charge:** `Scripts/mac-tests/` holds what was used. GitHub gives public repositories Macs with macOS 15 and 26. Its README explains how to push a temporary branch and get pictures back: a tour of every window, the ring under a real drag, a film of the island opening with its frame rate, every conversion, and a tool that presses every button and reports the ones that do nothing. Set `pretendNotch` (see below) and it looks like a MacBook.
- `defaults write local.notchisland.app pretendNotch 190x34` gives any screen a notch, for pictures and tests.

## 7. What 11.0 added

New, with the file to look in:
- **The ring and the converter** (inspired by [flipfile](https://github.com/wcksnrdn/flipfile), MIT): sections 3 and 4
- **Photo editor** `App/PhotoEditor.swift`, **page arranger** `App/PageArranger.swift`, **summaries** `App/SummaryWindow.swift`, **PDF translation** `Convert/PDFTranslator.swift`
- **Your own ring**: `Settings/ConvertPane.swift` (`RingWorkshop`), kept in `prefs.ringLayout`
- **Fewer things at once**: ten modules in the row and ⋯ for all (`AllModules` in `ExpandedView.swift`); Controls, Capture and Camera rebuilt with named buttons (`ControlFace`); settings by subject (`Subject` in `SettingsView.swift`), `SettingsDoor` opens a page from anywhere
- **Paste in order**: `Services/PasteQueue.swift`, `Model/PasteOrder.swift`, `pickBar` in `ClipboardView.swift`
- **Apple's Notes and BetterDisplay**: `Services/Neighbours.swift`
- **The day when nothing plays**: `DayGlance` in `NowPlayingView.swift`; a title that stays: `closedTitle` in `IslandModel`
- **Welcome and What's New** with a living notch: `Views/NotchStage.swift`
- **A light that follows the pointer**: `CardLight` in `Components.swift`

`RELEASE_NOTES.md` lists what was fixed, and the commit messages the rest.

## 8. What's left to do

**First: hear how 11.0 behaves on the owner's own Mac.** The test Macs are virtual: no notch, no camera, no speakers, no trackpad, no Bluetooth, no battery. Ask for these, ideally as a screen recording:

1. It opens (first time: System Settings → Privacy & Security → Open Anyway), and Settings → Permissions leads to the right switches.
2. Hover the notch: the island opens without a stutter, and the cards come in one after another.
3. Drag a photo to the notch, let go on JPG, then on Smaller, then in the middle. Hold ⌥ while dragging.
4. Play a song, then a film as well: a bubble appears, and a click swaps the two.
5. Open Camera from ⋯ and press Adjust. (This page has only been seen without a picture.)
6. Turn the volume with the keys; connect AirPods; plug the charger in.
7. Lock the screen while music plays.

**If something is wrong, look here first**

| What you see | Likely place | Quick way out |
|---|---|---|
| Open island, empty cards | `StaggerIn` in `Components.swift`; `islandIsOpen` in `ExpandedView` | `let shown = true` |
| The ring doesn't open for dragged files | `evaluate()` in `IslandWindowController` (`draggingToShelf`), `DropZones` in `ShelfView` | Settings → Files & Convert, both switches at the top |
| A slice does nothing | `NotchIsland convert <recipe> <file>` in Terminal says why | |
| The result card doesn't come | `converted(_:)` in `ConvertDesk.swift`, `Notice.files` | |
| Light on the cards in the wrong place | `CardLight` in `Components.swift` | Remove `.overlay(CardLight(…))` |
| Progress bar empty or stuck | `GlidingBar.BarView` in `Components.swift` | |
| A transcript or dictation misses its beginning | `Stretches.swift`; `SpeechWriter`, `DictationService` | |
| ⌘V pastes the wrong one of several | `PasteQueue`: it hears ⌘V before the app does (an event tap, which needs Accessibility) and puts the next one on the clipboard first; `PasteOrder` decides which | Copy something else: that ends it |
| Arrow keys do nothing | Accessibility isn't allowed, or another window app is running (`otherManager`) | Settings → Permissions |
| Captures say "Allow Screen Recording" again and again | `ScreenCaptureService.isAllowed` | Quit and reopen the app |
| The app won't open at all | `python3 Scripts/linux-build/sigcheck.py NotchIsland.app`; Console, filter "NotchIsland" | Build with `build.sh` on a Mac |

**Then, in this order**

1. **A fixed signing certificate**, so permissions survive updates. Make a self-signed code-signing certificate once, keep the private key out of the repository, and sign every build with it (`NOTCH_SIGN_ID` in `build.sh`; `SIGN_ARGS="--p12-file … --p12-password-file …"` for `package.sh`). Test on a Mac that the app still opens before relying on it. Apple's own (99 dollars a year) would also end the "Open Anyway" step.
2. **Release:** merge `release11` into `main` when the owner is happy.
3. **From flipfile, not in here:** colouring black-and-white photos and its own models for faces and text (they need learned models of tens of megabytes; ours enlarges with Apple's), 7Z passwords (ZIP has AES-256), writing JPEG XL (nothing on a Mac does it).
4. **What people ask notch apps for most that is still missing here:** receiving files from Android phones. [NearDrop](https://github.com/grishka/NearDrop) (Swift; check its licence first) shows how Quick Share works. Playback speed for podcasts: the system command only takes whole numbers, the browser extension could do it for web players.

**Be careful with:** `~/.claude/settings.json` (only change it through `AgentMonitor.changeHooks`, which keeps a backup); the Allow button for Claude (only offered when the whole command is readable, see `AgentQuestions.fits`); links in QR codes and files named in `notchisland://` links (never opened or converted without asking); a page that names files outside its own folder (`DocumentTools.prose` ignores them); links in archives that lead outside (`ArchiveTools` removes them); and anything personal in logs, commits or requests to outside services.

## 9. Which file holds what

The source also comes as text files, one for each part:

| File | What's in it | Lines |
|---|---|---|
| `01-core.txt` | Start-up, windows, the panel over the notch, permissions, the state of it all, every setting | 8,215 |
| `02-island-views.txt` | How the island, its alerts, the ring and the welcome look and move | 6,411 |
| `03-modules.txt` | The twenty modules | 5,648 |
| `04-model.txt` | Timers, words and sums, notes, the ring's state, conversions as the island sees them | 2,261 |
| `05-services.txt` | Music, calendar, clipboard, capture, sound, system, everything that talks to macOS or the internet | 10,949 |
| `06-converter.txt` | Formats, pictures, PDFs, documents, films, MP3, speech, archives, fonts | 8,178 |
| `07-settings.txt` | The settings window | 3,807 |
| `08-desk.txt` | Desk display, widgets, record rooms, paper, breaks, jobs | 6,880 |
| `09-building-and-tests.txt` | Package, Info.plist, build scripts, tests | 937 |
