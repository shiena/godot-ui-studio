@tool
extends CodeEdit

const Completion = preload("../language/completion.gd")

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
