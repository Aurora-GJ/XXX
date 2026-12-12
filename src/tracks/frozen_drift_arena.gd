class_name FrozenDriftArena
extends ArenaBase

## Frozen crater drift map rebuilt from the concept art (Gemini_Generated_Image_6l5xvf6l5xvf6l5x),
## saved in scenes/tracks/frozen_drift_arena.tscn. The terrain, cliffs, beacon tower, hangar, crane,
## fences, lamps, rocks, tire tracks and knockable props are baked into the scene by
## tools/builders/frozen_arena_builder.gd (terrain shape parameters live there).
## At runtime this script only spawns the cars at the Spawns markers and registers DynamicProps for reset.


func _ready() -> void:
	_spawn_from_markers()
