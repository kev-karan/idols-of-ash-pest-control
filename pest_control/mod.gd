extends Node

# Pest Control - Autoload Entry Point & Orchestrator (v0.3)
# Duck-typed integration with Idols of Ash via override.cfg autoload injection.
# Zero static references to game-defined class_name types.

const Config = preload("res://pest_control/config.gd")
const PersistenceScript = preload("res://pest_control/persistence.gd")
const SandboxUiScript = preload("res://pest_control/sandbox_ui.gd")
const WeaponStateScript = preload("res://pest_control/weapon_state.gd")
const AimSpreadScript = preload("res://pest_control/aim_spread.gd")
const ViewmodelScript = preload("res://pest_control/revolver_viewmodel.gd")
const CentipedeManagerScript = preload("res://pest_control/centipede_manager.gd")
const AudioFeedbackScript = preload("res://pest_control/audio_feedback.gd")
const HudOverlayScript = preload("res://pest_control/hud_overlay.gd")

var persistence: RefCounted
var sandbox_ui: RefCounted
var weapon_state: RefCounted
var aim_spread: RefCounted
var centipede_manager: Node
var audio_feedback: Node
var hud_overlay: CanvasLayer

var _climber: Node = null
var _camera: Camera3D = null
var _player_camera: Node3D = null
var _viewmodel: Node3D = null
var _hooked_climber_id: int = 0

const HOOK_ACTION: StringName = &"ioa_hook"
const ZOOM_ACTION: StringName = &"ioa_zoom"

var _lmb_consumed_by_weapon: bool = false
var _hook_suppressed: bool = false
var _cached_hook_events: Array[InputEvent] = []
var _zoom_suppressed: bool = false
var _cached_zoom_events: Array[InputEvent] = []

var _kick_recover_remaining: float = 0.0
var _kick_recover_pitch_rate: float = 0.0
var _kick_recover_yaw_rate: float = 0.0

var _last_observed_healed_ms: int = -9999
var _last_observed_saved_ms: int = -9999
var _last_observed_save_mtime: int = 0
var _save_poll_accum: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "PestControl"

	persistence = PersistenceScript.new()
	sandbox_ui = SandboxUiScript.new()
	weapon_state = WeaponStateScript.new()
	weapon_state.chambers_changed.connect(_on_chambers_changed)
	aim_spread = AimSpreadScript.new()

	centipede_manager = CentipedeManagerScript.new()
	add_child(centipede_manager)

	audio_feedback = AudioFeedbackScript.new()
	add_child(audio_feedback)

	hud_overlay = HudOverlayScript.new()
	add_child(hud_overlay)

	get_tree().node_added.connect(_on_node_added)
	print("[PestControl] Loaded v0.3")

	_sync_player()
	centipede_manager.sync_centipedes()


func _exit_tree() -> void:
	_restore_hook_events()
	_restore_zoom_events()


func _on_chambers_changed() -> void:
	if is_instance_valid(_viewmodel):
		_viewmodel.sync_chambers(weapon_state.chambers, weapon_state.cylinder_index, false)


func _on_node_added(node: Node) -> void:
	if node is CharacterBody3D and "minDecelerationForDamage" in node and "PlayerCamera" in node:
		_hook_player.call_deferred(node)
	elif sandbox_ui.is_sandbox_menu_node(node):
		sandbox_ui.try_inject_into_sandbox_menu.call_deferred(node, persistence)
	elif is_instance_valid(centipede_manager):
		centipede_manager.on_node_added(node)


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if key_event.pressed and not key_event.echo:
			if key_event.physical_keycode == Config.TOGGLE_EQUIP_KEY:
				if _is_weapon_input_allowed():
					_handle_equip_toggle()
					get_viewport().set_input_as_handled()
			elif key_event.physical_keycode == Config.RELOAD_KEY:
				if weapon_state.is_equipped and _is_weapon_input_allowed():
					_handle_reload_press()
					get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if weapon_state.is_equipped and _is_weapon_input_allowed():
					_lmb_consumed_by_weapon = true
					get_viewport().set_input_as_handled()
					_handle_lmb_press()
			elif _lmb_consumed_by_weapon:
				# Only consume LMB release if we consumed its matching press,
				# preventing a stuck grapple if equipping mid-swing.
				_lmb_consumed_by_weapon = false
				get_viewport().set_input_as_handled()


func _handle_equip_toggle() -> void:
	if not weapon_state.is_equipped and _is_grapple_active():
		return

	if weapon_state.is_equipped:
		if weapon_state.cylinder_open:
			weapon_state.cancel_reload_and_holster()
			if is_instance_valid(_viewmodel):
				_viewmodel.reset_reload_pose()
				_viewmodel.set_equipped(false)
		else:
			weapon_state.set_equipped(false)
			if is_instance_valid(_viewmodel):
				_viewmodel.set_equipped(false)
		audio_feedback.play_holster()
		_sync_zoom_suppression(false)
		_sync_hook_suppression(false)
	else:
		weapon_state.set_equipped(true)
		if is_instance_valid(_viewmodel):
			_viewmodel.sync_chambers(weapon_state.chambers, weapon_state.cylinder_index, true)
			_viewmodel.set_equipped(true)
		audio_feedback.play_equip()
		_sync_hook_suppression(true)


func _handle_reload_press() -> void:
	var stress: float = aim_spread.get_smoothed_stress()
	var res: Dictionary = weapon_state.handle_reload_press(stress)
	var action: StringName = res.get("action", &"blocked")
	var dur: float = float(res.get("duration", 0.25))
	var chamber_idx: int = int(res.get("chamber_idx", -1))
	var fumbled: bool = bool(res.get("fumbled", false))

	match action:
		&"open":
			if is_instance_valid(_viewmodel):
				_viewmodel.play_open_cylinder(dur, chamber_idx)
			audio_feedback.play_cylinder_open()
			_sync_zoom_suppression(true)
		&"bulk_eject":
			if is_instance_valid(_viewmodel):
				_viewmodel.play_bulk_eject(dur)
			audio_feedback.play_bulk_eject()
		&"insert":
			if is_instance_valid(_viewmodel):
				_viewmodel.play_insert_round(dur, chamber_idx, fumbled)
			audio_feedback.play_round_insert()
			if fumbled:
				_schedule_fumble_sfx()
		&"swap":
			if is_instance_valid(_viewmodel):
				_viewmodel.play_swap_round(dur, chamber_idx, fumbled)
			audio_feedback.play_round_swap()
			if fumbled:
				_schedule_fumble_sfx()
		&"eject_one":
			if is_instance_valid(_viewmodel):
				_viewmodel.play_eject_one(dur, chamber_idx)
			audio_feedback.play_eject_one()
			if bool(res.get("empty_pockets", false)):
				audio_feedback.play_empty_pocket()
		&"no_ammo":
			audio_feedback.play_empty_pocket()


func _schedule_fumble_sfx() -> void:
	var timer: SceneTreeTimer = get_tree().create_timer(0.11)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(audio_feedback) and weapon_state != null and weapon_state.cylinder_open:
			audio_feedback.play_fumble()
	)


func _handle_lmb_press() -> void:
	if weapon_state.cylinder_open:
		var close_res: Dictionary = weapon_state.request_close(aim_spread.get_smoothed_stress())
		if close_res.get("action", &"none") == &"close":
			if is_instance_valid(_viewmodel):
				_viewmodel.play_close_cylinder(float(close_res.get("duration", Config.RELOAD_CLOSE_DURATION)), int(close_res.get("chamber_idx", 0)))
			audio_feedback.play_cylinder_close()
		return

	var fire_result: StringName = weapon_state.try_fire()
	if fire_result == &"fired":
		_perform_shot()
	elif fire_result == &"dry_fire":
		if is_instance_valid(_viewmodel):
			_viewmodel.play_dry_fire(weapon_state.cylinder_index)
		audio_feedback.play_dry_fire()


func _process(delta: float) -> void:
	_sync_player()

	var in_sandbox: bool = _is_in_sandbox_mode()
	var in_custom: bool = _is_in_custom_difficulty()
	weapon_state.infinite_reserve = persistence.get_effective_infinite_ammo(in_sandbox, in_custom)

	var input_allowed: bool = _is_weapon_input_allowed()

	if is_instance_valid(_climber) and _is_weapon_locked_by_game():
		if weapon_state.is_equipped or weapon_state.cylinder_open or (is_instance_valid(_viewmodel) and _viewmodel.visible):
			weapon_state.cancel_reload_and_holster()
			if is_instance_valid(_viewmodel):
				_viewmodel.reset_reload_pose()
				_viewmodel.set_equipped(false, true)
			_lmb_consumed_by_weapon = false
		if is_instance_valid(hud_overlay):
			hud_overlay.set_reticle_visible(false)

	var vel: Vector3 = Vector3.ZERO
	var on_floor: bool = true
	var grounded: bool = true
	if is_instance_valid(_climber):
		if _climber is CharacterBody3D:
			vel = _climber.velocity
			on_floor = _climber.is_on_floor()
		grounded = _is_climber_grounded()

	if not get_tree().paused:
		weapon_state.tick(delta)
		_update_camera_kick_recovery(delta)
		if is_instance_valid(_climber) and is_instance_valid(_camera):
			aim_spread.update(delta, _read_climber_stress(), vel, grounded, _camera.fov)
			_poll_ember_pickup(in_sandbox, in_custom)
			_poll_checkpoint_save(delta)
	else:
		# Defer so we append after HUD._process() overwrites SandboxSettings.text.
		sandbox_ui.update_paused_sandbox_hud.call_deferred(_climber, persistence, in_sandbox, in_custom)

	if is_instance_valid(_viewmodel) and is_instance_valid(_climber):
		var is_zoomed: bool = false
		if not weapon_state.cylinder_open and is_instance_valid(_player_camera) and "is_zoomed_in" in _player_camera:
			is_zoomed = bool(_player_camera.get("is_zoomed_in"))
		_viewmodel.update_motion(
			delta if not get_tree().paused else 0.0,
			is_zoomed,
			vel,
			on_floor,
			aim_spread.get_smoothed_stress()
		)

	if is_instance_valid(hud_overlay):
		var dt: float = delta if not get_tree().paused else 0.0
		if not input_allowed:
			hud_overlay.set_reticle_visible(false)
		elif is_instance_valid(_camera):
			var draw_progress: float = float(_viewmodel.get_draw_progress()) if is_instance_valid(_viewmodel) else (1.0 if weapon_state.is_equipped else 0.0)
			var target_opacity: float = 0.0 if weapon_state.cylinder_open else clampf(
				(draw_progress - Config.CROSSHAIR_DRAW_FADE_START) / maxf(0.01, Config.CROSSHAIR_DRAW_FADE_END - Config.CROSSHAIR_DRAW_FADE_START),
				0.0,
				1.0
			)
			var vp_size: Vector2 = get_viewport().get_visible_rect().size
			var radius_px: float = aim_spread.compute_radius_px(_camera, vp_size)
			hud_overlay.update_reticle(
				dt,
				radius_px,
				aim_spread.get_smoothed_stress(),
				aim_spread.get_zoom_factor(),
				vp_size,
				target_opacity
			)

		hud_overlay.update_ammo_hud(
			dt,
			input_allowed and weapon_state.is_equipped,
			weapon_state.cylinder_open,
			weapon_state.chambers,
			weapon_state.cylinder_index,
			weapon_state.reserve_ammo,
			weapon_state.infinite_reserve
		)
		hud_overlay.update_pickup_cue(dt)

	_sync_hook_suppression(weapon_state.is_equipped and input_allowed)
	_sync_zoom_suppression(weapon_state.is_equipped and weapon_state.cylinder_open and input_allowed)


func _physics_process(_delta: float) -> void:
	if is_instance_valid(centipede_manager):
		centipede_manager.sync_centipedes()


func _poll_ember_pickup(in_sandbox: bool, in_custom: bool) -> void:
	var healed_ms: int = _read_hud_int("last_healed_ms", -9999)
	if healed_ms > 0 and healed_ms > _last_observed_healed_ms:
		_last_observed_healed_ms = healed_ms
		var grant: int = persistence.get_effective_ammo_per_ember(in_sandbox, in_custom)
		if grant > 0 and not weapon_state.infinite_reserve:
			weapon_state.add_ammo(grant)
			if is_instance_valid(audio_feedback):
				audio_feedback.play_ammo_pickup()
			if is_instance_valid(hud_overlay):
				hud_overlay.show_ammo_pickup(grant)


func _poll_checkpoint_save(delta: float) -> void:
	if not _is_in_normal_campaign():
		return
	if not (_climber is Node3D):
		return

	var should_save: bool = false
	var saved_ms: int = _read_hud_int("last_saved_ms", -9999)
	if saved_ms > 0 and saved_ms > _last_observed_saved_ms:
		_last_observed_saved_ms = saved_ms
		should_save = true

	_save_poll_accum += delta
	if _save_poll_accum >= 0.20 or should_save:
		_save_poll_accum = 0.0
		var current_mtime: int = persistence.get_vanilla_save_mtime()
		if current_mtime > 0 and current_mtime != _last_observed_save_mtime:
			_last_observed_save_mtime = current_mtime
			should_save = true

	if should_save:
		persistence.save_checkpoint_snapshot(
			weapon_state.get_chambers_copy(),
			weapon_state.cylinder_index,
			weapon_state.reserve_ammo,
			_climber.global_position
		)
		_last_observed_save_mtime = persistence.get_vanilla_save_mtime()


func _read_hud_int(prop_name: String, default_val: int) -> int:
	if not is_instance_valid(_climber) or not ("hud" in _climber):
		return default_val
	var hud: Variant = _climber.get("hud")
	if hud == null or not is_instance_valid(hud) or not (prop_name in hud):
		return default_val
	return int(hud.get(prop_name))


func _perform_shot() -> void:
	# Sample shot direction from the pre-shot spread cone before bloom or kick.
	var shot_dir: Vector3 = Vector3.ZERO
	if is_instance_valid(_camera):
		shot_dir = aim_spread.sample_shot_direction(_camera.global_basis, aim_spread.get_spread_rad())
	aim_spread.on_shot_fired()

	if is_instance_valid(_viewmodel):
		_viewmodel.play_fire(weapon_state.cylinder_index)
	if is_instance_valid(audio_feedback):
		audio_feedback.play_fire()

	_apply_camera_kick()

	if not is_instance_valid(_camera) or not is_instance_valid(centipede_manager):
		return

	var hit: Dictionary = centipede_manager.cast_shot(_camera, shot_dir)
	if bool(hit.get("hit", false)):
		var result: Dictionary = centipede_manager.apply_hit(hit)
		if is_instance_valid(audio_feedback):
			if bool(result.get("is_nonlethal_headshot", false)):
				audio_feedback.play_headshot_nonlethal()
			elif bool(result.get("is_headshot", false)):
				audio_feedback.play_headshot_hit()
			else:
				audio_feedback.play_body_hit()


func _apply_camera_kick() -> void:
	if not is_instance_valid(_player_camera) or not ("CameraAngles" in _player_camera):
		return
	if "LookAtOverrideNode" in _player_camera and _player_camera.get("LookAtOverrideNode") != null:
		return

	var pitch_kick: float = Config.CAMERA_KICK_PITCH_RAD
	var yaw_kick: float = randf_range(-Config.CAMERA_KICK_YAW_JITTER_RAD, Config.CAMERA_KICK_YAW_JITTER_RAD)

	var angles: Variant = _player_camera.get("CameraAngles")
	if angles is Vector3 and angles.is_finite():
		var next_angles: Vector3 = angles
		next_angles.x = clampf(next_angles.x + pitch_kick, -0.49 * PI, 0.49 * PI)
		next_angles.y += yaw_kick
		_player_camera.set("CameraAngles", next_angles)

		var recover_dur: float = maxf(0.01, Config.CAMERA_KICK_RECOVERY_DURATION)
		_kick_recover_remaining = recover_dur
		_kick_recover_pitch_rate = (pitch_kick * Config.CAMERA_KICK_RECOVERY_RATIO) / recover_dur
		_kick_recover_yaw_rate = (yaw_kick * Config.CAMERA_KICK_RECOVERY_RATIO) / recover_dur


func _update_camera_kick_recovery(delta: float) -> void:
	if _kick_recover_remaining <= 0.0:
		return
	if not is_instance_valid(_player_camera) or not ("CameraAngles" in _player_camera):
		_kick_recover_remaining = 0.0
		return
	if "LookAtOverrideNode" in _player_camera and _player_camera.get("LookAtOverrideNode") != null:
		_kick_recover_remaining = 0.0
		return

	var step: float = minf(delta, _kick_recover_remaining)
	_kick_recover_remaining -= step

	var angles: Variant = _player_camera.get("CameraAngles")
	if angles is Vector3 and angles.is_finite():
		var next_angles: Vector3 = angles
		next_angles.x = clampf(next_angles.x - _kick_recover_pitch_rate * step, -0.49 * PI, 0.49 * PI)
		next_angles.y -= _kick_recover_yaw_rate * step
		_player_camera.set("CameraAngles", next_angles)


func _sync_player() -> void:
	if is_instance_valid(_climber) and _climber.is_inside_tree():
		if not is_instance_valid(_viewmodel) and is_instance_valid(_camera):
			_attach_viewmodel()
		return

	if _hooked_climber_id != 0:
		_clear_player_state()

	var game: Node = get_node_or_null("/root/Game")
	if game != null and "climber" in game:
		var candidate: Variant = game.get("climber")
		if candidate is Node and is_instance_valid(candidate) and candidate.is_inside_tree():
			_hook_player(candidate)
			return

	var scene: Node = get_tree().current_scene
	if scene != null:
		var climber_node: Node = scene.find_child("Climber", true, false)
		if climber_node != null and "minDecelerationForDamage" in climber_node:
			_hook_player(climber_node)


func _hook_player(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return

	var instance_id: int = node.get_instance_id()
	if instance_id == _hooked_climber_id and is_instance_valid(_viewmodel):
		return

	_clear_player_state()
	_climber = node
	_hooked_climber_id = instance_id

	var in_sandbox: bool = _is_in_sandbox_mode()
	var in_custom: bool = _is_in_custom_difficulty()
	weapon_state.infinite_reserve = persistence.get_effective_infinite_ammo(in_sandbox, in_custom)

	# Restore Kiln checkpoint snapshot strictly in Normal Campaign.
	if _is_in_normal_campaign():
		var snap: Dictionary = persistence.try_load_checkpoint_snapshot()
		if not snap.is_empty():
			weapon_state.apply_snapshot(snap["chambers"], snap["cylinder_index"], snap["reserve_ammo"])
		else:
			weapon_state.reset_fresh()
	else:
		weapon_state.reset_fresh()

	_last_observed_healed_ms = _read_hud_int("last_healed_ms", -9999)
	_last_observed_saved_ms = _read_hud_int("last_saved_ms", -9999)
	_last_observed_save_mtime = persistence.get_vanilla_save_mtime()
	_save_poll_accum = 0.0

	var cam_node: Variant = node.get("Camera")
	if cam_node is Camera3D and is_instance_valid(cam_node):
		_camera = cam_node
	else:
		_camera = node.get_node_or_null("PlayerCamera/Camera") as Camera3D

	var pcam_node: Variant = node.get("PlayerCamera")
	if pcam_node is Node3D and is_instance_valid(pcam_node):
		_player_camera = pcam_node
	else:
		_player_camera = node.get_node_or_null("PlayerCamera") as Node3D

	_attach_viewmodel()


func _attach_viewmodel() -> void:
	if not is_instance_valid(_camera):
		return
	if is_instance_valid(_viewmodel):
		_viewmodel.queue_free()
	_viewmodel = ViewmodelScript.new()
	_camera.add_child(_viewmodel)
	_viewmodel.sync_chambers(weapon_state.chambers, weapon_state.cylinder_index, true)
	_viewmodel.set_equipped(weapon_state.is_equipped, true)


func _clear_player_state() -> void:
	_restore_hook_events()
	_restore_zoom_events()
	if is_instance_valid(_viewmodel):
		_viewmodel.queue_free()
	_viewmodel = null
	_climber = null
	_camera = null
	_player_camera = null
	_hooked_climber_id = 0
	_lmb_consumed_by_weapon = false
	_kick_recover_remaining = 0.0
	_last_observed_healed_ms = -9999
	_last_observed_saved_ms = -9999
	_last_observed_save_mtime = 0
	_save_poll_accum = 0.0
	weapon_state.reset_fresh()
	aim_spread.reset()
	if is_instance_valid(hud_overlay):
		hud_overlay.reset_all()


func _is_in_sandbox_mode() -> bool:
	var game: Node = get_node_or_null("/root/Game")
	if game != null and game.has_method("is_in_sandbox_mode"):
		return bool(game.call("is_in_sandbox_mode"))
	return false


func _is_in_custom_difficulty() -> bool:
	var game: Node = get_node_or_null("/root/Game")
	if game != null and game.has_method("is_in_custom_difficulty_mode"):
		return bool(game.call("is_in_custom_difficulty_mode"))
	return false


func _is_in_normal_campaign() -> bool:
	var game: Node = get_node_or_null("/root/Game")
	if game != null and game.has_method("is_in_normal_campaign"):
		return bool(game.call("is_in_normal_campaign"))
	return false


func _read_climber_stress() -> float:
	if not is_instance_valid(_climber):
		return 0.0

	var stress: float = _compute_centipede_threat()

	if "last_high_damage_taken_ms" in _climber:
		var last_dmg_ms: int = int(_climber.get("last_high_damage_taken_ms"))
		if last_dmg_ms >= 0 and Time.get_ticks_msec() < last_dmg_ms + Config.HIGH_DAMAGE_STRESS_MS:
			stress = 1.0

	if "injured_state" in _climber and bool(_climber.get("injured_state")):
		stress = maxf(stress, Config.INJURED_STRESS_FLOOR)

	if _climber.has_method("get_current_stress_level"):
		var raw: Variant = _climber.call("get_current_stress_level")
		if raw is float or raw is int:
			var value: float = float(raw)
			if is_finite(value) and value > Config.GAME_STRESS_WALK_DEADZONE:
				stress = maxf(stress, clampf(value, 0.0, 1.0))

	return clampf(stress, 0.0, 1.0)


func _compute_centipede_threat() -> float:
	if not (_climber is Node3D):
		return 0.0
	var game: Node = get_node_or_null("/root/Game")
	if game == null or not ("centipedes" in game):
		return 0.0
	var list: Variant = game.get("centipedes")
	if not (list is Array):
		return 0.0

	var climber_pos: Vector3 = _climber.global_position
	var max_threat: float = 0.0
	for centipede in list:
		if not (centipede is Node3D and is_instance_valid(centipede) and centipede.is_inside_tree()):
			continue
		if bool(centipede.get_meta(Config.META_DEAD, false)):
			continue

		var head_dist: float = centipede.global_position.distance_to(climber_pos)
		if "head_offset_node" in centipede:
			var head_node: Variant = centipede.get("head_offset_node")
			if head_node is Node3D and is_instance_valid(head_node):
				head_dist = minf(head_dist, head_node.global_position.distance_to(climber_pos))

		var head_prox: float = clampf(
			(Config.THREAT_DIST_FAR - head_dist) / maxf(0.1, Config.THREAT_DIST_FAR - Config.THREAT_DIST_NEAR),
			0.0,
			1.0
		)
		head_prox = pow(head_prox, Config.THREAT_PROX_EXPONENT)

		var body_dist: float = INF
		if "_body_sections" in centipede:
			var sections: Variant = centipede.get("_body_sections")
			if sections is Array:
				for sec in sections:
					if sec == null or not ("root" in sec):
						continue
					var sec_root: Variant = sec.get("root")
					if sec_root is Node3D and is_instance_valid(sec_root) and sec_root.visible:
						body_dist = minf(body_dist, sec_root.global_position.distance_to(climber_pos))

		var body_prox: float = 0.0
		if is_finite(body_dist):
			body_prox = clampf(
				(Config.THREAT_BODY_DIST_FAR - body_dist) / maxf(0.1, Config.THREAT_BODY_DIST_FAR - Config.THREAT_BODY_DIST_NEAR),
				0.0,
				1.0
			)
			body_prox = pow(body_prox, Config.THREAT_PROX_EXPONENT) * Config.THREAT_BODY_WEIGHT

		var prox: float = maxf(head_prox, body_prox)
		var nearest_dist: float = minf(head_dist, body_dist)

		if nearest_dist < Config.THREAT_AGGRO_MAX_DIST and "_current_state" in centipede:
			var state_obj: Variant = centipede.get("_current_state")
			if state_obj is Object:
				var script_obj: Variant = state_obj.get_script()
				if script_obj is Script:
					var state_name: String = str(script_obj.get_global_name())
					if state_name.is_empty():
						state_name = str(script_obj.resource_path)
					var aggro_weight: float = clampf(
						(Config.THREAT_AGGRO_MAX_DIST - nearest_dist) / maxf(0.1, Config.THREAT_AGGRO_MAX_DIST - Config.THREAT_DIST_NEAR),
						0.0,
						1.0
					)
					if state_name.contains("attack"):
						prox = clampf(prox + Config.THREAT_ATTACK_BONUS * aggro_weight, 0.0, 1.0)
					elif state_name.contains("hunting"):
						prox = clampf(prox + Config.THREAT_HUNTING_BONUS * aggro_weight, 0.0, 1.0)

		max_threat = maxf(max_threat, prox)

	return max_threat


func _is_climber_grounded() -> bool:
	if not is_instance_valid(_climber):
		return true
	if "last_grounded_frames_ago" in _climber:
		return int(_climber.get("last_grounded_frames_ago")) < Config.AIRBORNE_GRACE_FRAMES
	if _climber is CharacterBody3D:
		return _climber.is_on_floor()
	return true


func _is_weapon_locked_by_game() -> bool:
	var scene: Node = get_tree().current_scene
	if scene != null:
		var scene_path: String = scene.scene_file_path.to_lower()
		if scene.name == "Ending" or scene_path.contains("final_player_scene") or scene_path.contains("ending"):
			return true

	if not is_instance_valid(_climber):
		return false

	if "grapple_claw_is_enabled" in _climber and not bool(_climber.get("grapple_claw_is_enabled")):
		return true
	if "GrapplingEnabled" in _climber and not bool(_climber.get("GrapplingEnabled")):
		return true
	if "injured_state" in _climber and bool(_climber.get("injured_state")):
		return true
	if "in_ending_state" in _climber and bool(_climber.get("in_ending_state")):
		return true
	if "ending_should_trigger_next_step_on_next_collision" in _climber and bool(_climber.get("ending_should_trigger_next_step_on_next_collision")):
		return true

	return false


func _is_weapon_input_allowed() -> bool:
	if not is_instance_valid(_climber) or not _climber.is_inside_tree():
		return false
	if not is_instance_valid(_camera) or not is_instance_valid(_player_camera):
		return false
	if get_tree().paused:
		return false
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return false

	var dialogic: Node = get_node_or_null("/root/Dialogic")
	if dialogic != null and "current_timeline" in dialogic and dialogic.get("current_timeline") != null:
		return false

	var scene_loader: Node = get_node_or_null("/root/SceneLoader")
	if scene_loader != null and scene_loader.has_method("is_transitioning") and bool(scene_loader.call("is_transitioning")):
		return false

	var game: Node = get_node_or_null("/root/Game")
	if game != null:
		if "in_main_menu" in game and bool(game.get("in_main_menu")):
			return false
		if "player_waiting_for_respawn" in game and bool(game.get("player_waiting_for_respawn")):
			return false

	if _is_weapon_locked_by_game():
		return false
	if "LookAtOverrideNode" in _player_camera and _player_camera.get("LookAtOverrideNode") != null:
		return false

	return true


func _is_grapple_active() -> bool:
	if not is_instance_valid(_climber):
		return false
	if _climber.has_method("is_rope_active") and "activeClimberState" in _climber:
		var active_state: Variant = _climber.get("activeClimberState")
		if active_state != null and bool(_climber.call("is_rope_active")):
			return true
	if "Rope" in _climber:
		var rope: Variant = _climber.get("Rope")
		if rope != null and "_claw" in rope:
			var claw: Variant = rope.get("_claw")
			if claw is Node3D and is_instance_valid(claw) and claw.visible:
				return true
	return false


func _suppress_hook_events() -> void:
	if _hook_suppressed or not InputMap.has_action(HOOK_ACTION):
		return
	var current_events: Array[InputEvent] = InputMap.action_get_events(HOOK_ACTION)
	var cached: Array[InputEvent] = []
	for ev in current_events:
		if ev != null:
			cached.append(ev)
	if cached.is_empty():
		return
	_cached_hook_events = cached
	InputMap.action_erase_events(HOOK_ACTION)
	_hook_suppressed = true


func _restore_hook_events() -> void:
	if not _hook_suppressed:
		return
	if InputMap.has_action(HOOK_ACTION):
		for ev in _cached_hook_events:
			if ev != null and not InputMap.action_has_event(HOOK_ACTION, ev):
				InputMap.action_add_event(HOOK_ACTION, ev)
	_cached_hook_events.clear()
	_hook_suppressed = false


func _sync_hook_suppression(should_suppress: bool) -> void:
	if should_suppress:
		_suppress_hook_events()
	else:
		_restore_hook_events()


func _suppress_zoom_events() -> void:
	if _zoom_suppressed or not InputMap.has_action(ZOOM_ACTION):
		return
	var current_events: Array[InputEvent] = InputMap.action_get_events(ZOOM_ACTION)
	var cached: Array[InputEvent] = []
	for ev in current_events:
		if ev != null:
			cached.append(ev)
	if cached.is_empty():
		return
	_cached_zoom_events = cached
	InputMap.action_erase_events(ZOOM_ACTION)
	_zoom_suppressed = true


func _restore_zoom_events() -> void:
	if not _zoom_suppressed:
		return
	if InputMap.has_action(ZOOM_ACTION):
		for ev in _cached_zoom_events:
			if ev != null and not InputMap.action_has_event(ZOOM_ACTION, ev):
				InputMap.action_add_event(ZOOM_ACTION, ev)
	_cached_zoom_events.clear()
	_zoom_suppressed = false


func _sync_zoom_suppression(should_suppress: bool) -> void:
	if should_suppress:
		_suppress_zoom_events()
	else:
		_restore_zoom_events()
