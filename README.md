# NotchIsland 11

Your Mac's notch, put to work: music, files, timers, calendar and controls, there when you point at it and gone when you don't. For macOS 14 and later, on Apple silicon and Intel, with or without a notch.

![The ring of formats around the notch](docs/ring.jpg)

## Install

1. Download **NotchIsland.dmg** from the [latest release](../../releases/latest) and drag the app into Applications.
2. The app isn't notarized, so the first time go to **System Settings → Privacy & Security** and click **Open Anyway**.

Or build it yourself: `bash Install.command` on a Mac, or `Scripts/linux-build/` on Linux.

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

Photos open in an editor (light, colour, looks, crop, size) and PDFs in a page arranger. Change the ring for every kind of file in **Settings → Files & Convert**. For scripts: `NotchIsland.app/Contents/MacOS/NotchIsland convert webp photo.jpg`.

MKV, WebM, AVI, FLV, OGG, Opus and WMA need [ffmpeg](https://ffmpeg.org) (free). AVIF, translation and summaries need macOS 26.

## What else it does

![Six of the twenty modules](docs/modules.jpg)

- **Music:** any player and most websites, with covers, synced lyrics, shuffle, a volume for each app, and two players side by side. Also on the lock screen.
- **Live activities:** timers, downloads, recordings, calls, the next event, live scores and conversions beside the notch; volume and brightness too.
- **Files:** a shelf for things you carry from one app to another, floating baskets, AirDrop.
- **Clipboard:** a history with search and tags, text in another form, several things pasted in order.
- **Capture:** screenshots, recordings, text and QR codes from the screen, a colour picker, and parts of the screen that stay on top.
- **Speak or type:** hold the notch and say "timer for ten minutes", or press ⌃⌥K and type "lunch with Sam tomorrow 1pm", "18% of 250" or "safari".
- **More modules:** agenda, notes and to-dos, timer and focus sessions, controls, system, dashboard, weather and world clocks, camera, teleprompter, Siri Shortcuts, Bluetooth, translation, screen time, Claude Code and pull requests, a terminal. The row shows the ones you keep; ⋯ shows all of them.
- **The whole screen:** a desk display with 40 looks and 50 widgets, record rooms for the lock screen and desktop, paper over the screen, and breaks for your eyes.

Shortcuts: ⌃⌥Space opens the island, ⌃⌥1–9 a module, ⌃⌥K the line to type in, ⌃⌥S a screenshot, ⌃⌥R a recording, ⌃⌥T text from the screen, ⌃⌥← → ↑ ↓ move windows.

## Privacy

Files, notes, clipboard and speech stay on your Mac. The network is used for lyrics (LRCLIB: title and artist), the weather (Open-Meteo: a rough place), scores and flights if you switch them on, pull requests with your own GitHub token, the speed test when you run it, and checking this page for updates.

Every permission is optional and asked for when you use what needs it. **Settings → Permissions** shows all of them. macOS asks again after an update, because the app isn't signed with a paid developer certificate.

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
