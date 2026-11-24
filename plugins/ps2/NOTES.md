# PlayStation 2 plugin notes

- LRPS2, a libretro PCSX2, on OpenGL 3.3 at native resolution.
- It needs a real BIOS: the first of `bios_any` found is staged into its
  `pcsx2/bios` folder and chosen with `bios_option`.
- Fast boot skips the BIOS logo; MTVU runs VU1 on a thread of its own (the Deck
  has four cores; the x86 default leaves it off).
- Port 1 is the plain joypad, which LRPS2 takes as a DualShock 2; any other
  device leaves the port empty.
- Linux and Steam Deck only: no Windows build of this core exists yet.
