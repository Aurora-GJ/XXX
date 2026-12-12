extends SceneTree

## Regression test for blast body queries and per-item VFX pool cleanup.

const ARENA_PATH: String = "res://scenes/tracks/drift_arena.tscn"
const CANNON_PATH: String = "res://scenes/items/giant_cannon.tscn"
const DYNAMIC_PROP_LAYER: int = 1 << 3
const GROUND_WAVE_POOL_SIZE: int = 8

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
	var arena_scene: PackedScene = load(ARENA_PATH) as PackedScene
	var cannon_scene: PackedScene = load(CANNON_PATH) as PackedScene
	if arena_scene == null or cannon_scene == null:
		_assert(false, "Arena and cannon scenes load")
		_finish()
		return
	var arena: ArenaBase = arena_scene.instantiate() as ArenaBase
	root.add_child(arena)
	await process_frame
	var car: DriftCar = arena.get_player_car()
	var deep_container: Node3D = Node3D.new()
	var middle_container: Node3D = Node3D.new()
	var dynamic_body: RigidBody3D = RigidBody3D.new()
	dynamic_body.name = "NestedBlastTarget"
	dynamic_body.collision_layer = DYNAMIC_PROP_LAYER
	dynamic_body.collision_mask = 0
	dynamic_body.position = Vector3(400.0, 80.0, 400.0)
	var collider: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = 0.5
	collider.shape = sphere
	dynamic_body.add_child(collider)
	arena.add_child(deep_container)
	deep_container.add_child(middle_container)
	middle_container.add_child(dynamic_body)
	await process_frame
	var cannon: GiantCannonItem = car.get_primary_item() as GiantCannonItem
	_assert(cannon != null, "Arena cannon mounts on vehicle hardpoint")
	if cannon == null:
		arena.queue_free()
		await process_frame
		_finish()
		return
	_assert(not car.mount_item(cannon, arena.get_chase_camera()), "An already mounted item cannot be mounted twice")
	var blocked_cannon: GiantCannonItem = cannon_scene.instantiate() as GiantCannonItem
	_assert(not car.mount_item(blocked_cannon, arena.get_chase_camera()), "A second item cannot occupy an existing socket")
	blocked_cannon.free()
	var hit_bodies: Array[RigidBody3D] = cannon._vfx._query_blast_bodies(car, dynamic_body.global_position, 2.0)
	_assert(hit_bodies.size() == 1 and hit_bodies[0] == dynamic_body, "Blast sphere query reaches a deeply nested dynamic body once")
	var pool_root: Node3D = cannon._vfx._get_pool_root(arena)
	for index in range(20):
		cannon._vfx.spawn_firing_ground_wave(arena, Vector3(0.0, 0.2, 0.0))
	_assert(cannon._vfx._active_ground_waves.size() == GROUND_WAVE_POOL_SIZE, "Ground-wave pool remains capped after repeated use")
	var pool_children: int = pool_root.get_child_count()
	var vfx: GiantCannonVfx = cannon._vfx
	_assert(car.unmount_item(cannon), "Mounted item can be explicitly unmounted")
	await process_frame
	await process_frame
	_assert(arena.get_node_or_null("GiantCannonVfx") == null, "Removing cannon releases its arena-owned VFX pool")
	_assert(vfx._active_ground_waves.is_empty(), "Removing cannon clears active pool references")
	var replacement: GiantCannonItem = cannon_scene.instantiate() as GiantCannonItem
	_assert(arena.get_player_car().mount_item(replacement, arena.get_chase_camera()), "An unmounted socket can accept a replacement item")
	_assert(car.unmount_item(replacement, false), "An item can be detached while keeping its instance")
	_assert(replacement.get_parent() == null and replacement.owner_car == null, "Detached item drops its owner and socket parent")
	_assert(car.mount_item(replacement, arena.get_chase_camera()), "A retained item can be mounted again")
	replacement._vfx._get_pool_root(arena)
	_assert(arena.get_node_or_null("GiantCannonVfx") != null, "A replacement cannon can create a fresh VFX pool")
	_assert(pool_children > 0, "Pool lifecycle test exercised allocated visual nodes")
	var second_cannon: GiantCannonItem = GiantCannonItem.new()
	var third_cannon: GiantCannonItem = GiantCannonItem.new()
	Hitstop.request(self, 0.22, 0.1, second_cannon)
	Hitstop.request(self, 0.08, 0.1, third_cannon)
	_assert(is_equal_approx(Engine.time_scale, 0.08), "Overlapping hitstop requests use the slowest active scale")
	Hitstop.release_owner(third_cannon)
	_assert(is_equal_approx(Engine.time_scale, 0.22), "Releasing one hitstop owner preserves another owner's request")
	Hitstop.force_reset()
	_assert(is_equal_approx(Engine.time_scale, 1.0), "Hitstop cleanup restores normal time scale")
	second_cannon.free()
	third_cannon.free()
	arena.queue_free()
	await process_frame
	await process_frame
	_finish()


func _finish() -> void:
	if _failures == 0:
		print("=== ALL CANNON VFX TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d CANNON VFX TEST(S) FAILED ===" % _failures)
		quit(1)
