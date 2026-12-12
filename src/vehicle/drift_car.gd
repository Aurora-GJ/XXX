class_name DriftCar
extends RigidBody3D

## Jolt 3D force-driven arcade drift vehicle with 4-wheel raycast suspension and the
## locked 2026-12-03 drift controller. Always instance scenes/vehicles/drift_car.tscn:
## the scene holds the rigid-body settings, ChassisCollider, WheelRays, WallKissRays,
## the modular body (VisualRoot, VehicleVisuals) and the effects (VehicleVfx).
## This script owns physics, suspension, drive/steering, wall-kiss probes, items and damage.

signal drift_started()
signal drift_ended()
signal boost_fired(tier: int)
signal whip_snapped()
signal impact_occurred(intensity: float)
signal telemetry_event(message: String)
## Emitted after reset_vehicle() put the car back at its spawn point.
signal vehicle_reset()
## Emitted from the physics tick when the free-aim button goes down (true) or up (false).
signal aim_mode_input(pressed: bool)

const LAYER_TRACK: int = 1
const LAYER_WALL: int = 2
const LAYER_PROP: int = 8
const HARD_MAX_FWD_SPEED: float = 98.0
const HARD_MAX_REV_SPEED: float = 44.0
const HARD_MAX_ANGULAR_SPEED: float = 12.0
## Raycast suspension: spring travel and wheel radius (wheel rays reach REST_LENGTH_M + WHEEL_RADIUS_M).
const REST_LENGTH_M: float = 0.52
const WHEEL_RADIUS_M: float = 0.33

@export var config: VehicleDriftConfig
## Identifies a car controlled by a local player and enables its debug-only inputs and audio loops.
@export var is_player_controlled: bool = true:
	set(value):
		is_player_controlled = value
		_update_input_provider_enabled()
var controls_enabled: bool = true:
	set(value):
		controls_enabled = value
		if not value:
			input_state.clear_all()
		_update_input_provider_enabled()
## Local player slot (0 = first player). Passed to the default LocalPlayerInputProvider.
@export var player_id: int = 0
@export var body_paint_color: Color = Color("#545B68")
@export var accent_paint_color: Color = Color("#F97316")

## Fills input_state each physics tick. To drive the car from AI, replay or network, assign a provider
## (already in the tree) before the car enters the tree; otherwise a player-controlled car creates
## its own LocalPlayerInputProvider child.
var input_provider: VehicleInputProvider
var input_state: VehicleInput = VehicleInput.new()
var controller: DriftController = DriftController.new()

## Telemetry & runtime state (read by HUD / TelemetryOverlay / Camera / VehicleVisuals / VehicleVfx)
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
var mounted_items: Array[VehicleItemBase] = []

@onready var visuals: VehicleVisuals = $VisualRoot
@onready var vfx: VehicleVfx = $VehicleVfx
## Modular body panels, hardpoint sockets and the damage model.
@onready var chassis_rig: ModularChassisRig = $VisualRoot/ChassisPivot/ChassisCore
## FL, FR, RL, RR suspension rays (positions match the GLB wheel centers).
@onready var wheel_rays: Array[RayCast3D] = [$WheelRays/WheelRay_0, $WheelRays/WheelRay_1, $WheelRays/WheelRay_2, $WheelRays/WheelRay_3]

var _spawn_transform: Transform3D
var _prev_vel: Vector3 = Vector3.ZERO
var _prev_horiz_vel: Vector3 = Vector3.ZERO
var _impact_detach_cooldown: float = 0.0
var _last_impact_local_pt: Vector3 = Vector3.ZERO
var _last_impact_world_pt: Vector3 = Vector3.ZERO
var _last_impact_normal: Vector3 = Vector3.UP
var _has_hard_contact: bool = false
var _has_wall_contact: bool = false
var _last_wall_contact_normal_world: Vector3 = Vector3.ZERO
var _wall_kiss_forgiveness_timer: float = 0.0
var _spark_cooldown: float = 0.0
var _impact_audio: ProceduralImpactAudio
var _vehicle_audio: VehicleAudio
var _prev_wheel_comp: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _wall_kiss_rays: Array[RayCast3D] = []
var _wall_kiss_directions: Array[Vector3] = []
var _spawned_debris: Array[RigidBody3D] = []


func _ready() -> void:
	if config == null:
		config = VehicleDriftConfig.create_default()
		# Personal handling overrides are a dev tool: release builds always drive the factory default.
		if GameManager.is_dev_tools_enabled():
			config.load_user_default()
	_setup_input_provider()

	_spawn_transform = global_transform
	mass = config.car_mass_kg
	for ray in wheel_rays:
		ray.target_position = Vector3(0.0, -(REST_LENGTH_M + WHEEL_RADIUS_M), 0.0)
	_setup_wall_kiss_rays()
	visuals.setup(self)
	vfx.setup(self)
	_build_audio()


func _exit_tree() -> void:
	_clear_spawned_debris()


func _setup_input_provider() -> void:
	if input_provider == null and is_player_controlled:
		input_provider = LocalPlayerInputProvider.new()
		input_provider.name = "LocalPlayerInput"
		input_provider.player_id = player_id
		add_child(input_provider)
	_update_input_provider_enabled()


func _update_input_provider_enabled() -> void:
	if input_provider == null:
		return
	var provider_enabled: bool = controls_enabled
	if input_provider is LocalPlayerInputProvider:
		provider_enabled = provider_enabled and is_player_controlled
	input_provider.set_input_enabled(provider_enabled)


func _setup_wall_kiss_rays() -> void:
	# Wall-only horizontal probes placed in the scene (front/rear on both sides plus the rear edge).
	# Each ray keeps its baked direction; its length follows config.wall_kiss_distance.
	for child in $WallKissRays.get_children():
		var ray: RayCast3D = child as RayCast3D
		if ray == null:
			continue
		var direction: Vector3 = ray.target_position.normalized()
		ray.target_position = direction * maxf(config.wall_kiss_distance, 0.0)
		_wall_kiss_rays.append(ray)
		_wall_kiss_directions.append(direction)


func _build_audio() -> void:
	_impact_audio = ProceduralImpactAudio.new()
	_impact_audio.name = "ImpactAudio"
	add_child(_impact_audio)

	_vehicle_audio = VehicleAudio.new()
	_vehicle_audio.name = "VehicleAudio"
	# Only the player's car runs the continuous engine and tire-screech loops.
	_vehicle_audio.continuous_loops_enabled = is_player_controlled
	add_child(_vehicle_audio)


func _update_wall_kiss(dt: float) -> void:
	if not controller.is_drifting():
		is_wall_kissing = false
		_wall_kiss_forgiveness_timer = 0.0
		return

	var within_wall_distance: bool = false
	var ray_distance: float = maxf(config.wall_kiss_distance, 0.0)
	for i in range(_wall_kiss_rays.size()):
		var ray: RayCast3D = _wall_kiss_rays[i]
		ray.target_position = _wall_kiss_directions[i] * ray_distance
		ray.force_raycast_update()
		if ray.is_colliding():
			within_wall_distance = true
			break

	if within_wall_distance:
		is_wall_kissing = true
		_wall_kiss_forgiveness_timer = maxf(config.wall_forgiveness_sec, 0.0)
	elif _wall_kiss_forgiveness_timer > 0.0:
		_wall_kiss_forgiveness_timer = maxf(0.0, _wall_kiss_forgiveness_timer - dt)
		is_wall_kissing = _wall_kiss_forgiveness_timer > 0.0
	else:
		is_wall_kissing = false


func detach_random_part(impulse_strength: float = 10.0) -> void:
	var intact_sockets: Array[String] = chassis_rig.get_intact_socket_names()
	if intact_sockets.is_empty():
		return
	var chosen_socket: String = intact_sockets[randi() % intact_sockets.size()]
	detach_socket(chosen_socket, impulse_strength, Vector3.ZERO)


func detach_socket(chosen_socket: String, impulse_strength: float = 10.0, impact_normal_world: Vector3 = Vector3.ZERO) -> void:
	if chosen_socket.is_empty():
		return
	var parts: Array = chassis_rig.get_parts_in_socket(chosen_socket)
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
		sh.size = (aabb.size * ModularChassisRig.MODEL_SCALE).clamp(Vector3(0.12, 0.08, 0.12), Vector3(2.2, 1.0, 2.2))
		col.shape = sh
		debris.add_child(col)

		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = chosen.mesh
		mi.material_override = chosen.material_override
		mi.scale = Vector3.ONE * ModularChassisRig.MODEL_SCALE
		mi.position = -center_local * ModularChassisRig.MODEL_SCALE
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
	if chassis_rig != null:
		chassis_rig.restore_all_sockets()
	_clear_spawned_debris()


func _clear_spawned_debris() -> void:
	for d in _spawned_debris:
		if is_instance_valid(d):
			d.queue_free()
	_spawned_debris.clear()



func _unhandled_input(event: InputEvent) -> void:
	# Debug-only damage test key. Driving and item input come from input_provider.
	if not is_player_controlled or not GameManager.is_dev_tools_enabled():
		return
	var key_ev: InputEventKey = event as InputEventKey
	if key_ev != null and key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_K:
		detach_random_part(12.0)


## Hands this tick's input frame to mounted items and the aim camera. Runs for every car,
## so AI or network providers drive items the same way the local player does.
func _dispatch_input_to_items() -> void:
	for item in mounted_items:
		if item != null:
			item.handle_vehicle_input(input_state)
	if input_state.aim_mode_pressed:
		aim_mode_input.emit(true)
	if input_state.aim_mode_released:
		aim_mode_input.emit(false)


func mount_item(item: VehicleItemBase, cam: DriftCamera = null) -> bool:
	if not is_instance_valid(item) or chassis_rig == null:
		return false
	if mounted_items.has(item) or item.get_parent() != null:
		return false
	if not chassis_rig.sockets.has(item.mount_socket):
		return false
	for mounted_item in mounted_items:
		if is_instance_valid(mounted_item) and mounted_item.mount_socket == item.mount_socket:
			return false
	item.owner_car = self
	item.target_cam = cam
	if config != null and config.saved_item_configs.has(item.item_id):
		var saved: Variant = config.saved_item_configs[item.item_id]
		if saved is Dictionary:
			item.apply_tweak_dict(saved)
	var socket: Marker3D = chassis_rig.sockets[item.mount_socket]
	item.tree_exiting.connect(_on_mounted_item_exiting.bind(item))
	mounted_items.append(item)
	socket.add_child(item)
	item.on_mounted()
	return true


func unmount_item(item: VehicleItemBase, free_item: bool = true) -> bool:
	if not is_instance_valid(item) or not mounted_items.has(item):
		return false
	var exiting_handler: Callable = _on_mounted_item_exiting.bind(item)
	if item.tree_exiting.is_connected(exiting_handler):
		item.tree_exiting.disconnect(exiting_handler)
	_on_mounted_item_exiting(item)
	var item_parent: Node = item.get_parent()
	if item_parent != null:
		item_parent.remove_child(item)
	if free_item:
		item.queue_free()
	return true


func _on_mounted_item_exiting(item: VehicleItemBase) -> void:
	if not mounted_items.has(item):
		return
	mounted_items.erase(item)
	item.on_unmounted()
	item.owner_car = null
	item.target_cam = null


func get_primary_item() -> VehicleItemBase:
	for item in mounted_items:
		if is_instance_valid(item):
			return item
	return null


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
	vfx.clear_skidmarks()
	telemetry_event.emit("Vehicle reset to spawn")
	vehicle_reset.emit()


func apply_item_recoil(fire_dir_world: Vector3, impulse_mps: float, torque_mult: float, slip_nudge_max_deg: float = 11.5) -> void:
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
		visuals.kick_body(recoil_fwd * 0.06, recoil_right * 0.07)
	else:
		# Grip / stationary: full heavy physical kickback + suspension squat
		var recoil_vec: Vector3 = (recoil_horiz + Vector3(0.0, -0.24, 0.0)).normalized()
		apply_central_impulse(recoil_vec * impulse_mps * mass)
		if pitch_axis.length_squared() > 0.01:
			apply_torque_impulse(-pitch_axis * mass * torque_mult)


func apply_item_mount_impulse(down_mps: float = 4.8) -> void:
	## Downward impulse when mounting a heavy physical item onto the vehicle:
	## compresses all 4 suspension springs visibly and rebounds!
	apply_central_impulse(Vector3.DOWN * mass * down_mps)
	apply_torque_impulse(global_basis.x * mass * 1.9)
	visuals.kick_body(-0.055, 0.0)


func apply_blast_damage(blast_center_world: Vector3, blast_radius: float, blast_damage: float) -> void:
	## Directional explosion denting & modular part detachment for multi-car combat/testing!
	if chassis_rig == null or blast_radius <= 0.1:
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
	var broken: Array[String] = chassis_rig.apply_impact_damage(impact_world_pt, out_normal, equiv_dv, hull_pt)
	for sname in broken:
		detach_socket(sname, clampf(eff_dmg * 0.22, 10.0, 26.0), out_normal)
	if eff_dmg >= 18.0:
		vfx.restart_impact_sparks_at(to_global(hull_pt))


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_has_hard_contact = false
	_has_wall_contact = false
	_last_wall_contact_normal_world = Vector3.ZERO
	var count: int = state.get_contact_count()
	for i in range(count):
		var obj: Object = state.get_contact_collider_object(i)
		if obj is CollisionObject3D:
			var col_obj: CollisionObject3D = obj as CollisionObject3D
			var collider_layers: int = col_obj.collision_layer
			# Walls and other vehicles trigger impact effects; only actual walls cause scrape drag.
			if (collider_layers & (LAYER_WALL | (1 << 2))) != 0:
				_has_hard_contact = true
				_last_impact_world_pt = state.get_contact_collider_position(i)
				_last_impact_local_pt = to_local(_last_impact_world_pt)
				_last_impact_normal = state.get_contact_local_normal(i)
				if (collider_layers & LAYER_WALL) != 0:
					var contact_normal_world: Vector3 = global_basis * state.get_contact_local_normal(i)
					var horizontal_normal: Vector3 = Vector3(contact_normal_world.x, 0.0, contact_normal_world.z)
					if horizontal_normal.length() >= 0.65:
						_has_wall_contact = true
						_last_wall_contact_normal_world = horizontal_normal.normalized()
						break


func _physics_process(dt: float) -> void:
	var t0: int = Time.get_ticks_usec()
	if _impact_detach_cooldown > 0.0:
		_impact_detach_cooldown = maxf(0.0, _impact_detach_cooldown - dt)
	if _spark_cooldown > 0.0:
		_spark_cooldown = maxf(0.0, _spark_cooldown - dt)

	var local_provider: bool = input_provider is LocalPlayerInputProvider
	if controls_enabled and input_provider != null and (not local_provider or is_player_controlled):
		input_provider.fill_input(input_state)
	elif not controls_enabled:
		input_state.clear_all()
	elif local_provider and not is_player_controlled:
		input_state.clear_all()
	_dispatch_input_to_items()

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

	# Update proximity before stepping the controller so this physics tick's FLUX uses it.
	_update_wall_kiss(dt)

	# 3. Step pure-logic DriftController (120Hz)
	controller.step(dt, input_state, config, signed_speed_mps, actual_slip_deg, grounded_wheels, is_wall_kissing)
	_dispatch_controller_events()

	# 4. Apply arcade drive, decoupled curvature lateral force, and chassis yaw tracking
	_step_drive_and_steering(dt, fwd, right, up, horiz_vel)
	_apply_wall_scrape_decel(horiz_vel)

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
			vfx.emit_impact_sparks(_last_impact_world_pt, _last_impact_normal, spark_strength)
			if impact_dv >= 4.5 and _impact_audio != null:
				_impact_audio.play_impact(spark_strength)

		# Progressive vertex denting & durability damage (dent first -> break off when HP <= 0!)
		if _impact_detach_cooldown <= 0.0 and impact_dv >= 3.2:
			_impact_detach_cooldown = 0.24
			var shake_val: float = clampf((impact_dv - 3.0) / 26.0, 0.08, 0.45)
			impact_occurred.emit(shake_val)
			var push_inward: Vector3 = (global_position - _last_impact_world_pt).normalized()
			var broken_sockets: Array[String] = chassis_rig.apply_impact_damage(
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
		var ray: RayCast3D = wheel_rays[i]
		ray.force_raycast_update()
		if ray.is_colliding():
			var hit_pt: Vector3 = ray.get_collision_point()
			var dist: float = ray.global_position.distance_to(hit_pt)
			var comp_m: float = clampf((REST_LENGTH_M + WHEEL_RADIUS_M) - dist, 0.0, REST_LENGTH_M)
			var comp_norm: float = comp_m / REST_LENGTH_M
			var comp_vel: float = (comp_m - _prev_wheel_comp[i] * REST_LENGTH_M) / maxf(dt, 0.0001)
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
	var grip_scale: float = config.tire_mu_grip / 1.15
	var drift_scale: float = config.tire_mu_drift / 1.95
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

		var max_lat_a: float = 180.0 * drift_scale if drifting else lerpf(20.5, 16.2, clampf((spd - 38.0) / 18.0, 0.0, 1.0)) * grip_scale
		if lat_accel_vec.length() > max_lat_a:
			lat_accel_vec = lat_accel_vec.normalized() * max_lat_a

		if not drifting:
			var lat_slip_v: float = horiz_vel.dot(right)
			var grip_align_a: Vector3 = -right * clampf(lat_slip_v * 14.0 * grip_scale, -max_lat_a, max_lat_a)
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


func _apply_wall_scrape_decel(horiz_vel: Vector3) -> void:
	if not _has_hard_contact or not _has_wall_contact or _last_wall_contact_normal_world.length_squared() < 0.01:
		return
	var tangent_velocity: Vector3 = horiz_vel - _last_wall_contact_normal_world * horiz_vel.dot(_last_wall_contact_normal_world)
	if tangent_velocity.length_squared() < 0.01:
		return
	apply_central_force(-tangent_velocity.normalized() * config.wall_scrape_decel * mass)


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
	visuals.update(delta)
	vfx.update(delta)
	if _vehicle_audio != null:
		_vehicle_audio.update_continuous(
			delta, speed_kmh, signed_speed_mps, actual_slip_deg,
			grounded_wheels, controller.drift_tier, controller.boost_timer > 0.0
		)



static func _signed_angle_y(from_dir: Vector3, to_dir: Vector3) -> float:
	var a: Vector3 = Vector3(from_dir.x, 0.0, from_dir.z).normalized()
	var b: Vector3 = Vector3(to_dir.x, 0.0, to_dir.z).normalized()
	if a.length_squared() < 0.0001 or b.length_squared() < 0.0001:
		return 0.0
	var cross_y: float = a.x * b.z - a.z * b.x
	var dot_ab: float = clampf(a.dot(b), -1.0, 1.0)
	return atan2(-cross_y, dot_ab)
