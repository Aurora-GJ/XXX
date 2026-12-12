extends RefCounted

## Bake-time builder for scenes/tracks/drift_arena.tscn (run through tools/bake_scenes.gd).
## Builds the sunny proving ground into editor-visible groups:
##   Environment/     WorldEnvironment + sun
##   StaticGeometry/  ground, painted rings, perimeter walls, light towers, start gantry
##   Track/           ~1.62 km Catmull-Rom drift circuit (ProvingTrackTimer): road, curbs, guardrails,
##                    arches, lap trigger volumes. Meshes and collision shapes are saved under data/maps/.
##   Spawns/          PlayerSpawn and TestTargetCar_* markers (car paint in marker metadata)
##   DynamicProps/    knockable cones and the 28-cube pyramid, each RigidBody3D under its spawn Marker3D

const SceneBakeUtils := preload("res://tools/builders/scene_bake_utils.gd")

const MAPS_DIR: String = "res://data/maps"
const ARENA_HALF_SIZE: float = 230.0
const WALL_HEIGHT: float = 3.2
const PLAYER_SPAWN: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.85, 8.0))
const LAYER_TRACK: int = ArenaBase.LAYER_TRACK
const LAYER_WALL: int = ArenaBase.LAYER_WALL
const LAYER_VEHICLE: int = ArenaBase.LAYER_VEHICLE
const LAYER_PROP: int = ArenaBase.LAYER_PROP
const PROP_COLLISION_MASK: int = LAYER_TRACK | LAYER_WALL | LAYER_VEHICLE | LAYER_PROP

# Connected drift circuit
const ROAD_HALF_WIDTH: float = 10.5 # 21m wide drift circuit
const CURB_WIDTH: float = 1.35
const TRACK_WALL_HEIGHT: float = 2.2
const SAMPLES_PER_SEG: int = 18

const TARGET_CARS: Array[Dictionary] = [
	{"pos": Vector3(-30.0, 0.85, -38.0), "yaw": 18.0, "color": Color("#E63946"), "accent": Color("#FFD166")},
	{"pos": Vector3(-22.5, 0.85, -43.5), "yaw": 8.0, "color": Color("#FFB703"), "accent": Color("#1E293B")},
	{"pos": Vector3(-15.0, 0.85, -38.0), "yaw": -12.0, "color": Color("#00B4D8"), "accent": Color("#F8FAFC")},
	{"pos": Vector3(-22.5, 0.85, -52.5), "yaw": 4.0, "color": Color("#E2E8F0"), "accent": Color("#EF476F")},
]

var _arena: DriftArena
var _environment: Node3D
var _static_geometry: Node3D
var _track: ProvingTrackTimer
var _spawns: Node3D
var _dynamic_props: Node3D


func build() -> Node3D:
	_arena = DriftArena.new()
	_arena.name = "DriftArena"
	_environment = _add_group("Environment")
	_static_geometry = _add_group("StaticGeometry")
	_track = ProvingTrackTimer.new()
	_track.name = "Track"
	_arena.add_child(_track, true)
	_spawns = _add_group("Spawns")
	_dynamic_props = _add_group("DynamicProps")

	_build_environment()
	_build_ground_and_markings()
	_build_perimeter_walls_and_landmarks()
	_build_connected_track()
	_build_knockable_cones()
	_build_weapon_test_range()
	_add_spawn_marker("PlayerSpawn", PLAYER_SPAWN)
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


## Knockable prop: its spawn Marker3D under DynamicProps with the RigidBody3D "Body" at the marker origin.
func _add_dynamic_prop(prop_name: String, spawn_position: Vector3, mass: float, linear_damp: float, angular_damp: float) -> RigidBody3D:
	var marker: Marker3D = Marker3D.new()
	marker.name = prop_name
	marker.position = spawn_position
	_dynamic_props.add_child(marker, true)
	var rb: RigidBody3D = RigidBody3D.new()
	rb.name = "Body"
	rb.mass = mass
	rb.linear_damp = linear_damp
	rb.angular_damp = angular_damp
	rb.can_sleep = true
	rb.sleeping = true
	rb.collision_layer = LAYER_PROP
	rb.collision_mask = PROP_COLLISION_MASK
	marker.add_child(rb, true)
	return rb


func _build_environment() -> void:
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#1677E8")
	sky_mat.sky_horizon_color = Color("#5BC0F8")
	sky_mat.ground_bottom_color = Color("#0284C7")
	sky_mat.ground_horizon_color = Color("#FFF3C4")
	sky_mat.sun_angle_max = 28.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color("#CFEAFD")
	env.fog_density = 0.00055

	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	_environment.add_child(we, true)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.light_color = Color("#FFF6E0")
	sun.light_energy = 1.45
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	_environment.add_child(sun, true)


func _build_ground_and_markings() -> void:
	var ground_body: StaticBody3D = StaticBody3D.new()
	ground_body.name = "ProvingGround"
	ground_body.collision_layer = LAYER_TRACK
	ground_body.collision_mask = 0
	_static_geometry.add_child(ground_body, true)

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "GroundCollider"
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(ARENA_HALF_SIZE * 2.0, 1.0, ARENA_HALF_SIZE * 2.0)
	col.shape = shape
	col.position = Vector3(0.0, -0.5, 0.0)
	ground_body.add_child(col, true)

	# Stylized proving-ground asphalt/concrete grid texture
	var img: Image = Image.create(256, 256, false, Image.FORMAT_RGB8)
	img.fill(Color("#3B424D"))
	var line_col: Color = Color("#4B5563")
	for x in range(256):
		for y in range(256):
			if x < 3 or y < 3 or (x == 128 and y % 16 < 8) or (y == 128 and x % 16 < 8):
				img.set_pixel(x, y, line_col)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	SceneBakeUtils.save_external(tex, MAPS_DIR + "/proving_ground_grid_texture.res")

	var gmat: StandardMaterial3D = StandardMaterial3D.new()
	gmat.albedo_texture = tex
	gmat.uv1_scale = Vector3(46.0, 46.0, 1.0)
	gmat.roughness = 0.82
	gmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	mesh_inst.name = "GroundMesh"
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(ARENA_HALF_SIZE * 2.0, ARENA_HALF_SIZE * 2.0)
	mesh_inst.mesh = plane
	mesh_inst.material_override = gmat
	ground_body.add_child(mesh_inst, true)

	# Painted drift training circles (R = 30m, R = 75m Boss patrol ring)
	_add_ground_ring("DriftRing30m", Vector3(0.0, 0.02, -55.0), 30.0, 0.55, Color("#F8FAFC"))
	_add_ground_ring("BossPatrolRing75m", Vector3(0.0, 0.02, 0.0), 75.0, 0.85, Color("#FFD166"))


func _add_ground_ring(node_name: String, center: Vector3, radius: float, width: float, col: Color) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = radius - width * 0.5
	torus.outer_radius = radius + width * 0.5
	torus.rings = 72
	torus.ring_segments = 4
	mi.mesh = torus
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.9
	mi.material_override = mat
	mi.position = center
	mi.scale = Vector3(1.0, 0.05, 1.0)
	_static_geometry.add_child(mi, true)


func _build_perimeter_walls_and_landmarks() -> void:
	var wall_pmat: PhysicsMaterial = PhysicsMaterial.new()
	wall_pmat.friction = 0.01
	wall_pmat.bounce = 0.0

	var wall_mat: StandardMaterial3D = StandardMaterial3D.new()
	wall_mat.albedo_color = Color("#E63946")
	wall_mat.roughness = 0.65

	var len_full: float = ARENA_HALF_SIZE * 2.0
	# North Wall split into 3 segments to leave two 24m open portals:
	#   Entry Gate at x = 0 ([-12..+12]) and Finish Return Gate at x = +120 ([+108..+132])
	var walls: Array[Dictionary] = [
		{"name": "WallNorthLeft", "pos": Vector3(-121.0, WALL_HEIGHT * 0.5, -ARENA_HALF_SIZE), "size": Vector3(218.0, WALL_HEIGHT, 2.0)},
		{"name": "WallNorthMid", "pos": Vector3(60.0, WALL_HEIGHT * 0.5, -ARENA_HALF_SIZE), "size": Vector3(96.0, WALL_HEIGHT, 2.0)},
		{"name": "WallNorthRight", "pos": Vector3(181.0, WALL_HEIGHT * 0.5, -ARENA_HALF_SIZE), "size": Vector3(98.0, WALL_HEIGHT, 2.0)},
		{"name": "WallSouth", "pos": Vector3(0.0, WALL_HEIGHT * 0.5, ARENA_HALF_SIZE), "size": Vector3(len_full, WALL_HEIGHT, 2.0)},
		{"name": "WallWest", "pos": Vector3(-ARENA_HALF_SIZE, WALL_HEIGHT * 0.5, 0.0), "size": Vector3(2.0, WALL_HEIGHT, len_full)},
		{"name": "WallEast", "pos": Vector3(ARENA_HALF_SIZE, WALL_HEIGHT * 0.5, 0.0), "size": Vector3(2.0, WALL_HEIGHT, len_full)},
	]
	for w in walls:
		_add_static_box(String(w["name"]), w["pos"], w["size"], wall_mat, LAYER_WALL, wall_pmat)

	# 4 corner 28m stadium floodlight towers (with static colliders)
	var steel_mat: StandardMaterial3D = StandardMaterial3D.new()
	steel_mat.albedo_color = Color("#CBD5E1")
	steel_mat.metallic = 0.45
	steel_mat.roughness = 0.45
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var base: Vector3 = Vector3(sx * (ARENA_HALF_SIZE - 8.0), 14.0, sz * (ARENA_HALF_SIZE - 8.0))
			_add_static_box("LightTower_%d_%d" % [int(sx), int(sz)], base, Vector3(2.2, 28.0, 2.2), steel_mat, LAYER_WALL, wall_pmat)

	# Start gantry arch ahead of spawn
	_add_static_box("GantryPillarL", Vector3(-12.0, 4.5, -24.0), Vector3(1.4, 9.0, 1.4), steel_mat, LAYER_WALL, wall_pmat)
	_add_static_box("GantryPillarR", Vector3(12.0, 4.5, -24.0), Vector3(1.4, 9.0, 1.4), steel_mat, LAYER_WALL, wall_pmat)
	_add_static_box("GantryBeam", Vector3(0.0, 8.6, -24.0), Vector3(25.4, 1.4, 1.6), wall_mat, LAYER_WALL, wall_pmat)


func _add_static_box(node_name: String, pos: Vector3, size: Vector3, mat: Material, layer_bits: int, pmat: PhysicsMaterial) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = layer_bits
	body.collision_mask = 0
	body.physics_material_override = pmat
	_static_geometry.add_child(body, true)

	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "Collider"
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col, true)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Mesh"
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi, true)


func _build_knockable_cones() -> void:
	# Light dynamic cones (mass=3.5kg, sleeping by default, knockable without slowing car)
	var cone_mat: StandardMaterial3D = StandardMaterial3D.new()
	cone_mat.albedo_color = Color("#FB8500")
	cone_mat.roughness = 0.55

	var cone_mesh: CylinderMesh = CylinderMesh.new()
	cone_mesh.top_radius = 0.08
	cone_mesh.bottom_radius = 0.32
	cone_mesh.height = 0.85

	var cone_shape: CylinderShape3D = CylinderShape3D.new()
	cone_shape.radius = 0.30
	cone_shape.height = 0.85

	for i in range(16):
		var angle: float = (float(i) / 16.0) * TAU
		var pos: Vector3 = Vector3(cos(angle) * 30.0, 0.45, -55.0 + sin(angle) * 30.0)
		var rb: RigidBody3D = _add_dynamic_prop("DriftCone_%d" % i, pos, 3.5, 1.8, 2.2)

		var col: CollisionShape3D = CollisionShape3D.new()
		col.name = "Collider"
		col.shape = cone_shape
		rb.add_child(col, true)

		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Mesh"
		mi.mesh = cone_mesh
		mi.material_override = cone_mat
		rb.add_child(mi, true)


func _build_weapon_test_range() -> void:
	## Weapon blast & multi-vehicle stability test range inside the Proving Ground:
	## 1. 4 full modular DriftCar target cars, spawned at runtime at their Spawns markers
	## 2. Massive 7-layer triangular pyramid of giant heavy 2.4m cubes (28 blocks, 85kg each!)
	for idx in range(TARGET_CARS.size()):
		var spec: Dictionary = TARGET_CARS[idx]
		var spawn: Transform3D = Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(float(spec["yaw"])), 0.0)), spec["pos"])
		var marker: Marker3D = _add_spawn_marker("TestTargetCar_%d" % idx, spawn)
		marker.set_meta(ArenaBase.SPAWN_ROLE_META, ArenaBase.TARGET_CAR_SPAWN_ROLE)
		marker.set_meta("body_paint_color", spec["color"])
		marker.set_meta("accent_paint_color", spec["accent"])

	# Massive 7-layer triangular pyramid tower (7+6+5+4+3+2+1 = 28 giant heavy cubes, ~17m tall!)
	var cube_size: float = 2.40
	var gap: float = 0.08
	var tower_center: Vector3 = Vector3(32.0, 0.0, -46.0)
	var palette: Array[Color] = [
		Color("#EF476F"), Color("#F77F00"), Color("#FFD166"),
		Color("#06D6A0"), Color("#118AB2"), Color("#3A86FF"), Color("#F8FAFC"),
	]
	var cube_shape: BoxShape3D = BoxShape3D.new()
	cube_shape.size = Vector3.ONE * cube_size
	var cube_mesh: BoxMesh = BoxMesh.new()
	cube_mesh.size = Vector3.ONE * cube_size
	var cube_pmat: PhysicsMaterial = PhysicsMaterial.new()
	cube_pmat.friction = 0.72
	cube_pmat.bounce = 0.08

	var rows: int = 7
	for row in range(rows):
		var count: int = rows - row
		var y_pos: float = (float(row) + 0.5) * cube_size + 0.02
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = palette[row % palette.size()]
		mat.roughness = 0.50
		mat.metallic = 0.12
		for col in range(count):
			var x_off: float = (float(col) - float(count - 1) * 0.5) * (cube_size + gap)
			var rb: RigidBody3D = _add_dynamic_prop("PyramidCube_%d_%d" % [row, col], tower_center + Vector3(x_off, y_pos, 0.0), 85.0, 0.25, 0.35)
			rb.physics_material_override = cube_pmat

			var cshape: CollisionShape3D = CollisionShape3D.new()
			cshape.name = "Collider"
			cshape.shape = cube_shape
			rb.add_child(cshape, true)

			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.name = "Mesh"
			mi.mesh = cube_mesh
			mi.material_override = mat
			rb.add_child(mi, true)


# ---------------------------------------------------------------------------
# Connected ~1.62km drift circuit attached to the North wall of the Proving Ground:
# Entry at (0, 0, -230) heading -Z, Finish returning at (120, 0, -230) heading +Z.
# Launch straight, high-speed sweeper, elevated 180-deg hairpin, downhill S-bend,
# alternating red-white curbs, zero-friction guardrails and lap timing triggers.
# ---------------------------------------------------------------------------

func _build_connected_track() -> void:
	var pts: Array[Vector3] = _get_control_points()
	var samples: Array[Dictionary] = _sample_spline(pts)
	_build_road_and_curbs(samples)
	_build_guardrails(samples)
	_build_gates_and_triggers(samples)


func _get_control_points() -> Array[Vector3]:
	# Smooth non-overlapping ~1.62km loop strictly north of z = -230
	return [
		Vector3(0.0, 0.0, -175.0),     # Phantom start tangent (inside arena)
		Vector3(0.0, 0.0, -230.0),     # Entry portal (flush with North Wall)
		Vector3(0.0, 0.0, -340.0),     # Launch straight
		# Turn 1: High-speed sweeping left-north arc
		Vector3(-55.0, 2.0, -450.0),
		Vector3(-150.0, 5.5, -525.0),
		Vector3(-220.0, 8.5, -620.0),
		# Turn 2: Wide elevated 180-deg hairpin at north apex
		Vector3(-165.0, 10.0, -735.0),
		Vector3(-25.0, 9.0, -765.0),
		Vector3(105.0, 7.0, -700.0),
		# Turn 3-4: Downhill flowing S-bend chicane (seamless counter-steer!)
		Vector3(85.0, 5.0, -595.0),
		Vector3(195.0, 3.2, -520.0),
		Vector3(215.0, 1.4, -410.0),
		# Return curve & fast finish straight back into Proving Ground
		Vector3(140.0, 0.2, -320.0),
		Vector3(120.0, 0.0, -230.0),   # Finish portal (flush with North Wall)
		Vector3(120.0, 0.0, -175.0),   # Phantom end tangent (inside arena)
	]


func _sample_spline(pts: Array[Vector3]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seg_count: int = pts.size() - 3
	var total_dist: float = 0.0
	var prev_pos: Vector3 = pts[1]

	for seg in range(seg_count):
		var p0: Vector3 = pts[seg]
		var p1: Vector3 = pts[seg + 1]
		var p2: Vector3 = pts[seg + 2]
		var p3: Vector3 = pts[seg + 3]
		var steps: int = SAMPLES_PER_SEG if seg < seg_count - 1 else SAMPLES_PER_SEG + 1
		for s in range(steps):
			var t: float = float(s) / float(SAMPLES_PER_SEG)
			var pos: Vector3 = _catmull_rom(p0, p1, p2, p3, t)
			var tan_vec: Vector3 = _catmull_rom_tangent(p0, p1, p2, p3, t)
			var fwd: Vector3 = Vector3(tan_vec.x, 0.0, tan_vec.z).normalized()
			if fwd.length_squared() < 0.001:
				fwd = Vector3.FORWARD
			var right: Vector3 = fwd.cross(Vector3.UP).normalized()
			if not out.is_empty():
				total_dist += pos.distance_to(prev_pos)
			prev_pos = pos
			out.append({"pos": pos, "fwd": fwd, "right": right, "dist": total_dist})
	return out


func _build_road_and_curbs(samples: Array[Dictionary]) -> void:
	var st_road: SurfaceTool = SurfaceTool.new()
	st_road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_curb: SurfaceTool = SurfaceTool.new()
	st_curb.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_dash: SurfaceTool = SurfaceTool.new()
	st_dash.begin(Mesh.PRIMITIVE_TRIANGLES)

	var road_col_verts: PackedVector3Array = PackedVector3Array()
	var full_hw: float = ROAD_HALF_WIDTH + CURB_WIDTH

	for i in range(samples.size() - 1):
		var s0: Dictionary = samples[i]
		var s1: Dictionary = samples[i + 1]
		var p0: Vector3 = s0["pos"] + Vector3(0.0, 0.02, 0.0)
		var p1: Vector3 = s1["pos"] + Vector3(0.0, 0.02, 0.0)
		var r0: Vector3 = s0["right"]
		var r1: Vector3 = s1["right"]
		var d0: float = float(s0["dist"])

		# Main asphalt quad
		var a0: Vector3 = p0 - r0 * ROAD_HALF_WIDTH
		var a1: Vector3 = p0 + r0 * ROAD_HALF_WIDTH
		var b0: Vector3 = p1 - r1 * ROAD_HALF_WIDTH
		var b1: Vector3 = p1 + r1 * ROAD_HALF_WIDTH
		_add_quad_st(st_road, a0, a1, b1, b0, Color("#3B424D"))

		# Collider covers road + curbs seamlessly (clockwise from +Y so normal points UP)
		var ca0: Vector3 = p0 - r0 * full_hw
		var ca1: Vector3 = p0 + r0 * full_hw
		var cb0: Vector3 = p1 - r1 * full_hw
		var cb1: Vector3 = p1 + r1 * full_hw
		road_col_verts.append_array([ca0, cb1, ca1, ca0, cb0, cb1])

		# Alternating red-white racing curbs on left & right shoulders
		var curb_col: Color = Color("#E63946") if (int(floorf(d0 / 6.0)) % 2 == 0) else Color("#F8FAFC")
		var l_out0: Vector3 = p0 - r0 * full_hw + Vector3(0.0, 0.02, 0.0)
		var l_out1: Vector3 = p1 - r1 * full_hw + Vector3(0.0, 0.02, 0.0)
		_add_quad_st(st_curb, l_out0, a0 + Vector3(0.0, 0.02, 0.0), b0 + Vector3(0.0, 0.02, 0.0), l_out1, curb_col)

		var r_out0: Vector3 = p0 + r0 * full_hw + Vector3(0.0, 0.02, 0.0)
		var r_out1: Vector3 = p1 + r1 * full_hw + Vector3(0.0, 0.02, 0.0)
		_add_quad_st(st_curb, a1 + Vector3(0.0, 0.02, 0.0), r_out0, r_out1, b1 + Vector3(0.0, 0.02, 0.0), curb_col)

		# Center white dashed line
		if int(floorf(d0 / 8.0)) % 2 == 0:
			var dw: float = 0.24
			var lift: Vector3 = Vector3(0.0, 0.04, 0.0)
			_add_quad_st(st_dash, p0 - r0 * dw + lift, p0 + r0 * dw + lift, p1 + r1 * dw + lift, p1 - r1 * dw + lift, Color("#F8FAFC"))

	_add_track_mesh("TrackAsphaltMesh", st_road, 0.80, "proving_track_mesh.tres")
	_add_track_mesh("TrackCurbsMesh", st_curb, 0.65, "proving_track_curbs_mesh.tres")
	_add_track_mesh("TrackCenterDashMesh", st_dash, 0.7, "proving_track_center_dash_mesh.tres")

	# Road StaticBody3D collider (backface_collision=true guarantees solid Jolt collision!)
	var road_body: StaticBody3D = StaticBody3D.new()
	road_body.name = "TrackRoadCollider"
	road_body.collision_layer = LAYER_TRACK
	road_body.collision_mask = 0
	_add_concave_collider(road_body, road_col_verts, "proving_track_road_collision.tres")
	_track.add_child(road_body, true)


func _add_track_mesh(node_name: String, surface: SurfaceTool, roughness: float, file_name: String) -> MeshInstance3D:
	var mesh: ArrayMesh = ArrayMesh.new()
	surface.generate_normals()
	surface.commit(mesh)
	SceneBakeUtils.save_external(mesh, MAPS_DIR + "/" + file_name)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = roughness
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	_track.add_child(mi, true)
	return mi


func _add_concave_collider(body: StaticBody3D, faces: PackedVector3Array, file_name: String) -> void:
	var concave: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(faces)
	SceneBakeUtils.save_external(concave, MAPS_DIR + "/" + file_name)
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "Collider"
	col.shape = concave
	body.add_child(col, true)


func _build_guardrails(samples: Array[Dictionary]) -> void:
	var st_wall: SurfaceTool = SurfaceTool.new()
	st_wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wall_col_verts: PackedVector3Array = PackedVector3Array()
	var wall_off: float = ROAD_HALF_WIDTH + CURB_WIDTH + 0.15

	for side in [-1.0, 1.0]:
		for i in range(samples.size() - 1):
			var s0: Dictionary = samples[i]
			var s1: Dictionary = samples[i + 1]
			var p0: Vector3 = s0["pos"] + s0["right"] * (side * wall_off)
			var p1: Vector3 = s1["pos"] + s1["right"] * (side * wall_off)
			var b0: Vector3 = p0 + Vector3(0.0, -0.4, 0.0)
			var b1: Vector3 = p1 + Vector3(0.0, -0.4, 0.0)
			var t0: Vector3 = p0 + Vector3(0.0, TRACK_WALL_HEIGHT, 0.0)
			var t1: Vector3 = p1 + Vector3(0.0, TRACK_WALL_HEIGHT, 0.0)

			var d0: float = float(s0["dist"])
			var wcol: Color = Color("#CBD5E1") if (int(floorf(d0 / 12.0)) % 2 == 0) else Color("#334155")
			if side < 0.0:
				_add_quad_st(st_wall, b0, b1, t1, t0, wcol)
				wall_col_verts.append_array([b0, b1, t1, b0, t1, t0])
			else:
				_add_quad_st(st_wall, b1, b0, t0, t1, wcol)
				wall_col_verts.append_array([b1, b0, t0, b1, t0, t1])

	var wall_mi: MeshInstance3D = _add_track_mesh("TrackGuardrailsMesh", st_wall, 0.52, "proving_track_guardrails_mesh.tres")
	(wall_mi.material_override as StandardMaterial3D).metallic = 0.25

	# Zero-friction guardrail StaticBody3D for smooth wall-kiss gliding!
	var wall_body: StaticBody3D = StaticBody3D.new()
	wall_body.name = "TrackGuardrailsCollider"
	wall_body.collision_layer = LAYER_WALL
	wall_body.collision_mask = 0
	var pmat: PhysicsMaterial = PhysicsMaterial.new()
	pmat.friction = 0.01
	pmat.bounce = 0.0
	wall_body.physics_material_override = pmat
	_add_concave_collider(wall_body, wall_col_verts, "proving_track_guardrails_collision.tres")
	_track.add_child(wall_body, true)


func _build_gates_and_triggers(samples: Array[Dictionary]) -> void:
	# Entry Arch at (0, 0, -230) - Bright Emerald Green
	_build_arch("TrackEntryArch", Vector3(0.0, 0.0, -230.0), Color("#10B981"))
	# Finish Arch at (120, 0, -230) - Bright Gold
	_build_arch("TrackFinishArch", Vector3(120.0, 0.0, -230.0), Color("#F59E0B"))

	# Lap trigger volumes (ProvingTrackTimer connects to them by name)
	_create_trigger("EntryTrigger", Vector3(0.0, 2.5, -238.0), Vector3(24.0, 5.0, 6.0))
	# Midpoint checkpoint trigger (prevents reverse-cheese through Finish gate)
	var mid_sample: Dictionary = samples[samples.size() / 2]
	_create_trigger("MidpointTrigger", mid_sample["pos"] + Vector3(0.0, 2.5, 0.0), Vector3(28.0, 6.0, 28.0))
	_create_trigger("FinishTrigger", Vector3(120.0, 2.5, -228.0), Vector3(24.0, 5.0, 6.0))


func _build_arch(node_name: String, pos: Vector3, banner_col: Color) -> void:
	var root: Node3D = Node3D.new()
	root.name = node_name
	root.position = pos
	_track.add_child(root, true)

	var steel: StandardMaterial3D = StandardMaterial3D.new()
	steel.albedo_color = Color("#E2E8F0")
	steel.roughness = 0.45
	steel.metallic = 0.4

	var banner: StandardMaterial3D = StandardMaterial3D.new()
	banner.albedo_color = banner_col
	banner.emission_enabled = true
	banner.emission = banner_col
	banner.emission_energy_multiplier = 1.6

	for sx in [-1.0, 1.0]:
		var p: MeshInstance3D = MeshInstance3D.new()
		p.name = "PillarL" if sx < 0.0 else "PillarR"
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(1.4, 9.5, 1.4)
		p.mesh = bm
		p.material_override = steel
		p.position = Vector3(sx * 12.6, 4.75, 0.0)
		root.add_child(p, true)

	var top: MeshInstance3D = MeshInstance3D.new()
	top.name = "Banner"
	var tm: BoxMesh = BoxMesh.new()
	tm.size = Vector3(26.6, 1.6, 1.6)
	top.mesh = tm
	top.material_override = banner
	top.position = Vector3(0.0, 9.0, 0.0)
	root.add_child(top, true)


func _create_trigger(node_name: String, pos: Vector3, size: Vector3) -> void:
	var area: Area3D = Area3D.new()
	area.name = node_name
	area.position = pos
	area.collision_layer = 0
	area.collision_mask = LAYER_VEHICLE
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "Volume"
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	area.add_child(col, true)
	_track.add_child(area, true)


static func _add_quad_st(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	# Clockwise winding from +Y so face normals point upward for proper sunlit shading
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(c)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(d)
	st.set_color(col)
	st.add_vertex(c)


static func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2: float = t * t
	var t3: float = t2 * t
	return 0.5 * (
		(2.0 * p1) +
		(-p0 + p2) * t +
		(2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 +
		(-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


static func _catmull_rom_tangent(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2: float = t * t
	return 0.5 * (
		(-p0 + p2) +
		2.0 * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t +
		3.0 * (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t2
	)
