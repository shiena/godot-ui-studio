@tool
extends VBoxContainer

const Refactor = preload("refactor.gd")
const Fields = preload("fields.gd")
const ScriptWorkspace = preload("script_workspace.gd")
const SourceEdit = preload("source_edit.gd")
const Compiler = preload("../language/compiler.gd")
const SceneConverter = preload("../language/scene_converter.gd")
const Outline = preload("outline.gd")
const Preview = preload("preview.gd")
const SAMPLE := "res://examples/photo_mode.gdui"
const TEMPLATE := "VStack(spacing: 12):\n    Text(\"Hello, Godot\").font_size(24)\n"
const SIZES := [Vector2i(640, 360), Vector2i(360, 640), Vector2i(1280, 720)]

enum ViewMode { CODE, SPLIT, PREVIEW }

var view_mode := ViewMode.SPLIT
var view_buttons: Array[Button] = []
var hierarchy_pane: VBoxContainer
var preview_pane := VSplitContainer.new()
var properties_pane: VBoxContainer
var references := PopupMenu.new()
var rename_dialog := ConfirmationDialog.new()
var new_name := LineEdit.new()
var _rename_pos := Vector2i.ZERO
var _rename_source := ""
var workspace := ScriptWorkspace.new()
var _component_line := -1
var _component_source := ""
var _component_tab: SourceEdit
var _extract_id := ""
var _external_id := ""
var tabs := TabBar.new()
var crumbs := HBoxContainer.new()
var center: VBoxContainer
var _buffers: Array[Dictionary] = []
var _active := -1
var code := SourceEdit.new()
var outline := Outline.new()
var comparison := Window.new()
var grid := GridContainer.new()
var state_dialog := ConfirmationDialog.new()
var state_text := CodeEdit.new()
var preview_theme: Theme
var locale_menu := PopupMenu.new()
var preview_domain := StringName("gdui_%s" % get_instance_id())
var locale := ""
var tools_menu := MenuButton.new()
var preview := Preview.new()
var play := Button.new()
var datasets := OptionButton.new()
var _dataset := ""
var inspector := VBoxContainer.new()
var status := Label.new()
var _error_pos := Vector2i(-1, -1)
var _error_text := ""
var title := Label.new()
var debounce := Timer.new()
var dialog := EditorFileDialog.new()
var discard := ConfirmationDialog.new()
var path := ""
var baseline := ""
var _crlf := false
var _action := ""
var _converted_source := ""
var _pending: Callable
var _compiler: Compiler
var _compiled := ""
var _nodes := {}
var _items := {}
var _selected := -1
var _syncing := false
var _conflict := false
var _watch_time := 0.0

static func _ui(ja: String, en: String) -> String:
	return ja if TranslationServer.get_tool_locale().begins_with("ja") else en

func _ready() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	_button(toolbar, _ui("新規", "New"), func(): _choose("new"))
	_button(toolbar, _ui("開く", "Open"), func(): _choose("open"))
	_button(toolbar, _ui("保存", "Save"), save_document)
	_button(toolbar, _ui("別名保存", "Save As"), func(): _choose("copy"))
	_button(toolbar, _ui("シーンを書き出す", "Export Scene"), func(): _choose("export"))
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	toolbar.add_child(title)
	title.hide()
	toolbar.add_spacer(false)
	var group := ButtonGroup.new()
	var captions := [_ui("コード", "Code"), _ui("分割", "Split"), _ui("プレビュー", "Preview")]
	for mode in captions.size():
		var button := _button(toolbar, captions[mode], _set_view_mode.bind(mode))
		button.toggle_mode = true
		button.button_group = group
		button.set_pressed_no_signal(mode == view_mode)
		view_buttons.append(button)
	add_child(tabs)
	tabs.tab_close_display_policy = TabBar.CLOSE_BUTTON_SHOW_ALWAYS
	tabs.tab_changed.connect(_switch_tab)
	tabs.tab_close_pressed.connect(func(i):
		_switch_tab(i)
		_guard_switch(_close_tab))

	var split := HSplitContainer.new()
	split.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(split)
	var left := _pane(split, _ui("階層", "Hierarchy"))
	hierarchy_pane = left
	left.custom_minimum_size.x = 185 * EditorInterface.get_editor_scale()
	var structure := HBoxContainer.new()
	left.add_child(structure)
	var add := MenuButton.new()
	add.text = _ui("子を追加", "Add Child")
	structure.add_child(add)
	for type in ["Text", "Button", "VStack", "HStack", "Spacer", "PanelContainer"]:
		add.get_popup().add_item(type)
	add.get_popup().id_pressed.connect(func(id): _add_child_control(add.get_popup().get_item_text(id)))
	_button(structure, _ui("削除", "Delete"), _remove_selected)
	outline.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	outline.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(outline)
	outline.item_selected.connect(_tree_selected)
	outline.move_requested.connect(_move)
	outline.button_clicked.connect(_script_clicked)
	var rest := HSplitContainer.new()
	rest.size_flags_horizontal = SIZE_EXPAND_FILL
	split.add_child(rest)
	references.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(references)
	references.index_pressed.connect(func(i):
		code._history.append(code._cursor())
		code._go_to(references.get_item_metadata(i)))
	center = _pane(rest, _ui("ソース", "Source"))
	center.get_child(0).hide()
	var trail := ScrollContainer.new()
	trail.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	trail.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	trail.add_child(crumbs)
	center.add_child(trail)
	center.size_flags_horizontal = SIZE_EXPAND_FILL
	var right := preview_pane
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	rest.add_child(right)
	var canvas := _pane(right, _ui("プレビュー", "Preview"))
	canvas.size_flags_vertical = SIZE_EXPAND_FILL
	var sizes := OptionButton.new()
	for res: Vector2i in SIZES:
		sizes.add_item("%d × %d" % [res.x, res.y])
	sizes.item_selected.connect(func(index):
		if index < SIZES.size():
			preview.viewport.size = SIZES[index]
			preview.fit()
	)
	preview.viewport.size_changed.connect(func():
		var current := preview.viewport.size
		var index := SIZES.find(current)
		if index == -1:
			if sizes.item_count == SIZES.size():
				sizes.add_item("Custom")
			index = SIZES.size()
			sizes.set_item_text(index, "%d × %d" % [current.x, current.y])
		elif sizes.item_count > SIZES.size():
			sizes.remove_item(SIZES.size())
		sizes.select(index)
	)
	var options := HBoxContainer.new()
	canvas.add_child(options)
	options.add_child(sizes)
	_button(options, _ui("全体", "Fit"), preview.fit)
	datasets.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	datasets.size_flags_horizontal = SIZE_EXPAND_FILL
	datasets.fit_to_longest_item = false
	datasets.clip_text = true
	datasets.custom_minimum_size.x = 85 * EditorInterface.get_editor_scale()
	datasets.item_selected.connect(_choose_dataset)
	options.add_child(datasets)
	play.text = _ui("操作", "Interact")
	play.toggle_mode = true
	play.tooltip_text = _ui("プレビューで入力を試す。終了すると初期状態に戻ります。", "Try the controls. Stop to restore the original state.")
	play.toggled.connect(_set_playing)
	options.add_child(play)
	tools_menu.text = "⋯"
	tools_menu.tooltip_text = _ui("プレビュー設定", "Preview options")
	options.add_child(tools_menu)
	tools_menu.get_popup().add_check_item(_ui("サイズと親までの距離", "Size and parent distances"), 0)
	tools_menu.get_popup().add_item(_ui("画面サイズを比較", "Compare screen sizes"), 1)
	tools_menu.get_popup().add_item(_ui("モックデータを比較", "Compare datasets"), 2)
	comparison.visible = false
	add_child(comparison)
	comparison.close_requested.connect(_close_comparison)
	var comparison_scroll := ScrollContainer.new()
	comparison.add_child(comparison_scroll)
	comparison_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grid.columns = 2
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	comparison_scroll.add_child(grid)
	_setup_locales()
	tools_menu.get_popup().add_item(_ui("PNG を保存…", "Save PNG…"), 8)
	tools_menu.get_popup().add_item(_ui("状態を一時変更…", "Edit preview state…"), 6)
	tools_menu.get_popup().add_item(_ui("状態をリセット", "Reset preview state"), 7)
	add_child(state_dialog)
	state_dialog.title = _ui("プレビューの状態（JSON）", "Preview state (JSON)")
	state_dialog.add_child(state_text)
	state_text.custom_minimum_size = Vector2(360, 220)
	state_dialog.confirmed.connect(_update_state)
	tools_menu.get_popup().add_item(_ui("テーマを試す…", "Try theme…"), 4)
	tools_menu.get_popup().add_item(_ui("元のテーマに戻す", "Reset theme"), 5)
	tools_menu.get_popup().id_pressed.connect(_preview_option)
	canvas.add_child(preview)
	preview.file_dropped.connect(func(file, point):
		if preview._root:
			var hit := preview._pick(preview._root, preview.canvas_point(point))
			var line = preview._controls.find_key(hit) if hit else null
			_drop_resource(file, line if line != null else _selected))
	preview.picked.connect(func(line): _select(line, true))
	var fields := _pane(right, _ui("プロパティ", "Properties"))
	properties_pane = fields
	fields.size_flags_vertical = SIZE_EXPAND_FILL
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	fields.add_child(scroll)
	inspector.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(inspector)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	status.mouse_filter = MOUSE_FILTER_STOP
	status.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_jump_error()
	)

	add_child(rename_dialog)
	rename_dialog.title = _ui("名前を変更", "Rename")
	rename_dialog.add_child(new_name)
	rename_dialog.register_text_enter(new_name)
	rename_dialog.confirmed.connect(_rename)
	add_child(dialog)
	dialog.access = EditorFileDialog.ACCESS_RESOURCES
	dialog.file_selected.connect(_file_selected)
	add_child(discard)
	discard.dialog_text = _ui("現在の未保存の変更を破棄しますか？", "Discard unsaved changes to this document?")
	discard.confirmed.connect(func(): _pending.call())
	debounce.one_shot = true
	debounce.wait_time = 0.18
	add_child(debounce)
	debounce.timeout.connect(_refresh)
	var recovery = EditorInterface.get_editor_settings().get_project_metadata("ui_studio", "draft", [])
	if recovery is Dictionary:
		recovery = [recovery]
	for draft in recovery:
		if draft is Dictionary and draft.has_all(["path", "baseline", "text"]):
			_new_tab(draft.path, draft.baseline)
			code.text = draft.text
			_refresh()
	if _buffers:
		status.text = _ui("未保存の編集を復元しました。", "Restored unsaved edits.")
	elif FileAccess.file_exists(SAMPLE):
		preview.viewport.size = Vector2i(1280, 720)
		_open(SAMPLE)
	else:
		_new_tab("", TEMPLATE)

func _set_view_mode(mode: ViewMode) -> void:
	view_mode = mode
	view_buttons[mode].button_pressed = true
	hierarchy_pane.visible = mode == ViewMode.SPLIT
	center.visible = mode != ViewMode.PREVIEW
	preview_pane.visible = mode != ViewMode.CODE
	properties_pane.visible = mode == ViewMode.SPLIT
	if mode == ViewMode.CODE:
		code.grab_focus()
	elif mode == ViewMode.PREVIEW and code.text != _compiled:
		_refresh()

func _configure_code() -> void:
	code.size_flags_vertical = SIZE_EXPAND_FILL
	code.gutters_draw_line_numbers = true
	code.highlight_current_line = true
	code.indent_use_spaces = true
	code.indent_size = 4
	code.command_requested.connect(_command)
	code.text_changed.connect(_edited)
	code.caret_changed.connect(_caret_changed)
	code.edit_script_requested.connect(_edit_script)
	code.extract_requested.connect(_choose_extraction)
	code.fix_requested.connect(_fix_script)
	code.new_script_requested.connect(_complete_new_script)
	var colors := CodeHighlighter.new()
	var settings := EditorInterface.get_editor_settings()
	var palette := "text_editor/theme/highlighting/"
	colors.symbol_color = settings.get_setting(palette + "symbol_color")
	colors.function_color = settings.get_setting(palette + "function_color")
	colors.member_variable_color = settings.get_setting(palette + "member_variable_color")
	colors.number_color = settings.get_setting(palette + "number_color")
	colors.add_color_region("\"", "\"", settings.get_setting(palette + "string_color"))
	colors.add_color_region("#", "", settings.get_setting(palette + "comment_color"), true)
	for alias in Compiler.ALIASES:
		colors.add_keyword_color(alias, settings.get_setting(palette + "engine_type_color"))
	code.syntax_highlighter = colors
	center.add_child(code)
	code.file_dropped.connect(func(file, point):
		var row := code.get_line_column_at_pos(point).y
		if _compiler:
			_drop_resource(file, _compiler.doc.owners.get(row, _selected)))

func _remember() -> void:
	if _active >= 0:
		_buffers[_active] = {"edit":code, "path":path, "baseline":baseline, "dataset":_dataset, "conflict":_conflict}

func _find_buffer(file: String) -> int:
	_remember()
	for i in _buffers.size():
		if _buffers[i].path == file:
			return i
	return -1

func _new_tab(file: String, source: String) -> void:
	if _active >= 0:
		_remember()
		code.hide()
		code = SourceEdit.new()
	_configure_code()
	_active = _buffers.size()
	_buffers.append({})
	tabs.set_block_signals(true)
	tabs.add_tab(file.get_file())
	tabs.current_tab = _active
	tabs.set_block_signals(false)
	_load_text(file, source)

func _switch_tab(index: int) -> void:
	if index < 0 or index >= _buffers.size() or index == _active:
		return
	_remember()
	code.hide()
	preview.clear_preview()
	_active = index
	tabs.current_tab = index
	var tab := _buffers[index]
	code = tab.edit
	code.show()
	path = tab.path
	baseline = tab.baseline
	_crlf = baseline.contains("\r\n")
	_conflict = tab.conflict
	_dataset = tab.dataset
	play.set_pressed_no_signal(false)
	play.text = _ui("操作", "Interact")
	preview.set_interactive(false)
	_refresh()
	_watch_time = 1

func _close_tab() -> void:
	if _buffers.size() == 1:
		_load_text("", TEMPLATE)
		return
	var index := _active
	_switch_tab(index - 1 if index > 0 else 1)
	tabs.set_block_signals(true)
	tabs.remove_tab(index)
	_buffers[index].edit.queue_free()
	_buffers.remove_at(index)
	_active = tabs.current_tab
	tabs.set_block_signals(false)
	_clear_draft()

func _buffer_text(tab: Dictionary) -> String:
	return tab.edit.text.replace("\n", "\r\n") if tab.baseline.contains("\r\n") else tab.edit.text

func dirty_file(file: String) -> bool:
	var i := _find_buffer(file)
	return i >= 0 and _buffer_text(_buffers[i]) != _buffers[i].baseline

func any_dirty() -> bool:
	_remember()
	return _buffers.any(func(tab): return _buffer_text(tab) != tab.baseline)

func _pane(parent: Control, heading: String) -> VBoxContainer:
	var pane := VBoxContainer.new()
	parent.add_child(pane)
	var label := Label.new()
	label.text = heading
	pane.add_child(label)
	return pane

func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _guard_switch(action: Callable) -> void:
	if is_dirty():
		_pending = action
		discard.popup_centered()
	else:
		action.call()

func _choose(action: String) -> void:
	_action = action
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE if action in ["open", "theme"] else EditorFileDialog.FILE_MODE_SAVE_FILE
	if action == "open":
		dialog.filters = PackedStringArray(["*.gdui,*.tscn ; UI Studio / Godot Scene"])
	elif action == "png":
		dialog.filters = PackedStringArray(["*.png ; PNG"])
	elif action == "theme":
		dialog.filters = PackedStringArray(["*.tres,*.res ; Theme"])
	elif action in ["extract", "external"]:
		dialog.filters = PackedStringArray(["*.gd ; GDScript"])
	elif action == "export":
		dialog.filters = PackedStringArray(["*.tscn ; Godot Scene"])
	else:
		dialog.filters = PackedStringArray(["*.gdui ; UI Studio"])
	dialog.current_dir = path.get_base_dir() if path != "" else "res://"
	dialog.current_file = ""
	if action in ["extract", "external"]:
		var id := _extract_id if action == "extract" else _external_id
		dialog.current_file = code.suggested_filename(id)
	if action == "export":
		var stem := path.get_file().get_basename() if path != "" else "view"
		if FileAccess.file_exists(dialog.current_dir.path_join(stem + ".tscn")):
			stem += "_export"
		dialog.current_file = stem + ".tscn"
	dialog.popup_centered_ratio(0.65)

func _file_selected(file: String) -> void:
	if _action in ["copy", "convert", "new"] and _find_buffer(file) >= 0 and not (_action == "copy" and file == path):
		status.text = _ui("別のタブで開いているファイルです。", "This file is open in another tab.")
		return
	match _action:
		"component":
			_extract_component(file)
		"png":
			if not file.to_lower().ends_with(".png"):
				status.text = _ui("PNG ファイルを指定してください。", "Choose a PNG file.")
				return
			var result := await preview.capture(file)
			status.text = (_ui("保存しました　", "Saved  ") + file) if result == OK else error_string(result)
			if result == OK:
				EditorInterface.get_resource_filesystem().update_file(file)
		"theme":
			var theme_resource := load(file) as Theme
			if theme_resource:
				preview_theme = theme_resource
				_refresh()
			else:
				status.text = _ui("Theme リソースを選択してください。", "Choose a Theme resource.")
		"open":
			_open(file)
		"convert":
			if file.get_extension().to_lower() != "gdui" or _converted_source.is_empty():
				status.text = _ui("変換先には .gdui ファイルを指定してください。", "Choose a .gdui destination.")
				return
			if _write(file, _converted_source):
				_new_tab(file, _converted_source)
				_converted_source = ""
		"new":
			if _write(file, TEMPLATE):
				_new_tab(file, TEMPLATE)
		"copy":
			if file == path:
				save_document()
			elif _write(file, _disk_text()):
				_new_tab(file, _disk_text())
		"extract":
			_extract_script(file)
		"external":
			_create_external(file)
		"export":
			if file.get_extension().to_lower() != "tscn":
				status.text = _ui("書き出し先には .tscn ファイルを指定してください。", "Choose a .tscn destination.")
				return
			var compiler := Compiler.new()
			var packed := compiler.pack(code.text)
			if not packed:
				_diagnostic(compiler)
				return
			var result := ResourceSaver.save(packed, file)
			if result == OK:
				EditorInterface.get_resource_filesystem().scan()
				status.text = _ui("書き出しました　", "Exported  ") + file
				var unused := compiler.doc.unused_scripts()
				if unused:
					status.text += _ui("　未参照のため除外したスクリプト　", "  Skipped unused scripts  ") + ", ".join(unused)
			else:
				status.text = error_string(result)

func open_document(file: String) -> void:
	_open(file)

func _open(file: String) -> void:
	var existing := _find_buffer(file)
	if existing >= 0:
		_switch_tab(existing)
		return
	if file.get_extension().to_lower() == "tscn":
		var converter := SceneConverter.new()
		_converted_source = converter.convert_file(file)
		if _converted_source.is_empty():
			status.text = converter.error
			return
		# Let the open dialog finish closing before reusing it as a save dialog.
		_choose_conversion_target.call_deferred(file)
		return
	var handle := FileAccess.open(file, FileAccess.READ)
	if not handle:
		status.text = _ui("読み込みに失敗しました　", "Could not load file.  ") + error_string(FileAccess.get_open_error())
		return
	_new_tab(file, handle.get_as_text())

func _choose_conversion_target(scene_file: String) -> void:
	_choose("convert")
	dialog.current_path = scene_file.get_basename() + ".gdui"

func _load_text(file: String, source: String) -> void:
	preview.clear_preview()
	path = file
	code.source_dir = file.get_base_dir() if file else "res://"
	_dataset = ""
	play.set_pressed_no_signal(false)
	play.text = _ui("操作", "Interact")
	preview.set_interactive(false)
	_crlf = source.contains("\r\n")
	baseline = source
	_conflict = false
	code.text = source.replace("\r\n", "\n")
	code.clear_undo_history()
	_selected = -1
	_refresh()
	_clear_draft()

func preserve_changes() -> void:
	_remember()
	for i in _buffers.size():
		var tab := _buffers[i]
		var value := _buffer_text(tab)
		if value == tab.baseline or not tab.path:
			continue
		if FileAccess.file_exists(tab.path) and FileAccess.get_file_as_string(tab.path) == tab.baseline and _write(tab.path, value):
			tab.baseline = value
			if i == _active:
				baseline = value
			tabs.set_tab_title(i, tab.path.get_file())
	_clear_draft()
	_caption()

func _clear_draft() -> void:
	_remember()
	var pending := []
	for tab in _buffers:
		if _buffer_text(tab) != tab.baseline:
			pending.append({"path":tab.path, "baseline":tab.baseline, "text":tab.edit.text})
	EditorInterface.get_editor_settings().set_project_metadata("ui_studio", "draft", pending)

func _disk_text() -> String:
	return code.text.replace("\n", "\r\n") if _crlf else code.text

func is_dirty() -> bool:
	return _disk_text() != baseline

func save_document() -> void:
	if path == "":
		_choose("copy")
		return
	if not FileAccess.file_exists(path) or FileAccess.get_file_as_string(path) != baseline:
		_conflict = true
		_caption()
		status.text = _ui("外部で変更されました。別名保存するか、開き直してください。", "The file changed on disk. Save a copy or reopen it.")
		return
	var source := _disk_text()
	if _write(path, source):
		baseline = source
		_clear_draft()
		_refresh()

func _write(file: String, source: String) -> bool:
	var temporary := file + ".%d.tmp" % Time.get_ticks_usec()
	var handle := FileAccess.open(temporary, FileAccess.WRITE)
	if not handle:
		status.text = error_string(FileAccess.get_open_error())
		return false
	var written := handle.store_string(source)
	handle.close()
	var result := DirAccess.rename_absolute(temporary, file) if written else ERR_FILE_CANT_WRITE
	if result != OK:
		DirAccess.remove_absolute(temporary)
		status.text = error_string(result)
		return false
	EditorInterface.get_resource_filesystem().scan()
	return true

func _process(delta: float) -> void:
	_watch_time += delta
	if _watch_time < 1:
		return
	_watch_time = 0
	workspace.poll(self)
	if not is_visible_in_tree() or path == "":
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file:
		var content := file.get_as_text()
		if content == baseline:
			_conflict = false
		elif not is_dirty():
			var row := code.get_caret_line()
			_load_text(path, content)
			code.set_caret_line(mini(row, code.get_line_count() - 1))
		else:
			_conflict = true
	else:
		_conflict = true
	_caption()

func _caption() -> void:
	title.text = path.get_file() if path != "" else _ui("無題", "Untitled")
	title.tooltip_text = path
	if is_dirty():
		title.text += " *"
	if _conflict:
		title.text += _ui("（外部で変更済み）", " (changed on disk)")
	if _active >= 0:
		tabs.set_tab_title(_active, title.text)
		tabs.set_tab_tooltip(_active, path)

func _jump_error() -> void:
	if _error_pos.y >= 0 and status.text.begins_with(_error_text):
		if view_mode == ViewMode.PREVIEW:
			_set_view_mode(ViewMode.SPLIT)
		code._go_to(_error_pos)

func _clear_error() -> void:
	_error_pos = Vector2i(-1, -1)
	status.tooltip_text = ""
	status.mouse_default_cursor_shape = CURSOR_ARROW
	status.remove_theme_color_override("font_color")

func _edited() -> void:
	_clear_error()
	_caption()
	if code._literal:
		if debounce.is_stopped() or debounce.time_left > 0.05:
			debounce.start(0.05)
	else:
		debounce.start(0.18)

func _set_playing(enabled: bool) -> void:
	play.text = _ui("停止", "Stop") if enabled else _ui("操作", "Interact")
	preview.set_interactive(enabled)
	if not enabled:
		_refresh()

func _choose_dataset(index: int) -> void:
	_dataset = datasets.get_item_text(index) if index > 0 else ""
	_refresh()

func _refresh() -> void:
	_clear_error()
	debounce.stop()
	_caption()
	var compiler := Compiler.new()
	compiler.preview_name = _dataset
	var root := compiler.build(code.text)
	_compiled = code.text
	_compiler = compiler
	_syncing = true
	outline.clear()
	_items.clear()
	_breadcrumbs(null)
	_nodes.clear()
	_clear_fields()
	_syncing = false
	if not root:
		preview.select(-1)
		_diagnostic(compiler)
		if preview._root:
			status.text += _ui("（プレビューは直前の表示です）", " (showing the last valid preview)")
		return
	datasets.clear()
	datasets.add_item(_ui("既定", "Default"))
	datasets.visible = not compiler.preview_names.is_empty()
	for label in compiler.preview_names:
		datasets.add_item(label)
	var active := compiler.preview_names.find(_dataset)
	if active == -1:
		_dataset = ""
	datasets.select(active + 1)
	_style_preview(root)
	preview.display(root, compiler.controls)
	_branch(compiler.doc.root, null)
	_selected = -1
	var owner: int = compiler.doc.owners.get(code.get_caret_line(), -1)
	_select(owner if _items.has(owner) else compiler.doc.root.line, false)
	status.text = _ui("%d 個の要素", "%d nodes") % _nodes.size()
	var unused := compiler.doc.unused_scripts()
	if unused:
		status.text += _ui("　未使用のスクリプト　", "  Unused scripts  ") + ", ".join(unused)

func _diagnostic(compiler: Compiler) -> void:
	var doc := compiler.doc
	var row := clampi(doc.error_line, 0, code.get_line_count() - 1)
	var col := doc.error_column
	if col == 0:
		col = code.get_first_non_whitespace_column(row)
	_error_pos = Vector2i(col, row)
	_error_text = _ui("%d 行 %d 列　%s", "Line %d, column %d   %s") % [row + 1, col + 1, doc.error]
	status.text = _error_text
	status.add_theme_color_override("font_color", get_theme_color("error_color", "Editor"))
	status.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	status.tooltip_text = _ui("クリックしてエラー箇所へ移動", "Click to jump to this error")

func _branch(node: Dictionary, parent: TreeItem) -> void:
	var item := outline.create_item(parent)
	var caption: String = node.type
	if node.props.has("text"):
		caption += "  " + node.props.text.raw
	item.set_text(0, caption)
	item.set_tooltip_text(0, caption)
	item.set_metadata(0, node.line)
	if node.props.has("script"):
		item.add_button(0, get_theme_icon("Script", "EditorIcons"), 0, false, _ui("スクリプトを編集　", "Edit script  ") + node.props.script.raw)
	_items[node.line] = item
	_nodes[node.line] = node
	for child in node.children:
		_branch(child, item)

func _script_clicked(item: TreeItem, _column: int, _id: int, mouse: int) -> void:
	if mouse == MOUSE_BUTTON_LEFT and code.text == _compiled:
		_edit_script(_nodes[item.get_metadata(0)].props.script.raw)

func _edit_script(ref: String) -> void:
	if ref.begins_with('"'):
		var file = JSON.parse_string(ref)
		if file is String and file.begins_with("res://") and ResourceLoader.exists(file, "Script"):
			var script := load(file) as Script
			if script:
				ScriptWorkspace.open_script(script)
				return
		status.text = _ui("スクリプトを開けません　", "Cannot open script  ") + ref
		return
	if not path.begins_with("res://"):
		status.text = _ui("先にプロジェクト内に .gdui を保存してください。", "Save the .gdui file in the project first.")
		return
	var doc := Compiler.Document.new()
	doc.parse(code.text)
	if doc.scripts.has(ref):
		var error := workspace.edit(path, doc.scripts[ref])
		if error:
			status.text = error

func _choose_extraction(id: String) -> void:
	_extract_id = id
	_choose("extract")

func _new_script_path(file: String) -> bool:
	if not file.begins_with("res://") or file.simplify_path() != file or file.get_extension() != "gd" or FileAccess.file_exists(file):
		status.text = _ui("プロジェクト内で未使用の .gd ファイル名を指定してください。", "Choose a new .gd path in the project.")
		return false
	return true

func _extract_script(file: String) -> void:
	if not _new_script_path(file):
		return
	var doc := Compiler.Document.new()
	doc.parse(code.text)
	var block: Dictionary = doc.scripts.get(_extract_id, {})
	if doc.error or not block or not block.indent:
		status.text = _ui("定義を確認してください　", "Check the definition of  ") + _extract_id
		return
	if not _write(file, block.source):
		return
	var lines := code.text.split("\n")
	for ref in doc.references:
		if ref.raw == _extract_id:
			lines[ref.line] = lines[ref.line].left(ref.start) + JSON.stringify(file) + lines[ref.line].substr(ref.end)
	for i in range(block.last, block.line - 1, -1):
		lines.remove_at(i)
	var last := code.get_line_count() - 1
	_replace(0, 0, last, code.get_line(last).length(), "\n".join(lines))
	_refresh()

func _fix_script(action: int, id: String) -> void:
	# Recheck the live source in case a save or reload happened while the menu was open.
	var doc := Compiler.Document.new()
	doc.parse(code.text)
	if doc.error or not id.is_valid_identifier():
		return
	if action == SourceEdit.REMOVE_UNUSED:
		if id not in doc.unused_scripts():
			return
		var block: Dictionary = doc.scripts[id]
		if block.last + 1 < code.get_line_count():
			_replace(block.line, 0, block.last + 1, 0, "")
		else:
			_replace(block.line - 1, code.get_line(block.line - 1).length(), block.last, code.get_line(block.last).length(), "")
		_refresh()
		return
	if doc.scripts.has(id) or not doc.script_users.has(id):
		return
	var base := Compiler.common_script_base(doc.script_users[id])
	if not base:
		return
	if action == SourceEdit.CREATE_EMBEDDED:
		_append_script(id, base)
	elif action == SourceEdit.CREATE_EXTERNAL:
		_external_id = id
		_choose("external")

func _create_external(file: String) -> void:
	if not _new_script_path(file):
		return
	var doc := Compiler.Document.new()
	doc.parse(code.text)
	var refs: Array = doc.script_users.get(_external_id, [])
	var base := Compiler.common_script_base(refs)
	if doc.error or doc.scripts.has(_external_id) or not base:
		status.text = _ui("参照が変わりました。作成をやり直してください。", "The references changed. Try again.")
		return
	if not _write(file, "extends %s\n" % base):
		return
	var path_literal := JSON.stringify(file)
	code.begin_complex_operation()
	for ref in refs:
		_replace(ref.line, ref.start, ref.line, ref.end, path_literal)
	code.end_complex_operation()
	_refresh()
	_edit_script(path_literal)

func _unused_name(type: String, doc: Compiler.Document) -> String:
	var stem := type + "Script"
	var id := stem
	var suffix := 2
	while doc.scripts.has(id) or doc.script_users.has(id):
		id = stem + str(suffix)
		suffix += 1
	return id

func _complete_new_script(type: String, pos: Vector2i) -> void:
	var base: String = Compiler.ALIASES.get(type, type)
	var lines := code.text.split("\n")
	var line := lines[pos.y]
	var close := "" if line.substr(pos.x).strip_edges().begins_with(")") else ")"
	# Complete the call before parsing so later declarations reserve their names.
	lines[pos.y] = line.left(pos.x) + "Temporary" + close + line.substr(pos.x)
	var doc := Compiler.Document.new()
	doc.parse("\n".join(lines))
	if doc.error:
		status.text = _ui("ほかの構文エラーを修正してからスクリプトを作成してください。", "Fix other syntax errors before creating a script.")
		return
	var id := _unused_name(type, doc)
	_append_script(id, base, pos, id + close)

func _create_script(line: int) -> void:
	if code.text != _compiled or not _nodes.has(line):
		return
	var node: Dictionary = _nodes[line]
	var base: String = Compiler.ALIASES.get(node.type, node.type)
	var id := _unused_name(node.type, _compiler.doc)
	_append_script(id, base, Vector2i(node.header_end, line), ".script(" + id + ")")

func _append_script(id: String, base: String, position_in_source := Vector2i.ZERO, insertion := "") -> void:
	var last := code.get_line_count() - 1
	var end := code.get_line(last).length()
	var gap := "\n" if end == 0 else "\n\n"
	var pos := code._cursor()
	code.begin_complex_operation()
	_replace(last, end, last, end, gap + '@script("%s"):\n    extends %s\n' % [id, base])
	if insertion:
		var point := position_in_source
		_replace(point.y, point.x, point.y, point.x, insertion)
		pos = point + Vector2i(insertion.length(), 0)
	code.end_complex_operation()
	code._go_to(pos, false)
	_refresh()
	_edit_script(id)

func _caret_changed() -> void:
	if not _syncing and _compiler and _compiled == code.text:
		_select(_compiler.doc.owners.get(code.get_caret_line(), -1), false)

func _tree_selected() -> void:
	if not _syncing and outline.get_selected():
		_select(outline.get_selected().get_metadata(0), true)

func _select(line: int, jump: bool) -> void:
	if _compiled != code.text or not _items.has(line):
		return
	_syncing = true
	_items[line].select(0)
	outline.scroll_to_item(_items[line])
	preview.select(line)
	if jump:
		code.unfold_line(line)
		code.set_caret_line(line)
		code.set_caret_column(_nodes[line].indent.length())
		code.center_viewport_to_caret()
	if _selected != line:
		_selected = line
		_breadcrumbs(_items[line])
		_fields(line)
	_syncing = false

func _clear_fields() -> void:
	for child in inspector.get_children():
		inspector.remove_child(child)
		child.queue_free()

func _fields(line: int) -> void:
	_clear_fields()
	var node: Dictionary = _nodes[line]
	if node.props.has("script"):
		_button(inspector, _ui("スクリプトを編集", "Edit Script"), _edit_script.bind(node.props.script.raw))
	elif ClassDB.is_parent_class(Compiler.ALIASES.get(node.type, node.type), "Node"):
		_button(inspector, _ui("スクリプトを埋め込む", "Embed Script"), _create_script.bind(line))
	var info := code.hints.describe_line(code.text, line)
	for key: String in node.props:
		var span: Dictionary = node.props[key]
		var heading := HBoxContainer.new()
		inspector.add_child(heading)
		var label := Label.new()
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.text = key
		label.add_theme_color_override("font_color", get_theme_color("accent_color", "Editor"))
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		heading.add_child(label)
		if node.type not in ["ForEach", "If"] and key != "scene":
			_button(heading, "↶", _reset_property.bind(line, key)).tooltip_text = _ui("指定を削除して既定値に戻す", "Remove the override and restore the default")
		var commit := func(value): _patch_property(line, key, value)
		var prop: Dictionary = info.get("props", {}).get(key, {})
		var field := Fields.make(span.raw, prop, commit)
		field.tooltip_text = span.raw
		inspector.add_child(field)
		if key == "script" or info.get("signals", {}).has(key):
			var menu := MenuButton.new()
			menu.text = _ui("スクリプトを選択", "Choose Script") if key == "script" else _ui("接続メソッドを選択", "Choose Handler")
			var choices := code.hints.suggest(code.text, span.line, span.start)
			for choice in choices:
				if not choice.has("create_script"):
					menu.get_popup().add_item(choice.key)
					menu.get_popup().set_item_metadata(menu.get_popup().item_count - 1, choice.insert)
			menu.get_popup().index_pressed.connect(func(i): commit.call(menu.get_popup().get_item_metadata(i)))
			inspector.add_child(menu)
	var row := HBoxContainer.new()
	inspector.add_child(row)
	var key_input := LineEdit.new()
	key_input.placeholder_text = _ui("プロパティ名", "Property")
	key_input.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(key_input)
	var value_input := LineEdit.new()
	value_input.placeholder_text = _ui("値", "Value")
	value_input.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(value_input)
	_button(row, "+", func(): _patch_property(line, key_input.text, value_input.text))
	value_input.text_submitted.connect(func(value): _patch_property(line, key_input.text, value))

func _patch_property(line: int, key: String, value: String) -> void:
	if code.text != _compiled or not _nodes.has(line) or value.strip_edges() == "":
		return
	var node: Dictionary = _nodes[line]
	if not node.props.has(key) and not key.is_valid_identifier():
		return
	var row := line
	var first: int = node.header_end
	var last := first
	var replacement := ".%s(%s)" % [key, value]
	if node.props.has(key):
		var span: Dictionary = node.props[key]
		row = span.line
		first = span.start
		last = span.end
		replacement = value
	var lines := code.text.split("\n")
	lines[row] = lines[row].left(first) + replacement + lines[row].substr(last)
	var validator := Compiler.new()
	var trial := validator.build("\n".join(lines))
	if not trial:
		_diagnostic(validator)
		return
	trial.free()
	_replace(row, first, row, last, replacement)
	_refresh()
	_select(line, false)

func _replace(from_row: int, from_col: int, to_row: int, to_col: int, replacement: String) -> void:
	code.remove_secondary_carets()
	code.begin_complex_operation()
	code.select(from_row, from_col, to_row, to_col)
	code.insert_text_at_caret(replacement)
	code.end_complex_operation()

func _last_line(node: Dictionary) -> int:
	var last: int = node.line
	for prop in node.props.values():
		last = maxi(last, prop.line)
	for child in node.children:
		last = maxi(last, _last_line(child))
	return last

func _add_child_control(type: String) -> void:
	if code.text != _compiled or not _nodes.has(_selected):
		return
	var node: Dictionary = _nodes[_selected]
	var indent: String = node.body_indent
	if indent == "":
		indent = node.indent + ("\t" if "\t" in node.indent else " ".repeat(code.indent_size))
	var last := _last_line(node)
	var entry := type
	if type in ["Text", "Button"]:
		entry += "(\"%s\")" % type
	var step := "\t" if "\t" in indent else " ".repeat(code.indent_size)
	entry = entry.replace("    ", step).replace("\n", "\n" + indent)
	var lines := code.text.split("\n")
	if not node.block:
		lines[node.line] = lines[node.line].insert(node.header_end, ":")
	lines[last] += "\n" + indent + entry
	if _apply_source("\n".join(lines), "", last + 1):
		_select(last + 1, true)

func _remove_selected() -> void:
	if code.text != _compiled or not _nodes.has(_selected) or _selected == _compiler.doc.root.line:
		return
	var last := _last_line(_nodes[_selected])
	if last + 1 < code.get_line_count():
		_replace(_selected, 0, last + 1, 0, "")
	else:
		_replace(_selected - 1, code.get_line(_selected - 1).length(), last, code.get_line(last).length(), "")
	_refresh()

func _move(source: int, target: int, after: bool) -> void:
	if code.text != _compiled or not _nodes.has(source) or not _nodes.has(target):
		return
	var lines := code.text.split("\n")
	var end := _last_line(_nodes[source]) + 1
	var dest := _last_line(_nodes[target]) + 1 if after else target
	if dest >= source and dest <= end:
		return
	var start := mini(source, dest)
	var finish := maxi(end, dest)
	var moved := lines.slice(source, end)
	var replacement := PackedStringArray()
	if dest < source:
		replacement.append_array(moved)
		replacement.append_array(lines.slice(dest, source))
	else:
		replacement.append_array(lines.slice(end, dest))
		replacement.append_array(moved)
	_replace(start, 0, finish - 1, lines[finish - 1].length(), "\n".join(replacement))
	_refresh()
	_select(dest if dest < source else dest - moved.size(), true)

func _reset_property(line: int, key: String) -> void:
	if code.text != _compiled or not _nodes.has(line):
		return
	var span: Dictionary = _nodes[line].props[key]
	var row: int = span.line
	var first: int = span.first
	var last: int = span.last
	var text := code.get_line(row)
	if span.form == ",)":
		if text.substr(last).begins_with(","):
			last += 1
			while last < text.length() and text[last] in [" ", "\t"]:
				last += 1
		elif text.left(first).strip_edges().ends_with(","):
			first = text.rfind(",", first)
	var lines := code.text.split("\n")
	lines[row] = text.left(first) + text.substr(last)
	var validator := Compiler.new()
	var root := validator.build("\n".join(lines))
	if not root:
		_diagnostic(validator)
		return
	root.free()
	_replace(row, first, row, last, "")
	_refresh()
	_select(line, false)

func _drop_resource(file: String, line: int) -> void:
	if code.text != _compiled or not _nodes.has(line) or not file.begins_with("res://"):
		return
	var literal := JSON.stringify(file)
	if file.get_extension().to_lower() in ["gdui", "tscn"]:
		if file == path:
			status.text = _ui("同じファイルは子シーンにできません。", "A file cannot reference itself as a child.")
			return
		_select(line, false)
		_add_child_control("Scene(" + literal + ")")
		return
	var value := load(file)
	if value is Texture2D:
		if _nodes[line].type in ["TextureRect", "Image"]:
			_patch_property(line, "texture", literal)
		else:
			_select(line, false)
			_add_child_control("Image().texture(" + literal + ")")
	elif value is Theme or value is Font or value is Script:
		_patch_property(line, "theme" if value is Theme else ("font" if value is Font else "script"), literal)
	else:
		status.text = _ui("このリソースの種類には対応していません。", "Unsupported resource type.")

func _command(action: String) -> void:
	var change := Refactor.new(code.text)
	if action.begins_with("snippet/"):
		if _compiled != code.text:
			_refresh()
		_add_child_control(SourceEdit.SNIPPETS[action.get_slice("/", 1)])
		return
	if action == "references":
		references.clear()
		var hits := change.occurrences(code._cursor())
		if not hits:
			status.text = _ui("名前にカーソルを合わせてください。", "Place the caret on a name.")
			return
		hits.sort_custom(func(a, b): return a.start < b.start if a.row == b.row else a.row < b.row)
		for hit in hits:
			references.add_item("%d　%s" % [hit.row + 1, change.lines[hit.row].strip_edges().left(75)])
			references.set_item_metadata(references.item_count - 1, Vector2i(hit.start, hit.row))
		references.popup_centered_clamped()
		return
	if action == "embed":
		_embed_external(change, code._menu_ref)
		return
	if action == "format":
		var formatted := change.formatted()
		_apply_source(formatted, change.error, code.get_caret_line())
		return
	if action == "rename":
		_rename_pos = code._cursor()
		_rename_source = code.text
		var hits := change.occurrences(_rename_pos)
		if not hits:
			status.text = _ui("状態名、埋め込みスクリプト名、または明示したノード名を選んでください。", "Select a state key, embedded script name or explicit node name.")
			return
		var token := hits[0]
		new_name.text = change.lines[token.row].substr(token.start, token.end - token.start)
		rename_dialog.popup_centered(Vector2i(340, 100))
		new_name.grab_focus()
		new_name.select_all()
		return
	var first := code.get_selection_from_line() if code.has_selection() else code.get_caret_line()
	var last := code.get_selection_to_line() if code.has_selection() else first
	if code.has_selection() and code.get_selection_to_column() == 0:
		last -= 1
	first = change.doc.owners.get(first, first)
	if action == "state":
		var source := change.extract_state(code._cursor())
		_apply_source(source, change.error, first)
		return
	if action in ["inline", "block"]:
		var source := change.properties(first, action == "inline")
		_apply_source(source, change.error, first)
		return
	if action == "component":
		if not change.nodes.has(first) or change.parents[first] < 0:
			status.text = _ui("切り出す子ノードを選択してください。", "Select a child node to extract.")
			return
		_component_line = first
		_component_source = code.text
		_component_tab = code
		_choose("component")
		return
	if action == "duplicate":
		var copy := change.duplicate_node(first)
		if copy:
			_apply_source(copy, "", change.nodes[first].last + 1)
		else:
			status.text = change.error
		return
	var result := change.container(first, last, action)
	_apply_source(result, change.error, first)

func _apply_source(result: String, error: String, row: int) -> bool:
	if error or not result:
		status.text = error
		return false
	if result == code.text:
		return true
	var validator := Compiler.new()
	var root := validator.build(result)
	if not root:
		status.text = _ui("変更できません　", "Could not apply change.  ") + validator.doc.error
		return false
	root.free()
	var last := code.get_line_count() - 1
	_replace(0, 0, last, code.get_line(last).length(), result)
	code._go_to(Vector2i(0, row))
	_refresh()
	return true

func _rename() -> void:
	if _rename_source != code.text:
		status.text = _ui("ソースが変更されました。もう一度操作してください。", "The source changed. Try again.")
		return
	var change := Refactor.new(code.text)
	var result := change.rename(_rename_pos, new_name.text)
	_apply_source(result, change.error, _rename_pos.y)

func _preview_option(id: int) -> void:
	if id == 0:
		preview.guides = not preview.guides
		tools_menu.get_popup().set_item_checked(0, preview.guides)
		preview.queue_redraw()
	elif id in [1, 2]:
		_compare(id == 2)
	elif id in [6, 7]:
		var state := _state()
		if not state:
			status.text = _ui("@state のある UI を選択してください。", "Choose a document with @state.")
		elif id == 7:
			state.reset()
		else:
			var data := {}
			for key in state.initial:
				data[key] = state.get_value(key)
			state_text.text = JSON.stringify(data, "    ", false, true)
			state_dialog.popup_centered()
	elif id == 8:
		_choose("png")
		dialog.current_file = (path.get_file().get_basename() if path else "preview") + ".png"
	elif id == 4:
		_choose("theme")
	elif id == 5:
		preview_theme = null
		_refresh()

func _close_comparison() -> void:
	comparison.hide()
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()

func _compare(by_data: bool) -> void:
	_close_comparison()
	_refresh()
	if not _nodes:
		return
	var labels := [""] + Array(_compiler.preview_names)
	comparison.title = _ui("モックデータを比較", "Compare datasets") if by_data else _ui("画面サイズを比較", "Compare screen sizes")
	for i in range(labels.size() if by_data else SIZES.size()):
		var compiler := Compiler.new()
		compiler.preview_name = labels[i] if by_data else _dataset
		var root := compiler.build(code.text)
		if not root:
			_close_comparison()
			_diagnostic(compiler)
			return
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		grid.add_child(cell)
		var label := Label.new()
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.text = (labels[i] if i else _ui("既定", "Default")) if by_data else "%d × %d" % [SIZES[i].x, SIZES[i].y]
		cell.add_child(label)
		var view := Preview.new()
		cell.add_child(view)
		view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		view.custom_minimum_size = Vector2(280, 210)
		view.viewport.size = preview.viewport.size if by_data else SIZES[i]
		_style_preview(root)
		view.display(root, compiler.controls)
		view.picked.connect(func(line): view.select(line))
	comparison.popup_centered_clamped(Vector2i(960, 640), 0.85)

func _breadcrumbs(item: TreeItem) -> void:
	for child in crumbs.get_children():
		crumbs.remove_child(child)
		child.queue_free()
	while item:
		var line: int = item.get_metadata(0)
		var node: Dictionary = _nodes[line]
		var title_text: String = node.props.name.raw.trim_prefix('"').trim_suffix('"') if node.props.has("name") else node.type
		var link := _button(crumbs, title_text + ("  ›" if crumbs.get_child_count() else ""), _select.bind(line, true))
		link.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		link.flat = true
		crumbs.move_child(link, 0)
		item = item.get_parent()
	if crumbs.get_child_count():
		_scroll_trail.call_deferred()

func _scroll_trail() -> void:
	if crumbs.get_child_count():
		crumbs.get_parent().ensure_control_visible(crumbs.get_child(-1))

func _setup_locales() -> void:
	var domain := TranslationServer.get_or_add_domain(preview_domain)
	var locales := ["en", "ja"]
	for file in ProjectSettings.get_setting("internationalization/locale/translations", []):
		if not ResourceLoader.exists(file):
			continue
		var translation := load(file) as Translation
		if translation:
			domain.add_translation(translation)
			if translation.locale not in locales:
				locales.append(translation.locale)
	locale_menu.add_radio_check_item(_ui("既定", "Default"))
	for language in locales:
		locale_menu.add_radio_check_item(language)
	locale_menu.set_item_checked(0, true)
	locale_menu.index_pressed.connect(func(i):
		for index in locale_menu.item_count:
			locale_menu.set_item_checked(index, i == index)
		locale = locale_menu.get_item_text(i) if i else ""
		domain.set_locale_override(locale)
		_refresh())
	tools_menu.get_popup().add_submenu_node_item(_ui("言語", "Language"), locale_menu, 3)

func _style_preview(root: Control) -> void:
	if preview_theme:
		root.theme = preview_theme
	if locale:
		root.set_translation_domain(preview_domain)
		root.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS

func _exit_tree() -> void:
	if TranslationServer.has_domain(preview_domain):
		TranslationServer.remove_domain(preview_domain)

func _state() -> Compiler.UIState:
	if not preview._root or _compiled != code.text or not _nodes:
		return null
	return preview._root.get_node_or_null("UIState") as Compiler.UIState

func _update_state() -> void:
	var state := _state()
	if not state:
		return
	var values = Compiler.data_literal(state_text.text.strip_edges())
	if not values is Dictionary or values.size() != state.initial.size():
		status.text = _ui("元と同じキーを持つ JSON オブジェクトを入力してください。", "Enter a JSON object with the original keys.")
		return
	for key in state.initial:
		if not state.accepts(typeof(state.initial[key]), values.get(key)):
			status.text = _ui("値の型を確認してください　", "Check the value type for  ") + key
			return
	for key in values:
		state.set_value(key, values[key])
	status.text = _ui("プレビューだけに変更を反映しました。", "Applied to the preview only.")

func _extract_component(file: String) -> void:
	if code != _component_tab or code.text != _component_source or not file.begins_with("res://") or not file.ends_with(".gdui") or FileAccess.file_exists(file) or _find_buffer(file) >= 0:
		status.text = _ui("新しい .gdui ファイルを指定してください。", "Choose a new .gdui file.")
		return
	var change := Refactor.new(code.text)
	var original_tab := code
	var first := _component_line
	var source := change.component(first)
	if not source:
		status.text = change.error
		return
	var node: Dictionary = change.nodes[first]
	var result := change.splice(first, node.last, PackedStringArray([node.indent + "Scene(" + JSON.stringify(file) + ")"]))
	if not _write(file, source):
		return
	status.text = _ui("切り出したファイルをインポートしています。", "Importing the extracted scene…")
	for attempt in 100:
		await get_tree().create_timer(0.1).timeout
		if not is_inside_tree():
			return
		if code != original_tab or code.text != "\n".join(change.lines):
			break
		if ResourceLoader.exists(file, "PackedScene"):
			if _apply_source(result, "", first):
				return
			break
	status.text = _ui("ファイルを作成しましたが、参照は置換できませんでした　", "Created the file but could not replace its references.  ") + file

func _embed_external(change: Refactor, raw: String) -> void:
	var file = JSON.parse_string(raw)
	if change.error or not file is String or not file.begins_with("res://") or not file.ends_with(".gd") or not FileAccess.file_exists(file):
		status.text = _ui("プロジェクト内の .gd ファイルを選択してください。", "Choose a .gd file in the project.")
		return
	var body := FileAccess.get_file_as_string(file)
	var named := RegEx.new()
	named.compile("(?m)^\\s*class_name\\b")
	if named.search(body):
		status.text = _ui("class_name のあるスクリプトは外部ファイルとして利用してください。", "Keep scripts with class_name in external files.")
		return
	var id := ""
	for ref in change.doc.references:
		if ref.raw == raw:
			if not id:
				id = _unused_name(ref.node_type, change.doc)
			var line := change.lines[ref.line]
			change.lines[ref.line] = line.left(ref.start) + id + line.substr(ref.end)
	if id:
		var source := "\n".join(change.lines) + '\n\n@script("%s"):\n' % id + Compiler.Document.indent_script(body) + "\n"
		_apply_source(source, "", code.get_caret_line())
