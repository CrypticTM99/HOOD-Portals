# Key interceptor - attched to /root
extends Node

var owner_node: Node


func _input(event: InputEvent) -> void:
	if owner_node != null and is_instance_valid(owner_node):
		owner_node.key_event(event)
