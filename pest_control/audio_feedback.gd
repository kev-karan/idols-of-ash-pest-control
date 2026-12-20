extends Node

# Grounded procedural PCM audio bank for the classic 4-inch .38 6-shot revolver.
# Structured around _load_or_synthesize_streams() so a future update can load
# external .wav/.ogg files from disk without changing callers.

const SAMPLE_RATE: int = 44100

var _bus_name: StringName = &"Master"
var _streams: Dictionary = {}
var _players: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "PestControlAudio"
	_rng.seed = 38082
	if AudioServer.get_bus_index(&"MainBus") >= 0:
		_bus_name = &"MainBus"
	_load_or_synthesize_streams()
	_create_players()


func _load_or_synthesize_streams() -> void:
	_streams["fire"] = _synth_gunshot()
	_streams["equip"] = _synth_equip_click()
	_streams["holster"] = _synth_holster_click()
	_streams["body_hit"] = _synth_chitin_thud()
	_streams["headshot_hit"] = _synth_shell_crack()
	_streams["headshot_nonlethal"] = _synth_headshot_nonlethal()
	_streams["dry_fire"] = _synth_dry_fire()
	_streams["cylinder_open"] = _synth_cylinder_open()
	_streams["cylinder_close"] = _synth_cylinder_close()
	_streams["bulk_eject"] = _synth_bulk_eject()
	_streams["round_insert"] = _synth_round_insert()
	_streams["round_swap"] = _synth_round_swap()
	_streams["eject_one"] = _synth_eject_one()
	_streams["fumble"] = _synth_fumble()
	_streams["empty_pocket"] = _synth_empty_pocket()
	_streams["ammo_pickup"] = _synth_ammo_pickup()


func _create_players() -> void:
	var configs := {
		"fire": { "db": -3.5, "poly": 4 },
		"equip": { "db": -12.0, "poly": 2 },
		"holster": { "db": -13.0, "poly": 2 },
		"body_hit": { "db": -5.5, "poly": 4 },
		"headshot_hit": { "db": -2.5, "poly": 4 },
		"headshot_nonlethal": { "db": -1.5, "poly": 4 },
		"dry_fire": { "db": -7.5, "poly": 3 },
		"cylinder_open": { "db": -9.0, "poly": 2 },
		"cylinder_close": { "db": -6.5, "poly": 2 },
		"bulk_eject": { "db": -6.0, "poly": 2 },
		"round_insert": { "db": -9.0, "poly": 3 },
		"round_swap": { "db": -8.0, "poly": 3 },
		"eject_one": { "db": -9.5, "poly": 2 },
		"fumble": { "db": -7.5, "poly": 2 },
		"empty_pocket": { "db": -11.0, "poly": 2 },
		"ammo_pickup": { "db": -10.0, "poly": 2 },
	}
	for key in configs.keys():
		var cfg: Dictionary = configs[key]
		var player := AudioStreamPlayer.new()
		player.name = "SFX_%s" % key
		player.bus = _bus_name
		player.stream = _streams[key]
		player.volume_db = float(cfg["db"])
		player.max_polyphony = int(cfg["poly"])
		add_child(player)
		_players[key] = player


func play_fire() -> void:
	_play("fire", 0.96, 1.04)


func play_equip() -> void:
	_play("equip", 0.97, 1.03)


func play_holster() -> void:
	_play("holster", 0.94, 1.02)


func play_body_hit() -> void:
	_play("body_hit", 0.90, 1.08)


func play_headshot_hit() -> void:
	_play("headshot_hit", 0.93, 1.05)


func play_headshot_nonlethal() -> void:
	_play("headshot_nonlethal", 0.92, 1.03)


func play_dry_fire() -> void:
	_play("dry_fire", 0.95, 1.05)


func play_cylinder_open() -> void:
	_play("cylinder_open", 0.96, 1.04)


func play_cylinder_close() -> void:
	_play("cylinder_close", 0.95, 1.04)


func play_bulk_eject() -> void:
	_play("bulk_eject", 0.95, 1.05)


func play_round_insert() -> void:
	_play("round_insert", 0.94, 1.06)


func play_round_swap() -> void:
	_play("round_swap", 0.94, 1.05)


func play_eject_one() -> void:
	_play("eject_one", 0.93, 1.07)


func play_fumble() -> void:
	_play("fumble", 0.90, 1.08)


func play_empty_pocket() -> void:
	_play("empty_pocket", 0.94, 1.04)


func play_ammo_pickup() -> void:
	_play("ammo_pickup", 0.95, 1.05)


func _play(key: String, pitch_min: float, pitch_max: float) -> void:
	var player: Variant = _players.get(key, null)
	if player is AudioStreamPlayer and is_instance_valid(player):
		player.pitch_scale = _rng.randf_range(pitch_min, pitch_max)
		player.play()


func _build_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var s: float = clampf(samples[i], -1.0, 1.0)
		var pcm: int = int(roundf(s * 32767.0))
		data.encode_s16(i * 2, pcm)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav


func _synth_gunshot() -> AudioStreamWAV:
	var duration: float = 0.34
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var phase: float = 0.0
	var low_noise: float = 0.0
	var tail_noise: float = 0.0

	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)

		# Sharp muzzle crack transient (fast decay).
		var crack_env: float = exp(-t * 48.0)
		var crack: float = white * crack_env * 0.95

		# Low-mid punchy body thump sweeping from ~135Hz down to ~42Hz.
		var freq: float = lerpf(42.0, 135.0, exp(-t * 28.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var thump_env: float = exp(-t * 16.5) * (1.0 - exp(-t * 900.0))
		var thump: float = sin(phase) * thump_env * 0.88

		# Gritty mid-low blast noise.
		low_noise = lerpf(low_noise, white, 0.22)
		var blast_env: float = exp(-t * 14.0)
		var blast: float = low_noise * blast_env * 0.72

		# Short stone-cavern tail reflection.
		tail_noise = lerpf(tail_noise, white, 0.065)
		var tail_env: float = exp(-t * 6.8) * clampf((t - 0.015) * 40.0, 0.0, 1.0)
		var tail: float = tail_noise * tail_env * 0.42

		var mixed: float = crack + thump + blast + tail
		# Gentle soft-clipping for punch without harsh digital wrap.
		samples[i] = tanh(mixed * 1.45) * 0.92

	return _build_wav(samples)


func _synth_equip_click() -> AudioStreamWAV:
	var duration: float = 0.095
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var bp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		bp = lerpf(bp, white, 0.35)

		var click1: float = sin(TAU * 1650.0 * t) * exp(-t * 140.0) * 0.35
		click1 += bp * exp(-t * 110.0) * 0.45

		var t2: float = t - 0.036
		var click2: float = 0.0
		if t2 > 0.0:
			click2 = sin(TAU * 2280.0 * t2) * exp(-t2 * 190.0) * 0.42
			click2 += white * exp(-t2 * 160.0) * 0.30

		samples[i] = tanh((click1 + click2) * 1.2) * 0.7

	return _build_wav(samples)


func _synth_holster_click() -> AudioStreamWAV:
	var duration: float = 0.085
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.14)

		var brush: float = lp * exp(-t * 38.0) * 0.65
		var t2: float = t - 0.025
		var tuck: float = 0.0
		if t2 > 0.0:
			tuck = sin(TAU * 620.0 * t2) * exp(-t2 * 120.0) * 0.32
			tuck += lp * exp(-t2 * 95.0) * 0.35

		samples[i] = tanh((brush + tuck) * 1.1) * 0.62

	return _build_wav(samples)


func _synth_chitin_thud() -> AudioStreamWAV:
	# Dull grounded carapace thump with brief fibrous crunch.
	var duration: float = 0.12
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var phase: float = 0.0
	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.18)

		var freq: float = lerpf(58.0, 170.0, exp(-t * 45.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var thud: float = sin(phase) * exp(-t * 32.0) * 0.90

		var crunch: float = lp * exp(-t * 58.0) * 0.72
		var knock: float = sin(TAU * 390.0 * t) * exp(-t * 95.0) * 0.28

		samples[i] = tanh((thud + crunch + knock) * 1.35) * 0.85

	return _build_wav(samples)


func _synth_shell_crack() -> AudioStreamWAV:
	# Heavy brittle shell-crack with deeper wet/chitinous impact underneath.
	var duration: float = 0.185
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var phase: float = 0.0
	var lp: float = 0.0
	var prev_white: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		var hp: float = white - prev_white
		prev_white = white
		lp = lerpf(lp, white, 0.24)

		# Heavy low skull/shell weight.
		var freq: float = lerpf(46.0, 210.0, exp(-t * 38.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var weight: float = sin(phase) * exp(-t * 22.0) * 0.95

		# Sharp brittle fracture snap.
		var snap: float = hp * exp(-t * 90.0) * 0.78
		snap += sin(TAU * 1180.0 * t) * exp(-t * 140.0) * 0.30

		# Secondary staggered crackle bursts.
		var crack2: float = 0.0
		var t2: float = t - 0.022
		if t2 > 0.0:
			crack2 = (hp * 0.55 + lp * 0.65) * exp(-t2 * 44.0) * 0.78

		var crunch_tail: float = lp * exp(-t * 20.0) * 0.45

		samples[i] = tanh((weight + snap + crack2 + crunch_tail) * 1.45) * 0.92

	return _build_wav(samples)


func _synth_headshot_nonlethal() -> AudioStreamWAV:
	# Heavier, resonant shell-crack with a deep thick carapace shudder.
	var duration: float = 0.27
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var phase: float = 0.0
	var lp: float = 0.0
	var prev_white: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		var hp: float = white - prev_white
		prev_white = white
		lp = lerpf(lp, white, 0.20)

		var freq: float = lerpf(38.0, 240.0, exp(-t * 28.0))
		phase += TAU * freq / float(SAMPLE_RATE)
		var punch: float = sin(phase) * exp(-t * 14.0) * 1.0
		var ring: float = sin(TAU * 940.0 * t) * exp(-t * 48.0) * 0.28
		var snap: float = hp * exp(-t * 72.0) * 0.85

		var t2: float = t - 0.030
		var second: float = 0.0
		if t2 > 0.0:
			second = (hp * 0.50 + lp * 0.80) * exp(-t2 * 30.0) * 0.85

		var groan: float = sin(TAU * (82.0 + sin(t * 28.0) * 14.0) * t) * exp(-t * 10.5) * 0.36
		samples[i] = tanh((punch + ring + snap + second + groan) * 1.55) * 0.95

	return _build_wav(samples)


func _synth_dry_fire() -> AudioStreamWAV:
	# Sharp metallic hammer click on an empty/spent chamber.
	var duration: float = 0.06
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var prev: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		var hp: float = white - prev
		prev = white

		var strike: float = sin(TAU * 2850.0 * t) * exp(-t * 260.0) * 0.65
		strike += sin(TAU * 4120.0 * t) * exp(-t * 320.0) * 0.38
		strike += hp * exp(-t * 220.0) * 0.55

		var t2: float = t - 0.011
		if t2 > 0.0:
			strike += sin(TAU * 1480.0 * t2) * exp(-t2 * 180.0) * 0.32

		samples[i] = tanh(strike * 1.35) * 0.82

	return _build_wav(samples)


func _synth_cylinder_open() -> AudioStreamWAV:
	# Crisp thumb-latch release followed by soft steel swing-out clack.
	var duration: float = 0.13
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.28)

		var latch: float = sin(TAU * 1950.0 * t) * exp(-t * 170.0) * 0.45
		latch += lp * exp(-t * 140.0) * 0.48

		var t2: float = t - 0.052
		var swing: float = 0.0
		if t2 > 0.0:
			swing = sin(TAU * 820.0 * t2) * exp(-t2 * 95.0) * 0.50
			swing += sin(TAU * 2120.0 * t2) * exp(-t2 * 130.0) * 0.28
			swing += lp * exp(-t2 * 85.0) * 0.35

		samples[i] = tanh((latch + swing) * 1.25) * 0.78

	return _build_wav(samples)


func _synth_cylinder_close() -> AudioStreamWAV:
	# Decisive metallic snap-shut and locking bolt click.
	var duration: float = 0.115
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.32)

		var thwack: float = sin(TAU * 520.0 * t) * exp(-t * 95.0) * 0.62
		thwack += sin(TAU * 1720.0 * t) * exp(-t * 150.0) * 0.52
		thwack += lp * exp(-t * 115.0) * 0.55

		var t2: float = t - 0.022
		var lock: float = 0.0
		if t2 > 0.0:
			lock = sin(TAU * 3100.0 * t2) * exp(-t2 * 240.0) * 0.42

		samples[i] = tanh((thwack + lock) * 1.38) * 0.88

	return _build_wav(samples)


func _synth_bulk_eject() -> AudioStreamWAV:
	# Extractor rod punch + staggered metallic clatter of spent brass casings.
	var duration: float = 0.34
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var tinks := [0.045, 0.072, 0.105, 0.142, 0.185, 0.228]
	var freqs := [3400.0, 4150.0, 3120.0, 4520.0, 3780.0, 3960.0]

	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.25)

		# Extractor rod punch.
		var val: float = sin(TAU * 680.0 * t) * exp(-t * 85.0) * 0.55
		val += lp * exp(-t * 70.0) * 0.45

		# Staggered casing clinks.
		for k in tinks.size():
			var dt: float = t - float(tinks[k])
			if dt > 0.0:
				var f: float = float(freqs[k])
				val += sin(TAU * f * dt) * exp(-dt * 95.0) * 0.28
				val += sin(TAU * (f * 1.47) * dt) * exp(-dt * 125.0) * 0.16
				val += white * exp(-dt * 180.0) * 0.12

		samples[i] = tanh(val * 1.25) * 0.82

	return _build_wav(samples)


func _synth_round_insert() -> AudioStreamWAV:
	# Tactile brass slide-in + quiet seated rim tap.
	var duration: float = 0.125
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var bp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		bp = lerpf(bp, white, 0.22)

		var slide: float = bp * exp(-t * 36.0) * clampf(t * 95.0, 0.0, 1.0) * 0.35
		var t2: float = t - 0.062
		var seat: float = 0.0
		if t2 > 0.0:
			seat = sin(TAU * 2650.0 * t2) * exp(-t2 * 165.0) * 0.48
			seat += sin(TAU * 1340.0 * t2) * exp(-t2 * 120.0) * 0.32
			seat += white * exp(-t2 * 190.0) * 0.22

		samples[i] = tanh((slide + seat) * 1.25) * 0.78

	return _build_wav(samples)


func _synth_round_swap() -> AudioStreamWAV:
	# Quick single casing flick-out followed by brass slide-in.
	var duration: float = 0.20
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.26)

		var out_flick: float = sin(TAU * 3680.0 * t) * exp(-t * 115.0) * 0.38
		out_flick += lp * exp(-t * 90.0) * 0.30

		var t2: float = t - 0.085
		var in_seat: float = 0.0
		if t2 > 0.0:
			in_seat = lp * exp(-t2 * 45.0) * 0.28
		var t3: float = t - 0.132
		if t3 > 0.0:
			in_seat += sin(TAU * 2720.0 * t3) * exp(-t3 * 160.0) * 0.50
			in_seat += sin(TAU * 1410.0 * t3) * exp(-t3 * 125.0) * 0.30

		samples[i] = tanh((out_flick + in_seat) * 1.25) * 0.80

	return _build_wav(samples)


func _synth_eject_one() -> AudioStreamWAV:
	# Single spent casing tap and drop.
	var duration: float = 0.12
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.28)

		var val: float = sin(TAU * 3420.0 * t) * exp(-t * 95.0) * 0.40
		val += sin(TAU * 4880.0 * t) * exp(-t * 130.0) * 0.20
		val += lp * exp(-t * 100.0) * 0.30
		samples[i] = tanh(val * 1.2) * 0.72

	return _build_wav(samples)


func _synth_fumble() -> AudioStreamWAV:
	# Brief unsteady metallic rim scrape/clink when fumbling under stress.
	var duration: float = 0.145
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var prev: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		var hp: float = white - prev
		prev = white

		var scrape: float = hp * exp(-t * 48.0) * (0.45 + 0.55 * sin(t * 210.0)) * 0.42
		var t2: float = t - 0.048
		var clink: float = 0.0
		if t2 > 0.0:
			clink = sin(TAU * 3920.0 * t2) * exp(-t2 * 130.0) * 0.44
			clink += sin(TAU * 2260.0 * t2) * exp(-t2 * 110.0) * 0.30

		samples[i] = tanh((scrape + clink) * 1.25) * 0.78

	return _build_wav(samples)


func _synth_empty_pocket() -> AudioStreamWAV:
	# Very subtle cloth rustle / dull tap cue when pockets are empty.
	var duration: float = 0.075
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	var lp: float = 0.0
	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.11)
		var val: float = lp * exp(-t * 44.0) * 0.65
		val += sin(TAU * 310.0 * t) * exp(-t * 95.0) * 0.25
		samples[i] = tanh(val * 1.2) * 0.65

	return _build_wav(samples)


func _synth_ammo_pickup() -> AudioStreamWAV:
	# Subtle grounded brass-on-brass clink when collecting an Ember.
	var duration: float = 0.16
	var count: int = int(SAMPLE_RATE * duration)
	var samples := PackedFloat32Array()
	samples.resize(count)

	for i in count:
		var t: float = float(i) / float(SAMPLE_RATE)
		var c1: float = sin(TAU * 3240.0 * t) * exp(-t * 62.0) * 0.36
		c1 += sin(TAU * 4890.0 * t) * exp(-t * 88.0) * 0.20

		var t2: float = t - 0.042
		var c2: float = 0.0
		if t2 > 0.0:
			c2 = sin(TAU * 3710.0 * t2) * exp(-t2 * 74.0) * 0.32
			c2 += sin(TAU * 5420.0 * t2) * exp(-t2 * 96.0) * 0.16

		samples[i] = tanh((c1 + c2) * 1.2) * 0.72

	return _build_wav(samples)
