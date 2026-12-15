@tool
extends RefCounted

const Compiler = preload("../language/compiler.gd")

var lines: PackedStringArray
var doc := Compiler.Document.new()
var nodes := {}
var parents := {}
var error := ""

func _init(source: String) -> void:
	lines = source.split("\n")
	doc.parse(source)
	error = doc.error
	if not error:
		_index(doc.root, -1)

func _index(node: Dictionary, parent: int) -> void:
	nodes[node.line] = node
	parents[node.line] = parent
	node.last = node.line
	for prop in node.props.values():
		node.last = maxi(node.last, prop.line)
	for child in node.children:
		_index(child, node.line)
		node.last = maxi(node.last, child.last)

func fail(message: String) -> String:
	error = message
	return ""

func splice(first: int, last: int, replacement: PackedStringArray) -> String:
	var result := lines.slice(0, first)
	result.append_array(replacement)
	result.append_array(lines.slice(last + 1))
	return "\n".join(result)

func container(first: int, last: int, action: String) -> String:
	if error or not nodes.has(first):
		return fail("ノードの先頭行を選択してください。")
	var node: Dictionary = nodes[first]
	var indent: String = node.indent
	var body := PackedStringArray()
	if action == "switch":
		var pairs := {"VStack":"HStack", "HStack":"VStack", "VBoxContainer":"HBoxContainer", "HBoxContainer":"VBoxContainer"}
		if not pairs.has(node.type):
			return fail("縦または横のコンテナを選択してください。")
		lines[first] = indent + pairs[node.type] + lines[first].substr(indent.length() + node.type.length())
		return "\n".join(lines)
	if action == "unwrap":
		var type: String = Compiler.ALIASES.get(node.type, node.type)
		if not (ClassDB.is_parent_class(type, "Container") or node.type == "ZStack") or not node.children or node.props:
			return fail("子があり、プロパティを指定していないコンテナを選んでください。")
		if "#" in lines[first]:
			body.append(indent + lines[first].substr(lines[first].find("#")))
		for i in range(first + 1, node.last + 1):
			var line := lines[i]
			body.append(indent + line.trim_prefix(node.body_indent) if line.begins_with(node.body_indent) else line)
		return splice(first, node.last, body)
	var end: int = node.last
	if last > end and parents[first] != -1:
		for child in nodes[parents[first]].children:
			if child.line > first and child.line <= last:
				end = child.last
	if last > end or action not in ["VStack", "HStack", "ZStack", "Padding", "Background"]:
		return fail("同じ親を持つ連続したノードを選択してください。")
	var step := "\t" if "\t" in indent else "    "
	body.append(indent + action + ":")
	for i in range(first, end + 1):
		body.append(step + lines[i] if lines[i] else "")
	return splice(first, end, body)
