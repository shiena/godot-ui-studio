@tool
extends RefCounted

const Compiler = preload("compiler.gd")

var error := ""

func convert_file(path: String) -> String:
	error = ""
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if not scene:
		error = "シーンを読み込めませんでした　" + path
		return ""
	return convert_scene(scene)

func convert_scene(scene: PackedScene) -> String:
	error = ""
	var state := scene.get_state()
	if state.get_node_count() == 0 or state.get_base_scene_state():
		error = "空のシーンと継承シーンは変換できません。"
		return ""
	var nodes := {}
	for index in state.get_node_count():
		var path := _path_key(state.get_node_path(index))
		var type := state.get_node_type(index)
		if state.is_node_instance_placeholder(index) or state.get_node_instance(index):
			return _fail(path, "インスタンス化されたシーンには対応していません。")
		if not ClassDB.is_parent_class(type, "Control"):
			return _fail(path, "Controlを継承する組み込みノードが必要です（%s）。" % type)
		if not state.get_node_groups(index).is_empty():
			return _fail(path, "グループに属するノードには対応していません。")
		if index > 0 and state.get_node_owner_path(index) != ^".":
			return _fail(path, "シーンルート以外の所有者には対応していません。")
		var props := {"name": JSON.stringify(str(state.get_node_name(index)))}
		if index == 0:
			# Start from Godot's native layout before applying the serialized properties.
			props["full_rect"] = "false"
		for p in state.get_node_property_count(index):
			var key := str(state.get_node_property_name(index, p))
			if key == "script" and index != 0:
				return _fail(path, "子ノードのスクリプトには対応していません。")
			var value = state.get_node_property_value(index, p)
			if value is Resource and value.is_built_in():
				return _fail(path, "「%s」の組み込みリソースを外部ファイルに保存してください。" % key)
			var literal := _literal(value)
			if literal == "":
				return _fail(path, "プロパティ「%s」の値（%s）には対応していません。" % [key, type_string(typeof(value))])
			props[key] = literal
		var node := {"type": type, "props": props, "children": [], "path": path}
		nodes[path] = node
		if index > 0:
			var parent := _path_key(state.get_node_path(index, true))
			if not nodes.has(parent):
				return _fail(path, "親ノードを解決できません。")
			nodes[parent].children.append(node)

	for index in state.get_connection_count():
		var path := _path_key(state.get_connection_source(index))
		var key := str(state.get_connection_signal(index))
		if not nodes.has(path) or _path_key(state.get_connection_target(index)) != ".":
			return _fail(path, "シグナル「%s」の接続先はルートである必要があります。" % key)
		if state.get_connection_flags(index) != Object.CONNECT_PERSIST or not state.get_connection_binds(index).is_empty() or state.get_connection_unbinds(index) != 0:
			return _fail(path, "シグナル「%s」の引数変更または接続フラグには対応していません。" % key)
		if nodes[path].props.has(key):
			return _fail(path, "シグナル「%s」の複数の接続には対応していません。" % key)
		nodes[path].props[key] = str(state.get_connection_method(index))

	var lines := PackedStringArray()
	var paths := PackedStringArray()
	_emit(nodes["."], "", lines, paths)
	var source := "\n".join(lines) + "\n"
	var compiler := Compiler.new()
	var preview := compiler.build(source)
	if not preview:
		return _fail(paths[compiler.doc.error_line], compiler.doc.error)
	preview.free()
	return source

func _emit(node: Dictionary, indent: String, lines: PackedStringArray, paths: PackedStringArray) -> void:
	lines.append(indent + str(node.type) + ":")
	paths.append(node.path)
	var inner := indent + "    "
	for key in node.props:
		lines.append(inner + key + ": " + node.props[key])
		paths.append(node.path)
	for child in node.children:
		_emit(child, inner, lines, paths)

func _literal(value: Variant) -> String:
	match typeof(value):
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			return JSON.stringify(str(value))
		TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_COLOR:
			return var_to_str(value)
		TYPE_OBJECT:
			if value is Resource and value.resource_path.begins_with("res://") and not value.is_built_in():
				return JSON.stringify(value.resource_path)
	return ""

func _path_key(path: NodePath) -> String:
	return str(path).trim_prefix("./")

func _fail(path: String, reason: String) -> String:
	error = "%s　%s" % [path, reason]
	return ""
