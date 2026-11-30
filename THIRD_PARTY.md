# Third-party components

Original CRT XR code uses MIT; see LICENSE and LICENSING.md. The notices below retain their own terms.

## CRT shaders

* Timothy Lottes' `crt-lottes.glsl`, public domain. The tube shader adapts its
  Gaussian beam reconstruction and neighbouring-row sampling. The shared
  `crt_beam.gdshader` cache uses the same horizontal kernels.
* Viacheslav Slavinsky's `pal-singlepass.glsl`, Copyright 2016, BSD 2-Clause.
  The shared composite shader adapts its carrier modulation/demodulation,
  20-tap FIR filter and colour matrices. NTSC uses the supplied YIQ matrices
  with an NTSC carrier and line phase approximation.

Original sources, full notices and pinned provenance are in `third_party/shaders/`.
The export script copies them into `licenses/shaders/` alongside the application.

## Native dependencies

The app's emulator host dynamically loads an existing Libretro core. No console
BIOS, commercial ROMs or third-party game artwork are supplied.

Consoles that are emulator plugins ship their core inside the plugin's folder:
`plugins/<id>/` holds the core, its licence (as listed below), its source archive
under `sources/` and its build record (`core-builds.json`). Today: SNES
(Snes9x), Sega (Genesis Plus GX, with its libchdr, LZMA SDK, zlib and zstd
notices), PlayStation (PCSX ReARMed, with its Lightrec, GNU Lightning, libchdr,
LZMA and mman-win32 notices), Atari 2600 (Stella), Neo Geo Pocket (Beetle
NeoPop), Atari Lynx (Beetle Lynx), PC Engine (Beetle PCE Fast), Game Boy
(Gambatte), Game Boy Advance (mGBA), NES (Nestopia), Vectrex (vecx), Nintendo
64 (Mupen64Plus-Next, with its core, RSP and GLideN64 notices) and Dreamcast
(Flycast, with its libchdr, Asio, Xbyak and tinygettext notices and the VMU
patch), and in Linux and Steam Deck builds Dolphin (GameCube and Wii, with its
`Sys` data and `Dolphin-LICENSES/`), LRPS2 (PlayStation 2) and PPSSPP (PSP, with
its assets). Every licence also stays in `cores/`.

* LRPS2 (PlayStation 2; Linux and Steam Deck builds, `plugins/ps2`), a libretro
  build of PCSX2, GPL version 3, the PCSX2 team and libretro contributors.
  Source: https://github.com/libretro/ps2/tree/88098c430d1e20f7541e4160b9a17e1f90d83446
  with the CRT XR patches in `cores/sources/lrps2-*.patch`. Full licence:
  `cores/LRPS2-LICENSE.txt`. Build evidence: `cores/lrps2-test-build.json`. No
  PlayStation 2 BIOS is included.
* PPSSPP (PSP; Linux and Steam Deck builds, `plugins/psp`), GPL version 2 or
  later, Henrik Rydgård and the PPSSPP contributors.
  Source: https://github.com/hrydgard/ppsspp/tree/fa50bb1976065c4f8b1b47af227d367fe9771555
  (v1.20.4) with `cores/sources/ppsspp-unload-during-boot.patch`. Licences:
  `cores/PPSSPP-LICENSE.txt` (with the PSPSDK notice) and, for the FFmpeg it
  links, `cores/PPSSPP-FFmpeg-LICENSE.txt` (LGPL version 2.1). Its assets ship in
  the plugin (`ppsspp/PPSSPP`). Build evidence: `cores/ppsspp-test-build.json`.

* Godot C++ bindings, MIT license. Source commit:
  [e83fd090](https://github.com/godotengine/godot-cpp/tree/e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77).
  The bindings license is copied alongside the extension build.

* Snes9x, its own license. Source commit:
  [1bcc369e](https://github.com/snes9xgit/snes9x/tree/1bcc369e89f08243e0a462882fb1f3e42e51de3a).
  The complete license and referenced component licenses are copied into `cores/`
  and into the local Linux package. The source is fetched by a reproducible setup
  script; it is not copied into the application source tree.
* Libretro API header, MIT license, Copyright 2010–2018 The RetroArch team.
  Its full header notice is copied into `cores/libretro-header-LICENSE.txt`.
* Nestopia Libretro, GPL version 2 (the original core file headers permit version 2 or later; preserve individual notices), Martin Freij, Nestopia UE contributors and
  Rupert Carmichael. Upstream source revision:
  https://github.com/libretro/nestopia/tree/06a8949e0b3cf60e3a38a374b1426bf40fccb9a0
  Full licence: `cores/Nestopia-LICENSE.txt`.
  CRT XR beta.14.1 applies `nestopia-boot-background.patch`: initialize the
  background palette index on startup/reset and bound its NTSC lookup index.
  The patch and exact build evidence ship under `cores/sources/` and
  `cores/core-builds.json`; see `docs/nes-core-fix.md` in the source download.
* Genesis Plus GX, Charles MacDonald, Eke-Eke and other credited contributors.
  Serves Mega Drive, Master System, Game Gear and Sega CD.
  Its custom licence prohibits sale and commercial use; bundled components
  have additional terms reproduced in `cores/Genesis-Plus-GX-LICENSE.txt`.
  CHD discs are read with the libchdr (BSD-3-Clause), LZMA SDK (public domain),
  zlib (zlib licence) and zstd (BSD) sources bundled in that tree; their notices
  are in `cores/libchdr-LICENSE.txt`, `cores/LZMA-SDK-LICENSE.txt`,
  `cores/zlib-LICENSE.txt` and `cores/zstd-LICENSE.txt`.
  Upstream source revision:
  https://github.com/libretro/Genesis-Plus-GX/tree/393f70cd64c7334564c19a424c383f53986c13f4
* Gambatte Libretro (Game Boy / Game Boy Color), GPL version 2 (its file headers grant version 2 only),
  singlam/tch and the Gambatte contributors. Upstream source revision:
  https://github.com/libretro/gambatte-libretro/tree/d9d6cd06382d1ced30de34d56d3609452323dab1
  Full licence: `cores/Gambatte-LICENSE.txt`.
* mGBA (Game Boy Advance), Mozilla Public License 2.0 (individual files keep
  their notices), Jeffrey Pfau and contributors. Upstream source revision:
  https://github.com/libretro/mgba/tree/7a12d6d4b9acb14c0ae62c9166b6a2f3d08007f6
  Full licence: `cores/mGBA-LICENSE.txt`.
* Beetle PCE Fast (PC Engine / TurboGrafx-16), GPL version 2 or
  later, the Mednafen team. Upstream source revision:
  https://github.com/libretro/beetle-pce-fast-libretro/tree/3f946f277aef3aa99a95551618bbcd1dd2bda0d9
  Full licence: `cores/Beetle-PCE-FAST-LICENSE.txt`.
* Beetle Lynx (Atari Lynx), GPL version 2 or later with Zlib-licensed
  components, the Mednafen team. Upstream source revision:
  https://github.com/libretro/beetle-lynx-libretro/tree/fcdefcfb3c11d6d2e71be076a5d3df2e88ab73ed
  Full licence: `cores/Beetle-LYNX-LICENSE.txt`.
* Beetle NeoPop (Neo Geo Pocket / Color), GPL version 2 or later, the Mednafen
  team. Upstream source revision:
  https://github.com/libretro/beetle-ngp-libretro/tree/a50d5ac288a81f2104ddf43195a4efdd15c72227
  Full licence: `cores/Beetle-NGP-LICENSE.txt`.
* Stella (Atari 2600), GPL version 2, Bradford W. Mott, Stephen Anthony and
  the Stella team. Upstream source revision:
  https://github.com/libretro/stella/tree/ba52c43b9eda950eb0c0eec69cda9b17dee8c39b
  Full licence: `cores/Stella-LICENSE.txt`.
* vecx (Vectrex), GPL version 3, the vecx and libretro-vecx contributors.
  Upstream source revision:
  https://github.com/libretro/libretro-vecx/tree/dccff5402a16d1ea7c112095a8e42632bf149506
  Full licence: `cores/Vecx-LICENSE.md`.
* PCSX ReARMed (PlayStation), GPL version 2 or later, the PCSX, PCSX-df and
  PCSX ReARMed authors (notaz and contributors). Upstream source revision:
  https://github.com/libretro/pcsx_rearmed/tree/c8816799b50388e61cfe237fe2cdbb7d8175f20a
  Full licence: `cores/PCSX-ReARMed-LICENSE.txt`. It contains Lightrec
  (LGPL 2.1 or later, Paul Cercueil; `cores/Lightrec-LICENSE.txt`), GNU Lightning
  (LGPL 3 or later, Free Software Foundation; `cores/GNU-Lightning-LICENSE.txt`
  with `cores/GNU-Lightning-GPL-3.0-LICENSE.txt`), libchdr (BSD-3-Clause;
  `cores/PCSX-ReARMed-libchdr-LICENSE.txt`) with the LZMA SDK (public domain;
  `cores/PCSX-ReARMed-LZMA-LICENSE.txt`), miniz (MIT) and zstd (BSD), whose
  notices are in their headers in the source snapshot, and mman-win32 (MIT;
  `cores/mman-win32-LICENSE.md`). No PlayStation BIOS is included.
* Mupen64Plus-Next (Nintendo 64), GPL version 2, the Mupen64Plus and libretro
  contributors. Upstream source revision:
  https://github.com/libretro/mupen64plus-libretro-nx/tree/6752836de8b224febfd5708444755b77712ac939
  Full licence: `cores/Mupen64Plus-Next-LICENSE.txt`, with Mupen64Plus-Core and
  its HLE RSP (`cores/Mupen64Plus-core-LICENSE.txt`, `cores/Mupen64Plus-RSP-HLE-LICENSE.txt`)
  and the GLideN64 renderer (GPL version 2, Sergey Lipskiy and contributors;
  `cores/GLideN64-LICENSE.txt`), which carries GlideHQ (GPL 2), gles2n64 (LGPL 3),
  Glow, GLSL-FXAA (MIT) and readerwriterqueue (BSD) under the
  `cores/GLideN64-*-LICENSE` files.

* Dolphin (GameCube and Wii; Linux and Steam Deck builds, `plugins/dolphin`), the Dolphin and libretro contributors.
  Source: https://github.com/libretro/dolphin/tree/b93001ed50c8b34e6ead4eed713c2005a80386e4
  Upstream's `COPYING` describes the aggregate source as GPLv3-compatible;
  individual files and dependencies retain their SPDX/component licences.
  The test package includes `cores/Dolphin-LICENSE.txt`, `cores/Dolphin-LICENSES/`,
  pinned complete source in `cores/sources/dolphin-*.tar.gz`, and build evidence
  in `cores/dolphin-test-build.json`. Redistributable Sys data is included with
  its embedded font/component notices; no console BIOS or games are included.
* FinalBurn Neo (arcade: CPS-1/2/3, Neo Geo and more), FinalBurn Neo
  licence (non-commercial: free distribution with source and this licence; no
  sale, profit or donation requests), the FinalBurn Neo team. Full licence:
  `cores/FBNeo-LICENSE.txt`. The arcade plugin's game list is generated from
  the DATs in the same source.
* MAME 0.289 (arcade; libretro's port, arcade drivers only), GPL version 2 as
  a whole, most files BSD-3-Clause, with LGPL-2.1, BSD-2-Clause, MIT, Zlib,
  BSL-1.0 and CC0 components, the MAME team. MAME is a registered trademark of
  Gregory Ember. Source:
  https://github.com/libretro/mame/tree/5f5a07748ce5c239c4118463ce8e6473743d4859
  Licences: `cores/MAME-COPYING.txt` and `cores/MAME-*.txt` (from `docs/legal`).
  The MAME plugin's game list (`plugins/mame/mame.tsv.gz`) is generated from
  mamedev's published `-listxml` for 0.289 (`mame0289lx.zip`), filtered to the
  arcade drivers the core is built with.
* Flycast (Dreamcast), GPL version 2 or later, Flycast contributors.
  Source: https://github.com/flyinghead/flycast/tree/7adbf3caef251b153e348df3f469a0f35878339d
  Full licence: `cores/Flycast-LICENSE.txt`. The OpenGL libretro build includes
  libchdr (BSD), Asio (Boost Software License), Xbyak (BSD) and tinygettext (zlib);
  their full notices ship as `cores/Flycast-*-LICENSE.txt`. Other bundled
  dependency notices remain in the complete source snapshot. Required submodules,
  including tinygettext's tinycmmc build helpers, are archived at the pinned
  tree's gitlink revisions. The CRT XR VMU patch (`scripts/core-patches/flycast-vmu-lcd.patch`) exports the LCD separately and ships with the corresponding sources. No Dreamcast BIOS or games are included.

Release cores are locally compiled from the exact revisions above. `cores/core-builds.json`
records the actual binary/source archive SHA-256 hashes, compiler versions and
build arguments (make, or CMake for mGBA and Flycast). Complete upstream source snapshots ship beside each core, in its plugin's `sources/` folder
(the Godot engine and bindings sources stay in `cores/sources/`), and in the corresponding-source download.
The release also supplies the corresponding application/host/bindings source and
build materials. Earlier buildbot binaries are kept only in ignored local backups.
No bit-for-bit equivalence with Libretro's official builds is claimed. See
`docs/CORE-DISTRIBUTION.md` for the conservative GPL treatment of the NES
in-process combination, component separation and commercial-use restrictions.

The generated diagnostic cartridges are original, asset-free test programs.
Their source generators, `tests/make_probe_rom.py` and
`tests/make_multicore_probes.py`, are provided under CC0-1.0.
They are generated under ignored `build/` and are not automatically included in exports.

## RetroAchievements (rcheevos)

* rcheevos v12.5.0, MIT licence, Copyright (c) 2018 RetroAchievements.org.
  Compiled into CRT XR's native extension to identify games, evaluate
  achievements and build requests to retroachievements.org. Source:
  https://github.com/RetroAchievements/rcheevos/tree/v12.5.0, vendored in
  `native/emulation/third_party/rcheevos/` with its `LICENSE`. Achievement
  definitions, titles and badges come from retroachievements.org when you sign
  in, and are not shipped with CRT XR.

  > MIT License
  >
  > Copyright (c) 2018 RetroAchievements.org
  >
  > Permission is hereby granted, free of charge, to any person obtaining a copy
  > of this software and associated documentation files (the "Software"), to deal
  > in the Software without restriction, including without limitation the rights
  > to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  > copies of the Software, and to permit persons to whom the Software is
  > furnished to do so, subject to the following conditions:
  >
  > The above copyright notice and this permission notice shall be included in all
  > copies or substantial portions of the Software.
  >
  > THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  > IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  > FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  > AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  > LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  > OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  > SOFTWARE.

## Game names

The library names games whose file names say little by what they contain. The
tables in `assets/game-db/`, and in emulator plugins' folders (such as
`plugins/vectrex/vectrex.tsv.gz`), are built by `scripts/build-game-db.py`;
nothing is downloaded at run time.

* Cartridge names and checksums: No-Intro (https://no-intro.org), whose Data
  Usage License (https://datomatic.no-intro.org/terms.html) allows use,
  modification and redistribution, including commercially, without attribution.
  The DATs were taken from libretro-database's `metadat/no-intro/`
  (https://github.com/libretro/libretro-database, CC BY-SA 4.0); the trimmed
  tables (`assets/game-db/*.tsv.gz` except `ps2`, and the plugins' `.tsv.gz`) are offered under CC BY-SA 4.0
  with credit to No-Intro and the libretro-database contributors. They were
  changed: only the checksum, the first 16 digits of the SHA-1 and the name are kept.
* PlayStation 2 names: PCSX2's `GameIndex.yaml` (GPL version 3, the PCSX2 team;
  its credits list sonyindex.com, serialstation.com, psxdatacenter.com and
  redump.org), from the LRPS2 core source (https://github.com/libretro/ps2,
  `tools/lrps2`). `assets/game-db/ps2.tsv.gz` keeps
  each serial, its name and region, under the same GPL version 3.
* GameCube and Wii names: GameTDB (https://www.gametdb.com), as Dolphin ships it
  in its Sys data (`wiitdb-*.txt`). GameTDB asks software that uses it to link
  to it so players can add and correct entries.
* PSP names: the Redump list PPSSPP ships as `redump.csv` in its assets. It is
  left out of the packaged PSP plugin until the Redump data licence is confirmed;
  there, PSP games are named by their file names.

Titles and publisher names belong to their owners.

## Optional CRT cabinet

**CRT TV**, by **Timothy Ahene**.
Original model: https://sketchfab.com/3d-models/crt-tv-9ba4baa106e64319a0b540cf0af5aa9e

Historical licence evidence: the creator's listing archived on **29 September
2022 at 23:04:21 UTC** displays **CC Attribution** for that same model ID:
https://web.archive.org/web/20220929230421/https://sketchfab.com/3d-models/crt-tv-9ba4baa106e64319a0b540cf0af5aa9e

On 17 October 2026 the archived HTML was independently retrieved. Both its
visible licence link and embedded model metadata identify **Creative Commons
Attribution 4.0 International**: https://creativecommons.org/licenses/by/4.0/ .
The model ID and author match the listing above. Retrieval URL, date and HTML
SHA-256 are recorded in `docs/license-evidence/crt-tv.json`. The original user
screenshot and retrieved HTML are retained locally under `build/license-evidence/`.
The current listing was also fetched: its uploaded-version UID
`43f147becf8c4edfada8951d27d34850` and source-file metadata match the archived
2022 listing. The supplied GLB identifies that same model ID; its original
Standard label is preserved unchanged. We rely on the earlier CC BY 4.0 grant
for this unchanged uploaded model, without claiming that converted GLB bytes
are identical across conversion dates. The provenance record includes the
source hash and comparison details.

Modifications in CRT XR: rescaling/alignment, replacement live screen/glass,
material adjustments, new baked occlusion and grain, reduced and GPU-compressed
textures, prepared Godot resources, hidden rear hardware removal and constrained rear-panel simplification, and
replacement badge using the user's
Phonysonic SVG. No endorsement by the original creator is implied.

This record documents historical licensing evidence; it does not relicense the
asset or assert that later revisions or separately accepted download terms are
covered. Preserve the CC BY 4.0 attribution, licence link and modification notice; retain
the provenance of the source revision used in a public release. The model is separate from the app's
source-code licence. See `docs/crt-model-local.md` for asset handling.

## CRT power-on sound

`assets/audio/crt-power-on.wav` is a short edited excerpt from **TV, CRT, turning on off, static, click (2012).wav** by **TRP**, published on [Freesound](https://freesound.org/people/TRP/sounds/616850/) under **CC0 1.0 Universal**. Modification and redistribution, including commercial use, are permitted. Details, source-preview and asset hashes, editing notes, and the licence text are in `third_party/audio/` and included with exported builds under `licenses/audio/`.

## VCR sounds

The VCR mechanism sounds in `assets/audio/vcr/` are original: synthesised by `scripts/make-vcr-sounds.py` from clicks, thunks, a motor and a modelled plastic cabinet, with no recordings. The generator and its sounds are provided under CC0-1.0.

The TV and room sounds in `assets/audio/tv/` (channel change, degauss, power-off, room tone, rain, clock ticks and the tube whine) are original: synthesised by `scripts/make-tv-sounds.py` from noise, clicks and tones, with no recordings. The generator and its sounds are provided under CC0-1.0.

## Wide wooden table

"Wood Drawer & Tables Set" by brandon_grey (https://sketchfab.com/brandondmc10),
https://sketchfab.com/3d-models/wood-drawer-tables-set-958db224ef514b2eabd69ac0a4e59ca0
Licensed under Creative Commons Attribution 4.0 International:
https://creativecommons.org/licenses/by/4.0/ .
The supplied GLB embeds this author, source and licence in its asset metadata.
Changes: extracted the fourth, wide table; flattened transforms, regenerated tangents,
prepared mipmapped BC7 textures, and fitted proportions to the application's CRT.
Other pieces from the set are not included. Source and preparation details: docs/wood-table.md.

## Arcade cabinet

"Astro City" (a Japanese-style sit-down arcade cabinet) by MATT (hendanagugar,
https://sketchfab.com/hendanagugar),
https://sketchfab.com/3d-models/astro-city-1b3d3548ef9e4e3aa0fffb43f5b0df93
Licensed under Creative Commons Attribution 4.0 International:
https://creativecommons.org/licenses/by/4.0/ . Listing checked on 29 November
2026; see `docs/license-evidence/candy-cab.json`.
Changes: removed every third-party logo, character print, serial plate and the
screen image; replaced the marquee, side stripes, control panel overlay, topper,
instruction strip and caution seal with CRT XR's own art (`artwork/candy-cab/`:
the side stripes, topper and caution seal CC0, drawn by
`scripts/make-candy-cab-art.py`; the marquee, control panel and instruction
strip drawn by hand for CRT XR); in Blender, remodelled the control panel's body,
rebuilt the step under it and the hood's top corners, cleaned up the shell and gave it weighted normals, refitted the instruction
strip's glass and removed the casters, rear service parts, louvres, vents, base rails, bottom plywood, underside latches, screws,
seams, coins and stickers
(`artwork/candy-cab-model/candycab-fixed.glb`); removed the underside screws and the model's screen and glass; merged
meshes by material; rebuilt smooth normals on the plain parts; baked ambient
occlusion; made a simplified copy for the cabinets beside it; compressed
textures; scaled to the app's TV. Preparation:
`scripts/prepare-candy-cab.gd`. No endorsement by the creator is implied, and
no trademark of the cabinet's original manufacturer is used.

## Arcade room lighting

"Billiard Hall" HDRI by Greg Zaal (photography) and Jarod Guest (processing),
Poly Haven, https://polyhaven.com/a/billiard_hall .
CC0 1.0 Universal: https://creativecommons.org/publicdomain/zero/1.0/ .
The 1K Radiance file is used unchanged (`assets/hdri/billiard_hall_1k.hdr`,
imported at 512 px with mipmaps) for the arcade cabinet's reflections; it is
never shown as a background. See `docs/license-evidence/hdri-billiard-hall.json`.

## Carpet surface

Carpet 012 by ambientCG, https://ambientcg.com/view?id=Carpet012 .
CC0 1.0 Universal: https://creativecommons.org/publicdomain/zero/1.0/ .
Uses the original 1K colour, OpenGL normal and roughness maps. Runtime shading
uses a warm neutral tint, softened normal strength, mip filtering and no displacement.
Download archive SHA-256: f5c459f278a3b50dc5c2bf535b8c3b6fd4bb6fc458c836b64023961b167fe4f6.

## Streaming MP3 decoder

[dr_mp3 0.7.4](https://github.com/mackron/dr_libs/blob/master/dr_mp3.h), David Reid, used under MIT-0 (the selected dual-license option). Vendored source and SHA256 are recorded in `third_party/audio/dr_mp3-LICENSE.txt`; exported builds include the notice in `licenses/audio/`. Based on minimp3 (CC0). No music or station recordings are bundled.

## Video playback (FFmpeg)

Video playback uses FFmpeg's libraries, loaded at runtime; CRT XR does not compile, link or ship any FFmpeg code, library or codec. On SteamOS and other Linux systems it uses the system's own FFmpeg (7.1: libavcodec 61; or 8.x: libavcodec 62). If neither is present, videos are not offered.

On Windows, which has no system FFmpeg, the user can choose **Set up video playback**. CRT XR then downloads only the five libraries it uses (avcodec, avformat, avutil, swscale, swresample) from the LGPL builds published at <https://github.com/BtbN/FFmpeg-Builds>, checks each against its archive's CRC-32 and keeps them in its own user-data folder, with a `source.cfg` recording where they came from. These libraries are FFmpeg's, under the GNU LGPL 2.1 or later; their source and licence are at that address and at <https://ffmpeg.org>. Codec availability and any codec licensing follow the FFmpeg build in use.

Only FFmpeg's public headers are vendored, for compiling the loader: 7.1.1 in `native/emulation/third_party/ffmpeg-61/` and 8.1.3 in `native/emulation/third_party/ffmpeg-62/`, under the GNU LGPL 2.1 or later (`COPYING.LGPLv2.1` in each; source tarballs and SHA-256 in each `README.md`).

## Menu icons

Fifteen menu icons in `assets/icons/menu/`, and the D-pad and pointer in `assets/icons/glyphs/`, are tiles from Kenney's 1-Bit Pack (www.kenney.nl), under CC0 1.0; credit is not required but is given here. The tiles used, the pack version and its download hash are in `third_party/icons/README.md`, with Kenney's licence text. Twenty-nine console icons in `assets/icons/consoles/` are by Tatohead, from Console-Iconset (https://github.com/Tatohead/Console-Iconset), used with credit as its README asks; the permission text, commit and file list are in `third_party/icons/README.md`. The other menu and console icons are original to CRT XR.

## Fonts

Open Sans, Copyright 2020 The Open Sans Project Authors, under the SIL Open Font License 1.1. The unmodified variable font is `assets/fonts/OpenSans.ttf`; its licence, pinned source and SHA-256 are in `third_party/fonts/` and included with exported builds under `licenses/fonts/`.

DotGothic16, Copyright 2020 The DotGothic16 Project Authors, under the SIL Open Font License 1.1. The unmodified font is `assets/fonts/DotGothic16.ttf`, used for the menus; its licence, pinned source and SHA-256 are in `third_party/fonts/` and included with exported builds under `licenses/fonts/`.

VCR OSD Mono, by Riciery Leal, is used unmodified (`assets/fonts/VCR_OSD_MONO.ttf`) for the green VCR on-screen text on videos. dafont lists it as "100% Free", and a comment on its dafont page states it is fully free to use; the download itself carries no licence text. Source, retrieval date and SHA-256 are in `third_party/fonts/README.md`.

## Super Retro Game Console

“Super Retro Game Console” by **ELIZION**, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). [Original model](https://sketchfab.com/3d-models/super-retro-game-console-d672d0ac1d6a4d238314d6675f8f92b2), [creator](https://sketchfab.com/ELIZION).

Modified for CRT XR: controller/buttons and hidden underside fittings removed, remaining console meshes merged, 1K textures mipmapped and compressed, authored occlusion combined into base colour, placement and separate cable meshes added. Creator has not endorsed CRT XR. Original downloads remain unchanged; hashes and preparation details accompany the exported asset.

## Godot engine

Godot Engine 4.5.1, MIT licence, Godot Engine contributors. Official engine licence and third-party copyright notices accompany builds under `licenses/godot/`, copied from `third_party/godot/` (upstream tag 4.5.1-stable). Engine source: https://github.com/godotengine/godot/tree/4.5.1-stable .

## Music visualiser

projectM v4.1.8 (LGPL-2.1-or-later), dynamically loaded with an offscreen rendering patch. See third_party/projectm for full notices, modifications and reproducible builds. Windows also uses GLEW 2.2.0; its full notices are retained there. The three bundled MilkDrop presets are original CRT XR work under MIT.
