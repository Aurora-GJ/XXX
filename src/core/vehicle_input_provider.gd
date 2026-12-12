class_name VehicleInputProvider
extends Node

## Source of control input for one DriftCar: local player, AI, replay or network peer.
## DriftCar adds its provider as a child and calls fill_input() once per physics tick
## while the car's controls are enabled. Items and the chase camera only see the resulting
## VehicleInput frame, so swapping the provider never touches vehicle or item code.

## Which player this provider belongs to (0 = first local player). Reserved for split-screen and online play.
var player_id: int = 0


## Writes this tick's input into `out`. Edge flags (drift toggle, boost, reset, equip, fire, aim press/release)
## accumulate between calls and must be reported exactly once.
func fill_input(_out: VehicleInput) -> void:
	pass


## Called by DriftCar when control is handed over or returned (for example the drone camera).
## A disabled provider must drop queued edges so presses made meanwhile are never replayed.
func set_input_enabled(enabled: bool) -> void:
	set_process_unhandled_input(enabled)
