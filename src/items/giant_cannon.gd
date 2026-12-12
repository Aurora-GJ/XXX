class_name GiantCannonItem
extends VehicleItemBase

## Heavy siege cannon mounted on the ChassisCore roof socket. Always instance scenes/items/giant_cannon.tscn:
## the scene holds the cannon model (CannonRig, a GiantCannonVisuals) with TurretPivot, BarrelPivot and
## MuzzlePoint. This script owns the item side: parameters and buff hooks, aim profile, HUD status,
## equip / fire input, cooldown, turret aiming math, recoil on the car and the shell effects (GiantCannonVfx).

signal fired()

const COOLDOWN_SEC: float = 1.75
const RECOIL_IMPULSE_MPS: float = 9.5
const RECOIL_TORQUE_MULT: float = 6.5
const MOUNT_POSITION: Vector3 = Vector3(0.0, -0.14, 0.04)
const EQUIP_DROP_HEIGHT_M: float = 0.72
const EQUIP_DROP_SEC: float = 0.20

var cooldown_left: float = 0.0

@onready var rig: GiantCannonVisuals = $CannonRig

var _vfx: GiantCannonVfx = GiantCannonVfx.new()
var _equip_drop_timer: float = 99.0
var _equip_slammed: bool = true
var _was_reloading: bool = false
var _active_reload_dur: float = COOLDOWN_SEC
var _mount_rest_position: Vector3 = MOUNT_POSITION

func _init() -> void:
	item_id = "giant_cannon"
	display_name = "ITEM_GIANT_CANNON"
	mount_socket = "socket_roof"
	_init_default_params({
		"max_range_m": 65.0,
		"arc_height_bonus": 1.5,
		"aim_fov": 58.0,
		"aim_cam_dist": 15.0,
		"aim_cam_height": 4.2,
		"aim_sensitivity": 0.22,
		"damage": 85.0,
		"reload_sec": 1.75,
		"shell_speed": 84.0,
		"shell_gravity": 24.0,
		"explosion_radius": 18.0,
		"explosion_impulse": 320.0,
		"recoil_impulse": 9.5,
		"recoil_torque": 6.5,
		"drift_slip_nudge": 11.5,
		"equip_weight_drop": 4.8,
	})


func get_tweak_schema() -> Array[Dictionary]:
	# Bold wide bounds for free experimentation & future buff / party-mode scaling!
	return [
		{"key": "max_range_m", "label": "最大射程", "desc": "超出射程时落点锁定在最大射程边缘，不限制视角自由转动", "group": "大炮瞄准系统", "unit": "m", "min": 10.0, "max": 400.0, "step": 5.0},
		{"key": "arc_height_bonus", "label": "弹道抛物线拱度", "desc": "越大弧线越高越像迫击炮，越小越平直高速", "group": "大炮瞄准系统", "unit": "", "min": 0.0, "max": 25.0, "step": 0.25},
		{"key": "aim_fov", "label": "瞄准视角广角 FOV", "desc": "右键进入大炮瞄准时的镜头广角", "group": "大炮瞄准系统", "unit": "°", "min": 25.0, "max": 110.0, "step": 1.0},
		{"key": "aim_cam_dist", "label": "瞄准镜头距离", "desc": "右键瞄准时相机与车身的距离", "group": "大炮瞄准系统", "unit": "m", "min": 4.0, "max": 60.0, "step": 0.5},
		{"key": "aim_cam_height", "label": "瞄准镜头高度", "desc": "右键瞄准时相机的抬升高度", "group": "大炮瞄准系统", "unit": "m", "min": 0.5, "max": 25.0, "step": 0.25},
		{"key": "aim_sensitivity", "label": "瞄准鼠标灵敏度", "desc": "右键瞄准时的视角转动速度（炮塔严格跟随）", "group": "大炮瞄准系统", "unit": "", "min": 0.02, "max": 1.50, "step": 0.01},

		{"key": "damage", "label": "炮弹伤害", "desc": "直击与核心爆炸伤害（可供后续对战/破坏与增益倍率叠加）", "group": "大炮武器与弹道", "unit": "HP", "min": 5.0, "max": 1000.0, "step": 5.0},
		{"key": "reload_sec", "label": "装弹时间", "desc": "开炮冷却时间（支持极速连发或超重炮蓄力测试）", "group": "大炮武器与弹道", "unit": "s", "min": 0.10, "max": 10.0, "step": 0.05},
		{"key": "shell_speed", "label": "炮弹飞行速度", "desc": "炮弹水平飞行速度，越大越快命中目标", "group": "大炮武器与弹道", "unit": "m/s", "min": 15.0, "max": 400.0, "step": 5.0},
		{"key": "shell_gravity", "label": "炮弹重力加速度", "desc": "越大弹道弯曲越明显，越小弹道越平直", "group": "大炮武器与弹道", "unit": "m/s²", "min": 1.0, "max": 150.0, "step": 1.0},
		{"key": "explosion_radius", "label": "爆炸冲击半径", "desc": "炮弹命中后的冲击波与击飞作用范围", "group": "大炮武器与弹道", "unit": "m", "min": 2.0, "max": 80.0, "step": 1.0},
		{"key": "explosion_impulse", "label": "爆炸击飞冲量", "desc": "爆炸对周围物体和车辆的击飞力度", "group": "大炮武器与弹道", "unit": "", "min": 0.0, "max": 2500.0, "step": 20.0},

		{"key": "recoil_impulse", "label": "开炮后坐力推力", "desc": "开炮对车身的反推速度冲量（漂移时可用来推进或甩尾）", "group": "后坐力与漂移联动", "unit": "m/s", "min": 0.0, "max": 60.0, "step": 0.5},
		{"key": "recoil_torque", "label": "悬挂下压力矩", "desc": "开炮时把车身悬挂压下去的俯仰/侧倾力度", "group": "后坐力与漂移联动", "unit": "", "min": 0.0, "max": 40.0, "step": 0.5},
		{"key": "drift_slip_nudge", "label": "漂移侧射修角幅度", "desc": "漂移中向侧方开炮对漂移角度的微调幅度", "group": "后坐力与漂移联动", "unit": "°", "min": 0.0, "max": 45.0, "step": 0.5},
		{"key": "equip_weight_drop", "label": "装备压车力度", "desc": "按 Q 装上大炮时把整车压下去的重量感力度", "group": "后坐力与漂移联动", "unit": "m/s", "min": 0.0, "max": 30.0, "step": 0.5},
	]


func get_aim_profile() -> Dictionary:
	return {
		"uses_aim_mode": is_equipped,
		"max_range_m": get_stat("max_range_m", 65.0),
		"aim_fov": get_stat("aim_fov", 58.0),
		"cam_dist": get_stat("aim_cam_dist", 15.0),
		"cam_height": get_stat("aim_cam_height", 4.2),
		"sensitivity": get_stat("aim_sensitivity", 0.22),
		"show_range_ring": is_equipped,
		"show_ground_reticle": is_equipped,
	}


func get_hud_status() -> Dictionary:
	var localized_name: String = tr(display_name)
	var equip_key: String = InputHub.prompt_for("equip_item")
	var fire_key: String = InputHub.prompt_for("fire_item")
	if not is_equipped:
		return {
			"equipped": false,
			"label": "[%s] %s %s" % [equip_key, localized_name, tr("ITEM_UNEQUIPPED")],
			"color": Color(0.65, 0.70, 0.78, 0.85),
			"ready_ratio": 0.0,
			"cooldown_left": 0.0,
		}
	if cooldown_left > 0.0:
		var dur: float = maxf(_active_reload_dur, 0.1)
		return {
			"equipped": true,
			"label": "%s  %s %.1fs" % [localized_name, tr("ITEM_RELOADING"), cooldown_left],
			"color": Color("#F59E0B"),
			"ready_ratio": clampf(1.0 - cooldown_left / dur, 0.0, 1.0),
			"cooldown_left": cooldown_left,
		}
	var fire_hint: String = fire_key if InputHub.gamepad_active() else "%s / %s" % [fire_key, tr("ITEM_AIM_LEFT_CLICK")]
	return {
		"equipped": true,
		"label": "%s  %s [%s]" % [localized_name, tr("ITEM_READY"), fire_hint],
		"color": Color("#34D399"),
		"ready_ratio": 1.0,
		"cooldown_left": 0.0,
	}


func _ready() -> void:
	# Run AFTER DriftCamera (process_priority = -10) so turret, muzzle & trajectory arc
	# stay 100% locked to this frame's aim_world_point even during fast mouse flicks!
	process_priority = 10
	_mount_rest_position = position
	_sync_roof_shell_swap()


func _sync_roof_shell_swap() -> void:
	if owner_car != null and owner_car.chassis_rig != null:
		owner_car.chassis_rig.set_socket_hidden_for_equipment("socket_roof_shell", is_equipped)


func set_equipped(equip: bool) -> void:
	var was_equipped: bool = is_equipped
	is_equipped = equip
	visible = equip
	_sync_roof_shell_swap()
	if equip and not was_equipped:
		_trigger_equip_weight_drop()


func _trigger_equip_weight_drop() -> void:
	_equip_drop_timer = 0.0
	_equip_slammed = false
	position = _mount_rest_position + Vector3(0.0, EQUIP_DROP_HEIGHT_M, 0.0)


func handle_vehicle_input(input: VehicleInput) -> void:
	if input.equip_item_pressed:
		set_equipped(not is_equipped)
		owner_car.telemetry_event.emit("Giant Cannon: %s" % ("EQUIPPED" if is_equipped else "UNEQUIPPED"))
	if input.fire_item_pressed:
		try_fire()


func _exit_tree() -> void:
	# Never leave the game stuck in slow motion if the cannon is freed mid-hitstop (scene change, unmount).
	Hitstop.release_owner(self)
	_vfx.dispose()


func on_mounted() -> void:
	_mount_rest_position = position
	_sync_roof_shell_swap()


func on_unmounted() -> void:
	if is_instance_valid(owner_car) and is_instance_valid(owner_car.chassis_rig):
		owner_car.chassis_rig.set_socket_hidden_for_equipment("socket_roof_shell", false)


func _process(delta: float) -> void:
	if cooldown_left > 0.0:
		cooldown_left = maxf(0.0, cooldown_left - delta)
		if cooldown_left <= 0.0 and _was_reloading:
			_was_reloading = false
			rig.play_ready_pulse()

	# 0. Heavy weight-drop & chassis squat animation when equipping the giant cannon!
	_update_equip_drop_animation(delta)

	# 1. Turret aim lock (runs BEFORE mechanical animation so barrel + muzzle + trajectory stay 100% collinear!)
	if is_equipped and owner_car != null:
		_update_turret_aim(delta)

	# 2. Recoil, diegetic reload and muzzle blast animation on the model
	rig.animate(delta, cooldown_left, _active_reload_dur)

	# 3. Real-time 3D parabolic trajectory preview line (strictly aligned with updated muzzle pose!)
	if is_equipped and owner_car != null:
		_update_aim_trajectory_arc()
	else:
		rig.hide_trajectory_arc()

	# 4. Update flying shells, ground overpressure waves, explosions & craters
	_vfx.update(delta, target_cam)


func _update_equip_drop_animation(delta: float) -> void:
	if _equip_drop_timer >= EQUIP_DROP_SEC:
		position = _mount_rest_position
		return
	_equip_drop_timer += delta
	var k: float = clampf(_equip_drop_timer / EQUIP_DROP_SEC, 0.0, 1.0)
	# Heavy gravity slam onto the rollcage roof
	var drop_y: float = lerpf(EQUIP_DROP_HEIGHT_M, 0.0, k * k)
	position = _mount_rest_position + Vector3(0.0, drop_y, 0.0)
	if k >= 1.0 and not _equip_slammed:
		_equip_slammed = true
		rig.play_equip_squat()
		if owner_car != null:
			owner_car.apply_item_mount_impulse(get_stat("equip_weight_drop", 4.8))
			_vfx.spawn_firing_ground_wave(owner_car.get_parent(), owner_car.global_position)
		if target_cam != null:
			target_cam.trigger_shake(0.24)


func _compute_live_trajectory(muzzle_pos: Vector3, target_pt: Vector3) -> Dictionary:
	var traj: Dictionary = GiantCannonVfx.solve_parabola(
		muzzle_pos,
		target_pt,
		get_stat("shell_speed", GiantCannonVfx.BALL_SPEED_MPS),
		get_stat("shell_gravity", GiantCannonVfx.BALL_GRAVITY_MPS2),
		get_stat("arc_height_bonus", 1.5)
	)
	traj["explosion_radius"] = get_stat("explosion_radius", GiantCannonVfx.EXPLOSION_RADIUS_M)
	traj["explosion_impulse"] = get_stat("explosion_impulse", GiantCannonVfx.EXPLOSION_IMPULSE)
	traj["damage"] = get_stat("damage", 85.0)
	return traj


func _update_aim_trajectory_arc() -> void:
	if target_cam == null or not target_cam.is_aiming:
		rig.hide_trajectory_arc()
		return
	var traj: Dictionary = _compute_live_trajectory(rig.muzzle_point.global_position, target_cam.aim_world_point)
	var base_col: Color
	if cooldown_left > 0.0:
		base_col = Color(1.0, 0.35, 0.14, 0.65)
	elif target_cam.aim_clamped:
		base_col = Color(0.28, 0.92, 1.0, 0.90)
	else:
		base_col = Color(1.0, 0.86, 0.20, 0.92)
	rig.draw_trajectory_arc(traj, base_col, target_cam.global_position)


func _update_turret_aim(delta: float) -> void:
	if target_cam != null and target_cam.is_aiming:
		# Direct 1:1 zero-lag alignment so barrel, muzzle, 3D trajectory line, and landing point
		# ALWAYS stay on one exact straight line (speed is governed purely by aim sensitivity!)
		var aim_pt: Vector3 = target_cam.aim_world_point
		var local_target: Vector3 = to_local(aim_pt)
		rig.set_turret_yaw(atan2(-local_target.x, -local_target.z))
		var traj: Dictionary = _compute_live_trajectory(rig.barrel_pivot.global_position, aim_pt)
		var v0: Vector3 = traj["v0"]
		var horiz_spd: float = maxf(Vector2(v0.x, v0.z).length(), 1.0)
		rig.set_barrel_pitch(clampf(atan2(v0.y, horiz_spd), deg_to_rad(-14.0), deg_to_rad(56.0)))
		return
	# Smoothly return to forward rest pose when not aiming
	rig.relax_aim(delta)

func try_fire() -> bool:
	if not is_equipped or cooldown_left > 0.0 or owner_car == null:
		return false

	_active_reload_dur = maxf(get_stat("reload_sec", COOLDOWN_SEC), 0.1)
	cooldown_left = _active_reload_dur
	_was_reloading = true
	rig.play_fire()

	var muzzle_pos: Vector3 = rig.muzzle_point.global_position
	var fire_dir: Vector3 = -rig.muzzle_point.global_basis.z.normalized()
	var traj: Dictionary
	if target_cam != null and target_cam.is_aiming:
		traj = _compute_live_trajectory(muzzle_pos, target_cam.aim_world_point)
		fire_dir = (traj["v0"] as Vector3).normalized()
	else:
		# Hip-fire: lock onto ground point ahead at 65% max range along barrel direction (zero car inertia!)
		var hip_range: float = get_stat("max_range_m", 65.0) * 0.65
		var flat_dir: Vector3 = Vector3(fire_dir.x, 0.0, fire_dir.z).normalized()
		if flat_dir.length_squared() < 0.01:
			flat_dir = -owner_car.global_basis.z
		var hip_target: Vector3 = Vector3(muzzle_pos.x, owner_car.global_position.y + 0.08, muzzle_pos.z) + flat_dir * hip_range
		traj = _compute_live_trajectory(muzzle_pos, hip_target)
		fire_dir = (traj["v0"] as Vector3).normalized()

	# Drift-safe heavy recoil driven by self-contained item stats (buff-ready!)
	owner_car.apply_item_recoil(
		fire_dir,
		get_stat("recoil_impulse", RECOIL_IMPULSE_MPS),
		get_stat("recoil_torque", RECOIL_TORQUE_MULT),
		get_stat("drift_slip_nudge", 11.5)
	)

	# Downward ground overpressure shockwave ring under the car!
	_vfx.spawn_firing_ground_wave(owner_car.get_parent(), owner_car.global_position)

	# Visceral micro-hitstop + heavy camera recoil shake + FOV punch!
	Hitstop.request(get_tree(), 0.22, 0.052, self)
	if target_cam != null:
		target_cam.trigger_shake(0.68)
		target_cam.trigger_fov_kick(5.5)

	_vfx.spawn_cannonball(owner_car.get_parent(), owner_car, traj)
	fired.emit()
	owner_car.telemetry_event.emit("HEAVY SIEGE CANNON FIRED!")
	return true
