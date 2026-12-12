class_name Hitstop
extends RefCounted

## Shared owner of Engine.time_scale for short impact freezes (hitstop).
## The restore timer runs on the SceneTree with process_always and ignore_time_scale, so it fires
## in real time even while slowed or paused and even if the node that requested it has been freed.
## Overlapping requests from several cannons extend the freeze; only the newest timer restores 1.0.

static var _generation: int = 0
static var _requests: Dictionary = {}
static var _next_token: int = 0


static func request(tree: SceneTree, time_scale: float, real_duration_sec: float, owner: Object = null) -> void:
	_generation += 1
	_next_token += 1
	var token: int = owner.get_instance_id() if owner != null else -_next_token
	var request_generation: int = _generation
	_requests[token] = {"generation": request_generation, "time_scale": clampf(time_scale, 0.01, 1.0)}
	_apply_requests()
	tree.create_timer(real_duration_sec, true, false, true).timeout.connect(
		_expire_request.bind(token, request_generation)
	)


static func release_owner(owner: Object) -> void:
	if owner == null:
		return
	_requests.erase(owner.get_instance_id())
	_apply_requests()


static func _expire_request(token: int, request_generation: int) -> void:
	if not _requests.has(token):
		return
	if int(_requests[token]["generation"]) != request_generation:
		return
	_requests.erase(token)
	_apply_requests()


static func _apply_requests() -> void:
	var time_scale: float = 1.0
	for request in _requests.values():
		time_scale = minf(time_scale, float(request["time_scale"]))
	Engine.time_scale = time_scale


## Restores normal speed immediately and cancels pending restore timers.
## Called on cannon exit, scene change and when a menu pauses the game.
static func force_reset() -> void:
	_generation += 1
	_requests.clear()
	Engine.time_scale = 1.0
