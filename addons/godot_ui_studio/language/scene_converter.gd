@tool
extends RefCounted

const I18n = preload("../i18n.gd")
const Compiler = preload("compiler.gd")

var error := ""
var _resources := {}
var _definitions: Array[Dictionary] = []
var _visiting := {}
var _scripts := {}

func convert_file(path: String) -> String:
	error = ""
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if not scene:
		error = I18n.text("Could not load the scene %s") % path
		return ""
	return convert_scene(scene)

func convert_scene(scene: PackedScene) -> String:
	error = ""
	_resources.clear()
	_definitions.clear()
	_visiting.clear()
	_scripts.clear()
	var state := scene.get_state()
	if state.get_node_count() == 0 or state.get_base_scene_state():
		error = I18n.text("Empty and inherited scenes cannot be converted.")
		return ""
	var nodes := {}
	for index in state.get_node_count():
		var path := _path_key(state.get_node_path(index))
		var type := state.get_node_type(index)
		var instance := state.get_node_instance(index)
		var scene_path := ""
		if state.is_node_instance_placeholder(index):
			scene_path = state.get_node_instance_placeholder(index)
			type = &"Placeholder"
		elif instance:
			scene_path = instance.resource_path
			type = &"Scene"
		elif not ClassDB.is_parent_class(type, "Control" if index == 0 else "Node"):
			return _fail(path, I18n.text("Expected a built-in Control node, got %s.") % type)
		if index > 0 and state.get_node_owner_path(index) != ^".":
			return _fail(path, I18n.text("Only the scene root can own nodes."))
		var props := {"name": JSON.stringify(str(state.get_node_name(index)))}
		if instance or type == &"Placeholder":
			if not scene_path.begins_with("res://") or scene_path.contains("::"):
				return _fail(path, I18n.text("Specify a path to an external scene."))
			props.scene = JSON.stringify(scene_path)
		if state.get_node_groups(index):
			props.groups = JSON.stringify(state.get_node_groups(index))
		if index == 0:
			# Start from Godot's native layout before applying the serialized properties.
			props["full_rect"] = "false"
		for p in state.get_node_property_count(index):
			var key := str(state.get_node_property_name(index, p))
			if key in ["name", "groups", "full_rect"] or key in props or key == "spacing" or key.begins_with("on_") or key.to_snake_case() != key:
				return _fail(path, I18n.text("Cannot preserve the property name '%s'.") % key)
			var value = state.get_node_property_value(index, p)
			if key.begins_with("metadata/_gdui") or (value is Script and value == Compiler.UIState):
				return _fail(path, I18n.text("Edit dynamic UI in the original .gdui file."))
			var literal := _literal(value, path, key)
			if error != "":
				return ""
			if literal == "":
				return _fail(path, I18n.text("Unsupported value for property '%s' (%s).") % [key, type_string(typeof(value))])
			props[key] = literal
		var node := {"type": type, "props": props, "children": [], "path": path}
		nodes[path] = node
		if index > 0:
			var parent := _path_key(state.get_node_path(index, true))
			if not nodes.has(parent):
				return _fail(path, I18n.text("Cannot resolve the parent node."))
			nodes[parent].children.append(node)

	var connections := {}
	for index in state.get_connection_count():
		var path := _path_key(state.get_connection_source(index))
		var key := str(state.get_connection_signal(index))
		var target := _path_key(state.get_connection_target(index))
		var flags := state.get_connection_flags(index)
		if not nodes.has(path) or not nodes.has(target) or not flags & Object.CONNECT_PERSIST:
			return _fail(path, I18n.text("Unsupported target or flags for signal '%s'.") % key)
		if key.to_snake_case() != key or key.begins_with("on_") or key == "spacing":
			return _fail(path, I18n.text("Cannot preserve the signal name '%s'.") % key)
		if nodes[path].props.has(key):
			return _fail(path, I18n.text("Signal '%s' conflicts with a property.") % key)
		var spec := {"method": str(state.get_connection_method(index))}
		if target != ".":
			spec["target"] = target
		if flags != Object.CONNECT_PERSIST:
			spec["flags"] = flags
		if state.get_connection_binds(index):
			spec["bind"] = state.get_connection_binds(index)
		if state.get_connection_unbinds(index):
			spec["unbind"] = state.get_connection_unbinds(index)
		connections.get_or_add(path, {}).get_or_add(key, []).append(spec)
	for path in connections:
		for key in connections[path]:
			var specs: Array = connections[path][key]
			var raw := Compiler.encode_data(specs)
			if raw == "":
				return _fail(path, I18n.text("Cannot save the arguments for signal '%s'.") % key)
			nodes[path].props[key] = specs[0].method if specs.size() == 1 and specs[0].size() == 1 else raw

	var lines := PackedStringArray()
	var paths := PackedStringArray()
	for definition in _definitions:
		lines.append('@resource("%s", type: "%s"):' % [definition.id, definition.type])
		paths.append(definition.path)
		for key in definition.props:
			lines.append("    " + key + ": " + definition.props[key])
			paths.append(definition.path)
	_emit(nodes["."], "", lines, paths)
	for id in _scripts:
		var entry: Dictionary = _scripts[id]
		lines.append("")
		lines.append('@script("%s"):' % id)
		lines.append_array(Compiler.Document.indent_script(entry.source).split("\n"))
		while paths.size() < lines.size():
			paths.append(entry.path)
	var source := "\n".join(lines) + "\n"
	var compiler := Compiler.new()
	var preview := compiler.build(source)
	if not preview:
		return _fail(paths[compiler.doc.error_line], compiler.doc.error)
	_check_values(state, preview, compiler)
	preview.free()
	return source if error.is_empty() else ""

# Check what the engine accepted, including values adjusted by native setters.
func _check_values(state: SceneState, preview: Control, compiler: Compiler) -> void:
	for index in state.get_node_count():
		var path := state.get_node_path(index)
		var node := preview.get_node_or_null(path)
		if not node or node.name != state.get_node_name(index):
			_fail(str(path), I18n.text("Cannot preserve the node name or path."))
			return
		for p in state.get_node_property_count(index):
			var key := state.get_node_property_name(index, p)
			if key == &"script":
				continue
			var original = state.get_node_property_value(index, p)
			var value = node.get(key)
			for entry in compiler._exports:
				if entry.node == node and entry.path == key:
					value = entry.value
					break
			if not _same_value(original, value):
				_fail(str(path), I18n.text("Cannot preserve the value or type of property '%s'.") % key)
				return

func _same_value(original: Variant, converted: Variant) -> bool:
	if original is Resource and original.is_built_in():
		if not converted is Resource or original.get_class() != converted.get_class():
			return false
		for info in original.get_property_list():
			if info.usage & PROPERTY_USAGE_STORAGE and not _same_value(original.get(info.name), converted.get(info.name)):
				return false
		return true
	if original is Resource and converted is Resource:
		return original.resource_path == converted.resource_path
	if typeof(original) != typeof(converted):
		return false
	if original is Array or original is Dictionary:
		if original.size() != converted.size():
			return false
		for key in (original.keys() if original is Dictionary else range(original.size())):
			if original is Dictionary and not converted.has(key):
				return false
			if not _same_value(original[key], converted[key]):
				return false
		return true
	return original == converted

func _emit(node: Dictionary, indent: String, lines: PackedStringArray, paths: PackedStringArray) -> void:
	lines.append(indent + str(node.type) + ":")
	paths.append(node.path)
	var inner := indent + "    "
	for key in node.props:
		lines.append(inner + key + ": " + node.props[key])
		paths.append(node.path)
	for child in node.children:
		_emit(child, inner, lines, paths)

func _literal(value: Variant, path: String, property: String) -> String:
	match typeof(value):
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			return JSON.stringify(str(value))
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_COLOR, TYPE_RECT2, TYPE_RECT2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I, TYPE_QUATERNION, TYPE_PLANE, TYPE_TRANSFORM2D, TYPE_AABB, TYPE_BASIS, TYPE_TRANSFORM3D:
			return var_to_str(value)
		TYPE_ARRAY, TYPE_DICTIONARY:
			return Compiler.encode_data(value)
		TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			return Compiler.encode_data(Array(value))
		TYPE_OBJECT:
			if value is Resource and value.is_built_in():
				return _embedded(value, path, property)
			if value is Resource and value.resource_path.begins_with("res://") and not value.is_built_in():
				return JSON.stringify(value.resource_path)
	return ""

func _embedded(resource: Resource, path: String, property: String) -> String:
	if resource is GDScript and property == "script":
		if _resources.has(resource):
			return _resources[resource]
		if not resource.has_source_code():
			return _fail(path, I18n.text("Missing GDScript source."))
		var name := resource.resource_name
		if not name.is_valid_identifier():
			name = resource.get_instance_base_type() + "Script"
		var id := name
		var index := 2
		while _scripts.has(id):
			id = name + str(index)
			index += 1
		_scripts[id] = {"source": resource.source_code, "path": path}
		_resources[resource] = id
		return id
	if _resources.has(resource):
		return _resources[resource]
	if resource is Script or resource is PackedScene or resource.get_script() or _visiting.has(resource):
		return _fail(path, I18n.text("Save the embedded resource for '%s' in an external file.") % property)
	_visiting[resource] = true
	var props := {}
	for info in resource.get_property_list():
		if not info.usage & PROPERTY_USAGE_STORAGE or info.name == &"script":
			continue
		var key := str(info.name)
		var value = resource.get(key)
		if value == null or is_same(value, ClassDB.class_get_property_default_value(resource.get_class(), key)):
			continue
		var literal := _literal(value, path, property + "." + key)
		if error != "":
			return ""
		if literal == "":
			return _fail(path, I18n.text("Cannot save the value of resource property '%s.%s'.") % [property, key])
		props[key] = literal
	_visiting.erase(resource)
	var id := "resource_%d" % (_resources.size() + 1)
	_definitions.append({"id": id, "type": resource.get_class(), "path": path, "props": props})
	_resources[resource] = 'resource("%s")' % id
	return _resources[resource]

func _path_key(path: NodePath) -> String:
	return str(path).trim_prefix("./")

func _fail(path: String, reason: String) -> String:
	error = "%s  %s" % [path, reason]
	return ""
