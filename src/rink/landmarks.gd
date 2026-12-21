class_name Landmarks
extends RefCounted
## The one-of-a-kind things that tell the ponds apart: fish houses, statues,
## a lighthouse, a lift bridge, a skyline, the northern lights. Each function
## builds one out of simple shapes and adds it to `parent`.
##
## Everything faces +Z, toward the camera, unless it is turned.

const SNOW := Color(0.93, 0.95, 0.99)
const TIMBER := Color("48342a")
const WARM := Color(1.0, 0.76, 0.4)

static var _grain_tex: NoiseTexture2D
static var _grain_nrm: NoiseTexture2D
static var _stone_nrm: NoiseTexture2D
static var _icicle_shared: StandardMaterial3D
static var _wood_cache: Dictionary = {}
static var _brick_cache: Dictionary = {}


static func _wood_grain(color: Color, roughness := 0.86, logs := false) -> StandardMaterial3D:
	var key := "%s_%.2f_%d" % [color.to_html(false), roughness, int(logs)]
	if _wood_cache.has(key):
		return _wood_cache[key]
	if _grain_tex == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.seed = 419
		noise.frequency = 0.055
		noise.fractal_octaves = 4
		_grain_tex = NoiseTexture2D.new()
		_grain_tex.noise = noise
		_grain_tex.width = 256
		_grain_tex.height = 256
		_grain_tex.seamless = true
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color(0.76, 0.74, 0.72), Color(1.0, 0.99, 0.97)])
		_grain_tex.color_ramp = ramp
		_grain_nrm = NoiseTexture2D.new()
		_grain_nrm.noise = noise
		_grain_nrm.width = 256
		_grain_nrm.height = 256
		_grain_nrm.seamless = true
		_grain_nrm.as_normal_map = true
		_grain_nrm.bump_strength = 4.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.albedo_texture = _grain_tex
	mat.roughness = roughness
	mat.normal_enabled = true
	mat.normal_texture = _grain_nrm
	mat.normal_scale = 0.85 if logs else 0.55
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.32, 2.2, 0.32) if logs else Vector3(0.45, 3.2, 0.45)
	_wood_cache[key] = mat
	return mat


static func _brick_mat(color: Color) -> StandardMaterial3D:
	var key := color.to_html(false)
	if _brick_cache.has(key):
		return _brick_cache[key]
	if _stone_nrm == null:
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_CELLULAR
		noise.seed = 733
		noise.frequency = 0.09
		_stone_nrm = NoiseTexture2D.new()
		_stone_nrm.noise = noise
		_stone_nrm.width = 256
		_stone_nrm.height = 256
		_stone_nrm.seamless = true
		_stone_nrm.as_normal_map = true
		_stone_nrm.bump_strength = 6.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.92
	mat.normal_enabled = true
	mat.normal_texture = _stone_nrm
	mat.normal_scale = 0.85
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * 1.4
	_brick_cache[key] = mat
	return mat


static func _icicle_mat() -> StandardMaterial3D:
	if _icicle_shared == null:
		_icicle_shared = StandardMaterial3D.new()
		_icicle_shared.albedo_color = Color(0.84, 0.93, 1.0)
		_icicle_shared.roughness = 0.08
		_icicle_shared.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		_icicle_shared.clearcoat_enabled = true
		_icicle_shared.clearcoat = 1.0
		_icicle_shared.clearcoat_roughness = 0.04
	return _icicle_shared


# ------------------------------------------------------------------ trees and rocks --

## A leafless shade tree: a trunk that forks twice.
static func bare_tree_mesh(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color("3b312d"))
	var crown := Vector3(rng.randf_range(-0.2, 0.2), 3.1, rng.randf_range(-0.2, 0.2))
	Kit.limb(st, Vector3.ZERO, crown, 0.26, 0.17, 6)
	_fork(st, rng, crown, Vector3.UP, 2.9, 0.16, 3)
	st.index()
	st.generate_normals()
	st.set_material(Kit.painted())
	return st.commit()


static func _fork(st: SurfaceTool, rng: RandomNumberGenerator, from: Vector3, heading: Vector3, length: float, radius: float, depth: int) -> void:
	var count := 3 if depth > 1 else 2
	for i in count:
		var swing := TAU * (i + rng.randf_range(-0.2, 0.2)) / count + depth * 1.3
		var out := Vector3(cos(swing), 0, sin(swing))
		var dir := (heading * 1.15 + out * rng.randf_range(0.55, 0.9)).normalized()
		var to := from + dir * length * rng.randf_range(0.8, 1.1)
		st.set_color(Color("3b312d").lerp(Color("5b4d48"), 0.25 * (3 - depth)))
		Kit.limb(st, from, to, radius, radius * 0.55, 4)
		if depth > 1:
			_fork(st, rng, to, dir, length * 0.66, radius * 0.55, depth - 1)


## A paper birch: a tall white trunk with dark scars and a few thin limbs.
static func birch_mesh(seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := Color("ece8df")
	var scar := Color("2f2a28")
	var lean := Vector3(rng.randf_range(-0.5, 0.5), 7.4, rng.randf_range(-0.5, 0.5))
	var steps := 9
	for i in steps:
		var a := lean * (float(i) / steps)
		var b := lean * (float(i + 1) / steps)
		var r := lerpf(0.15, 0.05, float(i) / steps)
		st.set_color(bark)
		Kit.limb(st, a, b.lerp(a, 0.12), r, r * 0.93, 6)
		st.set_color(scar)
		Kit.limb(st, b.lerp(a, 0.12), b, r * 1.02, r * 0.95, 6)
		if i >= 3:
			var swing := rng.randf() * TAU
			var dir := Vector3(cos(swing), rng.randf_range(0.7, 1.3), sin(swing)).normalized()
			var tip := b + dir * rng.randf_range(1.2, 2.2)
			Kit.limb(st, b, tip, r * 0.5, 0.012, 3)
			Kit.limb(st, b.lerp(tip, 0.5), b.lerp(tip, 0.5) + dir.rotated(Vector3.UP, 0.9) * 0.9, r * 0.3, 0.01, 3)
	st.index()
	st.generate_normals()
	st.set_material(Kit.painted())
	return st.commit()


## A granite boulder with snow settled on its top.
static func rock_mesh(seed_value: int) -> ArrayMesh:
	var lumps := FastNoiseLite.new()
	lumps.seed = seed_value
	lumps.frequency = 0.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 6
	var sides := 10
	var grid: Array = []
	for r in rings + 1:
		var row: Array[Vector3] = []
		var pitch := PI * r / rings
		for s in sides:
			var turn := TAU * s / sides
			var p := Vector3(sin(pitch) * cos(turn), cos(pitch), sin(pitch) * sin(turn))
			p *= 1.0 + 0.32 * lumps.get_noise_3dv(p * 1.6)
			p.y = p.y * 0.62 + 0.42
			row.append(p)
		grid.append(row)
	for r in rings:
		for s in sides:
			var quad: Array[Vector3] = [grid[r][s], grid[r][(s + 1) % sides], grid[r + 1][(s + 1) % sides], grid[r + 1][s]]
			for corner: int in [0, 1, 2, 0, 2, 3]:
				var p := quad[corner]
				var snowy := smoothstep(0.62, 0.86, p.y)
				st.set_color(Color("63666b").lerp(Color("8a8c8f"), 0.5 + 0.5 * lumps.get_noise_3dv(p * 4.0)).lerp(SNOW, snowy))
				st.add_vertex(p)
	st.index()
	st.generate_normals()
	st.set_material(Kit.painted(false))
	return st.commit()


# ---------------------------------------------------------------------- buildings --

## A cabin with a pitched roof under snow, timber porch, shutters, stacked
## firewood, icicles, lit windows and a stone chimney. Also the Nokomis warming house.
static func cabin(parent: Node3D, at: Vector3, turn: float, siding: Color, logs := false) -> Node3D:
	var house := Kit.group(parent, "WarmingHouse", at, turn)
	var wall := _wood_grain(siding, 0.88, logs)
	var snow := Rink.make_snow_material()
	var glow := Kit.lit(Color(1.0, 0.81, 0.46), 1.95)
	glow.emission = Color(1.0, 0.72, 0.35)
	var timber := _wood_grain(TIMBER, 0.88, true)
	var trim := _wood_grain(Color("dfd0b2") if not logs else Color("7e5f42"), 0.82, false)
	var shutter := _wood_grain(Color("1f342d") if not logs else Color("38261c"), 0.84, false)
	var chimney := _brick_mat(Color("683e35") if not logs else Color("6a6d72"))
	var stone := _brick_mat(Color("5d6168"))
	var cut := Kit.flat(siding.darkened(0.45))

	# Stone foundation plinth and main walls.
	Kit.add(house, Kit.box(Vector3(6.18, 0.32, 4.18)), Vector3(0.0, 0.16, 0.0), stone)
	Kit.add(house, Kit.box(Vector3(6.0, 2.55, 4.0)), Vector3(0.0, 1.44, 0.0), wall)
	for row in range(1, 12):
		Kit.add(house, Kit.box(Vector3(6.02, 0.018 if not logs else 0.036, 0.024)), Vector3(0, 0.28 + row * 0.21, 2.0), cut)

	# Corner trim boards or protruding interlocking saddle-notched log ends.
	if logs:
		var log_end := Kit.cyl(0.11, 0.11, 0.42, 8)
		var log_cap := _wood_grain(Color("9d7b56"), 0.85, false)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				for row in 10:
					var y := 0.40 + row * 0.22
					var a := Kit.add(house, log_end, Vector3(sx * 3.04, y, sz * 1.94), log_cap)
					a.rotation.z = PI * 0.5
					var b := Kit.add(house, log_end, Vector3(sx * 2.94, y + 0.11, sz * 2.04), log_cap)
					b.rotation.x = PI * 0.5
		# Exposed gable ridge log & purlins projecting under the eaves.
		for px: float in [-1.0, 1.0]:
			Kit.add(house, Kit.cyl(0.10, 0.10, 6.95, 8), Vector3(0.0, 3.30, px * 0.95), timber).rotation.z = PI * 0.5
		Kit.add(house, Kit.cyl(0.12, 0.12, 7.05, 8), Vector3(0.0, 3.82, 0.0), timber).rotation.z = PI * 0.5
	else:
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				Kit.add(house, Kit.box(Vector3(0.15, 2.58, 0.15)), Vector3(sx * 2.96, 1.44, sz * 1.96), trim)

	# Pitched timber roof, fascia boards, snow blanket, and hanging icicles.
	for side: float in [-1.0, 1.0]:
		var slope := side * 0.52
		var eave := Vector3(0.0, 3.30, side * 1.18)
		Kit.add(house, Kit.box(Vector3(6.75, 0.18, 2.84)), eave, timber).rotation.x = slope
		Kit.add(house, Kit.box(Vector3(6.82, 0.22, 2.88)), eave + Vector3.UP * 0.20, snow).rotation.x = slope
	# Decorative front & back bargeboards along roof rake.
	Kit.add(house, Kit.prism(Vector3(4.0, 1.24, 6.0)), Vector3(0, 3.32, 0), wall).rotation.y = PI / 2
	var icicles: Array = []
	for k in 13:
		var ix := -3.0 + k * 0.50 + sin(k * 2.7) * 0.12
		var ilen := 0.22 + 0.22 * absf(sin(k * 3.9 + 0.7))
		icicles.append(Transform3D(Basis.from_scale(Vector3(0.028, ilen, 0.028)), Vector3(ix, 2.66 - ilen * 0.45, 2.40)))
	Kit.copies(house, "Icicles", Kit.cyl(1.0, 0.0, 1.0, 5), icicles, false).material_override = _icicle_mat()

	# Masonry chimney with cap and snow crest.
	Kit.add(house, Kit.box(Vector3(0.56, 1.45, 0.56)), Vector3(1.9, 4.10, -0.6), chimney)
	Kit.add(house, Kit.box(Vector3(0.68, 0.14, 0.68)), Vector3(1.9, 4.82, -0.6), stone)
	Kit.add(house, Kit.box(Vector3(0.68, 0.09, 0.68)), Vector3(1.9, 4.93, -0.6), snow)

	# Front timber entry porch canopy, posts, steps, sconce lantern, and paneled door.
	Kit.add(house, Kit.box(Vector3(1.95, 0.12, 1.18)), Vector3(-1.6, 2.50, 2.56), timber).rotation.x = 0.24
	Kit.add(house, Kit.box(Vector3(2.02, 0.14, 1.22)), Vector3(-1.6, 2.62, 2.56), snow).rotation.x = 0.24
	for side: float in [-1.0, 1.0]:
		Kit.add(house, Kit.box(Vector3(0.11, 2.28, 0.11)), Vector3(-1.6 + side * 0.84, 1.26, 2.98), timber)
		var brace := Kit.add(house, Kit.box(Vector3(0.08, 0.42, 0.08)), Vector3(-1.6 + side * 0.72, 2.18, 2.86), timber)
		brace.rotation = Vector3(-0.6, 0.0, side * 0.55)
	Kit.add(house, Kit.box(Vector3(1.96, 0.18, 1.05)), Vector3(-1.6, 0.18, 2.52), timber)
	Kit.add(house, Kit.box(Vector3(1.75, 0.10, 0.36)), Vector3(-1.6, 0.07, 3.16), timber)
	Kit.add(house, Kit.box(Vector3(1.22, 2.12, 0.12)), Vector3(-1.6, 1.22, 2.03), trim)
	Kit.add(house, Kit.box(Vector3(1.02, 2.02, 0.08)), Vector3(-1.6, 1.20, 2.08), timber)
	# Transom window pane & brass doorknob on the front door.
	Kit.add(house, Kit.box(Vector3(0.76, 0.46, 0.06)), Vector3(-1.6, 1.76, 2.12), glow)
	Kit.add(house, Kit.ball(0.045, -1.0, 8), Vector3(-1.22, 1.12, 2.15), Kit.flat(Color("d6a84a"), 0.28))
	# Warm glowing porch sconce above the door frame.
	Kit.add(house, Kit.box(Vector3(0.14, 0.22, 0.14)), Vector3(-0.88, 1.98, 2.14), Kit.flat(Color("1c1e22"), 0.4))
	Kit.add(house, Kit.ball(0.065, -1.0, 8), Vector3(-0.88, 1.95, 2.18), Kit.lit(Color(1.0, 0.82, 0.46), 4.2))

	# Six-pane lit windows with wooden shutters and snow-topped sills.
	for x: float in [0.3, 1.9]:
		Kit.add(house, Kit.box(Vector3(1.24, 1.04, 0.10)), Vector3(x, 1.66, 2.05), trim)
		Kit.add(house, Kit.box(Vector3(1.06, 0.86, 0.08)), Vector3(x, 1.66, 2.10), glow)
		Kit.add(house, Kit.box(Vector3(1.10, 0.05, 0.08)), Vector3(x, 1.66, 2.15), timber)
		for mx: float in [-0.20, 0.20]:
			Kit.add(house, Kit.box(Vector3(0.045, 0.88, 0.08)), Vector3(x + mx, 1.66, 2.15), timber)
		Kit.add(house, Kit.box(Vector3(1.38, 0.09, 0.34)), Vector3(x, 1.15, 2.17), snow)
		for side: float in [-1.0, 1.0]:
			Kit.add(house, Kit.box(Vector3(0.28, 0.98, 0.06)), Vector3(x + side * 0.74, 1.66, 2.06), shutter)

	# Stacked split firewood neatly tucked under the right front wall.
	var fire_bark := _wood_grain(Color("5d402b"), 0.92, true)
	var fire_split := Kit.flat(Color("c49a6c"), 0.90)
	Kit.add(house, Kit.box(Vector3(1.12, 0.06, 0.44)), Vector3(1.10, 0.30, 2.24), timber)
	for row in 3:
		for col in 5:
			var lx := 0.68 + col * 0.21 + (row % 2) * 0.07
			var ly := 0.41 + row * 0.16
			Kit.add(house, Kit.cyl(0.075, 0.08, 0.38, 6), Vector3(lx, ly, 2.24), fire_bark if (col + row) % 2 == 0 else fire_split).rotation.x = PI * 0.5
	Kit.add(house, Kit.box(Vector3(1.16, 0.08, 0.46)), Vector3(1.10, 0.86, 2.24), snow)

	# Pair of wooden hockey sticks leaning beside the warming house porch.
	var stick_wood := _wood_grain(Color("8c5e35"), 0.75, false)
	var tape := Kit.flat(Color("16181c"), 0.9)
	for i in 2:
		var st := Kit.group(house, "PorchStick", Vector3(-2.62 + i * 0.18, 0.28, 2.18))
		st.rotation = Vector3(-0.22, 0.15 * i, 0.14 - 0.10 * i)
		Kit.add(st, Kit.box(Vector3(0.032, 1.38, 0.024)), Vector3(0, 0.69, 0), stick_wood)
		Kit.add(st, Kit.box(Vector3(0.28, 0.065, 0.018)), Vector3(0.12, 0.05, 0), tape).rotation.z = 0.25
	Kit.bake_group(house, true, 0.75)
	return house


## A big old house on the parkway, with textured clapboard, porch, shutters and lit windows.
static func house(parent: Node3D, at: Vector3, turn: float, siding: Color, rng: RandomNumberGenerator) -> Node3D:
	var home := Kit.group(parent, "House", at, turn)
	var wide := rng.randf_range(9.0, 13.0)
	var tall := rng.randf_range(5.6, 7.2)
	var deep := 8.0
	var wall := _wood_grain(siding, 0.88, false)
	var roof := Kit.flat(Color("282a31"), 0.88)
	var trim := Kit.flat(Color("e8e2d6"), 0.82)
	var shutter := Kit.flat(siding.darkened(0.55), 0.85)
	var snow := Rink.make_snow_material()
	var pane := Kit.lit(WARM, 2.3)
	var dark := Kit.flat(Color("101622"), 0.22)
	Kit.add(home, Kit.box(Vector3(wide + 0.16, 0.45, deep + 0.16)), Vector3(0, 0.22, 0), _brick_mat(Color("5d6067")))
	Kit.add(home, Kit.box(Vector3(wide, tall, deep)), Vector3(0, tall * 0.5 + 0.2, 0), wall)
	Kit.add(home, Kit.prism(Vector3(deep + 0.8, 2.9, wide + 0.8)), Vector3(0, tall + 1.65, 0), roof).rotation.y = PI / 2
	for side: float in [-1.0, 1.0]:
		var slab := Kit.add(home, Kit.box(Vector3(wide + 0.76, 0.24, deep * 0.62)), Vector3(0, tall + 1.76, side * deep * 0.27), snow)
		slab.rotation.x = side * 0.59
	Kit.add(home, Kit.box(Vector3(0.95, 2.5, 0.95)), Vector3(wide * 0.28, tall + 2.4, -1.0), _brick_mat(Color("5d3a33")))
	# Covered front porch with columns and warm porch light.
	var porch_w := minf(wide * 0.55, 5.4)
	Kit.add(home, Kit.box(Vector3(porch_w, 0.18, 1.8)), Vector3(0, 2.75, deep * 0.5 + 0.9), roof).rotation.x = 0.18
	Kit.add(home, Kit.box(Vector3(porch_w + 0.1, 0.16, 1.85)), Vector3(0, 2.90, deep * 0.5 + 0.9), snow).rotation.x = 0.18
	for side: float in [-1.0, 1.0]:
		Kit.add(home, Kit.box(Vector3(0.18, 2.55, 0.18)), Vector3(side * (porch_w * 0.44), 1.38, deep * 0.5 + 1.65), trim)
	Kit.add(home, Kit.ball(0.11, -1.0, 8), Vector3(0, 2.55, deep * 0.5 + 1.3), Kit.lit(WARM, 3.6))
	var columns := int(wide / 2.6)
	for floor_index in 2:
		for i in columns:
			var x := (i - (columns - 1) * 0.5) * 2.5
			var y := 1.85 + floor_index * (tall - 2.6) * 0.62
			if floor_index == 0 and i == columns / 2:
				Kit.add(home, Kit.box(Vector3(1.28, 2.34, 0.1)), Vector3(x, 1.32, deep * 0.5 + 0.03), trim)
				Kit.add(home, Kit.box(Vector3(1.08, 2.22, 0.1)), Vector3(x, 1.30, deep * 0.5 + 0.06), _wood_grain(Color("3a1d18"), 0.8))
				continue
			Kit.add(home, Kit.box(Vector3(1.28, 1.68, 0.08)), Vector3(x, y, deep * 0.5 + 0.02), trim)
			Kit.add(home, Kit.box(Vector3(1.04, 1.44, 0.08)), Vector3(x, y, deep * 0.5 + 0.05), pane if rng.randf() < 0.62 else dark)
			Kit.add(home, Kit.box(Vector3(1.08, 0.06, 0.08)), Vector3(x, y, deep * 0.5 + 0.08), trim)
			Kit.add(home, Kit.box(Vector3(0.06, 1.48, 0.08)), Vector3(x, y, deep * 0.5 + 0.08), trim)
			for side: float in [-1.0, 1.0]:
				Kit.add(home, Kit.box(Vector3(0.28, 1.60, 0.05)), Vector3(x + side * 0.78, y, deep * 0.5 + 0.03), shutter)
	# Parkway houses sit >50m from the rink behind the trees.
	Kit.bake_group(home, at.z > -42.0, 1.2)
	return home


## An ice fishing shack on skids, with wood siding, propane tank, stovepipe and snow.
static func fish_house(parent: Node3D, at: Vector3, turn: float, paint: Color, rng: RandomNumberGenerator) -> Node3D:
	var shack := Kit.group(parent, "FishHouse", at, turn)
	var wide := rng.randf_range(2.3, 3.0)
	var tall := rng.randf_range(1.95, 2.3)
	var deep := rng.randf_range(2.8, 3.8)
	var wall := _wood_grain(paint, 0.86, false)
	var trim := Kit.flat(Color("f1ede2") if paint.get_luminance() < 0.55 else Color("2f3b46"))
	var dark := Kit.flat(Color("23262b"), 0.55)
	var snow := Rink.make_snow_material()
	for side: float in [-1.0, 1.0]:
		Kit.add(shack, Kit.box(Vector3(0.14, 0.18, deep + 0.78)), Vector3(side * wide * 0.36, 0.16, 0), dark)
		Kit.add(shack, Kit.box(Vector3(0.09, tall, 0.09)), Vector3(side * wide * 0.5, tall * 0.5 + 0.24, deep * 0.5), trim)
	Kit.add(shack, Kit.box(Vector3(wide, tall, deep)), Vector3(0, tall * 0.5 + 0.24, 0), wall)
	var tip := 0.13
	var roof := Kit.add(shack, Kit.box(Vector3(wide + 0.34, 0.09, deep + 0.44)), Vector3(0, tall + 0.4, 0), dark)
	roof.rotation.x = -tip
	Kit.add(shack, Kit.box(Vector3(wide + 0.26, 0.17, deep + 0.34)), Vector3(0, tall + 0.52, 0), snow).rotation.x = -tip
	Kit.add(shack, Kit.box(Vector3(0.84, 1.72, 0.07)), Vector3(-wide * 0.16, 1.1, deep * 0.5 + 0.02), trim)
	Kit.add(shack, Kit.box(Vector3(0.72, 1.60, 0.07)), Vector3(-wide * 0.16, 1.08, deep * 0.5 + 0.04), _wood_grain(paint.darkened(0.32), 0.85))
	Kit.add(shack, Kit.ball(0.035, -1.0, 6), Vector3(-wide * 0.16 + 0.24, 1.05, deep * 0.5 + 0.09), Kit.flat(Color("c6c9cf"), 0.3))
	Kit.add(shack, Kit.box(Vector3(0.62, 0.50, 0.07)), Vector3(wide * 0.26, 1.5, deep * 0.5 + 0.02), trim)
	Kit.add(shack, Kit.box(Vector3(0.52, 0.40, 0.07)), Vector3(wide * 0.26, 1.5, deep * 0.5 + 0.04), Kit.flat(Color("1c3147"), 0.18))
	Kit.add(shack, Kit.box(Vector3(0.54, 0.035, 0.07)), Vector3(wide * 0.26, 1.5, deep * 0.5 + 0.06), trim)
	Kit.add(shack, Kit.box(Vector3(0.035, 0.42, 0.07)), Vector3(wide * 0.26, 1.5, deep * 0.5 + 0.06), trim)
	# White 20-lb propane cylinder strapped outside on the front-right skid.
	Kit.add(shack, Kit.cyl(0.14, 0.14, 0.48, 10), Vector3(wide * 0.5 + 0.18, 0.48, deep * 0.25), Kit.flat(Color("eceff2"), 0.45))
	Kit.add(shack, Kit.cyl(0.09, 0.12, 0.09, 8), Vector3(wide * 0.5 + 0.18, 0.76, deep * 0.25), dark)
	var pipe := Vector3(wide * 0.26, tall + 0.82, -deep * 0.2)
	Kit.add(shack, Kit.cyl(0.07, 0.07, 0.9, 8), pipe, dark)
	Kit.add(shack, Kit.cyl(0.02, 0.13, 0.12, 8), pipe + Vector3.UP * 0.5, dark)
	Kit.bake_group(shack, at.z > -32.0 and absf(at.x) < 44.0, 0.85)
	return shack


## Wood smoke drifting up and away from a stovepipe or chimney.
static func smoke(parent: Node3D, at: Vector3, drift := Vector3(0.5, 0.0, 0.1), dark := false) -> CPUParticles3D:
	var puff := SphereMesh.new()
	puff.radius = 0.22
	puff.height = 0.44
	puff.radial_segments = 8
	puff.rings = 4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.2, 0.26, 0.26) if dark else Color(0.93, 0.94, 0.96, 0.3)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = mat
	var plume := CPUParticles3D.new()
	plume.name = "Smoke"
	plume.mesh = puff
	plume.position = at
	plume.amount = 14
	plume.lifetime = 3.4
	plume.preprocess = 3.4
	plume.direction = Vector3.UP
	plume.spread = 9.0
	plume.gravity = drift
	plume.initial_velocity_min = 0.6
	plume.initial_velocity_max = 0.9
	plume.scale_amount_min = 0.5
	plume.scale_amount_max = 1.0
	plume.scale_amount_curve = Curve.new()
	plume.scale_amount_curve.add_point(Vector2(0.0, 0.4))
	plume.scale_amount_curve.add_point(Vector2(1.0, 2.6))
	plume.color_ramp = Gradient.new()
	plume.color_ramp.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(plume)
	return plume


## A pickup parked on the ice with snow on the hood and roof. Its length runs along X.
static func truck(parent: Node3D, at: Vector3, turn: float, paint: Color) -> Node3D:
	var rig := Kit.group(parent, "Truck", at, turn)
	var body := Kit.flat(paint, 0.45)
	var dark := Kit.flat(Color("15181d"), 0.6)
	var glass := Kit.flat(Color("1b2a3a"), 0.15)
	var chrome := Kit.flat(Color("c3c8cf"), 0.3)
	var snow := Kit.flat(SNOW, 0.95)
	Kit.add(rig, Kit.box(Vector3(5.1, 0.72, 1.95)), Vector3(0, 0.95, 0), body)
	Kit.add(rig, Kit.box(Vector3(1.85, 0.78, 1.8)), Vector3(0.35, 1.68, 0), body)
	Kit.add(rig, Kit.box(Vector3(1.6, 0.56, 1.83)), Vector3(0.35, 1.7, 0), glass)
	Kit.add(rig, Kit.box(Vector3(1.89, 0.56, 1.5)), Vector3(0.35, 1.7, 0), glass)
	Kit.add(rig, Kit.box(Vector3(1.9, 0.1, 1.82)), Vector3(0.35, 2.1, 0), body)
	Kit.add(rig, Kit.box(Vector3(1.8, 0.1, 1.7)), Vector3(0.35, 2.2, 0), snow)
	Kit.add(rig, Kit.box(Vector3(1.5, 0.08, 1.8)), Vector3(1.75, 1.34, 0), snow)
	Kit.add(rig, Kit.box(Vector3(1.75, 0.06, 1.62)), Vector3(-1.5, 1.3, 0), dark)
	Kit.add(rig, Kit.box(Vector3(1.6, 0.12, 1.5)), Vector3(-1.5, 1.34, 0), snow)
	for end: float in [-1.0, 1.0]:
		Kit.add(rig, Kit.box(Vector3(0.14, 0.2, 2.0)), Vector3(end * 2.58, 0.72, 0), chrome)
		for side: float in [-1.0, 1.0]:
			var wheel := Kit.add(rig, Kit.cyl(0.43, 0.43, 0.3, 14), Vector3(end * 1.6, 0.53, side * 0.92), dark)
			wheel.rotation.x = PI / 2
			Kit.add(rig, Kit.cyl(0.2, 0.2, 0.32, 10), Vector3(end * 1.6, 0.53, side * 0.92), chrome).rotation.x = PI / 2
	for side: float in [-1.0, 1.0]:
		Kit.add(rig, Kit.box(Vector3(0.06, 0.16, 0.3)), Vector3(2.56, 1.08, side * 0.7), Kit.lit(Color("fff4d2"), 0.6))
		Kit.add(rig, Kit.box(Vector3(0.06, 0.16, 0.22)), Vector3(-2.56, 1.08, side * 0.78), Kit.flat(Color("a3161c")))
	Kit.bake_group(rig, true, 0.65)
	return rig


## A snowmobile. Its length runs along X.
static func sled(parent: Node3D, at: Vector3, turn: float, paint: Color) -> Node3D:
	var rig := Kit.group(parent, "Snowmobile", at, turn)
	var body := Kit.flat(paint, 0.4)
	var dark := Kit.flat(Color("16181c"), 0.7)
	Kit.add(rig, Kit.box(Vector3(1.5, 0.3, 0.5)), Vector3(-0.25, 0.32, 0), dark)
	Kit.add(rig, Kit.box(Vector3(1.0, 0.36, 0.72)), Vector3(0.55, 0.62, 0), body).rotation.z = -0.12
	Kit.add(rig, Kit.box(Vector3(1.0, 0.2, 0.44)), Vector3(-0.45, 0.66, 0), dark)
	Kit.add(rig, Kit.box(Vector3(0.06, 0.4, 0.62)), Vector3(0.32, 0.98, 0), Kit.flat(Color("22303d"), 0.15)).rotation.z = -0.5
	Kit.add(rig, Kit.box(Vector3(0.05, 0.05, 0.84)), Vector3(0.2, 0.94, 0), dark)
	for side: float in [-1.0, 1.0]:
		Kit.add(rig, Kit.box(Vector3(1.0, 0.05, 0.14)), Vector3(0.95, 0.14, side * 0.46), dark)
		Kit.add(rig, Kit.box(Vector3(0.06, 0.4, 0.06)), Vector3(0.85, 0.36, side * 0.46), dark).rotation.z = 0.3
	Kit.bake_group(rig, true, 0.45)
	return rig


## An upturned canoe resting on two sawhorses, with snow along its keel.
static func canoe(parent: Node3D, at: Vector3, turn: float, paint: Color) -> Node3D:
	var rack := Kit.group(parent, "Canoe", at, turn)
	var hull := SphereMesh.new()
	hull.is_hemisphere = true
	hull.radius = 0.42
	hull.height = 0.42
	hull.radial_segments = 14
	hull.rings = 5
	Kit.add(rack, hull, Vector3(0, 0.82, 0), Kit.flat(paint, 0.5)).scale = Vector3(6.2, 1.0, 1.0)
	Kit.add(rack, hull, Vector3(0, 1.0, 0), Kit.flat(SNOW, 0.95)).scale = Vector3(4.6, 0.62, 0.62)
	var wood := Kit.flat(TIMBER)
	for end: float in [-1.0, 1.0]:
		Kit.add(rack, Kit.box(Vector3(0.1, 0.1, 1.1)), Vector3(end * 1.3, 0.78, 0), wood)
		for side: float in [-1.0, 1.0]:
			Kit.add(rack, Kit.box(Vector3(0.08, 0.8, 0.08)), Vector3(end * 1.3, 0.42, side * 0.42), wood).rotation.x = side * 0.2
	Kit.bake_group(rack, true, 0.5)
	return rack


# ----------------------------------------------------------------- lights at night --

## A row of candles frozen into blocks of ice, the way the lake is lit for the
## luminary ski. One draw call for all of them.
static func luminaries(parent: Node3D, spots: Array) -> MultiMeshInstance3D:
	var block := Kit.cyl(0.15, 0.17, 0.32, 8)
	var mat := Kit.lit(Color(1.0, 0.86, 0.6), 2.6)
	mat.emission = Color(1.0, 0.66, 0.26)
	block.material = mat
	var poses: Array = []
	for spot: Vector3 in spots:
		poses.append(Transform3D(Basis.IDENTITY, spot + Vector3.UP * 0.16))
	return Kit.copies(parent, "Luminaries", block, poses, false)


## A pole with a bank of floodlights aimed down at the rink.
static func flood_tower(parent: Node3D, at: Vector3, toward: Vector3) -> Node3D:
	var tower := Kit.group(parent, "Floodlights", at)
	var steel := Kit.flat(Color("23282f"), 0.5)
	var tall := 5.1
	Kit.add(tower, Kit.cyl(0.07, 0.11, tall, 8), Vector3(0, tall * 0.5, 0), steel)
	var head := Kit.group(tower, "Head", Vector3(0, tall, 0))
	var flat_toward := Vector3(toward.x - at.x, 0, toward.z - at.z).normalized()
	head.rotation.y = atan2(flat_toward.x, flat_toward.z)
	Kit.add(head, Kit.box(Vector3(1.7, 0.09, 0.09)), Vector3.ZERO, steel)
	var beam := Kit.lit(Color(0.93, 0.97, 1.0), 9.0)
	for i in 4:
		var x := (i - 1.5) * 0.44
		var lamp := Kit.add(head, Kit.box(Vector3(0.34, 0.26, 0.14)), Vector3(x, -0.12, 0.08), steel)
		lamp.rotation.x = 0.55
		Kit.add(lamp, Kit.box(Vector3(0.28, 0.2, 0.03)), Vector3(0, 0, 0.075), beam)
	Kit.bake_group(tower, true, 0.5)
	return tower


## A post with a kerosene lantern hanging from it, and the warm light it throws.
static func lantern_post(parent: Node3D, at: Vector3, with_light := true) -> Node3D:
	var post := Kit.group(parent, "Lantern", at)
	var wood := Kit.flat(TIMBER)
	Kit.add(post, Kit.cyl(0.05, 0.07, 2.5, 6), Vector3(0, 1.25, 0), wood)
	Kit.add(post, Kit.box(Vector3(0.07, 0.07, 0.62)), Vector3(0, 2.42, 0.26), wood)
	Kit.add(post, Kit.box(Vector3(0.2, 0.05, 0.2)), Vector3(0, 2.3, 0.5), Kit.flat(Color("1d1d20")))
	var flame := Kit.lit(Color(1.0, 0.82, 0.5), 4.5)
	flame.emission = Color(1.0, 0.62, 0.22)
	Kit.add(post, Kit.cyl(0.07, 0.09, 0.22, 8), Vector3(0, 2.16, 0.5), flame)
	Kit.add(post, Kit.box(Vector3(0.2, 0.04, 0.2)), Vector3(0, 2.03, 0.5), Kit.flat(Color("1d1d20")))
	if with_light:
		# Soft on the ice, which would otherwise mirror each lantern as a bright dot.
		Kit.lamp(post, Vector3(0, 2.1, 0.7), Color("ffac55"), 3.4, 7.5).light_specular = 0.1
	Kit.bake_group(post, true, 0.5)
	return post


## A cast-iron street lamp for a harbour pier.
static func street_lamp(parent: Node3D, at: Vector3, with_light := true) -> Node3D:
	var post := Kit.group(parent, "StreetLamp", at)
	var iron := Kit.flat(Color("1b2026"), 0.5)
	Kit.add(post, Kit.cyl(0.045, 0.07, 2.7, 8), Vector3(0, 1.35, 0), iron)
	Kit.add(post, Kit.cyl(0.11, 0.11, 0.12, 8), Vector3(0, 0.06, 0), iron)
	var globe := Kit.lit(Color(1.0, 0.9, 0.68), 3.8)
	Kit.add(post, Kit.ball(0.17, -1.0, 10), Vector3(0, 2.82, 0), globe)
	Kit.add(post, Kit.cyl(0.03, 0.14, 0.1, 8), Vector3(0, 3.0, 0), iron)
	if with_light:
		Kit.lamp(post, Vector3(0, 2.8, 0.3), Color("ffd08a"), 1.6, 6.0)
	Kit.bake_group(post, true, 0.5)
	return post


## A line of pennants between pole tops, sagging in the middle of each span.
static func bunting(parent: Node3D, tops: Array, colours: Array) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	for i in tops.size() - 1:
		var a: Vector3 = tops[i]
		var b: Vector3 = tops[i + 1]
		var steps := int(a.distance_to(b) / 0.52)
		var along := (b - a).normalized()
		var previous := a
		for j in range(1, steps + 1):
			var t := float(j) / steps
			var p := a.lerp(b, t)
			p.y -= sin(t * PI) * 0.75
			st.set_color(Color("27211e"))
			st.add_vertex(previous + Vector3.UP * 0.012)
			st.add_vertex(p + Vector3.UP * 0.012)
			st.add_vertex(p - Vector3.UP * 0.012)
			st.add_vertex(previous + Vector3.UP * 0.012)
			st.add_vertex(p - Vector3.UP * 0.012)
			st.add_vertex(previous - Vector3.UP * 0.012)
			if j < steps:
				st.set_color(colours[count % colours.size()])
				count += 1
				st.add_vertex(p - along * 0.17)
				st.add_vertex(p + along * 0.17)
				st.add_vertex(p + Vector3(0, -0.46, 0.03))
			previous = p
	st.generate_normals()
	st.set_material(Kit.painted())
	var line := Kit.add(parent, st.commit(), Vector3.ZERO, null)
	line.name = "Bunting"
	line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return line


# ------------------------------------------------------------------ Lake Bemidji --

## Paul Bunyan as he stands on the Bemidji waterfront: about five metres of
## painted concrete in a checked shirt, arms at his sides.
static func paul(parent: Node3D, at: Vector3, turn := 0.0) -> Node3D:
	var statue := Kit.group(parent, "PaulBunyan", at, turn)
	var stone := Kit.flat(Color("8f9094"))
	var shirt := Kit.flat(Color("b3202a"), 0.7)
	var check := Kit.flat(Color("2a1518"), 0.7)
	var pants := Kit.flat(Color("2c4f93"), 0.7)
	var skin := Kit.flat(Color("e6b08d"), 0.7)
	var black := Kit.flat(Color("17171a"), 0.6)
	var snow := Kit.flat(SNOW, 0.95)
	Kit.add(statue, Kit.box(Vector3(2.9, 0.34, 1.9)), Vector3(0, 0.17, 0), stone)
	for side: float in [-1.0, 1.0]:
		Kit.add(statue, Kit.box(Vector3(0.62, 0.52, 1.0)), Vector3(side * 0.45, 0.6, 0.1), black)
		Kit.add(statue, Kit.box(Vector3(0.6, 1.5, 0.66)), Vector3(side * 0.45, 1.6, 0), pants)
		Kit.add(statue, Kit.box(Vector3(0.5, 1.62, 0.6)), Vector3(side * 1.14, 3.24, 0), shirt)
		Kit.add(statue, Kit.box(Vector3(0.52, 0.1, 0.62)), Vector3(side * 1.14, 3.2, 0), check)
		Kit.add(statue, Kit.box(Vector3(0.52, 0.1, 0.62)), Vector3(side * 1.14, 3.7, 0), check)
		Kit.add(statue, Kit.box(Vector3(0.44, 0.42, 0.5)), Vector3(side * 1.14, 2.24, 0), skin)
		Kit.add(statue, Kit.box(Vector3(0.52, 0.12, 0.62)), Vector3(side * 1.14, 4.12, 0), snow)
		Kit.add(statue, Kit.box(Vector3(0.13, 0.13, 0.06)), Vector3(side * 0.2, 4.7, 0.47), black)
	Kit.add(statue, Kit.box(Vector3(1.75, 1.75, 0.98)), Vector3(0, 3.22, 0), shirt)
	for y: float in [2.75, 3.25, 3.75]:
		Kit.add(statue, Kit.box(Vector3(1.77, 0.1, 1.0)), Vector3(0, y, 0), check)
	for x: float in [-0.58, 0.0, 0.58]:
		Kit.add(statue, Kit.box(Vector3(0.1, 1.75, 1.0)), Vector3(x, 3.22, 0), check)
	Kit.add(statue, Kit.box(Vector3(1.78, 0.2, 1.0)), Vector3(0, 2.36, 0), black)
	Kit.add(statue, Kit.box(Vector3(0.24, 0.24, 0.06)), Vector3(0, 2.36, 0.5), Kit.flat(Color("d1a548"), 0.4))
	Kit.add(statue, Kit.box(Vector3(0.5, 0.26, 0.5)), Vector3(0, 4.18, 0), skin)
	Kit.add(statue, Kit.ball(0.52, 1.1, 14), Vector3(0, 4.66, 0), skin)
	Kit.add(statue, Kit.ball(0.5, 0.74, 14), Vector3(0, 4.38, 0.12), black)
	Kit.add(statue, Kit.box(Vector3(0.52, 0.1, 0.1)), Vector3(0, 4.52, 0.5), black)
	Kit.add(statue, Kit.box(Vector3(0.14, 0.2, 0.14)), Vector3(0, 4.62, 0.5), skin)
	Kit.add(statue, Kit.cyl(0.5, 0.54, 0.3, 14), Vector3(0, 5.08, 0), shirt)
	Kit.add(statue, Kit.box(Vector3(0.7, 0.07, 0.42)), Vector3(0, 4.97, 0.5), shirt)
	Kit.add(statue, Kit.cyl(0.4, 0.5, 0.1, 14), Vector3(0, 5.27, 0), snow)
	Kit.bake_group(statue, true, 0.55)
	return statue


## Babe the Blue Ox, beside him.
static func babe(parent: Node3D, at: Vector3, turn := 0.0) -> Node3D:
	var statue := Kit.group(parent, "BabeTheBlueOx", at, turn)
	var hide := Kit.flat(Color("2f6fd6"), 0.65)
	var pale := Kit.flat(Color("9cc0f0"), 0.65)
	var horn := Kit.flat(Color("f1ecdd"), 0.5)
	var black := Kit.flat(Color("17171a"), 0.6)
	var snow := Kit.flat(SNOW, 0.95)
	Kit.add(statue, Kit.box(Vector3(4.3, 0.34, 1.9)), Vector3(0, 0.17, 0), Kit.flat(Color("8f9094")))
	var barrel := CapsuleMesh.new()
	barrel.radius = 0.78
	barrel.height = 3.4
	barrel.radial_segments = 16
	Kit.add(statue, barrel, Vector3(-0.2, 1.95, 0), hide).rotation.z = PI / 2
	Kit.add(statue, Kit.box(Vector3(2.4, 0.12, 0.9)), Vector3(-0.2, 2.72, 0), snow)
	for end: float in [-1.0, 1.0]:
		for side: float in [-1.0, 1.0]:
			Kit.add(statue, Kit.cyl(0.2, 0.17, 1.3, 10), Vector3(-0.2 + end * 1.15, 0.95, side * 0.42), hide)
			Kit.add(statue, Kit.cyl(0.19, 0.2, 0.2, 10), Vector3(-0.2 + end * 1.15, 0.44, side * 0.42), black)
	Kit.add(statue, Kit.box(Vector3(0.95, 0.95, 0.9)), Vector3(1.75, 2.35, 0), hide)
	Kit.add(statue, Kit.box(Vector3(0.5, 0.52, 0.66)), Vector3(2.3, 2.12, 0), pale)
	for side: float in [-1.0, 1.0]:
		var tusk := Kit.add(statue, Kit.cyl(0.0, 0.1, 0.8, 8), Vector3(1.72, 3.0, side * 0.62), horn)
		tusk.rotation.x = side * 0.75
		Kit.add(statue, Kit.box(Vector3(0.1, 0.1, 0.05)), Vector3(2.0, 2.52, side * 0.46), black)
		Kit.add(statue, Kit.box(Vector3(0.07, 0.1, 0.1)), Vector3(2.56, 2.14, side * 0.16), black)
	Kit.add(statue, Kit.cyl(0.04, 0.06, 1.2, 6), Vector3(-2.05, 1.7, 0), hide).rotation.z = 0.25
	Kit.bake_group(statue, true, 0.55)
	return statue


# ----------------------------------------------------------------- Duluth Harbor --

## The concrete ship-canal pier along the far side of the rink, with a rail on
## its lake side and a row of lamps.
static func pier(parent: Node3D, from_x: float, to_x: float, z: float) -> Node3D:
	var wall := Kit.group(parent, "Pier", Vector3((from_x + to_x) * 0.5, 0, z))
	var span := to_x - from_x
	var concrete := Kit.flat(Color("8c9097"), 0.85)
	var iron := Kit.flat(Color("1b2026"), 0.5)
	Kit.add(wall, Kit.box(Vector3(span, 1.1, 3.6)), Vector3(0, 0.55, 0), concrete)
	Kit.add(wall, Kit.box(Vector3(span, 0.16, 0.5)), Vector3(0, 1.1, 1.62), Kit.flat(Color("a4a8ae"), 0.85))
	Kit.add(wall, Kit.box(Vector3(span - 0.1, 0.09, 3.0)), Vector3(0, 1.13, -0.1), Kit.flat(SNOW, 0.95))
	Kit.add(wall, Kit.box(Vector3(span, 0.05, 0.05)), Vector3(0, 2.05, -1.62), iron)
	Kit.add(wall, Kit.box(Vector3(span, 0.04, 0.04)), Vector3(0, 1.62, -1.62), iron)
	var posts: Array = []
	var x := -span * 0.5 + 0.2
	while x < span * 0.5:
		posts.append(Transform3D(Basis.IDENTITY, Vector3(x, 1.6, -1.62)))
		x += 2.2
	Kit.copies(wall, "RailPosts", Kit.box(Vector3(0.06, 0.95, 0.06)), posts, false).material_override = iron
	return wall


## A white pier light with a black lantern room, and its beacon.
static func lighthouse(parent: Node3D, at: Vector3) -> Node3D:
	var light := Kit.group(parent, "Lighthouse", at)
	var white := Kit.flat(Color("eef0ee"), 0.8)
	var black := Kit.flat(Color("17191d"), 0.5)
	var red := Kit.flat(Color("9f1d1f"), 0.6)
	Kit.add(light, Kit.cyl(1.25, 1.35, 0.5, 8), Vector3(0, 0.25, 0), Kit.flat(Color("8c9097")))
	Kit.add(light, Kit.cyl(0.6, 0.95, 3.0, 16), Vector3(0, 2.0, 0), white)
	Kit.add(light, Kit.cyl(0.84, 0.92, 0.5, 16), Vector3(0, 0.85, 0), red)
	for y: float in [1.7, 2.7]:
		Kit.add(light, Kit.box(Vector3(0.2, 0.34, 0.1)), Vector3(0, y, lerpf(0.82, 0.68, (y - 1.2) / 2.0)), black)
	Kit.add(light, Kit.cyl(0.92, 0.92, 0.09, 16), Vector3(0, 3.54, 0), black)
	var rail: Array = []
	for i in 12:
		rail.append(Transform3D(Basis.IDENTITY, Vector3(cos(TAU * i / 12.0), 0, sin(TAU * i / 12.0)) * 0.88 + Vector3.UP * 3.78))
	Kit.copies(light, "Gallery", Kit.box(Vector3(0.03, 0.4, 0.03)), rail, false).material_override = black
	Kit.add(light, Kit.cyl(0.9, 0.9, 0.03, 16), Vector3(0, 3.98, 0), black)
	var lens := Kit.lit(Color(0.7, 1.0, 0.82), 5.0)
	Kit.add(light, Kit.cyl(0.46, 0.46, 0.62, 10), Vector3(0, 3.9, 0), lens)
	for i in 5:
		var bar := Vector3(cos(TAU * i / 5.0), 0, sin(TAU * i / 5.0)) * 0.47
		Kit.add(light, Kit.box(Vector3(0.04, 0.62, 0.04)), bar + Vector3.UP * 3.9, black)
	Kit.add(light, Kit.cyl(0.0, 0.62, 0.5, 10), Vector3(0, 4.46, 0), black)
	Kit.add(light, Kit.ball(0.07), Vector3(0, 4.76, 0), black)
	Kit.lamp(light, Vector3(0, 3.9, 1.2), Color(0.6, 1.0, 0.8), 2.2, 8.0)
	Kit.bake_group(light, true, 0.65)
	return light


## The Aerial Lift Bridge: two steel towers, the truss across their tops and
## the lift span between them. Built along X, about half its real size.
static func lift_bridge(parent: Node3D, at: Vector3, turn := 0.0) -> Node3D:
	var bridge := Kit.group(parent, "AerialLiftBridge", at, turn)
	var steel := Kit.flat(Color("59626b"), 0.6)
	var half := 30.0
	var tall := 34.0
	var deep := 4.0
	var pieces: Array = []
	# Towers: four legs each, tied with ladders of cross pieces.
	for end: float in [-1.0, 1.0]:
		for side: float in [-1.0, 1.0]:
			for leg: float in [-1.0, 1.0]:
				_beam(pieces, Vector3(end * half + leg * 2.2, 0, side * deep), Vector3(end * half + leg * 1.2, tall, side * deep), 0.55)
			var rungs := 7
			for i in rungs:
				var y0 := tall * i / rungs
				var y1 := tall * (i + 1) / rungs
				var w0 := lerpf(2.2, 1.2, float(i) / rungs)
				var w1 := lerpf(2.2, 1.2, float(i + 1) / rungs)
				_beam(pieces, Vector3(end * half - w0, y0, side * deep), Vector3(end * half + w1, y1, side * deep), 0.22)
				_beam(pieces, Vector3(end * half + w0, y0, side * deep), Vector3(end * half - w1, y1, side * deep), 0.22)
				_beam(pieces, Vector3(end * half - w1, y1, side * deep), Vector3(end * half + w1, y1, side * deep), 0.25)
		_beam(pieces, Vector3(end * half, tall, -deep), Vector3(end * half, tall, deep), 0.5)
	# The fixed truss across the top, and the lift span with its bowed top chord.
	for side: float in [-1.0, 1.0]:
		_truss(pieces, Vector3(-half, tall - 3.2, side * deep), Vector3(half, tall - 3.2, side * deep), 3.2, 12, 0.0)
		_truss(pieces, Vector3(-half + 1.6, 9.0, side * deep), Vector3(half - 1.6, 9.0, side * deep), 3.4, 12, 5.2)
	var panels := 12
	for i in panels + 1:
		var x := lerpf(-half + 1.6, half - 1.6, float(i) / panels)
		_beam(pieces, Vector3(x, 9.0, -deep), Vector3(x, 9.0, deep), 0.24)
	Kit.copies(bridge, "Steel", Kit.box(Vector3.ONE), pieces, false).material_override = steel
	Kit.add(bridge, Kit.box(Vector3(half * 2.0 - 3.2, 0.5, deep * 2.0)), Vector3(0, 8.8, 0), Kit.flat(Color("3c4249")))
	for end: float in [-1.0, 1.0]:
		Kit.add(bridge, Kit.box(Vector3(8.0, 3.0, deep * 2.0 + 3.0)), Vector3(end * (half + 0.5), 1.5, 0), Kit.flat(Color("8c9097")))
	# A string of lamps along the roadway, and a red light on each tower.
	var bulbs: Array = []
	for i in 14:
		bulbs.append(Transform3D(Basis.IDENTITY, Vector3(lerpf(-half + 3.0, half - 3.0, i / 13.0), 10.2, deep + 0.3)))
	Kit.copies(bridge, "Lamps", Kit.ball(0.3, -1.0, 6), bulbs, false).material_override = Kit.lit(Color(1.0, 0.86, 0.6), 4.0)
	for end: float in [-1.0, 1.0]:
		Kit.add(bridge, Kit.ball(0.45, -1.0, 6), Vector3(end * half, tall + 0.9, 0), Kit.lit(Color(1.0, 0.2, 0.15), 5.0))
	Kit.bake_group(bridge, false)
	return bridge


## A unit box stretched from a to b, for a MultiMesh of steel members.
static func _beam(into: Array, a: Vector3, b: Vector3, thick: float) -> void:
	var along := b - a
	var y := along.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	into.append(Transform3D(Basis(x * thick, y * along.length(), z * thick), (a + b) * 0.5))


## A flat truss between a and b: bottom chord, top chord `rise` above it (plus
## `bow` more at mid-span), posts and diagonals.
static func _truss(into: Array, a: Vector3, b: Vector3, rise: float, panels: int, bow: float) -> void:
	var previous_top := a
	for i in panels + 1:
		var t := float(i) / panels
		var low := a.lerp(b, t)
		var high := low + Vector3.UP * (rise + bow * sin(t * PI))
		if bow > 0.0 and (i == 0 or i == panels):
			high = low
		if i > 0:
			var before := a.lerp(b, float(i - 1) / panels)
			_beam(into, before, low, 0.4)
			_beam(into, previous_top, high, 0.4)
			_beam(into, before if i % 2 == 0 else previous_top, high if i % 2 == 0 else low, 0.22)
		_beam(into, low, high, 0.24)
		previous_top = high


## A lake freighter riding at anchor: long rust-red hull, pilothouse forward,
## cabins and stack aft. Its length runs along X.
static func laker(parent: Node3D, at: Vector3, turn := 0.0) -> Node3D:
	var ship := Kit.group(parent, "Laker", at, turn)
	var hull := Kit.flat(Color("6f2b22"), 0.8)
	var black := Kit.flat(Color("16181c"), 0.7)
	var white := Kit.flat(Color("e9ebea"), 0.7)
	var lamp := Kit.lit(WARM, 3.0)
	Kit.add(ship, Kit.box(Vector3(74.0, 4.6, 9.0)), Vector3(0, 2.0, 0), hull)
	Kit.add(ship, Kit.box(Vector3(74.2, 1.0, 9.2)), Vector3(0, 4.0, 0), black)
	# The bow: a wedge that points along +X.
	Kit.add(ship, Kit.prism(Vector3(9.0, 8.0, 4.6)), Vector3(41.0, 2.0, 0), hull).rotation = Vector3(-PI / 2, -PI / 2, 0)
	for i in 11:
		Kit.add(ship, Kit.box(Vector3(3.6, 0.5, 7.0)), Vector3(-22.0 + i * 4.6, 4.7, 0), Kit.flat(Color("7b3a30")))
	Kit.add(ship, Kit.box(Vector3(6.0, 3.0, 8.4)), Vector3(32.0, 6.0, 0), white)
	Kit.add(ship, Kit.box(Vector3(4.6, 2.2, 7.4)), Vector3(32.4, 8.6, 0), white)
	Kit.add(ship, Kit.box(Vector3(4.7, 0.9, 7.5)), Vector3(32.4, 8.9, 0), Kit.flat(Color("1b2a3a"), 0.2))
	Kit.add(ship, Kit.box(Vector3(10.0, 3.2, 8.4)), Vector3(-30.0, 6.1, 0), white)
	Kit.add(ship, Kit.box(Vector3(7.0, 2.2, 7.0)), Vector3(-30.5, 8.8, 0), white)
	Kit.add(ship, Kit.cyl(1.3, 1.5, 4.4, 12), Vector3(-32.0, 11.8, 0), black)
	Kit.add(ship, Kit.cyl(1.36, 1.42, 1.0, 12), Vector3(-32.0, 12.2, 0), Kit.flat(Color("c9a227")))
	for x: float in [-33.0, -30.0, -27.0, 30.5, 33.5]:
		Kit.add(ship, Kit.box(Vector3(0.9, 0.6, 0.1)), Vector3(x, 6.5, 4.22), lamp)
	Kit.add(ship, Kit.cyl(0.08, 0.1, 6.0, 6), Vector3(33.0, 12.6, 0), black)
	Kit.add(ship, Kit.ball(0.22, -1.0, 6), Vector3(33.0, 15.7, 0), Kit.lit(Color.WHITE, 5.0))
	Kit.bake_group(ship, false)
	return ship


# -------------------------------------------------------------- Lake of the Isles --

## Downtown over the trees: flat building fronts with a grid of lit windows
## drawn by the shader. One mesh for the whole skyline.
static func skyline(parent: Node3D, at: Vector3, seed_value: int) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := -330.0
	while x < 330.0:
		var core := 1.0 - clampf(absf(x) / 300.0, 0.0, 1.0)
		var wide := rng.randf_range(16.0, 38.0)
		var tall := rng.randf_range(14.0, 34.0) + core * core * rng.randf_range(20.0, 96.0)
		var depth := rng.randf_range(-30.0, 30.0)
		_facade(st, rng, x, wide, 0.0, tall, depth)
		# Some towers step back to a narrower crown or carry a mast.
		if tall > 60.0 and rng.randf() < 0.7:
			var crown := wide * rng.randf_range(0.4, 0.7)
			_facade(st, rng, x + (wide - crown) * 0.5, crown, tall, tall + rng.randf_range(6.0, 16.0), depth)
		if tall > 80.0 and rng.randf() < 0.6:
			_facade(st, rng, x + wide * 0.5 - 0.6, 1.2, tall, tall + 24.0, depth, true)
		x += wide * rng.randf_range(0.62, 1.2)
	st.generate_normals()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/skyline.gdshader")
	var node := Kit.add(parent, st.commit(), at, mat)
	node.name = "Skyline"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


static func _facade(st: SurfaceTool, rng: RandomNumberGenerator, x: float, wide: float, bottom: float, top: float, depth: float, blank := false) -> void:
	# Red is a seed for which windows are lit, green is how many, blue marks a mast.
	st.set_color(Color(rng.randf(), 0.0 if blank else rng.randf_range(0.35, 1.0), 1.0 if blank else 0.0))
	var corners := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]
	for c: Vector2 in corners:
		st.set_uv(Vector2(c.x * wide, bottom + c.y * (top - bottom)))
		st.add_vertex(Vector3(x + c.x * wide, bottom + c.y * (top - bottom), depth))


# ------------------------------------------------------------------ Gunflint Lake --

## Curtains of northern lights, high over the far shore.
static func aurora(parent: Node3D) -> Node3D:
	var lights := Kit.group(parent, "Aurora")
	var drift := FastNoiseLite.new()
	drift.seed = 77
	drift.frequency = 0.012
	var rays := NoiseTexture2D.new()
	rays.noise = drift
	rays.seamless = true
	rays.width = 512
	rays.height = 64
	for i in 3:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var steps := 90
		var far := -330.0 - i * 110.0
		var hem := 46.0 + i * 26.0
		var rise := 150.0 - i * 18.0
		for j in steps + 1:
			var t := float(j) / steps
			var x := lerpf(-640.0, 640.0, t)
			var z := far + sin(t * 9.0 + i * 2.1) * 55.0 + sin(t * 23.0 + i) * 14.0
			var y := hem + sin(t * 5.0 + i * 1.7) * 14.0
			st.set_uv(Vector2(t * (2.0 + i * 0.7) + i * 0.37, 0.0))
			st.add_vertex(Vector3(x, y, z))
			st.set_uv(Vector2(t * (2.0 + i * 0.7) + i * 0.37, 1.0))
			st.add_vertex(Vector3(x + 20.0, y + rise, z - 60.0))
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/aurora.gdshader")
		mat.set_shader_parameter(&"rays", rays)
		mat.set_shader_parameter(&"brightness", 0.8 - i * 0.17)
		mat.set_shader_parameter(&"speed", 0.012 + i * 0.005)
		var curtain := Kit.add(lights, st.commit(), Vector3.ZERO, mat)
		curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		curtain.custom_aabb = AABB(Vector3(-700, 0, -700), Vector3(1400, 300, 700))
	return lights


## Stars for a night sky, as a texture the sky material adds over its colours.
static func star_field(brightness: float) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1858
	var image := Image.create(2048, 1024, false, Image.FORMAT_RGB8)
	image.fill(Color.BLACK)
	for i in 2600:
		# Only the upper half of the sky is ever seen. Spread the stars evenly
		# over the dome by picking the height, not the row.
		var up := rng.randf()
		var row := int((0.5 - asin(up) / PI) * 1024.0)
		var column := rng.randi_range(0, 2047)
		var shine := pow(rng.randf(), 3.0) * 0.85 + 0.15
		var tint := Color(1.0, 0.95, 0.86).lerp(Color(0.8, 0.88, 1.0), rng.randf()) * shine * brightness
		image.set_pixel(column, clampi(row, 0, 1023), tint)
		if shine > 0.72:
			for step: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				image.set_pixel(posmod(column + step.x, 2048), clampi(row + step.y, 0, 1023), tint * 0.45)
	return ImageTexture.create_from_image(image)
