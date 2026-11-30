# CRT XR privacy policy (DRAFT, not published)

**Status: draft for the owner to review. Not published, not linked from the app
or the website.** RetroAchievements' Hardcore rules ask for a privacy policy
that is easy to find and states retention periods, server locations and GDPR
handling. Items marked **[OWNER]** need a decision or a fact only the owner has.

Last updated: [OWNER: date of publication]

## Who we are

CRT XR is a free, open-source app (MIT licence) made by [OWNER: name or
"the CRT XR project"]. Contact: [OWNER: email address for privacy questions].

CRT XR has **no servers of its own and no accounts of its own**. It does not
collect analytics, crash reports or usage statistics.

## What stays on your device

Everything CRT XR keeps is stored only on your device, in its user folder
(on the Steam Deck and Linux `~/.local/share/godot/app_userdata/CRT XR/`, on
Windows `%APPDATA%\Godot\app_userdata\CRT XR\`; RetroAchievements' files are
in its `retroachievements` folder):

- your settings, play history and play diary, save games and save states;
- downloaded box art, video thumbnails and game information;
- if you sign in to RetroAchievements: your RetroAchievements username, the
  sign-in token RetroAchievements gives back, and any achievements you unlocked
  that have not yet reached RetroAchievements (with the time each was
  unlocked and the game's fingerprint).

**Your RetroAchievements password is never stored.** It is sent once, over an
encrypted connection, to RetroAchievements to sign you in, and then forgotten.

How long: until you delete it. Signing out of RetroAchievements in CRT XR
(Settings › Games › RetroAchievements › Sign out) deletes the username and
token at once. Unsent unlocks are deleted as soon as RetroAchievements
confirms them. Uninstalling CRT XR and deleting its user folder removes
everything.

## What CRT XR sends, and to whom

CRT XR only contacts other services when a feature you use needs them. Each
request carries a User-Agent naming CRT XR, its version, your operating system
and the emulator in use (for example `CRT-XR/0.1.0.15 (Linux 6.11)
Snes9x/1.63 rcheevos/12.5`), and, like any internet connection, your IP address.

### RetroAchievements (only if you sign in)

Operated by RetroAchievements.org, not by CRT XR. When you are signed in,
CRT XR sends to `retroachievements.org`:

- your username and password, once, to sign in; afterwards your username and
  sign-in token with each request;
- a fingerprint (MD5 hash) of each supported game you play, or whose page you
  open, to find its achievements. The game itself is never sent;
- that you are playing that game, while you play it (a "session" and regular
  pings, which RetroAchievements shows on your profile as rich presence);
- each achievement you unlock, with how long ago it was unlocked if it is sent
  late.

CRT XR also downloads achievement badges from `media.retroachievements.org`.

What RetroAchievements does with this is set out in its own privacy policy:
https://retroachievements.org/privacy [OWNER: confirm URL]. Their servers'
location: [OWNER: confirm from RetroAchievements' policy].

### Other features (for completeness)

[OWNER: keep or move to a general policy] Box art and game pictures from
libretro's thumbnail server and GitHub; game information from Wikipedia and
Wikidata (only the game's name is sent); update checks with GitHub (only when
turned on); RomM, YouTube and radio streams when you set them up.

## Your rights (UK GDPR and EU GDPR)

CRT XR itself holds no personal data about you on any server, so there is
nothing for us to access, correct or delete on your behalf: everything is on
your device, under your control, as described above.

For your data held by RetroAchievements (your profile, unlocks and play
history), contact RetroAchievements as described in their policy. You can sign
out in CRT XR at any time; that stops CRT XR sending anything to them.

Legal basis: CRT XR sends RetroAchievements data only because you ask it to by
signing in (performance of the service you requested / consent). [OWNER:
review with whatever advice you take.]

## Children

CRT XR does not knowingly collect data from anyone. RetroAchievements sets its
own minimum age for accounts.

## Changes

Changes to this policy are listed in the app's What's New and in this file's
history on GitHub. [OWNER: where the policy will live, for example GitHub Pages
beside the releases, and a link to it from Settings › RetroAchievements and
from the download page.]
