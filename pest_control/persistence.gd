extends RefCounted

# Persistent mod configuration & Normal Campaign Kiln checkpoint snapshots.
# Stored strictly in user://pest_control.cfg so vanilla saves and
# user://custom_balance_user_settings.tres are never touched.

const Config = preload("res://pest_control/config.gd")

const SECTION_SANDBOX := "sandbox"
const SECTION_CHECKPOINT := "checkpoint"

var sandbox_infinite_ammo: bool = false
var sandbox_ammo_per_ember: int = Config.DEFAULT_AMMO_PER_EMBER

var _config := ConfigFile.new()


func _init() -> void:
	load_config()


func load_config() -> void:
	_config = ConfigFile.new()
	var err: int = _config.load(Config.PERSISTENCE_CONFIG_PATH)
	if err != OK:
		sandbox_infinite_ammo = false
		sandbox_ammo_per_ember = Config.DEFAULT_AMMO_PER_EMBER
		return

	if _config.has_section_key(SECTION_SANDBOX, "infinite_ammo"):
		sandbox_infinite_ammo = bool(_config.get_value(SECTION_SANDBOX, "infinite_ammo", false))
	else:
		# Seamless migration from early v0.3 key name.
		sandbox_infinite_ammo = bool(_config.get_value(SECTION_SANDBOX, "infinite_reserve", false))

	var raw_ember: Variant = _config.get_value(SECTION_SANDBOX, "ammo_per_ember", Config.DEFAULT_AMMO_PER_EMBER)
	if raw_ember is int or raw_ember is float:
		sandbox_ammo_per_ember = clampi(roundi(float(raw_ember)), Config.SANDBOX_AMMO_PER_EMBER_MIN, Config.SANDBOX_AMMO_PER_EMBER_MAX)
	else:
		sandbox_ammo_per_ember = Config.DEFAULT_AMMO_PER_EMBER


func save_config() -> void:
	if _config.has_section_key(SECTION_SANDBOX, "infinite_reserve"):
		_config.erase_section_key(SECTION_SANDBOX, "infinite_reserve")
	_config.set_value(SECTION_SANDBOX, "infinite_ammo", sandbox_infinite_ammo)
	_config.set_value(SECTION_SANDBOX, "ammo_per_ember", sandbox_ammo_per_ember)
	_config.save(Config.PERSISTENCE_CONFIG_PATH)


func set_sandbox_infinite_ammo(value: bool) -> void:
	sandbox_infinite_ammo = value
	save_config()


func set_sandbox_ammo_per_ember(value: int) -> void:
	sandbox_ammo_per_ember = clampi(value, Config.SANDBOX_AMMO_PER_EMBER_MIN, Config.SANDBOX_AMMO_PER_EMBER_MAX)
	save_config()


func get_effective_infinite_ammo(in_sandbox: bool, in_custom: bool) -> bool:
	return sandbox_infinite_ammo if (in_sandbox and in_custom) else false


func get_effective_ammo_per_ember(in_sandbox: bool, in_custom: bool) -> int:
	return sandbox_ammo_per_ember if (in_sandbox and in_custom) else Config.DEFAULT_AMMO_PER_EMBER


func get_vanilla_save_mtime() -> int:
	if not FileAccess.file_exists(Config.VANILLA_SAVE_PATH):
		return 0
	return int(FileAccess.get_modified_time(Config.VANILLA_SAVE_PATH))


func _get_vanilla_save_size() -> int:
	if not FileAccess.file_exists(Config.VANILLA_SAVE_PATH):
		return 0
	var f: FileAccess = FileAccess.open(Config.VANILLA_SAVE_PATH, FileAccess.READ)
	if f == null:
		return 0
	var sz: int = int(f.get_length())
	f.close()
	return sz


func save_checkpoint_snapshot(chambers: Array[int], cylinder_index: int, reserve_ammo: int, climber_pos: Vector3) -> void:
	var save_mtime: int = get_vanilla_save_mtime()
	if save_mtime <= 0:
		return
	var save_size: int = _get_vanilla_save_size()

	_config.set_value(SECTION_CHECKPOINT, "save_mtime", save_mtime)
	_config.set_value(SECTION_CHECKPOINT, "save_size", save_size)
	_config.set_value(SECTION_CHECKPOINT, "save_pos", climber_pos)
	_config.set_value(SECTION_CHECKPOINT, "chambers", chambers.duplicate())
	_config.set_value(SECTION_CHECKPOINT, "cylinder_index", clampi(cylinder_index, 0, Config.CYLINDER_CAPACITY - 1))
	_config.set_value(SECTION_CHECKPOINT, "reserve_ammo", maxi(0, reserve_ammo))
	save_config()


func try_load_checkpoint_snapshot() -> Dictionary:
	if not FileAccess.file_exists(Config.VANILLA_SAVE_PATH):
		clear_checkpoint_snapshot()
		return {}
	if not _config.has_section(SECTION_CHECKPOINT):
		return {}

	var stored_mtime: int = int(_config.get_value(SECTION_CHECKPOINT, "save_mtime", 0))
	var current_mtime: int = get_vanilla_save_mtime()
	var stored_size: int = int(_config.get_value(SECTION_CHECKPOINT, "save_size", -1))
	var current_size: int = _get_vanilla_save_size()
	if stored_mtime <= 0 or current_mtime <= 0 or stored_mtime != current_mtime or (stored_size >= 0 and stored_size != current_size):
		clear_checkpoint_snapshot()
		return {}

	var raw_chambers: Variant = _config.get_value(SECTION_CHECKPOINT, "chambers", [])
	if not (raw_chambers is Array and raw_chambers.size() == Config.CYLINDER_CAPACITY):
		clear_checkpoint_snapshot()
		return {}

	var clean_chambers: Array[int] = []
	for entry in raw_chambers:
		if not (entry is int or entry is float):
			clear_checkpoint_snapshot()
			return {}
		var state_val: int = int(entry)
		if state_val < 0 or state_val > 2:
			clear_checkpoint_snapshot()
			return {}
		clean_chambers.append(state_val)

	var idx: int = clampi(int(_config.get_value(SECTION_CHECKPOINT, "cylinder_index", 0)), 0, Config.CYLINDER_CAPACITY - 1)
	var reserve: int = maxi(0, int(_config.get_value(SECTION_CHECKPOINT, "reserve_ammo", 0)))

	return {
		"chambers": clean_chambers,
		"cylinder_index": idx,
		"reserve_ammo": reserve,
	}


func clear_checkpoint_snapshot() -> void:
	if _config.has_section(SECTION_CHECKPOINT):
		_config.erase_section(SECTION_CHECKPOINT)
		save_config()
