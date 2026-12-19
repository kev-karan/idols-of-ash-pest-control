extends CanvasLayer

# Dynamic pixel-crisp hollow circle crosshair sized for 640x360.
# Full-viewport shader quad prevents clipping at max spread while zoomed.
# Intentionally contains no center dot, hitmarkers, or arcade popups.
# Sits on layer 1 so the game's FadeLayer (layer 2) cleanly fades over it.

const Config = preload("res://pest_control/config.gd")

const RETICLE_SHADER_CODE := """
shader_type canvas_item;
render_mode blend_mix;

uniform vec2 viewport_size = vec2(640.0, 360.0);
uniform vec2 center_offset_px = vec2(0.0, 0.0);
uniform float radius_px = 5.0;
uniform float ring_half_width = 0.62;
uniform float halo_width = 1.0;
uniform vec4 ring_color : source_color = vec4(0.84, 0.81, 0.75, 0.56);
uniform vec4 halo_color : source_color = vec4(0.04, 0.04, 0.04, 0.34);
uniform float opacity = 0.0;

void fragment() {
	vec2 pixel_pos = UV * viewport_size;
	vec2 center_px = viewport_size * 0.5 + center_offset_px;
	float dist = length(pixel_pos - center_px);
	float target_r = max(1.5, radius_px);
	float delta_r = abs(dist - target_r);
	if (delta_r <= ring_half_width) {
		COLOR = vec4(ring_color.rgb, ring_color.a * opacity);
	} else if (delta_r <= ring_half_width + halo_width) {
		COLOR = vec4(halo_color.rgb, halo_color.a * opacity);
	} else {
		COLOR = vec4(0.0);
	}
}
"""

var _reticle_rect: ColorRect
var _shader_mat: ShaderMaterial

var _display_radius_px: float = 5.0
var _has_initialized_radius: bool = false
var _jitter_time: float = 0.0
var _opacity: float = 0.0


func _ready() -> void:
	name = "PestControlHudOverlay"
	layer = 1
	visible = false
	_build_reticle()


func _build_reticle() -> void:
	var shader := Shader.new()
	shader.code = RETICLE_SHADER_CODE

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = shader

	_reticle_rect = ColorRect.new()
	_reticle_rect.name = "ReticleRing"
	_reticle_rect.color = Color.WHITE
	_reticle_rect.material = _shader_mat
	_reticle_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_reticle_rect)

	reset_reticle()


func set_reticle_visible(is_visible: bool) -> void:
	visible = is_visible
	if not is_visible:
		_opacity = 0.0
		if _shader_mat != null:
			_shader_mat.set_shader_parameter("opacity", 0.0)


func reset_reticle() -> void:
	_has_initialized_radius = false
	_display_radius_px = 5.0
	_jitter_time = 0.0
	_opacity = 0.0
	visible = false
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("viewport_size", Vector2(640.0, 360.0))
		_shader_mat.set_shader_parameter("center_offset_px", Vector2.ZERO)
		_shader_mat.set_shader_parameter("radius_px", _display_radius_px)
		_shader_mat.set_shader_parameter("ring_half_width", Config.CROSSHAIR_RING_HALF_WIDTH_PX)
		_shader_mat.set_shader_parameter("halo_width", Config.CROSSHAIR_HALO_WIDTH_PX)
		_shader_mat.set_shader_parameter("ring_color", Config.CROSSHAIR_CALM_COLOR)
		_shader_mat.set_shader_parameter("halo_color", Config.CROSSHAIR_HALO_COLOR)
		_shader_mat.set_shader_parameter("opacity", 0.0)


func update_reticle(delta: float, target_radius_px: float, stress: float, _zoom_factor: float, viewport_size: Vector2, target_opacity: float = 1.0, fear: float = -1.0) -> void:
	if _shader_mat == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	var clamped_target_opacity: float = clampf(target_opacity, 0.0, 1.0)
	if delta > 0.0:
		var fade_step: float = delta / maxf(0.01, Config.CROSSHAIR_FADE_DURATION_SEC)
		_opacity = move_toward(_opacity, clamped_target_opacity, fade_step)
	else:
		_opacity = clamped_target_opacity

	visible = _opacity > 0.004
	if not visible:
		_shader_mat.set_shader_parameter("opacity", 0.0)
		return

	if not _has_initialized_radius:
		_display_radius_px = target_radius_px
		_has_initialized_radius = true
	elif delta > 0.0:
		var smooth_t: float = clampf(delta * Config.CROSSHAIR_RADIUS_SMOOTH_SPEED, 0.0, 1.0)
		_display_radius_px = lerpf(_display_radius_px, target_radius_px, smooth_t)

	_jitter_time += maxf(0.0, delta)
	var clamped_fear: float = clampf(fear if fear >= 0.0 else stress, 0.0, 1.0)
	var fear_curve: float = pow(clamped_fear, Config.STRESS_CURVE_EXPONENT)
	var jitter_amp: float = fear_curve * Config.CROSSHAIR_MAX_JITTER_PX
	var offset := Vector2(
		sin(_jitter_time * 19.0) * 0.6 + cos(_jitter_time * 31.0) * 0.4,
		cos(_jitter_time * 23.0) * 0.6 + sin(_jitter_time * 37.0) * 0.4
	) * jitter_amp
	var radius_breath: float = sin(_jitter_time * 11.0) * fear_curve * Config.CROSSHAIR_RADIUS_BREATH_PX

	var tint_t: float = clampf(
		(clamped_fear - Config.CROSSHAIR_STRESS_TINT_START) / maxf(0.01, 1.0 - Config.CROSSHAIR_STRESS_TINT_START),
		0.0,
		1.0
	)
	tint_t = pow(tint_t, Config.CROSSHAIR_STRESS_TINT_EXPONENT)
	var ring_col: Color = Config.CROSSHAIR_CALM_COLOR.lerp(Config.CROSSHAIR_STRESS_COLOR, tint_t)

	_shader_mat.set_shader_parameter("viewport_size", viewport_size)
	_shader_mat.set_shader_parameter("center_offset_px", offset)
	_shader_mat.set_shader_parameter("radius_px", maxf(1.5, _display_radius_px + radius_breath))
	_shader_mat.set_shader_parameter("ring_half_width", Config.CROSSHAIR_RING_HALF_WIDTH_PX)
	_shader_mat.set_shader_parameter("halo_width", Config.CROSSHAIR_HALO_WIDTH_PX)
	_shader_mat.set_shader_parameter("ring_color", ring_col)
	_shader_mat.set_shader_parameter("halo_color", Config.CROSSHAIR_HALO_COLOR)
	_shader_mat.set_shader_parameter("opacity", _opacity)
