class_name VehicleDriftConfig
extends Resource

## Locked 2026-12-03 unified drift feel baseline and debug-only user-default persistence.
## The project-wide default instance lives in DEFAULT_RESOURCE_PATH and is editable in the Inspector.
## Values in that file must stay equal to the locked defaults below.

const USER_DEFAULT_PATH: String = "user://custom_default_config.json"
const DEFAULT_RESOURCE_PATH: String = "res://data/vehicles/default_drift_config.tres"

@export_group("Speed & Accel")
@export var max_forward_speed: float = 74.0
@export var max_reverse_speed: float = 36.0
@export var forward_accel: float = 32.0
@export var brake_decel: float = 14.5
@export var coast_drag: float = 1.8
@export var drift_accel_factor: float = 0.92
@export var drift_drag_factor: float = 0.45
@export var overdrift_speed_bonus: float = 1.18

@export_group("Drift Shaping & Arm Window")
@export var min_drift_speed: float = 7.5
@export var min_reverse_drift_speed: float = 6.0
@export var max_slip_angle_deg: float = 52.0
@export var slip_response_rate: float = 9.0
@export var counter_steer_response_rate: float = 14.0
@export var drift_angle_return_rate: float = 38.0
@export var drift_end_hold_sec: float = 0.06
@export var drift_arm_timeout_sec: float = 0.0
@export var whip_snap_impulse: float = 3.0

@export_group("Progressive Slip & Curvature")
@export var drift_entry_angle_deg: float = 7.5
@export var drift_angle_rate_base: float = 28.0
@export var drift_angle_rate_accel: float = 0.0
@export var drift_angle_rate_max: float = 30.0
@export var drift_angle_hold_sec: float = 0.24
@export var drift_angle_relax_rate: float = 24.0
@export var drift_counter_tap_rate: float = 42.0
@export var drift_counter_hold_sec: float = 0.26
@export var drift_counter_rate: float = 155.0
@export var drift_radius_min: float = 26.0
@export var drift_radius_max: float = 600.0
@export var drift_curve_exponent: float = 2.05
@export var drift_beta_ref_deg: float = 45.0
@export var drift_max_slip_high_speed_deg: float = 45.0
@export var steer_rise_sec: float = 0.015
@export var steer_fall_sec: float = 0.015

@export_group("Input & Reverse")
@export var hold_to_drift: bool = false
@export var screen_relative_steer: bool = true

@export_group("FLUX & Boosts")
@export var preserve_flux_on_exit: bool = true
@export var tier1_sec: float = 0.7
@export var tier2_sec: float = 2.0
@export var flux_charge_rate: float = 7.0
@export var wall_kiss_flux_mult: float = 2.5
@export var reverse_flux_mult: float = 1.4
@export var tier1_boost_mult: float = 1.15
@export var tier1_boost_sec: float = 0.8
@export var tier2_boost_mult: float = 1.24
@export var tier2_boost_sec: float = 1.3
@export var tier3_boost_mult: float = 1.32
@export var overdrift_duration: float = 3.0
@export var manual_boost_cost: float = 35.0
@export var manual_boost_mult: float = 1.22
@export var manual_boost_sec: float = 1.2

@export_group("Walls")
## Wall proximity and grace period used by the drift wall-kiss detector.
@export var wall_kiss_distance: float = 1.8
@export var wall_forgiveness_sec: float = 0.35
## Tangential speed loss in m/s^2 while in horizontal wall contact.
@export var wall_scrape_decel: float = 11.0

@export_group("Camera")
@export var cam_base_distance: float = 7.6
@export var cam_base_height: float = 3.1
@export var cam_base_fov: float = 64.0
@export var cam_boost_fov: float = 82.0
@export var cam_drift_lateral_offset: float = 0.95
@export var cam_reverse_extra_dist: float = 2.2
@export var cam_reverse_extra_height: float = 1.4

@export_group("Vehicle Physics & Suspension")
@export var car_mass_kg: float = 1450.0
@export var engine_power_kw: float = 460.0
@export var launch_force_n: float = 13800.0
@export var aero_drag_coeff: float = 0.52
@export var aero_downforce_coeff: float = 0.0055
## Tire coefficients are normalized against these defaults in DriftCar so the baseline is unchanged.
@export var tire_mu_grip: float = 1.15
@export var tire_mu_drift: float = 1.95
@export var suspension_damping_ratio: float = 0.70
@export var suspension_rebound_mult: float = 1.6

@export_group("Reserved / Future")
## Not read by DriftController or DriftCar yet. Kept so saved resources and future features keep their values.
## Changing these has no effect on handling today.
@export var drift_max_yaw_rate: float = 3.1
@export var whip_snap_hold_sec: float = 0.14
@export var spin_flip_enabled: bool = false
@export var spin_flip_min_speed: float = 12.0
@export var spin_rate: float = 10.0
@export var com_height_m: float = 0.32
@export var tire_corner_stiffness: float = 6.5
@export var tunnel_min_wall_speed_kmh: float = 150.0
@export var tunnel_min_ceiling_speed_kmh: float = 190.0

## Saved per-item tweak overrides loaded from user://custom_default_config.json (item_id -> Dictionary)
var saved_item_configs: Dictionary = {}


## Fresh copy of the project default resource. Each car gets its own copy so live tweaks stay per car.
static func create_default() -> VehicleDriftConfig:
	var base: VehicleDriftConfig = load(DEFAULT_RESOURCE_PATH) as VehicleDriftConfig
	return base.duplicate() as VehicleDriftConfig


static func get_tweak_schema() -> Array[Dictionary]:
	return [
		# --- Basic tier (4 clear groups, plain Chinese explanations) ---
		{"key": "steer_rise_sec", "label": "转向按下响应", "desc": "越小按下去拐得越立刻，越大越柔和", "tier": "basic", "group": "转向与跟手", "unit": "s", "min": 0.005, "max": 0.12, "step": 0.005},
		{"key": "steer_fall_sec", "label": "松键停止干脆度", "desc": "越小松开按键车头停得越快，越大越滑", "tier": "basic", "group": "转向与跟手", "unit": "s", "min": 0.005, "max": 0.12, "step": 0.005},
		{"key": "slip_response_rate", "label": "车头跟手程度", "desc": "越大车头越紧跟操作，越小越有惯性", "tier": "basic", "group": "转向与跟手", "unit": "/s", "min": 4.0, "max": 18.0, "step": 0.5},
		{"key": "drift_entry_angle_deg", "label": "起漂瞬间甩尾角", "desc": "按下空格起漂那一瞬车头先甩出的角度", "tier": "basic", "group": "漂移手感", "unit": "°", "min": 3.0, "max": 20.0, "step": 0.5},
		{"key": "drift_angle_rate_base", "label": "漂移打角速度", "desc": "按住同方向键时，车身侧滑角度增大的速度", "tier": "basic", "group": "漂移手感", "unit": "°/s", "min": 14.0, "max": 60.0, "step": 1.0},
		{"key": "drift_angle_hold_sec", "label": "松键保角时间", "desc": "松开方向键后，保持当前漂移角度多久才开始回正", "tier": "basic", "group": "漂移手感", "unit": "s", "min": 0.0, "max": 0.6, "step": 0.02},
		{"key": "drift_counter_tap_rate", "label": "反打轻点微调", "desc": "轻点反方向键时微调角度的幅度，越小越精细", "tier": "basic", "group": "漂移手感", "unit": "°/s", "min": 15.0, "max": 90.0, "step": 1.0},
		{"key": "drift_counter_rate", "label": "反打长按回甩", "desc": "长按反方向键时快速拉回并切换漂移方向的速度", "tier": "basic", "group": "漂移手感", "unit": "°/s", "min": 80.0, "max": 240.0, "step": 5.0},
		{"key": "drift_radius_min", "label": "最急弯转弯半径", "desc": "满角度漂移能拐出的最小圆半径，越小发卡弯越灵活", "tier": "basic", "group": "漂移手感", "unit": "m", "min": 14.0, "max": 45.0, "step": 0.5},
		{"key": "wall_scrape_decel", "label": "贴墙减速强度", "desc": "贴着护栏滑行时的磨速力度，越小越顺滑", "tier": "basic", "group": "漂移手感", "unit": "m/s²", "min": 2.0, "max": 24.0, "step": 0.5},
		{"key": "max_forward_speed", "label": "最高车速", "desc": "不开氮气时的常规极速上限（74 m/s ≈ 266 km/h）", "tier": "basic", "group": "速度与氮气", "unit": "m/s", "min": 45.0, "max": 92.0, "step": 1.0},
		{"key": "flux_charge_rate", "label": "漂移集气速度", "desc": "漂移时氮气槽充能的快慢（基线默认 7）", "tier": "basic", "group": "速度与氮气", "unit": "/s", "min": 3.0, "max": 20.0, "step": 0.5},
		{"key": "cam_base_distance", "label": "镜头远近", "desc": "越大视野越广，越小速度感越强", "tier": "basic", "group": "镜头视角", "unit": "m", "min": 5.0, "max": 12.0, "step": 0.2},

		# --- Advanced tier (collapsed by default) ---
		{"key": "forward_accel", "label": "起步加速度", "desc": "低速踩油门时的推背力度", "tier": "advanced", "group": "动力与空气", "unit": "m/s²", "min": 15.0, "max": 50.0, "step": 1.0},
		{"key": "brake_decel", "label": "刹车减速度", "desc": "按 S 刹车时的制动力度", "tier": "advanced", "group": "动力与空气", "unit": "m/s²", "min": 8.0, "max": 35.0, "step": 0.5},
		{"key": "engine_power_kw", "label": "发动机功率", "desc": "中高车速下的持续加速能力", "tier": "advanced", "group": "动力与空气", "unit": "kW", "min": 250.0, "max": 700.0, "step": 10.0},
		{"key": "max_slip_angle_deg", "label": "最大侧滑角上限", "desc": "允许车身甩出的最大角度，越大视觉越夸张", "tier": "advanced", "group": "高级漂移", "unit": "°", "min": 35.0, "max": 68.0, "step": 1.0},
		{"key": "drift_max_slip_high_speed_deg", "label": "高速侧滑角上限", "desc": "高速行驶时的最大侧滑限制，防止高速失控", "tier": "advanced", "group": "高级漂移", "unit": "°", "min": 30.0, "max": 60.0, "step": 1.0},
		{"key": "drift_angle_relax_rate", "label": "松键自然回正速度", "desc": "超过保角时间后，车身自动放宽回正的速度", "tier": "advanced", "group": "高级漂移", "unit": "°/s", "min": 8.0, "max": 50.0, "step": 1.0},
		{"key": "drift_curve_exponent", "label": "曲率映射指数", "desc": "控制小角度到大角度转弯半径的变化曲线陡峭度", "tier": "advanced", "group": "高级漂移", "unit": "", "min": 1.2, "max": 3.0, "step": 0.05},
		{"key": "tire_mu_grip", "label": "抓地轮胎系数", "desc": "非漂移时的抓地侧向力系数", "tier": "advanced", "group": "底盘与轮胎", "unit": "", "min": 0.8, "max": 2.0, "step": 0.05},
		{"key": "tire_mu_drift", "label": "漂移轮胎系数", "desc": "漂移状态下的基础横向抓地力系数", "tier": "advanced", "group": "底盘与轮胎", "unit": "", "min": 1.0, "max": 3.0, "step": 0.05},
		{"key": "cam_base_height", "label": "镜头基础高度", "desc": "常规追尾视角的相机高度", "tier": "advanced", "group": "高级镜头", "unit": "m", "min": 1.8, "max": 6.0, "step": 0.1},
		{"key": "cam_base_fov", "label": "基础视野角度 FOV", "desc": "常规行驶时的镜头广角", "tier": "advanced", "group": "高级镜头", "unit": "°", "min": 50.0, "max": 85.0, "step": 1.0},
		{"key": "cam_drift_lateral_offset", "label": "漂移镜头横移量", "desc": "漂移时镜头向甩尾侧偏移的距离", "tier": "advanced", "group": "高级镜头", "unit": "m", "min": 0.0, "max": 2.2, "step": 0.05},
	]


static func get_toggle_schema() -> Array[Dictionary]:
	return [
		{"key": "hold_to_drift", "label": "按住空格漂移（关闭 = 点按切换，默认关闭）"},
		{"key": "screen_relative_steer", "label": "倒车屏幕直觉转向（推荐开启）"},
		{"key": "preserve_flux_on_exit", "label": "满槽出弯触发超载超漂（Tier 3）"},
	]


func reset_to_factory_defaults() -> void:
	var fresh: VehicleDriftConfig = VehicleDriftConfig.create_default()
	for prop in get_property_list():
		var prop_name: String = String(prop["name"])
		var usage: int = int(prop["usage"])
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and prop_name != "saved_item_configs":
			set(prop_name, fresh.get(prop_name))


func to_tweak_dict(items: Array = []) -> Dictionary:
	var out: Dictionary = {}
	for item in get_tweak_schema():
		var k: String = String(item["key"])
		out[k] = float(get(k))
	for item in get_toggle_schema():
		var k: String = String(item["key"])
		out[k] = bool(get(k))
	var items_dict: Dictionary = saved_item_configs.duplicate(true)
	for it in items:
		if it is VehicleItemBase:
			var v_item: VehicleItemBase = it as VehicleItemBase
			items_dict[v_item.item_id] = v_item.to_tweak_dict()
	if not items_dict.is_empty():
		out["items"] = items_dict
	return out


func apply_tweak_dict(data: Dictionary, items: Array = []) -> void:
	for item in get_tweak_schema():
		var k: String = String(item["key"])
		if data.has(k) and (data[k] is float or data[k] is int):
			var v: float = clampf(float(data[k]), float(item["min"]), float(item["max"]))
			set(k, v)
	for item in get_toggle_schema():
		var k: String = String(item["key"])
		if data.has(k) and data[k] is bool:
			set(k, bool(data[k]))
	if data.has("items") and data["items"] is Dictionary:
		saved_item_configs = (data["items"] as Dictionary).duplicate(true)
	# Auto-migrate legacy flat "cannon_*" keys from older custom_default_config.json files
	var legacy_cannon: Dictionary = {}
	for k_raw in data.keys():
		var k_str: String = String(k_raw)
		if k_str.begins_with("cannon_") and (data[k_raw] is float or data[k_raw] is int):
			legacy_cannon[k_str.substr(7)] = float(data[k_raw])
	if not legacy_cannon.is_empty() and not saved_item_configs.has("giant_cannon"):
		saved_item_configs["giant_cannon"] = legacy_cannon

	for it in items:
		if it is VehicleItemBase:
			var v_item: VehicleItemBase = it as VehicleItemBase
			if saved_item_configs.has(v_item.item_id) and saved_item_configs[v_item.item_id] is Dictionary:
				v_item.apply_tweak_dict(saved_item_configs[v_item.item_id])


func save_user_default(items: Array = []) -> bool:
	var file: FileAccess = FileAccess.open(USER_DEFAULT_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(to_tweak_dict(items), "  "))
	file.close()
	return true


func load_user_default(items: Array = []) -> bool:
	if not has_user_default():
		return false
	var file: FileAccess = FileAccess.open(USER_DEFAULT_PATH, FileAccess.READ)
	if file == null:
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		apply_tweak_dict(parsed, items)
		return true
	return false


static func has_user_default() -> bool:
	return FileAccess.file_exists(USER_DEFAULT_PATH)


static func clear_user_default() -> void:
	if FileAccess.file_exists(USER_DEFAULT_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(USER_DEFAULT_PATH))
