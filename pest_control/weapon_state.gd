extends RefCounted

# Per-chamber weapon state machine for the classic 4-inch .38 6-shot revolver.
# Tracks explicit EMPTY / LOADED / SPENT state for each chamber, manual open /
# eject / single-round insert / tactical swap / close reload actions, uncapped
# reserve ammo, and stress-driven slowdown and fumbles.

const Config = preload("res://pest_control/config.gd")

enum ChamberState {
	EMPTY = 0,
	LOADED = 1,
	SPENT = 2,
}

signal equipped_changed(is_equipped: bool)
signal fired(cylinder_index: int, loaded_count: int, reserve_ammo: int)
signal dry_fired(cylinder_index: int)
signal chambers_changed()
signal ammo_changed(loaded_count: int, reserve_ammo: int)
signal reload_action_started(action: StringName, duration: float, chamber_idx: int, fumbled: bool)
signal reload_action_completed(action: StringName, chamber_idx: int)
signal cylinder_open_changed(is_open: bool)

var chambers: Array[int] = []
var cylinder_index: int = 0
var reserve_ammo: int = Config.STARTING_RESERVE_AMMO
var infinite_reserve: bool = false

var is_equipped: bool = false
var cylinder_open: bool = false
var cooldown_remaining: float = 0.0

var active_action: StringName = &""
var action_remaining: float = 0.0
var action_duration: float = 0.0
var action_target_chamber: int = -1
var action_fumbled: bool = false


func _init() -> void:
	_fill_starting_chambers()


func _fill_starting_chambers() -> void:
	chambers.clear()
	for i in Config.CYLINDER_CAPACITY:
		chambers.append(ChamberState.LOADED if i < Config.STARTING_LOADED_ROUNDS else ChamberState.EMPTY)


func reset_fresh() -> void:
	var was_equipped: bool = is_equipped
	var was_open: bool = cylinder_open
	is_equipped = false
	cylinder_open = false
	cooldown_remaining = 0.0
	active_action = &""
	action_remaining = 0.0
	action_duration = 0.0
	action_target_chamber = -1
	action_fumbled = false
	cylinder_index = 0
	reserve_ammo = Config.STARTING_RESERVE_AMMO
	_fill_starting_chambers()

	if was_open:
		cylinder_open_changed.emit(false)
	if was_equipped:
		equipped_changed.emit(false)
	chambers_changed.emit()
	ammo_changed.emit(get_loaded_count(), reserve_ammo)


func apply_snapshot(snap_chambers: Array[int], snap_idx: int, snap_reserve: int) -> void:
	var was_equipped: bool = is_equipped
	var was_open: bool = cylinder_open
	is_equipped = false
	cylinder_open = false
	cooldown_remaining = 0.0
	active_action = &""
	action_remaining = 0.0
	action_duration = 0.0
	action_target_chamber = -1
	action_fumbled = false

	chambers.clear()
	for i in Config.CYLINDER_CAPACITY:
		if i < snap_chambers.size():
			chambers.append(clampi(snap_chambers[i], ChamberState.EMPTY, ChamberState.SPENT))
		else:
			chambers.append(ChamberState.EMPTY)
	cylinder_index = clampi(snap_idx, 0, Config.CYLINDER_CAPACITY - 1)
	reserve_ammo = maxi(0, snap_reserve)

	if was_open:
		cylinder_open_changed.emit(false)
	if was_equipped:
		equipped_changed.emit(false)
	chambers_changed.emit()
	ammo_changed.emit(get_loaded_count(), reserve_ammo)


func get_chambers_copy() -> Array[int]:
	var copy: Array[int] = []
	for state in chambers:
		copy.append(state)
	return copy


func get_loaded_count() -> int:
	var count: int = 0
	for state in chambers:
		if state == ChamberState.LOADED:
			count += 1
	return count


func get_spent_count() -> int:
	var count: int = 0
	for state in chambers:
		if state == ChamberState.SPENT:
			count += 1
	return count


func get_empty_count() -> int:
	var count: int = 0
	for state in chambers:
		if state == ChamberState.EMPTY:
			count += 1
	return count


func has_reserve() -> bool:
	return infinite_reserve or reserve_ammo > 0


func set_equipped(equipped: bool) -> bool:
	if is_equipped == equipped:
		return false
	is_equipped = equipped
	equipped_changed.emit(is_equipped)
	return true


func toggle_equip() -> bool:
	set_equipped(not is_equipped)
	return is_equipped


func cancel_reload_and_holster() -> void:
	var was_open: bool = cylinder_open
	active_action = &""
	action_remaining = 0.0
	action_duration = 0.0
	action_target_chamber = -1
	action_fumbled = false
	cylinder_open = false
	_auto_index_loaded_chamber()
	if was_open:
		cylinder_open_changed.emit(false)
	chambers_changed.emit()
	set_equipped(false)


func can_fire() -> bool:
	return is_equipped and not cylinder_open and active_action == &"" and cooldown_remaining <= 0.0


func try_fire() -> StringName:
	if not can_fire():
		return &"blocked"

	if get_loaded_count() == 0:
		cooldown_remaining = Config.DRY_FIRE_COOLDOWN_SEC
		cylinder_index = (cylinder_index + 1) % Config.CYLINDER_CAPACITY
		dry_fired.emit(cylinder_index)
		return &"dry_fire"

	var fire_idx: int = _find_chamber_clockwise(ChamberState.LOADED)
	if fire_idx < 0:
		return &"dry_fire"

	chambers[fire_idx] = ChamberState.SPENT
	cylinder_index = (fire_idx + 1) % Config.CYLINDER_CAPACITY
	cooldown_remaining = Config.FIRE_COOLDOWN_SEC
	chambers_changed.emit()
	ammo_changed.emit(get_loaded_count(), reserve_ammo)
	fired.emit(cylinder_index, get_loaded_count(), reserve_ammo)
	return &"fired"


func compute_stress_time_mult(stress: float) -> float:
	var clamped: float = clampf(stress, 0.0, 1.0)
	if clamped <= Config.RELOAD_STRESS_START:
		return 1.0
	var t: float = (clamped - Config.RELOAD_STRESS_START) / maxf(0.01, 1.0 - Config.RELOAD_STRESS_START)
	return lerpf(1.0, Config.RELOAD_STRESS_MAX_SLOWDOWN, t)


func _roll_fumble(stress: float) -> float:
	var clamped: float = clampf(stress, 0.0, 1.0)
	if clamped <= Config.RELOAD_STRESS_START:
		return 0.0
	var t: float = (clamped - Config.RELOAD_STRESS_START) / maxf(0.01, 1.0 - Config.RELOAD_STRESS_START)
	if randf() < t * Config.RELOAD_FUMBLE_MAX_CHANCE:
		return randf_range(Config.RELOAD_FUMBLE_EXTRA_MIN, Config.RELOAD_FUMBLE_EXTRA_MAX)
	return 0.0


func get_next_reload_focus_chamber() -> int:
	if get_empty_count() > 0 and has_reserve():
		var idx: int = _find_chamber_clockwise(ChamberState.EMPTY)
		if idx >= 0:
			return idx
	if get_spent_count() > 0:
		var idx: int = _find_chamber_clockwise(ChamberState.SPENT)
		if idx >= 0:
			return idx
	return cylinder_index


func handle_reload_press(stress: float) -> Dictionary:
	if not is_equipped or active_action != &"":
		return { "action": &"blocked" }

	var mult: float = compute_stress_time_mult(stress)

	if not cylinder_open:
		cylinder_open = true
		var focus_idx: int = get_next_reload_focus_chamber()
		var open_dur: float = Config.RELOAD_OPEN_DURATION * mult
		_start_action(&"open", open_dur, focus_idx, false)
		cylinder_open_changed.emit(true)
		return {
			"action": &"open",
			"duration": open_dur,
			"chamber_idx": focus_idx,
			"fumbled": false,
		}

	var spent_count: int = get_spent_count()
	var empty_count: int = get_empty_count()
	var loaded_count: int = get_loaded_count()

	# All 6 spent: single R press pushes out all 6 spent casings at once.
	if spent_count == Config.CYLINDER_CAPACITY:
		var eject_dur: float = Config.RELOAD_BULK_EJECT_DURATION * mult
		_start_action(&"bulk_eject", eject_dur, -1, false)
		return {
			"action": &"bulk_eject",
			"duration": eject_dur,
			"chamber_idx": -1,
			"fumbled": false,
		}

	# Prefer inserting into an EMPTY chamber when reserve ammo is available.
	if empty_count > 0 and has_reserve():
		var empty_idx: int = _find_chamber_clockwise(ChamberState.EMPTY)
		var fumble_extra: float = _roll_fumble(stress)
		var fumbled: bool = fumble_extra > 0.0
		var insert_dur: float = Config.RELOAD_INSERT_DURATION * mult + fumble_extra
		_start_action(&"insert", insert_dur, empty_idx, fumbled)
		return {
			"action": &"insert",
			"duration": insert_dur,
			"chamber_idx": empty_idx,
			"fumbled": fumbled,
		}

	# Otherwise tactically swap a single SPENT casing for a fresh round.
	if spent_count > 0 and has_reserve():
		var spent_idx: int = _find_chamber_clockwise(ChamberState.SPENT)
		var fumble_extra: float = _roll_fumble(stress)
		var fumbled: bool = fumble_extra > 0.0
		var swap_dur: float = Config.RELOAD_SWAP_DURATION * mult + fumble_extra
		_start_action(&"swap", swap_dur, spent_idx, fumbled)
		return {
			"action": &"swap",
			"duration": swap_dur,
			"chamber_idx": spent_idx,
			"fumbled": fumbled,
		}

	# Out of reserve with spent casings remaining: eject one spent casing.
	if spent_count > 0 and not has_reserve():
		var spent_idx: int = _find_chamber_clockwise(ChamberState.SPENT)
		var eject_one_dur: float = Config.RELOAD_EJECT_ONE_DURATION * mult
		_start_action(&"eject_one", eject_one_dur, spent_idx, false)
		return {
			"action": &"eject_one",
			"duration": eject_one_dur,
			"chamber_idx": spent_idx,
			"fumbled": false,
			"empty_pockets": true,
		}

	if loaded_count == Config.CYLINDER_CAPACITY:
		return { "action": &"inspect" }

	return { "action": &"no_ammo" }


func request_close(stress: float) -> Dictionary:
	if not cylinder_open or active_action == &"close":
		return { "action": &"none" }

	# Responsive close: commit nearly-finished actions; abort early ones cleanly.
	if active_action != &"":
		if action_duration > 0.0 and action_remaining <= action_duration * 0.25:
			_commit_active_action()
		active_action = &""
		action_remaining = 0.0
		action_duration = 0.0
		action_target_chamber = -1
		action_fumbled = false

	_auto_index_loaded_chamber()
	var close_dur: float = Config.RELOAD_CLOSE_DURATION * compute_stress_time_mult(stress)
	_start_action(&"close", close_dur, cylinder_index, false)
	return {
		"action": &"close",
		"duration": close_dur,
		"chamber_idx": cylinder_index,
	}


func tick(delta: float) -> void:
	if cooldown_remaining > 0.0:
		cooldown_remaining = maxf(0.0, cooldown_remaining - delta)

	if active_action != &"":
		action_remaining -= delta
		if action_remaining <= 0.0:
			_finish_active_action()


func add_ammo(amount: int) -> void:
	if amount <= 0:
		return
	reserve_ammo += amount
	ammo_changed.emit(get_loaded_count(), reserve_ammo)


func _start_action(action: StringName, duration: float, chamber_idx: int, fumbled: bool) -> void:
	active_action = action
	action_duration = maxf(0.01, duration)
	action_remaining = action_duration
	action_target_chamber = chamber_idx
	action_fumbled = fumbled
	reload_action_started.emit(action, action_duration, chamber_idx, fumbled)


func _commit_active_action() -> void:
	var action: StringName = active_action
	var target: int = action_target_chamber
	var changed_chambers: bool = false
	var changed_ammo: bool = false

	match action:
		&"bulk_eject":
			for i in chambers.size():
				if chambers[i] == ChamberState.SPENT:
					chambers[i] = ChamberState.EMPTY
					changed_chambers = true
		&"insert":
			if target >= 0 and target < chambers.size() and chambers[target] == ChamberState.EMPTY and has_reserve():
				chambers[target] = ChamberState.LOADED
				if not infinite_reserve:
					reserve_ammo = maxi(0, reserve_ammo - 1)
				cylinder_index = (target + 1) % Config.CYLINDER_CAPACITY
				changed_chambers = true
				changed_ammo = true
		&"swap":
			if target >= 0 and target < chambers.size() and chambers[target] == ChamberState.SPENT and has_reserve():
				chambers[target] = ChamberState.LOADED
				if not infinite_reserve:
					reserve_ammo = maxi(0, reserve_ammo - 1)
				cylinder_index = (target + 1) % Config.CYLINDER_CAPACITY
				changed_chambers = true
				changed_ammo = true
		&"eject_one":
			if target >= 0 and target < chambers.size() and chambers[target] == ChamberState.SPENT:
				chambers[target] = ChamberState.EMPTY
				cylinder_index = (target + 1) % Config.CYLINDER_CAPACITY
				changed_chambers = true

	if changed_chambers:
		chambers_changed.emit()
	if changed_ammo:
		ammo_changed.emit(get_loaded_count(), reserve_ammo)


func _finish_active_action() -> void:
	var completed_action: StringName = active_action
	var completed_idx: int = action_target_chamber

	if completed_action == &"close":
		active_action = &""
		action_remaining = 0.0
		action_duration = 0.0
		action_target_chamber = -1
		action_fumbled = false
		cylinder_open = false
		cooldown_remaining = 0.0
		cylinder_open_changed.emit(false)
		chambers_changed.emit()
		reload_action_completed.emit(completed_action, completed_idx)
		return

	_commit_active_action()
	active_action = &""
	action_remaining = 0.0
	action_duration = 0.0
	action_target_chamber = -1
	action_fumbled = false
	reload_action_completed.emit(completed_action, completed_idx)


func _find_chamber_clockwise(target_state: int) -> int:
	for offset in Config.CYLINDER_CAPACITY:
		var idx: int = (cylinder_index + offset) % Config.CYLINDER_CAPACITY
		if chambers[idx] == target_state:
			return idx
	return -1


func _auto_index_loaded_chamber() -> void:
	var next_loaded: int = _find_chamber_clockwise(ChamberState.LOADED)
	if next_loaded >= 0:
		cylinder_index = next_loaded
