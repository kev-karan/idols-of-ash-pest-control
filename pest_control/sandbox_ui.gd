extends RefCounted

# Native Sandbox Menu integration & paused Sandbox HUD summary.
# Duck-typed injection reusing the game's own sandbox option scenes so fonts,
# layout, and focus styling match seamlessly. Never modifies
# user://custom_balance_user_settings.tres.

const Config = preload("res://pest_control/config.gd")

const CHECKBOX_SCENE_PATH := "res://scenes/sandbox_option_checkbox.tscn"
const HSLIDER_SCENE_PATH := "res://scenes/sandbox_option_hslider.tscn"
const META_INJECTED: StringName = &"pest_control_sandbox_injected"


func is_sandbox_menu_node(node: Node) -> bool:
	return (
		node is CanvasLayer
		and "centipede_settings_root" in node
		and "balance_setting_buttons" in node
	)


func try_inject_into_sandbox_menu(menu: Node, persistence: RefCounted) -> void:
	if not is_instance_valid(menu) or not menu.is_inside_tree():
		return
	if not is_sandbox_menu_node(menu):
		return
	if bool(menu.get_meta(META_INJECTED, false)):
		return

	var centipede_root_var: Variant = menu.get("centipede_settings_root")
	if not (centipede_root_var is Container and is_instance_valid(centipede_root_var)):
		return
	var right_col: Node = centipede_root_var.get_parent()
	if not is_instance_valid(right_col):
		return

	menu.set_meta(META_INJECTED, true)

	var section := VBoxContainer.new()
	section.name = "PestControlRevolverSection"
	section.add_theme_constant_override("separation", 1)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, 4.0)
	section.add_child(spacer)

	var header := Label.new()
	header.name = "RevolverHeader"
	header.text = "REVOLVER"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 16)
	section.add_child(header)

	# 1. Infinite Reserve checkbox (6-round cylinder still empties & reloads).
	if ResourceLoader.exists(CHECKBOX_SCENE_PATH):
		var cb_packed: PackedScene = load(CHECKBOX_SCENE_PATH) as PackedScene
		if cb_packed != null:
			var cb_node: Node = cb_packed.instantiate()
			cb_node.name = "InfiniteReserve"
			cb_node.set("display_name", "Infinite Reserve")
			section.add_child(cb_node)
			if cb_node.has_method("set_value_no_signal"):
				cb_node.call("set_value_no_signal", bool(persistence.get("sandbox_infinite_reserve")))
			if cb_node.has_signal("value_changed"):
				cb_node.connect("value_changed", func(val: bool) -> void:
					if persistence != null:
						persistence.set_sandbox_infinite_reserve(val)
				)

	# 2. Ammo per Ember slider (0..6, default 2).
	if ResourceLoader.exists(HSLIDER_SCENE_PATH):
		var sl_packed: PackedScene = load(HSLIDER_SCENE_PATH) as PackedScene
		if sl_packed != null:
			var sl_node: Node = sl_packed.instantiate()
			sl_node.name = "AmmoPerEmber"
			sl_node.set("display_name", "Ammo per Ember")
			sl_node.set("value_format", "%.0f")
			sl_node.set("slider_range_min", float(Config.SANDBOX_AMMO_PER_EMBER_MIN))
			sl_node.set("slider_range_max", float(Config.SANDBOX_AMMO_PER_EMBER_MAX))
			sl_node.set("slider_step_size", 1.0)
			section.add_child(sl_node)
			if sl_node.has_method("set_value_no_signal"):
				sl_node.call("set_value_no_signal", float(persistence.get("sandbox_ammo_per_ember")))
			if sl_node.has_signal("value_changed"):
				sl_node.connect("value_changed", func(val: float) -> void:
					if persistence != null:
						persistence.set_sandbox_ammo_per_ember(roundi(val))
				)

	right_col.add_child(section)


func update_paused_sandbox_hud(climber: Node, persistence: RefCounted, in_sandbox: bool) -> void:
	if not in_sandbox or not is_instance_valid(climber) or not ("hud" in climber):
		return
	var hud: Variant = climber.get("hud")
	if hud == null or not is_instance_valid(hud) or not ("sandbox_settings" in hud):
		return
	var lbl: Variant = hud.get("sandbox_settings")
	if not (lbl is Label and is_instance_valid(lbl) and lbl.visible):
		return

	var inf_res: bool = bool(persistence.get("sandbox_infinite_reserve"))
	var ember_ammo: int = int(persistence.get("sandbox_ammo_per_ember"))
	if not inf_res and ember_ammo == Config.DEFAULT_AMMO_PER_EMBER:
		return
	if lbl.text.contains("REVOLVER"):
		return

	var extra := "\nREVOLVER"
	if inf_res:
		extra += "\n   Infinite Reserve: YES"
	if ember_ammo != Config.DEFAULT_AMMO_PER_EMBER:
		extra += "\n   Ammo per Ember: %d" % ember_ammo
	lbl.text += extra
