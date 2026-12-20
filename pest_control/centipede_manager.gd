extends Node

# Duck-typed centipede discovery, Layer 16 Area3D hitbox injection, two-pass
# hitscan raycasting, diegetic ash/ichor impact bursts, segment flinch, and
# persistent articulated Jolt RigidBody3D ragdoll corpses on lethal hits.
# Zero static references to game-defined class_name types.

const Config = preload("res://pest_control/config.gd")

# { centipede_id: { "centipede": Node3D, "hitboxes": Array[Area3D], "section_links": Array[Dictionary] } }
var _tracked: Dictionary = {}
# Array of { "centipede": Node3D, "pathfinder": Node, "elapsed": float }
var _pending_free_queue: Array[Dictionary] = []
# Array of { "root": Node3D, "bodies": Array[RigidBody3D], "joints": Array[Joint3D], "elapsed": float, "settled_time": float }
var _active_corpses: Array[Dictionary] = []

var _ash_material: StandardMaterial3D
var _ichor_material: StandardMaterial3D
var _spark_material: StandardMaterial3D
var _ash_mesh: BoxMesh
var _ichor_mesh: BoxMesh
var _spark_mesh: BoxMesh


func _ready() -> void:
	name = "PestControlCentipedeManager"
	_init_vfx_resources()


func _init_vfx_resources() -> void:
	_ash_material = StandardMaterial3D.new()
	_ash_material.albedo_color = Color(0.24, 0.22, 0.20, 1.0)
	_ash_material.roughness = 0.98
	_ash_material.metallic = 0.0
	_ash_material.metallic_specular = 0.05
	_ash_material.emission_enabled = true
	_ash_material.emission = Color(0.11, 0.10, 0.09, 1.0)
	_ash_material.emission_energy_multiplier = 0.22

	_ichor_material = StandardMaterial3D.new()
	_ichor_material.albedo_color = Color(0.19, 0.045, 0.03, 1.0)
	_ichor_material.roughness = 0.55
	_ichor_material.metallic = 0.1
	_ichor_material.metallic_specular = 0.15
	_ichor_material.emission_enabled = true
	_ichor_material.emission = Color(0.10, 0.025, 0.015, 1.0)
	_ichor_material.emission_energy_multiplier = 0.25

	_spark_material = StandardMaterial3D.new()
	_spark_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spark_material.albedo_color = Color(0.95, 0.70, 0.34, 1.0)

	_ash_mesh = BoxMesh.new()
	_ash_mesh.size = Vector3(0.055, 0.022, 0.075)
	_ash_mesh.material = _ash_material

	_ichor_mesh = BoxMesh.new()
	_ichor_mesh.size = Vector3(0.032, 0.024, 0.095)
	_ichor_mesh.material = _ichor_material

	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(0.018, 0.018, 0.11)
	_spark_mesh.material = _spark_material


func on_node_added(node: Node) -> void:
	if _is_centipede_node(node):
		_try_hook_centipede(node)


func sync_centipedes() -> void:
	var game: Node = get_node_or_null("/root/Game")
	if game != null and "centipedes" in game:
		var list: Variant = game.get("centipedes")
		if list is Array:
			for candidate in list:
				if candidate is Node and is_instance_valid(candidate) and _is_centipede_node(candidate):
					_try_hook_centipede(candidate)

	var scene: Node = get_tree().current_scene
	if scene != null:
		for child in scene.get_children():
			if _is_centipede_node(child):
				_try_hook_centipede(child)


func _is_centipede_node(node: Node) -> bool:
	return node is Node3D and "_body_sections" in node and "head_offset_node" in node


func _try_hook_centipede(centipede: Node) -> void:
	if not is_instance_valid(centipede) or not centipede.is_inside_tree():
		return
	if bool(centipede.get_meta(Config.META_DEAD, false)):
		return
	if bool(centipede.get_meta(Config.META_HOOKED, false)):
		return

	var head_offset: Variant = centipede.get("head_offset_node")
	var body_sections: Variant = centipede.get("_body_sections")
	if not (head_offset is Node3D and is_instance_valid(head_offset)):
		return
	if not (body_sections is Array and body_sections.size() > 0):
		return

	centipede.set_meta(Config.META_HOOKED, true)
	var rolled_hp: int = randi_range(Config.CENTIPEDE_MIN_HP, Config.CENTIPEDE_MAX_HP)
	centipede.set_meta(Config.META_HP, rolled_hp)
	centipede.set_meta(Config.META_DEAD, false)

	var hitboxes: Array[Area3D] = []
	var section_links: Array[Dictionary] = []

	# 1. Head hitbox (parented under HeadOffsetNode so it tracks head aiming).
	var head_area := _create_hitbox_area("PestControlHeadHitbox", centipede, "head", head_offset)
	_add_box_shape(head_area, Vector3(4.3, 3.6, 5.2), Vector3(0.0, 0.25, -1.65))
	_add_sphere_shape(head_area, 2.0, Vector3(0.0, -0.4, 0.8))
	head_offset.add_child(head_area)
	hitboxes.append(head_area)

	# 2. Collar / neck body hitbox on the centipede root.
	var collar_area := _create_hitbox_area("PestControlCollarHitbox", centipede, "body", centipede)
	_add_sphere_shape(collar_area, 2.1, Vector3(0.0, 0.2, 3.4))
	centipede.add_child(collar_area)
	hitboxes.append(collar_area)

	# 3. Trailing body segments (including rear butt mesh when present).
	for sec in body_sections:
		if sec == null or not ("root" in sec):
			continue
		var sec_root: Variant = sec.get("root")
		if not (sec_root is Node3D and is_instance_valid(sec_root)):
			continue
		var sec_area := _create_hitbox_area("PestControlBodyHitbox", centipede, "body", sec_root)
		_add_sphere_shape(sec_area, 2.15, Vector3(0.0, 0.3, 0.3))
		if sec_root.has_node("Monster_Butt2"):
			_add_sphere_shape(sec_area, 2.1, Vector3(0.0, 0.7, 2.5))
		sec_area.monitorable = sec_root.visible
		sec_root.add_child(sec_area)
		hitboxes.append(sec_area)
		section_links.append({
			"area": sec_area,
			"section_root": sec_root,
		})

	_tracked[centipede.get_instance_id()] = {
		"centipede": centipede,
		"hitboxes": hitboxes,
		"section_links": section_links,
	}


func _create_hitbox_area(area_name: String, centipede: Node, hit_zone: String, section_root: Node) -> Area3D:
	var area := Area3D.new()
	area.name = area_name
	area.collision_layer = Config.HITBOX_COLLISION_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.set_meta(Config.META_CENTIPEDE, centipede)
	area.set_meta(Config.META_HIT_ZONE, hit_zone)
	area.set_meta(Config.META_SECTION_ROOT, section_root)
	return area


func _add_box_shape(area: Area3D, size: Vector3, offset: Vector3) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = offset
	area.add_child(col)


func _add_sphere_shape(area: Area3D, radius: float, offset: Vector3) -> void:
	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = radius
	col.shape = shape
	col.position = offset
	area.add_child(col)


func _physics_process(delta: float) -> void:
	_sync_tracked_hitboxes()
	_process_pending_frees(delta)
	_process_active_corpses(delta)


func _sync_tracked_hitboxes() -> void:
	var stale_ids: Array = []
	for cid in _tracked.keys():
		var entry: Dictionary = _tracked[cid]
		var centipede: Variant = entry["centipede"]
		if not is_instance_valid(centipede) or not centipede.is_inside_tree():
			stale_ids.append(cid)
			continue
		if bool(centipede.get_meta(Config.META_DEAD, false)):
			stale_ids.append(cid)
			continue
		var links: Array = entry["section_links"]
		for link in links:
			var area: Variant = link["area"]
			var sec_root: Variant = link["section_root"]
			if is_instance_valid(area) and is_instance_valid(sec_root):
				area.monitorable = sec_root.visible
	for cid in stale_ids:
		_tracked.erase(cid)


func _process_pending_frees(delta: float) -> void:
	var i: int = _pending_free_queue.size() - 1
	while i >= 0:
		var item: Dictionary = _pending_free_queue[i]
		var centipede: Variant = item["centipede"]
		if not is_instance_valid(centipede):
			_pending_free_queue.remove_at(i)
			i -= 1
			continue

		item["elapsed"] = float(item["elapsed"]) + delta
		var pf: Variant = item["pathfinder"]
		var pf_busy: bool = false
		if pf != null and is_instance_valid(pf) and "path_finding_in_progress" in pf:
			pf_busy = bool(pf.get("path_finding_in_progress"))

		if (not pf_busy and float(item["elapsed"]) >= 0.25) or float(item["elapsed"]) >= 10.0:
			centipede.queue_free()
			_pending_free_queue.remove_at(i)
		i -= 1


func _process_active_corpses(delta: float) -> void:
	var i: int = _active_corpses.size() - 1
	while i >= 0:
		var corpse: Dictionary = _active_corpses[i]
		var root: Variant = corpse["root"]
		if not is_instance_valid(root) or not root.is_inside_tree():
			_active_corpses.remove_at(i)
			i -= 1
			continue

		var elapsed: float = float(corpse["elapsed"]) + delta
		corpse["elapsed"] = elapsed

		var bodies: Array = corpse["bodies"]
		var all_calm: bool = true
		var valid_body_count: int = 0
		for b in bodies:
			if not is_instance_valid(b):
				continue
			valid_body_count += 1
			if not b.sleeping and (b.linear_velocity.length() > Config.CORPSE_SETTLE_SPEED_THRESHOLD or b.angular_velocity.length() > Config.CORPSE_SETTLE_ANGULAR_THRESHOLD):
				all_calm = false
				break

		if valid_body_count == 0:
			_active_corpses.remove_at(i)
			i -= 1
			continue

		var settled_time: float = float(corpse["settled_time"])
		if all_calm:
			settled_time += delta
		else:
			settled_time = 0.0
		corpse["settled_time"] = settled_time

		if settled_time >= Config.CORPSE_SETTLE_HOLD_SEC or elapsed >= Config.CORPSE_MAX_ACTIVE_SEC:
			_freeze_corpse(corpse)
			_active_corpses.remove_at(i)

		i -= 1


func _freeze_corpse(corpse: Dictionary) -> void:
	var bodies: Array = corpse["bodies"]
	for b in bodies:
		if is_instance_valid(b):
			b.linear_velocity = Vector3.ZERO
			b.angular_velocity = Vector3.ZERO
			b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
			b.freeze = true
	var joints: Array = corpse["joints"]
	for j in joints:
		if is_instance_valid(j):
			j.queue_free()
	joints.clear()


func cast_shot(camera: Camera3D, shot_direction: Vector3 = Vector3.ZERO) -> Dictionary:
	if not is_instance_valid(camera) or not camera.is_inside_tree():
		return { "hit": false }
	var world_3d: World3D = camera.get_world_3d()
	if world_3d == null:
		return { "hit": false }

	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var from: Vector3 = camera.global_position
	var dir: Vector3 = shot_direction.normalized() if shot_direction.length_squared() > 0.0001 else -camera.global_basis.z.normalized()
	var to: Vector3 = from + dir * Config.MAX_RANGE

	# Pass 1: World geometry blocker (prevents shooting through walls/ledges).
	var world_query := PhysicsRayQueryParameters3D.create(from, to, Config.WORLD_COLLISION_MASK)
	world_query.collide_with_bodies = true
	world_query.collide_with_areas = false
	var world_hit: Dictionary = space_state.intersect_ray(world_query)
	if world_hit.size() > 0:
		to = world_hit["position"]

	# Pass 2: Centipede Layer 16 hitboxes clamped to wall distance.
	var hitbox_query := PhysicsRayQueryParameters3D.create(from, to, Config.HITBOX_COLLISION_LAYER)
	hitbox_query.collide_with_bodies = false
	hitbox_query.collide_with_areas = true
	hitbox_query.hit_from_inside = true
	var hitbox_hit: Dictionary = space_state.intersect_ray(hitbox_query)

	if hitbox_hit.size() == 0:
		return {
			"hit": false,
			"world_hit": world_hit,
			"direction": dir,
		}

	var collider: Variant = hitbox_hit["collider"]
	if not (collider is Area3D and is_instance_valid(collider)):
		return { "hit": false, "world_hit": world_hit, "direction": dir }

	var centipede: Variant = collider.get_meta(Config.META_CENTIPEDE, null)
	if not is_instance_valid(centipede) or bool(centipede.get_meta(Config.META_DEAD, false)):
		return { "hit": false, "world_hit": world_hit, "direction": dir }

	var hit_pos: Vector3 = hitbox_hit["position"]
	var hit_normal: Vector3 = hitbox_hit.get("normal", -dir)
	if hit_normal.length_squared() < 0.001:
		hit_normal = -dir

	return {
		"hit": true,
		"centipede": centipede,
		"hit_zone": str(collider.get_meta(Config.META_HIT_ZONE, "body")),
		"section_root": collider.get_meta(Config.META_SECTION_ROOT, null),
		"position": hit_pos,
		"normal": hit_normal.normalized(),
		"direction": dir,
	}


func apply_hit(hit_info: Dictionary) -> Dictionary:
	var centipede: Variant = hit_info.get("centipede", null)
	if not is_instance_valid(centipede) or bool(centipede.get_meta(Config.META_DEAD, false)):
		return { "is_headshot": false, "is_kill": false, "remaining_hp": 0 }

	var is_headshot: bool = str(hit_info.get("hit_zone", "body")) == "head"
	var damage: int = Config.HEADSHOT_DAMAGE if is_headshot else Config.BODY_SHOT_DAMAGE
	var current_hp: int = int(centipede.get_meta(Config.META_HP, Config.CENTIPEDE_MAX_HP))
	var remaining_hp: int = maxi(0, current_hp - damage)
	centipede.set_meta(Config.META_HP, remaining_hp)

	var is_kill: bool = remaining_hp <= 0
	var is_nonlethal_headshot: bool = is_headshot and not is_kill
	_spawn_impact_burst(hit_info["position"], hit_info["normal"], is_headshot, is_nonlethal_headshot)

	if is_kill:
		_kill_centipede(centipede, hit_info, is_headshot)
	else:
		_flinch_struck_part(centipede, hit_info, is_headshot, is_nonlethal_headshot)

	return {
		"is_headshot": is_headshot,
		"is_nonlethal_headshot": is_nonlethal_headshot,
		"is_kill": is_kill,
		"remaining_hp": remaining_hp,
	}


func _spawn_impact_burst(pos: Vector3, normal: Vector3, is_headshot: bool, is_nonlethal_headshot: bool = false) -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return

	var burst_root := Node3D.new()
	burst_root.name = "PestControlImpactFX"
	scene.add_child(burst_root)
	burst_root.global_position = pos

	var up_ref := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	burst_root.global_basis = Basis.looking_at(-normal, up_ref)

	# Angular dark ash / chitin flakes (crisp splinters at point-blank range).
	var ash := CPUParticles3D.new()
	ash.emitting = false
	ash.one_shot = true
	ash.explosiveness = 0.95
	ash.amount = (46 if is_nonlethal_headshot else 38) if is_headshot else 20
	ash.lifetime = 0.82 if is_nonlethal_headshot else (0.76 if is_headshot else 0.58)
	ash.mesh = _ash_mesh
	ash.direction = Vector3(0.0, 0.25, -1.0)
	ash.spread = (82.0 if is_nonlethal_headshot else 74.0) if is_headshot else 52.0
	ash.gravity = Vector3(0.0, -9.5, 0.0)
	ash.initial_velocity_min = 3.5 if is_headshot else 2.4
	ash.initial_velocity_max = 12.0 if is_headshot else 6.8
	ash.angle_min = -180.0
	ash.angle_max = 180.0
	ash.angular_velocity_min = -18.0
	ash.angular_velocity_max = 18.0
	ash.scale_amount_min = 0.55 if is_headshot else 0.45
	ash.scale_amount_max = 1.25 if is_headshot else 0.95
	ash.damping_min = 1.4
	ash.damping_max = 3.2
	burst_root.add_child(ash)
	ash.emitting = true

	# Jagged dark ichor / chitin splinters
	var ichor := CPUParticles3D.new()
	ichor.emitting = false
	ichor.one_shot = true
	ichor.explosiveness = 0.96
	ichor.amount = (38 if is_nonlethal_headshot else 30) if is_headshot else 14
	ichor.lifetime = 0.78 if is_nonlethal_headshot else (0.72 if is_headshot else 0.55)
	ichor.mesh = _ichor_mesh
	ichor.direction = Vector3(0.0, 0.35, -1.0)
	ichor.spread = (84.0 if is_nonlethal_headshot else 78.0) if is_headshot else 58.0
	ichor.gravity = Vector3(0.0, -15.5, 0.0)
	ichor.initial_velocity_min = 4.0 if is_headshot else 2.6
	ichor.initial_velocity_max = 12.0 if is_headshot else 7.4
	ichor.angle_min = -180.0
	ichor.angle_max = 180.0
	ichor.angular_velocity_min = -22.0
	ichor.angular_velocity_max = 22.0
	ichor.scale_amount_min = 0.55 if is_headshot else 0.45
	ichor.scale_amount_max = 1.20 if is_headshot else 0.90
	burst_root.add_child(ichor)
	ichor.emitting = true

	# Warm fracture slivers on headshots only.
	if is_headshot:
		var sparks := CPUParticles3D.new()
		sparks.emitting = false
		sparks.one_shot = true
		sparks.explosiveness = 1.0
		sparks.amount = 22 if is_nonlethal_headshot else 16
		sparks.lifetime = 0.26 if is_nonlethal_headshot else 0.22
		sparks.mesh = _spark_mesh
		sparks.direction = Vector3(0.0, 0.2, -1.0)
		sparks.spread = 75.0
		sparks.gravity = Vector3(0.0, -12.0, 0.0)
		sparks.initial_velocity_min = 5.5
		sparks.initial_velocity_max = 12.5
		sparks.scale_amount_min = 0.45
		sparks.scale_amount_max = 0.95
		burst_root.add_child(sparks)
		sparks.emitting = true

	# Brief world-space flash illuminating the struck carapace in dark arenas.
	var impact_light := OmniLight3D.new()
	impact_light.light_color = Color(0.95, 0.65, 0.32) if is_headshot else Color(0.72, 0.62, 0.50)
	impact_light.light_energy = (1.35 if is_nonlethal_headshot else 1.05) if is_headshot else 0.35
	impact_light.light_specular = 0.20
	impact_light.omni_range = (5.6 if is_nonlethal_headshot else 5.0) if is_headshot else 3.5
	impact_light.shadow_enabled = false
	impact_light.light_volumetric_fog_energy = 0.25
	burst_root.add_child(impact_light)
	var light_tw: Tween = impact_light.create_tween()
	light_tw.tween_property(impact_light, "light_energy", 0.0, 0.095).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)

	var cleanup_timer: SceneTreeTimer = get_tree().create_timer(1.1)
	cleanup_timer.timeout.connect(func() -> void:
		if is_instance_valid(burst_root):
			burst_root.queue_free()
	)


func _flinch_struck_part(centipede: Node, hit_info: Dictionary, is_headshot: bool, is_nonlethal_headshot: bool = false) -> void:
	# Flinch child visual nodes rather than section.root, because the game's
	# _process() overwrites section.root.global_position/rotation every frame.
	var targets: Array[Node3D] = []
	var sec_root: Variant = hit_info.get("section_root", null)
	if is_headshot:
		var head_offset: Variant = centipede.get("head_offset_node")
		if head_offset is Node3D and is_instance_valid(head_offset):
			for child_name in ["Monster_Head", "Monster_Head2"]:
				var n: Node = head_offset.get_node_or_null(child_name)
				if n is Node3D:
					targets.append(n)
	elif sec_root is Node3D and is_instance_valid(sec_root):
		for child_name in ["Monster_BodySection_Redesign2", "Monster_BodySection_Redesign3", "Monster_BodySection_Redesign4"]:
			var n: Node = sec_root.get_node_or_null(child_name)
			if n is Node3D:
				targets.append(n)

	var dir: Vector3 = hit_info.get("direction", Vector3.FORWARD)
	var jolt_strength: float = (0.52 if is_nonlethal_headshot else 0.40) if is_headshot else 0.28
	var twist_amp: float = (0.18 if is_nonlethal_headshot else 0.13) if is_headshot else 0.11

	for target in targets:
		if not target.is_inside_tree():
			continue
		if not target.has_meta(Config.META_BASE_TRANSFORM):
			target.set_meta(Config.META_BASE_TRANSFORM, target.transform)
		var base_xform: Transform3D = target.get_meta(Config.META_BASE_TRANSFORM)
		var parent_node: Node3D = target.get_parent() as Node3D
		var local_dir: Vector3 = Vector3.BACK
		if is_instance_valid(parent_node):
			local_dir = (parent_node.global_basis.inverse() * dir).normalized()

		var jolted_pos: Vector3 = base_xform.origin + local_dir * jolt_strength
		var jolted_basis: Basis = base_xform.basis.rotated(Vector3.UP, randf_range(-twist_amp, twist_amp)).rotated(Vector3.RIGHT, randf_range(-twist_amp * 0.85, twist_amp * 0.85))

		var tw: Tween = target.create_tween()
		tw.tween_property(target, "position", jolted_pos, 0.045).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(target, "basis", jolted_basis, 0.045).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_property(target, "position", base_xform.origin, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(target, "basis", base_xform.basis, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _kill_centipede(centipede: Node3D, hit_info: Dictionary, is_headshot: bool) -> void:
	centipede.set_meta(Config.META_DEAD, true)

	# 1. Immediately free injected hitboxes.
	var cid: int = centipede.get_instance_id()
	if _tracked.has(cid):
		var entry: Dictionary = _tracked[cid]
		for hb in entry["hitboxes"]:
			if is_instance_valid(hb):
				hb.queue_free()
		_tracked.erase(cid)

	# 2. Remove from Game.centipedes immediately to prevent dangling refs in
	# climber stress checks, checkpoint saving, and sandbox spawning.
	_unregister_from_game(centipede)

	# 3. Decrement level original centipede count so multi-centipede levels
	# (e.g. ViperPit) do not silently respawn killed centipedes.
	_decrement_world_centipede_quota()

	# 4. Build persistent articulated Jolt ragdoll while live transforms and
	# skeleton poses are still intact.
	_spawn_ragdoll_corpse(centipede, hit_info, is_headshot)

	# 5. Silence all audio loops, disable AI/IK, hide original, and defer free
	# until any in-flight pathfinder await coroutine finishes.
	_silence_and_disable_centipede(centipede)

	_pending_free_queue.append({
		"centipede": centipede,
		"pathfinder": centipede.get("_pathfinder"),
		"elapsed": 0.0,
	})


func _unregister_from_game(centipede: Node) -> void:
	var game: Node = get_node_or_null("/root/Game")
	if game == null or not ("centipedes" in game):
		return
	var list: Variant = game.get("centipedes")
	if list is Array:
		while list.has(centipede):
			list.erase(centipede)


func _decrement_world_centipede_quota() -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var env_node: Node = _find_world_environment_with_quota(scene)
	if env_node != null:
		var count: int = int(env_node.get("_original_count_of_centipedes_in_level"))
		env_node.set("_original_count_of_centipedes_in_level", count - 1)


func _find_world_environment_with_quota(node: Node) -> Node:
	if node is WorldEnvironment and "_original_count_of_centipedes_in_level" in node:
		return node
	for child in node.get_children():
		var found: Node = _find_world_environment_with_quota(child)
		if found != null:
			return found
	return null


func _spawn_ragdoll_corpse(centipede: Node3D, hit_info: Dictionary, is_headshot: bool) -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return

	var corpse_root := Node3D.new()
	corpse_root.name = "PestControlCorpse_%d" % centipede.get_instance_id()
	scene.add_child(corpse_root)

	var bodies: Array[RigidBody3D] = []
	var source_map: Array[Node] = []  # Tracks matching source root for impulse targeting
	var struck_source: Variant = hit_info.get("section_root", null)

	# --- Head segment ---
	var head_offset: Variant = centipede.get("head_offset_node")
	if head_offset is Node3D and is_instance_valid(head_offset):
		var head_rb := _create_ragdoll_body("HeadBody", 22.0, 1.45)
		corpse_root.add_child(head_rb)
		head_rb.global_transform = head_offset.global_transform
		for child_name in ["Monster_Head", "Monster_Head2"]:
			var src: Node = head_offset.get_node_or_null(child_name)
			if src is Node3D and is_instance_valid(src):
				_clone_visual_subtree(src, head_rb, head_offset.global_transform, "head")
		bodies.append(head_rb)
		source_map.append(head_offset)

	# --- Static collar / neck segment on centipede root ---
	var collar_xform: Transform3D = centipede.global_transform.translated_local(Vector3(0.0, 0.0, 3.2))
	var collar_rb := _create_ragdoll_body("CollarBody", 18.0, 1.35)
	corpse_root.add_child(collar_rb)
	collar_rb.global_transform = collar_xform
	for child_name in ["Monster_BodySection_Redesign2", "Monster_BodySection_Redesign3", "Monster_BodySection_Redesign4"]:
		var src: Node = centipede.get_node_or_null(child_name)
		if src is Node3D and is_instance_valid(src):
			_clone_visual_subtree(src, collar_rb, collar_xform)
	bodies.append(collar_rb)
	source_map.append(centipede)

	# --- Visible trailing body segments ---
	var body_sections: Variant = centipede.get("_body_sections")
	if body_sections is Array:
		var seg_idx: int = 0
		for sec in body_sections:
			if sec == null or not ("root" in sec):
				continue
			var sec_root: Variant = sec.get("root")
			if not (sec_root is Node3D and is_instance_valid(sec_root) and sec_root.visible):
				continue
			var seg_rb := _create_ragdoll_body("SegmentBody_%d" % seg_idx, 16.0, 1.30)
			corpse_root.add_child(seg_rb)
			seg_rb.global_transform = sec_root.global_transform
			for child_name in ["Monster_BodySection_Redesign2", "Monster_Leg", "Monster_Leg2", "Monster_Butt2"]:
				var src: Node = sec_root.get_node_or_null(child_name)
				if src is Node3D and is_instance_valid(src):
					var limb_mode: String = "leg" if (child_name == "Monster_Leg" or child_name == "Monster_Leg2") else "none"
					_clone_visual_subtree(src, seg_rb, sec_root.global_transform, limb_mode)
			bodies.append(seg_rb)
			source_map.append(sec_root)
			seg_idx += 1

	# --- Link consecutive segments with ConeTwistJoint3D ---
	var joints: Array[Joint3D] = []
	for i in range(bodies.size() - 1):
		var body_a: RigidBody3D = bodies[i]
		var body_b: RigidBody3D = bodies[i + 1]
		var pos_a: Vector3 = body_a.global_position
		var pos_b: Vector3 = body_b.global_position
		var diff: Vector3 = pos_b - pos_a
		var dist: float = diff.length()
		if dist < 0.1 or dist > Config.CORPSE_MAX_JOINT_LINK_DIST:
			continue

		var axis_x: Vector3 = diff / dist
		var ref_up: Vector3 = Vector3.UP if absf(axis_x.dot(Vector3.UP)) < 0.92 else Vector3.FORWARD
		var axis_z: Vector3 = axis_x.cross(ref_up).normalized()
		var axis_y: Vector3 = axis_z.cross(axis_x).normalized()

		var joint := ConeTwistJoint3D.new()
		joint.name = "Joint_%d_%d" % [i, i + 1]
		joint.exclude_nodes_from_collision = true
		joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(85.0))
		joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(65.0))
		joint.set_param(ConeTwistJoint3D.PARAM_RELAXATION, 1.0)
		corpse_root.add_child(joint)
		joint.global_transform = Transform3D(Basis(axis_x, axis_y, axis_z), (pos_a + pos_b) * 0.5)
		joint.node_a = body_a.get_path()
		joint.node_b = body_b.get_path()
		joints.append(joint)

	# --- Apply lethal knockback impulse ---
	if bodies.size() > 0:
		var hit_pos: Vector3 = hit_info.get("position", bodies[0].global_position)
		var shot_dir: Vector3 = hit_info.get("direction", Vector3.FORWARD)
		var target_idx: int = -1

		if is_headshot:
			target_idx = 0
		elif struck_source != null:
			for i in source_map.size():
				if source_map[i] == struck_source:
					target_idx = i
					break

		if target_idx < 0:
			var best_dist_sq: float = INF
			for i in bodies.size():
				var d_sq: float = bodies[i].global_position.distance_squared_to(hit_pos)
				if d_sq < best_dist_sq:
					best_dist_sq = d_sq
					target_idx = i

		var base_impulse: float = Config.HEADSHOT_KILL_IMPULSE if is_headshot else Config.BODY_KILL_IMPULSE
		var target_rb: RigidBody3D = bodies[target_idx]
		var impulse_vec: Vector3 = (shot_dir + Vector3.UP * 0.12).normalized() * base_impulse
		target_rb.apply_impulse(impulse_vec, hit_pos - target_rb.global_position)

		for neighbor_idx in [target_idx - 1, target_idx + 1]:
			if neighbor_idx >= 0 and neighbor_idx < bodies.size():
				var n_rb: RigidBody3D = bodies[neighbor_idx]
				n_rb.apply_impulse(impulse_vec * Config.ADJACENT_IMPULSE_RATIO, Vector3.ZERO)

	_active_corpses.append({
		"root": corpse_root,
		"bodies": bodies,
		"joints": joints,
		"elapsed": 0.0,
		"settled_time": 0.0,
	})


func _create_ragdoll_body(body_name: String, mass: float, radius: float) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.name = body_name
	rb.mass = mass
	# Corpses never block the player (layer 3) or snag the grapple claw (layer 2).
	rb.collision_layer = 0
	rb.collision_mask = Config.WORLD_COLLISION_MASK
	rb.can_sleep = true
	rb.linear_damp = Config.CORPSE_LINEAR_DAMP
	rb.angular_damp = Config.CORPSE_ANGULAR_DAMP

	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = radius
	col.shape = shape
	rb.add_child(col)
	return rb


func _clone_visual_subtree(src_node: Node3D, target_rb: RigidBody3D, rb_world_xform: Transform3D, limb_mode: String = "none") -> void:
	var dup: Node = src_node.duplicate(0)
	if not (dup is Node3D):
		dup.free()
		return

	# Preserve live poses on body/head (jaws/eyes), then override outstretched
	# IK limbs with curled, tucked resting poses like a dead arthropod.
	if limb_mode != "leg":
		_copy_skeleton_poses_recursive(src_node, dup)

	# Strip live IK modifiers, audio, areas, colliders, markers, scripts, etc.
	var to_free: Array[Node] = []
	_collect_strip_nodes_and_clear_scripts(dup, to_free)
	for n in to_free:
		if is_instance_valid(n):
			n.free()

	if limb_mode == "leg":
		_curl_leg_skeletons(dup)
	elif limb_mode == "head":
		_curl_head_arms(dup)

	if dup is Node3D:
		dup.top_level = false
		target_rb.add_child(dup)
		var base_local: Transform3D = rb_world_xform.affine_inverse() * src_node.global_transform
		if limb_mode == "leg":
			base_local.origin.x *= 0.55
			base_local.origin.y -= randf_range(0.15, 0.35)
			var curl_scale: float = randf_range(0.68, 0.78)
			base_local.basis = base_local.basis.scaled(Vector3(curl_scale, curl_scale, curl_scale))
			base_local.basis = base_local.basis.rotated(Vector3.BACK, randf_range(-0.75, -0.40))
			base_local.basis = base_local.basis.rotated(Vector3.RIGHT, randf_range(-0.22, 0.22))
			base_local.basis = base_local.basis.rotated(Vector3.UP, randf_range(-0.22, 0.22))
		dup.transform = base_local


func _curl_leg_skeletons(node: Node) -> void:
	if node is Skeleton3D:
		var skel: Skeleton3D = node
		skel.reset_bone_poses()
		for b in skel.get_bone_count():
			var bname: String = skel.get_bone_name(b)
			var rot: Quaternion = skel.get_bone_pose_rotation(b)
			if bname == "Leg_Root":
				var extra := Quaternion.from_euler(Vector3(randf_range(-0.25, 0.25), randf_range(-0.25, 0.25), randf_range(0.25, 0.55)))
				skel.set_bone_pose_rotation(b, rot * extra)
			elif bname == "Leg_Knee":
				var extra := Quaternion.from_euler(Vector3(randf_range(-0.20, 0.20), 0.0, randf_range(0.65, 1.15)))
				skel.set_bone_pose_rotation(b, rot * extra)
			elif bname == "Leg_Toe":
				var extra := Quaternion.from_euler(Vector3(0.0, 0.0, randf_range(0.40, 0.85)))
				skel.set_bone_pose_rotation(b, rot * extra)
	for child in node.get_children():
		_curl_leg_skeletons(child)


func _curl_head_arms(node: Node) -> void:
	if node is Skeleton3D:
		var skel: Skeleton3D = node
		for b in skel.get_bone_count():
			var bname: String = skel.get_bone_name(b)
			if bname.begins_with("Arm_"):
				var rest: Transform3D = skel.get_bone_rest(b)
				skel.set_bone_pose_position(b, rest.origin)
				skel.set_bone_pose_scale(b, rest.basis.get_scale())
				var base_rot: Quaternion = rest.basis.get_rotation_quaternion()
				if bname.contains("Middle") or bname.contains("End"):
					var curl := Quaternion.from_euler(Vector3(randf_range(0.35, 0.75), randf_range(-0.25, 0.25), randf_range(-0.35, 0.35)))
					skel.set_bone_pose_rotation(b, base_rot * curl)
				else:
					var droop := Quaternion.from_euler(Vector3(randf_range(0.20, 0.45), randf_range(-0.20, 0.20), randf_range(-0.20, 0.20)))
					skel.set_bone_pose_rotation(b, base_rot * droop)
	for child in node.get_children():
		_curl_head_arms(child)


func _copy_skeleton_poses_recursive(src: Node, dst: Node) -> void:
	if src is Skeleton3D and dst is Skeleton3D:
		var bone_count: int = mini(src.get_bone_count(), dst.get_bone_count())
		for b in bone_count:
			dst.set_bone_pose_position(b, src.get_bone_pose_position(b))
			dst.set_bone_pose_rotation(b, src.get_bone_pose_rotation(b))
			dst.set_bone_pose_scale(b, src.get_bone_pose_scale(b))

	var src_children: Array[Node] = src.get_children()
	for s_child in src_children:
		var d_child: Node = dst.get_node_or_null(NodePath(String(s_child.name)))
		if d_child != null:
			_copy_skeleton_poses_recursive(s_child, d_child)


func _collect_strip_nodes_and_clear_scripts(node: Node, to_free: Array[Node]) -> void:
	if (
		node is SkeletonModifier3D
		or node is AudioStreamPlayer3D
		or node is AudioStreamPlayer
		or node is Area3D
		or node is CollisionShape3D
		or node is Marker3D
		or node is AnimationPlayer
	):
		to_free.append(node)
		return

	if node.get_script() != null:
		node.set_script(null)
	node.set_process(false)
	node.set_physics_process(false)

	for child in node.get_children():
		_collect_strip_nodes_and_clear_scripts(child, to_free)


func _silence_and_disable_centipede(centipede: Node3D) -> void:
	# Stop head audio players.
	for prop in ["idle_sfx", "attack_sfx", "hunting_sfx", "roar_wander_sfx", "chomp_sfx"]:
		if prop in centipede:
			var player: Variant = centipede.get(prop)
			if player is AudioStreamPlayer3D and is_instance_valid(player):
				player.autoplay = false
				player.stop()

	# Stop segment footstep audio players and hide segments.
	var body_sections: Variant = centipede.get("_body_sections")
	if body_sections is Array:
		for sec in body_sections:
			if sec == null:
				continue
			if "footstep_tap_sfx" in sec:
				var tap: Variant = sec.get("footstep_tap_sfx")
				if tap is AudioStreamPlayer3D and is_instance_valid(tap):
					tap.autoplay = false
					tap.stop()
			if "root" in sec:
				var sec_root: Variant = sec.get("root")
				if sec_root is Node3D and is_instance_valid(sec_root):
					sec_root.visible = false

	# Clear AI state and stop processing on centipede + CreatureHeadIK.
	if "_current_state" in centipede:
		centipede.set("_current_state", null)
	centipede.set_process(false)
	centipede.set_physics_process(false)
	centipede.visible = false

	var head_ik: Node = centipede.get_node_or_null("CreatureHeadIK")
	if head_ik != null:
		head_ik.set_process(false)
		head_ik.set_physics_process(false)
