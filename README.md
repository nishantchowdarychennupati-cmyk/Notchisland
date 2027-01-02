# NotchIsland 13

Your Mac's notch, put to work: music, files, timers, calendar and controls, there when you point at it and gone when you don't. For macOS 14 and later, on Apple silicon and Intel, with or without a notch.

![The ring of formats around the notch](docs/ring.jpg)

## Install

1. Download **NotchIsland.dmg** from the [latest release](../../releases/latest) and drag the app into Applications.
2. The app isn't notarized, so the first time macOS stops it. Click **Done** (not “Move to Trash”), then go to **System Settings → Privacy & Security** and click **Open Anyway**.

Or build it yourself: `bash Install.command` on a Mac, or `Scripts/linux-build/` on Linux.

## Search from the notch

Press **⌃⌥K** and type. Apps, files, settings, emoji and what you've copied; sums, units, money (“100 usd in eur”) and words (“define ennui”); timers, events and reminders in your own words. Return does it, ⌘↩ shows a file in Finder. It also reaches into the other apps: every command in the menus of the one in front, windows by name, and the tabs of your browser. It learns what you mean by what you choose, and that stays on your Mac. Rather ⌥Space or ⇧⌘Space? **Settings → Voice & Shortcuts**.

## Drop a file on the notch, pick what it becomes

Drag files to the notch and a ring of formats opens around it. Let go on one, and the result lands beside the original, which is never touched. Let go in the middle and the files wait on the shelf. Hold ⌥ to see how small they'd get. It all happens on your Mac.

| You drop | You get |
|---|---|
| **Pictures** (55 kinds, from JPG and HEIC to camera RAW, SVG and PSD) | 18 formats, a 2× or 4× bigger picture, the subject without its background, "at most 500 KB", no hidden GPS, an icon in every size, one GIF or PDF of all |
| **PDFs** | Word, Markdown, pictures or slides; pages moved, turned, merged, split, numbered, stamped, translated; scans whose words can be searched |
| **Documents and slides** (Word, Pages-friendly RTF and ODT, Markdown, web pages, EPUB, PowerPoint) | PDF, Word, Markdown, EPUB, HTML, plain text, a summary |
| **Tables and data** (Excel, CSV, JSON, YAML, TOML, XML) | each other, SQL, or a PDF |
| **Films and sound** | MP4, MOV, GIF, MP3, FLAC, WAV and more; smaller, muted, 1080p; subtitles or a transcript of what's said |
| **Archives** (ZIP, RAR, 7Z, TAR…) | unpacked, or packed another way, with a password if you like |
| **Subtitles and fonts** | SRT, VTT, ASS, LRC, TTML; TTF, OTF, WOFF, WOFF2, EOT |

Photos open in an editor (light, colour, looks, crop, size, and drawing on them) and PDFs in a page arranger. Change the ring for every kind of file in **Settings → Files & Convert**. For scripts: `NotchIsland.app/Contents/MacOS/NotchIsland convert webp photo.jpg`.

MKV, WebM, AVI, FLV, OGG, Opus and WMA need [ffmpeg](https://ffmpeg.org) (free). AVIF, translation and summaries need macOS 26.

## What else it does

![Six of the twenty-eight modules](docs/modules.jpg)

- **Music:** any player and most websites, with covers, synced lyrics, shuffle, a volume for each app, and two players side by side. Also on the lock screen.
- **Live activities:** timers, downloads, recordings, calls, the next event, live scores and conversions beside the notch; volume and brightness too.
- **Apps:** favourites that swell under the pointer, every app by name, what's open right now, and the menu bar icons your notch hides. Drop a file on an app to open it there. Right-click one to uninstall it with everything it leaves behind. A disk image is installed with one click, and with ⌘Q you can choose to hold instead of tap.
- **Files:** a shelf for things you carry from one app to another, floating baskets, AirDrop.
- **Clipboard:** a history with search and tags, text in another form, several things pasted in order.
- **Capture:** screenshots to draw on (arrows, text, numbered steps, and hiding what's private), recordings, text and QR codes from the screen, a colour picker, and parts of the screen that stay on top.
- **Speak:** hold the notch and say "timer for ten minutes" or "remind me to call mum at six".
- **Tools:** measure the screen, scrolling screenshots, which font is this, colours and contrast, floating windows, a camera bubble, keys shown, films trimmed or zoomed; rewriting, synonyms, comparing, a scratchpad, live captions, meeting notes; renaming, duplicates, checksums, encryption, share links, sending to a phone; external displays, drives, DNS, VPN and what each app sends.
- **Every day:** Mail, News & Markets, Home (Home Assistant and Hue), Habits & Hours, Passwords (one-time codes and a vault behind Touch ID), and Workspaces that put windows back where they belong.
- **While you type:** short words that become sentences, a Hyper key, push to talk, ⌃⌥W to rewrite what's selected.
- **More modules:** agenda, notes and to-dos, timer and focus sessions, controls, system with battery health, dashboard, weather and world clocks, camera, teleprompter, Siri Shortcuts, Bluetooth, translation, screen time, Claude Code and pull requests, a terminal. The row shows the ones you keep; ⋯ shows all of them.
- **The whole screen:** a desk display with 40 looks and 50 widgets, record rooms for the lock screen and desktop, paper over the screen, and breaks for your eyes.

Shortcuts: ⌃⌥Space opens the island, ⌃⌥1–9 a module, ⌃⌥K Search, ⌃⌥S a screenshot, ⌃⌥R a recording, ⌃⌥T text from the screen, ⌃⌥← → ↑ ↓ move windows.

## Privacy

Files, notes, clipboard and speech stay on your Mac. The network is used for lyrics (LRCLIB: title and artist), the weather (Open-Meteo: a rough place), scores and flights if you switch them on, exchange rates (frankfurter.dev, only when you ask what money is worth), pull requests with your own GitHub token, the speed test when you run it, and checking this page for updates. New in 13, and only when you use them: your news feeds, share prices (Yahoo Finance), synonyms and rhymes (Datamuse: the one word), your internet address (ipwho.is), your own Home Assistant or Hue bridge, and links to files, which go to your own S3 or R2 storage or to Litterbox, a public host where anyone who has the link can open them until they're deleted. Meetings, captions, codes, passwords and the vault never leave this Mac.

Every permission is optional and asked for when you use what needs it. **Settings → Permissions** shows all of them, and a small guide beside System Settings shows what to click (since macOS 27.3 some have to be added there by hand). What you've allowed stays when the app is updated (since 12.0, which macOS sees as a new app once).

## For developers

```
Sources/NotchIsland/
  App/        delegate, windows, hover and drag, permissions, links (notchisland://…)
  Model/      IslandModel (state and geometry), Preferences, timers, words and sums
  Views/      the island, its modules (Tabs/), the ring, welcome and What's New
  Services/   media, calendar, clipboard, capture, sound, system
  Convert/    the converter: formats, PDFs, documents, films, MP3, archives, fonts
  Settings/   every settings page
  Desk/       desk display, widgets, record rooms, paper, breaks, jobs
Tests/logic/  tests that run on Linux or a Mac: Tests/logic/run.sh
```

[HANDOFF.md](HANDOFF.md) explains how it all fits together, for people and for AI assistants.

## Thanks

- [flipfile](https://github.com/wcksnrdn/flipfile) by wcksnrdn (MIT): the idea of the ring, its choice of formats, and the maths of the photo editor's sliders
- [ungive/mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause): what's playing in any app
- [Lakr233/SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) (MIT): the lock screen card
- [libwebp](https://github.com/webmproject/libwebp) (BSD-3-Clause): writing WebP
- [PDMP3](https://github.com/technosaurus/PDMP3) (public domain): the tables of the MP3 encoder

Licences: [ThirdParty/LICENSES.md](ThirdParty/LICENSES.md). Ideas also came from boring.notch, Atoll, DynamicNotch and NotchDrop; none of their code is used.
