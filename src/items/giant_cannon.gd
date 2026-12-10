class_name GiantCannonItem
extends VehicleItemBase

## Heavy Siege Cannon integrated directly into ChassisCore's rollcage roof:
## - Self-contained modular item: owns its own parameters, buff hooks, aim profile, and HUD status.
## - Faceted flat-shaded low-poly cast-iron barrel, flanged muzzle brake with twin side ports,
##   riveted reinforcement rings, bronze toothed elevation gears, recoil coil springs & glowing heat vents.
## - Living mechanical firing animation + diegetic on-cannon reload & ready lights.

signal fired()

const COOLDOWN_SEC: float = 1.75
const RECOIL_IMPULSE_MPS: float = 9.5
const RECOIL_TORQUE_MULT: float = 6.5

var cooldown_left: float = 0.0

var _vfx: GiantCannonVfx = GiantCannonVfx.new()
var _turntable: Node3D
var _carriage_shudder: Node3D
var _barrel_pivot: Node3D
var _barrel_recoil_node: Node3D
var _barrel_body_node: Node3D
var _breech_block: Node3D
var _loader_shell: Node3D
var _spring_l: Node3D
var _spring_r: Node3D
var _mount_pistons: Array[Dictionary] = []
var _reload_bar_mats: Array[StandardMaterial3D] = []
var _beacon_mat: StandardMaterial3D
var _ready_ring: MeshInstance3D
var _ready_ring_mat: StandardMaterial3D
var _muzzle_point: Marker3D
var _muzzle_flash_light: OmniLight3D
var _muzzle_cone: MeshInstance3D
var _muzzle_side_l: MeshInstance3D
var _muzzle_side_r: MeshInstance3D
var _muzzle_dome: MeshInstance3D
var _muzzle_rings: Array[MeshInstance3D] = []
var _muzzle_smoke: GPUParticles3D
var _muzzle_sparks: GPUParticles3D
var _breech_smoke: GPUParticles3D
var _aim_arc_mesh: ImmediateMesh
var _aim_arc_inst: MeshInstance3D
var _aim_arc_mat: StandardMaterial3D

# Dynamic animation states
var _recoil_timer: float = 99.0
var _flash_timer: float = 0.0
var _hitstop_timer: float = 0.0
var _heat_glow: float = 0.0
var _ready_pulse_timer: float = 0.0
var _equip_drop_timer: float = 99.0
var _equip_slammed: bool = true
var _equip_squat_timer: float = 0.0
var _was_reloading: bool = false
var _breech_vented: bool = true
var _active_reload_dur: float = COOLDOWN_SEC
var _turret_yaw_vel: float = 0.0
var _barrel_pitch_vel: float = 0.0
var _base_pitch_rad: float = deg_to_rad(8.0)

# Materials
var _iron_mat: StandardMaterial3D
var _dark_iron_mat: StandardMaterial3D
var _bore_mat: StandardMaterial3D
var _steel_mat: StandardMaterial3D
var _bronze_mat: StandardMaterial3D
var _heat_mat: StandardMaterial3D
var _muzzle_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _dome_mat: StandardMaterial3D


func _init() -> void:
	item_id = "giant_cannon"
	display_name = "巨型攻城炮"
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
	var equip_key: String = InputHub.prompt_for("equip_item")
	var fire_key: String = InputHub.prompt_for("fire_item")
	if not is_equipped:
		return {
			"equipped": false,
			"label": "[%s] %s (未装配)" % [equip_key, display_name],
			"color": Color(0.65, 0.70, 0.78, 0.85),
			"ready_ratio": 0.0,
			"cooldown_left": 0.0,
		}
	if cooldown_left > 0.0:
		var dur: float = maxf(_active_reload_dur, 0.1)
		return {
			"equipped": true,
			"label": "%s  装填 %.1fs" % [display_name, cooldown_left],
			"color": Color("#F59E0B"),
			"ready_ratio": clampf(1.0 - cooldown_left / dur, 0.0, 1.0),
			"cooldown_left": cooldown_left,
		}
	var fire_hint: String = fire_key if InputHub.gamepad_active() else "%s / 瞄准左键" % fire_key
	return {
		"equipped": true,
		"label": "%s  就绪 [%s]" % [display_name, fire_hint],
		"color": Color("#34D399"),
		"ready_ratio": 1.0,
		"cooldown_left": 0.0,
	}


func _ready() -> void:
	# Run AFTER DriftCamera (process_priority = -10) so turret, muzzle & trajectory arc
	# stay 100% locked to this frame's aim_world_point even during fast mouse flicks!
	process_priority = 10
	position = Vector3(0.0, -0.14, 0.04)
	_init_materials()
	_build_cannon_geometry()
	_sync_roof_shell_swap()


func _init_materials() -> void:
	_iron_mat = StandardMaterial3D.new()
	_iron_mat.albedo_color = Color("#4B5360")
	_iron_mat.roughness = 0.44
	_iron_mat.metallic = 0.62

	_dark_iron_mat = StandardMaterial3D.new()
	_dark_iron_mat.albedo_color = Color("#252A33")
	_dark_iron_mat.roughness = 0.56
	_dark_iron_mat.metallic = 0.50

	_bore_mat = StandardMaterial3D.new()
	_bore_mat.albedo_color = Color("#06070A")
	_bore_mat.roughness = 1.0
	_bore_mat.metallic = 0.0

	_steel_mat = StandardMaterial3D.new()
	_steel_mat.albedo_color = Color("#8D96A4")
	_steel_mat.roughness = 0.36
	_steel_mat.metallic = 0.78

	_bronze_mat = StandardMaterial3D.new()
	_bronze_mat.albedo_color = Color("#D68638")
	_bronze_mat.roughness = 0.38
	_bronze_mat.metallic = 0.72

	_heat_mat = StandardMaterial3D.new()
	_heat_mat.albedo_color = Color("#2C1A12")
	_heat_mat.emission_enabled = true
	_heat_mat.emission = Color("#FF5900")
	_heat_mat.emission_energy_multiplier = 0.4
	_heat_mat.roughness = 0.5

	_muzzle_mat = StandardMaterial3D.new()
	_muzzle_mat.albedo_color = Color(1.0, 0.92, 0.45, 0.96)
	_muzzle_mat.emission_enabled = true
	_muzzle_mat.emission = Color("#FFAE00")
	_muzzle_mat.emission_energy_multiplier = 14.0
	_muzzle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_muzzle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(1.0, 0.96, 0.80, 0.94)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color("#FFE082")
	_ring_mat.emission_energy_multiplier = 9.0
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_dome_mat = StandardMaterial3D.new()
	_dome_mat.albedo_color = Color(1.0, 0.92, 0.70, 0.46)
	_dome_mat.emission_enabled = true
	_dome_mat.emission = Color("#FFCC66")
	_dome_mat.emission_energy_multiplier = 5.5
	_dome_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dome_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_dome_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = Color("#3BFF8C")
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color("#3BFF8C")
	_beacon_mat.emission_energy_multiplier = 6.5
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ready_ring_mat = StandardMaterial3D.new()
	_ready_ring_mat.albedo_color = Color(0.25, 1.0, 0.58, 0.0)
	_ready_ring_mat.emission_enabled = true
	_ready_ring_mat.emission = Color("#3BFF8C")
	_ready_ring_mat.emission_energy_multiplier = 9.0
	_ready_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ready_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func _build_cannon_geometry() -> void:
	# 1. Heavy integrated chassis mount: bolted roof-rail saddle frame + gusset brackets
	#    + 4 diagonal hydraulic stabilizer struts gripping A/B/C rollcage pillars!
	_add_cyl(self, "TurretCollarLower", 0.70, 0.78, 0.16, 8, Vector3(0.0, 0.06, 0.0), _dark_iron_mat)
	_add_box(self, "CrossSubframeF", Vector3(1.16, 0.12, 0.18), Vector3(0.0, 0.02, -0.31), _dark_iron_mat)
	_add_box(self, "CrossSubframeR", Vector3(1.16, 0.12, 0.18), Vector3(0.0, 0.02, 0.39), _dark_iron_mat)
	# Heavy side longitudinal mounting rails clamped directly onto roof rollcage bars (x = +-0.50, y = 0.01)
	for sx in [-1.0, 1.0]:
		_add_box(self, "RoofSaddleRail_%d" % int(sx), Vector3(0.16, 0.13, 0.88), Vector3(sx * 0.50, 0.01, 0.04), _iron_mat)
		# Bolted U-clamps & bronze anchor pins locking onto A-top & B-top roof junctions
		for z_cl in [-0.31, 0.04, 0.39]:
			_add_box(self, "SaddleClamp", Vector3(0.22, 0.17, 0.14), Vector3(sx * 0.50, 0.01, z_cl), _dark_iron_mat)
			_add_box(self, "ClampBolt", Vector3(0.25, 0.06, 0.06), Vector3(sx * 0.50, 0.01, z_cl), _bronze_mat)

		# Heavy structural cross-bracing tubes into A-pillar, B-pillar & fastback C-pillar
		_add_tube(self, Vector3(sx * 0.50, 0.02, -0.31), Vector3(sx * 0.64, -0.40, -0.81), 0.044, _dark_iron_mat)
		_add_tube(self, Vector3(sx * 0.50, 0.02, 0.39), Vector3(sx * 0.65, -0.40, 0.39), 0.048, _dark_iron_mat)
		_add_tube(self, Vector3(sx * 0.50, 0.02, 0.39), Vector3(sx * 0.54, -0.42, 0.97), 0.044, _dark_iron_mat)
		# Diagonal shear truss tying front saddle to B-pillar waist
		_add_tube(self, Vector3(sx * 0.50, 0.01, -0.26), Vector3(sx * 0.65, -0.38, 0.36), 0.032, _iron_mat)

		# 4 Heavy Diagonal Hydraulic Stabilizer Struts (upper cylinder + sliding chrome piston rod + clevis mounts!)
		# Front hydraulic stabilizer: turret collar shoulder -> A-pillar cowl waist anchor
		_add_hydraulic_strut(Vector3(sx * 0.56, 0.06, -0.18), Vector3(sx * 0.65, -0.40, -0.76))
		# Rear heavy recoil-absorbing hydraulic stabilizer: turret collar rear -> rear shock-tower / fastback frame
		_add_hydraulic_strut(Vector3(sx * 0.56, 0.06, 0.28), Vector3(sx * 0.56, -0.42, 0.98))

		# Bolted chassis anchor footplates where struts meet the rollcage waist
		_add_box(self, "CowlAnchorPlate", Vector3(0.18, 0.14, 0.20), Vector3(sx * 0.64, -0.40, -0.78), _dark_iron_mat)
		_add_box(self, "CowlAnchorPin", Vector3(0.22, 0.07, 0.07), Vector3(sx * 0.64, -0.40, -0.78), _bronze_mat)
		_add_box(self, "BWaistClamp", Vector3(0.18, 0.16, 0.18), Vector3(sx * 0.65, -0.40, 0.39), _dark_iron_mat)
		_add_box(self, "RearAnchorPlate", Vector3(0.18, 0.14, 0.22), Vector3(sx * 0.55, -0.42, 0.97), _dark_iron_mat)
		_add_box(self, "RearAnchorPin", Vector3(0.22, 0.07, 0.07), Vector3(sx * 0.55, -0.42, 0.97), _bronze_mat)

	# Rear cross-frame stabilizer bar tying the left & right rear shock-tower anchors together
	_add_tube(self, Vector3(-0.55, -0.40, 0.97), Vector3(0.55, -0.40, 0.97), 0.038, _steel_mat)

	# 2. Swivel turntable (360-deg heavy yaw) + shudder sub-node
	_turntable = Node3D.new()
	_turntable.name = "Turntable"
	_turntable.position = Vector3(0.0, 0.14, 0.0)
	add_child(_turntable)

	_carriage_shudder = Node3D.new()
	_carriage_shudder.name = "CarriageShudder"
	_turntable.add_child(_carriage_shudder)

	_add_cyl(_carriage_shudder, "SwivelGearRing", 0.66, 0.70, 0.14, 10, Vector3(0.0, 0.05, 0.0), _iron_mat)
	# Gear teeth studs around swivel ring
	for ti in range(10):
		var a: float = (float(ti) / 10.0) * TAU
		var tooth: MeshInstance3D = _add_box(_carriage_shudder, "SwivelTooth_%d" % ti, Vector3(0.10, 0.10, 0.14), Vector3(cos(a) * 0.69, 0.05, sin(a) * 0.69), _bronze_mat)
		tooth.rotation.y = -a

	_add_box(_carriage_shudder, "CarriageDeck", Vector3(1.38, 0.16, 1.54), Vector3(0.0, 0.18, 0.04), _dark_iron_mat)
	# Heavy front armored glacis lip & rear recoil stoppers
	_add_box(_carriage_shudder, "FrontShieldLip", Vector3(1.24, 0.22, 0.14), Vector3(0.0, 0.30, -0.68), _iron_mat)
	_add_box(_carriage_shudder, "RearBufferBlock", Vector3(1.22, 0.26, 0.18), Vector3(0.0, 0.31, 0.78), _dark_iron_mat)

	# --- Diegetic Rear Reload Gauge (5 glowing segments) + Dual Ready Beacons (visible from chase cam!) ---
	for bi in range(5):
		var bmat: StandardMaterial3D = StandardMaterial3D.new()
		bmat.albedo_color = Color("#3BFF8C")
		bmat.emission_enabled = true
		bmat.emission = Color("#3BFF8C")
		bmat.emission_energy_multiplier = 6.5
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_reload_bar_mats.append(bmat)
		var bx: float = (float(bi) - 2.0) * 0.21
		_add_box(_carriage_shudder, "ReloadBar_%d" % bi, Vector3(0.16, 0.11, 0.06), Vector3(bx, 0.31, 0.87), bmat)

	# Industrial A-frame trunnion cheeks + bolted reinforcement plates
	for sx in [-1.0, 1.0]:
		var x_side: float = sx * 0.64
		_add_box(_carriage_shudder, "CheekBase_%d" % int(sx), Vector3(0.18, 0.22, 1.44), Vector3(x_side, 0.30, 0.04), _iron_mat)
		_add_tube(_carriage_shudder, Vector3(x_side, 0.34, -0.54), Vector3(x_side, 1.02, 0.06), 0.088, _iron_mat)
		_add_tube(_carriage_shudder, Vector3(x_side, 0.34, 0.66), Vector3(x_side, 1.02, 0.06), 0.088, _iron_mat)
		_add_tube(_carriage_shudder, Vector3(x_side, 0.34, 0.06), Vector3(x_side, 1.00, 0.06), 0.068, _dark_iron_mat)
		_add_box(_carriage_shudder, "TrunnionCap_%d" % int(sx), Vector3(0.24, 0.26, 0.30), Vector3(x_side, 1.02, 0.06), _dark_iron_mat)
		var hub: MeshInstance3D = _add_cyl(_carriage_shudder, "ElevHub_%d" % int(sx), 0.19, 0.19, 0.08, 8, Vector3(sx * 0.77, 1.02, 0.06), _bronze_mat)
		hub.rotation_degrees.z = 90.0
		# Rear-facing ready beacon lamp on each trunnion cheek!
		_add_box(_carriage_shudder, "BeaconHousing_%d" % int(sx), Vector3(0.14, 0.16, 0.12), Vector3(x_side, 0.54, 0.68), _dark_iron_mat)
		_add_box(_carriage_shudder, "ReadyBeacon_%d" % int(sx), Vector3(0.10, 0.12, 0.06), Vector3(x_side, 0.54, 0.75), _beacon_mat)

	# 3. Pitching barrel pivot (with rotating bronze elevation gear quadrants!)
	_barrel_pivot = Node3D.new()
	_barrel_pivot.name = "BarrelPivot"
	_barrel_pivot.position = Vector3(0.0, 1.02, 0.06)
	_carriage_shudder.add_child(_barrel_pivot)

	# Rotating toothed bronze elevation quadrants on both sides
	for sx in [-0.52, 0.52]:
		var qgear: MeshInstance3D = _add_cyl(_barrel_pivot, "ElevQuadrant", 0.44, 0.44, 0.06, 8, Vector3(sx, -0.18, 0.16), _bronze_mat)
		qgear.rotation_degrees.z = 90.0

	# Fixed lower hydraulic recoil cradle & twin compressible recoil coil springs!
	for sx in [-0.38, 0.38]:
		var cyl: MeshInstance3D = _add_cyl(_barrel_pivot, "HydraulicSleeve", 0.095, 0.095, 1.12, 8, Vector3(sx, -0.50, -0.08), _dark_iron_mat)
		cyl.rotation_degrees.x = 90.0
		# Rear hydraulic buffer cap
		var cap: MeshInstance3D = _add_cyl(_barrel_pivot, "HydCap", 0.12, 0.12, 0.12, 8, Vector3(sx, -0.50, 0.50), _bronze_mat)
		cap.rotation_degrees.x = 90.0

	_spring_l = _build_recoil_spring(_barrel_pivot, Vector3(-0.38, -0.50, -0.64))
	_spring_r = _build_recoil_spring(_barrel_pivot, Vector3(0.38, -0.50, -0.64))

	# 4. Recoil sliding assembly (slides backward 0.88m on firing!)
	_barrel_recoil_node = Node3D.new()
	_barrel_recoil_node.name = "BarrelRecoilNode"
	_barrel_pivot.add_child(_barrel_recoil_node)

	# Chrome hydraulic piston rods connected to the sliding barrel
	for sx in [-0.38, 0.38]:
		var rod: MeshInstance3D = _add_cyl(_barrel_recoil_node, "HydraulicRod", 0.052, 0.052, 1.15, 8, Vector3(sx, -0.50, -0.62), _steel_mat)
		rod.rotation_degrees.x = 90.0
		_add_box(_barrel_recoil_node, "RodLug", Vector3(0.14, 0.34, 0.18), Vector3(sx, -0.32, -1.08), _dark_iron_mat)

	var axle: MeshInstance3D = _add_cyl(_barrel_recoil_node, "TrunnionAxle", 0.12, 0.12, 1.50, 8, Vector3.ZERO, _dark_iron_mat)
	axle.rotation_degrees.z = 90.0

	# Barrel body sub-node (for radial chamber-pressure bulge squash/stretch!)
	_barrel_body_node = Node3D.new()
	_barrel_body_node.name = "BarrelBodyNode"
	_barrel_recoil_node.add_child(_barrel_body_node)

	# Massive 8-sided faceted cast-iron siege barrel!
	var seg_rear: MeshInstance3D = _add_cyl(_barrel_body_node, "BarrelRear", 0.54, 0.46, 0.82, 8, Vector3(0.0, 0.0, 0.56), _iron_mat)
	seg_rear.rotation_degrees.x = 90.0
	var seg_mid: MeshInstance3D = _add_cyl(_barrel_body_node, "BarrelMid", 0.48, 0.56, 1.12, 8, Vector3(0.0, 0.0, -0.36), _iron_mat)
	seg_mid.rotation_degrees.x = 90.0
	var seg_front: MeshInstance3D = _add_cyl(_barrel_body_node, "BarrelFront", 0.52, 0.48, 0.78, 8, Vector3(0.0, 0.0, -1.26), _iron_mat)
	seg_front.rotation_degrees.x = 90.0

	# 3 heavy forged reinforcement bands with 8 bolt rivets around each!
	for z_ring in [0.70, 0.04, -0.88]:
		var ring: MeshInstance3D = _add_cyl(_barrel_body_node, "ReinforceRing", 0.60, 0.60, 0.18, 8, Vector3(0.0, 0.0, z_ring), _dark_iron_mat)
		ring.rotation_degrees.x = 90.0
		for ri in range(8):
			var a: float = (float(ri) / 8.0) * TAU + PI / 8.0
			_add_box(_barrel_body_node, "Rivet", Vector3(0.07, 0.07, 0.07), Vector3(cos(a) * 0.59, sin(a) * 0.59, z_ring), _steel_mat)

	# Heavy flanged octagonal muzzle brake with twin side blast ports + glowing inner bore ring!
	var muzzle_collar: MeshInstance3D = _add_cyl(_barrel_body_node, "MuzzleCollar", 0.68, 0.58, 0.42, 8, Vector3(0.0, 0.0, -1.78), _dark_iron_mat)
	muzzle_collar.rotation_degrees.x = 90.0
	var muzzle_lip: MeshInstance3D = _add_cyl(_barrel_body_node, "MuzzleLip", 0.72, 0.66, 0.14, 8, Vector3(0.0, 0.0, -2.02), _steel_mat)
	muzzle_lip.rotation_degrees.x = 90.0
	# Side muzzle-brake blast slots (dark vents on left & right of muzzle collar)
	for sx in [-1.0, 1.0]:
		_add_box(_barrel_body_node, "MuzzleBrakePort_%d" % int(sx), Vector3(0.18, 0.34, 0.26), Vector3(sx * 0.58, 0.0, -1.78), _bore_mat)
	var bore_hole: MeshInstance3D = _add_cyl(_barrel_body_node, "MuzzleBore", 0.44, 0.44, 0.12, 8, Vector3(0.0, 0.0, -2.05), _bore_mat)
	bore_hole.rotation_degrees.x = 90.0
	# Incandescent inner bore heat ring (glows hot after each shot!)
	var bore_glow: MeshInstance3D = _add_cyl(_barrel_body_node, "BoreHeatRing", 0.47, 0.47, 0.06, 8, Vector3(0.0, 0.0, -2.01), _heat_mat)
	bore_glow.rotation_degrees.x = 90.0

	# Top iron sight rail + glowing side heat-vent louvers along breech
	_add_box(_barrel_body_node, "TopSightRail", Vector3(0.12, 0.16, 0.92), Vector3(0.0, 0.58, -0.32), _dark_iron_mat)
	_add_box(_barrel_body_node, "FrontSightPost", Vector3(0.08, 0.22, 0.10), Vector3(0.0, 0.64, -1.58), _bronze_mat)
	for sx in [-1.0, 1.0]:
		for vi in range(3):
			_add_box(_barrel_body_node, "HeatVent", Vector3(0.08, 0.22, 0.10), Vector3(sx * 0.53, 0.12, 0.24 + float(vi) * 0.18), _heat_mat)

	# 5. Animated rear breechblock + heavy cascabel knob (pops back on fire & vents steam!)
	_breech_block = Node3D.new()
	_breech_block.name = "BreechBlock"
	_breech_block.position = Vector3(0.0, 0.0, 1.02)
	_barrel_body_node.add_child(_breech_block)

	var breech_cap: MeshInstance3D = _add_cyl(_breech_block, "BreechCap", 0.32, 0.48, 0.34, 8, Vector3.ZERO, _dark_iron_mat)
	breech_cap.rotation_degrees.x = 90.0
	var breech_ring: MeshInstance3D = _add_cyl(_breech_block, "BreechHeatRing", 0.42, 0.42, 0.08, 8, Vector3(0.0, 0.0, -0.12), _heat_mat)
	breech_ring.rotation_degrees.x = 90.0
	var knob_sp: SphereMesh = SphereMesh.new()
	knob_sp.radius = 0.22
	knob_sp.height = 0.44
	knob_sp.radial_segments = 8
	knob_sp.rings = 4
	var knob: MeshInstance3D = MeshInstance3D.new()
	knob.mesh = GiantCannonVfx.make_faceted_mesh(knob_sp)
	knob.material_override = _bronze_mat
	knob.position = Vector3(0.0, 0.0, 0.28)
	_breech_block.add_child(knob)

	_breech_smoke = _create_breech_steam()
	_breech_block.add_child(_breech_smoke)

	# Visible replacement siege shell that rises & rams into the open breech during reload!
	_loader_shell = Node3D.new()
	_loader_shell.name = "ReloadShellVisual"
	_loader_shell.visible = false
	_barrel_pivot.add_child(_loader_shell)
	var ls_body: MeshInstance3D = _add_cyl(_loader_shell, "LoaderShellBody", 0.26, 0.28, 0.56, 8, Vector3.ZERO, _bronze_mat)
	ls_body.rotation_degrees.x = 90.0
	var ls_tip: MeshInstance3D = _add_cyl(_loader_shell, "LoaderShellTip", 0.08, 0.26, 0.26, 8, Vector3(0.0, 0.0, -0.40), _muzzle_mat)
	ls_tip.rotation_degrees.x = 90.0

	# Expanding emerald ready-pulse ring around the breech when reload completes!
	_ready_ring = MeshInstance3D.new()
	_ready_ring.name = "ReloadReadyPulseRing"
	var rtm: TorusMesh = TorusMesh.new()
	rtm.inner_radius = 0.48
	rtm.outer_radius = 0.60
	rtm.rings = 16
	rtm.ring_segments = 6
	_ready_ring.mesh = rtm
	_ready_ring.material_override = _ready_ring_mat
	_ready_ring.position = Vector3(0.0, 0.0, 1.05)
	_ready_ring.rotation_degrees.x = 90.0
	_ready_ring.visible = false
	_barrel_body_node.add_child(_ready_ring)

	# 6. Heavy Muzzle Blast Shockwave Cluster
	_muzzle_point = Marker3D.new()
	_muzzle_point.name = "MuzzlePoint"
	_muzzle_point.position = Vector3(0.0, 0.0, -2.14)
	_barrel_recoil_node.add_child(_muzzle_point)

	# Giant stylized jagged muzzle flame cone
	_muzzle_cone = MeshInstance3D.new()
	var fcone: CylinderMesh = CylinderMesh.new()
	fcone.top_radius = 0.08
	fcone.bottom_radius = 1.25
	fcone.height = 3.8
	fcone.radial_segments = 8
	_muzzle_cone.mesh = GiantCannonVfx.make_faceted_mesh(fcone)
	_muzzle_cone.material_override = _muzzle_mat
	_muzzle_cone.position = Vector3(0.0, 0.0, -1.75)
	_muzzle_cone.rotation_degrees.x = -90.0
	_muzzle_cone.visible = false
	_muzzle_point.add_child(_muzzle_cone)

	# Twin side muzzle-brake flame jets (classic heavy howitzer / tank cannon look!)
	_muzzle_side_l = _create_side_blast_cone(_muzzle_point, -1.0)
	_muzzle_side_r = _create_side_blast_cone(_muzzle_point, 1.0)

	# Expanding forward translucent muzzle blast shockwave dome!
	_muzzle_dome = MeshInstance3D.new()
	var dsp: SphereMesh = SphereMesh.new()
	dsp.radius = 1.0
	dsp.height = 2.0
	dsp.radial_segments = 10
	dsp.rings = 5
	_muzzle_dome.mesh = GiantCannonVfx.make_faceted_mesh(dsp)
	_muzzle_dome.material_override = _dome_mat
	_muzzle_dome.visible = false
	_muzzle_point.add_child(_muzzle_dome)

	# 3 staggered forward-blasting Mach shockwave rings
	for br in [0.68, 0.54, 0.42]:
		_muzzle_rings.append(_create_blast_ring(_muzzle_point, br))

	_muzzle_flash_light = OmniLight3D.new()
	_muzzle_flash_light.light_color = Color("#FFBE44")
	_muzzle_flash_light.light_energy = 0.0
	_muzzle_flash_light.omni_range = 32.0
	_muzzle_point.add_child(_muzzle_flash_light)

	_muzzle_smoke = _create_muzzle_smoke()
	_muzzle_point.add_child(_muzzle_smoke)

	_muzzle_sparks = GiantCannonVfx.create_spark_burst(56, 20.0, 44.0, 0.62)
	_muzzle_point.add_child(_muzzle_sparks)

	# 7. Real-time 3D muzzle-to-target parabolic trajectory ribbon (visible in aim mode!)
	_aim_arc_mesh = ImmediateMesh.new()
	_aim_arc_mat = StandardMaterial3D.new()
	_aim_arc_mat.vertex_color_use_as_albedo = true
	_aim_arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aim_arc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_aim_arc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aim_arc_inst = MeshInstance3D.new()
	_aim_arc_inst.name = "CannonAimTrajectoryArc"
	_aim_arc_inst.mesh = _aim_arc_mesh
	_aim_arc_inst.material_override = _aim_arc_mat
	_aim_arc_inst.top_level = true
	_aim_arc_inst.extra_cull_margin = 16384.0
	_aim_arc_inst.ignore_occlusion_culling = true
	_aim_arc_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_arc_inst.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_aim_arc_inst.visible = false
	add_child(_aim_arc_inst)


func _build_recoil_spring(parent: Node3D, base_pos: Vector3) -> Node3D:
	var holder: Node3D = Node3D.new()
	holder.position = base_pos
	parent.add_child(holder)
	for ci in range(5):
		var coil: MeshInstance3D = MeshInstance3D.new()
		var tm: TorusMesh = TorusMesh.new()
		tm.inner_radius = 0.075
		tm.outer_radius = 0.115
		tm.rings = 8
		tm.ring_segments = 5
		coil.mesh = tm
		coil.material_override = _bronze_mat
		coil.rotation_degrees.x = 90.0
		coil.position = Vector3(0.0, 0.0, -0.08 - float(ci) * 0.11)
		holder.add_child(coil)
	return holder


func _create_side_blast_cone(parent: Node3D, sx: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.55
	cm.height = 2.4
	cm.radial_segments = 7
	mi.mesh = GiantCannonVfx.make_faceted_mesh(cm)
	mi.material_override = _muzzle_mat
	mi.position = Vector3(sx * 1.35, 0.0, 0.36)
	mi.rotation_degrees = Vector3(0.0, 0.0, -sx * 90.0)
	mi.visible = false
	parent.add_child(mi)
	return mi


func _create_blast_ring(parent: Node3D, base_r: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = base_r * 0.76
	tm.outer_radius = base_r
	tm.rings = 16
	tm.ring_segments = 6
	mi.mesh = tm
	mi.material_override = _ring_mat
	mi.rotation_degrees.x = 90.0
	mi.visible = false
	parent.add_child(mi)
	return mi


func _create_muzzle_smoke() -> GPUParticles3D:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.94
	p.amount = 44
	p.lifetime = 1.25
	p.emitting = false
	p.local_coords = false
	var spm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	spm.direction = Vector3(0.0, 0.18, -1.0)
	spm.spread = 48.0
	spm.initial_velocity_min = 10.0
	spm.initial_velocity_max = 28.0
	spm.damping_min = 6.0
	spm.damping_max = 10.0
	spm.gravity = Vector3(0.0, 3.2, 0.0)
	spm.scale_min = 0.75
	spm.scale_max = 1.85
	var sgrad: Gradient = Gradient.new()
	sgrad.set_color(0, Color(1.0, 0.85, 0.52, 0.88))
	sgrad.add_point(0.24, Color(0.28, 0.29, 0.32, 0.76))
	sgrad.set_color(sgrad.get_point_count() - 1, Color(0.22, 0.23, 0.26, 0.0))
	var sgrad_tex: GradientTexture1D = GradientTexture1D.new()
	sgrad_tex.gradient = sgrad
	spm.color_ramp = sgrad_tex
	p.process_material = spm
	var ssm: SphereMesh = SphereMesh.new()
	ssm.radius = 0.48
	ssm.height = 0.96
	ssm.radial_segments = 8
	ssm.rings = 4
	var ssmat: StandardMaterial3D = StandardMaterial3D.new()
	ssmat.vertex_color_use_as_albedo = true
	ssmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ssmat.roughness = 1.0
	ssm.material = ssmat
	p.draw_pass_1 = ssm
	return p


func _create_breech_steam() -> GPUParticles3D:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.85
	p.amount = 20
	p.lifetime = 0.65
	p.emitting = false
	p.local_coords = false
	var spm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	spm.direction = Vector3(0.0, 0.45, 0.85)
	spm.spread = 65.0
	spm.initial_velocity_min = 4.0
	spm.initial_velocity_max = 9.0
	spm.gravity = Vector3(0.0, 3.5, 0.0)
	spm.scale_min = 0.45
	spm.scale_max = 1.05
	var sgrad: Gradient = Gradient.new()
	sgrad.set_color(0, Color(0.95, 0.96, 1.0, 0.68))
	sgrad.set_color(1, Color(0.75, 0.78, 0.82, 0.0))
	var gt: GradientTexture1D = GradientTexture1D.new()
	gt.gradient = sgrad
	spm.color_ramp = gt
	p.process_material = spm
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.22
	sm.height = 0.44
	sm.radial_segments = 7
	sm.rings = 4
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 1.0
	sm.material = mat
	p.draw_pass_1 = sm
	return p


func _sync_roof_shell_swap() -> void:
	if owner_car != null and owner_car._chassis_rig != null:
		owner_car._chassis_rig.set_socket_hidden_for_equipment("socket_roof_shell", is_equipped)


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
	_equip_squat_timer = 0.0
	position = Vector3(0.0, -0.14 + 0.72, 0.04)


func _unhandled_input(event: InputEvent) -> void:
	if owner_car == null or not owner_car.is_player_controlled:
		return
	if event.is_action_pressed("equip_item"):
		set_equipped(not is_equipped)
		owner_car.telemetry_event.emit("Giant Cannon: %s" % ("EQUIPPED" if is_equipped else "UNEQUIPPED"))
	elif event.is_action_pressed("fire_item"):
		try_fire()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			try_fire()


func _process(delta: float) -> void:
	# Visceral micro-hitstop right on cannon boom
	if _hitstop_timer > 0.0:
		_hitstop_timer -= delta / maxf(Engine.time_scale, 0.05)
		if _hitstop_timer <= 0.0:
			Engine.time_scale = 1.0

	if cooldown_left > 0.0:
		cooldown_left = maxf(0.0, cooldown_left - delta)
		if cooldown_left <= 0.0 and _was_reloading:
			_was_reloading = false
			_ready_pulse_timer = 0.42

	# 0. Heavy weight-drop & chassis squat animation when equipping the giant cannon!
	_update_equip_drop_animation(delta)

	# 1. Turret aim lock (runs BEFORE mechanical animation so barrel + muzzle + trajectory stay 100% collinear!)
	if is_equipped and owner_car != null:
		_update_turret_aim(delta)

	# 2. Living mechanical recoil, muzzle whip-up, spring compression, bulge & hydraulic mount flex!
	_update_mechanical_animation(delta)

	# 3. Diegetic on-cannon reload animation (shell ramming, breech slam, 5-bar rear gauge & ready flash!)
	_update_diegetic_reload(delta)

	# 4. Muzzle flame cone, side brake jets, expanding shockwave dome & 3 Mach rings!
	_update_muzzle_vfx(delta)

	# 5. Real-time 3D parabolic trajectory preview line (strictly aligned with updated muzzle pose!)
	if is_equipped and owner_car != null:
		_update_aim_trajectory_arc()
	elif _aim_arc_inst != null:
		_aim_arc_inst.visible = false

	# 6. Update flying shells, ground overpressure waves, explosions & craters
	_vfx.update(delta, target_cam)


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
		_breech_block.position.z = 1.02 + breech_open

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
		_turntable.position.y = 0.14 - mount_comp * 0.42
		for mp in _mount_pistons:
			var rod: Node3D = mp["rod"]
			rod.position.y = float(mp["base_y"]) + mount_comp
	else:
		_barrel_recoil_node.position.z = 0.0
		_barrel_body_node.scale = Vector3.ONE
		_breech_block.position.z = 1.02
		_spring_l.scale = Vector3.ONE
		_spring_r.scale = Vector3.ONE
		_carriage_shudder.position = Vector3.ZERO
		_turntable.position.y = 0.14
		for mp in _mount_pistons:
			(mp["rod"] as Node3D).position.y = float(mp["base_y"])

	if _equip_squat_timer > 0.0:
		_equip_squat_timer = maxf(0.0, _equip_squat_timer - delta)
		var eq_comp: float = sin((_equip_squat_timer / 0.28) * PI) * 0.14
		_turntable.position.y = minf(_turntable.position.y, 0.14 - eq_comp * 0.45)
		for mp in _mount_pistons:
			var rod: Node3D = mp["rod"]
			rod.position.y = maxf(rod.position.y, float(mp["base_y"]) + eq_comp)

	_barrel_pivot.rotation.x = _base_pitch_rad + muzzle_whip_rad

	# Glowing breech/bore heat vents cool down smoothly over cooldown
	if _heat_glow > 0.01:
		_heat_glow = maxf(0.0, _heat_glow - delta * 0.65)
	_heat_mat.emission_energy_multiplier = 0.35 + _heat_glow * 14.5


func _update_diegetic_reload(delta: float) -> void:
	var reload_dur: float = maxf(_active_reload_dur, 0.2)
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
			_breech_block.position.z = lerpf(1.24, 1.02, ck * ck)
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
		var pt: float = 1.0 - (_ready_pulse_timer / 0.42)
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
	var t: float = 1.0 - (_flash_timer / 0.26)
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


func _update_equip_drop_animation(delta: float) -> void:
	if _equip_drop_timer >= 0.20:
		position = Vector3(0.0, -0.14, 0.04)
		return
	_equip_drop_timer += delta
	var k: float = clampf(_equip_drop_timer / 0.20, 0.0, 1.0)
	# Heavy gravity slam onto the rollcage roof
	var drop_y: float = lerpf(0.72, 0.0, k * k)
	position = Vector3(0.0, -0.14 + drop_y, 0.04)
	if k >= 1.0 and not _equip_slammed:
		_equip_slammed = true
		_equip_squat_timer = 0.28
		if owner_car != null:
			owner_car.apply_equip_weight_drop(get_stat("equip_weight_drop", 4.8))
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
	if _aim_arc_inst == null or target_cam == null or not target_cam.is_aiming:
		if _aim_arc_inst != null:
			_aim_arc_inst.visible = false
		return

	_aim_arc_inst.visible = true
	var p0: Vector3 = _muzzle_point.global_position
	var p_end: Vector3 = target_cam.aim_world_point
	var traj: Dictionary = _compute_live_trajectory(p0, p_end)
	var dur: float = float(traj["duration"])

	var base_col: Color
	if cooldown_left > 0.0:
		base_col = Color(1.0, 0.35, 0.14, 0.65)
	elif target_cam.aim_clamped:
		base_col = Color(0.28, 0.92, 1.0, 0.90)
	else:
		base_col = Color(1.0, 0.86, 0.20, 0.92)

	var segs: int = 30
	_aim_arc_mesh.clear_surfaces()
	_aim_arc_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var cam_pos: Vector3 = target_cam.global_position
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


func _update_turret_aim(delta: float) -> void:
	if target_cam != null and target_cam.is_aiming:
		# Direct 1:1 zero-lag alignment so barrel, muzzle, 3D trajectory line, and landing point
		# ALWAYS stay on one exact straight line (speed is governed purely by aim sensitivity!)
		var aim_pt: Vector3 = target_cam.aim_world_point
		var local_target: Vector3 = to_local(aim_pt)
		_turntable.rotation.y = atan2(-local_target.x, -local_target.z)
		var traj: Dictionary = _compute_live_trajectory(_barrel_pivot.global_position, aim_pt)
		var v0: Vector3 = traj["v0"]
		var horiz_spd: float = maxf(Vector2(v0.x, v0.z).length(), 1.0)
		_base_pitch_rad = clampf(atan2(v0.y, horiz_spd), deg_to_rad(-14.0), deg_to_rad(56.0))
		_turret_yaw_vel = 0.0
		_barrel_pitch_vel = 0.0
		return

	# Smoothly return to forward rest pose when not aiming
	var dt: float = minf(delta, 0.05)
	var yaw_diff: float = wrapf(0.0 - _turntable.rotation.y, -PI, PI)
	_turntable.rotation.y = wrapf(_turntable.rotation.y + yaw_diff * (1.0 - exp(-9.0 * dt)), -PI, PI)
	_base_pitch_rad = lerpf(_base_pitch_rad, deg_to_rad(8.0), 1.0 - exp(-9.0 * dt))


func try_fire() -> bool:
	if not is_equipped or cooldown_left > 0.0 or owner_car == null:
		return false

	_active_reload_dur = maxf(get_stat("reload_sec", COOLDOWN_SEC), 0.1)
	cooldown_left = _active_reload_dur
	_was_reloading = true
	_ready_pulse_timer = 0.0
	_recoil_timer = 0.0
	_breech_vented = false
	_flash_timer = 0.26
	_heat_glow = 1.0
	_muzzle_smoke.restart()
	_muzzle_smoke.emitting = true
	_muzzle_sparks.restart()
	_muzzle_sparks.emitting = true

	var muzzle_pos: Vector3 = _muzzle_point.global_position
	var fire_dir: Vector3 = -_muzzle_point.global_basis.z.normalized()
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
	owner_car.apply_cannon_recoil(
		fire_dir,
		get_stat("recoil_impulse", RECOIL_IMPULSE_MPS),
		get_stat("recoil_torque", RECOIL_TORQUE_MULT),
		get_stat("drift_slip_nudge", 11.5)
	)

	# Downward ground overpressure shockwave ring under the car!
	_vfx.spawn_firing_ground_wave(owner_car.get_parent(), owner_car.global_position)

	# Visceral micro-hitstop + heavy camera recoil shake + FOV punch!
	Engine.time_scale = 0.22
	_hitstop_timer = 0.052
	if target_cam != null:
		target_cam.trigger_shake(0.68)
		target_cam.trigger_fov_kick(5.5)

	_vfx.spawn_cannonball(owner_car.get_parent(), owner_car, traj)
	fired.emit()
	owner_car.telemetry_event.emit("HEAVY SIEGE CANNON FIRED!")
	return true


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_cyl(parent: Node3D, node_name: String, top_r: float, bot_r: float, h: float, segs: int, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = GiantCannonVfx.make_faceted_mesh(cm)
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_hydraulic_strut(p_top: Vector3, p_bot: Vector3) -> void:
	var diff: Vector3 = p_bot - p_top
	var length: float = diff.length()
	if length < 0.05:
		return
	var holder: Node3D = Node3D.new()
	holder.name = "HydraulicMountStrut"
	var dir: Vector3 = diff / length
	var ref_up: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var x_axis: Vector3 = ref_up.cross(dir).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	holder.transform = Transform3D(Basis(x_axis, dir, z_axis), p_top)
	add_child(holder)

	# Upper thick dark-iron hydraulic cylinder housing
	var cyl_len: float = length * 0.56
	_add_cyl(holder, "MountHydSleeve", 0.068, 0.068, cyl_len, 8, Vector3(0.0, cyl_len * 0.5, 0.0), _dark_iron_mat)
	# Bronze gland seal collar at cylinder mouth
	_add_cyl(holder, "MountHydSeal", 0.082, 0.082, 0.08, 8, Vector3(0.0, cyl_len, 0.0), _bronze_mat)
	# Lower gleaming chrome hydraulic piston rod (slides smoothly during recoil shock!)
	var rod_len: float = length * 0.58
	var rod_base_y: float = length - rod_len * 0.5
	var rod: MeshInstance3D = _add_cyl(holder, "MountHydRod", 0.040, 0.040, rod_len, 8, Vector3(0.0, rod_base_y, 0.0), _steel_mat)
	_mount_pistons.append({"rod": rod, "base_y": rod_base_y})


func _add_tube(parent: Node3D, p0: Vector3, p1: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var diff: Vector3 = p1 - p0
	var length: float = diff.length()
	if length < 0.005:
		return null
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 6
	cm.rings = 1
	mi.mesh = GiantCannonVfx.make_faceted_mesh(cm)
	mi.material_override = mat
	var mid: Vector3 = (p0 + p1) * 0.5
	var dir: Vector3 = diff / length
	var ref_up: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var x_axis: Vector3 = ref_up.cross(dir).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	mi.transform = Transform3D(Basis(x_axis, dir, z_axis), mid)
	parent.add_child(mi)
	return mi
