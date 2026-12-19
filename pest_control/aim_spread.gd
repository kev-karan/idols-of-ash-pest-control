extends RefCounted

# Ballistic spread cone model combining base accuracy, player stress/fear,
# horizontal movement speed, airborne penalty, firing bloom, and zoom FOV.
# Scene-tree independent; zero static references to game-defined class_name types.

const Config = preload("res://pest_control/config.gd")

var smoothed_fear: float = 0.0
var smoothed_exertion: float = 0.0
var smoothed_stress: float = 0.0
var bloom_rad: float = 0.0
var zoom_factor: float = 0.0
var current_spread_rad: float = deg_to_rad(Config.BASE_HIP_SPREAD_DEG)

var _bloom_delay_remaining: float = 0.0


func reset() -> void:
	smoothed_fear = 0.0
	smoothed_exertion = 0.0
	smoothed_stress = 0.0
	bloom_rad = 0.0
	zoom_factor = 0.0
	_bloom_delay_remaining = 0.0
	current_spread_rad = deg_to_rad(Config.BASE_HIP_SPREAD_DEG)


func on_shot_fired() -> void:
	var max_bloom_rad: float = deg_to_rad(Config.BLOOM_MAX_DEG)
	bloom_rad = clampf(bloom_rad + deg_to_rad(Config.BLOOM_PER_SHOT_DEG), 0.0, max_bloom_rad)
	_bloom_delay_remaining = Config.BLOOM_RECOVERY_DELAY_SEC


func update(delta: float, raw_fear: float, raw_exertion: float, velocity: Vector3, is_grounded: bool, camera_fov: float) -> void:
	if delta <= 0.0:
		return

	var clamped_fear: float = 0.0
	if is_finite(raw_fear):
		clamped_fear = clampf(raw_fear, 0.0, 1.0)

	var clamped_exertion: float = 0.0
	if is_finite(raw_exertion):
		clamped_exertion = clampf(raw_exertion, 0.0, 1.0)

	var fear_rate: float = Config.STRESS_RISE_RATE if clamped_fear > smoothed_fear else Config.STRESS_DECAY_RATE
	smoothed_fear = lerpf(smoothed_fear, clamped_fear, 1.0 - exp(-fear_rate * delta))

	var exertion_rate: float = Config.STRESS_RISE_RATE if clamped_exertion > smoothed_exertion else Config.EXERTION_DECAY_RATE
	smoothed_exertion = lerpf(smoothed_exertion, clamped_exertion, 1.0 - exp(-exertion_rate * delta))

	smoothed_stress = clampf(maxf(smoothed_fear, smoothed_exertion * Config.EXERTION_STRESS_SPREAD_WEIGHT), 0.0, 1.0)

	if _bloom_delay_remaining > 0.0:
		_bloom_delay_remaining = maxf(0.0, _bloom_delay_remaining - delta)
	elif bloom_rad > 0.0:
		bloom_rad = maxf(0.0, bloom_rad - deg_to_rad(Config.BLOOM_RECOVERY_RATE_DEG) * delta)

	var fov_span: float = maxf(1.0, Config.ZOOM_FOV_HIP_DEG - Config.ZOOM_FOV_ADS_DEG)
	zoom_factor = clampf((Config.ZOOM_FOV_HIP_DEG - camera_fov) / fov_span, 0.0, 1.0)

	var base_deg: float = Config.BASE_HIP_SPREAD_DEG * lerpf(1.0, Config.ZOOM_BASE_MULT, zoom_factor)

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var move_ratio: float = clampf(horiz_speed / maxf(0.1, Config.MOVE_SPREAD_REF_SPEED), 0.0, 1.0)
	var move_deg: float = move_ratio * Config.MOVE_SPREAD_MAX_DEG * lerpf(1.0, Config.ZOOM_MOVE_MULT, zoom_factor)

	var air_deg: float = 0.0
	if not is_grounded:
		var speed_excess: float = clampf(
			(velocity.length() - Config.AIRBORNE_SPEED_REF_MIN) / maxf(0.1, Config.AIRBORNE_SPEED_REF_MAX - Config.AIRBORNE_SPEED_REF_MIN),
			0.0,
			1.0
		)
		air_deg = Config.AIRBORNE_SPREAD_DEG + speed_excess * Config.AIRBORNE_SPEED_SPREAD_MAX_DEG

	var stress_curve: float = pow(clampf(smoothed_stress, 0.0, 1.0), Config.STRESS_CURVE_EXPONENT)
	var stress_deg: float = stress_curve * Config.STRESS_SPREAD_MAX_DEG * lerpf(1.0, Config.ZOOM_STRESS_MULT, zoom_factor)

	var bloom_deg: float = rad_to_deg(bloom_rad) * lerpf(1.0, Config.ZOOM_BLOOM_MULT, zoom_factor)

	var target_deg: float = clampf(
		base_deg + move_deg + air_deg + stress_deg + bloom_deg,
		Config.MIN_SPREAD_DEG,
		Config.MAX_SPREAD_DEG
	)
	var target_rad: float = deg_to_rad(target_deg)
	var blend_speed: float = Config.SPREAD_EXPAND_SPEED if target_rad > current_spread_rad else Config.SPREAD_CONTRACT_SPEED
	current_spread_rad = lerpf(current_spread_rad, target_rad, clampf(delta * blend_speed, 0.0, 1.0))


func get_spread_rad() -> float:
	return current_spread_rad


func get_smoothed_stress() -> float:
	return smoothed_stress


func get_smoothed_fear() -> float:
	return smoothed_fear


func get_zoom_factor() -> float:
	return zoom_factor


func compute_radius_px(camera: Camera3D, viewport_size: Vector2) -> float:
	if not is_instance_valid(camera) or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return 0.0

	var fov_deg: float = clampf(camera.fov, 5.0, 170.0)
	var half_extent: float = viewport_size.x * 0.5 if camera.keep_aspect == Camera3D.KEEP_WIDTH else viewport_size.y * 0.5
	var tan_half_fov: float = tan(deg_to_rad(fov_deg) * 0.5)
	return (tan(current_spread_rad) / maxf(0.0001, tan_half_fov)) * half_extent


func sample_shot_direction(camera_basis: Basis, spread_rad: float) -> Vector3:
	var forward: Vector3 = -camera_basis.z.normalized()
	if spread_rad <= 0.00001:
		return forward

	# Area-uniform disk sampling on the tangent plane matching the projected circle.
	var u: float = sqrt(randf())
	var phi: float = randf() * TAU
	var r_tan: float = u * tan(minf(spread_rad, deg_to_rad(45.0)))
	var right: Vector3 = camera_basis.x.normalized()
	var up: Vector3 = camera_basis.y.normalized()
	return (forward + right * (cos(phi) * r_tan) + up * (sin(phi) * r_tan)).normalized()
