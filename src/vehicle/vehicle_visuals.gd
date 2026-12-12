class_name VehicleVisuals
extends Node3D

## Modular GLB body of a DriftCar (the VisualRoot node of scenes/vehicles/drift_car.tscn).
## The processed GLB panels, the ChassisCore rig with its hardpoint sockets, wheels, underglow and
## exhaust flames are saved in the scene. At runtime this script paints the body, drives the
## chassis pitch/roll springs, wheel steer/spin/suspension travel, brake/reverse lights and flames.

const MAX_VISUAL_STEER_RAD: float = 0.32 # ~18.3 deg: crisp counter-steer without fender clipping

## Local-to-scene materials, so every car instance gets its own paint and brake-light state.
@export var body_material: StandardMaterial3D
@export var accent_material: StandardMaterial3D
@export var brake_light_material: StandardMaterial3D

## Rolls and pitches with the body springs. Body panels and item sockets live under it.
@onready var chassis_pivot: Node3D = $ChassisPivot

var _car: DriftCar
var _wheel_pivots: Array[Node3D] = []
var _wheel_spin_nodes: Array[Node3D] = []
var _wheel_rest_y: PackedFloat32Array = PackedFloat32Array()
var _exhaust_flames: Array[MeshInstance3D] = []
var _visual_steer_rad: float = 0.0
var _visual_roll_rad: float = 0.0
var _visual_pitch_rad: float = 0.0
var _wheel_spin_rad: float = 0.0
var _chassis_rest_basis: Basis = Basis.IDENTITY


func setup(car: DriftCar) -> void:
	_car = car
	_chassis_rest_basis = chassis_pivot.basis
	body_material.albedo_color = car.body_paint_color
	accent_material.albedo_color = car.accent_paint_color
	for i in range(4):
		var pivot: Node3D = get_node("WheelPivot_%d" % i) as Node3D
		_wheel_pivots.append(pivot)
		_wheel_spin_nodes.append(pivot.get_node("WheelSpin_%d" % i) as Node3D)
		_wheel_rest_y.append(pivot.position.y)
	_exhaust_flames.append($ChassisPivot/ExhaustFlame_L as MeshInstance3D)
	_exhaust_flames.append($ChassisPivot/ExhaustFlame_R as MeshInstance3D)


## Car-local position of a wheel hub (0 FL, 1 FR, 2 RL, 3 RR) including suspension travel.
func get_wheel_position(wheel_index: int) -> Vector3:
	return _wheel_pivots[wheel_index].position


## Adds an instant body pitch/roll impulse (cannon recoil, equip weight drop). The springs settle it.
func kick_body(pitch_rad: float, roll_rad: float) -> void:
	_visual_pitch_rad = clampf(_visual_pitch_rad + pitch_rad, -0.09, 0.09)
	_visual_roll_rad = clampf(_visual_roll_rad + roll_rad, -0.14, 0.14)


func update(delta: float) -> void:
	var input_state: VehicleInput = _car.input_state
	var slip_rad: float = deg_to_rad(_car.actual_slip_deg)
	var target_steer: float = clampf(slip_rad * 0.45 - input_state.steer * 0.28, -MAX_VISUAL_STEER_RAD, MAX_VISUAL_STEER_RAD)
	_visual_steer_rad = lerpf(_visual_steer_rad, target_steer, clampf(12.0 * delta, 0.0, 1.0))

	var target_roll: float = clampf(-slip_rad * 0.11 - (_car.lat_accel_mps2 * 0.0016), -0.10, 0.10)
	var target_pitch: float = clampf(_car.long_accel_mps2 * 0.0018, -0.045, 0.045)
	_visual_roll_rad = lerpf(_visual_roll_rad, target_roll, clampf(10.0 * delta, 0.0, 1.0))
	_visual_pitch_rad = lerpf(_visual_pitch_rad, target_pitch, clampf(10.0 * delta, 0.0, 1.0))

	chassis_pivot.basis = _chassis_rest_basis * Basis.from_euler(Vector3(_visual_pitch_rad, 0.0, _visual_roll_rad))

	_wheel_spin_rad -= (_car.signed_speed_mps / DriftCar.WHEEL_RADIUS_M) * delta
	for i in range(4):
		# Bump-stop clamp: allow downward droop over bumps, stop upward travel before fender arch
		var travel_y: float = clampf((_car.wheel_compressions[i] - 0.42) * 0.14, -0.14, 0.035)
		_wheel_pivots[i].position.y = _wheel_rest_y[i] + travel_y
		if i < 2:
			_wheel_pivots[i].rotation.y = _visual_steer_rad
		_wheel_spin_nodes[i].rotation.x = _wheel_spin_rad

	if input_state.reverse > 0.1:
		brake_light_material.emission = Color("#FFFFFF") if _car.signed_speed_mps < -1.0 else Color("#FF1E1E")
		brake_light_material.emission_energy_multiplier = 3.5
	else:
		brake_light_material.emission = Color("#FF2A2A")
		brake_light_material.emission_energy_multiplier = 1.1

	var show_flame: bool = _car.controller.boost_timer > 0.0
	for flame in _exhaust_flames:
		flame.visible = show_flame
		if show_flame:
			flame.scale.y = randf_range(0.85, 1.35)
