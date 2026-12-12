extends RefCounted

## Bake-time builder for scenes/tracks/frozen_drift_arena.tscn (run through tools/bake_scenes.gd).
## Frozen crater drift map rebuilt from the concept art (Gemini_Generated_Image_6l5xvf6l5xvf6l5x),
## baked into editor-visible groups:
##   Environment/     WinterEnvironment + WinterSun
##   StaticGeometry/  snow terrain (mesh + height map saved under data/maps/), crater boundary, tire tracks,
##                    beacon tower, hangar, containers, crane, fences, lamps, rocks, crash debris, tarp pallet
##   Spawns/          PlayerSpawn and ParkedCar_* markers (car paint in marker metadata)
##   DynamicProps/    knockable crates, barrels, cones and barriers, each RigidBody3D under its spawn Marker3D
## The terrain shape constants and TERRAIN_SEED drive every random placement, so rebaking with the same
## values reproduces the same map.
##
## Layout coordinates below are in "concept meters": a perspective solve of the reference image
## where the car is 4.3 m long. LAYOUT_SCALE enlarges the whole map so the car reads smaller.
## +x = east (image right), -z = north (image top).

const SceneBakeUtils := preload("res://tools/builders/scene_bake_utils.gd")

const MAPS_DIR: String = "res://data/maps"
const LAYER_TRACK: int = ArenaBase.LAYER_TRACK
const LAYER_WALL: int = ArenaBase.LAYER_WALL
const LAYER_PROP: int = ArenaBase.LAYER_PROP
const VEHICLE_LAYER: int = ArenaBase.LAYER_VEHICLE
const LAYOUT_SCALE: float = 1.2
const RIM_CENTER: Vector2 = Vector2(0.0, 5.0)
## Crater rim radius every 15 degrees, starting east (+x) and turning toward south (+z).
const RIM_RADII: Array[float] = [
	257.0, 249.0, 244.0, 242.0, 231.0, 218.0, 206.0, 215.0, 225.0, 228.0, 230.0, 239.0,
	259.0, 281.0, 283.0, 268.0, 243.0, 250.0, 250.0, 250.0, 247.0, 244.0, 268.0, 268.0,
]
const TOWER_POS: Vector2 = Vector2(0.0, -10.0)
const BASIN_POS: Vector2 = Vector2(-122.0, -50.0)
const PLATEAU_POS: Vector2 = Vector2(136.0, -19.0)
const HANGAR_POS: Vector2 = Vector2(7.0, -216.0)
const CRANE_POS: Vector2 = Vector2(-12.0, -254.0)
const PLAYER_SPAWN: Vector2 = Vector2(-157.0, 137.0)

const CRATE_SPOTS: Array[Vector2] = [
	Vector2(-254, -96), Vector2(-191, -47), Vector2(-149, -143), Vector2(-66, -129), Vector2(-43, -93),
	Vector2(-114, -52), Vector2(-72, -34), Vector2(-64, 63), Vector2(-74, 116), Vector2(-69, 193),
	Vector2(92, -10), Vector2(175, -125), Vector2(175, -33), Vector2(200, 76), Vector2(156, 133),
	Vector2(58, 190), Vector2(-229, 30), Vector2(18, -66), Vector2(75, -125), Vector2(-29, -170),
]
const CRASH_PILES: Array[Vector2] = [Vector2(75, 118), Vector2(106, 174)]
const BARREL_SPOTS: Array[Vector2] = [
	Vector2(-184, -76), Vector2(-62, -131), Vector2(71, -125), Vector2(-70, 55), Vector2(-59, 120),
	Vector2(119, 165), Vector2(80, 195), Vector2(135, 170), Vector2(194, 81), Vector2(-49, 197),
	Vector2(-222, 47), Vector2(178, -58), Vector2(-25, -61), Vector2(87, -10),
]
const BLUE_BARREL_SPOT: Vector2 = Vector2(-184, -86)
const CONE_SPOTS: Array[Vector2] = [
	Vector2(-238, -3), Vector2(-167, -13), Vector2(-141, 41), Vector2(-131, 76), Vector2(-98, 109),
	Vector2(-90, 112), Vector2(-41, 112), Vector2(-30, 109), Vector2(-18, 112), Vector2(-8, 113),
	Vector2(-21, 83), Vector2(79, 25), Vector2(91, 87), Vector2(99, 78), Vector2(107, 68),
	Vector2(197, 91), Vector2(-139, -29), Vector2(-85, -19), Vector2(-66, -84), Vector2(-54, -82),
	Vector2(-27, -60), Vector2(29, -55), Vector2(75, -108), Vector2(86, -106), Vector2(195, -61),
	Vector2(-242, -76), Vector2(-250, -84),
]
const BARRIER_SPOTS: Array[Vector2] = [
	Vector2(-239, -102), Vector2(-111, 98), Vector2(-36, -50), Vector2(59, 50), Vector2(69, 39),
	Vector2(96, -108), Vector2(94, 6), Vector2(-225, 3),
]
const LAMP_SPOTS: Array[Vector2] = [
	Vector2(-256, -40), Vector2(-227, -134), Vector2(-165, -116), Vector2(-86, -205), Vector2(-71, -192),
	Vector2(69, -185), Vector2(108, -205), Vector2(135, -100), Vector2(180, -69), Vector2(268, -80),
	Vector2(-137, 63), Vector2(-194, 116), Vector2(-83, 179),
]
const ROCK_SPOTS: Array[Vector2] = [
	Vector2(-101, 60), Vector2(-88, 59), Vector2(48, -76), Vector2(99, -36), Vector2(112, -10),
	Vector2(8, 28), Vector2(-35, -10), Vector2(-128, -40),
]
const FENCE_LINES: Array = [
	[Vector2(-177, 149), Vector2(-149, 186), Vector2(-119, 202), Vector2(-82, 205)],
	[Vector2(-64, -166), Vector2(-11, -163)],
	[Vector2(23, -163), Vector2(63, -163)],
	[Vector2(-152, -102), Vector2(-130, -106)],
	[Vector2(-175, -26), Vector2(-176, -50), Vector2(-167, -84)],
	[Vector2(0, 112), Vector2(72, 100)],
	[Vector2(111, 58), Vector2(123, 15), Vector2(151, -10)],
	[Vector2(138, -72), Vector2(170, -51)],
	[Vector2(246, -80), Vector2(261, -45), Vector2(249, -10)],
]
## Closed tire-track loops (concept meters); each becomes a few overlapping pairs of grooves.
const TRACK_LOOPS: Array = [
	[Vector2(-200, 40), Vector2(-165, 140), Vector2(-60, 178), Vector2(60, 168), Vector2(150, 140),
		Vector2(172, 60), Vector2(80, 40), Vector2(-40, 52), Vector2(-150, 20)],
	[Vector2(-210, -60), Vector2(-150, -130), Vector2(-40, -150), Vector2(-10, -60), Vector2(-60, 10),
		Vector2(-170, 20)],
	[Vector2(30, -40), Vector2(100, -110), Vector2(200, -70), Vector2(215, 30), Vector2(150, 70),
		Vector2(70, 40)],
	[Vector2(-120, -50), Vector2(-40, -80), Vector2(40, 30), Vector2(120, 50), Vector2(40, -60),
		Vector2(-40, 40)],
]

# Terrain shape
const CELL_SIZE: float = 4.0
const TERRAIN_HALF_EXTENT: float = 560.0
const CLIFF_HEIGHT: float = 48.0
const TOWER_MOUND_HEIGHT: float = 20.0
const BASIN_DEPTH: float = 14.0
const PLATEAU_HEIGHT: float = 11.0
const TERRACE_HEIGHT: float = 7.0
const TERRAIN_SEED: int = 7

var _noise: FastNoiseLite
var _grid_count: int = 0
var _heights: PackedFloat32Array = PackedFloat32Array()
var _random: RandomNumberGenerator = RandomNumberGenerator.new()
var _arena: FrozenDriftArena
var _environment: Node3D
var _static_geometry: Node3D
var _spawns: Node3D
var _dynamic_props: Node3D

var _wood_mat: StandardMaterial3D
var _crate_mat: StandardMaterial3D
var _metal_mat: StandardMaterial3D
var _dark_metal_mat: StandardMaterial3D
var _lamp_glow_mat: StandardMaterial3D
var _core_glow_mat: StandardMaterial3D
var _orange_glow_mat: StandardMaterial3D
var _rock_mat: StandardMaterial3D
var _crane_mat: StandardMaterial3D
var _barrel_mats: Dictionary = {}
var _cone_mat: StandardMaterial3D
var _white_band_mat: StandardMaterial3D
var _barrier_mats: Array[StandardMaterial3D] = []


func build() -> Node3D:
	_random.seed = TERRAIN_SEED
	_noise = FastNoiseLite.new()
	_noise.seed = TERRAIN_SEED
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0

	_arena = FrozenDriftArena.new()
	_arena.name = "FrozenDriftArena"
	_environment = _add_group("Environment")
	_static_geometry = _add_group("StaticGeometry")
	_spawns = _add_group("Spawns")
	_dynamic_props = _add_group("DynamicProps")

	_create_materials()
	_build_winter_environment()
	_build_terrain()
	_build_boundary()
	_build_tire_tracks()
	_build_beacon_tower()
	_build_hangar_and_crane()
	_build_fences()
	_build_lamps()
	_build_rocks()
	_build_crates_and_debris()
	_build_barrels_cones_barriers()
	_build_parked_cars()
	_add_player_spawn()
	return _arena


func _add_group(group_name: String) -> Node3D:
	var group: Node3D = Node3D.new()
	group.name = group_name
	_arena.add_child(group, true)
	return group


func _add_spawn_marker(marker_name: String, spawn: Transform3D) -> Marker3D:
	var marker: Marker3D = Marker3D.new()
	marker.name = marker_name
	marker.transform = spawn
	marker.gizmo_extents = 2.5
	_spawns.add_child(marker, true)
	return marker


# ---------------------------------------------------------------------------
# Coordinates & terrain shape
# ---------------------------------------------------------------------------

func _world_xz(layout: Vector2) -> Vector2:
	return layout * LAYOUT_SCALE


func _ground_point(layout: Vector2, lift: float = 0.0) -> Vector3:
	var xz: Vector2 = _world_xz(layout)
	return Vector3(xz.x, _terrain_height(xz.x, xz.y) + lift, xz.y)


func _rim_radius(angle: float) -> float:
	var count: int = RIM_RADII.size()
	var f: float = fposmod(angle, TAU) / TAU * float(count)
	var i: int = int(floor(f))
	var t: float = f - float(i)
	var p0: float = RIM_RADII[(i - 1 + count) % count]
	var p1: float = RIM_RADII[i % count]
	var p2: float = RIM_RADII[(i + 1) % count]
	var p3: float = RIM_RADII[(i + 2) % count]
	var radius: float = 0.5 * (
		2.0 * p1
		+ (p2 - p0) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t
		+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t
	)
	# Periodic jag so the cliff line is not a perfectly smooth curve.
	radius += 6.0 * _noise.get_noise_2d(cos(angle) * 3.0, sin(angle) * 3.0)
	return radius * LAYOUT_SCALE


## Signed distance (world meters) from the crater rim: negative inside, positive in the cliffs.
func _rim_distance(x: float, z: float) -> float:
	var center: Vector2 = _world_xz(RIM_CENTER)
	var offset: Vector2 = Vector2(x, z) - center
	return offset.length() - _rim_radius(atan2(offset.y, offset.x))


func _bump(distance_ratio: float) -> float:
	if distance_ratio >= 1.0:
		return 0.0
	return 0.5 + 0.5 * cos(PI * distance_ratio)


func _ellipse_ratio(x: float, z: float, layout_center: Vector2, radii: Vector2) -> float:
	var center: Vector2 = _world_xz(layout_center)
	var scaled: Vector2 = radii * LAYOUT_SCALE
	return Vector2((x - center.x) / scaled.x, (z - center.y) / scaled.y).length()


## Analytic height field sampled on the terrain grid.
func _shape_height(x: float, z: float) -> float:
	var height: float = 0.0
	# Gentle snow drifts everywhere.
	height += 2.4 * _noise.get_noise_2d(x * 0.008, z * 0.008)
	height += 0.6 * _noise.get_noise_2d(x * 0.04 + 40.0, z * 0.04)

	height += TOWER_MOUND_HEIGHT * _bump(_ellipse_ratio(x, z, TOWER_POS, Vector2(66.0, 58.0)))

	# Left basin: a bowl with a raised lip, like the crater in the reference.
	var basin_ratio: float = _ellipse_ratio(x, z, BASIN_POS, Vector2(72.0, 50.0))
	height -= BASIN_DEPTH * _bump(basin_ratio)
	height += 3.5 * _bump(absf(basin_ratio - 1.12) / 0.3)

	# Right plateau with a flat top and soft edges.
	var plateau_ratio: float = _ellipse_ratio(x, z, PLATEAU_POS, Vector2(78.0, 62.0))
	height += PLATEAU_HEIGHT * (1.0 - smoothstep(0.78, 1.15, plateau_ratio))

	# Rolling snow ridges between the main features.
	height += 6.0 * _bump(_ellipse_ratio(x, z, Vector2(-40.0, -112.0), Vector2(42.0, 30.0)))
	height += 7.0 * _bump(_ellipse_ratio(x, z, Vector2(98.0, -122.0), Vector2(38.0, 32.0)))
	height += 4.5 * _bump(_ellipse_ratio(x, z, Vector2(-62.0, 82.0), Vector2(50.0, 34.0)))
	height += 5.5 * _bump(_ellipse_ratio(x, z, Vector2(178.0, 112.0), Vector2(42.0, 36.0)))
	height += 4.0 * _bump(_ellipse_ratio(x, z, Vector2(-205.0, -10.0), Vector2(30.0, 55.0)))

	# North terrace holding the hangar: steep edge except for a ramp between the fences.
	var layout_x: float = x / LAYOUT_SCALE
	var layout_z: float = z / LAYOUT_SCALE
	var steep_edge: float = smoothstep(-158.0, -168.0, layout_z)
	var ramp_edge: float = smoothstep(-118.0, -168.0, layout_z)
	var ramp_mask: float = _bump(absf(layout_x - 6.0) / 26.0)
	height += TERRACE_HEIGHT * lerpf(steep_edge, ramp_edge, ramp_mask)

	# Snow banks at the cliff foot and the faceted ice cliffs themselves.
	var rim_distance: float = _rim_distance(x, z)
	var bank: float = smoothstep(-34.0, 0.0, rim_distance)
	height += 6.0 * bank * bank
	if rim_distance > 0.0:
		var rise: float = smoothstep(0.0, 20.0, rim_distance)
		var facet_noise: float = _noise.get_noise_2d(x * 0.016 + 100.0, z * 0.016)
		var slab_noise: float = _noise.get_noise_2d(x * 0.011 - 40.0, z * 0.011)
		height += CLIFF_HEIGHT * rise + (6.0 * facet_noise + 10.0 * slab_noise) * rise
		# Cliff top: lumpy snow plateau, then the land drops away below the fog.
		var top: float = smoothstep(20.0, 60.0, rim_distance)
		height += top * 4.0 * _noise.get_noise_2d(x * 0.01, z * 0.01 + 70.0)
		height -= 140.0 * smoothstep(150.0, 215.0, rim_distance)
	return height


func _grid_index(ix: int, iz: int) -> int:
	return iz * (_grid_count + 1) + ix


## Exact height of the rendered (and collided) triangle surface at a world position.
func _terrain_height(x: float, z: float) -> float:
	if _heights.is_empty():
		return _shape_height(x, z)
	var gx: float = clampf((x + TERRAIN_HALF_EXTENT) / CELL_SIZE, 0.0, float(_grid_count) - 0.001)
	var gz: float = clampf((z + TERRAIN_HALF_EXTENT) / CELL_SIZE, 0.0, float(_grid_count) - 0.001)
	var ix: int = int(gx)
	var iz: int = int(gz)
	var u: float = gx - float(ix)
	var v: float = gz - float(iz)
	var h00: float = _heights[_grid_index(ix, iz)]
	var h10: float = _heights[_grid_index(ix + 1, iz)]
	var h01: float = _heights[_grid_index(ix, iz + 1)]
	var h11: float = _heights[_grid_index(ix + 1, iz + 1)]
	if u >= v:
		return h00 + u * (h10 - h00) + v * (h11 - h10)
	return h00 + v * (h01 - h00) + u * (h11 - h01)


# ---------------------------------------------------------------------------
# Materials & environment
# ---------------------------------------------------------------------------

func _make_mat(color: Color, roughness: float = 0.85, metallic: float = 0.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _make_glow_mat(color: Color, energy: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = _make_mat(color, 0.4)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


func _create_materials() -> void:
	_wood_mat = _make_mat(Color("#7A5A3A"), 0.92)
	_crate_mat = StandardMaterial3D.new()
	var crate_texture: ImageTexture = _make_crate_texture()
	SceneBakeUtils.save_external(crate_texture, MAPS_DIR + "/frozen_crate_texture.res")
	_crate_mat.albedo_texture = crate_texture
	_crate_mat.roughness = 0.9
	_metal_mat = _make_mat(Color("#7D8B96"), 0.45, 0.55)
	_dark_metal_mat = _make_mat(Color("#323C45"), 0.55, 0.45)
	_lamp_glow_mat = _make_glow_mat(Color("#FFF1CC"), 2.5)
	_core_glow_mat = _make_glow_mat(Color("#FFF6E2"), 3.2)
	_orange_glow_mat = _make_glow_mat(Color("#FF8A3D"), 2.2)
	_rock_mat = _make_mat(Color("#B9CCD9"), 0.9)
	_crane_mat = _make_mat(Color("#E3A52B"), 0.6, 0.25)
	_barrel_mats["red"] = _make_mat(Color("#B0302A"), 0.5, 0.2)
	_barrel_mats["yellow"] = _make_mat(Color("#D9A43A"), 0.5, 0.2)
	_barrel_mats["blue"] = _make_mat(Color("#2F5E9E"), 0.5, 0.2)
	_cone_mat = _make_mat(Color("#F26A1B"), 0.6)
	_white_band_mat = _make_mat(Color("#F4F6F8"), 0.6)
	_barrier_mats.append(_make_stripe_mat(Color("#F2C230"), Color("#1F2328"), "frozen_barrier_yellow_texture.res"))
	_barrier_mats.append(_make_stripe_mat(Color("#E9EDF0"), Color("#D2372E"), "frozen_barrier_red_texture.res"))


## Six-face atlas (BoxMesh UV layout is 3 x 2) of a planked crate with a darker frame.
func _make_crate_texture() -> ImageTexture:
	var face: int = 64
	var img: Image = Image.create(face * 3, face * 2, false, Image.FORMAT_RGB8)
	for y in range(face * 2):
		for x in range(face * 3):
			var fx: int = x % face
			var fy: int = y % face
			var color: Color = Color("#B08458")
			if fy % 16 == 0:
				color = Color("#7E5B3B")
			var on_frame: bool = fx < 6 or fx >= face - 6 or fy < 6 or fy >= face - 6
			var on_brace: bool = absi(fx - fy) < 4
			if on_frame or on_brace:
				color = Color("#8C6440")
			color = color.darkened(0.06 * float((fx * 7 + fy * 13) % 3))
			img.set_pixel(x, y, color)
	return ImageTexture.create_from_image(img)


func _make_stripe_mat(color_a: Color, color_b: Color, texture_file: String) -> StandardMaterial3D:
	var size: int = 64
	var img: Image = Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in range(size):
		for x in range(size):
			img.set_pixel(x, y, color_a if ((x + y) / 12) % 2 == 0 else color_b)
	var texture: ImageTexture = ImageTexture.create_from_image(img)
	SceneBakeUtils.save_external(texture, MAPS_DIR + "/" + texture_file)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.roughness = 0.7
	return mat


func _build_winter_environment() -> void:
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#7FAED0")
	sky_mat.sky_horizon_color = Color("#D6E7F2")
	sky_mat.ground_horizon_color = Color("#E3EFF6")
	sky_mat.ground_bottom_color = Color("#C9DEEA")
	sky_mat.sun_angle_max = 20.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.8
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.85
	env.tonemap_white = 2.2
	env.ssao_enabled = true
	env.ssao_radius = 2.5
	env.ssao_intensity = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_light_color = Color("#DCEAF3")
	env.fog_density = 0.00011
	env.fog_sky_affect = 0.0

	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.name = "WinterEnvironment"
	world_env.environment = env
	_environment.add_child(world_env, true)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "WinterSun"
	sun.light_color = Color("#FFF6EA")
	sun.light_energy = 2.1
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_max_distance = 1100.0
	# Low sun from the upper left of the art: shadows fall toward the east-south-east.
	sun.basis = Basis.looking_at(Vector3(0.72, -0.6, 0.36).normalized())
	_environment.add_child(sun, true)


# ---------------------------------------------------------------------------
# Terrain mesh + collision
# ---------------------------------------------------------------------------

func _terrain_color(normal_y: float, height: float, ix: int, iz: int) -> Color:
	var steepness: float = clampf((1.0 - normal_y) / 0.45, 0.0, 1.0)
	var snow: Color = Color("#E9F0F5").lerp(Color("#DCE6EE"), float((ix * 31 + iz * 17) % 5) / 5.0)
	var ice: Color = Color("#A9C1D3").lerp(Color("#6A8BA6"), clampf(height / CLIFF_HEIGHT, 0.0, 1.0))
	var color: Color = snow.lerp(ice, smoothstep(0.12, 0.75, steepness))
	return color.darkened(0.02 * float((ix * 13 + iz * 7) % 3))


func _build_terrain() -> void:
	_grid_count = int(round(TERRAIN_HALF_EXTENT * 2.0 / CELL_SIZE))
	var row: int = _grid_count + 1
	_heights.resize(row * row)
	for iz in range(row):
		for ix in range(row):
			var x: float = -TERRAIN_HALF_EXTENT + float(ix) * CELL_SIZE
			var z: float = -TERRAIN_HALF_EXTENT + float(iz) * CELL_SIZE
			_heights[_grid_index(ix, iz)] = _shape_height(x, z)

	# Flat-shaded triangles: every triangle gets its own normal and colour (low-poly look).
	var triangle_count: int = _grid_count * _grid_count * 2
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	vertices.resize(triangle_count * 3)
	normals.resize(triangle_count * 3)
	colors.resize(triangle_count * 3)
	var write: int = 0
	for iz in range(_grid_count):
		for ix in range(_grid_count):
			var x0: float = -TERRAIN_HALF_EXTENT + float(ix) * CELL_SIZE
			var z0: float = -TERRAIN_HALF_EXTENT + float(iz) * CELL_SIZE
			var p00: Vector3 = Vector3(x0, _heights[_grid_index(ix, iz)], z0)
			var p10: Vector3 = Vector3(x0 + CELL_SIZE, _heights[_grid_index(ix + 1, iz)], z0)
			var p01: Vector3 = Vector3(x0, _heights[_grid_index(ix, iz + 1)], z0 + CELL_SIZE)
			var p11: Vector3 = Vector3(x0 + CELL_SIZE, _heights[_grid_index(ix + 1, iz + 1)], z0 + CELL_SIZE)
			for triangle in [[p00, p11, p10], [p00, p01, p11]]:
				var a: Vector3 = triangle[0]
				var b: Vector3 = triangle[1]
				var c: Vector3 = triangle[2]
				var normal: Vector3 = (b - a).cross(c - a).normalized()
				var color: Color = _terrain_color(normal.y, (a.y + b.y + c.y) / 3.0, ix, iz)
				# Godot treats clockwise triangles as front faces, so emit a, c, b.
				for vertex in [a, c, b]:
					vertices[write] = vertex
					normals[write] = normal
					colors[write] = color
					write += 1

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var terrain_mat: StandardMaterial3D = StandardMaterial3D.new()
	terrain_mat.vertex_color_use_as_albedo = true
	terrain_mat.roughness = 0.93
	mesh.surface_set_material(0, terrain_mat)
	SceneBakeUtils.save_external(mesh, MAPS_DIR + "/frozen_terrain_mesh.res")

	var body: StaticBody3D = StaticBody3D.new()
	body.name = "SnowTerrain"
	body.collision_layer = LAYER_TRACK
	body.collision_mask = 0
	var snow_physics: PhysicsMaterial = PhysicsMaterial.new()
	snow_physics.friction = 1.0
	body.physics_material_override = snow_physics
	_static_geometry.add_child(body, true)

	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = mesh
	body.add_child(mesh_instance, true)

	# HeightMapShape3D uses 1 m spacing, so scale the shape uniformly to the grid cell size.
	var shape: HeightMapShape3D = HeightMapShape3D.new()
	shape.map_width = row
	shape.map_depth = row
	var scaled_heights: PackedFloat32Array = PackedFloat32Array()
	scaled_heights.resize(_heights.size())
	for i in range(_heights.size()):
		scaled_heights[i] = _heights[i] / CELL_SIZE
	shape.map_data = scaled_heights
	SceneBakeUtils.save_external(shape, MAPS_DIR + "/frozen_terrain_heightmap.res")
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.name = "TerrainCollider"
	collision.shape = shape
	collision.scale = Vector3.ONE * CELL_SIZE
	body.add_child(collision, true)


## Invisible low-friction wall a little way up the cliffs so cars cannot climb out.
func _build_boundary() -> void:
	var wall_physics: PhysicsMaterial = PhysicsMaterial.new()
	wall_physics.friction = 0.05
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "CraterBoundary"
	body.collision_layer = LAYER_WALL
	body.collision_mask = 0
	body.physics_material_override = wall_physics
	_static_geometry.add_child(body, true)
	var center: Vector2 = _world_xz(RIM_CENTER)
	var segments: int = 120
	for i in range(segments):
		var a0: float = TAU * float(i) / float(segments)
		var a1: float = TAU * float(i + 1) / float(segments)
		var p0: Vector2 = center + Vector2(cos(a0), sin(a0)) * (_rim_radius(a0) + 8.0)
		var p1: Vector2 = center + Vector2(cos(a1), sin(a1)) * (_rim_radius(a1) + 8.0)
		var mid: Vector2 = (p0 + p1) * 0.5
		var length: float = p0.distance_to(p1) + 1.5
		var collision: CollisionShape3D = CollisionShape3D.new()
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = Vector3(length, 60.0, 2.0)
		collision.shape = shape
		collision.position = Vector3(mid.x, 20.0, mid.y)
		collision.rotation.y = -atan2(p1.y - p0.y, p1.x - p0.x)
		body.add_child(collision, true)


# ---------------------------------------------------------------------------
# Tire tracks
# ---------------------------------------------------------------------------

func _catmull_rom_loop(points: Array, samples_per_segment: int) -> PackedVector2Array:
	var result: PackedVector2Array = PackedVector2Array()
	var count: int = points.size()
	for i in range(count):
		var p0: Vector2 = points[(i - 1 + count) % count]
		var p1: Vector2 = points[i]
		var p2: Vector2 = points[(i + 1) % count]
		var p3: Vector2 = points[(i + 2) % count]
		for s in range(samples_per_segment):
			var t: float = float(s) / float(samples_per_segment)
			var t2: float = t * t
			var t3: float = t2 * t
			result.append(0.5 * (
				2.0 * p1
				+ (p2 - p0) * t
				+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3
			))
	return result


func _add_groove(surface: SurfaceTool, path: PackedVector2Array, lateral: float, width: float) -> void:
	var count: int = path.size()
	for i in range(count):
		var a: Vector2 = path[i]
		var b: Vector2 = path[(i + 1) % count]
		var c: Vector2 = path[(i + 2) % count]
		var side_a: Vector2 = (b - a).normalized().orthogonal()
		var side_b: Vector2 = (c - b).normalized().orthogonal()
		var a_center: Vector2 = a + side_a * lateral
		var b_center: Vector2 = b + side_b * lateral
		var corners: Array[Vector2] = [
			a_center - side_a * width, a_center + side_a * width,
			b_center + side_b * width, b_center - side_b * width,
		]
		var lifted: Array[Vector3] = []
		for corner in corners:
			lifted.append(Vector3(corner.x, _terrain_height(corner.x, corner.y) + 0.12, corner.y))
		for index in [0, 1, 2, 0, 2, 3]:
			surface.add_vertex(lifted[index])


func _build_tire_tracks() -> void:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_normal(Vector3.UP)
	var loops: Array = []
	for loop_points in TRACK_LOOPS:
		loops.append(loop_points)

	# Big loop that follows the crater wall, plus rings around the tower, basin and plateau.
	var outer: Array = []
	for i in range(28):
		var angle: float = TAU * float(i) / 28.0
		var radius: float = _rim_radius(angle) / LAYOUT_SCALE * 0.82
		outer.append(RIM_CENTER + Vector2(cos(angle), sin(angle)) * radius)
	loops.append(outer)
	for ring in [[TOWER_POS, Vector2(70.0, 64.0)], [TOWER_POS + Vector2(8.0, 4.0), Vector2(88.0, 78.0)],
			[BASIN_POS, Vector2(92.0, 66.0)], [PLATEAU_POS, Vector2(98.0, 80.0)]]:
		var ellipse: Array = []
		for i in range(16):
			var angle: float = TAU * float(i) / 16.0
			ellipse.append(ring[0] + Vector2(cos(angle) * ring[1].x, sin(angle) * ring[1].y))
		loops.append(ellipse)

	for loop_points in loops:
		var copies: int = 2
		for copy in range(copies):
			var jittered: Array = []
			for point in loop_points:
				var offset: Vector2 = Vector2(_random.randf_range(-2.5, 2.5), _random.randf_range(-2.5, 2.5))
				jittered.append((point + offset) * LAYOUT_SCALE)
			var path: PackedVector2Array = _catmull_rom_loop(jittered, 18)
			_add_groove(surface, path, -0.85, 0.28)
			_add_groove(surface, path, 0.85, 0.28)

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.40, 0.48, 0.56, 0.8)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var tracks: MeshInstance3D = MeshInstance3D.new()
	tracks.name = "TireTracks"
	var tracks_mesh: ArrayMesh = surface.commit()
	SceneBakeUtils.save_external(tracks_mesh, MAPS_DIR + "/frozen_tire_tracks_mesh.res")
	tracks.mesh = tracks_mesh
	tracks.material_override = mat
	tracks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_static_geometry.add_child(tracks, true)


# ---------------------------------------------------------------------------
# Generic static pieces
# ---------------------------------------------------------------------------

func _mesh_child(parent: Node3D, mesh: Mesh, mat: Material, local_position: Vector3, local_rotation: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = local_position
	instance.rotation = local_rotation
	parent.add_child(instance, true)
	return instance


func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return mesh


func _cylinder_mesh(top_radius: float, bottom_radius: float, height: float, sides: int = 16) -> CylinderMesh:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	return mesh


func _static_body(node_name: String, position: Vector3, yaw: float = 0.0) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = position
	body.rotation.y = yaw
	body.collision_layer = LAYER_WALL
	body.collision_mask = 0
	_static_geometry.add_child(body, true)
	return body


func _add_box_collider(body: CollisionObject3D, size: Vector3, local_position: Vector3) -> void:
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	collision.position = local_position
	body.add_child(collision, true)


func _add_cylinder_collider(body: CollisionObject3D, radius: float, height: float, local_position: Vector3) -> void:
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	collision.shape = shape
	collision.position = local_position
	body.add_child(collision, true)


func _static_box(node_name: String, position: Vector3, size: Vector3, mat: Material, yaw: float = 0.0) -> StaticBody3D:
	var body: StaticBody3D = _static_body(node_name, position, yaw)
	_mesh_child(body, _box_mesh(size), mat, Vector3.ZERO)
	_add_box_collider(body, size, Vector3.ZERO)
	return body


## Visual-only beam between two points (local to parent).
func _beam(parent: Node3D, start: Vector3, finish: Vector3, thickness: float, mat: Material) -> void:
	var length: float = start.distance_to(finish)
	if length < 0.01:
		return
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = _box_mesh(Vector3(thickness, thickness, length))
	instance.material_override = mat
	parent.add_child(instance, true)
	var up: Vector3 = Vector3.UP if absf((finish - start).normalized().y) < 0.99 else Vector3.RIGHT
	instance.transform = Transform3D(Basis.IDENTITY, (start + finish) * 0.5).looking_at(finish, up)


# ---------------------------------------------------------------------------
# Landmarks
# ---------------------------------------------------------------------------

func _build_beacon_tower() -> void:
	var base: Vector3 = _ground_point(TOWER_POS)
	var tower: StaticBody3D = _static_body("BeaconTower", base)
	# The reference tower is a landmark: built at 1 unit = 1 m, then scaled up with the map.
	tower.scale = Vector3.ONE * 1.6

	# Round platform with a rim, ring of lights and four struts.
	_mesh_child(tower, _cylinder_mesh(17.0, 18.5, 2.2, 40), _dark_metal_mat, Vector3(0, 1.1, 0))
	_mesh_child(tower, _cylinder_mesh(15.5, 15.5, 0.3, 40), _metal_mat, Vector3(0, 2.35, 0))
	var rim_ring: TorusMesh = TorusMesh.new()
	rim_ring.inner_radius = 16.6
	rim_ring.outer_radius = 17.4
	rim_ring.rings = 48
	_mesh_child(tower, rim_ring, _orange_glow_mat, Vector3(0, 2.3, 0))
	_add_cylinder_collider(tower, 18.0, 2.4, Vector3(0, 1.2, 0))
	for i in range(8):
		var angle: float = TAU * float(i) / 8.0
		var direction: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
		_mesh_child(tower, _box_mesh(Vector3(2.2, 3.0, 1.2)), _metal_mat, direction * 16.0 + Vector3(0, 1.5, 0), Vector3(0, -angle, 0))
		_mesh_child(tower, _box_mesh(Vector3(0.6, 0.25, 0.6)), _lamp_glow_mat, direction * 16.0 + Vector3(0, 3.1, 0))
	for i in range(4):
		var angle: float = TAU * float(i) / 4.0 + PI / 4.0
		var foot: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * 12.0 + Vector3(0, 2.4, 0)
		var top: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * 6.6 + Vector3(0, 12.0, 0)
		_beam(tower, foot, top, 1.4, _dark_metal_mat)

	# Lower drum, glowing core inside a ribbed cage, upper housing and antennas.
	_mesh_child(tower, _cylinder_mesh(7.5, 8.5, 9.0, 24), _dark_metal_mat, Vector3(0, 6.9, 0))
	_mesh_child(tower, _cylinder_mesh(7.7, 7.7, 0.7, 24), _orange_glow_mat, Vector3(0, 9.6, 0))
	_add_cylinder_collider(tower, 8.5, 9.0, Vector3(0, 6.9, 0))
	_mesh_child(tower, _cylinder_mesh(4.6, 4.6, 20.0, 24), _core_glow_mat, Vector3(0, 21.4, 0))
	_add_cylinder_collider(tower, 6.0, 20.0, Vector3(0, 21.4, 0))
	for i in range(10):
		var angle: float = TAU * float(i) / 10.0
		_mesh_child(tower, _box_mesh(Vector3(0.9, 20.0, 0.9)), _metal_mat, Vector3(cos(angle) * 5.4, 21.4, sin(angle) * 5.4))
	for band_y in [14.0, 21.0, 28.0]:
		var band: TorusMesh = TorusMesh.new()
		band.inner_radius = 5.0
		band.outer_radius = 6.2
		band.rings = 32
		_mesh_child(tower, band, _dark_metal_mat, Vector3(0, band_y, 0))
	_mesh_child(tower, _cylinder_mesh(5.0, 7.2, 4.0, 24), _dark_metal_mat, Vector3(0, 33.4, 0))
	_mesh_child(tower, _cylinder_mesh(6.4, 6.4, 0.5, 24), _orange_glow_mat, Vector3(0, 32.0, 0))
	_mesh_child(tower, _cylinder_mesh(2.6, 4.6, 3.2, 16), _metal_mat, Vector3(0, 37.0, 0))
	_mesh_child(tower, _cylinder_mesh(0.35, 0.6, 18.0, 8), _metal_mat, Vector3(0, 47.5, 0))
	_mesh_child(tower, _cylinder_mesh(0.25, 0.45, 11.0, 8), _metal_mat, Vector3(2.2, 43.5, 0.8))
	_mesh_child(tower, _cylinder_mesh(0.25, 0.45, 9.0, 8), _metal_mat, Vector3(-2.0, 42.5, -1.0))
	var beacon_light: OmniLight3D = OmniLight3D.new()
	beacon_light.light_color = Color("#FFE8C2")
	beacon_light.light_energy = 3.0
	beacon_light.omni_range = 45.0
	beacon_light.position = Vector3(0, 20.0, 0)
	tower.add_child(beacon_light, true)


func _build_hangar_and_crane() -> void:
	var base: Vector3 = _ground_point(HANGAR_POS)
	var hangar: StaticBody3D = _static_body("Hangar", base)
	var wall_mat: StandardMaterial3D = _make_mat(Color("#5E6A74"), 0.8, 0.2)
	var roof_snow: StandardMaterial3D = _make_mat(Color("#EEF4F8"), 0.95)
	_mesh_child(hangar, _box_mesh(Vector3(54, 18, 28)), wall_mat, Vector3(0, 9, 0))
	_mesh_child(hangar, _box_mesh(Vector3(56, 1.4, 30)), roof_snow, Vector3(0, 18.6, 0))
	_mesh_child(hangar, _box_mesh(Vector3(24, 12, 0.6)), _dark_metal_mat, Vector3(0, 6, 14.1))
	for slat in range(6):
		_mesh_child(hangar, _box_mesh(Vector3(24, 0.25, 0.3)), _metal_mat, Vector3(0, 1.5 + slat * 2.0, 14.5))
	_mesh_child(hangar, _box_mesh(Vector3(54.2, 1.0, 28.2)), _orange_glow_mat, Vector3(0, 13.5, 0))
	_mesh_child(hangar, _box_mesh(Vector3(16, 10, 18)), wall_mat, Vector3(-35, 5, 2))
	_mesh_child(hangar, _box_mesh(Vector3(17, 1.0, 19)), roof_snow, Vector3(-35, 10.5, 2))
	_mesh_child(hangar, _box_mesh(Vector3(14, 8, 16)), wall_mat, Vector3(34, 4, 4))
	_mesh_child(hangar, _box_mesh(Vector3(15, 1.0, 17)), roof_snow, Vector3(34, 8.5, 4))
	_add_box_collider(hangar, Vector3(54, 18, 28), Vector3(0, 9, 0))
	_add_box_collider(hangar, Vector3(16, 10, 18), Vector3(-35, 5, 2))
	_add_box_collider(hangar, Vector3(14, 8, 16), Vector3(34, 4, 4))

	# Shipping containers and pallets on the terrace in front of the hangar.
	var container_colors: Array[Color] = [Color("#8A4B3A"), Color("#4C6A84"), Color("#7C8A92"), Color("#9A6A3A")]
	var container_spots: Array[Vector2] = [Vector2(-52, -190), Vector2(-46, -196), Vector2(52, -190), Vector2(60, -196), Vector2(-30, -200)]
	for i in range(container_spots.size()):
		var spot: Vector2 = container_spots[i]
		var mat: StandardMaterial3D = _make_mat(container_colors[i % container_colors.size()], 0.7, 0.3)
		_static_box("Container_%d" % i, _ground_point(spot, 1.3), Vector3(6.1, 2.6, 2.45), mat, _random.randf_range(-0.2, 0.2))

	# Tower crane behind the hangar.
	var crane_base: Vector3 = _ground_point(CRANE_POS)
	var crane: StaticBody3D = _static_body("TowerCrane", crane_base)
	var mast_height: float = 46.0
	var half: float = 1.1
	var corners: Array[Vector3] = [Vector3(-half, 0, -half), Vector3(half, 0, -half), Vector3(half, 0, half), Vector3(-half, 0, half)]
	for corner in corners:
		_beam(crane, corner, corner + Vector3(0, mast_height, 0), 0.35, _crane_mat)
	var step: float = 4.0
	var level: float = 0.0
	while level < mast_height - step:
		for side in range(4):
			var a: Vector3 = corners[side] + Vector3(0, level, 0)
			var b: Vector3 = corners[(side + 1) % 4] + Vector3(0, level + step, 0)
			_beam(crane, a, b, 0.18, _crane_mat)
		level += step
	_add_box_collider(crane, Vector3(2.4, mast_height, 2.4), Vector3(0, mast_height * 0.5, 0))
	var jib_y: float = mast_height + 1.0
	_beam(crane, Vector3(-16, jib_y, 0), Vector3(40, jib_y, 0), 1.2, _crane_mat)
	_beam(crane, Vector3(-16, jib_y + 1.6, 0), Vector3(40, jib_y + 1.0, 0), 0.25, _crane_mat)
	_beam(crane, Vector3(0, jib_y + 7.0, 0), Vector3(40, jib_y + 0.6, 0), 0.15, _dark_metal_mat)
	_beam(crane, Vector3(0, jib_y + 7.0, 0), Vector3(-16, jib_y + 0.6, 0), 0.15, _dark_metal_mat)
	_beam(crane, Vector3(0, jib_y, 0), Vector3(0, jib_y + 7.0, 0), 0.6, _crane_mat)
	_mesh_child(crane, _box_mesh(Vector3(5, 3.2, 3)), _dark_metal_mat, Vector3(-13, jib_y - 1.8, 0))
	_mesh_child(crane, _box_mesh(Vector3(2.6, 2.4, 2.4)), _make_mat(Color("#D8DEE2"), 0.5), Vector3(2.4, jib_y - 1.6, 0))
	_beam(crane, Vector3(28, jib_y, 0), Vector3(28, jib_y - 18.0, 0), 0.08, _dark_metal_mat)
	_mesh_child(crane, _box_mesh(Vector3(1.4, 0.8, 1.4)), _dark_metal_mat, Vector3(28, jib_y - 18.4, 0))


func _build_fences() -> void:
	var index: int = 0
	for line in FENCE_LINES:
		var points: Array = line
		for i in range(points.size() - 1):
			_add_fence_run("Fence_%d" % index, _world_xz(points[i]), _world_xz(points[i + 1]))
			index += 1


func _add_fence_run(node_name: String, start: Vector2, finish: Vector2) -> void:
	var length: float = start.distance_to(finish)
	var post_count: int = maxi(2, int(ceil(length / 3.2)) + 1)
	var body: StaticBody3D = _static_body(node_name, Vector3.ZERO)
	var post_mesh: BoxMesh = _box_mesh(Vector3(0.3, 1.9, 0.3))
	var previous_top: Vector3 = Vector3.ZERO
	for i in range(post_count):
		var t: float = float(i) / float(post_count - 1)
		var xz: Vector2 = start.lerp(finish, t)
		var ground: float = _terrain_height(xz.x, xz.y)
		_mesh_child(body, post_mesh, _wood_mat, Vector3(xz.x, ground + 0.75, xz.y))
		var top: Vector3 = Vector3(xz.x, ground, xz.y)
		if i > 0:
			_beam(body, previous_top + Vector3(0, 1.05, 0), top + Vector3(0, 1.05, 0), 0.24, _wood_mat)
			_beam(body, previous_top + Vector3(0, 0.55, 0), top + Vector3(0, 0.55, 0), 0.24, _wood_mat)
			var mid: Vector3 = (previous_top + top) * 0.5
			var collision: CollisionShape3D = CollisionShape3D.new()
			var shape: BoxShape3D = BoxShape3D.new()
			shape.size = Vector3(0.3, 1.3, previous_top.distance_to(top) + 0.2)
			collision.shape = shape
			collision.transform = Transform3D(Basis.IDENTITY, mid + Vector3(0, 0.65, 0)).looking_at(top + Vector3(0, 0.65, 0), Vector3.UP)
			body.add_child(collision, true)
		previous_top = top


func _build_lamps() -> void:
	var center: Vector3 = _ground_point(TOWER_POS)
	for i in range(LAMP_SPOTS.size()):
		var spot: Vector2 = _keep_inside_rim(LAMP_SPOTS[i], 14.0)
		var base: Vector3 = _ground_point(spot)
		var to_center: Vector3 = Vector3(center.x - base.x, 0.0, center.z - base.z).normalized()
		var lamp: StaticBody3D = _static_body("Lamp_%d" % i, base, atan2(to_center.x, to_center.z))
		_mesh_child(lamp, _cylinder_mesh(0.35, 0.45, 0.6, 8), _dark_metal_mat, Vector3(0, 0.3, 0))
		_mesh_child(lamp, _cylinder_mesh(0.12, 0.17, 9.0, 8), _metal_mat, Vector3(0, 4.5, 0))
		_mesh_child(lamp, _box_mesh(Vector3(0.16, 0.16, 2.2)), _metal_mat, Vector3(0, 8.9, 1.0))
		_mesh_child(lamp, _box_mesh(Vector3(0.6, 0.25, 1.0)), _dark_metal_mat, Vector3(0, 8.8, 2.1))
		_mesh_child(lamp, _box_mesh(Vector3(0.5, 0.06, 0.85)), _lamp_glow_mat, Vector3(0, 8.65, 2.1))
		_add_cylinder_collider(lamp, 0.25, 9.0, Vector3(0, 4.5, 0))


func _keep_inside_rim(layout: Vector2, margin: float) -> Vector2:
	var world: Vector2 = _world_xz(layout)
	var center: Vector2 = _world_xz(RIM_CENTER)
	var offset: Vector2 = world - center
	var limit: float = _rim_radius(atan2(offset.y, offset.x)) - margin
	if offset.length() <= limit:
		return layout
	return (center + offset.normalized() * limit) / LAYOUT_SCALE


func _make_rock_mesh(radius: float) -> ArrayMesh:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: int = 4
	var sides: int = 7
	var points: Array = []
	for r in range(rings + 1):
		var phi: float = PI * float(r) / float(rings)
		var ring_points: Array[Vector3] = []
		for s in range(sides):
			var theta: float = TAU * float(s) / float(sides)
			var jitter: float = _random.randf_range(0.75, 1.15)
			ring_points.append(Vector3(sin(phi) * cos(theta), cos(phi) * 0.7, sin(phi) * sin(theta)) * radius * jitter)
		points.append(ring_points)
	for r in range(rings):
		for s in range(sides):
			var a: Vector3 = points[r][s]
			var b: Vector3 = points[r][(s + 1) % sides]
			var c: Vector3 = points[r + 1][s]
			var d: Vector3 = points[r + 1][(s + 1) % sides]
			for vertex in [a, b, d, a, d, c]:
				surface.add_vertex(vertex)
	surface.generate_normals()
	return surface.commit()


func _build_rocks() -> void:
	_rock_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in range(ROCK_SPOTS.size()):
		var radius: float = _random.randf_range(1.8, 3.2)
		var mesh: ArrayMesh = _make_rock_mesh(radius)
		var body: StaticBody3D = _static_body("Rock_%d" % i, _ground_point(ROCK_SPOTS[i], radius * 0.25), _random.randf() * TAU)
		_mesh_child(body, mesh, _rock_mat, Vector3.ZERO)
		var collision: CollisionShape3D = CollisionShape3D.new()
		collision.shape = mesh.create_convex_shape()
		body.add_child(collision, true)


# ---------------------------------------------------------------------------
# Knockable props
# ---------------------------------------------------------------------------

## Knockable prop: its spawn Marker3D under DynamicProps with the RigidBody3D "Body" at the marker origin.
func _dynamic_prop(node_name: String, position: Vector3, yaw: float, mass: float) -> RigidBody3D:
	var marker: Marker3D = Marker3D.new()
	marker.name = node_name
	marker.position = position
	marker.rotation.y = yaw
	_dynamic_props.add_child(marker, true)
	var body: RigidBody3D = RigidBody3D.new()
	body.name = "Body"
	body.mass = mass
	body.linear_damp = 0.6
	body.angular_damp = 1.2
	body.can_sleep = true
	body.sleeping = true
	body.collision_layer = LAYER_PROP
	body.collision_mask = LAYER_TRACK | LAYER_WALL | VEHICLE_LAYER | LAYER_PROP
	marker.add_child(body, true)
	return body


func _add_crate(node_name: String, position: Vector3, size: float, yaw: float) -> void:
	var body: RigidBody3D = _dynamic_prop(node_name, position, yaw, 30.0 * size)
	var dimensions: Vector3 = Vector3.ONE * size
	_mesh_child(body, _box_mesh(dimensions), _crate_mat, Vector3.ZERO)
	_add_box_collider(body, dimensions, Vector3.ZERO)


## A small stack of crates: a base row and sometimes one on top.
func _add_crate_cluster(node_name: String, layout: Vector2) -> void:
	var center: Vector2 = _world_xz(layout)
	var count: int = _random.randi_range(3, 7)
	var cluster_yaw: float = _random.randf() * TAU
	for i in range(count):
		var size: float = _random.randf_range(1.8, 2.4)
		var local: Vector2 = Vector2((float(i % 3) - 1.0) * 2.6, float(i / 3) * 2.6).rotated(cluster_yaw)
		var xz: Vector2 = center + local
		var ground: float = _terrain_height(xz.x, xz.y)
		_add_crate("%s_%d" % [node_name, i], Vector3(xz.x, ground + size * 0.5 + 0.02, xz.y), size, cluster_yaw + _random.randf_range(-0.2, 0.2))
		if i == 0 and count >= 3:
			_add_crate("%s_top" % node_name, Vector3(xz.x, ground + size * 1.5 + 0.06, xz.y), 1.8, cluster_yaw + 0.4)


func _build_crates_and_debris() -> void:
	for i in range(CRATE_SPOTS.size()):
		_add_crate_cluster("Crates_%d" % i, CRATE_SPOTS[i])

	# Crash sites: crates tumbling out of a pile, with planks scattered across the snow.
	var plank_mesh: BoxMesh = _box_mesh(Vector3(0.25, 0.08, 1.6))
	for pile in range(CRASH_PILES.size()):
		var center: Vector2 = _world_xz(CRASH_PILES[pile])
		for i in range(12):
			var xz: Vector2 = center + Vector2(_random.randf_range(-9.0, 9.0), _random.randf_range(-7.0, 7.0))
			var size: float = _random.randf_range(1.4, 2.0)
			var lift: float = size * 0.5 + (size if i % 4 == 0 else 0.0)
			_add_crate("Crash_%d_%d" % [pile, i], Vector3(xz.x, _terrain_height(xz.x, xz.y) + lift, xz.y), size, _random.randf() * TAU)
		var debris: Node3D = Node3D.new()
		debris.name = "CrashDebris_%d" % pile
		_static_geometry.add_child(debris, true)
		for i in range(26):
			var xz: Vector2 = center + Vector2(_random.randf_range(-16.0, 16.0), _random.randf_range(-14.0, 14.0))
			var plank_position: Vector3 = Vector3(xz.x, _terrain_height(xz.x, xz.y) + 0.06, xz.y)
			_mesh_child(debris, plank_mesh, _wood_mat, plank_position, Vector3(0.0, _random.randf() * TAU, _random.randf_range(-0.2, 0.2)))


func _add_barrel(node_name: String, layout_or_world: Vector2, color_key: String, is_world: bool = false) -> void:
	var xz: Vector2 = layout_or_world if is_world else _world_xz(layout_or_world)
	var ground: float = _terrain_height(xz.x, xz.y)
	var body: RigidBody3D = _dynamic_prop(node_name, Vector3(xz.x, ground + 0.47, xz.y), _random.randf() * TAU, 22.0)
	_mesh_child(body, _cylinder_mesh(0.42, 0.42, 0.92, 14), _barrel_mats[color_key], Vector3.ZERO)
	for band_y in [-0.24, 0.24]:
		_mesh_child(body, _cylinder_mesh(0.435, 0.435, 0.06, 14), _dark_metal_mat, Vector3(0, band_y, 0))
	_add_cylinder_collider(body, 0.42, 0.92, Vector3.ZERO)


func _add_cone(node_name: String, layout: Vector2) -> void:
	var xz: Vector2 = _world_xz(layout)
	var ground: float = _terrain_height(xz.x, xz.y)
	var body: RigidBody3D = _dynamic_prop(node_name, Vector3(xz.x, ground + 0.4, xz.y), 0.0, 3.5)
	_mesh_child(body, _box_mesh(Vector3(0.62, 0.05, 0.62)), _dark_metal_mat, Vector3(0, -0.37, 0))
	_mesh_child(body, _cylinder_mesh(0.05, 0.27, 0.75, 12), _cone_mat, Vector3(0, 0.0, 0))
	_mesh_child(body, _cylinder_mesh(0.135, 0.165, 0.12, 12), _white_band_mat, Vector3(0, 0.08, 0))
	_add_cylinder_collider(body, 0.25, 0.8, Vector3.ZERO)


func _add_barrier(node_name: String, layout: Vector2, mat: StandardMaterial3D) -> void:
	var xz: Vector2 = _world_xz(layout)
	var ground: float = _terrain_height(xz.x, xz.y)
	var body: RigidBody3D = _dynamic_prop(node_name, Vector3(xz.x, ground + 0.55, xz.y), _random.randf() * TAU, 28.0)
	_mesh_child(body, _box_mesh(Vector3(2.4, 0.45, 0.08)), mat, Vector3(0, 0.3, 0))
	_mesh_child(body, _box_mesh(Vector3(2.4, 0.2, 0.08)), mat, Vector3(0, -0.15, 0))
	for side in [-1.0, 1.0]:
		_mesh_child(body, _box_mesh(Vector3(0.1, 1.1, 0.5)), _white_band_mat, Vector3(side * 1.05, 0.0, 0))
	_add_box_collider(body, Vector3(2.4, 1.1, 0.5), Vector3.ZERO)


func _build_barrels_cones_barriers() -> void:
	var colors: Array[String] = ["red", "yellow", "red"]
	for i in range(BARREL_SPOTS.size()):
		var center: Vector2 = _world_xz(BARREL_SPOTS[i])
		var count: int = _random.randi_range(1, 3)
		for j in range(count):
			var offset: Vector2 = Vector2(float(j) * 0.95, _random.randf_range(-0.3, 0.3))
			_add_barrel("Barrel_%d_%d" % [i, j], center + offset, colors[(i + j) % colors.size()], true)
	var blue_center: Vector2 = _world_xz(BLUE_BARREL_SPOT)
	for j in range(7):
		var offset: Vector2 = Vector2(float(j % 4) * 0.95, float(j / 4) * 0.95)
		_add_barrel("BlueBarrel_%d" % j, blue_center + offset, "blue", true)
	# Blue tarp-covered pallet next to the blue barrels.
	var tarp: StandardMaterial3D = _make_mat(Color("#3D6FB0"), 0.8)
	_static_box("BlueTarpPallet", _ground_point(BLUE_BARREL_SPOT + Vector2(-5.0, 2.0), 0.8), Vector3(3.4, 1.6, 2.4), tarp, 0.3)

	for i in range(CONE_SPOTS.size()):
		_add_cone("Cone_%d" % i, CONE_SPOTS[i])
	for i in range(BARRIER_SPOTS.size()):
		_add_barrier("Barrier_%d" % i, BARRIER_SPOTS[i], _barrier_mats[i % _barrier_mats.size()])


# ---------------------------------------------------------------------------
# Cars
# ---------------------------------------------------------------------------

func _yaw_toward(direction: Vector2) -> float:
	# DriftCar drives toward local -Z.
	return atan2(-direction.x, -direction.y)


func _build_parked_cars() -> void:
	var parked: Array[Dictionary] = [
		{"pos": Vector2(-228, -84), "dir": Vector2(0.6, -1.0), "color": Color("#D9DEE3"), "accent": Color("#2B3138")},
		{"pos": Vector2(92, 146), "dir": Vector2(-0.4, -1.0), "color": Color("#B9C2CA"), "accent": Color("#E63946")},
	]
	for i in range(parked.size()):
		var spec: Dictionary = parked[i]
		var spawn_basis: Basis = Basis(Vector3.UP, _yaw_toward(spec["dir"]))
		var marker: Marker3D = _add_spawn_marker("ParkedCar_%d" % i, Transform3D(spawn_basis, _ground_point(spec["pos"], 0.9)))
		marker.set_meta(ArenaBase.SPAWN_ROLE_META, ArenaBase.TARGET_CAR_SPAWN_ROLE)
		marker.set_meta("body_paint_color", spec["color"])
		marker.set_meta("accent_paint_color", spec["accent"])


func _add_player_spawn() -> void:
	var spawn_basis: Basis = Basis(Vector3.UP, _yaw_toward(Vector2(1.0, 0.35)))
	_add_spawn_marker(ArenaBase.PLAYER_SPAWN_MARKER, Transform3D(spawn_basis, _ground_point(PLAYER_SPAWN, 0.9)))
