class_name VehicleModelDefinition
extends Resource

## Bake-time contract for one modular vehicle GLB.
## Runtime vehicle scenes keep their existing wheel, socket and chassis node contract.

@export var model_scene: PackedScene
@export_dir var processed_meshes_dir: String = "res://data/vehicles/muscle_car"
@export var wheel_part_map: Dictionary = {}
@export var window_parts: PackedStringArray = PackedStringArray()
@export var taillight_parts: PackedStringArray = PackedStringArray()
@export var accent_parts: PackedStringArray = PackedStringArray()
@export var part_to_socket: Dictionary = {}
