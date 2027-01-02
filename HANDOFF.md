# NotchIsland: briefing for the next AI (or developer)

**How to use this, for the owner:** paste this whole file into the other AI first. Then give it the source: the branch `release13` of the repository on GitHub (Code → Download ZIP), or, if it can't open a zip, the files for the part you want changed (section 9 says which). Then say what you want, for example: *"Here is how 12.1 behaves on my Mac: … Fix that first."* If it is going to build the app, it also needs the **signing key** (section 6), which isn't on GitHub.

---

You are taking over a finished, working codebase. Read this before changing anything.

## 1. The app and what the owner wants

NotchIsland is a Dynamic-Island-style app for Macs with a notch (built around a 15" MacBook Air; other Macs and displays get a virtual notch). It sits over the notch, opens with spring animations, shows live activities (music, timers, calls, downloads, conversions, Claude Code…) and holds 28 modules. Files dragged to the notch meet a ring of formats and come out as something else. Search (⌃⌥K) grows out of the notch and finds apps, files, settings, sums and more. It also has a full-screen "desk display", a lock-screen player, paper over the screen, and a browser extension for web players.

- Swift 5 mode, SwiftUI plus AppKit, macOS 14 or later, Apple silicon and Intel. No Xcode project: Swift Package Manager, `build.sh`, one package (SkyLightWindow), Google's WebP encoder in C (`ThirdParty/libwebp`, target `CWebP`), and a small Objective-C helper (`ThirdParty/mediaremote-adapter`).
- 263 Swift files, about 69,200 lines. Bundle id `local.notchisland.app`. Menu-bar app without a Dock icon.

The owner's standing wishes, in order: **no glitches; very smooth animations; every button and every permission works; nothing cluttered, a premium look; more useful features; a DMG they can download.** Nothing may run on the owner's own Mac: "run everything somewhere else". Section 6 shows how.

## 2. Where things stand

- Version **13.0 (build 76)**, branch **`release13`** of the owner's GitHub repository, which is public. `main` is still at 10.2.
- **Do not push to `main` or push a tag unless the owner wants a public release.** The workflow there publishes one, and the app's own updater offers it to everyone who has it installed.
- 13.0 (build 76) is finished and delivered as a DMG (branch `download`, with `latest.json` beside it). It was built on Linux (`Scripts/linux-build`) and signed with the project's own certificate. **Tried on GitHub's Macs (macOS 15, 26 and 27.0.1), with the real pointer and keys:** the seven new modules and their pages at 460, 600, 820 and 1160 points; every tool of the Tools module opened and closed once; text shortcuts typed into TextEdit (not on 27, where the test may not read TextEdit); Caps Lock as Hyper key, and that it's given back when the app quits or is ended; a lamp and a scene switched in a stand-in for Home Assistant; habits and hours; a workspace that puts windows in their places; that card numbers stay out of the clipboard history and a new password leaves the clipboard after 30 seconds; drives ejected, also just after they were plugged in; duplicates and checksums compared with the truth; the floating window while the original changes; that the page for phones turns away whoever doesn't have its secret address; and how long the main thread takes while pages change. **Not tried, for want of the thing itself:** a real Hue bridge or Home Assistant, external monitors over DDC, a VPN, your own cloud storage and the public one for share links, Touch ID, a phone, Apple Intelligence, captions and meeting notes with real speech (Dictation is off on those Macs), the equaliser with real speakers, push to talk in a real call, Mail with real accounts. **Nor, because those Macs are virtual:** a real notch, camera, speakers, microphone, trackpad, Bluetooth, battery, the lock screen, Spotify, and how smooth it is on a real graphics chip. **macOS 27.2 and 27.3** can't be tried there either: how the menu bar and the new permission list work in them comes from Apple's release notes and from what other developers found. On GitHub, the branches `look*`, `probe*`, `zoo*`, `seven*`, `press*`, `clicks` and `intel` only hold test material and can be deleted; `download` holds the DMG.

## 3. How it's put together

| What | Where |
|---|---|
| Start-up, menus, global shortcuts, windows, `notchisland://` links | `App/NotchIslandApp.swift` |
| The panel over the notch: pointer, gestures, when to open and close, clicks passing through | `App/IslandWindowController.swift` (`evaluate()` decides) |
| The state of everything: open or closed, tab, alerts, live activities, sizes, and the wiring between services | `Model/IslandModel.swift` |
| Every setting | `Model/Preferences.swift` |
| How the island is drawn and moves | `Views/IslandView.swift` (closed, background, album art in flight), `Views/ExpandedView.swift` (open: header, row of modules, the page of all modules), `Views/Components.swift`, `Views/Motion.swift` |
| Modules | `Views/Tabs/*`; `Views/PageDeck.swift` holds the page you see, the one you came from and the one you point at |
| Search | `App/SearchPanel.swift` (window, keys, looks), `Services/SearchIndex.swift` (what it finds, and in which order), `Model/SearchThinking.swift` (what it has learned, money, emoji) |
| Apps and hidden menu bar icons | `Views/Tabs/AppsView.swift` (with `AppShelf`), `Services/MenuBarReader.swift`. Since macOS 27 one program (`MenuBarAgent`) draws all the icons, and since 27.2 the apps no longer say which are theirs, so `DrawnBar` in there reads its window |
| Permissions: state, questions, and the guide | `App/PermissionCenter.swift` (`ask`, `lead`; `withPlayer` starts Music or Spotify out of sight, because macOS only asks about a player that's running), `App/PermissionGuide.swift` (stands beside macOS's question, then beside System Settings), `App/PermissionRepair.swift` (entries of earlier builds), `Settings/PermissionsPane.swift` |
| Commands, windows and tabs of other apps in Search | `Services/AppReach.swift` (reads them through Accessibility while Search is open), `Model/MenuKeys.swift` (how shortcuts and names are written) |
| Uninstalling, and what an app leaves behind | `Model/Leftovers.swift` (which files are its own; no macOS in it, so it's tested on Linux), `Services/Uninstaller.swift`, `Services/Trash.swift`, `Views/Tabs/UninstallView.swift` (with the page of open apps) |
| Installing from a disk image, and the app's own updates | `Model/InstallRules.swift` (which app, which version, whose), `Services/Installer.swift`, `Services/Updater.swift`, `Model/AppDesk.swift` (what the cards say) |
| Hold ⌘Q | `Model/HeldKey.swift`, `Services/HoldToQuit.swift`, `QuitBadge` in the views |
| Drawing on pictures | `Convert/Marks.swift` (what's drawn, and what a press takes hold of), `App/MarkPainter.swift` (draws it, the same way on the screen and in the file), `App/MarkBoard.swift` (pointer, keys, text, tools), all inside `App/PhotoEditor.swift` |
| **The tools of 13** | `Tools/ToolList.swift` is the catalogue: one entry there, and the tool is in the Tools module and in Search. `Tools/Toolbox.swift` holds the settings of all of them (`ToolSettings`, one value, saved as a whole), starts and stops those that stay on (`follow()`), lets go of keys and sound when the app ends (`end()`), and has the helpers `say`, `card`, `run`. Windows of tools: `ToolWindow.show` (`TextWindows.swift`) |
| What each tool does | `ScreenPictures` (ruler, long screenshots, floating windows), `ScreenHelpers` (dimmer, fonts, camera bubble, microphone lock, log, veil), `KeyTools` (text shortcuts, Hyper key, push to talk, keys shown, cheat sheet), `TextWindows`, `FileDesks`, `FilmTools`, `SpeechTools` (captions, meetings), `SoundTools` (equaliser, pet), `MacTools` (drives, resolutions, DDC, DNS, VPN, Wi-Fi), `PhoneDrop` (a small web server, only while its window is open), `Passwords`, `Workspaces`, `FolderRules`, `DailyDesks` (news, home, hours, Mail) |
| What they think with | `Model/` `OneTimeCodes`, `Passphrases`, `SecretText`, `TextSense`, `RenameRules`, `SnippetBook`, `FeedParser`, `Seams`, `Contrast`, `Equaliser`, `HoursLog`, `CloudPlace`, `MeetingNotes`, `ZoomPath`: no macOS in them, tested on Linux (`Tests/logic/run.sh tools`) |
| Their modules and settings | `Views/Tabs/ToolModules.swift`, `EqualiserPage` in `SystemView.swift`, `Settings/ToolPanes.swift` |
| How big everything is | `Model/IslandSize.swift` |
| The ring | `Model/RingModel.swift` (what's on offer), `Views/ConvertRing.swift` (how it looks), `DropZones` in `ShelfView.swift` (dragging), `Views/Tabs/ConvertView.swift` (clicking) |
| The converter | `Convert/*`; section 4 |
| Everything that talks to macOS or the internet | `Services/*` |
| Desk display, breaks, jobs, record rooms, paper | `Desk/*` |
| Settings window | `Settings/*`; the sidebar's subjects are `Subject` in `SettingsView.swift` |
| Welcome and What's New | `Views/WelcomeView.swift`, `WhatsNewView.swift`, and the notch at their top, `NotchStage.swift` |

**Opening.** The pointer nears the notch → `prime()` builds the open view out of sight → `open()` flips `isOpen` → springs run. Closing keeps the view for 0.8 s.
**Tab and page.** `model.tab` is the icon you're on, `model.page` the module that is shown, sized and served with data. They differ while you run along the row: icons passed quickly only move the marker, and the page comes once you rest (`turnPage()`). Before 11.3 every module passed was built and started, the camera too, and the app froze. Don't give `page`'s work back to `tab`.
**What a module reads** starts in `wireServices`, 0.45 seconds after the island opens or the page changes, so it never costs a frame of the movement.
**Sizes.** Every module is drawn for one size (`IslandSize.needs`) and then grown or shrunk as a whole, so nothing is cut off in a small island and nothing looks lost in a big one. Try new pages at 560×110 and at 1250×260.
**Search** is a panel of its own over the notch that starts as a copy of the closed island and grows. It can take the keyboard, the island can't; `letGoOfKeys()` hands it back the moment Search closes. Anything new it should find is a `Find`; a new command is one line in `commands`, other words for it go into `extraWords`.
**The row of modules** is `model.rowTabs`: the ones you keep (`prefs.enabledTabs`), plus the one that's open if it isn't among them. ⋯ sets `showsAllModules`.
**Alerts** are a `Peek`. `showPeek(_:for:)` shows one; `isCard` ones drop down as a card (`Views/AlertCard.swift`), the others sit beside the notch. For an alert with its own words, buttons or files use `notify(Notice(…), for:) { pressedIndex in … }`. No new `Peek` case is needed.
**Live activities** are `CompactContent`; `activities` sorts them, `bubbles` shows the second one.
**Music.** `MediaController` merges Music and Spotify (AppleScript), the browser extension, and everything else through MediaRemote (`SystemNowPlaying`, via `/usr/bin/perl` and the helper, because Apple closed the direct way). macOS reports only one player at a time; `players`, `other`, `show(_:)`, `playOnly(_:)` and `pauseAll()` handle several.
**Permissions.** Always go through `PermissionCenter.shared.ask(.accessibility)` and the like, never straight to Apple's functions, and never ask before the person uses what needs it. macOS ties permissions to the app's signature. Since 12.0 every build is signed with the same certificate, made for this app (section 6), so what the owner has allowed stays. A build signed any other way loses all of it. `PermissionRepair` clears entries left by older builds.
**Updates.** `Updater` reads `latest.json` beside the DMG, on the branch in `updateBranch` (`download`), or GitHub's latest release: `{"version","build","file","sha256","notes"}`. It only takes a version whose sum is right and whose signature meets this app's own requirement. Where to look (`updateRepository`) isn't built in, so that copies which are passed on don't carry the address: `findSource` reads it from the mark browsers leave on the disk image in Downloads (`kMDItemWhereFroms`), or you type it in Settings → General → About → Update source. Without it, nobody is asked. So: **put a new `latest.json` beside every new DMG**, with its sum.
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
4. Use `islandSpring`, `islandCloseSpring` and `islandSpreadSpring` for the island itself; they follow the owner's chosen style and Reduce Motion. Everything in it moves with one of the five springs in `Motion` (press, quick, move, page, pop). Don't add others, and nothing that wobbles: the owner and the users of similar apps complain about exactly that.
5. Anything that moves all the time belongs in Core Animation, not in SwiftUI (see `LayerBars`, `GlidingBar`, `SweepLine`, `CardLight`).
6. No chains of `asyncAfter` for motion: a second event cuts the first one short. Use springs or keyframes.
7. No polling. Use macOS's notifications, and give every timer a tolerance.
8. The camera is only ever touched on its own queue (`CameraController`), the preview layer included. Starting it can take seconds.
9. Event taps (volume keys, Paste in Order, cleaning mode) live on `TapThread`. A tap that is slow to answer holds up every key of the whole Mac. `TapThread.ask(within:)` asks the main thread something and gives up after a moment.
10. `Watchdog` notices when the main thread hangs, writes a sample to `~/Library/Logs/NotchIsland/frozen.txt` and starts the app afresh. If the owner reports a freeze, ask for that file first.
11. **Gradients are views cut to a shape** (`LinearGradient(…).clipShape(shape)`, or a plain line under a gradient mask as in `litRim`), never what a shape is filled or drawn with, wherever the shape changes its size. The processor would paint that anew, at full size, in every frame.
12. **Icons of apps and files** only through `AppIcon`, `FileThumbnail` and `ReadyIcon`. macOS 26 makes an icon when it's first drawn, a quarter of a second each, and the main thread waits for it.
13. A text field that is redrawn twice in a row waits for the window server. That's why Search's line lies over the SwiftUI view, not in it, and never moves: only the outline grows around it. (Its pale prompt is SwiftUI text underneath.)
14. **Menus, lists and sliders in the island** are `MenuButton`, `ChoiceButton` and `IslandSlider`. SwiftUI's own work with the mouse, but they come up white in light mode, and menus with `.menuStyle(.button)` stay shut for VoiceOver there. A `TextField` can't work in the island, because it never takes the keyboard: typing goes through Search (`model.search.show(for: .todo)` and the like). Try new controls with a real click (part `clicks` of `Scripts/mac-tests/tour.py`), and make sure the test lets go of ⌘ first: while ⌘ is held, the island lets clicks through to what's underneath.
15. **Whatever waits for the owner** (a menu, an alert, a file dialog) opens through `MainLoop.perform`, never from inside `DispatchQueue.main.async`: there it would hold up everything else on that queue until it's answered. From another thread: `MainLoop.ask`.
16. **The keyboard goes back.** Whoever calls `NSApp.activate` for a question ends with `Front.giveBack()` (after a question from macOS: `Front.answered()`). Windows with a title bar, links, Search and the desk display already do.
17. **An animation that belongs to a transition or to a block** (`AnyTransition.animation(_:)`, `.animation(_:) { … }`) counts for everything inside, in every frame. Never put a modifier with an `animatableData` of its own around `scaleEffect`, `opacity` or `blur` in there: they are animated a second time and arrive a second late. Give each effect its end value and let it go its own way, with a `GeometryEffect` or a `Shape` where a curve is needed (see `DropletSplit`, `PageMotion`, `CardReveal`).
18. **While macOS is asking you something, whoever only looks waits too.** `AEDeterminePermissionToAutomateTarget` waits for the answer about Music even with `askUser: false` and even if another app has asked, a script to an app macOS has yet to ask about does so as well, and the first look into the Desktop, Documents or Downloads. So: about the players only in `PermissionCenter.answers`, folders and scripts never on the main thread, and nothing a button needs in the same queue.
19. **Files and links open with `Front.open(_:)`.** `NSWorkspace.open(_:)` waits until the other app has started, just while the island is closing.
20. **Windows of its own come forward with `Front.show(_:)`, and whatever floats calls `stays()`.** When the app was active before it had a Dock icon (after a link, from Search, opened again), macOS leaves the menus of the app before it at the top. `show` lets the Dock step in for a blink, and only then brings the window (already there, it would slip behind the others for that blink); of eight ways tried on macOS 15, 26 and 27 it was the only one that worked. `stays()` keeps a panel on screen when the app is hidden: without it ⌘H in the settings takes the island away. When a window closes, `Front.rest()` gives the Dock icon and the menus up only 0.4 s later: ⌘W lights “Window” up, and if the menus went in the middle of that, macOS 15 and 26 brought them back still lit. From the island or Search, a window is only built once they have closed (`IslandModel.afterClosing`): building one takes the main thread for a moment, and the closing would stand still and then jump.
21. **Settings.** What a column of the split view shows, and what changes it without a click or a key, is kept in that column (`PageBeside`): macOS 26 draws the columns on their own, and a page that was kept around them stayed one click behind. On macOS 27 a list with a search field above it doesn't get the keyboard from a click, so `SettingsWindow` hands it the arrow keys nobody else took. A page with many drawings on it lets them wait for their `Turns`.

**Style.** Comments are short, in plain British English, and say *why*. A new setting is one `@Published var x: T = d { didSet { save(x, "x") } }` plus one line in `load()`; personal data also goes into `personalKeys`. A missing SF Symbol draws nothing, so use `Symbol.first("new.name", "old.name")` when unsure. A button that is only a picture gets `.hint("What it does")`, which also names it for VoiceOver. An empty module says what belongs there and offers the button that gets you there (`EmptyHint`). Shortcuts are registered in `registerHotKeys()`. A new module is a case in `IslandTab` and in `ModuleContent`. When the version changes, change `Info.plist`, `WhatsNewView.version`, `RELEASE_NOTES.md` and the User-Agent in `LyricsService`.
22. **The desks of 13 only look things up while you look at them** (`setVisible` from `IslandModel.desks`). Keep it so for new ones, and give their timers a tolerance.
23. **Two files never have the same name,** not even in different folders: the compiler refuses them.

## 6. Building and testing

- **On a Mac with Xcode 26 or later:** `./build.sh` makes `build/NotchIsland.app` and `build/NotchIsland.dmg`.
- **On Linux, without a Mac** (how everything since 10.4 was made): `Scripts/linux-build/setup.sh` once, then `Scripts/linux-build/build.sh`. After every edit `check.sh arm64` (10 to 20 seconds), and `sil.sh File.swift` for mistakes the first one can't see. `trial.sh out.dmg` builds one for trying things out in about two minutes. `slow.sh` lists long expressions: Apple's own compiler is older than the one here and gives up on them, so keep sums of texts and numbers short, or give the parts a type. Apple's licence only allows its SDK on Apple computers; that's the owner's call.
- **The icon:** `python3 Scripts/icon/draw.py` draws it: layers for macOS 26 and later (`Resources/AppIcon.icon`), a finished picture for 14 and 15 (`AppIcon.icns`). `Scripts/icon/compile.sh` turns the layers into `Resources/Assets.car`, on a Mac with macOS 26 and Xcode 26 (the `icons` part of the tests does it on a cloud Mac; on macOS 15 Xcode's tool crashed). macOS 26 puts every icon that doesn't have Apple's exact shape into a grey box.
- **The signing key** is `NotchIsland-signing.p12` with its password, which only the owner has. It must never get into the repository, a test branch or a log: whoever has it can make an app that macOS takes for this one, with all its permissions. `package.sh` uses it when it lies in `$NOTCH_BUILD/sign/` (with `password.txt` beside it). On a Mac: import it into the keychain and set `NOTCH_SIGN_ID="NotchIsland Self-Signed"` for `build.sh`. It doesn't replace Apple's notarization, so the first start still needs "Open Anyway".
- **Logic tests:** `Tests/logic/run.sh`, on Linux or a Mac, about a quarter of a minute, 1,507 checks.
- **On a real Mac, free of charge:** `Scripts/mac-tests/` holds what was used. GitHub gives public repositories Macs with macOS 15 and 26. Its README explains how to push a temporary branch and get pictures back: a tour of every window, the ring under a real drag, a film of the island opening with its frame rate, every conversion, and a tool that presses every button and reports the ones that do nothing. Set `pretendNotch` (see below) and it looks like a MacBook.
- For pictures and tests, `defaults write local.notchisland.app …`: `pretendNotch 190x34` gives any screen a notch, `pretendCamera -bool YES` a camera picture, `pretendBattery -bool YES` a battery, and `pretendFreeze -bool YES` hangs the app to try the guard.

## 7. What came since 10.4

**13.0**
- **Seven modules** (Tools, Workspaces, Mail, Passwords, News & Markets, Home, Habits & Hours), **more than thirty tools**, **an equaliser**, **captions and meeting notes**, **text shortcuts**, **a Hyper key**, **seven sounds to mix** (`FocusSounds` in `Services/Sounds.swift`) and **playlists** (`Services/Playlists.swift`). Section 3 says where each lives.
- What the owner asked for and macOS doesn't let an app do (so don't try again): hold back macOS's own banners, get through a Focus, limit charging or set fans without a helper that runs as root, reach Apple's Home or Hide My Email or ShazamKit without Apple's own permission, make other apps' windows see-through or keep them on top (a live copy floats instead), pictures of other Spaces, block an app's traffic, switch the camera off for everyone

**12.1**
- **Search reaches into other apps**, **Mark Up**, **uninstalling**, **installing from disk images**, **open apps**, **hold ⌘Q** and **updates in one click** (section 3 says where each lives)

**12.0**
- **Search** out of the notch, and **Apps** with the menu bar icons the notch hides (section 3)
- **Battery** page: `Services/BatteryMonitor.swift`, `Views/Tabs/SystemView.swift`
- **One set of springs** (`Views/Motion.swift`), the page is built while the pointer is on its way (`isNear`), and the black swells where the pointer is behind the camera (`PointerSwell`)
- **Files in hand:** rest on an icon in the row and its page opens (`spring(at:)` in `IslandWindowController.swift`; `SpringLoadedRow` in `ExpandedView.swift` for files dragged out of the island)
- **One signature** for all builds, one question for "may I use other apps?" (`OtherApps` in `App/PermissionCenter.swift`), and a guide that leads from macOS's question to the right switch (`App/PermissionGuide.swift`)

**11.1 to 11.3**
- Any size, and every module fits it; the camera with everything on one page and its own size; pages that lie side by side; the fix for the freeze, `TapThread` and `Watchdog`

**11.0**
- **The ring and the converter** (inspired by [flipfile](https://github.com/wcksnrdn/flipfile), MIT): sections 3 and 4
- **Photo editor** `App/PhotoEditor.swift`, **page arranger** `App/PageArranger.swift`, **summaries** `App/SummaryWindow.swift`, **PDF translation** `Convert/PDFTranslator.swift`
- **Your own ring**: `Settings/ConvertPane.swift` (`RingWorkshop`), kept in `prefs.ringLayout`
- **Fewer things at once**: ⋯ for all modules (`AllModules` in `ExpandedView.swift`); settings by subject (`Subject` in `SettingsView.swift`), `SettingsDoor` opens a page from anywhere
- **Paste in order**: `Services/PasteQueue.swift`, `Model/PasteOrder.swift`, `pickBar` in `ClipboardView.swift`
- **Apple's Notes and BetterDisplay**: `Services/Neighbours.swift`
- **The day when nothing plays**: `DayGlance` in `NowPlayingView.swift`; a title that stays: `closedTitle` in `IslandModel`
- **Welcome and What's New** with a living notch: `Views/NotchStage.swift`

`RELEASE_NOTES.md` lists what was fixed, and the commit messages the rest.

## 8. What's left to do

**First: hear how 13.0 behaves on the owner's own Mac.** The test Macs are virtual: no notch, no camera, no speakers, no trackpad, no Bluetooth, no battery. Ask for these, ideally as a screen recording:

1. Settings → Permissions: let NotchIsland use other apps once more (since 12.0 it is signed with the project's own certificate, which macOS sees as a new app), install the same version again over it, and see that it's still allowed. macOS calls that page Accessibility up to 26, “Device Control and Data Access” in 27.0 to 27.2 and “System & App Protection Override” from 27.3. **27.3 matters most:** no test Mac had it, so the way through its list is written from other developers' findings.
2. Rest on the notch: the black swells under the pointer and the island opens without a stutter.
3. ⌃⌥K: Search grows out of the notch. Type an app, a file, "18% of 250", "100 usd in eur", "tea 1 min timer".
4. Scroll along the row of icons with two fingers, fast and slow, and past Camera.
5. Carry a photo to the island and rest on Files, then on Convert. Let go on JPG in the ring.
6. Apps → Menu Bar with more icons than fit beside the notch.
7. System → Battery after a day of use.
8. Take a screenshot, click its card, draw on it, ⌘C, and paste it somewhere.
9. Search for a command of the app in front, and for a tab in the browser.
10. Right-click an app in Apps → Uninstall…, and look whether the list makes sense before anything goes.
11. Play a song, then a film as well; turn the volume with the keys; lock the screen while music plays.

12. Of the tools of 13, what needs things the test Macs don't have: the equaliser and the booster with real speakers, captions under a film, a meeting written down, push to talk in a call, brightness of an external monitor, the page for the phone, one-time codes and the vault with Touch ID, Mail, and Home with the owner's own lamps.

**If something is wrong, look here first**

| What you see | Likely place | Quick way out |
|---|---|---|
| The island doesn't open, or late | `evaluate()` and `openWhenSettled` in `IslandWindowController`; `isNear`, `prime()` and `open()` in `IslandModel`; `TabWarmer` (runs only while nobody touches anything) | `defaults write local.notchisland.app tellTimes -bool YES` prints how long each warm-up step took |
| It froze and started again by itself | `~/Library/Logs/NotchIsland/frozen.txt`, written by `Watchdog` | |
| Search finds nothing, or no files | `SearchIndex.swift`; files come from Spotlight (`mdfind`-style), so System Settings → Spotlight matters | ⌘1 to ⌘5 look in one place only |
| ⌥Space or ⇧⌘Space does nothing | Another app or macOS has it: `HotKeyManager.Troubles`, shown under the picker in Settings → Voice & Shortcuts | ⌃⌥K |
| No menu bar icons in Apps | `MenuBarReader.swift`; needs the permission for other apps | Settings → Permissions |
| Allowed on macOS 27.3, but the volume keys do nothing | `OtherApps` in `PermissionCenter.swift`: a few apps aren't enough, and what listens to the keyboard only counts from the next start (`needRestart`, `permissionChanged` in `IslandModel`) | Quit and reopen the app |
| The guide beside System Settings is missing, or shows the wrong words | `PermissionGuide.swift`: `follow()` looks for the window, `questions()` for macOS's question, `steps` has the words. `defaults write local.notchisland.app pretendNewLists -bool YES` shows the ones for 27.3 | |
| macOS asks for permissions again after an update | The build wasn't signed with the owner's certificate: `codesign -d -r-` has to show `certificate root = H"b30b42ce…"` | |
| Something beside the notch is squeezed, wraps or is missing | `HeaderPlan` in `Model/HeaderRoom.swift` decides what fits (measured first, in `ExpandedView`); `TabRow` in the same file does it for the row of tabs. Checks: `Tests/logic/run.sh progress` | |
| A list begins too high or too far to the left, or hangs a few pixels past its end after a swipe | `App/SteadyScrolling.swift`; `Scripts/mac-tests/scroller.swift` shows it with and without, `tour.py turns` measures it in the app | |
| A long title doesn't glide, or a short one does | `Views/GlidingText.swift` | `.lineLimit(1)` instead |
| Open island, empty cards | `StaggerIn` in `Components.swift`; `islandIsOpen` in `ExpandedView` | `let shown = true` |
| Search doesn't find commands, windows or tabs | `AppReach.swift`; needs the permission for other apps, and `searchApps`. A browser that isn't in `browsers` only shows its windows | Settings → Voice & Shortcuts |
| Something is missing among what an app leaves behind, or too much is there | `Leftovers.find` and its checks in `Tests/logic/apps` | Untick it |
| What's drawn on a picture looks different in the saved one | `MarkPainter` draws both: `DrawnMark` (screen) and `paint` (file) | |
| The ring doesn't open for dragged files | `evaluate()` in `IslandWindowController` (`draggingToShelf`), `DropZones` in `ShelfView` | Settings → Files & Convert, both switches at the top |
| A slice does nothing | `NotchIsland convert <recipe> <file>` in Terminal says why | |
| The result card doesn't come | `converted(_:)` in `ConvertDesk.swift`, `Notice.files` | |
| Light on the cards in the wrong place | `CardLight` in `Components.swift` | Remove `.overlay(CardLight(…))` |
| Progress bar empty or stuck | `GlidingBar.BarView` in `Components.swift` | |
| A transcript or dictation misses its beginning | `Stretches.swift`; `SpeechWriter`, `DictationService` | |
| ⌘V pastes the wrong one of several | `PasteQueue`: it hears ⌘V before the app does (an event tap, which needs the permission for other apps) and puts the next one on the clipboard first; `PasteOrder` decides which | Copy something else: that ends it |
| Arrow keys do nothing | Other apps aren't allowed, or another window app is running (`otherManager`) | Settings → Permissions |
| Captures say "Allow Screen Recording" again and again | `ScreenCaptureService.isAllowed` | Quit and reopen the app |
| The app won't open at all | `python3 Scripts/linux-build/sigcheck.py NotchIsland.app`; Console, filter "NotchIsland" | Build with `build.sh` on a Mac |

**Then, in this order**

1. **Release:** merge `release13` into `main` when the owner is happy.
2. **Apple's own signature** (99 dollars a year) would end the "Open Anyway" step. The project's own certificate already keeps permissions; its private key is with the owner and never in the repository.
3. **From flipfile, not in here:** colouring black-and-white photos and its own models for faces and text (they need learned models of tens of megabytes; ours enlarges with Apple's), 7Z passwords (ZIP has AES-256), writing JPEG XL (nothing on a Mac does it).
4. **What people ask notch apps for most that is still missing here:** receiving files from Android phones. [NearDrop](https://github.com/grishka/NearDrop) (Swift; check its licence first) shows how Quick Share works. Playback speed for podcasts: the system command only takes whole numbers, the browser extension could do it for web players.

**Be careful with:** `~/.claude/settings.json` (only change it through `AgentMonitor.changeHooks`, which keeps a backup); the Allow button for Claude (only offered when the whole command is readable, see `AgentQuestions.fits`); links in QR codes and files named in `notchisland://` links (never opened or converted without asking); a page that names files outside its own folder (`DocumentTools.prose` ignores them); links in archives that lead outside (`ArchiveTools` removes them); and anything personal in logs, commits or requests to outside services.

## 9. Which file holds what

The source also comes as text files, one for each part:

| File | What's in it | Lines |
|---|---|---|
| `01-core.txt` | Start-up, windows, the panel over the notch, permissions, the state of it all, every setting | 11,389 |
| `02-island-views.txt` | How the island, its alerts, the ring and the welcome look and move | 7,412 |
| `03-modules.txt` | The 28 modules | 7,725 |
| `04-model.txt` | Timers, words and sums, notes, the ring's state, conversions as the island sees them | 4,529 |
| `05-services.txt` | Music, calendar, clipboard, capture, sound, system, everything that talks to macOS or the internet | 13,378 |
| `10-tools.txt` | The tools of 13 | 5,127 |
| `06-converter.txt` | Formats, pictures, PDFs, documents, films, MP3, speech, archives, fonts | 8,456 |
| `07-settings.txt` | The settings window | 4,298 |
| `08-desk.txt` | Desk display, widgets, record rooms, paper, breaks, jobs | 6,917 |
| `09-building-and-tests.txt` | Package, Info.plist, build scripts, tests | 3,075 |
