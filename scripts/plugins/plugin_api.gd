extends RefCounted
## What every plugin sees of CRT XR. Video sources get video_sources.gd's
## VideoApi, which adds page updates and playback checks.
var owner: Node
var plugin_id := ""

func http() -> Node: return owner.http

func data_dir() -> String:
	var path: String = owner.DATA_ROOT.path_join(plugin_id)
	DirAccess.make_dir_recursive_absolute(path)
	return path

func load_script(relative: String) -> GDScript:
	return owner.Registry.load_script(str(owner.registry.plugins[plugin_id].dir).path_join(relative))
