class_name Bench
extends Node
## Dev tool: measures a stretch of play and prints one line of JSON. Added by
## the match when the game is started with `-- --bench=<seconds>`.
##
##   --bench=20            seconds to measure
##   --bench-warm=8        seconds to let the opening shot and shaders settle first
##   --bench-frames=N      measure this many frames instead of a length of time.
##                         With `--fixed-fps 60` every run then plays the same
##                         stretch of the same game, so runs can be compared.
##   --bench-tag=name      a label copied into the result
##   --bench-out=file      also append the JSON line to this file
##   --bench-window=WxH    leave fullscreen for a window of this many pixels
##   --bench-census        also print what is in the scene: triangles, copies and
##                         detail levels for every mesh being drawn
##   --bench-shots=folder  save the picture at chosen frames instead of timing it,
##                         for before-and-after comparisons. Run with
##                         `--fixed-fps 60` so both runs reach the same moment.
##                         The freeze on a big hit is timed on the real clock, so
##                         builds that draw at different speeds part ways after
##                         the first one: compare frames from before it.
##   --bench-shot-frames=  which frames, counted from the start: 600,1200,2400
##   --bench-off=a,b,c     switch parts of the picture off to see what they cost:
##                         ssr ssao ssil glow vfog fog taa fxaa aa sss dof
##                         sunshadow floodshadow shadows omni spots fill
##                         particles crowd trees scenery skaters ice snow sky
##                         hud marks labels clearcoat
##
## Run it with `--disable-vsync` and a fixed `--render-scale=`, or the frame
## rate is whatever the screen and the picture-size governor settle on.

var seconds := 20.0
var frame_count := 0
var warm := 8.0
var tag := ""
var out := ""
var off: PackedStringArray = []
var window_size := Vector2i.ZERO
var census := false
var shots := ""
var shot_frames: PackedInt32Array = [600, 1200, 2400]

var _game: Node
var _viewport_rid: RID
var _age := 0.0
var _born_msec := 0
var _frame := 0
var _shots_left := 0
var _applied := false
var _window_step := 0
var _measuring := false
var _started_usec := 0
var _last_usec := 0
var _frames: PackedFloat32Array = []
var _gpu := 0.0
var _gpu_frames := 0
var _render_cpu := 0.0
var _setup_cpu := 0.0
var _process_s := 0.0
var _physics_s := 0.0
var _physics_ticks := 0
var _draws := 0.0
var _objects := 0.0
var _prims := 0.0


func setup(args: PackedStringArray, game: Node) -> void:
	_game = game
	for arg in args:
		if arg.begins_with("--bench="):
			seconds = maxf(1.0, float(arg.trim_prefix("--bench=")))
		elif arg.begins_with("--bench-frames="):
			frame_count = maxi(1, int(arg.trim_prefix("--bench-frames=")))
		elif arg.begins_with("--bench-warm="):
			warm = maxf(0.0, float(arg.trim_prefix("--bench-warm=")))
		elif arg.begins_with("--bench-tag="):
			tag = arg.trim_prefix("--bench-tag=")
		elif arg.begins_with("--bench-out="):
			out = arg.trim_prefix("--bench-out=")
		elif arg.begins_with("--bench-window="):
			var parts := arg.trim_prefix("--bench-window=").split("x")
			if parts.size() == 2:
				window_size = Vector2i(int(parts[0]), int(parts[1]))
		elif arg == "--bench-census":
			census = true
		elif arg.begins_with("--bench-shots="):
			shots = arg.trim_prefix("--bench-shots=")
		elif arg.begins_with("--bench-shot-frames="):
			shot_frames = []
			for part in arg.trim_prefix("--bench-shot-frames=").split(",", false):
				shot_frames.append(int(part))
		elif arg.begins_with("--bench-off="):
			off = arg.trim_prefix("--bench-off=").split(",", false)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# After everything else in the frame, so a frame's own numbers are in.
	process_priority = 1000
	_viewport_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_viewport_rid, true)
	_born_msec = Time.get_ticks_msec()
	_shots_left = shot_frames.size()
	if shots != "":
		DirAccess.make_dir_recursive_absolute(shots)


func _physics_process(_dt: float) -> void:
	if _measuring:
		_physics_s += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		_physics_ticks += 1


func _process(dt: float) -> void:
	_age += dt
	_frame += 1
	# The game opens fullscreen, and leaving that takes the system a moment of
	# real time, however fast a fixed frame rate is running the game.
	var real := (Time.get_ticks_msec() - _born_msec) / 1000.0
	if window_size.x > 0 and _window_step == 0 and real > 0.4:
		_window_step = 1
		get_window().mode = Window.MODE_WINDOWED
	elif _window_step == 1 and real > 2.2:
		_window_step = 2
		get_window().size = window_size
		get_window().position = Vector2i(40, 80)
	if not _applied and _age >= minf(1.0, warm * 0.5):
		_applied = true
		_switch_off()
	if shots != "":
		# Hold the game back until the window is the asked-for size, so every
		# run reaches a chosen frame with the same picture size.
		if window_size.x > 0 and (_window_step < 2 or real < 3.2):
			OS.delay_msec(80)
		if shot_frames.has(_frame):
			_snap(_frame)
		return
	var now := Time.get_ticks_usec()
	if not _measuring:
		if _age >= warm:
			_measuring = true
			_started_usec = now
			_last_usec = now
		return
	_frames.append((now - _last_usec) / 1000.0)
	_last_usec = now
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_viewport_rid)
	if gpu > 0.0:
		_gpu += gpu
		_gpu_frames += 1
	_render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(_viewport_rid)
	_setup_cpu += RenderingServer.get_frame_setup_time_cpu()
	_process_s += Performance.get_monitor(Performance.TIME_PROCESS)
	_draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	_objects += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	_prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var done := _frames.size() >= frame_count if frame_count > 0 else (now - _started_usec) / 1000000.0 >= seconds
	if done:
		_report(now)
		if census:
			_census()
		set_process(false)
		_game.call_deferred(&"_quit_game")


func _snap(frame: int) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("%s/%s_f%05d.png" % [shots, tag, frame])
	_shots_left -= 1
	if _shots_left <= 0:
		set_process(false)
		_game.call_deferred(&"_quit_game")


func _report(now: int) -> void:
	var count := _frames.size()
	var sorted := _frames.duplicate()
	sorted.sort()
	var total_ms := (now - _started_usec) / 1000.0
	var size := get_viewport().get_visible_rect().size
	var window := get_window()
	var scale := get_viewport().scaling_3d_scale
	var result := {
		"tag": tag,
		"off": ",".join(off),
		"pond": int(_game.scenery.pond.id),
		"graphics": int(_game.locker.graphics),
		"preset": Scenery.QUALITY[_game.scenery.drawn_quality()],
		"renderer": RenderingServer.get_current_rendering_method(),
		"window": [window.size.x, window.size.y],
		"scale": snappedf(scale, 0.001),
		"drawn": [roundi(window.size.x * scale), roundi(window.size.y * scale)],
		"canvas": [roundi(size.x), roundi(size.y)],
		"frames": count,
		"fps": snappedf(count * 1000.0 / total_ms, 0.01),
		"frame_ms": snappedf(total_ms / count, 0.001),
		"frame_p50": snappedf(sorted[count / 2], 0.001),
		"frame_p95": snappedf(sorted[mini(count - 1, int(count * 0.95))], 0.001),
		"frame_p99": snappedf(sorted[mini(count - 1, int(count * 0.99))], 0.001),
		"frame_max": snappedf(sorted[count - 1], 0.001),
		"gpu_ms": snappedf(_gpu / maxi(1, _gpu_frames), 0.001),
		"render_cpu_ms": snappedf(_render_cpu / count, 0.001),
		"setup_cpu_ms": snappedf(_setup_cpu / count, 0.001),
		"process_ms": snappedf(_process_s * 1000.0 / count, 0.001),
		"physics_tick_ms": snappedf(_physics_s * 1000.0 / maxi(1, _physics_ticks), 0.0001),
		"physics_ms_per_s": snappedf(_physics_s * 1000.0 / (total_ms / 1000.0), 0.01),
		"draw_calls": roundi(_draws / count),
		"objects": roundi(_objects / count),
		"primitives": roundi(_prims / count),
		"video_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"buffer_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0, 0.1),
	}
	var line := JSON.stringify(result)
	print("BENCH ", line)
	if out != "":
		var file := FileAccess.open(out, FileAccess.READ_WRITE) if FileAccess.file_exists(out) else FileAccess.open(out, FileAccess.WRITE)
		if file != null:
			file.seek_end()
			file.store_line(line)
			file.close()


## Turn off whatever `--bench-off=` named. Costs are found by difference: run
## once with everything on and once with a part switched off.
func _switch_off() -> void:
	if off.is_empty():
		return
	var viewport := get_viewport()
	var scenery: Node = _game.scenery
	var env: Environment
	for child in scenery.get_children():
		if child is WorldEnvironment:
			env = child.environment
	for part in off:
		match part:
			"ssr": env.ssr_enabled = false
			"ssao": env.ssao_enabled = false
			"ssil": env.ssil_enabled = false
			"glow": env.glow_enabled = false
			"vfog": env.volumetric_fog_enabled = false
			"fog": env.fog_enabled = false
			"taa": viewport.use_taa = false
			"fxaa", "aa":
				viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
				if part == "aa":
					viewport.use_taa = false
			"sss":
				scenery.set_process(false)
				RenderingServer.sub_surface_scattering_set_quality(RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_DISABLED)
			"dof": _game.camera.use_lens = false
			"sunshadow":
				for light in _all(scenery, "DirectionalLight3D"):
					light.shadow_enabled = false
			"floodshadow":
				for light in _all(scenery, "SpotLight3D"):
					light.shadow_enabled = false
			"shadows":
				for light in _all(get_tree().root, "Light3D"):
					light.shadow_enabled = false
			"omni":
				for light in _all(get_tree().root, "OmniLight3D"):
					light.visible = false
			"spots":
				for light in _all(get_tree().root, "SpotLight3D"):
					light.visible = false
			"fill":
				for light in _all(scenery, "DirectionalLight3D"):
					if light.name == &"Fill":
						light.visible = false
			"particles":
				for node in _all(get_tree().root, "CPUParticles3D") + _all(get_tree().root, "GPUParticles3D"):
					node.visible = false
					node.emitting = false
			"crowd":
				for node in _all(scenery, "MultiMeshInstance3D"):
					if node.name == &"Crowd":
						node.visible = false
			"trees":
				for node in scenery.get_children():
					if node.get_class() == "Node3D" and node.get_child_count() > 0 and node.get_child(0).name.begins_with("Patch") or node.get_child_count() > 0 and node.get_child(0).name.begins_with("FarPatch"):
						node.visible = false
			"scenery":
				for node in scenery.get_children():
					if node is Node3D and not node is Light3D:
						node.visible = false
			"skaters": _game.get_node("Skaters").visible = false
			"ice": _plain(_game.rink.get_node("Ice"), Color(0.55, 0.7, 0.78), 0.2)
			"snow":
				var flat := StandardMaterial3D.new()
				flat.albedo_color = Color(0.91, 0.94, 0.985)
				flat.vertex_color_use_as_albedo = true
				for node in _all(get_tree().root, "GeometryInstance3D"):
					if _uses(node, Rink.make_snow_material()):
						node.material_override = flat
			"sky":
				env.background_mode = Environment.BG_COLOR
				env.background_color = Color(0.5, 0.6, 0.75)
				env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
				env.ambient_light_color = Color(0.6, 0.68, 0.8)
				env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
			"hud": _game.hud.visible = false
			"marks": _game.rink.marks.visible = false
			"labels":
				for node in _all(get_tree().root, "Label3D"):
					node.visible = false
			"clearcoat":
				var ice: MeshInstance3D = _game.rink.get_node("Ice")
				var mat := (ice.mesh as PlaneMesh).material as ShaderMaterial
				var plain := mat.duplicate() as ShaderMaterial
				var shader := Shader.new()
				shader.code = mat.shader.code.replace("CLEARCOAT = clean * 0.46;", "").replace("CLEARCOAT_ROUGHNESS = 0.18;", "")
				plain.shader = shader
				ice.material_override = plain
			_:
				push_warning("bench: nothing called '%s' to switch off" % part)


func _plain(node: GeometryInstance3D, color: Color, roughness: float) -> void:
	var flat := StandardMaterial3D.new()
	flat.albedo_color = color
	flat.roughness = roughness
	node.material_override = flat


func _uses(node: GeometryInstance3D, material: Material) -> bool:
	if node.material_override == material:
		return true
	var mesh: Mesh
	if node is MeshInstance3D:
		mesh = node.mesh
	elif node is MultiMeshInstance3D and node.multimesh != null:
		mesh = node.multimesh.mesh
	if mesh == null:
		return false
	for s in mesh.get_surface_count():
		if mesh.surface_get_material(s) == material:
			return true
	return false


func _all(from: Node, type: String) -> Array:
	return from.find_children("*", type, true, false)


## One line for each mesh in the scene, biggest first: how many triangles the
## camera is being asked to draw before any detail level is picked.
func _census() -> void:
	var rows := {}
	for node: GeometryInstance3D in _all(get_tree().root, "GeometryInstance3D"):
		if not node.is_visible_in_tree():
			continue
		var mesh: Mesh
		var copies := 1
		if node is MeshInstance3D:
			mesh = node.mesh
		elif node is MultiMeshInstance3D and node.multimesh != null:
			mesh = node.multimesh.mesh
			copies = node.multimesh.visible_instance_count if node.multimesh.visible_instance_count >= 0 else node.multimesh.instance_count
		if mesh == null:
			continue
		var tris := 0
		var lods := 0
		var shapes := 0
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var index: Variant = arrays[Mesh.ARRAY_INDEX]
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			tris += (index.size() if index != null else verts.size()) / 3
			var stored: Dictionary = RenderingServer.mesh_get_surface(mesh.get_rid(), s)
			lods = maxi(lods, (stored.get("lods", []) as Array).size())
			if mesh is ArrayMesh:
				shapes = (mesh as ArrayMesh).get_blend_shape_count()
		# Group by what the thing is, not by which skater or patch it belongs to.
		var path := str(node.get_path()).trim_prefix("/root/")
		var key := "%s | %s" % [_family(path), node.name]
		if not rows.has(key):
			rows[key] = {"nodes": 0, "copies": 0, "tris": 0, "surfaces": mesh.get_surface_count(), "mesh_tris": tris,
				"lods": lods, "shapes": shapes, "shadow": node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF}
		rows[key].nodes += 1
		rows[key].copies += copies
		rows[key].tris += tris * copies
	var keys := rows.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return rows[a].tris > rows[b].tris)
	var total := 0
	print("CENSUS %-52s %6s %7s %9s %9s %5s %5s %6s %6s" % ["mesh", "nodes", "copies", "tris each", "tris all", "surfs", "lods", "shapes", "shadow"])
	for key: String in keys:
		var r: Dictionary = rows[key]
		total += r.tris
		print("CENSUS %-52s %6d %7d %9d %9d %5d %5d %6d %6s" % [key.left(52), r.nodes, r.copies, r.mesh_tris, r.tris, r.surfaces, r.lods, r.shapes, "yes" if r.shadow else "no"])
	print("CENSUS total triangles in the scene: %d" % total)


func _family(path: String) -> String:
	var parts := path.split("/")
	if parts.size() >= 3 and parts[1] == "Skaters":
		return "Skaters"
	if parts.size() >= 3:
		return "%s/%s" % [parts[1], parts[2].rstrip("0123456789@")]
	return parts[parts.size() - 2] if parts.size() >= 2 else path
