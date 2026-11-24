extends RefCounted
## Dolphin's redistributable Sys data, staged below dolphin-emu in the one
## system/save directory the host supplies; never into User, never importing
## standalone saves. The GameCube spec's "core_data" describes it and
## core_data.gd finds and stages it (its plugin folder, or CRT_XR_DOLPHIN_SYS);
## this keeps the older calls the GameCube tests and Deck scripts use.
const CoreData = preload("res://scripts/emulation/core_data.gd")
const Registry = preload("res://scripts/emulation/core_registry.gd")
const REQUIRED := ["codehandler.bin", "GC/dsp_coef.bin", "GC/dsp_rom.bin", "GC/font_western.bin"]
## Used when the Dolphin plugin is not installed.
const SPEC := {"core": "dolphin", "core_data": {"source": "dolphin-emu/Sys", "target": "dolphin-emu/Sys", "required": REQUIRED, "override_env": "CRT_XR_DOLPHIN_SYS"}}

static func spec() -> Dictionary:
	return Registry.BASE.get("gamecube", SPEC)

static func source_directory() -> String:
	return CoreData.source_directory(spec())

static func available() -> bool:
	return CoreData.available(spec())

static func stage(destination: String) -> Error:
	return CoreData.stage(spec(), destination)

static func copy_directory(source: String, destination: String) -> Error:
	return CoreData.copy_directory(source, destination)
