extends SceneTree
## Scelle l'identité de la publication dans res://build_info.cfg.
## Usage : godot --headless --path . -s res://scripts/stamp_build.gd

const BUILD_INFO := "res://build_info.cfg"
const FINGERPRINT_EXTENSIONS: Array[String] = ["gd", "tscn", "tres", "godot", "gdshader", "svg", "png", "wav", "ogg", "glb", "ttf"]
const FINGERPRINT_SKIP: Array[String] = ["build"]


func _init() -> void:
	var version := str(ProjectSettings.get_setting("application/config/version", "0"))
	var fingerprint := _fingerprint()
	var stamp := int(Time.get_unix_time_from_system())
	var cfg := ConfigFile.new()
	cfg.set_value("publication", "version", version)
	cfg.set_value("publication", "stamp", stamp)
	cfg.set_value("publication", "fingerprint", fingerprint)
	var err := cfg.save(BUILD_INFO)
	if err != OK:
		printerr("STAMP FAIL ", error_string(err))
		quit(1)
		return
	print("STAMP OK  V%s  stamp=%d  fingerprint=%s" % [version, stamp, fingerprint])
	quit(0)


func _fingerprint() -> String:
	var files: PackedStringArray = []
	_collect("res://", files)
	files.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	for path in files:
		ctx.update(path.to_utf8_buffer())
		ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


func _collect(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if dir_path == "res://" and FINGERPRINT_SKIP.has(sub):
			continue
		if not sub.begins_with("."):
			_collect(dir_path.path_join(sub), out)
	for file in dir.get_files():
		if FINGERPRINT_EXTENSIONS.has(file.get_extension().to_lower()):
			out.append(dir_path.path_join(file))
