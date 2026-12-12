class_name MapRegistry
extends Resource

## Ordered list of every map the menus offer. The project registry is data/maps/map_registry.tres.

@export var maps: Array[MapDefinition] = []
## Map loaded behind the title screen at startup (and in headless runs).
@export var default_map_id: StringName


func find_map(map_id: StringName) -> MapDefinition:
	for map_def in maps:
		if map_def != null and map_def.map_id == map_id:
			return map_def
	return null
