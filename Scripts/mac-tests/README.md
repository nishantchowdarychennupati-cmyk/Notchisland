# Trying NotchIsland on a real Mac without having one

GitHub lends public repositories Macs with macOS 15 and 26, free of charge. They have no notch, so the app pretends (`pretendNotch`), and Reduce Motion is on until `prepare.sh` switches it off. Jobs can wait for up to a quarter of an hour, and more than five at once are cancelled.

1. Build the app (`Scripts/linux-build/fast.sh arm64`, `link.sh arm64`, `package.sh ci/NotchIsland.dmg arm64`).
2. In an empty folder: this folder's files as `ci/`, the DMG as `ci/NotchIsland.dmg`, a few sample files in `ci/z/`, a song as `ci/song.m4a`, and `workflow.yml` as `.github/workflows/look.yml`.
3. `git init -b look`, commit, and push it to a temporary branch called `look`. Nothing touches `main`.
4. The pictures come back as the branches `look-macos-26` and `look-macos-15`. Delete all three when you're done.

| File | What it does |
|---|---|
| `prepare.sh` | Installs the app, compiles the helpers, allows everything beforehand |
| `tour.py` | One part per run: `first` (welcome, What's New), `music`, `motion` (films the island and says how many frames a second), `tabs`, `ring` (drags real files), `new`, `clicks` (menus, sliders and baskets with the real mouse), `swap` (an update over a running older version, mounted at `/tmp/old`), `dialog` (does the island go on while macOS asks something?), `windows`, `settings`, `dark` |
| `press.swift` | Opens every page, presses every control and says what changed. "NONE" is worth a look, "NAME" is a button VoiceOver can't name |
| `views-*.txt` | The pages for `press` |
| `mouse.swift`, `ui.swift`, `frames.swift` | Moves the pointer, sees the app like VoiceOver, measures films. After a simulated shortcut the keys have to be let go (`letGo`): while ⌘ is held, the island lets clicks through |
| `zoo/` | `make.py` makes a sample of every kind of file, `run.py` converts each to everything it can become |
