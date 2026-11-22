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

- **Systems** accept the keys the host already understands: `name`, `short`,
  `icon`, `core`, `extensions`, `aspect`, `controller`, `analog`, `triggers`,
  `preview`, `hardware`, `context_first`, `options`, `bios_any`,
  `bios_optional`, `bios_option`, `core_data`, plus `folders`. Unknown keys are
  a diagnostic, so typos are caught.
- **Cores** map a core name to a file per platform (`windows`, `linuxbsd`),
  inside the plugin folder. When the file is absent the host falls back to the
  application's `cores/<core>_libretro.<ext>`, so a plugin can describe a core
  the package already ships. `CRT_XR_CORE` still overrides everything.
- **Conflicts:** a built-in console id, an extension or folder name already
  claimed wins over the plugin and the clash is a diagnostic shown in Settings →
  Plugins. Between plugins, the first id alphabetically wins.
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
| **3. Move Vectrex into `plugins/vectrex` (done; Windows export and Deck not yet verified)** | Remove `vectrex` from `DEFINITIONS` and `ALIASES`; ship it as the first real emulator plugin. Export scripts copy the core, its LICENSE, its `cores/sources` archive and its `core-builds.json` entry into the plugin folder (licensing: THIRD_PARTY.md/LICENSING.md must still find them). | `multicore` Vectrex fixtures still identify; save dir unchanged; deleting `plugins/vectrex` removes the console from Games with no other effect. Verified on Windows export and the Deck. |
| 4. Per-system tables become spec keys | Today several tables outside the registry list consoles by id: `SPEED_SYSTEMS` (emulation_session), controller button `NAMES` (controller_layouts), `core_options.OPTIONS`, `box_art_fetch` No-Intro names, `console_glyph`/pixel icons, `menu_games` identity strip, `menu_catalog.CORE_SYSTEMS`. Each becomes an optional system key (`speed`, `buttons`, `core_options`, `metadata_name`, `glyph`, `badge`) with today's values moved into `DEFINITIONS`; a plugin system without them gets sensible defaults (no speed modes, generic button names, generic glyph). | A plugin console with only the required keys plays, shows in Games with a generic badge and icon, and its controls page lists sensible names. Each moved table has a test that the built-in values did not change. |
| 5. Remaining cartridge consoles | Move the simple cartridge consoles (Atari 2600, Lynx, NGPC, PC Engine, …) one plugin at a time, each its own commit and test run. BIOS-carrying ones (Lynx) exercise `bios_any`. | Same as step 3 per console. |
| 6. Experimental consoles become opt-in by presence | GameCube/Wii, PS2 and PSP: "plugin installed" replaces the `CRT_XR_EXPERIMENTAL_*` variables. Needs detection hooks: disc sniffers (`nintendo_disc`, `sony_disc`, the CHD folder list) become named detectors a system can list (`"detect": ["sony_disc"]`), since plugin code is not run. `core_data` moves into the plugin folder; Dolphin's `Sys` likewise. | Installing the PSP plugin on the Deck makes PSP games appear without an environment variable; removing it hides them; GameCube 3D benchmark unchanged. |
| 7. Optional: core downloads | A plugin can name a pinned core build (URL + SHA-256 from `core-builds.json`) and offer **Download core** like yt-dlp. Only after the licensing decisions in `docs/` allow it. | Download verified against SHA-256; offline start-up unaffected. |

## Not changing

- Core binaries stay untracked build output; plugins never commit them.
- Built-in consoles keep working untouched until their own migration step is
  tested.
- No plugin code runs for emulators. If a future console truly needs code
  (a custom detector), it is added to the host as a named detector first.
