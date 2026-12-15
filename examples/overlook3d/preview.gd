@tool
extends EditorPlugin

const Studio = preload("res://addons/godot_ui_studio/editor/studio.gd")
const Valley = preload("valley.gd")
const SAMPLE := "res://examples/overlook3d/overlook.gdui"

func _enter_tree() -> void:
	get_tree().node_added.connect(_on_added)

func _exit_tree() -> void:
	get_tree().node_added.disconnect(_on_added)

# Only the sample's viewport gets our renderer. The editor never runs document scripts.
func _on_added(node: Node) -> void:
	if not node is SubViewportContainer or node.name != &"Landscape":
		return
	var view := node.get_viewport().get_parent()
	if not view is Studio.Preview:
		return
	var parent := view.get_parent()
	while parent and not parent is Studio:
		parent = parent.get_parent()
	if not parent or parent.path != SAMPLE or node.get_parent() != view._root:
		return
	if view._root.get_node_or_null("UIState") is Studio.Compiler.UIState:
		_attach.call_deferred(weakref(node))

func _attach(target: WeakRef) -> void:
	# Switching tabs or editing again may have destroyed the previous preview.
	var node := target.get_ref() as SubViewportContainer
	if node and node.is_inside_tree() and node.get_child_count() == 0:
		node.add_child(Valley.new())
