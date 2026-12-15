@tool
extends Node

signal changed(key: String, value: Variant)

@export_storage var initial: Dictionary = {}
var _values := {}
var _applying := false
var _started := false

func _ready() -> void:
	if not Engine.is_editor_hint() and not _started:
		get_parent().ready.connect(_start, CONNECT_ONE_SHOT)

func _start() -> void:
	if _values.is_empty():
		_values = initial.duplicate(true)
	_started = true
	_refresh()

func reset() -> void:
	_values = initial.duplicate(true)
	_started = true
	_refresh()

func get_value(key: String) -> Variant:
	var value = initial.get(key) if _values.is_empty() else _values.get(key)
	return value.duplicate(true) if value is Array or value is Dictionary else value

func set_value(key: String, value: Variant) -> void:
	if _applying or not initial.has(key):
		return
	if _values.is_empty():
		_values = initial.duplicate(true)
	if not accepts(typeof(initial[key]), value):
		push_error("Invalid UI state value for '%s'." % key)
		return
	if value is Array or value is Dictionary:
		value = value.duplicate(true)
	elif _values[key] == value:
		return
	_values[key] = value
	# Children may provide data before the root can accept generated siblings.
	if _started:
		_refresh()
	changed.emit(key, value)

static func accepts(type: int, value: Variant) -> bool:
	return type == typeof(value) or (type in [TYPE_INT, TYPE_FLOAT] and (value is int or value is float))

static func input_signal(node: Node, property: String) -> String:
	if node is Range and property == "value":
		return "value_changed"
	if node is BaseButton and property == "button_pressed" and node.toggle_mode:
		return "toggled"
	if node is LineEdit and property == "text":
		return "text_changed"
	if node is OptionButton and property == "selected":
		return "item_selected"
	return ""

func _input_changed(value: Variant, key: String) -> void:
	set_value(key, value)

func _refresh() -> void:
	_applying = true
	_render(get_parent(), _values)
	_applying = false

static func resolve(scope: Dictionary, key: String) -> Variant:
	var value: Variant = scope
	for field in key.split("."):
		if not value is Dictionary or not value.has(field):
			return null
		value = value[field]
	return value

# Reuse rows by position. Changing an unrelated field preserves input focus.
func _render_block(marker: Node, scope: Dictionary) -> void:
	var block: Dictionary = marker.get_meta(&"_gdui_block")
	var value = resolve(scope, block.key)
	var items: Array = []
	if block.item == "":
		if value == true:
			items.append(true)
	elif value is Array:
		items = value
	var rows: Array = marker.get_meta(&"_gdui_rows", [])
	while rows.size() > items.size():
		var stale: Node = rows.pop_back()
		stale.get_parent().remove_child(stale)
		stale.queue_free()
	for i in items.size():
		var local := scope.duplicate()
		if block.item != "":
			local[block.item] = items[i]
		if i == rows.size():
			var instance: Node = block.scene.instantiate()
			instance.set_meta(&"_gdui_row", true)
			rows.append(instance)
			marker.get_parent().add_child(instance, true)
			marker.get_parent().move_child(instance, marker.get_index())
		_render(rows[i], local)
	marker.set_meta(&"_gdui_rows", rows)

func _render(node: Node, scope: Dictionary) -> void:
	if node.has_meta(&"_gdui_block"):
		_render_block(node, scope)
		return
	var bindings: Dictionary = node.get_meta(&"_gdui_bindings", {})
	for property in bindings:
		var key: String = bindings[property].key
		var value = resolve(scope, key)
		var type: int = bindings[property].type
		if type == TYPE_STRING:
			value = str(value) if value != null else ""
		elif not accepts(type, value):
			continue
		if node.get(property) != value:
			node.set(property, value)
		var event := input_signal(node, property)
		if event != "" and initial.has(key):
			var callback := _input_changed.bind(key)
			if not node.is_connected(event, callback):
				node.connect(event, callback)
	for child in node.get_children():
		if child != self and not child.has_meta(&"_gdui_row") and not child.has_meta(&"_gdui_nested") and child.scene_file_path == "":
			_render(child, scope)
