# Trying NotchIsland on a real Mac without having one

GitHub lends public repositories Macs with macOS 15 and 26, free of charge, and one with macOS 27 under the name `xcode-27` (put it in the workflow's list instead of the other two). They have no notch, so the app pretends (`pretendNotch`), and Reduce Motion is on until `prepare.sh` switches it off. Jobs can wait for up to a quarter of an hour, and more than five at once are cancelled.

1. Build the app (`Scripts/linux-build/fast.sh arm64`, `link.sh arm64`, `package.sh ci/NotchIsland.dmg arm64`).
2. In an empty folder: this folder's files as `ci/`, the DMG as `ci/NotchIsland.dmg`, a few sample files in `ci/z/`, a song as `ci/song.m4a`, and `workflow.yml` as `.github/workflows/look.yml`.
3. `git init -b look`, commit, and push it to a temporary branch called `look`. Nothing touches `main`.
4. The pictures come back as the branches `look-macos-26` and `look-macos-15`. Delete all three when you're done.

| File | What it does |
|---|---|
| `prepare.sh` | Installs the app, compiles the helpers, allows everything beforehand |
| `tour.py` | One part per run (the workflow lists them after `for p in`), about a minute each. **Looks:** `first` (welcome, What's New), `photos` (every module), `settings`, `panes` (do the links to System Settings lead to the right page?), `dark`, `windows`, `sizes`. **With the real mouse and keys:** `music`, `cover` (after it: does a click on the cover bring the player forward?), `tabs`, `ring` and `fresh` (carry real files), `clicks`, `flow`, `scroll`, `feel` (how even the island's films are), `search`, `keys` (who has the keyboard once Search, a link or a window has gone?), `waits` (a menu and a file dialog left open for half a minute), `area` (choosing a part of the screen), `menubar` (icons the notch hides, and the app's own). **Permissions:** `allow` (from nothing allowed to allowed: the app's button, macOS's question, the list, the guide beside it), `privacy` (what this macOS calls its pages, and which links open them). **Trouble:** `profile` (what the main thread does while things move), `heavy` (thousands of lines, files and copied things), `abuse` (everything at once, quickly), `freeze`, `swap` (an update over an older version, `ci/NotchIsland.dmg`, and its settings), `trust` (do permissions stay for the next build?), `gate` (what macOS says at the first launch, for the DMG and for an older one as `ci/NotchIsland.dmg`), `memo` (the memory each page of the settings takes, and what's left of it afterwards), `dialog` |
| `menubar.swift`, `panes.txt` | A menu bar icon to find, and the pages of System Settings |
| `press.swift` | Opens every page, presses every control and says what changed. "NONE" is worth a look, "NAME" is a button VoiceOver can't name |
| `heavy.py`, `path.py` | Read what `sample NotchIsland 3 1 -file x.txt` has written: what the main thread was busy with, and who called it |
| `views-*.txt` | The pages for `press` |
| `mouse.swift`, `ui.swift`, `frames.swift` | Moves the pointer, sees the app like VoiceOver, measures films. After a simulated shortcut the keys have to be let go (`letGo`): while ⌘ is held, the island lets clicks through |
| `zoo/` | `make.py` makes a sample of every kind of file, `run.py` converts each to everything it can become |
