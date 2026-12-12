class_name GameModeBase
extends Node

## Rules for one session on a loaded arena (free drive today; time trial, races or battles later).
## GameManager keeps exactly one active mode and calls the hooks below. The base class is free drive:
## no countdown and it never finishes. Subclasses override only the hooks they need.

## Emit when the pre-start countdown is over. GameManager then switches COUNTDOWN -> PLAYING.
signal countdown_finished()
## Emit when the session is over. GameManager then switches to RESULTS.
signal mode_finished(results: Dictionary)

var mode_id: StringName = &"free_drive"
var display_name: String = "自由练习"


## Return true to make GameManager enter COUNTDOWN and call start_countdown() before PLAYING.
func uses_countdown() -> bool:
	return false


## Called once the arena is in the tree and the UI is bound to it.
func on_arena_loaded(_arena: ArenaBase) -> void:
	pass


## Start the countdown and emit countdown_finished when it ends.
func start_countdown() -> void:
	countdown_finished.emit()


## Called when the state becomes PLAYING (after the title, a map load or the countdown).
func on_play_started() -> void:
	pass


## Called after the arena reset the player car and props (R key or the pause menu).
func on_arena_reset() -> void:
	pass


## Called right before the arena is removed, so the mode can drop references to it.
func on_arena_unloading() -> void:
	pass
