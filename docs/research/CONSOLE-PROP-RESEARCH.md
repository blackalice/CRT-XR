# The console matches the game: research

30 November 2026. Research only; no code has changed.

The idea: a console on the table that turns into the system being played (SNES,
Mega Drive, PlayStation, N64 and so on), ideally with the cartridge or disc
visibly loaded.

## Verdict

Worth doing, but not by reviving the parked model and not by collecting
twenty downloaded consoles.

- **Build the consoles the way the VCR and clock radio are built.** Those are
  one bevelled box each (108 triangles) with all detail drawn in a shader. A
  handful of original "inspired-by" shapes, made procedurally or in Blender,
  covers every system. No licence, no download, almost no video memory.
- **Five shapes cover all 20 home systems and handhelds** (see "How few models"
  below). Colour, slot and label do the rest.
- **Downloaded models are a poor fit.** Almost every one is a faithful copy of
  a real console, often with logos. There is no CC0 retro console anywhere
  useful. Many Sketchfab "CC BY" uploads are rips or scans whose uploader can't
  grant the licence. Each would also cost 2–35k triangles, against a whole
  scene of 26.6k primitives.
- **The parked ELIZION console stays parked.** It is a PAL SNES in all but
  name, it's 8,527 triangles, and its spot left of the TV now likely belongs
  to the clock radio.
- **The "load the cartridge" moment** is a half-second slide hidden inside the
  existing game load, skipped with reduced animation.

## 1. What exists today

### The parked console

| Item | Where | State |
| --- | --- | --- |
| Model | "Super Retro Game Console" by ELIZION, CC BY 4.0, https://sketchfab.com/3d-models/super-retro-game-console-d672d0ac1d6a4d238314d6675f8f92b2 | Source GLBs in `build/console-source/` (1K and 4K) |
| Preparation | `scripts/prepare-console.gd`, `scripts/inspect-console.gd` | Strips the controller and underside, merges to one surface, bakes AO into base colour, matte plastic finish |
| Prepared asset | `build/console/console.scn`, `build/console/manifest.json` | 8,527 triangles, 1 surface, three 1K BC7 textures, 4 MiB GPU |
| Placement | `scripts/rendering/console_prop.gd` | Left of the TV, up to 48% of the cabinet's width, turned 3°, plus two six-sided cable meshes |
| Notes | `docs/console-prop.md` | Header: "Parked for launch" |
| Test | `tests/console_prop.gd` | Now asserts the console and cables are **absent** |
| Exports | `scripts/export-windows.ps1:79`, `scripts/export-linux.ps1:114` | Only delete a stale `assets/console` folder |
| Contact bake | `scripts/rendering/room_contacts.gd:16` | Bake manifest records `console_present`; a mismatch refuses the bake |
| Attribution | `THIRD_PARTY.md` "Super Retro Game Console" | Still listed though nothing ships |
| Hook | `scripts/rendering/crt_world.gd:196` | Comment only: "Console prop is parked for launch" |

Picture of the prepared model: `build/console/console-only.png`. It is a PAL
Super Nintendo shell with "SUPER RETRO GAME CONSOLE" and "PAL VERSION" printed
where Nintendo's marks would be.

### Why it was parked

**Not recorded.** It was added in `41d4040` ("Prepare CRT XR 0.1.0 beta
candidate", 17 October 2026) and parked the same evening in `88a7202`
("Prepare branded CRT XR beta.4"). Neither message gives a reason. Factors
with evidence:

- **Trade dress.** The shell is recognisably a PAL SNES. Every other table prop
  is original and unbranded (`docs/room-and-view.md`, "Table props").
- **Contact bake coupling.** It had to be in the room before every rebake
  (`scripts/rebake-room.ps1`), and the bake refused to apply if its presence
  changed.
- **One fixed system.** A SNES beside a PlayStation game looks wrong.
- **Placement, since.** The clock radio arrived on 24 October (`8b602d9`) at
  the half-way point between the table's left edge and the TV, with the table
  lamp behind it. Not measured, but likely: the wood table is about 2.2 m wide
  (`scripts/rendering/imported_table.gd:12`) and the CRT about 1.7 m, so the
  gap left of the TV is about 0.25 m. `console_prop.gd` needs 0.12 m margin
  plus at least 0.25 m of console, so it would probably skip building the
  console at all, and the clock radio (0.6 m wide at set scale) fills that gap.

### Reviving the parked console as it was

Small, but it only gives a fixed SNES:

1. Call `ConsoleProp.build(television, support, cabinet)` again near
   `crt_world.gd:196`.
2. Move it off the clock radio's spot, or move the radio.
3. Rewrite `tests/console_prop.gd` (it currently asserts absence).
4. Copy `build/console/` into `assets/console` in both export scripts.
5. Rebake contact shading (`scripts/rebake-room.ps1`).

Not recommended. Keep the preparation scripts as the reference pipeline for
any imported prop.

### What the new prop can reuse

| Need | Already there |
| --- | --- |
| Which system is playing | `emulator.system_id` (`scripts/emulation/emulation_session.gd:71`). Use the system id, not the plugin folder: `plugins/playstation` holds `psx`, `plugins/sega` holds four systems. |
| Box form per system | `RoomExtras.BOX_SIZES` in `scripts/rendering/room_extras.gd:15`: kind 0 carton (NES, SNES, N64, handhelds, 2600, Lynx, Vectrex), 1 plastic case (Sega, PS2, GameCube, Wii, PSP), 2 jewel case (PSX, PC Engine, Dreamcast) |
| Disc systems | `DISCS` in `tests/console_traits.gd`: segacd, psx, dreamcast, gamecube, wii, ps2 |
| Regional variants | Each system's `regions` in `plugin.json` (for example Genesis vs Mega Drive icons in `plugins/sega/plugin.json`) |
| Badge colour per system | `badge` in each system's spec (for example `["SEGA · 16-BIT", "8ebfdc"]`) |
| The game's cover | `world.game_cover`, already loaded at 512 px for the own box (`crt_world.gd:839`) |
| Arcade games | `Registry.detects(system, "arcade_romset")`; arcade systems are `cps1`, `cps2`, `cps3`, `neogeo`, `arcade` |
| Prop building blocks | `Props.box_into`, `Props.prop`, `Props.contact_patch` in `scripts/rendering/room_props.gd` |
| A prop that changes per game | `place_own_box()` in `crt_world.gd:516`: `bake_contact=false`, its own contact patch, no rebake |
| Telling the world the system | Today only `set_game_cover(texture, system)` passes it, and `game_system` is set only when a cover exists. The console needs its own call from `main` on game load and unload, next to the `show_game_cover` call (`scripts/main.gd:627`), or games without covers get no console. |
| Room switch plumbing | `ROOM_SWITCHES` in `scripts/main.gd:222`, `toggle(...)` rows in `scripts/ui/menu_catalog.gd:908` |
| Reduced animation | `world.reduced_motion` (`crt_world.gd:614`) |

`BOX_SIZES` is a hard-coded table. The console prop should not add a second
one. Better: a `prop` entry in each system's spec in `plugin.json`, in line
with `docs/EMULATOR-PLUGINS-PLAN.md`, so a new plugin brings its own console
shape. The box sizes could move there too, later.

## 2. Models

### Where I looked

| Source | Result |
| --- | --- |
| Sketchfab (API search, downloadable, 40+ queries) | Many CC BY consoles. Almost no CC0. Details below. |
| Poly Haven (all 522 models) | Nothing retro. `gaming_console` (Sean Buckley, CC0, 31,710 polys, 8K maps) is a modern matte black PS5/Xbox-style box. `gamepad` (Josh Dean, CC0, 9,546 polys) is a grey NES-style pad: a possible controller prop later. https://polyhaven.com/a/gaming_console, https://polyhaven.com/a/gamepad |
| Kenney | No home consoles. "Mini Arcade" (CC0) is arcade machines only. https://kenney.nl/assets/mini-arcade |
| OpenGameArt | No CC0 home console found; a CC BY "game cartridge". https://opengameart.org/content/game-cartridge |
| itch.io | "Game Consoles" by voxelbytebot, CC0: Game Boy, Game Boy SP, Switch, Game & Watch, plus blank cartridges, all **voxel** style. Doesn't suit the room. https://voxelbytebot.itch.io/game-consoles |
| Smithsonian 3D (CC0) | Holds an NES and a Magnavox Odyssey as objects, but no 3D scans found. |

### Sketchfab candidates

All are "CC Attribution" (CC BY 4.0) unless marked. "Faces" is Sketchfab's
count, which may count quads as one; treat it as a lower bound for triangles.
The API gave no texture data without signing in, so textures are unknown.
URLs are `https://sketchfab.com/3d-models/<id>` (checked: the bare id
redirects to the model's page). I did not inspect each model for logos:
assume every one needs its logos and names stripped.

| System | Model | Author | Faces | Id | Notes |
| --- | --- | --- | ---: | --- | --- |
| SNES/SFC | Super Retro Game Console | ELIZION | 13,582 | d672d0ac1d6a4d238314d6675f8f92b2 | The parked one. Renamed text, PAL shape |
| SNES | SNES Console (Low Poly) | juliov.cg | 1,982 | 2cfc558405814c378aec00630400ae01 | Low poly, 2026 |
| SNES | Simple SNES model | swaynew | 5,554 | e7690020bca44f1699f79fe04588f246 | Flat shading, vertex paint |
| SNES | SNES - Low Poly | DLexis | 4,772 | 0ba6bf2b090e448093ccc13ea49a0519 | Includes pad and cartridge |
| SFC | Super Famicom system | saruedaacevedo | 1,650 | 610c0cd0c841486385495f53e3b68236 | Diorama, 833 vertices |
| SNES cart | Super Nintendo Cartridge | SomeKevin | 33,839 | b2076d8a65d648ff99bf51ca9d5fca2a | Too heavy |
| NES | Nintendo Entertainment System | twitching_crow | 3,668 | 042c94fa51d54b42a92564dd2c561197 | Voxel |
| NES | NES | Ragstoriches | 8,974 | 6949a4535cf74fa48d1b016c93fc6df7 | |
| NES | Nintendo NES | obm01 | 18,459 | 49e39d90c5bf4f3b97944c4009cfa221 | |
| NES cart | NES Cartridge | hippostance | 1,454 | e3c8de99be1740ae8fa551aa9b2596d2 | |
| Mega Drive | Sega Mega Drive | syntheticworlds | 1,737 | 47cf3eae9fc3423db22aba119a6a37d5 | Made for a VR games room; textured |
| Mega Drive | Lowpoly Sega Genesis | mazormedia | 3,768 | bceba7d09cd147da8e25ff3f5c238b37 | Part of a small scene |
| Mega Drive | Low-Poly Sega Mega Drive | niklas.glosen | 627 | f11afb3b0b114e6fab52e531a4d3ef6d | Very low |
| Mega Drive | Mega Drive | SonicRushZXD | 15,573 | 5daf9aaed3c045ad84adc1fbbfeee8fc | |
| Master System | Sega Master System 2 | arcticleech | 1,815 | b42e41f94f924cb7af6393563d02eb8d | |
| Master System | Sega Master System | SteveTheDragon | 7,338 | c2de422f22234b209aaae7a377846995 | |
| PlayStation | Playstation 1 | felipe_09 | 11,132 | 43b59dd336a14435b96ebc90935c831e | Substance textured |
| PlayStation | PlayStation 1 | fabioroloff | 12,570 | de8bb282a94b468c997e4b7d8c2aa2f5 | |
| PlayStation | Low Poly Sony PlayStation | diopieretti | 296 | 101525bf06d8498c937f6507f0986453 | Very low |
| N64 | Nintendo 64 | JosephRohm | 16,810 | 0bec1e1ed1bf4a96af858008b72437a3 | |
| N64 | Nintendo 64 | Ethanboor | 32,062 | 816d53eca00e4f3192a8d23f62388472 | Heavy |
| N64 | Nintendo 64 | zappygru | 492 | e4a5fd678bb946adaf8486b85793b9a9 | Very low |
| Dreamcast | Sega Dreamcast | zerescas | 37,329 | f82d99e4739e42f4abfc37cb97918cfc | Heavy |
| GameCube | Low poly Nintendo Gamecube | LuisAR | 9,606 | 34ca13c57463417b825cf72604eda75d | |
| Wii | Nintendo Wii (RVL-001) | Djsigksj | 32,482 | 84d7958819f34ab6ad4d30dbbaed11c3 | Heavy |
| Wii | Nintendo Wii | lazercar | 688 | f2f30aa248c64c4ba542115fce2a5e13 | **CC BY-SA** |
| PS2 | PlayStation 2 | temp0.crazy | 11,422 | 99d0c0c7f024430ca1c6179a07d85ffa | |
| PS2 | PlayStation 2 Slim | Alvaroxidis | 9,270 | c9094975e93144ad9507306f2d970451 | |
| PS2 | ps2 Console | 8723516 | 3,438 | b20d0f22228b49e1b06ac252d0a799f3 | |
| PSP | Psp Handheld Console | Ryan_Nein | 11,442 | db8c125291314639a32de8dfb66b33fa | |
| Game Boy | Game Boy | gits3d | 16,622 | 6979e31a37504dc7a7934b8ff15d9eb3 | Cartoon proportions |
| GB Color | Game Boy Color | wikiti | 15,350 | 03c6fe28d45244d2acd55486e3cfee19 | |
| GBA | Gameboy Advance SP | Kreck | 6,805 | e3a696cf32d24411bb9d53bef1814046 | |
| GBA | Gameboy Advance | rafaelfrsy | 12,116 | 5e3a8a7ba87d4a9b913ae3ac7c491883 | Marked WIP |
| Atari 2600 | Atari 2600 | Rafenn | 8,236 | 3c831c2ef3f54606893eae4d4c8a49dc | Text is a separate object, easy to drop |
| Atari 2600 | Atari 2600 low poly console | mismailsbasura | 4,922 | b1dff98350be4137be24695b04a199c8 | |
| Atari 2600 | Atari 2600 VCS | ZygomirFabricatiDiem | 19,304 | 9820673636cb4f7c903b3d5d1fd8d8ec | |
| Lynx | Atari Lynx Mk1 | theprixstudios | 21,796 | 19163d8c9a464eda85977f245b3e6525 | Only one found |
| PC Engine | Turbografx-16 console | tudor13mai | 846 | 19a2f6d086a74a21b82867c7554558dc | "Inspired by", 2026 |
| Generic | Animated low poly game console | mreliptik | 4,472 | eeefaf5bf5c54235bbdbb5221c70a31e | N64-inspired, original |
| Generic | Retro Disc Console | dudecon | 6,290 | 35743d356f9a4c7fa6547372d200ab9f | Fictional console from a game (Exapunks); check rights |
| Cartridges | Assorted cartridges | kirikom9000 | 6,240 | 5bbe41ff8c7942899a24a6c8b33590ba | Several cartridge shapes |

Nothing usable found for Neo Geo Pocket (only a fan "successor"), Sega CD,
Vectrex or PC Engine beyond the one above.

### Not usable, whatever the label says

A Sketchfab licence label is only as good as the uploader's rights.

| Model | Id | Problem |
| --- | --- | --- |
| Nintendo Gamecube (ohno9119) | eb058040ec0a43218f0afad3aacb6ec2 | "Created using the textures found on the service disc": Nintendo's textures |
| Vectrex (Vectrex Regeneration), Vectrex From Sanic R | 89a99f1e45bd491d853542cba087af6f, 190b8da905b14a6e8cb02b39ec98920a | Taken from apps |
| Playstation 1 (noitanigami) | 314a3d6565994565a7272223bd965348 | "Model by Vertex": uploader may not be the author |
| Nintendo SNES (comPVter) | 974e599b98084eee9256ea39f685fbb8 | Phone scan, logos in the texture |
| Spielekonsole Sega Master System II (deutsches-museum) | e473ae77bd024a95889bb8bb1810bda1 | Scan with logos; CC BY-SA; 98k faces |
| "Download … For PC", "… NSP/XCI", "BIOS Nintendo 64" and similar | many | Spam or piracy accounts |
| Character or game-object models labelled PS1, PS2, PSP, Wii | many | Ripped from games |

### Licence notes

- **CC BY 4.0** suits the MIT app with separately licensed assets, as the CRT
  cabinet, table and arcade cabinet already show. Needs credit and a
  modification notice in `THIRD_PARTY.md`, and evidence saved like
  `docs/license-evidence/candy-cab.json`.
- **CC BY-SA 4.0** works too, but the modified model must stay BY-SA, and so
  must anything that counts as an adaptation of it (for example a texture
  painted onto its UVs). The app code stays MIT. Simpler to avoid.
- **CC0**: none found that fit.
- **Trademark and trade dress are separate from copyright.** CC BY covers the
  modeller's work, not Nintendo's or Sony's marks. As with the arcade cabinet
  (`docs/ARCADE-PLAN.md`): strip every logo and name, and treat a faithful
  shape as "a judgement call to confirm before release". For twenty consoles
  that judgement call is made twenty times, and console makers guard their
  hardware designs more than an arcade cabinet maker does.

### How few original models cover everything

Original "inspired-by" shapes: era-right proportions, no copied outlines,
badges, ridges or button layouts. Colour, slot and label come from data.

| Shape | Systems | What varies |
| --- | --- | --- |
| A. Flat cartridge console, top slot | NES (front loader is optional), SNES/SFC, Mega Drive, Master System, PC Engine, Atari 2600, N64 | Body colour (grey, black, white, woodgrain strip for 2600), slot width, cartridge size and colour, lid ridges in the shader |
| B. Disc console, top lid | PlayStation, Sega CD (sits under shape A for Mega Drive CD), Dreamcast, GameCube | Colour, square or round lid, lid opens to show the disc |
| C. Slim DVD-era console, front tray or slot | PS2, Wii | Colour, stood flat or upright |
| D. Handheld, lying on the table or in a small dock | Game Boy, GBA, Game Gear, Lynx, Neo Geo Pocket, PSP | Length, screen position, colour; the dock is optional |
| E. Vector console | Vectrex | Its own built-in screen; treat it like a handheld |

Five meshes, about 20 colour/size entries. With a procedural build, shapes A
to C can even share one parameterised builder.

## 3. Budget

What the room costs now:

| Item | Cost | Source |
| --- | --- | --- |
| Whole scene, game running, both eyes | 20 draws, 26.6k primitives, 126.8 MB video memory | `docs/crt-performance.md`, 22 October 2026 headroom pass |
| Clock radio, VCR | 108 triangles each (one `box_into`), one shader, no textures | `scripts/rendering/room_props.gd` |
| All table props together | about 4 draws per eye, no video memory | `docs/room-and-view.md` |
| Wood table | 3,272 triangles, 1 material, 4 MiB textures | `docs/wood-table.md` |
| CRT cabinet | 8,208 triangles | `docs/crt-model-local.md` |
| Parked console | 8,527 triangles, 1 draw, 4 MiB | `build/console/manifest.json` |
| Arcade cabinet | about 47k triangles, 15 draws per eye, 6.5 MB | `docs/ARCADE-PLAN.md` |
| Arcade neighbour cabinets | about 24k triangles each | `docs/room-and-view.md` |

The parked console alone would have added about 17k primitives across both
eyes: roughly 64% on top of 26.6k. Those counters predate dust, the table
lamp, the own box and the arcade surroundings, so measure again first.

**Suggested budget per console prop:**

| | Target | Ceiling |
| --- | --- | --- |
| Triangles | 500–1,500 | 3,000 |
| Draws per eye | 2: body with cartridge or lid in the same mesh, plus the contact patch (`Props.contact_patch` is its own node and shader) | 3 |
| Textures | none: detail in the shader, like the VCR | one 256–512 px mask, or reuse `game_cover` for the label |
| Shadows | none (`SHADOW_CASTING_SETTING_OFF`) | |
| Contact | `Props.contact_patch`, `bake_contact=false` | |
| Loaded meshes | only the current system's | |

An imported Blender shape at 1–3k triangles with vertex colour and no
textures also fits.

## 4. Design

### Where it sits

- **Not left of the TV**: the clock radio and the lamp are there now.
Two options to try; neither is measured yet.

- **Option 1: the lower shelf, with the VCR.** Consoles lived under the TV,
  and the shelf already exists between the legs. But space is tight: the shelf
  is 0.855 of the table's width (about 1.88 m), the VCR is centred and 0.99 m
  wide at set scale, leaving about 0.44 m each side. A console at set scale is
  0.45–0.65 m wide (a real SNES or Mega Drive is 0.20–0.28 m, times 2.3). So
  the VCR would move to one side, or the console sit on top of the VCR, as
  many did. Needs the same screen-light exclusion `_finish_geometry` gives
  `LowerShelf` and `VideoRecorder` (the light has no shadows and would shine
  through the tabletop).
- **Option 2: the tabletop, front right**, in front of or beside the box pile.
  Most visible, room to spare, but competes with the own box.
- **Seated view.** A top face is close to edge-on from the seat
  (`docs/room-and-view.md` moved the cover off the carton for this reason). So
  a cartridge label must face the viewer, and a disc in a closed top-loader is
  invisible. Tilt the label towards the seat; show discs only while the lid is
  open.

### Per mode

| Situation | What shows |
| --- | --- |
| Home console game | Its console, cartridge or disc in it |
| Handheld (Game Boy, GBA, Game Gear, Lynx, NGP, PSP) | The handheld lying flat or propped up, screen dark. An option: the real TV adapters (Super Game Boy in a SNES-like shape, Game Boy Player under a GameCube-like shape, PSP's TV cable). Same trade dress caution. |
| Vectrex | Like a handheld: its own shape, screen dark |
| Arcade game on the arcade cabinet | Nothing (no table there) |
| Arcade game on the standard or wide TV | Nothing. Use `detects(system, "arcade_romset")`, not the cabinet type |
| Menu, nothing loaded | The last console played, empty, or nothing. Suggest the last console, empty |
| Video, music, YouTube | The last console, empty, or hidden. Suggest hidden for video, unchanged for music |
| Widescreen TV | Same rules; its table is wider, so space is easier |

### Setting

**Room → Furniture & props → Console** (on by default), beside "Your game on
the box". Add `show_console` to `ROOM_SWITCHES` so room presets keep it. Off
hides the node; nothing is built.

### Loading the cartridge

- On game start, the cartridge drops into the slot (or the disc lid closes)
  over about 0.5 s. The cartridge is part of the body mesh, tagged by vertex
  colour and moved in the vertex shader, as the arcade cabinet's buttons and
  the dust already are: no extra draw. It is timed inside the existing load:
  the async systems already hold a loading card (each system's `loading.hold_ms` in its `plugin.json`: 3 s for GameCube, Wii, PS2 and PSP).
  It must never lengthen the load.
- A small power light on the console comes on with the TV's power-on
  (`scripts/rendering/tv_power_on.gd`).
- The cartridge label is the game's cover (`world.game_cover`), cropped,
  already in memory. Without a cover, a plain label in the system's badge
  colour.
- Reduced animation: the cartridge is simply in place.
- Optional sound: a short synthesised clunk, like `scripts/make-tv-sounds.py`
  (CC0, no recordings).

### Approach compared

| Approach | Cost per prop | Licence work | Trade dress | Effort |
| --- | --- | --- | --- | --- |
| Revive ELIZION only | 8.5k tris, 4 MiB | Done | High (PAL SNES) | Hours, but one system |
| Download one per system | 2–35k tris, 1–4 MiB each | 20 evidence files, 20 credits, rip checks | High, 20 times | Weeks |
| **Procedural, like the VCR** | 100–1,500 tris, no textures | None | Low if shapes are original | Days for 5 shapes |
| Blender originals | 1–3k tris, vertex colour | None (own work) | Low if original | Days to a week |

## Open questions for you

1. Lower shelf (moving the VCR aside, or the console on top of it), or the
   tabletop?
2. Procedural (like the VCR) or Blender? Mix is fine: procedural for the boxy
   consoles, Blender for handhelds.
3. How close to the real consoles? Era-right colours and proportions only, or
   nearer copies with the judgement call made per console?
4. Handhelds: lying on the table, or the TV adapters?
5. What shows in video and music modes, and in the menu?
6. Delete the ELIZION entry from `THIRD_PARTY.md` and the build files, or keep
   them parked?

## Recommended first step

Build shape A (flat cartridge console) procedurally in
`scripts/rendering/room_props.gd`: one `box_into` body, a slot, a cartridge as
a second small box in the same mesh with the game's cover as its label, detail in a new
`shaders/prop_console.gdshader`. Key colour and size on `emulator.system_id`,
covering SNES, Mega Drive and N64. Wire it to the game load in `main.gd`, not
to the cover. Try it on the tabletop and on the lower shelf, measure draws and
primitives in stereo, and look at it from the seat on the Deck. If it reads,
add shapes B to E and move the per-system entries into each `plugin.json`.
