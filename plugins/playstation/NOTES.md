# PlayStation plugin notes

- `"controller": 517` is a DualShock (`RETRO_DEVICE_SUBCLASS(ANALOG, 1)`). It
  stays digital until a game asks for analog, so pad-only games behave as with
  the original controller.
- PCSX ReARMed has a built-in BIOS replacement; a real BIOS (`bios_optional`)
  improves compatibility.
- `memory_card: per_game` keeps one memory card for all of a game's discs, and
  `sampled_hash` keeps the hash large `.bin` images were saved under: change
  neither, or saves stop being found.
