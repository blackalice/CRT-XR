"""Isolated beta regression suites; source checkout, no user data or commercial ROMs."""
from pathlib import Path
import concurrent.futures, json, os, re, subprocess, tempfile, time, sys
ROOT=Path(__file__).resolve().parents[1]
GODOT=os.environ.get("GODOT_BIN") or str(ROOT/"tools/godot/Godot_v4.5.1-stable_win64_console.exe")
TESTS="smoke emulation multicore gamepad controller_menu menu_navigation menu_improvements menu_layout stereo_menu picture_controls picture_pipeline preferences_startup rom_locations rom_index library_cards play_qol share_and_defaults showcase_defaults music_albums music_resume tv_audio tv_power_on console_prop room_contacts user_data_migration pose_prediction display_probe startup_brand boot_warmup menu_boot menu_boot_sound menu_ambience menu_navigation_sound deck_glyphs quick_settings resume_page windows_setup disc_loading video video_menu ffmpeg_installer opentrack_tracking menu_depth room_presets box_art archives tv_atmosphere sbs_auto_switch help_article menu_on_tv menu_scroll welcome_flow menu_screensaver".split()
TESTS += ["controller_layouts", "emulation_info", "core_options", "core_options_integration", "music_visualizer", "flat_screen", "menu_reorganisation", "game_title", "game_identity", "viture_sdk", "update_check", "looks", "menu_shortcut", "rewind", "box_art_fetch", "visualiser_presets", "sleep_timer", "tv_channel", "demo_shelf", "continue_watching", "game_info", "continue_page", "settings_drawer", "home_pause_layout", "plugin_registry", "youtube_plugin", "plugin_menu", "video_fit", "emulator_plugins", "console_traits", "gamecube", "dreamcast", "this_game", "romm_plugin", "activity", "candy_cabinet", "arcade_plugin", "manual_state_menu", "emulation_load_async", "retro_achievements", "onscreen_keys", "play_diary"]
OUT=ROOT/"build/beta-review";OUT.mkdir(parents=True,exist_ok=True)
def run(name):
    isolated=tempfile.mkdtemp(prefix=name+"-",dir=OUT)
    # Linux-only plugins (Dolphin, PS2, PSP) are read on Windows too, so every suite sees every console.
    env=dict(os.environ,APPDATA=isolated,XDG_DATA_HOME=isolated,CRT_XR_TEST_ALL_PLATFORMS="1")
    try:
        flags=["--audio-driver","Dummy","--minimized"] if name in ["picture_controls","picture_pipeline","share_and_defaults","music_visualizer","flat_screen"] else ["--headless"]
        extra=["--","--windows-xr","--boot-preview"] if name=="windows_setup" else []
        result=subprocess.run([str(GODOT),*flags,"--path",str(ROOT),"--script",f"tests/{name}.gd",*extra],cwd=ROOT,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,encoding="utf-8",errors="replace",timeout=90)
        log=result.stdout
        ok=result.returncode==0 and not re.search(r"^FAIL:|SCRIPT ERROR",log,re.M)
        (OUT/(name+".log")).write_text(log,encoding="utf-8")
        # Video suites need FFmpeg and tests/make_video_fixtures.py clips; without
        # them they skip, and say why, rather than fail.
        skipped=re.search(r"^CHECKS SKIPPED: (.*)$",log,re.M)
        return {"test":name,"passed":ok,"exit_code":result.returncode,**({"skipped":skipped.group(1)} if skipped else {})}
    except subprocess.TimeoutExpired as error:
        data=error.stdout or b""
        (OUT/(name+".log")).write_text(data if isinstance(data,str) else data.decode("utf-8",errors="replace"),encoding="utf-8")
        return {"test":name,"passed":False,"timeout":True}
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    results=list(pool.map(run,sys.argv[1:] or TESTS))
if sys.argv[1:] and (OUT/"results.json").exists():
    previous=json.loads((OUT/"results.json").read_text())
    updated={x["test"]:x for x in previous}
    updated.update({x["test"]:x for x in results})
    results=[updated[name] for name in TESTS if name in updated]
(OUT/"results.json").write_text(json.dumps(results,indent=2))
for result in results:print(("FAIL " if not result["passed"] else ("SKIP " if "skipped" in result else "PASS "))+result["test"]+(" ("+result["skipped"]+")" if "skipped" in result else ""),flush=True)
print(f"BETA SUITES: {sum(x['passed'] for x in results)}/{len(results)} passed")
raise SystemExit(0 if all(x["passed"] for x in results) else 1)
