"""Copy each emulator plugin's core into its folder in an export.

usage: stage-plugin-cores.py <exported plugins folder> <windows|linux>

For every plugin.json with the "emulator" capability, each core it names for
this platform is copied from the repository's cores/ folder into the plugin
folder, with its licence files, the source archives and patches its build
records point at, and those records as the plugin's own core-builds.json. The
plugin folder then carries everything the licences ask for, and deleting it
removes the console completely. A missing binary fails the export.
"""
from pathlib import Path
import json, shutil, sys

ROOT = Path(__file__).resolve().parents[1]
CORES = ROOT / "cores"
PLATFORM_KEYS = {"windows": "windows", "linux": "linuxbsd"}


def copy_inside(relative: str, destination: Path) -> None:
    source = (CORES / relative).resolve()
    if not source.is_relative_to(CORES.resolve()): raise SystemExit(f"Core file outside cores/: {relative}")
    target = destination / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)


def stage(plugins: Path, platform: str) -> None:
    record = json.loads((CORES / "core-builds.json").read_text(encoding="utf-8"))
    key = PLATFORM_KEYS[platform]
    for manifest_path in sorted(plugins.glob("*/plugin.json")):
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        if "emulator" not in manifest.get("capabilities", []): continue
        folder = manifest_path.parent
        builds = []
        for core, files in manifest.get("cores", {}).items():
            name = files.get(key)
            if not name: continue
            if not (CORES / name).is_file(): raise SystemExit(f"Missing emulator core for plugin {manifest['id']}: cores/{name}")
            shutil.copy2(CORES / name, folder / name)
            for licence in files.get("licenses", []): copy_inside(licence, folder)
            matching = [b for b in record["builds"] if b["core"] == core and b["platform"] == platform]
            if not matching: raise SystemExit(f"No build record for core {core} on {platform}")
            for build in matching:
                copy_inside(build["source_archive"], folder)
                for patch in build.get("patches", []): copy_inside(patch["path"], folder)
            builds += matching
        if builds:
            (folder / "core-builds.json").write_text(json.dumps({"origin": record.get("origin", ""), "builds": builds}, indent=2) + "\n", encoding="utf-8")
            print(f"Staged {', '.join(sorted({b['core'] for b in builds}))} into {folder}")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[2] not in PLATFORM_KEYS: raise SystemExit(__doc__)
    stage(Path(sys.argv[1]), sys.argv[2])
