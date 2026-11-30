"""Builds plugins/mame/mame.tsv.gz from MAME's own -listxml.

The MAME plugin names games and checks romsets from this table, in the same
format as the arcade plugin's (scripts/build-arcade-db.py, read by
scripts/content/arcade_sets.gd). It is read from mamedev's published listxml for
the core's exact version (tools/mame-listxml/mame0289.xml, from mame0289lx.zip
on the mame0289 release; SHA-256 checked against its SHA256SUMS), filtered to the
drivers the arcade-only core is built with (src/mame/arcade.flt in the pinned
core source, tools/mame): so the sets it describes are the sets the core plays.

One set per line, tab-separated:
  set  title  year  maker  system  parent  romof  flags  roms
system: mame. flags: b BIOS set, v vertical (rotated 90 or 270), d needs a CHD
disc or hard disk image (in a folder named after the set), then the driver
status (g good, i imperfect, p preliminary). roms: "crc:size",
space-separated, with "*" before ones it shares with its parent or BIOS
(merge="...", or an alternative BIOS's own ROMs).

Devices, mechanical games and machines that can't run are left out; BIOS sets
are kept (games need them) and marked.

    python scripts/build-mame-db.py
"""
from pathlib import Path
import gzip, re, xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
LISTXML = ROOT / "tools/mame-listxml/mame0289.xml"
FILTER = ROOT / "tools/mame/src/mame/arcade.flt"
OUT = ROOT / "plugins/mame/mame.tsv.gz"


def clean(text: str) -> str:
    return re.sub(r"\s+", " ", (text or "").replace("\t", " ")).strip()


def arcade_filter() -> tuple[set, set]:
    """The driver sources the arcade-only core is built with, and the machines it drops."""
    sources, dropped = set(), set()
    for raw in FILTER.read_text(encoding="utf-8").splitlines():
        line = raw.split("//", 1)[0].strip()
        if not line: continue
        if line.startswith("-"): dropped.add(line[1:].strip())
        elif line.startswith("+"): continue
        else: sources.add(line.replace("\\", "/"))
    return sources, dropped


def main() -> None:
    sources, dropped = arcade_filter()
    lines = []
    for _, machine in ET.iterparse(LISTXML, events=("end",)):
        if machine.tag != "machine": continue
        name = machine.get("name", "")
        source = machine.get("sourcefile", "").replace("\\", "/")
        keep = (source in sources and name not in dropped and machine.get("isdevice") != "yes"
                and machine.get("ismechanical") != "yes" and machine.get("runnable", "yes") == "yes")
        if keep:
            display = machine.find("display")
            vertical = display is not None and display.get("rotate") in ("90", "270")
            driver = machine.find("driver")
            flags = ("b" if machine.get("isbios") == "yes" else "") + ("v" if vertical else "")
            if any(disk.get("status") != "nodump" and not disk.get("optional") == "yes" for disk in machine.iter("disk")): flags += "d"
            flags += {"good": "g", "imperfect": "i", "preliminary": "p"}.get(driver.get("status") if driver is not None else "", "")
            roms = []
            for rom in machine.iter("rom"):
                crc = rom.get("crc")
                if not crc or rom.get("status") == "nodump": continue
                shared = rom.get("merge") or (rom.get("bios") and machine.get("isbios") != "yes")
                roms.append(("*" if shared else "") + crc.lower() + ":" + rom.get("size", "0"))
            lines.append("\t".join([name, clean(machine.findtext("description")), clean(machine.findtext("year")),
                clean(machine.findtext("manufacturer")), "mame", machine.get("cloneof", ""), machine.get("romof", ""),
                flags, " ".join(roms)]))
        machine.clear()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    data = ("\n".join(sorted(lines)) + "\n").encode("utf-8")
    OUT.write_bytes(gzip.compress(data, compresslevel=9, mtime=0))
    print(f"Wrote {len(lines)} sets to {OUT} ({OUT.stat().st_size // 1024} KiB)")


if __name__ == "__main__":
    main()
