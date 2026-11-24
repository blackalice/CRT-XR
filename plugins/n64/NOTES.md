# Nintendo 64 plugin notes

- GLideN64 renders at the console's own 320x240, so the CRT draws native lines.
- The host applies the stick deadzone, so the core's (`mupen64plus-astick-deadzone`) is off.
- Independent C-buttons (`mupen64plus-alt-map`) give every N64 button its own
  input, so controller layouts decide the mapping; without it R2 is a C-button
  modifier and digital C is ignored.
- The core reads all three byte orders (`.z64`, `.v64`, `.n64`).
