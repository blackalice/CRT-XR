# Emulators as plugins

Review of the plugin system as of `f6d6976` (YouTube branch), and the route to
shipping consoles as plugin folders. Step 1 is implemented with this plan; the
rest is ordered so every step leaves the app working and the tests green.

## What the plugin system does well

- Manifest-only discovery: reading `plugin.json` runs no code, so a broken or
  hostile folder cannot stop start-up, and problems become diagnostics.
- Clear search order with later-wins replacement (bundled → beside the
  executable → `user://plugins` → `CRT_XR_PLUGINS_DIR`).
- The host owns every pixel and focus rule; plugins describe pages as data. This
  is the right shape for a controller-first app.
- Offline tests for the registry, the menu and the YouTube plugin.

## What to improve

| # | Problem | Change |
|---|---|---|
| P1 | Capabilities are a hard-coded list and every manifest must name an entry script, so a plugin that is only data (a console definition) cannot exist. | Per-capability validation. `entry` is optional when no capability needs code. **Done in step 1** for `emulator`. |
| P2 | Enabled/disabled state lives in `PluginHost` (a Node created by `main.gd`), so static code — the core registry, the ROM index, tests — cannot honour it. | `plugin_registry.gd` reads `plugins.json` statically (`disabled_ids()`); the host keeps writing it. **Done in step 1.** |
| P3 | `PluginHost` mixes generic management (registry, enabled state, data folders, `Api`) with the video-source service (resolve, queue, titles, loading signals). Emulators must not depend on video code. | Split into `plugin_host.gd` (generic) and `video_sources.gd` (queue/resolve/titles), reached as `plugin_host.videos`; `Api` moved to `plugin_api.gd`, with `VideoApi` adding page updates. **Done in step 2.** |
| P4 | `plugin_base.gd` documents and implements only `video_source`. | Keep a tiny generic base (`dir`, `manifest`, `setup`, `shutdown`) and move the page/resolve contract to `video_source_base.gd`. A video plugin now extends `video_source_base.gd` (YouTube, the only one, is updated). **Done in step 2.** |
| P5 | `api` must equal 1 exactly; any addition to the contract forces every plugin to be re-released. | `api` stays the major version. Add optional `"min_host": "x.y"` for features added within a major. |
| P6 | Code plugins in `user://plugins` run with full engine access, and emulator plugins will ship native libraries. Nothing tells the user. | Settings shows the origin (already) and, for plugins that carry code or native binaries, says so in the help text. No sandbox is possible for GDScript or `.dll`/`.so`; the docs say "only install plugins you trust". |
| P7 | The Settings page says "Off hides it from Videos" for every plugin. | Capability-aware text ("hides its consoles from Games" for emulators). **Done in step 1.** |
| P8 | `Registry.script_cache` is static and never cleared, so a rescan keeps old scripts. | Clear it in `scan()`; harmless today because rescans need a restart. |

## Emulator plugin contract (capability `emulator`)

An emulator plugin is data only: no GDScript runs. It declares consoles in the
same shape as `core_registry.gd`'s `DEFINITIONS`, plus folder names and the
core library to load.

```json
{
	"id": "vectrex",
	"name": "Vectrex",
	"version": "1.0.0",
	"api": 1,
	"summary": "GCE Vectrex games with the vecx core",
	"capabilities": ["emulator"],
	"systems": {
		"vectrex": {"name": "Vectrex", "core": "vecx", "extensions": ["vec"], "aspect": 1.3333,
			"folders": ["vectrex", "gcevectrex"]}
	},
	"cores": {"vecx": {"windows": "vecx_libretro.dll", "linuxbsd": "vecx_libretro.so"}}
}
```

- **Systems** accept the keys the host understands. Required: `name`, `core`,
  `extensions`, `aspect`. Running the core: `controller`, `analog`, `triggers`,
  `preview`, `hardware` (OpenGL, its own thread), `context_first`, `options`,
  `core_data`. BIOS: `bios_any`, `bios_optional`, `bios_option`,
  `bios_folder`, `bios_note`. Play: `speed` (rewind, fast forward), `buttons`
  (`[["b", "Cross"], …]`, libretro buttons by name), `layout` / `layout_remove`
  / `layout_add` (the standard controller layout), `presets`, `core_options`
  (`[option, label, choices, values, help, default label]`), `loading`
  (`{"card": true, "hold_ms": 3000}`), `wide_tv`, `cabinet`, `save_folder` (inside
  `user://saves`). Library: `short`, `icon`, `badge` (`["MAKER · ERA",
  "colour"]`), `regions`, `folders`, `discs`, `metadata` (`no_intro`,
  `no_intro_by_extension`, `game_db`: a name table in the plugin folder;
  `wikidata`: the console's Wikidata ids, so a game's page only takes facts
  from an article about a game on this console. Arcade boards leave it out:
  Wikidata often lists only an arcade game's home versions, e.g. Super Street
  Fighter II Turbo, so the check would turn the right article away).
  Behaviours the host has, by name: `detect` (content checks, below),
  `identity` (`sha1`, `sha1_skip_copier_header`, `nintendo_id`, `ps2_serial`,
  `psp_serial`), `metadata.names` (`game_db`, `gametdb`, `redump_csv`), `sram`
  (`keep_tail`), `memory_card` (`per_game`), `sampled_hash`, `vmu`, `other_names` (for finding its articles). A console
  with `detect` may have no `extensions`.
  Unknown keys and wrong shapes are a diagnostic, so typos are caught.
- **Cores** map a core name to a file per platform (`windows`, `linuxbsd`),
  inside the plugin folder. When the file is absent the host falls back to the
  application's `cores/<core>_libretro.<ext>`, so a plugin can describe a core
  the package already ships. `CRT_XR_CORE` still overrides everything.
- **Conflicts:** a built-in console id, an extension or folder name already
  claimed wins over the plugin and the clash is a diagnostic shown in Settings →
  Plugins. Between plugins, those shipped with CRT XR (bundled, then installed
  beside the program) win over ones the player added; within each, the first id
  alphabetically. Consoles are listed by `order`, so a console keeps its place in
  the library when it moves into a plugin.
- **Invariants:** saves stay at `user://saves/<system>/<core>`, so a console
  that moves from built-in to a plugin with the same id and core keeps its
  saves, states, layouts and per-game options.
- **Switched off** plugins add no consoles, at once: the library rescans, and
  starting one of their games says the plugin is off. The console of a game that
  is playing stays (marked `switched_off`, no longer identified) until that game
  closes, because the session and menus read the playing console's settings.

## Steps

| Step | Change | Acceptance |
|---|---|---|
| **1. Emulator capability (done)** | `emulator` capability with data-only manifests; `core_registry` merges plugin systems into `SYSTEMS` at load (its own manifest-only scan, no `PluginHost` needed), keeps a merged base for `apply_region`, resolves the core from the plugin folder with fallback; `console_folders` consults plugin folder names before `UNSUPPORTED`; disabled state is readable statically. Fixture plugin under `tests/`. | `tests/emulator_plugins.gd`: discovery, `identify()` hit, folder name, core path in plugin dir and fallback, save dir shape, conflicts reported, disabled plugin hides its console, malformed systems rejected. Existing suites green. |
| **2. Split the host (P3, P4) (done)** | Generic `PluginHost` + `VideoSources`; generic base + video base. Settings → Plugins lists emulator diagnostics alongside manifest ones. | `plugin_registry`, `plugin_menu`, `youtube_plugin` unchanged and green. |
| **3. Move Vectrex into `plugins/vectrex` (done; verified on a Windows export and the Deck)** | Remove `vectrex` from `DEFINITIONS` and `ALIASES`; ship it as the first real emulator plugin. Export scripts copy the core, its LICENSE, its `cores/sources` archive and its `core-builds.json` entry into the plugin folder (licensing: THIRD_PARTY.md/LICENSING.md must still find them). | `multicore` Vectrex fixtures still identify; save dir unchanged; deleting `plugins/vectrex` removes the console from Games with no other effect. Verified on Windows export and the Deck. |
| 4–10. The remaining consoles | See **Moving the rest of the emulators** below. | |

## Moving the rest of the emulators

Survey on 2026-11-23 (after Vectrex). Every console is still named in 6–11
files outside `core_registry.gd` and `console_folders.gd`. The native libretro
host has no core names in it: optional features (the Dreamcast VMU screen) are
found by symbol, so **no C++ changes are needed**. The GDScript references fall
into three kinds, and each has its own fix.

### 1. Tables keyed by console id → manifest keys

Data that differs per console but needs no code. Each becomes an optional key in
the console's spec; the built-in values move into the manifests verbatim. A
console without the key gets the default.

| Today | Where | New key | Default |
|---|---|---|---|
| `SPEED_SYSTEMS` (rewind, fast forward) | emulation_session | `speed: true` | off |
| `uses_async()` list | emulation_session | none: it is exactly the `hardware: true` consoles | — |
| Button names `NAMES` | controller_layouts | `buttons: [["b","Cross"], …]` (inputs by name, not number) | the pad's own names |
| `OPTIONS` (per-console settings) | core_options | `core_options: [...]` same rows | no settings page |
| `CORE_SYSTEMS` / `EXPERIMENTAL_SYSTEMS` | menu_catalog | none: consoles that have `core_options` | — |
| No-Intro name for box art | box_art_fetch | `metadata.no_intro` | no automatic box art |
| Game names table `assets/game-db/<id>.tsv.gz` | game_identity | `metadata.game_db` (file in the plugin) | file name as title |
| Badge "NINTENDO · 16-BIT" + colour | menu_games | `badge: ["…", "ba9fdb"]` | "CONSOLE", grey |
| Icon `assets/icons/consoles/<id>.png` and vector fallback | console_glyph | `icon` file in the plugin (PNG) | a generic console glyph |
| Regional names (`REGIONAL`) | core_registry | `regions: {"ntsc": {...}}` | one name |
| Folder names (`ALIASES`) | console_folders | `folders` (exists) | the id |
| Loading card, hold time | main | `loading: {"card": true, "hold_ms": 3000}` | none |
| Wide TV by default | display_preferences | `wide_tv: true` | 4:3 TV |
| Its own cabinet by default ("Choose by console") | display_preferences | `cabinet: "candy"` (arcade cabinet), `"wide"` or `"standard"` | `wide_tv`, else 4:3 TV |
| Multi-disc playlists grouped | rom_index | `discs: true` | — |
| BIOS folder inside the system folder (`BIOS_FOLDERS`) | core_registry | `bios_folder: "pcsx2/bios"` | the system folder |
| BIOS help sentence | menu_catalog | `bios_note` | from `bios_any`/`bios_optional` |
| Showcase consoles on the welcome screen | menu_welcome | none: keep the host list, skip absent ones | — |
| `INNER_EXTENSIONS` for titles | game_title | none: all consoles' extensions | — |
| Dolphin `Sys` staging | dolphin_support | `core_data` (exists) with `required` | — |
| Experimental opt-in variables | console_folders | none: installing the plugin is the opt-in | — |

Two keys keep the past intact: `save_folder` (SNES alone saves in
`user://saves`), and `id` never changes, so saves, states, layouts and
per-game settings stay where they are.

### 2. Code paths keyed by console id → named behaviours

Code the host keeps, which a manifest switches on by name. Plugins still run no
code; a new behaviour is added to the host first and then named.

| Name | What it does | Today used by |
|---|---|---|
| `detect`: `sega_header` | `.bin`/`.md` with SEGA at 0x100 | Mega Drive, Sega CD |
| `detect`: `cue`, `m3u`, `gdi`, `zip_disc` | disc sheets, playlists, zipped discs | PS1, Sega CD, Dreamcast |
| `detect`: `chd_folder` | a `.chd` means this console when it sits in its folder | Sega CD, PS1, Dreamcast, PS2, PSP |
| `detect`: `psx_disc`, `ps2_disc`, `psp_disc`, `psx_eboot`, `psp_eboot` | Sony volume and EBOOT checks | PS1, PS2, PSP |
| `detect`: `nintendo_disc` | GameCube/Wii magic in `.iso/.gcm/.rvz/.wia/.wbfs` | GameCube, Wii |
| `identity`: `nintendo_id`, `ps2_serial`, `psp_serial`, `snes_header` | how a game's id is read for names and art | GameCube, Wii, PS2, PSP, SNES |
| `sram`: `keep_tail` | keep the core's erased tail of short battery saves | Genesis Plus GX consoles |
| `memory_card`: `per_game` | one PS1 memory card shared by a game's discs | PS1 |
| `vmu` | the Dreamcast VMU screen and its pause page | Dreamcast (a spec key rather than probing the core, so nothing changes) |

Detection keeps its current order: extension first, then the named detectors
the console lists. The ambiguous extensions (`.bin`, `.iso`, `.chd`) are only
claimed through a detector, never by `extensions`.

### 3. Things that stay in the host

The libretro host, the session, menus, the library, rewind, the TV picture and
every detector or behaviour above. The icon pack sprites and No-Intro tables
can stay in the app (bundled assets) until a console moves; then they move with
it, so a third-party plugin can bring its own.

### Packaging: one plugin per core, not per console

A core and its consoles move together, because they share a binary, a licence,
a source archive and often settings:

| Plugin | Core | Consoles | Core size (Linux) | Extra data |
|---|---|---|---|---|
| `vectrex` (done) | vecx | Vectrex | 0.1 MB | |
| `atari2600` | Stella | Atari 2600 | 6.2 MB | |
| `ngp` | Beetle NeoPop | Neo Geo Pocket / Color | 0.4 MB | |
| `lynx` | Beetle Lynx | Atari Lynx | 0.2 MB | BIOS |
| `pcengine` | Beetle PCE Fast | PC Engine / TG-16 | 4.4 MB | |
| `gameboy` | Gambatte | Game Boy / Color | 4.7 MB | |
| `gba` | mGBA | Game Boy Advance | 3.3 MB | |
| `nes` | Nestopia | NES / Famicom | 6.5 MB | |
| `snes` | Snes9x | SNES / Super Famicom | 2.4 MB | legacy save folder |
| `sega` | Genesis Plus GX | Mega Drive, Master System, Game Gear, Sega CD | 12.3 MB | Sega CD BIOS |
| `playstation` | PCSX ReARMed | PlayStation | 2.2 MB | optional BIOS |
| `n64` | Mupen64Plus-Next | Nintendo 64 | 4.8 MB | |
| `dreamcast` | Flycast | Dreamcast | 32.6 MB | optional BIOS |
| `dolphin` | Dolphin | GameCube, Wii | 18.9 MB | 9 MB `Sys` |
| `ps2` | LRPS2 | PlayStation 2 | 8.7 MB | BIOS |
| `psp` | PPSSPP | PSP | 20.6 MB | 19 MB assets |

### Order

| Step | Change | Acceptance |
|---|---|---|
| **4. Table keys (done)** | The keys in table 1 are read everywhere the tables were; built-in values live in `DEFINITIONS` (shared option lists as `*_OPTIONS`), Vectrex's in its manifest with its name table in `plugins/vectrex`. `scripts/build-game-db.py` writes a plugin console's table into its plugin. Left in the host for later steps: icons (sprites and vector glyphs), the welcome showcase list, `INNER_EXTENSIONS`, experimental folder names and Dolphin's staging (step 9). Settings → Emulation now lists consoles in library order. | `tests/console_traits.gd` pastes the old tables and layout code and checks all 20 consoles get the same values (514 checks). |
| **5. Named behaviours (done)** | `detect` replaces the console checks in `identify()`: the host keeps the checks in a fixed order (`DETECTORS`: Nintendo discs, Sega CD and Mega Drive headers, PS1/PS2/PSP discs, EBOOTs) and runs only those some available console lists, opening a file once for all of them; plus `chd_folder`, `zip_disc`, `m3u`. `identity`, `metadata.names`, `sram`, `memory_card`, `sampled_hash` and `vmu` replace the other id checks. | `tests/console_traits.gd` checks every console's behaviours against the old code and that a check a console stops listing stops finding it; `multicore`, `archives`, `playstation`, `disc_loading`, `game_identity` unchanged (also with the experimental opt-ins). Pre-existing, not from this step: `dreamcast` and `gamecube` expect older option counts, and with the GameCube opt-in the Controls page logs script errors. |
| **6. Simple cartridges (done)** | `atari2600`, `ngp`, `lynx`, `pcengine`, `gameboy`, `gba`, `nes`: one commit each, each with the spec it had built in (dumped from the running code) and its game-name table. Before them: `order` keeps every console's library place (Vectrex returns between Neo Geo Pocket and PlayStation), and `other_names` holds the names the article lookup uses. Packaging checks every emulator plugin generically. | `tests/console_traits.gd` compares each moved console's spec with `tests/fixtures/moved-console-specs.json`; staging and `check-core-sources.py` pass for Windows and Linux. Not yet: a real game per console on the Deck. |
| **7. Shared and legacy cores (done)** | `snes` (keeps `save_folder: user://saves`), `sega` (Mega Drive, Master System, Game Gear, Sega CD in one plugin, with the Sega CD BIOS), `playstation` (its controller and save-compatibility notes in `NOTES.md`). Before them: **one page per plugin** in Settings → Menu & access → Plugins (switch, About, and each console's TV, emulator options, BIOS and controls; a video source's Open and its own settings page), and the library heading no longer assumes SNES is there. | `console_traits` compares all 13 moved consoles with their built-in specs; `plugin_menu` checks the pages (shared options, B, switched-off state, the four-console Sega page in the region's names); `emulator_plugins` now runs against the bundled plugins too. |
| **8. Hardware cores (done)** | `n64` (Mupen64Plus-Next with GLideN64; its renderer and controller notes in `NOTES.md`) and `dreamcast` (Flycast with the VMU patch; `vmu`, `bios_folder: dc`). Exports now copy no cores into `cores/`: every non-experimental console's core is in its plugin, and the licence notices, sources and build record are copied unconditionally. | `console_traits` compares all 15 moved consoles; the Dreamcast and N64 suites unchanged. |
| **9. Experimental consoles as plugins (done)** | `dolphin` (GameCube, Wii), `ps2`, `psp`: `"platforms": ["linuxbsd"]` (no Windows build of these cores), shipped and on in Linux and Deck builds (the owner's choice, 2026-11-24). The `CRT_XR_EXPERIMENTAL_*` variables and their code are gone. `core_data.gd` finds system files (Dolphin's `Sys`, PPSSPP's assets) in the console's override variable (`CRT_XR_DOLPHIN_SYS`), its plugin folder, then `core-data/`; staging copies them into the plugin, leaving out `redump.csv` until the Redump licence is confirmed. Cores name their test-build record (`build_record`); licence folders are copied whole. Windows exports leave Linux-only plugins out. A test-only `CRT_XR_TEST_ALL_PLATFORMS` lets the Windows test runner read them. | `gamecube` and `dreamcast` join the main suite; `emulator_plugins` checks a Windows player has 16 consoles and a Linux one 20. |
| 10. Empty built-in list (partly done) | `DEFINITIONS` is empty: every console is a plugin. Still to do: with no emulator plugins at all, the library should say so and point at Settings → Plugins. | A build without `plugins/` starts and explains. |

Not decided: whether every plugin ships in the main download (as today) or
some become separate downloads, and whether cores can be fetched later (pinned
URL + SHA-256 from `core-builds.json`). Packaging above works either way.

## Not changing

- Core binaries stay untracked build output; plugins never commit them.
- Built-in consoles keep working untouched until their own migration step is
  tested.
- No plugin code runs for emulators. If a future console truly needs code
  (a custom detector), it is added to the host as a named detector first.
