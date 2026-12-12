extends SceneTree

## Rebuilds the editor-visible scenes from their bake-time builders.
## Usage (from the project folder):
##   Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/bake_scenes.gd -- [targets]
## Targets: car, cannon, drift_arena, frozen_arena (default: all, in that order).
## Existing scene files require an explicit --overwrite argument to prevent accidental loss of editor changes.
## Arena scenes only hold Marker3D spawns. The car and cannon scenes are loaded by ArenaBase at runtime.
## Baking overwrites the target .tscn files and the generated meshes under data/.

const SceneBakeUtils := preload("res://tools/builders/scene_bake_utils.gd")

const TARGETS: Dictionary = {
	"car": ["res://tools/builders/drift_car_builder.gd", "res://scenes/vehicles/drift_car.tscn"],
	"cannon": ["res://tools/builders/giant_cannon_builder.gd", "res://scenes/items/giant_cannon.tscn"],
	"drift_arena": ["res://tools/builders/drift_arena_builder.gd", "res://scenes/tracks/drift_arena.tscn"],
	"frozen_arena": ["res://tools/builders/frozen_arena_builder.gd", "res://scenes/tracks/frozen_drift_arena.tscn"],
}


func _initialize() -> void:
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	var allow_overwrite: bool = user_args.has("--overwrite")
	var requested: PackedStringArray = PackedStringArray()
	for argument in user_args:
		if argument != "--overwrite":
			requested.append(argument)
	var targets: Array = TARGETS.keys() if requested.is_empty() else Array(requested)
	var failed: bool = false
	for target in targets:
		if not TARGETS.has(target):
			push_error("bake_scenes: unknown target '%s' (valid: %s)" % [target, ", ".join(TARGETS.keys())])
			failed = true
			continue
		var builder_path: String = TARGETS[target][0]
		var scene_path: String = TARGETS[target][1]
		if FileAccess.file_exists(scene_path) and not allow_overwrite:
			push_error("bake_scenes: '%s' already exists. Review the editor changes, update the builder if needed, then pass --overwrite to replace it." % scene_path)
			failed = true
			continue
		var builder: RefCounted = (load(builder_path) as GDScript).new()
		var root: Node = builder.build()
		var err: Error = SceneBakeUtils.pack_and_save(root, scene_path)
		root.free()
		if err == OK:
			print("bake_scenes: wrote %s" % scene_path)
		else:
			failed = true
	quit(1 if failed else 0)
