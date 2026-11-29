# Arcade

Arcade games on the FinalBurn Neo core: Capcom's CPS-1, CPS-2 and CPS-3, SNK's
Neo Geo, and thousands more (Cave, Toaplan, Konami, Sega, Taito…). They open
on the arcade cabinet. Plugin authors: see [docs/PLUGINS.md](../../docs/PLUGINS.md).

## Your games

Arcade games are **romsets**: one ZIP per game, named like `sfiii3n.zip`, with
the ROMs FinalBurn Neo expects. Put them in a folder named after the system, in
your ROM folder:

| Folder | Holds |
| --- | --- |
| `cps1`, `cps2`, `cps3` | Capcom CP System games |
| `neogeo` | Neo Geo games, **with `neogeo.zip` (the BIOS) beside them** |
| `arcade` (or `fbneo`, `fba`) | Anything FinalBurn Neo plays; each game is listed under its own system |

- Sets must match **FinalBurn Neo 1.0.0.03** (the version this plugin is built
  from). Sets for other emulator versions often have different ROMs. When a set
  doesn't match, CRT XR says what's wrong (missing ROMs, its BIOS or its parent
  set) instead of starting to a black screen. ClrMamePro with FinalBurn Neo's DAT
  rebuilds sets.
- A **clone** (a regional or later version, e.g. `sfiii3n`) also needs its
  **parent** set (`sfiii3.zip`) in the same folder, unless your sets are
  non-merged.
- BIOS sets (`neogeo.zip`…) aren't listed as games.
- Games are named from FinalBurn Neo's own list (`arcade.tsv.gz`, built by
  `scripts/build-arcade-db.py` from the DATs in its source).
- Vertical games (most shoot-'em-ups) are turned upright on the screen,
  scanlines and all, as on a monitor turned on its side.

## Controls

Coin is **Select**, Start is **Start**. Six-button games (Street Fighter…) use
the face buttons and shoulders: **Y X L** punch, **B A R** kick. Neo Geo's A B C D
are **B A Y X**. The arcade cabinet's buttons and stick move as you play.

## Licence

FinalBurn Neo is free for non-commercial use: it may be shared at no charge
with its source and licence (`FBNeo-LICENSE.txt`), and nobody may ask for
donations for a project that uses it. CRT XR is free and asks for none. The
game list is FinalBurn Neo's own data. See docs/CORE-DISTRIBUTION.md.
