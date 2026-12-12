extends SceneTree

## Headless regression test for locked 2026-12-03 DriftController & VehicleDriftConfig.
## Run with:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path D:\GameDevelopment\Game1\DriftingIsAll --script res://tests/test_drift_controller.gd

const DT: float = 1.0 / 120.0
var _failures: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("[PASS] ", msg)
	else:
		push_error("[FAIL] " + msg)
		_failures += 1


func _init() -> void:
	print("=== Running DriftingIsAll Milestone 0 Headless Tests ===")
	_test_presets()
	_test_progressive_entry_and_release_widen()
	_test_counter_tap_no_whip()
	_test_counter_seamless_chain()
	_test_boost_additive_and_brake_cancel()
	_test_wall_kiss_flux_multiplier()

	if _failures == 0:
		print("=== ALL TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d TEST(S) FAILED ===" % _failures)
		quit(1)


func _test_presets() -> void:
	var cfg: VehicleDriftConfig = VehicleDriftConfig.create_default()
	_assert(is_equal_approx(cfg.max_forward_speed, 74.0), "Unified default max_forward_speed = 74.0")
	_assert(cfg.hold_to_drift == false, "Default hold_to_drift = false (Space toggle)")
	var cannon: GiantCannonItem = GiantCannonItem.new()
	_assert(is_equal_approx(cannon.get_stat("damage"), 85.0), "Decoupled GiantCannonItem base damage = 85.0")
	cannon.set_buff_multiplier("damage", 2.5)
	_assert(is_equal_approx(cannon.get_stat("damage"), 212.5), "VehicleItemBase buff multiplier scales stats cleanly")
	cannon.free()


func _test_progressive_entry_and_release_widen() -> void:
	var cfg: VehicleDriftConfig = VehicleDriftConfig.create_default()
	var ctrl: DriftController = DriftController.new()
	var inp: VehicleInput = VehicleInput.new()

	# Press Space (arm) + Right steer at 40 m/s
	inp.throttle = 1.0
	inp.steer = 1.0
	inp.drift_toggle_pressed = true
	ctrl.step(DT, inp, cfg, 40.0, 0.0, 4, false)
	inp.clear_edges()
	_assert(ctrl.is_drifting(), "Space + steer at 40m/s enters DRIFTING")
	_assert(absf(ctrl.signed_beta_deg) < 12.0, "Progressive entry: frame 1 slip < 12 deg (actual=%.2f)" % ctrl.signed_beta_deg)

	# Hold steer for 0.8s
	for _i in range(96):
		ctrl.step(DT, inp, cfg, 40.0, ctrl.signed_beta_deg, 4, false)
	var peak_beta: float = absf(ctrl.signed_beta_deg)
	_assert(peak_beta > 25.0, "Holding steer builds slip angle > 25 deg (actual=%.2f)" % peak_beta)

	# Release steer for 1.0s -> should relax >= 12 deg
	inp.steer = 0.0
	for _i in range(120):
		ctrl.step(DT, inp, cfg, 40.0, ctrl.signed_beta_deg, 4, false)
	var after_beta: float = absf(ctrl.signed_beta_deg)
	_assert((peak_beta - after_beta) >= 12.0, "T-RELEASE-WIDEN: releasing steer relaxes slip >= 12 deg (drop=%.2f)" % (peak_beta - after_beta))


func _test_counter_tap_no_whip() -> void:
	var cfg: VehicleDriftConfig = VehicleDriftConfig.create_default()
	var ctrl: DriftController = DriftController.new()
	var inp: VehicleInput = VehicleInput.new()

	# Build left drift to ~35 deg
	inp.throttle = 1.0
	inp.steer = -1.0
	inp.drift_toggle_pressed = true
	ctrl.step(DT, inp, cfg, 40.0, 0.0, 4, false)
	inp.clear_edges()
	for _i in range(110):
		ctrl.step(DT, inp, cfg, 40.0, ctrl.signed_beta_deg, 4, false)
	var before_beta: float = absf(ctrl.signed_beta_deg)

	# Short counter-steer right for 0.22s (26 steps)
	inp.steer = 1.0
	var whip_count: int = 0
	for _i in range(26):
		ctrl.step(DT, inp, cfg, 40.0, ctrl.signed_beta_deg, 4, false)
		if ctrl.pending_whip_snapped:
			whip_count += 1
	var after_beta: float = absf(ctrl.signed_beta_deg)
	_assert(whip_count == 0 and ctrl.drift_direction == -1 and (before_beta - after_beta) >= 6.0,
		"T-COUNTER-TRIM-NO-WHIP: trimmed %.2f deg with 0 whips" % (before_beta - after_beta))


func _test_counter_seamless_chain() -> void:
	var cfg: VehicleDriftConfig = VehicleDriftConfig.create_default()
	var ctrl: DriftController = DriftController.new()
	var inp: VehicleInput = VehicleInput.new()

	# Start left drift & build to ~30 deg
	inp.throttle = 1.0
	inp.steer = -1.0
	inp.drift_toggle_pressed = true
	ctrl.step(DT, inp, cfg, 45.0, 0.0, 4, false)
	inp.clear_edges()
	for _i in range(96):
		ctrl.step(DT, inp, cfg, 45.0, ctrl.signed_beta_deg, 4, false)

	# Counter-steer right continuously across 0 deg into right drift -> MUST NEVER drop drift!
	inp.steer = 1.0
	var dropped: bool = false
	var whipped: bool = false
	for _i in range(120):
		ctrl.step(DT, inp, cfg, 45.0, ctrl.signed_beta_deg, 4, false)
		if not ctrl.is_drifting() or ctrl.pending_drift_ended:
			dropped = true
		if ctrl.pending_whip_snapped:
			whipped = true
	_assert(not dropped and whipped and ctrl.drift_direction == 1 and ctrl.signed_beta_deg > 15.0,
		"T-COUNTER-SEAMLESS-CHAIN: left->right counter-steer never breaks drift (dir=%d, beta=%.1f)" % [ctrl.drift_direction, ctrl.signed_beta_deg])


func _test_boost_additive_and_brake_cancel() -> void:
	var cfg: VehicleDriftConfig = VehicleDriftConfig.create_default()
	var ctrl: DriftController = DriftController.new()
	var inp: VehicleInput = VehicleInput.new()

	# Drift 1.0s to reach Tier 1
	inp.throttle = 1.0
	inp.steer = 1.0
	inp.drift_toggle_pressed = true
	ctrl.step(DT, inp, cfg, 45.0, 0.0, 4, false)
	inp.clear_edges()
	for _i in range(120):
		ctrl.step(DT, inp, cfg, 45.0, ctrl.signed_beta_deg, 4, false)
	_assert(ctrl.drift_tier >= 1, "Reached Tier 1 after 1.0s drift")

	# Press Space to exit -> immediate boost fired
	inp.drift_toggle_pressed = true
	ctrl.step(DT, inp, cfg, 45.0, ctrl.signed_beta_deg, 4, false)
	inp.clear_edges()
	_assert(ctrl.pending_boost_fired and ctrl.boost_timer >= 0.79, "Space cancel immediately fires boost (timer=%.2f)" % ctrl.boost_timer)

	# Press S brake -> immediately cancels boost
	inp.throttle = 0.0
	inp.reverse = 1.0
	ctrl.step(DT, inp, cfg, 45.0, ctrl.signed_beta_deg, 4, false)
	_assert(ctrl.boost_timer == 0.0, "T-DRIFT-BRAKE-NO-SPIN: braking immediately cancels active boost")


func _test_wall_kiss_flux_multiplier() -> void:
	var cfg: VehicleDriftConfig = VehicleDriftConfig.create_default()
	var plain_ctrl: DriftController = DriftController.new()
	var wall_ctrl: DriftController = DriftController.new()
	var plain_input: VehicleInput = VehicleInput.new()
	var wall_input: VehicleInput = VehicleInput.new()
	plain_input.throttle = 1.0
	plain_input.steer = 1.0
	plain_input.drift_toggle_pressed = true
	wall_input.throttle = 1.0
	wall_input.steer = 1.0
	wall_input.drift_toggle_pressed = true
	plain_ctrl.step(DT, plain_input, cfg, 40.0, 0.0, 4, false)
	wall_ctrl.step(DT, wall_input, cfg, 40.0, 0.0, 4, false)
	plain_input.clear_edges()
	wall_input.clear_edges()
	plain_ctrl.step(DT, plain_input, cfg, 40.0, 30.0, 4, false)
	wall_ctrl.step(DT, wall_input, cfg, 40.0, 30.0, 4, true)
	var plain_flux: float = plain_ctrl.flux_energy
	var wall_flux: float = wall_ctrl.flux_energy
	_assert(wall_flux > plain_flux, "Wall-kiss state increases FLUX charge")
	_assert(is_equal_approx(wall_flux / plain_flux, cfg.wall_kiss_flux_mult), "Wall-kiss FLUX uses configured multiplier (%.2fx)" % (wall_flux / plain_flux))
