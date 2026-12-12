extends RefCounted

## Bake-time builder for scenes/items/giant_cannon.tscn (run through tools/bake_scenes.gd).
## Builds the GiantCannonItem root with its CannonRig (GiantCannonVisuals): the roof saddle mount and
## hydraulic struts, the TurretPivot / CarriageShudder / BarrelPivot / BarrelRecoilNode / BarrelBodyNode
## chain, breech, reload shell, reload gauge, beacons, MuzzlePoint effects and the aim trajectory arc.
## Materials that animate per shot are resource_local_to_scene, so every cannon instance owns a copy.

## Nodes GiantCannonVisuals looks up with %Name.
const UNIQUE_NODES: Array[String] = [
	"TurretPivot", "CarriageShudder", "BarrelPivot", "BarrelRecoilNode", "BarrelBodyNode", "BreechBlock",
	"BreechSteam", "ReloadShellVisual", "ReloadReadyPulseRing", "RecoilSpring_L", "RecoilSpring_R",
	"BoreHeatRing", "MuzzlePoint", "MuzzleFlameCone", "MuzzleSideFlame_L", "MuzzleSideFlame_R",
	"MuzzleShockDome", "MuzzleFlashLight", "MuzzleSmoke", "MuzzleSparks", "AimTrajectoryArc",
]

var _cannon: GiantCannonItem
var _rig: GiantCannonVisuals
var _turntable: Node3D
var _carriage_shudder: Node3D
var _barrel_pivot: Node3D
var _barrel_recoil_node: Node3D
var _barrel_body_node: Node3D
var _breech_block: Node3D
var _loader_shell: Node3D
var _spring_l: Node3D
var _spring_r: Node3D
var _beacon_mat: StandardMaterial3D
var _ready_ring: MeshInstance3D
var _ready_ring_mat: StandardMaterial3D
var _muzzle_point: Marker3D
var _muzzle_flash_light: OmniLight3D
var _muzzle_cone: MeshInstance3D
var _muzzle_side_l: MeshInstance3D
var _muzzle_side_r: MeshInstance3D
var _muzzle_dome: MeshInstance3D
var _muzzle_smoke: GPUParticles3D
var _muzzle_sparks: GPUParticles3D
var _breech_smoke: GPUParticles3D
var _aim_arc_mat: StandardMaterial3D
var _aim_arc_inst: MeshInstance3D
var _iron_mat: StandardMaterial3D
var _dark_iron_mat: StandardMaterial3D
var _bore_mat: StandardMaterial3D
var _steel_mat: StandardMaterial3D
var _bronze_mat: StandardMaterial3D
var _heat_mat: StandardMaterial3D
var _muzzle_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _dome_mat: StandardMaterial3D


func build() -> Node3D:
	_cannon = GiantCannonItem.new()
	_cannon.name = "GiantCannon"
	_cannon.position = Vector3(0.0, -0.14, 0.04)
	_rig = GiantCannonVisuals.new()
	_rig.name = "CannonRig"
	_cannon.add_child(_rig, true)
	_init_materials()
	_build_cannon_geometry()
	for node_name in UNIQUE_NODES:
		_rig.find_child(node_name, true, false).unique_name_in_owner = true
	return _cannon

func _init_materials() -> void:
	_iron_mat = StandardMaterial3D.new()
	_iron_mat.albedo_color = Color("#4B5360")
	_iron_mat.roughness = 0.44
	_iron_mat.metallic = 0.62

	_dark_iron_mat = StandardMaterial3D.new()
	_dark_iron_mat.albedo_color = Color("#252A33")
	_dark_iron_mat.roughness = 0.56
	_dark_iron_mat.metallic = 0.50

	_bore_mat = StandardMaterial3D.new()
	_bore_mat.albedo_color = Color("#06070A")
	_bore_mat.roughness = 1.0
	_bore_mat.metallic = 0.0

	_steel_mat = StandardMaterial3D.new()
	_steel_mat.albedo_color = Color("#8D96A4")
	_steel_mat.roughness = 0.36
	_steel_mat.metallic = 0.78

	_bronze_mat = StandardMaterial3D.new()
	_bronze_mat.albedo_color = Color("#D68638")
	_bronze_mat.roughness = 0.38
	_bronze_mat.metallic = 0.72

	_heat_mat = StandardMaterial3D.new()
	_heat_mat.resource_local_to_scene = true
	_heat_mat.albedo_color = Color("#2C1A12")
	_heat_mat.emission_enabled = true
	_heat_mat.emission = Color("#FF5900")
	_heat_mat.emission_energy_multiplier = 0.4
	_heat_mat.roughness = 0.5

	_muzzle_mat = StandardMaterial3D.new()
	_muzzle_mat.albedo_color = Color(1.0, 0.92, 0.45, 0.96)
	_muzzle_mat.emission_enabled = true
	_muzzle_mat.emission = Color("#FFAE00")
	_muzzle_mat.emission_energy_multiplier = 14.0
	_muzzle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_muzzle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.resource_local_to_scene = true
	_ring_mat.albedo_color = Color(1.0, 0.96, 0.80, 0.94)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color("#FFE082")
	_ring_mat.emission_energy_multiplier = 9.0
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_dome_mat = StandardMaterial3D.new()
	_dome_mat.resource_local_to_scene = true
	_dome_mat.albedo_color = Color(1.0, 0.92, 0.70, 0.46)
	_dome_mat.emission_enabled = true
	_dome_mat.emission = Color("#FFCC66")
	_dome_mat.emission_energy_multiplier = 5.5
	_dome_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dome_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_dome_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.resource_local_to_scene = true
	_beacon_mat.albedo_color = Color("#3BFF8C")
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = Color("#3BFF8C")
	_beacon_mat.emission_energy_multiplier = 6.5
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ready_ring_mat = StandardMaterial3D.new()
	_ready_ring_mat.resource_local_to_scene = true
	_ready_ring_mat.albedo_color = Color(0.25, 1.0, 0.58, 0.0)
	_ready_ring_mat.emission_enabled = true
	_ready_ring_mat.emission = Color("#3BFF8C")
	_ready_ring_mat.emission_energy_multiplier = 9.0
	_ready_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ready_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED


func _build_cannon_geometry() -> void:
	# 1. Heavy integrated chassis mount: bolted roof-rail saddle frame + gusset brackets
	#    + 4 diagonal hydraulic stabilizer struts gripping A/B/C rollcage pillars!
	_add_cyl(_rig, "TurretCollarLower", 0.70, 0.78, 0.16, 8, Vector3(0.0, 0.06, 0.0), _dark_iron_mat)
	_add_box(_rig, "CrossSubframeF", Vector3(1.16, 0.12, 0.18), Vector3(0.0, 0.02, -0.31), _dark_iron_mat)
	_add_box(_rig, "CrossSubframeR", Vector3(1.16, 0.12, 0.18), Vector3(0.0, 0.02, 0.39), _dark_iron_mat)
	# Heavy side longitudinal mounting rails clamped directly onto roof rollcage bars (x = +-0.50, y = 0.01)
	for sx in [-1.0, 1.0]:
		_add_box(_rig, "RoofSaddleRail_%d" % int(sx), Vector3(0.16, 0.13, 0.88), Vector3(sx * 0.50, 0.01, 0.04), _iron_mat)
		# Bolted U-clamps & bronze anchor pins locking onto A-top & B-top roof junctions
		for z_cl in [-0.31, 0.04, 0.39]:
			_add_box(_rig, "SaddleClamp", Vector3(0.22, 0.17, 0.14), Vector3(sx * 0.50, 0.01, z_cl), _dark_iron_mat)
			_add_box(_rig, "ClampBolt", Vector3(0.25, 0.06, 0.06), Vector3(sx * 0.50, 0.01, z_cl), _bronze_mat)

		# Heavy structural cross-bracing tubes into A-pillar, B-pillar & fastback C-pillar
		_add_tube(_rig, Vector3(sx * 0.50, 0.02, -0.31), Vector3(sx * 0.64, -0.40, -0.81), 0.044, _dark_iron_mat)
		_add_tube(_rig, Vector3(sx * 0.50, 0.02, 0.39), Vector3(sx * 0.65, -0.40, 0.39), 0.048, _dark_iron_mat)
		_add_tube(_rig, Vector3(sx * 0.50, 0.02, 0.39), Vector3(sx * 0.54, -0.42, 0.97), 0.044, _dark_iron_mat)
		# Diagonal shear truss tying front saddle to B-pillar waist
		_add_tube(_rig, Vector3(sx * 0.50, 0.01, -0.26), Vector3(sx * 0.65, -0.38, 0.36), 0.032, _iron_mat)

		# 4 Heavy Diagonal Hydraulic Stabilizer Struts (upper cylinder + sliding chrome piston rod + clevis mounts!)
		# Front hydraulic stabilizer: turret collar shoulder -> A-pillar cowl waist anchor
		_add_hydraulic_strut(Vector3(sx * 0.56, 0.06, -0.18), Vector3(sx * 0.65, -0.40, -0.76))
		# Rear heavy recoil-absorbing hydraulic stabilizer: turret collar rear -> rear shock-tower / fastback frame
		_add_hydraulic_strut(Vector3(sx * 0.56, 0.06, 0.28), Vector3(sx * 0.56, -0.42, 0.98))

		# Bolted chassis anchor footplates where struts meet the rollcage waist
		_add_box(_rig, "CowlAnchorPlate", Vector3(0.18, 0.14, 0.20), Vector3(sx * 0.64, -0.40, -0.78), _dark_iron_mat)
		_add_box(_rig, "CowlAnchorPin", Vector3(0.22, 0.07, 0.07), Vector3(sx * 0.64, -0.40, -0.78), _bronze_mat)
		_add_box(_rig, "BWaistClamp", Vector3(0.18, 0.16, 0.18), Vector3(sx * 0.65, -0.40, 0.39), _dark_iron_mat)
		_add_box(_rig, "RearAnchorPlate", Vector3(0.18, 0.14, 0.22), Vector3(sx * 0.55, -0.42, 0.97), _dark_iron_mat)
		_add_box(_rig, "RearAnchorPin", Vector3(0.22, 0.07, 0.07), Vector3(sx * 0.55, -0.42, 0.97), _bronze_mat)

	# Rear cross-frame stabilizer bar tying the left & right rear shock-tower anchors together
	_add_tube(_rig, Vector3(-0.55, -0.40, 0.97), Vector3(0.55, -0.40, 0.97), 0.038, _steel_mat)

	# 2. Swivel turntable (360-deg heavy yaw) + shudder sub-node
	_turntable = Node3D.new()
	_turntable.name = "TurretPivot"
	_turntable.position = Vector3(0.0, 0.14, 0.0)
	_rig.add_child(_turntable, true)

	_carriage_shudder = Node3D.new()
	_carriage_shudder.name = "CarriageShudder"
	_turntable.add_child(_carriage_shudder, true)

	_add_cyl(_carriage_shudder, "SwivelGearRing", 0.66, 0.70, 0.14, 10, Vector3(0.0, 0.05, 0.0), _iron_mat)
	# Gear teeth studs around swivel ring
	for ti in range(10):
		var a: float = (float(ti) / 10.0) * TAU
		var tooth: MeshInstance3D = _add_box(_carriage_shudder, "SwivelTooth_%d" % ti, Vector3(0.10, 0.10, 0.14), Vector3(cos(a) * 0.69, 0.05, sin(a) * 0.69), _bronze_mat)
		tooth.rotation.y = -a

	_add_box(_carriage_shudder, "CarriageDeck", Vector3(1.38, 0.16, 1.54), Vector3(0.0, 0.18, 0.04), _dark_iron_mat)
	# Heavy front armored glacis lip & rear recoil stoppers
	_add_box(_carriage_shudder, "FrontShieldLip", Vector3(1.24, 0.22, 0.14), Vector3(0.0, 0.30, -0.68), _iron_mat)
	_add_box(_carriage_shudder, "RearBufferBlock", Vector3(1.22, 0.26, 0.18), Vector3(0.0, 0.31, 0.78), _dark_iron_mat)

	# --- Diegetic Rear Reload Gauge (5 glowing segments) + Dual Ready Beacons (visible from chase cam!) ---
	for bi in range(5):
		var bmat: StandardMaterial3D = StandardMaterial3D.new()
		bmat.albedo_color = Color("#3BFF8C")
		bmat.emission_enabled = true
		bmat.emission = Color("#3BFF8C")
		bmat.emission_energy_multiplier = 6.5
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bmat.resource_local_to_scene = true
		var bx: float = (float(bi) - 2.0) * 0.21
		_add_box(_carriage_shudder, "ReloadBar_%d" % bi, Vector3(0.16, 0.11, 0.06), Vector3(bx, 0.31, 0.87), bmat)

	# Industrial A-frame trunnion cheeks + bolted reinforcement plates
	for sx in [-1.0, 1.0]:
		var x_side: float = sx * 0.64
		_add_box(_carriage_shudder, "CheekBase_%d" % int(sx), Vector3(0.18, 0.22, 1.44), Vector3(x_side, 0.30, 0.04), _iron_mat)
		_add_tube(_carriage_shudder, Vector3(x_side, 0.34, -0.54), Vector3(x_side, 1.02, 0.06), 0.088, _iron_mat)
		_add_tube(_carriage_shudder, Vector3(x_side, 0.34, 0.66), Vector3(x_side, 1.02, 0.06), 0.088, _iron_mat)
		_add_tube(_carriage_shudder, Vector3(x_side, 0.34, 0.06), Vector3(x_side, 1.00, 0.06), 0.068, _dark_iron_mat)
		_add_box(_carriage_shudder, "TrunnionCap_%d" % int(sx), Vector3(0.24, 0.26, 0.30), Vector3(x_side, 1.02, 0.06), _dark_iron_mat)
		var hub: MeshInstance3D = _add_cyl(_carriage_shudder, "ElevHub_%d" % int(sx), 0.19, 0.19, 0.08, 8, Vector3(sx * 0.77, 1.02, 0.06), _bronze_mat)
		hub.rotation_degrees.z = 90.0
		# Rear-facing ready beacon lamp on each trunnion cheek!
		_add_box(_carriage_shudder, "BeaconHousing_%d" % int(sx), Vector3(0.14, 0.16, 0.12), Vector3(x_side, 0.54, 0.68), _dark_iron_mat)
		_add_box(_carriage_shudder, "ReadyBeacon_%d" % int(sx), Vector3(0.10, 0.12, 0.06), Vector3(x_side, 0.54, 0.75), _beacon_mat)

	# 3. Pitching barrel pivot (with rotating bronze elevation gear quadrants!)
	_barrel_pivot = Node3D.new()
	_barrel_pivot.name = "BarrelPivot"
	_barrel_pivot.position = Vector3(0.0, 1.02, 0.06)
	_carriage_shudder.add_child(_barrel_pivot, true)

	# Rotating toothed bronze elevation quadrants on both sides
	for sx in [-0.52, 0.52]:
		var qgear: MeshInstance3D = _add_cyl(_barrel_pivot, "ElevQuadrant", 0.44, 0.44, 0.06, 8, Vector3(sx, -0.18, 0.16), _bronze_mat)
		qgear.rotation_degrees.z = 90.0

	# Fixed lower hydraulic recoil cradle & twin compressible recoil coil springs!
	for sx in [-0.38, 0.38]:
		var cyl: MeshInstance3D = _add_cyl(_barrel_pivot, "HydraulicSleeve", 0.095, 0.095, 1.12, 8, Vector3(sx, -0.50, -0.08), _dark_iron_mat)
		cyl.rotation_degrees.x = 90.0
		# Rear hydraulic buffer cap
		var cap: MeshInstance3D = _add_cyl(_barrel_pivot, "HydCap", 0.12, 0.12, 0.12, 8, Vector3(sx, -0.50, 0.50), _bronze_mat)
		cap.rotation_degrees.x = 90.0

	_spring_l = _build_recoil_spring(_barrel_pivot, "RecoilSpring_L", Vector3(-0.38, -0.50, -0.64))
	_spring_r = _build_recoil_spring(_barrel_pivot, "RecoilSpring_R", Vector3(0.38, -0.50, -0.64))

	# 4. Recoil sliding assembly (slides backward 0.88m on firing!)
	_barrel_recoil_node = Node3D.new()
	_barrel_recoil_node.name = "BarrelRecoilNode"
	_barrel_pivot.add_child(_barrel_recoil_node, true)

	# Chrome hydraulic piston rods connected to the sliding barrel
	for sx in [-0.38, 0.38]:
		var rod: MeshInstance3D = _add_cyl(_barrel_recoil_node, "HydraulicRod", 0.052, 0.052, 1.15, 8, Vector3(sx, -0.50, -0.62), _steel_mat)
		rod.rotation_degrees.x = 90.0
		_add_box(_barrel_recoil_node, "RodLug", Vector3(0.14, 0.34, 0.18), Vector3(sx, -0.32, -1.08), _dark_iron_mat)

	var axle: MeshInstance3D = _add_cyl(_barrel_recoil_node, "TrunnionAxle", 0.12, 0.12, 1.50, 8, Vector3.ZERO, _dark_iron_mat)
	axle.rotation_degrees.z = 90.0

	# Barrel body sub-node (for radial chamber-pressure bulge squash/stretch!)
	_barrel_body_node = Node3D.new()
	_barrel_body_node.name = "BarrelBodyNode"
	_barrel_recoil_node.add_child(_barrel_body_node, true)

	# Massive 8-sided faceted cast-iron siege barrel!
	var seg_rear: MeshInstance3D = _add_cyl(_barrel_body_node, "BarrelRear", 0.54, 0.46, 0.82, 8, Vector3(0.0, 0.0, 0.56), _iron_mat)
	seg_rear.rotation_degrees.x = 90.0
	var seg_mid: MeshInstance3D = _add_cyl(_barrel_body_node, "BarrelMid", 0.48, 0.56, 1.12, 8, Vector3(0.0, 0.0, -0.36), _iron_mat)
	seg_mid.rotation_degrees.x = 90.0
	var seg_front: MeshInstance3D = _add_cyl(_barrel_body_node, "BarrelFront", 0.52, 0.48, 0.78, 8, Vector3(0.0, 0.0, -1.26), _iron_mat)
	seg_front.rotation_degrees.x = 90.0

	# 3 heavy forged reinforcement bands with 8 bolt rivets around each!
	for z_ring in [0.70, 0.04, -0.88]:
		var ring: MeshInstance3D = _add_cyl(_barrel_body_node, "ReinforceRing", 0.60, 0.60, 0.18, 8, Vector3(0.0, 0.0, z_ring), _dark_iron_mat)
		ring.rotation_degrees.x = 90.0
		for ri in range(8):
			var a: float = (float(ri) / 8.0) * TAU + PI / 8.0
			_add_box(_barrel_body_node, "Rivet", Vector3(0.07, 0.07, 0.07), Vector3(cos(a) * 0.59, sin(a) * 0.59, z_ring), _steel_mat)

	# Heavy flanged octagonal muzzle brake with twin side blast ports + glowing inner bore ring!
	var muzzle_collar: MeshInstance3D = _add_cyl(_barrel_body_node, "MuzzleCollar", 0.68, 0.58, 0.42, 8, Vector3(0.0, 0.0, -1.78), _dark_iron_mat)
	muzzle_collar.rotation_degrees.x = 90.0
	var muzzle_lip: MeshInstance3D = _add_cyl(_barrel_body_node, "MuzzleLip", 0.72, 0.66, 0.14, 8, Vector3(0.0, 0.0, -2.02), _steel_mat)
	muzzle_lip.rotation_degrees.x = 90.0
	# Side muzzle-brake blast slots (dark vents on left & right of muzzle collar)
	for sx in [-1.0, 1.0]:
		_add_box(_barrel_body_node, "MuzzleBrakePort_%d" % int(sx), Vector3(0.18, 0.34, 0.26), Vector3(sx * 0.58, 0.0, -1.78), _bore_mat)
	var bore_hole: MeshInstance3D = _add_cyl(_barrel_body_node, "MuzzleBore", 0.44, 0.44, 0.12, 8, Vector3(0.0, 0.0, -2.05), _bore_mat)
	bore_hole.rotation_degrees.x = 90.0
	# Incandescent inner bore heat ring (glows hot after each shot!)
	var bore_glow: MeshInstance3D = _add_cyl(_barrel_body_node, "BoreHeatRing", 0.47, 0.47, 0.06, 8, Vector3(0.0, 0.0, -2.01), _heat_mat)
	bore_glow.rotation_degrees.x = 90.0

	# Top iron sight rail + glowing side heat-vent louvers along breech
	_add_box(_barrel_body_node, "TopSightRail", Vector3(0.12, 0.16, 0.92), Vector3(0.0, 0.58, -0.32), _dark_iron_mat)
	_add_box(_barrel_body_node, "FrontSightPost", Vector3(0.08, 0.22, 0.10), Vector3(0.0, 0.64, -1.58), _bronze_mat)
	for sx in [-1.0, 1.0]:
		for vi in range(3):
			_add_box(_barrel_body_node, "HeatVent", Vector3(0.08, 0.22, 0.10), Vector3(sx * 0.53, 0.12, 0.24 + float(vi) * 0.18), _heat_mat)

	# 5. Animated rear breechblock + heavy cascabel knob (pops back on fire & vents steam!)
	_breech_block = Node3D.new()
	_breech_block.name = "BreechBlock"
	_breech_block.position = Vector3(0.0, 0.0, 1.02)
	_barrel_body_node.add_child(_breech_block, true)

	var breech_cap: MeshInstance3D = _add_cyl(_breech_block, "BreechCap", 0.32, 0.48, 0.34, 8, Vector3.ZERO, _dark_iron_mat)
	breech_cap.rotation_degrees.x = 90.0
	var breech_ring: MeshInstance3D = _add_cyl(_breech_block, "BreechHeatRing", 0.42, 0.42, 0.08, 8, Vector3(0.0, 0.0, -0.12), _heat_mat)
	breech_ring.rotation_degrees.x = 90.0
	var knob_sp: SphereMesh = SphereMesh.new()
	knob_sp.radius = 0.22
	knob_sp.height = 0.44
	knob_sp.radial_segments = 8
	knob_sp.rings = 4
	var knob: MeshInstance3D = MeshInstance3D.new()
	knob.name = "CascabelKnob"
	knob.mesh = GiantCannonVfx.make_faceted_mesh(knob_sp)
	knob.material_override = _bronze_mat
	knob.position = Vector3(0.0, 0.0, 0.28)
	_breech_block.add_child(knob, true)

	_breech_smoke = _create_breech_steam()
	_breech_smoke.name = "BreechSteam"
	_breech_block.add_child(_breech_smoke, true)

	# Visible replacement siege shell that rises & rams into the open breech during reload!
	_loader_shell = Node3D.new()
	_loader_shell.name = "ReloadShellVisual"
	_loader_shell.visible = false
	_barrel_pivot.add_child(_loader_shell, true)
	var ls_body: MeshInstance3D = _add_cyl(_loader_shell, "LoaderShellBody", 0.26, 0.28, 0.56, 8, Vector3.ZERO, _bronze_mat)
	ls_body.rotation_degrees.x = 90.0
	var ls_tip: MeshInstance3D = _add_cyl(_loader_shell, "LoaderShellTip", 0.08, 0.26, 0.26, 8, Vector3(0.0, 0.0, -0.40), _muzzle_mat)
	ls_tip.rotation_degrees.x = 90.0

	# Expanding emerald ready-pulse ring around the breech when reload completes!
	_ready_ring = MeshInstance3D.new()
	_ready_ring.name = "ReloadReadyPulseRing"
	var rtm: TorusMesh = TorusMesh.new()
	rtm.inner_radius = 0.48
	rtm.outer_radius = 0.60
	rtm.rings = 16
	rtm.ring_segments = 6
	_ready_ring.mesh = rtm
	_ready_ring.material_override = _ready_ring_mat
	_ready_ring.position = Vector3(0.0, 0.0, 1.05)
	_ready_ring.rotation_degrees.x = 90.0
	_ready_ring.visible = false
	_barrel_body_node.add_child(_ready_ring, true)

	# 6. Heavy Muzzle Blast Shockwave Cluster
	_muzzle_point = Marker3D.new()
	_muzzle_point.name = "MuzzlePoint"
	_muzzle_point.position = Vector3(0.0, 0.0, -2.14)
	_barrel_recoil_node.add_child(_muzzle_point, true)

	# Giant stylized jagged muzzle flame cone
	_muzzle_cone = MeshInstance3D.new()
	_muzzle_cone.name = "MuzzleFlameCone"
	var fcone: CylinderMesh = CylinderMesh.new()
	fcone.top_radius = 0.08
	fcone.bottom_radius = 1.25
	fcone.height = 3.8
	fcone.radial_segments = 8
	_muzzle_cone.mesh = GiantCannonVfx.make_faceted_mesh(fcone)
	_muzzle_cone.material_override = _muzzle_mat
	_muzzle_cone.position = Vector3(0.0, 0.0, -1.75)
	_muzzle_cone.rotation_degrees.x = -90.0
	_muzzle_cone.visible = false
	_muzzle_point.add_child(_muzzle_cone, true)

	# Twin side muzzle-brake flame jets (classic heavy howitzer / tank cannon look!)
	_muzzle_side_l = _create_side_blast_cone(_muzzle_point, -1.0)
	_muzzle_side_r = _create_side_blast_cone(_muzzle_point, 1.0)

	# Expanding forward translucent muzzle blast shockwave dome!
	_muzzle_dome = MeshInstance3D.new()
	_muzzle_dome.name = "MuzzleShockDome"
	var dsp: SphereMesh = SphereMesh.new()
	dsp.radius = 1.0
	dsp.height = 2.0
	dsp.radial_segments = 10
	dsp.rings = 5
	_muzzle_dome.mesh = GiantCannonVfx.make_faceted_mesh(dsp)
	_muzzle_dome.material_override = _dome_mat
	_muzzle_dome.visible = false
	_muzzle_point.add_child(_muzzle_dome, true)

	# 3 staggered forward-blasting Mach shockwave rings
	for br in [0.68, 0.54, 0.42]:
		_create_blast_ring(_muzzle_point, br)

	_muzzle_flash_light = OmniLight3D.new()
	_muzzle_flash_light.name = "MuzzleFlashLight"
	_muzzle_flash_light.light_color = Color("#FFBE44")
	_muzzle_flash_light.light_energy = 0.0
	_muzzle_flash_light.omni_range = 32.0
	_muzzle_point.add_child(_muzzle_flash_light, true)

	_muzzle_smoke = _create_muzzle_smoke()
	_muzzle_smoke.name = "MuzzleSmoke"
	_muzzle_point.add_child(_muzzle_smoke, true)

	_muzzle_sparks = GiantCannonVfx.create_spark_burst(56, 20.0, 44.0, 0.62)
	_muzzle_sparks.name = "MuzzleSparks"
	_muzzle_point.add_child(_muzzle_sparks, true)

	# 7. Real-time 3D muzzle-to-target parabolic trajectory ribbon (visible in aim mode!)
	_aim_arc_mat = StandardMaterial3D.new()
	_aim_arc_mat.vertex_color_use_as_albedo = true
	_aim_arc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aim_arc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_aim_arc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_aim_arc_inst = MeshInstance3D.new()
	_aim_arc_inst.name = "AimTrajectoryArc" # GiantCannonVisuals gives it a per-instance ImmediateMesh
	_aim_arc_inst.material_override = _aim_arc_mat
	_aim_arc_inst.top_level = true
	_aim_arc_inst.extra_cull_margin = 16384.0
	_aim_arc_inst.ignore_occlusion_culling = true
	_aim_arc_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_aim_arc_inst.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_aim_arc_inst.visible = false
	_rig.add_child(_aim_arc_inst, true)


func _build_recoil_spring(parent: Node3D, node_name: String, base_pos: Vector3) -> Node3D:
	var holder: Node3D = Node3D.new()
	holder.name = node_name
	holder.position = base_pos
	parent.add_child(holder, true)
	for ci in range(5):
		var coil: MeshInstance3D = MeshInstance3D.new()
		coil.name = "SpringCoil"
		var tm: TorusMesh = TorusMesh.new()
		tm.inner_radius = 0.075
		tm.outer_radius = 0.115
		tm.rings = 8
		tm.ring_segments = 5
		coil.mesh = tm
		coil.material_override = _bronze_mat
		coil.rotation_degrees.x = 90.0
		coil.position = Vector3(0.0, 0.0, -0.08 - float(ci) * 0.11)
		holder.add_child(coil, true)
	return holder


func _create_side_blast_cone(parent: Node3D, sx: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "MuzzleSideFlame_L" if sx < 0.0 else "MuzzleSideFlame_R"
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.55
	cm.height = 2.4
	cm.radial_segments = 7
	mi.mesh = GiantCannonVfx.make_faceted_mesh(cm)
	mi.material_override = _muzzle_mat
	mi.position = Vector3(sx * 1.35, 0.0, 0.36)
	mi.rotation_degrees = Vector3(0.0, 0.0, -sx * 90.0)
	mi.visible = false
	parent.add_child(mi, true)
	return mi


func _create_blast_ring(parent: Node3D, base_r: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "MachRing"
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = base_r * 0.76
	tm.outer_radius = base_r
	tm.rings = 16
	tm.ring_segments = 6
	mi.mesh = tm
	mi.material_override = _ring_mat
	mi.rotation_degrees.x = 90.0
	mi.visible = false
	parent.add_child(mi, true)
	return mi


func _create_muzzle_smoke() -> GPUParticles3D:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.94
	p.amount = 44
	p.lifetime = 1.25
	p.emitting = false
	p.local_coords = false
	var spm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	spm.direction = Vector3(0.0, 0.18, -1.0)
	spm.spread = 48.0
	spm.initial_velocity_min = 10.0
	spm.initial_velocity_max = 28.0
	spm.damping_min = 6.0
	spm.damping_max = 10.0
	spm.gravity = Vector3(0.0, 3.2, 0.0)
	spm.scale_min = 0.75
	spm.scale_max = 1.85
	var sgrad: Gradient = Gradient.new()
	sgrad.set_color(0, Color(1.0, 0.85, 0.52, 0.88))
	sgrad.add_point(0.24, Color(0.28, 0.29, 0.32, 0.76))
	sgrad.set_color(sgrad.get_point_count() - 1, Color(0.22, 0.23, 0.26, 0.0))
	var sgrad_tex: GradientTexture1D = GradientTexture1D.new()
	sgrad_tex.gradient = sgrad
	spm.color_ramp = sgrad_tex
	p.process_material = spm
	var ssm: SphereMesh = SphereMesh.new()
	ssm.radius = 0.48
	ssm.height = 0.96
	ssm.radial_segments = 8
	ssm.rings = 4
	var ssmat: StandardMaterial3D = StandardMaterial3D.new()
	ssmat.vertex_color_use_as_albedo = true
	ssmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ssmat.roughness = 1.0
	ssm.material = ssmat
	p.draw_pass_1 = ssm
	return p


func _create_breech_steam() -> GPUParticles3D:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.85
	p.amount = 20
	p.lifetime = 0.65
	p.emitting = false
	p.local_coords = false
	var spm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	spm.direction = Vector3(0.0, 0.45, 0.85)
	spm.spread = 65.0
	spm.initial_velocity_min = 4.0
	spm.initial_velocity_max = 9.0
	spm.gravity = Vector3(0.0, 3.5, 0.0)
	spm.scale_min = 0.45
	spm.scale_max = 1.05
	var sgrad: Gradient = Gradient.new()
	sgrad.set_color(0, Color(0.95, 0.96, 1.0, 0.68))
	sgrad.set_color(1, Color(0.75, 0.78, 0.82, 0.0))
	var gt: GradientTexture1D = GradientTexture1D.new()
	gt.gradient = sgrad
	spm.color_ramp = gt
	p.process_material = spm
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.22
	sm.height = 0.44
	sm.radial_segments = 7
	sm.rings = 4
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 1.0
	sm.material = mat
	p.draw_pass_1 = sm
	return p



func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi, true)
	return mi


func _add_cyl(parent: Node3D, node_name: String, top_r: float, bot_r: float, h: float, segs: int, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = GiantCannonVfx.make_faceted_mesh(cm)
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi, true)
	return mi


func _add_hydraulic_strut(p_top: Vector3, p_bot: Vector3) -> void:
	var diff: Vector3 = p_bot - p_top
	var length: float = diff.length()
	if length < 0.05:
		return
	var holder: Node3D = Node3D.new()
	holder.name = "HydraulicMountStrut"
	var dir: Vector3 = diff / length
	var ref_up: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var x_axis: Vector3 = ref_up.cross(dir).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	holder.transform = Transform3D(Basis(x_axis, dir, z_axis), p_top)
	_rig.add_child(holder, true)

	# Upper thick dark-iron hydraulic cylinder housing
	var cyl_len: float = length * 0.56
	_add_cyl(holder, "MountHydSleeve", 0.068, 0.068, cyl_len, 8, Vector3(0.0, cyl_len * 0.5, 0.0), _dark_iron_mat)
	# Bronze gland seal collar at cylinder mouth
	_add_cyl(holder, "MountHydSeal", 0.082, 0.082, 0.08, 8, Vector3(0.0, cyl_len, 0.0), _bronze_mat)
	# Lower gleaming chrome hydraulic piston rod (slides smoothly during recoil shock!)
	var rod_len: float = length * 0.58
	var rod_base_y: float = length - rod_len * 0.5
	var rod: MeshInstance3D = _add_cyl(holder, "MountHydRod", 0.040, 0.040, rod_len, 8, Vector3(0.0, rod_base_y, 0.0), _steel_mat)


func _add_tube(parent: Node3D, p0: Vector3, p1: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var diff: Vector3 = p1 - p0
	var length: float = diff.length()
	if length < 0.005:
		return null
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Tube"
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 6
	cm.rings = 1
	mi.mesh = GiantCannonVfx.make_faceted_mesh(cm)
	mi.material_override = mat
	var mid: Vector3 = (p0 + p1) * 0.5
	var dir: Vector3 = diff / length
	var ref_up: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	var x_axis: Vector3 = ref_up.cross(dir).normalized()
	var z_axis: Vector3 = x_axis.cross(dir).normalized()
	mi.transform = Transform3D(Basis(x_axis, dir, z_axis), mid)
	parent.add_child(mi, true)
	return mi
