extends MeshInstance3D
## Slow spin helper for portal ring / frame meshes.

@export var rotation_speed: float = 45.0
@export var reverse_direction: bool = false
@export var axis: Vector3 = Vector3(0, 0, 1)

func _process(delta: float) -> void:
	var direction := -1.0 if reverse_direction else 1.0
	rotate_object_local(axis.normalized(), deg_to_rad(rotation_speed * direction) * delta)
