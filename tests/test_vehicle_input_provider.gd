extends SceneTree

## Regression test for custom AI/replay providers and immediate vehicle control locking.

const CAR_SCENE_PATH: String = "res://scenes/vehicles/drift_car.tscn"


class FixedInputProvider:
	extends VehicleInputProvider

	var fill_count: int = 0

	func fill_input(out: VehicleInput) -> void:
		fill_count += 1
		out.clear_all()
		out.throttle = 0.65
		out.steer = -0.35


var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _assert(condition: bool, message: String) -> void:
	if condition:
		print("[PASS] ", message)
	else:
		push_error("[FAIL] " + message)
		_failures += 1


func _run() -> void:
	var packed: PackedScene = load(CAR_SCENE_PATH) as PackedScene
	if packed == null:
		_assert(false, "Vehicle scene loads")
		_finish()
		return
	var world: Node3D = Node3D.new()
	root.add_child(world)
	var car: DriftCar = packed.instantiate() as DriftCar
	car.is_player_controlled = false
	car.position.y = 1.0
	var provider: FixedInputProvider = FixedInputProvider.new()
	car.input_provider = provider
	car.add_child(provider)
	world.add_child(car)
	await _wait_physics_ticks(3)
	_assert(is_equal_approx(car.input_state.throttle, 0.65), "Custom provider drives a non-local vehicle")
	_assert(is_equal_approx(car.input_state.steer, -0.35), "Custom provider supplies steering to a non-local vehicle")
	var fill_count_before_lock: int = provider.fill_count
	car.controls_enabled = false
	_assert(is_zero_approx(car.input_state.throttle) and is_zero_approx(car.input_state.steer), "Disabling controls clears current analog input immediately")
	await _wait_physics_ticks(2)
	_assert(provider.fill_count == fill_count_before_lock, "Disabled custom provider is not polled")
	_assert(is_zero_approx(car.input_state.throttle) and is_zero_approx(car.input_state.steer), "Disabled custom provider cannot leave stale control input")
	car.controls_enabled = true
	await _wait_physics_ticks(2)
	_assert(provider.fill_count > fill_count_before_lock, "Re-enabled custom provider resumes polling")
	for mesh_instance in car.chassis_rig.get_parts_in_socket("socket_front_bumper"):
		if mesh_instance is MeshInstance3D:
			car.detach_socket("socket_front_bumper", 12.0)
			break
	var debris_before_free: int = world.get_child_count() - 1
	_assert(debris_before_free > 0, "Detaching a vehicle part creates world-owned debris")
	car.queue_free()
	await process_frame
	await process_frame
	_assert(world.get_child_count() == 0, "Destroying a car also frees its world-owned debris")
	world.queue_free()
	await process_frame
	await process_frame
	_finish()


func _wait_physics_ticks(count: int) -> void:
	var start_frame: int = Engine.get_physics_frames()
	while Engine.get_physics_frames() - start_frame < count:
		await process_frame


func _finish() -> void:
	if _failures == 0:
		print("=== ALL INPUT PROVIDER TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d INPUT PROVIDER TEST(S) FAILED ===" % _failures)
		quit(1)
