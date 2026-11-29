"""Builds plugins/arcade/arcade.tsv.gz from FinalBurn Neo's own DATs.

The arcade plugin names games and checks romsets from this table. It is read
from the DATs in FinalBurn Neo's source tree (tools/fbneo/dats, the same pinned
revision as the core), so the sets it describes are the sets the core plays.
The DATs are part of FinalBurn Neo's source and carry its licence.

One set per line, tab-separated:
  set  title  year  maker  system  parent  romof  flags  roms
system: cps1, cps2, cps3, neogeo or arcade (by the driver's source file).
flags: b BIOS set, v vertical, then the driver status (g good, i imperfect,
p preliminary). roms: the set's ROMs as "crc:size", space-separated, with "*"
before ones it shares with its parent (merge="...").

    python scripts/build-arcade-db.py
"""
from pathlib import Path
import gzip, re, xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
DATS = ROOT / "tools/fbneo/dats"
OUT = ROOT / "plugins/arcade/arcade.tsv.gz"
SOURCES = ["FinalBurn Neo (ClrMame Pro XML, Arcade only).dat", "FinalBurn Neo (ClrMame Pro XML, Neogeo only).dat"]


def system_for(source: str) -> str:
    source = source.replace("\\", "/").lower()
    if source.startswith("cps3/"): return "cps3"
    if "d_cps1" in source: return "cps1"
    if "d_cps2" in source: return "cps2"
    if source.startswith("neogeo/"): return "neogeo"
    return "arcade"


def clean(text: str) -> str:
    return re.sub(r"\s+", " ", (text or "").replace("\t", " ")).strip()


def main() -> None:
    lines, seen = [], set()
    for name in SOURCES:
        root = ET.parse(DATS / name).getroot()
        for game in root.iter("game"):
            set_name = game.get("name", "")
            if not set_name or set_name in seen: continue
            seen.add(set_name)
            video = game.find("video")
            driver = game.find("driver")
            flags = ("b" if game.get("isbios") == "yes" else "") + ("v" if video is not None and video.get("orientation") == "vertical" else "")
            flags += {"good": "g", "imperfect": "i", "preliminary": "p"}.get(driver.get("status") if driver is not None else "", "")
            roms = []
            for rom in game.iter("rom"):
                crc = rom.get("crc")
                if not crc or rom.get("status") == "nodump": continue
                roms.append(("*" if rom.get("merge") else "") + crc.lower() + ":" + rom.get("size", "0"))
            lines.append("\t".join([set_name, clean(game.findtext("description")), clean(game.findtext("year")), clean(game.findtext("manufacturer")),
                system_for(game.get("sourcefile", "")), game.get("cloneof", ""), game.get("romof", ""), flags, " ".join(roms)]))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(OUT, "wt", encoding="utf-8", compresslevel=9) as out:
        # Fixed timestamp-free output: gzip.open writes mtime; rewrite deterministically below.
        out.write("\n".join(sorted(lines)) + "\n")
    data = gzip.decompress(OUT.read_bytes())
    OUT.write_bytes(gzip.compress(data, compresslevel=9, mtime=0))
    print(f"Wrote {len(lines)} sets to {OUT} ({OUT.stat().st_size // 1024} KiB)")


if __name__ == "__main__":
    main()
