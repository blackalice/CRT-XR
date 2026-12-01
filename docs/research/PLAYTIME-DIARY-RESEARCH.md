# Game memories and playtime diary: research

30 November 2026 · branch `room-atmosphere` at `25e601e` · code read only, nothing changed or tested on hardware.

The idea: a "This week" panel ("You played Metal Slug 3 for 2h"), streaks, first-played dates, a yearly round-up ("Your 2026 on CRT XR"), and perhaps a wall of memories made from save-state pictures and screenshots. Videos watched and music played could join later.

---

## Verdict

**Worth doing, in two steps.** CRT XR already counts play time well. It counts only unpaused play, flushes every 60 seconds and saves on every way out, including Steam's Exit Game. But it keeps **one running total per game, keyed by file path**. It has no dates, no sessions and no history, so nothing like "this week" or "2026" can be worked out from it.

1. **First, the log (small, invisible).** Append one line per play session to a new local file, keyed by the content hash that saves already use. Ship it soon, because every week without it is a week the diary can never show.
2. **Then, the screens.** A "This week" card in the Game Library's QUICK ACCESS, a Diary page (week, month and year views paged with L1/R1), and a Year in review page that can be saved as a PNG. Wait until some weeks of data exist.

Leave the memories wall and video and music logging for later. Screenshots are not linked to a game today, and pictures cost real space on a Deck.

---

## 1. What exists today

### Play time and history: `user://play-history.cfg`

`scripts/content/play_history.gd` is a ConfigFile with one `[games]` section:

| Key | Contents | Limits |
|---|---|---|
| `recent` | Paths, newest first | 20 (`play_history.gd:46`) |
| `favourites` | Paths | None |
| `played_at` | Path → Unix time of the **last start** | Pruned to games in recent, favourites or totals (`:48–50`) |
| `play_seconds` | Path → **total** seconds of unpaused play | Never pruned |

- **Granularity: totals only.** There is no first-played date, no session count and no per-day figure. `played_at` is overwritten on every start (`:47`).
- **Keyed by path** (`emulator.rom_path`), not by game.
- Most played lists games with 60 s or more, up to 20 (`:11–12`, `:73–79`). Durations read "45m", "3h 20m" (`:82–88`).

### How the clock runs (`scripts/main.gd`)

- `play_clock`, `play_clock_game` and `session_seconds` are declared at `main.gd:313–319`, with `PLAY_CLOCK_SAVE_SECONDS := 60.0`.
- `track_play_time` (`main.gd:1232`) is called every frame from `_process` (`:940`). It counts only while a game is loaded, not paused and not loading.
- `save_play_clock` (`main.gd:1240`) adds whole seconds to the total. It runs every 60 s, and also:
  - when a game changes, in the `game_changed` handler (`main.gd:619`);
  - when the menu opens (`toggle_settings`, `:1382`, `:1389`);
  - on focus loss (`_notification`, `:1184–1186`);
  - in `request_exit` (`:1246`), `quit_when_asked` (`:1282`) and `_exit_tree` (`:1294`);
  - when the sleep timer switches the TV off (`sleep_tv`, `:2100`).
- `session_seconds` drives Pause's "Current session: 1h 30m" (`menu_play.gd:187`). It is never stored.
- **Quits and crashes.** Since `ee3b2b1`, Steam's Exit Game (SIGTERM) is caught. `quit_when_asked` saves the clock, then the launcher allows 8 s before forcing a quit. A hard crash or kill loses at most the last 59 s.
- **Focus loss does not pause the game** (`main.gd:1184–1195`). Time with the Steam overlay up still counts as play.
- **Demo games** are kept out of Recent (`main.gd:625–626`). However, `play_clock_game` is set for every game (`:620`), so demo shelf games **do** build up `play_seconds`.

### Where play time is shown

| Place | What | Code |
|---|---|---|
| Library QUICK ACCESS | Recently played, Most played and Favourites cards | `menu_games.gd:71–84` |
| Library rows | "3h 20m played · last 2 days ago" | `menu_games.gd:545–556`, `play_label` `:568` |
| Game page (Y) | "Played" and "Last played" fact lines | `menu_games.gd:878–881` |
| Home Continue card | Console · total · "Last played …" | `menu_play.gd:291–300` |
| Pause | Current session | `menu_play.gd:187–189` |

### Other data that could feed a diary

| Data | Where | Useful for | Limits |
|---|---|---|---|
| Save-state pictures | `.rst` envelope and `.preview` sidecar hold `thumbnail` (PNG), `saved_at`, `game`, `rom` (`state_store.gd:37–42`). Resume points are at most 256×192 (`emulation_session.gd:197–199`). | Memories wall | The resume point (`<hash>.auto.rst`) is **overwritten** every session; 4 slots per game. So only the latest few pictures exist. |
| Screenshots | `take_screenshot` (`main.gd:2142`) writes `CRT XR-<datetime>-<ms>.png` to the OS Pictures folder (`screenshot_directory`, `:2135`). Signal `screenshot_saved(path)` (`:50`). | Memories wall | **Not linked to any game.** The name holds only a time, and the file is outside `user://`. |
| Activity history | `user://activity.json`, last 20 jobs (`jobs.gd:18`, `:22`) | Nothing here | Downloads, not play |
| Arrivals | `user://arrivals.json`: path → time a source (RomM) added it (`jobs.gd:20`, `:162`) | "New this month: 6 games arrived" | Deleted on first play (`jobs.gd:170–171`), capped at 50 |
| Videos | `user://video_resume.cfg`: per file `watched` (last time), `position` (`video_library.gd:6`, `:153–163`) | Continue watching | Last time only, no watch length. Position removed near the end. |
| Music | `user://music-resume.cfg`: the last track and position only (`music_player.gd:199`, `:505`) | Nothing | One entry |

**So there is no per-session log anywhere.** One needs adding.

---

## 2. Gaps: what to record from now on

### A session log

One row per session, written when the game starts and updated at each 60 s flush, so the diary always agrees with `play_seconds`:

| Field | Example | Why |
|---|---|---|
| `start` | 1796400000 | Unix UTC |
| `utc_offset` | 0 / 60 | Bucket by the **local** day for "this week" and streaks. `menu_welcome.gd:103–137` already reads the time zone. |
| `seconds` | 1830 | Unpaused play, the same figure as the totals |
| `hash` | `emulator.rom_hash` | Stable game key (see below) |
| `system` | `neogeo` | Per-console figures |
| `path` | last path seen | To open it and show its box art |
| `title` | "Metal Slug 3" | Readable after the file is gone |
| `end` | `quit` / `switch` / `menu-close` / `open` | Telling a clean end from a crash |

A row left `open` is closed on the next launch with the seconds it had. With the 60 s flush, a crash loses at most 59 s, the same as the totals today.

### Keying games robustly

Saves are already keyed by content hash (`emulation_session.gd:1038`, `:1048`, `:1052`). That is why "a zipped game shares its saves with the same game unzipped" (commit `9b323f7`). The diary should use the same key.

- `rom_hash` is set at load (`emulation_session.gd:366–372`), so it is free at session start. For a cartridge ZIP it is the SHA-256 of the unpacked cartridge. That equals the loose file's hash.
- **Arcade renames.** `zip_hash` hashes each entry's name, CRC and size, not the ZIP's own name (`core_registry.gd:446–453`). So `megamn2a.zip` renamed to `megaman2a.zip` keeps its key.
- **Today's path keys break on rename.** `offer_rename` (`menu_games.gd:402–417`) renames the file but does not move `play_history` keys. The renamed set loses its Recent, Most played and favourite entries. This is a small existing bug, worth fixing with or before the diary.
- **RomM installs** are files at a path like any other. Hashing covers a reinstall to a new folder. Arrivals are path-keyed (`jobs.gd:162`) and could store the hash on first play.
- **Caveats:**
  - A `.cue` hashes the cue sheet's text (`core_registry.gd:444`). Renaming its tracks changes the key.
  - Multi-disc games ("Disc 1", "Disc 2") have one hash per disc. Group them for display by `memory_card_name` (`emulation_session.gd:1041–1045`), which PlayStation memory cards already use.
  - Large disc images hash a sample, which is cached by path, time and size (`core_registry.gd:416–423`). That is cheap.

### Migrating existing totals

Existing `play_seconds` has no dates. Show it as "Before the diary" in all-time figures only, never in weeks or years. Fill in each path's hash lazily, when that game next loads. Do not hash the whole library at startup.

### Other gaps

- **Demo games**: decide once. They count towards totals today but not Recent.
- **Focus loss** counts overlay time as play. Consider stopping the clock (not the game) on `FOCUS_OUT`.
- **Suspend**: `track_play_time` adds `delta` unclamped. Verify on the Deck whether waking from sleep gives one large `delta`. If it does, clamp it (for example, to 1 s).
- **Screenshots**: on `screenshot_saved`, append `{time, path, hash}` to the log so a picture belongs to a game.
- **First played**: comes free from the first session row. It cannot be recovered for older games.
- **Videos and music**: need their own rows (`kind: video|music`, seconds watched or heard). Neither file keeps durations today.

---

## 3. Where it would live, and three screens

The menu has a Home (`menu_play.gd:270`), a Game Library with a QUICK ACCESS row of cards (`menu_games.gd:71–84`), and a game page opened with Y. Settings categories are in `menu_controller.gd:178`. A diary belongs with the games, not in Settings. Nothing ever appears over a game (Activity hub rule), so there are **no pop-ups and no "streak lost" notices**.

### Screen 1: "This week" card (Library QUICK ACCESS, and Home)

- A new card beside Most played: **THIS WEEK** · "4h 10m · 3 games". Its sub-line: "Most: Metal Slug 3, 2h".
- On Home, optionally one line under the Continue card's details: "This week: 4h 10m". Home is already dense, so make this optional.
- Shown only once the week has at least one session, like the other QUICK ACCESS cards.

### Screen 2: Diary page (opened from the card; mode `diary`)

Layout follows Welcome back and the game page. L1/R1 pages between **Week · Month · Year**, as Welcome back does with saves (`menu_games.gd:1126`). The heading goes in the map at `menu_controller.gd:1841`.

| Area | Contents |
|---|---|
| Header | "Week of 23 November" · total time · days played · streak ("5 days in a row") |
| Day strip | Seven low-res bars, Mon–Sun, in the menu's own palette. Drawn as blocky shapes, with smooth labels. |
| Games | Rows like library rows: box art, title, "2h 05m this week · first played 3 Nov". A selects; Y opens the game page. |
| Footer row | "Clear diary…" (asks first) |

The game page (Y) gains **First played** and **Sessions** in its fact lines (`menu_games.gd:878–881`).

### Screen 3: Year in review ("Your 2026 on CRT XR")

Reached from the Diary's Year view, and offered on Home once in December. A card on Home, not a pop-up.

- Total hours, games played, consoles, longest session, longest streak, busiest month.
- Top 5 games with box art, and favourite console.
- Optional: "first played this year", the month you played most, and videos watched once those are logged.
- **Save as picture**: render the page into a SubViewport and save a 1280×720 PNG to the screenshot folder (`main.gd:2135`). Shared only by the user, since nothing is uploaded.

### Memories wall (later)

A grid of pictures by month. Sources: one resume-point thumbnail copied per session (about 20–60 KB each), plus linked screenshots. It needs a cap and a `storage.declare` entry (pattern at `main.gd:640`), so Storage can show and clear it.

### Privacy

- Local only. Nothing is sent anywhere, and the "Save as picture" PNG stays on the device.
- **Clear diary** in two places: the Diary page footer and Storage. It asks first. It clears the session log (and pictures). Whether it also clears totals, Recent and Most played is an open question.
- Consider a setting **Keep a play diary** (Games › Library), on by default and off for those who want no history.

---

## 4. Size and risks

### File growth

| Item | Per entry | Heavy user (5 sessions a day) | Notes |
|---|---|---|---|
| Session row (JSON line) | ~180 bytes | ~330 KB a year | Fine for years |
| Screenshot link row | ~150 bytes | Small | |
| Memories picture | 20–60 KB | 35–110 MB a year | Needs a cap (for example, 1 per game per day and 200 MB) |

Use **one file per year** (`user://diary/2026.jsonl`) so a year can be read, cleared or archived alone. Append only. Rewriting the open row every 60 s means rewriting the last line, or appending a small `tick` row and folding it on read. Either is cheap. `SettingsStore.write` (`settings_store.gd:50`) rewrites whole files atomically, and a growing log should not use it.

### Performance

`2f2e814` stopped menus re-reading files ten times a second. The diary must follow suit:

- Read the year file once at startup (or on first diary open) into **daily aggregates**: day → hash → seconds.
- Update the aggregates in memory at each flush. Labels read only the aggregates, never the file.
- A year of rows is about 2,000 lines, which takes milliseconds to parse once.

### Risks

| Risk | Mitigation |
|---|---|
| Overlay or suspend time counted as play | Stop the clock on focus out; clamp `delta` |
| Two keys for one game (multi-disc, cue edits) | Group by title for display |
| Old totals have no dates | "Before the diary" line in all-time only |
| Streaks feel like nagging | Show streaks quietly; never warn about losing one |
| Pictures fill the SD card | Cap, Storage entry, off by default |
| Clock changes or time zones | Store the UTC offset per row; bucket by local day |

### Rough effort

| Part | Estimate |
|---|---|
| Session log, hashing, migration, rename fix, tests | 1–2 days |
| This week card and Diary page | 2–3 days |
| Year in review and PNG export | 1–2 days |
| Memories wall | 2–3 days |
| Video and music logging | 1 day |

---

## 5. What others do (ideas worth borrowing)

- **Steam Year in Review**: a yearly recap of hours, games, streaks and monthly breakdowns, with a shareable page. Borrow the yearly framing, and the "% of time in your top game" style of fact.
- **Playnite**: keeps play time, play count and last activity per game, with a statistics add-on. Borrow the per-game "sessions" count.
- **ES-DE**: its gamelists keep play count and last played per game, and it has auto-collections for last played and most played. CRT XR already has these.
- **RetroAchievements / Backloggd**: diaries and logs of when a game was started and finished, often hand-marked. Borrow an optional "Finished" mark on the game page for the year review.

These points are from general knowledge and have not been checked against the current products.

---

## Open questions for you

1. Should the diary be on by default, with an off switch?
2. Should Clear diary also clear totals, Recent and Most played, or only the dated log?
3. Should demo games count, and should overlay time count?
4. If you want a memories wall, what is the cap on pictures?
5. Should videos and music be in the year review from the start?

---

## Recommended first step

Add the session log only, with no new screens:

- `user://diary/<year>.jsonl`, one row per session, keyed by `emulator.rom_hash`, with path, title, system and UTC offset.
- Open the row in the `game_changed` handler, update it in `save_play_clock`, and close any open row on the next launch.
- In the same change, fix `offer_rename` so it moves `play_history` keys, and decide on demos.
- Add a test in `tests/play_qol.gd` style, run with `scripts/test-beta.py`.

Then let it collect a few weeks of real play on the Deck before building the This week card.
