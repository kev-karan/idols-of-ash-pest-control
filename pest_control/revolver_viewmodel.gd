extends Node3D

# Procedural first-person viewmodel for a classic 4-inch .38 6-shot revolver.
# Sized to remain cleanly beyond the camera near clip (0.05m) and inside the
# player's 0.5m collision capsule radius. Visual primitives live under MeshRoot
# so a runtime-loaded .glb mesh can replace them later without touching recoil
# or muzzle logic.

const Config = preload("res://pest_control/config.gd")

const VIEWMODEL_SCALE: float = 0.60

const HIP_POS := Vector3(0.145, -0.125, -0.285) * VIEWMODEL_SCALE
const HIP_ROT := Vector3(0.015, 0.035, 0.0)
const ADS_POS := Vector3(0.048, -0.092, -0.245) * VIEWMODEL_SCALE
const ADS_ROT := Vector3(0.008, 0.012, 0.0)
const RELOAD_POS := Vector3(0.032, -0.088, -0.230) * VIEWMODEL_SCALE
const RELOAD_ROT := Vector3(0.18, 0.42, -0.44)
const HOLSTER_OFFSET := Vector3(0.03, -0.26, 0.07) * VIEWMODEL_SCALE
const HOLSTER_ROT := Vector3(-0.78, 0.14, -0.18)

const CRANE_CLOSED_POS := Vector3(-0.011, -0.008, 0.003)
const CRANE_OPEN_POS := Vector3(-0.026, -0.006, 0.003)
const CRANE_OPEN_ROT_Z: float = 0.72
const CLOSED_TOP_ANGLE: float = PI * 0.5
const OPEN_LOAD_FRAME_ANGLE: float = deg_to_rad(105.0)
const EJECTOR_BASE_Z: float = -0.086
const EJECTOR_PUSH_Z: float = -0.056

const EQUIP_DURATION := 0.22
const HOLSTER_DURATION := 0.18

var _recoil_pivot: Node3D
var _mesh_root: Node3D
var _cylinder_crane_pivot: Node3D
var _cylinder_pivot: Node3D
var _ejector_rod_mesh: MeshInstance3D
var _hammer_pivot: Node3D
var _muzzle_point: Marker3D
var _muzzle_light: OmniLight3D
var _muzzle_flash: Node3D

var _brass_loaded_mat: StandardMaterial3D
var _brass_spent_mat: StandardMaterial3D
var _rim_meshes: Array[MeshInstance3D] = []

var _draw_progress: float = 0.0
var _ads_blend: float = 0.0
var _reload_blend: float = 0.0
var _sway_time: float = 0.0
var _tremor_time: float = 0.0
var _bob_phase: float = 0.0
var _cylinder_angle: float = 0.0
var _is_equipped: bool = false

var _draw_tween: Tween
var _recoil_tween: Tween
var _flash_tween: Tween
var _cylinder_tween: Tween
var _crane_tween: Tween
var _reload_pose_tween: Tween
var _ejector_tween: Tween
var _hammer_tween: Tween


func _ready() -> void:
	name = "PestControlViewmodel"
	visible = false
	_build_hierarchy()
	_build_procedural_revolver()
	_build_muzzle_fx()
	_apply_pose(Vector3.ZERO, Vector3.ZERO)


func _build_hierarchy() -> void:
	_recoil_pivot = Node3D.new()
	_recoil_pivot.name = "RecoilPivot"
	_recoil_pivot.scale = Vector3.ONE * VIEWMODEL_SCALE
	add_child(_recoil_pivot)

	_mesh_root = Node3D.new()
	_mesh_root.name = "MeshRoot"
	_recoil_pivot.add_child(_mesh_root)

	_muzzle_point = Marker3D.new()
	_muzzle_point.name = "MuzzlePoint"
	_muzzle_point.position = Vector3(0.0, 0.028, -0.205)
	_recoil_pivot.add_child(_muzzle_point)


func _make_material(color: Color, metallic: float, roughness: float, specular: float = 0.25) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	mat.metallic_specular = specular
	return mat


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, node_name: String, radius: float, height: float, pos: Vector3, mat: Material, rot := Vector3.ZERO, sides: int = 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_procedural_revolver() -> void:
	var blued_steel := _make_material(Color(0.14, 0.15, 0.17), 0.30, 0.72, 0.25)
	var dark_steel := _make_material(Color(0.09, 0.10, 0.11), 0.28, 0.76, 0.22)
	var grip_wood := _make_material(Color(0.18, 0.11, 0.08), 0.0, 0.90, 0.15)
	var brass_accent := _make_material(Color(0.55, 0.43, 0.20), 0.38, 0.62, 0.25)
	_brass_loaded_mat = _make_material(Color(0.66, 0.53, 0.25), 0.46, 0.62, 0.20)
	_brass_spent_mat = _make_material(Color(0.26, 0.20, 0.13), 0.25, 0.80, 0.15)
	var sight_tip := _make_material(Color(0.72, 0.70, 0.64), 0.10, 0.75, 0.20)

	# --- Receiver / Frame ---
	# Top strap above the cylinder window
	_add_box(_mesh_root, "TopStrap", Vector3(0.020, 0.0085, 0.072), Vector3(0.0, 0.036, 0.003), blued_steel)
	# Rear recoil shield / standing breech
	_add_box(_mesh_root, "RecoilShield", Vector3(0.029, 0.041, 0.015), Vector3(0.0, 0.014, 0.037), blued_steel)
	# Rounded shield flanks
	_add_cylinder(_mesh_root, "RecoilShieldRound", 0.0165, 0.013, Vector3(0.0, 0.015, 0.036), blued_steel, Vector3(PI * 0.5, 0.0, 0.0), 14)
	# Lower frame rail under cylinder
	_add_box(_mesh_root, "LowerFrame", Vector3(0.020, 0.014, 0.068), Vector3(0.0, -0.011, 0.005), blued_steel)
	# Front frame yoke bridge
	_add_box(_mesh_root, "FrontBridge", Vector3(0.021, 0.043, 0.014), Vector3(0.0, 0.013, -0.031), blued_steel)
	# Rear grip tang backstrap
	_add_box(_mesh_root, "Backstrap", Vector3(0.019, 0.026, 0.022), Vector3(0.0, 0.009, 0.050), dark_steel, Vector3(-0.22, 0.0, 0.0))

	# --- Rotating 6-Shot Cylinder on Swing-Out Crane ---
	_cylinder_crane_pivot = Node3D.new()
	_cylinder_crane_pivot.name = "CylinderCranePivot"
	_cylinder_crane_pivot.position = CRANE_CLOSED_POS
	_mesh_root.add_child(_cylinder_crane_pivot)

	_cylinder_pivot = Node3D.new()
	_cylinder_pivot.name = "CylinderPivot"
	_cylinder_pivot.position = Vector3(0.011, 0.0225, 0.0)
	_cylinder_crane_pivot.add_child(_cylinder_pivot)

	_add_cylinder(_cylinder_pivot, "CylinderBody", 0.0175, 0.042, Vector3.ZERO, blued_steel, Vector3(PI * 0.5, 0.0, 0.0), 18)
	_add_cylinder(_cylinder_pivot, "CylinderPin", 0.0045, 0.052, Vector3(0.0, 0.0, -0.004), dark_steel, Vector3(PI * 0.5, 0.0, 0.0), 10)

	_rim_meshes.clear()
	for i in 6:
		var angle: float = (TAU / 6.0) * float(i)
		var flute_offset := Vector3(cos(angle) * 0.0168, sin(angle) * 0.0168, 0.002)
		_add_cylinder(_cylinder_pivot, "Flute_%d" % i, 0.0032, 0.028, flute_offset, dark_steel, Vector3(PI * 0.5, 0.0, 0.0), 6)

		var rim_angle: float = angle + (TAU / 12.0)
		var rim_offset := Vector3(cos(rim_angle) * 0.0102, sin(rim_angle) * 0.0102, 0.0215)
		var rim: MeshInstance3D = _add_cylinder(_cylinder_pivot, "Rim_%d" % i, 0.0042, 0.0025, rim_offset, _brass_loaded_mat, Vector3(PI * 0.5, 0.0, 0.0), 8)
		_rim_meshes.append(rim)

	# --- 4-inch Barrel, Top Rib & Underlug / Ejector Shroud ---
	_add_cylinder(_mesh_root, "Barrel", 0.0088, 0.118, Vector3(0.0, 0.026, -0.095), blued_steel, Vector3(PI * 0.5, 0.0, 0.0), 14)
	# Inner bore recess
	_add_cylinder(_mesh_root, "BarrelBore", 0.0049, 0.004, Vector3(0.0, 0.026, -0.153), dark_steel, Vector3(PI * 0.5, 0.0, 0.0), 10)
	# Ventilated-style top rib
	_add_box(_mesh_root, "BarrelRib", Vector3(0.0095, 0.0065, 0.114), Vector3(0.0, 0.0365, -0.093), dark_steel)
	# Full-length underlug housing / ejector shroud
	_add_box(_mesh_root, "Underlug", Vector3(0.0125, 0.0155, 0.094), Vector3(0.0, 0.0125, -0.083), blued_steel)
	_ejector_rod_mesh = _add_cylinder(_mesh_root, "EjectorRod", 0.0042, 0.098, Vector3(0.0, 0.0105, EJECTOR_BASE_Z), dark_steel, Vector3(PI * 0.5, 0.0, 0.0), 10)

	# --- Sights ---
	# Ramped front sight blade
	_add_box(_mesh_root, "FrontSightBase", Vector3(0.0055, 0.010, 0.019), Vector3(0.0, 0.0425, -0.141), dark_steel, Vector3(0.28, 0.0, 0.0))
	_add_box(_mesh_root, "FrontSightDot", Vector3(0.0038, 0.0032, 0.0025), Vector3(0.0, 0.045, -0.1335), sight_tip)
	# Rear notch sight ears
	_add_box(_mesh_root, "RearSightL", Vector3(0.0055, 0.0065, 0.012), Vector3(-0.0065, 0.042, 0.032), dark_steel)
	_add_box(_mesh_root, "RearSightR", Vector3(0.0055, 0.0065, 0.012), Vector3(0.0065, 0.042, 0.032), dark_steel)
	_add_box(_mesh_root, "RearSightBase", Vector3(0.019, 0.003, 0.014), Vector3(0.0, 0.0405, 0.032), dark_steel)

	# --- Trigger Guard & Trigger ---
	_add_box(_mesh_root, "GuardFront", Vector3(0.007, 0.022, 0.0045), Vector3(0.0, -0.025, -0.012), dark_steel, Vector3(-0.22, 0.0, 0.0))
	_add_box(_mesh_root, "GuardBottom", Vector3(0.007, 0.0045, 0.042), Vector3(0.0, -0.036, 0.009), dark_steel)
	_add_box(_mesh_root, "GuardRear", Vector3(0.007, 0.021, 0.0045), Vector3(0.0, -0.026, 0.030), dark_steel, Vector3(0.18, 0.0, 0.0))
	_add_box(_mesh_root, "Trigger", Vector3(0.0045, 0.019, 0.0065), Vector3(0.0, -0.022, 0.012), dark_steel, Vector3(0.28, 0.0, 0.0))

	# --- Exposed Spur Hammer ---
	_hammer_pivot = Node3D.new()
	_hammer_pivot.name = "HammerPivot"
	_hammer_pivot.position = Vector3(0.0, 0.022, 0.041)
	_mesh_root.add_child(_hammer_pivot)
	_add_box(_hammer_pivot, "HammerBody", Vector3(0.0075, 0.017, 0.010), Vector3(0.0, 0.009, 0.004), dark_steel, Vector3(-0.35, 0.0, 0.0))
	_add_box(_hammer_pivot, "HammerSpur", Vector3(0.007, 0.005, 0.015), Vector3(0.0, 0.018, 0.012), blued_steel, Vector3(0.32, 0.0, 0.0))

	# --- Angled Grip ---
	_add_box(_mesh_root, "GripCore", Vector3(0.025, 0.095, 0.039), Vector3(0.0, -0.046, 0.059), grip_wood, Vector3(-0.34, 0.0, 0.0))
	_add_box(_mesh_root, "GripPanelL", Vector3(0.005, 0.088, 0.036), Vector3(-0.013, -0.047, 0.060), grip_wood, Vector3(-0.34, 0.0, 0.0))
	_add_box(_mesh_root, "GripPanelR", Vector3(0.005, 0.088, 0.036), Vector3(0.013, -0.047, 0.060), grip_wood, Vector3(-0.34, 0.0, 0.0))
	_add_box(_mesh_root, "GripCap", Vector3(0.028, 0.009, 0.040), Vector3(0.0, -0.091, 0.075), dark_steel, Vector3(-0.34, 0.0, 0.0))
	_add_cylinder(_mesh_root, "GripMedallionL", 0.0036, 0.002, Vector3(-0.0158, -0.028, 0.054), brass_accent, Vector3(0.0, 0.0, PI * 0.5), 10)
	_add_cylinder(_mesh_root, "GripMedallionR", 0.0036, 0.002, Vector3(0.0158, -0.028, 0.054), brass_accent, Vector3(0.0, 0.0, PI * 0.5), 10)


func _build_muzzle_fx() -> void:
	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.light_color = Color(1.0, 0.60, 0.22)
	_muzzle_light.light_energy = 0.0
	_muzzle_light.light_specular = 0.22
	_muzzle_light.omni_range = Config.MUZZLE_FLASH_RANGE / VIEWMODEL_SCALE
	_muzzle_light.omni_attenuation = 1.6
	_muzzle_light.shadow_enabled = false
	_muzzle_light.light_volumetric_fog_energy = 0.22
	_muzzle_point.add_child(_muzzle_light)

	_muzzle_flash = Node3D.new()
	_muzzle_flash.name = "MuzzleFlashMesh"
	_muzzle_flash.visible = false
	_muzzle_point.add_child(_muzzle_flash)

	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	flash_mat.vertex_color_use_as_albedo = false
	flash_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	flash_mat.albedo_texture = _create_muzzle_flash_texture()
	flash_mat.albedo_color = Color(1.0, 0.92, 0.76, 0.92)

	var quad_mesh := QuadMesh.new()
	quad_mesh.size = Vector2(0.088, 0.088)

	var card_a := MeshInstance3D.new()
	card_a.mesh = quad_mesh
	card_a.material_override = flash_mat
	card_a.position = Vector3(0.0, 0.0, -0.022)
	card_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_flash.add_child(card_a)

	var card_b := MeshInstance3D.new()
	card_b.mesh = quad_mesh
	card_b.material_override = flash_mat
	card_b.position = Vector3(0.0, 0.0, -0.022)
	card_b.rotation = Vector3(0.0, 0.0, PI * 0.5)
	card_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_flash.add_child(card_b)

	var core_quad := QuadMesh.new()
	core_quad.size = Vector2(0.062, 0.095)
	var core := MeshInstance3D.new()
	core.mesh = core_quad
	core.material_override = flash_mat
	core.position = Vector3(0.0, 0.0, -0.036)
	core.rotation = Vector3(PI * 0.5, 0.0, PI * 0.25)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_flash.add_child(core)


func _create_muzzle_flash_texture() -> ImageTexture:
	# Crisp 24x24 stepped pixel-art asymmetric star burst matching 640x360 visuals.
	var size: int = 24
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center: float = (float(size) - 1.0) * 0.5
	var max_r: float = float(size) * 0.48
	for y in size:
		for x in size:
			var dx: float = (float(x) - center) / max_r
			var dy: float = (float(y) - center) / max_r
			var dist: float = sqrt(dx * dx + dy * dy)
			var angle: float = atan2(dy, dx)
			var spike_a: float = pow(absf(cos(angle * 2.5 + 0.35)), 5.0)
			var spike_b: float = pow(absf(cos(angle * 4.0 - 0.60)), 7.0)
			var rough: float = float((x * 13 + y * 29) % 7) * 0.015 - 0.045
			var reach: float = 0.24 + 0.52 * spike_a + 0.24 * spike_b + rough
			if dist < 0.22:
				img.set_pixel(x, y, Color(1.0, 0.94, 0.72, 1.0))
			elif dist < reach * 0.58:
				img.set_pixel(x, y, Color(1.0, 0.68, 0.22, 0.95))
			elif dist < reach:
				img.set_pixel(x, y, Color(0.92, 0.34, 0.06, 0.85))
			else:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	return ImageTexture.create_from_image(img)


# Future v2 hook: swap procedural geometry for an external .glb scene root.
func replace_visual_mesh(scene_root: Node3D) -> void:
	for child in _mesh_root.get_children():
		child.queue_free()
	_cylinder_crane_pivot = null
	_cylinder_pivot = null
	_ejector_rod_mesh = null
	_hammer_pivot = null
	_rim_meshes.clear()
	if is_instance_valid(scene_root):
		_mesh_root.add_child(scene_root)


func _chamber_local_angle(idx: int) -> float:
	var wrapped: int = posmod(idx, Config.CYLINDER_CAPACITY)
	return (TAU / float(Config.CYLINDER_CAPACITY)) * float(wrapped) + (TAU / 12.0)


func _target_rot_z_for_closed_chamber(idx: int) -> float:
	return CLOSED_TOP_ANGLE - _chamber_local_angle(idx)


func _target_rot_z_for_open_chamber(idx: int) -> float:
	return OPEN_LOAD_FRAME_ANGLE - CRANE_OPEN_ROT_Z - _chamber_local_angle(idx)


func _rotate_cylinder_to(target_angle: float, duration: float, prefer_clockwise: bool = false) -> void:
	if not is_instance_valid(_cylinder_pivot):
		return
	if _cylinder_tween and _cylinder_tween.is_valid():
		_cylinder_tween.kill()
	var delta_angle: float = wrapf(target_angle - _cylinder_angle, -PI, PI)
	if prefer_clockwise and delta_angle > 0.01 and absf(delta_angle - PI) < 0.15:
		delta_angle -= TAU
	_cylinder_angle += delta_angle
	_cylinder_tween = create_tween()
	_cylinder_tween.tween_property(_cylinder_pivot, "rotation:z", _cylinder_angle, maxf(0.05, duration)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func sync_chambers(chambers: Array[int], cylinder_index: int = -1, snap_angle: bool = false) -> void:
	for i in _rim_meshes.size():
		var rim: MeshInstance3D = _rim_meshes[i]
		if not is_instance_valid(rim):
			continue
		var state: int = chambers[i] if i < chambers.size() else 0
		if state == 0:  # EMPTY
			rim.visible = false
		elif state == 1:  # LOADED
			rim.visible = true
			rim.material_override = _brass_loaded_mat
		else:  # SPENT
			rim.visible = true
			rim.material_override = _brass_spent_mat

	if snap_angle and cylinder_index >= 0 and is_instance_valid(_cylinder_pivot):
		if _cylinder_tween and _cylinder_tween.is_valid():
			_cylinder_tween.kill()
		_cylinder_angle = _target_rot_z_for_closed_chamber(cylinder_index)
		_cylinder_pivot.rotation.z = _cylinder_angle


func play_dry_fire(next_chamber_idx: int = -1) -> void:
	if _hammer_tween and _hammer_tween.is_valid():
		_hammer_tween.kill()
	if is_instance_valid(_hammer_pivot):
		_hammer_tween = create_tween()
		_hammer_tween.tween_property(_hammer_pivot, "rotation:x", -0.65, 0.018).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		_hammer_tween.tween_property(_hammer_pivot, "rotation:x", 0.0, 0.11).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if next_chamber_idx >= 0:
		_rotate_cylinder_to(_target_rot_z_for_closed_chamber(next_chamber_idx), 0.08, true)
	elif is_instance_valid(_cylinder_pivot):
		if _cylinder_tween and _cylinder_tween.is_valid():
			_cylinder_tween.kill()
		_cylinder_angle -= TAU / float(Config.CYLINDER_CAPACITY)
		_cylinder_tween = create_tween()
		_cylinder_tween.tween_property(_cylinder_pivot, "rotation:z", _cylinder_angle, 0.08).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()
	_recoil_tween = create_tween()
	_recoil_tween.set_parallel(true)
	_recoil_tween.tween_property(_recoil_pivot, "position", Vector3(0.0, -0.0085, -0.011) * VIEWMODEL_SCALE, 0.028).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(-0.075, 0.0, 0.025), 0.028).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_recoil_tween.chain().set_parallel(true)
	_recoil_tween.tween_property(_recoil_pivot, "position", Vector3.ZERO, 0.095).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3.ZERO, 0.095).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func play_open_cylinder(duration: float, focus_chamber_idx: int = -1) -> void:
	var dur: float = maxf(0.08, duration)
	if _reload_pose_tween and _reload_pose_tween.is_valid():
		_reload_pose_tween.kill()
	_reload_pose_tween = create_tween()
	_reload_pose_tween.tween_property(self, "_reload_blend", 1.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if is_instance_valid(_cylinder_crane_pivot):
		if _crane_tween and _crane_tween.is_valid():
			_crane_tween.kill()
		_crane_tween = create_tween()
		_crane_tween.set_parallel(true)
		_crane_tween.tween_property(_cylinder_crane_pivot, "position", CRANE_OPEN_POS, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_crane_tween.tween_property(_cylinder_crane_pivot, "rotation:z", CRANE_OPEN_ROT_Z, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	if focus_chamber_idx >= 0:
		_rotate_cylinder_to(_target_rot_z_for_open_chamber(focus_chamber_idx), dur * 0.9, false)


func play_close_cylinder(duration: float, target_chamber_idx: int = -1) -> void:
	var dur: float = maxf(0.08, duration)
	if is_instance_valid(_cylinder_crane_pivot):
		if _crane_tween and _crane_tween.is_valid():
			_crane_tween.kill()
		_crane_tween = create_tween()
		_crane_tween.set_parallel(true)
		_crane_tween.tween_property(_cylinder_crane_pivot, "position", CRANE_CLOSED_POS, dur * 0.72).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		_crane_tween.tween_property(_cylinder_crane_pivot, "rotation:z", 0.0, dur * 0.72).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)

	if target_chamber_idx >= 0:
		_rotate_cylinder_to(_target_rot_z_for_closed_chamber(target_chamber_idx), dur * 0.75, false)

	if _reload_pose_tween and _reload_pose_tween.is_valid():
		_reload_pose_tween.kill()
	_reload_pose_tween = create_tween()
	_reload_pose_tween.tween_property(self, "_reload_blend", 0.0, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()
	_recoil_tween = create_tween()
	_recoil_tween.tween_property(_recoil_pivot, "rotation:z", 0.11, dur * 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "rotation:z", 0.0, dur * 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func play_bulk_eject(duration: float) -> void:
	var dur: float = maxf(0.14, duration)
	if is_instance_valid(_ejector_rod_mesh):
		if _ejector_tween and _ejector_tween.is_valid():
			_ejector_tween.kill()
		_ejector_tween = create_tween()
		_ejector_tween.tween_property(_ejector_rod_mesh, "position:z", EJECTOR_PUSH_Z, dur * 0.34).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		_ejector_tween.tween_property(_ejector_rod_mesh, "position:z", EJECTOR_BASE_Z, dur * 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()
	_recoil_tween = create_tween()
	_recoil_tween.set_parallel(true)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(0.42, -0.06, 0.08), dur * 0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "position", Vector3(0.0, 0.015, 0.018) * VIEWMODEL_SCALE, dur * 0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_recoil_tween.chain().set_parallel(true)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3.ZERO, dur * 0.60).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "position", Vector3.ZERO, dur * 0.60).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func play_insert_round(duration: float, chamber_idx: int, fumbled: bool) -> void:
	var dur: float = maxf(0.14, duration)
	if chamber_idx >= 0:
		_rotate_cylinder_to(_target_rot_z_for_open_chamber(chamber_idx), dur * 0.45, true)

	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()
	_recoil_tween = create_tween()
	if fumbled:
		_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(-0.08, 0.09, -0.14), dur * 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(0.07, -0.07, 0.11), dur * 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_recoil_tween.tween_property(_recoil_pivot, "position", Vector3(0.0, -0.016, 0.012) * VIEWMODEL_SCALE, dur * 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3.ZERO, dur * 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_recoil_tween.parallel().tween_property(_recoil_pivot, "position", Vector3.ZERO, dur * 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_recoil_tween.set_parallel(true)
		_recoil_tween.tween_property(_recoil_pivot, "position", Vector3(0.0, -0.012, 0.010) * VIEWMODEL_SCALE, dur * 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(-0.06, 0.03, -0.05), dur * 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_recoil_tween.chain().set_parallel(true)
		_recoil_tween.tween_property(_recoil_pivot, "position", Vector3.ZERO, dur * 0.52).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3.ZERO, dur * 0.52).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func play_swap_round(duration: float, chamber_idx: int, fumbled: bool) -> void:
	var dur: float = maxf(0.18, duration)
	if chamber_idx >= 0:
		_rotate_cylinder_to(_target_rot_z_for_open_chamber(chamber_idx), dur * 0.48, true)

	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()
	_recoil_tween = create_tween()
	# Quick casing flick-out then round press-in (with slip jolt on fumble).
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(0.18, -0.06, 0.09), dur * 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if fumbled:
		_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(-0.09, 0.11, -0.15), dur * 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(0.06, -0.05, 0.09), dur * 0.18).set_trans(Tween.TRANS_SINE)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(-0.08, 0.03, -0.05), dur * 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3.ZERO, dur * 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func play_eject_one(duration: float, chamber_idx: int) -> void:
	var dur: float = maxf(0.12, duration)
	if chamber_idx >= 0:
		_rotate_cylinder_to(_target_rot_z_for_open_chamber(chamber_idx), dur * 0.45, true)
	if is_instance_valid(_ejector_rod_mesh):
		if _ejector_tween and _ejector_tween.is_valid():
			_ejector_tween.kill()
		_ejector_tween = create_tween()
		_ejector_tween.tween_property(_ejector_rod_mesh, "position:z", EJECTOR_PUSH_Z * 0.85, dur * 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		_ejector_tween.tween_property(_ejector_rod_mesh, "position:z", EJECTOR_BASE_Z, dur * 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()
	_recoil_tween = create_tween()
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(0.18, -0.04, 0.06), dur * 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3.ZERO, dur * 0.52).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func reset_reload_pose() -> void:
	if _reload_pose_tween and _reload_pose_tween.is_valid():
		_reload_pose_tween.kill()
	if _crane_tween and _crane_tween.is_valid():
		_crane_tween.kill()
	if _ejector_tween and _ejector_tween.is_valid():
		_ejector_tween.kill()
	_reload_blend = 0.0
	if is_instance_valid(_cylinder_crane_pivot):
		_cylinder_crane_pivot.position = CRANE_CLOSED_POS
		_cylinder_crane_pivot.rotation = Vector3.ZERO
	if is_instance_valid(_ejector_rod_mesh):
		_ejector_rod_mesh.position.z = EJECTOR_BASE_Z


func get_draw_progress() -> float:
	return _draw_progress


func set_equipped(equipped: bool, instant: bool = false) -> void:
	_is_equipped = equipped
	if _draw_tween and _draw_tween.is_valid():
		_draw_tween.kill()

	if instant:
		_draw_progress = 1.0 if equipped else 0.0
		visible = equipped
		if not equipped:
			_reset_transient_fx()
		_apply_pose(Vector3.ZERO, Vector3.ZERO)
		return

	if equipped:
		visible = true
		_draw_tween = create_tween()
		_draw_tween.tween_property(self, "_draw_progress", 1.0, EQUIP_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_reset_transient_fx()
		_draw_tween = create_tween()
		_draw_tween.tween_property(self, "_draw_progress", 0.0, HOLSTER_DURATION).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_draw_tween.tween_callback(func() -> void:
			if not _is_equipped:
				visible = false
		)


func play_fire(next_chamber_idx: int = -1) -> void:
	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()

	var roll_sign: float = -1.0 if randf() < 0.5 else 1.0
	_recoil_pivot.position = Vector3.ZERO
	_recoil_pivot.rotation = Vector3.ZERO

	# Sharp kick back and muzzle flip up, then weighted settle back to center.
	_recoil_tween = create_tween()
	_recoil_tween.set_parallel(true)
	_recoil_tween.tween_property(_recoil_pivot, "position", Vector3(0.0, 0.018, 0.056) * VIEWMODEL_SCALE, 0.042).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3(0.32, randf_range(-0.025, 0.025), roll_sign * 0.055), 0.042).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)

	_recoil_tween.chain().set_parallel(true)
	_recoil_tween.tween_property(_recoil_pivot, "position", Vector3.ZERO, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_recoil_tween.tween_property(_recoil_pivot, "rotation", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# Advance the 6-shot cylinder one chamber.
	if next_chamber_idx >= 0:
		_rotate_cylinder_to(_target_rot_z_for_closed_chamber(next_chamber_idx), 0.095, true)
	elif is_instance_valid(_cylinder_pivot):
		if _cylinder_tween and _cylinder_tween.is_valid():
			_cylinder_tween.kill()
		_cylinder_angle -= TAU / float(Config.CYLINDER_CAPACITY)
		_cylinder_tween = create_tween()
		_cylinder_tween.tween_property(_cylinder_pivot, "rotation:z", _cylinder_angle, 0.095).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Crisp hammer drop & reset.
	if is_instance_valid(_hammer_pivot):
		if _hammer_tween and _hammer_tween.is_valid():
			_hammer_tween.kill()
		_hammer_tween = create_tween()
		_hammer_tween.tween_property(_hammer_pivot, "rotation:x", -0.58, 0.022).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
		_hammer_tween.tween_property(_hammer_pivot, "rotation:x", 0.0, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# Muzzle flash light & additive burst.
	if _flash_tween and _flash_tween.is_valid():
		_flash_tween.kill()
	_muzzle_flash.visible = true
	_muzzle_flash.rotation = Vector3(0.0, 0.0, randf() * TAU)
	var flash_scale := randf_range(0.85, 1.25)
	_muzzle_flash.scale = Vector3(flash_scale, flash_scale, flash_scale)
	_muzzle_light.light_energy = Config.MUZZLE_FLASH_ENERGY

	_flash_tween = create_tween()
	_flash_tween.set_parallel(true)
	_flash_tween.tween_property(_muzzle_light, "light_energy", 0.0, Config.MUZZLE_FLASH_DURATION).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_flash_tween.tween_property(_muzzle_flash, "scale", Vector3(flash_scale * 0.35, flash_scale * 0.35, flash_scale * 0.35), Config.MUZZLE_FLASH_DURATION * 0.75)
	_flash_tween.chain().tween_callback(func() -> void:
		if is_instance_valid(_muzzle_flash):
			_muzzle_flash.visible = false
	)


func update_motion(delta: float, is_zoomed: bool, player_velocity: Vector3, is_on_floor: bool, stress: float = 0.0) -> void:
	if not visible and not _is_equipped:
		return

	var target_ads: float = 1.0 if is_zoomed else 0.0
	_ads_blend = lerpf(_ads_blend, target_ads, clampf(delta * 9.0, 0.0, 1.0))

	_sway_time += delta
	_tremor_time += delta
	var horiz_speed: float = Vector2(player_velocity.x, player_velocity.z).length()
	var move_factor: float = clampf(horiz_speed / 4.5, 0.0, 1.0) if is_on_floor else 0.15
	_bob_phase += delta * lerpf(1.4, 8.2, move_factor)

	var clamped_stress: float = clampf(stress, 0.0, 1.0)
	var stress_curve: float = pow(clamped_stress, Config.VIEWMODEL_STRESS_TREMOR_EXPONENT)
	var sway_mult: float = lerpf(1.0, Config.VIEWMODEL_STRESS_SWAY_MULT, stress_curve)
	var tremor_amp: float = stress_curve * lerpf(1.0, Config.VIEWMODEL_STRESS_ADS_DAMP, _ads_blend)

	var tremor_pos := Vector3(
		sin(_tremor_time * 37.0) * 0.6 + sin(_tremor_time * 53.0) * 0.4,
		cos(_tremor_time * 41.0) * 0.6 + cos(_tremor_time * 59.0) * 0.4,
		0.0
	) * Config.VIEWMODEL_STRESS_TREMOR_POS * tremor_amp

	var tremor_rot := Vector3(
		sin(_tremor_time * 43.0) * 0.65 + cos(_tremor_time * 61.0) * 0.35,
		cos(_tremor_time * 39.0) * 0.65 + sin(_tremor_time * 55.0) * 0.35,
		sin(_tremor_time * 31.0) * 0.5
	) * Config.VIEWMODEL_STRESS_TREMOR_ROT * tremor_amp

	var bob_amp: float = lerpf(1.0, 0.35, _ads_blend)
	var offset := (Vector3(
		cos(_bob_phase * 0.5) * 0.0055 * move_factor * bob_amp + sin(_sway_time * 1.1) * 0.0018 * bob_amp * sway_mult,
		absf(sin(_bob_phase * 0.5)) * -0.006 * move_factor * bob_amp + cos(_sway_time * 1.7) * 0.0022 * bob_amp * sway_mult,
		0.0
	) + tremor_pos) * VIEWMODEL_SCALE
	var rot_offset := Vector3(
		sin(_sway_time * 1.3) * 0.005 * bob_amp * sway_mult,
		cos(_sway_time * 0.9) * 0.006 * bob_amp * sway_mult,
		sin(_bob_phase * 0.5) * 0.012 * move_factor * bob_amp
	) + tremor_rot
	_apply_pose(offset, rot_offset)


func _apply_pose(motion_pos: Vector3, motion_rot: Vector3) -> void:
	var base_pos: Vector3 = HIP_POS.lerp(ADS_POS, _ads_blend)
	var base_rot: Vector3 = HIP_ROT.lerp(ADS_ROT, _ads_blend)
	var active_pos: Vector3 = base_pos.lerp(RELOAD_POS, _reload_blend) + motion_pos
	var active_rot: Vector3 = base_rot.lerp(RELOAD_ROT, _reload_blend) + motion_rot
	var holstered_pos: Vector3 = active_pos + HOLSTER_OFFSET
	var holstered_rot: Vector3 = active_rot + HOLSTER_ROT

	position = holstered_pos.lerp(active_pos, _draw_progress)
	rotation = holstered_rot.lerp(active_rot, _draw_progress)


func _reset_transient_fx() -> void:
	if _muzzle_light:
		_muzzle_light.light_energy = 0.0
	if _muzzle_flash:
		_muzzle_flash.visible = false
	if _recoil_tween and _recoil_tween.is_valid():
		_recoil_tween.kill()
	if _recoil_pivot:
		_recoil_pivot.position = Vector3.ZERO
		_recoil_pivot.rotation = Vector3.ZERO
	reset_reload_pose()
