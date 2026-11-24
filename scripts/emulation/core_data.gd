extends RefCounted
## Redistributable data a core reads from its system directory (Dolphin's Sys,
## PPSSPP's assets), staged into the one system/save directory the host gives
## cores. A console names it with "core_data": {"source", "target", "required",
## "override_env"?}. It is found, in order: in the folder the console's
## override variable names (CRT_XR_DOLPHIN_SYS, for a Dolphin checkout's Sys), in
## its plugin's folder, then in core-data/ beside the application.

static func source_directory(spec: Dictionary) -> String:
	var override := OS.get_environment(str(spec.core_data.get("override_env", ""))) if spec.core_data.has("override_env") else ""
	if not override.is_empty(): return override
	if spec.has("core_data_dir") and DirAccess.dir_exists_absolute(str(spec.core_data_dir)): return spec.core_data_dir
	var base := ProjectSettings.globalize_path("res://") if OS.has_feature("editor") else OS.get_executable_path().get_base_dir()
	return base.path_join("core-data").path_join(spec.core_data.source)

static func available(spec: Dictionary) -> bool:
	if not spec.has("core_data"): return true
	for name in spec.core_data.get("required", []):
		if not FileAccess.file_exists(source_directory(spec).path_join(name)): return false
	return true

static func stage(spec: Dictionary, destination: String) -> Error:
	if not spec.has("core_data"): return OK
	if not available(spec): return ERR_FILE_NOT_FOUND
	return copy_directory(source_directory(spec), destination.path_join(spec.core_data.target))

## Copies a folder, skipping files already identical, so staging beside a running core is safe.
static func copy_directory(source: String, destination: String) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(destination)
	if error != OK: return error
	for name in DirAccess.get_files_at(source):
		var original := source.path_join(name)
		var target := destination.path_join(name)
		if FileAccess.file_exists(target) and FileAccess.get_sha256(original) == FileAccess.get_sha256(target): continue
		error = DirAccess.copy_absolute(original, target)
		if error != OK: return error
	for name in DirAccess.get_directories_at(source):
		error = copy_directory(source.path_join(name), destination.path_join(name))
		if error != OK: return error
	return OK
