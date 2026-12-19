extends CanvasLayer

# Ultra-minimal diegetic-friendly center dot reticle sized for 640x360.
# Intentionally contains no hitmarkers, popups, or equip/holster banners.
# Sits on layer 1 so the game's FadeLayer (layer 2) cleanly fades over it.

var _root: Control
var _dot_outer: ColorRect
var _dot_inner: ColorRect


func _ready() -> void:
	name = "PestControlHudOverlay"
	layer = 1
	visible = false
	_build_reticle()


func _build_reticle() -> void:
	_root = Control.new()
	_root.name = "ReticleRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# Subtle 4x4 dark halo behind a crisp 2x2 muted ash-white center dot.
	_dot_outer = ColorRect.new()
	_dot_outer.name = "DotBorder"
	_dot_outer.color = Color(0.04, 0.04, 0.04, 0.45)
	_dot_outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot_outer.set_anchors_preset(Control.PRESET_CENTER)
	_dot_outer.offset_left = -2.0
	_dot_outer.offset_top = -2.0
	_dot_outer.offset_right = 2.0
	_dot_outer.offset_bottom = 2.0
	_root.add_child(_dot_outer)

	_dot_inner = ColorRect.new()
	_dot_inner.name = "DotCore"
	_dot_inner.color = Color(0.86, 0.84, 0.78, 0.65)
	_dot_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot_inner.set_anchors_preset(Control.PRESET_CENTER)
	_dot_inner.offset_left = -1.0
	_dot_inner.offset_top = -1.0
	_dot_inner.offset_right = 1.0
	_dot_inner.offset_bottom = 1.0
	_root.add_child(_dot_inner)


func set_reticle_visible(is_visible: bool) -> void:
	visible = is_visible
