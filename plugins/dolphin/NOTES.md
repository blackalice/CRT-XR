# Dolphin plugin notes

- GameCube and Wii share the Dolphin core and its defaults (`options`).
  Dolphin's own on-screen messages are off: they would draw into the game
  picture, and the room has its own.
- Wii port 1 is a Wii Remote with a Classic Controller
  (`RETRO_DEVICE_SUBCLASS(JOYPAD, 4)`): its buttons and sticks match a modern
  pad. Wii widescreen stays off: the picture is for a 4:3 CRT.
- Dolphin's `Sys` data (`dolphin-emu/Sys`, staged beside the core) is found in
  this folder, or where `CRT_XR_DOLPHIN_SYS` points (a Dolphin checkout's
  `Data/Sys`, for development).
- Linux and Steam Deck only: no Windows build of this core exists yet.
