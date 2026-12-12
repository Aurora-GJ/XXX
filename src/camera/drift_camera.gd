class_name DriftCamera
extends Camera3D

## Car-anchored chase camera + unrestricted 360-degree screen-center aim camera:
## - Reads live aim parameters (range, FOV, distance, height, sensitivity) from VehicleDriftConfig.
## - Screen center raycasts into 3D world; when beyond max range, aim_world_point locks to
##   the max-range perimeter without restricting camera rotation or pitch!

const AIM_PITCH_MIN_DEG: float = -18.0 # Can freely look up toward sky/elevated track
const AIM_PITCH_MAX_DEG: float = 68.0  # Can freely look down close to car
const MAX_FOLLOW_YAW_RATE: float = 2.2
const WALL_TRACK_MASK: int = 3 # Layer 1 (track) | Layer 2 (wall)
const AIM_RAY_MASK: int = 15 # Layer 1 (track) | Layer 2 (wall) | Layer 3 (vehicle) | Layer 4 (prop)

@export var target_car: DriftCar
@export var invert_y: bool = false

var is_aiming: bool = false
var spring_arm_compressed: bool = false
var current_distance_m: float = 7.6
var aim_world_point: Vector3 = Vector3.ZERO
var aim_clamped: bool = false
var active_max_range_m: float = 65.0

var _follow_yaw: float = 0.0
var _aim_yaw: float = 0.0
var _aim_pitch_deg: float = 18.0
var _aim_blend: float = 0.0
var _smooth_lateral: float = 0.0
var _smooth_reverse: float = 0.0
var _reverse_hold_timer: float = 0.0
var _arm_dist_smooth: float = 7.6
var _shake_amp: float = 0.0
var _fov_kick: float = 0.0

var _range_ring: MeshInstance3D
var _reticle_mesh: MeshInstance3D
var _reticle_ring: MeshInstance3D
var _reticle_mat: StandardMaterial3D
var _crosshair_layer: CanvasLayer
var _crosshair_root: Control


func _ready() -> void:
	# Run camera & screen-center aim raycast FIRST so cannon turret & 3D trajectory arc
	# read this exact frame's aim_world_point with ZERO frame lag!
	process_priority = -10
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	fov = 64.0
	far = 1600.0
	_build_aim_visuals()
	_build_crosshair_ui()
	if target_car != null:
		target_car.aim_mode_input.connect(_on_aim_mode_input)
		snap_to_target()


func _build_aim_visuals() -> void:
	# Dynamic max-range boundary ring on ground (scaled dynamically to config.cannon_max_range_m)
	_range_ring = MeshInstance3D.new()
	_range_ring.name = "AimRangeRing"
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.992
	torus.outer_radius = 1.0
	torus.rings = 72
	torus.ring_segments = 6
	_range_ring.mesh = torus
	var rmat: StandardMaterial3D = StandardMaterial3D.new()
	rmat.albedo_color = Color(0.22, 0.85, 1.0, 0.42)
	rmat.emission_enabled = true
	rmat.emission = Color(0.22, 0.85, 1.0)
	rmat.emission_energy_multiplier = 2.0
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_range_ring.material_override = rmat
	_range_ring.top_level = true
	_range_ring.extra_cull_margin = 16384.0
	_range_ring.visible = false
	add_child(_range_ring)

	# Ground impact landing marker (center dot + crisp outer ring)
	_reticle_mat = StandardMaterial3D.new()
	_reticle_mat.albedo_color = Color(1.0, 0.84, 0.16, 0.88)
	_reticle_mat.emission_enabled = true
	_reticle_mat.emission = Color(1.0, 0.72, 0.12)
	_reticle_mat.emission_energy_multiplier = 3.5
	_reticle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reticle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_reticle_mesh = MeshInstance3D.new()
	_reticle_mesh.name = "AimGroundReticle"
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 0.75
	cyl.bottom_radius = 0.75
	cyl.height = 0.08
	_reticle_mesh.mesh = cyl
	_reticle_mesh.material_override = _reticle_mat
	_reticle_mesh.top_level = true
	_reticle_mesh.extra_cull_margin = 16384.0
	_reticle_mesh.visible = false
	add_child(_reticle_mesh)

	_reticle_ring = MeshInstance3D.new()
	_reticle_ring.name = "AimGroundReticleRing"
	var rt: TorusMesh = TorusMesh.new()
	rt.inner_radius = 1.65
	rt.outer_radius = 1.92
	rt.rings = 24
	rt.ring_segments = 6
	_reticle_ring.mesh = rt
	_reticle_ring.material_override = _reticle_mat
	_reticle_ring.top_level = true
	_reticle_ring.extra_cull_margin = 16384.0
	_reticle_ring.visible = false
	add_child(_reticle_ring)


func _build_crosshair_ui() -> void:
	_crosshair_layer = CanvasLayer.new()
	_crosshair_layer.layer = 15
	add_child(_crosshair_layer)

	_crosshair_root = Control.new()
	_crosshair_root.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_root.visible = false
	_crosshair_layer.add_child(_crosshair_root)

	# Clean 4-tick screen-center crosshair + tiny center dot
	var col: Color = Color(1.0, 0.94, 0.72, 0.90)
	_add_crosshair_rect(Vector2(-1.5, -1.5), Vector2(3, 3), col)
	_add_crosshair_rect(Vector2(-16, -1), Vector2(10, 2), col)
	_add_crosshair_rect(Vector2(6, -1), Vector2(10, 2), col)
	_add_crosshair_rect(Vector2(-1, -16), Vector2(2, 10), col)
	_add_crosshair_rect(Vector2(-1, 6), Vector2(2, 10), col)


func _add_crosshair_rect(pos: Vector2, sz: Vector2, col: Color) -> void:
	var r: ColorRect = ColorRect.new()
	r.position = pos
	r.size = sz
	r.color = col
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_root.add_child(r)


func snap_to_target() -> void:
	if target_car == null:
		return
	var fwd: Vector3 = -target_car.global_basis.z
	_follow_yaw = atan2(-fwd.x, -fwd.z)
	_aim_yaw = _follow_yaw
	var cfg: VehicleDriftConfig = target_car.config
	_arm_dist_smooth = cfg.cam_base_distance if cfg != null else 7.6


func trigger_shake(intensity: float) -> void:
	_shake_amp = maxf(_shake_amp, clampf(intensity, 0.0, 0.90))


func trigger_fov_kick(deg_delta: float) -> void:
	_fov_kick = clampf(_fov_kick + deg_delta, -8.0, 12.0)


## Aim press / release arrive through the car's input frame, so any input provider can aim.
func _on_aim_mode_input(pressed: bool) -> void:
	if pressed:
		is_aiming = true
		_aim_yaw = _follow_yaw
		_aim_pitch_deg = 16.0
		if not InputHub.gamepad_active():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		is_aiming = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if is_aiming and event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		var aim_prof: Dictionary = target_car.get_active_aim_profile() if target_car != null else {}
		var sens: float = float(aim_prof.get("sensitivity", 0.22))
		# Pure world-space 360-degree yaw + wide unrestricted pitch
		_aim_yaw = wrapf(_aim_yaw - mm.relative.x * 0.002 * sens * 2.4, -PI, PI)
		var dy: float = mm.relative.y * 0.14 * sens
		if invert_y or InputHub.invert_y_enabled():
			dy = -dy
		_aim_pitch_deg = clampf(_aim_pitch_deg + dy, AIM_PITCH_MIN_DEG, AIM_PITCH_MAX_DEG)


func _process(delta: float) -> void:
	if target_car == null or target_car.config == null:
		return

	var cfg: VehicleDriftConfig = target_car.config
	var aim_prof: Dictionary = target_car.get_active_aim_profile()
	active_max_range_m = float(aim_prof.get("max_range_m", 65.0))
	var car_xform: Transform3D = target_car.get_global_transform_interpolated()
	var car_pos: Vector3 = car_xform.origin
	var anchor: Vector3 = car_pos + Vector3(0.0, 1.2, 0.0)

	# 1. Update chase follow yaw (velocity-direction primary, capped at 2.2 rad/s)
	var horiz_vel: Vector3 = Vector3(target_car.linear_velocity.x, 0.0, target_car.linear_velocity.z)
	var car_fwd: Vector3 = -car_xform.basis.z
	var desired_dir: Vector3 = car_fwd
	if horiz_vel.length() > 2.5:
		desired_dir = horiz_vel.normalized()
		if target_car.signed_speed_mps < -1.0:
			desired_dir = -desired_dir
	var desired_yaw: float = atan2(-desired_dir.x, -desired_dir.z)
	var yaw_diff: float = wrapf(desired_yaw - _follow_yaw, -PI, PI)
	var max_step: float = MAX_FOLLOW_YAW_RATE * delta
	_follow_yaw = wrapf(_follow_yaw + clampf(yaw_diff, -max_step, max_step), -PI, PI)

	# 2. Reverse hold anti-oscillation (>= 0.45s)
	if target_car.signed_speed_mps < -2.0:
		_reverse_hold_timer += delta
	else:
		_reverse_hold_timer = maxf(0.0, _reverse_hold_timer - delta * 2.0)
	var rev_target: float = 1.0 if _reverse_hold_timer >= 0.45 else 0.0
	_smooth_reverse = lerpf(_smooth_reverse, rev_target, 1.0 - exp(-4.0 * delta))

	# 3. Smooth drift lateral offset (0.35s exponential smoothing)
	var slip_rad: float = deg_to_rad(target_car.actual_slip_deg)
	var lat_target: float = sin(slip_rad) * cfg.cam_drift_lateral_offset
	_smooth_lateral = lerpf(_smooth_lateral, lat_target, 1.0 - exp(-delta / 0.35))

	# 4. Chase camera pose
	var speed_t: float = clampf(target_car.speed_kmh / 260.0, 0.0, 1.0)
	var chase_dist: float = cfg.cam_base_distance + speed_t * 1.6 + _smooth_reverse * cfg.cam_reverse_extra_dist
	var chase_height: float = cfg.cam_base_height + _smooth_reverse * cfg.cam_reverse_extra_height
	var chase_fwd: Vector3 = Vector3(-sin(_follow_yaw), 0.0, -cos(_follow_yaw))
	var chase_right: Vector3 = Vector3(cos(_follow_yaw), 0.0, -sin(_follow_yaw))
	var chase_pos: Vector3 = anchor - chase_fwd * chase_dist + Vector3(0.0, chase_height - 1.2, 0.0) + chase_right * _smooth_lateral
	var chase_look: Vector3 = anchor + chase_fwd * 4.5 + chase_right * (_smooth_lateral * 0.45)

	# 5. Unrestricted screen-center aim camera pose (live-tunable dist, height, FOV + Right-Stick gamepad aim!)
	if is_aiming:
		var pad_device: int = InputHub.active_gamepad_device()
		var rx: float = Input.get_joy_axis(pad_device, JOY_AXIS_RIGHT_X)
		var ry: float = Input.get_joy_axis(pad_device, JOY_AXIS_RIGHT_Y)
		var dz: float = InputHub.deadzone()
		var r_vec: Vector2 = Vector2(rx, ry)
		if r_vec.length() > dz:
			var r_norm: Vector2 = r_vec.normalized() * clampf((r_vec.length() - dz) / maxf(1.0 - dz, 0.05), 0.0, 1.0)
			var pad_sens: float = InputHub.pad_aim_sens() * (float(aim_prof.get("sensitivity", 0.22)) / 0.22)
			_aim_yaw = wrapf(_aim_yaw - r_norm.x * 2.45 * pad_sens * delta, -PI, PI)
			var py: float = r_norm.y * 85.0 * pad_sens * delta
			if invert_y or InputHub.invert_y_enabled():
				py = -py
			_aim_pitch_deg = clampf(_aim_pitch_deg + py, AIM_PITCH_MIN_DEG, AIM_PITCH_MAX_DEG)

	var aim_target_blend: float = 1.0 if is_aiming else 0.0
	_aim_blend = lerpf(_aim_blend, aim_target_blend, clampf(delta / 0.12 if is_aiming else delta / 0.30, 0.0, 1.0))

	var pitch_rad: float = deg_to_rad(_aim_pitch_deg)
	var aim_fwd: Vector3 = Vector3(
		-sin(_aim_yaw) * cos(pitch_rad),
		-sin(pitch_rad),
		-cos(_aim_yaw) * cos(pitch_rad)
	).normalized()
	var aim_pivot: Vector3 = car_pos + Vector3(0.0, 2.2, 0.0)
	var aim_cam_dist: float = float(aim_prof.get("cam_dist", 15.0))
	var aim_cam_height: float = float(aim_prof.get("cam_height", 4.2))
	var aim_pos: Vector3 = aim_pivot - aim_fwd * aim_cam_dist + Vector3(0.0, aim_cam_height * 0.45, 0.0)
	aim_pos.y = maxf(aim_pos.y, car_pos.y + 1.15)
	var aim_look: Vector3 = aim_pos + aim_fwd * 80.0

	var desired_pos: Vector3 = chase_pos.lerp(aim_pos, _aim_blend)
	var desired_look: Vector3 = chase_look.lerp(aim_look, _aim_blend)

	# 6. Spring-arm wall avoidance (fast compress 0.08s, slow rebound 0.40s)
	var arm_vec: Vector3 = desired_pos - anchor
	var full_dist: float = arm_vec.length()
	var target_dist: float = full_dist
	spring_arm_compressed = false

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space != null and full_dist > 0.5:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(anchor, desired_pos, WALL_TRACK_MASK)
		query.exclude = [target_car.get_rid()]
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty():
			var hit_dist: float = anchor.distance_to(hit["position"])
			target_dist = maxf(2.0, hit_dist - 0.25)
			spring_arm_compressed = true

	var arm_tau: float = 0.08 if target_dist < _arm_dist_smooth else 0.40
	_arm_dist_smooth = lerpf(_arm_dist_smooth, target_dist, 1.0 - exp(-delta / arm_tau))
	var final_pos: Vector3 = anchor + arm_vec.normalized() * _arm_dist_smooth
	current_distance_m = _arm_dist_smooth

	# Impact & recoil camera shake
	if _shake_amp > 0.001:
		final_pos += Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * _shake_amp
		_shake_amp = maxf(0.0, _shake_amp - delta * 2.4)

	global_position = final_pos
	look_at(desired_look, Vector3.UP)

	# Subtle camera roll (<= 4 deg, disabled in aim mode)
	var roll_deg: float = clampf(-target_car.actual_slip_deg * 0.06, -4.0, 4.0) * (1.0 - _aim_blend)
	rotate_object_local(Vector3.FORWARD, deg_to_rad(roll_deg))

	# Dynamic FOV (smoothly blends to cannon_aim_fov during aim mode + recoil FOV kick!)
	if absf(_fov_kick) > 0.01:
		_fov_kick = lerpf(_fov_kick, 0.0, 1.0 - exp(-9.5 * delta))
	else:
		_fov_kick = 0.0
	var boost_t: float = 1.0 if target_car.controller.boost_timer > 0.0 else 0.0
	var chase_fov: float = cfg.cam_base_fov + speed_t * 10.0 + boost_t * minf(cfg.cam_boost_fov - cfg.cam_base_fov - 10.0, 8.0)
	var aim_fov: float = float(aim_prof.get("aim_fov", 58.0))
	var target_fov: float = lerpf(chase_fov, aim_fov, _aim_blend) + _fov_kick
	fov = lerpf(fov, target_fov, clampf(10.0 * delta, 0.0, 1.0))

	# 7. Screen-center 3D raycast & max-range clamp visualization
	_update_aim_reticle(car_pos, space)


func _update_aim_reticle(car_pos: Vector3, space: PhysicsDirectSpaceState3D) -> void:
	# Hide range ring & ground landing reticle IMMEDIATELY on aim release (both mouse & gamepad!)
	var show_aim: bool = is_aiming
	_range_ring.visible = show_aim
	_reticle_mesh.visible = show_aim
	_reticle_ring.visible = show_aim
	_crosshair_root.visible = show_aim
	if not show_aim:
		return

	_range_ring.global_position = Vector3(car_pos.x, car_pos.y + 0.12, car_pos.z)
	_range_ring.scale = Vector3(active_max_range_m, 1.0, active_max_range_m)

	# Exact screen-center raycast into the 3D world
	var ray_orig: Vector3 = global_position
	var ray_dir: Vector3 = -global_basis.z.normalized()
	var raw_pt: Vector3 = Vector3.ZERO
	var got_hit: bool = false

	if space != null:
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_orig, ray_orig + ray_dir * 420.0, AIM_RAY_MASK)
		q.exclude = [target_car.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			raw_pt = hit["position"]
			got_hit = true

	if not got_hit:
		if ray_dir.y < -0.015:
			var t: float = (car_pos.y - ray_orig.y) / ray_dir.y
			if t > 0.0:
				raw_pt = ray_orig + ray_dir * t
				got_hit = true
		if not got_hit:
			# Looking above horizon: project horizontally to max range while keeping camera 100% free!
			var hdir: Vector3 = Vector3(ray_dir.x, 0.0, ray_dir.z)
			hdir = hdir.normalized() if hdir.length_squared() > 0.001 else Vector3(-sin(_aim_yaw), 0.0, -cos(_aim_yaw))
			raw_pt = car_pos + hdir * (active_max_range_m + 5.0)

	# Clamp horizontal landing point to max_range_m from cannon without restricting camera rotation!
	var offset_xz: Vector3 = Vector3(raw_pt.x - car_pos.x, 0.0, raw_pt.z - car_pos.z)
	if offset_xz.length() > active_max_range_m:
		var clamped_xz: Vector3 = car_pos + offset_xz.normalized() * active_max_range_m
		var clamped_y: float = car_pos.y + 0.08
		if space != null:
			var down_q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				Vector3(clamped_xz.x, car_pos.y + 40.0, clamped_xz.z),
				Vector3(clamped_xz.x, car_pos.y - 30.0, clamped_xz.z),
				WALL_TRACK_MASK
			)
			down_q.exclude = [target_car.get_rid()]
			var dhit: Dictionary = space.intersect_ray(down_q)
			if not dhit.is_empty():
				clamped_y = (dhit["position"] as Vector3).y + 0.08
		aim_world_point = Vector3(clamped_xz.x, clamped_y, clamped_xz.z)
		aim_clamped = true
	else:
		aim_world_point = raw_pt + Vector3(0.0, 0.08, 0.0)
		aim_clamped = false

	_reticle_mesh.global_position = aim_world_point
	_reticle_ring.global_position = aim_world_point
	var pulse: float = 1.0 + sin(Time.get_ticks_msec() * 0.010) * 0.08
	_reticle_ring.scale = Vector3(pulse, 1.0, pulse)
	if aim_clamped:
		_reticle_mat.albedo_color = Color(0.28, 0.90, 1.0, 0.90)
		_reticle_mat.emission = Color(0.22, 0.85, 1.0)
	else:
		_reticle_mat.albedo_color = Color(1.0, 0.84, 0.16, 0.90)
		_reticle_mat.emission = Color(1.0, 0.72, 0.12)
