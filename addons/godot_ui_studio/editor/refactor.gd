@tool
extends RefCounted

const I18n = preload("../i18n.gd")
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
		return fail(I18n.text("Select the first line of a node."))
	var node: Dictionary = nodes[first]
	var indent: String = node.indent
	var body := PackedStringArray()
	if action == "switch":
		var pairs := {"VStack":"HStack", "HStack":"VStack", "VBoxContainer":"HBoxContainer", "HBoxContainer":"VBoxContainer"}
		if not pairs.has(node.type):
			return fail(I18n.text("Select a vertical or horizontal container."))
		lines[first] = indent + pairs[node.type] + lines[first].substr(indent.length() + node.type.length())
		return "\n".join(lines)
	if action == "unwrap":
		var type: String = Compiler.ALIASES.get(node.type, node.type)
		if not (ClassDB.is_parent_class(type, "Container") or node.type == "ZStack") or not node.children or node.props:
			return fail(I18n.text("Select a container with children and no explicit properties."))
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
		return fail(I18n.text("Select consecutive nodes with the same parent."))
	var step := "\t" if "\t" in indent else "    "
	body.append(indent + action + ":")
	for i in range(first, end + 1):
		body.append(step + lines[i] if lines[i] else "")
	return splice(first, end, body)

func _occurrence(kind: String, id: String, row: int, start: int, length: int) -> Dictionary:
	return {"kind":kind, "id":id, "row":row, "start":start, "end":start + length}

func symbols() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if error:
		return result
	for block in doc.scripts.values():
		result.append(_occurrence("script", block.id, block.line, block.start, block.end - block.start))
	for ref in doc.references:
		if doc.scripts.has(ref.raw):
			result.append(_occurrence("script", ref.raw, ref.line, ref.start, ref.raw.length()))
	var state := {}
	for section in doc.sections:
		if section.type == "state":
			state = section.props
	for section in doc.sections:
		if section.type not in ["state", "preview"]:
			continue
		for key in section.props:
			if state.has(key):
				var prop: Dictionary = section.props[key]
				var label := lines[prop.line].get_slice(":", 0).strip_edges()
				result.append(_occurrence("state", key, prop.line, prop.first, label.length()))
	var targets := RegEx.new()
	targets.compile('"target"\\s*:\\s*"([^"]+)"')
	for node in nodes.values():
		var props: Dictionary = node.props
		for key in props:
			var prop: Dictionary = props[key]
			var raw: String = prop.raw
			if key == "name" and raw.begins_with('"'):
				result.append(_occurrence("node", str(node.line), prop.line, prop.start + 1, raw.length() - 2))
			var key_name := ""
			if raw.begins_with("bind("):
				key_name = raw.trim_prefix("bind(").trim_suffix(")").strip_edges()
			elif (node.type == "If" and key == "test") or (node.type == "ForEach" and key == "items"):
				key_name = raw
			if state.has(key_name):
				var offset := raw.find(key_name, 5 if raw.begins_with("bind(") else 0)
				result.append(_occurrence("state", key_name, prop.line, prop.start + offset, key_name.length()))
			if not raw.contains('"method"') or not raw.contains('"target"'):
				continue
			var info := preload("../language/completion.gd").new().describe_line("\n".join(lines), node.line)
			if not info.get("signals", {}).has(key):
				continue
			for hit in targets.search_all(raw):
				if not _connection_target(raw, hit.get_start()):
					continue
				var root: Dictionary = node
				while parents[root.line] >= 0 and nodes[parents[root.line]].type not in ["If", "ForEach"]:
					root = nodes[parents[root.line]]
				var offset: int = prop.start + hit.get_start(1)
				for part in hit.get_string(1).split("/"):
					if part != ".":
						var found := false
						for child in root.children:
							var name = JSON.parse_string(child.props.name.raw) if child.props.has("name") else child.type
							if name == part:
								root = child
								result.append(_occurrence("node", str(child.line), prop.line, offset, part.length()))
								found = true
								break
						if not found:
							break
					offset += part.length() + 1
	return result

# Ignore target-shaped dictionaries inside connection arguments.
func _connection_target(raw: String, offset: int) -> bool:
	var level := 0
	var quoted := false
	var escaped := false
	for i in offset:
		var ch := raw[i]
		if escaped:
			escaped = false
		elif quoted and ch == "\\":
			escaped = true
		elif ch == '"':
			quoted = not quoted
		elif not quoted:
			if ch in ["[", "{"]:
				level += 1
			elif ch in ["]", "}"]:
				level -= 1
	return not quoted and level == (2 if raw.begins_with("[") else 1)

func occurrences(pos: Vector2i) -> Array[Dictionary]:
	var all := symbols()
	for token in all:
		if token.row == pos.y and token.start <= pos.x and pos.x <= token.end:
			return all.filter(func(other): return other.kind == token.kind and other.id == token.id)
	return []

func rename(pos: Vector2i, value: String) -> String:
	var hits := occurrences(pos)
	if not hits:
		return fail(I18n.text("Place the caret on a name."))
	var symbol := hits[0]
	if symbol.kind == "node":
		if not nodes[int(symbol.id)].props.has("name") or value.is_empty() or value != value.validate_node_name() or '"' in value or "\n" in value:
			return fail(I18n.text("Specify an explicit node name and a valid new name."))
	elif not value.is_valid_identifier() or (symbol.kind == "state" and (value.to_snake_case() != value or value.begins_with("on_") or value == "spacing")):
		return fail(I18n.text("Enter a valid identifier. State keys use snake_case."))
	for entry in symbols():
		if entry.kind == symbol.kind and entry.id != symbol.id and entry.id == value and entry.kind != "node":
			return fail(I18n.text("This name is already in use."))
	hits.sort_custom(func(a, b): return a.start > b.start)
	for hit in hits:
		var line := lines[hit.row]
		lines[hit.row] = line.left(hit.start) + value + line.substr(hit.end)
	return "\n".join(lines)

func formatted() -> String:
	if error:
		return ""
	var result := PackedStringArray()
	var levels: Array[int] = []
	var keep_until := -1
	var blank := false
	for i in lines.size():
		var line := lines[i]
		if i <= keep_until:
			result.append(line)
			continue
		var trimmed := line.strip_edges()
		if not trimmed:
			blank = not result.is_empty()
			continue
		var width := line.length() - line.strip_edges(true, false).length()
		if blank or (width == 0 and trimmed.begins_with("@") and result):
			result.append("")
		blank = false
		if trimmed.begins_with("#"):
			var depth := 0
			for level in levels:
				if level < width:
					depth += 1
			result.append("    ".repeat(depth) + trimmed)
			continue
		while levels and levels.back() >= width:
			levels.pop_back()
		result.append("    ".repeat(levels.size()) + _spacing(trimmed))
		levels.append(width)
		if width == 0 and trimmed.begins_with("@script"):
			keep_until = Compiler.Document.script_block(lines, i).last
	return "\n".join(result) + "\n"

func _spacing(text: String) -> String:
	var output := ""
	var quoted := false
	var escaped := false
	var space := false
	for i in text.length():
		var ch := text[i]
		if quoted:
			output += ch
			if escaped:
				escaped = false
			elif ch == "\\":
				escaped = true
			elif ch == '"':
				quoted = false
			continue
		if ch == "#":
			return output + ("  " if output else "") + text.substr(i)
		if ch in [" ", "\t"]:
			space = true
			continue
		if space and output and not ch in [".", ",", ":", "(", ")", "]", "}"] and output[-1] not in [".", "(", "[", "{"]:
			output += " "
		output += ch
		space = ch in [",", ":"]
		quoted = ch == '"'
	return output

func duplicate_node(first: int) -> String:
	if not nodes.has(first) or parents[first] < 0:
		return fail(I18n.text("Select a child node to duplicate."))
	var node: Dictionary = nodes[first]
	var copy := lines.slice(first, node.last + 1)
	if node.props.has("name"):
		var prop: Dictionary = node.props.name
		var name = JSON.parse_string(prop.raw)
		if not name is String:
			return fail(I18n.text("Only nodes with literal names can be duplicated."))
		var id := 2
		var used := []
		for sibling in nodes[parents[first]].children:
			used.append(JSON.parse_string(sibling.props.name.raw) if sibling.props.has("name") else sibling.type)
		while name + str(id) in used:
			id += 1
		var tokens := symbols()
		tokens.sort_custom(func(a, b): return a.start > b.start)
		for token in tokens:
			if token.kind == "node" and token.id == str(first) and token.row >= first and token.row <= node.last:
				copy[token.row - first] = copy[token.row - first].insert(token.end, str(id))
	return splice(node.last + 1, node.last, copy)

func component(first: int) -> String:
	if not nodes.has(first) or parents[first] < 0:
		return fail(I18n.text("Select a child node to extract."))
	var node: Dictionary = nodes[first]
	var body := lines.slice(first, node.last + 1)
	if not node.props.has("full_rect"):
		body[0] = body[0].insert(node.header_end, ".full_rect(false)")
	for i in body.size():
		body[i] = body[i].trim_prefix(node.indent)
	var included := {}
	for ref in doc.references:
		if ref.line >= first and ref.line <= node.last and doc.scripts.has(ref.raw) and not included.has(ref.raw):
			included[ref.raw] = true
			var script: Dictionary = doc.scripts[ref.raw]
			body.append("")
			body.append_array(lines.slice(script.line, script.last + 1))
	var source := "\n".join(body) + "\n"
	var compiler := Compiler.new()
	var root := compiler.build(source)
	if not root:
		return fail(I18n.text("This subtree cannot stand alone. %s") % compiler.doc.error)
	root.free()
	return source

func extract_state(pos: Vector2i) -> String:
	var row: int = doc.owners.get(pos.y, -1)
	if nodes.has(row):
		var node: Dictionary = nodes[row]
		for key in node.props:
			var prop: Dictionary = node.props[key]
			if pos.y != prop.line or pos.x < prop.start or pos.x > prop.end:
				continue
			if key in ["script", "name", "scene", "groups"] or Compiler.data_literal(prop.raw) == null:
				break
			var state := {}
			for section in doc.sections:
				if section.type == "state":
					state = section
			var stem: String = (node.type + "_" + key).to_snake_case().replace("/", "_")
			var id := stem
			var counter := 2
			while state and state.props.has(id):
				id = (stem + str(counter)).to_snake_case()
				counter += 1
			lines[pos.y] = lines[pos.y].left(prop.start) + "bind(" + id + ")" + lines[pos.y].substr(prop.end)
			var entry: String = id + ": " + prop.raw
			if state:
				lines.insert(state.line + 1, state.body_indent + entry)
			else:
				lines.insert(doc.root.line, "@state:\n    " + entry + "\n")
			return "\n".join(lines)
	return fail(I18n.text("Place the caret on a literal to bind it."))

func properties(first: int, inline: bool) -> String:
	if not nodes.has(first) or not nodes[first].props:
		return fail(I18n.text("Select a node with properties."))
	var node: Dictionary = nodes[first]
	var args := PackedStringArray()
	var remove := {}
	for key in node.props:
		var span: Dictionary = node.props[key]
		var label := lines[span.line].substr(span.first, span.start - span.first).strip_edges().trim_prefix(".").trim_suffix("(").trim_suffix(":").strip_edges()
		args.append((label if label else key) + ": " + span.raw)
		if span.line > first:
			remove[span.line] = span.last
	var header: String = node.indent + node.type
	var tail := lines[first].substr(node.header_end).strip_edges().trim_prefix(":").strip_edges()
	if inline:
		header += "(" + ", ".join(args) + ")"
	if not inline or node.children:
		header += ":"
	var replacement := PackedStringArray([header + (" " + tail if tail else "")])
	var indent: String = node.body_indent if node.body_indent else node.indent + ("\t" if "\t" in node.indent else "    ")
	if not inline:
		for arg in args:
			replacement.append(indent + arg)
	for i in range(first + 1, node.last + 1):
		if remove.has(i):
			var comment := lines[i].substr(remove[i]).strip_edges()
			if comment.begins_with("#"):
				replacement.append(indent + comment)
		else:
			replacement.append(lines[i])
	return splice(first, node.last, replacement)
