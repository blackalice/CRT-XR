# RomM

Games you send from your [RomM](https://romm.app) server arrive in CRT XR's ROM
library, ready to play. Needs RomM 5.4 or later. Games → **Sources** → **RomM**.
Plugin authors: see [docs/PLUGINS.md](../../docs/PLUGINS.md).

## Using it

1. **RomM address**: the address of RomM's web page, such as
   `http://192.168.1.10:8080`, typed with the on-screen keys.
2. **Pair with RomM** shows a code and a link
   (`…/pair/device?user_code=…`; RomM's page has no box for the code, so the link
   carries it). Open the link in a browser, sign in if asked, check the code
   matches and choose Approve. No password is typed on the TV; CRT XR keeps only
   the device key RomM issues, in `user://plugin_data/romm`.
3. In RomM, open a game's menu → **Install on device** → *CRT XR on …*. Within 30
   seconds it downloads into that console's folder in your ROM library (your own
   folder for the console if there is one, else RomM's name such as `gba`), the
   library refreshes and CRT XR says so. A game of several files (a disc) arrives
   as one zip, which the library plays. RomM is told done, already here, or failed
   and why.

Each game shows in **Activity** (the chip beside the clock, or Settings → Scenes &
help → System): Y stops one downloading or still queued. Games that arrive land
on the library's **Recently added** shelf and say NEW until you play them.

## How it works, and its limits

- It uses RomM's device API: pairing (`/api/auth/device/*`), `remote_install` on
  the device, and a claim of its install queue every 30 s, which also keeps the
  device listed as online in RomM (RomM drops it 90 s after the last claim).
- While a game is loaded only the claim runs: downloads wait, and one under way
  stops and starts again from the beginning when you close the game (downloads
  can't resume yet). Videos don't hold them up. RomM keeps queued games for its
  `DEVICE_INSTALL_REQUEST_TTL_DAYS` (2 days by default). Nothing appears over a
  game; what arrived shows as "While you played" on the pause menu.
- A game already here isn't downloaded again; RomM is told `already_installed`.
  "Already here" means a file of the same name in the console's folder, or the
  same contents anywhere in that console's library under any name, format or
  folder: RomM's checksums for its largest file (or zip entry) are compared with
  library files of the same size (a zip entry's CRC, a loose file's SHA-1, a CHD's
  header SHA-1). Loose files over 128 MB (disc images such as GameCube or PS2 ISOs)
  are matched by name only: they share fixed sizes, so hashing every one would
  read gigabytes from the SD card. A disc kept in another format (CHD here,
  BIN/CUE in RomM) isn't recognised, nor is a cartridge dump with a different header.
- While it looks, the game's row says "checking your library for a copy"; Stop
  ends the look at once.
- A game that can't be fetched for a reason that passes waits and is tried again
  by itself: RomM or the network unreachable, no ROM folder yet, the SD card out
  or full, or a download that receives nothing for 60 s.
- A console CRT XR doesn't play, too little free space, a different file with the
  same name, or a ROM folder that is another console's folder is reported to RomM
  as failed with the reason, and listed under Needs you in Activity.
- Three refused claims in a row (about 90 s) unpair the device; one may come from
  a proxy or a restart. If RomM hasn't switched on Install on device for it, the
  page says so and each check asks again. Unpairing also removes the device in RomM.
- Measured against RomM 5.4.1 on Windows: pairing, a Game Boy cartridge and a
  zipped GBA game sent with Install on device. Not yet exercised: large disc
  images, and pairing on the Steam Deck.

## Files

- `romm.gd`: pairing, the install queue, downloads, and its page.
- Uses the host's ROM source service (`scripts/plugins/rom_sources.gd`) and the
  library lookups in `scripts/content/library_lookup.gd`.
- Tests: `scripts/test-beta.py romm_plugin` (offline, against a fake RomM).
