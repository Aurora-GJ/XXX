class_name ModularChassisRig
extends Node3D

## Sculpted low-poly tubular muscle-car rollcage chassis core + standardized Hardpoint sockets.
## Designed to match the exact silhouette of car_muscle_gray.glb (nested safely inside panels)
## so even when 100% of exterior panels detach, the remaining chassis unmistakably reads as a
## badass Mad-Max tubular muscle drift car with axles, shock towers, V8, seats, and fastback cage.

const MODEL_SCALE: float = 3.85

## Standard Hardpoint definitions (ChassisPivot local space, front = -Z)
const SOCKET_SPECS: Dictionary = {
	"socket_front_bumper": Vector3(0.0, 0.42, -1.85),
	"socket_rear_bumper": Vector3(0.0, 0.52, 1.92),
	"socket_hood": Vector3(0.0, 0.78, -1.25),
	"socket_spoiler": Vector3(0.0, 0.90, 2.02),
	"socket_roof": Vector3(0.0, 1.28, 0.25), # Weapon / prop mount (harpoon, turret, crown)
	"socket_roof_shell": Vector3(0.0, 1.05, 0.25), # Detachable cabin roof + windows shell
	"socket_door_left": Vector3(-0.78, 0.56, 0.12),
	"socket_door_right": Vector3(0.78, 0.56, 0.12),
	"socket_fender_fl": Vector3(-0.82, 0.48, -1.16),
	"socket_fender_fr": Vector3(0.82, 0.48, -1.16),
	"socket_fender_rl": Vector3(-0.82, 0.52, 1.25),
	"socket_fender_rr": Vector3(0.82, 0.52, 1.25),
}

## Maps GLB part names to their owning Hardpoint socket
const PART_TO_SOCKET: Dictionary = {
	"part_10": "socket_front_bumper",
	"part_23": "socket_rear_bumper",
	"part_9": "socket_hood",
	"part_22": "socket_spoiler",
	"part_13": "socket_door_left",
	"part_14": "socket_door_right",
	"part_11": "socket_fender_fl",
	"part_12": "socket_fender_fr",
	"part_24": "socket_fender_rl",
	"part_25": "socket_fender_rr",
	# Roof shell & all 6 windows belong to socket_roof_shell so roof never floats unsupported
	"part_15": "socket_roof_shell",
	"part_16": "socket_roof_shell",
	"part_17": "socket_roof_shell",
	"part_18": "socket_roof_shell",
	"part_19": "socket_roof_shell",
	"part_20": "socket_roof_shell",
	"part_21": "socket_roof_shell",
}

var sockets: Dictionary = {} ## socket_name -> Marker3D
var mounted_parts: Dictionary = {} ## socket_name -> Array[MeshInstance3D]
var socket_hp: Dictionary = {} ## socket_name -> float (0..100)
var _part_mesh_backups: Dictionary = {} ## MeshInstance3D -> {orig_v, orig_n, orig_uv, cur_v, dirty}
var _steel_mat: StandardMaterial3D
var _dark_metal_mat: StandardMaterial3D
var _engine_mat: StandardMaterial3D
var _accent_copper_mat: StandardMaterial3D
var _seat_mat: StandardMaterial3D
var _brake_disc_mat: StandardMaterial3D


func _ready() -> void:
	_init_materials()
	_build_hardpoints()
	_build_sculpted_muscle_chassis()


func _init_materials() -> void:
	_steel_mat = StandardMaterial3D.new()
	_steel_mat.albedo_color = Color("#828B98")
	_steel_mat.roughness = 0.46
	_steel_mat.metallic = 0.58

	_dark_metal_mat = StandardMaterial3D.new()
	_dark_metal_mat.albedo_color = Color("#2A2F38")
	_dark_metal_mat.roughness = 0.64
	_dark_metal_mat.metallic = 0.38

	_engine_mat = StandardMaterial3D.new()
	_engine_mat.albedo_color = Color("#A3B1C2")
	_engine_mat.roughness = 0.38
	_engine_mat.metallic = 0.72

	_accent_copper_mat = StandardMaterial3D.new()
	_accent_copper_mat.albedo_color = Color("#D97736")
	_accent_copper_mat.roughness = 0.42
	_accent_copper_mat.metallic = 0.58

	_seat_mat = StandardMaterial3D.new()
	_seat_mat.albedo_color = Color("#20242C")
	_seat_mat.roughness = 0.85
	_seat_mat.metallic = 0.05

	_brake_disc_mat = StandardMaterial3D.new()
	_brake_disc_mat.albedo_color = Color("#B8C2CE")
	_brake_disc_mat.roughness = 0.30
	_brake_disc_mat.metallic = 0.85


func _build_hardpoints() -> void:
	for sname in SOCKET_SPECS.keys():
		var key: String = String(sname)
		var marker: Marker3D = Marker3D.new()
		marker.name = key
		marker.position = SOCKET_SPECS[sname]
		add_child(marker)
		sockets[key] = marker
		mounted_parts[key] = []
		socket_hp[key] = _default_socket_hp(key)


func _default_socket_hp(socket_name: String) -> float:
	match socket_name:
		"socket_front_bumper", "socket_rear_bumper", "socket_spoiler":
			return 80.0
		"socket_roof_shell":
			return 125.0
		_:
			return 95.0


func mount_body_part(part_name: String, mesh_inst: MeshInstance3D, static_body_holder: Node3D) -> bool:
	if not PART_TO_SOCKET.has(part_name):
		static_body_holder.add_child(mesh_inst)
		return false

	var sname: String = String(PART_TO_SOCKET[part_name])
	var socket: Marker3D = sockets[sname]
	var local_holder: Node3D = Node3D.new()
	local_holder.name = "Mount_" + part_name
	local_holder.position = -socket.position
	local_holder.scale = Vector3.ONE * MODEL_SCALE
	local_holder.rotation.y = PI
	socket.add_child(local_holder)
	local_holder.add_child(mesh_inst)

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
			"cur_v": ov.duplicate(),
			"dirty": false,
		}

	var arr: Array = mounted_parts[sname]
	arr.append(mesh_inst)
	return true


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
				if _dent_part_mesh(mi as MeshInstance3D, eff_hit, push_world_dir, dent_radius_m, dent_depth_m):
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


func _dent_part_mesh(mi: MeshInstance3D, impact_world_pt: Vector3, push_world_dir: Vector3, radius_m: float, depth_m: float) -> bool:
	if not _part_mesh_backups.has(mi):
		return false
	var rec: Dictionary = _part_mesh_backups[mi]
	var orig_v: PackedVector3Array = rec["orig_v"]
	var cur_v: PackedVector3Array = rec["cur_v"]
	var orig_n: PackedVector3Array = rec["orig_n"]
	var orig_uv: PackedVector2Array = rec["orig_uv"]
	if cur_v.is_empty():
		return false

	var inv_xf: Transform3D = mi.global_transform.affine_inverse()
	var local_hit: Vector3 = inv_xf * impact_world_pt
	var local_push: Vector3 = (inv_xf.basis * push_world_dir).normalized()
	if local_push.length_squared() < 0.01:
		local_push = Vector3(0.0, 0.0, -1.0)

	var r_local: float = radius_m / MODEL_SCALE
	var r_sq: float = r_local * r_local
	var depth_local: float = depth_m / MODEL_SCALE
	var max_total_dent_local: float = 0.32 / MODEL_SCALE # Sweet-spot visible crumple without over-spiking

	var modified: bool = false
	for i in range(cur_v.size()):
		var v: Vector3 = cur_v[i]
		var d_sq: float = v.distance_squared_to(local_hit)
		if d_sq < r_sq:
			var dist: float = sqrt(d_sq)
			var u: float = clampf(1.0 - (dist / r_local), 0.0, 1.0)
			# Crisp mid-curve dent profile (stronger center fold than pure smoothstep)
			var w: float = pow(u, 1.45)
			# Mid-wavelength sheet-metal fold creases (~22cm waves: bold low-poly folds, zero durian spikes)
			var ov: Vector3 = orig_v[i]
			var fold_a: float = sin(ov.x * 26.0 + ov.z * 22.0 + ov.y * 18.0)
			var fold_b: float = cos(ov.x * 19.0 - ov.z * 25.0)
			var crease_vec: Vector3 = Vector3(fold_a * 0.18, fold_b * 0.16, fold_a * fold_b * 0.12) * (depth_local * w)
			var candidate: Vector3 = v + local_push * (depth_local * w * (1.0 + fold_a * 0.24)) + crease_vec
			var total_off: Vector3 = candidate - ov
			if total_off.length() > max_total_dent_local:
				candidate = ov + total_off.normalized() * max_total_dent_local
			cur_v[i] = candidate
			modified = true

	if not modified:
		return false

	# Recompute crisp flat-shaded geometric normals per triangle so every dent catches light!
	var out_n: PackedVector3Array = PackedVector3Array()
	out_n.resize(cur_v.size())
	var tri_count: int = cur_v.size() / 3
	var has_orig_n: bool = orig_n.size() == cur_v.size()
	for t in range(tri_count):
		var o: int = t * 3
		var v0: Vector3 = cur_v[o]
		var v1: Vector3 = cur_v[o + 1]
		var v2: Vector3 = cur_v[o + 2]
		var fn: Vector3 = (v2 - v0).cross(v1 - v0)
		fn = fn.normalized() if fn.length_squared() > 1e-10 else Vector3.UP
		if has_orig_n and fn.dot(orig_n[o]) < 0.0:
			fn = -fn
		out_n[o] = fn
		out_n[o + 1] = fn
		out_n[o + 2] = fn

	var out_mesh: ArrayMesh = ArrayMesh.new()
	var out_arrs: Array = []
	out_arrs.resize(Mesh.ARRAY_MAX)
	out_arrs[Mesh.ARRAY_VERTEX] = cur_v
	out_arrs[Mesh.ARRAY_NORMAL] = out_n
	if not orig_uv.is_empty():
		out_arrs[Mesh.ARRAY_TEX_UV] = orig_uv
	out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrs)
	mi.mesh = out_mesh
	rec["dirty"] = true
	return true


func set_socket_hidden_for_equipment(socket_name: String, hidden: bool) -> void:
	## Temporarily removes a body panel (e.g. roof shell) when a roof weapon replaces it.
	for mi in mounted_parts.get(socket_name, []):
		if mi is MeshInstance3D:
			(mi as MeshInstance3D).visible = (not hidden) and (float(socket_hp.get(socket_name, 100.0)) > 0.0)


func restore_all_sockets() -> void:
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
						var orig_v: PackedVector3Array = rec["orig_v"]
						rec["cur_v"] = orig_v.duplicate()
						var out_mesh: ArrayMesh = ArrayMesh.new()
						var out_arrs: Array = []
						out_arrs.resize(Mesh.ARRAY_MAX)
						out_arrs[Mesh.ARRAY_VERTEX] = orig_v.duplicate()
						if not (rec["orig_n"] as PackedVector3Array).is_empty():
							out_arrs[Mesh.ARRAY_NORMAL] = (rec["orig_n"] as PackedVector3Array).duplicate()
						if not (rec["orig_uv"] as PackedVector2Array).is_empty():
							out_arrs[Mesh.ARRAY_TEX_UV] = (rec["orig_uv"] as PackedVector2Array).duplicate()
						out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrs)
						m.mesh = out_mesh
						rec["dirty"] = false


func _build_sculpted_muscle_chassis() -> void:
	var frame: Node3D = Node3D.new()
	frame.name = "ChassisCoreFrame"
	add_child(frame)

	# --- 1. Full-coverage armored underbody pan, front splitter frame & rear diffuser frame ---
	# Eliminates the paper-thin look on the lower shell and reinforces front/rear overhangs
	_add_box(frame, "FloorPanCore", Vector3(1.52, 0.08, 3.36), Vector3(0.0, 0.22, 0.04), _dark_metal_mat)
	_add_box(frame, "FrontUnderTray", Vector3(1.42, 0.07, 0.56), Vector3(0.0, 0.21, -1.78), _dark_metal_mat)
	_add_box(frame, "RearDiffuserTray", Vector3(1.44, 0.08, 0.52), Vector3(0.0, 0.23, 1.80), _dark_metal_mat)
	_add_box(frame, "CenterTunnel", Vector3(0.28, 0.20, 1.72), Vector3(0.0, 0.36, 0.10), _dark_metal_mat)
	_add_box(frame, "Firewall", Vector3(1.36, 0.44, 0.07), Vector3(0.0, 0.48, -0.54), _dark_metal_mat)
	_add_box(frame, "RearBulkhead", Vector3(1.32, 0.40, 0.07), Vector3(0.0, 0.46, 0.78), _dark_metal_mat)

	# Perimeter tubular lower skid-rails (tucked cleanly inside front/rear bumpers!)
	_add_tube(frame, Vector3(-0.70, 0.22, -1.90), Vector3(0.70, 0.22, -1.90), 0.034, _steel_mat) # Front splitter bar
	_add_tube(frame, Vector3(-0.72, 0.24, 1.94), Vector3(0.72, 0.24, 1.94), 0.034, _steel_mat)   # Rear diffuser bar
	for sx in [-1.0, 1.0]:
		# Outer rocker side-skirt rail
		_add_tube(frame, Vector3(sx * 0.78, 0.22, -0.76), Vector3(sx * 0.78, 0.22, 0.88), 0.036, _steel_mat)
		# Front & rear overhang corner ties
		_add_tube(frame, Vector3(sx * 0.70, 0.22, -1.90), Vector3(sx * 0.78, 0.22, -1.62), 0.032, _steel_mat)
		_add_tube(frame, Vector3(sx * 0.72, 0.24, 1.94), Vector3(sx * 0.78, 0.24, 1.72), 0.032, _steel_mat)

		# --- 4 Tubular Wheel-Arch Hoops (frames every wheel well so arches never look paper-thin!) ---
		for z_axle in [-1.18, 1.32]:
			var arch_x: float = sx * 0.80
			var p_front_low: Vector3 = Vector3(arch_x, 0.22, z_axle - 0.44)
			var p_front_mid: Vector3 = Vector3(arch_x, 0.54, z_axle - 0.36)
			var p_top_f: Vector3 = Vector3(arch_x - sx * 0.04, 0.70, z_axle - 0.14)
			var p_top_r: Vector3 = Vector3(arch_x - sx * 0.04, 0.70, z_axle + 0.14)
			var p_rear_mid: Vector3 = Vector3(arch_x, 0.54, z_axle + 0.36)
			var p_rear_low: Vector3 = Vector3(arch_x, 0.22, z_axle + 0.44)

			_add_tube(frame, p_front_low, p_front_mid, 0.028, _steel_mat)
			_add_tube(frame, p_front_mid, p_top_f, 0.028, _steel_mat)
			_add_tube(frame, p_top_f, p_top_r, 0.030, _steel_mat)
			_add_tube(frame, p_top_r, p_rear_mid, 0.028, _steel_mat)
			_add_tube(frame, p_rear_mid, p_rear_low, 0.028, _steel_mat)
			# Inner bracing struts tying wheel-arch hoop solidly back into main frame rail
			var inner_rail_z_f: Vector3 = Vector3(sx * 0.56, 0.64, z_axle - 0.20)
			var inner_rail_z_r: Vector3 = Vector3(sx * 0.56, 0.64, z_axle + 0.20)
			_add_tube(frame, p_top_f, inner_rail_z_f, 0.024, _dark_metal_mat)
			_add_tube(frame, p_top_r, inner_rail_z_r, 0.024, _dark_metal_mat)
			_add_tube(frame, p_front_low, Vector3(sx * 0.56, 0.26, z_axle - 0.42), 0.024, _dark_metal_mat)
			_add_tube(frame, p_rear_low, Vector3(sx * 0.56, 0.26, z_axle + 0.42), 0.024, _dark_metal_mat)

	# --- 2. Sculpted muscle-car silhouette tubular cage (wide waist, tapered V-nose, sloped fastback) ---
	for sx in [-1.0, 1.0]:
		# Key sculpted silhouette control points (strictly 3-7cm inside outer shell)
		var nose_bot: Vector3 = Vector3(sx * 0.56, 0.28, -1.66)
		var nose_top: Vector3 = Vector3(sx * 0.54, 0.60, -1.62)
		var shock_f_top: Vector3 = Vector3(sx * 0.54, 0.66, -1.16)
		var cowl_bot: Vector3 = Vector3(sx * 0.66, 0.26, -0.52)
		var cowl_top: Vector3 = Vector3(sx * 0.64, 0.74, -0.52)
		var a_top: Vector3 = Vector3(sx * 0.50, 1.15, -0.02)
		var b_bot: Vector3 = Vector3(sx * 0.66, 0.26, 0.68)
		var b_mid: Vector3 = Vector3(sx * 0.65, 0.74, 0.68)
		var b_top: Vector3 = Vector3(sx * 0.50, 1.15, 0.68)
		var shock_r_top: Vector3 = Vector3(sx * 0.54, 0.72, 1.26)
		var tail_top: Vector3 = Vector3(sx * 0.58, 0.72, 1.72)
		var tail_bot: Vector3 = Vector3(sx * 0.58, 0.32, 1.72)

		# Sculpted lower sill (narrows slightly at nose & tail)
		_add_tube(frame, nose_bot, cowl_bot, 0.042, _steel_mat)
		_add_tube(frame, cowl_bot, b_bot, 0.045, _steel_mat)
		_add_tube(frame, b_bot, tail_bot, 0.042, _steel_mat)

		# Sculpted upper shoulder / fender line (gives unmistakable muscle-car profile!)
		_add_tube(frame, nose_top, shock_f_top, 0.036, _steel_mat)
		_add_tube(frame, shock_f_top, cowl_top, 0.036, _steel_mat)
		_add_tube(frame, cowl_top, b_mid, 0.034, _steel_mat) # Door beltline bar
		_add_tube(frame, b_mid, shock_r_top, 0.036, _steel_mat)
		_add_tube(frame, shock_r_top, tail_top, 0.036, _steel_mat)

		# Front nose posts & diagonal shock-tower trusses
		_add_tube(frame, nose_bot, nose_top, 0.036, _steel_mat)
		_add_tube(frame, nose_top, Vector3(sx * 0.58, 0.27, -1.16), 0.028, _steel_mat)
		_add_tube(frame, shock_f_top, nose_bot, 0.028, _steel_mat)
		_add_tube(frame, shock_f_top, cowl_bot, 0.030, _steel_mat)

		# Cabin fastback rollcage (A-pillar -> roof -> B-pillar -> fastback C-pillar to tail!)
		_add_tube(frame, cowl_bot, cowl_top, 0.038, _steel_mat)
		_add_tube(frame, cowl_top, a_top, 0.038, _steel_mat) # Sloped A-pillar
		_add_tube(frame, a_top, b_top, 0.038, _steel_mat)   # Roof side rail
		_add_tube(frame, b_bot, b_mid, 0.040, _steel_mat)   # B-pillar lower
		_add_tube(frame, b_mid, b_top, 0.040, _steel_mat)   # B-pillar upper
		_add_tube(frame, b_top, tail_top, 0.036, _steel_mat) # Iconic fastback C-pillar bar!
		_add_tube(frame, tail_top, tail_bot, 0.036, _steel_mat)
		_add_tube(frame, b_bot, shock_r_top, 0.030, _steel_mat)
		_add_tube(frame, shock_r_top, tail_bot, 0.028, _steel_mat)

		# Door side X-bars
		_add_tube(frame, cowl_top, b_bot, 0.028, _steel_mat)
		_add_tube(frame, cowl_bot, b_mid, 0.028, _steel_mat)

		# --- Wheel-to-chassis suspension arms, coilovers & brake discs (connects all 4 wheels!) ---
		for z_axle in [-1.18, 1.32]:
			var hub: Vector3 = Vector3(sx * 0.72, 0.34, z_axle)
			var inner_bot_a: Vector3 = Vector3(sx * 0.42, 0.26, z_axle - 0.16)
			var inner_bot_b: Vector3 = Vector3(sx * 0.42, 0.26, z_axle + 0.16)
			var tower_pt: Vector3 = shock_f_top if z_axle < 0.0 else shock_r_top
			# Lower A-arm wishbone
			_add_tube(frame, inner_bot_a, hub + Vector3(0.0, -0.05, 0.0), 0.024, _dark_metal_mat)
			_add_tube(frame, inner_bot_b, hub + Vector3(0.0, -0.05, 0.0), 0.024, _dark_metal_mat)
			# Upper control arm & drive half-shaft
			_add_tube(frame, Vector3(sx * 0.44, 0.44, z_axle), hub + Vector3(0.0, 0.06, 0.0), 0.020, _dark_metal_mat)
			_add_tube(frame, Vector3(sx * 0.18, 0.34, z_axle), hub, 0.026, _steel_mat)
			# Coilover shock strut (copper spring collar)
			_add_tube(frame, hub + Vector3(0.0, 0.04, 0.0), tower_pt, 0.034, _accent_copper_mat)
			# Brake rotor disc
			var disc: MeshInstance3D = MeshInstance3D.new()
			var dc: CylinderMesh = CylinderMesh.new()
			dc.top_radius = 0.19
			dc.bottom_radius = 0.19
			dc.height = 0.04
			dc.radial_segments = 12
			disc.mesh = dc
			disc.material_override = _brake_disc_mat
			disc.position = hub
			disc.rotation_degrees.z = 90.0
			frame.add_child(disc)

		# Side-exit twin exhaust pipes from V8 headers to rocker exit
		_add_tube(frame, Vector3(sx * 0.32, 0.42, -0.95), Vector3(sx * 0.62, 0.22, -0.35), 0.028, _engine_mat)
		_add_tube(frame, Vector3(sx * 0.62, 0.22, -0.35), Vector3(sx * 0.72, 0.20, 0.72), 0.032, _engine_mat)

	# --- 3. Sculpted V-shaped front nose crash bar, cross-beams & roof X-brace ---
	var nose_tip_bot: Vector3 = Vector3(0.0, 0.30, -1.72)
	var nose_tip_top: Vector3 = Vector3(0.0, 0.60, -1.68)
	_add_tube(frame, Vector3(-0.56, 0.28, -1.66), nose_tip_bot, 0.044, _steel_mat)
	_add_tube(frame, Vector3(0.56, 0.28, -1.66), nose_tip_bot, 0.044, _steel_mat)
	_add_tube(frame, Vector3(-0.54, 0.60, -1.62), nose_tip_top, 0.036, _steel_mat)
	_add_tube(frame, Vector3(0.54, 0.60, -1.62), nose_tip_top, 0.036, _steel_mat)
	# Front strut-tower brace across V8
	_add_tube(frame, Vector3(-0.54, 0.66, -1.16), Vector3(0.54, 0.66, -1.16), 0.030, _accent_copper_mat)
	# Firewall, roof & main hoop cross-bars
	_add_tube(frame, Vector3(-0.64, 0.74, -0.52), Vector3(0.64, 0.74, -0.52), 0.036, _steel_mat)
	_add_tube(frame, Vector3(-0.50, 1.15, -0.02), Vector3(0.50, 1.15, -0.02), 0.036, _steel_mat)
	_add_tube(frame, Vector3(-0.50, 1.15, 0.68), Vector3(0.50, 1.15, 0.68), 0.038, _steel_mat)
	# Roof X-brace
	_add_tube(frame, Vector3(-0.50, 1.15, -0.02), Vector3(0.50, 1.15, 0.68), 0.026, _steel_mat)
	_add_tube(frame, Vector3(0.50, 1.15, -0.02), Vector3(-0.50, 1.15, 0.68), 0.026, _steel_mat)
	# B-pillar harness bar & rear X-brace
	_add_tube(frame, Vector3(-0.65, 0.74, 0.68), Vector3(0.65, 0.74, 0.68), 0.034, _steel_mat)
	_add_tube(frame, Vector3(-0.50, 1.15, 0.68), Vector3(0.66, 0.26, 0.68), 0.026, _steel_mat)
	_add_tube(frame, Vector3(0.50, 1.15, 0.68), Vector3(-0.66, 0.26, 0.68), 0.026, _steel_mat)
	# Rear shock-tower bar & tail crash beam
	_add_tube(frame, Vector3(-0.54, 0.72, 1.26), Vector3(0.54, 0.72, 1.26), 0.030, _steel_mat)
	_add_tube(frame, Vector3(-0.58, 0.72, 1.72), Vector3(0.58, 0.72, 1.72), 0.036, _steel_mat)
	_add_tube(frame, Vector3(-0.58, 0.32, 1.72), Vector3(0.58, 0.32, 1.72), 0.044, _steel_mat)

	# --- 4. V8 Engine, intercooler piping, radiator fans, inner fender bulkheads, NOS bottles & rear muffler ---
	_add_box(frame, "EngineBlock", Vector3(0.46, 0.34, 0.70), Vector3(0.0, 0.45, -1.06), _dark_metal_mat)
	var head_l: MeshInstance3D = _add_box(frame, "CylinderHeadL", Vector3(0.22, 0.16, 0.62), Vector3(-0.23, 0.58, -1.06), _engine_mat)
	head_l.rotation_degrees.z = 28.0
	var head_r: MeshInstance3D = _add_box(frame, "CylinderHeadR", Vector3(0.22, 0.16, 0.62), Vector3(0.23, 0.58, -1.06), _engine_mat)
	head_r.rotation_degrees.z = -28.0
	_add_box(frame, "SuperchargerBlower", Vector3(0.30, 0.14, 0.56), Vector3(0.0, 0.67, -1.06), _accent_copper_mat)

	# Beefy front radiator, dual fan shrouds, charge pipes & headlight inner buckets (fills upper front nose!)
	_add_box(frame, "IntercoolerCore", Vector3(0.96, 0.34, 0.14), Vector3(0.0, 0.45, -1.60), _engine_mat)
	_add_box(frame, "RadiatorHeaderBar", Vector3(1.16, 0.08, 0.16), Vector3(0.0, 0.62, -1.62), _dark_metal_mat)
	for sx in [-1.0, 1.0]:
		# Twin cooling fan rings behind radiator
		var fan: MeshInstance3D = MeshInstance3D.new()
		var fc: CylinderMesh = CylinderMesh.new()
		fc.top_radius = 0.15
		fc.bottom_radius = 0.15
		fc.height = 0.06
		fc.radial_segments = 10
		fan.mesh = fc
		fan.material_override = _dark_metal_mat
		fan.position = Vector3(sx * 0.24, 0.46, -1.50)
		fan.rotation_degrees.x = 90.0
		frame.add_child(fan)
		# Charge-air intercooler pipes up to engine
		_add_tube(frame, Vector3(sx * 0.44, 0.45, -1.58), Vector3(sx * 0.40, 0.62, -1.36), 0.032, _engine_mat)
		_add_tube(frame, Vector3(sx * 0.40, 0.62, -1.36), Vector3(sx * 0.18, 0.66, -1.24), 0.030, _engine_mat)
		# Front headlight inner housing buckets & nose upper brace
		_add_box(frame, "HeadlightBucket_%d" % int(sx), Vector3(0.26, 0.16, 0.18), Vector3(sx * 0.48, 0.50, -1.72), _dark_metal_mat)
		_add_tube(frame, Vector3(sx * 0.54, 0.60, -1.62), Vector3(sx * 0.62, 0.46, -1.84), 0.028, _steel_mat)
		_add_tube(frame, Vector3(sx * 0.56, 0.28, -1.66), Vector3(sx * 0.62, 0.46, -1.84), 0.028, _steel_mat)
		# Inner engine-bay side walls (fills hollow gap behind front wheel arches)
		_add_box(frame, "InnerFenderWall_%d" % int(sx), Vector3(0.06, 0.34, 0.86), Vector3(sx * 0.52, 0.46, -1.06), _dark_metal_mat)
	# Upper front nose bumper bar connecting headlight buckets
	_add_tube(frame, Vector3(-0.62, 0.46, -1.84), Vector3(0.62, 0.46, -1.84), 0.036, _steel_mat)

	# Beefy rear deck: differential, fuel cell, twin NOS drift bottles, rear muffler & upper tail truss!
	_add_box(frame, "RearDiff", Vector3(0.36, 0.26, 0.32), Vector3(0.0, 0.34, 1.32), _dark_metal_mat)
	_add_box(frame, "FuelCell", Vector3(0.66, 0.28, 0.48), Vector3(0.0, 0.48, 1.24), _accent_copper_mat)
	# Twin tilted NOS bottles in rear trunk bay (iconic drift detail!)
	var nos_mat: StandardMaterial3D = StandardMaterial3D.new()
	nos_mat.albedo_color = Color("#38BDF8")
	nos_mat.roughness = 0.32
	nos_mat.metallic = 0.45
	for sx in [-1.0, 1.0]:
		var bottle: MeshInstance3D = MeshInstance3D.new()
		var bc: CylinderMesh = CylinderMesh.new()
		bc.top_radius = 0.09
		bc.bottom_radius = 0.09
		bc.height = 0.52
		bc.radial_segments = 10
		bottle.mesh = bc
		bottle.material_override = nos_mat
		bottle.position = Vector3(sx * 0.20, 0.68, 1.42)
		bottle.rotation_degrees = Vector3(62.0, 0.0, 0.0)
		frame.add_child(bottle)
		# Rear upper bumper truss & tail-box side frames
		_add_box(frame, "RearQuarterBulkhead_%d" % int(sx), Vector3(0.06, 0.34, 0.72), Vector3(sx * 0.54, 0.52, 1.42), _dark_metal_mat)
		_add_tube(frame, Vector3(sx * 0.58, 0.72, 1.72), Vector3(sx * 0.64, 0.54, 1.92), 0.030, _steel_mat)
		_add_tube(frame, Vector3(sx * 0.58, 0.32, 1.72), Vector3(sx * 0.64, 0.54, 1.92), 0.030, _steel_mat)
	# Upper rear crash bar & X-brace
	_add_tube(frame, Vector3(-0.64, 0.54, 1.92), Vector3(0.64, 0.54, 1.92), 0.038, _steel_mat)
	_add_tube(frame, Vector3(-0.58, 0.72, 1.72), Vector3(0.58, 0.32, 1.72), 0.026, _steel_mat)
	_add_tube(frame, Vector3(0.58, 0.72, 1.72), Vector3(-0.58, 0.32, 1.72), 0.026, _steel_mat)
	# Rear transverse muffler box
	_add_box(frame, "RearMuffler", Vector3(0.84, 0.18, 0.22), Vector3(0.0, 0.34, 1.76), _engine_mat)

	# --- 5. Twin bucket racing seats, dashboard & steering wheel ---
	_add_box(frame, "Dashboard", Vector3(1.18, 0.22, 0.28), Vector3(0.0, 0.64, -0.44), _dark_metal_mat)
	for sx in [-1.0, 1.0]:
		var x_seat: float = sx * 0.33
		_add_box(frame, "SeatBase_%d" % int(sx), Vector3(0.38, 0.10, 0.44), Vector3(x_seat, 0.36, 0.14), _seat_mat)
		var back: MeshInstance3D = _add_box(frame, "SeatBack_%d" % int(sx), Vector3(0.36, 0.58, 0.09), Vector3(x_seat, 0.65, 0.38), _seat_mat)
		back.rotation_degrees.x = -14.0
		# Side bolsters
		_add_box(frame, "SeatBolsterL_%d" % int(sx), Vector3(0.06, 0.36, 0.18), Vector3(x_seat - 0.18, 0.52, 0.28), _seat_mat)
		_add_box(frame, "SeatBolsterR_%d" % int(sx), Vector3(0.06, 0.36, 0.18), Vector3(x_seat + 0.18, 0.52, 0.28), _seat_mat)

	_add_tube(frame, Vector3(-0.33, 0.62, -0.44), Vector3(-0.33, 0.72, -0.16), 0.022, _steel_mat)
	var wheel_ring: MeshInstance3D = MeshInstance3D.new()
	wheel_ring.name = "SteeringWheel"
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.11
	torus.outer_radius = 0.14
	torus.rings = 12
	torus.ring_segments = 6
	wheel_ring.mesh = torus
	wheel_ring.material_override = _seat_mat
	wheel_ring.position = Vector3(-0.33, 0.72, -0.16)
	wheel_ring.rotation_degrees = Vector3(68.0, 0.0, 0.0)
	frame.add_child(wheel_ring)


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_tube(parent: Node3D, p0: Vector3, p1: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var diff: Vector3 = p1 - p0
	var length: float = diff.length()
	if length < 0.005:
		return null
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 6
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	var mid: Vector3 = (p0 + p1) * 0.5
	var dir: Vector3 = diff / length
	var ref_up: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var x_axis: Vector3 = ref_up.cross(dir).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	mi.transform = Transform3D(Basis(x_axis, dir, z_axis), mid)
	parent.add_child(mi)
	return mi
