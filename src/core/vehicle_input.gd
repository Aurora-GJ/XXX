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


func clear_edges() -> void:
	drift_toggle_pressed = false
	manual_boost_pressed = false
	reset_pressed = false


func copy_from(other: VehicleInput) -> void:
	throttle = other.throttle
	reverse = other.reverse
	steer = other.steer
	drift_toggle_pressed = other.drift_toggle_pressed
	drift_held = other.drift_held
	manual_boost_pressed = other.manual_boost_pressed
	reset_pressed = other.reset_pressed
