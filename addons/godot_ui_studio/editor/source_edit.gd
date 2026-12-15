@tool
extends CodeEdit

const I18n = preload("../i18n.gd")

signal file_dropped(path: String, point: Vector2)

const Completion = preload("../language/completion.gd")
const Document = preload("../language/document.gd")

signal edit_script_requested(reference: String)
signal command_requested(action: String)
var edit_menu := PopupMenu.new()
const SNIPPETS := Completion.SNIPPETS

var _literal := {}
var _swatches: Array[Dictionary] = []
var _colors := RegEx.create_from_string(r'Color\([^)]*\)|"(?:\\.|[^"\\])*"|#.*')
var _picker_popup: PopupPanel
var _picker: ColorPicker
var _distance := 0.0
var _number := RegEx.create_from_string(r'"(?:\\.|[^"\\])*"|#.*|(?<![\w.])-?\d+(?:\.\d+)?(?![\w.])')
var _commands := {}
const EDIT_MENU := 7200

signal extract_requested(id: String)
signal fix_requested(action: int, id: String)
signal new_script_requested(node_type: String, position: Vector2i)

const CREATE_EMBEDDED := 7101
const CREATE_EXTERNAL := 7102
const REMOVE_UNUSED := 7103
var source_dir := "res://"
var _issues := {}
var _fix_menu := PopupMenu.new()
var _fix_ref := ""
var _gutter := -1
var _bulb: Texture2D
var _muted_lines := Control.new()

const SCRIPT_MENU := 7000
const EDIT_SCRIPT := 7001
const EXTRACT_SCRIPT := 7002
const GO_TO_SCRIPT := 7003
const EMBED_SCRIPT := 7005
const GO_BACK := 7004
var _document := Document.new()
var _marked: Array[int] = []
var _history: Array[Vector2i] = []
var _menu_ref := ""
var _actions := PopupMenu.new()

var completion := Completion.new()
var hints := Completion.new()
var _delay := Timer.new()
var _version := -1
var _position := Vector2i(-1, -1)
var _hint_index := -1

func _ready() -> void:
	code_completion_enabled = true
	line_folding = true
	visibility_changed.connect(_end_literal)
	gutters_draw_fold_gutter = true
	_delay.one_shot = true
	_delay.wait_time = 0.075
	add_child(_delay)
	_delay.timeout.connect(_automatic)
	text_changed.connect(_queue_completion)
	text_changed.connect(_index_scripts)
	text_set.connect(_reset_scripts)
	caret_changed.connect(_highlight_scripts)
	_gutter = get_gutter_count()
	add_gutter()
	set_gutter_type(_gutter, GUTTER_TYPE_ICON)
	set_gutter_width(_gutter, roundi(20 * EditorInterface.get_editor_scale()))
	set_gutter_draw(_gutter, false)
	gutter_clicked.connect(_gutter_action)
	_muted_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_muted_lines)
	_muted_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_muted_lines.draw.connect(_draw_unused)
	_muted_lines.draw.connect(_draw_colors)
	draw.connect(_muted_lines.queue_redraw)
	var icon := Image.new()
	icon.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" width="20" height="20"><path fill="#ffd368" d="M7 14C7 11 4 11 4 7a6 6 0 1 1 12 0c0 4-3 4-3 7Z"/><path stroke="#ffd368" stroke-width="1.6" stroke-linecap="round" d="M7.8 16h4.4M9 18.5h2"/></svg>', EditorInterface.get_editor_scale())
	_bulb = ImageTexture.create_from_image(icon)
	add_child(_fix_menu)
	_fix_menu.id_pressed.connect(func(action): fix_requested.emit(action, _fix_ref))
	get_menu().about_to_popup.connect(_prepare_menu)
	_actions.name = "ScriptActions"
	get_menu().add_child(_actions)
	edit_menu.name = "SourceCommands"
	get_menu().add_child(edit_menu)
	edit_menu.index_pressed.connect(func(i): command_requested.emit(edit_menu.get_item_metadata(i)))
	for type in ["VStack", "HStack", "ZStack", "Padding", "Background"]:
		add_command(type, I18n.text("Wrap in %s") % type)
	for key in SNIPPETS:
		add_command("snippet/" + key, I18n.text("Insert %s") % Completion.snippet_name(key))
	add_command("format", I18n.text("Format Source  Shift+Alt+F"))
	add_command("references", I18n.text("Find References  Shift+F12"))
	add_command("rename", I18n.text("Rename  F2"))
	add_command("state", I18n.text("Extract Literal to @state"))
	add_command("inline", I18n.text("Inline Properties"))
	add_command("block", I18n.text("Expand Properties into a Block"))
	add_command("component", I18n.text("Extract Subtree to .gdui…"))
	add_command("duplicate", I18n.text("Duplicate Subtree"))
	add_command("unwrap", I18n.text("Unwrap Container"))
	add_command("switch", I18n.text("Switch Stack Direction"))
	_actions.id_pressed.connect(_menu_command)
	focus_exited.connect(_dismiss)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(completion.invalidate_files)
	set_process(false)

func _cursor() -> Vector2i:
	return Vector2i(get_caret_column(), get_caret_line())

func _queue_completion() -> void:
	if _literal:
		return
	if has_focus() and get_caret_count() == 1 and not has_selection():
		if get_code_completion_selected_index() >= 0:
			_automatic()
		else:
			_delay.start()

func _automatic() -> void:
	if not has_focus() or get_caret_count() != 1 or has_selection():
		return
	if has_redo():
		_dismiss()
		return
	var left := get_line(get_caret_line()).left(get_caret_column())
	if left.strip_edges().is_empty() or left.ends_with(")") or left.ends_with("]") or left.ends_with("}"):
		_dismiss()
		return
	_request_code_completion(false)

func _request_code_completion(force: bool) -> void:
	_delay.stop()
	if get_caret_count() != 1 or has_selection():
		_dismiss()
		return
	_position = _cursor()
	_version = get_version()
	var suggestions := completion.suggest(text, _position.y, _position.x)
	# A completed value should not immediately reopen the menu and swallow Enter.
	var token := get_line(_position.y).substr(completion.start, _position.x - completion.start)
	if suggestions.is_empty() or (not force and completion.end == _position.x and token == suggestions[0].insert):
		_dismiss()
		return
	var foreground := get_theme_color("font_color")
	var icons := {KIND_SIGNAL: "Signal", KIND_CLASS: "ClassList", KIND_FUNCTION: "MemberMethod",
		KIND_MEMBER: "MemberProperty", KIND_FILE_PATH: "File", KIND_ENUM: "MemberConstant"}
	for entry in suggestions:
		var label := "%s    %s" % [entry.key, entry.type]
		var icon := get_theme_icon(icons.get(entry.kind, "MemberVariable"), "EditorIcons")
		add_code_completion_option(entry.kind, label, entry.insert, foreground, icon, entry)
	_hint_index = -1
	update_code_completion_options(true)
	set_process(true)

# The resolver already filtered by the token, including paths and qualified fields.
func _filter_code_completion_candidates(candidates: Array[Dictionary]) -> Array[Dictionary]:
	return candidates

func _process(_delta: float) -> void:
	var index := get_code_completion_selected_index()
	if index < 0:
		_clear_help()
	elif index != _hint_index:
		_hint_index = index
		var option := get_code_completion_option(index)
		if option.get("default_value") is Dictionary:
			set_code_hint(option.default_value.help)

func _clear_help() -> void:
	set_process(false)
	_hint_index = -1
	set_code_hint("")

func _dismiss() -> void:
	_delay.stop()
	cancel_code_completion()
	_clear_help()

func _confirm_code_completion(_replace: bool) -> void:
	var index := get_code_completion_selected_index()
	if index < 0 or _version != get_version() or _cursor() != _position:
		_dismiss()
		return
	var entry: Dictionary = get_code_completion_option(index).default_value
	_dismiss()
	if entry.has("create_script"):
		new_script_requested.emit(entry.create_script, _position)
		return
	begin_complex_operation()
	if completion.start != completion.end:
		select(_position.y, completion.start, _position.y, completion.end)
	insert_text_at_caret(entry.insert)
	if not "\n" in entry.insert:
		set_caret_column(completion.start + entry.insert.length() - entry.back)
	end_complex_operation()

func _reset_scripts() -> void:
	_history.clear()
	completion.clear_scripts()
	_index_scripts()

func _index_scripts() -> void:
	# Inserting lines moves their background colors, including any prior marks.
	if _marked:
		for i in get_line_count():
			if get_line_background_color(i).a > 0:
				set_line_background_color(i, Color.TRANSPARENT)
		_marked.clear()
	_document.parse(text)
	_update_issues()
	_highlight_scripts()

func _update_issues() -> void:
	if _gutter < 0:
		return
	if _issues:
		for line in get_line_count():
			if get_line_gutter_icon(line, _gutter):
				set_line_gutter_icon(line, _gutter, null)
				set_line_gutter_clickable(line, _gutter, false)
		_issues.clear()
	if not _document.error:
		for id in _document.script_users:
			if _document.scripts.has(id):
				continue
			for ref in _document.script_users[id]:
				_issues[ref.line] = {"id": id, "unused": false, "span": ref}
		for id in _document.unused_scripts():
			_issues[_document.scripts[id].line] = {"id": id, "unused": true}
	set_gutter_draw(_gutter, not _issues.is_empty())
	for line in _issues:
		var icon := get_theme_icon("StatusWarning", "EditorIcons") if _issues[line].unused else _bulb
		set_line_gutter_icon(line, _gutter, icon)
		set_line_gutter_clickable(line, _gutter, true)
	queue_redraw()

func _draw_unused() -> void:
	# TextEdit renders its glyphs after our own draw notification.
	var background := get_theme_stylebox("normal") as StyleBoxFlat
	var muted := Color(background.bg_color if background else get_theme_color("base_color", "Editor"), 0.46)
	for line in _issues:
		if not _issues[line].unused or line >= get_line_count():
			continue
		var y := get_rect_at_line_column(line, 0).position.y
		if y >= 0:
			var x := get_total_gutter_width() + 3
			_muted_lines.draw_rect(Rect2(x, y, maxf(size.x - x - 8, 0), get_line_height()), muted)

func _draw() -> void:
	if not _issues:
		return
	var red := get_theme_color("error_color", "Editor")
	for line in _issues:
		if _issues[line].unused or line < get_first_visible_line() or line > get_last_full_visible_line() + 1 or line >= get_line_count():
			continue
		var ref: Dictionary = _issues[line].span
		for column in range(ref.start, mini(ref.end, get_line(line).length())):
			# In Godot 4.8 this rectangle is for the glyph before the caret.
			var rect := get_rect_at_line_column(line, column + 1)
			if rect.position.x < get_total_gutter_width() or rect.size.x < 0:
				continue
			var p := Vector2(rect.position.x, rect.end.y - 2)
			draw_line(p, p + Vector2(rect.size.x, 0), red, 2.0)

func _get_tooltip(at_position: Vector2) -> String:
	var line := get_line_column_at_pos(Vector2(maxf(at_position.x, get_total_gutter_width() + 8), at_position.y), false).y
	if _issues.has(line):
		var issue: Dictionary = _issues[line]
		if issue.unused:
			return I18n.text("This script is unused and will be omitted from the exported scene.")
		return I18n.text("'%s' is undefined. Click the light bulb or press Ctrl+. to create it.") % issue.id
	var pos := get_line_column_at_pos(at_position, false, false)
	if pos.y >= 0 and pos.x >= 0 and at_position.x > get_total_gutter_width():
		var file := _hover_file(pos)
		if file:
			return file
		return hints.help_at(text, pos.y, pos.x)
	return ""

func _gutter_action(line: int, gutter: int) -> void:
	if gutter == _gutter and _issues.has(line):
		_show_fixes(_issues[line].id, line)

func suggested_filename(id: String) -> String:
	var stem := id.to_snake_case()
	var file := stem + ".gd"
	var suffix := 2
	while FileAccess.file_exists(source_dir.path_join(file)):
		file = "%s_%d.gd" % [stem, suffix]
		suffix += 1
	return file

func _add_fixes(menu: PopupMenu, id: String) -> void:
	if not id.is_valid_identifier() or _document.error:
		return
	if _document.scripts.has(id) and not _document.script_users.has(id):
		menu.add_item(I18n.text("Remove unused @script '%s'") % id, REMOVE_UNUSED)
	elif _document.script_users.has(id) and not _document.scripts.has(id):
		var base := Completion.Compiler.common_script_base(_document.script_users[id])
		if base:
			menu.add_item(I18n.text("Create @script(\"%s\")  ·  %s") % [id, base], CREATE_EMBEDDED)
			menu.add_item(I18n.text("Create External Script %s…") % suggested_filename(id), CREATE_EXTERNAL)

func _show_fixes(id: String, line: int) -> bool:
	_fix_menu.clear()
	_add_fixes(_fix_menu, id)
	if not _fix_menu.item_count:
		return false
	_dismiss()
	_fix_ref = id
	var rect := get_rect_at_line_column(line, 0)
	var offset := Vector2i(get_total_gutter_width() + 6, maxi(rect.end.y, get_line_height()))
	_fix_menu.reset_size()
	_fix_menu.position = Vector2i(get_screen_position()) + offset
	_fix_menu.popup()
	_fix_menu.set_focused_item(0)
	return true

func _reference(pos: Vector2i) -> String:
	for ref in _document.references:
		if ref.line == pos.y and pos.x >= ref.first and pos.x <= ref.last:
			return ref.raw
	return ""

func _definition(pos: Vector2i, whole_block := false) -> String:
	for block in _document.scripts.values():
		if whole_block and pos.y >= block.line and pos.y <= block.last:
			return block.id
		if pos.y == block.line and pos.x >= block.start and pos.x <= block.end:
			return block.id
	return ""

func _highlight_scripts() -> void:
	for row in _marked:
		if row < get_line_count():
			set_line_background_color(row, Color.TRANSPARENT)
	_marked.clear()
	var ref := _reference(_cursor())
	if _document.scripts.has(ref):
		_marked.append(_document.scripts[ref].line)
	else:
		var id := _definition(_cursor())
		if id:
			for span in _document.references:
				if span.raw == id:
					_marked.append(span.line)
	for row in _marked:
		set_line_background_color(row, Color(get_theme_color("accent_color", "Editor"), 0.24))

func _go_to(pos: Vector2i, focus := true) -> void:
	_dismiss()
	deselect()
	unfold_line(clampi(pos.y, 0, get_line_count() - 1))
	set_caret_line(clampi(pos.y, 0, get_line_count() - 1))
	set_caret_column(clampi(pos.x, 0, get_line(get_caret_line()).length()))
	if focus:
		center_viewport_to_caret()
		grab_focus()

func _jump(ref: String, line := get_caret_line()) -> bool:
	if _document.scripts.has(ref):
		var block: Dictionary = _document.scripts[ref]
		_history.append(_cursor())
		_go_to(Vector2i(block.start, block.line))
		return true
	if ref.begins_with('"'):
		edit_script_requested.emit(ref)
		return true
	return _show_fixes(ref, line)

func _back() -> bool:
	if _history.is_empty():
		return false
	_go_to(_history.pop_back())
	return true

func _input(event: InputEvent) -> void:
	if event is InputEventMouse and _edit_mouse(event):
		get_viewport().set_input_as_handled()
		return
	if _literal and event is InputEventKey and event.pressed and has_focus():
		_end_literal()
	if not has_focus() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_F and event.alt_pressed and event.shift_pressed:
		command_requested.emit("format")
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F2:
		command_requested.emit("rename")
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_PERIOD and event.is_command_or_control_pressed():
		var id := _reference(_cursor())
		if not id:
			id = _definition(_cursor(), true)
		if not id and _issues.has(get_caret_line()):
			id = _issues[get_caret_line()].id
		if _show_fixes(id, get_caret_line()):
			get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F12 and event.shift_pressed:
		command_requested.emit("references")
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F12 and _jump(_reference(_cursor())):
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_LEFT and event.alt_pressed and _back():
		get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var pos := get_line_column_at_pos(event.position, false)
		if event.button_index == MOUSE_BUTTON_LEFT and event.is_command_or_control_pressed():
			if _jump(_reference(pos), pos.y):
				accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_menu_ref = _reference(pos)
			if not _menu_ref:
				_menu_ref = _definition(pos, true)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_MENU:
		_menu_ref = _reference(_cursor())
		if not _menu_ref:
			_menu_ref = _definition(_cursor(), true)

func _prepare_menu() -> void:
	var menu := get_menu()
	if menu.get_item_index(EDIT_MENU) == -1:
		menu.add_submenu_item(I18n.text("Edit UI"), edit_menu.name, EDIT_MENU)
	var index := menu.get_item_index(SCRIPT_MENU)
	if index != -1:
		menu.remove_item(index)
	_actions.clear()
	if _document.scripts.has(_menu_ref):
		_actions.add_item(I18n.text("Edit Script"), EDIT_SCRIPT)
		_actions.add_item(I18n.text("Go to Definition"), GO_TO_SCRIPT)
		_actions.add_item(I18n.text("Save as External Script…"), EXTRACT_SCRIPT)
	elif _menu_ref.begins_with('"'):
		_actions.add_item(I18n.text("Open Script"), EDIT_SCRIPT)
		if _menu_ref.ends_with('.gd"'):
			_actions.add_item(I18n.text("Convert to Embedded Script"), EMBED_SCRIPT)
	_add_fixes(_actions, _menu_ref)
	if _history:
		_actions.add_item(I18n.text("Go Back"), GO_BACK)
	if _actions.item_count:
		menu.add_submenu_item(I18n.text("Script"), _actions.name, SCRIPT_MENU)

func _menu_command(id: int) -> void:
	if id == EMBED_SCRIPT:
		command_requested.emit("embed")
		return
	match id:
		CREATE_EMBEDDED, CREATE_EXTERNAL, REMOVE_UNUSED:
			fix_requested.emit(id, _menu_ref)
		EDIT_SCRIPT:
			edit_script_requested.emit(_menu_ref)
		EXTRACT_SCRIPT:
			extract_requested.emit(_menu_ref)
		GO_TO_SCRIPT:
			_jump(_menu_ref)
		GO_BACK:
			_back()

func _can_drop_data(_point: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("type") == "files" and data.get("files", []).size() == 1 and data.files[0].get_extension().to_lower() in ["gd", "cs", "tscn", "gdui", "ttf", "otf", "png", "svg", "jpg", "webp", "tres", "res"]

func _drop_data(point: Vector2, data: Variant) -> void:
	file_dropped.emit(data.files[0], point)

func add_command(action: String, title: String) -> void:
	_commands[action] = title
	edit_menu.add_item(title)
	edit_menu.set_item_metadata(edit_menu.item_count - 1, action)

func _start_number(pos: Vector2i) -> bool:
	if pos.y < 0 or not _document.owners.has(pos.y):
		return false
	for hit in _number.search_all(get_line(pos.y)):
		if hit.get_start() <= pos.x and pos.x <= hit.get_end() and hit.get_string().is_valid_float():
			_start_literal(pos.y, hit.get_start(), hit.get_end(), hit.get_string())
			return true
	return false

func _start_literal(row: int, column: int, end: int, raw: String) -> void:
	_end_literal()
	grab_focus()
	_dismiss()
	remove_secondary_carets()
	deselect()
	_distance = 0
	_literal = {"row": row, "column": column, "end": end, "raw": raw}
	begin_complex_operation()

func _change_literal(value: String) -> void:
	if not _literal:
		return
	var row: int = _literal.row
	var col: int = _literal.column
	if get_line(row).substr(col, _literal.end - col) != value:
		select(row, col, row, _literal.end)
		insert_text_at_caret(value)
		_literal.end = col + value.length()

func _end_literal() -> void:
	if _literal:
		end_complex_operation()
		_literal = {}

func _drag_number(dx: float) -> void:
	_distance += dx
	var raw: String = _literal.raw
	var delta := int(_distance / 4.0)
	if raw.is_valid_int():
		_change_literal(str(raw.to_int() + delta))
	else:
		var value := String.num(raw.to_float() + delta * 0.01, maxi(2, raw.get_slice(".", 1).length()))
		_change_literal(raw if not delta else value + (".0" if "." not in value else ""))

func _edit_mouse(event: InputEventMouse) -> bool:
	if _picker_popup and _picker_popup.visible:
		return false
	if _literal:
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_drag_number(event.relative.x)
			return true
		_end_literal()
		return true
	if not is_visible_in_tree() or not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return false
	if get_viewport().gui_get_hovered_control() != self:
		return false
	for token in _swatches:
		if token.rect.has_point(get_local_mouse_position()):
			_pick_color(token)
			return true
	return event.alt_pressed and _start_number(get_line_column_at_pos(get_local_mouse_position(), false))

func _color_tokens(row: int) -> Array[Dictionary]:
	var tokens: Array[Dictionary] = []
	if not _document.owners.has(row):
		return tokens
	for hit in _colors.search_all(get_line(row)):
		var raw := hit.get_string()
		if raw.begins_with('"#') or raw.begins_with("Color("):
			var value = preload("../language/compiler.gd").new()._value(raw, {"type": TYPE_COLOR})
			if value is Color:
				tokens.append({"row": row, "column": hit.get_start(), "end": hit.get_end(), "value": value, "raw": raw})
	return tokens

func _draw_colors() -> void:
	_swatches.clear()
	for row in range(get_first_visible_line(), mini(get_line_count(), get_last_full_visible_line() + 2)):
		for token in _color_tokens(row):
			var start := get_rect_at_line_column(row, token.column + 1)
			var end := get_rect_at_line_column(row, token.end)
			if start.position.x < get_total_gutter_width() or start.position.y < 0 or end.end.x <= start.position.x:
				continue
			var rect := Rect2(start.position.x, start.end.y - 4, end.end.x - start.position.x, 4)
			_muted_lines.draw_rect(rect, token.value)
			token.rect = rect.grow(2)
			_swatches.append(token)

func _pick_color(token: Dictionary) -> void:
	if not _picker_popup:
		_picker_popup = PopupPanel.new()
		_picker = ColorPicker.new()
		add_child(_picker_popup)
		_picker_popup.add_child(_picker)
		_picker_popup.popup_hide.connect(_end_literal)
		_picker.color_changed.connect(func(color):
			_change_literal(JSON.stringify("#" + color.to_html(color.a < 1))))
	_start_literal(token.row, token.column, token.end, token.raw)
	_picker.color = token.value
	_picker_popup.popup_centered_clamped()

func _hover_file(pos: Vector2i) -> String:
	for hit in _number.search_all(get_line(pos.y)):
		if hit.get_start() <= pos.x and pos.x < hit.get_end() and hit.get_string().begins_with('"res://'):
			var file = JSON.parse_string(hit.get_string())
			if file is String and ResourceLoader.exists(file):
				return file
	return ""

func _make_custom_tooltip(for_text: String) -> Object:
	if not for_text.begins_with("res://") or not ResourceLoader.exists(for_text):
		return null
	var type := EditorInterface.get_resource_filesystem().get_file_type(for_text)
	if not ClassDB.is_parent_class(type, "Texture2D") and for_text.get_extension() not in ["png", "jpg", "webp", "svg", "jpeg"]:
		return null
	return _texture_tip(for_text, load(for_text) as Texture2D)

func _texture_tip(file: String, texture: Texture2D) -> Control:
	if not texture:
		return null
	var tip := VBoxContainer.new()
	var image := TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size = Vector2(192, 128)
	tip.add_child(image)
	var label := Label.new()
	label.text = "%s  %d × %d" % [file, texture.get_width(), texture.get_height()]
	tip.add_child(label)
	return tip
