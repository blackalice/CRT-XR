extends SceneTree
## Plugin discovery: manifests are read without running code, problems become
## diagnostics, and a later location replaces an earlier one.
const Registry = preload("res://scripts/plugins/plugin_registry.gd")
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

func manifest(id: String, extra := {}) -> String:
	var data := {"id": id, "name": id.capitalize(), "version": "1.0.0", "api": 1, "capabilities": ["video_source"], "entry": "main.gd"}
	data.merge(extra, true)
	return JSON.stringify(data)

func make(root: String, folder: String, id: String, extra := {}) -> void:
	write(root.path_join(folder).path_join("plugin.json"), manifest(id, extra))
	write(root.path_join(folder).path_join("main.gd"), "extends \"res://scripts/plugins/plugin_base.gd\"\nfunc entry_label() -> String:\n\treturn \"" + id + "\"\n")

func run() -> void:
	var base := "user://plugin_registry_test"
	if DirAccess.dir_exists_absolute(base): OS.move_to_trash(ProjectSettings.globalize_path(base))
	var first := base + "/bundled"
	var second := base + "/user"
	make(first, "alpha", "alpha")
	make(first, "beta-v1", "beta")
	make(first, "beta-v2", "beta")
	make(first, "badapi", "badapi", {"api": 2})
	make(first, "nocaps", "nocaps", {"capabilities": []})
	make(first, "oddcap", "oddcap", {"capabilities": ["teleport"]})
	make(first, "badid", "Bad ID!")
	make(first, "elsewhere", "elsewhere", {"platforms": ["nonexistent-os"]})
	write(first + "/malformed/plugin.json", "{ not json")
	write(first + "/noentry/plugin.json", manifest("noentry"))
	write(first + "/escape/plugin.json", manifest("escape", {"entry": "../main.gd"}))
	write(first + "/escape/main.gd", "extends RefCounted\n")
	make(second, "alpha", "alpha", {"version": "2.0.0"})
	# The test runner reads every platform's plugins; a player does not.
	var all_platforms := OS.get_environment("CRT_XR_TEST_ALL_PLATFORMS")
	OS.set_environment("CRT_XR_TEST_ALL_PLATFORMS", "")
	var registry = Registry.new([{"path": first, "origin": "bundled"}, {"path": second, "origin": "user"}])
	registry.scan()
	var ids: Array = registry.plugins.keys()
	ids.sort()
	check(ids == ["alpha", "beta"], "Only valid plugins are listed: %s" % [ids])
	check(registry.plugins.alpha.version == "2.0.0" and registry.plugins.alpha.origin == "user", "A later location replaces an earlier plugin with the same id")
	check(registry.plugins.beta.dir.ends_with("beta-v1"), "Duplicate ids in one location keep the first folder alphabetically")
	var report := "\n".join(registry.diagnostics)
	check(report.contains("Duplicate plugin id “beta”") and report.contains("beta-v1") and report.contains("beta-v2"), "A duplicate id names both packages")
	check(report.contains("host API 2"), "An unsupported API version is reported")
	check(report.contains("capabilities"), "No capabilities is reported")
	check(report.contains("unknown capability"), "An unknown capability is reported")
	check(report.contains("must be lower-case"), "A bad id is reported")
	check(report.contains("not valid JSON"), "Malformed JSON is reported")
	check(report.contains("entry script main.gd is missing") or report.contains("entry script"), "A missing entry script is reported")
	check(report.contains("inside the plugin folder"), "An entry outside the folder is refused")
	check(not report.contains("elsewhere") and not registry.plugins.has("elsewhere"), "A plugin for another platform is skipped quietly")
	OS.set_environment("CRT_XR_TEST_ALL_PLATFORMS", "1")
	var everywhere = Registry.new([{"path": first, "origin": "bundled"}])
	everywhere.scan(true)
	check(everywhere.plugins.has("elsewhere"), "Tests can read every platform's plugins (CRT_XR_TEST_ALL_PLATFORMS)")
	OS.set_environment("CRT_XR_TEST_ALL_PLATFORMS", all_platforms)
	check(Registry.platform_key() in ["windows", "linuxbsd", "macos"], "The platform key is Godot's feature name, so a manifest saying linuxbsd matches Linux and the Deck: %s" % Registry.platform_key())
	check(report.contains("replaced version 1.0.0"), "Replacing a plugin notes the versions")
	check(registry.with_capability("video_source").size() == 2 and registry.with_capability("emulator").is_empty(), "Plugins are found by capability")

	var api := RefCounted.new()
	var plugin = registry.instance("alpha", api)
	check(plugin != null and plugin.entry_label() == "alpha" and plugin.dir.ends_with("alpha"), "A plugin loads from user storage at run time, only when asked")
	check(registry.instance("alpha", api) == plugin, "The running plugin is kept")
	registry.scan()

	OS.move_to_trash(ProjectSettings.globalize_path(base))
	registry.scan()
	check(registry.plugins.is_empty() or not registry.plugins.has("alpha"), "Removing the folders removes the plugins")
	quit(1 if failures > 0 else 0)
