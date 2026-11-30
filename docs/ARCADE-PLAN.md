# Arcade cabinets and arcade plugins: plan

Status: exploration (29 November 2026). Nothing here is built yet; the concept
renders are CSG blockouts made to check proportions and viewing positions.

## Decisions (29 November 2026)

- Arcade games: yes.
- Candy cabinet: start from the downloaded CC BY 4.0 model (see Model below).
- Cocktail table: set aside. Looking down at a table works poorly in XR.

## Model

The candy cabinet starts from a CC BY 4.0 Sketchfab model by MATT
(hendanagugar), listed as "Astro City"
([listing](https://sketchfab.com/3d-models/astro-city-1b3d3548ef9e4e3aa0fffb43f5b0df93),
evidence in `docs/license-evidence/candy-cab.json`). It's at real scale
(0.75 × 1.67 × 0.91 m), with a 0.50 × 0.376 m 4:3 screen leaning back 21°.

The download carries third-party art that the CC BY grant can't cover: SEGA and
ASTRO CITY logos, Capcom, Konami, Taito, Midway and other publishers' logos,
character art (Ryu, Bubble Bobble, Mortal Kombat II, Gauntlet, Lock 'n' Chase,
Terra Cresta) and a Street Fighter II screenshot. None of it ships.

- CRT XR's own art in `artwork/candy-cab/`: the marquee, control panel
  overlay and instruction strip are drawn by hand; `scripts/make-candy-cab-art.py`
  draws the side stripes, topper card and caution seal (CC0). The control
  panel follows the source's plate outline, so its panels sit under the buttons.
- `scripts/prepare-candy-cab.gd` drops the character vinyls, rear serial
  plates, the screenshot and the model's own glass, swaps in the new art,
  removes the underside screws, merges the meshes into 15 surfaces (plain
  colours share one surface through vertex colour), compresses textures to BC7,
  and records the screen rectangle in `build/candy-cab/manifest.json`.
- Result: about 50k triangles (from Blender-edited source, `artwork/candy-cab-model/candycab-fixed.glb`), 15 draws per eye, 6.5 MB of textures.
- Even without names or logos, the cabinet's shape follows a real Sega product.
  Treat that as a judgement call to confirm before release.

**In the app (29 November 2026):** Picture › Fit & TV › TV for this game (or a
console's TV on its plugin page) offers **Arcade cabinet** next to the two TVs.
`world.cabinet` is now "standard", "wide" or "candy" (the `widescreen` flag
remains for the wide TV). The cabinet is built at the TV's oversized scale
(screen 1.32 m wide), so the existing view controls work and its first view
sits at 1.9 m, the seated distance at that scale. The picture, glass and bloom
lean back with its screen; it stands on the floor without the table props; the
screen's light sits further out so the broad white surround lights evenly. Its
prints come from `artwork/candy-cab/` and can be repainted: Room › Furniture &
props › Copy the cabinet art to edit / Reload the cabinet art
(`artwork/candy-cab/README.md`). Tests: `tests/candy_cabinet.gd`.
**Arcade plugin (29 November 2026, later):**
- **Rotation:** the native host honours `RETRO_ENVIRONMENT_SET_ROTATION`.
  `EmulationSession.shown_aspect()` turns the shape, and the screen shader turns
  the picture, so the scanlines follow the game's raster.
- **`plugins/arcade`** (FinalBurn Neo, built from pinned source for Linux and
  Windows):
  - CPS-1, CPS-2, CPS-3, Neo Geo and Arcade consoles, found by folder
    (`arcade_romset`).
  - Romsets are passed whole to the core, with parents and BIOS found beside
    them.
  - Names, years and orientation come from FinalBurn Neo's DATs
    (`scripts/build-arcade-db.py` → `arcade.tsv.gz`). BIOS sets are hidden.
  - A broken set gets a plain message instead of a black screen.
  - Consoles ask for the arcade cabinet (`cabinet`), whatever the TV policy.
- **Cabinet:**
  - A live control panel.
  - Arcade surroundings: the arcade carpet and neighbouring cabinets.
  - The topper card shows what's playing, and the badge shows the game's
    marquee.
- **Not yet:**
  - A MAME plugin for the long tail. Current MAME is GPL, but it needs a
    pinned build with a matching `-listxml`, and measuring on the Deck.
  - Real arcade sets haven't been played through CRT XR yet: no test sets were
    reachable while this was built. Untested so far: the rotation direction on
    a real vertical game, FBNeo's own button mapping, and Neo Geo with a real
    `neogeo.zip`.

| Prepared cabinet | Seated view |
| --- | --- |
| ![](images/arcade/prepared-front34.jpg) | ![](images/arcade/prepared-seated.jpg) |

## What we want

1. A **Japanese-style candy cabinet**: the sit-down, rounded, cream-shelled
   cabinet of 90s Japanese game centres, with a tilted monitor, a deep control
   panel and a lit marquee under a rounded hood. Original design, no
   manufacturer names or logos.
2. (Set aside for now.) A second style: a **cocktail table cabinet**, the sit-down table with the
   monitor facing up under glass and a control panel at each end. It suits
   vertical shoot-'em-ups and puts the screen where a seated head naturally
   looks.
3. **Arcade plugins** to go with them: CPS1, CPS2, CPS3 and Neo Geo first
   (FinalBurn Neo), then a MAME plugin for the rest.

| Candy cabinet | Seated at the candy cabinet | Cocktail table |
| --- | --- | --- |
| ![](images/arcade/candy-three-quarter.jpg) | ![](images/arcade/candy-seated.jpg) | ![](images/arcade/cocktail-seated.jpg) |

Side profile and cocktail overview: [candy-side](images/arcade/candy-side.jpg),
[cocktail-three-quarter](images/arcade/cocktail-three-quarter.jpg).

## The cabinets

### Candy cabinet (proportions from the blockout)

- About 0.74 m wide, 1.52 m tall and 0.86 m deep. Control panel at 0.80 m, the
  monitor centre at about 1.04 m, leaning back about 15°.
- Seated eye at about 1.15 m, about 0.6–0.7 m from the glass: the picture fills
  roughly 45° of view, close to a 29" monitor in a real game centre.
- Shell: one extruded side profile (smooth spline), cream ABS with a thin red
  waist stripe. Black control panel with two sticks and six buttons per player,
  coin door, lit marquee panel.
- Room: the cabinet stands alone on the floor island with a stool; no table. A
  game-centre floor style (dark tiles or a patterned arcade carpet) and a cooler
  light set would sell it, with neighbouring cabinets as dark silhouettes
  beyond the fade (cheap, and it stays black for glasses).
- The marquee can carry the game's marquee art when the scrape has it (ES-DE
  `marquees`), otherwise a generic lit panel.

### Cocktail table

- About 0.58 × 0.82 m, glass top at 0.70 m, monitor facing up, panels at each
  end. The viewer sits at one end looking down about 35–40°.
- Vertical games fill the screen the right way up for the player at the end;
  horizontal games run sideways, as they did (or the plugin can offer the
  "cocktail flip" some games had).
- Very cheap to build: boxes, one glass quad, the existing picture surface.

### What the app needs for either cabinet

The codebase survey found these blockers:

1. **The TV choice is a bool** (`world.widescreen`, and "standard"/"wide"
   strings in `display_preferences.gd`) across 11 scripts. Arcade needs a
   proper cabinet type: `standard`, `wide`, `candy`, `cocktail`. Per-console
   defaults already exist (`wide_tv` in plugin specs); this becomes `cabinet`.
2. **No picture rotation.** The native host doesn't handle
   `RETRO_ENVIRONMENT_SET_ROTATION` (`libretro_host.cpp:416` falls through).
   Arcade cores rely on it for vertical games, and FBNeo no longer swaps the
   aspect itself. The host should record the rotation (0/90/180/270), and the
   picture pipeline should rotate UVs and swap `tube_aspect`. That's a uniform
   in the screen shader and the fit maths, with no extra pass.
3. **Viewing distance and tilt.** Distance is clamped to 1.2–5 m and the screen
   always faces the viewer. A seated cabinet needs 0.5–1.0 m, a screen pitch
   (15° candy, 90° cocktail), and its own saved view per cabinet (views are
   already saved per device and screen). `menu_on_tv` also clamps to 0.8 m.
4. **Cabinet geometry and screen anchor.** `ImportedCRT.SCREEN_ANCHOR` and the
   screen mesh assume the TV. Each cabinet should provide its screen rectangle,
   anchor, normal and curvature, so the picture, glass, halo, screen light and
   dust follow it. The screen light's two omni lights then sit in front of the
   tilted screen.
5. **Room per cabinet.** The table, clock radio, VCR and game boxes belong to
   the bedroom TV. Cabinets bring their own furniture (stool, neighbouring
   silhouettes) and floor default; lighting moods stay shared.

Suggested order: rotation first (it's needed even on the bedroom TV for
vertical games), then the cabinet type refactor with the candy cabinet, then
the cocktail table.

## The plugins

### Cores and licences

| Core | Covers | Licence | Notes |
| --- | --- | --- | --- |
| FinalBurn Neo | CPS1/2/3, Neo Geo, Cave, Toaplan, Konami, many more | Non-commercial (free distribution allowed; changes must be published; licence text verbatim) | Best fit. CPS3 from ROMs only (no CHD). One pinned DAT. |
| MAME (current) | Almost everything | GPL-2.0+ (mostly BSD-3) | Same terms as our GPL cores. Romsets change with every MAME release, so pin a build and ship its `-listxml`. Heavy drivers (Naomi, Model 2/3) need measuring on the Deck. |
| MAME 2016 (0.174) | Older MAME library | GPL-2.0+ | Fixed set version; predates some CPS2 `.key` files. |
| MAME 2003-Plus | Popular older games | Old MAME licence (non-commercial) | Well tuned for low-end hardware; its own 0.78-based sets. |

- CRT XR already ships non-commercial cores (Snes9x, Genesis Plus GX) on the
  condition the app is free (`CORE-DISTRIBUTION.md`), so FBNeo fits the same
  policy. FBNeo's licence also forbids asking for donations for a project that
  uses it. The repo has no donation links today; that would need to stay true.
- Whether a GPL-combined host that loads a non-commercial core in-process is
  acceptable is a legal question nobody has settled (the libretro FBNeo docs
  leave it open). We already take that position for Snes9x and Genesis Plus
  GX, but FBNeo should get the same review before it ships. A safe fallback:
  the FBNeo plugin is an optional download from the plugin registry rather
  than part of the base install.
- Every core still needs our pinned source build, licence files and build
  record (`check-core-sources.py`).

### What the plugin system needs

1. **Romset pass-through.** Today a ZIP is opened and one entry with a known
   extension is extracted (`core_registry.gd:291-308`, `rom_archive.gd`).
   Arcade sets must be passed to the core as the ZIP itself (`need_fullpath`
   is already honoured), with parent sets and BIOS ZIPs (`neogeo.zip`,
   `qsound.zip`) found beside it. New system key, for example
   `"archive": "pass_through"`.
2. **Folders.** `console_folders.gd` lists `arcade`, `fbneo`, `mame`, `neogeo`
   and friends as unsupported. The plugins claim them (the override already
   exists).
3. **Game identity from the DAT.** Arcade ZIP names are short (`sfiii3n`), so
   the library needs the DAT for titles, year, maker, parent/clone, rotation,
   players and buttons. FBNeo's DAT has orientation and parents; MAME's
   `-listxml` adds players and controls. Hide clones and BIOS sets by default,
   as the library already does for extras.
4. **Set checking.** Without a matching set the core shows a black screen. On
   load, compare the ZIP's CRCs with the DAT and say plainly what is missing
   ("This set is for a different FBNeo version", "Needs neogeo.zip") instead of
   failing silently. No ClrMamePro inside the app.
5. **Controls.** Coin on Select and Start on Start (FBNeo's convention). Fighting
   games: punches on Y/X/L1, kicks on B/A/R1 ("Classic"), with "Modern" (R2 for
   heavy kick) as a preset; Neo Geo A/B/C/D. Player 2 and coin/service are new
   to `controller_layouts.gd`, which only knows player 1's 16 buttons today.
   Current MAME opens its own menu on Select+X, which needs turning off or
   avoiding.
6. **Cabinet default.** Arcade systems default to the candy cabinet (vertical
   games could default to the cocktail table), through the same per-console
   default as `wide_tv`.

### Suggested first slice

1. Rotation in the native host and picture pipeline, tested with a homebrew
   vertical game on an existing core.
2. FBNeo plugin with CPS1/CPS2/Neo Geo, romset pass-through, DAT titles and set
   checking, coin/start and fighting layouts. Shown on the bedroom TV at first.
3. Cabinet type refactor and the candy cabinet (procedural shell from the
   blockout profile, seated view, own floor and lights).
4. CPS3 and the cocktail table.
5. MAME plugin (GPL) for the long tail, after measuring Deck performance.

## Open questions

- Does the user want arcade on the bedroom TV at all, or always a cabinet?
- Should the candy cabinet use a modelled asset (CC-BY, like the TV) or the
  procedural shell? The blockout profile already reads well; a procedural shell
  keeps it original and light.
- FBNeo licensing review, and the optional download route.
- Which DAT version to pin, and where users are told to get matching sets.

## Sources

- Core licences: libretro core info for
  [fbneo](https://raw.githubusercontent.com/libretro/libretro-core-info/master/fbneo_libretro.info),
  [mame](https://raw.githubusercontent.com/libretro/libretro-core-info/master/mame_libretro.info);
  [FBNeo licence](https://raw.githubusercontent.com/finalburnneo/FBNeo/master/src/license.txt);
  [MAME licence](https://docs.mamedev.org/license.html);
  [MAME 2003-Plus licence](https://raw.githubusercontent.com/libretro/mame2003-plus-libretro/master/LICENSE.md);
  [mame2016-libretro](https://github.com/libretro/mame2016-libretro).
- CPS3 in FBNeo: [d_cps3.cpp](https://raw.githubusercontent.com/finalburnneo/FBNeo/master/src/burn/drv/cps3/d_cps3.cpp);
  MAME CPS3 sets: [cps3.cpp](https://raw.githubusercontent.com/mamedev/mame/master/src/mame/capcom/cps3.cpp).
- Neo Geo BIOS, FBNeo usage and the GPL question: [libretro FBNeo docs](https://docs.libretro.com/library/fbneo/).
- Rotation: [libretro.h](https://raw.githubusercontent.com/libretro/libretro-common/master/include/libretro.h);
  FBNeo's use of it: [libretro.cpp](https://github.com/libretro/FBNeo/blob/master/src/burner/libretro/libretro.cpp);
  input mapping: [retro_input.cpp](https://github.com/libretro/FBNeo/blob/master/src/burner/libretro/retro_input.cpp).
- MAME listxml fields: [infoxml.cpp](https://raw.githubusercontent.com/mamedev/mame/master/src/frontend/mame/infoxml.cpp).
- Unverified: the FBNeo DATs' licence, the exact MAME version that added CPS2
  `.key` files, and all Deck performance expectations.
