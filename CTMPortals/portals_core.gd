extends Node
## CTM Portals — place, link, and customize portals around the HOOD map.
## Chat: type /portal  (or press F9) to open the menu.
## Place at feet: F4 or menu button. Link two portals, walk through to travel.

const VERSION := "0.2.0"
const TAG := "[CTMPortals]"

var _dir: String = ""
var _keys: Node = null
var key_toggle: int = KEY_F9
var key_place: int = KEY_F4
var _last_key_frame: int = -1

# Portal state
var portals: Dictionary = {}  # id -> portal node
var _next_id: int = 1
var _pending_link_id: String = ""  # when set, next place/select links to this
var _world_root: Node = null

# Ghost placement
var _placing: bool = false
var _ghost: Node3D = null
var _ghost_yaw: float = 0.0

# Defaults (overridden by portals.cfg)
var cooldown_sec: float = 1.25
var style_mode: String = "warpgate"  # "warpgate" | "crt"
var default_tint: Color = Color(0.2, 0.85, 1.0)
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

# UI
var _ui_open := false
var _layer: CanvasLayer
var _panel: PanelContainer
var _status: Label
var _list: ItemList
var _name_edit: LineEdit
var _color_picker: ColorPickerButton
var _style_option: OptionButton
var _scan_slider: HSlider
var _vig_slider: HSlider
var _flick_slider: HSlider
var _line_slider: HSlider
var _tint_slider: HSlider
var _flow_slider: HSlider
var _glitch_slider: HSlider
var _emission_slider: HSlider
var _chat_hooked := false
var _chat_line: LineEdit = null
var _crt_preview: ColorRect = null
var _crt_mat: ShaderMaterial = null
var _portal_preview_ring: Panel = null
var _portal_preview_fill: ColorRect = null
var _portal_preview_label: Label = null


func _ready() -> void:
	_dir = get_script().resource_path.get_base_dir()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_cfg()
	_install_keys()
	_build_ui()
	call_deferred("_try_find_world_root")
	call_deferred("_try_hook_chat")
	log_line("CTM Portals %s READY — /portal or %s menu, %s place" % [
		VERSION,
		OS.get_keycode_string(key_toggle),
		OS.get_keycode_string(key_place),
	])


func _load_cfg() -> void:
	var cf := ConfigFile.new()
	var path := _dir.path_join("portals.cfg")
	if cf.load(path) != OK:
		log_line("portals.cfg missing — using defaults")
		return
	var t_s := str(cf.get_value("keys", "toggle", "F9")).strip_edges()
	var p_s := str(cf.get_value("keys", "place", "F4")).strip_edges()
	var t: int = OS.find_keycode_from_string(t_s)
	var p: int = OS.find_keycode_from_string(p_s)
	if t != KEY_NONE:
		key_toggle = t
	if p != KEY_NONE:
		key_place = p
	cooldown_sec = float(cf.get_value("portal", "cooldown_sec", 1.25))
	style_mode = str(cf.get_value("portal", "style_mode", "warpgate")).strip_edges().to_lower()
	if style_mode != "crt":
		style_mode = "warpgate"
	scanline_strength = float(cf.get_value("portal", "scanline_strength", 0.15))
	vignette_strength = float(cf.get_value("portal", "vignette_strength", 0.18))
	flicker_strength = float(cf.get_value("portal", "flicker_strength", 0.02))
	line_strength = float(cf.get_value("portal", "line_strength", 0.06))
	tint_strength = float(cf.get_value("portal", "tint_strength", 0.35))
	flow_speed = float(cf.get_value("portal", "flow_speed", 0.4))
	glitch_strength = float(cf.get_value("portal", "glitch_strength", 0.015))
	emission_strength = float(cf.get_value("portal", "emission_strength", 2.0))
	ring_radius = float(cf.get_value("portal", "ring_radius", 1.4))
	ring_height = float(cf.get_value("portal", "ring_height", 2.6))
	trigger_radius = float(cf.get_value("portal", "trigger_radius", 1.2))
	var col_s := str(cf.get_value("portal", "default_color", "#33D9FF"))
	default_tint = Color.html(col_s)


func _install_keys() -> void:
	# Late input child under /root so HOOD's SubViewport does not eat F-keys first.
	var KeysScr = load(_dir.path_join("keys.gd"))
	if KeysScr == null:
		log_line("FATAL: keys.gd missing — F-keys will not work")
		return
	_keys = KeysScr.new()
	_keys.name = "CTMPortalsKeys"
	_keys.process_mode = Node.PROCESS_MODE_ALWAYS
	_keys.owner_node = self
	get_tree().root.call_deferred("add_child", _keys)


func key_event(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null or not k.pressed or k.echo:
		return
	var code: int = k.keycode if k.keycode != KEY_NONE else k.physical_keycode
	var handled := false
	if code == key_toggle and _once():
		toggle_ui()
		handled = true
	elif code == key_place and _once():
		var msg: String = ""
		if _placing:
			msg = confirm_placement()
		else:
			msg = start_placement()
		set_status(msg)
		log_line(msg)
		handled = true
	elif code == KEY_ESCAPE and _once():
		if _placing:
			cancel_placement()
			set_status("Placement cancelled.")
			handled = true
		elif _ui_open:
			toggle_ui()
			handled = true
	if handled and _keys != null and is_instance_valid(_keys):
		_keys.get_viewport().set_input_as_handled()


func _once() -> bool:
	var f := Engine.get_process_frames()
	if f == _last_key_frame:
		return false
	_last_key_frame = f
	return true


func log_line(msg: String) -> void:
	print("%s %s" % [TAG, msg])


func set_status(msg: String) -> void:
	if _status != null and is_instance_valid(_status):
		_status.text = msg


func find_player_body() -> Node3D:
	var tree := get_tree()
	if tree == null:
		return null
	var p = tree.get_first_node_in_group(&"local_player")
	if p is Node3D:
		return p
	return _find_player_walk(tree.root, 0)


func _find_player_walk(n: Node, depth: int) -> Node3D:
	if depth > 14:
		return null
	var nm := String(n.name).to_lower()
	if n is CharacterBody3D and ("player" in nm or nm == "character" or nm == "pawn"):
		return n
	if n is Node3D and "player" in nm and (n is PhysicsBody3D or n.has_method("move_and_slide")):
		return n as Node3D
	for c in n.get_children():
		var r := _find_player_walk(c, depth + 1)
		if r:
			return r
	return null


func _try_find_world_root() -> void:
	var player := find_player_body()
	if player != null:
		var parent := player.get_parent()
		if parent != null:
			_world_root = parent
			return
	# fallback — Window is fine; portals are Node3D children either way
	_world_root = get_tree().root


func current_settings() -> Dictionary:
	var lab: String = "Portal"
	if _name_edit != null:
		lab = _name_edit.text.strip_edges()
		if lab == "":
			lab = "Portal"
	return {
		"style_mode": style_mode,
		"tint_color": default_tint,
		"scanline_strength": scanline_strength,
		"vignette_strength": vignette_strength,
		"flicker_strength": flicker_strength,
		"line_strength": line_strength,
		"tint_strength": tint_strength,
		"flow_speed": flow_speed,
		"glitch_strength": glitch_strength,
		"emission_strength": emission_strength,
		"ring_radius": ring_radius,
		"ring_height": ring_height,
		"trigger_radius": trigger_radius,
		"label": lab,
	}


func start_placement() -> String:
	var player: Node3D = find_player_body()
	if player == null:
		return "Load into the city first."
	_try_find_world_root()
	if _world_root == null:
		return "No world root."
	if _placing:
		return confirm_placement()
	_placing = true
	_spawn_ghost(player)
	# Close menu so you can see the ghost in-world
	if _ui_open:
		toggle_ui()
	return "Ghost active — walk to aim, F4 to place, Esc to cancel."


func confirm_placement() -> String:
	if not _placing or _ghost == null or not is_instance_valid(_ghost):
		_placing = false
		return start_placement()
	var pos: Vector3 = _ghost.global_position
	var yaw: float = _ghost_yaw
	cancel_placement()
	return _spawn_portal_at(pos, yaw)


func cancel_placement() -> void:
	_placing = false
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null


func _spawn_ghost(player: Node3D) -> void:
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = Node3D.new()
	_ghost.name = "CTMPortalGhost"
	_world_root.add_child(_ghost)
	# Build a translucent ring + fill matching current look
	var tint: Color = default_tint
	var ring_mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = ring_radius
	cyl.bottom_radius = ring_radius
	cyl.height = 0.1
	cyl.radial_segments = 28
	ring_mi.mesh = cyl
	ring_mi.rotation_degrees = Vector3(90, 0, 0)
	ring_mi.position = Vector3(0, ring_height * 0.5, 0)
	var mat_r := StandardMaterial3D.new()
	mat_r.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_r.albedo_color = Color(tint.r, tint.g, tint.b, 0.35)
	mat_r.emission_enabled = true
	mat_r.emission = tint
	mat_r.emission_energy_multiplier = 1.2
	mat_r.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_r.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mi.material_override = mat_r
	_ghost.add_child(ring_mi)
	var fill_mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = ring_radius * 0.9
	disc.bottom_radius = ring_radius * 0.9
	disc.height = 0.03
	disc.radial_segments = 28
	fill_mi.mesh = disc
	fill_mi.rotation_degrees = Vector3(90, 0, 0)
	fill_mi.position = Vector3(0, ring_height * 0.5, 0)
	var mat_f := StandardMaterial3D.new()
	mat_f.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_f.albedo_color = Color(tint.r, tint.g, tint.b, 0.18)
	mat_f.emission_enabled = true
	mat_f.emission = tint * 0.5
	mat_f.emission_energy_multiplier = 0.8
	mat_f.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_f.cull_mode = BaseMaterial3D.CULL_DISABLED
	fill_mi.material_override = mat_f
	_ghost.add_child(fill_mi)
	_update_ghost_transform(player)


func _update_ghost_transform(player: Node3D) -> void:
	if _ghost == null or not is_instance_valid(_ghost) or player == null:
		return
	# Sit just in front of the player so it feels natural
	var forward: Vector3 = -player.global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = Vector3(0, 0, -1)
	forward = forward.normalized()
	var pos: Vector3 = player.global_position + forward * 1.6
	pos.y = player.global_position.y
	_ghost.global_position = pos
	_ghost_yaw = atan2(forward.x, forward.z)
	_ghost.rotation = Vector3(0, _ghost_yaw, 0)


func _spawn_portal_at(pos: Vector3, yaw: float = 0.0) -> String:
	_try_find_world_root()
	if _world_root == null:
		return "No world root."
	var id: String = "P%d" % _next_id
	_next_id += 1
	var settings: Dictionary = current_settings()
	var lab: String = str(settings.get("label", ""))
	if lab == "" or lab == "Portal":
		settings["label"] = id
	var path: String = _dir.path_join("portal_entity.gd")
	if not ResourceLoader.exists(path):
		return "portal_entity.gd missing"
	var scr: GDScript = load(path) as GDScript
	if scr == null:
		return "Failed to load portal_entity.gd"
	# Attach script to a fresh Node3D (avoids .new() issues on broken reloads)
	var portal: Node3D = Node3D.new()
	portal.set_script(scr)
	_world_root.add_child(portal)
	portal.rotation = Vector3(0, yaw, 0)
	if portal.has_method("setup"):
		portal.call("setup", self, id, pos, settings)
	else:
		portal.global_position = pos
	portals[id] = portal
	if _pending_link_id != "" and portals.has(_pending_link_id):
		link_portals(_pending_link_id, id)
		_pending_link_id = ""
		_refresh_list()
		return "Placed %s and linked to previous." % id
	_refresh_list()
	return "Placed portal %s. Mark for link / select two → Link, or F4 again for another." % id


func place_portal_here() -> String:
	# Menu button: enter ghost mode (or confirm if already placing)
	if _placing:
		return confirm_placement()
	return start_placement()


func remove_portal(id: String) -> String:
	if not portals.has(id):
		return "No portal %s" % id
	var p = portals[id]
	# Unlink partners
	for other_id in portals.keys():
		var o = portals[other_id]
		if o != null and is_instance_valid(o) and str(o.get("linked_id")) == id:
			o.call("set_linked", "")
	if p != null and is_instance_valid(p):
		p.queue_free()
	portals.erase(id)
	_refresh_list()
	return "Removed %s" % id


func clear_all_portals() -> String:
	for id in portals.keys():
		var p = portals[id]
		if p != null and is_instance_valid(p):
			p.queue_free()
	portals.clear()
	_pending_link_id = ""
	_refresh_list()
	return "All portals cleared."


func link_portals(a_id: String, b_id: String) -> String:
	if a_id == b_id:
		return "Cannot link a portal to itself."
	if not portals.has(a_id) or not portals.has(b_id):
		return "Both portals must exist."
	var a = portals[a_id]
	var b = portals[b_id]
	# Clear previous exclusive links
	_clear_link_of(a_id)
	_clear_link_of(b_id)
	a.call("set_linked", b_id)
	b.call("set_linked", a_id)
	_refresh_list()
	log_line("linked %s <-> %s" % [a_id, b_id])
	return "Linked %s ↔ %s" % [a_id, b_id]


func _clear_link_of(id: String) -> void:
	if not portals.has(id):
		return
	var p = portals[id]
	var old: String = str(p.get("linked_id"))
	p.call("set_linked", "")
	if old != "" and portals.has(old):
		var o = portals[old]
		if str(o.get("linked_id")) == id:
			o.call("set_linked", "")


func start_link_from_selected() -> String:
	var sel := _selected_ids()
	if sel.is_empty():
		return "Select a portal in the list first."
	_pending_link_id = sel[0]
	return "Next portal you place (or select + Link) will pair with %s." % _pending_link_id


func link_selected_pair() -> String:
	var sel := _selected_ids()
	if sel.size() < 2:
		# if one selected and pending
		if sel.size() == 1 and _pending_link_id != "" and _pending_link_id != sel[0]:
			return link_portals(_pending_link_id, sel[0])
		return "Select two portals (Ctrl+click) then Link."
	return link_portals(sel[0], sel[1])


func _selected_ids() -> Array:
	var out: Array = []
	if _list == null:
		return out
	for i in _list.get_selected_items():
		var text: String = _list.get_item_text(i)
		var id: String = text.split(" ")[0]
		out.append(id)
	return out


func on_portal_entered(portal: Node, _body: Node) -> void:
	if portal == null or not is_instance_valid(portal):
		return
	var dest_id: String = str(portal.get("linked_id"))
	var portal_id: String = str(portal.get("portal_id"))
	if dest_id == "" or not portals.has(dest_id):
		set_status("%s has no link." % portal_id)
		return
	var dest = portals[dest_id]
	if dest == null or not is_instance_valid(dest):
		return
	var player: Node3D = find_player_body()
	if player == null:
		return
	var to: Vector3 = Vector3.ZERO
	if dest.has_method("get_exit_position"):
		to = dest.call("get_exit_position") as Vector3
	elif dest is Node3D:
		to = (dest as Node3D).global_position + Vector3(0, 0.2, 0)
	var now: float = Time.get_ticks_msec() / 1000.0
	# Cooldown on both ends so you don't bounce back instantly
	portal.set("_cooldown_until", now + cooldown_sec)
	dest.set("_cooldown_until", now + cooldown_sec)
	_move_player(player, to)
	set_status("Warped %s → %s" % [portal_id, dest_id])
	log_line("warp %s -> %s  %s" % [portal_id, dest_id, str(to)])


func _move_player(p: Node3D, to: Vector3) -> void:
	if p.has_method("teleport"):
		p.call("teleport", to)
	else:
		p.global_position = to
		if "velocity" in p:
			p.velocity = Vector3.ZERO
		if p.has_method("reset_physics_interpolation"):
			p.reset_physics_interpolation()


func apply_settings_to_selected() -> String:
	var sel := _selected_ids()
	if sel.is_empty():
		# apply as new defaults for future places
		_pull_ui_to_defaults()
		return "Defaults updated (no portal selected)."
	_pull_ui_to_defaults()
	var s := current_settings()
	for id in sel:
		var p = portals[id]
		if p != null and is_instance_valid(p):
			p.apply_live_settings(s)
	return "Applied look to %s portal(s)." % sel.size()


func _pull_ui_to_defaults() -> void:
	if _style_option != null:
		var idx: int = _style_option.selected
		style_mode = "warpgate" if idx <= 0 else "crt"
	if _color_picker:
		default_tint = _color_picker.color
	if _scan_slider:
		scanline_strength = _scan_slider.value
	if _vig_slider:
		vignette_strength = _vig_slider.value
	if _flick_slider:
		flicker_strength = _flick_slider.value
	if _line_slider:
		line_strength = _line_slider.value
	if _tint_slider:
		tint_strength = _tint_slider.value
	if _flow_slider:
		flow_speed = _flow_slider.value
	if _glitch_slider:
		glitch_strength = _glitch_slider.value
	if _emission_slider:
		emission_strength = _emission_slider.value
	_push_shader_uniforms()
	_update_slider_visibility()


func _push_shader_uniforms() -> void:
	if _crt_mat != null:
		_crt_mat.set_shader_parameter("scanline_strength", scanline_strength)
		_crt_mat.set_shader_parameter("vignette_strength", vignette_strength)
		_crt_mat.set_shader_parameter("flicker_strength", flicker_strength)
		_crt_mat.set_shader_parameter("line_strength", line_strength)
		_crt_mat.set_shader_parameter("tint_color", default_tint)
		_crt_mat.set_shader_parameter("tint_strength", tint_strength)
	# Update portal ring preview border + fill
	if _portal_preview_ring != null:
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0, 0, 0, 0)
		st.border_color = default_tint
		st.set_border_width_all(4)
		st.set_corner_radius_all(48)
		_portal_preview_ring.add_theme_stylebox_override("panel", st)
	if _portal_preview_fill != null and _crt_mat == null:
		_portal_preview_fill.color = Color(default_tint.r, default_tint.g, default_tint.b, 0.55)
	if _portal_preview_label != null:
		var lab: String = "Portal"
		if _name_edit != null and _name_edit.text.strip_edges() != "":
			lab = _name_edit.text.strip_edges()
		var mode_tag: String = "WG" if style_mode == "warpgate" else "CRT"
		_portal_preview_label.text = "%s · %s" % [lab, mode_tag]
		_portal_preview_label.add_theme_color_override("font_color", default_tint.lightened(0.35))


func _update_slider_visibility() -> void:
	# Warpgate: flow / glitch / emission / scanlines matter more
	# CRT: vignette / flicker / line / tint amt
	var is_wg: bool = style_mode == "warpgate"
	_set_slider_row_visible(_flow_slider, is_wg)
	_set_slider_row_visible(_glitch_slider, is_wg)
	_set_slider_row_visible(_emission_slider, is_wg)
	_set_slider_row_visible(_vig_slider, not is_wg)
	_set_slider_row_visible(_flick_slider, not is_wg)
	_set_slider_row_visible(_line_slider, not is_wg)
	_set_slider_row_visible(_tint_slider, not is_wg)


func _set_slider_row_visible(slider: HSlider, on: bool) -> void:
	if slider == null:
		return
	var row: Node = slider.get_parent()
	if row is CanvasItem:
		(row as CanvasItem).visible = on


# ---------- Chat hook (/portal) ----------

func _try_hook_chat() -> void:
	# Best-effort: find a visible LineEdit that looks like chat and watch text_submitted
	_scan_for_chat(get_tree().root, 0)
	if _chat_line != null:
		_chat_hooked = true
		log_line("chat LineEdit hooked for /portal")
	else:
		# retry a few times as UI builds
		await get_tree().create_timer(2.0).timeout
		_scan_for_chat(get_tree().root, 0)
		if _chat_line != null:
			_chat_hooked = true
			log_line("chat LineEdit hooked for /portal (late)")
		else:
			log_line("no chat LineEdit found yet — use F9 / menu; will keep looking")


func _scan_for_chat(n: Node, depth: int) -> void:
	if depth > 12 or _chat_line != null:
		return
	if n is LineEdit:
		var le := n as LineEdit
		var nm := String(le.name).to_lower()
		var ph := String(le.placeholder_text).to_lower()
		if "chat" in nm or "message" in nm or "chat" in ph or "say" in ph or "type" in ph:
			_bind_chat_line(le)
			return
		# also catch generic focused chat fields that accept / commands
		if le.visible and le.editable and (ph.begins_with("/") or "command" in ph):
			_bind_chat_line(le)
			return
	for c in n.get_children():
		_scan_for_chat(c, depth + 1)


func _bind_chat_line(le: LineEdit) -> void:
	if _chat_line == le:
		return
	_chat_line = le
	if not le.text_submitted.is_connected(_on_chat_submitted):
		le.text_submitted.connect(_on_chat_submitted)


func _on_chat_submitted(text: String) -> void:
	var s := text.strip_edges()
	if s.to_lower().begins_with("/portal"):
		# clear so HOOD doesn't show unknown command if possible
		if _chat_line:
			_chat_line.text = ""
		toggle_ui()
		set_status("Portal menu opened via /portal")


func _process(_delta: float) -> void:
	# Keep ghost in front of the player while placing
	if _placing and _ghost != null and is_instance_valid(_ghost):
		var player: Node3D = find_player_body()
		if player != null:
			_update_ghost_transform(player)
	# Periodic light rescan if not hooked yet
	if not _chat_hooked and Engine.get_process_frames() % 120 == 0:
		_scan_for_chat(get_tree().root, 0)
		if _chat_line != null:
			_chat_hooked = true
			log_line("chat LineEdit hooked for /portal")


# ---------- UI ----------

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "CTMPortalsLayer"
	_layer.layer = 121
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)

	_panel = PanelContainer.new()
	_panel.name = "PortalsPanel"
	_panel.visible = false
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(540, 680)
	_panel.offset_left = -260
	_panel.offset_top = -280
	_panel.offset_right = 260
	_panel.offset_bottom = 280
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.07, 0.10, 0.96)
	style.border_color = Color(0.20, 0.85, 1.0, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	_panel.add_theme_stylebox_override("panel", style)
	_layer.add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "CTM Portals  ·  v%s" % VERSION
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(toggle_ui)
	header.add_child(title)
	header.add_child(close_btn)
	vbox.add_child(header)

	_status = Label.new()
	_status.text = "F9 menu · F4 place ghost · Esc cancel · /portal in chat"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status)

	# Actions — two rows so buttons stay readable and spaced
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	var b_place := Button.new()
	b_place.text = "Place"
	b_place.custom_minimum_size = Vector2(88, 32)
	b_place.focus_mode = Control.FOCUS_NONE
	b_place.pressed.connect(func(): set_status(place_portal_here()))
	var b_link := Button.new()
	b_link.text = "Link"
	b_link.custom_minimum_size = Vector2(88, 32)
	b_link.focus_mode = Control.FOCUS_NONE
	b_link.pressed.connect(func(): set_status(link_selected_pair()))
	var b_pend := Button.new()
	b_pend.text = "Mark link"
	b_pend.custom_minimum_size = Vector2(88, 32)
	b_pend.focus_mode = Control.FOCUS_NONE
	b_pend.pressed.connect(func(): set_status(start_link_from_selected()))
	var b_del := Button.new()
	b_del.text = "Remove"
	b_del.custom_minimum_size = Vector2(88, 32)
	b_del.focus_mode = Control.FOCUS_NONE
	b_del.pressed.connect(func():
		var sel := _selected_ids()
		if sel.is_empty():
			set_status("Select a portal to remove.")
		else:
			set_status(remove_portal(sel[0]))
	)
	var b_clear := Button.new()
	b_clear.text = "Clear all"
	b_clear.custom_minimum_size = Vector2(88, 32)
	b_clear.focus_mode = Control.FOCUS_NONE
	b_clear.pressed.connect(func(): set_status(clear_all_portals()))
	actions.add_child(b_place)
	actions.add_child(b_link)
	actions.add_child(b_pend)
	actions.add_child(b_del)
	actions.add_child(b_clear)
	vbox.add_child(actions)

	# List
	var list_lbl := Label.new()
	list_lbl.text = "Placed portals (Ctrl+click for multi-select)"
	vbox.add_child(list_lbl)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(0, 110)
	_list.select_mode = ItemList.SELECT_MULTI
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_list)

	# Customize
	var cust := Label.new()
	cust.text = "Customize look"
	cust.add_theme_font_size_override("font_size", 15)
	vbox.add_child(cust)

	# Portal preview (ring + CRT fill) so you see the actual look
	var preview_wrap := CenterContainer.new()
	preview_wrap.custom_minimum_size = Vector2(0, 100)
	vbox.add_child(preview_wrap)
	_portal_preview_ring = Panel.new()
	_portal_preview_ring.custom_minimum_size = Vector2(160, 90)
	var ring_style := StyleBoxFlat.new()
	ring_style.bg_color = Color(0, 0, 0, 0)
	ring_style.border_color = default_tint
	ring_style.set_border_width_all(4)
	ring_style.set_corner_radius_all(48)
	_portal_preview_ring.add_theme_stylebox_override("panel", ring_style)
	preview_wrap.add_child(_portal_preview_ring)
	var fill_margin := MarginContainer.new()
	fill_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fill_margin.add_theme_constant_override("margin_left", 8)
	fill_margin.add_theme_constant_override("margin_right", 8)
	fill_margin.add_theme_constant_override("margin_top", 8)
	fill_margin.add_theme_constant_override("margin_bottom", 8)
	_portal_preview_ring.add_child(fill_margin)
	_portal_preview_fill = ColorRect.new()
	_portal_preview_fill.color = Color(default_tint.r, default_tint.g, default_tint.b, 0.55)
	fill_margin.add_child(_portal_preview_fill)
	_crt_preview = _portal_preview_fill
	var sh_path := _dir.path_join("shaders/crt.gdshader")
	if ResourceLoader.exists(sh_path):
		var sh = load(sh_path)
		if sh:
			_crt_mat = ShaderMaterial.new()
			_crt_mat.shader = sh
			_portal_preview_fill.material = _crt_mat
			_push_shader_uniforms()
	_portal_preview_label = Label.new()
	_portal_preview_label.text = "Portal"
	_portal_preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portal_preview_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portal_preview_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portal_preview_label.add_theme_font_size_override("font_size", 14)
	_portal_preview_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portal_preview_ring.add_child(_portal_preview_label)

	var name_row := HBoxContainer.new()
	var name_l := Label.new()
	name_l.text = "Label"
	name_l.custom_minimum_size = Vector2(90, 0)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Portal name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(_t): _push_shader_uniforms())
	name_row.add_child(name_l)
	name_row.add_child(_name_edit)
	vbox.add_child(name_row)

	var style_row := HBoxContainer.new()
	var style_l := Label.new()
	style_l.text = "Shader"
	style_l.custom_minimum_size = Vector2(90, 0)
	_style_option = OptionButton.new()
	_style_option.add_item("Warpgate", 0)
	_style_option.add_item("CRT", 1)
	_style_option.selected = 0 if style_mode == "warpgate" else 1
	_style_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_option.item_selected.connect(func(_i): _pull_ui_to_defaults())
	style_row.add_child(style_l)
	style_row.add_child(_style_option)
	vbox.add_child(style_row)

	var color_row := HBoxContainer.new()
	var color_l := Label.new()
	color_l.text = "Tint"
	color_l.custom_minimum_size = Vector2(90, 0)
	_color_picker = ColorPickerButton.new()
	_color_picker.color = default_tint
	_color_picker.custom_minimum_size = Vector2(120, 0)
	_color_picker.color_changed.connect(func(_c): _pull_ui_to_defaults())
	color_row.add_child(color_l)
	color_row.add_child(_color_picker)
	vbox.add_child(color_row)

	_scan_slider = _make_slider_row(vbox, "Scanlines", 0.0, 1.0, scanline_strength)
	_flow_slider = _make_slider_row(vbox, "Flow", 0.0, 2.0, flow_speed)
	_glitch_slider = _make_slider_row(vbox, "Glitch", 0.0, 0.1, glitch_strength)
	_emission_slider = _make_slider_row(vbox, "Emission", 0.0, 6.0, emission_strength)
	_vig_slider = _make_slider_row(vbox, "Vignette", 0.0, 1.0, vignette_strength)
	_flick_slider = _make_slider_row(vbox, "Flicker", 0.0, 0.1, flicker_strength)
	_line_slider = _make_slider_row(vbox, "H-Line", 0.0, 1.0, line_strength)
	_tint_slider = _make_slider_row(vbox, "Tint amt", 0.0, 1.0, tint_strength)
	_update_slider_visibility()

	var apply_btn := Button.new()
	apply_btn.text = "Apply look to selected / set defaults"
	apply_btn.focus_mode = Control.FOCUS_NONE
	apply_btn.pressed.connect(func(): set_status(apply_settings_to_selected()))
	vbox.add_child(apply_btn)

	var tip := Label.new()
	tip.text = "Tip: Warpgate uses HOOD mesh when available. Place → aim ghost → F4. Link two, walk through to travel."
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_font_size_override("font_size", 12)
	tip.modulate = Color(0.7, 0.85, 0.95)
	vbox.add_child(tip)


func _make_slider_row(parent: VBoxContainer, label: String, mn: float, mx: float, val: float) -> HSlider:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = 0.01
	s.value = val
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(_v): _pull_ui_to_defaults())
	row.add_child(l)
	row.add_child(s)
	parent.add_child(row)
	return s


func _refresh_list() -> void:
	if _list == null:
		return
	_list.clear()
	var keys := portals.keys()
	keys.sort()
	for id in keys:
		var p = portals[id]
		if p == null or not is_instance_valid(p):
			continue
		var linked: String = str(p.linked_id) if p.get("linked_id") != null else ""
		var link: String = linked if linked != "" else "—"
		var pos: Vector3 = p.global_position as Vector3
		var label: String = str(p.label_text) if p.get("label_text") != null else str(id)
		_list.add_item("%s  [%s]  → %s  (%.0f, %.0f, %.0f)" % [id, label, link, pos.x, pos.y, pos.z])


func toggle_ui() -> void:
	_ui_open = not _ui_open
	if _panel:
		_panel.visible = _ui_open
	if _ui_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_refresh_list()
		# push current defaults into controls
		if _style_option:
			_style_option.selected = 0 if style_mode == "warpgate" else 1
		if _color_picker:
			_color_picker.color = default_tint
		if _scan_slider:
			_scan_slider.value = scanline_strength
		if _flow_slider:
			_flow_slider.value = flow_speed
		if _glitch_slider:
			_glitch_slider.value = glitch_strength
		if _emission_slider:
			_emission_slider.value = emission_strength
		if _vig_slider:
			_vig_slider.value = vignette_strength
		if _flick_slider:
			_flick_slider.value = flicker_strength
		if _line_slider:
			_line_slider.value = line_strength
		if _tint_slider:
			_tint_slider.value = tint_strength
		_update_slider_visibility()
		_push_shader_uniforms()
	log_line("UI %s" % ("OPEN" if _ui_open else "closed"))
