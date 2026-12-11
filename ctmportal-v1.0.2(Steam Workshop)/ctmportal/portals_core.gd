extends Node
## CTM Portals — place, link, and walk through portals on the HOOD map.
## Loader: mods/CTMPortals + mod.json (entry main.gd)
## Classic: CTMPortals="*res://CTMPortals/portals_core.gd"

const VERSION := "1.0.2"
const TAG := "[CTMPortals]"
const SESSION_PATH := "user://ctm_portals_session.json"

var _dir: String = ""
var _keys: Node = null
var key_toggle: int = KEY_F10
var key_place: int = KEY_F4
var _last_key_frame: int = -1
var _rebind_target: String = ""  # "toggle" | "place" while waiting for a key

var portals: Dictionary = {}
var _next_id: int = 1
var _pending_link_id: String = ""
var _world_root: Node = null

var _placing: bool = false
var _ghost: Node3D = null
var _ghost_yaw: float = 0.0

var cooldown_sec: float = 1.25
var max_portals: int = 10
var auto_save_session: bool = false
var default_tint: Color = Color(1.0, 0.85, 0.25)
var scanline_strength: float = 0.18
var flow_speed: float = 0.55
var glitch_strength: float = 0.035
var emission_strength: float = 3.2
var pulse_strength: float = 0.55
var pulse_speed: float = 1.35
var ring_radius: float = 1.2
var ring_height: float = 3.45
var trigger_radius: float = 1.2
var show_labels: bool = true
var label_draw_distance: float = 18.0

var _max_portals_spin: SpinBox = null
var _auto_save_check: CheckBox = null
var _show_labels_check: CheckBox = null
var _label_dist_slider: HSlider = null

var _ui_open := false
var _layer: CanvasLayer = null
var _panel: PanelContainer = null
var _title: Label = null
var _status: Label = null
var _body: VBoxContainer = null
var _tab_btns: Dictionary = {}
var _pages: Dictionary = {}
var _active_tab := ""

var _list: ItemList = null
var _name_edit: LineEdit = null
var _color_picker: ColorPickerButton = null
var _scan_slider: HSlider = null
var _flow_slider: HSlider = null
var _glitch_slider: HSlider = null
var _emission_slider: HSlider = null
var _pulse_slider: HSlider = null
var _pulse_speed_slider: HSlider = null
var _key_toggle_btn: Button = null
var _key_place_btn: Button = null
var _portal_preview_ring: Panel = null
var _portal_preview_fill: ColorRect = null

var _chat_hooked := false
var _chat_line: LineEdit = null


func _ready() -> void:
	_dir = (get_script() as Script).resource_path.get_base_dir()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_cfg()
	_install_keys()
	_build_ui()
	call_deferred("_try_find_world_root")
	call_deferred("_try_hook_chat")
	log_line("CTM Portals %s READY — %s menu, %s place" % [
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
	var t_s := str(cf.get_value("keys", "toggle", "F10")).strip_edges()
	var p_s := str(cf.get_value("keys", "place", "F4")).strip_edges()
	var t: int = OS.find_keycode_from_string(t_s)
	var p: int = OS.find_keycode_from_string(p_s)
	if t != KEY_NONE:
		key_toggle = t
	if p != KEY_NONE:
		key_place = p
	cooldown_sec = float(cf.get_value("portal", "cooldown_sec", 1.25))
	max_portals = int(cf.get_value("portal", "max_portals", 10))
	if max_portals < 1:
		max_portals = 1
	if max_portals > 50:
		max_portals = 50
	auto_save_session = bool(cf.get_value("portal", "auto_save_session", false))
	scanline_strength = float(cf.get_value("portal", "scanline_strength", 0.18))
	flow_speed = float(cf.get_value("portal", "flow_speed", 0.55))
	glitch_strength = float(cf.get_value("portal", "glitch_strength", 0.035))
	emission_strength = float(cf.get_value("portal", "emission_strength", 3.2))
	pulse_strength = float(cf.get_value("portal", "pulse_strength", 0.55))
	pulse_speed = float(cf.get_value("portal", "pulse_speed", 1.35))
	ring_radius = float(cf.get_value("portal", "ring_radius", 1.2))
	ring_height = float(cf.get_value("portal", "ring_height", 3.45))
	trigger_radius = float(cf.get_value("portal", "trigger_radius", 1.2))
	show_labels = bool(cf.get_value("portal", "show_labels", true))
	label_draw_distance = float(cf.get_value("portal", "label_draw_distance", 18.0))
	if label_draw_distance < 4.0:
		label_draw_distance = 4.0
	if label_draw_distance > 80.0:
		label_draw_distance = 80.0
	var col_s := str(cf.get_value("portal", "default_color", "#FFD940"))
	default_tint = Color.html(col_s)


func _save_cfg() -> void:
	var cf := ConfigFile.new()
	var path := _dir.path_join("portals.cfg")
	cf.load(path)  # keep unknown keys if present
	cf.set_value("keys", "toggle", OS.get_keycode_string(key_toggle))
	cf.set_value("keys", "place", OS.get_keycode_string(key_place))
	cf.set_value("portal", "cooldown_sec", cooldown_sec)
	cf.set_value("portal", "max_portals", max_portals)
	cf.set_value("portal", "auto_save_session", auto_save_session)
	cf.set_value("portal", "scanline_strength", scanline_strength)
	cf.set_value("portal", "flow_speed", flow_speed)
	cf.set_value("portal", "glitch_strength", glitch_strength)
	cf.set_value("portal", "emission_strength", emission_strength)
	cf.set_value("portal", "pulse_strength", pulse_strength)
	cf.set_value("portal", "pulse_speed", pulse_speed)
	cf.set_value("portal", "ring_radius", ring_radius)
	cf.set_value("portal", "ring_height", ring_height)
	cf.set_value("portal", "trigger_radius", trigger_radius)
	cf.set_value("portal", "show_labels", show_labels)
	cf.set_value("portal", "label_draw_distance", label_draw_distance)
	cf.set_value("portal", "default_color", default_tint.to_html(false))
	var err := cf.save(path)
	if err != OK:
		log_line("could not save portals.cfg (%s)" % err)


func _install_keys() -> void:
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
	if code == KEY_NONE:
		return

	# Rebind capture
	if _rebind_target != "":
		if code == KEY_ESCAPE:
			_rebind_target = ""
			_refresh_key_buttons()
			set_status("Rebind cancelled.")
			_mark_handled()
			return
		if _rebind_target == "toggle":
			key_toggle = code
		elif _rebind_target == "place":
			key_place = code
		_rebind_target = ""
		_save_cfg()
		_refresh_key_buttons()
		_refresh_status_hint()
		set_status("Bound %s." % OS.get_keycode_string(code))
		_mark_handled()
		return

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
	if handled:
		_mark_handled()


func _mark_handled() -> void:
	if _keys != null and is_instance_valid(_keys):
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
	if _status:
		_status.text = msg


func find_player_body() -> Node3D:
	var tree := get_tree()
	if tree == null:
		return null
	for g in [&"local_player", &"player"]:
		var p = tree.get_first_node_in_group(g)
		if p is Node3D:
			return p as Node3D
	return _find_player_walk(tree.root, 0)


func _find_player_walk(n: Node, depth: int) -> Node3D:
	if depth > 12 or n == null:
		return null
	if n is CharacterBody3D and ("velocity" in n or n.has_method("teleport")):
		return n as Node3D
	for c in n.get_children():
		var r := _find_player_walk(c, depth + 1)
		if r:
			return r
	return null


func _try_find_world_root() -> void:
	_world_root = _world_parent()


func _world_parent() -> Node:
	# Same approach as Cipher builder: parent next to the local player so the
	# object lands in the active streamed world / SubViewport, not under /root.
	var tree := get_tree()
	if tree == null:
		return self
	var player = tree.get_first_node_in_group(&"local_player")
	if player is Node and (player as Node).get_parent() != null:
		return (player as Node).get_parent()
	if tree.current_scene != null:
		return tree.current_scene
	var body := find_player_body()
	if body != null and body.get_parent() != null:
		return body.get_parent()
	return tree.root


func current_settings() -> Dictionary:
	var lab: String = "Portal"
	if _name_edit != null:
		lab = _name_edit.text.strip_edges()
		if lab == "":
			lab = "Portal"
	return {
		"tint_color": default_tint,
		"scanline_strength": scanline_strength,
		"flow_speed": flow_speed,
		"glitch_strength": glitch_strength,
		"emission_strength": emission_strength,
		"pulse_strength": pulse_strength,
		"pulse_speed": pulse_speed,
		"ring_radius": ring_radius,
		"ring_height": ring_height,
		"trigger_radius": trigger_radius,
		"show_labels": show_labels,
		"label_draw_distance": label_draw_distance,
		"label": lab,
	}


func start_placement() -> String:
	var player: Node3D = find_player_body()
	if player == null:
		return "Load into the city first."
	_try_find_world_root()
	if _world_root == null:
		return "No world root."
	if portals.size() >= max_portals and not _placing:
		return "Portal limit reached (%d/%d). Remove some or raise Max portals in Session." % [portals.size(), max_portals]
	if _placing:
		return confirm_placement()
	_placing = true
	_spawn_ghost(player)
	if _ui_open:
		toggle_ui()
	return "Ghost active — aim, %s to place, Esc to cancel." % OS.get_keycode_string(key_place)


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
	_try_find_world_root()
	if _world_root == null:
		log_line("ghost: no world parent")
		return
	_ghost = Node3D.new()
	_ghost.name = "CTMPortalGhost"
	_ghost.process_mode = Node.PROCESS_MODE_DISABLED
	_world_root.add_child(_ghost)
	var tint: Color = default_tint
	var stone := StandardMaterial3D.new()
	stone.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stone.albedo_color = Color(0.75, 0.78, 0.82, 0.55)
	stone.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	stone.cull_mode = BaseMaterial3D.CULL_DISABLED
	var energy := StandardMaterial3D.new()
	energy.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	energy.albedo_color = Color(tint.r, tint.g, tint.b, 0.55)
	energy.emission_enabled = true
	energy.emission = tint
	energy.emission_energy_multiplier = 3.0
	energy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	energy.cull_mode = BaseMaterial3D.CULL_DISABLED
	var half_w: float = ring_radius + 0.35
	var h: float = ring_height
	var t: float = 0.5
	var d: float = 0.6
	for side in [-1.0, 1.0]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(t, h, d)
		mi.mesh = box
		mi.material_override = stone
		mi.position = Vector3(side * half_w, h * 0.5, 0.0)
		_ghost.add_child(mi)
	var lintel := MeshInstance3D.new()
	var lbox := BoxMesh.new()
	lbox.size = Vector3(half_w * 2.0 + t, 0.45, d)
	lintel.mesh = lbox
	lintel.material_override = stone
	lintel.position = Vector3(0.0, h + 0.2, 0.0)
	_ghost.add_child(lintel)
	var plane := MeshInstance3D.new()
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(ring_radius * 1.8, ring_height * 0.9)
	pmesh.orientation = PlaneMesh.FACE_Z
	plane.mesh = pmesh
	plane.material_override = energy
	plane.position = Vector3(0.0, ring_height * 0.5, 0.05)
	_ghost.add_child(plane)
	_strip_collisions(_ghost)
	_update_ghost_transform(player)
	log_line("ghost spawned under %s" % _world_root.get_path())


func _strip_collisions(n: Node) -> void:
	if n is CollisionObject3D:
		(n as CollisionObject3D).collision_layer = 0
		(n as CollisionObject3D).collision_mask = 0
	for c in n.get_children():
		_strip_collisions(c)


func _update_ghost_transform(player: Node3D) -> void:
	if _ghost == null or not is_instance_valid(_ghost) or player == null:
		return
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3(0, 0, -1)
	forward = forward.normalized()
	var pos: Vector3 = player.global_position + forward * 3.0
	pos.y = player.global_position.y
	_ghost.global_position = pos
	_ghost_yaw = atan2(forward.x, forward.z)
	_ghost.rotation = Vector3(0, _ghost_yaw, 0)


func _spawn_portal_at(pos: Vector3, yaw: float = 0.0, force_id: String = "", settings_override: Dictionary = {}) -> String:
	_try_find_world_root()
	if _world_root == null:
		return "No world parent — load into the city first."
	if portals.size() >= max_portals:
		return "Portal limit reached (%d). Raise Max portals in Settings or remove some." % max_portals
	var id: String = force_id
	if id == "":
		id = str(_next_id)
		_next_id += 1
	else:
		# Keep _next_id ahead of numeric ids
		if id.is_valid_int():
			var n: int = int(id)
			if n >= _next_id:
				_next_id = n + 1
	var path := _dir.path_join("portal_entity.gd")
	var scr = load(path)
	if scr == null or not scr.can_instantiate():
		return "portal_entity.gd missing."
	var portal = scr.new()
	_world_root.add_child(portal)
	var settings: Dictionary = settings_override if not settings_override.is_empty() else current_settings()
	portal.call("setup", self, id, pos, settings)
	if portal is Node3D:
		(portal as Node3D).rotation.y = yaw
		(portal as Node3D).global_position = pos
	portals[id] = portal
	if _pending_link_id != "" and _pending_link_id != id and portals.has(_pending_link_id):
		link_portals(_pending_link_id, id)
		_pending_link_id = ""
	_refresh_list()
	_maybe_auto_save()
	log_line("placed portal %s at %s under %s" % [id, str(pos), str(_world_root.get_path())])
	return "Placed portal %s (%d/%d)." % [id, portals.size(), max_portals]


func place_portal_here() -> String:
	return start_placement()


func remove_portal(id: String) -> String:
	if not portals.has(id):
		return "No portal %s." % id
	_clear_link_of(id)
	var p = portals[id]
	portals.erase(id)
	if p != null and is_instance_valid(p):
		p.queue_free()
	_refresh_list()
	_maybe_auto_save()
	return "Removed portal %s (%d/%d)." % [id, portals.size(), max_portals]


func clear_all_portals() -> String:
	var ids := portals.keys()
	for id in ids:
		remove_portal(str(id))
	_maybe_auto_save()
	return "Cleared all portals."


func _maybe_auto_save() -> void:
	if auto_save_session:
		save_session()


func save_session() -> String:
	var list: Array = []
	var keys: Array = portals.keys()
	keys.sort()
	for id in keys:
		var p = portals[id]
		if p == null or not is_instance_valid(p):
			continue
		if p.has_method("to_dict"):
			list.append(p.call("to_dict"))
		else:
			var pos: Vector3 = p.global_position if p is Node3D else Vector3.ZERO
			list.append({
				"id": str(id),
				"linked_id": str(p.get("linked_id")) if p.get("linked_id") != null else "",
				"label": str(p.get("label_text")) if p.get("label_text") != null else str(id),
				"pos": [pos.x, pos.y, pos.z],
				"yaw": float(p.rotation.y) if p is Node3D else 0.0,
			})
	# Cap to max_portals
	if list.size() > max_portals:
		list = list.slice(0, max_portals)
	var payload := {
		"version": VERSION,
		"saved_at": Time.get_datetime_string_from_system(true),
		"max_portals": max_portals,
		"portals": list,
	}
	var json := JSON.stringify(payload, "\t")
	var f := FileAccess.open(SESSION_PATH, FileAccess.WRITE)
	if f == null:
		var err := FileAccess.get_open_error()
		log_line("session save failed (%s)" % str(err))
		return "Could not write session file."
	f.store_string(json)
	f.close()
	log_line("session saved %d portal(s) → %s" % [list.size(), SESSION_PATH])
	return "Saved %d portal(s) to this session." % list.size()


func load_session() -> String:
	if not FileAccess.file_exists(SESSION_PATH):
		return "No saved session yet. Place portals and press Save session."
	var f := FileAccess.open(SESSION_PATH, FileAccess.READ)
	if f == null:
		return "Could not open session file."
	var text := f.get_as_text()
	f.close()
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		return "Session file is invalid."
	var list = data.get("portals", [])
	if typeof(list) != TYPE_ARRAY:
		return "Session has no portal list."
	var prev_auto: bool = auto_save_session
	auto_save_session = false
	# Clear current and rebuild
	var ids := portals.keys()
	for id in ids:
		var p = portals[id]
		portals.erase(id)
		if p != null and is_instance_valid(p):
			p.queue_free()
	_pending_link_id = ""
	var spawned := 0
	var limit: int = max_portals
	for entry in list:
		if spawned >= limit:
			break
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var pos_arr = entry.get("pos", [0, 0, 0])
		if typeof(pos_arr) != TYPE_ARRAY or pos_arr.size() < 3:
			continue
		var pos: Vector3 = Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
		var yaw: float = float(entry.get("yaw", 0.0))
		var pid: String = str(entry.get("id", ""))
		var settings := {
			"label": str(entry.get("label", pid)),
			"tint_color": str(entry.get("tint_color", default_tint.to_html(false))),
			"scanline_strength": float(entry.get("scanline_strength", scanline_strength)),
			"flow_speed": float(entry.get("flow_speed", flow_speed)),
			"glitch_strength": float(entry.get("glitch_strength", glitch_strength)),
			"emission_strength": float(entry.get("emission_strength", emission_strength)),
			"pulse_strength": float(entry.get("pulse_strength", pulse_strength)),
			"pulse_speed": float(entry.get("pulse_speed", pulse_speed)),
			"show_labels": bool(entry.get("show_labels", show_labels)),
			"label_draw_distance": float(entry.get("label_draw_distance", label_draw_distance)),
		}
		var msg := _spawn_portal_at(pos, yaw, pid, settings)
		if msg.begins_with("Placed"):
			spawned += 1
	# Restore links after all exist
	for entry in list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var a_id: String = str(entry.get("id", ""))
		var b_id: String = str(entry.get("linked_id", ""))
		if a_id != "" and b_id != "" and portals.has(a_id) and portals.has(b_id):
			var a = portals[a_id]
			var b = portals[b_id]
			if a != null and b != null:
				a.call("set_linked", b_id)
				b.call("set_linked", a_id)
	auto_save_session = prev_auto
	_refresh_list()
	log_line("session loaded %d portal(s)" % spawned)
	return "Loaded %d portal(s) from session (limit %d)." % [spawned, max_portals]


func clear_session_file() -> String:
	if not FileAccess.file_exists(SESSION_PATH):
		return "No session file to delete."
	var da := DirAccess.open("user://")
	if da == null:
		return "Could not open user:// to delete session."
	var err := da.remove("ctm_portals_session.json")
	if err != OK:
		return "Could not delete session file (%s)." % str(err)
	return "Session file deleted."


func link_portals(a_id: String, b_id: String) -> String:
	if a_id == b_id:
		return "Cannot link a portal to itself."
	if not portals.has(a_id) or not portals.has(b_id):
		return "Both portals must exist."
	var a = portals[a_id]
	var b = portals[b_id]
	_clear_link_of(a_id)
	_clear_link_of(b_id)
	a.call("set_linked", b_id)
	b.call("set_linked", a_id)
	_refresh_list()
	_maybe_auto_save()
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


func on_portal_entered(portal: Node, body: Node) -> void:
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
	portal.set("_cooldown_until", now + cooldown_sec)
	dest.set("_cooldown_until", now + cooldown_sec)
	var moved := _move_player_or_vehicle(player, body, to)
	set_status("Warped %s → %s%s" % [portal_id, dest_id, " (vehicle)" if moved == "vehicle" else ""])
	log_line("warp %s -> %s  %s  mode=%s" % [portal_id, dest_id, str(to), moved])


func _resolve_vehicle(player: Node3D, body: Node) -> Node3D:
	if player == null:
		return null
	# 1) Body handed in is already the vehicle
	if body is Node3D and body != player:
		var b := body as Node3D
		if _node_looks_vehicle(b) and _player_tied_to(player, b):
			return b
	# 2) Player API
	if player.has_method("is_in_vehicle") and bool(player.call("is_in_vehicle")):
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
	# 3) Walk parents
	var up: Node = player.get_parent()
	var depth := 0
	while up != null and depth < 10:
		if up is Node3D and _node_looks_vehicle(up):
			return up as Node3D
		up = up.get_parent()
		depth += 1
	return null


func _node_looks_vehicle(n: Node) -> bool:
	if n == null:
		return false
	if n is VehicleBody3D:
		return true
	var cls := n.get_class().to_lower()
	var nm := String(n.name).to_lower()
	if "vehicle" in cls or "car" in cls or "bike" in cls or "truck" in cls:
		return true
	if "vehicle" in nm or "car" in nm or "bike" in nm or "truck" in nm or "van" in nm:
		return true
	if n.has_method("get_driver") or n.has_method("get_occupant"):
		return true
	if "driver" in n or "occupants" in n or "seats" in n:
		return true
	return false


func _player_tied_to(player: Node, vehicle: Node) -> bool:
	if player == null or vehicle == null:
		return false
	if vehicle.is_ancestor_of(player) or player.is_ancestor_of(vehicle):
		return true
	var walk: Node = player.get_parent()
	var depth := 0
	while walk != null and depth < 10:
		if walk == vehicle:
			return true
		walk = walk.get_parent()
		depth += 1
	if player.has_method("is_in_vehicle") and bool(player.call("is_in_vehicle")):
		return true
	return false


func _move_player_or_vehicle(player: Node3D, body: Node, to: Vector3) -> String:
	var vehicle := _resolve_vehicle(player, body)
	if vehicle != null and is_instance_valid(vehicle):
		_move_node3d(vehicle, to)
		# If the player is not parented under the vehicle, snap them too
		if not vehicle.is_ancestor_of(player):
			_move_node3d(player, to + Vector3(0, 0.05, 0))
		log_line("moved vehicle %s" % vehicle.name)
		return "vehicle"
	_move_node3d(player, to)
	return "player"


func _move_node3d(n: Node3D, to: Vector3) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n.has_method("teleport"):
		n.call("teleport", to)
	else:
		n.global_position = to
	if "velocity" in n:
		n.velocity = Vector3.ZERO
	if "linear_velocity" in n:
		n.linear_velocity = Vector3.ZERO
	if "angular_velocity" in n:
		n.angular_velocity = Vector3.ZERO
	if n is RigidBody3D:
		(n as RigidBody3D).sleeping = false
	if n.has_method("reset_physics_interpolation"):
		n.reset_physics_interpolation()


func _move_player(p: Node3D, to: Vector3) -> void:
	_move_node3d(p, to)

	_move_node3d(p, to)


func apply_settings_to_selected() -> String:
	var sel := _selected_ids()
	if sel.is_empty():
		_pull_ui_to_defaults()
		_save_cfg()
		return "Defaults updated (no portal selected)."
	_pull_ui_to_defaults()
	_save_cfg()
	var s := current_settings()
	for id in sel:
		var p = portals[id]
		if p != null and is_instance_valid(p) and p.has_method("apply_live_settings"):
			p.apply_live_settings(s)
	return "Applied look to %s portal(s)." % sel.size()


func _pull_ui_to_defaults() -> void:
	if _color_picker:
		default_tint = _color_picker.color
	if _scan_slider:
		scanline_strength = _scan_slider.value
	if _flow_slider:
		flow_speed = _flow_slider.value
	if _glitch_slider:
		glitch_strength = _glitch_slider.value
	if _emission_slider:
		emission_strength = _emission_slider.value
	if _pulse_slider:
		pulse_strength = _pulse_slider.value
	if _pulse_speed_slider:
		pulse_speed = _pulse_speed_slider.value
	if _show_labels_check:
		show_labels = _show_labels_check.button_pressed
	if _label_dist_slider:
		label_draw_distance = _label_dist_slider.value
	_push_shader_uniforms()


func _push_shader_uniforms() -> void:
	if _portal_preview_fill:
		_portal_preview_fill.color = Color(default_tint.r, default_tint.g, default_tint.b, 0.55)
	if _portal_preview_ring:
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0, 0, 0, 0)
		st.border_color = default_tint
		st.set_border_width_all(3)
		st.set_corner_radius_all(8)
		_portal_preview_ring.add_theme_stylebox_override("panel", st)


func _try_hook_chat() -> void:
	if _chat_hooked:
		return
	_scan_for_chat(get_tree().root, 0)


func _scan_for_chat(n: Node, depth: int) -> void:
	if _chat_hooked or depth > 14 or n == null:
		return
	if n is LineEdit:
		var le := n as LineEdit
		var ph := str(le.placeholder_text).to_lower()
		if le.visible and le.editable and (ph.begins_with("/") or "command" in ph or "chat" in ph):
			_bind_chat_line(le)
			return
	for c in n.get_children():
		_scan_for_chat(c, depth + 1)


func _bind_chat_line(le: LineEdit) -> void:
	if _chat_hooked:
		return
	_chat_line = le
	_chat_hooked = true
	if not le.text_submitted.is_connected(_on_chat_submitted):
		le.text_submitted.connect(_on_chat_submitted)
	log_line("chat hook bound")


func _on_chat_submitted(text: String) -> void:
	var t := text.strip_edges().to_lower()
	if t == "/portal" or t == "/portals":
		if not _ui_open:
			toggle_ui()
		if _chat_line:
			_chat_line.text = ""


func _process(_delta: float) -> void:
	if _placing and _ghost != null and is_instance_valid(_ghost):
		var player := find_player_body()
		if player:
			_update_ghost_transform(player)


# ---------------------------------------------------------------------------
# UI — Cipher-style tabs + scroll
# ---------------------------------------------------------------------------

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
	_panel.custom_minimum_size = Vector2(560, 540)
	_panel.offset_left = -280
	_panel.offset_top = -270
	_panel.offset_right = 280
	_panel.offset_bottom = 270
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.10, 0.96)
	style.border_color = Color(0.30, 0.78, 0.88, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	_panel.add_theme_stylebox_override("panel", style)
	_layer.add_child(_panel)
	_try_hood_theme()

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
	_title = Label.new()
	_title.text = "CTM Portals  ·  CrypticTM  ·  v%s" % VERSION
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.add_theme_font_size_override("font_size", 18)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(toggle_ui)
	header.add_child(_title)
	header.add_child(close_btn)
	vbox.add_child(header)

	var tabs := HBoxContainer.new()
	tabs.name = "Tabs"
	tabs.add_theme_constant_override("separation", 4)
	vbox.add_child(tabs)

	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_body)

	_status = Label.new()
	_refresh_status_hint()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_status)

	_add_tab(tabs, "Portals", _page_portals())
	_add_tab(tabs, "Look", _page_look())
	_add_tab(tabs, "Session", _page_session())
	_add_tab(tabs, "Keys", _page_keys())
	_add_tab(tabs, "Credits", _page_credits())
	show_tab("Portals")


func _add_tab(row: HBoxContainer, name: String, page: Control) -> void:
	var btn := Button.new()
	btn.text = name
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func(): show_tab(name))
	row.add_child(btn)
	page.visible = false
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(page)
	_tab_btns[name] = btn
	_pages[name] = page


func show_tab(name: String) -> void:
	_active_tab = name
	for k in _pages.keys():
		_pages[k].visible = (k == name)
		_tab_btns[k].button_pressed = (k == name)
	if name == "Session":
		_refresh_session_count_label()
		if _max_portals_spin:
			_max_portals_spin.value = max_portals
		if _auto_save_check:
			_auto_save_check.button_pressed = auto_save_session


func _scroll_wrap(inner: Control) -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	return scroll


func _page_portals() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var hint := Label.new()
	hint.text = "Place a ghost, confirm, then link two portals. Walk through to travel."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	box.add_child(hint)

	var name_row := HBoxContainer.new()
	var name_l := Label.new()
	name_l.text = "Label"
	name_l.custom_minimum_size = Vector2(50, 0)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Portal name"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_l)
	name_row.add_child(_name_edit)
	box.add_child(name_row)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	var b_place := Button.new()
	b_place.text = "Place"
	b_place.focus_mode = Control.FOCUS_NONE
	b_place.custom_minimum_size = Vector2(72, 30)
	b_place.pressed.connect(func(): set_status(place_portal_here()))
	actions.add_child(b_place)
	var b_link := Button.new()
	b_link.text = "Link"
	b_link.focus_mode = Control.FOCUS_NONE
	b_link.custom_minimum_size = Vector2(72, 30)
	b_link.pressed.connect(func(): set_status(link_selected_pair()))
	actions.add_child(b_link)
	var b_mark := Button.new()
	b_mark.text = "Mark"
	b_mark.focus_mode = Control.FOCUS_NONE
	b_mark.custom_minimum_size = Vector2(72, 30)
	b_mark.pressed.connect(func(): set_status(start_link_from_selected()))
	actions.add_child(b_mark)
	var b_remove := Button.new()
	b_remove.text = "Remove"
	b_remove.focus_mode = Control.FOCUS_NONE
	b_remove.custom_minimum_size = Vector2(72, 30)
	b_remove.pressed.connect(_on_remove_pressed)
	actions.add_child(b_remove)
	var b_clear := Button.new()
	b_clear.text = "Clear"
	b_clear.focus_mode = Control.FOCUS_NONE
	b_clear.custom_minimum_size = Vector2(72, 30)
	b_clear.pressed.connect(func(): set_status(clear_all_portals()))
	actions.add_child(b_clear)
	var b_save := Button.new()
	b_save.text = "Save"
	b_save.focus_mode = Control.FOCUS_NONE
	b_save.custom_minimum_size = Vector2(72, 30)
	b_save.pressed.connect(func(): set_status(save_session()))
	actions.add_child(b_save)
	var b_load := Button.new()
	b_load.text = "Load"
	b_load.focus_mode = Control.FOCUS_NONE
	b_load.custom_minimum_size = Vector2(72, 30)
	b_load.pressed.connect(func(): set_status(load_session()))
	actions.add_child(b_load)
	box.add_child(actions)

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.custom_minimum_size = Vector2(0, 220)
	_list.select_mode = ItemList.SELECT_MULTI
	_list.allow_reselect = true
	box.add_child(_list)

	return _scroll_wrap(box)



func _on_remove_pressed() -> void:
	var sel := _selected_ids()
	if sel.is_empty():
		set_status("Select a portal first.")
	else:
		set_status(remove_portal(sel[0]))


func _page_look() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var hint := Label.new()
	hint.text = "Tint and energy look. Apply to selected portals or set as defaults for new ones."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	box.add_child(hint)

	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 12)
	_portal_preview_ring = Panel.new()
	_portal_preview_ring.custom_minimum_size = Vector2(64, 64)
	_portal_preview_fill = ColorRect.new()
	_portal_preview_fill.custom_minimum_size = Vector2(48, 48)
	_portal_preview_fill.color = Color(default_tint.r, default_tint.g, default_tint.b, 0.55)
	var fill_wrap := CenterContainer.new()
	fill_wrap.custom_minimum_size = Vector2(64, 64)
	fill_wrap.add_child(_portal_preview_fill)
	preview_row.add_child(_portal_preview_ring)
	preview_row.add_child(fill_wrap)
	var color_l := Label.new()
	color_l.text = "Tint"
	_color_picker = ColorPickerButton.new()
	_color_picker.color = default_tint
	_color_picker.custom_minimum_size = Vector2(100, 28)
	_color_picker.color_changed.connect(func(_c): _pull_ui_to_defaults())
	preview_row.add_child(color_l)
	preview_row.add_child(_color_picker)
	box.add_child(preview_row)
	_push_shader_uniforms()

	_scan_slider = _make_slider_row(box, "Scanline", 0.0, 1.0, scanline_strength)
	_flow_slider = _make_slider_row(box, "Flow", 0.0, 2.0, flow_speed)
	_glitch_slider = _make_slider_row(box, "Glitch", 0.0, 0.2, glitch_strength)
	_emission_slider = _make_slider_row(box, "Emission", 0.0, 6.0, emission_strength)
	_pulse_slider = _make_slider_row(box, "Pulse", 0.0, 1.5, pulse_strength)
	_pulse_speed_slider = _make_slider_row(box, "Pulse spd", 0.2, 4.0, pulse_speed)

	_show_labels_check = CheckBox.new()
	_show_labels_check.text = "Show portal names"
	_show_labels_check.button_pressed = show_labels
	_show_labels_check.focus_mode = Control.FOCUS_NONE
	_show_labels_check.toggled.connect(func(on: bool):
		show_labels = on
		_pull_ui_to_defaults()
		_save_cfg()
		var s := current_settings()
		for id in portals.keys():
			var p = portals[id]
			if p != null and is_instance_valid(p) and p.has_method("apply_live_settings"):
				p.apply_live_settings(s)
	)
	box.add_child(_show_labels_check)

	_label_dist_slider = _make_slider_row(box, "Name range", 4.0, 60.0, label_draw_distance)

	var apply_btn := Button.new()
	apply_btn.text = "Apply to selected / save defaults"
	apply_btn.focus_mode = Control.FOCUS_NONE
	apply_btn.pressed.connect(func(): set_status(apply_settings_to_selected()))
	box.add_child(apply_btn)

	return _scroll_wrap(box)


func _page_session() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)

	var hint := Label.new()
	hint.text = "Save the portals you placed this session and load them later. Max portals is enforced on place and load."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	box.add_child(hint)

	var count := Label.new()
	count.name = "SessionCountHint"
	count.text = "Currently placed: %d / %d" % [portals.size(), max_portals]
	count.add_theme_font_size_override("font_size", 13)
	box.add_child(count)

	var max_row := HBoxContainer.new()
	max_row.add_theme_constant_override("separation", 10)
	var max_l := Label.new()
	max_l.text = "Max portals"
	max_l.custom_minimum_size = Vector2(120, 0)
	_max_portals_spin = SpinBox.new()
	_max_portals_spin.min_value = 1
	_max_portals_spin.max_value = 50
	_max_portals_spin.step = 1
	_max_portals_spin.value = max_portals
	_max_portals_spin.custom_minimum_size = Vector2(100, 0)
	_max_portals_spin.value_changed.connect(_on_max_portals_changed)
	max_row.add_child(max_l)
	max_row.add_child(_max_portals_spin)
	box.add_child(max_row)

	_auto_save_check = CheckBox.new()
	_auto_save_check.text = "Auto-save session when portals change"
	_auto_save_check.button_pressed = auto_save_session
	_auto_save_check.focus_mode = Control.FOCUS_NONE
	_auto_save_check.toggled.connect(_on_auto_save_toggled)
	box.add_child(_auto_save_check)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var b_save := Button.new()
	b_save.text = "Save session"
	b_save.focus_mode = Control.FOCUS_NONE
	b_save.custom_minimum_size = Vector2(120, 32)
	b_save.pressed.connect(func(): set_status(save_session()))
	row.add_child(b_save)
	var b_load := Button.new()
	b_load.text = "Load session"
	b_load.focus_mode = Control.FOCUS_NONE
	b_load.custom_minimum_size = Vector2(120, 32)
	b_load.pressed.connect(func():
		set_status(load_session())
		_refresh_session_count_label()
	)
	row.add_child(b_load)
	var b_del := Button.new()
	b_del.text = "Delete file"
	b_del.focus_mode = Control.FOCUS_NONE
	b_del.custom_minimum_size = Vector2(120, 32)
	b_del.pressed.connect(func(): set_status(clear_session_file()))
	row.add_child(b_del)
	box.add_child(row)

	var path_l := Label.new()
	path_l.text = "File: user://ctm_portals_session.json"
	path_l.add_theme_font_size_override("font_size", 11)
	path_l.modulate = Color(0.7, 0.85, 0.95)
	box.add_child(path_l)

	var note := Label.new()
	note.text = "Tip: link portals before saving so pairs restore on load. Limit default is 10 — change Max portals above."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 12)
	note.modulate = Color(0.75, 0.8, 0.85)
	box.add_child(note)

	return _scroll_wrap(box)


func _on_max_portals_changed(v: float) -> void:
	max_portals = clampi(int(v), 1, 50)
	_save_cfg()
	_refresh_session_count_label()
	set_status("Max portals set to %d." % max_portals)


func _on_auto_save_toggled(on: bool) -> void:
	auto_save_session = on
	_save_cfg()
	set_status("Auto-save session: %s" % ("ON" if on else "OFF"))


func _refresh_session_count_label() -> void:
	if _pages.has("Session"):
		var page: Control = _pages["Session"]
		var label = page.find_child("SessionCountHint", true, false)
		if label is Label:
			(label as Label).text = "Currently placed: %d / %d" % [portals.size(), max_portals]


func _page_keys() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)

	var hint := Label.new()
	hint.text = "Click a bind, then press a key. Esc cancels. Saved to portals.cfg."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	box.add_child(hint)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 10)
	var l1 := Label.new()
	l1.text = "Menu toggle"
	l1.custom_minimum_size = Vector2(120, 0)
	_key_toggle_btn = Button.new()
	_key_toggle_btn.focus_mode = Control.FOCUS_NONE
	_key_toggle_btn.custom_minimum_size = Vector2(120, 32)
	_key_toggle_btn.pressed.connect(func(): _begin_rebind("toggle"))
	row1.add_child(l1)
	row1.add_child(_key_toggle_btn)
	box.add_child(row1)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	var l2 := Label.new()
	l2.text = "Place / confirm"
	l2.custom_minimum_size = Vector2(120, 0)
	_key_place_btn = Button.new()
	_key_place_btn.focus_mode = Control.FOCUS_NONE
	_key_place_btn.custom_minimum_size = Vector2(120, 32)
	_key_place_btn.pressed.connect(func(): _begin_rebind("place"))
	row2.add_child(l2)
	row2.add_child(_key_place_btn)
	box.add_child(row2)

	var reset := Button.new()
	reset.text = "Reset to F10 / F4"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(_on_reset_keys)
	box.add_child(reset)

	_refresh_key_buttons()
	return _scroll_wrap(box)



func _on_reset_keys() -> void:
	key_toggle = KEY_F10
	key_place = KEY_F4
	_rebind_target = ""
	_save_cfg()
	_refresh_key_buttons()
	_refresh_status_hint()
	set_status("Keys reset.")


func _page_credits() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	var title := Label.new()
	title.text = "CTM Portals by CrypticTM"
	title.add_theme_font_size_override("font_size", 16)
	box.add_child(title)

	var body := Label.new()
	body.text = (
		"Version %s\n\n"
		+ "Place and link portals across the HOOD map. Warpgate mesh is used when the game provides it; otherwise a simple arch + energy surface is drawn.\n\n"
		+ "• CrypticTM — design & maintenance\n"
		+ "• HOOD / AOZ — game (not affiliated)\n\n"
		+ "MIT license. Single-player focused."
	) % VERSION
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 13)
	box.add_child(body)

	return _scroll_wrap(box)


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


func _begin_rebind(which: String) -> void:
	_rebind_target = which
	_refresh_key_buttons()
	set_status("Press a key for %s (Esc cancel)…" % which)


func _refresh_key_buttons() -> void:
	if _key_toggle_btn:
		if _rebind_target == "toggle":
			_key_toggle_btn.text = "…"
		else:
			_key_toggle_btn.text = OS.get_keycode_string(key_toggle)
	if _key_place_btn:
		if _rebind_target == "place":
			_key_place_btn.text = "…"
		else:
			_key_place_btn.text = OS.get_keycode_string(key_place)


func _refresh_status_hint() -> void:
	if _status:
		_status.text = "%s menu · %s place · Esc cancel · /portal in chat" % [
			OS.get_keycode_string(key_toggle),
			OS.get_keycode_string(key_place),
		]


func _refresh_list() -> void:
	if _list == null:
		return
	_list.clear()
	var keys: Array = portals.keys()
	keys.sort()
	for id in keys:
		var p = portals[id]
		if p == null or not is_instance_valid(p):
			continue
		var linked: String = str(p.get("linked_id")) if p.get("linked_id") != null else ""
		var link: String = linked if linked != "" else "—"
		var pos: Vector3 = (p as Node3D).global_position if p is Node3D else Vector3.ZERO
		var label: String = str(p.get("label_text")) if p.get("label_text") != null else str(id)
		_list.add_item("%s  [%s]  → %s  (%.0f, %.0f, %.0f)" % [id, label, link, pos.x, pos.y, pos.z])
	_refresh_session_count_label()


func _cls(name: String):
	for row in ProjectSettings.get_global_class_list():
		if String(row.get("class", "")) == name:
			var path: String = String(row.get("path", ""))
			if path != "":
				return load(path)
	return null


func _try_hood_theme() -> void:
	var theme_cls = _cls("UITheme")
	if theme_cls == null:
		return
	var th = null
	if theme_cls.has_method("get_theme"):
		th = theme_cls.get_theme()
	elif "theme" in theme_cls:
		th = theme_cls.get("theme")
	if th is Theme and _panel != null:
		_panel.theme = th
		log_line("applied HOOD UITheme")


func toggle_ui() -> void:
	_ui_open = not _ui_open
	if _panel:
		_panel.visible = _ui_open
	if _ui_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_try_hood_theme()
		_refresh_list()
		_refresh_session_count_label()
		if _max_portals_spin:
			_max_portals_spin.value = max_portals
		if _auto_save_check:
			_auto_save_check.button_pressed = auto_save_session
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
		if _pulse_slider:
			_pulse_slider.value = pulse_strength
		if _pulse_speed_slider:
			_pulse_speed_slider.value = pulse_speed
		if _show_labels_check:
			_show_labels_check.button_pressed = show_labels
		if _label_dist_slider:
			_label_dist_slider.value = label_draw_distance
		_refresh_key_buttons()
		_push_shader_uniforms()
	log_line("UI %s" % ("OPEN" if _ui_open else "closed"))
