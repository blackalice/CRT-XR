# Arcade cabinet art

The prints on the arcade cabinet (Picture › Fit & TV › TV for this game ›
Arcade cabinet). Every file is a plain PNG, drawn the right way up. The
`guides/` folder holds an image of the same size per file, with magenta lines
where each face of the cabinet lands, so you can see what shows and where.

| File | Size | Where it goes |
| --- | --- | --- |
| `marquee_badge.png` | 1024 × 512 | The lit badge under the hood (transparent outside its rounded plate). Also glows. |
| `marquee_upper.png` | 1024 × 128 | The lit strip above the badge. Also glows. |
| `side_left.png`, `side_right.png` | 2048 × 256 | The stripes down each side of the hood (transparent around them). |
| `control_panel.png` | 2048 × 512 | The control panel overlay. Keep the dark panels where the guide shows the buttons. |
| `topper.png` | 1024 × 512 | The card standing on top of the cabinet. |
| `instruction.png` | 1024 × 256 | The strip between the screen and the control panel. |
| `caution.png` | 128 × 128 | The small mains caution seal. |

## Repainting your cabinet

1. In the app: Room › Furniture & props › **Copy the cabinet art to edit**. It
   copies these files and their guides into your cabinet-art folder (the path
   is shown in the row's help):
   - Windows: `%APPDATA%\Godot\app_userdata\CRT XR\cabinet-art\candy\`
   - Steam Deck / Linux: `~/.local/share/godot/app_userdata/CRT XR/cabinet-art/candy/`
2. Edit them in any image editor, keeping the file names and sizes. Use a
   guide as a layer on top to line things up.
3. Back in the app: **Reload the cabinet art**. Delete a file from that folder
   to go back to CRT XR's own.

Your copies stay on your machine and survive updates. Please don't use other
companies' logos or game art in anything you share.

## Changing CRT XR's own art

The marquee badge and strip, the control panel and the instruction strip are
drawn by hand: replace those PNGs directly. The rest are drawn by
`scripts/make-candy-cab-art.py` (CC0), which leaves the hand-drawn ones alone.
After changing a file or the script (then run it), open the project once so Godot imports the PNGs, then
re-run `scripts/prepare-candy-cab.gd` to refresh the guides.
