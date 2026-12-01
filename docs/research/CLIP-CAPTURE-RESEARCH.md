# Record to tape (clip capture): research

30 November 2026 · branch `room-atmosphere` at `25e601e` · code read only, nothing changed or tested on hardware. Line numbers re-checked against `main` at `3864abc` on 1 December 2026.

The idea: hold a button to save the last 15–30 seconds of play as an MP4. While it saves, the VCR on the shelf shows a red REC light. The owner wants it only if it causes no performance problems, so this document is mostly about cost.

All figures marked *est.* are estimates from frame sizes and typical Zen 2 throughput. None has been measured on the Deck. Section 7 is the plan to measure them.

---

## Verdict

**Buildable without a performance cost, but only one way.** Record what the **emulator** produced, not what the **player** saw.

- **Capturing the rendered room view every frame is ruled out.** In Godot 4.5's Compatibility renderer, `get_image()` reads the GPU synchronously. The current screenshot path already stalls the room for about 200 ms (readback plus PNG encode). Even a native asynchronous readback would add continuous GPU, memory and encode work to the GameCube 1080p SBS benchmark, which has little headroom.
- **Recording the emulator's frames and sound costs almost nothing.** Every game picture already reaches CPU memory each frame. Hardware cores (Dolphin, LRPS2, PPSSPP) arrive through an existing asynchronous pixel-buffer read. 2D cores hand over a CPU buffer anyway. A ring of those frames plus the raw game audio needs no new GPU work. It costs a memory copy of 0.05–0.2 ms per frame, done off the main thread (*est.*).
- **The CRT look is added afterwards.** It is applied once, when the player is paused, in the menu or has quit, through an Activity job. It is never applied during play. Head movement is lost unless head pose is logged too. That is cheap (about 30 KB per 30 s), but a wobbling room view rarely makes a good clip. A flat CRT picture is the better export.
- **"Don't build it" is a real option on the Deck.** Steam's Game Recording records non-Steam shortcuts in the background with Valve's own encoder. But it records Gamescope's output, which here is the full 3840x1080 **side-by-side** frame, so clips show a doubled picture. It also cannot light the VCR. It is worth one measured trace and a mention in the guide, whatever we build.

**Recommendation:** build option (c), "tape of the signal". Keep a native ring of core frames and PCM within a fixed memory budget. Turn it into an MP4 with a flat CRT look as a background job when play is paused. Encode with VA-API on the Deck if the system FFmpeg has the encoder (not yet confirmed). Otherwise fall back to software encoding at export time, when nothing is being played.

---

## 1. What exists today

### Screenshots: synchronous GPU read

`scripts/main.gd:2162` `take_screenshot()` (F6, and the menu):

1. `await RenderingServer.frame_post_draw`
2. `views[0].get_texture().get_image()`, or `flat.view` in flat mode. This reads one eye's viewport only, without the HUD or the SBS join.
3. `image.save_png(path)` on the main thread.

The same pattern appears in `capture()` (`main.gd:1101`, preview builds) and `diagnose_view()` (`main.gd:1088`).

In Godot 4.5, `get_image()` on a texture ends up in `TextureStorage::texture_2d_get` (`drivers/gles3/storage/texture_storage.cpp`, [4.5-stable source](https://raw.githubusercontent.com/godotengine/godot/4.5-stable/drivers/gles3/storage/texture_storage.cpp)). On desktop OpenGL it unbinds any pixel-pack buffer and calls `glGetTexImage` straight into a CPU `Vector<uint8_t>`. The driver must therefore finish every queued command that touches the texture before returning. That is a full CPU–GPU sync point. On GLES/ANGLE it is a temporary framebuffer, a copy draw and `glReadPixels`, which is just as synchronous.

The project memory on GameCube benchmarking records that each PNG snapshot "stalls the room ~200 ms and causes audio recoveries". Most of that is PNG compression on the main thread, not the read. But the read alone is a sync stall plus an 8.3 MB copy per eye at 1920x1080.

### The game picture is already on the CPU every frame

- `native/emulation/libretro_host.cpp:473` `LibretroHost::video()`. 2D cores convert their buffer to RGBA8 in `host.rgba`. Hardware cores (`RETRO_HW_FRAME_BUFFER_VALID`) are read from the core's own framebuffer. When `async_readback` is on, this uses `GlContext::read_async` (`native/emulation/gl_context.cpp:276`): a two-deep pixel-pack buffer with a fence, so "the picture is one frame late" but nothing waits.
- `scripts/emulation/emulation_session.gd:932` `update_texture()` copies `core.frame()` into one reused `Image`, uploads it and emits `frame_presented(image)` (`:951`). The comment there reads "never read the GPU".
- All consoles run at **native resolution** (`docs/gamecube-integration.md`, `docs/wii-ps2-psp.md`). The largest pictures are GameCube/Wii (about 640x528), PS2 (about 640x448) and PSP (480x272). The 2x GameCube option doubles that.

### A ring-buffer prototype already exists

`scripts/diagnostics/frame_recorder.gd` (opt-in, `user://frame-record.on`) keeps the last 6 s of core frames and writes them as PNGs when the game pauses. Its header gives the cost: "about 400 MB at 640×448". It copies with `image.get_data()` on the main thread every frame. That allocates 1.1–1.4 MB per frame in GDScript. It works, but it is not how a shipping feature should copy.

### Audio

- Game sound: the core's PCM is gathered in the native host (`audio_batch`, `libretro_host.cpp:529`, `pending_pcm`). It is pushed by the core's worker thread straight into the `AudioStreamGeneratorPlayback` (`RetroCore::push_audio`, `native/emulation/retro_core.cpp:461`, and the worker comment at `:231`).
- It then plays through `tv_audio.gd`'s bus (EQ, width, panner, room reverb). In mode 0 it goes straight to `Master` (`scripts/emulation/tv_audio.gd:64`).
- Music has its own bus. `scripts/audio/visualizer_session.gd:93` already taps it with an `AudioEffectCapture`.

### The VCR prop

`scripts/rendering/crt_world.gd` drives the VCR's front panel through `vcr_counter` and `vcr_transport`. These are the uniforms `counter` and `transport` in `shaders/prop_vcr.gdshader`, whose `transport_icon()` draws play, pause and search icons. A REC state is one more icon value, plus a red dot. It costs nothing at run time. The VCR is visible only when `show_vcr` is set (`crt_world.gd:667`).

### Frame-timing tools

- `scripts/diagnostics/live_trace.gd` (`user://frame-trace.on`, controlled by `scripts/deck-dev/play-trace.sh on|off|pull`, analysed by `scripts/deck-dev/analyze-play-trace.py`) logs every room tick and draw gap, emulator step times, picture ages, audio queue, recoveries and skips.
- `scripts/deck-dev/profile-gamecube-sbs.sh` runs the F-Zero GX and Double Dash benchmark profiles at 1080p SBS.

---

## 2. Capturing what the player saw (options a and b)

### Cost per approach

| Method | Where it runs | Main-thread cost per captured frame (*est.*) | GPU cost | Verdict |
|---|---|---|---|---|
| `get_image()` on the eye viewport, 1920x1080 | Main thread, synchronous | 3–10 ms: a pipeline drain plus an 8.3 MB copy plus an `Image` allocation | Loses CPU/GPU overlap | No. It breaks a 16.7 ms frame. |
| `get_image()` on a small extra `SubViewport` (960x540) | Main thread, synchronous | 2–6 ms. Still a full drain. | Draws the room a third time, or adds a copy pass | No |
| Native pixel-pack read of the eye texture: blit to 960x540, `glReadPixels` into a PBO, fence, map one frame later | GDExtension, in `frame_post_draw`, on Godot's GL context (`RenderingServer.texture_get_native_handle`) | 0.2–0.5 ms | Blit about 0.1–0.2 ms; about 2 MB per frame over shared memory | Possible, but it needs native code inside Godot's GL state, which Godot does not support. It costs something every frame, even when no clip is ever saved. |
| RenderingDevice async `texture_get_data_async` | n/a | n/a | n/a | Not available on Compatibility |

Godot's GL Compatibility renderer runs rendering on the main thread. Anything synchronous there lands directly in the room's frame time.

### Memory for a raw ring of the view (option b)

30 s at 30 fps is 900 frames.

| Size | Format | Per frame | 30 fps rate | 30 s ring |
|---|---|---|---|---|
| 1920x1080 (one eye) | RGBA8 | 8.3 MB | 249 MB/s | 7.5 GB |
| 1280x720 | RGBA8 | 3.7 MB | 111 MB/s | 3.3 GB |
| 960x540 | RGBA8 | 2.1 MB | 62 MB/s | 1.9 GB |
| 960x540 | NV12 | 0.78 MB | 23 MB/s | 700 MB |

The Deck has 16 GB shared between CPU and GPU, and Dolphin plus the room already use several GB. Only 960x540 NV12 fits. Getting NV12 needs a GPU conversion pass or about 1 ms of CPU per frame.

### Encoding the view continuously (option a)

This means a rolling set of 1–2 s H.264 segments in RAM. 960x540 at 30 fps and about 6 Mbit/s gives 22 MB for 30 s. The memory is fine. The cost is the readback above plus an encoder session running all the time (section 3). On the Deck this is what Steam's own recorder does, outside our process.

**Conclusion:** (a) and (b) mean a permanent per-frame tax to record something that is rarely saved. They also capture the stereo room view, which makes poor 2D video. Not recommended.

---

## 3. Encoding

### Deck (SteamOS)

- **Hardware:** Van Gogh's VCN 3 block encodes H.264 and HEVC (no AV1 encode). It is fixed-function hardware, separate from the shader cores. Its cost to the room is the frame upload and memory bandwidth, not GPU time. VA-API exposes it through Mesa's `radeonsi_drv_video.so`.
- **System FFmpeg:** `docs/VIDEO-PLAYBACK-PLAN.md` ("Deck findings", 22 October 2026) records FFmpeg 7.1.1, `--enable-gpl --enable-version3`, with VA-API, Vulkan and DRM hwaccels, and VA-API H.264/HEVC **decoding** working. Encoders were not checked. Whether `h264_vaapi`, `hevc_vaapi`, `libx264` and the native `aac` encoder are present is **unknown**. This is measurement step 0. SteamOS is Arch-based, and Arch's `ffmpeg` package links x264 and x265, but SteamOS builds its own package.
- **CRT XR already loads it:** `native/emulation/video_engine.cpp` dlopens avcodec, avformat and avutil (plus swscale and swresample) and resolves a function table. It already creates a VA-API device on `/dev/dri/renderD128` (`setup_hardware`, `:343`). An encoder would add `avcodec_find_encoder_by_name`, `av_hwframe_*` and muxing calls to the same table.
- **Software x264 `ultrafast`** (*est.*): at 640x480 and 60 fps, about 3–5 ms of one Zen 2 core per frame, so 20–30% of a core all the time. At 256x224 it is about 1 ms. Acceptable at **export time** (nothing playing). Not acceptable continuously beside Dolphin or LRPS2 with MTVU, which already keep 2–3 threads busy.
- **VA-API at core size** (*est.*): RGBA→NV12 (swscale or a VA-API scaler) 0.3–1 ms of CPU, upload about 0.2 ms, encode on VCN. Clearly cheap enough to run continuously if wanted. Real figures are reported only as transcodes on other AMD parts ([Mesa issue 3540](https://gitlab.freedesktop.org/mesa/mesa/-/issues/3540) reports slow VA-API H.264 on Polaris), so measure.

### Windows

- **BtbN LGPL builds** (what *Set up video playback* downloads) leave out x264 and x265 ([BtbN/FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds): "Lacking libraries that are GPL-only. Most prominently libx264 and libx265").
- FFmpeg's own `h264_nvenc`, `h264_amf`, `h264_qsv` and `h264_mf` (Media Foundation) wrappers are LGPL-compatible. Whether each is in that build must be checked in BtbN's `scripts.d`, or by calling `avcodec_find_encoder_by_name` against the installed DLLs.
- **Media Foundation** (`h264_mf`) is the safe baseline. Windows ships an H.264 encoder (hardware MFT when the GPU has one, Microsoft's software encoder otherwise), licensed with the OS.
- Windows is secondary. An export-time-only design makes the encoder choice a matter of speed, not frame rate.

### Licensing

| Route | Licence position |
|---|---|
| SteamOS system FFmpeg, `h264_vaapi` | Same as playback today: loaded at run time, nothing shipped (`THIRD_PARTY.md`, "Video playback (FFmpeg)"). The encoder is AMD hardware via Mesa. |
| SteamOS system FFmpeg, `libx264` | x264 is GPL. CRT XR is MIT (`docs/LICENCE-PROPOSAL.md`), which is GPL-compatible. We would neither ship nor link x264 at build time, but the notices should say which encoder made a clip. Prefer VA-API anyway. |
| Windows BtbN LGPL plus `h264_mf`, `nvenc`, `amf` or `qsv` | LGPL libraries already used for playback. The OS or vendor driver supplies the codec. |
| OpenH264 | BSD source. Cisco pays the H.264 royalties only for its own binary, downloaded at run time from Cisco ([openh264.org](https://www.openh264.org/)). This is a third download path. Avoid it unless the routes above fail. |
| Bundling our own x264 or FFmpeg | No. It goes against the "ship no codecs" decision in `docs/VIDEO-PLAYBACK-PLAN.md`. |
| Audio | FFmpeg's native `aac` encoder (LGPL). Opus in MP4 is an alternative. |

H.264 patent questions follow whichever codec does the work. This research does not settle them. Hardware and OS encoders are the usual way apps avoid owning them.

---

## 4. Ring-buffer designs

All sizes are 30 s at 60 fps (1,800 frames). RGB565 is the core's own format for many 2D cores. NV12 means 1.5 bytes per pixel.

| Picture | Format | Per frame | Rate | 30 s | 15 s |
|---|---|---|---|---|---|
| 256x224 (SNES, Genesis) | RGBA8 | 229 KB | 13.8 MB/s | 413 MB | 206 MB |
| 256x224 | RGB565 | 115 KB | 6.9 MB/s | 206 MB | 103 MB |
| 320x240 (PS1 typical) | RGBA8 | 307 KB | 18.4 MB/s | 553 MB | 276 MB |
| 480x272 (PSP) | RGBA8 | 522 KB | 31 MB/s | 940 MB | 470 MB |
| 640x448 (PS2) | RGBA8 | 1.15 MB | 69 MB/s | 2.06 GB | 1.03 GB |
| 640x448 | NV12 | 430 KB | 26 MB/s | 774 MB | 387 MB |
| 640x528 (GameCube/Wii) | RGBA8 | 1.35 MB | 81 MB/s | 2.43 GB | 1.22 GB |
| 640x528 | NV12 | 507 KB | 30 MB/s | 912 MB | 456 MB |
| Any, H.264 at core size, about 5 Mbit/s | encoded | n/a | 0.6 MB/s | 19 MB | 9 MB |
| Stereo PCM, 48 kHz, s16 | raw | n/a | 0.19 MB/s | 5.8 MB | 2.9 MB |
| Head pose, one quaternion per frame | raw | 16 B | 1 KB/s | 29 KB | 14 KB |

### (a) Encode continuously into rolling segments

Small RAM. Constant CPU or VCN work and a live encoder session during play. Clips start on a keyframe, so use 1 s GOPs. Good for the view; unnecessary for core frames on the small systems.

### (b) Raw frames in RAM, encode only on save

Zero encode cost during play. Memory grows with picture size: fine for 2D systems, too large for 30 s of GameCube or PS2 in RGBA8.

### (c) Record the signal, re-apply the CRT afterwards (recommended)

Tap `host.rgba` and the PCM in the native host, on the core's worker thread where they already exist. Copy them into a preallocated ring. The copy is `memcpy` of 0.1–1.4 MB, about 0.05–0.2 ms, off the main thread (*est.*). There are no GDScript allocations, unlike `frame_recorder.gd`.

Choose the tier by picture size, within a fixed budget (suggested 512 MB, a setting):

1. **Small pictures (256x224 to 320x240):** raw, in the core's own format. 30 s fits in 200–550 MB.
2. **Large pictures (PSP, PS2, GameCube, Wii):**
   - either encode continuously at core size with `h264_vaapi` at high quality (QP about 18). That uses about 20 MB of RAM, at the per-frame cost measured in section 7;
   - or, with no hardware encoder, a raw ring that holds what the budget allows, for example about 17 s of GameCube in NV12 at 512 MB (30.4 MB/s).
   - Fast compression (LZ4 or zstd level 1, `PackedByteArray.compress`) is a third choice. But 3D frames compress perhaps only 2–3x, at about 3 ms per frame on a worker (*est.*). Measure before choosing it.
3. **Saving:** holding the button swaps the ring for a spare (pointer swap, no copy). The VCR shows REC while the window is kept, or while it keeps recording to the end of the window. A job is queued in Activity (`scripts/activity/jobs.gd`).
4. **Export job:** it runs only while the game is paused, in the menu or after quitting, matching the settled "never interrupt" Activity rule. Steps: decode the ring, apply the look, encode at 1440x1080 (4:3) with AAC, and mux to MP4. Rendering the CRT look is the hidden cost of (c). It is a full offline render plus encode on the Deck.
   - Done through a Godot `SubViewport` it needs `get_image()` per frame, so it must never run beside play.
   - A CPU-only first version (nearest-neighbour upscale plus simple scanlines in swscale or our own loop) needs no GPU at all.
   - *Est.* about 1–2× real time for 30 s at 1440x1080 with VA-API, longer with software x264.
5. **Head movement:** lost unless the `displayed` quaternion (`main.gd`) is logged per frame. Logging is trivial. Replaying it means re-rendering the room offline, which is a later extra if ever.
6. **Clip size:** a CRT mask and scanlines are hard to compress. A 30 s clip at 1440x1080, 60 fps needs about 12–16 Mbit/s to keep the mask clean, so **45–60 MB** (*est.*). A plain upscaled picture needs about half that.

What (c) loses: the room, reflections, ambience and the player's view. What it gains: a clip that reads well on a phone, no stereo doubling and no per-frame GPU cost.

### Don't build it: Steam Game Recording

Steam's recorder runs in Gaming Mode. It records in the background to a storage limit and covers non-Steam games that allow the overlay ([Engadget](https://www.engadget.com/steam-deck-gets-a-built-in-game-recorder-120019196.html), [GamingOnLinux](https://gamingonlinux.com/2024/11/steam-game-recording-has-officially-launched/page=1)).

On the Deck with glasses, CRT XR asks Gamescope for a 3840x1080 window (`docs/GAMING-MODE-SBS-INVESTIGATION.md`). Steam's clip would therefore be the side-by-side pair, unless the player is in flat mode or on the Deck's own screen. Valve says the recorder is designed to take "as little" as possible from the game. We have no Deck figures. It is free to us, and it could be documented now.

---

## 5. Audio capture

| Tap | Contains | Cost | Verdict |
|---|---|---|---|
| Native: tee `pending_pcm` into a ring inside `RetroCore::push_audio` (`retro_core.cpp:461`) | The game's own sound, before the TV EQ and room reverb | A copy of about 3 KB per frame on the core worker | **Use this.** It is exact, already timed to the frames, and covers every audio mode. |
| `AudioEffectCapture` on the TV bus | The game with the TV speaker character | One effect on the mixer thread | Misses mode 0, which sends to `Master` directly (`tv_audio.gd:64`) |
| `AudioEffectCapture` or `AudioEffectRecord` on `Master` | Everything: menu bleeps, VCR sounds, room ambience, music | Low | Not clean. Optional extra for a "room sound" export. |
| Music bus | Already captured for the visualiser (`visualizer_session.gd:93`) | n/a | Only if music clips are wanted later |

Keep the PCM at the core's own rate in the ring, with its frame stamps. The export job resamples with swresample (`swr_*` is already in the loader's library set).

---

## 6. Performance verdict

| Approach | Main thread per frame | Other CPU | GPU | RAM (30 s) | Risk to the GameCube SBS benchmark |
|---|---|---|---|---|---|
| (a) View, `get_image()`, every frame | 3–10 ms | Encode 3–5 ms | Sync drains | Small | **High.** Not viable. |
| (a) View, native PBO at 960x540, 30 fps, VA-API | 0.2–0.5 ms | About 1 ms | Blit plus VCN | About 22 MB | Medium. Constant tax. |
| (b) View, raw 960x540 NV12 | 0.2–0.5 ms plus conversion | About 1 ms | Blit | About 700 MB | Medium. Memory heavy. |
| (c) Core frames, raw (2D systems) | About 0 | 0.05 ms copy | None | 200–550 MB | **Negligible** |
| (c) Core frames, VA-API at core size (3D systems) | About 0 | 0.5–1 ms on a worker | VCN only | About 20 MB | Low. Measure. |
| (c) Core frames, raw NV12 (3D, no encoder) | About 0 | About 1 ms conversion on a worker | None | Budget-limited, about 17 s at 512 MB | Low |
| (c) Export job | n/a: only while paused or after play | Seconds to a minute per clip | Optional | Temporary | None, if kept off play time |
| Steam Game Recording | 0 in our process | Steam's encoder | Gamescope capture plus VCN | Disk | Unknown. Measure. |

---

## 7. What to measure on the Deck

Use the existing tools. Do not leave the trace flag or `frame-record.on` switched on afterwards (see `docs/DEVELOPMENT.md`, "Recording a play-session trace").

0. **Capability (read-only).**
   - `ffmpeg -hide_banner -encoders | grep -E "264|hevc|aac"`, if the CLI exists on SteamOS.
   - `vainfo | grep -i enc`, looking for `VAEntrypointEncSlice` for H264 and HEVC.
   - If there is no CLI, add a native test beside `native/emulation/tests/video_test.cpp` that calls `avcodec_find_encoder_by_name` for `h264_vaapi`, `libx264` and `aac` through the existing loader.
1. **Baseline.** Run `scripts/deck-dev/profile-gamecube-sbs.sh` with the `fzero-bench` and `mkdd-bench` profiles and snapshot interval 0. Then run a play-trace session of one 2D game (SNES) and one PS2 game (Burnout 3, the known heavy case). Record:
   - p50, p95 and p99 of `tick` and `draw` gaps;
   - emulator `steps` (`core_us`) and picture `ages`;
   - audio `recoveries` and `skips`;
   - process RSS.
2. **Ring copy cost, cheap check first.** Turn on the existing `frame_recorder.gd`, with `SECONDS` raised locally for the run, during the F-Zero bench. Do not pause, because that writes PNGs. This is the worst case, a GDScript copy on the main thread. If even this does not move p99, the native ring certainly will not.
3. **Encoder interference without writing app code.** While the benchmark runs, start a background encode with the CLI:
   - `nice ffmpeg -f lavfi -i testsrc2=640x528:60 -vaapi_device /dev/dri/renderD128 -vf format=nv12,hwupload -c:v h264_vaapi -qp 18 -f null -`
   - then the same with `-c:v libx264 -preset ultrafast -threads 1`.

   Compare traces with step 1. This gives the continuous-encode cost of option (c) tier 2 on the real APU.
4. **Native ring prototype.** Repeat step 1 with the ring on, for each tier. Pass if p99 tick and draw gaps rise by under 0.5 ms, there are no new audio recoveries, game fps is unchanged, and RSS grows by no more than the budget.
5. **Export job.** Time a 30 s export at 1440x1080 while paused: wall time, CPU, and whether the menu stays smooth.
6. **Steam Game Recording.** Run step 1 with background recording on and then off. Look at one clip to confirm what it captures in SBS and in flat mode.

---

## 8. Open questions

- Does SteamOS's FFmpeg include `h264_vaapi` and `libx264`? Does Mesa on SteamOS expose the VA-API encode entry points?
- How well do GameCube and PS2 frames compress with LZ4 or zstd? This decides whether tier 2 can skip the encoder.
- Window length: a fixed 30 s, or whatever fits the memory budget per system?
- Should the export have the CRT look by default, or a clean picture, or both?
- Should recording also cover video playback and the music visualiser? Video already has `frame_presented` (`scripts/video/video_session.gd:7`). The VCR's counter is busy during video playback, so the REC state needs to share it.
- Which button? Hold-to-save must not clash with existing chords (L+R+Start menu, R3 recentre).
- Where do clips go: the screenshot folder (`screenshot_directory()`, `main.gd:2155`, `Pictures/CRT XR`) or a `Videos` folder? Capture files count against the Deck's SD and internal storage.
- Windows: which of `h264_nvenc`, `h264_amf`, `h264_qsv` and `h264_mf` are in BtbN's LGPL build?

---

## Recommended first step

Run measurement steps 0 and 3 on the Deck. Step 0 confirms whether the encoders exist. Step 3 measures a VA-API encode beside the F-Zero GX benchmark. Together they settle whether tier 2 is free or must fall back to a short raw window. Neither needs app code. Until then, add one line to the user guide saying that Steam's Game Recording works in flat mode on the Deck.
