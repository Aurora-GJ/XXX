class_name MapDefinition
extends Resource


func get_localized_title() -> String:
	return _translate_field(title)


func get_localized_subtitle() -> String:
	return _translate_field(subtitle)


func get_localized_description() -> String:
	return _translate_field(description)


func get_localized_facts() -> String:
	return _translate_field(facts)


func _translate_field(value: String) -> String:
	return TranslationServer.translate(value) if value.begins_with("MAP_") else value

## One playable map as listed in the title / pause map select. Edit the .tres files in data/maps/.

## Stable id used by GameManager.load_map() and saved selections.
@export var map_id: StringName
## Scene whose root script extends ArenaBase.
@export_file("*.tscn") var scene_path: String
@export var title: String
@export var subtitle: String
@export_multiline var description: String
@export var facts: String
@export var preview: Texture2D
## Card and loading-screen colour shown behind the preview while it loads (or when it is missing).
@export var tint: Color = Color("#3B6EA8")
