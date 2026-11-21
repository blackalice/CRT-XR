# Plugin registry and YouTube in CRT XR

## First playable milestone

On a Steam Deck, open **Videos → YouTube**, search once using the on-screen keyboard, choose a playlist, save it, and play from any entry on the virtual CRT. When that video ends, the next playable entry starts. After restarting CRT XR, open the saved playlist with the controller and resume. Windows should support the same flow with a controller or keyboard. Entering a URL is optional.

Treat “saved playlists” in the first release as bookmarks on this device. Label them **Saved on this device**. A user's existing private YouTube playlists are a separate feature requiring account integration. Keep that distinction visible from the first mock-up.

## Build order

| Change | Implementation | Acceptance |
|---|---|---|
| 1. Discover plugins | Add a registry that reads versioned manifests from a bundled directory and an explicitly configured user plugin directory. Start with one capability, browsing video catalogues. Register a small offline fixture provider under tests. | An exported build discovers an external fixture without rebuilding. A malformed manifest, duplicate ID, unsupported API version or missing platform helper yields a diagnostic. Existing Videos and Games pages still open. |
| 2. Browse with a controller | Add provider entries to the existing Videos menu. Build search, results, channel, playlist and saved pages using the current menu rows and back navigation. Exercise them with fixture data, including a multi-page playlist. | A user can reach a playlist, pick an item beyond page one and return to the same row. Back cancels a pending search. A late response cannot replace the current page. |
| 3. Prove real YouTube playback | In parallel with the fixture UI, test public search, playlist pagination and playback on Windows and SteamOS. Compare the two backend approaches below before committing to a public release path. | A real playlist item produces picture and sound inside the tracked CRT. Test startup, pause, stop during loading, seek where supported and return to browsing. Record platform, backend, issues and distribution constraints. |
| 4. Connect playlists to playback | Connect the chosen backend. Store playlist bookmarks and resume positions. Add Play from here, Next and Previous. Fetch later pages on demand and resolve the next item near playback time. | Play across a page boundary, handle an unavailable entry, restart and resume, then switch to a local video. Only the active source can advance the queue. |
| 5. Package and verify | Package the optional plugin for each tested platform with its manifest, dependencies, notices and update instructions. Surface an actionable error when its backend is unavailable. | Verify on a clean Windows export and a Deck in Gaming Mode, including offline startup, keyboard invocation, glasses tracking and removal of the plugin. |

## Registry contract

Give each manifest a stable plugin ID, display name, plugin version, host API major version, capabilities and a platform-specific entry point. Read metadata without starting the plugin. Reject duplicate identities deterministically and show which package conflicts. Start a trusted helper only when its provider is opened. Keep discovery local for this release.

For an external catalogue helper, start with request IDs and newline-delimited JSON over standard input/output. Test that a packaged Godot build can start, cancel and reap the helper on both platforms. If that experiment fails, change the transport behind the provider interface. Keep thumbnails and video bytes out of the JSON messages.

The first provider operations are search, list channel items, list playlist items and open a playable item. Listing returns stable provider IDs, titles, item types, optional thumbnails and an opaque next-page token. Opening an item returns a playback description appropriate to the chosen backend. Use a separate playlist-entry identity when available so a repeated video can appear twice. The host owns UI focus, bookmarks, queue order and session lifetime.

Use this registry later to discover emulator packages, with a separate capability for libretro metadata and core binaries. Keep current core IDs, save locations and ROM detection until an emulator migration is explicitly tested. Future interactive sources such as Steam Link may need a live texture, audio and input interface. Defer that contract until the Steam Link picture can be demonstrated inside the CRT.

## YouTube backend decision

| Candidate | What to prove | Decision criterion |
|---|---|---|
| Official YouTube Data API and embedded player | Search and page through public playlists, then render the interactive player on the TV surface on Windows and SteamOS. Test controller focus, player controls, visibility, audio routing and which CRT treatments are compatible with player requirements. Measure API quota usage for a normal browsing session. | Prefer for public distribution if the supported player experience works inside the room. Account playlists would later use OAuth and the authenticated user's playlist list. |
| NewPipeExtractor helper and native playback | Use the Java extractor for catalogue navigation. Test resolving a selected item to a stream the packaged FFmpeg decoder can play. Exercise separate audio/video tracks, expired stream URLs and cancellation. Check Java packaging, extractor updates, licensing and YouTube terms. | Prototype for technical feasibility. Decide separately whether this route is supportable and distributable. A successful extraction alone does not settle that decision. |

The playback experiment is an early decision point. An official embed needs a browser surface. Extracted streams need a network-capable native playback path. Building both complete players before testing either would spend time on the most uncertain part of the design.

## Existing integration points

- In [menu_videos.gd](../scripts/ui/menu_videos.gd), add a YouTube entry alongside the local library and reuse the menu's navigation conventions. Persist query, page cursor and selected row when opening a playlist or starting playback. Fetch thumbnail images lazily so text rows become usable immediately.
- In [video_session.gd](../scripts/video/video_session.gd), the current open path globalises a filename and scans for sibling subtitles. For native network playback, introduce a media description with a stable content ID and a transient stream location. Keep local subtitle scanning on the file path. Open and cancel network requests without blocking the room. Persist progress against the content ID and discard expired locations.
- In [main.gd](../scripts/main.gd), give one active session ownership of CRT output and TV audio. Keep the YouTube queue separate from the scheduled local [TV channel](../scripts/video/tv_channel.gd). On source switch, cancel pending requests and ignore stale completion events.
- Store bookmarks by provider and playlist ID. Save the current entry and playback time. On resume, refresh the playlist so edits appear. If an entry disappeared, let the user choose a new starting point. Skip an unavailable entry with visible feedback and stop after a bounded run of failures.

## First implementation ticket

Ship changes 1 and 2 as one reviewable slice. The fixture should expose a channel, two playlists, two pages of entries and an unavailable video. Map one playable entry to a short local test clip through the existing player. The end-to-end test is **discover plugin → search → save playlist → play clip → back to the same row**. This validates the registry and the experience even while the live backend is being evaluated.

Keep Steam Link as the preferred future streaming experiment. Its acceptance test is a Steam Remote Play session visible on the virtual television, with audio and controller input working. Launching an external client alone does not demonstrate that outcome.

## Upstream references

- [NewPipeExtractor](https://github.com/TeamNewPipe/NewPipeExtractor)
- [YouTube playlist items and pagination](https://developers.google.com/youtube/v3/docs/playlistItems/list)
- [YouTube playlist discovery and authenticated ownership](https://developers.google.com/youtube/v3/docs/playlists/list)
- [YouTube embedded player requirements](https://developers.google.com/youtube/terms/required-minimum-functionality)
- [YouTube terms of service](https://www.youtube.com/static?template=terms)
