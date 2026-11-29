# Plugins

CRT XR finds optional plugins when it starts. A plugin is a folder holding
`plugin.json` and an entry script. Adding or removing the folder adds or removes
the feature; nothing is rebuilt.

## Where plugins live

Searched in this order; a later location replaces an earlier plugin with the
same id (so an update can sit in your own folder):

1. `res://plugins` — the repository's `plugins/` folder, used when running from a source checkout. Exports leave it out of the PCK (scripts are compiled there and could not be removed).
2. `plugins/` beside the executable — where `export-windows.ps1`, `export-linux.ps1` and the packager put the YouTube plugin. Delete the folder to remove the plugin.
3. `user://plugins` — on Windows `%APPDATA%\Godot\app_userdata\CRT XR\plugins`,
   on Linux/Deck `~/.local/share/godot/app_userdata/CRT XR/plugins`.
4. Any folder named by the `CRT_XR_PLUGINS_DIR` environment variable.

Problems (bad JSON, duplicate id, unsupported API, missing entry script) are
collected in `plugin_host.registry.diagnostics`; a broken plugin is skipped and
never stops the rest loading. Reading a manifest runs no plugin code; the entry
script loads only when the plugin is opened.

## Managing plugins

Settings → Menu & access → **Plugins** lists every plugin found (each says
On or Off), any plugin that was skipped and why, and the folders to put new
ones in. Restart CRT XR after adding or deleting a folder.

**Each plugin has one page** with everything about it, opened from its row:

- **Use this plugin**, its switch, and **About this plugin**: version, where it
  is installed and its folder, what it adds, its emulator core and licence, and
  any problems found.
- An emulator plugin, for each console it adds: **TV for this console**, the
  emulator's options, **BIOS** (found or needed, and where to put one) and
  **Controls** (the layout every game of that console starts with, no game
  needed; while one plays, that game's own too). This page is each console's one
  home: Games → Consoles lists every console and opens it, and Picture → Fit & TV
  links here for a console's TV. A plugin with several consoles prefixes each
  row with the console's short name.
- A video source: **Open** it, and its own settings (`settings_page` in its
  manifest; YouTube opens at Tools and storage). The settings page opens even
  when the plugin cannot play, since that is when it is needed.

B goes back to the plugin's row in the list. The switch never touches the
plugin's folder or your files:

- A video source switched off leaves Videos.
- An emulator plugin switched off takes its consoles out of Games straight away (no restart). A game from it that is playing keeps going until you quit it, so nothing is lost mid-game; then the console leaves. Trying to start one of its games says the plugin is off and where to turn it on. Your ROM folders, saves and settings stay, and switching it on brings the console back at once. While it is off, its page shows only the switch and About.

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
	"entry": "youtube.gd"
}
```

`api` must equal the host's API version (1). `platforms` is optional.
Capabilities are `video_source` (needs `entry`) and `emulator` (data only, no
`entry`: consoles described in `systems`, optional per-platform `cores`). The
emulator contract and the migration of built-in consoles are in
[EMULATOR-PLUGINS-PLAN.md](EMULATOR-PLUGINS-PLAN.md). Emulator plugins never
replace a built-in console, extension or folder name; clashes show in
Settings → Plugins. Plugins with code or native cores run with the app's full
access: install only plugins you trust.

## Writing a video source

Extend `res://scripts/plugins/video_source_base.gd` (which extends the generic
`plugin_base.gd`). `plugin_host.videos` plays the items. The host owns every pixel and
focus rule; a plugin describes pages as data:

- `page(page_id, args)` returns `{title, subtitle, section, loading, message, rows}`.
- A row is `{id, label, detail, thumbnail_url, icon, emphasis, go}`. `go` is
  `{"page": id, "args": {}}`, `{"text": {...}}` (asks with the on-screen keys),
  `{"call": name, "args": {}, "confirm": {...}}`, `{"play": item}` or `{"info": true}`.
- A page that couldn't load returns `"error": {message, call, args}`; the host shows
  the reason and a **Try again** row (calling `run(call, args)`) the same way in
  every plugin.
- A row may carry `"alt": {label, call, args}`: Y runs it (Save, Remove…), and a plugin's `alt_for(item)` puts the same action on the pause menu while that item plays. Every row has help text (a default is supplied) so the strip under the list is never blank.
- `resolve(item)` may `await` and returns `{"ok": true, "path": file}` or
  `{"ok": false, "message": why}`. The host plays the file, resumes it, and
  turns the playable rows on the page into a queue (Next/Previous in the pause
  menu, and the next item starts when one ends).
- Call `api.redraw()` when data really changes late; it rebuilds every row, so use it once per change, not for progress. For progress use `api.status(text, page)` (a line under the heading) and `api.progress_changed()` (the loading item's own row, from `progress()`); both write text in place. Name feed-style rows by a stable id so a re-sort keeps the same item selected.
- The page you return is built once per redraw. Pages should key their data so a
  late answer for a page the user has left is dropped.

`api.http()` gives limited-concurrency HTTP and a thumbnail cache,
`api.data_dir()` a private folder under `user://plugin_data/<id>`.

## YouTube plugin

Videos → **YouTube**.

1. **Import subscriptions…** and pick `subscriptions.csv` (Google Takeout →
   YouTube and YouTube Music → subscriptions) or a NewPipe/PipePipe subscriptions
   export. The picker lists Downloads, Documents, Home, SD cards and drives and
   works with a controller. Only a list kept inside CRT XR is changed; your
   account is never touched.
2. **Subscriptions feed** merges every channel's public feed, newest first, without Shorts
   (cached for 30 minutes; the cache shows instantly, then refreshes).
3. **Saved videos**: press Y on any video to keep it for later (or take it off), also from the pause menu while it plays. Kept on this device across sessions.
3. **Channels** → a channel's **Uploads** (paged) and **Playlists** → playlist.
4. **Search YouTube…** with the on-screen keyboard.
5. Pick a video: it plays on the CRT with the normal VCR controls — pause, seek,
   subtitles (English, when the video has them), Start over, Stop, broadcast
   framing and tape look. Your place is remembered. In a list, **Next** and
   **Previous** appear in the pause menu and a finished video starts the next
   one; unavailable entries are skipped (at most three in a row).
6. **Tools and storage** downloads/updates yt-dlp (Windows and Linux builds,
   verified against the project's published SHA-256), shows the cache size and
   clears it.

### How it works, and its limits

- Catalogue data: channel feeds over HTTPS, and `yt-dlp --flat-playlist` for
  uploads, playlists and search.
- Playback: YouTube no longer offers a single file with picture and sound, so
  `yt-dlp` fetches a 480p H.264 + AAC copy into the plugin's cache and the
  existing native decoder plays that file. A video starts when its download
  finishes (progress shows while loading; B cancels). Long videos therefore wait
  longer. The cache is capped at 4 GB, oldest first.
- Measured on Windows against live YouTube: feed (2 channels, 16 videos),
  channel playlists, search and a download-and-merge in about 2 s.
- yt-dlp breaks when YouTube changes; use **Update yt-dlp** first. YouTube's
  terms restrict downloading outside its own players: this is a personal-use
  feature, off unless the user imports and plays something, and is not part of
  any public-distribution decision yet.
- A queue is the playable rows of the page you started from (25 items); it stops at the page boundary.
- Not done: playing while still downloading, signing in (private playlists,
  "Watch later"), live streams, and a NewPipeExtractor backend. The plugin's
  `resolve()` is the only place that would change.
- Not exercised here: the Steam Deck, and playback of the downloaded file
  through the FFmpeg decoder (this machine has FFmpeg 9, which the decoder
  does not load). The file is H.264/AAC, which the decoder handles.

## Jobs: showing work in Activity

Anything that takes time reports a job so the player sees it in one place:
Activity (Settings → Scenes & help → System, or the chip beside the clock,
which appears only while something is under way or needs you; Up from the top
of Home selects it). `api.jobs().start({title, source, kind, detail, stop, opens})`
returns a job; call `progress(received, total, line)`, `waiting(reason)`,
`done(line, {"game": path})`, `failed(reason, retry_callable)` or `stopped(reason)`.

- `kind` is `"wanted"` (the player is waiting: runs during a game),
  `"background"` (default; give way while `api.jobs().busy()`, true while a game is
  loaded, not a video) or `"quiet"` (small upkeep, shown only while it fails).
- `stop` is called when the player presses Y on the job; without it the job can't
  be stopped. A failed job with a retry callable is retried with A.
- Notices go through `api.jobs().notify(text)`: shown at once, or held for the
  pause menu while a game is loaded. Nothing appears over a game.
- Finished jobs (the last 20) are kept across restarts in `user://activity.json`;
  `api.jobs().history_of(source)` lists a plugin's own.
- A game a source adds to the library: call `api.jobs().arrived(path)`. It shows
  on the library's **Recently added** shelf and as NEW until first played.

## Caches: the Storage page

Settings → Scenes & help → System → Storage shows free space and every folder
CRT XR keeps that it can make again, each with its size, limit and Clear. A
plugin lists its own in its manifest, without any code running:

```json
"caches": [{"title": "YouTube videos", "folder": "cache", "limit_mb": 4096, "note": "Played videos; oldest removed first"}]
```

`folder` is inside the plugin's data folder (`user://plugin_data/<id>/`). A cache
over its limit is trimmed oldest-first when the page opens. Plugin thumbnails
are kept to 500 MB the same way.

## Writing a ROM source

A `rom_source` plugin brings games into the player's ROM folder. Extend
`res://scripts/plugins/rom_source_base.gd`. Unlike a video source it starts with
CRT XR (`start()`/`stop()`, also when switched on or off), and its pages use the
same format, opened from Games → Sources. Its `api` (`rom_sources.gd`)
adds `rom_root()`, `folder_for(names)` (a console's existing folder, else a new
one named by the first folder name CRT XR knows), `library_changed()`,
`notify(text)`, `timer(seconds)`, `busy()` and `page_open()`. `api.http()` also has
`send(method, url, headers, body)` and `download(url, dest, headers)`, which
streams to `dest.part` and renames it when complete.

While a game or video is loaded nothing may cost it frames: the plugin gets
`busy_changed(true)` and should hold downloads, and `library_changed()` and
`notify()` wait until play ends.

## RomM plugin

Games → Sources → **RomM** (RomM 5.4 or later).

1. **RomM address**: the address of RomM's web page, such as `http://192.168.1.10:8080`.
2. **Pair with RomM** shows a code and a link (`/pair/device?user_code=…`; RomM's
   page has no box to type the code into, so the link must carry it). Open the link in a
   browser, sign in if asked, check the code matches and approve. No password is typed on the TV; CRT XR keeps
   only the device key RomM issues, in `user://plugin_data/romm`.
3. In RomM, open a game's menu → **Install on device** → *CRT XR on …*. Within 30
   seconds it downloads into that console's folder in your ROM library (an existing
   folder for the console if there is one, else RomM's name such as `gba`), the
   library refreshes and the TV says so. Games of several files (discs) arrive as one
   zip, which the library plays. RomM is told done, already here, or failed and why;
   a game cancelled in RomM stops downloading.

### How it works, and its limits

- Uses RomM's device API: pairing (`/api/auth/device/*`), `remote_install` on the
  device, and a claim of its install queue every 30 s, which also keeps the device
  listed as online in RomM (RomM drops it 90 s after the last claim).
- While a game or video is loaded only the claim runs. Downloads wait; one under way
  stops and starts again from the beginning once play ends (downloads cannot
  resume). Queued games keep in RomM for its `DEVICE_INSTALL_REQUEST_TTL_DAYS`
  (2 days by default).
- A game already here is not downloaded again; RomM is told `already_installed`.
  "Already here" means a file of the same name in the console's folder, or the same
  contents anywhere in that console's library under any name, format or folder:
  RomM's checksums of its largest file (or zip entry) are compared with library files
  of the same size (a zip entry's CRC, a loose file's SHA-1, read a few MiB per frame)
  and with a CHD's header SHA-1. A disc kept in a different format (CHD here, BIN/CUE
  in RomM) is not recognised, nor is a cartridge with a different header.
- A game that can't be fetched for a reason that passes waits in the queue and is
  tried again by itself: RomM or the network unreachable, no ROM folder yet, its SD
  card out or full, or a download that receives nothing for 60 s. Games that arrive
  together cause one library rescan, when the queue empties.
- Consoles CRT XR does not play, too little free space, a different file with the
  same name, or a ROM folder that is another console's folder are reported to RomM as
  failed with the reason. A game can be stopped from its row at any step.
- Three refused claims in a row (about 90 s) unpair the device; one may come from a
  proxy or a restart. If RomM hasn't switched on Install on device for it, the page
  says so and each check asks again.
- Unpairing removes the device in RomM. A key RomM refuses unpairs it, keeping the address.
- Measured against RomM 5.4.1: pairing, a Game Boy cartridge and a zipped GBA game
  sent with Install on device. Not exercised yet: the Steam Deck, and large disc images.

## Tests

`scripts/test-beta.py plugin_registry youtube_plugin plugin_menu emulator_plugins romm_plugin` — offline.
`plugin_menu` skips its playback part without FFmpeg 7.1/8 and the clips from
`tests/make_video_fixtures.py`.
