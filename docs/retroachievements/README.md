# RetroAchievements in CRT XR

Phases 0 and 1 of `docs/research/RETROACHIEVEMENTS-RESEARCH.md`: **Casual mode
only**, for the cartridge consoles whose cores RetroAchievements accepts.

## Consoles

SNES (Snes9x), Game Boy and Game Boy Color (Gambatte), Game Boy Advance (mGBA),
Mega Drive, Master System and Game Gear (Genesis Plus GX), PC Engine HuCards
(Beetle PCE Fast), Atari 2600 (Stella), Atari Lynx (Beetle Lynx), Neo Geo
Pocket (Beetle NeoPop) and Vectrex (vecx). The list is
`RetroAchievements.console_ids()` (native) and `CONSOLES` in
`scripts/achievements/retro_achievements.gd`. NES and PlayStation are left out
(RetroAchievements marks Nestopia and PCSX ReARMed unusable); Sega CD, N64,
Dreamcast, PSP and arcade wait for phase 2.

## How it fits together

| Part | File | Job |
|---|---|---|
| rcheevos v12.5.0 | `native/emulation/third_party/rcheevos/` | Vendored, MIT. Built as plain C (`crt_xr_rcheevos`), 3DS decryption left out. |
| Memory maps | `libretro_host.cpp` | `SET_MEMORY_MAPS` deep-copied (address-space names too), cleared with the game; `SET_SUPPORT_ACHIEVEMENTS` accepted. |
| Engine | `achievements_engine.cpp` | rc_client without Godot: Casual forced on (rcheevos starts in Hardcore), requests queued for the caller, events as JSON, memory through `rc_libretro` (the core's map, else SYSTEM_RAM and SAVE_RAM), built lazily with the console the server names (GB vs GBC). |
| Godot class | `achievements.cpp` | `RetroAchievements`, one for the whole session. |
| Frames | `retro_core.cpp` | `attach_achievements` borrows it for one game; `do_frame` after real frames only: `run_frame(buttons, true)` in the sync loop, every batch and stream frame. Preview, rewind and restore frames never count. Released before the core closes. |
| App | `scripts/achievements/retro_achievements.gd` | HTTP one request at a time, user agent, sign-in, hashing on the worker pool, unsent unlocks, offline replies, badges, chime. |
| Notice | `scripts/achievements/achievement_notice.gd` | A SubViewport the game passes through **only while a notice shows**: the bar is part of the picture, so it has the tube's look in the room, flat view and screenshots. Text at ~1024 px across; the CRT keeps the game's line count (`raster`). |
| Menu | `scripts/ui/menu_achievements.gd` | Settings › Games › RetroAchievements, and the game page's Achievements reading. |
| States | `emulation_session.gd` | rcheevos progress in save states, resume points (`achievements` field of the `.rst` envelope) and beside each rewind state; reset follows a game reset. |

## User agent

`CRT-XR/X.Y.Z.B (<OS> <version>) <core>/<version> rcheevos/12.5`, for example
`CRT-XR/0.1.0.15 (Linux 6.11) Snes9x/1.63 rcheevos/12.5`.

The version must be numeric and must only ever rise. **B** is the beta number
(1-89), 90 + n for release candidate n, and 100 for the release:
0.1.0-beta.15 → 0.1.0.15, 0.1.0-rc.2 → 0.1.0.92, 0.1.0 → 0.1.0.100,
0.1.1-beta.1 → 0.1.1.1. Betas past 89 would break this: don't. (Tested in
`tests/retro_achievements.gd`.)

## Sign-in and what is kept

The password goes into one `login2` request and nowhere else: the prompt shows
dots, the field is emptied the moment it is submitted, and it is never written
or logged. `user://retroachievements/retroachievements.cfg` keeps the username,
token and two options. A token RetroAchievements refuses is forgotten and the
page says "Sign in again". Sign out deletes it.

## Offline

- Every unlock is written to `user://retroachievements/unsent-unlocks.json`
  when it happens and removed when the server confirms it (or says it already
  has it). Unlocks from earlier runs are re-sent with
  `rc_api_init_award_achievement_request` and the seconds since the unlock,
  at sign-in and every five minutes; rcheevos retries the current run's itself.
- Successful replies to `achievementsets`, `startsession` and token `login2`
  are kept in `user://retroachievements/replies/`. With no connection, those
  replies let a game played online before start with its achievements.
- A game page's list is kept in `user://retroachievements/games/` and shown,
  marked "as last seen online", when the server can't be reached.

## Tests

- `crt-xr-achievements-test` (native, run by `scripts/build-emulation.sh`):
  the fixture core and canned replies; unlock from work RAM with and without a
  memory map, resend, progress, another game's list, detach.
- `tests/retro_achievements.gd` (`python scripts/test-beta.py retro_achievements`):
  the app with Snes9x and the probe cartridge against a fake server; sign-in,
  token only, identification, an unlock from cartridge RAM, the notice in the
  picture, unsent unlocks across a "restart", save-state progress, game page,
  offline start, sign out.

## Check on the Deck (needs a real account)

Not done in development: it needs the owner's RetroAchievements account.

1. Settings › Games › RetroAchievements › Sign in. Type the username, then the
   password (dots). The page says "Signed in as …".
2. Check `retroachievements.cfg` holds a token and no password.
3. Start a SNES or Mega Drive game with achievements (an early one, for
   example Super Mario World's first level). A note shows on the TV: the
   title and "n of m achievements".
4. Earn an achievement: the bar with its badge, points and chime appears in
   the picture, and the unlock shows on your RetroAchievements profile as
   Casual (softcore).
5. Turn Wi-Fi off, earn another (or replay a game you've started online),
   quit CRT XR, turn Wi-Fi on, start it again: the unlock reaches the profile
   within five minutes.
6. Y on a game in the library: its page has an Achievements reading.
7. With Reduce input delay on (the default), play for a while and check no
   unexpected unlocks appear.

## Not done (later phases)

Hardcore (from about April 2027, with RAdmin's approval: the gates in the
research doc's section 4), leaderboards and rich-presence display, trackers
and challenge indicators on screen, disc consoles (a CHD reader), disc
swapping, a per-game list in the pause menu, an Activity-hub chip for
connection trouble. Drafts for the owner: `PRIVACY-POLICY-DRAFT.md`,
`RADMIN-EMAIL-DRAFT.md`.
