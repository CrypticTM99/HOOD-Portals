extends Node3D
## Stone arch gate + warpgate energy surface. Walk through to travel to the linked portal.

const TAG := "[CTMPortals]"

const WARP_MESH_PATHS: Array = [
	"res://assets/Models/Outdoor/Warp Gate.fbx",
	"res://assets/Models/Outdoor/WarpGate.fbx",
	"res://assets/Models/Outdoor/warp_gate.fbx",
]
const WARP_TEX_PATHS: Array = [
	"res://assets/Models/UI/Windows/window_black.png",
	"res://assets/Models/UI/Windows/window_black.tres",
]
const WARP_SCALE := 2.4

var portal_id: String = ""
var linked_id: String = ""
var label_text: String = "Portal"
var show_labels: bool = true
var label_draw_distance: float = 18.0
var host: Node = null

var _root_visual: Node3D = null
var _surface_mi: MeshInstance3D = null
var _frame_nodes: Array = []
var _area: Area3D = null
var _label: Label3D = null
var _warp_mat: ShaderMaterial = null
var _stone_mat: StandardMaterial3D = null
var _cooldown_until: float = 0.0
var _using_hood_mesh: bool = false

var tint_color: Color = Color(1.0, 0.85, 0.25, 1.0)
var scanline_strength: float = 0.18
var flow_speed: float = 0.55
var glitch_strength: float = 0.035
var emission_strength: float = 3.2
var pulse_strength: float = 0.55
var pulse_speed: float = 1.35
var ring_radius: float = 1.2
var ring_height: float = 3.45
var trigger_radius: float = 1.2
var trigger_height: float = 3.2
var pillar_thickness: float = 0.55
var pillar_depth: float = 0.7


func setup(h: Node, id: String, pos: Vector3, settings: Dictionary = {}) -> void:
	host = h
	portal_id = id
	label_text = str(settings.get("label", "Portal %s" % id))
	global_position = pos
	_apply_settings(settings)
	_build_visuals()
	_build_trigger()
	name = "CTMPortal_%s" % portal_id


func _apply_settings(s: Dictionary) -> void:
	if s.has("tint_color"):
		var tc = s["tint_color"]
		if tc is Color:
			tint_color = tc
		elif tc is String:
			tint_color = Color.html(str(tc))
	if s.has("scanline_strength"):
		scanline_strength = float(s["scanline_strength"])
	if s.has("flow_speed"):
		flow_speed = float(s["flow_speed"])
	if s.has("glitch_strength"):
		glitch_strength = float(s["glitch_strength"])
	if s.has("emission_strength"):
		emission_strength = float(s["emission_strength"])
	if s.has("pulse_strength"):
		pulse_strength = float(s["pulse_strength"])
	if s.has("pulse_speed"):
		pulse_speed = float(s["pulse_speed"])
	if s.has("ring_radius"):
		ring_radius = float(s["ring_radius"])
	if s.has("ring_height"):
		ring_height = float(s["ring_height"])
	if s.has("trigger_radius"):
		trigger_radius = float(s["trigger_radius"])
	if s.has("trigger_height"):
		trigger_height = float(s["trigger_height"])
	if s.has("label"):
		label_text = str(s["label"])
	if s.has("show_labels"):
		show_labels = bool(s["show_labels"])
	if s.has("label_draw_distance"):
		label_draw_distance = clampf(float(s["label_draw_distance"]), 4.0, 80.0)


func apply_live_settings(s: Dictionary) -> void:
	_apply_settings(s)
	_apply_surface_material()
	_refresh_shader_params()
	_refresh_label()
	_rebuild_trigger_size()


func _clear_visuals() -> void:
	if _root_visual != null and is_instance_valid(_root_visual):
		_root_visual.queue_free()
	_root_visual = null
	_surface_mi = null
	_frame_nodes.clear()
	_warp_mat = null
	_using_hood_mesh = false
	if _label != null and is_instance_valid(_label):
		_label.queue_free()
	_label = null


func _build_visuals() -> void:
	_root_visual = Node3D.new()
	_root_visual.name = "Visual"
	add_child(_root_visual)

	# Prefer the procedural stone arch. HOOD FBX paths often load without usable meshes in mod context.
	var loaded: bool = _try_load_hood_warpgate()
	if not loaded or _surface_mi == null:
		_clear_children(_root_visual)
		_surface_mi = null
		_using_hood_mesh = false
		_build_stone_arch()

	_apply_surface_material()
	_build_label()


func _clear_children(n: Node) -> void:
	for c in n.get_children():
		c.queue_free()


func _try_load_hood_warpgate() -> bool:
	var packed: PackedScene = null
	for p in WARP_MESH_PATHS:
		if ResourceLoader.exists(p):
			var res = load(p)
			if res is PackedScene:
				packed = res
				break
			if res is Mesh:
				var mi := MeshInstance3D.new()
				mi.mesh = res
				mi.scale = Vector3.ONE * WARP_SCALE
				_root_visual.add_child(mi)
				_surface_mi = mi
				_using_hood_mesh = true
				return true
	if packed == null:
		return false
	var inst: Node = packed.instantiate()
	if inst == null:
		return false
	if inst is Node3D:
		(inst as Node3D).scale = Vector3.ONE * WARP_SCALE
	_root_visual.add_child(inst)
	_using_hood_mesh = true
	_surface_mi = _find_named_mesh(inst, "add")
	if _surface_mi == null:
		_surface_mi = _find_first_mesh(inst)
	return true


func _find_named_mesh(n: Node, want: String) -> MeshInstance3D:
	if n is MeshInstance3D and String(n.name).to_lower() == want.to_lower():
		return n as MeshInstance3D
	for c in n.get_children():
		var r: MeshInstance3D = _find_named_mesh(c, want)
		if r != null:
			return r
	return null


func _find_first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var r: MeshInstance3D = _find_first_mesh(c)
		if r != null:
			return r
	return null


func _make_stone_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.albedo_color = Color(0.72, 0.74, 0.78, 1.0)
	m.roughness = 0.88
	m.metallic = 0.04
	m.emission_enabled = true
	m.emission = Color(0.25, 0.28, 0.32)
	m.emission_energy_multiplier = 0.35
	return m


func _box_mesh(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _add_stone_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh(size)
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	_frame_nodes.append(mi)
	return mi


func _build_stone_arch() -> void:
	# Proportions inspired by the reference stone gate
	var half_w: float = ring_radius + pillar_thickness * 0.55
	var h: float = ring_height
	var t: float = pillar_thickness
	var d: float = pillar_depth
	var lintel_h: float = 0.42
	var base_h: float = 0.28

	_stone_mat = _make_stone_mat()

	# Left pillar
	_add_stone_box(
		_root_visual,
		Vector3(t, h, d),
		Vector3(-half_w, h * 0.5, 0.0),
		_stone_mat
	)
	# Right pillar
	_add_stone_box(
		_root_visual,
		Vector3(t, h, d),
		Vector3(half_w, h * 0.5, 0.0),
		_stone_mat
	)
	# Top lintel / arch beam
	_add_stone_box(
		_root_visual,
		Vector3(half_w * 2.0 + t, lintel_h, d * 1.05),
		Vector3(0.0, h + lintel_h * 0.35, 0.0),
		_stone_mat
	)
	# Small keystone bump
	_add_stone_box(
		_root_visual,
		Vector3(t * 0.7, lintel_h * 0.7, d * 1.15),
		Vector3(0.0, h + lintel_h * 0.55, 0.0),
		_stone_mat
	)
	# Bases
	_add_stone_box(
		_root_visual,
		Vector3(t * 1.25, base_h, d * 1.2),
		Vector3(-half_w, base_h * 0.5, 0.0),
		_stone_mat
	)
	_add_stone_box(
		_root_visual,
		Vector3(t * 1.25, base_h, d * 1.2),
		Vector3(half_w, base_h * 0.5, 0.0),
		_stone_mat
	)
	# Inner stone rim (thin frame around the energy plane)
	var rim_t: float = 0.12
	var opening_w: float = half_w * 2.0 - t * 0.3
	var opening_h: float = h - base_h - 0.15
	# top rim
	_add_stone_box(
		_root_visual,
		Vector3(opening_w, rim_t, d * 0.55),
		Vector3(0.0, base_h + opening_h - rim_t * 0.5, 0.0),
		_stone_mat
	)
	# bottom threshold
	_add_stone_box(
		_root_visual,
		Vector3(opening_w, rim_t, d * 0.55),
		Vector3(0.0, base_h + rim_t * 0.5, 0.0),
		_stone_mat
	)

	# Energy surface — vertical plane filling the opening
	_surface_mi = MeshInstance3D.new()
	_surface_mi.name = "Energy"
	var plane := PlaneMesh.new()
	plane.size = Vector2(opening_w * 0.92, opening_h * 0.92)
	plane.orientation = PlaneMesh.FACE_Z
	_surface_mi.mesh = plane
	_surface_mi.position = Vector3(0.0, base_h + opening_h * 0.5, 0.0)
	_root_visual.add_child(_surface_mi)

	# Soft outer glow rim (thin additive strip) — extra depth
	var glow_mi := MeshInstance3D.new()
	glow_mi.name = "GlowRim"
	var glow_plane := PlaneMesh.new()
	glow_plane.size = Vector2(opening_w * 0.98, opening_h * 0.98)
	glow_plane.orientation = PlaneMesh.FACE_Z
	glow_mi.mesh = glow_plane
	glow_mi.position = Vector3(0.0, base_h + opening_h * 0.5, -0.02)
	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.albedo_color = Color(tint_color.r, tint_color.g, tint_color.b, 0.12)
	glow_mat.emission_enabled = true
	glow_mat.emission = tint_color
	glow_mat.emission_energy_multiplier = 0.6
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow_mi.material_override = glow_mat
	_root_visual.add_child(glow_mi)


func _build_label() -> void:
	if _label != null and is_instance_valid(_label):
		_label.queue_free()
	_label = Label3D.new()
	_label.name = "Label"
	_label.text = _label_display()
	_label.font_size = 48
	_label.pixel_size = 0.018
	_label.modulate = Color(1, 1, 1, 1)
	_label.outline_modulate = Color(0, 0, 0, 1)
	_label.outline_size = 10
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = false
	_label.fixed_size = false
	_label.position = Vector3(0.0, ring_height + 1.0, 0.0)
	_label.visibility_range_begin = 0.0
	_label.visibility_range_end = label_draw_distance
	_label.visibility_range_end_margin = 3.0
	_label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(_label)
	_refresh_label()


func _refresh_label() -> void:
	if _label == null or not is_instance_valid(_label):
		return
	_label.text = _label_display()
	_label.modulate = tint_color
	_label.visible = show_labels
	_label.visibility_range_end = label_draw_distance
	_label.visibility_range_end_margin = 3.0


func _label_display() -> String:
	if linked_id == "":
		return label_text
	return "%s → %s" % [label_text, linked_id]


func _load_portal_texture() -> Texture2D:
	for p in WARP_TEX_PATHS:
		if ResourceLoader.exists(p):
			var tex = load(p)
			if tex is Texture2D:
				return tex as Texture2D
	# Warm energy noise so the shader has something to sample
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var fx: float = float(x) / 128.0 - 0.5
			var fy: float = float(y) / 128.0 - 0.5
			var r: float = sqrt(fx * fx + fy * fy)
			var a: float = atan2(fy, fx)
			var v: float = 0.4 + 0.35 * sin((r * 10.0 - a * 2.0) * TAU)
			v += 0.15 * sin(a * 8.0 * TAU)
			v = clampf(v, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v * 0.85, v * 0.35, 1.0))
	return ImageTexture.create_from_image(img)


func _apply_surface_material() -> void:
	if _surface_mi == null:
		return
	var sh_path: String = ""
	if host != null and "_dir" in host:
		sh_path = str(host._dir).path_join("shaders/warpgate.gdshader")
	if sh_path != "" and ResourceLoader.exists(sh_path):
		var sh = load(sh_path)
		if sh:
			_warp_mat = ShaderMaterial.new()
			_warp_mat.shader = sh
			_warp_mat.set_shader_parameter("portal_texture", _load_portal_texture())
			_refresh_shader_params()
			_surface_mi.material_override = _warp_mat
			return
	# Flat fallback if shader missing
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(tint_color.r, tint_color.g, tint_color.b, 0.55)
	mat.emission_enabled = true
	mat.emission = tint_color
	mat.emission_energy_multiplier = 2.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_surface_mi.material_override = mat


func _refresh_shader_params() -> void:
	if _warp_mat == null:
		return
	_warp_mat.set_shader_parameter("energy_color", tint_color)
	_warp_mat.set_shader_parameter("flow_speed", flow_speed)
	_warp_mat.set_shader_parameter("glitch_strength", glitch_strength)
	_warp_mat.set_shader_parameter("scanline_strength", scanline_strength)
	_warp_mat.set_shader_parameter("emission_strength", emission_strength)
	_warp_mat.set_shader_parameter("pulse_strength", pulse_strength)
	_warp_mat.set_shader_parameter("pulse_speed", pulse_speed)
	_warp_mat.set_shader_parameter("use_texture", 0.25)


func _build_trigger() -> void:
	_area = Area3D.new()
	_area.name = "Trigger"
	_area.monitoring = true
	_area.monitorable = true
	_area.collision_layer = 0
	_area.collision_mask = 0xFFFFFFFF
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(trigger_radius * 1.5, 2.0), trigger_height * 0.9, maxf(trigger_radius * 1.2, 1.6))
	cs.shape = box
	cs.position = Vector3(0.0, trigger_height * 0.45 + 0.1, 0.0)
	_area.add_child(cs)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)
	_area.area_entered.connect(_on_area_entered)


func _rebuild_trigger_size() -> void:
	if _area == null:
		return
	for c in _area.get_children():
		if c is CollisionShape3D:
			var box := BoxShape3D.new()
			box.size = Vector3(maxf(trigger_radius * 1.5, 2.0), trigger_height * 0.9, maxf(trigger_radius * 1.2, 1.6))
			(c as CollisionShape3D).shape = box
			(c as CollisionShape3D).position = Vector3(0, trigger_height * 0.5 + 0.15, 0)


func _physics_process(_delta: float) -> void:
	# Proximity fallback — HOOD vehicle colliders often miss thin Area3D volumes.
	if linked_id == "":
		return
	if host == null or not is_instance_valid(host):
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	if now < _cooldown_until:
		return
	var player: Node3D = _local_player()
	if player == null:
		return
	var vehicle: Node3D = _vehicle_for_player(player)
	var subject: Node3D = vehicle if vehicle != null else player
	if not _subject_in_portal(subject):
		return
	# NPC-only traffic never gets here: subject is always local player or their vehicle.
	_fire_travel(subject)


func _on_area_entered(area: Area3D) -> void:
	if area == null:
		return
	_try_teleport(area)
	var p: Node = area.get_parent()
	if p != null:
		_try_teleport(p)


func _on_body_entered(body: Node) -> void:
	_try_teleport(body)


func _try_teleport(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	if host == null or not is_instance_valid(host):
		return
	if not host.has_method("on_portal_entered"):
		return
	var player: Node3D = _local_player()
	if player == null:
		return
	var vehicle: Node3D = _vehicle_for_player(player)
	# Accept: local player, anything under the player, the player's vehicle,
	# or a vehicle-like body the player is currently riding.
	var allowed: bool = false
	var travel_body: Node = player
	if body == player or player.is_ancestor_of(body) or body.is_ancestor_of(player):
		allowed = true
		travel_body = vehicle if vehicle != null else player
	elif vehicle != null and (body == vehicle or vehicle.is_ancestor_of(body) or body.is_ancestor_of(vehicle)):
		allowed = true
		travel_body = vehicle
	elif _looks_like_vehicle(body) and _node_related_to_player(body, player):
		allowed = true
		travel_body = body
	if not allowed:
		return
	_fire_travel(travel_body)


func _fire_travel(travel_body: Node) -> void:
	if host == null or not host.has_method("on_portal_entered"):
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	if now < _cooldown_until:
		return
	var cd: float = 1.25
	var cd_val = host.get("cooldown_sec")
	if cd_val != null:
		cd = float(cd_val)
	_cooldown_until = now + cd
	host.call("on_portal_entered", self, travel_body)


func _local_player() -> Node3D:
	if host != null and host.has_method("find_player_body"):
		var p = host.call("find_player_body")
		if p is Node3D:
			return p as Node3D
	if is_inside_tree():
		var g = get_tree().get_first_node_in_group(&"local_player")
		if g is Node3D:
			return g as Node3D
	return null


func _vehicle_for_player(player: Node3D) -> Node3D:
	if player == null:
		return null
	# Explicit game API first
	if player.has_method("is_in_vehicle"):
		var inside: bool = bool(player.call("is_in_vehicle"))
		if inside:
			for method_name in ["get_vehicle", "get_current_vehicle", "get_vehicle_node", "get_car"]:
				if player.has_method(method_name):
					var v = player.call(method_name)
					if v is Node3D:
						return v as Node3D
			for prop in ["vehicle", "current_vehicle", "car", "active_vehicle"]:
				if prop in player:
					var pv = player.get(prop)
					if pv is Node3D:
						return pv as Node3D
	# Parent chain (seated under vehicle)
	var walk: Node = player.get_parent()
	var depth: int = 0
	while walk != null and depth < 10:
		if _looks_like_vehicle(walk):
			return walk as Node3D
		walk = walk.get_parent()
		depth += 1
	return null


func _subject_in_portal(subject: Node3D) -> bool:
	if subject == null or not is_instance_valid(subject):
		return false
	var local: Vector3 = to_local(subject.global_position)
	var half_w: float = maxf(trigger_radius * 0.85, 1.05)
	var half_d: float = maxf(trigger_radius * 0.7, 0.9)
	var hy: float = trigger_height * 0.85
	if absf(local.x) > half_w:
		return false
	if absf(local.z) > half_d:
		return false
	if local.y < -0.2 or local.y > hy:
		return false
	return true


func _node_related_to_player(n: Node, player: Node) -> bool:
	if n == null or player == null:
		return false
	if n == player:
		return true
	if n.is_ancestor_of(player) or player.is_ancestor_of(n):
		return true
	var walk: Node = player.get_parent()
	var depth: int = 0
	while walk != null and depth < 10:
		if walk == n:
			return true
		walk = walk.get_parent()
		depth += 1
	return false


func _looks_like_vehicle(n: Node) -> bool:
	if n == null:
		return false
	if n is VehicleBody3D or n is RigidBody3D:
		# RigidBody alone is weak; still check name/class
		pass
	if n is VehicleBody3D:
		return true
	var cls: String = n.get_class().to_lower()
	if "vehicle" in cls or "car" in cls or "bike" in cls or "truck" in cls:
		return true
	var nm: String = String(n.name).to_lower()
	if "vehicle" in nm or "car" in nm or "bike" in nm or "truck" in nm or "van" in nm:
		return true
	if n.has_method("get_driver") or n.has_method("get_occupant") or n.has_method("get_passengers"):
		return true
	if "driver" in n or "occupants" in n or "seats" in n:
		return true
	return false


func set_linked(id: String) -> void:
	linked_id = id
	_refresh_label()


func get_exit_position() -> Vector3:
	var forward: Vector3 = -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3(0, 0, -1)
	forward = forward.normalized()
	return global_position + Vector3(0, 0.1, 0) + forward * (trigger_radius + 1.0)


func to_dict() -> Dictionary:
	return {
		"id": portal_id,
		"linked_id": linked_id,
		"label": label_text,
		"show_labels": show_labels,
		"label_draw_distance": label_draw_distance,
		"pos": [global_position.x, global_position.y, global_position.z],
		"yaw": rotation.y,
		"tint_color": tint_color.to_html(false),
		"scanline_strength": scanline_strength,
		"flow_speed": flow_speed,
		"glitch_strength": glitch_strength,
		"emission_strength": emission_strength,
		"pulse_strength": pulse_strength,
		"pulse_speed": pulse_speed,
	}
