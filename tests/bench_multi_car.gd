extends SceneTree

## Multi-car drift performance benchmark. Loads the drift arena, puts N cars on open ground behind the
## player spawn, drives every one of them in a full-throttle drift circle and reports frame-time and
## physics-step statistics for each car count. Re-run it after adding content and compare the numbers.
##
## Headless (CPU / simulation cost only; --fixed-fps 120 runs one physics tick per frame, as fast as possible):
##   Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 120 --path D:\GameDevelopment\Game1\DriftingIsAll --script res://tests/bench_multi_car.gd
## Windowed (includes rendering; turn VSync off in the settings first for uncapped numbers):
##   Godot_v4.7.2-stable_win64.exe --path D:\GameDevelopment\Game1\DriftingIsAll --script res://tests/bench_multi_car.gd
##
## Options go after `--`, for example `-- --cars=1,4,8 --measure-ticks=2400`:
##   --cars=1,8            car counts to run, 1 to MAX_CARS (the arena's player car is car 1)
##   --warmup-ticks=240    physics ticks to drive before measuring (120 ticks = 1 second)
##   --measure-ticks=1200  physics ticks to measure (drift circles wander slowly, keep it under ~3600)
## The arena's parked target cars stay in place and are listed in the output.
## The last line is `BENCH_RESULT {json}` for scripted comparisons.

const ARENA_SCENE_PATH: String = "res://scenes/tracks/drift_arena.tscn"
const MAX_CARS: int = 8
const GRID_COLUMNS: int = 4
## Lateral and backward spacing between bench cars, in metres. Each drift circle is roughly 40-50 m across,
## so neighbouring circles never touch and the numbers measure drifting without crash damage.
const GRID_SPACING: Vector2 = Vector2(90.0, 80.0)
const MIN_DRIFTING_RATIO: float = 0.90
## Distance of the first grid row behind the player spawn.
const GRID_FIRST_ROW_BEHIND_SPAWN: float = 70.0


## Drives one car in a drift circle: full throttle, steady steering, and a new drift press whenever
## the car has dropped out of its drift for a second.
class BenchDriftInput:
	extends VehicleInputProvider

	const DRIFT_RETRY_TICKS: int = 120

	var car: DriftCar
	var _ticks_not_drifting: int = DRIFT_RETRY_TICKS - 30

	func fill_input(out: VehicleInput) -> void:
		out.clear_edges()
		out.throttle = 1.0
		out.reverse = 0.0
		out.steer = 0.85
		if car.controller.is_drifting():
			_ticks_not_drifting = 0
			return
		_ticks_not_drifting += 1
		if _ticks_not_drifting >= DRIFT_RETRY_TICKS:
			out.drift_toggle_pressed = true
			_ticks_not_drifting = 0


var _car_counts: Array[int] = [1, 8]
var _warmup_ticks: int = 240
var _measure_ticks: int = 1200
## Start time of the first physics tick of the current frame, and how many ticks ran this frame.
var _first_tick_usec: int = 0
var _ticks_this_frame: int = 0


func _initialize() -> void:
	_parse_arguments()
	physics_frame.connect(_on_physics_frame)
	_run_all.call_deferred()


func _parse_arguments() -> void:
	for argument in OS.get_cmdline_user_args():
		var parts: PackedStringArray = argument.trim_prefix("--").split("=", true, 1)
		if parts.size() != 2:
			continue
		match parts[0]:
			"cars":
				_car_counts.clear()
				for count_text in parts[1].split(",", false):
					_car_counts.append(clampi(count_text.to_int(), 1, MAX_CARS))
			"warmup-ticks":
				_warmup_ticks = maxi(parts[1].to_int(), 0)
			"measure-ticks":
				_measure_ticks = maxi(parts[1].to_int(), 1)


## physics_frame fires right before the nodes' _physics_process. The time from the first tick of a
## frame to that frame's process_frame covers the physics scripts plus the Jolt step for every tick.
func _on_physics_frame() -> void:
	if _ticks_this_frame == 0:
		_first_tick_usec = Time.get_ticks_usec()
	_ticks_this_frame += 1


func _run_all() -> void:
	var headless: bool = DisplayServer.get_name() == "headless"
	print("=== DriftingIsAll multi-car benchmark ===")
	print("mode=%s physics_ticks_per_second=%d warmup_ticks=%d measure_ticks=%d" % [
		"headless" if headless else "windowed", Engine.physics_ticks_per_second, _warmup_ticks, _measure_ticks])
	var arena_scene: PackedScene = load(ARENA_SCENE_PATH) as PackedScene
	if arena_scene == null:
		push_error("Benchmark could not load %s" % ARENA_SCENE_PATH)
		quit(1)
		return
	var results: Array[Dictionary] = []
	for car_count in _car_counts:
		results.append(await _run_case(arena_scene, car_count))
	print("BENCH_RESULT ", JSON.stringify({"map": ARENA_SCENE_PATH, "headless": headless, "results": results}))
	var all_cases_drifted: bool = true
	for result in results:
		if float(result["drifting_ratio"]) < MIN_DRIFTING_RATIO:
			push_error("Benchmark case with %d cars reached only %.0f%% drift occupancy" % [result["cars"], float(result["drifting_ratio"]) * 100.0])
			all_cases_drifted = false
	quit(0 if all_cases_drifted else 1)


func _run_case(arena_scene: PackedScene, car_count: int) -> Dictionary:
	var arena: ArenaBase = arena_scene.instantiate() as ArenaBase
	root.add_child(arena)
	await process_frame
	var cars: Array[DriftCar] = _place_bench_cars(arena, car_count)
	var parked_count: int = arena.find_children("*", "DriftCar", false, false).size() - cars.size()

	var warmup_start: int = Engine.get_physics_frames()
	while Engine.get_physics_frames() - warmup_start < _warmup_ticks:
		await process_frame

	var frame_ms: PackedFloat32Array = PackedFloat32Array()
	var physics_ms: PackedFloat32Array = PackedFloat32Array()
	var drifting_samples: int = 0
	var car_samples: int = 0
	var measured_ticks: int = 0
	await process_frame
	_ticks_this_frame = 0
	var start_usec: int = Time.get_ticks_usec()
	var last_usec: int = start_usec
	while measured_ticks < _measure_ticks:
		await process_frame
		var now_usec: int = Time.get_ticks_usec()
		frame_ms.append(float(now_usec - last_usec) / 1000.0)
		last_usec = now_usec
		if _ticks_this_frame == 0:
			continue
		physics_ms.append(float(now_usec - _first_tick_usec) / 1000.0 / float(_ticks_this_frame))
		measured_ticks += _ticks_this_frame
		_ticks_this_frame = 0
		for car in cars:
			car_samples += 1
			drifting_samples += 1 if car.controller.is_drifting() else 0
	var elapsed_sec: float = float(last_usec - start_usec) / 1000000.0

	frame_ms.sort()
	physics_ms.sort()
	var result: Dictionary = {
		"cars": car_count,
		"parked_cars": parked_count,
		"frames": frame_ms.size(),
		"physics_ticks": measured_ticks,
		"avg_fps": float(frame_ms.size()) / maxf(elapsed_sec, 0.000001),
		"frame_ms_avg": _average(frame_ms),
		"frame_ms_p95": _percentile(frame_ms, 0.95),
		"frame_ms_p99": _percentile(frame_ms, 0.99),
		"physics_ms_avg": _average(physics_ms),
		"physics_ms_p95": _percentile(physics_ms, 0.95),
		"physics_ms_p99": _percentile(physics_ms, 0.99),
		"physics_ms_max": physics_ms[physics_ms.size() - 1] if not physics_ms.is_empty() else 0.0,
		"drifting_ratio": float(drifting_samples) / float(maxi(car_samples, 1)),
	}
	print("[bench] cars=%d (+%d parked) frames=%d avg_fps=%.1f | frame ms avg %.3f p95 %.3f p99 %.3f | physics step ms avg %.3f p95 %.3f p99 %.3f max %.3f | drifting %.0f%%" % [
		car_count, parked_count, result["frames"], result["avg_fps"],
		result["frame_ms_avg"], result["frame_ms_p95"], result["frame_ms_p99"],
		result["physics_ms_avg"], result["physics_ms_p95"], result["physics_ms_p99"], result["physics_ms_max"],
		float(result["drifting_ratio"]) * 100.0])

	arena.queue_free()
	await process_frame
	await process_frame
	return result


## Moves the arena's player car to the first grid slot and spawns the rest, each with a BenchDriftInput.
func _place_bench_cars(arena: ArenaBase, car_count: int) -> Array[DriftCar]:
	var spawn: Transform3D = arena.get_player_car().global_transform
	var car_scene: PackedScene = load(ArenaBase.DRIFT_CAR_SCENE_PATH) as PackedScene
	var cars: Array[DriftCar] = []
	for index in range(car_count):
		var column: int = index % GRID_COLUMNS
		var row: int = index / GRID_COLUMNS
		var offset: Vector3 = spawn.basis.x * ((float(column) - 1.5) * GRID_SPACING.x) \
			+ spawn.basis.z * (GRID_FIRST_ROW_BEHIND_SPAWN + float(row) * GRID_SPACING.y)
		var slot: Transform3D = Transform3D(spawn.basis, spawn.origin + offset)
		var car: DriftCar = arena.get_player_car() if index == 0 else car_scene.instantiate() as DriftCar
		var provider: BenchDriftInput = BenchDriftInput.new()
		provider.car = car
		if index == 0:
			car.input_provider.queue_free()
			car.input_provider = provider
			car.add_child(provider)
			car.global_transform = slot
			car.linear_velocity = Vector3.ZERO
			car.angular_velocity = Vector3.ZERO
		else:
			car.name = "BenchCar_%d" % index
			car.input_provider = provider
			car.add_child(provider)
			car.transform = slot
			arena.add_child(car)
		cars.append(car)
	return cars


static func _average(values: PackedFloat32Array) -> float:
	if values.is_empty():
		return 0.0
	var total: float = 0.0
	for value in values:
		total += value
	return total / float(values.size())


## `sorted_values` must be sorted ascending. Nearest-rank percentile.
static func _percentile(sorted_values: PackedFloat32Array, fraction: float) -> float:
	if sorted_values.is_empty():
		return 0.0
	var index: int = clampi(int(ceil(fraction * float(sorted_values.size()))) - 1, 0, sorted_values.size() - 1)
	return sorted_values[index]
