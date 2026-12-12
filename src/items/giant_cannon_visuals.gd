class_name GiantCannonVisuals
extends Node3D

## Animated model of the giant cannon (the CannonRig node of scenes/items/giant_cannon.tscn).
## The scene holds the mount, turret, barrel, breech, reload gauge, beacons and muzzle effects.
## GiantCannonItem owns firing, cooldown and aiming math and drives this rig through its public methods:
## turret pose, recoil / breech / spring / strut animation, the diegetic reload, muzzle flash and the
## live trajectory arc.

const REST_PITCH_DEG: float = 8.0
const READY_PULSE_SEC: float = 0.42
const EQUIP_SQUAT_SEC: float = 0.28
const MUZZLE_FLASH_SEC: float = 0.26
const TURRET_REST_Y: float = 0.14
const BREECH_REST_Z: float = 1.02

## Yaw node. Its rotation.y is the turret heading relative to the car.
@onready var turret_pivot: Node3D = %TurretPivot
## Pitch node. Shell trajectories are solved from its position.
@onready var barrel_pivot: Node3D = %BarrelPivot
## Shell spawn point at the muzzle (forward = -Z).
@onready var muzzle_point: Marker3D = %MuzzlePoint
@onready var _carriage_shudder: Node3D = %CarriageShudder
@onready var _barrel_recoil_node: Node3D = %BarrelRecoilNode
@onready var _barrel_body_node: Node3D = %BarrelBodyNode
@onready var _breech_block: Node3D = %BreechBlock
@onready var _breech_smoke: GPUParticles3D = %BreechSteam
@onready var _loader_shell: Node3D = %ReloadShellVisual
@onready var _ready_ring: MeshInstance3D = %ReloadReadyPulseRing
@onready var _spring_l: Node3D = %RecoilSpring_L
@onready var _spring_r: Node3D = %RecoilSpring_R
@onready var _muzzle_cone: MeshInstance3D = %MuzzleFlameCone
@onready var _muzzle_side_l: MeshInstance3D = %MuzzleSideFlame_L
@onready var _muzzle_side_r: MeshInstance3D = %MuzzleSideFlame_R
@onready var _muzzle_dome: MeshInstance3D = %MuzzleShockDome
@onready var _muzzle_flash_light: OmniLight3D = %MuzzleFlashLight
@onready var _muzzle_smoke: GPUParticles3D = %MuzzleSmoke
@onready var _muzzle_sparks: GPUParticles3D = %MuzzleSparks
@onready var _aim_arc_inst: MeshInstance3D = %AimTrajectoryArc

var _muzzle_rings: Array[MeshInstance3D] = []
var _mount_rods: Array[Node3D] = []
var _mount_rod_rest_y: PackedFloat32Array = PackedFloat32Array()
var _reload_bar_mats: Array[StandardMaterial3D] = []
var _heat_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _dome_mat: StandardMaterial3D
var _beacon_mat: StandardMaterial3D
var _ready_ring_mat: StandardMaterial3D
var _aim_arc_mesh: ImmediateMesh = ImmediateMesh.new()

var _recoil_timer: float = 99.0
var _flash_timer: float = 0.0
var _heat_glow: float = 0.0
var _ready_pulse_timer: float = 0.0
var _equip_squat_timer: float = 0.0
var _breech_vented: bool = true
var _base_pitch_rad: float = deg_to_rad(REST_PITCH_DEG)


func _ready() -> void:
	for child in muzzle_point.get_children():
		if String(child.name).begins_with("MachRing"):
			_muzzle_rings.append(child as MeshInstance3D)
	# Each diagonal mount strut slides its chrome rod out under recoil and equip squat.
	for child in get_children():
		if String(child.name).begins_with("HydraulicMountStrut"):
			var rod: Node3D = child.get_node("MountHydRod") as Node3D
			_mount_rods.append(rod)
			_mount_rod_rest_y.append(rod.position.y)
	for i in range(5):
		var bar: MeshInstance3D = _carriage_shudder.get_node("ReloadBar_%d" % i) as MeshInstance3D
		_reload_bar_mats.append(bar.material_override as StandardMaterial3D)
	# These materials are local to the scene, so each cannon instance animates its own copies.
	_heat_mat = (%BoreHeatRing as MeshInstance3D).material_override as StandardMaterial3D
	_ring_mat = _muzzle_rings[0].material_override as StandardMaterial3D
	_dome_mat = _muzzle_dome.material_override as StandardMaterial3D
	_beacon_mat = (_carriage_shudder.get_node("ReadyBeacon_-1") as MeshInstance3D).material_override as StandardMaterial3D
	_ready_ring_mat = _ready_ring.material_override as StandardMaterial3D
	_aim_arc_inst.mesh = _aim_arc_mesh


## Starts the full firing sequence: barrel slam, breech vent, muzzle flame, shockwaves, smoke and sparks.
func play_fire() -> void:
	_ready_pulse_timer = 0.0
	_recoil_timer = 0.0
	_breech_vented = false
	_flash_timer = MUZZLE_FLASH_SEC
	_heat_glow = 1.0
	_muzzle_smoke.restart()
	_muzzle_smoke.emitting = true
	_muzzle_sparks.restart()
	_muzzle_sparks.emitting = true


## Emerald ring flash and lock-in twitch when a reload finishes.
func play_ready_pulse() -> void:
	_ready_pulse_timer = READY_PULSE_SEC


## Mount struts compress when the dropped cannon lands on the roof.
func play_equip_squat() -> void:
	_equip_squat_timer = EQUIP_SQUAT_SEC


func set_turret_yaw(yaw_rad: float) -> void:
	turret_pivot.rotation.y = yaw_rad


func set_barrel_pitch(pitch_rad: float) -> void:
	_base_pitch_rad = pitch_rad


## Eases the turret back to straight ahead and the barrel to its resting elevation.
func relax_aim(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	var yaw_diff: float = wrapf(0.0 - turret_pivot.rotation.y, -PI, PI)
	turret_pivot.rotation.y = wrapf(turret_pivot.rotation.y + yaw_diff * (1.0 - exp(-9.0 * dt)), -PI, PI)
	_base_pitch_rad = lerpf(_base_pitch_rad, deg_to_rad(REST_PITCH_DEG), 1.0 - exp(-9.0 * dt))


## Advances every mechanical and effect animation by one frame.
func animate(delta: float, cooldown_left: float, reload_duration: float) -> void:
	_update_mechanical_animation(delta)
	_update_diegetic_reload(delta, cooldown_left, reload_duration)
	_update_muzzle_vfx(delta)


func hide_trajectory_arc() -> void:
	_aim_arc_inst.visible = false


## Camera-facing ribbon along the solved shell parabola (world space).
func draw_trajectory_arc(traj: Dictionary, base_col: Color, cam_pos: Vector3) -> void:
	_aim_arc_inst.visible = true
	var dur: float = float(traj["duration"])
	var segs: int = 30
	_aim_arc_mesh.clear_surfaces()
	_aim_arc_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var phase: float = float(Time.get_ticks_msec()) * 0.008
	for i in range(segs):
		var t0: float = (float(i) / float(segs)) * dur
		var t1: float = (float(i + 1) / float(segs)) * dur
		var a: Vector3 = GiantCannonVfx.eval_parabola(traj, t0)
		var b: Vector3 = GiantCannonVfx.eval_parabola(traj, t1)
		var dir: Vector3 = (b - a).normalized()
		var to_cam: Vector3 = (cam_pos - a).normalized()
		var side: Vector3 = dir.cross(to_cam)
		if side.length_squared() < 0.001:
			side = Vector3.RIGHT
		var frac: float = float(i) / float(segs)
		var pulse: float = 0.72 + 0.28 * sin(frac * 18.0 - phase)
		var hw: float = lerpf(0.11, 0.18, frac) * (0.85 + 0.15 * pulse)
		side = side.normalized() * hw
		var c: Color = base_col
		c.a *= (0.45 + 0.55 * pulse)
		_aim_arc_mesh.surface_set_color(c)
		_aim_arc_mesh.surface_add_vertex(a - side)
		_aim_arc_mesh.surface_add_vertex(a + side)
		_aim_arc_mesh.surface_add_vertex(b + side)
		_aim_arc_mesh.surface_add_vertex(a - side)
		_aim_arc_mesh.surface_add_vertex(b + side)
		_aim_arc_mesh.surface_add_vertex(b - side)
	_aim_arc_mesh.surface_end()


func _set_mount_rods_offset(offset: float) -> void:
	for i in range(_mount_rods.size()):
		_mount_rods[i].position.y = _mount_rod_rest_y[i] + offset


func _update_mechanical_animation(delta: float) -> void:
	var muzzle_whip_rad: float = 0.0

	if _recoil_timer < 1.10:
		_recoil_timer += delta
		var t: float = _recoil_timer
		var recoil_z: float = 0.0
		var bulge_xy: float = 1.0
		var bulge_z: float = 1.0
		var breech_open: float = 0.0

		if t < 0.065:
			# Stage 1: Violent slam backward + chamber overpressure bulge!
			var k: float = t / 0.065
			var ease_out: float = 1.0 - pow(1.0 - k, 3.0)
			recoil_z = 0.88 * ease_out
			muzzle_whip_rad = deg_to_rad(11.5) * ease_out
			bulge_xy = lerpf(1.18, 1.04, k)
			bulge_z = lerpf(0.84, 0.96, k)
			breech_open = 0.22 * ease_out
		elif t < 0.16:
			# Stage 2: Heavy mechanical dwell at full hydraulic compression
			recoil_z = 0.88
			muzzle_whip_rad = deg_to_rad(11.5)
			breech_open = 0.24
			if not _breech_vented:
				_breech_vented = true
				_breech_smoke.restart()
				_breech_smoke.emitting = true
		elif t < 0.88:
			# Stage 3: Deliberate heavy hydraulic creep forward + slight mechanical clunk
			var k: float = (t - 0.16) / 0.72
			var smooth_k: float = k * k * (3.0 - 2.0 * k)
			recoil_z = lerpf(0.88, -0.04, smooth_k)
			muzzle_whip_rad = lerpf(deg_to_rad(11.5), deg_to_rad(-1.2), smooth_k)
			breech_open = lerpf(0.24, 0.0, clampf(k * 1.4, 0.0, 1.0))
		else:
			# Stage 4: Settle clunk back to 0
			var k: float = clampf((t - 0.88) / 0.22, 0.0, 1.0)
			recoil_z = lerpf(-0.04, 0.0, k)
			muzzle_whip_rad = lerpf(deg_to_rad(-1.2), 0.0, k)

		_barrel_recoil_node.position.z = recoil_z
		_barrel_body_node.scale = Vector3(bulge_xy, bulge_xy, bulge_z)
		_breech_block.position.z = BREECH_REST_Z + breech_open

		# Compress twin bronze recoil springs proportionally to barrel slide!
		var spring_scale_z: float = clampf(1.0 - (recoil_z / 0.88) * 0.58, 0.40, 1.05)
		_spring_l.scale = Vector3(1.0 + (1.0 - spring_scale_z) * 0.16, 1.0 + (1.0 - spring_scale_z) * 0.16, spring_scale_z)
		_spring_r.scale = _spring_l.scale

		# Brief violent carriage shudder (0 -> 0.24s)
		if t < 0.24:
			var sh: float = (1.0 - t / 0.24) * 0.055
			_carriage_shudder.position = Vector3(randf_range(-sh, sh), randf_range(-sh, sh), randf_range(-sh, sh))
		else:
			_carriage_shudder.position = Vector3.ZERO

		# Compress the 4 diagonal chassis hydraulic stabilizer struts under recoil shock!
		var mount_comp: float = clampf((recoil_z / 0.88) * 0.16, 0.0, 0.16)
		turret_pivot.position.y = TURRET_REST_Y - mount_comp * 0.42
		_set_mount_rods_offset(mount_comp)
	else:
		_barrel_recoil_node.position.z = 0.0
		_barrel_body_node.scale = Vector3.ONE
		_breech_block.position.z = BREECH_REST_Z
		_spring_l.scale = Vector3.ONE
		_spring_r.scale = Vector3.ONE
		_carriage_shudder.position = Vector3.ZERO
		turret_pivot.position.y = TURRET_REST_Y
		_set_mount_rods_offset(0.0)

	if _equip_squat_timer > 0.0:
		_equip_squat_timer = maxf(0.0, _equip_squat_timer - delta)
		var eq_comp: float = sin((_equip_squat_timer / EQUIP_SQUAT_SEC) * PI) * 0.14
		turret_pivot.position.y = minf(turret_pivot.position.y, TURRET_REST_Y - eq_comp * 0.45)
		for i in range(_mount_rods.size()):
			_mount_rods[i].position.y = maxf(_mount_rods[i].position.y, _mount_rod_rest_y[i] + eq_comp)

	barrel_pivot.rotation.x = _base_pitch_rad + muzzle_whip_rad

	# Glowing breech/bore heat vents cool down smoothly over cooldown
	if _heat_glow > 0.01:
		_heat_glow = maxf(0.0, _heat_glow - delta * 0.65)
	_heat_mat.emission_energy_multiplier = 0.35 + _heat_glow * 14.5


func _update_diegetic_reload(delta: float, cooldown_left: float, reload_duration: float) -> void:
	var reload_dur: float = maxf(reload_duration, 0.2)
	var progress: float = 1.0 - clampf(cooldown_left / reload_dur, 0.0, 1.0)
	var is_reloading: bool = cooldown_left > 0.0

	# 1. Visible brass siege shell rises from rear loader cradle & rams straight into the open breech!
	if is_reloading:
		if progress > 0.22 and progress < 0.86:
			_loader_shell.visible = true
			if progress < 0.46:
				# Rise up behind the open breech
				var rk: float = (progress - 0.22) / 0.24
				var ease_r: float = 1.0 - pow(1.0 - rk, 2.5)
				_loader_shell.position = Vector3(0.0, lerpf(-0.52, 0.0, ease_r), 1.62)
				_loader_shell.rotation_degrees = Vector3(lerpf(-28.0, 0.0, ease_r), 0.0, 0.0)
			else:
				# Ram straight forward into the breech!
				var sk: float = (progress - 0.46) / 0.40
				var ease_s: float = sk * sk * (3.0 - 2.0 * sk)
				_loader_shell.position = Vector3(0.0, 0.0, lerpf(1.62, 0.56, ease_s))
				_loader_shell.rotation_degrees = Vector3.ZERO
			# Keep breechblock visibly popped open while shell is ramming in
			_breech_block.position.z = maxf(_breech_block.position.z, 1.24)
		elif progress >= 0.86:
			# Breechblock slams shut ("CLUNK!")
			_loader_shell.visible = false
			var ck: float = clampf((progress - 0.86) / 0.14, 0.0, 1.0)
			_breech_block.position.z = lerpf(1.24, BREECH_REST_Z, ck * ck)
		else:
			_loader_shell.visible = false
	else:
		_loader_shell.visible = false

	# 2. Rear-facing 5-segment LED reload bar + dual ready beacons (clear at a glance from chase cam!)
	var lit_count: int = int(floor(progress * 5.0))
	for bi in range(_reload_bar_mats.size()):
		var bm: StandardMaterial3D = _reload_bar_mats[bi]
		if not is_reloading:
			var boost: float = 12.0 if _ready_pulse_timer > 0.0 else 6.0
			bm.albedo_color = Color("#3BFF8C")
			bm.emission = Color("#3BFF8C")
			bm.emission_energy_multiplier = boost
		elif bi < lit_count:
			bm.albedo_color = Color("#FF9F1C")
			bm.emission = Color("#FF9F1C")
			bm.emission_energy_multiplier = 5.5
		else:
			bm.albedo_color = Color("#1B2028")
			bm.emission = Color("#1B2028")
			bm.emission_energy_multiplier = 0.0

	if is_reloading:
		var blink: float = 0.5 + 0.5 * sin(progress * 26.0)
		_beacon_mat.albedo_color = Color("#FF4D1A")
		_beacon_mat.emission = Color("#FF4D1A")
		_beacon_mat.emission_energy_multiplier = lerpf(1.5, 6.0, blink)
	else:
		_beacon_mat.albedo_color = Color("#3BFF8C")
		_beacon_mat.emission = Color("#3BFF8C")
		_beacon_mat.emission_energy_multiplier = 12.0 if _ready_pulse_timer > 0.0 else 6.5

	# 3. Crisp emerald ready-pulse flash ring + mechanical lock-in twitch when reload completes!
	if _ready_pulse_timer > 0.0:
		_ready_pulse_timer = maxf(0.0, _ready_pulse_timer - delta)
		var pt: float = 1.0 - (_ready_pulse_timer / READY_PULSE_SEC)
		_ready_ring.visible = _ready_pulse_timer > 0.0
		var rs: float = lerpf(0.85, 2.65, pow(pt, 0.45))
		_ready_ring.scale = Vector3(rs, rs, 1.0)
		_ready_ring_mat.albedo_color.a = (1.0 - pt) * 0.92
		if pt < 0.25:
			_barrel_recoil_node.position.z = -0.06 * sin((pt / 0.25) * PI)
	else:
		_ready_ring.visible = false


func _update_muzzle_vfx(delta: float) -> void:
	if _flash_timer <= 0.0:
		return
	_flash_timer = maxf(0.0, _flash_timer - delta)
	var t: float = 1.0 - (_flash_timer / MUZZLE_FLASH_SEC)
	var alive: bool = _flash_timer > 0.0
	_muzzle_flash_light.light_energy = (1.0 - t) * 28.0

	# Main muzzle flame cone + twin side muzzle-brake flame jets
	var flame_on: bool = alive and t < 0.52
	var ft: float = clampf(t / 0.52, 0.0, 1.0)
	_muzzle_cone.visible = flame_on
	_muzzle_cone.scale = Vector3(lerpf(1.45, 0.35, ft), lerpf(1.55, 0.25, ft), lerpf(1.45, 0.35, ft))
	_muzzle_side_l.visible = flame_on
	_muzzle_side_r.visible = flame_on
	var side_s: Vector3 = Vector3(lerpf(1.3, 0.3, ft), lerpf(1.5, 0.2, ft), lerpf(1.3, 0.3, ft))
	_muzzle_side_l.scale = side_s
	_muzzle_side_r.scale = side_s

	# Expanding translucent forward shockwave dome
	_muzzle_dome.visible = alive and t < 0.78
	var dt: float = clampf(t / 0.78, 0.0, 1.0)
	var ds: float = lerpf(0.7, 5.4, pow(dt, 0.45))
	_muzzle_dome.position = Vector3(0.0, 0.0, -lerpf(0.3, 2.2, dt))
	_muzzle_dome.scale = Vector3(ds, ds, ds * 0.75)
	_dome_mat.albedo_color.a = (1.0 - dt) * (1.0 - dt) * 0.48

	# 3 staggered Mach shockwave rings racing forward!
	for idx in range(_muzzle_rings.size()):
		var ring: MeshInstance3D = _muzzle_rings[idx]
		ring.visible = alive
		var speed_mult: float = 1.0 - float(idx) * 0.24
		ring.position = Vector3(0.0, 0.0, -lerpf(0.2, 5.6 * speed_mult, pow(t, 0.65)))
		ring.scale = Vector3.ONE * lerpf(0.85, (5.2 - float(idx) * 1.0), pow(t, 0.55))
	_ring_mat.albedo_color.a = (1.0 - t) * 0.94
