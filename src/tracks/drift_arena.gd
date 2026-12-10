class_name DriftArena
extends Node3D

## Milestone 0 Vertical Slice: Proving Ground (460x460m sunny coastal concrete test surface,
## zero-friction perimeter walls, landmark towers with static colliders, knockable dynamic cones,
## locked 2026-12-03 DriftCar, DriftCamera, ArcadeHud, TweakPanel, TelemetryOverlay).

const ARENA_HALF_SIZE: float = 230.0
const WALL_HEIGHT: float = 3.2
const LAYER_TRACK: int = 1
const LAYER_WALL: int = 2
const LAYER_PROP: int = 8 # Layer 4 (1 << 3)

var player_car: DriftCar
var drift_camera: DriftCamera
var connected_track: ProvingTrackBuilder
var _cones: Array[Dictionary] = [] ## {body: RigidBody3D, spawn: Transform3D}
var _resettable_props: Array[Dictionary] = [] ## {body: RigidBody3D, spawn: Transform3D}
var _target_cars: Array[DriftCar] = []


func _ready() -> void:
	_build_environment()
	_build_ground_and_markings()
	_build_perimeter_walls_and_landmarks()
	_build_connected_track()
	_build_knockable_cones()
	_build_weapon_test_range()
	_spawn_vehicle_camera_and_ui()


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
	add_child(we)

	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.light_color = Color("#FFF6E0")
	sun.light_energy = 1.45
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	add_child(sun)


func _build_ground_and_markings() -> void:
	var ground_body: StaticBody3D = StaticBody3D.new()
	ground_body.name = "ProvingGround"
	ground_body.collision_layer = LAYER_TRACK
	ground_body.collision_mask = 0
	add_child(ground_body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(ARENA_HALF_SIZE * 2.0, 1.0, ARENA_HALF_SIZE * 2.0)
	col.shape = shape
	col.position = Vector3(0.0, -0.5, 0.0)
	ground_body.add_child(col)

	# Stylized proving-ground asphalt/concrete grid via procedural ImageTexture
	var img: Image = Image.create(256, 256, false, Image.FORMAT_RGB8)
	img.fill(Color("#3B424D"))
	var line_col: Color = Color("#4B5563")
	for x in range(256):
		for y in range(256):
			if x < 3 or y < 3 or (x == 128 and y % 16 < 8) or (y == 128 and x % 16 < 8):
				img.set_pixel(x, y, line_col)
	var tex: ImageTexture = ImageTexture.create_from_image(img)

	var gmat: StandardMaterial3D = StandardMaterial3D.new()
	gmat.albedo_texture = tex
	gmat.uv1_scale = Vector3(46.0, 46.0, 1.0)
	gmat.roughness = 0.82
	gmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var mesh_inst: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(ARENA_HALF_SIZE * 2.0, ARENA_HALF_SIZE * 2.0)
	mesh_inst.mesh = plane
	mesh_inst.material_override = gmat
	ground_body.add_child(mesh_inst)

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
	add_child(mi)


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
	add_child(body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)

	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)


func _build_connected_track() -> void:
	connected_track = ProvingTrackBuilder.new()
	connected_track.name = "ConnectedDriftTrack"
	add_child(connected_track)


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
		var rb: RigidBody3D = RigidBody3D.new()
		rb.name = "DriftCone_%d" % i
		rb.mass = 3.5
		rb.linear_damp = 1.8
		rb.angular_damp = 2.2
		rb.can_sleep = true
		rb.sleeping = true
		rb.collision_layer = LAYER_PROP
		rb.collision_mask = LAYER_TRACK | LAYER_WALL | (1 << 2) | LAYER_PROP
		rb.position = pos
		add_child(rb)

		var col: CollisionShape3D = CollisionShape3D.new()
		col.shape = cone_shape
		rb.add_child(col)

		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = cone_mesh
		mi.material_override = cone_mat
		rb.add_child(mi)

		_cones.append({"body": rb, "spawn": rb.global_transform})


func _build_weapon_test_range() -> void:
	## Weapon blast & multi-vehicle stability test range inside the Proving Ground:
	## 1. 4 full modular DriftCar instances (rollcage + 26 solidified panels + real-time denting/detachment!)
	## 2. Massive 7-layer triangular pyramid of giant heavy 2.4m cubes (28 blocks, 85kg each!)
	var car_spawns: Array[Dictionary] = [
		{"pos": Vector3(-30.0, 0.85, -38.0), "yaw": 18.0, "color": Color("#E63946"), "accent": Color("#FFD166")},
		{"pos": Vector3(-22.5, 0.85, -43.5), "yaw": 8.0, "color": Color("#FFB703"), "accent": Color("#1E293B")},
		{"pos": Vector3(-15.0, 0.85, -38.0), "yaw": -12.0, "color": Color("#00B4D8"), "accent": Color("#F8FAFC")},
		{"pos": Vector3(-22.5, 0.85, -52.5), "yaw": 4.0, "color": Color("#E2E8F0"), "accent": Color("#EF476F")},
	]
	for idx in range(car_spawns.size()):
		var spec: Dictionary = car_spawns[idx]
		var tcar: DriftCar = DriftCar.new()
		tcar.name = "TestTargetCar_%d" % idx
		tcar.is_player_controlled = false
		tcar.body_paint_color = spec["color"]
		tcar.accent_paint_color = spec["accent"]
		tcar.position = spec["pos"]
		tcar.rotation_degrees = Vector3(0.0, float(spec["yaw"]), 0.0)
		add_child(tcar)
		_target_cars.append(tcar)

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
			var rb: RigidBody3D = RigidBody3D.new()
			rb.name = "PyramidCube_%d_%d" % [row, col]
			rb.mass = 85.0
			rb.linear_damp = 0.25
			rb.angular_damp = 0.35
			rb.can_sleep = true
			rb.sleeping = true
			rb.collision_layer = LAYER_PROP
			rb.collision_mask = LAYER_TRACK | LAYER_WALL | (1 << 2) | LAYER_PROP
			rb.physics_material_override = cube_pmat
			rb.position = tower_center + Vector3(x_off, y_pos, 0.0)
			add_child(rb)

			var cshape: CollisionShape3D = CollisionShape3D.new()
			cshape.shape = cube_shape
			rb.add_child(cshape)

			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.mesh = cube_mesh
			mi.material_override = mat
			rb.add_child(mi)

			_resettable_props.append({"body": rb, "spawn": rb.global_transform})


func _spawn_vehicle_camera_and_ui() -> void:
	player_car = DriftCar.new()
	player_car.name = "PlayerCar"
	player_car.position = Vector3(0.0, 0.85, 8.0)
	add_child(player_car)

	drift_camera = DriftCamera.new()
	drift_camera.name = "DriftCamera"
	drift_camera.target_car = player_car
	add_child(drift_camera)
	drift_camera.make_current()

	# Mount modular items via DriftCar's decoupled Hardpoint item registry!
	var cannon: GiantCannonItem = GiantCannonItem.new()
	cannon.name = "GiantCannon"
	player_car.mount_item(cannon, drift_camera)

	var hud: ArcadeHud = ArcadeHud.new()
	hud.name = "ArcadeHud"
	hud.target_car = player_car
	hud.target_cam = drift_camera
	hud.target_track = connected_track
	add_child(hud)

	var tweak: TweakPanel = TweakPanel.new()
	tweak.name = "TweakPanel"
	tweak.target_car = player_car
	add_child(tweak)

	var telem: TelemetryOverlay = TelemetryOverlay.new()
	telem.name = "TelemetryOverlay"
	telem.target_car = player_car
	telem.target_cam = drift_camera
	add_child(telem)

	var menu: GameMenuSystem = GameMenuSystem.new()
	menu.name = "GameMenuSystem"
	menu.target_cam = drift_camera
	menu.start_in_title = (DisplayServer.get_name() != "headless")
	menu.reset_car_requested.connect(player_car.reset_vehicle)
	add_child(menu)

	player_car.telemetry_event.connect(_on_car_event)
	player_car.impact_occurred.connect(drift_camera.trigger_shake)


func _on_car_event(msg: String) -> void:
	if msg == "Vehicle reset to spawn":
		if connected_track != null:
			connected_track.reset_timer()
		for c in _cones:
			var rb: RigidBody3D = c["body"]
			rb.global_transform = c["spawn"]
			rb.linear_velocity = Vector3.ZERO
			rb.angular_velocity = Vector3.ZERO
			rb.sleeping = true
		for p in _resettable_props:
			var prb: RigidBody3D = p["body"]
			prb.global_transform = p["spawn"]
			prb.linear_velocity = Vector3.ZERO
			prb.angular_velocity = Vector3.ZERO
			prb.sleeping = true
		for tc in _target_cars:
			if is_instance_valid(tc):
				tc.reset_vehicle()
