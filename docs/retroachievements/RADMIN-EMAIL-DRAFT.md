# Email to RAdmin (DRAFT, not sent)

**Status: draft for the owner to review and send, or not. Nothing has been
sent to RetroAchievements.** The research (`docs/research/RETROACHIEVEMENTS-RESEARCH.md`)
suggests asking these questions early, and applying for Hardcore no earlier
than about **18 April 2027** (six months after the first public release,
0.1.0-beta.6 on 18 October 2026). Fill in the **[OWNER]** items first.

---

**To:** RAdmin [OWNER: the current contact route, for example the RAdmin
account on retroachievements.org or the Discord ticket system]
**Subject:** CRT XR, a libretro frontend: questions before applying for Hardcore

Hello,

I make CRT XR, a free, open-source (MIT) libretro frontend that plays retro
games on a CRT in a 3D room, for the Steam Deck (with XR glasses) and Windows:
[OWNER: repository and download URLs]. Its first public release was on
18 October 2026.

CRT XR now supports RetroAchievements in **Casual mode only**, using rcheevos
v12.5.0's rc_client and rc_libretro, for cartridge consoles whose cores you
accept (Snes9x, Gambatte, mGBA, Genesis Plus GX, Stella, Beetle Lynx, Beetle
NeoPop, Beetle PCE Fast, vecx). It identifies itself as
`CRT-XR/<X.Y.Z.B> (<OS>) <core>/<version> rcheevos/12.5`, where the version is
numeric and only rises (B is the beta number, 100 for a release). It has never
used another client's user agent.

Before applying for Hardcore later, I'd be grateful for answers to three
questions:

1. **Eligibility.** CRT XR is a frontend with its own native libretro host,
   not a fork of RetroArch. Does its six months start at its own first public
   release (18 October 2026)?

2. **Input preview.** CRT XR can reduce input delay with an input preview: a
   *second, separate copy* of the core is given the playing core's save state
   each frame and runs one or two frames ahead, and only its picture is shown.
   The playing core is never rewound, and rcheevos only ever reads the playing
   core, after real frames. (A same-instance mode, Snes9x only, would be turned
   off in Hardcore.) Is the separate-copy preview acceptable in Hardcore, as
   RetroArch's run-ahead is?

3. **Offline unlocks.** Unlocks that can't be sent are written to a file in
   the app's user folder (achievement ID, game hash, time of unlock) and sent
   later with `rc_api_init_award_achievement_request`, including the seconds
   since the unlock. What does "cached securely" require beyond that, for
   example should the file be signed or encrypted?

A draft privacy policy is ready [OWNER: link once published], and the list of
shipped cores, licences and sources is in THIRD_PARTY.md [OWNER: link].

Thank you for RetroAchievements and rcheevos.

[OWNER: name]
