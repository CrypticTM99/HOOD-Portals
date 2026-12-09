extends Node
## CTM Portals entry for HOOD Mod Loader (mod.json -> entry: "main.gd").
## Boots portals_core as a child host.

const CORE := "portals_core.gd"

var _core: Node


func _mod_init(_hood, manifest: Dictionary) -> void:
	_boot()
	print("[CTMPortals] modloader entry ok id=%s v%s" % [manifest.get("id", "?"), manifest.get("version", "?")])


func _ready() -> void:
	if get_script() and (get_script() as Script).resource_path.ends_with("main.gd"):
		if _core == null:
			_boot()


func _boot() -> void:
	if _core != null and is_instance_valid(_core):
		return
	var base := (get_script() as Script).resource_path.get_base_dir()
	var path := base.path_join(CORE)
	if not ResourceLoader.exists(path):
		push_error("[CTMPortals] missing " + path)
		return
	var scr = load(path)
	if scr == null or not scr.can_instantiate():
		push_error("[CTMPortals] cannot instance portals_core")
		return
	_core = scr.new()
	_core.name = "CTMPortals"
	add_child(_core)
