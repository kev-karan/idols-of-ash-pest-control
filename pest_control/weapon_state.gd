extends RefCounted

# Weapon state machine for the classic 4-inch .38 6-shot revolver.
# In v0.1, Config.INFINITE_AMMO keeps ammo unlimited while keeping
# cylinder/reserve/reload hooks cleanly in place for future updates.

const Config = preload("res://pest_control/config.gd")

signal equipped_changed(is_equipped: bool)
signal fired(ammo_in_cylinder: int, reserve_ammo: int)
signal ammo_changed(ammo_in_cylinder: int, reserve_ammo: int)
signal reload_started()
signal reload_finished()

var is_equipped: bool = false
var cooldown_remaining: float = 0.0
var ammo_in_cylinder: int = Config.CYLINDER_CAPACITY
var reserve_ammo: int = Config.STARTING_RESERVE_AMMO
var is_reloading: bool = false

var _reload_remaining: float = 0.0


func reset() -> void:
	var was_equipped: bool = is_equipped
	is_equipped = false
	cooldown_remaining = 0.0
	is_reloading = false
	_reload_remaining = 0.0
	ammo_in_cylinder = Config.CYLINDER_CAPACITY
	reserve_ammo = Config.STARTING_RESERVE_AMMO
	if was_equipped:
		equipped_changed.emit(false)
	ammo_changed.emit(ammo_in_cylinder, reserve_ammo)


func set_equipped(equipped: bool) -> bool:
	if is_equipped == equipped:
		return false
	is_equipped = equipped
	if not is_equipped and is_reloading:
		is_reloading = false
		_reload_remaining = 0.0
	equipped_changed.emit(is_equipped)
	return true


func toggle_equip() -> bool:
	set_equipped(not is_equipped)
	return is_equipped


func can_fire() -> bool:
	if not is_equipped or is_reloading or cooldown_remaining > 0.0:
		return false
	if Config.INFINITE_AMMO:
		return true
	return ammo_in_cylinder > 0


func try_fire() -> bool:
	if not can_fire():
		return false
	cooldown_remaining = Config.FIRE_COOLDOWN_SEC
	if not Config.INFINITE_AMMO:
		ammo_in_cylinder = maxi(0, ammo_in_cylinder - 1)
		ammo_changed.emit(ammo_in_cylinder, reserve_ammo)
	fired.emit(ammo_in_cylinder, reserve_ammo)
	return true


func tick(delta: float) -> void:
	if cooldown_remaining > 0.0:
		cooldown_remaining = maxf(0.0, cooldown_remaining - delta)
	if is_reloading:
		_reload_remaining -= delta
		if _reload_remaining <= 0.0:
			_finish_reload()


func add_ammo(amount: int) -> void:
	if amount <= 0:
		return
	reserve_ammo += amount
	ammo_changed.emit(ammo_in_cylinder, reserve_ammo)


func can_reload() -> bool:
	if Config.INFINITE_AMMO or not is_equipped or is_reloading:
		return false
	return ammo_in_cylinder < Config.CYLINDER_CAPACITY and reserve_ammo > 0


func start_reload() -> bool:
	if not can_reload():
		return false
	is_reloading = true
	_reload_remaining = Config.RELOAD_DURATION_SEC
	reload_started.emit()
	return true


func _finish_reload() -> void:
	is_reloading = false
	_reload_remaining = 0.0
	var needed: int = Config.CYLINDER_CAPACITY - ammo_in_cylinder
	var loaded: int = mini(needed, reserve_ammo)
	if loaded > 0:
		ammo_in_cylinder += loaded
		reserve_ammo -= loaded
		ammo_changed.emit(ammo_in_cylinder, reserve_ammo)
	reload_finished.emit()
