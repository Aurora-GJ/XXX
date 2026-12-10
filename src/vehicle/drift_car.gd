class_name DriftCar
extends RigidBody3D

## Jolt 3D force-driven arcade drift vehicle with 4-wheel raycast suspension,
## locked 2026-12-03 drift controller, modular GLB muscle car body, smoke & skidmarks.

signal drift_started()
signal drift_ended()
signal boost_fired(tier: int)
signal whip_snapped()
signal impact_occurred(intensity: float)
signal telemetry_event(message: String)

const CAR_MODEL_PATH: String = "res://assets/models/vehicles/car_muscle_gray.glb"
const MODEL_SCALE: float = 3.85
const LAYER_TRACK: int = 1
const LAYER_WALL: int = 2
const LAYER_PROP: int = 8
const HARD_MAX_FWD_SPEED: float = 98.0
const HARD_MAX_REV_SPEED: float = 44.0
const HARD_MAX_ANGULAR_SPEED: float = 12.0
const MAX_SKID_SEGMENTS: int = 240
const SKID_LIFETIME_SEC: float = 14.0

## Part classification for car_muscle_gray.glb
const WHEEL_PART_MAP: Dictionary = {
	"part_3": 0, # FL
	"part_8": 1, # FR
	"part_1": 2, # RL
	"part_7": 3, # RR
}
const WINDOW_PARTS: Array = ["part_16", "part_17", "part_18", "part_19", "part_20", "part_21"]
const TAILLIGHT_PARTS: Array = ["part_0", "part_4", "part_5", "part_6"]
const ACCENT_ORANGE_PARTS: Array = ["part_22"] # Rear spoiler
const WHEEL_TRACK_OUTSET_M: float = 0.04
const MAX_VISUAL_STEER_RAD: float = 0.32 # ~18.3 deg: crisp counter-steer without fender clipping
const PANEL_THICKNESS_M: float = 0.024 # ~2.4cm solid sheet-metal plate thickness (eliminates paper-thin edges!)

@export var config: VehicleDriftConfig
@export var is_player_controlled: bool = true
@export var body_paint_color: Color = Color("#545B68")
@export var accent_paint_color: Color = Color("#F97316")

var input_state: VehicleInput = VehicleInput.new()
var controller: DriftController = DriftController.new()

## Telemetry & runtime state (read by HUD / TelemetryOverlay / Camera)
var speed_mps: float = 0.0
var signed_speed_mps: float = 0.0
var speed_kmh: float = 0.0
var actual_slip_deg: float = 0.0
var grounded_wheels: int = 0
var wheel_compressions: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var air_height_m: float = 0.0
var long_accel_mps2: float = 0.0
var lat_accel_mps2: float = 0.0
var is_wall_kissing: bool = false
var last_physics_usec: int = 0

var _spawn_transform: Transform3D
var _prev_vel: Vector3 = Vector3.ZERO
var _prev_horiz_vel: Vector3 = Vector3.ZERO
var _impact_detach_cooldown: float = 0.0
var _last_impact_local_pt: Vector3 = Vector3.ZERO
var _last_impact_world_pt: Vector3 = Vector3.ZERO
var _last_impact_normal: Vector3 = Vector3.UP
var _has_hard_contact: bool = false
var _spark_cooldown: float = 0.0
var _impact_sparks: GPUParticles3D
var _impact_burst_orb: MeshInstance3D
var _impact_flash: OmniLight3D
var _impact_flash_timer: float = 0.0
var _engine_smoke: GPUParticles3D
var _impact_audio: ProceduralImpactAudio
var _vehicle_audio: VehicleAudio
var _prev_wheel_comp: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _wheel_rays: Array[RayCast3D] = []
var _wheel_offsets: Array[Vector3] = [
	Vector3(-0.84, 0.42, -1.18), # FL
	Vector3(0.84, 0.42, -1.18),  # FR
	Vector3(-0.84, 0.42, 1.32),  # RL
	Vector3(0.84, 0.42, 1.32),   # RR
]
var _rest_length: float = 0.52
var _wheel_radius: float = 0.33

## Visual nodes & modular parts
var _visual_root: Node3D
var _chassis_pivot: Node3D
var _chassis_rig: ModularChassisRig
var _wheel_pivots: Array[Node3D] = []
var _wheel_spin_nodes: Array[Node3D] = []
var _brake_light_mat: StandardMaterial3D
var _exhaust_flames: Array[MeshInstance3D] = []
var _smoke_left: GPUParticles3D
var _smoke_right: GPUParticles3D
var _spawned_debris: Array[RigidBody3D] = []
var mounted_items: Array[VehicleItemBase] = []
var _visual_steer_rad: float = 0.0
var _visual_roll_rad: float = 0.0
var _visual_pitch_rad: float = 0.0
var _wheel_spin_rad: float = 0.0

## Rear skidmark ribbons (world-space realistic rubber tracks, single draw call)
var _skid_mesh_inst: MeshInstance3D
var _skid_mesh: ImmediateMesh
var _skid_mat: StandardMaterial3D
var _skid_quads: Array[Dictionary] = []
var _last_skid_l: Vector3 = Vector3.ZERO
var _last_skid_r: Vector3 = Vector3.ZERO
var _last_edge_l0: Vector3 = Vector3.ZERO
var _last_edge_l1: Vector3 = Vector3.ZERO
var _last_edge_r0: Vector3 = Vector3.ZERO
var _last_edge_r1: Vector3 = Vector3.ZERO
var _last_alpha_l: float = 0.0
var _last_alpha_r: float = 0.0
var _has_last_skid_l: bool = false
var _has_last_skid_r: bool = false
var _skid_v_accum_l: float = 0.0
var _skid_v_accum_r: float = 0.0
var _skid_fade_tick: float = 0.0
var _skid_time_sec: float = 0.0


func _ready() -> void:
	if config == null:
		config = VehicleDriftConfig.new()
		config.load_user_default()

	_spawn_transform = global_transform
	_configure_rigidbody()
	_build_collider()
	_build_wheel_rays()
	_build_modular_glb_visuals()
	_build_skidmark_renderer()
	_build_impact_sparks_and_audio()


func _configure_rigidbody() -> void:
	mass = config.car_mass_kg
	continuous_cd = true
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 8
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, -0.22, 0.0)
	linear_damp = 0.05
	angular_damp = 0.35
	collision_layer = 1 << 2 # Layer 3: vehicle
	collision_mask = (1 << 0) | (1 << 1) | (1 << 2) | (1 << 3)

	var pmat: PhysicsMaterial = PhysicsMaterial.new()
	pmat.friction = 0.01
	pmat.bounce = 0.0
	physics_material_override = pmat


func _build_collider() -> void:
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "ChassisCollider"
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(1.96, 0.68, 4.28)
	col.shape = shape
	col.position = Vector3(0.0, 0.56, 0.0)
	add_child(col)


func _build_wheel_rays() -> void:
	for i in range(4):
		var ray: RayCast3D = RayCast3D.new()
		ray.name = "WheelRay_%d" % i
		ray.position = _wheel_offsets[i]
		ray.target_position = Vector3(0.0, -(_rest_length + _wheel_radius), 0.0)
		ray.collision_mask = LAYER_TRACK
		ray.enabled = true
		add_child(ray)
		_wheel_rays.append(ray)


func _build_modular_glb_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	_chassis_pivot = Node3D.new()
	_chassis_pivot.name = "ChassisPivot"
	_visual_root.add_child(_chassis_pivot)

	# Build true tubular rollcage ChassisCore + Hardpoint sockets as parent of modular body panels
	_chassis_rig = ModularChassisRig.new()
	_chassis_rig.name = "ChassisCore"
	_chassis_pivot.add_child(_chassis_rig)

	# Stylized materials matching Hero View (gunmetal grey + racing orange + dark glass + bronze wheels)
	# CULL_DISABLED ensures detached single-sided body panels never turn invisible from the backside.
	var body_mat: StandardMaterial3D = StandardMaterial3D.new()
	body_mat.albedo_color = body_paint_color
	body_mat.roughness = 0.58
	body_mat.metallic = 0.22
	body_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var orange_mat: StandardMaterial3D = StandardMaterial3D.new()
	orange_mat.albedo_color = accent_paint_color
	orange_mat.roughness = 0.46
	orange_mat.metallic = 0.12
	orange_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var glass_mat: StandardMaterial3D = StandardMaterial3D.new()
	glass_mat.albedo_color = Color("#18202C")
	glass_mat.roughness = 0.10
	glass_mat.metallic = 0.72
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var wheel_mat: StandardMaterial3D = StandardMaterial3D.new()
	wheel_mat.albedo_color = Color("#7A6343")
	wheel_mat.roughness = 0.48
	wheel_mat.metallic = 0.55
	wheel_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_brake_light_mat = StandardMaterial3D.new()
	_brake_light_mat.albedo_color = Color("#FF2A2A")
	_brake_light_mat.emission_enabled = true
	_brake_light_mat.emission = Color("#FF2A2A")
	_brake_light_mat.emission_energy_multiplier = 1.1
	_brake_light_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Prepare 4 wheel steer/suspension pivots + inner spin nodes
	for i in range(4):
		var pivot: Node3D = Node3D.new()
		pivot.name = "WheelPivot_%d" % i
		pivot.position = _wheel_offsets[i] + Vector3(0.0, -0.10, 0.0)
		_visual_root.add_child(pivot)
		_wheel_pivots.append(pivot)

		var spin_node: Node3D = Node3D.new()
		spin_node.name = "WheelSpin_%d" % i
		pivot.add_child(spin_node)
		_wheel_spin_nodes.append(spin_node)

	# Load modular GLB and mount chassis + re-pivoted wheels
	var packed: PackedScene = load(CAR_MODEL_PATH) as PackedScene
	if packed != null:
		var raw_scene: Node = packed.instantiate()
		var body_holder: Node3D = Node3D.new()
		body_holder.name = "ModularBodyHolder"
		body_holder.scale = Vector3.ONE * MODEL_SCALE
		body_holder.rotation.y = PI # GLB front is +Z, Godot forward is -Z
		_chassis_pivot.add_child(body_holder)

		var meshes: Array[MeshInstance3D] = []
		_collect_meshes(raw_scene, meshes)

		for mi in meshes:
			var pname: String = mi.name
			var dup: MeshInstance3D = MeshInstance3D.new()
			dup.name = pname
			# Solidify thin exterior body panels into 2.4cm thick steel plates; keep wheels/lights flat-shaded
			if ModularChassisRig.PART_TO_SOCKET.has(pname) and not WINDOW_PARTS.has(pname):
				dup.mesh = _make_solidified_flat_mesh(mi.mesh, PANEL_THICKNESS_M / MODEL_SCALE)
			else:
				dup.mesh = _make_flat_shaded_mesh(mi.mesh)

			if WHEEL_PART_MAP.has(pname):
				var w_idx: int = int(WHEEL_PART_MAP[pname])
				var aabb: AABB = mi.mesh.get_aabb()
				var center_raw: Vector3 = aabb.position + aabb.size * 0.5
				# World-aligned center in VisualRoot space (rotated 180 deg Y and scaled)
				var center_car: Vector3 = Vector3(-center_raw.x, center_raw.y, -center_raw.z) * MODEL_SCALE
				# Slight outward track stance to maximize wheel-well steering clearance
				var outset_x: float = signf(center_car.x) * WHEEL_TRACK_OUTSET_M
				center_car.x += outset_x
				_wheel_offsets[w_idx] = Vector3(center_car.x, center_car.y + 0.12, center_car.z)
				_wheel_rays[w_idx].position = _wheel_offsets[w_idx]
				_wheel_pivots[w_idx].position = center_car

				dup.material_override = wheel_mat
				dup.scale = Vector3.ONE * MODEL_SCALE
				dup.rotation.y = PI
				# Offset mesh so its geometric center sits exactly at spin_node origin (zero wobble!)
				dup.position = Vector3(-center_car.x + outset_x, -center_car.y, -center_car.z)
				_wheel_spin_nodes[w_idx].add_child(dup)
			else:
				if WINDOW_PARTS.has(pname):
					dup.material_override = glass_mat
				elif TAILLIGHT_PARTS.has(pname):
					dup.material_override = _brake_light_mat
				elif ACCENT_ORANGE_PARTS.has(pname):
					dup.material_override = orange_mat
				else:
					dup.material_override = body_mat
				_chassis_rig.mount_body_part(pname, dup, body_holder)

		raw_scene.free()
	else:
		push_error("Failed to load car GLB at: " + CAR_MODEL_PATH)

	# Warm orange underglow matching Hero View
	var underglow: OmniLight3D = OmniLight3D.new()
	underglow.name = "OrangeUnderglow"
	underglow.light_color = Color("#FF6B1A")
	underglow.light_energy = 1.6
	underglow.omni_range = 3.8
	underglow.position = Vector3(0.0, 0.22, 0.0)
	_chassis_pivot.add_child(underglow)

	# Dual exhaust boost flames
	var flame_mat: StandardMaterial3D = StandardMaterial3D.new()
	flame_mat.albedo_color = Color("#FFB703")
	flame_mat.emission_enabled = true
	flame_mat.emission = Color("#FB8500")
	flame_mat.emission_energy_multiplier = 4.5
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.albedo_color.a = 0.85
	for side in [-0.46, 0.46]:
		var cone: MeshInstance3D = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.11
		cm.height = 0.78
		cone.mesh = cm
		cone.material_override = flame_mat
		cone.position = Vector3(side, 0.34, 2.38)
		cone.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		cone.visible = false
		_chassis_pivot.add_child(cone)
		_exhaust_flames.append(cone)

	# Rear tire smoke particles
	_smoke_left = _create_smoke_emitter(Vector3(-0.84, 0.16, 1.48))
	_smoke_right = _create_smoke_emitter(Vector3(0.84, 0.16, 1.48))
	_visual_root.add_child(_smoke_left)
	_visual_root.add_child(_smoke_right)


func _build_impact_sparks_and_audio() -> void:
	_impact_audio = ProceduralImpactAudio.new()
	_impact_audio.name = "ImpactAudio"
	add_child(_impact_audio)

	_vehicle_audio = VehicleAudio.new()
	_vehicle_audio.name = "VehicleAudio"
	add_child(_vehicle_audio)

	# Velocity-aligned glowing spark streaks + gradient fade (white-hot -> gold -> orange -> fade)
	_impact_sparks = GPUParticles3D.new()
	_impact_sparks.name = "ImpactSparks"
	_impact_sparks.top_level = true
	_impact_sparks.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_impact_sparks.one_shot = true
	_impact_sparks.explosiveness = 0.96
	_impact_sparks.amount = 64
	_impact_sparks.lifetime = 0.55
	_impact_sparks.emitting = false

	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.direction = Vector3(0.0, 0.65, 0.0)
	pm.spread = 58.0
	pm.initial_velocity_min = 10.0
	pm.initial_velocity_max = 26.0
	pm.gravity = Vector3(0.0, -28.0, 0.0)
	pm.damping_min = 1.5
	pm.damping_max = 3.0
	pm.scale_min = 0.7
	pm.scale_max = 1.6

	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(1.0, 1.0, 0.92, 1.0))
	grad.add_point(0.35, Color(1.0, 0.80, 0.18, 1.0))
	grad.add_point(0.75, Color(1.0, 0.36, 0.04, 0.85))
	grad.set_color(grad.get_point_count() - 1, Color(0.8, 0.12, 0.0, 0.0))
	var grad_tex: GradientTexture1D = GradientTexture1D.new()
	grad_tex.gradient = grad
	pm.color_ramp = grad_tex
	_impact_sparks.process_material = pm

	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.085, 0.72, 0.085) # Bold, clearly visible golden spark streaks!
	var smat: StandardMaterial3D = StandardMaterial3D.new()
	smat.vertex_color_use_as_albedo = true
	smat.albedo_color = Color("#FFFFFF")
	smat.emission_enabled = true
	smat.emission = Color("#FFB703")
	smat.emission_energy_multiplier = 9.0
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.material = smat
	_impact_sparks.draw_pass_1 = bm
	add_child(_impact_sparks)

	# Instantaneous glowing spark core flash orb at exact contact point
	_impact_burst_orb = MeshInstance3D.new()
	_impact_burst_orb.name = "ImpactSparkOrb"
	_impact_burst_orb.top_level = true
	_impact_burst_orb.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var orb_mesh: SphereMesh = SphereMesh.new()
	orb_mesh.radius = 0.55
	orb_mesh.height = 1.10
	orb_mesh.radial_segments = 10
	orb_mesh.rings = 6
	var orb_mat: StandardMaterial3D = StandardMaterial3D.new()
	orb_mat.albedo_color = Color(1.0, 0.92, 0.55, 0.90)
	orb_mat.emission_enabled = true
	orb_mat.emission = Color("#FFD166")
	orb_mat.emission_energy_multiplier = 8.0
	orb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_impact_burst_orb.mesh = orb_mesh
	_impact_burst_orb.material_override = orb_mat
	_impact_burst_orb.visible = false
	add_child(_impact_burst_orb)

	# Instantaneous impact flash light for punchy hit feedback
	_impact_flash = OmniLight3D.new()
	_impact_flash.name = "ImpactFlashLight"
	_impact_flash.top_level = true
	_impact_flash.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_impact_flash.light_color = Color("#FFE08A")
	_impact_flash.light_energy = 0.0
	_impact_flash.omni_range = 10.0
	add_child(_impact_flash)

	# Damaged engine bay smoke emitter (light, wispy, semi-transparent so it never blocks driving view)
	_engine_smoke = GPUParticles3D.new()
	_engine_smoke.name = "EngineDamageSmoke"
	_engine_smoke.position = Vector3(0.0, 0.78, -1.16)
	_engine_smoke.amount = 26
	_engine_smoke.lifetime = 0.95
	_engine_smoke.emitting = false
	_engine_smoke.local_coords = false

	var epm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	epm.direction = Vector3(0.15, 1.0, 0.45)
	epm.spread = 18.0
	epm.initial_velocity_min = 1.2
	epm.initial_velocity_max = 2.6
	epm.gravity = Vector3(0.0, 1.4, 0.0)
	epm.damping_min = 0.9
	epm.damping_max = 1.6
	epm.scale_min = 0.40
	epm.scale_max = 0.85

	var esc: Curve = Curve.new()
	esc.add_point(Vector2(0.0, 0.30))
	esc.add_point(Vector2(0.50, 0.75))
	esc.add_point(Vector2(1.0, 1.05))
	var esc_tex: CurveTexture = CurveTexture.new()
	esc_tex.curve = esc
	epm.scale_curve = esc_tex

	var egrad: Gradient = Gradient.new()
	egrad.set_color(0, Color(0.55, 0.57, 0.62, 0.36))
	egrad.add_point(0.55, Color(0.65, 0.68, 0.72, 0.18))
	egrad.set_color(egrad.get_point_count() - 1, Color(0.75, 0.78, 0.82, 0.0))
	var egrad_tex: GradientTexture1D = GradientTexture1D.new()
	egrad_tex.gradient = egrad
	epm.color_ramp = egrad_tex
	_engine_smoke.process_material = epm

	var esm: SphereMesh = SphereMesh.new()
	esm.radius = 0.15
	esm.height = 0.30
	esm.radial_segments = 8
	esm.rings = 4
	var emat: StandardMaterial3D = StandardMaterial3D.new()
	emat.vertex_color_use_as_albedo = true
	emat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	emat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	emat.roughness = 1.0
	emat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	emat.distance_fade_min_distance = 2.0
	emat.distance_fade_max_distance = 4.5
	esm.material = emat
	_engine_smoke.draw_pass_1 = esm
	_visual_root.add_child(_engine_smoke)


func _emit_impact_sparks(world_pos: Vector3, normal_dir: Vector3, strength: float) -> void:
	if _impact_sparks == null:
		return
	_impact_sparks.global_position = world_pos
	var pm: ParticleProcessMaterial = _impact_sparks.process_material as ParticleProcessMaterial
	if pm != null:
		var dir: Vector3 = (normal_dir + Vector3(0.0, 0.5, 0.0)).normalized()
		pm.direction = dir
		pm.initial_velocity_min = lerpf(10.0, 18.0, strength)
		pm.initial_velocity_max = lerpf(20.0, 38.0, strength)
	_impact_sparks.amount = int(lerpf(42.0, 96.0, strength))
	_impact_sparks.restart()
	_impact_sparks.emitting = true

	if _impact_burst_orb != null:
		_impact_burst_orb.global_position = world_pos + normal_dir * 0.2
		_impact_burst_orb.scale = Vector3.ONE * lerpf(0.75, 1.65, strength)
		_impact_burst_orb.visible = true

	if _impact_flash != null:
		_impact_flash.global_position = world_pos + normal_dir * 0.35
		_impact_flash.light_energy = lerpf(4.0, 10.0, strength)
		_impact_flash_timer = 0.12


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, out)


func _make_solidified_flat_mesh(src_mesh: Mesh, thickness_local: float) -> ArrayMesh:
	## Procedural Solidify modifier: extrudes single-sided sheet panels inward by thickness_local
	## and bridges all open boundary edges with crisp flat-shaded side rims (real steel plate feel!).
	if src_mesh == null:
		return ArrayMesh.new()
	var out_mesh: ArrayMesh = ArrayMesh.new()
	for surf_idx in range(src_mesh.get_surface_count()):
		var arrays: Array = src_mesh.surface_get_arrays(surf_idx)
		var src_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if src_verts.is_empty():
			continue
		var src_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var src_uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()

		var has_indices: bool = not indices.is_empty()
		var has_uvs: bool = not src_uvs.is_empty()
		var has_normals: bool = not src_normals.is_empty()
		var tri_count: int = (indices.size() if has_indices else src_verts.size()) / 3

		# 1. Accumulate smooth vertex normals by quantized position so inner shell stays 100% stitched
		var pos_normals: Dictionary = {} ## Vector3i -> Vector3
		var edge_counts: Dictionary = {} ## String -> {a: Vector3, b: Vector3, ua: Vector2, ub: Vector2, count: int}
		var tri_verts: Array[Vector3] = []
		var tri_uvs: Array[Vector2] = []
		var tri_fns: Array[Vector3] = []
		tri_verts.resize(tri_count * 3)
		tri_uvs.resize(tri_count * 3)
		tri_fns.resize(tri_count)

		for t in range(tri_count):
			var i0: int = indices[t * 3] if has_indices else t * 3
			var i1: int = indices[t * 3 + 1] if has_indices else t * 3 + 1
			var i2: int = indices[t * 3 + 2] if has_indices else t * 3 + 2
			var v0: Vector3 = src_verts[i0]
			var v1: Vector3 = src_verts[i1]
			var v2: Vector3 = src_verts[i2]

			var fn: Vector3 = (v2 - v0).cross(v1 - v0)
			fn = fn.normalized() if fn.length_squared() > 1e-10 else Vector3.UP
			if has_normals:
				var avg_old: Vector3 = src_normals[i0] + src_normals[i1] + src_normals[i2]
				if avg_old.length_squared() > 1e-8 and fn.dot(avg_old) < 0.0:
					fn = -fn

			var o: int = t * 3
			tri_verts[o] = v0
			tri_verts[o + 1] = v1
			tri_verts[o + 2] = v2
			tri_uvs[o] = src_uvs[i0] if has_uvs else Vector2.ZERO
			tri_uvs[o + 1] = src_uvs[i1] if has_uvs else Vector2.ZERO
			tri_uvs[o + 2] = src_uvs[i2] if has_uvs else Vector2.ZERO
			tri_fns[t] = fn

			for v in [v0, v1, v2]:
				var q: Vector3i = Vector3i(roundi(v.x * 2000.0), roundi(v.y * 2000.0), roundi(v.z * 2000.0))
				pos_normals[q] = (pos_normals.get(q, Vector3.ZERO) as Vector3) + fn

			# Track directed edges to find open outer boundary rim
			var vs: Array[Vector3] = [v0, v1, v2]
			var us: Array[Vector2] = [tri_uvs[o], tri_uvs[o + 1], tri_uvs[o + 2]]
			for e in range(3):
				var va: Vector3 = vs[e]
				var vb: Vector3 = vs[(e + 1) % 3]
				var qa: Vector3i = Vector3i(roundi(va.x * 2000.0), roundi(va.y * 2000.0), roundi(va.z * 2000.0))
				var qb: Vector3i = Vector3i(roundi(vb.x * 2000.0), roundi(vb.y * 2000.0), roundi(vb.z * 2000.0))
				var ek: String = ("%d,%d,%d|%d,%d,%d" % [qa.x, qa.y, qa.z, qb.x, qb.y, qb.z]) if (qa < qb) else ("%d,%d,%d|%d,%d,%d" % [qb.x, qb.y, qb.z, qa.x, qa.y, qa.z])
				if edge_counts.has(ek):
					edge_counts[ek]["count"] = int(edge_counts[ek]["count"]) + 1
				else:
					edge_counts[ek] = {"a": va, "b": vb, "ua": us[e], "ub": us[(e + 1) % 3], "count": 1}

		for q in pos_normals.keys():
			var n_sum: Vector3 = pos_normals[q]
			pos_normals[q] = n_sum.normalized() if n_sum.length_squared() > 1e-8 else Vector3.UP

		var out_verts: PackedVector3Array = PackedVector3Array()
		var out_normals: PackedVector3Array = PackedVector3Array()
		var out_uvs: PackedVector2Array = PackedVector2Array()

		# 2. Emit outer + inner faces
		for t in range(tri_count):
			var o: int = t * 3
			var v0: Vector3 = tri_verts[o]
			var v1: Vector3 = tri_verts[o + 1]
			var v2: Vector3 = tri_verts[o + 2]
			var fn: Vector3 = tri_fns[t]
			var u0: Vector2 = tri_uvs[o]
			var u1: Vector2 = tri_uvs[o + 1]
			var u2: Vector2 = tri_uvs[o + 2]

			# Outer triangle
			out_verts.append_array([v0, v1, v2])
			out_normals.append_array([fn, fn, fn])
			if has_uvs:
				out_uvs.append_array([u0, u1, u2])

			# Inner offset triangle (reversed winding)
			var n0: Vector3 = pos_normals[Vector3i(roundi(v0.x * 2000.0), roundi(v0.y * 2000.0), roundi(v0.z * 2000.0))]
			var n1: Vector3 = pos_normals[Vector3i(roundi(v1.x * 2000.0), roundi(v1.y * 2000.0), roundi(v1.z * 2000.0))]
			var n2: Vector3 = pos_normals[Vector3i(roundi(v2.x * 2000.0), roundi(v2.y * 2000.0), roundi(v2.z * 2000.0))]
			var iv0: Vector3 = v0 - n0 * thickness_local
			var iv1: Vector3 = v1 - n1 * thickness_local
			var iv2: Vector3 = v2 - n2 * thickness_local
			out_verts.append_array([iv0, iv2, iv1])
			out_normals.append_array([-fn, -fn, -fn])
			if has_uvs:
				out_uvs.append_array([u0, u2, u1])

		# 3. Bridge open boundary edges with crisp solid rim quads
		for ek in edge_counts.keys():
			var ed: Dictionary = edge_counts[ek]
			if int(ed["count"]) != 1:
				continue
			var va: Vector3 = ed["a"]
			var vb: Vector3 = ed["b"]
			var na: Vector3 = pos_normals[Vector3i(roundi(va.x * 2000.0), roundi(va.y * 2000.0), roundi(va.z * 2000.0))]
			var nb: Vector3 = pos_normals[Vector3i(roundi(vb.x * 2000.0), roundi(vb.y * 2000.0), roundi(vb.z * 2000.0))]
			var iva: Vector3 = va - na * thickness_local
			var ivb: Vector3 = vb - nb * thickness_local
			var rim_n: Vector3 = (vb - va).cross(iva - va)
			rim_n = rim_n.normalized() if rim_n.length_squared() > 1e-10 else Vector3.UP
			out_verts.append_array([va, vb, ivb, va, ivb, iva])
			out_normals.append_array([rim_n, rim_n, rim_n, rim_n, rim_n, rim_n])
			if has_uvs:
				var ua: Vector2 = ed["ua"]
				var ub: Vector2 = ed["ub"]
				out_uvs.append_array([ua, ub, ub, ua, ub, ua])

		var out_arrays: Array = []
		out_arrays.resize(Mesh.ARRAY_MAX)
		out_arrays[Mesh.ARRAY_VERTEX] = out_verts
		out_arrays[Mesh.ARRAY_NORMAL] = out_normals
		if has_uvs:
			out_arrays[Mesh.ARRAY_TEX_UV] = out_uvs
		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)
	return out_mesh


func _make_flat_shaded_mesh(src_mesh: Mesh) -> ArrayMesh:
	if src_mesh == null:
		return ArrayMesh.new()
	var out_mesh: ArrayMesh = ArrayMesh.new()
	for surf_idx in range(src_mesh.get_surface_count()):
		var arrays: Array = src_mesh.surface_get_arrays(surf_idx)
		var src_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if src_verts.is_empty():
			continue
		var src_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var src_uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()

		var has_indices: bool = not indices.is_empty()
		var has_uvs: bool = not src_uvs.is_empty()
		var has_normals: bool = not src_normals.is_empty()
		var tri_count: int = (indices.size() if has_indices else src_verts.size()) / 3

		var out_verts: PackedVector3Array = PackedVector3Array()
		var out_normals: PackedVector3Array = PackedVector3Array()
		var out_uvs: PackedVector2Array = PackedVector2Array()
		out_verts.resize(tri_count * 3)
		out_normals.resize(tri_count * 3)
		if has_uvs:
			out_uvs.resize(tri_count * 3)

		for t in range(tri_count):
			var i0: int = indices[t * 3] if has_indices else t * 3
			var i1: int = indices[t * 3 + 1] if has_indices else t * 3 + 1
			var i2: int = indices[t * 3 + 2] if has_indices else t * 3 + 2

			var v0: Vector3 = src_verts[i0]
			var v1: Vector3 = src_verts[i1]
			var v2: Vector3 = src_verts[i2]

			# True geometric face normal (zero cross-face smoothing!)
			var face_n: Vector3 = (v2 - v0).cross(v1 - v0)
			if face_n.length_squared() > 1e-10:
				face_n = face_n.normalized()
			else:
				face_n = Vector3.UP

			if has_normals:
				var avg_old: Vector3 = src_normals[i0] + src_normals[i1] + src_normals[i2]
				if avg_old.length_squared() > 1e-8 and face_n.dot(avg_old) < 0.0:
					face_n = -face_n

			var o: int = t * 3
			out_verts[o] = v0
			out_verts[o + 1] = v1
			out_verts[o + 2] = v2
			out_normals[o] = face_n
			out_normals[o + 1] = face_n
			out_normals[o + 2] = face_n
			if has_uvs:
				out_uvs[o] = src_uvs[i0]
				out_uvs[o + 1] = src_uvs[i1]
				out_uvs[o + 2] = src_uvs[i2]

		var out_arrays: Array = []
		out_arrays.resize(Mesh.ARRAY_MAX)
		out_arrays[Mesh.ARRAY_VERTEX] = out_verts
		out_arrays[Mesh.ARRAY_NORMAL] = out_normals
		if has_uvs:
			out_arrays[Mesh.ARRAY_TEX_UV] = out_uvs
		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)
	return out_mesh


func detach_random_part(impulse_strength: float = 10.0) -> void:
	var intact_sockets: Array[String] = _chassis_rig.get_intact_socket_names()
	if intact_sockets.is_empty():
		return
	var chosen_socket: String = intact_sockets[randi() % intact_sockets.size()]
	detach_socket(chosen_socket, impulse_strength, Vector3.ZERO)


func detach_socket(chosen_socket: String, impulse_strength: float = 10.0, impact_normal_world: Vector3 = Vector3.ZERO) -> void:
	if chosen_socket.is_empty():
		return
	var parts: Array = _chassis_rig.get_parts_in_socket(chosen_socket)
	var detached_any: bool = false
	for p in parts:
		if not (p is MeshInstance3D):
			continue
		var chosen: MeshInstance3D = p as MeshInstance3D
		if not chosen.visible:
			continue
		chosen.visible = false
		detached_any = true

		var aabb: AABB = chosen.mesh.get_aabb()
		var center_local: Vector3 = aabb.position + aabb.size * 0.5
		var world_center: Vector3 = chosen.global_transform * center_local
		var world_basis: Basis = chosen.global_transform.basis.orthonormalized()

		var debris: RigidBody3D = RigidBody3D.new()
		debris.mass = 2.0
		debris.linear_damp = 0.6
		debris.angular_damp = 0.8
		debris.collision_layer = LAYER_PROP
		debris.collision_mask = LAYER_TRACK | LAYER_WALL | (1 << 2) | LAYER_PROP
		var d_pmat: PhysicsMaterial = PhysicsMaterial.new()
		d_pmat.friction = 0.35
		d_pmat.bounce = 0.25
		debris.physics_material_override = d_pmat
		debris.global_transform = Transform3D(world_basis, world_center)
		get_parent().add_child(debris)

		var col: CollisionShape3D = CollisionShape3D.new()
		var sh: BoxShape3D = BoxShape3D.new()
		sh.size = (aabb.size * MODEL_SCALE).clamp(Vector3(0.12, 0.08, 0.12), Vector3(2.2, 1.0, 2.2))
		col.shape = sh
		debris.add_child(col)

		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = chosen.mesh
		mi.material_override = chosen.material_override
		mi.scale = Vector3.ONE * MODEL_SCALE
		mi.position = -center_local * MODEL_SCALE
		debris.add_child(mi)

		var fling_dir: Vector3 = impact_normal_world * 4.5 if impact_normal_world.length_squared() > 0.1 else Vector3.ZERO
		var jitter: Vector3 = Vector3(randf_range(-3.0, 3.0), randf_range(3.5, 6.5), randf_range(-3.0, 3.0))
		debris.linear_velocity = linear_velocity * 0.65 + (fling_dir + jitter) * clampf(impulse_strength / 10.0, 0.7, 2.0)
		debris.angular_velocity = Vector3(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0), randf_range(-8.0, 8.0))
		_spawned_debris.append(debris)
		# Cap live detached debris count to keep physics & draw calls fast in chaotic matches
		while _spawned_debris.size() > 24:
			var oldest: RigidBody3D = _spawned_debris.pop_front()
			if is_instance_valid(oldest):
				oldest.queue_free()
	if detached_any:
		if _impact_audio != null:
			_impact_audio.play_part_detach()
		telemetry_event.emit("Impact detached: %s" % chosen_socket)


func restore_all_parts() -> void:
	if _chassis_rig != null:
		_chassis_rig.restore_all_sockets()
	for d in _spawned_debris:
		if is_instance_valid(d):
			d.queue_free()
	_spawned_debris.clear()


func _create_smoke_emitter(pos: Vector3) -> GPUParticles3D:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.position = pos
	p.amount = 88
	p.lifetime = 0.95
	p.emitting = false
	p.local_coords = false

	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.direction = Vector3(0.0, 0.55, 1.0)
	pm.spread = 34.0
	pm.initial_velocity_min = 1.6
	pm.initial_velocity_max = 4.6
	pm.gravity = Vector3(0.0, 1.6, 0.0)
	pm.damping_min = 1.2
	pm.damping_max = 2.4
	pm.scale_min = 0.55
	pm.scale_max = 1.35

	# Volumetric puff expansion curve (starts tight at tire, billows out)
	var sc: Curve = Curve.new()
	sc.add_point(Vector2(0.0, 0.35))
	sc.add_point(Vector2(0.35, 1.15))
	sc.add_point(Vector2(1.0, 2.05))
	var sc_tex: CurveTexture = CurveTexture.new()
	sc_tex.curve = sc
	pm.scale_curve = sc_tex

	# Bright sunlit white smoke -> smooth fade-out
	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(0.98, 0.99, 1.0, 0.78))
	grad.add_point(0.55, Color(0.92, 0.94, 0.97, 0.42))
	grad.set_color(grad.get_point_count() - 1, Color(0.88, 0.90, 0.94, 0.0))
	var grad_tex: GradientTexture1D = GradientTexture1D.new()
	grad_tex.gradient = grad
	pm.color_ramp = grad_tex
	p.process_material = pm

	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.38
	sm.height = 0.76
	sm.radial_segments = 8
	sm.rings = 5
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 1.0
	mat.proximity_fade_enabled = true
	mat.proximity_fade_distance = 1.6
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 2.4
	mat.distance_fade_max_distance = 6.2
	sm.material = mat
	p.draw_pass_1 = sm
	return p


func _build_skidmark_renderer() -> void:
	_skid_mesh = ImmediateMesh.new()
	_skid_mat = StandardMaterial3D.new()
	_skid_mat.albedo_texture = _create_rubber_tread_texture()
	_skid_mat.vertex_color_use_as_albedo = true
	_skid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_skid_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_skid_mat.roughness = 0.96
	_skid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_skid_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	_skid_mesh_inst = MeshInstance3D.new()
	_skid_mesh_inst.name = "SkidmarkRibbons"
	_skid_mesh_inst.mesh = _skid_mesh
	_skid_mesh_inst.material_override = _skid_mat
	_skid_mesh_inst.top_level = true
	_skid_mesh_inst.extra_cull_margin = 16384.0
	_skid_mesh_inst.ignore_occlusion_culling = true
	_skid_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skid_mesh_inst.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_skid_mesh_inst)


func _create_rubber_tread_texture() -> ImageTexture:
	# Procedural 64x64 realistic burnt-rubber tread texture with feathered edges & longitudinal grooves
	var img: Image = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for x in range(64):
		var u: float = float(x) / 63.0
		var edge_dist: float = minf(u, 1.0 - u)
		var edge_alpha: float = clampf(edge_dist / 0.18, 0.0, 1.0)
		edge_alpha = edge_alpha * edge_alpha * (3.0 - 2.0 * edge_alpha)
		# 4 subtle longitudinal tire tread channels
		var groove: float = 1.0
		if absf(u - 0.24) < 0.04 or absf(u - 0.42) < 0.035 or absf(u - 0.58) < 0.035 or absf(u - 0.76) < 0.04:
			groove = 0.42
		for y in range(64):
			var v: float = float(y) / 63.0
			# Subtle diagonal sipes & rubber grain variation
			var grain: float = 0.86 + 0.14 * sin(float(x) * 1.9 + float(y) * 0.75) * cos(float(y) * 1.3 - float(x) * 0.4)
			var sipe: float = 0.88 if fmod(v * 6.0 + absf(u - 0.5) * 1.4, 1.0) < 0.18 else 1.0
			var a: float = clampf(edge_alpha * groove * grain * sipe, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)


func _unhandled_input(event: InputEvent) -> void:
	if not is_player_controlled:
		return
	if event.is_action_pressed("drift"):
		input_state.drift_toggle_pressed = true
	elif event.is_action_pressed("manual_boost"):
		input_state.manual_boost_pressed = true
	elif event.is_action_pressed("reset_car"):
		input_state.reset_pressed = true
	elif event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_K:
			detach_random_part(12.0)


func _poll_player_input() -> void:
	input_state.throttle = Input.get_action_strength("move_forward")
	input_state.reverse = Input.get_action_strength("move_backward")
	input_state.steer = Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	input_state.drift_held = Input.is_action_pressed("drift")


func mount_item(item: VehicleItemBase, cam: DriftCamera = null) -> bool:
	if item == null or _chassis_rig == null:
		return false
	if not _chassis_rig.sockets.has(item.mount_socket):
		return false
	item.owner_car = self
	item.target_cam = cam
	if config != null and config.saved_item_configs.has(item.item_id):
		var saved: Variant = config.saved_item_configs[item.item_id]
		if saved is Dictionary:
			item.apply_tweak_dict(saved)
	var socket: Marker3D = _chassis_rig.sockets[item.mount_socket]
	socket.add_child(item)
	mounted_items.append(item)
	return true


func get_primary_item() -> VehicleItemBase:
	if mounted_items.is_empty():
		return null
	return mounted_items[0]


func get_active_aim_profile() -> Dictionary:
	for item in mounted_items:
		if item != null and item.is_equipped:
			var prof: Dictionary = item.get_aim_profile()
			if bool(prof.get("uses_aim_mode", false)):
				return prof
	return {
		"uses_aim_mode": false,
		"max_range_m": 65.0,
		"aim_fov": 58.0,
		"cam_dist": 15.0,
		"cam_height": 4.2,
		"sensitivity": 0.22,
		"show_range_ring": false,
		"show_ground_reticle": false,
	}


func reset_vehicle() -> void:
	global_transform = _spawn_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	controller.reset()
	restore_all_parts()
	for item in mounted_items:
		if item != null:
			item.on_vehicle_reset()
	_prev_vel = Vector3.ZERO
	_has_last_skid_l = false
	_has_last_skid_r = false
	_skid_quads.clear()
	_rebuild_skid_mesh()
	telemetry_event.emit("Vehicle reset to spawn")


func apply_cannon_recoil(fire_dir_world: Vector3, impulse_mps: float, torque_mult: float, slip_nudge_max_deg: float = 11.5) -> void:
	## Heavy cannon recoil integrated with drift physics:
	## - Never breaks an active drift; plants tires downward so suspension visibly squats.
	## - Gives a crisp directional push (firing backward while drifting boosts speed;
	##   firing sideways sculpts/nudges the drift slip angle so cannon + drift synergize!).
	var recoil_horiz: Vector3 = Vector3(-fire_dir_world.x, 0.0, -fire_dir_world.z)
	if recoil_horiz.length_squared() > 0.001:
		recoil_horiz = recoil_horiz.normalized()
	else:
		recoil_horiz = global_basis.z

	var fwd: Vector3 = -global_basis.z
	var right: Vector3 = global_basis.x
	var pitch_axis: Vector3 = fire_dir_world.cross(Vector3.UP).normalized()

	if controller.is_drifting():
		# Protect drift state from ever breaking on recoil
		controller.end_hold_timer = 0.0
		controller.post_counter_grace_timer = maxf(controller.post_counter_grace_timer, 0.35)

		var recoil_fwd: float = recoil_horiz.dot(fwd)
		var recoil_right: float = recoil_horiz.dot(right)

		# Tangible directional push (prevent forward fire from dropping speed below drift floor)
		var push_vec: Vector3 = recoil_horiz * impulse_mps
		var next_horiz: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z) + push_vec
		var min_drift_spd: float = maxf(config.min_drift_speed + 4.5, 13.0)
		if next_horiz.length() < min_drift_spd and speed_mps >= min_drift_spd:
			next_horiz = next_horiz.normalized() * min_drift_spd if next_horiz.length_squared() > 0.1 else fwd * min_drift_spd
		linear_velocity.x = next_horiz.x
		linear_velocity.z = next_horiz.z
		# Downward suspension-squat kick (keeps tires glued to asphalt!)
		linear_velocity.y = minf(linear_velocity.y, -1.5)

		# Lateral recoil sculpts & nudges drift slip angle (driven by item stat, buff-ready!)
		var slip_nudge_deg: float = clampf(-recoil_right * slip_nudge_max_deg, -slip_nudge_max_deg, slip_nudge_max_deg)
		var max_slip: float = config.max_slip_angle_deg
		var next_beta: float = clampf(controller.signed_beta_deg + slip_nudge_deg, -max_slip, max_slip)
		# Keep drift direction consistent unless player intentionally counter-steers across zero
		if controller.drift_direction != 0 and signf(next_beta) != float(controller.drift_direction):
			next_beta = float(controller.drift_direction) * 6.0
		controller.signed_beta_deg = next_beta
		angular_velocity.y += clampf(recoil_right * 0.95, -1.1, 1.1)

		# Grounded suspension squat torque (slightly gentler roll so tires stay planted)
		if pitch_axis.length_squared() > 0.01:
			apply_torque_impulse(-pitch_axis * mass * torque_mult * 0.78)
		# Extra visual body roll/pitch impulse for unmistakable tactile feel
		_visual_pitch_rad = clampf(_visual_pitch_rad + recoil_fwd * 0.06, -0.09, 0.09)
		_visual_roll_rad = clampf(_visual_roll_rad + recoil_right * 0.07, -0.14, 0.14)
	else:
		# Grip / stationary: full heavy physical kickback + suspension squat
		var recoil_vec: Vector3 = (recoil_horiz + Vector3(0.0, -0.24, 0.0)).normalized()
		apply_central_impulse(recoil_vec * impulse_mps * mass)
		if pitch_axis.length_squared() > 0.01:
			apply_torque_impulse(-pitch_axis * mass * torque_mult)


func apply_equip_weight_drop(down_mps: float = 4.8) -> void:
	## Heavy weight slam when mounting the giant cannon onto the roof rollcage:
	## compresses all 4 suspension springs visibly and rebounds!
	apply_central_impulse(Vector3.DOWN * mass * down_mps)
	apply_torque_impulse(global_basis.x * mass * 1.9)
	_visual_pitch_rad = clampf(_visual_pitch_rad - 0.055, -0.09, 0.09)


func apply_blast_damage(blast_center_world: Vector3, blast_radius: float, blast_damage: float) -> void:
	## Directional explosion denting & modular part detachment for multi-car combat/testing!
	if _chassis_rig == null or blast_radius <= 0.1:
		return
	var diff: Vector3 = global_position - blast_center_world
	var dist: float = diff.length()
	if dist >= blast_radius:
		return
	var falloff: float = clampf(1.0 - dist / blast_radius, 0.15, 1.0)
	var eff_dmg: float = blast_damage * falloff
	var local_blast: Vector3 = to_local(blast_center_world)
	var hull_pt: Vector3 = Vector3(
		clampf(local_blast.x, -0.95, 0.95),
		clampf(local_blast.y, 0.25, 1.15),
		clampf(local_blast.z, -2.05, 2.05)
	)
	var out_normal: Vector3 = diff.normalized() if dist > 0.05 else Vector3.UP
	var impact_world_pt: Vector3 = to_global(hull_pt)
	var equiv_dv: float = clampf(eff_dmg * 0.30, 8.0, 32.0)
	var broken: Array[String] = _chassis_rig.apply_impact_damage(impact_world_pt, out_normal, equiv_dv, hull_pt)
	for sname in broken:
		detach_socket(sname, clampf(eff_dmg * 0.22, 10.0, 26.0), out_normal)
	if eff_dmg >= 18.0 and _impact_sparks != null:
		_impact_sparks.global_position = to_global(hull_pt)
		_impact_sparks.restart()
		_impact_sparks.emitting = true


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_has_hard_contact = false
	var count: int = state.get_contact_count()
	for i in range(count):
		var obj: Object = state.get_contact_collider_object(i)
		if obj is CollisionObject3D:
			var col_obj: CollisionObject3D = obj as CollisionObject3D
			# Only walls (layer 2) and other vehicles (layer 3) trigger sparks & part detachment
			if (col_obj.collision_layer & (LAYER_WALL | (1 << 2))) != 0:
				_has_hard_contact = true
				_last_impact_world_pt = state.get_contact_collider_position(i)
				_last_impact_local_pt = to_local(_last_impact_world_pt)
				_last_impact_normal = state.get_contact_local_normal(i)
				break


func _physics_process(dt: float) -> void:
	var t0: int = Time.get_ticks_usec()
	if _impact_detach_cooldown > 0.0:
		_impact_detach_cooldown = maxf(0.0, _impact_detach_cooldown - dt)
	if _spark_cooldown > 0.0:
		_spark_cooldown = maxf(0.0, _spark_cooldown - dt)

	if is_player_controlled:
		_poll_player_input()

	if input_state.reset_pressed:
		reset_vehicle()
		input_state.clear_edges()
		last_physics_usec = Time.get_ticks_usec() - t0
		return

	if absf(mass - config.car_mass_kg) > 0.1:
		mass = config.car_mass_kg

	# 1. Sample 4-wheel raycast suspension
	_step_suspension(dt)

	# 2. Compute vehicle kinematics
	var fwd: Vector3 = -global_basis.z
	var right: Vector3 = global_basis.x
	var up: Vector3 = global_basis.y
	var horiz_vel: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var v_fwd: float = horiz_vel.dot(fwd)
	var v_right: float = horiz_vel.dot(right)
	signed_speed_mps = v_fwd
	speed_mps = horiz_vel.length()
	speed_kmh = speed_mps * 3.6

	if speed_mps > 1.5:
		actual_slip_deg = -rad_to_deg(atan2(v_right, absf(v_fwd)))
	else:
		actual_slip_deg = 0.0

	# 3. Step pure-logic DriftController (120Hz)
	controller.step(dt, input_state, config, signed_speed_mps, actual_slip_deg, grounded_wheels, is_wall_kissing)
	_dispatch_controller_events()

	# 4. Apply arcade drive, decoupled curvature lateral force, and chassis yaw tracking
	_step_drive_and_steering(dt, fwd, right, up, horiz_vel)

	# 5. Speed & angular velocity hard clamps + NaN guard
	_enforce_safety_clamps()

	# 6. Telemetry accelerations & real collision part detachment
	var dv: Vector3 = (linear_velocity - _prev_vel) / maxf(dt, 0.0001)
	long_accel_mps2 = dv.dot(fwd)
	lat_accel_mps2 = dv.dot(right)

	var impact_dv: float = (_prev_horiz_vel - horiz_vel).length()
	if _has_hard_contact:
		# Bold sparks on any wall/pillar scrape or crash
		if _spark_cooldown <= 0.0 and (impact_dv >= 2.2 or speed_mps >= 10.0):
			_spark_cooldown = 0.09
			var spark_strength: float = clampf((impact_dv - 1.5) / 18.0, 0.30, 1.0)
			_emit_impact_sparks(_last_impact_world_pt, _last_impact_normal, spark_strength)
			if impact_dv >= 4.5 and _impact_audio != null:
				_impact_audio.play_impact(spark_strength)

		# Progressive vertex denting & durability damage (dent first -> break off when HP <= 0!)
		if _impact_detach_cooldown <= 0.0 and impact_dv >= 3.2:
			_impact_detach_cooldown = 0.24
			var shake_val: float = clampf((impact_dv - 3.0) / 26.0, 0.08, 0.45)
			impact_occurred.emit(shake_val)
			var push_inward: Vector3 = (global_position - _last_impact_world_pt).normalized()
			var broken_sockets: Array[String] = _chassis_rig.apply_impact_damage(
				_last_impact_world_pt, push_inward, impact_dv, _last_impact_local_pt
			)
			if broken_sockets.is_empty():
				telemetry_event.emit("Panel crumpled! (dv=%.1f m/s)" % impact_dv)
			else:
				for sock in broken_sockets:
					detach_socket(sock, clampf(impact_dv * 0.85, 8.0, 20.0), push_inward)

	_prev_vel = linear_velocity
	_prev_horiz_vel = horiz_vel

	# 7. Clear edge inputs
	input_state.clear_edges()
	last_physics_usec = Time.get_ticks_usec() - t0


func _dispatch_controller_events() -> void:
	if controller.pending_drift_started:
		drift_started.emit()
		if _vehicle_audio != null:
			_vehicle_audio.play_drift_toggle(true)
	if controller.pending_drift_ended:
		drift_ended.emit()
		if _vehicle_audio != null:
			_vehicle_audio.play_drift_toggle(false)
	if controller.pending_whip_snapped:
		whip_snapped.emit()
		if _vehicle_audio != null:
			_vehicle_audio.play_whip_snap()
		telemetry_event.emit("WHIP-SNAP! +%.1f m/s" % controller.pending_whip_impulse)
	if controller.pending_boost_fired:
		boost_fired.emit(controller.pending_boost_tier)
		if _vehicle_audio != null:
			_vehicle_audio.play_boost_fire(controller.pending_boost_tier)
		telemetry_event.emit("BOOST Tier %d (%.2fs)" % [controller.pending_boost_tier, controller.boost_timer])
		var fwd: Vector3 = -global_basis.z
		var travel: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
		var dir: Vector3 = fwd if travel.length() < 1.0 else travel.normalized().lerp(fwd, 0.35).normalized()
		var imp_speed: float = 2.2 if controller.pending_boost_tier == 1 else (3.6 if controller.pending_boost_tier == 2 else 5.0)
		apply_central_impulse(dir * imp_speed * mass)

	if controller.pending_whip_impulse > 0.0:
		var fwd_w: Vector3 = -global_basis.z
		apply_central_impulse(fwd_w * controller.pending_whip_impulse * mass)


func _step_suspension(dt: float) -> void:
	grounded_wheels = 0
	var min_air: float = 99.0
	var k_spring: float = mass * 9.81 * 5.6 / 4.0
	var c_damp: float = 2.0 * sqrt(k_spring * (mass * 0.25)) * config.suspension_damping_ratio

	for i in range(4):
		var ray: RayCast3D = _wheel_rays[i]
		ray.force_raycast_update()
		if ray.is_colliding():
			var hit_pt: Vector3 = ray.get_collision_point()
			var dist: float = ray.global_position.distance_to(hit_pt)
			var comp_m: float = clampf((_rest_length + _wheel_radius) - dist, 0.0, _rest_length)
			var comp_norm: float = comp_m / _rest_length
			var comp_vel: float = (comp_m - _prev_wheel_comp[i] * _rest_length) / maxf(dt, 0.0001)
			var damp_mult: float = 1.0 if comp_vel >= 0.0 else config.suspension_rebound_mult
			var f_susp: float = maxf(0.0, k_spring * comp_m + c_damp * damp_mult * comp_vel)
			var force_vec: Vector3 = global_basis.y * f_susp
			var offset_world: Vector3 = ray.global_position - global_position
			apply_force(force_vec, offset_world)

			wheel_compressions[i] = comp_norm
			_prev_wheel_comp[i] = comp_norm
			grounded_wheels += 1
			min_air = 0.0
		else:
			wheel_compressions[i] = 0.0
			_prev_wheel_comp[i] = 0.0
			min_air = minf(min_air, maxf(0.0, global_position.y - 0.5))

	air_height_m = 0.0 if grounded_wheels > 0 else min_air

	var cur_up: Vector3 = global_basis.y
	var tilt_axis: Vector3 = cur_up.cross(Vector3.UP)
	if tilt_axis.length_squared() > 0.0001:
		apply_torque(tilt_axis * mass * 22.0)
	var local_ang: Vector3 = global_basis.inverse() * angular_velocity
	var stab_local: Vector3 = Vector3(-local_ang.x * mass * 6.0, 0.0, -local_ang.z * mass * 8.0)
	apply_torque(global_basis * stab_local)


func _step_drive_and_steering(dt: float, fwd: Vector3, right: Vector3, up: Vector3, horiz_vel: Vector3) -> void:
	if grounded_wheels < 2:
		return

	var spd: float = horiz_vel.length()
	var drifting: bool = controller.state == DriftController.DriftState.DRIFTING or controller.state == DriftController.DriftState.RECOVERING
	var boost_mult: float = controller.boost_mult if controller.boost_timer > 0.0 else 1.0
	var over_bonus: float = config.overdrift_speed_bonus if controller.is_overdrift else 1.0
	var top_fwd: float = minf(HARD_MAX_FWD_SPEED, config.max_forward_speed * boost_mult * over_bonus)
	var top_rev: float = minf(HARD_MAX_REV_SPEED, config.max_reverse_speed)

	var long_accel: float = 0.0
	if input_state.throttle > 0.05:
		if signed_speed_mps < -1.0:
			long_accel = config.brake_decel * 2.2 * input_state.throttle
		else:
			var power_accel: float = (config.engine_power_kw * 1000.0) / maxf(mass * maxf(spd, 14.0), 1.0)
			var base_accel: float = minf(config.forward_accel, maxf(power_accel, config.launch_force_n / mass))
			if drifting:
				base_accel *= config.drift_accel_factor
			if controller.boost_timer > 0.0:
				base_accel *= (1.0 + (boost_mult - 1.0) * 1.4)
			var cap_fade: float = clampf((top_fwd - signed_speed_mps) / 8.0, 0.0, 1.0)
			long_accel = base_accel * input_state.throttle * cap_fade
	elif input_state.reverse > 0.05:
		if signed_speed_mps > 1.5:
			long_accel = -config.brake_decel * 1.8 * input_state.reverse
		else:
			var rev_fade: float = clampf((top_rev + signed_speed_mps) / 6.0, 0.0, 1.0)
			long_accel = -config.forward_accel * 0.72 * input_state.reverse * rev_fade
	else:
		var drag_k: float = config.coast_drag * (config.drift_drag_factor if drifting else 1.0)
		if spd > 0.2:
			long_accel = -signf(signed_speed_mps) * drag_k

	var aero_drag_a: float = (config.aero_drag_coeff * spd * spd) / maxf(mass, 1.0)
	var downforce_n: float = config.aero_downforce_coeff * spd * spd * mass
	apply_central_force(-up * downforce_n)

	var travel_dir: Vector3 = fwd if spd < 1.0 else horiz_vel.normalized()
	var drive_dir: Vector3 = fwd if (not drifting or spd < 3.0) else travel_dir.lerp(fwd * signf(signed_speed_mps if absf(signed_speed_mps) > 0.5 else 1.0), 0.35).normalized()
	if signed_speed_mps < -1.0 and input_state.reverse > 0.05:
		drive_dir = fwd
	var net_long_force: Vector3 = drive_dir * (long_accel * mass)
	if spd > 1.0:
		net_long_force -= travel_dir * (aero_drag_a * mass * (0.45 if drifting else 1.0))
	apply_central_force(net_long_force)

	if spd > 0.8:
		var path_omega: float = controller.path_yaw_rate
		var desired_vel: Vector3 = horiz_vel.rotated(Vector3.UP, path_omega * dt)
		var delta_v: Vector3 = desired_vel - horiz_vel
		var lat_accel_vec: Vector3 = delta_v / maxf(dt, 0.0001)

		var max_lat_a: float = 180.0 if drifting else lerpf(20.5, 16.2, clampf((spd - 38.0) / 18.0, 0.0, 1.0))
		if lat_accel_vec.length() > max_lat_a:
			lat_accel_vec = lat_accel_vec.normalized() * max_lat_a

		if not drifting:
			var lat_slip_v: float = horiz_vel.dot(right)
			var grip_align_a: Vector3 = -right * clampf(lat_slip_v * 14.0, -max_lat_a, max_lat_a)
			lat_accel_vec += grip_align_a

		apply_central_force(lat_accel_vec * mass)

	var target_yaw_rate: float = controller.path_yaw_rate
	if spd > 1.2:
		var vel_fwd_dir: Vector3 = horiz_vel.normalized()
		if signed_speed_mps < -1.0:
			vel_fwd_dir = -vel_fwd_dir
		var target_nose_dir: Vector3 = vel_fwd_dir.rotated(Vector3.UP, -deg_to_rad(controller.signed_beta_deg))
		var yaw_err: float = _signed_angle_y(fwd, target_nose_dir)
		var resp: float = config.counter_steer_response_rate if controller.counter_hold_timer > 0.0 else config.slip_response_rate
		target_yaw_rate = clampf(controller.path_yaw_rate + yaw_err * resp, -3.2, 3.2)
	elif absf(input_state.steer) > 0.05:
		target_yaw_rate = -input_state.steer * 1.6

	var yaw_gain: float = 32.0 if absf(input_state.steer) < 0.05 else 22.0
	var i_yy: float = mass * 1.45
	var torque_y: float = clampf(i_yy * yaw_gain * (target_yaw_rate - angular_velocity.y), -i_yy * 18.0, i_yy * 18.0)
	apply_torque(Vector3(0.0, torque_y, 0.0))


func _enforce_safety_clamps() -> void:
	if is_nan(linear_velocity.x) or is_nan(linear_velocity.y) or is_nan(linear_velocity.z):
		telemetry_event.emit("NaN guard triggered -> reset")
		reset_vehicle()
		return
	var horiz: Vector3 = Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var cap: float = HARD_MAX_REV_SPEED if signed_speed_mps < -1.0 else HARD_MAX_FWD_SPEED
	if horiz.length() > cap:
		horiz = horiz.normalized() * cap
		linear_velocity.x = horiz.x
		linear_velocity.z = horiz.z
	if angular_velocity.length() > HARD_MAX_ANGULAR_SPEED:
		angular_velocity = angular_velocity.normalized() * HARD_MAX_ANGULAR_SPEED


func _process(delta: float) -> void:
	_update_visual_springs(delta)
	_update_vfx(delta)
	if _vehicle_audio != null:
		_vehicle_audio.update_continuous(
			delta, speed_kmh, signed_speed_mps, actual_slip_deg,
			grounded_wheels, controller.drift_tier, controller.boost_timer > 0.0
		)
	if _impact_flash_timer > 0.0:
		_impact_flash_timer = maxf(0.0, _impact_flash_timer - delta)
		var t_norm: float = _impact_flash_timer / 0.12
		if _impact_flash != null:
			_impact_flash.light_energy = t_norm * 8.5
		if _impact_burst_orb != null:
			_impact_burst_orb.visible = _impact_flash_timer > 0.0
			_impact_burst_orb.scale = Vector3.ONE * maxf(0.05, t_norm * 1.4)

	# Engine bay damage smoke (progressive grey -> thick dark smoke when front/hood is smashed)
	if _engine_smoke != null and _chassis_rig != null:
		var dmg_lvl: float = _chassis_rig.get_front_damage_level()
		_engine_smoke.emitting = dmg_lvl > 0.05
		if dmg_lvl > 0.05:
			_engine_smoke.amount_ratio = clampf(dmg_lvl, 0.35, 1.0)


func _update_visual_springs(delta: float) -> void:
	var slip_rad: float = deg_to_rad(actual_slip_deg)
	var target_steer: float = clampf(slip_rad * 0.45 - input_state.steer * 0.28, -MAX_VISUAL_STEER_RAD, MAX_VISUAL_STEER_RAD)
	_visual_steer_rad = lerpf(_visual_steer_rad, target_steer, clampf(12.0 * delta, 0.0, 1.0))

	var target_roll: float = clampf(-slip_rad * 0.11 - (lat_accel_mps2 * 0.0016), -0.10, 0.10)
	var target_pitch: float = clampf(long_accel_mps2 * 0.0018, -0.045, 0.045)
	_visual_roll_rad = lerpf(_visual_roll_rad, target_roll, clampf(10.0 * delta, 0.0, 1.0))
	_visual_pitch_rad = lerpf(_visual_pitch_rad, target_pitch, clampf(10.0 * delta, 0.0, 1.0))

	_chassis_pivot.rotation = Vector3(_visual_pitch_rad, 0.0, _visual_roll_rad)

	_wheel_spin_rad -= (signed_speed_mps / _wheel_radius) * delta
	for i in range(4):
		var base_y: float = _wheel_offsets[i].y - 0.12
		# Bump-stop clamp: allow downward droop over bumps, stop upward travel before fender arch
		var travel_y: float = clampf((wheel_compressions[i] - 0.42) * 0.14, -0.14, 0.035)
		_wheel_pivots[i].position.y = base_y + travel_y
		if i < 2:
			_wheel_pivots[i].rotation.y = _visual_steer_rad
		_wheel_spin_nodes[i].rotation.x = _wheel_spin_rad

	if input_state.reverse > 0.1:
		_brake_light_mat.emission = Color("#FFFFFF") if signed_speed_mps < -1.0 else Color("#FF1E1E")
		_brake_light_mat.emission_energy_multiplier = 3.5
	else:
		_brake_light_mat.emission = Color("#FF2A2A")
		_brake_light_mat.emission_energy_multiplier = 1.1

	var show_flame: bool = controller.boost_timer > 0.0
	for flame in _exhaust_flames:
		flame.visible = show_flame
		if show_flame:
			flame.scale.y = randf_range(0.85, 1.35)


func _update_vfx(delta: float) -> void:
	_skid_time_sec += delta
	var slip_abs: float = absf(actual_slip_deg)
	var in_drift: bool = controller.is_drifting()
	var slip_t: float = clampf((slip_abs - 3.5) / 36.0, 0.0, 1.0)
	var speed_t: float = clampf((speed_mps - 6.0) / 52.0, 0.0, 1.0)
	var intensity: float = clampf(slip_t * 0.72 + speed_t * 0.28, 0.0, 1.0)
	if in_drift:
		intensity = maxf(intensity, 0.28 + speed_t * 0.25)

	# Heavy tire smoke linked directly to slip violence & speed
	var emit_trail: bool = grounded_wheels >= 2 and speed_mps > 6.0 and (in_drift or slip_abs > 7.5)
	var smoke_ratio: float = clampf(lerpf(0.20, 1.0, pow(intensity, 0.85)), 0.18, 1.0)
	_smoke_left.emitting = emit_trail and _wheel_rays[2].is_colliding()
	_smoke_right.emitting = emit_trail and _wheel_rays[3].is_colliding()
	if emit_trail:
		_smoke_left.amount_ratio = smoke_ratio
		_smoke_right.amount_ratio = smoke_ratio

	# Realistic burnt-rubber rear tire marks:
	# - Strictly conforms to road height & surface normal per rear wheel (zero floating or clipping)
	# - Dynamic width & darkness driven by slip angle & speed
	# - Continuous seamless quad chaining + automatic time-based fade & fixed ring cap
	var dirty: bool = false
	if emit_trail:
		var half_w: float = lerpf(0.16, 0.34, intensity)
		var base_alpha: float = lerpf(0.28, 0.90, intensity)
		var car_xf: Transform3D = get_global_transform_interpolated()
		if _append_wheel_skid(true, _wheel_rays[2], car_xf, half_w, base_alpha):
			dirty = true
		if _append_wheel_skid(false, _wheel_rays[3], car_xf, half_w, base_alpha):
			dirty = true
	else:
		_has_last_skid_l = false
		_has_last_skid_r = false

	# Throttled 10Hz fade-out & expiration cleanup (zero CPU cost once marks fade!)
	if not _skid_quads.is_empty():
		_skid_fade_tick += delta
		if _skid_fade_tick >= 0.10:
			_skid_fade_tick = 0.0
			var cutoff: float = _skid_time_sec - SKID_LIFETIME_SEC
			while not _skid_quads.is_empty() and float(_skid_quads[0]["t"]) < cutoff:
				_skid_quads.pop_front()
			dirty = true

	if dirty:
		_rebuild_skid_mesh()


func _append_wheel_skid(is_left: bool, ray: RayCast3D, car_xf: Transform3D, half_w: float, alpha: float) -> bool:
	if not ray.is_colliding():
		if is_left:
			_has_last_skid_l = false
		else:
			_has_last_skid_r = false
		return false

	var hit_n: Vector3 = ray.get_collision_normal().normalized()
	if hit_n.length_squared() < 0.01:
		hit_n = Vector3.UP
	var wheel_idx: int = 2 if is_left else 3
	var pos: Vector3 = car_xf * _wheel_pivots[wheel_idx].position
	pos.y = ray.get_collision_point().y
	pos += hit_n * 0.032

	var has_last: bool = _has_last_skid_l if is_left else _has_last_skid_r
	var last_pos: Vector3 = _last_skid_l if is_left else _last_skid_r
	var dist: float = last_pos.distance_to(pos) if has_last else 999.0
	if dist < 0.38:
		return false

	# Project tire ribbon perpendicular to actual travel tangent onto road surface plane!
	var move_dir: Vector3 = (pos - last_pos).normalized() if (has_last and dist > 0.05) else (-car_xf.basis.z)
	var side: Vector3 = move_dir.cross(hit_n)
	if side.length_squared() < 0.001:
		side = car_xf.basis.x
	side = side.normalized() * half_w
	var e0: Vector3 = pos - side
	var e1: Vector3 = pos + side

	var added: bool = false
	var v_prev: float = _skid_v_accum_l if is_left else _skid_v_accum_r
	var v_next: float = v_prev + minf(dist, 5.0) * 0.75
	if has_last and dist < 5.5:
		var a0: Vector3 = _last_edge_l0 if is_left else _last_edge_r0
		var a1: Vector3 = _last_edge_l1 if is_left else _last_edge_r1
		var a_alpha: float = _last_alpha_l if is_left else _last_alpha_r
		_skid_quads.append({
			"a0": a0, "a1": a1, "b0": e0, "b1": e1,
			"v0": v_prev, "v1": v_next,
			"a_a": a_alpha, "b_a": alpha,
			"t": _skid_time_sec,
		})
		while _skid_quads.size() > MAX_SKID_SEGMENTS * 2:
			_skid_quads.pop_front()
		added = true

	if is_left:
		_last_skid_l = pos
		_last_edge_l0 = e0
		_last_edge_l1 = e1
		_last_alpha_l = alpha
		_skid_v_accum_l = v_next
		_has_last_skid_l = true
	else:
		_last_skid_r = pos
		_last_edge_r0 = e0
		_last_edge_r1 = e1
		_last_alpha_r = alpha
		_skid_v_accum_r = v_next
		_has_last_skid_r = true
	return added


func _rebuild_skid_mesh() -> void:
	_skid_mesh.clear_surfaces()
	if _skid_quads.is_empty():
		return
	var total: int = _skid_quads.size()
	var rubber_rgb: Color = Color(0.035, 0.04, 0.048, 1.0)
	_skid_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(total):
		var q: Dictionary = _skid_quads[i]
		var age: float = _skid_time_sec - float(q["t"])
		var time_fade: float = clampf((SKID_LIFETIME_SEC - age) / 4.0, 0.0, 1.0)
		var ring_fade: float = clampf(float(i + 1) / minf(float(total), 32.0), 0.0, 1.0)
		var fade: float = time_fade * ring_fade

		var ca: Color = Color(rubber_rgb.r, rubber_rgb.g, rubber_rgb.b, float(q["a_a"]) * fade)
		var cb: Color = Color(rubber_rgb.r, rubber_rgb.g, rubber_rgb.b, float(q["b_a"]) * fade)
		var a0: Vector3 = q["a0"]
		var a1: Vector3 = q["a1"]
		var b0: Vector3 = q["b0"]
		var b1: Vector3 = q["b1"]
		var v0: float = float(q["v0"])
		var v1: float = float(q["v1"])

		_skid_mesh.surface_set_color(ca)
		_skid_mesh.surface_set_uv(Vector2(0.0, v0))
		_skid_mesh.surface_add_vertex(a0)
		_skid_mesh.surface_set_color(ca)
		_skid_mesh.surface_set_uv(Vector2(1.0, v0))
		_skid_mesh.surface_add_vertex(a1)
		_skid_mesh.surface_set_color(cb)
		_skid_mesh.surface_set_uv(Vector2(1.0, v1))
		_skid_mesh.surface_add_vertex(b1)

		_skid_mesh.surface_set_color(ca)
		_skid_mesh.surface_set_uv(Vector2(0.0, v0))
		_skid_mesh.surface_add_vertex(a0)
		_skid_mesh.surface_set_color(cb)
		_skid_mesh.surface_set_uv(Vector2(1.0, v1))
		_skid_mesh.surface_add_vertex(b1)
		_skid_mesh.surface_set_color(cb)
		_skid_mesh.surface_set_uv(Vector2(0.0, v1))
		_skid_mesh.surface_add_vertex(b0)
	_skid_mesh.surface_end()


static func _signed_angle_y(from_dir: Vector3, to_dir: Vector3) -> float:
	var a: Vector3 = Vector3(from_dir.x, 0.0, from_dir.z).normalized()
	var b: Vector3 = Vector3(to_dir.x, 0.0, to_dir.z).normalized()
	if a.length_squared() < 0.0001 or b.length_squared() < 0.0001:
		return 0.0
	var cross_y: float = a.x * b.z - a.z * b.x
	var dot_ab: float = clampf(a.dot(b), -1.0, 1.0)
	return atan2(-cross_y, dot_ab)
