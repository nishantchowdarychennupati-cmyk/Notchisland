# NotchIsland 10.4

A refined Dynamic Island–style app for notched MacBooks, built for the **MacBook Air M4 15"**. It sits over the notch and blends into it. It expands with spring animations, shows live activities, and uses **Liquid Glass** on macOS 26 and later.

## Install (pick one)

### A. One command on your Mac (easiest)
1. Unzip `NotchIsland.zip`.
2. Open **Terminal** and run:
   ```bash
   bash ~/Downloads/NotchIsland/Install.command
   ```
   If the folder is somewhere else, use that path instead.
   The first time, macOS may ask you to install Apple's developer tools. Click **Install**, then run the command again.

This builds the app, puts **NotchIsland.app** in Applications and launches it. It also makes `build/NotchIsland.dmg`, which you can keep or give to friends.

### B. Downloadable DMG from GitHub (no tools needed on your Mac)
1. Push this folder to a GitHub repository.
2. The included workflow (`.github/workflows/build.yml`) builds the app on a Mac in the cloud.
3. Download **NotchIsland.dmg** from the run's *Artifacts*. If you push a tag like `v2.0`, it also appears on the *Releases* page.
4. The app isn't notarized, so the first time you open it go to **System Settings → Privacy & Security** and click **Open Anyway**.

## Features

**Closed island (beside the notch)**
- Now playing: album art (can spin like a record) and a visualizer (bars, wave, pulse or static) tinted with the album's colours
- **HUDs:** volume and brightness sliders, plus a pop-up when AirPods, headphones or speakers connect
- Timer and Focus (Pomodoro) countdown, a recording indicator while dictating, and a shelf badge
- Alerts: charger connected, low battery, timer done, Focus/Break, event starting soon, new song, shortcut finished

**Expanded island tabs** (each can be switched off)
| Tab | What it does |
|---|---|
| 🎵 Now Playing | Music only: large artwork, title/artist/album, **synced lyrics** (from LRCLIB), seeking, play controls with **shuffle and repeat**, and a volume slider (Apple Music, Spotify) |
| 🌍 World | Weather (now + hourly, Open-Meteo), world clocks with real clock faces, live sports scores (ESPN) and flight tracking (adsb.lol) |
| 📝 Notes | Scratchpad and to-dos at a glance; tick to-dos off in the notch, write in the Notes window |
| ⏱ Timer | A timer dial you can turn, 3 presets, **Focus/Pomodoro** sessions with a large progress ring and round tracker, and a **stopwatch** with laps |
| 📅 Agenda | A month view, upcoming events with a Join button, and today's reminders; tick reminders off from the notch |
| 🗂 File Shelf | Drop files on the notch, drag them out later, AirDrop them all |
| 📋 Clipboard | History of copied text, links, colours and files; pin items; reusable snippets; optional direct paste |
| 🎛 Controls | Control Centre in the notch: switches, sliders and one-press actions |
| 🖥 System | Volume and brightness sliders, output device, live CPU (with graph), GPU, memory, **CPU/GPU temperatures**, network, battery time left, thermal state, and **Top Apps** by CPU, GPU and memory |
| 📝 Teleprompter | Write and paste speeches in the app's **Teleprompter editor window** (Paste, Paste & Play, Play in Notch); the notch shows the script scrolling just under the camera: play/pause with countdown, speed, text size, two-finger scrolling, mirrored text, reading line, multiple scripts; stays open while playing |
| 📷 Camera | Live preview in 6 shapes and 4 sizes (up to 340 pt) or a **floating camera window**; **photos** (self-timer, screen flash, saved with filter/zoom/brightness) and **video recording** with sound (keeps recording when the island closes, timer in the notch); choose built-in, iPhone (Continuity Camera) or USB cameras; grid, brightness, filters, ring light, macOS Video Effects; recent captures strip |
| ✨ Shortcuts & Dictation | Run pinned Siri Shortcuts; on-device voice-to-text that copies the result for you |

## New in 10.4

- **Two players at once.** A film and a song? The second one sits in the bubble beside the island: click it and they change places. The player shows an icon for each; click one to control it, or press ① to play only that one.
- **Permissions that work.** Every Allow button now leads to the right switch in System Settings, even when macOS no longer shows its own question. Entries left over from an earlier build are cleared, the app notices by itself when you've allowed something, and Settings has a Permissions page with all of them.
- **Now Playing without the hitch.** Switching to it no longer waits for the sound system, the player or a full-size cover, and nothing is redrawn when nothing has changed.
- **Type to the island.** ⌃⌥K opens a line under the notch, and what Return will do is shown while you type: “tea 4 min timer”, “lunch with Sam tomorrow 1pm”, “18% of 250”, “safari”, “speed test”, or anything you can say. The ＋ in Agenda and Notes adds an event, a reminder, a to-do or a note the same way.
- **Pin a part of the screen.** ⌃⌥⇧S, and it stays above everything: drag it, scroll on it to resize it, make it see-through, double-click to put it away. Screenshots, copied pictures and pictures on the shelf can be pinned too.
- **QR codes from the screen.** ⌃⌥T copies text as before and now reads codes as well: links (it asks before opening one) and the password of a Wi-Fi network.
- **Windows from the keyboard.** ⌃⌥← and ⌃⌥→ for halves, again for a third and two thirds; ⌃⌥↑ fills the screen; ⌃⌥↓ puts the window back. Left alone when Rectangle, Magnet or another window app is running.
- **Answer Claude Code from the notch.** Off until you switch it on in Settings → Code & AI. The island shows the command with Allow and Deny while you're in another app; in the terminal nothing changes. Only what can be read in full can be allowed here.
- **It looks after you.** Pauses when your headphones disconnect instead of playing out loud, says when the battery is charged (at the level you choose), and when an app has used up its time for today (right-click it in Screen Time).
- **Make a PDF.** Drop pictures and PDFs on the island, or right-click them on the shelf, for one PDF. (Add it under Settings → Drop Actions.)
- **Smoother.** Cards cascade in when the island opens (before, that happened out of sight), the song's progress glides, an alert's glow grows with the island, alerts go away with a flick, and the window layouts drop out of the notch. Built for the current macOS again: 10.3 ran in a compatibility mode for older apps.
- **Several timers.** Pasta during a focus session: they run side by side. The seconds no longer skip a number.
- **Better lyrics.** Found for music videos too, matched to the right recording, looked up again after a lost connection, and moved sooner or later for each song.
- **Clipboard.** Copy text as one line, upper, lower, title or sentence case; copy links without trackers. Codes such as 482913 are no longer taken for colours.
- **Fixed:** the click after an alert going nowhere; a call's card staying after the call; a sleep timer stopped halfway leaving the volume down; the volume display lighting up while music fades; focus sounds and the record's crackle going silent when headphones connect; Paper Screen sometimes not appearing; a busy app holding up the island; a failed update leaving no app behind; Claude Code shown as working for ever after ⌃C. Also: screenshots, recordings and text copying did nothing without permission and now say so; files dragged in were ignored after dragging one out; the basket disappeared when called back while closing; files on an unplugged drive were forgotten by the shelf; two files of the same name went missing from a zip; a camera unplugged mid-picture closed the app; stopped downloads were called downloaded; live scores started up to 15 minutes late; the weather blamed the city when the network was down; special characters broke in the terminal; breaks were counted wrongly; and the teleprompter retried for ever when speech recognition wasn't available.

## New in 10.3
- **Players:** the island sticks with what you heard last, checks that play and pause really worked, tries other ways if they didn't, and says when macOS is in the way; Play works with nothing on; ten-second jumps for videos
- **Record rooms:** Morning Room, Evening Room, Rainy Window and From Above, rendered from scratch, with drifting light, a gliding arm, sleeves that fly to the pile, wear on the covers, a needle's crackle, double-click to play, and a choice to follow the time of day and the weather
- **Paper Screen:** twelve papers over the screen, each with its own strength in light and dark mode, grain size, warmth, softer contrast, day and night papers, per-app rules, displays, snooze, favourites, ⌃⌥P and ⌃⌥⇧P

## New in 10.2
- **Desk Display:** a full-screen display for when you step away (idle, lid tilt, ⌃⌥⌘D or a second screen): 40 looks from flip clocks to word-by-word lyrics, 16 palettes, moving backdrops, photo or video, 7 typefaces, night mode, screen care, themes to share
- **Widget Studio:** 50 widgets in three sizes and eight kinds of glass on three boards
- **Jobs & Agents:** Claude Code, Codex, Gemini CLI, Cursor, Antigravity, terminal commands, Xcode, renders, downloads and backups, with colours, chimes and a summary when you're back; a `notch` command for scripts
- **Breaks:** eye and stretch breaks that wait for calls and films, working hours, a streak, and an optional posture watch
- **Record scenes:** rooms on the desktop and lock screen, with recent covers, your photo on the wall, lyrics in the scene, framing, your own wallpaper, a choice of displays, and snow

## New in 10.1
- **Full-size lock screen player:** the whole picture of what's playing (never cropped), progress, controls, volume and lyrics
- **Backgrounds while music plays:** a turning record or the cover's colours in place of the wallpaper, on the lock screen and optionally the desktop
- **New Settings window:** an overview, grouped pages and a live preview of the lock screen
- **Fixed:** wide covers (videos) spilling over the song's title while the island opens

## New in 10.0
- **Made for the mouse:** the wheel works on whatever is under the pointer (tabs, volume, the song, the timer dial, the calendar) and opens the closed island; drag the notch down to open it or sideways to skip; middle click pauses, side buttons go back and forth; a pin keeps it open
- **Voice:** hold the notch (or press the waveform) and speak. Timers with names, reminders, events, notes, music, apps, windows, switches, screenshots, sums, units and world times work without internet; questions, summaries and rewrites use Apple Intelligence on the Mac
- **Lyrics:** lines fill as they're sung, and a full page of lyrics where any line can be clicked
- **Controls tab:** Wi-Fi, Bluetooth, Dark Mode, Night Shift, Keep Awake, microphone, brightness, sound, keyboard light, lock, screen saver, cleaning mode
- **App volume:** a slider for every app that's playing (System tab), a sleep timer for music, and focus sounds (Timer tab)
- **Alerts:** calls with Answer and Decline, notification buttons and spoken replies, drives with Eject, low mouse or keyboard battery, connection lost, which desktop you're on, rain on the way, a good-morning card, eye breaks
- **More:** teleprompter that follows your voice, distraction blocker during Focus, Claude Code usage and cost, QR codes, recent files, quit busy apps, larger lock screen player with widgets, every display at once, a floating pill on screens without a notch, animation speed, settings backup, and `notchisland://` links for the Shortcuts app

## New in 7.0 (MacNotch-style)
- **Modules:** turn each module on or off, reorder them, choose which opens first, and open any module in its own floating window (right-click its icon or the notch)
- **Dashboard:** four widget slots (clock, weather, next event, to-dos, Day Progress, focus, battery, CPU, memory, Screen Time, app shortcuts, music, quick timer, world clock) with profiles that can switch by time of day
- **New modules:** Screen Time (counted on your Mac), Bluetooth (connect/disconnect, battery levels), Translate (on-device, macOS 15+), Code & AI (Claude Code sessions via hooks, GitHub pull requests and checks)
- **Live strip:** Claude Code working, next event countdown, review-request and "Claude needs you" alerts
- **Drop Actions:** choose and order the drop zones — Shelf, AirDrop, Compress, Convert to JPEG/PNG, Move to Folder, Open
- **Window Snap:** drag a window to the top and drop it on a layout under the notch (halves, thirds, fill)
- **Privacy:** hide the island from screenshots, recordings and screen sharing; right-click the notch for quick options

## New in 6.0
- **Several live activities at once:** the next one shows as a bubble beside the island (like iPhone); swipe sideways on the notch or click the bubble to choose which one is in front
- **Every Mac:** one universal app for Apple silicon and Intel (macOS 14 Sonoma or later); slimmer virtual notch on Macs and displays without one, optional always-visible pill, and "Display with the Pointer" to follow you across screens
- **Drag & drop:** drop files, photos from WhatsApp/Messages/Photos, images from web pages, links and text onto the island; drop zones to keep it on the Shelf or AirDrop it straight away; **Drag All** to drop every shelf file into another app at once

## More in 5.0
- **Keyboard shortcuts:** ⌃⌥Space opens/closes the island from any app, ⌃⌥1–9 jump to a tab, ⌃⌥M mutes the microphone everywhere
- **Notifications in the notch** (optional, needs Accessibility), **Focus** status and switching (via Shortcuts)
- **Browser audio** (YouTube, SoundCloud…) in Now Playing via the included Chrome/Arc/Brave/Edge extension (`BrowserExtension/`)
- **Calls:** a mic-in-use indicator with one-key mute; **AirPods battery** when they connect
- **Screenshots & screen recording** from the Shortcuts tab; **download progress** in the notch
- **Focus statistics** (today and streak), **themes** (built-in and your own, exportable), **rubber-band** hover and **wobble** alerts
- **StandBy:** a full-screen clock, weather and music after you've been away
- **Settings search** and **automatic updates** from GitHub Releases (Settings → About)
- Download: see the Releases page of this repository

## Customisation
- **Appearance:** Notch Black or Liquid Glass, accent colour (album art, system, preset swatches or any colour), width, corner radius, shadow, rounded font, visualizer style
- **Animation:** Snappy, Bouncy, Smooth or Gentle springs (with a live demo), border glow (accent or animated rainbow) with adjustable intensity, breathing glow, opening effects (rise, zoom, fade, blur, drop), content height, grow on hover, bouncing alert icons, spinning album art, Reduce Motion support
- **Tabs:** choose which tabs appear and which one opens first, the tab indicator style (a draggable **Liquid Glass** slider like macOS's segmented controls, or pill, underline, dot), and how tabs animate (slide, fade, zoom, flip, blur)
- **Trackpad gestures:** two-finger swipe left/right to switch tabs, one per swipe or **continuous like a slider** with momentum (sensitivity, direction, wrap-around); drag across the tab bar to scrub; the island **returns to the last tab** you used, swipe down on the notch to open
- **Mirror:** shape, size, zoom, filter, ring light brightness, border, mirroring
- **Live Activities & HUDs:** turn each alert and HUD on or off
- **Timer & Calendar:** timer presets and sound, Pomodoro lengths and rounds, reminders
- **Clipboard:** history size, ignore passwords, keep history after quitting, direct paste, snippets
- **Battery & Performance:** when the visualizer animates, Low Power Mode behaviour, stats refresh rate

## Battery efficiency
- Mouse tracking reacts to mouse events; nothing runs while the mouse is still
- Music and Spotify announce track changes, so nothing polls them
- Volume, output device and battery changes come directly from macOS notifications
- Camera, system stats and Shortcuts run only while their tab is open
- Clipboard and brightness checks pause while the screen is asleep or locked
- Timers use tolerance so macOS can group wake-ups. Animations can be limited to when you're charging, or turned off in Low Power Mode

## Permissions (all optional, asked only when you use the feature)
- **Automation (Music / Spotify):** to show and control what's playing
- **Calendars and Reminders:** for the Agenda tab, calendar widget and event alerts
- **Camera:** for the Mirror tab
- **Microphone and Speech Recognition:** for voice, dictation and the voice-following teleprompter
- **Screen & System Audio Recording:** for the live visualizer and per-app volume
- **Accessibility:** for replacing the volume pop-up, notifications in the notch, moving windows, cleaning mode and "paste directly"

## Notes
- Now Playing works with Apple Music, Spotify and, through the system's Now Playing, other players and websites.
- Requires macOS 14 or later, on any Mac (Apple silicon or Intel). The Liquid Glass style needs macOS 26 or later and an app built with Xcode 26; older systems get a frosted blur instead.
- macOS shows its privacy dot whenever an app listens to audio. That includes the live visualizer, voice and per-app volume.
- The app isn't signed with a developer certificate. Because of that, macOS may ask for permissions again after you rebuild.

## Project layout
```
Sources/NotchIsland/
  App/        app delegate, menu bar, settings window; IslandWindowController (notch panel, event-driven hover and drag)
  Model/      IslandModel (state, geometry, alerts, service lifecycle), Preferences, QuickTimer (timer and Pomodoro), Utilities
  Services/   Media, Battery, Calendar/Reminders, Shelf, Clipboard, SystemAudio, Brightness, SystemStats, Camera,
              Shortcuts, Dictation, PowerManager
  Views/      IslandView (closed island and HUDs), ExpandedView (header and tabs), Components, Tabs/ (one file per tab)
  Settings/   SettingsView (all settings panes)
Resources/AppIcon.icns, Info.plist, build.sh, Install.command
```

## Third-party components

- [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause), vendored in `ThirdParty/mediaremote-adapter`. It provides system-wide Now Playing via MediaRemote.
- [Lakr233/SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT), a Swift package dependency. It draws the lock-screen media card.

Some techniques were inspired by open-source notch apps (boring.notch, Atoll, DynamicNotch and NotchDrop). No code was copied from the GPL-licensed projects.
