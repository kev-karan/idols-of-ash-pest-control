extends CanvasLayer

# Dynamic pixel-crisp hollow circle crosshair + diegetic on-demand bottom-right
# cylinder & reserve indicator + brief Ember ammo pickup cue, all sized for 640x360.
# Zero permanent ammo clutter during walking/aiming/shooting.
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

const FONT_PATH_BOLD := "res://Fonts/Beholden/Beholden-Bold.ttf"


class CylinderRingDraw extends Control:
	var chambers: Array[int] = [1, 1, 1, 1, 1, 1]
	var cylinder_index: int = 0
	var is_empty_all: bool = false

	func set_state(new_chambers: Array[int], new_idx: int) -> void:
		chambers = new_chambers
		cylinder_index = new_idx
		var loaded: int = 0
		for s in chambers:
			if s == 1:
				loaded += 1
		is_empty_all = loaded == 0
		queue_redraw()

	func _draw() -> void:
		var center: Vector2 = size * 0.5
		# Subtle dark cylinder silhouette backing.
		draw_circle(center, 11.5, Color(0.05, 0.05, 0.05, 0.62))
		var rim_color: Color = Color(0.72, 0.28, 0.24, 0.78) if is_empty_all else Color(0.56, 0.53, 0.48, 0.60)
		draw_arc(center, 11.2, 0.0, TAU, 24, rim_color, 1.0, false)
		# Center arbor pin dot.
		draw_circle(center, 1.6, Color(0.32, 0.30, 0.28, 0.72))

		var ring_r: float = 7.0
		for i in 6:
			var angle: float = -PI * 0.5 + (TAU / 6.0) * float(i)
			var pos: Vector2 = center + Vector2(cos(angle), sin(angle)) * ring_r
			var state: int = chambers[i] if i < chambers.size() else 0
			if state == 1:  # LOADED: muted ash-white/bone fill
				draw_circle(pos, 2.35, Color(0.88, 0.85, 0.78, 0.94))
			elif state == 2:  # SPENT: dim rusted/dark muted ring
				draw_circle(pos, 2.1, Color(0.14, 0.11, 0.09, 0.72))
				draw_arc(pos, 2.15, 0.0, TAU, 12, Color(0.52, 0.36, 0.24, 0.82), 1.0, false)
			else:  # EMPTY: dark recessed socket
				draw_circle(pos, 2.1, Color(0.08, 0.08, 0.08, 0.72))
				draw_arc(pos, 2.15, 0.0, TAU, 12, Color(0.36, 0.34, 0.32, 0.40), 1.0, false)

		# Small indicator tick at the currently indexed chamber.
		var tick_angle: float = -PI * 0.5 + (TAU / 6.0) * float(cylinder_index % 6)
		var tick_a: Vector2 = center + Vector2(cos(tick_angle), sin(tick_angle)) * 12.1
		var tick_b: Vector2 = center + Vector2(cos(tick_angle), sin(tick_angle)) * 13.7
		draw_line(tick_a, tick_b, rim_color, 1.0, false)


var _reticle_rect: ColorRect
var _shader_mat: ShaderMaterial

var _ammo_panel: HBoxContainer
var _cylinder_draw: CylinderRingDraw
var _reserve_label: Label
var _pickup_label: Label

var _display_radius_px: float = 5.0
var _has_initialized_radius: bool = false
var _jitter_time: float = 0.0
var _opacity: float = 0.0

var _ammo_opacity: float = 0.0
var _ammo_hold_remaining: float = 0.0
var _last_chambers: Array[int] = [1, 1, 1, 1, 1, 1]
var _last_cylinder_index: int = 0
var _last_reserve: int = 0
var _last_infinite: bool = false

var _pickup_elapsed: float = -1.0
var _pickup_base_top: float = -54.0
var _pickup_base_bottom: float = -36.0
var _pickup_opacity: float = 0.0


func _ready() -> void:
	name = "PestControlHudOverlay"
	layer = 1
	visible = false
	_build_reticle()
	_build_ammo_hud()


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
	_reticle_rect.visible = false
	add_child(_reticle_rect)

	reset_reticle()


func _build_ammo_hud() -> void:
	var bold_font: Font = null
	if ResourceLoader.exists(FONT_PATH_BOLD):
		bold_font = load(FONT_PATH_BOLD) as Font

	# On-demand bottom-right cylinder ring + reserve counter.
	_ammo_panel = HBoxContainer.new()
	_ammo_panel.name = "AmmoPanel"
	_ammo_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ammo_panel.anchor_left = 1.0
	_ammo_panel.anchor_top = 1.0
	_ammo_panel.anchor_right = 1.0
	_ammo_panel.anchor_bottom = 1.0
	_ammo_panel.offset_left = -74.0
	_ammo_panel.offset_top = -36.0
	_ammo_panel.offset_right = -10.0
	_ammo_panel.offset_bottom = -8.0
	_ammo_panel.alignment = BoxContainer.ALIGNMENT_END
	_ammo_panel.add_theme_constant_override("separation", 6)
	_ammo_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_ammo_panel.visible = false
	add_child(_ammo_panel)

	_cylinder_draw = CylinderRingDraw.new()
	_cylinder_draw.name = "CylinderRing"
	_cylinder_draw.custom_minimum_size = Vector2(28.0, 28.0)
	_cylinder_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ammo_panel.add_child(_cylinder_draw)

	_reserve_label = Label.new()
	_reserve_label.name = "ReserveLabel"
	_reserve_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reserve_label.custom_minimum_size = Vector2(20.0, 28.0)
	_reserve_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_reserve_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_reserve_label.text = "0"
	_reserve_label.add_theme_font_size_override("font_size", 12)
	_reserve_label.add_theme_color_override("font_color", Color(0.86, 0.83, 0.76, 0.92))
	_reserve_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	_reserve_label.add_theme_constant_override("shadow_offset_x", 1)
	_reserve_label.add_theme_constant_override("shadow_offset_y", 1)
	if bold_font != null:
		_reserve_label.add_theme_font_override("font", bold_font)
	_ammo_panel.add_child(_reserve_label)

	# Brief Ember ammo pickup cue (+N).
	_pickup_label = Label.new()
	_pickup_label.name = "PickupCue"
	_pickup_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pickup_label.anchor_left = 1.0
	_pickup_label.anchor_top = 1.0
	_pickup_label.anchor_right = 1.0
	_pickup_label.anchor_bottom = 1.0
	_pickup_label.offset_left = -64.0
	_pickup_label.offset_top = _pickup_base_top
	_pickup_label.offset_right = -12.0
	_pickup_label.offset_bottom = _pickup_base_bottom
	_pickup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pickup_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pickup_label.text = "+2"
	_pickup_label.add_theme_font_size_override("font_size", 11)
	_pickup_label.add_theme_color_override("font_color", Color(0.88, 0.78, 0.54, 0.94))
	_pickup_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.68))
	_pickup_label.add_theme_constant_override("shadow_offset_x", 1)
	_pickup_label.add_theme_constant_override("shadow_offset_y", 1)
	if bold_font != null:
		_pickup_label.add_theme_font_override("font", bold_font)
	_pickup_label.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_pickup_label.visible = false
	add_child(_pickup_label)


func _refresh_layer_visibility() -> void:
	visible = (_opacity > 0.004) or (_ammo_opacity > 0.004) or (_pickup_opacity > 0.004)


func set_reticle_visible(is_visible: bool) -> void:
	if not is_visible:
		_opacity = 0.0
		if is_instance_valid(_reticle_rect):
			_reticle_rect.visible = false
		if _shader_mat != null:
			_shader_mat.set_shader_parameter("opacity", 0.0)
	_refresh_layer_visibility()


func reset_reticle() -> void:
	_has_initialized_radius = false
	_display_radius_px = 5.0
	_jitter_time = 0.0
	_opacity = 0.0
	if is_instance_valid(_reticle_rect):
		_reticle_rect.visible = false
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("viewport_size", Vector2(640.0, 360.0))
		_shader_mat.set_shader_parameter("center_offset_px", Vector2.ZERO)
		_shader_mat.set_shader_parameter("radius_px", _display_radius_px)
		_shader_mat.set_shader_parameter("ring_half_width", Config.CROSSHAIR_RING_HALF_WIDTH_PX)
		_shader_mat.set_shader_parameter("halo_width", Config.CROSSHAIR_HALO_WIDTH_PX)
		_shader_mat.set_shader_parameter("ring_color", Config.CROSSHAIR_CALM_COLOR)
		_shader_mat.set_shader_parameter("halo_color", Config.CROSSHAIR_HALO_COLOR)
		_shader_mat.set_shader_parameter("opacity", 0.0)
	_refresh_layer_visibility()


func reset_all() -> void:
	reset_reticle()
	_ammo_opacity = 0.0
	_ammo_hold_remaining = 0.0
	if is_instance_valid(_ammo_panel):
		_ammo_panel.modulate.a = 0.0
		_ammo_panel.visible = false
	_pickup_elapsed = -1.0
	_pickup_opacity = 0.0
	if is_instance_valid(_pickup_label):
		_pickup_label.modulate.a = 0.0
		_pickup_label.visible = false
	_refresh_layer_visibility()


func show_ammo_pickup(amount: int) -> void:
	if amount <= 0 or not is_instance_valid(_pickup_label):
		return
	_pickup_label.text = "+%d" % amount
	_pickup_elapsed = 0.0
	_pickup_opacity = 0.01
	_pickup_label.offset_top = _pickup_base_top
	_pickup_label.offset_bottom = _pickup_base_bottom
	_pickup_label.visible = true
	_refresh_layer_visibility()


func update_pickup_cue(delta: float) -> void:
	if _pickup_elapsed < 0.0 or not is_instance_valid(_pickup_label):
		return
	_pickup_elapsed += maxf(0.0, delta)
	var total: float = Config.PICKUP_CUE_DURATION_SEC
	var fade_in_end: float = 0.15
	var fade_out_start: float = total - 0.75

	if _pickup_elapsed >= total:
		_pickup_elapsed = -1.0
		_pickup_opacity = 0.0
		_pickup_label.modulate.a = 0.0
		_pickup_label.visible = false
		_refresh_layer_visibility()
		return

	if _pickup_elapsed < fade_in_end:
		_pickup_opacity = clampf(_pickup_elapsed / fade_in_end, 0.0, 1.0)
	elif _pickup_elapsed < fade_out_start:
		_pickup_opacity = 1.0
	else:
		var out_t: float = clampf((_pickup_elapsed - fade_out_start) / maxf(0.01, total - fade_out_start), 0.0, 1.0)
		_pickup_opacity = 1.0 - out_t
		var drift: float = out_t * 4.0
		_pickup_label.offset_top = _pickup_base_top - drift
		_pickup_label.offset_bottom = _pickup_base_bottom - drift

	_pickup_label.modulate.a = _pickup_opacity
	_pickup_label.visible = _pickup_opacity > 0.004
	_refresh_layer_visibility()


func update_ammo_hud(delta: float, allowed: bool, is_cylinder_open: bool, chambers: Array[int], cylinder_index: int, reserve_ammo: int, infinite_reserve: bool) -> void:
	if not is_instance_valid(_ammo_panel):
		return

	if not allowed:
		_ammo_opacity = 0.0
		_ammo_hold_remaining = 0.0
		_ammo_panel.modulate.a = 0.0
		_ammo_panel.visible = false
		_refresh_layer_visibility()
		return

	var needs_redraw: bool = (
		cylinder_index != _last_cylinder_index
		or chambers != _last_chambers
	)
	if needs_redraw and is_instance_valid(_cylinder_draw):
		_last_chambers = chambers.duplicate()
		_last_cylinder_index = cylinder_index
		_cylinder_draw.set_state(_last_chambers, _last_cylinder_index)

	if (reserve_ammo != _last_reserve or infinite_reserve != _last_infinite) and is_instance_valid(_reserve_label):
		_last_reserve = reserve_ammo
		_last_infinite = infinite_reserve
		_reserve_label.text = "∞" if infinite_reserve else str(reserve_ammo)

	if is_cylinder_open:
		_ammo_hold_remaining = Config.RELOAD_HUD_HOLD_SEC
		if delta > 0.0:
			_ammo_opacity = move_toward(_ammo_opacity, 1.0, delta / maxf(0.01, Config.RELOAD_HUD_FADE_IN_SEC))
		else:
			_ammo_opacity = 1.0
	else:
		if _ammo_hold_remaining > 0.0:
			_ammo_hold_remaining = maxf(0.0, _ammo_hold_remaining - maxf(0.0, delta))
		elif delta > 0.0:
			_ammo_opacity = move_toward(_ammo_opacity, 0.0, delta / maxf(0.01, Config.RELOAD_HUD_FADE_OUT_SEC))

	_ammo_panel.modulate.a = _ammo_opacity
	_ammo_panel.visible = _ammo_opacity > 0.004
	_refresh_layer_visibility()


func update_reticle(delta: float, target_radius_px: float, stress: float, _zoom_factor: float, viewport_size: Vector2, target_opacity: float = 1.0) -> void:
	if _shader_mat == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	var clamped_target_opacity: float = clampf(target_opacity, 0.0, 1.0)
	if delta > 0.0:
		var fade_step: float = delta / maxf(0.01, Config.CROSSHAIR_FADE_DURATION_SEC)
		_opacity = move_toward(_opacity, clamped_target_opacity, fade_step)
	else:
		_opacity = clamped_target_opacity

	var show_reticle: bool = _opacity > 0.004
	if is_instance_valid(_reticle_rect):
		_reticle_rect.visible = show_reticle
	if not show_reticle:
		_shader_mat.set_shader_parameter("opacity", 0.0)
		_refresh_layer_visibility()
		return

	if not _has_initialized_radius:
		_display_radius_px = target_radius_px
		_has_initialized_radius = true
	elif delta > 0.0:
		var smooth_t: float = clampf(delta * Config.CROSSHAIR_RADIUS_SMOOTH_SPEED, 0.0, 1.0)
		_display_radius_px = lerpf(_display_radius_px, target_radius_px, smooth_t)

	_jitter_time += maxf(0.0, delta)
	var clamped_stress: float = clampf(stress, 0.0, 1.0)
	var stress_curve: float = pow(clamped_stress, Config.STRESS_CURVE_EXPONENT)
	var jitter_amp: float = stress_curve * Config.CROSSHAIR_MAX_JITTER_PX
	var offset := Vector2(
		sin(_jitter_time * 19.0) * 0.6 + cos(_jitter_time * 31.0) * 0.4,
		cos(_jitter_time * 23.0) * 0.6 + sin(_jitter_time * 37.0) * 0.4
	) * jitter_amp
	var radius_breath: float = sin(_jitter_time * 11.0) * stress_curve * Config.CROSSHAIR_RADIUS_BREATH_PX

	var tint_t: float = clampf(
		(clamped_stress - Config.CROSSHAIR_STRESS_TINT_START) / maxf(0.01, 1.0 - Config.CROSSHAIR_STRESS_TINT_START),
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
	_refresh_layer_visibility()
