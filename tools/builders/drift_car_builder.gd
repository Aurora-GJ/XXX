extends RefCounted

## Bake-time builder for scenes/vehicles/drift_car.tscn (run through tools/bake_scenes.gd).
## Loads car_muscle_gray.glb, turns each part into a flat-shaded mesh (outer body panels are
## solidified into 2.4 cm plates), mounts the panels on the ModularChassisRig hardpoint sockets,
## builds the tubular rollcage frame, wheel pivots, lights, flames, rays, collider and effects,
## and returns the finished DriftCar node tree. Processed meshes are saved under PARTS_DIR.

const SceneBakeUtils := preload("res://tools/builders/scene_bake_utils.gd")

const MODEL_DEFINITION_PATH: String = "res://data/vehicles/muscle_car/model_definition.tres"
const TREAD_TEXTURE_PATH: String = "res://data/vehicles/muscle_car/skid_tread_texture.res"
const MODEL_SCALE: float = ModularChassisRig.MODEL_SCALE
const WHEEL_TRACK_OUTSET_M: float = 0.04
const PANEL_THICKNESS_M: float = 0.024 # ~2.4cm solid sheet-metal plate thickness (eliminates paper-thin edges!)
## Wheel ray defaults, replaced by the GLB wheel centers (FL, FR, RL, RR).
const DEFAULT_WHEEL_OFFSETS: Array[Vector3] = [
	Vector3(-0.84, 0.42, -1.18),
	Vector3(0.84, 0.42, -1.18),
	Vector3(-0.84, 0.42, 1.32),
	Vector3(0.84, 0.42, 1.32),
]
## Default wall-kiss probe length baked into the rays; DriftCar rescales it to config.wall_kiss_distance.
const WALL_KISS_BAKE_LENGTH_M: float = 1.0
## Standard Hardpoint definitions (ChassisPivot local space, front = -Z)
const SOCKET_SPECS: Dictionary = {
	"socket_front_bumper": Vector3(0.0, 0.42, -1.85),
	"socket_rear_bumper": Vector3(0.0, 0.52, 1.92),
	"socket_hood": Vector3(0.0, 0.78, -1.25),
	"socket_spoiler": Vector3(0.0, 0.90, 2.02),
	"socket_roof": Vector3(0.0, 1.28, 0.25), # Weapon / prop mount (harpoon, turret, crown)
	"socket_roof_shell": Vector3(0.0, 1.05, 0.25), # Detachable cabin roof + windows shell
	"socket_door_left": Vector3(-0.78, 0.56, 0.12),
	"socket_door_right": Vector3(0.78, 0.56, 0.12),
	"socket_fender_fl": Vector3(-0.82, 0.48, -1.16),
	"socket_fender_fr": Vector3(0.82, 0.48, -1.16),
	"socket_fender_rl": Vector3(-0.82, 0.52, 1.25),
	"socket_fender_rr": Vector3(0.82, 0.52, 1.25),
}

var _model_definition: VehicleModelDefinition

var _car: DriftCar
var _visual_root: VehicleVisuals
var _vfx_root: VehicleVfx
var _chassis_pivot: Node3D
var _chassis_rig: ModularChassisRig
var _sockets: Dictionary = {} ## socket_name -> Marker3D
var _wheel_offsets: Array[Vector3] = DEFAULT_WHEEL_OFFSETS.duplicate()
var _wheel_pivots: Array[Node3D] = []
var _wheel_spin_nodes: Array[Node3D] = []
var _brake_light_mat: StandardMaterial3D
var _exhaust_flames: Array[MeshInstance3D] = []
var _smoke_left: GPUParticles3D
var _smoke_right: GPUParticles3D
var _impact_sparks: GPUParticles3D
var _impact_burst_orb: MeshInstance3D
var _impact_flash: OmniLight3D
var _engine_smoke: GPUParticles3D
var _steel_mat: StandardMaterial3D
var _dark_metal_mat: StandardMaterial3D
var _engine_mat: StandardMaterial3D
var _accent_copper_mat: StandardMaterial3D
var _seat_mat: StandardMaterial3D
var _brake_disc_mat: StandardMaterial3D


func build() -> Node3D:
	_model_definition = load(MODEL_DEFINITION_PATH) as VehicleModelDefinition
	if _model_definition == null or _model_definition.model_scene == null:
		push_error("DriftCarBuilder: could not load vehicle model definition at " + MODEL_DEFINITION_PATH)
		return null
	_car = DriftCar.new()
	_car.name = "DriftCar"
	_configure_rigidbody()
	_build_collider()
	_build_modular_glb_visuals()
	_build_wheel_rays()
	_build_wall_kiss_rays()
	_vfx_root = VehicleVfx.new()
	_vfx_root.name = "VehicleVfx"
	_car.add_child(_vfx_root, true)
	_vfx_root.add_child(_smoke_left, true)
	_vfx_root.add_child(_smoke_right, true)
	_build_impact_effects()
	_build_skidmark_renderer()
	return _car


func _configure_rigidbody() -> void:
	_car.mass = VehicleDriftConfig.new().car_mass_kg
	_car.continuous_cd = true
	_car.can_sleep = false
	_car.contact_monitor = true
	_car.max_contacts_reported = 8
	_car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	_car.center_of_mass = Vector3(0.0, -0.22, 0.0)
	_car.linear_damp = 0.05
	_car.angular_damp = 0.35
	_car.collision_layer = 1 << 2 # Layer 3: vehicle
	_car.collision_mask = (1 << 0) | (1 << 1) | (1 << 2) | (1 << 3)

	var pmat: PhysicsMaterial = PhysicsMaterial.new()
	pmat.friction = 0.01
	pmat.bounce = 0.0
	_car.physics_material_override = pmat


func _build_collider() -> void:
	var col: CollisionShape3D = CollisionShape3D.new()
	col.name = "ChassisCollider"
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(1.96, 0.68, 4.28)
	col.shape = shape
	col.position = Vector3(0.0, 0.56, 0.0)
	_car.add_child(col, true)


func _build_wheel_rays() -> void:
	var holder: Node3D = Node3D.new()
	holder.name = "WheelRays"
	_car.add_child(holder, true)
	for i in range(4):
		var ray: RayCast3D = RayCast3D.new()
		ray.name = "WheelRay_%d" % i
		ray.position = _wheel_offsets[i]
		ray.target_position = Vector3(0.0, -(DriftCar.REST_LENGTH_M + DriftCar.WHEEL_RADIUS_M), 0.0)
		ray.collision_mask = DriftCar.LAYER_TRACK
		ray.enabled = true
		holder.add_child(ray, true)


func _build_wall_kiss_rays() -> void:
	# Wall-only horizontal probes: front/rear on both sides plus the rear edge.
	# The mask excludes track, vehicles, and dynamic props; exclude_parent avoids self hits.
	var holder: Node3D = Node3D.new()
	holder.name = "WallKissRays"
	_car.add_child(holder, true)
	var origins: Array[Vector3] = [
		Vector3(-0.94, 0.62, -1.35),
		Vector3(-0.94, 0.62, 1.35),
		Vector3(0.94, 0.62, -1.35),
		Vector3(0.94, 0.62, 1.35),
		Vector3(0.0, 0.62, 2.08),
	]
	var directions: Array[Vector3] = [
		Vector3.LEFT, Vector3.LEFT, Vector3.RIGHT, Vector3.RIGHT, Vector3.BACK,
	]
	for i in range(origins.size()):
		var ray: RayCast3D = RayCast3D.new()
		ray.name = "WallKissRay_%d" % i
		ray.position = origins[i]
		ray.target_position = directions[i] * WALL_KISS_BAKE_LENGTH_M
		ray.collision_mask = DriftCar.LAYER_WALL
		ray.exclude_parent = true
		ray.enabled = true
		holder.add_child(ray, true)


func _build_hardpoints() -> void:
	var hardpoints: Node3D = Node3D.new()
	hardpoints.name = "ItemHardpoints"
	_chassis_rig.add_child(hardpoints, true)
	for sname in SOCKET_SPECS.keys():
		var key: String = String(sname)
		var marker: Marker3D = Marker3D.new()
		marker.name = key
		marker.position = SOCKET_SPECS[sname]
		hardpoints.add_child(marker, true)
		_sockets[key] = marker


## Parents a GLB panel under its socket (Mount_<part> holder) or, when it has none, under the body holder.
func _mount_body_part(part_name: String, mesh_inst: MeshInstance3D, static_body_holder: Node3D) -> void:
	if not _model_definition.part_to_socket.has(part_name):
		static_body_holder.add_child(mesh_inst, true)
		return
	var socket: Marker3D = _sockets[String(_model_definition.part_to_socket[part_name])]
	var local_holder: Node3D = Node3D.new()
	local_holder.name = "Mount_" + part_name
	local_holder.position = -socket.position
	local_holder.scale = Vector3.ONE * MODEL_SCALE
	local_holder.rotation.y = PI
	socket.add_child(local_holder, true)
	local_holder.add_child(mesh_inst, true)

func _build_modular_glb_visuals() -> void:
	_visual_root = VehicleVisuals.new()
	_visual_root.name = "VisualRoot"
	_car.add_child(_visual_root, true)

	_chassis_pivot = Node3D.new()
	_chassis_pivot.name = "ChassisPivot"
	_visual_root.add_child(_chassis_pivot, true)

	# Build true tubular rollcage ChassisCore + Hardpoint sockets as parent of modular body panels
	_chassis_rig = ModularChassisRig.new()
	_chassis_rig.name = "ChassisCore"
	_chassis_pivot.add_child(_chassis_rig, true)
	_init_chassis_materials()
	_build_hardpoints()
	_build_sculpted_muscle_chassis()

	# Stylized materials matching Hero View (gunmetal grey + racing orange + dark glass + bronze wheels)
	# CULL_DISABLED ensures detached single-sided body panels never turn invisible from the backside.
	var body_mat: StandardMaterial3D = StandardMaterial3D.new()
	body_mat.albedo_color = Color("#545B68") # Repainted per instance from DriftCar.body_paint_color
	body_mat.roughness = 0.58
	body_mat.metallic = 0.22
	body_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	body_mat.resource_local_to_scene = true

	var orange_mat: StandardMaterial3D = StandardMaterial3D.new()
	orange_mat.albedo_color = Color("#F97316") # Repainted per instance from DriftCar.accent_paint_color
	orange_mat.roughness = 0.46
	orange_mat.metallic = 0.12
	orange_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	orange_mat.resource_local_to_scene = true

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
	_brake_light_mat.resource_local_to_scene = true
	_visual_root.body_material = body_mat
	_visual_root.accent_material = orange_mat
	_visual_root.brake_light_material = _brake_light_mat

	# Prepare 4 wheel steer/suspension pivots + inner spin nodes
	for i in range(4):
		var pivot: Node3D = Node3D.new()
		pivot.name = "WheelPivot_%d" % i
		pivot.position = _wheel_offsets[i] + Vector3(0.0, -0.10, 0.0)
		_visual_root.add_child(pivot, true)
		_wheel_pivots.append(pivot)

		var spin_node: Node3D = Node3D.new()
		spin_node.name = "WheelSpin_%d" % i
		pivot.add_child(spin_node, true)
		_wheel_spin_nodes.append(spin_node)

	# Load modular GLB and mount chassis + re-pivoted wheels
	var packed: PackedScene = _model_definition.model_scene
	if packed != null:
		var raw_scene: Node = packed.instantiate()
		var body_holder: Node3D = Node3D.new()
		body_holder.name = "ModularBodyHolder"
		body_holder.scale = Vector3.ONE * MODEL_SCALE
		body_holder.rotation.y = PI # GLB front is +Z, Godot forward is -Z
		_chassis_pivot.add_child(body_holder, true)

		var meshes: Array[MeshInstance3D] = []
		_collect_meshes(raw_scene, meshes)

		for mi in meshes:
			var pname: String = mi.name
			var dup: MeshInstance3D = MeshInstance3D.new()
			dup.name = pname
			# Solidify thin exterior body panels into 2.4cm thick steel plates; keep wheels/lights flat-shaded
			if _model_definition.part_to_socket.has(pname) and not _model_definition.window_parts.has(pname):
				dup.mesh = _make_solidified_flat_mesh(mi.mesh, PANEL_THICKNESS_M / MODEL_SCALE)
			else:
				dup.mesh = _make_flat_shaded_mesh(mi.mesh)
			SceneBakeUtils.save_external(dup.mesh, _model_definition.processed_meshes_dir.path_join(pname + ".res"))

			if _model_definition.wheel_part_map.has(pname):
				var w_idx: int = int(_model_definition.wheel_part_map[pname])
				var aabb: AABB = mi.mesh.get_aabb()
				var center_raw: Vector3 = aabb.position + aabb.size * 0.5
				# World-aligned center in VisualRoot space (rotated 180 deg Y and scaled)
				var center_car: Vector3 = Vector3(-center_raw.x, center_raw.y, -center_raw.z) * MODEL_SCALE
				# Slight outward track stance to maximize wheel-well steering clearance
				var outset_x: float = signf(center_car.x) * WHEEL_TRACK_OUTSET_M
				center_car.x += outset_x
				_wheel_offsets[w_idx] = Vector3(center_car.x, center_car.y + 0.12, center_car.z)
				_wheel_pivots[w_idx].position = center_car

				dup.material_override = wheel_mat
				dup.scale = Vector3.ONE * MODEL_SCALE
				dup.rotation.y = PI
				# Offset mesh so its geometric center sits exactly at spin_node origin (zero wobble!)
				dup.position = Vector3(-center_car.x + outset_x, -center_car.y, -center_car.z)
				_wheel_spin_nodes[w_idx].add_child(dup, true)
			else:
				if _model_definition.window_parts.has(pname):
					dup.material_override = glass_mat
				elif _model_definition.taillight_parts.has(pname):
					dup.material_override = _brake_light_mat
				elif _model_definition.accent_parts.has(pname):
					dup.material_override = orange_mat
				else:
					dup.material_override = body_mat
				_mount_body_part(pname, dup, body_holder)

		raw_scene.free()
	else:
		push_error("Failed to load vehicle model scene from: " + MODEL_DEFINITION_PATH)

	# Warm orange underglow matching Hero View
	var underglow: OmniLight3D = OmniLight3D.new()
	underglow.name = "OrangeUnderglow"
	underglow.light_color = Color("#FF6B1A")
	underglow.light_energy = 1.6
	underglow.omni_range = 3.8
	underglow.position = Vector3(0.0, 0.22, 0.0)
	_chassis_pivot.add_child(underglow, true)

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
		cone.name = "ExhaustFlame_L" if side < 0.0 else "ExhaustFlame_R"
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.02
		cm.bottom_radius = 0.11
		cm.height = 0.78
		cone.mesh = cm
		cone.material_override = flame_mat
		cone.position = Vector3(side, 0.34, 2.38)
		cone.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		cone.visible = false
		_chassis_pivot.add_child(cone, true)
		_exhaust_flames.append(cone)

	# Rear tire smoke particles
	_smoke_left = _create_smoke_emitter(Vector3(-0.84, 0.16, 1.48))
	_smoke_right = _create_smoke_emitter(Vector3(0.84, 0.16, 1.48))
	_smoke_left.name = "TireSmokeLeft"
	_smoke_right.name = "TireSmokeRight"


func _build_impact_effects() -> void:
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
	# Each car aims its own spark burst along the contact normal.
	pm.resource_local_to_scene = true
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
	_vfx_root.add_child(_impact_sparks, true)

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
	_vfx_root.add_child(_impact_burst_orb, true)

	# Instantaneous impact flash light for punchy hit feedback
	_impact_flash = OmniLight3D.new()
	_impact_flash.name = "ImpactFlashLight"
	_impact_flash.top_level = true
	_impact_flash.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_impact_flash.light_color = Color("#FFE08A")
	_impact_flash.light_energy = 0.0
	_impact_flash.omni_range = 10.0
	_vfx_root.add_child(_impact_flash, true)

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
	_vfx_root.add_child(_engine_smoke, true)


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
	var tread: ImageTexture = _create_rubber_tread_texture()
	SceneBakeUtils.save_external(tread, TREAD_TEXTURE_PATH)
	var skid_mat: StandardMaterial3D = StandardMaterial3D.new()
	skid_mat.albedo_texture = tread
	skid_mat.vertex_color_use_as_albedo = true
	skid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skid_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	skid_mat.roughness = 0.96
	skid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skid_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	# The ribbon mesh itself is generated at runtime by VehicleVfx.
	var skid_mesh_inst: MeshInstance3D = MeshInstance3D.new()
	skid_mesh_inst.name = "SkidmarkRibbons"
	skid_mesh_inst.material_override = skid_mat
	skid_mesh_inst.top_level = true
	skid_mesh_inst.extra_cull_margin = 16384.0
	skid_mesh_inst.ignore_occlusion_culling = true
	skid_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	skid_mesh_inst.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_vfx_root.add_child(skid_mesh_inst, true)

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


func _init_chassis_materials() -> void:
	_steel_mat = StandardMaterial3D.new()
	_steel_mat.albedo_color = Color("#828B98")
	_steel_mat.roughness = 0.46
	_steel_mat.metallic = 0.58

	_dark_metal_mat = StandardMaterial3D.new()
	_dark_metal_mat.albedo_color = Color("#2A2F38")
	_dark_metal_mat.roughness = 0.64
	_dark_metal_mat.metallic = 0.38

	_engine_mat = StandardMaterial3D.new()
	_engine_mat.albedo_color = Color("#A3B1C2")
	_engine_mat.roughness = 0.38
	_engine_mat.metallic = 0.72

	_accent_copper_mat = StandardMaterial3D.new()
	_accent_copper_mat.albedo_color = Color("#D97736")
	_accent_copper_mat.roughness = 0.42
	_accent_copper_mat.metallic = 0.58

	_seat_mat = StandardMaterial3D.new()
	_seat_mat.albedo_color = Color("#20242C")
	_seat_mat.roughness = 0.85
	_seat_mat.metallic = 0.05

	_brake_disc_mat = StandardMaterial3D.new()
	_brake_disc_mat.albedo_color = Color("#B8C2CE")
	_brake_disc_mat.roughness = 0.30
	_brake_disc_mat.metallic = 0.85



func _build_sculpted_muscle_chassis() -> void:
	var frame: Node3D = Node3D.new()
	frame.name = "ChassisCoreFrame"
	_chassis_rig.add_child(frame, true)

	# --- 1. Full-coverage armored underbody pan, front splitter frame & rear diffuser frame ---
	# Eliminates the paper-thin look on the lower shell and reinforces front/rear overhangs
	_add_box(frame, "FloorPanCore", Vector3(1.52, 0.08, 3.36), Vector3(0.0, 0.22, 0.04), _dark_metal_mat)
	_add_box(frame, "FrontUnderTray", Vector3(1.42, 0.07, 0.56), Vector3(0.0, 0.21, -1.78), _dark_metal_mat)
	_add_box(frame, "RearDiffuserTray", Vector3(1.44, 0.08, 0.52), Vector3(0.0, 0.23, 1.80), _dark_metal_mat)
	_add_box(frame, "CenterTunnel", Vector3(0.28, 0.20, 1.72), Vector3(0.0, 0.36, 0.10), _dark_metal_mat)
	_add_box(frame, "Firewall", Vector3(1.36, 0.44, 0.07), Vector3(0.0, 0.48, -0.54), _dark_metal_mat)
	_add_box(frame, "RearBulkhead", Vector3(1.32, 0.40, 0.07), Vector3(0.0, 0.46, 0.78), _dark_metal_mat)

	# Perimeter tubular lower skid-rails (tucked cleanly inside front/rear bumpers!)
	_add_tube(frame, Vector3(-0.70, 0.22, -1.90), Vector3(0.70, 0.22, -1.90), 0.034, _steel_mat) # Front splitter bar
	_add_tube(frame, Vector3(-0.72, 0.24, 1.94), Vector3(0.72, 0.24, 1.94), 0.034, _steel_mat)   # Rear diffuser bar
	for sx in [-1.0, 1.0]:
		# Outer rocker side-skirt rail
		_add_tube(frame, Vector3(sx * 0.78, 0.22, -0.76), Vector3(sx * 0.78, 0.22, 0.88), 0.036, _steel_mat)
		# Front & rear overhang corner ties
		_add_tube(frame, Vector3(sx * 0.70, 0.22, -1.90), Vector3(sx * 0.78, 0.22, -1.62), 0.032, _steel_mat)
		_add_tube(frame, Vector3(sx * 0.72, 0.24, 1.94), Vector3(sx * 0.78, 0.24, 1.72), 0.032, _steel_mat)

		# --- 4 Tubular Wheel-Arch Hoops (frames every wheel well so arches never look paper-thin!) ---
		for z_axle in [-1.18, 1.32]:
			var arch_x: float = sx * 0.80
			var p_front_low: Vector3 = Vector3(arch_x, 0.22, z_axle - 0.44)
			var p_front_mid: Vector3 = Vector3(arch_x, 0.54, z_axle - 0.36)
			var p_top_f: Vector3 = Vector3(arch_x - sx * 0.04, 0.70, z_axle - 0.14)
			var p_top_r: Vector3 = Vector3(arch_x - sx * 0.04, 0.70, z_axle + 0.14)
			var p_rear_mid: Vector3 = Vector3(arch_x, 0.54, z_axle + 0.36)
			var p_rear_low: Vector3 = Vector3(arch_x, 0.22, z_axle + 0.44)

			_add_tube(frame, p_front_low, p_front_mid, 0.028, _steel_mat)
			_add_tube(frame, p_front_mid, p_top_f, 0.028, _steel_mat)
			_add_tube(frame, p_top_f, p_top_r, 0.030, _steel_mat)
			_add_tube(frame, p_top_r, p_rear_mid, 0.028, _steel_mat)
			_add_tube(frame, p_rear_mid, p_rear_low, 0.028, _steel_mat)
			# Inner bracing struts tying wheel-arch hoop solidly back into main frame rail
			var inner_rail_z_f: Vector3 = Vector3(sx * 0.56, 0.64, z_axle - 0.20)
			var inner_rail_z_r: Vector3 = Vector3(sx * 0.56, 0.64, z_axle + 0.20)
			_add_tube(frame, p_top_f, inner_rail_z_f, 0.024, _dark_metal_mat)
			_add_tube(frame, p_top_r, inner_rail_z_r, 0.024, _dark_metal_mat)
			_add_tube(frame, p_front_low, Vector3(sx * 0.56, 0.26, z_axle - 0.42), 0.024, _dark_metal_mat)
			_add_tube(frame, p_rear_low, Vector3(sx * 0.56, 0.26, z_axle + 0.42), 0.024, _dark_metal_mat)

	# --- 2. Sculpted muscle-car silhouette tubular cage (wide waist, tapered V-nose, sloped fastback) ---
	for sx in [-1.0, 1.0]:
		# Key sculpted silhouette control points (strictly 3-7cm inside outer shell)
		var nose_bot: Vector3 = Vector3(sx * 0.56, 0.28, -1.66)
		var nose_top: Vector3 = Vector3(sx * 0.54, 0.60, -1.62)
		var shock_f_top: Vector3 = Vector3(sx * 0.54, 0.66, -1.16)
		var cowl_bot: Vector3 = Vector3(sx * 0.66, 0.26, -0.52)
		var cowl_top: Vector3 = Vector3(sx * 0.64, 0.74, -0.52)
		var a_top: Vector3 = Vector3(sx * 0.50, 1.15, -0.02)
		var b_bot: Vector3 = Vector3(sx * 0.66, 0.26, 0.68)
		var b_mid: Vector3 = Vector3(sx * 0.65, 0.74, 0.68)
		var b_top: Vector3 = Vector3(sx * 0.50, 1.15, 0.68)
		var shock_r_top: Vector3 = Vector3(sx * 0.54, 0.72, 1.26)
		var tail_top: Vector3 = Vector3(sx * 0.58, 0.72, 1.72)
		var tail_bot: Vector3 = Vector3(sx * 0.58, 0.32, 1.72)

		# Sculpted lower sill (narrows slightly at nose & tail)
		_add_tube(frame, nose_bot, cowl_bot, 0.042, _steel_mat)
		_add_tube(frame, cowl_bot, b_bot, 0.045, _steel_mat)
		_add_tube(frame, b_bot, tail_bot, 0.042, _steel_mat)

		# Sculpted upper shoulder / fender line (gives unmistakable muscle-car profile!)
		_add_tube(frame, nose_top, shock_f_top, 0.036, _steel_mat)
		_add_tube(frame, shock_f_top, cowl_top, 0.036, _steel_mat)
		_add_tube(frame, cowl_top, b_mid, 0.034, _steel_mat) # Door beltline bar
		_add_tube(frame, b_mid, shock_r_top, 0.036, _steel_mat)
		_add_tube(frame, shock_r_top, tail_top, 0.036, _steel_mat)

		# Front nose posts & diagonal shock-tower trusses
		_add_tube(frame, nose_bot, nose_top, 0.036, _steel_mat)
		_add_tube(frame, nose_top, Vector3(sx * 0.58, 0.27, -1.16), 0.028, _steel_mat)
		_add_tube(frame, shock_f_top, nose_bot, 0.028, _steel_mat)
		_add_tube(frame, shock_f_top, cowl_bot, 0.030, _steel_mat)

		# Cabin fastback rollcage (A-pillar -> roof -> B-pillar -> fastback C-pillar to tail!)
		_add_tube(frame, cowl_bot, cowl_top, 0.038, _steel_mat)
		_add_tube(frame, cowl_top, a_top, 0.038, _steel_mat) # Sloped A-pillar
		_add_tube(frame, a_top, b_top, 0.038, _steel_mat)   # Roof side rail
		_add_tube(frame, b_bot, b_mid, 0.040, _steel_mat)   # B-pillar lower
		_add_tube(frame, b_mid, b_top, 0.040, _steel_mat)   # B-pillar upper
		_add_tube(frame, b_top, tail_top, 0.036, _steel_mat) # Iconic fastback C-pillar bar!
		_add_tube(frame, tail_top, tail_bot, 0.036, _steel_mat)
		_add_tube(frame, b_bot, shock_r_top, 0.030, _steel_mat)
		_add_tube(frame, shock_r_top, tail_bot, 0.028, _steel_mat)

		# Door side X-bars
		_add_tube(frame, cowl_top, b_bot, 0.028, _steel_mat)
		_add_tube(frame, cowl_bot, b_mid, 0.028, _steel_mat)

		# --- Wheel-to-chassis suspension arms, coilovers & brake discs (connects all 4 wheels!) ---
		for z_axle in [-1.18, 1.32]:
			var hub: Vector3 = Vector3(sx * 0.72, 0.34, z_axle)
			var inner_bot_a: Vector3 = Vector3(sx * 0.42, 0.26, z_axle - 0.16)
			var inner_bot_b: Vector3 = Vector3(sx * 0.42, 0.26, z_axle + 0.16)
			var tower_pt: Vector3 = shock_f_top if z_axle < 0.0 else shock_r_top
			# Lower A-arm wishbone
			_add_tube(frame, inner_bot_a, hub + Vector3(0.0, -0.05, 0.0), 0.024, _dark_metal_mat)
			_add_tube(frame, inner_bot_b, hub + Vector3(0.0, -0.05, 0.0), 0.024, _dark_metal_mat)
			# Upper control arm & drive half-shaft
			_add_tube(frame, Vector3(sx * 0.44, 0.44, z_axle), hub + Vector3(0.0, 0.06, 0.0), 0.020, _dark_metal_mat)
			_add_tube(frame, Vector3(sx * 0.18, 0.34, z_axle), hub, 0.026, _steel_mat)
			# Coilover shock strut (copper spring collar)
			_add_tube(frame, hub + Vector3(0.0, 0.04, 0.0), tower_pt, 0.034, _accent_copper_mat)
			# Brake rotor disc
			var disc: MeshInstance3D = MeshInstance3D.new()
			var dc: CylinderMesh = CylinderMesh.new()
			dc.top_radius = 0.19
			dc.bottom_radius = 0.19
			dc.height = 0.04
			dc.radial_segments = 12
			disc.mesh = dc
			disc.material_override = _brake_disc_mat
			disc.position = hub
			disc.rotation_degrees.z = 90.0
			frame.add_child(disc, true)

		# Side-exit twin exhaust pipes from V8 headers to rocker exit
		_add_tube(frame, Vector3(sx * 0.32, 0.42, -0.95), Vector3(sx * 0.62, 0.22, -0.35), 0.028, _engine_mat)
		_add_tube(frame, Vector3(sx * 0.62, 0.22, -0.35), Vector3(sx * 0.72, 0.20, 0.72), 0.032, _engine_mat)

	# --- 3. Sculpted V-shaped front nose crash bar, cross-beams & roof X-brace ---
	var nose_tip_bot: Vector3 = Vector3(0.0, 0.30, -1.72)
	var nose_tip_top: Vector3 = Vector3(0.0, 0.60, -1.68)
	_add_tube(frame, Vector3(-0.56, 0.28, -1.66), nose_tip_bot, 0.044, _steel_mat)
	_add_tube(frame, Vector3(0.56, 0.28, -1.66), nose_tip_bot, 0.044, _steel_mat)
	_add_tube(frame, Vector3(-0.54, 0.60, -1.62), nose_tip_top, 0.036, _steel_mat)
	_add_tube(frame, Vector3(0.54, 0.60, -1.62), nose_tip_top, 0.036, _steel_mat)
	# Front strut-tower brace across V8
	_add_tube(frame, Vector3(-0.54, 0.66, -1.16), Vector3(0.54, 0.66, -1.16), 0.030, _accent_copper_mat)
	# Firewall, roof & main hoop cross-bars
	_add_tube(frame, Vector3(-0.64, 0.74, -0.52), Vector3(0.64, 0.74, -0.52), 0.036, _steel_mat)
	_add_tube(frame, Vector3(-0.50, 1.15, -0.02), Vector3(0.50, 1.15, -0.02), 0.036, _steel_mat)
	_add_tube(frame, Vector3(-0.50, 1.15, 0.68), Vector3(0.50, 1.15, 0.68), 0.038, _steel_mat)
	# Roof X-brace
	_add_tube(frame, Vector3(-0.50, 1.15, -0.02), Vector3(0.50, 1.15, 0.68), 0.026, _steel_mat)
	_add_tube(frame, Vector3(0.50, 1.15, -0.02), Vector3(-0.50, 1.15, 0.68), 0.026, _steel_mat)
	# B-pillar harness bar & rear X-brace
	_add_tube(frame, Vector3(-0.65, 0.74, 0.68), Vector3(0.65, 0.74, 0.68), 0.034, _steel_mat)
	_add_tube(frame, Vector3(-0.50, 1.15, 0.68), Vector3(0.66, 0.26, 0.68), 0.026, _steel_mat)
	_add_tube(frame, Vector3(0.50, 1.15, 0.68), Vector3(-0.66, 0.26, 0.68), 0.026, _steel_mat)
	# Rear shock-tower bar & tail crash beam
	_add_tube(frame, Vector3(-0.54, 0.72, 1.26), Vector3(0.54, 0.72, 1.26), 0.030, _steel_mat)
	_add_tube(frame, Vector3(-0.58, 0.72, 1.72), Vector3(0.58, 0.72, 1.72), 0.036, _steel_mat)
	_add_tube(frame, Vector3(-0.58, 0.32, 1.72), Vector3(0.58, 0.32, 1.72), 0.044, _steel_mat)

	# --- 4. V8 Engine, intercooler piping, radiator fans, inner fender bulkheads, NOS bottles & rear muffler ---
	_add_box(frame, "EngineBlock", Vector3(0.46, 0.34, 0.70), Vector3(0.0, 0.45, -1.06), _dark_metal_mat)
	var head_l: MeshInstance3D = _add_box(frame, "CylinderHeadL", Vector3(0.22, 0.16, 0.62), Vector3(-0.23, 0.58, -1.06), _engine_mat)
	head_l.rotation_degrees.z = 28.0
	var head_r: MeshInstance3D = _add_box(frame, "CylinderHeadR", Vector3(0.22, 0.16, 0.62), Vector3(0.23, 0.58, -1.06), _engine_mat)
	head_r.rotation_degrees.z = -28.0
	_add_box(frame, "SuperchargerBlower", Vector3(0.30, 0.14, 0.56), Vector3(0.0, 0.67, -1.06), _accent_copper_mat)

	# Beefy front radiator, dual fan shrouds, charge pipes & headlight inner buckets (fills upper front nose!)
	_add_box(frame, "IntercoolerCore", Vector3(0.96, 0.34, 0.14), Vector3(0.0, 0.45, -1.60), _engine_mat)
	_add_box(frame, "RadiatorHeaderBar", Vector3(1.16, 0.08, 0.16), Vector3(0.0, 0.62, -1.62), _dark_metal_mat)
	for sx in [-1.0, 1.0]:
		# Twin cooling fan rings behind radiator
		var fan: MeshInstance3D = MeshInstance3D.new()
		var fc: CylinderMesh = CylinderMesh.new()
		fc.top_radius = 0.15
		fc.bottom_radius = 0.15
		fc.height = 0.06
		fc.radial_segments = 10
		fan.mesh = fc
		fan.material_override = _dark_metal_mat
		fan.position = Vector3(sx * 0.24, 0.46, -1.50)
		fan.rotation_degrees.x = 90.0
		frame.add_child(fan, true)
		# Charge-air intercooler pipes up to engine
		_add_tube(frame, Vector3(sx * 0.44, 0.45, -1.58), Vector3(sx * 0.40, 0.62, -1.36), 0.032, _engine_mat)
		_add_tube(frame, Vector3(sx * 0.40, 0.62, -1.36), Vector3(sx * 0.18, 0.66, -1.24), 0.030, _engine_mat)
		# Front headlight inner housing buckets & nose upper brace
		_add_box(frame, "HeadlightBucket_%d" % int(sx), Vector3(0.26, 0.16, 0.18), Vector3(sx * 0.48, 0.50, -1.72), _dark_metal_mat)
		_add_tube(frame, Vector3(sx * 0.54, 0.60, -1.62), Vector3(sx * 0.62, 0.46, -1.84), 0.028, _steel_mat)
		_add_tube(frame, Vector3(sx * 0.56, 0.28, -1.66), Vector3(sx * 0.62, 0.46, -1.84), 0.028, _steel_mat)
		# Inner engine-bay side walls (fills hollow gap behind front wheel arches)
		_add_box(frame, "InnerFenderWall_%d" % int(sx), Vector3(0.06, 0.34, 0.86), Vector3(sx * 0.52, 0.46, -1.06), _dark_metal_mat)
	# Upper front nose bumper bar connecting headlight buckets
	_add_tube(frame, Vector3(-0.62, 0.46, -1.84), Vector3(0.62, 0.46, -1.84), 0.036, _steel_mat)

	# Beefy rear deck: differential, fuel cell, twin NOS drift bottles, rear muffler & upper tail truss!
	_add_box(frame, "RearDiff", Vector3(0.36, 0.26, 0.32), Vector3(0.0, 0.34, 1.32), _dark_metal_mat)
	_add_box(frame, "FuelCell", Vector3(0.66, 0.28, 0.48), Vector3(0.0, 0.48, 1.24), _accent_copper_mat)
	# Twin tilted NOS bottles in rear trunk bay (iconic drift detail!)
	var nos_mat: StandardMaterial3D = StandardMaterial3D.new()
	nos_mat.albedo_color = Color("#38BDF8")
	nos_mat.roughness = 0.32
	nos_mat.metallic = 0.45
	for sx in [-1.0, 1.0]:
		var bottle: MeshInstance3D = MeshInstance3D.new()
		var bc: CylinderMesh = CylinderMesh.new()
		bc.top_radius = 0.09
		bc.bottom_radius = 0.09
		bc.height = 0.52
		bc.radial_segments = 10
		bottle.mesh = bc
		bottle.material_override = nos_mat
		bottle.position = Vector3(sx * 0.20, 0.68, 1.42)
		bottle.rotation_degrees = Vector3(62.0, 0.0, 0.0)
		frame.add_child(bottle, true)
		# Rear upper bumper truss & tail-box side frames
		_add_box(frame, "RearQuarterBulkhead_%d" % int(sx), Vector3(0.06, 0.34, 0.72), Vector3(sx * 0.54, 0.52, 1.42), _dark_metal_mat)
		_add_tube(frame, Vector3(sx * 0.58, 0.72, 1.72), Vector3(sx * 0.64, 0.54, 1.92), 0.030, _steel_mat)
		_add_tube(frame, Vector3(sx * 0.58, 0.32, 1.72), Vector3(sx * 0.64, 0.54, 1.92), 0.030, _steel_mat)
	# Upper rear crash bar & X-brace
	_add_tube(frame, Vector3(-0.64, 0.54, 1.92), Vector3(0.64, 0.54, 1.92), 0.038, _steel_mat)
	_add_tube(frame, Vector3(-0.58, 0.72, 1.72), Vector3(0.58, 0.32, 1.72), 0.026, _steel_mat)
	_add_tube(frame, Vector3(0.58, 0.72, 1.72), Vector3(-0.58, 0.32, 1.72), 0.026, _steel_mat)
	# Rear transverse muffler box
	_add_box(frame, "RearMuffler", Vector3(0.84, 0.18, 0.22), Vector3(0.0, 0.34, 1.76), _engine_mat)

	# --- 5. Twin bucket racing seats, dashboard & steering wheel ---
	_add_box(frame, "Dashboard", Vector3(1.18, 0.22, 0.28), Vector3(0.0, 0.64, -0.44), _dark_metal_mat)
	for sx in [-1.0, 1.0]:
		var x_seat: float = sx * 0.33
		_add_box(frame, "SeatBase_%d" % int(sx), Vector3(0.38, 0.10, 0.44), Vector3(x_seat, 0.36, 0.14), _seat_mat)
		var back: MeshInstance3D = _add_box(frame, "SeatBack_%d" % int(sx), Vector3(0.36, 0.58, 0.09), Vector3(x_seat, 0.65, 0.38), _seat_mat)
		back.rotation_degrees.x = -14.0
		# Side bolsters
		_add_box(frame, "SeatBolsterL_%d" % int(sx), Vector3(0.06, 0.36, 0.18), Vector3(x_seat - 0.18, 0.52, 0.28), _seat_mat)
		_add_box(frame, "SeatBolsterR_%d" % int(sx), Vector3(0.06, 0.36, 0.18), Vector3(x_seat + 0.18, 0.52, 0.28), _seat_mat)

	_add_tube(frame, Vector3(-0.33, 0.62, -0.44), Vector3(-0.33, 0.72, -0.16), 0.022, _steel_mat)
	var wheel_ring: MeshInstance3D = MeshInstance3D.new()
	wheel_ring.name = "SteeringWheel"
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.11
	torus.outer_radius = 0.14
	torus.rings = 12
	torus.ring_segments = 6
	wheel_ring.mesh = torus
	wheel_ring.material_override = _seat_mat
	wheel_ring.position = Vector3(-0.33, 0.72, -0.16)
	wheel_ring.rotation_degrees = Vector3(68.0, 0.0, 0.0)
	frame.add_child(wheel_ring, true)


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi, true)
	return mi


func _add_tube(parent: Node3D, p0: Vector3, p1: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var diff: Vector3 = p1 - p0
	var length: float = diff.length()
	if length < 0.005:
		return null
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Tube"
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 6
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	var mid: Vector3 = (p0 + p1) * 0.5
	var dir: Vector3 = diff / length
	var ref_up: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var x_axis: Vector3 = ref_up.cross(dir).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	mi.transform = Transform3D(Basis(x_axis, dir, z_axis), mid)
	parent.add_child(mi, true)
	return mi
