class_name ArenaBase
extends Node3D

## Contract every playable map implements. GameManager only talks to arenas through these methods,
## and owns all menus and HUD layers. The static world is saved in the arena .tscn (Environment,
## StaticGeometry, Track, Spawns and DynamicProps groups), so an arena only spawns cars and cameras.
## An arena scene can still be run on its own (F6) to test driving without the menus.

const LAYER_TRACK: int = 1
const LAYER_WALL: int = 2
const LAYER_VEHICLE: int = 1 << 2
const LAYER_PROP: int = 1 << 3
## Loaded at runtime (a preload would make every script that uses DriftCar depend on these scenes).
const DRIFT_CAR_SCENE_PATH: String = "res://scenes/vehicles/drift_car.tscn"
const GIANT_CANNON_SCENE_PATH: String = "res://scenes/items/giant_cannon.tscn"
const PLAYER_SPAWN_MARKER: String = "PlayerSpawn"
const SPAWN_ROLE_META: StringName = &"spawn_role"
const TARGET_CAR_SPAWN_ROLE: StringName = &"target_car"

var player_car: DriftCar
var drift_camera: DriftCamera
var drone_camera: DroneCamera
var _resettable_props: Array[Dictionary] = [] ## {body: RigidBody3D, spawn: Transform3D}
var _target_cars: Array[DriftCar] = []


func get_player_car() -> DriftCar:
	return player_car


func get_chase_camera() -> DriftCamera:
	return drift_camera


## The camera currently rendering the arena (drone camera while it is active).
func get_active_camera() -> Camera3D:
	if drone_camera != null and drone_camera.is_active:
		return drone_camera
	return drift_camera


## Lap / run timer shown on the HUD, or null when the map has no timed track.
func get_track_timer_source() -> ProvingTrackTimer:
	return null


## Puts the player car, target cars, props and track timer back to their spawn state.
func reset_arena() -> void:
	# The car's vehicle_reset signal resets everything else (same path as the reset key).
	player_car.reset_vehicle()


## Called by GameManager when a menu pauses the game.
func on_gameplay_paused() -> void:
	if drift_camera != null:
		drift_camera.is_aiming = false


## Called by GameManager when gameplay resumes after a menu.
func on_gameplay_resumed() -> void:
	if drone_camera != null and drone_camera.is_active:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Runtime setup of a baked arena scene (see tools/bake_scenes.gd). Markers under Spawns with the
## target_car role create target cars. DynamicProps rigid bodies register their reset transforms.
## The player car spawns at Spawns/PlayerSpawn.
func _spawn_from_markers() -> void:
	var spawns: Node3D = get_node_or_null("Spawns") as Node3D
	var player_marker: Marker3D = get_node_or_null("Spawns/" + PLAYER_SPAWN_MARKER) as Marker3D
	if spawns == null or player_marker == null:
		push_error("ArenaBase: missing Marker3D at Spawns/%s" % PLAYER_SPAWN_MARKER)
		return
	for child in spawns.get_children():
		var marker: Marker3D = child as Marker3D
		if marker == null or StringName(marker.get_meta(SPAWN_ROLE_META, &"")) != TARGET_CAR_SPAWN_ROLE:
			continue
		var target_car: DriftCar = _instantiate_drift_car()
		target_car.name = marker.name
		target_car.is_player_controlled = false
		target_car.body_paint_color = marker.get_meta("body_paint_color", target_car.body_paint_color)
		target_car.accent_paint_color = marker.get_meta("accent_paint_color", target_car.accent_paint_color)
		target_car.transform = spawns.transform * marker.transform
		add_child(target_car)
		_target_cars.append(target_car)
	var dynamic_props: Node = get_node_or_null("DynamicProps")
	if dynamic_props != null:
		for body in dynamic_props.find_children("*", "RigidBody3D", true, false):
			_register_resettable_prop(body as RigidBody3D)
	_spawn_player_vehicle(spawns.transform * player_marker.transform)


## Creates the player car with its mounted cannon, the chase camera and the drone camera.
func _spawn_player_vehicle(spawn_transform: Transform3D) -> void:
	player_car = _instantiate_drift_car()
	player_car.name = "PlayerCar"
	player_car.transform = spawn_transform
	add_child(player_car)

	drift_camera = DriftCamera.new()
	drift_camera.name = "DriftCamera"
	drift_camera.target_car = player_car
	add_child(drift_camera)
	drift_camera.make_current()

	# Mount modular items via DriftCar's decoupled Hardpoint item registry!
	var cannon: GiantCannonItem = (load(GIANT_CANNON_SCENE_PATH) as PackedScene).instantiate() as GiantCannonItem
	player_car.mount_item(cannon, drift_camera)

	drone_camera = DroneCamera.new()
	drone_camera.name = "DroneCamera"
	add_child(drone_camera)

	player_car.vehicle_reset.connect(_on_player_vehicle_reset)
	player_car.impact_occurred.connect(drift_camera.trigger_shake)


## New DriftCar from scenes/vehicles/drift_car.tscn (player and target cars).
func _instantiate_drift_car() -> DriftCar:
	return (load(DRIFT_CAR_SCENE_PATH) as PackedScene).instantiate() as DriftCar


func _register_resettable_prop(body: RigidBody3D) -> void:
	_resettable_props.append({"body": body, "spawn": body.global_transform})


func _on_player_vehicle_reset() -> void:
	var track: ProvingTrackTimer = get_track_timer_source()
	if track != null:
		track.reset_timer()
	var active_props: Array[Dictionary] = []
	for prop in _resettable_props:
		var body_value: Variant = prop.get("body")
		if not is_instance_valid(body_value):
			continue
		var body: RigidBody3D = body_value as RigidBody3D
		if body == null or body.is_queued_for_deletion():
			continue
		body.global_transform = prop["spawn"]
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = true
		active_props.append(prop)
	_resettable_props = active_props
	for target_car in _target_cars:
		if is_instance_valid(target_car):
			target_car.reset_vehicle()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_drone_cam") and drone_camera != null:
		_toggle_drone_camera()
		get_viewport().set_input_as_handled()


func _toggle_drone_camera() -> void:
	if drone_camera.is_active:
		drone_camera.deactivate()
		drift_camera.process_mode = Node.PROCESS_MODE_INHERIT
		drift_camera.make_current()
		player_car.is_player_controlled = true
		return
	# Hand the controls to the drone: the car coasts with zero input while you fly around.
	drift_camera.is_aiming = false
	drift_camera.process_mode = Node.PROCESS_MODE_DISABLED
	player_car.is_player_controlled = false
	player_car.input_state.copy_from(VehicleInput.new())
	drone_camera.activate_from(drift_camera.global_transform)
