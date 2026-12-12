class_name VehicleVfx
extends Node3D

## DriftCar effects (the VehicleVfx node of scenes/vehicles/drift_car.tscn): rear tire smoke,
## impact sparks with a flash orb and light, engine damage smoke and world-space rear skidmarks.
## The emitters are saved in the scene. Skidmarks are a fixed-capacity ring buffer of quads that
## is rebuilt into one ArrayMesh at most SKID_REBUILD_HZ times per second (single draw call).

const SKID_CAPACITY: int = 480 ## Quads shared by both rear wheels (oldest are overwritten).
const SKID_LIFETIME_SEC: float = 14.0
const SKID_REBUILD_HZ: float = 30.0
const SKID_EXPIRE_INTERVAL_SEC: float = 0.10
const SKID_MIN_STEP_M: float = 0.38
const SKID_MAX_JOIN_M: float = 5.5
const SKID_RUBBER_COLOR: Color = Color(0.035, 0.04, 0.048, 1.0)
const IMPACT_FLASH_SEC: float = 0.12

@onready var _smoke_left: GPUParticles3D = $TireSmokeLeft
@onready var _smoke_right: GPUParticles3D = $TireSmokeRight
@onready var _engine_smoke: GPUParticles3D = $EngineDamageSmoke
@onready var _impact_sparks: GPUParticles3D = $ImpactSparks
@onready var _impact_burst_orb: MeshInstance3D = $ImpactSparkOrb
@onready var _impact_flash: OmniLight3D = $ImpactFlashLight
@onready var _skid_mesh_inst: MeshInstance3D = $SkidmarkRibbons

var _car: DriftCar
var _impact_flash_timer: float = 0.0

# Skid quad ring buffer: quad q uses corners[q*4 .. q*4+3] = a0, a1, b0, b1 (a = older edge),
# v/alpha[q*2 .. q*2+1] for its two edges and born_sec[q].
var _skid_corners: PackedVector3Array = PackedVector3Array()
var _skid_v: PackedFloat32Array = PackedFloat32Array()
var _skid_alpha: PackedFloat32Array = PackedFloat32Array()
var _skid_born_sec: PackedFloat32Array = PackedFloat32Array()
var _skid_oldest: int = 0
var _skid_count: int = 0
# Preallocated mesh streams (6 vertices per quad), handed to the ArrayMesh on rebuild.
var _skid_mesh: ArrayMesh = ArrayMesh.new()
var _mesh_verts: PackedVector3Array = PackedVector3Array()
var _mesh_colors: PackedColorArray = PackedColorArray()
var _mesh_uvs: PackedVector2Array = PackedVector2Array()
var _mesh_written_quads: int = 0
var _skid_dirty: bool = false
var _skid_rebuild_wait: float = 0.0
var _skid_expire_tick: float = 0.0
var _skid_time_sec: float = 0.0
# Ribbon continuation per rear wheel (index 0 = rear-left, 1 = rear-right).
var _trail_active: Array[bool] = [false, false]
var _trail_last_pos: PackedVector3Array = PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _trail_edge_0: PackedVector3Array = PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _trail_edge_1: PackedVector3Array = PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _trail_alpha: PackedFloat32Array = PackedFloat32Array([0.0, 0.0])
var _trail_v: PackedFloat32Array = PackedFloat32Array([0.0, 0.0])


func setup(car: DriftCar) -> void:
	_car = car
	_skid_corners.resize(SKID_CAPACITY * 4)
	_skid_v.resize(SKID_CAPACITY * 2)
	_skid_alpha.resize(SKID_CAPACITY * 2)
	_skid_born_sec.resize(SKID_CAPACITY)
	_mesh_verts.resize(SKID_CAPACITY * 6)
	_mesh_colors.resize(SKID_CAPACITY * 6)
	_mesh_uvs.resize(SKID_CAPACITY * 6)
	_skid_mesh_inst.mesh = _skid_mesh


func update(delta: float) -> void:
	_update_tire_smoke_and_skids(delta)
	_update_impact_flash(delta)
	# Engine bay damage smoke (progressive grey -> thick dark smoke when front/hood is smashed)
	var dmg_lvl: float = _car.chassis_rig.get_front_damage_level()
	_engine_smoke.emitting = dmg_lvl > 0.05
	if dmg_lvl > 0.05:
		_engine_smoke.amount_ratio = clampf(dmg_lvl, 0.35, 1.0)


func emit_impact_sparks(world_pos: Vector3, normal_dir: Vector3, strength: float) -> void:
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

	_impact_burst_orb.global_position = world_pos + normal_dir * 0.2
	_impact_burst_orb.scale = Vector3.ONE * lerpf(0.75, 1.65, strength)
	_impact_burst_orb.visible = true

	_impact_flash.global_position = world_pos + normal_dir * 0.35
	_impact_flash.light_energy = lerpf(4.0, 10.0, strength)
	_impact_flash_timer = IMPACT_FLASH_SEC


## Replays the last spark burst at a new point (blast damage) without the flash orb.
func restart_impact_sparks_at(world_pos: Vector3) -> void:
	_impact_sparks.global_position = world_pos
	_impact_sparks.restart()
	_impact_sparks.emitting = true


func clear_skidmarks() -> void:
	_trail_active[0] = false
	_trail_active[1] = false
	_skid_oldest = 0
	_skid_count = 0
	_rebuild_skid_mesh()


func _update_impact_flash(delta: float) -> void:
	if _impact_flash_timer <= 0.0:
		return
	_impact_flash_timer = maxf(0.0, _impact_flash_timer - delta)
	var t_norm: float = _impact_flash_timer / IMPACT_FLASH_SEC
	_impact_flash.light_energy = t_norm * 8.5
	_impact_burst_orb.visible = _impact_flash_timer > 0.0
	_impact_burst_orb.scale = Vector3.ONE * maxf(0.05, t_norm * 1.4)


func _update_tire_smoke_and_skids(delta: float) -> void:
	_skid_time_sec += delta
	var slip_abs: float = absf(_car.actual_slip_deg)
	var in_drift: bool = _car.controller.is_drifting()
	var slip_t: float = clampf((slip_abs - 3.5) / 36.0, 0.0, 1.0)
	var speed_t: float = clampf((_car.speed_mps - 6.0) / 52.0, 0.0, 1.0)
	var intensity: float = clampf(slip_t * 0.72 + speed_t * 0.28, 0.0, 1.0)
	if in_drift:
		intensity = maxf(intensity, 0.28 + speed_t * 0.25)

	# Heavy tire smoke linked directly to slip violence & speed
	var rear_left_ray: RayCast3D = _car.wheel_rays[2]
	var rear_right_ray: RayCast3D = _car.wheel_rays[3]
	var emit_trail: bool = _car.grounded_wheels >= 2 and _car.speed_mps > 6.0 and (in_drift or slip_abs > 7.5)
	var smoke_ratio: float = clampf(lerpf(0.20, 1.0, pow(intensity, 0.85)), 0.18, 1.0)
	_smoke_left.emitting = emit_trail and rear_left_ray.is_colliding()
	_smoke_right.emitting = emit_trail and rear_right_ray.is_colliding()
	if emit_trail:
		_smoke_left.amount_ratio = smoke_ratio
		_smoke_right.amount_ratio = smoke_ratio

	# Burnt-rubber rear tire marks: conform to the road surface per wheel, width and darkness follow
	# slip angle & speed, quads chain seamlessly and fade out over SKID_LIFETIME_SEC.
	if emit_trail:
		var half_w: float = lerpf(0.16, 0.34, intensity)
		var base_alpha: float = lerpf(0.28, 0.90, intensity)
		var car_xf: Transform3D = _car.get_global_transform_interpolated()
		_append_wheel_skid(0, rear_left_ray, car_xf, half_w, base_alpha)
		_append_wheel_skid(1, rear_right_ray, car_xf, half_w, base_alpha)
	else:
		_trail_active[0] = false
		_trail_active[1] = false

	# Throttled expiry of old quads (fading is time based, so idle marks keep fading on rebuild)
	if _skid_count > 0:
		_skid_expire_tick += delta
		if _skid_expire_tick >= SKID_EXPIRE_INTERVAL_SEC:
			_skid_expire_tick = 0.0
			var cutoff: float = _skid_time_sec - SKID_LIFETIME_SEC
			while _skid_count > 0 and _skid_born_sec[_skid_oldest] < cutoff:
				_skid_oldest = (_skid_oldest + 1) % SKID_CAPACITY
				_skid_count -= 1
			_skid_dirty = true

	_skid_rebuild_wait = maxf(0.0, _skid_rebuild_wait - delta)
	if _skid_dirty and _skid_rebuild_wait <= 0.0:
		_rebuild_skid_mesh()
		_skid_rebuild_wait = 1.0 / SKID_REBUILD_HZ


func _append_wheel_skid(trail: int, ray: RayCast3D, car_xf: Transform3D, half_w: float, alpha: float) -> void:
	if not ray.is_colliding():
		_trail_active[trail] = false
		return

	var hit_n: Vector3 = ray.get_collision_normal().normalized()
	if hit_n.length_squared() < 0.01:
		hit_n = Vector3.UP
	var pos: Vector3 = car_xf * _car.visuals.get_wheel_position(2 + trail)
	pos.y = ray.get_collision_point().y
	pos += hit_n * 0.032

	var has_last: bool = _trail_active[trail]
	var last_pos: Vector3 = _trail_last_pos[trail]
	var dist: float = last_pos.distance_to(pos) if has_last else 999.0
	if dist < SKID_MIN_STEP_M:
		return

	# Ribbon edge perpendicular to the actual travel tangent, projected onto the road surface plane
	var move_dir: Vector3 = (pos - last_pos).normalized() if (has_last and dist > 0.05) else (-car_xf.basis.z)
	var side: Vector3 = move_dir.cross(hit_n)
	if side.length_squared() < 0.001:
		side = car_xf.basis.x
	side = side.normalized() * half_w
	var e0: Vector3 = pos - side
	var e1: Vector3 = pos + side

	var v_prev: float = _trail_v[trail]
	var v_next: float = v_prev + minf(dist, 5.0) * 0.75
	if has_last and dist < SKID_MAX_JOIN_M:
		_push_skid_quad(_trail_edge_0[trail], _trail_edge_1[trail], e0, e1, v_prev, v_next, _trail_alpha[trail], alpha)

	_trail_last_pos[trail] = pos
	_trail_edge_0[trail] = e0
	_trail_edge_1[trail] = e1
	_trail_alpha[trail] = alpha
	_trail_v[trail] = v_next
	_trail_active[trail] = true


func _push_skid_quad(a0: Vector3, a1: Vector3, b0: Vector3, b1: Vector3, v0: float, v1: float, alpha_a: float, alpha_b: float) -> void:
	var slot: int = (_skid_oldest + _skid_count) % SKID_CAPACITY
	if _skid_count == SKID_CAPACITY:
		_skid_oldest = (_skid_oldest + 1) % SKID_CAPACITY
	else:
		_skid_count += 1
	_skid_corners[slot * 4] = a0
	_skid_corners[slot * 4 + 1] = a1
	_skid_corners[slot * 4 + 2] = b0
	_skid_corners[slot * 4 + 3] = b1
	_skid_v[slot * 2] = v0
	_skid_v[slot * 2 + 1] = v1
	_skid_alpha[slot * 2] = alpha_a
	_skid_alpha[slot * 2 + 1] = alpha_b
	_skid_born_sec[slot] = _skid_time_sec
	_skid_dirty = true


func _rebuild_skid_mesh() -> void:
	_skid_dirty = false
	_skid_mesh.clear_surfaces()
	if _skid_count == 0:
		_mesh_written_quads = 0
		return
	var ring_len: float = minf(float(_skid_count), 32.0)
	for i in range(_skid_count):
		var q: int = (_skid_oldest + i) % SKID_CAPACITY
		var age: float = _skid_time_sec - _skid_born_sec[q]
		var time_fade: float = clampf((SKID_LIFETIME_SEC - age) / 4.0, 0.0, 1.0)
		# The oldest 32 quads fade in so the tail end of the ring never pops.
		var ring_fade: float = clampf(float(i + 1) / ring_len, 0.0, 1.0)
		var fade: float = time_fade * ring_fade
		var ca: Color = Color(SKID_RUBBER_COLOR, _skid_alpha[q * 2] * fade)
		var cb: Color = Color(SKID_RUBBER_COLOR, _skid_alpha[q * 2 + 1] * fade)
		var a0: Vector3 = _skid_corners[q * 4]
		var a1: Vector3 = _skid_corners[q * 4 + 1]
		var b0: Vector3 = _skid_corners[q * 4 + 2]
		var b1: Vector3 = _skid_corners[q * 4 + 3]
		var v0: float = _skid_v[q * 2]
		var v1: float = _skid_v[q * 2 + 1]
		var o: int = i * 6
		_mesh_verts[o] = a0
		_mesh_verts[o + 1] = a1
		_mesh_verts[o + 2] = b1
		_mesh_verts[o + 3] = a0
		_mesh_verts[o + 4] = b1
		_mesh_verts[o + 5] = b0
		_mesh_colors[o] = ca
		_mesh_colors[o + 1] = ca
		_mesh_colors[o + 2] = cb
		_mesh_colors[o + 3] = ca
		_mesh_colors[o + 4] = cb
		_mesh_colors[o + 5] = cb
		_mesh_uvs[o] = Vector2(0.0, v0)
		_mesh_uvs[o + 1] = Vector2(1.0, v0)
		_mesh_uvs[o + 2] = Vector2(1.0, v1)
		_mesh_uvs[o + 3] = Vector2(0.0, v0)
		_mesh_uvs[o + 4] = Vector2(1.0, v1)
		_mesh_uvs[o + 5] = Vector2(0.0, v1)
	# Collapse quads left over from a longer previous ring into degenerate (invisible) triangles.
	for o in range(_skid_count * 6, _mesh_written_quads * 6):
		_mesh_verts[o] = Vector3.ZERO
		_mesh_colors[o] = Color(0.0, 0.0, 0.0, 0.0)
	_mesh_written_quads = _skid_count
	# A local Array keeps the packed streams uniquely owned, so the next rebuild writes in place.
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _mesh_verts
	arrays[Mesh.ARRAY_COLOR] = _mesh_colors
	arrays[Mesh.ARRAY_TEX_UV] = _mesh_uvs
	_skid_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)