@tool
extends RefCounted

const Document = preload("document.gd")
const ALIASES := {"VStack": "VBoxContainer", "HStack": "HBoxContainer", "ZStack": "Control",
	"Text": "Label", "Image": "TextureRect", "ScrollView": "ScrollContainer", "Grid": "GridContainer",
	"Padding": "MarginContainer", "Background": "PanelContainer", "Spacer": "Control"}

var doc := Document.new()
var controls := {}
var _signals: Array[Dictionary] = []
var _scripts: Dictionary[Control, Script] = {}

# The caller owns the returned root. A failed build frees its partial tree.
func build(source: String, preview := true) -> Control:
	controls.clear()
	_signals.clear()
	doc.parse(source)
	if not doc.error.is_empty():
		return null
	var root := _build_node(doc.root, null, null)
	if doc.error.is_empty():
		_wire(root, preview)
	_scripts.clear()
	if not doc.error.is_empty():
		if root:
			root.free()
		controls.clear()
		return null
	return root

func pack(source: String) -> PackedScene:
	var root := build(source, false)
	if not root:
		return null
	var packed := PackedScene.new()
	var result := packed.pack(root)
	root.free()
	controls.clear()
	if result != OK:
		_error(doc.root.line, "Could not pack scene: %s" % error_string(result))
		return null
	return packed

func _build_node(node: Dictionary, parent: Control, root: Control) -> Control:
	var type: String = ALIASES.get(node.type, node.type)
	if not ClassDB.is_parent_class(type, "Control") or not ClassDB.can_instantiate(type) or not ClassDB.is_class_enabled(type) or ClassDB.class_get_api_type(type) != ClassDB.API_CORE:
		_error(node.line, "Unknown Control type '%s'." % node.type)
		return null
	var control: Control = ClassDB.instantiate(type)
	control.name = node.type
	if parent:
		parent.add_child(control, true)
		control.owner = root
	else:
		root = control
		if node.props.get("full_rect", {}).get("raw", "true") == "true":
			control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if node.type == "Spacer":
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	controls[node.line] = control
	var properties := {}
	for info in control.get_property_list():
		if info.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP | PROPERTY_USAGE_CATEGORY):
			continue
		# Serialized layout properties can be read-only in the Inspector under a Container.
		var editable: bool = info.usage & PROPERTY_USAGE_EDITOR and not info.usage & PROPERTY_USAGE_READ_ONLY
		if info.usage & PROPERTY_USAGE_STORAGE or editable:
			properties[str(info.name)] = info
	for key: String in node.props:
		var span: Dictionary = node.props[key]
		_apply(control, root, key, span, properties)
		if not doc.error.is_empty():
			return control
	for child: Dictionary in node.children:
		_build_node(child, control, root)
		if not doc.error.is_empty():
			break
	return control

func _apply(control: Control, root: Control, key: String, span: Dictionary, properties: Dictionary) -> void:
	var raw: String = span.raw
	if key == "full_rect":
		if control != root or raw not in ["true", "false"]:
			_error(span.line, "full_rect expects a boolean on the root control.")
		return
	if key == "script":
		var path = _string_value(raw)
		if typeof(path) != TYPE_STRING or not path.begins_with("res://") or not ResourceLoader.exists(path, "Script"):
			_error(span.line, "Expected a project script path for %s." % control.get_class())
			return
		var script := load(path) as Script
		if not script or script.is_abstract() or not ClassDB.is_parent_class(control.get_class(), script.get_instance_base_type()):
			_error(span.line, "Cannot attach '%s' to %s." % [path, control.get_class()])
			return
		_scripts[control] = script
		return
	if control.has_signal(key):
		if raw.is_valid_identifier():
			_signals.append({"control": control, "signal": key, "method": raw, "line": span.line})
		else:
			_error(span.line, "Expected a method name for signal '%s'." % key)
		return
	var path := key
	if key == "name":
		var node_name = _string_value(raw)
		if typeof(node_name) != TYPE_STRING or node_name == "" or node_name.validate_node_name() != node_name:
			_error(span.line, "Expected a valid quoted node name.")
		else:
			control.name = node_name
			if str(control.name) != node_name:
				_error(span.line, "Duplicate node name '%s'." % node_name)
		return
	if not properties.has(path):
		for prefix in ["theme_override_constants/", "theme_override_font_sizes/", "theme_override_colors/", "theme_override_styles/"]:
			if properties.has(prefix + key):
				path = prefix + key
				break
	if not properties.has(path):
		_error(span.line, "Unknown property '%s' on %s." % [key, control.get_class()])
		return
	var info: Dictionary = properties[path]
	var value = _value(raw, info)
	if value == null:
		_error(span.line, "Invalid value for '%s': %s" % [key, raw])
		return
	control.set(path, value)

func _string_value(raw: String) -> Variant:
	if not raw.begins_with("\""):
		return null
	var json := JSON.new()
	if json.parse(raw) == OK and typeof(json.data) == TYPE_STRING:
		return json.data
	return null

func _value(raw: String, info: Dictionary) -> Variant:
	match int(info.type):
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			return _string_value(raw)
		TYPE_BOOL:
			if raw in ["true", "false"]:
				return raw == "true"
		TYPE_INT:
			if raw.is_valid_int():
				return raw.to_int()
			if info.hint == PROPERTY_HINT_ENUM:
				var index := 0
				for entry in str(info.hint_string).split(","):
					var parts := entry.split(":")
					if parts.size() == 2:
						index = parts[1].to_int()
					if parts[0].to_snake_case().replace(" ", "_") == raw:
						return index
					index += 1
		TYPE_FLOAT:
			if raw.is_valid_float():
				return raw.to_float()
		TYPE_VECTOR2, TYPE_VECTOR2I:
			var constructor := "Vector2(" if info.type == TYPE_VECTOR2 else "Vector2i("
			if raw.begins_with(constructor) and raw.ends_with(")"):
				var parts := raw.trim_prefix(constructor).trim_suffix(")").split(",")
				if parts.size() == 2 and parts[0].strip_edges().is_valid_float() and parts[1].strip_edges().is_valid_float():
					var vector := Vector2(parts[0].to_float(), parts[1].to_float())
					return vector if info.type == TYPE_VECTOR2 else Vector2i(vector)
		TYPE_COLOR:
			var literal := raw
			if raw.begins_with("Color(") and raw.ends_with(")"):
				literal = raw.trim_prefix("Color(").trim_suffix(")").strip_edges()
				var components := literal.split(",")
				if components.size() == 4:
					for component in components:
						if not component.strip_edges().is_valid_float():
							return null
					return Color(components[0].to_float(), components[1].to_float(), components[2].to_float(), components[3].to_float())
			var color = _string_value(literal)
			if typeof(color) == TYPE_STRING and Color.html_is_valid(color):
				return Color.html(color)
		TYPE_OBJECT:
			var path = _string_value(raw)
			if typeof(path) == TYPE_STRING and path.begins_with("res://") and ResourceLoader.exists(path):
				var resource := load(path)
				if resource:
					for expected in str(info.hint_string).split(","):
						if resource.is_class(expected.strip_edges()):
							return resource
	return null

func _wire(root: Control, preview: bool) -> void:
	var methods := {}
	var current: Script = _scripts.get(root)
	while current:
		for method in current.get_script_method_list():
			methods[method.name] = true
		current = current.get_base_script()
	for binding in _signals:
		if not methods.has(binding.method) and not root.has_method(binding.method):
			_error(binding.line, "Missing root method '%s' for signal '%s'." % [binding.method, binding.signal])
			return
	if preview:
		return
	for control in _scripts:
		control.set_script(_scripts[control])
	for binding in _signals:
		var result: Error = binding.control.connect(binding.signal, Callable(root, binding.method), Object.CONNECT_PERSIST)
		if result != OK:
			_error(binding.line, "Could not connect signal '%s'." % binding.signal)
			return

func _error(line: int, message: String) -> void:
	doc.error = message
	doc.error_line = line
	doc.error_column = 0
