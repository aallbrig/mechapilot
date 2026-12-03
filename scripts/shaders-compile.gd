extends SceneTree
## Compile every .gdshader in a private copy of the project that holds only its
## shaders and shader includes, with the Compatibility renderer forced on the
## command line. Run by scripts/checks/shaders-compile, which reads the log.
##
## Godot prints a failed compile (a SHADER ERROR line, then an `at:` line with
## the include file, if any, and the line number) without telling the caller,
## so each shader is framed by a begin and an end line on stderr, the stream
## Godot's errors use, and the check attributes every error between them to
## that shader. No project code is in the copy, so nothing else prints.

const SKIPPED_DIRS: Array[String] = ["res://.godot"]


func _initialize() -> void:
	var paths: Array[String] = []
	_collect("res://", paths)
	paths.sort()
	for path: String in paths:
		printerr("shaders-compile: begin %s" % path)
		var shader: Shader = (
			ResourceLoader.load(path, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
		)
		if shader == null:
			printerr("shaders-compile: unloadable %s" % path)
		else:
			# Loading compiles; reading the uniforms makes sure it has.
			shader.get_shader_uniform_list()
			# Compatibility has no FogVolume, so a fog shader compiles but never draws.
			# A tab, which no project path holds, ends the path.
			if shader.get_mode() == Shader.MODE_FOG:
				printerr(
					(
						"shaders-compile: forward-plus-only %s\tfog shaders need the Forward+ renderer"
						% path
					)
				)
		printerr("shaders-compile: end %s" % path)
	quit(0)


func _collect(dir_path: String, out: Array[String]) -> void:
	if SKIPPED_DIRS.has(dir_path.trim_suffix("/")):
		return
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.include_hidden = true
	for sub: String in dir.get_directories():
		_collect(dir_path.path_join(sub), out)
	for file: String in dir.get_files():
		if file.get_extension().to_lower() == "gdshader":
			out.append(dir_path.path_join(file))
