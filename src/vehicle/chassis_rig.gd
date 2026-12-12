class_name ModularChassisRig
extends Node3D

## Damage model of the modular muscle car (the ChassisCore node of scenes/vehicles/drift_car.tscn).
## The scene stores the tubular rollcage frame, the ItemHardpoints sockets (Marker3D, front = -Z)
## and every detachable GLB panel as ItemHardpoints/<socket>/Mount_<part>/<part>. On ready the rig
## indexes those panels per socket, caches their pristine vertices and then handles per-socket HP,
## deferred vertex denting, detachment queries and factory restore. Items mount on the same sockets.

const MODEL_SCALE: float = 3.85
const DENT_VERTEX_BUDGET_PER_FRAME: int = 4096
const DENT_MESH_UPLOADS_PER_FRAME: int = 1
const MAX_PENDING_DENT_JOBS: int = 64

static var _pending_dent_jobs: Array[Dictionary] = []
static var _last_dent_process_frame: int = -1

var sockets: Dictionary = {} ## socket_name -> Marker3D
var mounted_parts: Dictionary = {} ## socket_name -> Array[MeshInstance3D]
var socket_hp: Dictionary = {} ## socket_name -> float (0..100)
var _part_mesh_backups: Dictionary = {} ## MeshInstance3D -> {orig_v, orig_n, orig_uv, cur_v, dirty}


func _exit_tree() -> void:
	_clear_pending_dents()


func _ready() -> void:
	for child in $ItemHardpoints.get_children():
		var socket: Marker3D = child as Marker3D
		if socket == null:
			continue
		var key: String = String(socket.name)
		sockets[key] = socket
		mounted_parts[key] = []
		socket_hp[key] = _default_socket_hp(key)
		for holder in socket.get_children():
			if not String(holder.name).begins_with("Mount_"):
				continue
			for part in holder.get_children():
				if part is MeshInstance3D:
					_register_part(key, part as MeshInstance3D)


func _register_part(socket_name: String, mesh_inst: MeshInstance3D) -> void:
	# Cache pristine vertex arrays for seamless real-time denting & instant R-key factory restore
	if mesh_inst.mesh != null and mesh_inst.mesh.get_surface_count() > 0:
		var arrs: Array = mesh_inst.mesh.surface_get_arrays(0)
		var ov: PackedVector3Array = (arrs[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		var on: PackedVector3Array = (arrs[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate() if arrs[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var ouv: PackedVector2Array = (arrs[Mesh.ARRAY_TEX_UV] as PackedVector2Array).duplicate() if arrs[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		_part_mesh_backups[mesh_inst] = {
			"orig_v": ov,
			"orig_n": on,
			"orig_uv": ouv,
			"original_mesh": mesh_inst.mesh,
			"cur_v": ov.duplicate(),
			"dirty": false,
		}
	var arr: Array = mounted_parts[socket_name]
	arr.append(mesh_inst)


func _default_socket_hp(socket_name: String) -> float:
	match socket_name:
		"socket_front_bumper", "socket_rear_bumper", "socket_spoiler":
			return 80.0
		"socket_roof_shell":
			return 125.0
		_:
			return 95.0


func get_intact_socket_names(prefer_outer_first: bool = true) -> Array[String]:
	var outer: Array[String] = []
	var roof_only: Array[String] = []
	for sname in mounted_parts.keys():
		var arr: Array = mounted_parts[sname]
		var any_vis: bool = false
		for mi in arr:
			if mi is MeshInstance3D and (mi as MeshInstance3D).visible:
				any_vis = true
				break
		if any_vis:
			if String(sname) == "socket_roof_shell":
				roof_only.append(String(sname))
			else:
				outer.append(String(sname))
	# Detach outer panels before the roof shell so roof never floats alone at the end
	if prefer_outer_first and not outer.is_empty():
		return outer
	return outer + roof_only


func pick_socket_for_local_impact(local_pt: Vector3) -> String:
	# Choose the intact exterior socket closest to the impact zone; roof shell only detaches
	# once outer panels in that zone (or all outer panels) are gone.
	var priority: Array[String] = []
	if local_pt.z < -1.05:
		# Front impact
		priority = ["socket_front_bumper", "socket_hood"]
		if local_pt.x < 0.0:
			priority.append_array(["socket_fender_fl", "socket_fender_fr", "socket_door_left"])
		else:
			priority.append_array(["socket_fender_fr", "socket_fender_fl", "socket_door_right"])
	elif local_pt.z > 1.05:
		# Rear impact
		priority = ["socket_rear_bumper", "socket_spoiler"]
		if local_pt.x < 0.0:
			priority.append_array(["socket_fender_rl", "socket_fender_rr", "socket_door_left"])
		else:
			priority.append_array(["socket_fender_rr", "socket_fender_rl", "socket_door_right"])
	elif local_pt.x < 0.0:
		# Left side impact
		priority = ["socket_door_left", "socket_fender_fl", "socket_fender_rl", "socket_front_bumper", "socket_rear_bumper"]
	else:
		# Right side impact
		priority = ["socket_door_right", "socket_fender_fr", "socket_fender_rr", "socket_front_bumper", "socket_rear_bumper"]

	for sname in priority:
		if _is_socket_intact(sname):
			return sname

	var remaining: Array[String] = get_intact_socket_names(true)
	if not remaining.is_empty():
		return remaining[0]
	return ""


func _is_socket_intact(socket_name: String) -> bool:
	var arr: Array = mounted_parts.get(socket_name, [])
	for mi in arr:
		if mi is MeshInstance3D and (mi as MeshInstance3D).visible:
			return true
	return false


func get_parts_in_socket(socket_name: String) -> Array:
	return mounted_parts.get(socket_name, [])


func apply_impact_damage(impact_world_pt: Vector3, push_world_dir: Vector3, impact_dv: float, car_local_impact: Vector3) -> Array[String]:
	## Real-time dramatic low-poly vertex denting + per-socket durability reduction.
	## Returns any socket names whose HP dropped to <= 0 (ready to detach with crumpled mesh!).
	var broken_sockets: Array[String] = []
	var dent_radius_m: float = clampf(0.95 + impact_dv * 0.04, 0.95, 1.65)
	var dent_depth_m: float = clampf((impact_dv - 2.0) * 0.023, 0.08, 0.26)
	var base_dmg: float = clampf((impact_dv - 2.8) * 4.6, 14.0, 105.0)

	var primary_sock: String = pick_socket_for_local_impact(car_local_impact)
	var has_outer_left: bool = false
	for s in get_intact_socket_names(false):
		if s != "socket_roof_shell":
			has_outer_left = true
			break

	for sname in mounted_parts.keys():
		var key: String = String(sname)
		if not _is_socket_intact(key):
			continue
		if key == "socket_roof_shell" and has_outer_left:
			continue

		var socket_node: Marker3D = sockets[key]
		var dist_to_socket: float = socket_node.global_position.distance_to(impact_world_pt)
		var is_primary: bool = (key == primary_sock)
		if not is_primary and dist_to_socket > dent_radius_m + 1.1:
			continue

		var any_dented: bool = false
		for mi in mounted_parts[key]:
			if mi is MeshInstance3D and (mi as MeshInstance3D).visible:
				# For primary hit socket, bias hit center slightly toward socket center if contact was on collider edge
				var eff_hit: Vector3 = impact_world_pt.lerp(socket_node.global_position, 0.25) if is_primary else impact_world_pt
				if _queue_dent_part_mesh(mi as MeshInstance3D, eff_hit, push_world_dir, dent_radius_m, dent_depth_m):
					any_dented = true

		if is_primary or any_dented:
			var falloff: float = 1.0 if is_primary else clampf(1.0 - dist_to_socket / (dent_radius_m + 1.2), 0.30, 0.78)
			socket_hp[key] = float(socket_hp[key]) - base_dmg * falloff
			if float(socket_hp[key]) <= 0.0:
				broken_sockets.append(key)

	return broken_sockets


func get_front_damage_level() -> float:
	## 0.0 = pristine front, 0.5 = damaged/bumper gone (steam), 1.0 = hood gone (heavy dark engine smoke)
	if not _is_socket_intact("socket_hood"):
		return 1.0
	var hood_hp: float = float(socket_hp.get("socket_hood", 95.0))
	var bumper_gone: bool = not _is_socket_intact("socket_front_bumper")
	if bumper_gone or hood_hp < 45.0:
		return 0.65
	if hood_hp < 75.0 or float(socket_hp.get("socket_front_bumper", 80.0)) < 40.0:
		return 0.35
	return 0.0


func _queue_dent_part_mesh(mi: MeshInstance3D, impact_world_pt: Vector3, push_world_dir: Vector3, radius_m: float, depth_m: float) -> bool:
	if not _part_mesh_backups.has(mi):
		return false
	var rec: Dictionary = _part_mesh_backups[mi]
	var cur_v: PackedVector3Array = rec["cur_v"]
	if cur_v.is_empty():
		return false

	var inv_xf: Transform3D = mi.global_transform.affine_inverse()
	var local_hit: Vector3 = inv_xf * impact_world_pt
	var local_push: Vector3 = (inv_xf.basis * push_world_dir).normalized()
	if local_push.length_squared() < 0.01:
		local_push = Vector3(0.0, 0.0, -1.0)

	var radius_local: float = radius_m / MODEL_SCALE
	var mesh_bounds: AABB = mi.mesh.get_aabb()
	var closest_point: Vector3 = Vector3(
		clampf(local_hit.x, mesh_bounds.position.x, mesh_bounds.end.x),
		clampf(local_hit.y, mesh_bounds.position.y, mesh_bounds.end.y),
		clampf(local_hit.z, mesh_bounds.position.z, mesh_bounds.end.z)
	)
	if closest_point.distance_squared_to(local_hit) > radius_local * radius_local:
		return false
	for pending_job in _pending_dent_jobs:
		if pending_job["mesh"] == mi:
			return true
	if _pending_dent_jobs.size() >= MAX_PENDING_DENT_JOBS:
		return true
	_pending_dent_jobs.append({
		"owner": self,
		"mesh": mi,
		"record": rec,
		"vertices": PackedVector3Array(),
		"normals": PackedVector3Array(),
		"local_hit": local_hit,
		"local_push": local_push,
		"radius_sq": radius_local * radius_local,
		"radius": radius_local,
		"depth": depth_m / MODEL_SCALE,
		"max_dent": 0.32 / MODEL_SCALE,
		"vertex_index": 0,
		"triangle_index": 0,
		"modified": false,
		"phase": 0,
	})
	return true


func _process(_delta: float) -> void:
	_process_pending_dents()


static func _process_pending_dents() -> void:
	var frame: int = Engine.get_process_frames()
	if frame == _last_dent_process_frame:
		return
	_last_dent_process_frame = frame
	var vertices_left: int = DENT_VERTEX_BUDGET_PER_FRAME
	var uploads_left: int = DENT_MESH_UPLOADS_PER_FRAME
	while not _pending_dent_jobs.is_empty():
		var job: Dictionary = _pending_dent_jobs[0]
		var owner: ModularChassisRig = job["owner"] as ModularChassisRig
		var mesh_inst: MeshInstance3D = job["mesh"] as MeshInstance3D
		if not is_instance_valid(owner) or not is_instance_valid(mesh_inst) or not mesh_inst.visible:
			_pending_dent_jobs.pop_front()
			continue
		var record: Dictionary = job["record"]
		var vertices: PackedVector3Array = job["vertices"]
		var phase: int = int(job["phase"])
		if phase == 0:
			if vertices_left <= 0:
				return
			if vertices.is_empty():
				vertices = record["cur_v"]
			var start: int = int(job["vertex_index"])
			var end: int = mini(start + vertices_left, vertices.size())
			var local_hit: Vector3 = job["local_hit"]
			var local_push: Vector3 = job["local_push"]
			var radius_sq: float = float(job["radius_sq"])
			var radius: float = float(job["radius"])
			var depth: float = float(job["depth"])
			var max_dent: float = float(job["max_dent"])
			var original_vertices: PackedVector3Array = record["orig_v"]
			for index in range(start, end):
				var vertex: Vector3 = vertices[index]
				var distance_sq: float = vertex.distance_squared_to(local_hit)
				if distance_sq >= radius_sq:
					continue
				var distance: float = sqrt(distance_sq)
				var falloff: float = clampf(1.0 - distance / radius, 0.0, 1.0)
				var weight: float = pow(falloff, 1.45)
				var original: Vector3 = original_vertices[index]
				var fold_a: float = sin(original.x * 26.0 + original.z * 22.0 + original.y * 18.0)
				var fold_b: float = cos(original.x * 19.0 - original.z * 25.0)
				var crease: Vector3 = Vector3(fold_a * 0.18, fold_b * 0.16, fold_a * fold_b * 0.12) * (depth * weight)
				var candidate: Vector3 = vertex + local_push * (depth * weight * (1.0 + fold_a * 0.24)) + crease
				var total_offset: Vector3 = candidate - original
				if total_offset.length() > max_dent:
					candidate = original + total_offset.normalized() * max_dent
				vertices[index] = candidate
				job["modified"] = true
			job["vertex_index"] = end
			job["vertices"] = vertices
			vertices_left -= end - start
			if int(job["vertex_index"]) >= vertices.size():
				if not bool(job["modified"]):
					_pending_dent_jobs.pop_front()
					continue
				var normals: PackedVector3Array = PackedVector3Array()
				normals.resize(vertices.size())
				job["normals"] = normals
				job["phase"] = 1
				continue
			return
		if phase == 1:
			if vertices_left < 3:
				return
			var triangle_start: int = int(job["triangle_index"])
			var triangle_end: int = mini(triangle_start + vertices_left / 3, vertices.size() / 3)
			var original_normals: PackedVector3Array = record["orig_n"]
			var normals: PackedVector3Array = job["normals"]
			var has_original_normals: bool = original_normals.size() == vertices.size()
			for triangle in range(triangle_start, triangle_end):
				var offset: int = triangle * 3
				var first: Vector3 = vertices[offset]
				var second: Vector3 = vertices[offset + 1]
				var third: Vector3 = vertices[offset + 2]
				var normal: Vector3 = (third - first).cross(second - first)
				normal = normal.normalized() if normal.length_squared() > 1e-10 else Vector3.UP
				if has_original_normals and normal.dot(original_normals[offset]) < 0.0:
					normal = -normal
				normals[offset] = normal
				normals[offset + 1] = normal
				normals[offset + 2] = normal
			job["triangle_index"] = triangle_end
			job["normals"] = normals
			vertices_left -= (triangle_end - triangle_start) * 3
			if triangle_end >= vertices.size() / 3:
				job["phase"] = 2
				continue
			return
		if uploads_left <= 0:
			return
		var output_mesh: ArrayMesh = ArrayMesh.new()
		var output_arrays: Array = []
		output_arrays.resize(Mesh.ARRAY_MAX)
		output_arrays[Mesh.ARRAY_VERTEX] = vertices
		output_arrays[Mesh.ARRAY_NORMAL] = job["normals"]
		var original_uvs: PackedVector2Array = record["orig_uv"]
		if not original_uvs.is_empty():
			output_arrays[Mesh.ARRAY_TEX_UV] = original_uvs
		output_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output_arrays)
		mesh_inst.mesh = output_mesh
		record["cur_v"] = vertices
		record["dirty"] = true
		_pending_dent_jobs.pop_front()
		uploads_left -= 1


func _clear_pending_dents() -> void:
	for index in range(_pending_dent_jobs.size() - 1, -1, -1):
		if _pending_dent_jobs[index]["owner"] == self:
			_pending_dent_jobs.remove_at(index)


func set_socket_hidden_for_equipment(socket_name: String, hidden: bool) -> void:
	## Temporarily removes a body panel (e.g. roof shell) when a roof weapon replaces it.
	for mi in mounted_parts.get(socket_name, []):
		if mi is MeshInstance3D:
			(mi as MeshInstance3D).visible = (not hidden) and (float(socket_hp.get(socket_name, 100.0)) > 0.0)


func restore_all_sockets() -> void:
	_clear_pending_dents()
	for sname in mounted_parts.keys():
		var key: String = String(sname)
		socket_hp[key] = _default_socket_hp(key)
		for mi in mounted_parts[key]:
			if mi is MeshInstance3D:
				var m: MeshInstance3D = mi as MeshInstance3D
				m.visible = true
				if _part_mesh_backups.has(m):
					var rec: Dictionary = _part_mesh_backups[m]
					if bool(rec["dirty"]):
						rec["cur_v"] = (rec["orig_v"] as PackedVector3Array).duplicate()
						m.mesh = rec["original_mesh"] as Mesh
						rec["dirty"] = false
