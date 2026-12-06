extends Node3D
## Placeable portal
## WIP

const TAG := "[CTMPortals]"

# attempt to match my warpgate.tscn
const WARP_MESH_PATHS: Array = [
	"res://assets/Models/Outdoor/Warp Gate.fbx",
	"res://assets/Models/Outdoor/WarpGate.fbx",
	"res://assets/Models/Outdoor/warp_gate.fbx",
]
const WARP_TEX_PATHS: Array = [
	"res://assets/Models/UI/Windows/window_black.png",
	"res://assets/Models/UI/Windows/window_black.tres",
]
const WARP_SCALE := 2.4  # human-scale gate (FBX is tiny; tscn used ~80 for a huge prop)

var portal_id: String = ""
var linked_id: String = ""
var label_text: String = "Portal"
var host: Node = null
var style_mode: String = "warpgate"  # "warpgate" | "crt"

var _root_visual: Node3D = null
var _surface_mi: MeshInstance3D = null  # mesh that gets the portal shader
var _ring: MeshInstance3D = null
var _fill: MeshInstance3D = null
var _area: Area3D = null
var _label: Label3D = null
var _mat_ring: StandardMaterial3D = null
var _mat_fill: StandardMaterial3D = null
var _warp_mat: ShaderMaterial = null
var _cooldown_until: float = 0.0
var _using_hood_mesh: bool = false

# Look settings
var tint_color: Color = Color(0.2, 0.85, 1.0, 1.0)
var scanline_strength: float = 0.15
var vignette_strength: float = 0.18
var flicker_strength: float = 0.02
var line_strength: float = 0.06
var tint_strength: float = 0.35
var flow_speed: float = 0.4
var glitch_strength: float = 0.015
var emission_strength: float = 2.0
var ring_radius: float = 1.4
var ring_height: float = 2.6
var trigger_radius: float = 1.2
var trigger_height: float = 2.4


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
	if s.has("style_mode"):
		style_mode = str(s["style_mode"])
	if s.has("tint_color"):
		var tc = s["tint_color"]
		if tc is Color:
			tint_color = tc
		elif tc is String:
			tint_color = Color.html(str(tc))
	if s.has("scanline_strength"):
		scanline_strength = float(s["scanline_strength"])
	if s.has("vignette_strength"):
		vignette_strength = float(s["vignette_strength"])
	if s.has("flicker_strength"):
		flicker_strength = float(s["flicker_strength"])
	if s.has("line_strength"):
		line_strength = float(s["line_strength"])
	if s.has("tint_strength"):
		tint_strength = float(s["tint_strength"])
	if s.has("flow_speed"):
		flow_speed = float(s["flow_speed"])
	if s.has("glitch_strength"):
		glitch_strength = float(s["glitch_strength"])
	if s.has("emission_strength"):
		emission_strength = float(s["emission_strength"])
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


func apply_live_settings(s: Dictionary) -> void:
	var prev_style: String = style_mode
	_apply_settings(s)
	if style_mode != prev_style:
		# Full rebuild when switching shader family
		_clear_visuals()
		_build_visuals()
		_rebuild_trigger_size()
	else:
		_apply_surface_material()
		if _label:
			_label.text = _label_display()
			_label.modulate = tint_color
		_rebuild_trigger_size()


func _clear_visuals() -> void:
	if _root_visual != null and is_instance_valid(_root_visual):
		_root_visual.queue_free()
	_root_visual = null
	_surface_mi = null
	_ring = null
	_fill = null
	_mat_ring = null
	_mat_fill = null
	_warp_mat = null
	_using_hood_mesh = false
	if _label != null and is_instance_valid(_label):
		_label.queue_free()
	_label = null


func _build_visuals() -> void:
	_root_visual = Node3D.new()
	_root_visual.name = "Visual"
	add_child(_root_visual)

	var loaded: bool = false
	if style_mode == "warpgate":
		loaded = _try_load_hood_warpgate()

	if not loaded:
		_build_procedural_gate()

	_apply_surface_material()
	_build_label()


func _try_load_hood_warpgate() -> bool:
	var packed: PackedScene = null
	for p in WARP_MESH_PATHS:
		if ResourceLoader.exists(p):
			var res = load(p)
			if res is PackedScene:
				packed = res
				break
			# Some imports expose Mesh / Node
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

	# Prefer a child named "add" (portal surface in original tscn), else first MeshInstance3D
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


func _build_procedural_gate() -> void:
	# Outer frame ring
	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	var cyl := CylinderMesh.new()
	cyl.top_radius = ring_radius
	cyl.bottom_radius = ring_radius
	cyl.height = 0.14
	cyl.radial_segments = 36
	_ring.mesh = cyl
	_ring.rotation_degrees = Vector3(90, 0, 0)
	_ring.position = Vector3(0, ring_height * 0.5, 0)
	_mat_ring = StandardMaterial3D.new()
	_mat_ring.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_ring.albedo_color = tint_color
	_mat_ring.emission_enabled = true
	_mat_ring.emission = tint_color
	_mat_ring.emission_energy_multiplier = 2.0
	_mat_ring.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring.material_override = _mat_ring
	_root_visual.add_child(_ring)

	# Spin frame
	if host != null and "_dir" in host:
		var rot_path: String = str(host._dir).path_join("scripts/rotate.gd")
		if ResourceLoader.exists(rot_path):
			var rot_script = load(rot_path)
			if rot_script:
				_ring.set_script(rot_script)
				_ring.set("rotation_speed", 22.0)
				_ring.set("axis", Vector3(0, 0, 1))

	# Portal surface disc — this receives warpgate or CRT material
	_fill = MeshInstance3D.new()
	_fill.name = "Fill"
	var disc := CylinderMesh.new()
	disc.top_radius = ring_radius * 0.9
	disc.bottom_radius = ring_radius * 0.9
	disc.height = 0.05
	disc.radial_segments = 36
	_fill.mesh = disc
	_fill.rotation_degrees = Vector3(90, 0, 0)
	_fill.position = Vector3(0, ring_height * 0.5, 0)
	_root_visual.add_child(_fill)
	_surface_mi = _fill


func _build_label() -> void:
	_label = Label3D.new()
	_label.name = "Label"
	_label.text = _label_display()
	_label.font_size = 42
	_label.modulate = tint_color
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.outline_size = 8
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var hy: float = ring_height + 0.4
	if _using_hood_mesh:
		hy = WARP_SCALE * 0.06 + 0.5
	_label.position = Vector3(0, hy, 0)
	add_child(_label)


func _label_display() -> String:
	if linked_id == "":
		return label_text
	return "%s → %s" % [label_text, linked_id]


func _load_portal_texture() -> Texture2D:
	for p in WARP_TEX_PATHS:
		if ResourceLoader.exists(p):
			var t = load(p)
			if t is Texture2D:
				return t as Texture2D
	# Procedural swirl-ish noise so warpgate shader still looks alive
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		for x in range(128):
			var fx: float = float(x) / 128.0
			var fy: float = float(y) / 128.0
			var v: float = 0.35 + 0.35 * sin((fx * 9.0 + fy * 5.0) * TAU) + 0.2 * sin(fy * 18.0 * TAU)
			v = clampf(v, 0.0, 1.0)
			var c := Color(v * 0.35, v * 0.75, v * 1.0, 1.0)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


func _apply_surface_material() -> void:
	if _surface_mi == null:
		return
	if style_mode == "warpgate":
		var sh_path: String = ""
		if host != null and "_dir" in host:
			sh_path = str(host._dir).path_join("shaders/warpgate.gdshader")
		if sh_path != "" and ResourceLoader.exists(sh_path):
			var sh = load(sh_path)
			if sh:
				_warp_mat = ShaderMaterial.new()
				_warp_mat.shader = sh
				_warp_mat.set_shader_parameter("portal_texture", _load_portal_texture())
				_warp_mat.set_shader_parameter("flow_speed", flow_speed)
				_warp_mat.set_shader_parameter("glitch_strength", glitch_strength)
				_warp_mat.set_shader_parameter("scanline_strength", scanline_strength)
				_warp_mat.set_shader_parameter("emission_strength", emission_strength)
				_surface_mi.material_override = _warp_mat
				if _mat_ring:
					_mat_ring.albedo_color = Color(tint_color.r, tint_color.g, tint_color.b, 0.85)
					_mat_ring.emission = tint_color
				return
	# CRT / simple tinted surface
	_mat_fill = StandardMaterial3D.new()
	_mat_fill.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_fill.albedo_color = Color(tint_color.r, tint_color.g, tint_color.b, 0.55)
	_mat_fill.emission_enabled = true
	_mat_fill.emission = tint_color * 0.7
	_mat_fill.emission_energy_multiplier = 1.6
	_mat_fill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_fill.cull_mode = BaseMaterial3D.CULL_DISABLED
	_surface_mi.material_override = _mat_fill
	if _mat_ring:
		_mat_ring.albedo_color = tint_color
		_mat_ring.emission = tint_color


func _build_trigger() -> void:
	_area = Area3D.new()
	_area.name = "Trigger"
	_area.monitoring = true
	_area.monitorable = true
	# Detect everything the player might be on; HOOD player is usually layer 1
	_area.collision_layer = 0
	_area.collision_mask = 0xFFFFFFFF
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(trigger_radius * 2.0, trigger_height, 0.7)
	cs.shape = box
	cs.position = Vector3(0, trigger_height * 0.5, 0)
	_area.add_child(cs)
	add_child(_area)
	_area.body_entered.connect(_on_body_entered)
	# CharacterBody3D sometimes only fires area_entered depending on setup
	_area.area_entered.connect(_on_area_entered)


func _rebuild_trigger_size() -> void:
	if _area == null:
		return
	for c in _area.get_children():
		if c is CollisionShape3D:
			var box := BoxShape3D.new()
			box.size = Vector3(trigger_radius * 2.0, trigger_height, 0.7)
			(c as CollisionShape3D).shape = box
			(c as CollisionShape3D).position = Vector3(0, trigger_height * 0.5, 0)


func _on_area_entered(area: Area3D) -> void:
	# If player has a hurtbox/area, try parent body
	var p: Node = area.get_parent()
	if p != null:
		_try_teleport(p)


func _on_body_entered(body: Node) -> void:
	_try_teleport(body)


func _try_teleport(body: Node) -> void:
	if host == null or not is_instance_valid(host):
		return
	if not host.has_method("on_portal_entered"):
		return
	if not _is_local_player(body):
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	if now < _cooldown_until:
		return
	var cd: float = 1.25
	var cd_val = host.get("cooldown_sec")
	if cd_val != null:
		cd = float(cd_val)
	_cooldown_until = now + cd
	host.call("on_portal_entered", self, body)


func _is_local_player(body: Node) -> bool:
	if body == null:
		return false
	if body.is_in_group(&"local_player"):
		return true
	var nm: String = String(body.name).to_lower()
	if "player" in nm or nm == "character" or nm == "pawn":
		return true
	if host != null and host.has_method("find_player_body"):
		var player: Node3D = host.call("find_player_body") as Node3D
		if player == null:
			return false
		if body == player:
			return true
		if player.is_ancestor_of(body) or body.is_ancestor_of(player):
			return true
	return false


func set_linked(id: String) -> void:
	linked_id = id
	if _label:
		_label.text = _label_display()


func get_exit_position() -> Vector3:
	# Exit slightly in front of the gate so you don't re-trigger immediately
	var forward: Vector3 = -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3(0, 0, -1)
	forward = forward.normalized()
	return global_position + Vector3(0, 0.1, 0) + forward * (trigger_radius + 0.9)


func to_dict() -> Dictionary:
	return {
		"id": portal_id,
		"linked_id": linked_id,
		"label": label_text,
		"style_mode": style_mode,
		"pos": [global_position.x, global_position.y, global_position.z],
		"tint_color": tint_color.to_html(false),
		"scanline_strength": scanline_strength,
		"flow_speed": flow_speed,
		"glitch_strength": glitch_strength,
		"emission_strength": emission_strength,
		"vignette_strength": vignette_strength,
		"flicker_strength": flicker_strength,
		"line_strength": line_strength,
		"tint_strength": tint_strength,
		"ring_radius": ring_radius,
		"ring_height": ring_height,
		"trigger_radius": trigger_radius,
	}
