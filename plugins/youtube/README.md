# YouTube

Your subscriptions, channels and playlists on the CRT. Videos → **YouTube**.
A personal-use feature: nothing happens until you import a subscription list
and play something. Plugin authors: see [docs/PLUGINS.md](../../docs/PLUGINS.md).

## Using it

1. **Import subscriptions…** and pick `subscriptions.csv` (Google Takeout →
   YouTube and YouTube Music → subscriptions) or a NewPipe/PipePipe subscriptions
   export. The picker lists Downloads, Documents, Home, SD cards and drives and
   works with a controller. Only the list kept inside CRT XR changes; your
   account is never touched.
2. **Subscriptions feed** merges every channel's public feed, newest first, without
   Shorts (cached for 30 minutes; the cache shows at once, then refreshes).
3. **Saved videos**: press Y on any video to keep it for later (or take it off),
   also from the pause menu while it plays. Kept on this device.
4. **Channels** → a channel's **Uploads** (paged) and **Playlists**.
5. **Search YouTube…** with the on-screen keyboard.
6. Pick a video: it plays on the CRT with the normal VCR controls (pause, seek,
   English subtitles when the video has them, Start over, Stop, broadcast framing
   and tape look). Your place is remembered. In a list, **Next** and **Previous**
   appear in the pause menu and a finished video starts the next one; unavailable
   entries are skipped, at most three in a row.
7. **Tools and storage** downloads or updates yt-dlp (Windows and Linux builds,
   checked against the SHA-256 the project publishes), shows the cache size and
   clears it.

A video being fetched shows in the chip beside the clock and in Activity (Y
stops it). Downloaded videos are listed on the Storage page (Settings → Scenes &
help → System → Storage) with a 4 GB limit.

## How it works, and its limits

- Catalogue data comes from channel feeds over HTTPS, and `yt-dlp --flat-playlist`
  for uploads, playlists and search.
- YouTube no longer offers one file with picture and sound, so `yt-dlp` fetches a
  480p H.264 + AAC copy into the plugin's cache and the native decoder plays that
  file. A video starts when its download finishes (B cancels), so long videos wait
  longer. The cache keeps 4 GB, oldest first.
- yt-dlp breaks when YouTube changes; try **Update yt-dlp** first. YouTube's terms
  restrict downloading outside its own players: this stays a personal-use feature
  and is not part of any public-distribution decision yet.
- A queue is the playable rows of the page you started from (up to 25).
- Not done: playing while still downloading, signing in (private playlists, Watch
  later), live streams, and a NewPipeExtractor backend. `resolve()` in
  `youtube.gd` is the only place that would change.
- Measured on Windows against live YouTube: feed, channel playlists, search and a
  download in about 2 s. Not yet exercised on the Steam Deck.

## Files

- `youtube.gd`: pages, the feed, playback (`resolve()`).
- `ytdlp.gd`: finding, downloading and running yt-dlp.
- `csv_import.gd`, `feed_parser.gd`: subscription files and channel feeds.
- Tests: `scripts/test-beta.py youtube_plugin plugin_menu` (offline, with a fake yt-dlp).
