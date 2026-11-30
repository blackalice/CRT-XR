# RetroAchievements in CRT XR: research

30 November 2026 · branch `room-atmosphere` at `25e601e` · code and web docs read only, nothing changed or tested on hardware.

The idea: sign in to RetroAchievements (RA) once with the controller, then earn achievements in CRT XR's games, with unlocks shown on the CRT in the 90s style.

Terms: RA renamed "Softcore" to **Casual** in 2026. This doc uses Casual. Hardcore is the competitive mode.

---

## Verdict

**Casual is feasible now. Hardcore is blocked for months, and partly by things outside our control.**

- **Casual mode needs no approval.** The server accepts unlocks from any client. If it does not recognise the client, it turns hardcore unlocks into casual ones ([rc_client integration guide](https://github.com/RetroAchievements/rcheevos/wiki/rc_client-integration): "the server will turn hardcore unlock requests into softcore unlock requests"). So a Casual-only build works without asking anyone.
- **Hardcore needs RA's approval, and three things block it:**
  1. **The six-month rule.** "The emulator, or the parent it was forked from, must have been publicly available for at least 6 months", counted from the first public release ([Hardcore Compliance Requirements](https://docs.retroachievements.org/general/hardcore-compliance-requirements.html)). CRT XR's first public release was 0.1.0-beta.6 on **18 October 2026** (`gh release list`). The earliest date to apply is therefore about **18 April 2027**. Whether a libretro *frontend* counts as "the emulator" is an open question for RA.
  2. **Validation by RAdmin.** The guide says: "Please contact RAdmin to have your client validated for hardcore support." That needs a unique user agent, a privacy policy and a licence list (see section 2).
  3. **No privacy policy exists.** The compliance page requires one that is easy to find and states retention periods, server locations and GDPR handling.
- **16 of CRT XR's 22 systems (counting MAME separately) run cores RA accepts.** The cartridge consoles mostly do. NES (Nestopia) and PS1 (PCSX ReARMed) use cores RA marks as unusable. GameCube, Wii and PS2 run libretro builds RA does not support (Dolphin libretro, LRPS2). MAME is never supported. Details are in section 3.
- **The native host needs one real addition: memory maps.** `LibretroHost::environment` ignores `RETRO_ENVIRONMENT_SET_MEMORY_MAPS` (`native/emulation/libretro_host.cpp:338–443`). Without it, rcheevos can only see each core's `SYSTEM_RAM` and `SAVE_RAM`. Eight of the pinned cores publish maps (`cores/sources/`: mGBA, Gambatte, Genesis Plus GX, Beetle PCE Fast, Mupen64Plus-Next, FinalBurn Neo, PCSX ReARMed, Dolphin). GBA and Sega CD in particular cannot be read correctly without them.
- **Rewind, state loading and automatic resume clash with Hardcore.** They are fine in Casual if each restore also restores rcheevos' own progress. In Hardcore, rewind and state loading must be off, and **a resumed session must drop to Casual**.
- **Input preview is not banned by any published rule.** RetroArch does not turn run-ahead off in hardcore. CRT XR's separate preview core never touches the playing core, so it should be acceptable. Confirm with RAdmin before relying on it.

**Recommendation:** build a Casual-only first phase for the cartridge consoles RA accepts. Write the privacy policy and user agent now. Apply for Hardcore from April 2027.

---

## 1. rcheevos: the library

| Item | Finding |
|---|---|
| Repository | <https://github.com/RetroAchievements/rcheevos> |
| Current version | **v12.5.0**, 14 September 2026 (GitHub releases API). v12.4.0 was 23 July 2026. |
| Licence | **MIT** ("Copyright (c) 2018 RetroAchievements.org"). It fits CRT XR's MIT code with no new obligations beyond keeping the notice in `THIRD_PARTY.md`. |
| Language | Plain C. It compiles into the existing GDExtension (`native/emulation/CMakeLists.txt`). |
| Network | None. "rcheevos does *not* provide HTTP network connections." The host makes every HTTP call. |
| Recommended branch | `master` (the last release). Pin a tag the same way the cores are pinned. |

### The rc_client API (what the host calls)

Source: [rc_client integration](https://github.com/RetroAchievements/rcheevos/wiki/rc_client-integration) and `include/rc_client.h` at v12.5.0.

| Step | Call | Host's job |
|---|---|---|
| Create | `rc_client_create(read_memory, server_call)` | `read_memory(address, buffer, num_bytes, client)` returns bytes read. `server_call(request, callback, data, client)` does a GET or POST (POST when `request->post_data` is set) and must always call back. |
| User agent | (none in rcheevos) | Set the `User-Agent` header inside `server_call`. |
| Sign in | `rc_client_begin_login_with_password`, then `rc_client_begin_login_with_token` on later starts | Store the **username and token** from `rc_client_get_user_info`. "Don't store the password." |
| Load game | `rc_client_begin_identify_and_load_game(client, console_id, path, rom, rom_size, cb, ud)` | Pass the console ID and, for cartridges, the ROM bytes. |
| Per frame | `rc_client_do_frame` after every **real** emulated frame, including fast-forward frames | Must run where the core's memory is safe to read. |
| Paused | `rc_client_idle` about once a second | Keeps retries and pings going. |
| Disc swap | `rc_client_begin_identify_and_change_media` | Called from **Change disc**. |
| Reset | `rc_client_reset` | On every game reset, and after an `RC_CLIENT_EVENT_RESET`. |
| States | `rc_client_progress_size`, `rc_client_serialize_progress`, `rc_client_deserialize_progress` | Store rcheevos progress inside each save state. Restore it on every state load **and every rewind step**. Pass NULL when a state has none. |
| Hardcore | `rc_client_set_hardcore_enabled` | Turning it on raises `RC_CLIENT_EVENT_RESET`. The game must restart. |
| Pause | `rc_client_can_pause(client, NULL)` | In Hardcore, it refuses rapid pausing. While paused, cover the picture with "a surface that is at least 70% opaque". |
| Events | `rc_client_set_event_handler` | Achievement triggered, leaderboard started/failed/submitted, tracker show/update/hide, challenge and progress indicators, game completed, reset, server error, **disconnected / reconnected** (`rc_client.h:826–827`). |

Unlocks that fail to send are queued and retried during `do_frame` and `idle`. `RC_CLIENT_EVENT_DISCONNECTED` means "an unlock request could not be completed and is pending". As far as the header shows, the queue lives in memory only. The compliance page requires that "unlocks made offline are cached securely and sync when connectivity returns". **Keeping unlocks across a restart is therefore the host's job.**

### rc_libretro: helpers for libretro hosts

`src/rc_libretro.c` is in the same repository and MIT licensed. RetroArch uses it. CRT XR should too.

- **Memory.** `rc_libretro_memory_init(regions, mmap, get_core_memory_info, console_id)` builds the address map. It uses the core's `retro_memory_map` (from `RETRO_ENVIRONMENT_SET_MEMORY_MAPS`) when there is one. Otherwise it falls back to `retro_get_memory_data(RETRO_MEMORY_SYSTEM_RAM)` and `SAVE_RAM`, and fills unmapped regions with nulls. `rc_libretro_memory_read` then serves `read_memory`.
- **Disallowed core options.** `rc_libretro_get_disallowed_settings` and `rc_libretro_is_setting_allowed` list option values banned in Hardcore. Those that touch CRT XR's cores:

| Core | Banned in Hardcore | CRT XR today |
|---|---|---|
| Snes9x | `snes9x_region=pal`, layer and clip/transparency switches off | **Region** offers PAL (`plugins/snes/plugin.json:20`) |
| Genesis Plus GX | `region_detect=pal`, Game Genie / Action Replay lock-on | **Region** offers Europe (`plugins/sega/plugin.json:21,41,61,85`) |
| PCSX ReARMed | `psxclock` below 55, `region=pal` | Not exposed, as far as seen |
| FinalBurn Neo | cheats, UNIBIOS, CPU under 100%, patched romsets | Not exposed, as far as seen |
| Flycast | `reicast_sh4clock` below 200 | Not exposed, as far as seen |
| PPSSPP | `ppsspp_cheats=enabled` | Not exposed, as far as seen |
| Dolphin | `dolphin_cheats_enabled` | Not exposed |

  In Hardcore, `GET_VARIABLE` must refuse banned values. Automatic region stays fine.
- **Systems.** `rc_libretro_is_system_allowed` blocks some core/console pairs (today only Mesen-S for Game Boy).
- **Disc sets.** `rc_libretro_hash_set_*` hashes each disc of an `.m3u` for disc swaps.

### rc_hash: identifying the game

RA identifies a game by a hash of its contents, using a different method per console ([Game Identification](https://docs.retroachievements.org/developer-docs/game-identification.html)). `rc_hash_generate` and `rc_client_begin_identify_and_load_game` handle this:

| Console | Method | Notes for CRT XR |
|---|---|---|
| NES | MD5, skipping a 16-byte iNES header | rcheevos does it |
| SNES | MD5, skipping a 512-byte copier header | `game_identity.gd:111` already does the same skip for its own SHA-1 |
| Mega Drive, SMS, GG, GB/GBC, GBA, 2600, NGP, Vectrex | MD5 of the whole file | — |
| Lynx | MD5, skipping a 64-byte `LYNX` header | — |
| PC Engine HuCard | MD5, skipping a 512-byte header | PCE CD is a separate method |
| N64 | MD5 of the big-endian (`.z64`) form | rcheevos converts `.v64`/`.n64` |
| Sega CD, PS1, PS2, PSP, Dreamcast, GameCube, Wii | Custom: boot files read from the disc | Needs a disc reader for each format |
| Arcade | MD5 of the **filename without extension**, case-sensitive (`galaga.zip` → `galaga`) | Pass the original set name, not a cache name |

How the formats CRT XR accepts map onto this:

- **Zipped cartridges.** Hash the bytes, not the `.zip`. rc_hash treats any `.zip` path as **Arcade** by extension (`src/rhash/hash.c:1296`), so a zipped SNES game would hash wrongly. Always pass the console ID and the ROM buffer. The host already reads cartridges into `LibretroHost::rom` before `retro_load_game` (`libretro_host.cpp:205–212`). For `need_fullpath` cores, pass the unpacked file in `user://cache/content`.
- **cue/bin, iso.** rcheevos' default CD reader handles these.
- **CHD.** The default reader cannot open CHD. RetroArch supplies its own CD reader built on libchdr (`cheevos/cheevos.c:1386–1389`). CRT XR would need the same. libchdr is BSD-3-Clause.
- **RVZ/WIA (GameCube, Wii) and CSO (PSP).** RetroArch adds custom file readers for these (`cheevos.c:2157–2173`). Only needed if those consoles are ever in scope.
- **PS1 zips unpacked in the background.** Hash after unpacking, from the cue. This already happens before the core loads.
- **m3u playlists.** rcheevos v12.5.0 hashes the first disc and handles cue/m3u fallbacks.

### How RetroArch does it

From `cheevos/cheevos.c` and `runahead.c` (libretro/RetroArch master):

- It calls `rc_client_do_frame` from `rcheevos_test()` once per real frame in the run loop. When no memory is mapped, it calls `rc_client_idle` instead.
- It builds memory from the stored `SET_MEMORY_MAPS` descriptors through `rc_libretro_memory_init` (`cheevos.c:173–190`).
- Entering Hardcore turns slow motion off, cancels cheats, stops rewind and blocks state loading (`cheevos.c:925–1010`). It checks every core option against `rc_libretro_is_setting_allowed` (`:1139`).
- Its user agent names the frontend, OS and core, for example `RetroArch/1.x (Linux) snes9x_libretro/1.63`.
- **`runahead.c` has no hardcore check at all**, so run-ahead, including its second-instance mode, stays on in Hardcore.

---

## 2. RetroAchievements' rules for clients

Primary sources:
- **Hardcore Compliance Requirements**: <https://docs.retroachievements.org/general/hardcore-compliance-requirements.html>. Last edited about five months ago; it includes the Casual rename.
- **rc_client integration guide**: <https://github.com/RetroAchievements/rcheevos/wiki/rc_client-integration>
- **Emulator Support and Issues**: <https://docs.retroachievements.org/general/emulator-support-and-issues.html>
- **Unsupported Emulators and Cores**: <https://docs.retroachievements.org/developer-docs/unsupported-emulators-and-cores.html>

### Approval

- **There is no approval for Casual.** An unknown client works, and its hardcore unlocks are recorded as casual ones.
- **Hardcore approval** comes from RAdmin (RA's admin team). No published form or procedure was found. The guide just says to contact RAdmin. After approval, a client is listed on the Downloads page and on Emulator Support and Issues. The current libretro frontends listed there are RetroArch, RALibRetro, Firelight, Manic EMU and Delta.
- **Eligibility:** six months of public availability, as described in the Verdict.
- **RA can re-evaluate approved clients and remove them.** Forks do not inherit approval. For example, NetherSX2 needed its own approval.

### User agent

- Format: `EmulatorName/v1.0.0 (OSName 10.0) core_name/v0.5.0`. The name has no spaces. The version must be numeric and increasing. The core segment is optional but "strongly advised for multi-core emulators".
- If the header is missing or unrecognised, or no numeric version can be read from it, hardcore unlocks become casual ones.
- **Auto-fail:** "Identifying to the server with a non-unique user agent" and any undisclosed history of using another client's agent.
- CRT XR's agents today are `CRT XR/1.0` (`scripts/audio/music_player.gd:442`, which has a space) and `CRT-XR/0.1.0-beta.15 (+url)` (`scripts/content/box_art_fetch.gd:266`). The music player's has a space, so it fails. `CRT-XR` has none, so it already fits the name rule; use it everywhere, for example **`CRT-XR/0.1.0.15 (Linux) snes9x/1.63`**. The version must be numeric and must **keep rising, including from the last beta to 0.1.0 final**: pick a scheme (for example a build number that only goes up) before the first request. Never send RetroArch's agent.

### What Hardcore must disable

From the compliance page (section B) and the integration guide:

| Feature | Rule | CRT XR's feature |
|---|---|---|
| Loading save states | "Loading save states always blocked." Saving is allowed. | Four state slots: **load must be greyed out** |
| Rewind | Disabled | Left trigger rewind (`emulation_session.gd:536–566`): **off** |
| Slow motion, frame advance | Disabled | None found |
| Fast forward | **Allowed** ("fast forward is okay") | Right trigger ×3 (`emulation_session.gd:125,472`): keep, but call `do_frame` on every fast frame |
| Cheats, Game Genie, lock-on devices | Disabled; widescreen hacks are exempt | None in CRT XR; GPGX lock-on option must stay off |
| Resume / quick resume | "A resumed session must drop to Casual." | **Automatic resume points** (`load_auto_async`, `auto_path`): see section 4 |
| Switching Casual → Hardcore | Only with a full game reset | Settings toggle must restart the game |
| Switching Hardcore → Casual | Allowed mid-session | — |
| Memory editors, debuggers, scripting, TAS, input playback | Prohibited | Test env vars such as `CRT_XR_TEST_RESUME` must be ignored when signed in to Hardcore |
| Rich presence, leaderboards | Cannot be disabled in Hardcore. Leaderboard pop-ups can be hidden. | Must be built |
| Pausing | `rc_client_can_pause`; picture covered ≥70% | The pause menu must cover the TV picture |
| Hardcore status | Must be visible during play, for example a message at game start | On-CRT banner |
| Offline unlocks | Cached securely, synced later | Persist the queue (section 4) |

### Run-ahead and the input preview core

- No published RA rule mentions run-ahead, input preview or a second instance.
- RetroArch, the main approved libretro frontend, leaves run-ahead on in Hardcore (`runahead.c` has no hardcore check).
- CRT XR's **separate preview core** (`docs/input-latency.md`) loads the playing core's state into a *second library* each frame and throws its frames away. The playing core is never rewound, and rcheevos would only read the playing core. Nothing the player sees has been gained from a loaded state.
- The **same-instance preview** (Snes9x only, used when Separate preview core is off; `emulation_session.gd:852–887`) does rewind the playing core after every frame. It is safe only if `rc_client_do_frame` never runs on the throwaway frames (section 4).
- **Status: not prohibited. Confirm in writing with RAdmin when applying.** Until then, Hardcore could force the separate preview, or preview off, to be cautious.

### Other approval items

- **Licence list:** "publish or make accessible a list of every shipped FOSS core, its license, and upstream links". `THIRD_PARTY.md` and `docs/CORE-DISTRIBUTION.md` are close. Check they are reachable from the app or download page.
- **Monetisation:** none, so the non-commercial FBNeo/MAME clause does not bite.
- **RAIntegration DLL** (the Windows developer toolkit): optional. Without it, RA shows a notice on the Downloads page.
- **Save states should store hit counts.** That is the rcheevos progress blob, which costs nothing extra once built.

---

## 3. Per-console coverage

RA's verdict on the exact core CRT XR ships decides each console. Sources: [Unsupported Emulators and Cores](https://docs.retroachievements.org/developer-docs/unsupported-emulators-and-cores.html) (❌ unusable, ❓ untested) and libretro's [memory monitoring table](https://docs.libretro.com/guides/memorymonitoring/).

| Console | CRT XR core | RA has the console | Core for RA | Core publishes memory maps (pinned source) | Phase |
|---|---|---|---|---|---|
| SNES | Snes9x (current) | Yes | ✅ preferred (only the 2002–2010 forks are ❌) | No: `SYSTEM_RAM` + `SAVE_RAM` | 1 |
| Game Boy / Color | Gambatte | Yes | ✅ preferred | Yes | 1 |
| Game Boy Advance | mGBA | Yes | ✅ | Yes (IWRAM + EWRAM; needed) | 1 |
| Mega Drive | Genesis Plus GX | Yes | ✅ preferred | Yes | 1 |
| Master System, Game Gear | Genesis Plus GX | Yes | ✅ | Yes | 1 |
| Atari 2600 | Stella | Yes | ✅ | No: `SYSTEM_RAM` | 1 |
| Atari Lynx | Beetle Lynx | Yes | ✅ (only Gearlynx/Holani are ❓) | No: `SYSTEM_RAM` | 1 |
| Neo Geo Pocket / Color | Beetle NeoPop | Yes | ✅ | No: `SYSTEM_RAM` | 1 |
| Vectrex | vecx | Yes | ✅ | No: `SYSTEM_RAM` | 1 |
| PC Engine (HuCard) | Beetle PCE Fast | Yes | ✅ for HuCard. CD is ❌ for Beetle PCE; CRT XR has no PCE CD. | Yes | 1 |
| Sega CD | Genesis Plus GX | Yes | ✅ | Yes (needed), plus a CHD reader | 2 |
| Nintendo 64 | Mupen64Plus-Next (GL) | Yes | ✅ on libretro's list; GLES builds ❓ on RA's | Yes | 2 |
| Dreamcast | Flycast | Yes | ✅ (GLES2 build ❓) | No: `SYSTEM_RAM` | 2 |
| PSP | PPSSPP libretro | Yes | ✅ (rcheevos 12.4 added extended PSP RAM) | No: test on the Deck; plus a CSO reader | 2 |
| Arcade (CPS-1/2/3, Neo Geo…) | FinalBurn Neo | Yes ("Arcade") | ✅ ("AES bios is required for many Neo Geo achievements") | Yes | 2 |
| **NES** | **Nestopia** | Yes | **❌** "Does not map SRAM", no FDS RAM | — | Swap core: FCEUmm or Mesen |
| **PlayStation** | **PCSX ReARMed** | Yes | **❌** "BIOS are not required for this core and will zero out the Kernel RAM"; libretro says "use at your own risk" | — | Swap core: SwanStation or Beetle PSX |
| GameCube | Dolphin libretro (`b93001e`) | Yes (since 2024) | **❌** (only standalone Dolphin is approved) | — | Out of reach |
| Wii | Dolphin libretro | Yes (since 19 March 2026) | **❌** | — | Out of reach |
| PS2 | LRPS2 | Yes | **❌** "Still in alpha state", "Does not expose memory" | — | Out of reach |
| MAME sets | MAME | (Arcade) | **❌** "Support is not likely to ever be possible" | — | Never |

**Summary:** 11 consoles in Phase 1 (cartridges only). Five more in Phase 2: Sega CD, N64, Dreamcast, PSP and FBNeo Arcade, which need disc readers, Deck testing on the hardware-thread path, or locked options. NES and PS1 each need a different core. GameCube, Wii, PS2 and MAME are out of reach while CRT XR uses these libretro builds.

Swapping NES or PS1 cores has knock-on costs:
- Nestopia is the one GPL core linked in-process (`LICENSING.md`).
- PCSX ReARMed's audio and preview behaviour is measured in `docs/input-latency.md`.
- An achievements-only second core per console is possible, but doubles the testing.

---

## 4. Fitting it into CRT XR's code

### Where the native hooks go

rcheevos belongs in the native extension, next to the playing core, because:
- `read_memory` must run on the core's thread between frames.
- Hardware consoles run their frames on a worker thread (`RetroCore::stream_loop`, `native/emulation/retro_core.cpp:102`).

| Hook | Place | Notes |
|---|---|---|
| Memory maps | `LibretroHost::environment`, a new `case RETRO_ENVIRONMENT_SET_MEMORY_MAPS` (`libretro_host.cpp:338`) | Deep-copy the descriptors; the core may free its array. Clear them in `close_game`. Also accept `RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS` (a core's own statement; both are defined in `third_party/libretro/libretro.h:1534,1664`). |
| `get_core_memory_info` | Wraps the existing `fn_get_memory_data` / `fn_get_memory_size` (bound at `libretro_host.cpp:156`) | Already used for SRAM (`:585–603`). |
| Memory init | After `fn_load_game` succeeds (`libretro_host.cpp:214–218`) and again after the game data arrives | `rc_libretro_memory_init(&regions, &mmap, info_fn, console_id)`. |
| `rc_client_do_frame` | **Not** inside `LibretroHost::step`, and not unconditionally in `RetroCore::run_frame` (`retro_core.cpp:406`) | The real sync loop (`emulation_session.gd:479`) and the same-instance preview's throwaway frames (`:870`) both call `run_frame`. Give `run_frame` a `commit` argument, or add a new bound method: the sync loop commits, `preview_frame` never does. The batch job loop (`retro_core.cpp:363`) and the stream loop (`:165`) always commit. |
| Preview core | `RetroCore::preview_host` (`retro_core.cpp:454–483`) | Never gets an rc_client and is never read. |
| Option guard | `case RETRO_ENVIRONMENT_GET_VARIABLE` (`libretro_host.cpp:357–363`) | In Hardcore, replace banned values (`rc_libretro_is_setting_allowed`) with the core default. |
| Reset | `LibretroHost::reset` (`:306`) | Then `rc_client_reset`. |
| Disc change | `LibretroHost::change_disc` (`:622`) | Then `rc_client_begin_identify_and_change_media`. |
| Progress in states | **Session level**, not `LibretroHost`: save slots, automatic resume and the rewind ring in `emulation_session.gd` (`:543–566`, `:1101`, `:1161`, `:1210`) and `state_store.gd:44–55` | Store `rc_client_serialize_progress` as an extra field of the `.rst` envelope; extra fields are already backward-compatible. Keep it out of `LibretroHost::serialize_into`: `run_preview` copies that state into the preview core (`retro_core.cpp:478`), and the same-instance preview restores it every frame. |

Events (unlocks, trackers, errors) fire on whichever thread ran `do_frame`. They should be copied into a lock-protected queue that GDScript drains each frame, the same pattern as `Stream::pcm`.

### HTTP

`server_call` can hand each request to GDScript, where an `HTTPRequest` node sends it with the CRT XR user agent and passes the reply back through a bound method that runs the rcheevos callback. This keeps TLS in Godot. The RomM plugin (`plugins/romm/romm.gd`) and the box art fetcher (`box_art_fetch.gd:22`, with rate limiting and Retry-After) are the patterns to copy. rcheevos needs no native networking.

### Sign-in, controller first

- RA has **no device-code pairing**, unlike RomM (`romm.gd:589`). Sign-in is a username and password, typed once with the existing on-screen keyboard (`scripts/ui/menu_keys.gd`). The keyboard already has `@ . _ -`; it would need a password mode that hides characters.
- Call `rc_client_begin_login_with_password`. Keep **only** the username and token, in a user-data file beside RomM's state. Never write the password to disk, the log or `core.log`.
- On every start, call `rc_client_begin_login_with_token` in the background. A rejected token clears itself and the menu says "Sign in again".
- A **Sign out** item deletes the token.
- Placement: a new **RetroAchievements** item under Settings → Accounts or Sources, with Activity hub status ("Signed in as …").

### Hardcore toggles

A single `hardcore` flag in `EmulationSession` would gate:
- `speed_input()`: no "rewind" (`emulation_session.gd:536–539`). Fast forward stays.
- The state slots' **Load** items, greyed with the reason shown. **Save** stays.
- **Automatic resume.** When a resume point exists, ask: "Resume (Casual for this session)" or "Start fresh (Hardcore)". Simplest first version: in Hardcore, always start fresh and keep the resume point.
- **Same-instance preview:** off in Hardcore. The separate preview core stays on, pending RA's answer.
- **Core options:** banned values blocked in the menu and in `GET_VARIABLE`.
- **Turning Hardcore on mid-game:** confirm, then reset the game (`rc_client_set_hardcore_enabled` raises the reset event).
- **Pause:** `rc_client_can_pause` before `set_paused(true)` (`emulation_session.gd:959`). Check that the pause menu covers at least 70% of the TV picture.

### Offline

- Already signed in, network down at game start: rcheevos cannot fetch the game's achievement data, so the session runs without achievements. Show a small "RA offline" note and carry on. A later version could cache each game's data (the `fetch_game_data` response) so offline play still evaluates.
- Unlocks that fail mid-game: rcheevos queues and retries them. To meet "cached securely", write the pending queue to disk on `RC_CLIENT_EVENT_DISCONNECTED` and replay it on the next sign-in. How RA wants "securely" done is an open question.
- Follow the Activity hub rules ("never interrupt"): connection trouble shows as the header chip, never as a pop-up over the game.

### The unlock notification

In keeping with the BIOS-style menus (smooth hi-res text over low-res graphics):

- **Where:** drawn on the CRT glass as part of the TV picture, like `show_notice` (`scripts/main.gd:2130`), so it curves and glows with the tube. Never as a floating HUD in the room.
- **Look:** a teletext / on-screen-display style bar along the bottom third: the 64×64 badge (downloaded and cached like box art), the title in hi-res text, "+10 points", and a short chime through the TV speaker (`tv_audio.gd`). About 4 seconds. Several unlocks queue up.
- **Trackers and challenge indicators:** small fixed-width text in a corner of the picture, as the guide asks ("Tracker text should use a fixed-width font").
- **Game start:** a placard with the game's title, "12 of 40 achievements" and **HARDCORE** or **CASUAL**, which satisfies the "status visible during play" rule.
- **Mastery:** a short full-screen "GAME MASTERED" moment, in the same style as the power-on effect.
- **The list:** an Achievements page in the pause menu, built from `rc_client_create_achievement_list`, plus a Game page section using the existing Wikidata/Wikipedia page layout.

---

## 5. Size, risk and phases

### Phases

| Phase | Scope | Rough size | Main risks |
|---|---|---|---|
| **0. Groundwork** (now) | User agent, privacy policy page, licence list reachable from the app, read RA's API terms | 1–2 days | None technical |
| **1. Casual, cartridges** | Vendor rcheevos v12.5.0 into the GDExtension; memory maps; do_frame on real frames; HTTP bridge; sign-in with token; event queue; on-CRT unlock bar and placard; progress in states and rewind; Achievements page. Consoles: SNES, GB/GBC, GBA, MD, SMS, GG, 2600, Lynx, NGP, Vectrex, PCE. | **2–3 weeks**. About 800 lines of C++ and 1,000 of GDScript, plus tests. | Memory-map edge cases per core; event threading in the stream path; hashing zipped and headered ROMs consistently |
| **2. More consoles, Casual** | CHD reader (libchdr) for Sega CD, PS1 CHD, Dreamcast; CSO reader for PSP; FBNeo Arcade with options locked; N64; Flycast and PPSSPP memory maps tested on the Deck | 1–2 weeks | Hardware-thread consoles; Deck performance of hashing large discs (use a worker thread, as `library_lookup.gd:128` does) |
| **3. Hardcore** (from about April 2027) | All the gates in section 4; persistent offline queue; leaderboards and rich presence always on; pause rule; apply to RAdmin | 1–2 weeks of build, plus an unknown wait for review | **RA can refuse** (eligibility of a frontend, user agent, preview core). Each refusal needs fixes and a re-review. |
| **4. Core swaps** (optional) | NES → FCEUmm or Mesen; PS1 → SwanStation or Beetle PSX, for achievements | 1 week each, mostly testing | Preview audio quality and Deck timing need re-measuring for each new core (`docs/input-latency.md`) |

### Risk summary

- **High: Hardcore approval.** It is outside our control, gated by date, and could be refused.
- **Medium: wrong unlocks.** A throwaway preview frame or a rewound frame reaching `do_frame` would give false unlocks. RA treats those seriously, even in Casual. Test with the same-instance preview on.
- **Medium: rate limits.** RA's servers buckled at Dolphin's launch (PC Gamer, 2024). Use one request at a time, honour backoff, and cache badges.
- **Low: licence.** rcheevos is MIT and libchdr is BSD-3-Clause.
- **Low: Deck cost.** `do_frame` evaluates a few hundred conditions per frame, far below the 0.3–1.9 ms preview cost.

---

## Open questions for the user

1. Is **Casual-only** worth shipping first, knowing the Hardcore leaderboard waits until at least April 2027?
2. **Automatic resume** in Hardcore: always start fresh, or ask each time?
3. Should **NES and PS1** move to RA-accepted cores (FCEUmm or Mesen; SwanStation or Beetle PSX), given the GPL and audio work already done on Nestopia and PCSX ReARMed?
4. Who writes and hosts the **privacy policy** (GitHub Pages beside the releases?), and who should be the contact with RAdmin?
5. Should achievements be **on by default after sign-in**, with Hardcore off by default? RA recommends Hardcore on by default but does not require it.

## Recommended first step

Do Phase 0 this week:

1. Settle the user agent (`CRT-XR/<always-rising numeric version> (<OS>) <core>/<version>`).
2. Write a short privacy policy.
3. Email RAdmin with three questions:
   - Does a libretro frontend's six months start at its own first public release (18 October 2026)?
   - Is a separate-instance input preview acceptable in Hardcore?
   - What does "cached securely" require for offline unlocks?

Then spike Phase 1 on one console (Game Boy with Gambatte): add `SET_MEMORY_MAPS`, link rcheevos, sign in, and unlock one achievement in Casual on the Deck with a test account.
