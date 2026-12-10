class_name DriftController
extends RefCounted

## Pure-logic 120Hz arcade drift state machine & curvature controller.
## Decouples path yaw demand from visual/chassis slip angle, strictly following
## docs/02_DRIFT_FEEL_AND_VEHICLE_SPEC.md (2026-12-03 locked baseline).

enum DriftState {
	GRIP,
	ARMED,
	DRIFTING,
	RECOVERING,
}

const STEER_DEADZONE: float = 0.05
const MAX_PATH_LAT_ACCEL: float = 180.0
const MAX_PATH_YAW_RATE: float = 2.4
const MAX_PATH_YAW_ACCEL: float = 8.0
const MAX_PATH_YAW_JERK: float = 180.0

var state: DriftState = DriftState.GRIP
var drift_mode_enabled: bool = false
var drift_direction: int = 0 ## -1 = drifting left (nose left), +1 = drifting right (nose right)
var is_reversing: bool = false

## Filtered steering & progressive slip state
var shaped_steer: float = 0.0
var signed_beta_deg: float = 0.0 ## Target slip angle (deg), positive = nose right relative to velocity
var drift_duration: float = 0.0
var neutral_hold_timer: float = 0.0
var counter_hold_timer: float = 0.0
var post_counter_grace_timer: float = 0.0 ## 0.45s grace after counter-steer so brief key-swap never breaks drift
var whip_cooldown_timer: float = 0.0
var end_hold_timer: float = 0.0
var arm_timer: float = 0.0
var reverse_drift_timer: float = 0.0

## Path yaw smoothing state
var path_yaw_rate: float = 0.0
var path_yaw_accel: float = 0.0
var estimated_radius_m: float = 999.0

## FLUX & Boost state
var flux_energy: float = 0.0 ## 0..100
var drift_tier: int = 0 ## 0, 1, 2, 3
var boost_timer: float = 0.0
var boost_mult: float = 1.0
var is_overdrift: bool = false
var has_released_drift_boost: bool = false
var whip_snap_count_in_drift: int = 0

## Per-step output events (consumed by vehicle / audio / vfx)
var pending_whip_impulse: float = 0.0
var pending_boost_fired: bool = false
var pending_boost_tier: int = 0
var pending_whip_snapped: bool = false
var pending_drift_started: bool = false
var pending_drift_ended: bool = false


func reset() -> void:
	state = DriftState.GRIP
	drift_mode_enabled = false
	drift_direction = 0
	is_reversing = false
	shaped_steer = 0.0
	signed_beta_deg = 0.0
	drift_duration = 0.0
	neutral_hold_timer = 0.0
	counter_hold_timer = 0.0
	post_counter_grace_timer = 0.0
	whip_cooldown_timer = 0.0
	end_hold_timer = 0.0
	arm_timer = 0.0
	reverse_drift_timer = 0.0
	path_yaw_rate = 0.0
	path_yaw_accel = 0.0
	estimated_radius_m = 999.0
	flux_energy = 0.0
	drift_tier = 0
	boost_timer = 0.0
	boost_mult = 1.0
	is_overdrift = false
	has_released_drift_boost = false
	whip_snap_count_in_drift = 0
	_clear_step_events()


func _clear_step_events() -> void:
	pending_whip_impulse = 0.0
	pending_boost_fired = false
	pending_boost_tier = 0
	pending_whip_snapped = false
	pending_drift_started = false
	pending_drift_ended = false


func step(
	dt: float,
	input: VehicleInput,
	cfg: VehicleDriftConfig,
	signed_speed_mps: float,
	actual_slip_deg: float,
	grounded_wheels: int,
	is_wall_kissing: bool
) -> void:
	_clear_step_events()

	var abs_speed: float = absf(signed_speed_mps)
	is_reversing = signed_speed_mps < -1.0
	if post_counter_grace_timer > 0.0:
		post_counter_grace_timer = maxf(0.0, post_counter_grace_timer - dt)
	if whip_cooldown_timer > 0.0:
		whip_cooldown_timer = maxf(0.0, whip_cooldown_timer - dt)

	# 1. Input filtering (15ms rise/fall, instant zero on release for crisp stop)
	var raw_steer: float = clampf(input.steer, -1.0, 1.0)
	if cfg.screen_relative_steer and is_reversing:
		raw_steer = -raw_steer

	if absf(raw_steer) < STEER_DEADZONE:
		shaped_steer = _approach(shaped_steer, 0.0, dt / maxf(cfg.steer_fall_sec, 0.001))
	else:
		shaped_steer = _approach(shaped_steer, raw_steer, dt / maxf(cfg.steer_rise_sec, 0.001))

	# 2. Brake cancels active boost immediately (prevents uncontrollable boost into next corner)
	if input.reverse > 0.1 and input.throttle < 0.1 and signed_speed_mps > 2.0 and boost_timer > 0.0:
		boost_timer = 0.0
		boost_mult = 1.0
		is_overdrift = false

	# 3. Tick active boost timer (continues ticking during drift per locked spec)
	if boost_timer > 0.0:
		boost_timer = maxf(0.0, boost_timer - dt)
		if boost_timer <= 0.0:
			boost_mult = 1.0
			is_overdrift = false

	# 4. Handle Space toggle / hold semantics
	_handle_drift_input(dt, input, cfg, abs_speed, raw_steer)

	# 5. Optional manual Shift boost
	if input.manual_boost_pressed and flux_energy >= cfg.manual_boost_cost:
		flux_energy = maxf(0.0, flux_energy - cfg.manual_boost_cost)
		_trigger_boost(cfg.manual_boost_sec, cfg.manual_boost_mult, 1, false)

	# 6. State machine update
	var min_spd: float = cfg.min_reverse_drift_speed if is_reversing else cfg.min_drift_speed
	var high_speed_t: float = clampf((abs_speed - 35.0) / 35.0, 0.0, 1.0)
	var beta_max: float = lerpf(cfg.max_slip_angle_deg, cfg.drift_max_slip_high_speed_deg, high_speed_t)

	if state == DriftState.ARMED:
		if cfg.drift_arm_timeout_sec > 0.0:
			arm_timer -= dt
			if arm_timer <= 0.0:
				drift_mode_enabled = false
				state = DriftState.GRIP
		if state == DriftState.ARMED and abs_speed >= min_spd and absf(raw_steer) > 0.1 and grounded_wheels >= 2:
			_start_drift(1 if raw_steer > 0.0 else -1, cfg)

	if state == DriftState.DRIFTING:
		_step_drifting(dt, cfg, raw_steer, abs_speed, min_spd, beta_max, actual_slip_deg, is_wall_kissing)
	elif state == DriftState.RECOVERING:
		_step_recovering(dt, cfg, actual_slip_deg)
	else:
		signed_beta_deg = _approach(signed_beta_deg, 0.0, cfg.drift_angle_return_rate * dt)
		drift_duration = 0.0
		drift_tier = 0

	# 7. Compute decoupled path yaw rate demand from R(beta)
	_update_path_yaw_demand(dt, cfg, raw_steer, abs_speed, beta_max)


func _handle_drift_input(_dt: float, input: VehicleInput, cfg: VehicleDriftConfig, _abs_speed: float, _raw_steer: float) -> void:
	if cfg.hold_to_drift:
		if input.drift_held:
			if not drift_mode_enabled:
				drift_mode_enabled = true
				if state == DriftState.GRIP or state == DriftState.RECOVERING:
					state = DriftState.ARMED
					arm_timer = cfg.drift_arm_timeout_sec
		else:
			if drift_mode_enabled:
				drift_mode_enabled = false
				if state == DriftState.DRIFTING:
					_request_drift_exit(cfg)
				elif state == DriftState.ARMED:
					state = DriftState.GRIP
		return

	# Default: Space edge toggle (hold_to_drift = false)
	if not input.drift_toggle_pressed:
		return

	if state == DriftState.DRIFTING:
		drift_mode_enabled = false
		_request_drift_exit(cfg)
	elif state == DriftState.ARMED:
		drift_mode_enabled = false
		state = DriftState.GRIP
	else:
		# GRIP or RECOVERING -> arm immediately (supports double-tap Space to chain drift after full-FLUX boost)
		drift_mode_enabled = true
		state = DriftState.ARMED
		arm_timer = cfg.drift_arm_timeout_sec


func _start_drift(dir: int, cfg: VehicleDriftConfig) -> void:
	state = DriftState.DRIFTING
	drift_direction = dir
	# Progressive entry from small initial angle (never snap to full slip on frame 1)
	signed_beta_deg = float(dir) * cfg.drift_entry_angle_deg
	drift_duration = 0.0
	neutral_hold_timer = 0.0
	counter_hold_timer = 0.0
	post_counter_grace_timer = 0.0
	whip_cooldown_timer = 0.0
	end_hold_timer = 0.0
	has_released_drift_boost = false
	whip_snap_count_in_drift = 0
	drift_tier = 0
	pending_drift_started = true


func _request_drift_exit(cfg: VehicleDriftConfig) -> void:
	# Release boost immediately on Space cancel if Tier 1+ reached (per locked spec)
	if not has_released_drift_boost and drift_tier >= 1:
		_cash_out_drift_boost(cfg)
		has_released_drift_boost = true
	state = DriftState.RECOVERING
	end_hold_timer = 0.0


func _step_drifting(
	dt: float,
	cfg: VehicleDriftConfig,
	raw_steer: float,
	abs_speed: float,
	min_spd: float,
	beta_max: float,
	actual_slip_deg: float,
	is_wall_kissing: bool
) -> void:
	if abs_speed < min_spd * 0.75:
		_request_drift_exit(cfg)
		return

	var steer_dir: float = raw_steer * float(drift_direction)
	var pressing_same: bool = steer_dir > STEER_DEADZONE
	var pressing_counter: bool = steer_dir < -STEER_DEADZONE

	if pressing_same:
		neutral_hold_timer = 0.0
		counter_hold_timer = 0.0
		var build_rate: float = minf(cfg.drift_angle_rate_base + cfg.drift_angle_rate_accel * drift_duration, cfg.drift_angle_rate_max)
		var target_cap: float = float(drift_direction) * beta_max
		signed_beta_deg = _approach(signed_beta_deg, target_cap, build_rate * absf(raw_steer) * dt)
	elif pressing_counter:
		neutral_hold_timer = 0.0
		end_hold_timer = 0.0
		counter_hold_timer += dt
		post_counter_grace_timer = 0.45 # Protect brief key-swap gaps from breaking drift
		var counter_mag: float = absf(raw_steer)
		var whip_blend: float = clampf((counter_hold_timer - cfg.drift_counter_hold_sec) / 0.14, 0.0, 1.0)
		var counter_rate: float = lerpf(cfg.drift_counter_tap_rate, cfg.drift_counter_rate, whip_blend)

		# Gentle trim zone only on very short rescue taps; never stall when crossing into opposite drift
		if absf(signed_beta_deg) <= 6.0 and counter_hold_timer < cfg.drift_counter_hold_sec:
			counter_rate = minf(counter_rate, cfg.drift_counter_tap_rate * 0.7)

		var opposite_target: float = -float(drift_direction) * beta_max
		signed_beta_deg = _approach(signed_beta_deg, opposite_target, counter_rate * counter_mag * dt)

		# Seamless zero-crossing flip: never drops out of DRIFTING, preserves tier & FLUX!
		if signed_beta_deg * float(drift_direction) < -0.5:
			drift_direction = -drift_direction
			counter_hold_timer = 0.0
			post_counter_grace_timer = 0.45
			if whip_cooldown_timer <= 0.0:
				whip_cooldown_timer = 0.35
				whip_snap_count_in_drift += 1
				pending_whip_impulse = cfg.whip_snap_impulse
				pending_whip_snapped = true
	else:
		# Neutral steer: brief angle hold (plus post-counter grace), then smooth relax
		counter_hold_timer = 0.0
		if post_counter_grace_timer <= 0.0:
			neutral_hold_timer += dt
			if neutral_hold_timer >= cfg.drift_angle_hold_sec:
				signed_beta_deg = _approach(signed_beta_deg, 0.0, cfg.drift_angle_relax_rate * dt)

	# Clamp target slip angle
	signed_beta_deg = clampf(signed_beta_deg, -beta_max, beta_max)

	# Charge FLUX & update Drift Tier
	drift_duration += dt
	if is_reversing:
		reverse_drift_timer += dt
	else:
		reverse_drift_timer = 0.0

	if abs_speed >= 8.0 and absf(actual_slip_deg) >= 6.0:
		var angle_factor: float = clampf(absf(actual_slip_deg) / 35.0, 0.4, 1.8)
		var speed_factor: float = clampf(abs_speed / 35.0, 0.5, 1.8)
		var wall_mult: float = cfg.wall_kiss_flux_mult if is_wall_kissing else 1.0
		var rev_mult: float = cfg.reverse_flux_mult if is_reversing else 1.0
		flux_energy = minf(100.0, flux_energy + cfg.flux_charge_rate * angle_factor * speed_factor * wall_mult * rev_mult * dt)

	if flux_energy >= 99.9 and cfg.preserve_flux_on_exit:
		drift_tier = 3
	elif drift_duration >= cfg.tier2_sec or whip_snap_count_in_drift >= 1:
		drift_tier = maxi(drift_tier, 2)
	elif drift_duration >= cfg.tier1_sec:
		drift_tier = maxi(drift_tier, 1)

	# Natural auto-end ONLY when neutral steering fully straightens out (and not in post-counter grace!)
	# When drift_mode_enabled is true via Space toggle, player stays in drift smoothly across transitions
	# until they either press Space to exit or hold neutral long enough to straighten completely.
	if not pressing_same and not pressing_counter and post_counter_grace_timer <= 0.0 and absf(signed_beta_deg) <= 1.2 and absf(actual_slip_deg) <= 3.5:
		end_hold_timer += dt
		if end_hold_timer >= cfg.drift_end_hold_sec:
			if not has_released_drift_boost and drift_tier >= 1:
				_cash_out_drift_boost(cfg)
				has_released_drift_boost = true
			_finish_drift()
	else:
		end_hold_timer = 0.0


func _step_recovering(dt: float, cfg: VehicleDriftConfig, actual_slip_deg: float) -> void:
	signed_beta_deg = _approach(signed_beta_deg, 0.0, cfg.drift_angle_return_rate * dt)
	if absf(signed_beta_deg) <= 1.2 and absf(actual_slip_deg) <= 3.5:
		end_hold_timer += dt
		if end_hold_timer >= cfg.drift_end_hold_sec:
			_finish_drift()
	else:
		end_hold_timer = 0.0


func _finish_drift() -> void:
	state = DriftState.GRIP
	drift_direction = 0
	signed_beta_deg = 0.0
	drift_duration = 0.0
	drift_tier = 0
	end_hold_timer = 0.0
	neutral_hold_timer = 0.0
	counter_hold_timer = 0.0
	pending_drift_ended = true


func _cash_out_drift_boost(cfg: VehicleDriftConfig) -> void:
	var fuel_sec: float = (flux_energy / 100.0) * cfg.overdrift_duration
	var tier: int = drift_tier
	var dur: float = fuel_sec
	var mult: float = cfg.tier1_boost_mult
	var over: bool = false

	if tier >= 3 or (flux_energy >= 99.9 and cfg.preserve_flux_on_exit):
		tier = 3
		dur = maxf(fuel_sec, cfg.overdrift_duration)
		mult = cfg.tier3_boost_mult
		over = true
	elif tier == 2:
		dur = maxf(fuel_sec, cfg.tier2_boost_sec)
		mult = cfg.tier2_boost_mult
	else:
		dur = maxf(fuel_sec, cfg.tier1_boost_sec)
		mult = cfg.tier1_boost_mult

	flux_energy = 0.0
	_trigger_boost(dur, mult, tier, over)


func _trigger_boost(add_sec: float, mult: float, tier: int, over: bool) -> void:
	# Additive boost timer: never overwrite remaining boost duration
	boost_timer += add_sec
	boost_mult = maxf(boost_mult, mult)
	if over:
		is_overdrift = true
	pending_boost_fired = true
	pending_boost_tier = tier


func _update_path_yaw_demand(dt: float, cfg: VehicleDriftConfig, raw_steer: float, abs_speed: float, beta_max: float) -> void:
	var target_yaw_rate: float = 0.0

	if state == DriftState.DRIFTING or state == DriftState.RECOVERING:
		var beta_abs: float = absf(signed_beta_deg)
		var beta_norm: float = clampf(beta_abs / maxf(cfg.drift_beta_ref_deg, 1.0), 0.0, 1.35)
		var k_min: float = 1.0 / maxf(cfg.drift_radius_max, 1.0)
		var k_max: float = 1.0 / maxf(cfg.drift_radius_min, 1.0)
		var base_k: float = lerpf(k_min, k_max, pow(clampf(beta_norm, 0.0, 1.0), cfg.drift_curve_exponent))

		# Active same-side steering immediately tightens curvature; instant zero on release
		var same_side: float = 0.0
		if absf(raw_steer) >= STEER_DEADZONE and drift_direction != 0:
			same_side = maxf(0.0, raw_steer * float(drift_direction))
		var active_k: float = same_side * (k_max * 0.25)

		var total_k: float = clampf(base_k + active_k, 0.0, k_max * 1.15)
		var beta_dir: float = signf(signed_beta_deg)
		var desired_omega: float = -beta_dir * abs_speed * total_k

		# Respect lateral accel and path yaw rate limits
		if abs_speed > 1.0:
			var lat_omega_cap: float = MAX_PATH_LAT_ACCEL / abs_speed
			desired_omega = clampf(desired_omega, -lat_omega_cap, lat_omega_cap)
		target_yaw_rate = clampf(desired_omega, -MAX_PATH_YAW_RATE, MAX_PATH_YAW_RATE)

		# Smooth with bounded yaw acceleration and jerk
		var max_acc_delta: float = MAX_PATH_YAW_JERK * dt
		var raw_acc: float = (target_yaw_rate - path_yaw_rate) / maxf(dt, 0.0001)
		raw_acc = clampf(raw_acc, -MAX_PATH_YAW_ACCEL, MAX_PATH_YAW_ACCEL)
		path_yaw_accel = _approach(path_yaw_accel, raw_acc, max_acc_delta)
		path_yaw_rate = clampf(path_yaw_rate + path_yaw_accel * dt, -MAX_PATH_YAW_RATE, MAX_PATH_YAW_RATE)
	else:
		# Grip steering: speed-adaptive lateral budget (20.5 m/s^2 low/mid -> 16.2 m/s^2 at 56+ m/s)
		var grip_lat_budget: float = lerpf(20.5, 16.2, clampf((abs_speed - 38.0) / 18.0, 0.0, 1.0))
		var steer_val: float = 0.0 if absf(raw_steer) < STEER_DEADZONE else shaped_steer
		var max_grip_omega: float = 2.35
		if abs_speed > 2.0:
			max_grip_omega = minf(max_grip_omega, grip_lat_budget / abs_speed)
		target_yaw_rate = -steer_val * max_grip_omega
		# Crisp stop-on-release damping
		var resp: float = 36.0 if absf(raw_steer) < STEER_DEADZONE else 20.0
		path_yaw_rate = _approach(path_yaw_rate, target_yaw_rate, resp * dt)
		path_yaw_accel = 0.0

	if absf(path_yaw_rate) > 0.01 and abs_speed > 1.0:
		estimated_radius_m = abs_speed / absf(path_yaw_rate)
	else:
		estimated_radius_m = 999.0


func is_drifting() -> bool:
	return state == DriftState.DRIFTING


func get_state_label() -> String:
	match state:
		DriftState.ARMED:
			return "DRIFT READY"
		DriftState.DRIFTING:
			return "REVERSE DRIFT" if is_reversing else ("OVERDRIFT" if is_overdrift else "DRIFTING")
		DriftState.RECOVERING:
			return "RECOVERING"
		_:
			return "GRIP"


static func _approach(current: float, target: float, max_delta: float) -> float:
	if current < target:
		return minf(current + max_delta, target)
	if current > target:
		return maxf(current - max_delta, target)
	return target
