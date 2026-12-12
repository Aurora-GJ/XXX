extends SceneTree

## Regression coverage for multi-car impact damage and the deferred dent budget.
## Run with:
##   Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 120 --path . --script res://tests/test_collision_dent_budget.gd

const CAR_SCENE_PATH: String = "res://scenes/vehicles/drift_car.tscn"
const CAR_COUNT: int = 8
const SETTLE_TICKS: int = 60
const COLLISION_TICKS: int = 180
const DENT_SETTLE_TICKS: int = 180
const MAX_COLLISION_FRAME_MS: float = 25.0


class MeasuredChassisRig:
	extends ModularChassisRig

	var damage_calls: int = 0
	var damage_time_usec: int = 0
	var dent_queue_time_usec: int = 0
	var broken_socket_count: int = 0

	func apply_impact_damage(
		impact_world_pt: Vector3,
		push_world_dir: Vector3,
		impact_dv: float,
		car_local_impact: Vector3
	) -> Array[String]:
		var start_usec: int = Time.get_ticks_usec()
		var broken_sockets: Array[String] = super.apply_impact_damage(
			impact_world_pt,
			push_world_dir,
			impact_dv,
			car_local_impact
		)
		damage_time_usec += Time.get_ticks_usec() - start_usec
		damage_calls += 1
		broken_socket_count += broken_sockets.size()
		return broken_sockets

	func _queue_dent_part_mesh(
		mesh_instance: MeshInstance3D,
		impact_world_pt: Vector3,
		push_world_dir: Vector3,
		radius_m: float,
		depth_m: float
	) -> bool:
		var start_usec: int = Time.get_ticks_usec()
		var queued: bool = super._queue_dent_part_mesh(
			mesh_instance,
			impact_world_pt,
			push_world_dir,
			radius_m,
			depth_m
		)
		dent_queue_time_usec += Time.get_ticks_usec() - start_usec
		return queued


var _tick_start_usec: int = 0
var _failures: int = 0


func _initialize() -> void:
	physics_frame.connect(_on_physics_frame)
	_run.call_deferred()


func _on_physics_frame() -> void:
	_tick_start_usec = Time.get_ticks_usec()


func _run() -> void:
	var car_scene: PackedScene = load(CAR_SCENE_PATH) as PackedScene
	if car_scene == null:
		_assert(false, "Vehicle scene loads")
		quit(1)
		return

	var world: Node3D = Node3D.new()
	root.add_child(world)
	_add_test_floor(world)
	var cars: Array[DriftCar] = []
	var rigs: Array[MeasuredChassisRig] = []
	for index in range(CAR_COUNT):
		var car: DriftCar = car_scene.instantiate() as DriftCar
		car.config = VehicleDriftConfig.create_default()
		car.is_player_controlled = false
		var rig_node: Node3D = car.get_node("VisualRoot/ChassisPivot/ChassisCore") as Node3D
		rig_node.set_script(MeasuredChassisRig)
		cars.append(car)
		rigs.append(rig_node as MeasuredChassisRig)
		car.position = Vector3(-9.0 if index % 2 == 0 else 9.0, 0.6, float(index / 2) * 22.0)
		car.rotation.y = -PI * 0.5 if index % 2 == 0 else PI * 0.5
		world.add_child(car)

	await _wait_physics_ticks(SETTLE_TICKS)
	for index in range(CAR_COUNT):
		cars[index].linear_velocity = Vector3(26.0 if index % 2 == 0 else -26.0, 0.0, 0.0)

	var damage_calls: int = 0
	var total_damage_calls: int = 0
	var max_collision_frame_usec: int = 0
	for tick in range(COLLISION_TICKS):
		await process_frame
		var frame_damage_calls: int = 0
		for rig in rigs:
			frame_damage_calls += rig.damage_calls
			total_damage_calls += rig.damage_calls
			rig.damage_calls = 0
		if frame_damage_calls > damage_calls:
			damage_calls = frame_damage_calls
			max_collision_frame_usec = maxi(max_collision_frame_usec, Time.get_ticks_usec() - _tick_start_usec)

	var total_damage_usec: int = 0
	var total_dent_queue_usec: int = 0
	var debris_count: int = 0
	for car in cars:
		debris_count += car._spawned_debris.size()
	for rig in rigs:
		total_damage_usec += rig.damage_time_usec
		total_dent_queue_usec += rig.dent_queue_time_usec

	_assert(total_damage_calls >= CAR_COUNT, "Every colliding car receives damage processing")
	var detached_sockets: int = 0
	for rig in rigs:
		detached_sockets += rig.broken_socket_count
	_assert(detached_sockets > 0, "High-speed collisions reduce panel durability to zero")
	_assert(debris_count > 0, "High-speed collisions retain part detachment")
	_assert(max_collision_frame_usec < int(MAX_COLLISION_FRAME_MS * 1000.0), "Collision frame stays below %.1f ms (observed %.2f ms)" % [MAX_COLLISION_FRAME_MS, float(max_collision_frame_usec) / 1000.0])
	_assert(float(total_damage_usec) / 1000.0 < 12.0, "Synchronous damage and dent queuing stay under 12 ms total (observed %.2f ms)" % [float(total_damage_usec) / 1000.0])
	_assert(float(total_dent_queue_usec) / 1000.0 < 6.0, "Dent jobs enqueue within 6 ms total (observed %.2f ms)" % [float(total_dent_queue_usec) / 1000.0])

	await _wait_physics_ticks(DENT_SETTLE_TICKS)
	var pending_jobs: int = ModularChassisRig._pending_dent_jobs.size()
	var dented_meshes: int = _count_dented_meshes(rigs)
	_assert(pending_jobs == 0, "Dent work queue drains after impacts")
	_assert(dented_meshes > 0, "Deferred dent meshes upload after the collision frame")

	for rig in rigs:
		rig._clear_pending_dents()
	world.queue_free()
	await process_frame
	if _failures == 0:
		print("=== ALL COLLISION DENT TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d COLLISION DENT TEST(S) FAILED ===" % _failures)
		quit(1)


func _add_test_floor(world: Node3D) -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.collision_layer = 1
	floor_body.position.y = -0.5
	var floor_collider: CollisionShape3D = CollisionShape3D.new()
	var floor_shape: BoxShape3D = BoxShape3D.new()
	floor_shape.size = Vector3(500.0, 1.0, 500.0)
	floor_collider.shape = floor_shape
	floor_body.add_child(floor_collider)
	world.add_child(floor_body)


func _wait_physics_ticks(count: int) -> void:
	var start_frame: int = Engine.get_physics_frames()
	while Engine.get_physics_frames() - start_frame < count:
		await process_frame


func _count_dented_meshes(rigs: Array[MeasuredChassisRig]) -> int:
	var count: int = 0
	for rig in rigs:
		for mesh_instance in rig._part_mesh_backups.keys():
			var record: Dictionary = rig._part_mesh_backups[mesh_instance]
			if bool(record["dirty"]):
				count += 1
	return count


func _assert(condition: bool, message: String) -> void:
	if condition:
		print("[PASS] ", message)
	else:
		push_error("[FAIL] " + message)
		_failures += 1
