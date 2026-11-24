# Emulation and soft view edges

The local multi-system build uses an in-process Libretro host. Choose a game
in the pause menu; the file determines the core automatically. The new cores
have been tested locally with original diagnostic cartridges;
Steam Deck deployment and hardware validation follow separately.

| System | Core | Cartridge extensions (plain, or alone in a ZIP) |
|---|---|---|
| SNES (plugin: `plugins/snes`) | Snes9x | `.sfc`, `.smc`, `.swc`, `.fig` |
| NES (plugin: `plugins/nes`) | Nestopia | `.nes`, `.unf`, `.unif` |
| Mega Drive / Genesis (plugin: `plugins/sega`) | Genesis Plus GX | `.md`, `.gen`, `.smd`, `.bin` |
| Master System (plugin: `plugins/sega`) | Genesis Plus GX | `.sms` |
| Game Gear (plugin: `plugins/sega`) | Genesis Plus GX | `.gg` |
| Game Boy / Game Boy Color (plugin: `plugins/gameboy`) | Gambatte | `.gb`, `.gbc` |
| Game Boy Advance (plugin: `plugins/gba`) | mGBA | `.gba` |
| PC Engine / TurboGrafx-16 (plugin: `plugins/pcengine`) | Beetle PCE Fast | `.pce` |
| Sega CD / Mega-CD (plugin: `plugins/sega`) | Genesis Plus GX | `.cue`, `.bin` with the Sega CD header, or `.chd` in a Sega CD folder |
| Atari 2600 (plugin: `plugins/atari2600`) | Stella | `.a26` |
| Atari Lynx (plugin: `plugins/lynx`) | Beetle Lynx | `.lynx` |
| Neo Geo Pocket / Color (plugin: `plugins/ngp`) | Beetle NeoPop | `.ngp`, `.ngpc` |
| Vectrex (plugin: `plugins/vectrex`) | vecx | `.vec` |
| Nintendo 64 (plugin: `plugins/n64`) | Mupen64Plus-Next (GLideN64) | `.z64`, `.n64`, `.v64` (any byte order), plain or alone in a ZIP |
| PlayStation (plugin: `plugins/playstation`) | PCSX ReARMed | `.cue`, `.bin`/`.iso` with a PlayStation volume, PS1 `.pbp`, `.m3u` playlists; `.chd` or zipped discs in a PlayStation folder |
| GameCube (plugin: `plugins/dolphin`; Linux and Deck) | Dolphin | `.iso`, `.gcm`, `.rvz`, `.wia` with a GameCube header, `.m3u` playlists |
| Wii (plugin: `plugins/dolphin`; Linux and Deck) | Dolphin | `.iso`, `.rvz`, `.wia`, `.wbfs` with a Wii header, `.m3u` playlists |
| PlayStation 2 (plugin: `plugins/ps2`; Linux and Deck) | LRPS2 | `.iso` with a PS2 volume, `.chd` in a PS2 folder, `.m3u` playlists; needs a PS2 BIOS |
| PSP (plugin: `plugins/psp`; Linux and Deck) | PPSSPP | `.cso`, `.iso` with a PSP volume, PSP `.pbp`, `.chd` in a PSP folder |
| Dreamcast (development; plugin: `plugins/dreamcast`) | Flycast (OpenGL) | `.gdi`, `.cdi`, `.chd` in a Dreamcast folder, `.m3u` playlists |

Console names and menu icons follow **Games → Console settings → Console names & icons**
(PAL, NTSC or Japan): for example Mega Drive / Genesis, Sega CD / Mega-CD and
PC Engine / TurboGrafx-16 switch name and icon. The setting changes presentation
only. See `docs/settings-and-startup.md` for the full table.

`.md` and `.bin` require a SEGA cartridge header (Mega Drive) or the
`SEGADISCSYSTEM` header (Sega CD) to avoid treating documents and unrelated
binary files as games; a `.cue` sheet resolves its first image the same way.
A CHD's sectors are compressed, so a `.chd` counts as a Sega CD disc when it
sits in a Sega CD folder (`segacd`, `megacd`, or up to three folders inside one),
and as a PlayStation disc in a PlayStation folder (`psx`, `ps1`, `playstation`).

PlayStation discs are recognised by their own data: a `.cue` sheet's data
track, or a `.bin`/`.iso` image, whose ISO 9660 volume names PLAYSTATION (PS2
discs, which share that name but boot with `BOOT2`, are left out), and PS1
eboots (`.pbp`, not PSP games). An `.m3u` playlist of a game's discs lists it
once; the cue sheets and tracks a playlist or cue names are not listed again.
Multi-disc games need such a playlist: **Change disc** then appears in the pause
menu and opens the tray, puts in the next disc and closes it, as the game asks.
PCSX ReARMed runs without a BIOS using its own replacement; a real one
(`scph5501.bin`, `scph5500.bin`, `scph5502.bin`, `scph1001.bin` and others, any
letter case) in the bios folder improves compatibility and is used automatically.
Each game has its own memory card, saved like a battery save and named after
the game without its disc number, so `Game (Disc 1)` and `Game (Disc 2)` (or
their playlist) share one card and a save made on disc 1 loads on disc 2. Save
states and resume points stay with each disc.

A ZIP counts as the first cartridge inside it, read from the archive's directory
without unpacking; a `.bin` or `.md` inside is unpacked (up to 8 MiB) only to
check its header. Playing unpacks that one file into `user://cache/content`,
which holds only the current game. Saves are keyed by the cartridge's own hash,
so a zipped game and the same game unzipped share battery saves, states and the
resume point. Deflate and stored entries are supported; 7z, RAR and ZIP64
archives are not.

A ZIP holding a PlayStation disc (its cue and tracks, as Redump sets come) counts
as a game when it sits in a PlayStation folder. The disc is hundreds of
megabytes, so choosing it first unpacks it in the background, with progress in
the menu, then starts it; the cache keeps that one disc, so playing it again
starts at once. Its saves are named from the ZIP's track checksums. Sega CD
discs are not read from ZIPs.

Sega 32X, SuperGrafx, Famicom Disk System, PC Engine CD, light guns, paddles
and multiplayer are outside this pass.
Ordinary cartridges need no BIOS; Sega CD and Atari Lynx read their hardware
files (`bios_CD_U.bin` and friends, `lynxboot.img`) from a `bios` folder next
to the application, staged into the core's system directory at load. The
browser retains SD-card, default-folder and recent-game behaviour. Handhelds
keep their native proportions (10:9, 3:2, 160:102, 16:15); the TV consoles
retain the existing 4:3 presentation.

## System library

Browse to the main ROM root (for example `Emulation/roms`, containing `snes`,
`megadrive`, `nes`, etc.) and press R1 to save it. **Choose game** then scans
subfolders automatically and shows a system selector with game counts. Empty
or unsupported systems are hidden. Files are classified by supported cartridge
format, so both `genesis` and `megadrive` folders work without renaming anything.

The scan is incremental to keep the menu responsive, handles linked folders
without following cycles, and skips hidden files and common artwork/BIOS/save
directories. Opening Choose game rescans; **Refresh library** picks up changes
while it is open. Missing cards retain the saved root and show reconnect guidance.
Very large roots stop at 200,000 entries with a visible request to choose a more
specific folder. No ROMs are copied, renamed or moved.

Select a system with A, then a game with A. B returns to systems. Lists are
naturally sorted and paged in groups of 50; L1/R1 or Left/Right changes pages.
Each system remembers its current page, selected game and scroll position during
the session. Manual browsing, recent game, SD-card and default-folder shortcuts
remain available. Zipped cartridges and Sega CD CHDs are indexed with everything else.

On Deck/Xbox controllers, NES B/A use the bottom/right buttons; left/top are
turbo B/A. Mega Drive A/B/C use left/bottom/right; X/Y/Z use L1/top/R1 when
the core selects a six-button pad. Back is Mode. Master System/Game Gear
buttons 1/2 use bottom/right, with Start for Pause/Start. PlayStation Cross,
Circle, Square and Triangle use bottom/right/left/top, L1/R1 the shoulders and
L2/R2 the triggers; the sticks are a DualShock's, which stays digital until a
game turns analog on. On PlayStation the left stick is the analog stick only,
not a second D-pad, and the right stick belongs to the game rather than moving
the TV. Input preview is off for PlayStation: it would run the console twice.
Nintendo 64: A and B use bottom/left; the right stick (or right/top and the
shoulders) works the C-buttons; L2 is Z, R2 is R and Back is L. The N64 draws
with the GPU: its core runs on a thread of its own with a hidden OpenGL 3.3
context (WGL on Windows, surfaceless EGL on Linux) at the console's own
320x240, and each frame is read back to the TV like any other console's. The
first game on a new machine can take a while to start while GLideN64 builds its
shader cache. **Game controls** (Settings → Controls) changes which control presses
each console button. Choose a layout, then press A on a button and press the
control you want (or push a stick that way); wait five seconds to cancel.
Layouts are kept per console, and **Layout for → This game only** gives one
game its own. Presets: N64 *Smash Bros.* (jump on face buttons, right stick
off) and *Twin-stick shooter* (GoldenEye, Perfect Dark: move on the left stick,
aim with the right); PlayStation *D-pad on left stick* for games without
analog support. On consoles with sticks each stick can be analog or work as
four buttons. R3 (recentre) and the L1 + R1 + Start menu chord cannot be
reassigned. All systems keep
the same menu chord and recenter shortcut. Settings → Controls →
Controller shows the current system's layout. Keyboard Z/X/A/S/Q/W retain
the corresponding bottom/right/left/top/L1/R1 positions.

Existing SNES SRAM and states retain their original paths. New systems use
`user://saves/<system>/<core>/`, with SHA-256 ROM names and the same atomic
save/state envelope behaviour. Per-game picture settings remain keyed by ROM
hash. Switching games fully unloads and deinitialises the previous core.

Local dependency setup: run `scripts/setup-emulation.ps1`, followed by
`scripts/fetch-cartridge-cores.ps1` for verified official builds. The hashes in
`third_party/cores/builds.json` deliberately reject changed nightly downloads.
`scripts/build-cartridge-cores.sh all` is an alternative source-build route in
the compiler container; it has not yet been validated because Docker failed
to start during this pass. Exports include core notices, provenance and source
snapshots. Genesis Plus GX prohibits commercial use; see `THIRD_PARTY.md`.

The Linux `crt-xr.x86_64` entry point keeps the system C++ runtime loaded
throughout core switches and starts `crt-xr-engine.x86_64` with the packed
project. This avoids a SteamOS locale-facet crash when returning to Snes9x
after another core. Use the entry point or normal Steam/glasses launchers;
do not launch the engine binary directly. The preload is scoped to this process,
preserves other preload entries, and does not change the emulator cores or saves.

## Run a game on Windows

The native modules and core are already built in this workspace:

```powershell
./scripts/dev.ps1
# Escape opens the menu; choose Choose game.
./scripts/dev.ps1 -Rom 'D:\your-rom-folder\game.sfc'
./scripts/dev.ps1 -Stereo -Rom 'D:\your-rom-folder\game.sfc'
```

Only use ROM files you supply. The formats above are selectable; patch
application is not implemented. The native host limits cartridge input to
64 MiB; discs are opened by the core itself. No console BIOS is needed for ordinary
SNES cartridges; special peripherals and enhancement variants are not tested.

Choose **Soft view edges** in settings to control the fade. The default is 7.5%
of each eye view's width/height; zero disables it. It darkens the entire viewing
window, including at the SBS centre join, rather than the television's UV image.
It leaves the middle of each eye unobscured. Settings are saved explicitly with
**Save settings & close**.

## Controls while a game is loaded

| Action | Keyboard | Deck/gamepad |
|---|---|---|
| SNES B / A / Y / X | Z / X / A / S | Bottom / right / left / top face buttons |
| SNES D-pad | Arrow keys | D-pad or left stick |
| SNES Start / Select | Enter / Tab | Start / Back |
| SNES L / R | Q / W | Left / right shoulder |
| Application menu | Escape | Hold L1 + R1, then press Start |
| Recenter head | R | Right-stick click |
| Pause / resume | Space | Menu |
| Save / load quick state | F5 / F8 | Menu, slot 0 |
| SBS / fullscreen | F2 / F11 | Menu |

Face buttons, Start and Select are reserved for the game during gameplay.
Deck/Xbox A (bottom) maps to SNES B; B (right) to SNES A; X (left) to SNES Y;
Y (top) to SNES X. L1/R1 map to SNES L/R. Back/View is Select. Triggers and L3
are unassigned; R3 recentres. No face button changes display mode or recentres.

Game input follows the controller receiving input instead of always polling the
first enumerated device. Left-stick directions use a 25% deadzone. The settings
chord is latched until all three buttons are released; hold both shoulders before
pressing Start to avoid sending a standalone Start press first. Menu actions are
blocked from the game until released. Focus loss and disconnection clear held
buttons. In menus, A confirms and B cancels regardless of the SNES face mapping.

Use Steam Input's **Gamepad** layout for the non-Steam shortcut. A desktop mouse
or keyboard layout can hide the face buttons from the app; in-app mapping cannot
recover buttons Steam never forwards. Settings show the detected controller or
a prompt to select a Gamepad layout. Physical Deck input still needs a hardware
check after deploying this update.

Simulation keyboard movement is disabled while playing to keep arrow keys and
Q available to the game; real glasses tracking continues normally.

Settings and the in-app file browser stay inside SBS, with synchronized copies
in both eyes. D-pad navigates, A opens a game or folder, and B cancels. The last
loaded path is remembered by **Play last game**. Opening the menu pauses
the game; closing it restores its prior pause state. **Stop game / return to test
signal** unloads the cartridge and restores the animated test pattern.

## Videos

CRT XR can also play your own videos on the TV, through the same picture, glass,
screen light and TV sound as games. It is off until you choose a folder.

**Turning it on.** Open **Video Library** and choose **Choose a video folder**. Pick the folder that holds
your MP4, M4V or MKV files; subfolders are included. Your videos then appear in **Video Library**. **Remove video folder** hides it again; your files are never
changed.

**What it needs.** Videos are decoded by FFmpeg, which CRT XR does not ship.
- *Steam Deck (SteamOS)* already includes it; nothing to install.
- *Windows* has no built-in FFmpeg. Video Library offers **Set up video
  playback**, which downloads only FFmpeg's five video libraries (LGPL, about
  55 MB) from [BtbN's FFmpeg builds](https://github.com/BtbN/FFmpeg-Builds), checks
  each one and keeps them in CRT XR's own data folder. **Remove downloaded video
  libraries** deletes them (at the next start, as Windows keeps loaded files open).
- *Other Linux* systems need FFmpeg 7.1 or 8 from the package manager.

Common formats play: H.264, HEVC, AV1, VP9, MPEG-2 and MPEG-4 video; AAC, AC-3,
E-AC-3, DTS, Opus, Vorbis, FLAC and MP3 sound, mixed down to the TV's stereo.

**Controls while watching**

| Action | Keyboard | Deck/gamepad |
|---|---|---|
| Pause / play (after the end: play again) | Space or Enter | A |
| Back / forward 10 seconds (hold to scrub) | Left / Right | D-pad left / right |
| Back / forward 1 minute | Down / Up | D-pad down / up |
| Picture shape | V | Y |
| Audio track | A | X |
| Subtitles | S | Menu → Subtitles |
| Menu | Backspace or Escape | B or Start |

A bar at the bottom shows the title and position whenever you pause or seek, and
stays while paused. The menu's **Now playing** panel has a timeline you can scrub
with left/right or drag; the paused picture follows. The VCR on the table shows
the tape counter while a video plays.

**Picture.** Videos have their own picture settings, starting from *Auto
composite*: 25 and 50 fps sources look like PAL, film and 30/60 fps like NTSC.
The **Videos** settings category (after Room) holds the rest. **Picture** has
*Video picture* (videos' own picture, or the same as games) and:
- *Picture shape for new videos*: **Letterbox** (the whole widescreen picture),
  **14:9** (the broadcast compromise), **Fill 4:3** (crops the sides) or **Stretch**.
  Each video remembers its own shape; Y changes it while watching.
- *Picture lines*: **240** (one broadcast field, so scanlines and the phosphor mask
  show) or **480** (sharper, but too fine for the tube's line structure).
- *Interlaced video*, for DVD rips and TV recordings: **Field motion** shows each
  field in turn, 50 or 60 a second, for the smooth motion of broadcast TV;
  **Blend** mixes the two fields into one picture.
- **Playback** has *Subtitles for new videos*, the *Video folder*, and *Hardware
  video decoding*, which uses the GPU (VA-API on the Deck) and falls back to
  software by itself.

**Subtitles** are drawn into the picture, so they look like broadcast or DVD
subtitles on the tube. CRT XR offers a video's own subtitle tracks (text such as
SRT, ASS and MP4 text, or DVD/Blu-ray picture subtitles) and any `.srt` file next
to it with the same name, such as `Film.srt` or `Film.en.srt`. They start off;
choose them in the menu or with S, and each video remembers the choice. *Subtitles
for new videos* turns on the first option automatically.

**VCR text.** Like a video recorder, the picture shows green **PLAY ►**, **PAUSE**,
**FF ►►**, **REW ◄◄** and **STOP** in the top corner, drawn through the CRT. Turn it
off with *Videos → VCR → On-screen text*. Pausing for the menu stays quiet. The
VCR under the TV shows the tape counter and a play, pause, FF or REW symbol.

**Tape look.** *Videos → VCR → Tape look* (also in the Start menu) plays videos as if from a VHS tape:
softer detail with the recorder's edge sharpening, smeared and late colour, wobbling
lines and a torn bottom edge, with noise bars rolling through while you fast-forward
or rewind. *Worn VHS* adds more noise, short dropouts and a shaky pause. The VCR's
text stays clean on top, as a real recorder draws it after the tape.

**VCR sounds.** The recorder clunks as a video starts, pauses, resumes and stops, and
its motor whirs while you fast-forward or rewind. They follow the game volume; turn
them off with *Videos → VCR → Mechanism sounds*.

**Finding your place.** Each video remembers where you stopped (not in the first
10 seconds or the last 30) and offers **Continue** or **Start from the beginning**.
The newest part-watched videos appear under **Continue watching**, at the top
of the video list. **Search videos…** finds a video
anywhere in your folder by part of its name (with a keyboard, Ctrl+F searches as
you type). Video rows show a small picture from about a tenth of the way in, made
in the background the first time the list is shown.

Known limits: HDR videos are shown without tone mapping and can look washed out,
and very large libraries list 50 videos per page.

## Audio and saves

The core supplies console frame rate and sample rate. NTSC and PAL use those
values rather than an assumed 60 Hz. Video is uploaded as RGBA with nearest
sampling on the existing 4:3 curved mesh. Scanline/mask density follows source
dimensions. The host handles RGB565, 0RGB1555, XRGB8888, padded rows and duplicate
frames. Core execution and state operations happen on one main thread.

Stereo PCM is fed to Godot's generator in native C++; the generator has a 100 ms
capacity. Actual queued latency depends on pacing and the device's output path.
Pause and load-state operations recreate playback to discard old queued samples.
Catch-up is bounded; console lag and audio overflow produce warnings instead of
silently accumulating an unlimited backlog. Headless checks skip the audio output
queue while still testing the core's audio callback data.

SRAM is saved every ten seconds, on game switching and on normal exit. Save
files are stored under `user://saves/`, keyed by full ROM SHA-256 so identical
filenames cannot mix cartridge data. File replacement uses a temporary write and
rename. Slot-0 states carry the ROM hash and core identity; mismatches are rejected.
States can be core-version dependent. An existing state file can be overwritten
by an explicit quick save, as expected.

In scripted Windows development, this directory is:

```text
tools/userdata/Godot/app_userdata/CRT XR/saves/
```

In a normal Linux export, Godot's user-data path is generally:

```text
~/.local/share/godot/app_userdata/CRT XR/saves/
```

## Building dependencies

Sources are pinned; the setup script refuses to switch a dependency checkout
with local changes:

```powershell
./scripts/setup-emulation.ps1
```

Then in WSL, with Docker running:

```bash
cd /mnt/d/git/XR-CRT
docker build -f Dockerfile.emulation -t crt_xr-emulation-build .
docker run --rm -v "$PWD:/work" crt_xr-emulation-build
```

The container builds the Godot C++ extension and Snes9x core for Linux x86-64 and
Windows x86-64, runs native Linux host tests, and generates an original test ROM
under ignored `build/`. For one target, append `bash scripts/build-emulation.sh
linux` or `windows` to the `docker run` command. On this machine's WSL rootless
Docker setup, `systemctl --user start docker` may be needed after a cold start.

Artifacts are in `extensions/bin/` and `cores/`. Windows C++ runtime libraries are
linked statically; the Windows DLL is not used by Linux. Dependency licenses are
copied alongside the builds; see [third-party sources](../THIRD_PARTY.md).

To export the Linux application from Windows afterward:

```powershell
./scripts/export-linux.ps1
```

It packages the matching Linux extension, core, launcher and licenses into
`dist/linux/`. The existing head-tracking helper must also be built with
`scripts/build-linux.sh` as described in the main README. Transfer the **whole
folder**, including `cores/` and the extension `.so`, when the Deck is available.

## Verification and remaining work

Native host tests cover pixel formats/pitch, duplicate frames, both PCM callback
forms, input, legacy core options, state round-trip, invalid state and SRAM size.
They also execute the actual Snes9x core against an original 128 KiB diagnostic
ROM: the backdrop animates, holding B turns it red, and SRAM receives a known
byte. This program contains no third-party assets and is generated from the
CC0 source at `tests/make_probe_rom.py`.

Application tests run on Windows headlessly and with the GPU, and on the exported
Linux application in WSL. They cover texture binding to the CRT, pacing metadata,
pause, states, keyboard input, SRAM and reloading. The Windows rendered edge test
checks black borders in **each** eye and an unobscured centre.

Deck gameplay, audible sound with a supplied game, controller mapping and
sustained performance remain hardware tests. The diagnostic ROM intentionally
does not synthesize a tone. No commercial cartridge compatibility is claimed
from this limited diagnostic program. Per-eye menus pass local GPU/controller
checks; the automatic KDE display launcher is prepared but needs a hardware
check. Audio-clock tuning and Gaming Mode remain further work. See
[display setup](display-setup.md).

## Dreamcast (development)

The development build adds Flycast through the existing library and Emulation
settings pages. Steam Deck game compatibility and full SBS performance still
require hardware acceptance; this does not describe existing beta.15 downloads.

Use `dreamcast`, `segadreamcast` or `dc` folders. GDI descriptors stay beside
all their track files; the library hides tracks and playlist members. CHD is
recommended for a single-file disc. CDI is also supported. Multi-disc games use
an `.m3u` playlist and the existing **Change disc** action. Dreamcast archives,
Naomi/Atomiswave, light guns and multiplayer are outside this integration.

Native 640×480, 4:3 and normal per-triangle transparency are the defaults.
Input preview is disabled. **Games → Console settings → Dreamcast** exposes internal
resolution (up to 960×720), transparency and Audio DSP with existing reset and
per-game inheritance controls. Leave native resolution on Steam Deck until
performance has been checked in the full room/SBS setup. Rendering stays on the
core worker thread; threaded rendering inside Flycast is disabled, with its
vblank pacing option enabled so each host step advances one console vblank.

The left stick, face buttons, Start and proportional L2/R2 use the existing
controller layout editor. Dreamcast A/B/X/Y use the bottom/right/left/top buttons.
Trigger pressure follows remapping; digital controls mapped to triggers press
them fully. R3 and the menu chord retain their usual roles.

Flycast can use its HLE BIOS. An optional user-supplied `dc_boot.bin` is found
in normal BIOS locations, directly or under `dc/`, and staged into the core's
writable `dc` directory. BIOS setup never replaces VMU or NVRAM files. Flycast
manages shared VMUs under `user://saves/dreamcast/flycast/dc/`; keep the entire
directory when backing up. Save-state slots and automatic resume use existing
per-game paths. In-game VMU saving, disc swaps and suspend/resume need Deck
acceptance with representative games.

Validation commands (use an isolated Godot user-data directory):

```text
python tests/make_dreamcast_probe.py
godot --headless --path . --script tests/dreamcast.gd
godot --path . --script tests/flycast_runtime.gd
```

The original CC0 SH-4 ELF checks startup, vblank execution, state restore and
reset. It does not exercise game graphics or establish compatibility or Deck
speed. Windows real-core smoke checks and the settings visual review pass;
Linux and Windows cores are built from pinned source with recorded hashes.

### Tech Romancer timing investigation (3 November 2026)

On the Steam Deck, an isolated 640×480 Tech Romancer benchmark measured 1,200
steps after 1,200 warm-up steps, using fresh test saves and no room rendering.
Normal settings averaged 4.080 ms per core step (95th percentile 6.848 ms,
maximum 11.920 ms); none exceeded 16.7 ms. GPU readback, included in step time,
averaged 1.314 ms (95th percentile 2.879 ms). Disabling DSP averaged 4.071 ms;
disabling DSP plus fast transparency averaged 4.078 ms. This sequence provides
no evidence for reducing those quality defaults. It does not reproduce a
controlled fight or establish combined room/SBS performance.

The host now follows the core's live refresh rate when presenting frames,
instead of retaining its initial load-time rate after boot/state timing changes.
A focused timing regression and the main-library card regression pass on Deck.
Dreamcast's missing library-card metadata is fixed, with a fallback for future
registered systems. Full-scene profiling and reducing synchronous GPU readback
remain the next performance investigations; no zero-copy or asynchronous
readback implementation is claimed here.

### Floating VMU LCD

**Games → Dreamcast VMU** controls the first player's first VMU LCD. It is enabled by
default, appears only after the game sends LCD data, and floats below/in front
of the TV. Look down with head tracking to see it. Position is relative to the
TV, so it follows TV placement and scale while remaining anchored in the room.
Horizontal position, vertical position, distance in front of the TV and display
width use the existing sliders, reset and preview controls. These preferences
are global and are saved with setups. The panel remains available while paused;
leaving Dreamcast clears the old LCD.

The LCD retains 48×32 pixels with nearest filtering and muted monochrome colours.
It is separate from the CRT image and does not receive scanlines/composite
processing. Hidden panels do not poll the core; visible panels poll at most
30 times a second and upload only changed images. Two small unlit quads draw
the LCD and bezel, with no extra viewport or shadow pass.

The pinned Flycast source is patched by
`scripts/core-patches/flycast-vmu-lcd.patch`. An optional `retro_crt_xr_vmu_lcd`
export returns decoded LCD bytes independently of Flycast's in-picture overlay
settings. Access is locked and copied on the core thread. Older/unpatched cores
return no LCD. The patch is included and hashed in each core's build evidence
and corresponding-source materials. This displays a VMU attached to the running
Dreamcast; standalone VMU games and additional player/slot selection are not
included.

Deck validation: Tech Romancer supplied a readable 48×32 logo through the new
channel, and a VMU A1 save file was created in the isolated test folder. LCD
polling averaged approximately 57 microseconds per call over 3,000 polls. A
controller-port regression now checks all advertised ports are initialised:
Flycast waits for all four before configuring expansion devices, so sending
only ports 0 and 1 prevented VMU attachment in the original integration.
