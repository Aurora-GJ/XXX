class_name ProvingTrackBuilder
extends Node3D

## Builds a smooth ~1.62km Catmull-Rom drift circuit attached directly to the North wall
## of the Proving Ground: Entry at (0, 0, -230) heading -Z, Finish returning at (120, 0, -230) heading +Z.
## Features: launch straight, high-speed sweeper, elevated 180-deg hairpin, downhill S-bend,
## alternating red-white curbs, zero-friction guardrails, and live lap timing triggers.

signal track_run_started()
signal track_run_finished(elapsed_sec: float, best_sec: float)

const LAYER_TRACK: int = 1
const LAYER_WALL: int = 2
const LAYER_VEHICLE: int = 4 # Layer 3 (1 << 2)
const ROAD_HALF_WIDTH: float = 10.5 # 21m wide drift circuit
const CURB_WIDTH: float = 1.35
const WALL_HEIGHT: float = 2.2
const SAMPLES_PER_SEG: int = 18

var is_run_active: bool = false
var run_time_sec: float = 0.0
var best_time_sec: float = 0.0
var last_finish_sec: float = 0.0
var finish_banner_timer: float = 0.0

var _passed_midpoint: bool = false


func _ready() -> void:
	var pts: Array[Vector3] = _get_control_points()
	var samples: Array[Dictionary] = _sample_spline(pts)
	_build_road_and_curbs(samples)
	_build_guardrails(samples)
	_build_gates_and_triggers(samples)


func _process(delta: float) -> void:
	if is_run_active:
		run_time_sec += delta
	if finish_banner_timer > 0.0:
		finish_banner_timer = maxf(0.0, finish_banner_timer - delta)


func reset_timer() -> void:
	is_run_active = false
	run_time_sec = 0.0
	_passed_midpoint = false


func _get_control_points() -> Array[Vector3]:
	# Smooth non-overlapping ~1.62km loop strictly north of z = -230
	return [
		Vector3(0.0, 0.0, -175.0),     # Phantom start tangent (inside arena)
		Vector3(0.0, 0.0, -230.0),     # Entry portal (flush with North Wall)
		Vector3(0.0, 0.0, -340.0),     # Launch straight
		# Turn 1: High-speed sweeping left-north arc
		Vector3(-55.0, 2.0, -450.0),
		Vector3(-150.0, 5.5, -525.0),
		Vector3(-220.0, 8.5, -620.0),
		# Turn 2: Wide elevated 180-deg hairpin at north apex
		Vector3(-165.0, 10.0, -735.0),
		Vector3(-25.0, 9.0, -765.0),
		Vector3(105.0, 7.0, -700.0),
		# Turn 3-4: Downhill flowing S-bend chicane (seamless counter-steer!)
		Vector3(85.0, 5.0, -595.0),
		Vector3(195.0, 3.2, -520.0),
		Vector3(215.0, 1.4, -410.0),
		# Return curve & fast finish straight back into Proving Ground
		Vector3(140.0, 0.2, -320.0),
		Vector3(120.0, 0.0, -230.0),   # Finish portal (flush with North Wall)
		Vector3(120.0, 0.0, -175.0),   # Phantom end tangent (inside arena)
	]


func _sample_spline(pts: Array[Vector3]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seg_count: int = pts.size() - 3
	var total_dist: float = 0.0
	var prev_pos: Vector3 = pts[1]

	for seg in range(seg_count):
		var p0: Vector3 = pts[seg]
		var p1: Vector3 = pts[seg + 1]
		var p2: Vector3 = pts[seg + 2]
		var p3: Vector3 = pts[seg + 3]
		var steps: int = SAMPLES_PER_SEG if seg < seg_count - 1 else SAMPLES_PER_SEG + 1
		for s in range(steps):
			var t: float = float(s) / float(SAMPLES_PER_SEG)
			var pos: Vector3 = _catmull_rom(p0, p1, p2, p3, t)
			var tan_vec: Vector3 = _catmull_rom_tangent(p0, p1, p2, p3, t)
			var fwd: Vector3 = Vector3(tan_vec.x, 0.0, tan_vec.z).normalized()
			if fwd.length_squared() < 0.001:
				fwd = Vector3.FORWARD
			var right: Vector3 = fwd.cross(Vector3.UP).normalized()
			if not out.is_empty():
				total_dist += pos.distance_to(prev_pos)
			prev_pos = pos
			out.append({"pos": pos, "fwd": fwd, "right": right, "dist": total_dist})
	return out


func _build_road_and_curbs(samples: Array[Dictionary]) -> void:
	# 1. Road asphalt mesh + StaticBody3D concave collider
	var road_mesh: ArrayMesh = ArrayMesh.new()
	var st_road: SurfaceTool = SurfaceTool.new()
	st_road.begin(Mesh.PRIMITIVE_TRIANGLES)

	var st_curb: SurfaceTool = SurfaceTool.new()
	st_curb.begin(Mesh.PRIMITIVE_TRIANGLES)

	var st_dash: SurfaceTool = SurfaceTool.new()
	st_dash.begin(Mesh.PRIMITIVE_TRIANGLES)

	var road_col_verts: PackedVector3Array = PackedVector3Array()
	var full_hw: float = ROAD_HALF_WIDTH + CURB_WIDTH

	for i in range(samples.size() - 1):
		var s0: Dictionary = samples[i]
		var s1: Dictionary = samples[i + 1]
		var p0: Vector3 = s0["pos"] + Vector3(0.0, 0.02, 0.0)
		var p1: Vector3 = s1["pos"] + Vector3(0.0, 0.02, 0.0)
		var r0: Vector3 = s0["right"]
		var r1: Vector3 = s1["right"]
		var d0: float = float(s0["dist"])
		var d1: float = float(s1["dist"])

		# Main asphalt quad
		var a0: Vector3 = p0 - r0 * ROAD_HALF_WIDTH
		var a1: Vector3 = p0 + r0 * ROAD_HALF_WIDTH
		var b0: Vector3 = p1 - r1 * ROAD_HALF_WIDTH
		var b1: Vector3 = p1 + r1 * ROAD_HALF_WIDTH
		_add_quad_st(st_road, a0, a1, b1, b0, Color("#3B424D"))

		# Collider covers road + curbs seamlessly (clockwise from +Y so normal points UP)
		var ca0: Vector3 = p0 - r0 * full_hw
		var ca1: Vector3 = p0 + r0 * full_hw
		var cb0: Vector3 = p1 - r1 * full_hw
		var cb1: Vector3 = p1 + r1 * full_hw
		road_col_verts.append_array([ca0, cb1, ca1, ca0, cb0, cb1])

		# Alternating red-white racing curbs on left & right shoulders
		var curb_col: Color = Color("#E63946") if (int(floorf(d0 / 6.0)) % 2 == 0) else Color("#F8FAFC")
		var l_out0: Vector3 = p0 - r0 * full_hw + Vector3(0.0, 0.02, 0.0)
		var l_out1: Vector3 = p1 - r1 * full_hw + Vector3(0.0, 0.02, 0.0)
		_add_quad_st(st_curb, l_out0, a0 + Vector3(0.0, 0.02, 0.0), b0 + Vector3(0.0, 0.02, 0.0), l_out1, curb_col)

		var r_out0: Vector3 = p0 + r0 * full_hw + Vector3(0.0, 0.02, 0.0)
		var r_out1: Vector3 = p1 + r1 * full_hw + Vector3(0.0, 0.02, 0.0)
		_add_quad_st(st_curb, a1 + Vector3(0.0, 0.02, 0.0), r_out0, r_out1, b1 + Vector3(0.0, 0.02, 0.0), curb_col)

		# Center white dashed line
		if int(floorf(d0 / 8.0)) % 2 == 0:
			var dw: float = 0.24
			var lift: Vector3 = Vector3(0.0, 0.04, 0.0)
			_add_quad_st(st_dash, p0 - r0 * dw + lift, p0 + r0 * dw + lift, p1 + r1 * dw + lift, p1 - r1 * dw + lift, Color("#F8FAFC"))

	st_road.generate_normals()
	st_road.commit(road_mesh)
	var road_mat: StandardMaterial3D = StandardMaterial3D.new()
	road_mat.vertex_color_use_as_albedo = true
	road_mat.roughness = 0.80
	road_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var road_mi: MeshInstance3D = MeshInstance3D.new()
	road_mi.name = "TrackAsphaltMesh"
	road_mi.mesh = road_mesh
	road_mi.material_override = road_mat
	add_child(road_mi)

	var curb_mesh: ArrayMesh = ArrayMesh.new()
	st_curb.generate_normals()
	st_curb.commit(curb_mesh)
	var curb_mat: StandardMaterial3D = StandardMaterial3D.new()
	curb_mat.vertex_color_use_as_albedo = true
	curb_mat.roughness = 0.65
	curb_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var curb_mi: MeshInstance3D = MeshInstance3D.new()
	curb_mi.name = "TrackCurbsMesh"
	curb_mi.mesh = curb_mesh
	curb_mi.material_override = curb_mat
	add_child(curb_mi)

	var dash_mesh: ArrayMesh = ArrayMesh.new()
	st_dash.generate_normals()
	st_dash.commit(dash_mesh)
	var dash_mat: StandardMaterial3D = StandardMaterial3D.new()
	dash_mat.vertex_color_use_as_albedo = true
	dash_mat.roughness = 0.7
	dash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dash_mi: MeshInstance3D = MeshInstance3D.new()
	dash_mi.name = "TrackCenterDashMesh"
	dash_mi.mesh = dash_mesh
	dash_mi.material_override = dash_mat
	add_child(dash_mi)

	# Road StaticBody3D collider (backface_collision=true guarantees solid Jolt collision!)
	var road_body: StaticBody3D = StaticBody3D.new()
	road_body.name = "TrackRoadCollider"
	road_body.collision_layer = LAYER_TRACK
	road_body.collision_mask = 0
	var col: CollisionShape3D = CollisionShape3D.new()
	var concave: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(road_col_verts)
	col.shape = concave
	road_body.add_child(col)
	add_child(road_body)


func _build_guardrails(samples: Array[Dictionary]) -> void:
	var st_wall: SurfaceTool = SurfaceTool.new()
	st_wall.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wall_col_verts: PackedVector3Array = PackedVector3Array()
	var wall_off: float = ROAD_HALF_WIDTH + CURB_WIDTH + 0.15

	for side in [-1.0, 1.0]:
		for i in range(samples.size() - 1):
			var s0: Dictionary = samples[i]
			var s1: Dictionary = samples[i + 1]
			var p0: Vector3 = s0["pos"] + s0["right"] * (side * wall_off)
			var p1: Vector3 = s1["pos"] + s1["right"] * (side * wall_off)
			var b0: Vector3 = p0 + Vector3(0.0, -0.4, 0.0)
			var b1: Vector3 = p1 + Vector3(0.0, -0.4, 0.0)
			var t0: Vector3 = p0 + Vector3(0.0, WALL_HEIGHT, 0.0)
			var t1: Vector3 = p1 + Vector3(0.0, WALL_HEIGHT, 0.0)

			var d0: float = float(s0["dist"])
			var wcol: Color = Color("#CBD5E1") if (int(floorf(d0 / 12.0)) % 2 == 0) else Color("#334155")
			if side < 0.0:
				_add_quad_st(st_wall, b0, b1, t1, t0, wcol)
				wall_col_verts.append_array([b0, b1, t1, b0, t1, t0])
			else:
				_add_quad_st(st_wall, b1, b0, t0, t1, wcol)
				wall_col_verts.append_array([b1, b0, t0, b1, t0, t1])

	var wall_mesh: ArrayMesh = ArrayMesh.new()
	st_wall.generate_normals()
	st_wall.commit(wall_mesh)
	var wall_mat: StandardMaterial3D = StandardMaterial3D.new()
	wall_mat.vertex_color_use_as_albedo = true
	wall_mat.roughness = 0.52
	wall_mat.metallic = 0.25
	wall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var wall_mi: MeshInstance3D = MeshInstance3D.new()
	wall_mi.name = "TrackGuardrailsMesh"
	wall_mi.mesh = wall_mesh
	wall_mi.material_override = wall_mat
	add_child(wall_mi)

	# Zero-friction guardrail StaticBody3D for smooth wall-kiss gliding!
	var wall_body: StaticBody3D = StaticBody3D.new()
	wall_body.name = "TrackGuardrailsCollider"
	wall_body.collision_layer = LAYER_WALL
	wall_body.collision_mask = 0
	var pmat: PhysicsMaterial = PhysicsMaterial.new()
	pmat.friction = 0.01
	pmat.bounce = 0.0
	wall_body.physics_material_override = pmat
	var col: CollisionShape3D = CollisionShape3D.new()
	var concave: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(wall_col_verts)
	col.shape = concave
	wall_body.add_child(col)
	add_child(wall_body)


func _build_gates_and_triggers(samples: Array[Dictionary]) -> void:
	# Entry Arch at (0, 0, -230) - Bright Emerald Green
	_build_arch("TrackEntryArch", Vector3(0.0, 0.0, -230.0), Color("#10B981"))
	# Finish Arch at (120, 0, -230) - Bright Gold
	_build_arch("TrackFinishArch", Vector3(120.0, 0.0, -230.0), Color("#F59E0B"))

	# Entry trigger Area3D
	var entry_area: Area3D = _create_trigger("EntryTrigger", Vector3(0.0, 2.5, -238.0), Vector3(24.0, 5.0, 6.0))
	entry_area.body_entered.connect(_on_entry_triggered)

	# Midpoint checkpoint trigger (prevents reverse-cheese through Finish gate)
	var mid_sample: Dictionary = samples[samples.size() / 2]
	var mid_area: Area3D = _create_trigger("MidpointTrigger", mid_sample["pos"] + Vector3(0.0, 2.5, 0.0), Vector3(28.0, 6.0, 28.0))
	mid_area.body_entered.connect(_on_midpoint_triggered)

	# Finish return trigger Area3D
	var finish_area: Area3D = _create_trigger("FinishTrigger", Vector3(120.0, 2.5, -228.0), Vector3(24.0, 5.0, 6.0))
	finish_area.body_entered.connect(_on_finish_triggered)


func _build_arch(node_name: String, pos: Vector3, banner_col: Color) -> void:
	var root: Node3D = Node3D.new()
	root.name = node_name
	root.position = pos
	add_child(root)

	var steel: StandardMaterial3D = StandardMaterial3D.new()
	steel.albedo_color = Color("#E2E8F0")
	steel.roughness = 0.45
	steel.metallic = 0.4

	var banner: StandardMaterial3D = StandardMaterial3D.new()
	banner.albedo_color = banner_col
	banner.emission_enabled = true
	banner.emission = banner_col
	banner.emission_energy_multiplier = 1.6

	for sx in [-1.0, 1.0]:
		var p: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = Vector3(1.4, 9.5, 1.4)
		p.mesh = bm
		p.material_override = steel
		p.position = Vector3(sx * 12.6, 4.75, 0.0)
		root.add_child(p)

	var top: MeshInstance3D = MeshInstance3D.new()
	var tm: BoxMesh = BoxMesh.new()
	tm.size = Vector3(26.6, 1.6, 1.6)
	top.mesh = tm
	top.material_override = banner
	top.position = Vector3(0.0, 9.0, 0.0)
	root.add_child(top)


func _create_trigger(node_name: String, pos: Vector3, size: Vector3) -> Area3D:
	var area: Area3D = Area3D.new()
	area.name = node_name
	area.position = pos
	area.collision_layer = 0
	area.collision_mask = LAYER_VEHICLE
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	area.add_child(col)
	add_child(area)
	return area


func _on_entry_triggered(body: Node3D) -> void:
	if body is DriftCar:
		is_run_active = true
		run_time_sec = 0.0
		_passed_midpoint = false
		track_run_started.emit()


func _on_midpoint_triggered(body: Node3D) -> void:
	if body is DriftCar and is_run_active:
		_passed_midpoint = true


func _on_finish_triggered(body: Node3D) -> void:
	if body is DriftCar and is_run_active and _passed_midpoint:
		is_run_active = false
		last_finish_sec = run_time_sec
		if best_time_sec <= 0.0 or last_finish_sec < best_time_sec:
			best_time_sec = last_finish_sec
		finish_banner_timer = 5.0
		track_run_finished.emit(last_finish_sec, best_time_sec)


static func _add_quad_st(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	# Clockwise winding from +Y so face normals point upward for proper sunlit shading
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(c)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(d)
	st.set_color(col)
	st.add_vertex(c)


static func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2: float = t * t
	var t3: float = t2 * t
	return 0.5 * (
		(2.0 * p1) +
		(-p0 + p2) * t +
		(2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 +
		(-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


static func _catmull_rom_tangent(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2: float = t * t
	return 0.5 * (
		(-p0 + p2) +
		2.0 * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t +
		3.0 * (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t2
	)
