extends SceneTree

## Ensures runtime presentation animation preserves editor-authored rest transforms.

const CAR_SCENE_PATH: String = "res://scenes/vehicles/drift_car.tscn"
const CANNON_SCENE_PATH: String = "res://scenes/items/giant_cannon.tscn"

var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var car_scene: PackedScene = load(CAR_SCENE_PATH) as PackedScene
	var cannon_scene: PackedScene = load(CANNON_SCENE_PATH) as PackedScene
	if car_scene == null or cannon_scene == null:
		_assert(false, "Vehicle and cannon scenes load")
		_finish()
		return
	var car: DriftCar = car_scene.instantiate() as DriftCar
	car.is_player_controlled = false
	var chassis_pivot: Node3D = car.get_node("VisualRoot/ChassisPivot") as Node3D
	var rest_basis: Basis = Basis.from_euler(Vector3(0.04, 0.28, -0.03))
	chassis_pivot.basis = rest_basis
	root.add_child(car)
	await process_frame
	car.visuals.update(0.0)
	_assert(chassis_pivot.basis.is_equal_approx(rest_basis), "Vehicle visual update preserves authored chassis rest rotation")

	var cannon: GiantCannonItem = cannon_scene.instantiate() as GiantCannonItem
	var rest_position: Vector3 = Vector3(0.16, -0.08, 0.31)
	cannon.position = rest_position
	_assert(car.mount_item(cannon), "Cannon mounts at an authored item rest position")
	await process_frame
	cannon._equip_drop_timer = 0.0
	cannon._equip_slammed = true
	cannon._update_equip_drop_animation(0.21)
	_assert(cannon.position.is_equal_approx(rest_position), "Cannon equip animation returns to authored mount position")

	car.queue_free()
	await process_frame
	await process_frame
	_finish()


func _assert(condition: bool, message: String) -> void:
	if condition:
		print("[PASS] ", message)
	else:
		push_error("[FAIL] " + message)
		_failures += 1


func _finish() -> void:
	if _failures == 0:
		print("=== ALL SCENE REST-POSE TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d SCENE REST-POSE TEST(S) FAILED ===" % _failures)
		quit(1)
