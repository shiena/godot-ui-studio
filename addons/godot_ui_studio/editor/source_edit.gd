@tool
extends CodeEdit

const Completion = preload("../language/completion.gd")
const Document = preload("../language/document.gd")

signal edit_script_requested(reference: String)
signal extract_requested(id: String)

const SCRIPT_MENU := 7000
const EDIT_SCRIPT := 7001
const EXTRACT_SCRIPT := 7002
const GO_TO_SCRIPT := 7003
const GO_BACK := 7004
var _document := Document.new()
var _marked: Array[int] = []
var _history: Array[Vector2i] = []
var _menu_ref := ""
var _actions := PopupMenu.new()

var completion := Completion.new()
var _delay := Timer.new()
var _version := -1
var _position := Vector2i(-1, -1)
var _hint_index := -1

func _ready() -> void:
	code_completion_enabled = true
	_delay.one_shot = true
	_delay.wait_time = 0.075
	add_child(_delay)
	_delay.timeout.connect(_automatic)
	text_changed.connect(_queue_completion)
	text_changed.connect(_index_scripts)
	text_set.connect(_reset_scripts)
	caret_changed.connect(_highlight_scripts)
	get_menu().about_to_popup.connect(_prepare_menu)
	_actions.name = "ScriptActions"
	get_menu().add_child(_actions)
	_actions.id_pressed.connect(_menu_command)
	focus_exited.connect(_dismiss)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(completion.invalidate_files)
	set_process(false)

func _cursor() -> Vector2i:
	return Vector2i(get_caret_column(), get_caret_line())

func _queue_completion() -> void:
	if has_focus() and get_caret_count() == 1 and not has_selection():
		if get_code_completion_selected_index() >= 0:
			_automatic()
		else:
			_delay.start()

func _automatic() -> void:
	if not has_focus() or get_caret_count() != 1 or has_selection():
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
	begin_complex_operation()
	if completion.start != completion.end:
		select(_position.y, completion.start, _position.y, completion.end)
	insert_text_at_caret(entry.insert)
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
	_highlight_scripts()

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
	set_caret_line(clampi(pos.y, 0, get_line_count() - 1))
	set_caret_column(clampi(pos.x, 0, get_line(get_caret_line()).length()))
	if focus:
		center_viewport_to_caret()
		grab_focus()

func _jump(ref: String) -> bool:
	if _document.scripts.has(ref):
		var block: Dictionary = _document.scripts[ref]
		_history.append(_cursor())
		_go_to(Vector2i(block.start, block.line))
		return true
	if ref.begins_with('"'):
		edit_script_requested.emit(ref)
		return true
	return false

func _back() -> bool:
	if _history.is_empty():
		return false
	_go_to(_history.pop_back())
	return true

func _input(event: InputEvent) -> void:
	if not has_focus() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_F12 and _jump(_reference(_cursor())):
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_LEFT and event.alt_pressed and _back():
		get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var pos := get_line_column_at_pos(event.position, false)
		if event.button_index == MOUSE_BUTTON_LEFT and event.is_command_or_control_pressed():
			if _jump(_reference(pos)):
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
	var index := menu.get_item_index(SCRIPT_MENU)
	if index != -1:
		menu.remove_item(index)
	_actions.clear()
	if _document.scripts.has(_menu_ref):
		_actions.add_item("スクリプトを編集", EDIT_SCRIPT)
		_actions.add_item("定義へ移動", GO_TO_SCRIPT)
		_actions.add_item("外部スクリプトに保存…", EXTRACT_SCRIPT)
	elif _menu_ref.begins_with('"'):
		_actions.add_item("スクリプトを開く", EDIT_SCRIPT)
	if _history:
		_actions.add_item("前の位置に戻る", GO_BACK)
	if _actions.item_count:
		menu.add_submenu_item("スクリプト", _actions.name, SCRIPT_MENU)

func _menu_command(id: int) -> void:
	match id:
		EDIT_SCRIPT:
			edit_script_requested.emit(_menu_ref)
		EXTRACT_SCRIPT:
			extract_requested.emit(_menu_ref)
		GO_TO_SCRIPT:
			_jump(_menu_ref)
		GO_BACK:
			_back()
