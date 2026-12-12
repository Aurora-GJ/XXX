class_name ProvingTrackTimer
extends Node3D

## Lap timer of the ~1.62 km connected drift circuit (the Track node of scenes/tracks/drift_arena.tscn).
## The road, curbs, guardrails, arches and the three trigger volumes are saved in the scene
## (built by tools/builders/drift_arena_builder.gd). A run starts at EntryTrigger, must pass
## MidpointTrigger (prevents reverse-cheese through the finish gate) and ends at FinishTrigger.

signal track_run_started()
signal track_run_finished(elapsed_sec: float, best_sec: float)

var is_run_active: bool = false
var run_time_sec: float = 0.0
var best_time_sec: float = 0.0
var last_finish_sec: float = 0.0
var finish_banner_timer: float = 0.0

var _passed_midpoint: bool = false


func _ready() -> void:
	($EntryTrigger as Area3D).body_entered.connect(_on_entry_triggered)
	($MidpointTrigger as Area3D).body_entered.connect(_on_midpoint_triggered)
	($FinishTrigger as Area3D).body_entered.connect(_on_finish_triggered)


func _process(delta: float) -> void:
	if is_run_active:
		run_time_sec += delta
	if finish_banner_timer > 0.0:
		finish_banner_timer = maxf(0.0, finish_banner_timer - delta)


func reset_timer() -> void:
	is_run_active = false
	run_time_sec = 0.0
	_passed_midpoint = false


func _on_entry_triggered(body: Node3D) -> void:
	if body is DriftCar:
		is_run_active = true
		run_time_sec = 0.0
		_passed_midpoint = false
		track_run_started.emit()


func _on_midpoint_triggered(body: Node3D) -> void:
	if body is DriftCar and is_run_active:
		_passed_midpoint = true


func _on_finish_triggered(body: Node3D) -> void:
	if body is DriftCar and is_run_active and _passed_midpoint:
		is_run_active = false
		last_finish_sec = run_time_sec
		if best_time_sec <= 0.0 or last_finish_sec < best_time_sec:
			best_time_sec = last_finish_sec
		finish_banner_timer = 5.0
		track_run_finished.emit(last_finish_sec, best_time_sec)
