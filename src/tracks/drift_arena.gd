class_name DriftArena
extends ArenaBase

## Sunny proving ground (scenes/tracks/drift_arena.tscn): 460x460 m concrete test surface with
## zero-friction perimeter walls, landmark towers, knockable cones, the connected timed drift track
## and a cannon target range. The world is baked into the scene by tools/builders/drift_arena_builder.gd.
## At runtime this script only spawns the cars at the Spawns markers and registers DynamicProps for reset.

@onready var connected_track: ProvingTrackTimer = $Track


func _ready() -> void:
	_spawn_from_markers()


func get_track_timer_source() -> ProvingTrackTimer:
	return connected_track
