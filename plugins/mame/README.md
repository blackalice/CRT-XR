# MAME

Arcade games on current MAME (0.289, libretro's port, arcade drivers only):
the long tail FinalBurn Neo doesn't cover, from 1970s discrete-logic games to
90s 3D boards. They open on the arcade cabinet. Linux and the Steam Deck only
for now. Plugin authors: see [docs/PLUGINS.md](../../docs/PLUGINS.md).

## Your games

MAME games are **romsets**: one ZIP per game, named like `galaga.zip`, with the
ROMs MAME 0.289 expects. Put them in a folder named `mame` in your ROM folder.

- Sets must match **MAME 0.289**. Sets for other versions often have different
  ROMs; when a set doesn't match, CRT XR says what's wrong (missing ROMs, its
  BIOS or its parent set) instead of starting to a black screen. ClrMamePro
  with MAME's 0.289 listxml rebuilds sets.
- A **clone** also needs its **parent** set, and a game on a system board
  (Neo Geo, PGM, Naomi...) its **BIOS** set: beside it, in another arcade
  folder, or in your BIOS folder. CRT XR copies ones it finds elsewhere to
  where MAME looks (`<system>/mame/roms`, the console's `arcade_sets_folder`).
- Some games need a **CHD** disc or hard disk image (CPS-3, many 90s 3D
  boards): put it in a folder named after the set beside the ZIP, e.g.
  `mame/sfiii3/cap-33s-2.chd`. CRT XR says so when it's missing.
- A set in FinalBurn Neo's `arcade` folder that FinalBurn Neo doesn't know but
  MAME does is played by MAME.
- Games are named from MAME's own list (`mame.tsv.gz`, built by
  `scripts/build-mame-db.py` from the 0.289 listxml, filtered to the arcade
  drivers in `src/mame/arcade.flt`), and vertical games are turned upright.

## Core

`mame_libretro.so` is libretro's MAME at commit 5f5a077, built with
`SUBTARGET=arcade` by `scripts/build-release-cores.py` (`BUILD_JOBS` set to the
machine's cores; it is a long build). GPL-2.0 as a whole; the licence texts sit
beside it. MAME is a registered trademark of Gregory Ember.
