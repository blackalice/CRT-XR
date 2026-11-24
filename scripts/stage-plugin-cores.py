"""Copy each emulator plugin's core into its folder in an export.

usage: stage-plugin-cores.py <exported plugins folder> <windows|linux>

For every plugin.json with the "emulator" capability, each core it names for
this platform is copied from the repository's cores/ folder into the plugin
folder, with its licence files and folders, the source archives and patches its
build records point at, and those records as the plugin's own core-builds.json.
A core not in cores/core-builds.json names its record ("build_record", e.g.
dolphin-test-build.json). Each console's system files ("core_data") are copied
from core-data/ into the plugin too. The plugin folder then carries everything
the licences ask for, and deleting it removes the console completely.

A plugin built only for other platforms ("platforms") is removed from the
export: its consoles could not start there. A missing binary fails the export.
"""
from pathlib import Path
import json, shutil, sys

ROOT = Path(__file__).resolve().parents[1]
CORES = ROOT / "cores"
CORE_DATA = ROOT / "core-data"
PLATFORM_KEYS = {"windows": "windows", "linux": "linuxbsd"}
# Not redistributed until its licence is confirmed: Redump's lists (PPSSPP's
# game names). Without it, PSP games are named by their file names.
CORE_DATA_EXCLUDED = {"redump.csv"}


def copy_inside(relative: str, destination: Path) -> None:
    source = (CORES / relative).resolve()
    if not source.is_relative_to(CORES.resolve()): raise SystemExit(f"Core file outside cores/: {relative}")
    target = destination / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    if source.is_dir(): shutil.copytree(source, target, dirs_exist_ok=True)
    else: shutil.copy2(source, target)


def build_records(core: str, files: dict, platform: str, record: dict) -> list:
    if files.get("build_record"):
        named = json.loads((CORES / files["build_record"]).read_text(encoding="utf-8"))
        return [b for b in (named.get("builds", [named]) if isinstance(named, dict) else named) if b.get("platform") == platform]
    return [b for b in record["builds"] if b["core"] == core and b["platform"] == platform]


def stage(plugins: Path, platform: str) -> None:
    record = json.loads((CORES / "core-builds.json").read_text(encoding="utf-8"))
    key = PLATFORM_KEYS[platform]
    for manifest_path in sorted(plugins.glob("*/plugin.json")):
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        folder = manifest_path.parent
        platforms = manifest.get("platforms", [])
        if platforms and key not in platforms:
            shutil.rmtree(folder)
            print(f"Left out {manifest['id']}: built for {', '.join(platforms)} only")
            continue
        if "emulator" not in manifest.get("capabilities", []): continue
        builds = []
        for core, files in manifest.get("cores", {}).items():
            name = files.get(key)
            if not name: continue
            if not (CORES / name).is_file(): raise SystemExit(f"Missing emulator core for plugin {manifest['id']}: cores/{name}")
            shutil.copy2(CORES / name, folder / name)
            for licence in files.get("licenses", []): copy_inside(licence, folder)
            matching = build_records(core, files, platform, record)
            if not matching: raise SystemExit(f"No build record for core {core} on {platform}")
            for build in matching:
                copy_inside(build["source_archive"], folder)
                for patch in build.get("patches", []): copy_inside(patch["path"], folder)
                # Which file the record is for: a record may name its core differently ("pcsx2 (LRPS2)").
                builds.append(dict(build, binary=name))
        for system in manifest.get("systems", {}).values():
            data = system.get("core_data")
            if not data or not builds: continue
            source = CORE_DATA / data["source"]
            if not source.is_dir(): raise SystemExit(f"Missing system files for plugin {manifest['id']}: core-data/{data['source']}")
            shutil.copytree(source, folder / data["source"], dirs_exist_ok=True, ignore=shutil.ignore_patterns(*CORE_DATA_EXCLUDED))
        if builds:
            (folder / "core-builds.json").write_text(json.dumps({"origin": record.get("origin", ""), "builds": builds}, indent=2) + "\n", encoding="utf-8")
            print(f"Staged {', '.join(sorted({b['binary'] for b in builds}))} into {folder}")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[2] not in PLATFORM_KEYS: raise SystemExit(__doc__)
    stage(Path(sys.argv[1]), sys.argv[2])
