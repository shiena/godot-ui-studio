@tool
extends RefCounted

const I18n = preload("../i18n.gd")

# Columns are offsets in the original line, with an exclusive end.
var root: Dictionary = {}
var sections: Array[Dictionary] = []
var owners: Dictionary = {}
var scripts: Dictionary = {}
var references: Array[Dictionary] = []
var script_users := {}
var error := ""
var error_line := 0
var error_column := 0
var _line := ""
var _row := 0
var _pos := 0

func parse(source: String) -> void:
	root = {}
	sections.clear()
	owners.clear()
	scripts.clear()
	references.clear()
	script_users.clear()
	error = ""
	var stack: Array[Dictionary] = []
	var lines := source.split("\n")
	var consumed := -1
	for index in lines.size():
		if index <= consumed:
			continue
		_row = index
		_line = lines[index].trim_suffix("\r")
		_pos = 0
		_space()
		if _end():
			continue
		var prefix := _line.left(_pos)
		while not stack.is_empty() and prefix.length() <= stack.back().indent.length():
			stack.pop_back()
		var parent: Dictionary = {} if stack.is_empty() else stack.back()
		if parent.is_empty():
			if not prefix.is_empty() or (not root.is_empty() and _peek() != "@"):
				_fail(I18n.text("Expected one unindented root control."))
		elif not prefix.begins_with(parent.indent) or (parent.body_indent != "" and prefix != parent.body_indent):
			_fail(I18n.text("Inconsistent indentation in this block."))
		else:
			parent.body_indent = prefix
		if not error.is_empty():
			return
		if _peek() == "@" and parent.is_empty():
			_pos += 1
			var section := {"type": _identifier(), "line": index, "indent": "", "body_indent": "", "props": {}, "block": false}
			_header(section)
			if section.type not in ["resource", "state", "preview", "script"] or not section.block:
				_fail(I18n.text("Unknown or incomplete directive."))
				return
			section.args = section.props
			section.props = {}
			if section.type == "script":
				var span: Dictionary = section.args.get("text", {})
				var json := JSON.new()
				var id = json.data if json.parse(span.get("raw", "")) == OK else null
				if not _end() or section.args.size() != 1 or not id is String or not id.is_valid_identifier():
					_fail(I18n.text("Expected @script(\"Name\"): with a valid identifier."))
					return
				if scripts.has(id):
					_fail(I18n.text("Duplicate script '%s'.") % id)
					return
				var block := script_block(lines, index)
				block.id = id
				block.start = span.start + 1
				block.end = span.end - 1
				scripts[id] = block
				consumed = block.last
				continue
			sections.append(section)
			stack.append(section)
		elif _peek() == ".":
			if parent.is_empty():
				_fail(I18n.text("A modifier needs a control."))
			else:
				_modifiers(parent)
				owners[index] = parent.line
		else:
			var key := _identifier()
			if key == "":
				_fail(I18n.text("Expected a control or property name."))
			elif key[0] == key[0].to_lower():
				while _peek() == "/":
					_pos += 1
					key += "/" + _identifier()
				if parent.is_empty() or not parent.block:
					_fail(I18n.text("Properties belong inside a control block."))
				elif _take(":"):
					if parent.type in ["state", "preview"] and _peek() in ["[", "{"]:
						var end := index
						while _open_collection(_line.substr(_pos)) and end + 1 < lines.size():
							end += 1
							_line += " " + lines[end].strip_edges()
						consumed = end
					_property(parent, key, "", prefix.length())
					owners[index] = parent.line
			else:
				var node := {"type": key, "indent": prefix, "body_indent": "", "block": false,
					"line": index, "props": {}, "children": []}
				if parent.is_empty():
					root = node
				elif parent.block and parent.has("children"):
					parent.children.append(node)
				else:
					_fail(I18n.text("Add ':' to the parent before adding children."))
				owners[index] = index
				_header(node)
				stack.append(node)
		if error.is_empty() and not _end():
			_fail(I18n.text("Unexpected text."))
		if not error.is_empty():
			return
	if root.is_empty():
		_fail(I18n.text("Expected a root control."))

func unused_scripts() -> PackedStringArray:
	var result := PackedStringArray()
	for id in scripts:
		if not script_users.has(id):
			result.append(id)
	return result

# Only the outer indent belongs to the DSL. Keep tabs, strings and comments verbatim.
static func script_block(lines: PackedStringArray, header: int) -> Dictionary:
	var prefix := ""
	var last := header
	for i in range(header + 1, lines.size()):
		var line := lines[i].trim_suffix("\r")
		if line.is_empty():
			continue
		if not line.begins_with(" ") and not line.begins_with("\t"):
			break
		last = i
		if prefix.is_empty() and not line.strip_edges().is_empty():
			prefix = line.left(line.length() - line.strip_edges(true, false).length())
	var body := PackedStringArray()
	for i in range(header + 1, last + 1):
		var line := lines[i].trim_suffix("\r")
		if line.strip_edges() and not line.begins_with(prefix):
			prefix = ""
			body = lines.slice(header + 1, last + 1)
			break
		body.append(line.trim_prefix(prefix))
	if last == header:
		prefix = "    "
	return {"line": header, "last": last, "indent": prefix, "source": "\n".join(body) + "\n"}

static func indent_script(source: String, prefix := "    ") -> String:
	var body := source.replace("\r\n", "\n").trim_suffix("\n").split("\n")
	for i in body.size():
		if body[i] or i == body.size() - 1:
			body[i] = prefix + body[i]
	return "\n".join(body)

static func compile_script(id: String, source: String) -> GDScript:
	var script := GDScript.new()
	script.resource_name = id
	script.source_code = source
	if script.reload() != OK:
		return null
	return script

func _open_collection(raw: String) -> bool:
	var depth := 0
	var quoted := false
	var escaped := false
	for ch in raw:
		if escaped:
			escaped = false
		elif quoted and ch == "\\":
			escaped = true
		elif ch == '"':
			quoted = not quoted
		elif not quoted:
			if ch == "#":
				break
			if ch in ["{", "["]:
				depth += 1
			elif ch in ["}", "]"]:
				depth -= 1
	return depth > 0

func _header(node: Dictionary) -> void:
	if _peek() == "(":
		_pos += 1
		if _peek() != ")":
			while error.is_empty():
				var start := _pos
				var key := _identifier()
				if key != "" and _peek() == ":":
					_pos += 1
				else:
					_pos = start
					key = "scene" if node.type in ["Scene", "Placeholder"] else "text"
					if node.type == "ForEach":
						key = "item" if node.props.has("items") else "items"
					elif node.type == "If":
						key = "test"
				_property(node, key, ",)", start)
				if _peek() != ",":
					break
				_pos += 1
		_take(")")
	_modifiers(node)
	node.header_end = _line.left(_pos).strip_edges(false, true).length()
	if _peek() == ":":
		_pos += 1
		node.block = true

func _modifiers(node: Dictionary) -> void:
	while error.is_empty() and _peek() == ".":
		var dot := _pos
		_pos += 1
		var key := _identifier()
		if key == "":
			_fail(I18n.text("Expected a modifier name."))
			return
		if _take("("):
			_property(node, key, ")", dot)
			_take(")")

func _property(node: Dictionary, key: String, stops: String, first: int) -> void:
	_space()
	var start := _pos
	var depth := 0
	var quoted := false
	while _pos < _line.length():
		var ch := _line[_pos]
		if quoted:
			if ch == "\\":
				_pos += 1
			elif ch == "\"":
				quoted = false
		elif ch == "\"":
			quoted = true
		elif ch == "#" or (depth == 0 and ch in stops):
			break
		elif ch in ["(", "[", "{"]:
			depth += 1
		elif ch in [")", "]", "}"]:
			depth -= 1
			if depth < 0:
				break
		_pos += 1
	var raw := _line.substr(start, _pos - start).strip_edges()
	key = key.to_snake_case()
	if key == "spacing":
		key = "separation"
	if key.begins_with("on_"):
		key = key.trim_prefix("on_")
	# Keep a blank script argument editable. The compiler still rejects it.
	if (raw.is_empty() and key != "script") or quoted or depth != 0:
		_fail(I18n.text("Incomplete value for '%s'.") % key)
	elif node.props.has(key):
		_fail(I18n.text("Duplicate property '%s'.") % key)
	else:
		node.props[key] = {"raw": raw, "line": _row, "start": start, "end": start + raw.length(),
			"first": first, "last": _pos + int(stops == ")"), "form": stops}
		if key == "script" and node.has("children"):
			var ref: Dictionary = node.props[key].duplicate()
			ref.first = _line.left(start).strip_edges(false, true).length()
			ref.last = _pos
			ref.node_type = node.type
			references.append(ref)
			if raw.is_valid_identifier():
				script_users.get_or_add(raw, []).append(ref)

func _identifier() -> String:
	_space()
	var start := _pos
	while _pos < _line.length():
		var ch := _line[_pos]
		if not (ch == "_" or ch.to_lower() != ch.to_upper() or ch.is_valid_int()):
			break
		_pos += 1
	return _line.substr(start, _pos - start)

func _space() -> void:
	while _pos < _line.length() and _line[_pos] in [" ", "\t"]:
		_pos += 1

func _peek() -> String:
	_space()
	return _line[_pos] if _pos < _line.length() else ""

func _end() -> bool:
	return _peek() in ["", "#"]

func _take(token: String) -> bool:
	if _peek() != token:
		_fail(I18n.text("Expected '%s'.") % token)
		return false
	_pos += 1
	return true

func _fail(message: String) -> void:
	if error.is_empty():
		error = message
		error_line = _row
		error_column = _pos
