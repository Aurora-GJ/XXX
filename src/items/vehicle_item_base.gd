class_name VehicleItemBase
extends Node3D

## Decoupled base class for all modular Hardpoint vehicle items (weapons, gadgets, boosters).
## Each item owns its own:
##   1. Base parameters + live buff multipliers/additives (buff-system ready!)
##   2. TweakPanel parameter schema (TweakPanel auto-generates a tab per item with zero coupling)
##   3. Aim camera profile (DriftCamera reads generic profile with zero item-specific code)
##   4. HUD status dictionary (ArcadeHud renders generic status with zero item-specific code)

var item_id: String = "base_item"
var display_name: String = "未命名道具"
var mount_socket: String = "socket_roof"
var owner_car: DriftCar
var target_cam: DriftCamera
var is_equipped: bool = true

## Base parameter storage (key -> float) and buff modifier layers (for future modes/buffs)
var params: Dictionary = {}
var _default_params: Dictionary = {}
var _buff_mults: Dictionary = {}
var _buff_adds: Dictionary = {}


func _init_default_params(defaults: Dictionary) -> void:
	_default_params = defaults.duplicate(true)
	params = defaults.duplicate(true)


func get_stat(key: String, fallback: float = 0.0) -> float:
	var base_val: float = float(params.get(key, fallback))
	var mult: float = float(_buff_mults.get(key, 1.0))
	var add_v: float = float(_buff_adds.get(key, 0.0))
	return base_val * mult + add_v


func set_param(key: String, val: float) -> void:
	params[key] = val


func set_buff_multiplier(key: String, mult: float) -> void:
	_buff_mults[key] = mult


func set_buff_additive(key: String, add_v: float) -> void:
	_buff_adds[key] = add_v


func clear_buffs() -> void:
	_buff_mults.clear()
	_buff_adds.clear()


func reset_params_to_defaults() -> void:
	params = _default_params.duplicate(true)


func get_tweak_schema() -> Array[Dictionary]:
	return []


func to_tweak_dict() -> Dictionary:
	var out: Dictionary = {}
	for item in get_tweak_schema():
		var k: String = String(item["key"])
		out[k] = float(params.get(k, 0.0))
	return out


func apply_tweak_dict(data: Dictionary) -> void:
	for item in get_tweak_schema():
		var k: String = String(item["key"])
		if data.has(k) and (data[k] is float or data[k] is int):
			params[k] = clampf(float(data[k]), float(item["min"]), float(item["max"]))


func get_aim_profile() -> Dictionary:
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


func get_hud_status() -> Dictionary:
	return {
		"equipped": is_equipped,
		"label": tr(display_name),
		"color": Color("#34D399"),
		"ready_ratio": 1.0 if is_equipped else 0.0,
		"cooldown_left": 0.0,
	}


func set_equipped(equip: bool) -> void:
	is_equipped = equip
	visible = equip


func on_vehicle_reset() -> void:
	set_equipped(is_equipped)


func on_mounted() -> void:
	pass


func on_unmounted() -> void:
	pass


## Called by the owning DriftCar every physics tick with that tick's input frame.
## Items react to its edge flags (equip_item_pressed, fire_item_pressed, aim_mode_*) here
## instead of reading global input, so local, AI, replay or network providers all drive them.
func handle_vehicle_input(_input: VehicleInput) -> void:
	pass
