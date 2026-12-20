extends RefCounted

# Native Sandbox Menu integration & paused Sandbox HUD summary.
# Duck-typed injection reusing the game's own sandbox option scenes so fonts,
# layout, preset switching, and focus styling match seamlessly. Never modifies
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

	# Tighten column R spacing so Ammo per Ember has clean room above START.
	if right_col is BoxContainer:
		right_col.add_theme_constant_override("separation", 2)
	if centipede_root_var is BoxContainer:
		centipede_root_var.add_theme_constant_override("separation", 2)

	var section := VBoxContainer.new()
	section.name = "PestControlRevolverSection"
	section.add_theme_constant_override("separation", 0)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0.0, 2.0)
	section.add_child(spacer)

	var header := Label.new()
	header.name = "RevolverHeader"
	header.text = "REVOLVER"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 15)
	section.add_child(header)

	var cb_node: Node = null
	var sl_node: Node = null

	# 1. Infinite Ammo checkbox (infinite reserve ammo; cylinder still empties & reloads).
	if ResourceLoader.exists(CHECKBOX_SCENE_PATH):
		var cb_packed: PackedScene = load(CHECKBOX_SCENE_PATH) as PackedScene
		if cb_packed != null:
			cb_node = cb_packed.instantiate()
			cb_node.name = "InfiniteAmmo"
			cb_node.set("display_name", "Infinite Ammo")
			section.add_child(cb_node)

	# 2. Ammo per Ember slider (0..6, default 2).
	if ResourceLoader.exists(HSLIDER_SCENE_PATH):
		var sl_packed: PackedScene = load(HSLIDER_SCENE_PATH) as PackedScene
		if sl_packed != null:
			sl_node = sl_packed.instantiate()
			sl_node.name = "AmmoPerEmber"
			sl_node.set("display_name", "Ammo per Ember")
			sl_node.set("value_format", "%.0f")
			sl_node.set("slider_range_min", float(Config.SANDBOX_AMMO_PER_EMBER_MIN))
			sl_node.set("slider_range_max", float(Config.SANDBOX_AMMO_PER_EMBER_MAX))
			sl_node.set("slider_step_size", 1.0)
			section.add_child(sl_node)

	right_col.add_child(section)

	var sync_fn := func() -> void:
		_sync_revolver_controls(menu, cb_node, sl_node, persistence)

	var persist_displayed_and_switch := func(override_inf: Variant, override_ember: Variant) -> void:
		if persistence != null:
			var cur_inf: bool = bool(override_inf) if override_inf != null else (
				bool(cb_node.call("get_value")) if (is_instance_valid(cb_node) and cb_node.has_method("get_value")) else false
			)
			var cur_ember: int = int(override_ember) if override_ember != null else (
				roundi(float(sl_node.call("get_value"))) if (is_instance_valid(sl_node) and sl_node.has_method("get_value")) else Config.DEFAULT_AMMO_PER_EMBER
			)
			persistence.set_sandbox_infinite_ammo(cur_inf)
			persistence.set_sandbox_ammo_per_ember(cur_ember)
		if not _is_menu_on_custom(menu) and is_instance_valid(menu) and menu.has_method("user_modified_setting"):
			menu.call("user_modified_setting")
		sync_fn.call_deferred()

	if is_instance_valid(cb_node) and cb_node.has_signal("value_changed"):
		cb_node.connect("value_changed", func(val: bool) -> void:
			persist_displayed_and_switch.call(val, null)
		)
	if is_instance_valid(sl_node) and sl_node.has_signal("value_changed"):
		sl_node.connect("value_changed", func(val: float) -> void:
			persist_displayed_and_switch.call(null, roundi(val))
		)

	# Sync displayed values whenever the user clicks a preset button or switches tabs.
	if "balance_setting_buttons" in menu:
		var btns: Variant = menu.get("balance_setting_buttons")
		if btns is Array:
			for btn in btns:
				if btn is Button and is_instance_valid(btn):
					btn.pressed.connect(func() -> void: sync_fn.call_deferred())

	if "main_tab_container" in menu:
		var tabs: Variant = menu.get("main_tab_container")
		if tabs is TabContainer and is_instance_valid(tabs):
			tabs.tab_changed.connect(func(_tab: int) -> void: sync_fn.call_deferred())

	# Also sync when a map option is selected inside map_list_container.
	if "map_list_container" in menu:
		var map_list: Variant = menu.get("map_list_container")
		if map_list is Container and is_instance_valid(map_list):
			map_list.child_entered_tree.connect(func(child: Node) -> void:
				if child is Button:
					child.pressed.connect(func() -> void: sync_fn.call_deferred())
			)

	sync_fn.call_deferred()


func _is_menu_on_custom(menu: Node) -> bool:
	if not is_instance_valid(menu) or not ("selected_balance_settings" in menu):
		return false
	var game: Node = menu.get_node_or_null("/root/Game")
	if game == null or not ("custom_balance_settings" in game):
		return false
	return menu.get("selected_balance_settings") == game.get("custom_balance_settings")


func _sync_revolver_controls(menu: Node, cb_node: Node, sl_node: Node, persistence: RefCounted) -> void:
	if persistence == null or not is_instance_valid(menu):
		return
	var use_custom: bool = _is_menu_on_custom(menu)
	var show_inf: bool = bool(persistence.get("sandbox_infinite_ammo")) if use_custom else false
	var show_ember: int = int(persistence.get("sandbox_ammo_per_ember")) if use_custom else Config.DEFAULT_AMMO_PER_EMBER

	if is_instance_valid(cb_node) and cb_node.has_method("set_value_no_signal"):
		cb_node.call("set_value_no_signal", show_inf)
	if is_instance_valid(sl_node) and sl_node.has_method("set_value_no_signal"):
		sl_node.call("set_value_no_signal", float(show_ember))


func update_paused_sandbox_hud(climber: Node, persistence: RefCounted, in_sandbox: bool, in_custom: bool) -> void:
	if not in_sandbox or not in_custom or persistence == null:
		return
	if not is_instance_valid(climber) or not ("hud" in climber):
		return
	var hud: Variant = climber.get("hud")
	if hud == null or not is_instance_valid(hud) or not ("sandbox_settings" in hud):
		return
	var lbl: Variant = hud.get("sandbox_settings")
	if not (lbl is Label and is_instance_valid(lbl) and lbl.visible):
		return

	var inf_ammo: bool = bool(persistence.get("sandbox_infinite_ammo"))
	var ember_ammo: int = int(persistence.get("sandbox_ammo_per_ember"))
	if not inf_ammo and ember_ammo == Config.DEFAULT_AMMO_PER_EMBER:
		return
	if lbl.text.contains("REVOLVER"):
		return

	var extra := "\nREVOLVER"
	if inf_ammo:
		extra += "\n   Infinite Ammo: YES"
	if ember_ammo != Config.DEFAULT_AMMO_PER_EMBER:
		extra += "\n   Ammo/Ember: %d" % ember_ammo
	lbl.text += extra
