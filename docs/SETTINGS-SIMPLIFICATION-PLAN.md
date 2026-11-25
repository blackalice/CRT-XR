# Making settings simple: one rule, three places

Proposal, 25 November 2026, after every console became a plugin. Builds on
section 5 of `UX-REVIEW-2026-11.md` (5.1 Basic/Advanced is done; 5.2–5.5 are
folded in below).

## Where we are

Measured from the running app (Settings dumped with and without a game):

- **8 visible categories, 3 hidden aliases** (Controls, Saved setups, Quick
  settings), **33 tabs, ~220 rows**; Basic hides about 40 of them.
- **Two separate scope strips.** Picture tabs: *This game · All SNES games ·
  Game defaults*. Emulator options and Controls: *This game · All SNES games*,
  with its own remembered choice. Switching one does not switch the other.
- **One idea, six names:** "Console defaults", "Console settings", "All SNES
  games", "Game defaults", "TV defaults", "Defaults for all SNES games".
- **The same setting in several places.** *TV for this console*: Games → Console
  settings, the console's plugin page, and Picture → Fit & TV at console scope.
  Controls: its own (hidden) category and Games → Controls. Scenes: two
  categories.
- **Five "save my state" ideas:** built-in Looks, My looks, Room presets, My
  rooms, Scenes.
- **A console's controls can only be changed while one of its games plays.**
- **Where a value comes from is shown** (Set here / From console / From look /
  From defaults) and Start lists every changed setting, but nothing says "this
  game differs from your setup in 3 ways" or offers to undo just that.

The settings are complete and well made; the cost is that a player must
understand *where a change will land* before making it.

## The idea: one rule, three places

**The rule: a change applies where you are. Choose its reach afterwards.**

- Change something during a game: it is for **this game**. The row then offers
  **Use for all SNES games** and **Use for all games** (Y opens the choice), and
  a changed row offers **Back to the SNES setting** / **Back to default**.
- Change something on a console's page: it is for **every game on that console**.
- Change something in Settings with nothing running: it is for **everything**.

Nobody picks a scope before seeing the result, and the scope strips go. This is
the pattern phones use for per-app settings and Steam uses for per-game
controller layouts: set it here, promote it if you like it.

**The three places:**

| Place | Opened from | Holds |
|---|---|---|
| **This game** | Pause menu → Settings (and a game's info page in the library, without starting it) | Everything that can differ per game, on one page: a **"Different from your setup"** summary at the top (each line jumps to the row, with **Reset this game**), then Picture (look, fit, TV), Emulator options and Controls. |
| **A console** | The console's card in the library (Y), Games → Consoles, its plugin page | Its defaults: TV, look, fit, emulator options, **controls (no game needed)**, BIOS, and the plugin's switch and About. One page per console: the plugin page grows into it. |
| **Everything** | Settings with nothing playing | App-wide defaults and everything that is never per-game (view and glasses, room, sound, menu, help). No scope strips anywhere. |

Everything already stores its values at these three levels (pictures: games /
platforms / defaults; emulator options: game / console sections; controls: game
/ console); this changes how they are reached and named, not the data.

## Supporting changes

1. **One vocabulary:** *This game*, *All SNES games* (the console's short name),
   *All games*. Used on rows, badges, help and the changed list. Drop "Console
   defaults", "Console settings", "TV defaults", "Game defaults".
2. **One home per setting.** The console page owns the console's TV, emulator
   options and controls; Games → Consoles lists consoles and opens their pages
   (the accordion duplicate goes). Picture → Fit & TV keeps only this-game and
   all-games TV. Remove the hidden alias categories (review 5.5).
3. **"More settings" at the foot of each tab** instead of only the global
   Basic/Advanced switch: the tab's advanced rows open in place, so they are
   discoverable without a trip to Menu & access. Keep the global switch for
   people who always want everything.
4. **Pick a style first, tweak second.** One **Style** page in Quick settings
   with Looks (picture), Rooms (environment) and Scenes (a look + a room + view):
   built-in and your own side by side, so "Custom" and "My" stop being separate
   ideas (review 5.3).
5. **Explain differences in plain words** (review 5.4): when a game has its own
   settings, the pause menu's Settings tile says "This game: 3 changes", and the
   This game page starts with them.
6. **The changed list (Start) groups by reach:** This game · All SNES games ·
   All games, each with its own reset.
7. **Edit a console's controls without a game** (from its page), and a game's
   from its library info page.

## Phases

| Phase | What | Why first |
|---|---|---|
| **1. Tidy (done)** | One vocabulary (This game · All SNES games · All games; This video · All videos) on scope strips, badges, help and the editing line. Games → Consoles lists every console and opens its page, the one home for its TV, emulator options, BIOS and controls (the accordion copy is gone; Picture → Fit & TV links there at the console's reach). A console's controls open from its page with no game. Each tab's "More settings" opens its fine-tuning in place, with "Fewer settings" to close it; the global switch remains. Not done: removing the hidden alias categories, since Controls now opens a console's layout and Quick settings feeds the pause menu: renumbering would touch dozens of tests for no visible change. | Removes the duplicates and confusing words with no new screens. |
| **2. The rule (done)** | Both scope strips are gone. During play, Picture, the game's emulator options and Controls change this game (or video); Y on a changed row opens **Apply to…** (Use for all SNES games · Use for all games/videos · Back to the SNES setting; on a console's value: Use for all games · Clear the SNES setting). Controls has Use for all SNES games… and Back to the SNES layout… rows. With nothing playing, Picture's first row is *Picture for* (all games or all videos). Console-level settings are edited on the console's page; picture values reach the console by promoting. Each TV keeps its own values, so a promote is for the TV in use. | `display_menu`, `menu_reorganisation`, `core_options_integration` (now fully passing), `controller_layouts` and `gamecube` cover promote, clear and where each value is stored. |
| **3. The places (done)** | **This game**: during play the pause menu's Settings opens it; it lists what the game does differently (picture values per TV, TV, look, emulator options, controls), each line opening its setting, with **Reset this game…** and links to Picture, Emulator options, Controls, All SNES games and All settings. A game's library page has **Its settings** (the same summary and reset, without starting it). **A console**: its page opens from Games → Consoles, the plugin list, This game and now Y on its library card. | `tests/this_game.gd` (19 checks): the summary, a line opening its setting and B back, reset clearing every store, the library route, and the console card. |
| **4. Style and explanations (done)** | **Style** (Scenes & help's first tab, replacing Scenes): built-in and your own looks, rooms and scenes together. The pause menu's Settings tile is amber when the game has its own settings and its help says how many. **Start** during play groups This game and All SNES games first, each with its reset (Reset all SNES games… leaves games' own settings alone), then everything else, without listing this game's settings twice. | `tests/this_game.gd` (24 checks) adds the tile, the groups and the console reset; `looks` checks Style. |

## How we'll know it worked

- A first-time player can make one game look different, and make all SNES games
  look different, without reading help: try it on the Deck with someone new.
- Counts: no setting reachable from two places; zero scope strips; every row
  has help that fits its strip (`menu_info_box`); one word for each reach.
- Tests: for each per-game setting, change it in a game, promote it, reset it,
  and check the stored level each time.

## Open questions

- Should **Reset this game** also forget the game's save-state and resume point?
  (Proposal: no; settings only.)
- Should a console's page show its **picture** defaults (look, fit), or keep
  picture in Picture? (Proposal: show look and fit there; the rest stays in
  Picture.)
- Keep the global Basic/Advanced switch once "More settings" exists? (Proposal:
  yes, default Basic.)
