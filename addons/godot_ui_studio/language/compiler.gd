@tool
extends RefCounted

const I18n = preload("../i18n.gd")
const UIState = preload("../runtime/state.gd")
const Document = preload("document.gd")
const THEME_PREFIXES := ["theme_override_constants/", "theme_override_font_sizes/", "theme_override_colors/",
	"theme_override_styles/", "theme_override_fonts/", "theme_override_icons/"]
const ALIASES := {"VStack": "VBoxContainer", "HStack": "HBoxContainer", "ZStack": "Control",
	"Text": "Label", "Image": "TextureRect", "ScrollView": "ScrollContainer", "Grid": "GridContainer",
	"Padding": "MarginContainer", "Background": "PanelContainer", "Spacer": "Control"}

var doc := Document.new()
var controls := {}
var _resources := {}
var _embedded := {}
var preview_name := ""
var preview_names: Array[String] = []
var _preview := true
var _initial := {}
var _locals: Array[String] = []
var _template := false
var _exports: Array[Dictionary] = []
var _signals: Array[Dictionary] = []
var _scripts: Dictionary[Node, Script] = {}

# The caller owns the returned root. A failed build frees its partial tree.
func build(source: String, preview := true) -> Control:
	_preview = preview
	controls.clear()
	_signals.clear()
	_exports.clear()
	_resources.clear()
	_embedded.clear()
	_initial = {}
	preview_names.clear()
	doc.parse(source)
	if not doc.error.is_empty():
		return null
	for id in doc.scripts:
		if not doc.script_users.has(id):
			continue
		var block: Dictionary = doc.scripts[id]
		if not block.indent or block.source.strip_edges().is_empty():
			_error(block.line, I18n.text("Expected an indented GDScript body for '%s'.") % id)
			return null
		var script := Document.compile_script(id, block.source)
		if not script:
			_error(block.line, I18n.text("Cannot compile @script '%s'. See the GDScript error in Output.") % id)
			return null
		_embedded[id] = script
	for section in doc.sections:
		if section.type == "state":
			if section.args or _initial or section.props.is_empty():
				_error(section.line, I18n.text("Expected one non-empty @state block."))
				return null
			for key in section.props:
				var span: Dictionary = section.props[key]
				var value = data_literal(span.raw)
				if value == null or not key.is_valid_identifier():
					_error(span.line, I18n.text("Expected a named JSON state value."))
					return null
				_initial[key] = value
		elif section.type == "resource":
			_create_resource(section)
		if not doc.error.is_empty():
			return null
	if preview:
		for section in doc.sections:
			if section.type == "preview":
				_read_preview(section)
				if not doc.error.is_empty():
					return null
	var root := _build_node(doc.root, null, null) as Control
	if doc.error.is_empty():
		_wire(root, preview)
	if doc.error.is_empty() and _initial:
		if root.has_node("UIState"):
			_error(doc.root.line, I18n.text("The name UIState is reserved for the state controller."))
		else:
			var state := UIState.new()
			state.name = "UIState"
			state.initial = _initial
			root.add_child(state)
			state.owner = root
			if preview:
				state.reset()
				for generated in root.find_children("*", "", true, false):
					if generated.has_meta(&"_gdui_line"):
						controls.get_or_add(generated.get_meta(&"_gdui_line"), generated)
	_scripts.clear()
	if not doc.error.is_empty():
		if root:
			root.free()
		controls.clear()
		return null
	return root

func _read_preview(section: Dictionary) -> void:
	var label = _string_value(section.args.get("text", {}).get("raw", ""))
	if section.args.size() != 1 or not label is String or label.is_empty() or label in preview_names:
		_error(section.line, I18n.text("Expected a unique preview name."))
		return
	preview_names.append(label)
	for key in section.props:
		var span: Dictionary = section.props[key]
		var raw: String = span.raw
		if raw.begins_with("mock(") and raw.ends_with(")"):
			var path = _string_value(raw.trim_prefix("mock(").trim_suffix(")"))
			if not path is String or not path.begins_with("res://") or path.simplify_path() != path or path.get_extension() != "json" or not FileAccess.file_exists(path):
				_error(span.line, I18n.text("Expected a project JSON file for mock data."))
				return
			raw = FileAccess.get_file_as_string(path).strip_edges()
		var value = data_literal(raw)
		if not _initial.has(key) or not UIState.accepts(typeof(_initial[key]), value):
			_error(span.line, I18n.text("Unknown or incompatible preview value for '%s'.") % key)
			return
		if preview_name == label:
			_initial[key] = value

func pack(source: String) -> PackedScene:
	var root := build(source, false)
	if not root:
		return null
	var packed := PackedScene.new()
	var result := packed.pack(root)
	root.free()
	controls.clear()
	if result != OK:
		_error(doc.root.line, I18n.text("Could not pack scene: %s") % error_string(result))
		return null
	return packed

# Reconstruct only native properties. Instantiating the scene would run tool scripts.
func _preview_scene(scene: PackedScene, line: int, depth := 0) -> Node:
	if depth > 32:
		_error(line, I18n.text("Scene or row nesting exceeds 32 levels."))
		return null
	var state := scene.get_state()
	var nodes := {}
	var controller: Node
	for i in state.get_node_count():
		var path := state.get_node_path(i)
		var nested := state.get_node_instance(i)
		var type := state.get_node_type(i)
		var node: Node
		if nested:
			node = _preview_scene(nested, line, depth + 1)
		elif ClassDB.is_parent_class(type, "Node") and ClassDB.can_instantiate(type) and ClassDB.class_get_api_type(type) == ClassDB.API_CORE:
			node = ClassDB.instantiate(type)
		if not node or (i > 0 and not nodes.has(state.get_node_path(i, true))):
			_error(line, I18n.text("Cannot preview nested scene '%s' at %s.") % [scene.resource_path, path])
			if node:
				node.free()
			if nodes.has(^"."):
				nodes[^"."].free()
			return null
		node.name = state.get_node_name(i)
		nodes[path] = node
		if i > 0:
			nodes[state.get_node_path(i, true)].add_child(node)
			node.owner = nodes[^"."]
		for j in state.get_node_property_count(i):
			var key := state.get_node_property_name(i, j)
			var value = state.get_node_property_value(i, j)
			if key == &"script" and value is Script and value == UIState and type == &"Node":
				node.set_script(UIState)
				controller = node
			elif key == &"script" and value is Script:
				_scripts[node] = value
			elif key == &"metadata/_gdui_bindings" and value is Dictionary:
				node.set_meta(&"_gdui_bindings", value)
			elif key == &"metadata/_gdui_block" and value is Dictionary:
				var block: Dictionary = value.duplicate()
				if not block.get("scene") is PackedScene:
					nodes[^"."].free()
					_error(line, I18n.text("Missing nested UI template."))
					return null
				var template := _preview_scene(block.scene, line, depth + 1)
				var packed := PackedScene.new()
				if not template or packed.pack(template) != OK:
					if template:
						template.free()
					nodes[^"."].free()
					_error(line, I18n.text("Cannot preview nested UI template."))
					return null
				template.free()
				block.scene = packed
				node.set_meta(&"_gdui_block", block)
			elif key != &"script" and (key in node or str(key).begins_with("theme_override_")):
				node.set(key, value)
	if controller:
		controller.reset()
		nodes[^"."].set_meta(&"_gdui_nested", true)
	return nodes.get(^".")

func _instance(node: Dictionary) -> Node:
	var path = _string_value(node.props.get("scene", {}).get("raw", ""))
	if not path is String or not path.begins_with("res://") or not ResourceLoader.exists(path, "PackedScene"):
		_error(node.line, I18n.text("Expected a project scene path."))
		return null
	var scene := load(path) as PackedScene
	if not scene:
		_error(node.line, I18n.text("Cannot load scene '%s'.") % path)
		return null
	var result := _preview_scene(scene, node.line) if _preview else scene.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	if not result:
		_error(node.line, I18n.text("Cannot instantiate scene '%s'.") % path)
	elif node.type == "Placeholder":
		result.set_scene_instance_load_placeholder(true)
	return result

func _build_node(node: Dictionary, parent: Node, root: Control) -> Node:
	if node.type in ["ForEach", "If"]:
		return _block(node, parent, root)
	var type: String = ALIASES.get(node.type, node.type)
	var custom_path := ""
	var is_scene: bool = node.type in ["Scene", "Placeholder"]
	if is_scene and (not parent or node.props.has("script")):
		_error(node.line, I18n.text("Use scene references as children and keep their original scripts."))
		return null
	if not is_scene and not ClassDB.class_exists(type):
		for entry in ProjectSettings.get_global_class_list():
			if entry.class != type:
				continue
			var custom := load(entry.path) as Script
			if custom:
				type = custom.get_instance_base_type()
				custom_path = entry.path
			break
	var required := "Node" if parent else "Control"
	if not is_scene and (not ClassDB.is_parent_class(type, required) or not ClassDB.can_instantiate(type) or not ClassDB.is_class_enabled(type) or ClassDB.class_get_api_type(type) != ClassDB.API_CORE):
		_error(node.line, I18n.text("Unsupported node type '%s'.") % node.type)
		return null
	var control: Node = _instance(node) if is_scene else ClassDB.instantiate(type)
	if not control:
		return null
	if not is_scene:
		control.name = node.type
	if parent:
		parent.add_child(control, true)
		control.owner = root
	else:
		root = control
	if control is Control and node.props.get("full_rect", {}).get("raw", "false" if parent or _template else "true") == "true":
		control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if node.type == "Spacer":
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	controls[node.line] = control
	if _preview and _template:
		control.set_meta(&"_gdui_line", node.line)
	var properties := {}
	for info in control.get_property_list():
		if info.usage & (PROPERTY_USAGE_GROUP | PROPERTY_USAGE_SUBGROUP | PROPERTY_USAGE_CATEGORY):
			continue
		# Serialized layout properties can be read-only in the Inspector under a Container.
		var editable: bool = info.usage & PROPERTY_USAGE_EDITOR and not info.usage & PROPERTY_USAGE_READ_ONLY
		if info.usage & PROPERTY_USAGE_STORAGE or editable:
			properties[str(info.name)] = info
	if is_scene and _scripts.has(control):
		_collect_exports(_scripts[control], properties)
	if custom_path != "":
		if node.props.has("script"):
			_error(node.line, I18n.text("A named script class already defines its script."))
			return control
		_read_script(control, {"raw": JSON.stringify(custom_path), "line": node.line}, properties)
		if not doc.error.is_empty():
			return control
	elif node.props.has("script"):
		var span: Dictionary = node.props.script
		_read_script(control, span, properties)
		if not doc.error.is_empty():
			return control
	for key: String in node.props:
		if key == "script" or (is_scene and key == "scene"):
			continue
		var span: Dictionary = node.props[key]
		_apply(control, root, key, span, properties)
		if not doc.error.is_empty():
			return control
	for child: Dictionary in node.children:
		_build_node(child, control, root)
		if not doc.error.is_empty():
			break
	return control

func _block(node: Dictionary, parent: Node, root: Control) -> Node:
	var repeat: bool = node.type == "ForEach"
	var key: String = node.props.get("items" if repeat else "test", {}).get("raw", "")
	var item: String = node.props.get("item", {}).get("raw", "item")
	if not parent or node.children.size() != 1 or node.props.size() != (2 if repeat and node.props.has("item") else 1):
		_error(node.line, I18n.text("%s needs one child control and a state key.") % node.type)
		return null
	if not item.is_valid_identifier() or (repeat and (item in _locals or _initial.has(item))):
		_error(node.line, I18n.text("Invalid or shadowed row variable '%s'.") % item)
		return null
	if not _is_local(key) and typeof(_initial.get(key)) != (TYPE_ARRAY if repeat else TYPE_BOOL):
		_error(node.line, I18n.text("Expected %s state for '%s'.") % [I18n.text("array") if repeat else I18n.text("boolean"), key])
		return null

	# Compile an independent scene so each row has its own handlers and script instances.
	var row = get_script().new()
	row._preview = _preview
	row._initial = _initial
	row._resources = _resources
	row._embedded = _embedded
	row._locals = _locals.duplicate()
	row._template = true
	if repeat:
		row._locals.append(item)
	var view: Node = row._build_node(node.children[0], null, null)
	if row.doc.error.is_empty():
		row._wire(view, _preview)
	if not row.doc.error.is_empty():
		_error(row.doc.error_line, row.doc.error)
		if view:
			view.free()
		return null
	var scene := PackedScene.new()
	var result := scene.pack(view)
	view.free()
	if result != OK:
		_error(node.line, I18n.text("Could not pack the row template."))
		return null
	var marker := Node.new()
	marker.name = node.type
	marker.set_meta(&"_gdui_block", {"key": key, "item": item if repeat else "", "scene": scene})
	parent.add_child(marker, true)
	marker.owner = root
	controls[node.line] = marker
	return marker

func _is_local(key: String) -> bool:
	return key.get_slice(".", 0) in _locals

static func common_script_base(refs: Array) -> String:
	var base := ""
	for ref in refs:
		var type: String = ALIASES.get(ref.node_type, ref.node_type)
		if not ClassDB.is_parent_class(type, "Node") or ClassDB.class_get_api_type(type) != ClassDB.API_CORE:
			return ""
		if base.is_empty():
			base = type
		while not ClassDB.is_parent_class(type, base):
			base = ClassDB.get_parent_class(base)
	return base

func _read_script(control: Node, span: Dictionary, properties: Dictionary) -> void:
	var path: String = span.raw
	if path.is_empty():
		_error(span.line, I18n.text("Expected a script name or path."))
		return
	var script: Script
	if path.is_valid_identifier():
		script = _embedded.get(path)
		if not script:
			_error(span.line, I18n.text("Undefined @script '%s'.") % path)
			return
	else:
		var file = _string_value(path)
		if not file is String or not file.begins_with("res://") or not ResourceLoader.exists(file, "Script"):
			_error(span.line, I18n.text("Expected a project script path or @script name for %s.") % control.get_class())
			return
		path = file
		script = load(path) as Script
	if not script or script.is_abstract() or not ClassDB.is_parent_class(control.get_class(), script.get_instance_base_type()):
		_error(span.line, I18n.text("Cannot attach '%s' to %s.") % [path, control.get_class()])
		return
	_scripts[control] = script
	_collect_exports(script, properties)

func _collect_exports(script: Script, properties: Dictionary) -> void:
	while script:
		for info in script.get_script_property_list():
			if info.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and info.usage & PROPERTY_USAGE_STORAGE:
				var name := str(info.name)
				if not properties.has(name):
					properties[name] = info
		script = script.get_base_script()

func _apply(control: Node, root: Control, key: String, span: Dictionary, properties: Dictionary) -> void:
	var raw: String = span.raw
	if key == "full_rect":
		if not control is Control or raw not in ["true", "false"]:
			_error(span.line, I18n.text("full_rect expects a boolean on a Control."))
		return
	if key == "groups":
		var groups = data_literal(raw)
		if not groups is Array:
			_error(span.line, I18n.text("Expected a list of group names."))
			return
		for group in groups:
			if not group is String or group.is_empty() or control.is_in_group(group):
				_error(span.line, I18n.text("Invalid or duplicate group name."))
				return
			control.add_to_group(group, true)
		return
	var script: Script = _scripts.get(control)
	if control.has_signal(key) or (script and script.has_script_signal(key)):
		var entries = raw if raw.is_valid_identifier() else data_literal(raw)
		if not entries is Array:
			entries = [entries]
		if entries.is_empty():
			_error(span.line, I18n.text("Expected a handler for signal '%s'.") % key)
		for item in entries:
			var spec: Dictionary = item if item is Dictionary else {"method": item}
			var method = spec.get("method")
			var target = spec.get("target", ".")
			var binds = spec.get("bind", [])
			var skip = spec.get("unbind", 0)
			var flags = spec.get("flags", 0)
			for option in spec:
				if option not in ["method", "target", "bind", "unbind", "flags"]:
					_error(span.line, I18n.text("Unknown connection option '%s'.") % option)
					return
			if not method is String or not method.is_valid_identifier() or not target is String or target.is_empty() or not binds is Array or not skip is int or skip < 0 or not flags is int or flags < 0 or flags & ~15:
				_error(span.line, I18n.text("Invalid connection for '%s'.") % key)
				return
			_signals.append({"control": control, "signal": key, "method": method, "line": span.line,
				"target": target, "bind": binds, "unbind": skip, "flags": flags | Object.CONNECT_PERSIST})
		return
	var path := key
	if key == "name":
		var node_name = _string_value(raw)
		if typeof(node_name) != TYPE_STRING or node_name == "" or node_name.validate_node_name() != node_name:
			_error(span.line, I18n.text("Expected a valid quoted node name."))
		else:
			control.name = node_name
			if str(control.name) != node_name:
				_error(span.line, I18n.text("Duplicate node name '%s'.") % node_name)
		return
	if not properties.has(path):
		for prefix in THEME_PREFIXES:
			if properties.has(prefix + key):
				path = prefix + key
				break
	if not properties.has(path):
		_error(span.line, I18n.text("Unknown property '%s' on %s.") % [key, control.get_class()])
		return
	var info: Dictionary = properties[path]
	if _is_local(raw):
		raw = "bind(" + raw + ")"
	if raw.begins_with("bind(") and raw.ends_with(")"):
		var state_key := raw.trim_prefix("bind(").trim_suffix(")").strip_edges()
		var initial = _initial.get(state_key)
		if info.usage & PROPERTY_USAGE_SCRIPT_VARIABLE or (not _is_local(state_key) and (initial == null or (info.type != TYPE_STRING and not UIState.accepts(info.type, initial)))):
			_error(span.line, I18n.text("Unknown or incompatible binding '%s' for '%s'.") % [state_key, path])
			return
		var bindings: Dictionary = control.get_meta(&"_gdui_bindings", {})
		bindings[path] = {"key": state_key, "type": info.type}
		control.set_meta(&"_gdui_bindings", bindings)
		return
	var value = _value(raw, info)
	if value == null:
		_error(span.line, I18n.text("Invalid value for '%s': %s") % [key, raw])
		return
	if info.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
		_exports.append({"node": control, "path": path, "value": value, "line": span.line})
	else:
		control.set(path, value)

func _create_resource(section: Dictionary) -> void:
	var id = _string_value(section.args.get("text", {}).get("raw", ""))
	var type = _string_value(section.args.get("type", {}).get("raw", ""))
	if section.args.size() != 2 or not id is String or not id.is_valid_identifier() or _resources.has(id):
		_error(section.line, I18n.text("Expected a unique resource identifier and type."))
		return
	if not type is String or not ClassDB.is_parent_class(type, "Resource") or ClassDB.is_parent_class(type, "Script") or ClassDB.is_parent_class(type, "PackedScene") or ClassDB.class_get_api_type(type) != ClassDB.API_CORE or not ClassDB.can_instantiate(type):
		_error(section.line, I18n.text("Unsupported resource type '%s'.") % type)
		return
	var resource: Resource = ClassDB.instantiate(type)
	for key in section.props:
		var span: Dictionary = section.props[key]
		var info := {}
		for candidate in resource.get_property_list():
			if candidate.name == key and candidate.usage & PROPERTY_USAGE_STORAGE:
				info = candidate
				break
		var value = _value(span.raw, info) if info and key != "script" else null
		if value == null:
			_error(span.line, I18n.text("Unsupported value for %s.%s.") % [type, key])
			return
		resource.set(key, value)
	_resources[id] = resource

func _string_value(raw: String) -> Variant:
	if not raw.begins_with("\""):
		return null
	var json := JSON.new()
	if json.parse(raw) == OK and typeof(json.data) == TYPE_STRING:
		return json.data
	return null

static func is_same_or_equal(actual: Variant, expected: Variant) -> bool:
	return typeof(actual) == typeof(expected) and actual == expected

# Godot encodes typed script containers as "type:hint" or "key:hint;value:hint".
func _typed_collection(data: Variant, hint: String) -> Variant:
	var fields := hint.split(";")
	if fields.size() != (1 if data is Array else 2):
		return null
	var types: Array[int] = []
	for field in fields:
		var id := field.get_slice(":", 0).get_slice("/", 0)
		if not id.is_valid_int() or id.to_int() not in [TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_ARRAY, TYPE_DICTIONARY]:
			return null
		types.append(id.to_int())
	for item in data:
		if types[0] != TYPE_NIL and typeof(item) != types[0]:
			return null
		if data is Dictionary and types[1] != TYPE_NIL and typeof(data[item]) != types[1]:
			return null
	if data is Array:
		return Array(data, types[0], &"", null)
	return Dictionary(data, types[0], &"", null, types[1], &"", null)

func _value(raw: String, info: Dictionary) -> Variant:
	match int(info.type):
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			var literal = _string_value(raw)
			return type_convert(literal, info.type) if literal is String else null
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
		TYPE_DICTIONARY, TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			var data = data_literal(raw)
			if typeof(data) == info.type:
				if info.hint == PROPERTY_HINT_TYPE_STRING:
					return _typed_collection(data, info.hint_string)
				return data
			if data is Array and info.type != TYPE_DICTIONARY:
				for entry in data:
					if info.type == TYPE_PACKED_STRING_ARRAY and not entry is String:
						return null
					if info.type != TYPE_PACKED_STRING_ARRAY and not (entry is int or entry is float):
						return null
				var converted = type_convert(data, info.type)
				if Array(converted) == data:
					return converted
		TYPE_RECT2, TYPE_RECT2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_QUATERNION, TYPE_PLANE, TYPE_TRANSFORM2D, TYPE_AABB, TYPE_BASIS, TYPE_TRANSFORM3D:
			var prefix := type_string(info.type) + "("
			if not raw.begins_with(prefix) or not raw.ends_with(")"):
				return null
			var numbers := raw.trim_prefix(prefix).trim_suffix(")").split(",")
			var counts := {TYPE_VECTOR3:3, TYPE_VECTOR3I:3, TYPE_TRANSFORM2D:6, TYPE_AABB:6, TYPE_BASIS:9, TYPE_TRANSFORM3D:12}
			if numbers.size() != counts.get(info.type, 4):
				return null
			for number in numbers:
				if not number.strip_edges().is_valid_float():
					return null
			return str_to_var(raw)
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
			if raw.begins_with("resource(") and raw.ends_with(")"):
				var id = _string_value(raw.trim_prefix("resource(").trim_suffix(")"))
				var embedded: Resource = _resources.get(id)
				if embedded:
					for expected in str(info.hint_string).split(","):
						if embedded.is_class(expected.strip_edges()):
							return embedded
				return null
			var path = _string_value(raw)
			if typeof(path) == TYPE_STRING and path.begins_with("res://") and ResourceLoader.exists(path):
				var resource := load(path)
				if resource:
					for expected in str(info.hint_string).split(","):
						if resource.is_class(expected.strip_edges()):
							return resource
	return null

# Accept only JSON data. Preserve integer literals for typed handlers and properties.
static func data_literal(raw: String) -> Variant:
	var json := JSON.new()
	if json.parse(raw) != OK:
		return null
	if not raw.begins_with("{") and not raw.begins_with("["):
		return raw.to_int() if raw.is_valid_int() else json.data
	return str_to_var(raw)

static func encode_data(value: Variant) -> String:
	if value is Array or value is Dictionary:
		var parts := PackedStringArray()
		for key in value:
			var entry := encode_data(value[key] if value is Dictionary else key)
			if entry.is_empty():
				return ""
			if value is Dictionary:
				if not key is String:
					return ""
				entry = JSON.stringify(key) + ": " + entry
			parts.append(entry)
		return ("{" + ", ".join(parts) + "}") if value is Dictionary else ("[" + ", ".join(parts) + "]")
	if typeof(value) in [TYPE_BOOL, TYPE_STRING, TYPE_INT, TYPE_NIL]:
		return JSON.stringify(value)
	if value is float and is_finite(value):
		return var_to_str(value)
	return ""

func _wire(root: Control, preview: bool) -> void:
	var seen := {}
	for binding in _signals:
		var path := NodePath(binding.target)
		var target := root.get_node_or_null(path) if not path.is_absolute() and not path.get_subname_count() else null
		if not target or (target != root and not root.is_ancestor_of(target)):
			_error(binding.line, I18n.text("Unknown signal target '%s'.") % binding.target)
			return
		var script: Script = _scripts.get(target)
		if not target.has_method(binding.method) and not (script and script.has_script_method(binding.method)):
			_error(binding.line, I18n.text("Missing method '%s' on '%s'.") % [binding.method, binding.target])
			return
		var callback := Callable(target, binding.method)
		if binding.bind:
			callback = callback.bindv(binding.bind)
		if binding.unbind:
			callback = callback.unbind(binding.unbind)
		var identity := [binding.control, binding.signal, target, binding.method]
		if seen.has(identity):
			_error(binding.line, I18n.text("Duplicate connection to '%s'.") % binding.method)
			return
		seen[identity] = true
		binding.callback = callback
	if preview:
		return
	for control in _scripts:
		control.set_script(_scripts[control])
	for entry in _exports:
		entry.node.set(entry.path, entry.value)
		if not is_same_or_equal(entry.node.get(entry.path), entry.value):
			_error(entry.line, I18n.text("The script did not retain the value of '%s'.") % entry.path)
			return
	for binding in _signals:
		var result: Error = binding.control.connect(binding.signal, binding.callback, binding.flags)
		if result != OK:
			_error(binding.line, I18n.text("Could not connect signal '%s'.") % binding.signal)
			return

func _error(line: int, message: String) -> void:
	doc.error = message
	doc.error_line = line
	doc.error_column = 0
