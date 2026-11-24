# Wii, PlayStation 2 and PSP

Three consoles beyond GameCube. Each ships as an emulator plugin in Linux and
Steam Deck builds (no Windows build of these cores exists yet, so Windows builds
leave them out). Removing a plugin's folder, or switching it off in Settings →
Menu & access → Plugins, takes its consoles out of discovery, folders and
settings. The old `CRT_XR_EXPERIMENTAL_*` variables no longer do anything.

| Console | Plugin | Core | Pinned source |
|---|---|---|---|
| Wii | `plugins/dolphin` (with GameCube) | Dolphin, the GameCube build | libretro/dolphin `b93001e` |
| PlayStation 2 | `plugins/ps2` | LRPS2 (`pcsx2_libretro.so`) | libretro/ps2 `88098c4` + `lrps2-target-budget.patch`, `lrps2-recommended-blending.patch`, `lrps2-image-maps.patch`, `lrps2-vtlb-moved-map.patch` |
| PSP | `plugins/psp` | PPSSPP (`ppsspp_libretro.so`) | hrydgard/ppsspp `v1.20.4` + `ppsspp-unload-during-boot.patch` |

Builds: `scripts/build-lrps2-deck.py` (in the Dolphin image) and
`scripts/build-ppsspp-deck.py` (in `Dockerfile.ppsspp`). Each archives its source
in `cores/sources/` and records binary, source and patch hashes in
`third_party/cores/*-test-build.json`. Linux (Steam Deck) only for now.

## Discovery

- **Wii:** ISO, RVZ, WIA and WBFS images whose header carries the Wii magic (RVZ/WIA
  must also declare a Wii disc). GameCube images are unaffected.
- **PS2:** ISO images and cue sheets whose `SYSTEM.CNF` boots with `BOOT2`; CHDs in a
  PS2 folder. PS1 discs keep their own detection.
- **PSP:** ISOs whose volume names `PSP GAME`, `.cso`, and `.pbp` eboots that are not
  PS1 ones. 7z archives are not opened: extract them first.

## Runtime

- **Wii** uses a Wii Remote with Classic Controller in port 1 and shares the
  GameCube option definitions (stored per console). Widescreen stays off for the 4:3 TV.
- **PS2** runs OpenGL at native resolution with fast boot and MTVU. It needs a real
  BIOS in the bios folder; the first one listed in the registry that is present is
  staged to `pcsx2/bios` and chosen through `pcsx2_bios`. Port 1 must be
  `RETRO_DEVICE_JOYPAD`: LRPS2 leaves the port empty for any other device.
- **PSP** runs OpenGL at 480x272, uncropped, with no frame duplication. Its assets are
  staged from `core-data/ppsspp/PPSSPP`.
- LRPS2 and PPSSPP both destroy their GL context before unloading the game
  (registry `context_first`, as RetroArch orders it); LRPS2 otherwise hangs on close.
- PPSSPP links libstdc++ statically and exports only `retro_*`: the launcher's
  `LD_PRELOAD` of the system libstdc++ otherwise breaks it.
- LRPS2's recompilers need their memory within 2 GB of the core. On Linux the local
  patch always maps its main and code memory inside the core's own `.bss`: always in
  reach, and at one address for every game while the core stays loaded. Upstream's
  near search (now the fallback) found different holes after other cores had run,
  so the memory moved between games; the recompiler then aborted when nothing was
  near, and VTLB tables cached across games pointed into unmapped memory.
  `CRT_XR_LRPS2_IMAGE_MAPS=0` tries the near search first, for testing.
- Cores' warnings and errors also go to `~/.local/state/crt_xr/core.log`.

## Testing

`tests/core_runtime.gd` boots any console's real core with a caller-supplied game in
an isolated folder (several games with `;`, `CRT_XR_TEST_PACE=1` for real-time
pacing). Deck results, 4 November 2026, room at 1080p SBS: Brawl, Gran Turismo PSP,
GT4, Burnout 2 and Burnout 3 all play at full speed. Step time p50 is 4 ms (Brawl),
1.5 ms (PSP) and 6-9 ms (PS2).

PS2 pacing: LRPS2 runs one emulated frame per `retro_run` in lockstep (its frame
gate), so a frame over 16.7 ms leaves the room without a new picture and the stream
then catches up with two steps in one room frame. Two causes, measured from in-race
resume saves (`CRT_XR_TEST_RESUME`): first-time shader compiles (25-77 ms, gone once
Mesa's shader cache is warm) and genuinely heavy frames. Burnout 3 runs 8.5% of
frames over budget at the normal EE speed and 1.8% at a 75% EE cycle rate; Burnout 2
and GT4 stay within budget. EE cycle rate and internal resolution are therefore
console and per-game core options for PS2 (default 100%, native). A 75% EE rate can
slow a game that needs every cycle. Hardware download mode made no difference.

PSP: unloading while PPSSPP's loader thread still booted crashed the app.
`ppsspp-unload-during-boot.patch` waits for that thread in `retro_unload_game`;
`CRT_XR_TEST_CLOSE_AFTER=N` covers quitting after 0-60 frames.

Switching games: a seven-game run in one process (GT PSP, Brawl, GT4, Burnout 2,
Brawl, Burnout 3, GT4) passes boot, video, audio and save-state round trips on the
Deck. `CRT_XR_TEST_ALTERNATE_IMAGE_MAPS=1` moves LRPS2's memory between games, the
condition behind the 4 November crashes.

## Status (5 November 2026)

- **Deck:** `releases/consoles-20261104` is `current` (previous: `screensaver-2-20261104`).
  Its launcher sets all three opt-ins. The play-session trace is on.
- **Played by the owner:** Brawl felt great; GT4 held 60 fps apart from transition
  hitches; Burnout 3 and 2 played, with occasional audio crackle in Burnout 2; PS2
  judged better than the standalone emulator. GT PSP played well after a slow first load.
- **Fixed after play:** PS2 controls (port device), Burnout 3 recompiler abort and
  the later `vtlb_Init` crash (memory placement), quitting PSP during boot, a Steam
  launch starting a last game that had no resume point.
- **Open:**
  - Burnout 2 showed unusually bright lighting on cars the first time it was played;
    not yet investigated (a save state at that moment would help).
  - PS2 pacing: over-budget frames show as repeats. A frame of run-ahead in LRPS2's
    frame gate would absorb them at about 16 ms of latency; not attempted.
  - Windows builds of the three cores.
  - Opt-ins stay until runtime and packaging checks pass, as for GameCube.
