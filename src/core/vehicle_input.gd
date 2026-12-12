class_name VehicleInput
extends RefCounted

## Unified control input frame shared by local player, AI, replay, and netcode.

var throttle: float = 0.0
var reverse: float = 0.0
var steer: float = 0.0 ## -1.0 = left (A), +1.0 = right (D)
var drift_toggle_pressed: bool = false ## Edge-triggered Space press (non-echo)
var drift_held: bool = false
var manual_boost_pressed: bool = false ## Edge-triggered Shift press
var reset_pressed: bool = false
var equip_item_pressed: bool = false ## Edge-triggered equip / unequip toggle (Q / Y)
var fire_item_pressed: bool = false ## Edge-triggered item fire (E / RB / left mouse)
var aim_mode_held: bool = false ## Level state of the free-aim button (right mouse / LB)
var aim_mode_pressed: bool = false ## Edge: free-aim button went down this tick
var aim_mode_released: bool = false ## Edge: free-aim button went up this tick


func clear_edges() -> void:
	drift_toggle_pressed = false
	manual_boost_pressed = false
	reset_pressed = false
	equip_item_pressed = false
	fire_item_pressed = false
	aim_mode_pressed = false
	aim_mode_released = false


func clear_all() -> void:
	throttle = 0.0
	reverse = 0.0
	steer = 0.0
	drift_held = false
	clear_edges()
	aim_mode_held = false


func copy_from(other: VehicleInput) -> void:
	throttle = other.throttle
	reverse = other.reverse
	steer = other.steer
	drift_toggle_pressed = other.drift_toggle_pressed
	drift_held = other.drift_held
	manual_boost_pressed = other.manual_boost_pressed
	reset_pressed = other.reset_pressed
	equip_item_pressed = other.equip_item_pressed
	fire_item_pressed = other.fire_item_pressed
	aim_mode_held = other.aim_mode_held
	aim_mode_pressed = other.aim_mode_pressed
	aim_mode_released = other.aim_mode_released
