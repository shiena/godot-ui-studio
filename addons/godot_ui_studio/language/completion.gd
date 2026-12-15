@tool
extends RefCounted

const I18n = preload("../i18n.gd")
const Compiler = preload("compiler.gd")
const Document = preload("document.gd")
const COMMON := ["text", "name", "visible", "font_size", "font_color", "pressed", "disabled", "focus_mode", "custom_minimum_size"]
# An edit describes only the token at the cursor. The rest of the line stays untouched.
var start := 0
var end := 0
var options: Array[Dictionary] = []
var _prefix := ""
var _line := ""
var _row := 0
var _nodes: Array[Dictionary] = []
var _scope: Array[Dictionary] = []
var _owner := {}
var _sections: Array[Dictionary] = []
var _classes := {}
var _bases := {}
var _native := {}
var _seen := {}
var _patterns := {}
var _files := {}
var _script_bases := {}
var _quoted := false
var _blocks := {}
var _compiled_scripts := {}
var _in_script := false

func clear_scripts() -> void:
	_compiled_scripts.clear()

func invalidate_files() -> void:
	_files.clear()
	_script_bases.clear()

func _match(pattern: String, text: String) -> RegExMatch:
	if not _patterns.has(pattern):
		var regex := RegEx.new()
		regex.compile(pattern)
		_patterns[pattern] = regex
	return _patterns[pattern].search(text)

static func _description(key: String) -> String:
	match key:
		"text": return I18n.text("Text displayed by the control.")
		"name": return I18n.text("The node name. You can use it in a signal target path.")
		"script": return I18n.text("The script attached to this node.")
		"visible": return I18n.text("Show or hide this node and its children.")
		"disabled": return I18n.text("Disable button input.")
		"button_pressed": return I18n.text("Whether the toggle button is pressed.")
		"toggle_mode": return I18n.text("Toggle the pressed state on each click.")
		"font_size": return I18n.text("Font size in pixels.")
		"font_color": return I18n.text("Text color.")
		"font": return I18n.text("The font used to draw the text.")
		"focus_mode": return I18n.text("How the control can receive keyboard or mouse focus.")
		"custom_minimum_size": return I18n.text("Minimum width and height reserved by the layout.")
		"horizontal_alignment": return I18n.text("Horizontal text alignment.")
		"vertical_alignment": return I18n.text("Vertical text alignment.")
		"alignment": return I18n.text("Content alignment.")
		"spacing": return I18n.text("Space between children in pixels.")
		"pressed": return I18n.text("Emitted when the button is pressed. Specify a method name or connection options.")
		"full_rect": return I18n.text("Extend the anchors to fill the parent.")
		"groups": return I18n.text("Group names as an array of strings.")
		"Scene": return I18n.text("Add another .tscn or .gdui as a child.")
		"Placeholder": return I18n.text("Create a reference to a child scene to load at runtime.")
		"ForEach": return I18n.text("Create a copy of the child template for each array item.")
		"If": return I18n.text("Show the child template only when the condition is true.")
		"bind": return I18n.text("Read a state value. Supported inputs can also update it.")
	return ""

func _offer(key: String, kind: int, type: String, detail: String, suffix := "", back := 0) -> void:
	var pos := 0 if _prefix.is_empty() else key.findn(_prefix)
	if pos < 0 and "_" in key and not "_" in _prefix:
		pos = key.replace("_", "").findn(_prefix)
	if pos < 0 or _seen.has(key):
		return
	_seen[key] = true
	if suffix and _line.substr(end).strip_edges().begins_with(suffix.left(1)):
		back = -(_line.substr(end).find("(") + 1) if suffix == "()" else 0
		suffix = ""
	var score := 0 if pos == 0 else 100
	if key.to_lower() != _prefix.to_lower():
		score += 20
	if kind == CodeEdit.KIND_FUNCTION and (type.ends_with(".gd") or type.begins_with("@script")):
		score -= 10
	var common := COMMON.find(key)
	score += common if common >= 0 else COMMON.size()
	var help := _description(key)
	options.append({"key": key, "kind": kind, "type": type, "insert": key + suffix,
		"back": back, "help": detail + ("\n" + help if help else ""), "score": score})

func _rank(a: Dictionary, b: Dictionary) -> bool:
	if a.score != b.score:
		return a.score < b.score
	return a.key.naturalnocasecmp_to(b.key) < 0

func suggest(source: String, row: int, column: int) -> Array[Dictionary]:
	options = []
	_seen.clear()
	_classes.clear()
	_bases.clear()
	for entry in ProjectSettings.get_global_class_list():
		_classes[str(entry.class)] = entry.path
		_bases[str(entry.class)] = str(entry.base)
	var lines := source.split("\n")
	_row = row
	_line = lines[row]
	start = column
	end = column
	var left := _line.left(column)
	var mask := _mask(left)
	if mask.length() != left.length():
		return options
	_index(lines, row)
	if _in_script:
		return options
	if _quoted:
		start = mask.rfind('"') + 1
		while end < _line.length() and _line[end] != '"':
			if _line[end] == "\\":
				end += 1
			end = mini(end + 1, _line.length())
	else:
		while start > 0 and _word(_line[start - 1]):
			start -= 1
		while end < _line.length() and _word(_line[end]):
			end += 1
	_prefix = _line.substr(start, column - start)
	var before := mask.left(start - int(_quoted)).strip_edges()
	_context(before, left)
	options.sort_custom(_rank)
	return options

func _word(ch: String) -> bool:
	return ch == "_" or ch.is_valid_int() or ch.to_lower() != ch.to_upper()

# Keep column offsets while ignoring punctuation inside strings and comments.
func _mask(text: String) -> String:
	var out := ""
	var escaped := false
	_quoted = false
	for ch in text:
		if escaped:
			escaped = false
			out += " "
		elif _quoted and ch == "\\":
			escaped = true
			out += " "
		elif ch == '"':
			_quoted = not _quoted
			out += ch
		elif not _quoted and ch == "#":
			break
		else:
			out += " " if _quoted else ch
	return out

# Parse declarations independently so a partial expression never hides later scripts or mocks.
func _index(lines: PackedStringArray, row: int) -> void:
	_nodes.clear()
	_scope.clear()
	_sections.clear()
	_blocks.clear()
	_in_script = false
	_owner = {}
	var stack: Array[Dictionary] = []
	var section := -1
	var consumed := -1
	for i in lines.size():
		if i <= consumed:
			continue
		var content := lines[i].strip_edges()
		if content.begins_with("#") or (content.is_empty() and i != row):
			continue
		var indent := lines[i].length() - lines[i].strip_edges(true, false).length()
		if indent == 0 and section >= 0:
			_section(lines, section, i)
			section = -1
		if indent == 0 and content.begins_with("@script"):
			stack.clear()
			var block := Document.script_block(lines, i)
			consumed = block.last
			var header := _match('^@script\\s*\\(\\s*"([a-zA-Z_][a-zA-Z_0-9]*)"\\s*\\)\\s*:', content)
			if header:
				_blocks[header.get_string(1)] = block
			if row >= i and row <= consumed:
				_in_script = true
			continue
		if content.begins_with("@"):
			section = i
			stack.clear()
		if section >= 0:
			continue
		while stack and stack.back().indent >= indent:
			stack.pop_back()
		if i == row:
			_scope = stack.duplicate()
			if stack:
				_owner = stack.back()
		var header := _match("^([A-Z][a-zA-Z0-9_]*)", content)
		if header:
			var node := {"type": header.get_string(1), "indent": indent, "props": {}, "line": i, "parent": stack.back() if stack else null}
			if "script" in content or "name" in content or node.type in ["ForEach", "Scene", "Placeholder"]:
				var parser := Document.new()
				parser.parse(content)
				node.props = parser.root.get("props", {})
			_nodes.append(node)
			stack.append(node)
		elif stack and (content.begins_with("script:") or content.begins_with("name:") or content.begins_with(".script(") or content.begins_with(".name(")):
			var parser := Document.new()
			parser.parse("Control:\n    " + content)
			stack.back().props.merge(parser.root.props)
	if section >= 0:
		_section(lines, section, lines.size())

func _section(lines: PackedStringArray, first: int, last: int) -> void:
	var parser := Document.new()
	parser.parse("Control:\n" + "\n".join(lines.slice(first, last)))
	if not parser.sections.is_empty():
		_sections.append(parser.sections[0])

func _node_at_cursor(before: String) -> Dictionary:
	if not before.is_empty() and before[0].to_upper() == before[0] and before[0].to_lower() != before[0]:
		for node in _nodes:
			if node.line == _row:
				return node
	return _owner

# Read the base without compiling unrelated, possibly unfinished scripts.
func _script_base(block: Dictionary) -> String:
	for line in block.source.split("\n"):
		if line.strip_edges().begins_with("@abstract"):
			return ""
		var match_base := _match('^extends\\s+("[^"]+"|[A-Za-z_][A-Za-z_0-9]*)', line.strip_edges())
		if match_base:
			var base := match_base.get_string(1)
			if base.begins_with('"'):
				var parent := _script(base.substr(1, base.length() - 2))
				return str(parent.get_instance_base_type()) if parent else ""
			return _global_base(base)
	return ""

func _embedded_script(id: String) -> GDScript:
	if not _blocks.has(id):
		return null
	var body: String = _blocks[id].source
	if _compiled_scripts.get(id, {}).get("source") != body:
		_compiled_scripts[id] = {"source": body, "script": Document.compile_script(id, body)}
	return _compiled_scripts[id].script

func _script(path: String) -> Script:
	if path.begins_with("res://") and ResourceLoader.exists(path, "Script"):
		return load(path) as Script
	return null

func _describe(node: Dictionary) -> Dictionary:
	if not node:
		return {}
	if node.has("description"):
		return node.description
	var type: String = Compiler.ALIASES.get(node.type, node.type)
	var script: Script
	if type in ["Scene", "Placeholder"]:
		var path = JSON.parse_string(node.props.get("scene", {}).get("raw", ""))
		if path is String and path.begins_with("res://") and ResourceLoader.exists(path, "PackedScene"):
			var scene := load(path) as PackedScene
			if scene and scene.get_state().get_node_count():
				var state := scene.get_state()
				type = str(state.get_node_type(0))
				for i in state.get_node_property_count(0):
					if state.get_node_property_name(0, i) == &"script":
						script = state.get_node_property_value(0, i) as Script
	elif _classes.has(type):
		script = _script(_classes[type])
		if script:
			type = script.get_instance_base_type()
	elif node.props.has("script"):
		var raw: String = node.props.script.raw
		if raw.is_valid_identifier():
			script = _embedded_script(raw)
		else:
			var path := JSON.new()
			if path.parse(raw) == OK and path.data is String:
				script = _script(path.data)
	if not ClassDB.class_exists(type) or not ClassDB.is_parent_class(type, "Node"):
		return {}
	if not _native.has(type):
		_native[type] = _members(type)
	var info: Dictionary = _native[type].duplicate()
	info.props = info.props.duplicate()
	info.signals = info.signals.duplicate()
	info.script = script
	while script:
		for prop in script.get_script_property_list():
			if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop.usage & PROPERTY_USAGE_STORAGE:
				info.props.get_or_add(str(prop.name), prop)
		for event in script.get_script_signal_list():
			info.signals.get_or_add(str(event.name), event)
		script = script.get_base_script()
	node.description = info
	return info

func _members(type: String) -> Dictionary:
	var props := {"name": {"type": TYPE_STRING}, "script": {"type": TYPE_OBJECT, "hint_string": "Script"}, "groups": {"type": TYPE_ARRAY}}
	var signals := {}
	var properties := ClassDB.class_get_property_list(type)
	if ClassDB.is_parent_class(type, "Control") and ClassDB.class_get_api_type(type) == ClassDB.API_CORE and ClassDB.can_instantiate(type):
		props.full_rect = {"type": TYPE_BOOL}
		# Theme overrides are generated by native Controls at runtime.
		var native: Control = ClassDB.instantiate(type)
		properties = native.get_property_list()
		for prop in properties:
			var path := str(prop.name)
			var key := path.get_slice("/", 1) if "/" in path else ""
			if path.begins_with("theme_override_constants/"):
				prop.theme_default = native.get_theme_constant(key)
			elif path.begins_with("theme_override_font_sizes/"):
				prop.theme_default = native.get_theme_font_size(key)
			elif path.begins_with("theme_override_colors/"):
				prop.theme_default = native.get_theme_color(key)
		native.free()
	var enum_types := {}
	for method in ClassDB.class_get_method_list(type):
		if method.args.size() == 1 and method.args[0].usage & PROPERTY_USAGE_CLASS_IS_ENUM:
			enum_types[method.name] = str(method.args[0].class_name).split(".")[-1]
	for p in properties:
		if not p.usage & PROPERTY_USAGE_EDITOR or p.usage & (PROPERTY_USAGE_READ_ONLY | PROPERTY_USAGE_GROUP | PROPERTY_USAGE_CATEGORY | PROPERTY_USAGE_SUBGROUP):
			continue
		var key := str(p.name)
		for prefix in Compiler.THEME_PREFIXES:
			if key.begins_with(prefix):
				key = key.trim_prefix(prefix)
				break
		if key.is_valid_identifier() and key.to_snake_case() == key and (not props.has(key) or "/" not in str(p.name)):
			if p.hint == PROPERTY_HINT_ENUM and "/" not in str(p.name):
				var setter := ClassDB.class_get_property_setter(type, p.name)
				if enum_types.has(setter):
					p.class_name = enum_types[setter]
			props[key] = p
	if props.has("separation"):
		props.spacing = props.separation
	for event in ClassDB.class_get_signal_list(type):
		props.erase(str(event.name))
		signals[str(event.name)] = event
	return {"type": type, "props": props, "signals": signals}

func _context(before: String, left: String) -> void:
	var current := _node_at_cursor(before)
	if not _quoted and before.is_empty():
		if not _owner or _prefix.is_empty() or _prefix[0].to_upper() == _prefix[0]:
			_classes_at_line_start()
		if _owner and (_prefix.is_empty() or _prefix[0].to_lower() == _prefix[0]):
			_properties(_describe(_owner), false)
		return
	if not _quoted and before.ends_with("."):
		var field := _match("([a-zA-Z_][a-zA-Z0-9_.]*)\\.$", before)
		if field and _local(field.get_string(1).get_slice(".", 0)):
			_fields(field.get_string(1))
		elif field and current and before == current.type + ".":
			_properties(_describe(current), true)
		elif before == "." or before.ends_with(")."):
			_properties(_describe(current), true)
		return
	if not _quoted and _match("\\bbind\\(\\s*$", before):
		_state_options()
		return
	if not _quoted and before in ["If(", "ForEach("]:
		_state_options(TYPE_BOOL if before == "If(" else TYPE_ARRAY)
		return
	if _quoted and before.ends_with("mock("):
		_paths("JSON")
		return
	if _quoted and _match('"\\s*":$', before):
		_connection_object(current, left)
		return
	var info := _describe(current)
	var key := ""
	var arg := _match("(?:^|[,(])\\s*([a-zA-Z_][a-zA-Z0-9_/]*)\\s*:$", before)
	var call := _match("\\.([a-zA-Z_][a-zA-Z0-9_]*)\\($", before)
	if arg:
		key = arg.get_string(1).to_snake_case()
	elif call:
		key = call.get_string(1).to_snake_case()
	elif before in ["Scene(", "Placeholder("]:
		key = "scene"
	elif not _quoted and (before.ends_with("(") or before.ends_with(",")):
		_properties(info, false)
		if before.ends_with("("):
			_binding()
		return
	else:
		return
	if key in ["script", "scene"]:
		if key == "script" and not _quoted and info:
			for id in _blocks:
				var base := _script_base(_blocks[id])
				if base and ClassDB.is_parent_class(info.type, base):
					_offer(id, CodeEdit.KIND_CLASS, "@script", "extends " + base)
			var remaining := _line.substr(end).strip_edges()
			var empty := start == end and (not remaining or remaining.begins_with(")") or remaining.begins_with("#"))
			if call and empty and (ClassDB.is_parent_class(current.type, "Node") or Compiler.ALIASES.has(current.type)):
				var label := I18n.text("Create New @script")
				_offer(label, CodeEdit.KIND_CLASS, info.type, I18n.text("Embed a script in this node."))
				options.back().create_script = current.type
				options.back().score = 15
		_paths("Script" if key == "script" else "PackedScene", info.get("type", ""))
		return
	if not info:
		return
	key = key.trim_prefix("on_")
	if info.signals.has(key):
		_methods(_target("."), info.signals[key])
		return
	if not info.props.has(key):
		return
	var prop: Dictionary = info.props[key]
	if prop.type == TYPE_OBJECT:
		_paths(str(prop.get("hint_string", "")))
	elif prop.get("hint") == PROPERTY_HINT_ENUM and prop.type in [TYPE_STRING, TYPE_STRING_NAME]:
		for label in str(prop.hint_string).split(","):
			_string_option(label, CodeEdit.KIND_ENUM, type_string(prop.type), key + "  ·  " + label)
	elif not _quoted:
		if prop.type == TYPE_BOOL:
			_offer("true", CodeEdit.KIND_CONSTANT, "bool", I18n.text("Enable %s.") % key)
			_offer("false", CodeEdit.KIND_CONSTANT, "bool", I18n.text("Disable %s.") % key)
		elif prop.get("hint") == PROPERTY_HINT_ENUM:
			for entry in str(prop.hint_string).split(","):
				var label := entry.get_slice(":", 0)
				_offer(label.to_snake_case().replace(" ", "_"), CodeEdit.KIND_ENUM, _type(prop), key + "  ·  " + entry)
		if not prop.get("usage", 0) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			_binding()

const SNIPPETS := {
	"InputRow": 'HStack(spacing: 8):\n    Text("Name")\n    LineEdit(placeholder_text: "Name")',
	"ConfirmButtons": 'HStack(spacing: 8):\n    Spacer()\n    Button("Cancel")\n    Button("OK")',
	"Card": 'PanelContainer:\n    VStack(spacing: 8):\n        Text("Title").font_size(24)\n        Text("Description")',
}

static func snippet_name(key: String) -> String:
	match key:
		"InputRow": return I18n.text("Input Row")
		"ConfirmButtons": return I18n.text("Confirmation Buttons")
		"Card": return I18n.text("Card")
	return key

func _classes_at_line_start() -> void:
	if _line.substr(end).strip_edges().is_empty():
		var indent := _line.left(start)
		var step := "\t" if "\t" in indent else "    "
		for name in SNIPPETS:
			var template: String = SNIPPETS[name]
			var count := options.size()
			_offer(name, CodeEdit.KIND_CLASS, I18n.text("Snippet · %s") % snippet_name(name), template)
			if options.size() > count:
				options[-1].insert = template.replace("    ", step).replace("\n", "\n" + indent)
	for alias in Compiler.ALIASES:
		_offer(alias, CodeEdit.KIND_CLASS, Compiler.ALIASES[alias], "Godot  ·  " + Compiler.ALIASES[alias])
	for name in _classes:
		var base := _global_base(name)
		if ClassDB.is_parent_class(base, "Control"):
			_offer(name, CodeEdit.KIND_CLASS, base, _classes[name])
	for type in ClassDB.get_inheriters_from_class("Control"):
		if ClassDB.can_instantiate(type) and ClassDB.is_class_enabled(type) and ClassDB.class_get_api_type(type) == ClassDB.API_CORE:
			_offer(str(type), CodeEdit.KIND_CLASS, "Control", str(type) + "  ‹  " + str(ClassDB.get_parent_class(type)))
	if _owner:
		for key in ["Scene", "Placeholder", "If", "ForEach"]:
			_offer(key, CodeEdit.KIND_CLASS, "UI Studio", key + "(…)", "()", 1)

func _global_base(name: String) -> String:
	var seen := {}
	while _bases.has(name) and not seen.has(name):
		seen[name] = true
		name = _bases[name]
	return name

func _type(prop: Dictionary) -> String:
	if prop.get("hint") == PROPERTY_HINT_ENUM:
		return str(prop.get("class_name", "")) if prop.get("class_name") else "enum"
	if prop.type == TYPE_OBJECT:
		return str(prop.get("hint_string", "Resource"))
	return type_string(prop.type)

func _signature(method: Dictionary) -> String:
	var params := PackedStringArray()
	for arg in method.args:
		params.append("%s: %s" % [arg.name, type_string(arg.type) if arg.type else "Variant"])
	return "%s(%s)" % [method.name, ", ".join(params)]

func _properties(info: Dictionary, modifier: bool) -> void:
	if not info:
		return
	var suffix := "()" if modifier else ": "
	var back := 1 if modifier else 0
	for key in info.props:
		var p: Dictionary = info.props[key]
		var type := _type(p)
		var owner: String = info.type
		if p.get("usage", 0) & PROPERTY_USAGE_SCRIPT_VARIABLE and info.script:
			owner = _script_title(info.script) + "  ·  @export"
		var detail := "%s.%s  ·  %s" % [owner, key, type]
		if p.get("hint") == PROPERTY_HINT_ENUM:
			detail += "\n" + str(p.hint_string).replace(",", ", ").left(64)
		elif p.get("hint") == PROPERTY_HINT_RANGE:
			var limits := str(p.hint_string).split(",")
			if limits.size() >= 2:
				detail += "\n" + I18n.text("Range  %s … %s%s") % [limits[0], limits[1], " +" if "or_greater" in limits else ""]
		if p.get("usage", 0) & PROPERTY_USAGE_SCRIPT_VARIABLE and info.script:
			var initial = info.script.get_property_default_value(key)
			if initial != null and not initial is Object:
				detail += "\n" + I18n.text("Default  %s") % var_to_str(initial).left(50)
		elif p.has("theme_default"):
			detail += "\n" + I18n.text("Theme default  %s") % var_to_str(p.theme_default)
		elif p.has("name") and not "/" in str(p.name):
			var value = ClassDB.class_get_property_default_value(info.type, p.name)
			if value != null and not value is Object:
				detail += "\n" + I18n.text("Default  %s") % var_to_str(value).replace("\n", " ").left(50)
		_offer(key, CodeEdit.KIND_MEMBER, type, detail, suffix, back)
	for key in info.signals:
		var name: String = "on_" + key if _prefix.begins_with("on") else key
		_offer(name, CodeEdit.KIND_SIGNAL, "signal", "%s  ·  %s" % [info.type, _signature(info.signals[key])], suffix, back)

func _binding() -> void:
	for section in _sections:
		if section.type == "state":
			_offer("bind", CodeEdit.KIND_FUNCTION, I18n.text("State"), "bind(key)", "()", 1)
			return

func _state_options(required := TYPE_NIL) -> void:
	for section in _sections:
		if section.type != "state":
			continue
		for key in section.props:
			var raw: String = section.props[key].raw
			var value = Compiler.data_literal(raw)
			if required == TYPE_NIL or typeof(value) == required:
				_offer(key, CodeEdit.KIND_VARIABLE, type_string(typeof(value)), "@state  ·  " + key + " = " + raw.left(72))

func _fields(path: String) -> void:
	var variables := {}
	for section in _sections:
		if section.type not in ["state", "preview"]:
			continue
		for key in section.props:
			var raw: String = section.props[key].raw
			if raw.begins_with("mock(") and raw.ends_with(")"):
				var file = JSON.parse_string(raw.trim_prefix("mock(").trim_suffix(")"))
				if not file is String or not file.begins_with("res://") or file.simplify_path() != file or file.get_extension() != "json" or not FileAccess.file_exists(file):
					continue
				raw = FileAccess.get_file_as_string(file).strip_edges()
			var value = Compiler.data_literal(raw)
			if value != null:
				variables.get_or_add(key, []).append(value)
	for node in _scope:
		if node.type != "ForEach":
			continue
		var items: String = node.props.get("items", {}).get("raw", "")
		var item: String = node.props.get("item", {}).get("raw", "item")
		var rows := []
		for data in _resolve(variables, items):
			if data is Array:
				rows.append_array(data)
		variables[item] = rows
	if not variables.has(path.get_slice(".", 0)):
		return
	for data in _resolve(variables, path):
		if not data is Dictionary:
			continue
		for key in data:
			if key is String and key.is_valid_identifier():
				_offer(key, CodeEdit.KIND_VARIABLE, type_string(typeof(data[key])), path + "." + key + "  ·  " + str(data[key]).left(60))

func _local(name: String) -> bool:
	for node in _scope:
		if node.type == "ForEach" and node.props.get("item", {}).get("raw", "item") == name:
			return true
	return false

func _resolve(variables: Dictionary, path: String) -> Array:
	var parts := path.split(".")
	var values: Array = variables.get(parts[0], [])
	for key in parts.slice(1):
		var next := []
		for value in values:
			if value is Dictionary and value.has(key):
				next.append(value[key])
		values = next
	return values

func _root_node() -> Dictionary:
	var root := {}
	for node in _scope:
		if node.type in ["ForEach", "If"]:
			root = {}
		elif not root:
			root = node
	if not root:
		for node in _nodes:
			if node.line == _row:
				return node
	return root

func _target(path: String) -> Dictionary:
	var node := _root_node()
	if path == ".":
		return node
	for name in path.trim_prefix("./").split("/"):
		var found := {}
		for child in _nodes:
			if not is_same(child.parent, node):
				continue
			var label = JSON.parse_string(child.props.name.raw) if child.props.has("name") else child.type
			if label == name:
				found = child
				break
		if not found:
			return {}
		node = found
	return node

func _connection_object(current: Dictionary, left: String) -> void:
	var fragment := left.left(start - 1)
	var opening := fragment.rfind("{")
	if opening < 0:
		return
	var spec := fragment.substr(opening)
	if _match('"target"\\s*:\\s*$', spec):
		var root := _root_node()
		_offer(".", CodeEdit.KIND_CONSTANT, "NodePath", I18n.text("Root node"), _close_quote())
		for node in _nodes:
			var part = node
			var names := PackedStringArray()
			while part and not is_same(part, root):
				var name = JSON.parse_string(part.props.name.raw) if part.props.has("name") else part.type
				if not name is String:
					break
				names.insert(0, name)
				part = part.parent
			if names and is_same(part, root):
				_offer("/".join(names), CodeEdit.KIND_CONSTANT, node.type, I18n.text("Signal target"), _close_quote())
		return
	if not _match('"method"\\s*:\\s*$', spec):
		return
	var event := _match("(\\w+)\\s*[:(]\\s*\\[?\\s*\\{", fragment)
	var info := _describe(current)
	if not event or not info:
		return
	var key := event.get_string(1).to_snake_case().trim_prefix("on_")
	if not info.signals.has(key):
		return
	# The target and argument transforms may also follow the method being edited.
	var tail := _line.substr(end)
	var close := tail.find("}")
	var data = Compiler.data_literal(spec + '""' + tail.substr(1, close)) if tail.begins_with('"') and close != -1 else null
	if not data is Dictionary:
		data = Compiler.data_literal(spec + '""}')
	if not data is Dictionary or not data.get("target", ".") is String:
		return
	var signal_info: Dictionary = info.signals[key].duplicate(true)
	var skip = data.get("unbind", 0)
	var binds = data.get("bind", [])
	if not skip is int or skip < 0 or skip > signal_info.args.size() or not binds is Array:
		return
	signal_info.args.resize(signal_info.args.size() - skip)
	for value in binds:
		signal_info.args.append({"name": "bound", "type": typeof(value)})
	_methods(_target(data.get("target", ".")), signal_info)

func _script_title(script: Script) -> String:
	return script.resource_path.get_file() if script.resource_path else "@script " + script.resource_name

func _methods(target: Dictionary, event: Dictionary) -> void:
	var info := _describe(target)
	if not info:
		return
	var script: Script = info.script
	while script:
		for method in script.get_script_method_list():
			_handler(event, method, _script_title(script))
		script = script.get_base_script()
	for method in ClassDB.class_get_method_list(info.type):
		if not str(method.name).begins_with("_"):
			_handler(event, method, info.type)

func _handler(event: Dictionary, method: Dictionary, owner: String) -> void:
	var count: int = event.args.size()
	var args: Array = method.args
	if count < args.size() - method.default_args.size() or (count > args.size() and not method.flags & METHOD_FLAG_VARARG):
		return
	for i in mini(args.size(), count):
		var actual: int = event.args[i].type
		var expected: int = args[i].type
		if actual == TYPE_OBJECT and expected == TYPE_OBJECT:
			var supplied := str(event.args[i].get("class_name", ""))
			var required := str(args[i].get("class_name", ""))
			if ClassDB.class_exists(supplied) and ClassDB.class_exists(required) and not ClassDB.is_parent_class(supplied, required):
				return
		if actual and expected and actual != expected and not (actual in [TYPE_INT, TYPE_FLOAT] and expected in [TYPE_INT, TYPE_FLOAT]):
			return
	_offer(str(method.name), CodeEdit.KIND_FUNCTION, owner, _signature(event) + "\n→ " + _signature(method), _close_quote() if _quoted else "")

func _close_quote() -> String:
	return "" if _line.substr(end).begins_with('"') else '"'

func _string_option(value: String, kind: int, type: String, detail: String) -> void:
	var count := options.size()
	_offer(value, kind, type, detail)
	if options.size() > count:
		var insert := JSON.stringify(value)
		options.back().insert = insert.trim_prefix('"').trim_suffix('"') + _close_quote() if _quoted else insert

func _paths(types: String, owner_type := "") -> void:
	if types.is_empty():
		return
	if _files.is_empty() and Engine.is_editor_hint():
		_scan(EditorInterface.get_resource_filesystem().get_filesystem())
	for file in _files:
		var type: String = _files[file]
		if types == "Script" and owner_type and _script_bases.has(file):
			var base := _global_base(_script_bases[file])
			if ClassDB.class_exists(base) and not ClassDB.is_parent_class(owner_type, base):
				continue
		for expected in types.split(","):
			if type == expected.strip_edges() or ClassDB.is_parent_class(type, expected.strip_edges()):
				_string_option(file, CodeEdit.KIND_FILE_PATH, type, file)
				break

func _scan(directory: EditorFileSystemDirectory) -> void:
	for index in directory.get_file_count():
		var path := directory.get_file_path(index)
		var type := str(directory.get_file_type(index))
		if type != "":
			_files[path] = type
			var base := str(directory.get_file_script_class_extends(index))
			if base:
				_script_bases[path] = base
	for index in directory.get_subdir_count():
		_scan(directory.get_subdir(index))

func describe_line(source: String, row: int) -> Dictionary:
	suggest(source, row, 0)
	if not _in_script:
		for node in _nodes:
			if node.line == row:
				return _describe(node)
	return {}

func help_at(source: String, row: int, column: int) -> String:
	var line := source.get_slice("\n", row)
	if column < 0 or column >= line.length() or not _word(line[column]):
		return ""
	while column < line.length() and _word(line[column]):
		column += 1
	var choices := suggest(source, row, column)
	for choice in choices:
		if choice.key == _prefix or choice.key == _prefix.to_snake_case():
			return choice.help
	return ""
