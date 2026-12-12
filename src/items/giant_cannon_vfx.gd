class_name GiantCannonVfx
extends RefCounted

## Shell flight, firing ground wave, siege explosion and scorch crater effects of GiantCannonItem.
## Each effect kind is a pool with a fixed upper size. A pool slot is a node tree that is built the first
## time it is needed (under one "GiantCannonVfx" node in the arena) and then reused: spawning only
## repositions nodes, resets the slot's animated material values and restarts its particles. Meshes and
## materials that never animate are static and shared by every slot. A full pool recycles its oldest effect.

const BALL_SPEED_MPS: float = 84.0
const BALL_GRAVITY_MPS2: float = 24.0
const EXPLOSION_RADIUS_M: float = 18.0
const EXPLOSION_IMPULSE: float = 320.0
const LAYER_TRACK: int = 1
const LAYER_WALL: int = 2
const LAYER_PROP: int = 8
const SHELL_HIT_MASK: int = 15 # Layer 1 (track) | Layer 2 (wall) | Layer 3 (vehicle) | Layer 4 (prop)
const BLAST_QUERY_MASK: int = (1 << 2) | LAYER_PROP # Layer 3 (vehicle) | Layer 4 (dynamic_prop)
const SELF_BLAST_RADIUS_M: float = 11.0
const BLAST_QUERY_MAX_RESULTS: int = 256

## Covers the fastest tweakable fire rate (0.1 s reload with the 3.2 s maximum flight time).
const SHELL_POOL_SIZE: int = 32
const BLAST_POOL_SIZE: int = 12
const CRATER_POOL_SIZE: int = 16
const GROUND_WAVE_POOL_SIZE: int = 8
const FIRE_BLOB_COUNT: int = 12
const SMOKE_BLOB_COUNT: int = 12
const DEBRIS_CHUNK_COUNT: int = 18
const FIRE_COLORS: Array[Color] = [Color("#FFF08A"), Color("#FFB020"), Color("#FF5A00"), Color("#DC2F02")]

static var _sphere_mesh: ArrayMesh
static var _chunk_mesh: ArrayMesh
static var _shell_band_mesh: TorusMesh
static var _sonic_cone_mesh: CylinderMesh
static var _shadow_disc_mesh: CylinderMesh
static var _glow_disc_mesh: CylinderMesh
static var _ground_wave_mesh: TorusMesh
static var _blast_ring_mesh: TorusMesh
static var _crater_outer_mesh: CylinderMesh
static var _crater_inner_mesh: CylinderMesh
static var _ember_process_material: ParticleProcessMaterial
static var _ember_mesh: BoxMesh
static var _lug_material: StandardMaterial3D
static var _debris_chunk_material: StandardMaterial3D
static var _trail_material: StandardMaterial3D

var _pool_root: Node3D
var _active_balls: Array[Dictionary] = []
var _free_balls: Array[Dictionary] = []
var _active_blasts: Array[Dictionary] = []
var _free_blasts: Array[Dictionary] = []
var _active_craters: Array[Dictionary] = []
var _free_craters: Array[Dictionary] = []
var _active_ground_waves: Array[Dictionary] = []
var _free_ground_waves: Array[Dictionary] = []


func _init() -> void:
	_ensure_shared_resources()


static func solve_parabola(p0: Vector3, p_end: Vector3, speed_mps: float, gravity_mps2: float, arc_bonus: float) -> Dictionary:
	var diff_xz: Vector3 = Vector3(p_end.x - p0.x, 0.0, p_end.z - p0.z)
	var dist_h: float = maxf(diff_xz.length(), 1.5)
	var dy: float = p_end.y - p0.y
	var spd: float = maxf(speed_mps, 15.0)
	var g: float = maxf(gravity_mps2, 4.0)
	var base_t: float = dist_h / spd
	var flight_t: float = clampf(base_t * (1.0 + maxf(arc_bonus, 0.0) * 0.08), 0.08, 3.2)
	var v_xz: Vector3 = diff_xz / flight_t
	var v_y: float = (dy + 0.5 * g * flight_t * flight_t) / flight_t
	return {
		"p0": p0,
		"p_end": p_end,
		"v0": Vector3(v_xz.x, v_y, v_xz.z),
		"gravity": g,
		"duration": flight_t,
	}


static func eval_parabola(traj: Dictionary, t: float) -> Vector3:
	var p0: Vector3 = traj["p0"]
	var v0: Vector3 = traj["v0"]
	var g: float = float(traj["gravity"])
	return p0 + v0 * t + Vector3(0.0, -0.5 * g * t * t, 0.0)


static func eval_parabola_vel(traj: Dictionary, t: float) -> Vector3:
	var v0: Vector3 = traj["v0"]
	var g: float = float(traj["gravity"])
	return v0 + Vector3(0.0, -g * t, 0.0)


static func make_faceted_mesh(src: PrimitiveMesh) -> ArrayMesh:
	var arrays: Array = src.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var out_v: PackedVector3Array = PackedVector3Array()
	var out_n: PackedVector3Array = PackedVector3Array()

	if indices.size() > 0:
		var tri_count: int = indices.size() / 3
		out_v.resize(tri_count * 3)
		out_n.resize(tri_count * 3)
		for t in range(tri_count):
			var i0: int = indices[t * 3]
			var i1: int = indices[t * 3 + 1]
			var i2: int = indices[t * 3 + 2]
			var v0: Vector3 = verts[i0]
			var v1: Vector3 = verts[i1]
			var v2: Vector3 = verts[i2]
			var n: Vector3 = (v2 - v0).cross(v1 - v0).normalized()
			if n.length_squared() < 0.001:
				n = Vector3.UP
			out_v[t * 3] = v0
			out_v[t * 3 + 1] = v1
			out_v[t * 3 + 2] = v2
			out_n[t * 3] = n
			out_n[t * 3 + 1] = n
			out_n[t * 3 + 2] = n
	else:
		out_v = verts
		out_n = arrays[Mesh.ARRAY_NORMAL]

	var new_arrays: Array = []
	new_arrays.resize(Mesh.ARRAY_MAX)
	new_arrays[Mesh.ARRAY_VERTEX] = out_v
	new_arrays[Mesh.ARRAY_NORMAL] = out_n
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new_arrays)
	return am


static func create_spark_burst(count: int, vmin: float, vmax: float, life: float) -> GPUParticles3D:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.96
	p.amount = count
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.direction = Vector3(0.0, 0.35, -1.0)
	pm.spread = 50.0
	pm.initial_velocity_min = vmin
	pm.initial_velocity_max = vmax
	pm.gravity = Vector3(0.0, -28.0, 0.0)
	pm.scale_min = 0.9
	pm.scale_max = 2.0
	var g: Gradient = Gradient.new()
	g.set_color(0, Color(1.0, 1.0, 0.90, 1.0))
	g.add_point(0.45, Color(1.0, 0.65, 0.10, 1.0))
	g.set_color(g.get_point_count() - 1, Color(0.9, 0.15, 0.0, 0.0))
	var gt: GradientTexture1D = GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.09, 0.78, 0.09)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = Color("#FFAE00")
	mat.emission_energy_multiplier = 10.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.material = mat
	p.draw_pass_1 = bm
	return p


static func _ensure_shared_resources() -> void:
	if _sphere_mesh != null:
		return
	var sp: SphereMesh = SphereMesh.new()
	sp.radius = 1.0
	sp.height = 2.0
	sp.radial_segments = 8
	sp.rings = 5
	_sphere_mesh = make_faceted_mesh(sp)

	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(0.42, 0.34, 0.48)
	_chunk_mesh = make_faceted_mesh(box)

	_shell_band_mesh = TorusMesh.new()
	_shell_band_mesh.inner_radius = 0.60
	_shell_band_mesh.outer_radius = 0.78
	_shell_band_mesh.rings = 10
	_shell_band_mesh.ring_segments = 5

	_sonic_cone_mesh = CylinderMesh.new()
	_sonic_cone_mesh.top_radius = 0.08
	_sonic_cone_mesh.bottom_radius = 1.65
	_sonic_cone_mesh.height = 2.75
	_sonic_cone_mesh.radial_segments = 10
	_sonic_cone_mesh.cap_bottom = false

	_shadow_disc_mesh = _make_disc_mesh(1.9, 1.9, 0.03, 14)
	_glow_disc_mesh = _make_disc_mesh(3.6, 3.6, 0.02, 16)
	_crater_outer_mesh = _make_disc_mesh(4.6, 4.9, 0.04, 10)
	_crater_inner_mesh = _make_disc_mesh(2.0, 2.2, 0.05, 8)

	_ground_wave_mesh = TorusMesh.new()
	_ground_wave_mesh.inner_radius = 0.72
	_ground_wave_mesh.outer_radius = 1.0
	_ground_wave_mesh.rings = 28
	_ground_wave_mesh.ring_segments = 6

	_blast_ring_mesh = TorusMesh.new()
	_blast_ring_mesh.inner_radius = 0.78
	_blast_ring_mesh.outer_radius = 1.0
	_blast_ring_mesh.rings = 32
	_blast_ring_mesh.ring_segments = 6

	_ember_process_material = ParticleProcessMaterial.new()
	_ember_process_material.direction = Vector3(0.0, 0.1, 1.0)
	_ember_process_material.spread = 35.0
	_ember_process_material.initial_velocity_min = 3.0
	_ember_process_material.initial_velocity_max = 11.0
	_ember_process_material.gravity = Vector3(0.0, -14.0, 0.0)
	_ember_process_material.scale_min = 0.6
	_ember_process_material.scale_max = 1.4
	var ember_gradient: Gradient = Gradient.new()
	ember_gradient.set_color(0, Color(1.0, 0.96, 0.72, 1.0))
	ember_gradient.add_point(0.5, Color(1.0, 0.52, 0.06, 1.0))
	ember_gradient.set_color(ember_gradient.get_point_count() - 1, Color(0.5, 0.1, 0.0, 0.0))
	var ember_ramp: GradientTexture1D = GradientTexture1D.new()
	ember_ramp.gradient = ember_gradient
	_ember_process_material.color_ramp = ember_ramp
	_ember_mesh = BoxMesh.new()
	_ember_mesh.size = Vector3(0.11, 0.11, 0.24)
	var ember_mat: StandardMaterial3D = StandardMaterial3D.new()
	ember_mat.vertex_color_use_as_albedo = true
	ember_mat.emission_enabled = true
	ember_mat.emission = Color("#FF9A18")
	ember_mat.emission_energy_multiplier = 9.0
	ember_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ember_mesh.material = ember_mat

	_lug_material = StandardMaterial3D.new()
	_lug_material.albedo_color = Color("#2C323E")
	_lug_material.metallic = 0.8
	_lug_material.roughness = 0.4

	_debris_chunk_material = StandardMaterial3D.new()
	_debris_chunk_material.albedo_color = Color("#2C3038")
	_debris_chunk_material.emission_enabled = true
	_debris_chunk_material.emission = Color("#FF6A00")
	_debris_chunk_material.emission_energy_multiplier = 3.5
	_debris_chunk_material.roughness = 0.6

	_trail_material = StandardMaterial3D.new()
	_trail_material.vertex_color_use_as_albedo = true
	_trail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


static func _make_disc_mesh(top_radius: float, bottom_radius: float, height: float, segments: int) -> CylinderMesh:
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = top_radius
	disc.bottom_radius = bottom_radius
	disc.height = height
	disc.radial_segments = segments
	return disc


## Unshaded transparent glow material. Every pool slot owns its copies because their alpha animates.
static func _make_glow_material(albedo: Color, emission: Color, energy: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.emission_enabled = true
	mat.emission = emission
	mat.emission_energy_multiplier = energy
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


## Node that holds every pooled effect of this cannon. Pools start over when the arena changes.
func _get_pool_root(arena: Node) -> Node3D:
	if is_instance_valid(_pool_root) and _pool_root.get_parent() == arena:
		return _pool_root
	if is_instance_valid(_pool_root):
		_pool_root.queue_free()
	for pool in [_active_balls, _free_balls, _active_blasts, _free_blasts, _active_craters, _free_craters, _active_ground_waves, _free_ground_waves]:
		(pool as Array).clear()
	_pool_root = Node3D.new()
	_pool_root.name = "GiantCannonVfx"
	arena.add_child(_pool_root)
	return _pool_root


## Releases arena-owned effect nodes when this cannon is unmounted or freed.
func dispose() -> void:
	if is_instance_valid(_pool_root):
		_pool_root.queue_free()
	_pool_root = null
	for pool in [_active_balls, _free_balls, _active_blasts, _free_blasts, _active_craters, _free_craters, _active_ground_waves, _free_ground_waves]:
		(pool as Array).clear()


## Next slot for a new effect: a free slot, the oldest active slot when the pool is at its limit,
## or an empty Dictionary when the caller has to build a new slot.
static func _take_slot(free_slots: Array[Dictionary], active_slots: Array[Dictionary], pool_size: int) -> Dictionary:
	if not free_slots.is_empty():
		return free_slots.pop_back()
	if active_slots.size() >= pool_size:
		return active_slots.pop_front()
	return {}


func spawn_firing_ground_wave(arena: Node, car_pos: Vector3) -> void:
	if arena == null:
		return
	var pool_root: Node3D = _get_pool_root(arena)
	var gw: Dictionary = _take_slot(_free_ground_waves, _active_ground_waves, GROUND_WAVE_POOL_SIZE)
	if gw.is_empty():
		var ring: MeshInstance3D = MeshInstance3D.new()
		ring.name = "MuzzleGroundOverpressure"
		ring.mesh = _ground_wave_mesh
		var rmat: StandardMaterial3D = _make_glow_material(Color(0.95, 0.88, 0.74, 0.72), Color("#FFE2A8"), 2.4)
		ring.material_override = rmat
		pool_root.add_child(ring, true)
		gw = {"node": ring, "mat": rmat}
	var node: MeshInstance3D = gw["node"]
	node.position = Vector3(car_pos.x, maxf(0.12, car_pos.y - 0.15), car_pos.z)
	node.scale = Vector3(2.2, 0.16, 2.2)
	node.visible = true
	(gw["mat"] as StandardMaterial3D).albedo_color.a = 0.72
	gw["age"] = 0.0
	gw["dur"] = 0.36
	_active_ground_waves.append(gw)


func spawn_cannonball(arena: Node, owner_car: DriftCar, traj: Dictionary) -> void:
	if arena == null or owner_car == null:
		return
	var pool_root: Node3D = _get_pool_root(arena)
	var rec: Dictionary = _take_slot(_free_balls, _active_balls, SHELL_POOL_SIZE)
	if rec.is_empty():
		rec = _build_shell_slot(pool_root)

	var pos: Vector3 = traj["p0"]
	var shell_root: Node3D = rec["body"]
	shell_root.visible = true
	shell_root.global_position = pos
	(rec["vis"] as Node3D).transform = Transform3D.IDENTITY
	(rec["spin"] as Node3D).rotation = Vector3.ZERO
	var bmat: StandardMaterial3D = rec["bmat"]
	bmat.emission = Color("#FF5A00")
	bmat.emission_energy_multiplier = 2.8
	(rec["band_mat"] as StandardMaterial3D).emission_energy_multiplier = 8.5
	(rec["sonic"] as Node3D).scale = Vector3.ONE
	var smat: StandardMaterial3D = rec["smat"]
	smat.emission_energy_multiplier = 4.5
	smat.albedo_color.a = 0.36
	var light: OmniLight3D = rec["light"]
	light.light_energy = 8.0
	light.omni_range = 16.0
	var embers: GPUParticles3D = rec["embers"]
	embers.amount_ratio = 0.50
	embers.restart()
	embers.emitting = true
	var shadow_root: Node3D = rec["shadow_root"]
	shadow_root.visible = true
	shadow_root.global_position = Vector3(pos.x, 0.08, pos.z)
	shadow_root.scale = Vector3.ONE
	(rec["sd_mat"] as StandardMaterial3D).albedo_color.a = 0.62
	var gd_mat: StandardMaterial3D = rec["gd_mat"]
	gd_mat.albedo_color.a = 0.34
	gd_mat.emission_energy_multiplier = 3.2
	(rec["trail_mesh"] as ImmediateMesh).clear_surfaces()
	(rec["trail_inst"] as Node3D).visible = true

	rec["traj"] = traj
	rec["pts"] = [pos]
	rec["age"] = 0.0
	rec["arena"] = arena
	rec["owner_car"] = owner_car
	_active_balls.append(rec)


func _build_shell_slot(pool_root: Node3D) -> Dictionary:
	var shell_root: Node3D = Node3D.new()
	shell_root.name = "GiantSiegeShell"
	pool_root.add_child(shell_root, true)

	# Visual pivot oriented along exact parabolic tangent each frame (distance-scaled!)
	var vis: Node3D = Node3D.new()
	vis.name = "ShellVisual"
	shell_root.add_child(vis)

	# Tumbling inner spin node (heavy cast-iron siege bomb + dual glowing bands + armor lugs)
	var spin_node: Node3D = Node3D.new()
	spin_node.name = "ShellTumbleNode"
	vis.add_child(spin_node)

	var shell_mi: MeshInstance3D = MeshInstance3D.new()
	shell_mi.mesh = _sphere_mesh
	shell_mi.scale = Vector3(0.72, 0.72, 0.86)
	var bmat: StandardMaterial3D = StandardMaterial3D.new()
	bmat.albedo_color = Color("#1B1F28")
	bmat.roughness = 0.34
	bmat.metallic = 0.85
	bmat.emission_enabled = true
	bmat.emission = Color("#FF5A00")
	bmat.emission_energy_multiplier = 2.8
	shell_mi.material_override = bmat
	spin_node.add_child(shell_mi)

	# Dual crossed incandescent plasma iron bands around bulky shell (makes tumbling super readable!)
	var band_mat: StandardMaterial3D = StandardMaterial3D.new()
	band_mat.albedo_color = Color(1.0, 0.92, 0.55, 1.0)
	band_mat.emission_enabled = true
	band_mat.emission = Color("#FFAE00")
	band_mat.emission_energy_multiplier = 8.5
	band_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for rot_deg in [Vector3(90.0, 0.0, 0.0), Vector3(0.0, 90.0, 0.0)]:
		var band: MeshInstance3D = MeshInstance3D.new()
		band.mesh = _shell_band_mesh
		band.rotation_degrees = rot_deg
		band.material_override = band_mat
		spin_node.add_child(band)

	# 4 forged iron rivet lugs on shell equator for unmistakable tumbling silhouette
	for li in range(4):
		var a: float = (float(li) / 4.0) * TAU
		var lug: MeshInstance3D = MeshInstance3D.new()
		lug.mesh = _chunk_mesh
		lug.scale = Vector3(0.42, 0.42, 0.42)
		lug.position = Vector3(cos(a) * 0.74, sin(a) * 0.74, 0.0)
		lug.material_override = _lug_material
		spin_node.add_child(lug)

	# Translucent Mach air-compression shock cone hugging the nose!
	var sonic: MeshInstance3D = MeshInstance3D.new()
	sonic.mesh = _sonic_cone_mesh
	sonic.rotation_degrees.x = -90.0
	sonic.position = Vector3(0.0, 0.0, 0.72)
	var smat: StandardMaterial3D = _make_glow_material(Color(1.0, 0.94, 0.78, 0.36), Color("#FFD68A"), 4.5)
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED
	sonic.material_override = smat
	vis.add_child(sonic)

	# Dynamic flight light illuminating track & walls as shell screams past
	var flight_light: OmniLight3D = OmniLight3D.new()
	flight_light.light_color = Color("#FF8C24")
	flight_light.light_energy = 8.0
	flight_light.omni_range = 16.0
	vis.add_child(flight_light)

	# Live shedding ember sparks behind the flying shell (intensifies during dive!)
	var embers: GPUParticles3D = GPUParticles3D.new()
	embers.amount = 42
	embers.lifetime = 0.38
	embers.local_coords = false
	embers.process_material = _ember_process_material
	embers.draw_pass_1 = _ember_mesh
	vis.add_child(embers)

	# Ground swooping shadow + fiery red-orange reflection sweeping beneath the flying shell!
	var shadow_root: Node3D = Node3D.new()
	shadow_root.name = "ShellGroundShadow"
	pool_root.add_child(shadow_root, true)

	var shadow_disc: MeshInstance3D = MeshInstance3D.new()
	shadow_disc.mesh = _shadow_disc_mesh
	var sd_mat: StandardMaterial3D = StandardMaterial3D.new()
	sd_mat.albedo_color = Color(0.02, 0.03, 0.05, 0.62)
	sd_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sd_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_disc.material_override = sd_mat
	shadow_disc.extra_cull_margin = 16384.0
	shadow_root.add_child(shadow_disc)

	var glow_disc: MeshInstance3D = MeshInstance3D.new()
	glow_disc.mesh = _glow_disc_mesh
	glow_disc.position = Vector3(0.0, -0.008, 0.0)
	var gd_mat: StandardMaterial3D = _make_glow_material(Color(1.0, 0.42, 0.06, 0.34), Color("#FF5A00"), 3.2)
	glow_disc.material_override = gd_mat
	glow_disc.extra_cull_margin = 16384.0
	shadow_root.add_child(glow_disc)

	# Dual crossed ribbon trails (visible from all camera angles!)
	var trail_mesh: ImmediateMesh = ImmediateMesh.new()
	var trail_inst: MeshInstance3D = MeshInstance3D.new()
	trail_inst.name = "SiegeShellRibbonTrail"
	trail_inst.mesh = trail_mesh
	trail_inst.extra_cull_margin = 16384.0
	trail_inst.ignore_occlusion_culling = true
	trail_inst.material_override = _trail_material
	pool_root.add_child(trail_inst, true)

	return {
		"body": shell_root,
		"vis": vis,
		"spin": spin_node,
		"bmat": bmat,
		"band_mat": band_mat,
		"sonic": sonic,
		"smat": smat,
		"light": flight_light,
		"embers": embers,
		"shadow_root": shadow_root,
		"sd_mat": sd_mat,
		"gd_mat": gd_mat,
		"trail_mesh": trail_mesh,
		"trail_inst": trail_inst,
	}


func _release_ball(rec: Dictionary) -> void:
	(rec["body"] as Node3D).visible = false
	(rec["shadow_root"] as Node3D).visible = false
	(rec["trail_inst"] as Node3D).visible = false
	(rec["trail_mesh"] as ImmediateMesh).clear_surfaces()
	(rec["embers"] as GPUParticles3D).emitting = false
	rec["owner_car"] = null
	rec["arena"] = null
	_free_balls.append(rec)


func update(delta: float, target_cam: DriftCamera) -> void:
	if not is_instance_valid(_pool_root):
		return
	_update_ground_waves(delta)
	_update_projectiles(delta, target_cam)
	_update_blasts(delta)
	_update_craters(delta)


func _update_ground_waves(delta: float) -> void:
	for i in range(_active_ground_waves.size() - 1, -1, -1):
		var gw: Dictionary = _active_ground_waves[i]
		gw["age"] = float(gw["age"]) + delta
		var t: float = float(gw["age"]) / float(gw["dur"])
		var n: MeshInstance3D = gw["node"]
		if t >= 1.0:
			n.visible = false
			_active_ground_waves.remove_at(i)
			_free_ground_waves.append(gw)
			continue
		var s: float = lerpf(2.2, 11.5, pow(t, 0.45))
		n.scale = Vector3(s, lerpf(0.24, 0.05, t), s)
		(gw["mat"] as StandardMaterial3D).albedo_color.a = (1.0 - t) * 0.72


func _update_projectiles(delta: float, target_cam: DriftCamera) -> void:
	for i in range(_active_balls.size() - 1, -1, -1):
		var rec: Dictionary = _active_balls[i]
		var shell_root: Node3D = rec["body"]

		var traj: Dictionary = rec["traj"]
		var dur: float = float(traj["duration"])
		var prev_age: float = float(rec["age"])
		var next_age: float = prev_age + delta
		rec["age"] = next_age

		var prev_pos: Vector3 = eval_parabola(traj, prev_age)
		var next_pos: Vector3 = eval_parabola(traj, minf(next_age, dur))
		var vel: Vector3 = eval_parabola_vel(traj, minf(next_age, dur))

		# Check segment raycast along the exact parabola so obstacles/walls detonate immediately
		var owner_car: DriftCar = rec["owner_car"]
		if not is_instance_valid(owner_car):
			owner_car = null
		var hit_pos: Vector3 = next_pos
		var hit_something: bool = next_age >= dur
		if not hit_something and prev_age > 0.03 and owner_car != null and owner_car.get_world_3d() != null:
			var space: PhysicsDirectSpaceState3D = owner_car.get_world_3d().direct_space_state
			if space != null and prev_pos.distance_squared_to(next_pos) > 0.0004:
				var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(prev_pos, next_pos, SHELL_HIT_MASK)
				q.exclude = [owner_car.get_rid()]
				var hit: Dictionary = space.intersect_ray(q)
				if not hit.is_empty():
					hit_pos = hit["position"]
					hit_something = true

		shell_root.global_position = hit_pos
		var vis: Node3D = rec["vis"]
		var flight_u: float = clampf(next_age / maxf(dur, 0.05), 0.0, 1.0)
		# Dive-phase superheating (ramps up aggressively once shell crests apex & dives toward ground!)
		var dive_heat: float = clampf((flight_u - 0.36) / 0.64, 0.0, 1.0)
		if vel.y < 0.0:
			dive_heat = clampf(dive_heat + 0.18, 0.0, 1.0)

		if vel.length_squared() > 4.0:
			var look_target: Vector3 = hit_pos + vel.normalized()
			if absf(vel.normalized().dot(Vector3.UP)) < 0.98:
				vis.look_at(look_target, Vector3.UP)

			# Distance-adaptive anti-shrink scale so shell stays bold & intimidating even 100m away!
			var dist_scale: float = 1.0
			if target_cam != null:
				var cam_dist: float = target_cam.global_position.distance_to(hit_pos)
				dist_scale = clampf(1.0 + maxf(0.0, cam_dist - 16.0) * 0.012, 1.0, 2.35)
			vis.scale = Vector3.ONE * dist_scale

			# Heavy tumbling spin on the cast-iron bomb core
			var spin_node: Node3D = rec["spin"]
			spin_node.rotation += Vector3(13.5, 4.4, 8.6) * delta

			# Dive superheating: core shifts molten orange -> white-hot, Mach cone & embers flare!
			var bmat: StandardMaterial3D = rec["bmat"]
			bmat.emission = Color("#FF5A00").lerp(Color("#FFF099"), dive_heat * 0.72)
			bmat.emission_energy_multiplier = lerpf(2.8, 13.5, dive_heat)
			(rec["band_mat"] as StandardMaterial3D).emission_energy_multiplier = lerpf(8.5, 18.0, dive_heat)
			var sonic: MeshInstance3D = rec["sonic"]
			var pulse: float = (1.0 + sin(next_age * 52.0) * 0.10) * lerpf(1.0, 1.48, dive_heat)
			sonic.scale = Vector3(pulse, lerpf(1.0, 1.32, dive_heat), pulse)
			var smat: StandardMaterial3D = rec["smat"]
			smat.emission_energy_multiplier = lerpf(4.5, 11.5, dive_heat)
			smat.albedo_color.a = lerpf(0.32, 0.62, dive_heat)
			var light: OmniLight3D = rec["light"]
			light.light_energy = lerpf(8.0, 24.0, dive_heat)
			light.omni_range = lerpf(16.0, 26.0, dive_heat)
			(rec["embers"] as GPUParticles3D).amount_ratio = lerpf(0.50, 1.0, dive_heat)

		# Ground swooping shadow & fiery red-orange under-glow sweeping beneath the shell!
		var shadow_root: Node3D = rec["shadow_root"]
		var g_y: float = 0.0
		if owner_car != null and owner_car.get_world_3d() != null:
			var spc: PhysicsDirectSpaceState3D = owner_car.get_world_3d().direct_space_state
			if spc != null:
				var dq: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					Vector3(hit_pos.x, hit_pos.y + 1.0, hit_pos.z),
					Vector3(hit_pos.x, hit_pos.y - 120.0, hit_pos.z),
					LAYER_TRACK
				)
				var dh: Dictionary = spc.intersect_ray(dq)
				if not dh.is_empty():
					g_y = (dh["position"] as Vector3).y
		var alt: float = maxf(0.0, hit_pos.y - g_y)
		var alt_t: float = clampf(1.0 - alt / 45.0, 0.18, 1.0)
		shadow_root.global_position = Vector3(hit_pos.x, g_y + 0.08, hit_pos.z)
		var sh_scale: float = lerpf(1.65, 0.92, alt_t) * lerpf(1.0, 1.35, dive_heat)
		shadow_root.scale = Vector3(sh_scale, 1.0, sh_scale)
		(rec["sd_mat"] as StandardMaterial3D).albedo_color.a = clampf(alt_t * 0.72, 0.18, 0.74)
		var gd_mat: StandardMaterial3D = rec["gd_mat"]
		gd_mat.albedo_color.a = clampf(alt_t * lerpf(0.28, 0.62, dive_heat), 0.10, 0.65)
		gd_mat.emission_energy_multiplier = lerpf(2.8, 8.5, dive_heat)

		var pts: Array = rec["pts"]
		if pts.is_empty() or (pts[pts.size() - 1] as Vector3).distance_to(hit_pos) > 0.32:
			pts.append(hit_pos)
			while pts.size() > 36:
				pts.pop_front()
			_rebuild_crossed_ribbon(rec["trail_mesh"] as ImmediateMesh, pts)

		if hit_something:
			var arena: Node = rec["arena"]
			var exp_r: float = float(traj.get("explosion_radius", EXPLOSION_RADIUS_M))
			var exp_imp: float = float(traj.get("explosion_impulse", EXPLOSION_IMPULSE))
			var exp_dmg: float = float(traj.get("damage", 85.0))
			_spawn_siege_explosion(arena, target_cam, hit_pos, exp_r)
			_spawn_scorch_crater(arena, hit_pos)
			_apply_explosion_impulse(arena, owner_car, hit_pos, exp_r, exp_imp, exp_dmg)
			_active_balls.remove_at(i)
			_release_ball(rec)


func _rebuild_crossed_ribbon(im: ImmediateMesh, pts: Array) -> void:
	im.clear_surfaces()
	if pts.size() < 2:
		return
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in range(pts.size() - 1):
		var p0: Vector3 = pts[j]
		var p1: Vector3 = pts[j + 1]
		var t: float = float(j + 1) / float(pts.size())
		var dir: Vector3 = (p1 - p0).normalized()
		var side_h: Vector3 = dir.cross(Vector3.UP)
		if side_h.length_squared() < 0.01:
			side_h = Vector3.RIGHT
		side_h = side_h.normalized()
		var side_v: Vector3 = side_h.cross(dir).normalized()

		# Bright core plasma trail + smoky fading tail
		var hw: float = lerpf(0.08, 0.56, pow(t, 0.7))
		var col: Color
		if t > 0.55:
			var kt: float = (t - 0.55) / 0.45
			col = Color(1.0, lerpf(0.55, 0.96, kt), lerpf(0.12, 0.65, kt), t * 0.95)
		else:
			var st: float = t / 0.55
			col = Color(lerpf(0.18, 0.95, st), lerpf(0.18, 0.42, st), lerpf(0.20, 0.08, st), st * 0.78)

		for axis in [side_h * hw, side_v * hw]:
			im.surface_set_color(col)
			im.surface_add_vertex(p0 - axis)
			im.surface_add_vertex(p0 + axis)
			im.surface_add_vertex(p1 + axis)
			im.surface_add_vertex(p0 - axis)
			im.surface_add_vertex(p1 + axis)
			im.surface_add_vertex(p1 - axis)
	im.surface_end()


func _spawn_siege_explosion(arena: Node, target_cam: DriftCamera, center: Vector3, exp_radius: float = EXPLOSION_RADIUS_M) -> void:
	if arena == null:
		return
	var pool_root: Node3D = _get_pool_root(arena)
	var b: Dictionary = _take_slot(_free_blasts, _active_blasts, BLAST_POOL_SIZE)
	if b.is_empty():
		b = _build_blast_slot(pool_root)

	var root: Node3D = b["root"]
	root.position = center
	root.visible = true
	# Fresh random fireball / smoke / debris layout for every detonation
	var fire_blobs: Array = b["fire"]
	for i in range(fire_blobs.size()):
		var fb: Dictionary = fire_blobs[i]
		(fb["node"] as Node3D).rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		var ang: float = (float(i) / float(FIRE_BLOB_COUNT)) * TAU + randf_range(-0.22, 0.22)
		fb["dir"] = Vector3(cos(ang), randf_range(0.28, 1.35), sin(ang)).normalized()
		fb["dist"] = randf_range(2.2, 6.2)
		fb["max_scale"] = randf_range(2.4, 4.6)
	var smoke_blobs: Array = b["smoke"]
	for i in range(smoke_blobs.size()):
		var sb: Dictionary = smoke_blobs[i]
		(sb["node"] as Node3D).rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		var ang: float = (float(i) / float(SMOKE_BLOB_COUNT)) * TAU + randf_range(-0.18, 0.18)
		var is_cap: bool = i >= 4
		sb["dir"] = Vector3(cos(ang) * (1.05 if is_cap else 0.42), 1.65 if is_cap else 0.72, sin(ang) * (1.05 if is_cap else 0.42))
		sb["dist"] = randf_range(4.8, 9.5) if is_cap else randf_range(2.2, 4.4)
		sb["max_scale"] = randf_range(2.8, 4.8)
	for ch in b["chunks"]:
		var chunk_node: Node3D = ch["node"]
		chunk_node.position = Vector3.ZERO
		chunk_node.rotation = Vector3.ZERO
		chunk_node.scale = Vector3.ONE * randf_range(0.55, 1.35)
		var chunk_ang: float = randf() * TAU
		var spd: float = randf_range(12.0, 30.0)
		ch["pos"] = Vector3(0.0, 0.4, 0.0)
		ch["vel"] = Vector3(cos(chunk_ang) * spd, randf_range(10.0, 24.0), sin(chunk_ang) * spd)
		ch["rot_vel"] = Vector3(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))
	var ring_y: float = 0.18 - center.y + maxf(0.0, center.y - 0.5)
	for ring_key in ["ring_outer", "ring_inner"]:
		var ring: MeshInstance3D = b[ring_key]
		ring.position = Vector3(0.0, ring_y, 0.0)
		ring.scale = Vector3(1.0, 0.20, 1.0)
	var shrapnel: GPUParticles3D = b["shrapnel"]
	shrapnel.restart()
	shrapnel.emitting = true
	(b["light"] as OmniLight3D).light_energy = 38.0
	b["floor_y"] = -center.y + 0.16
	b["exp_radius"] = exp_radius
	b["age"] = 0.0
	b["dur"] = 1.65
	_active_blasts.append(b)

	if target_cam != null:
		var cam_dist: float = target_cam.global_position.distance_to(center)
		target_cam.trigger_shake(clampf(0.88 - cam_dist * 0.008, 0.18, 0.82))
		target_cam.trigger_fov_kick(clampf(4.2 - cam_dist * 0.04, 0.8, 3.8))


func _build_blast_slot(pool_root: Node3D) -> Dictionary:
	var root: Node3D = Node3D.new()
	root.name = "SiegeCannonExplosion"
	pool_root.add_child(root, true)

	# 1. Blinding white-hot flash core
	var flash_mat: StandardMaterial3D = _make_glow_material(Color(1.0, 0.98, 0.90, 1.0), Color("#FFF8D6"), 18.0)
	var flash_orb: MeshInstance3D = MeshInstance3D.new()
	flash_orb.mesh = _sphere_mesh
	flash_orb.material_override = flash_mat
	root.add_child(flash_orb)

	# 2. Expanding 3D spherical pressure shockwave dome!
	var dome_mat: StandardMaterial3D = _make_glow_material(Color(1.0, 0.92, 0.72, 0.52), Color("#FFE3A3"), 5.0)
	dome_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dome: MeshInstance3D = MeshInstance3D.new()
	dome.mesh = _sphere_mesh
	dome.material_override = dome_mat
	root.add_child(dome)

	# 3. 12-sphere multi-tone faceted fireball cluster
	var fire_blobs: Array[Dictionary] = []
	for i in range(FIRE_BLOB_COUNT):
		var base_c: Color = FIRE_COLORS[i % FIRE_COLORS.size()]
		var fm: StandardMaterial3D = _make_glow_material(base_c, base_c, 8.5 if i < 5 else 5.2)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = _sphere_mesh
		mi.material_override = fm
		root.add_child(mi)
		fire_blobs.append({"node": mi, "mat": fm})

	# 4. 12-sphere towering dark mushroom smoke cloud
	var smoke_blobs: Array[Dictionary] = []
	for i in range(SMOKE_BLOB_COUNT):
		var sm: StandardMaterial3D = StandardMaterial3D.new()
		sm.albedo_color = Color(0.15, 0.16, 0.19, 0.90)
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.roughness = 1.0
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = _sphere_mesh
		mi.material_override = sm
		root.add_child(mi)
		smoke_blobs.append({"node": mi, "mat": sm})

	# 5. Dual ground shockwave rings
	var ring_outer: MeshInstance3D = _make_ground_ring(root, Color(1.0, 0.98, 0.88, 0.96), 8.0)
	var ring_inner: MeshInstance3D = _make_ground_ring(root, Color(1.0, 0.52, 0.05, 0.95), 9.5)

	# 6. 18 bouncing glowing rock/metal debris chunks!
	var chunks: Array[Dictionary] = []
	for i in range(DEBRIS_CHUNK_COUNT):
		var cmi: MeshInstance3D = MeshInstance3D.new()
		cmi.mesh = _chunk_mesh
		cmi.material_override = _debris_chunk_material
		root.add_child(cmi)
		chunks.append({"node": cmi})

	# 7. 72 flying fiery shrapnel sparks
	var shrapnel: GPUParticles3D = create_spark_burst(72, 18.0, 46.0, 1.10)
	var spm: ParticleProcessMaterial = shrapnel.process_material as ParticleProcessMaterial
	spm.direction = Vector3(0.0, 1.0, 0.0)
	spm.spread = 84.0
	root.add_child(shrapnel)

	# 8. High-energy blast OmniLight
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = Color("#FFB03B")
	light.light_energy = 38.0
	light.omni_range = 46.0
	root.add_child(light)

	return {
		"root": root,
		"flash": flash_orb,
		"flash_mat": flash_mat,
		"dome": dome,
		"dome_mat": dome_mat,
		"fire": fire_blobs,
		"smoke": smoke_blobs,
		"chunks": chunks,
		"ring_outer": ring_outer,
		"ring_inner": ring_inner,
		"shrapnel": shrapnel,
		"light": light,
	}


func _spawn_scorch_crater(arena: Node, center: Vector3) -> void:
	if arena == null:
		return
	var pool_root: Node3D = _get_pool_root(arena)
	var c: Dictionary = _take_slot(_free_craters, _active_craters, CRATER_POOL_SIZE)
	if c.is_empty():
		var crater_root: Node3D = Node3D.new()
		crater_root.name = "CannonScorchCrater"
		pool_root.add_child(crater_root, true)

		# Outer charred scorch polygon
		var outer: MeshInstance3D = MeshInstance3D.new()
		outer.mesh = _crater_outer_mesh
		var omat: StandardMaterial3D = StandardMaterial3D.new()
		omat.albedo_color = Color(0.08, 0.08, 0.09, 0.82)
		omat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		omat.roughness = 1.0
		outer.material_override = omat
		crater_root.add_child(outer)

		# Inner glowing magma core (cools down over time!)
		var inner: MeshInstance3D = MeshInstance3D.new()
		inner.mesh = _crater_inner_mesh
		inner.position = Vector3(0.0, 0.015, 0.0)
		var imat: StandardMaterial3D = _make_glow_material(Color(1.0, 0.45, 0.05, 0.90), Color("#FF5400"), 6.5)
		inner.material_override = imat
		crater_root.add_child(inner)
		c = {"root": crater_root, "omat": omat, "imat": imat}

	var root: Node3D = c["root"]
	root.position = Vector3(center.x, maxf(0.05, center.y - 0.42), center.z)
	root.visible = true
	(c["omat"] as StandardMaterial3D).albedo_color.a = 0.82
	var imat_reset: StandardMaterial3D = c["imat"]
	imat_reset.albedo_color.a = 0.90
	imat_reset.emission_energy_multiplier = 6.5
	c["age"] = 0.0
	c["dur"] = 7.5
	_active_craters.append(c)


func _update_craters(delta: float) -> void:
	for i in range(_active_craters.size() - 1, -1, -1):
		var c: Dictionary = _active_craters[i]
		c["age"] = float(c["age"]) + delta
		var t: float = float(c["age"]) / float(c["dur"])
		if t >= 1.0:
			(c["root"] as Node3D).visible = false
			_active_craters.remove_at(i)
			_free_craters.append(c)
			continue
		var imat: StandardMaterial3D = c["imat"]
		var heat_t: float = clampf(1.0 - t * 2.2, 0.0, 1.0)
		imat.emission_energy_multiplier = heat_t * 6.5
		imat.albedo_color.a = heat_t * 0.90
		var fade_t: float = clampf((t - 0.65) / 0.35, 0.0, 1.0)
		(c["omat"] as StandardMaterial3D).albedo_color.a = (1.0 - fade_t) * 0.82


func _update_blasts(delta: float) -> void:
	for i in range(_active_blasts.size() - 1, -1, -1):
		var b: Dictionary = _active_blasts[i]
		b["age"] = float(b["age"]) + delta
		var age: float = float(b["age"])
		var dur: float = float(b["dur"])
		if age >= dur:
			(b["root"] as Node3D).visible = false
			(b["shrapnel"] as GPUParticles3D).emitting = false
			_active_blasts.remove_at(i)
			_free_blasts.append(b)
			continue

		# 1. White-hot flash (0 -> 0.18s)
		var tf: float = clampf(age / 0.18, 0.0, 1.0)
		var flash: MeshInstance3D = b["flash"]
		flash.visible = tf < 1.0
		flash.scale = Vector3.ONE * lerpf(1.6, 7.2, pow(tf, 0.38))
		(b["flash_mat"] as StandardMaterial3D).albedo_color.a = (1.0 - tf)

		# 2. Expanding 3D spherical pressure dome (0 -> 0.34s)
		var exp_r: float = float(b.get("exp_radius", EXPLOSION_RADIUS_M))
		var td: float = clampf(age / 0.34, 0.0, 1.0)
		var dome: MeshInstance3D = b["dome"]
		dome.visible = td < 1.0
		dome.scale = Vector3.ONE * lerpf(1.5, exp_r * 0.92, pow(td, 0.42))
		(b["dome_mat"] as StandardMaterial3D).albedo_color.a = (1.0 - td) * (1.0 - td) * 0.52

		# 3. Billowing fireball cluster (0 -> 0.78s)
		var t_fire: float = clampf(age / 0.78, 0.0, 1.0)
		for fb in b["fire"]:
			var n: MeshInstance3D = fb["node"]
			var m: StandardMaterial3D = fb["mat"]
			n.visible = t_fire < 1.0
			var grow: float = pow(t_fire, 0.40)
			n.position = (fb["dir"] as Vector3) * (float(fb["dist"]) * grow)
			n.scale = Vector3.ONE * lerpf(0.7, float(fb["max_scale"]), grow) * (1.0 - t_fire * 0.32)
			m.albedo_color.a = (1.0 - t_fire * t_fire) * 0.96

		# 4. Towering mushroom smoke cloud (0.06s -> dur)
		var t_smk: float = clampf((age - 0.06) / (dur - 0.06), 0.0, 1.0)
		for sb in b["smoke"]:
			var n: MeshInstance3D = sb["node"]
			var m: StandardMaterial3D = sb["mat"]
			var rise: float = pow(t_smk, 0.56)
			n.position = (sb["dir"] as Vector3) * (float(sb["dist"]) * rise)
			n.scale = Vector3.ONE * lerpf(0.8, float(sb["max_scale"]), rise)
			m.albedo_color.a = clampf((1.0 - t_smk) * 0.90, 0.0, 0.90)

		# 5. Bouncing molten rock/metal debris chunks
		var floor_y: float = float(b["floor_y"])
		for ch in b["chunks"]:
			var cn: MeshInstance3D = ch["node"]
			var cpos: Vector3 = ch["pos"]
			var cvel: Vector3 = ch["vel"]
			cvel.y -= 32.0 * delta
			cpos += cvel * delta
			if cpos.y < floor_y:
				cpos.y = floor_y
				cvel.y = absf(cvel.y) * 0.42
				cvel.x *= 0.72
				cvel.z *= 0.72
			ch["pos"] = cpos
			ch["vel"] = cvel
			cn.position = cpos
			cn.rotation += (ch["rot_vel"] as Vector3) * delta
			var shrink: float = clampf(1.0 - (age / dur) * 0.75, 0.05, 1.0)
			cn.scale = Vector3.ONE * shrink

		# 6. Dual ground shockwave rings (0 -> 0.58s)
		var t_ring: float = clampf(age / 0.58, 0.0, 1.0)
		var ro: MeshInstance3D = b["ring_outer"]
		var ri: MeshInstance3D = b["ring_inner"]
		ro.visible = t_ring < 1.0
		ri.visible = t_ring < 1.0
		var so: float = lerpf(1.5, exp_r * 1.25, pow(t_ring, 0.44))
		var si: float = lerpf(1.0, exp_r * 0.78, pow(t_ring, 0.48))
		ro.scale = Vector3(so, 0.28, so)
		ri.scale = Vector3(si, 0.34, si)
		(ro.material_override as StandardMaterial3D).albedo_color.a = (1.0 - t_ring) * 0.96
		(ri.material_override as StandardMaterial3D).albedo_color.a = (1.0 - t_ring) * 0.95

		# 7. Blast light decay
		var light: OmniLight3D = b["light"]
		light.light_energy = maxf(0.0, (1.0 - age / 0.52) * 38.0)


func _apply_explosion_impulse(arena: Node, owner_car: DriftCar, center: Vector3, exp_radius: float = EXPLOSION_RADIUS_M, exp_impulse: float = EXPLOSION_IMPULSE, exp_damage: float = 85.0) -> void:
	if arena == null or owner_car == null:
		return
	for rb in _query_blast_bodies(owner_car, center, maxf(exp_radius, SELF_BLAST_RADIUS_M)):
		# Falloff uses the body origin, so a body is only hit when its origin is inside the radius.
		var diff: Vector3 = rb.global_position - center
		var dist: float = diff.length()
		if rb == owner_car:
			# Self blast shockwave if detonated at close range (< 11m)
			if dist < SELF_BLAST_RADIUS_M and dist > 0.1:
				var self_f: float = 1.0 - (dist / SELF_BLAST_RADIUS_M)
				var sdir: Vector3 = (diff.normalized() + Vector3(0.0, 0.45, 0.0)).normalized()
				rb.apply_central_impulse(sdir * owner_car.mass * 5.2 * self_f)
			continue
		if dist < exp_radius:
			rb.sleeping = false
			var falloff: float = 1.0 - (dist / exp_radius)
			var dir: Vector3 = (diff.normalized() + Vector3(0.0, 1.25, 0.0)).normalized()
			# Mass-aware blast scaling so both light cubes AND heavy target cars fly dramatically!
			var mass_scale: float = maxf(1.0, rb.mass / 24.0)
			rb.apply_central_impulse(dir * exp_impulse * mass_scale * falloff)
			rb.apply_torque_impulse(Vector3(randf_range(-24.0, 24.0), randf_range(-24.0, 24.0), randf_range(-24.0, 24.0)) * mass_scale * falloff)
			if rb is DriftCar:
				(rb as DriftCar).apply_blast_damage(center, exp_radius, exp_damage)


## Every vehicle / dynamic-prop rigid body overlapping the blast sphere, wherever it sits in the scene tree.
## A body made of several shapes is returned once.
func _query_blast_bodies(owner_car: DriftCar, center: Vector3, radius: float) -> Array[RigidBody3D]:
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = radius
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, center)
	query.collision_mask = BLAST_QUERY_MASK
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var space: PhysicsDirectSpaceState3D = owner_car.get_world_3d().direct_space_state
	var bodies: Array[RigidBody3D] = []
	for hit in space.intersect_shape(query, BLAST_QUERY_MAX_RESULTS):
		var rb: RigidBody3D = hit["collider"] as RigidBody3D
		if rb != null and not bodies.has(rb):
			bodies.append(rb)
	return bodies


func _make_ground_ring(parent: Node3D, col: Color, emit_power: float) -> MeshInstance3D:
	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.mesh = _blast_ring_mesh
	ring.material_override = _make_glow_material(col, Color(col.r, col.g, col.b), emit_power)
	parent.add_child(ring)
	return ring
