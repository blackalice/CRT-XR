# Plugins

CRT XR's consoles and online sources are plugins: a folder holding `plugin.json`
and, for plugins with code, an entry script. Adding or removing the folder adds
or removes the feature; nothing is rebuilt. This page is for managing and
writing plugins. Each code plugin's own README is its user guide.

## Bundled plugins

| Folder (id) | Adds | Capability | Platforms | Notes |
|---|---|---|---|---|
| `atari2600` | Atari 2600 | emulator | all | |
| `dolphin` | GameCube, Wii | emulator | Linux / Deck | [NOTES](../plugins/dolphin/NOTES.md) |
| `dreamcast` | Dreamcast | emulator | all | |
| `gameboy` | Game Boy / Color | emulator | all | |
| `gba` | Game Boy Advance | emulator | all | |
| `lynx` | Atari Lynx | emulator | all | |
| `n64` | Nintendo 64 | emulator | all | [NOTES](../plugins/n64/NOTES.md) |
| `nes` | NES | emulator | all | |
| `ngp` | Neo Geo Pocket / Color | emulator | all | |
| `pcengine` | PC Engine / TurboGrafx-16 | emulator | all | |
| `playstation` | PlayStation | emulator | all | [NOTES](../plugins/playstation/NOTES.md) |
| `ps2` | PlayStation 2 | emulator | Linux / Deck | [NOTES](../plugins/ps2/NOTES.md) |
| `psp` | PlayStation Portable | emulator | Linux / Deck | [NOTES](../plugins/psp/NOTES.md) |
| `sega` | Mega Drive, Master System, Game Gear, Sega CD | emulator | all | |
| `snes` | SNES | emulator | all | |
| `vectrex` | Vectrex | emulator | all | |
| `romm` | Games sent from a RomM server | rom_source | all | [README](../plugins/romm/README.md) |
| `youtube` | Subscriptions, channels and playlists | video_source | Windows, Linux | [README](../plugins/youtube/README.md) |

## Where plugins live

Searched in this order; a later location replaces an earlier plugin with the
same id (so an update can sit in your own folder):

1. `res://plugins`: the repository's `plugins/` folder, used when running from a
   source checkout. Exports leave it out of the PCK.
2. `plugins/` beside the executable: `export-windows.ps1`, `export-linux.ps1` and
   the packager copy the whole `plugins/` folder there. Delete a plugin's folder to
   remove it.
3. `user://plugins`: on Windows `%APPDATA%\Godot\app_userdata\CRT XR\plugins`, on
   Linux and the Deck `~/.local/share/godot/app_userdata/CRT XR/plugins`.
4. Any folder named by the `CRT_XR_PLUGINS_DIR` environment variable.

Problems (bad JSON, duplicate id, unsupported API, missing entry script) are
collected in `plugin_host.registry.diagnostics`; a broken plugin is skipped and
never stops the rest loading. Reading a manifest runs no plugin code; an entry
script loads only when the plugin is first used (ROM sources start with CRT XR).

## Managing plugins

Settings → Menu & access → **Plugins** lists every plugin found (each says On or
Off), any plugin that was skipped and why, and the folders to put new ones in.
Restart CRT XR after adding or deleting a folder.

Each plugin has one page, opened from its row:

- **Use this plugin** (its switch) and **About this plugin**: version, where it is
  installed, what it adds, its emulator core and licence, and any problems found.
- An emulator plugin, for each console it adds: **TV for this console**, the
  emulator's options, **BIOS** (found or needed, and where to put one) and
  **Controls**. This page is each console's one home: Games → Consoles opens it,
  and Picture → Fit & TV links here for a console's TV.
- A video source: **Open** it, and its own settings (`settings_page` in its manifest).
- A ROM source: **Open** it.

The switch never touches the plugin's folder or your files. An emulator plugin
switched off takes its consoles out of Games at once; a game from it that is
playing keeps going until you quit it. A video source leaves Videos; a ROM source
stops its background work. Switching it on brings everything back.

Plugins also appear where their content is: video sources under Videos (and
Videos → Sources), ROM sources under Games → Sources, consoles in the library.

## Manifest

```json
{
	"id": "youtube",
	"name": "YouTube",
	"version": "0.1.0",
	"api": 1,
	"summary": "Your subscriptions, channels and playlists on the TV",
	"capabilities": ["video_source"],
	"platforms": ["windows", "linuxbsd"],
	"entry": "youtube.gd",
	"settings_page": "tools",
	"caches": [{"title": "YouTube videos", "folder": "cache", "limit_mb": 4096, "note": "Played videos; oldest removed first"}]
}
```

- `api` must equal the host's API version (1). `platforms` is optional.
- `capabilities`: `video_source` and `rom_source` need `entry`; `emulator` is data
  only (consoles described in `systems`, optional per-platform `cores`). The
  emulator contract is in [EMULATOR-PLUGINS-PLAN.md](EMULATOR-PLUGINS-PLAN.md).
  Emulator plugins never replace a built-in console, extension or folder name;
  clashes show in Settings → Plugins.
- `caches` lists folders the Storage page shows with their size, limit and Clear
  (see [Caches](#caches)).
- Plugins with code or native cores run with the app's full access: install only
  plugins you trust.

**Naming.** The folder name is the plugin's id, and ids are stored in people's
settings (the switched-off list, `user://plugin_data/<id>`), so an id never
changes once released. Name a new plugin after what it adds, in lower case with
no separators: the console (`snes`, `gba`), the console family when one plugin
adds several (`sega`), or the service (`romm`, `youtube`). `dolphin` is the one
plugin named after its emulator, because it adds two consoles.

## Writing a plugin with code

The host owns every pixel and focus rule; a plugin describes pages as data and
reports its work. Host-side code is in `scripts/plugins/`:

| File | What it is |
|---|---|
| `plugin_registry.gd` | Finds plugins and reads manifests, without running code |
| `plugin_host.gd` | Switching plugins on and off, creating their objects, shared signals |
| `plugin_api.gd` | What every plugin sees (`api`) |
| `plugin_http.gd` | HTTP for plugins: `fetch`, `send`, streaming `download`, thumbnails |
| `plugin_base.gd`, `paged_plugin_base.gd` | Base classes: any plugin, and one with pages |
| `video_source_base.gd`, `video_sources.gd` | The video_source base and service (playback, queue) |
| `rom_source_base.gd`, `rom_sources.gd` | The rom_source base and service (background start, ROM folder) |

The job list and storage (`scripts/activity/`) belong to the app: the main
scene owns them and the plugin host shares them with plugins.

### Pages

Extend the base for your capability; both extend `paged_plugin_base.gd`, which
documents the page format in full.

- `page(page_id, args)` returns `{title, subtitle, section, loading, message, rows}`.
- A row is `{id, label, detail, thumbnail_url, icon, emphasis, help, go}`. `go` is
  `{"page": id, "args": {}}`, `{"text": {...}}` (asks with the on-screen keys; give
  `"call"` instead of `"page"` to save a setting and stay), `{"call": name, "args":
  {}, "confirm": {...}}`, `{"pick_file": {...}}`, `{"info": true}`, or, for video
  sources, `{"play": item}`.
- A page that couldn't load returns `"error": {message, call, args}`; the host
  shows the reason and a **Try again** row the same way in every plugin.
- A row may carry `"alt": {label, call, args}`: Y runs it.
- Call `api.redraw()` when data really changes; it rebuilds every row. For
  progress use `api.status(text, page)` (the line under the heading) and
  `api.progress_changed()`; both write text in place.
- `api.http()` gives HTTP and a thumbnail cache; `api.data_dir()` a private folder
  under `user://plugin_data/<id>`.

### Video sources

Extend `video_source_base.gd`. `resolve(item)` may `await` and returns `{"ok":
true, "path": file}` or `{"ok": false, "message": why}`; the host plays the file,
remembers the place and turns the page's playable rows into a queue.
`alt_for(item)` puts a row's alternate action on the pause menu while it plays.

### ROM sources

Extend `rom_source_base.gd`. A ROM source starts with CRT XR (`start()`/`stop()`,
also when switched on or off) and brings games into the ROM folder. Its `api` adds
`rom_root()`, `folder_for(names)`, `find_in_library(system, piece)` (the same game
already in the library, by checksum), `library_changed()`, `notify(text)`,
`timer(seconds)`, `busy()` and `page_open()`. `api.http().download(url, dest,
headers)` streams to `dest.part` and renames it when complete.

While a game is loaded nothing may cost it frames: the plugin gets
`busy_changed(true)` and should hold downloads; a library rescan asked for meanwhile
waits until the game closes.

## Jobs

Anything that takes time reports a job so the player sees it in one place:
**Activity** (Settings → Scenes & help → System, or the chip beside the clock,
which appears only while something is under way or needs you).
`api.jobs().start({title, source, kind, detail, stop, opens})` returns a job; call
`progress(received, total, line)`, `waiting(reason)`, `done(line, {"game": path})`,
`failed(reason, retry_callable)` or `stopped(reason)`.

- `kind` is `"wanted"` (the player is waiting: runs during a game), `"background"`
  (the default: give way while `api.jobs().busy()`, true while a game is loaded,
  not a video) or `"quiet"` (small upkeep, shown only if it fails or keeps a result).
- `stop` is called when the player presses Y on the job; without it the job can't
  be stopped. A failed job with a retry callable is retried with A.
- Notices go through `api.jobs().notify(text)`: shown at once, or held for "While
  you played" on the pause menu while a game is loaded. Nothing appears over a game.
- Finished jobs (the last 20) are kept across restarts in `user://activity.json`;
  `api.jobs().history_of(source)` lists a plugin's own.
- A game a source adds to the library: `api.jobs().arrived(path)`. It shows on the
  library's **Recently added** shelf and as NEW until first played.

## Caches

Settings → Scenes & help → System → **Storage** shows free space and every folder
CRT XR keeps that it can make again, with its size, limit and Clear. A plugin lists
its own with `caches` in its manifest (no code runs); `folder` is inside its data
folder. A cache over its limit is trimmed oldest-first when the page opens. Plugin
thumbnails are kept to 500 MB the same way.

## Tests

`scripts/test-beta.py plugin_registry youtube_plugin plugin_menu emulator_plugins romm_plugin activity`
runs offline. `plugin_menu` skips its playback part without FFmpeg 7.1/8 and the
clips from `tests/make_video_fixtures.py`.
