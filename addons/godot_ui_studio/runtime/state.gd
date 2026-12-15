@tool
extends Node

signal changed(key: String, value: Variant)

@export_storage var initial: Dictionary = {}
var _values := {}
var _applying := false

func _ready() -> void:
	if not Engine.is_editor_hint() and _values.is_empty():
		reset()

func reset() -> void:
	_values = initial.duplicate(true)
	_refresh()

func get_value(key: String) -> Variant:
	return _values.get(key)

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

func _render(node: Node, scope: Dictionary) -> void:
	var bindings: Dictionary = node.get_meta(&"_gdui_bindings", {})
	for property in bindings:
		var key: String = bindings[property]
		var value = scope.get(key)
		if value == null:
			continue
		if typeof(node.get(property)) == TYPE_STRING:
			value = str(value)
		if node.get(property) != value:
			node.set(property, value)
		var event := input_signal(node, property)
		if event != "" and initial.has(key):
			var callback := _input_changed.bind(key)
			if not node.is_connected(event, callback):
				node.connect(event, callback)
	for child in node.get_children():
		if child != self and child.scene_file_path == "":
			_render(child, scope)
