extends RefCounted
## What every plugin with code implements. A plugin's entry script extends the
## base for its capability (video_source_base.gd for "video_source",
## rom_source_base.gd for "rom_source"; both extend paged_plugin_base.gd, which
## extends this). Data-only plugins ("emulator") have no entry script at all.
var api
var dir := ""
var manifest: Dictionary = {}

func setup(plugin_api) -> void:
	api = plugin_api

## "" when the plugin can work, else a short reason shown in the menu.
func unavailable_reason() -> String:
	return ""

## Label and one-line description of the plugin's entry in the menu.
func entry_label() -> String:
	return str(manifest.get("name", "Plugin"))

func entry_detail() -> String:
	return str(manifest.get("summary", ""))

## CRT XR is closing: end any process the plugin started.
func shutdown() -> void:
	pass
