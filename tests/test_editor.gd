@tool
extends EditorPlugin

const Studio = preload("res://addons/godot_ui_studio/editor/studio.gd")
var failures := 0

func _enter_tree() -> void:
	run.call_deferred()
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_verify_project_paths, CONNECT_ONE_SHOT)

func _verify_project_paths() -> void:
	var resolver := Studio.SourceEdit.Completion.new()
	var options := matches(resolver, 'Button("Go").script("res://examples/|")')
	var compatible := ["res://examples/count_button.gd", "res://examples/overlook3d/overlook.gd"]
	check(options.size() == compatible.size() and options.has_all(compatible), "Offer compatible project scripts only")
	var scenes := matches(resolver, 'VStack:\n    Scene("res://examples/|")')
	check(scenes.has_all(["res://examples/inventory.gdui", "res://examples/panel.tscn"]), "Index project scenes")
	check(scenes.has_all(["res://examples/overlook3d/Overlook3D.tscn", "res://examples/overlook3d/overlook.gdui"]), "Index the nested 3D example")
	if not failures:
		print("PASS: project path completion")

func run() -> void:
	var studio := Studio.new()
	add_child(studio)
	verify_editor_language(studio)
	check(studio.path == Studio.SAMPLE and studio.preview.viewport.size == Vector2i(1280, 720) and studio.preview._root != null, "Open the photo mode demo on startup")
	var packed := Studio.Compiler.new().pack("""Label:
    script: "res://tests/meter.gd"
    amount: 12
    labels: ["ATK"]
    stats: {"atk": 12}
    changed: display
""")
	check(packed != null and packed.get_state().get_connection_count() == 1, "Pack custom signals in the editor")
	if packed:
		var instance := packed.instantiate()
		check(instance.get("amount") == 12 and instance.get("labels").size() == 1 and instance.get("stats").get("atk") == 12, "Pack exported values in the editor")
		instance.free()
	studio.open_document("res://examples/inventory.gdui")
	check(studio.datasets.item_count == 4, "List named preview variants")
	studio._choose_dataset(2)
	check(studio.preview._root.get_node("UIState").get_value("hp") == 15 and not studio.is_dirty(), "Switch mock data without editing source")
	var unchanged := studio._disk_text()
	studio.play.button_pressed = true
	var slider: HSlider = studio.preview._root.find_children("*", "HSlider", true, false)[0]
	slider.value = 42
	check(studio.preview._root.get_node("UIState").get_value("hp") == 42, "Exercise input in the preview")
	studio.play.button_pressed = false
	check(studio._disk_text() == unchanged and studio.preview._root.get_node("UIState").get_value("hp") == 15, "Stop restores the preview without writing back")
	var converter := Studio.SceneConverter.new()
	check(converter.convert_file("res://examples/panel.tscn") != "", "Convert stored layout properties in editor: " + converter.error)
	var source := "VStack(spacing: 8):\r\n    Text(\"前 # \").font_size(20)  # keep\r\n    Button(\"後\")\r\n"
	var tmp := "user://ui_studio_editor_%d.gdui" % Time.get_ticks_usec()
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	file.store_string(source)
	file.close()
	studio.open_document(tmp)
	studio._patch_property(1, "font_size", "28")
	check(studio._disk_text() == source.replace("(20)", "(28)"), "Inspector only replaces the literal")
	studio.code.undo()
	check(studio._disk_text() == source, "Undo restores exact text and line endings")
	studio._refresh()
	studio._patch_property(2, "script", '"res://examples/count_button.gd"')
	check(studio.code.get_line(2).ends_with('.script("res://examples/count_button.gd")'), "Attach script to a child from the inspector")
	check(studio._compiler.controls[2].get_script() == null, "Keep scripts out of the editor preview")
	studio.code.undo()
	check(studio._disk_text() == source, "Undo child script attachment")
	studio._refresh()
	studio._select(1, true)
	studio._add_child_control("Text")
	check(studio.code.get_line(1).contains(":  # keep") and studio.code.get_line(2).strip_edges() == "Text(\"Text\")", "Insert child while preserving inline comment")
	studio._remove_selected()
	check(studio.code.get_line(2).contains("Button"), "Remove selected subtree")
	studio.code.undo()
	studio.code.undo()
	check(studio._disk_text() == source, "Undo both structural edits")
	studio._refresh()
	studio._move(2, 1, false)
	check(studio.code.get_line(1).contains("Button") and studio.code.get_line(2).contains("# keep"), "Reorder siblings")
	studio._patch_property(2, "font_size", "invalid")
	check(studio.code.get_line(2).contains("(20)"), "Invalid inspector edits preserve source")
	studio.save_document()
	check(FileAccess.get_file_as_string(tmp) == studio._disk_text(), "Save to disk")
	file = FileAccess.open(tmp, FileAccess.WRITE)
	file.store_string(source)
	file.close()
	studio._process(2.0)
	check(studio._disk_text() == source, "External reload when clean")
	studio._patch_property(1, "font_size", "30")
	file = FileAccess.open(tmp, FileAccess.WRITE)
	file.store_string(source + "# external\r\n")
	file.close()
	studio.save_document()
	check(studio.is_dirty() and FileAccess.get_file_as_string(tmp).ends_with("# external\r\n"), "Preserve both sides of a conflict")
	DirAccess.remove_absolute(tmp)
	verify_folds(studio)
	verify_diagnostics(studio)
	verify_hover(studio)
	verify_zoom(studio)
	verify_typed_fields(studio)
	verify_drops(studio)
	verify_containers(studio)
	verify_rename(studio)
	verify_format(studio)
	verify_tabs(studio)
	verify_guides(studio)
	verify_compare(studio)
	verify_references(studio)
	verify_snippets(studio)
	verify_breadcrumbs(studio)
	verify_locales(studio)
	verify_theme_override(studio)
	verify_temporary_state(studio)
	verify_png(studio)
	verify_duplicate(studio)
	verify_component(studio)
	verify_embed_file(studio)
	verify_state_extraction(studio)
	verify_syntax(studio)
	verify_scrub(studio)
	verify_swatch(studio)
	verify_hover_resource(studio)
	verify_snippet_completion(studio)
	verify_asset_fields(studio)
	verify_display_modes(studio)
	verify_photo_mode(studio)
	verify_completion(studio)
	verify_scripts(studio)
	verify_script_fixes(studio)
	if failures == 0:
		print("PASS: script navigation, native completion, synchronization, extraction and quick fixes")
	studio.free()
	if failures == 0:
		print("PASS: inspector, undo, reorder, CRLF, save, reload and conflict detection")

func verify_editor_language(studio: Studio) -> void:
	var locale := TranslationServer.get_tool_locale()
	check(studio.view_buttons[0].text == localized("Code", "コード"), "Translate the view selector")
	check(studio.play.text == localized("Interact", "操作"), "Translate the preview toolbar")
	check(studio.code._commands["VStack"] == localized("Wrap in VStack", "VStack で囲む"), "Translate the source menu")
	check(studio.code._commands["snippet/Card"] == localized("Insert Card", "挿入　カード"), "Keep snippet IDs stable")
	check(localized("Wheel to zoom", "ホイールで拡大縮小") in studio.preview.tooltip_text, "Translate preview hints")
	var compiler := Studio.Compiler.new()
	compiler.build("Button:\n    bogus: true")
	check(compiler.doc.error == localized("Unknown property 'bogus' on Button.", "プロパティ「bogus」は Button にありません。"), "Format compiler errors")
	compiler.build("Label:\n    text:")
	check(compiler.doc.error == localized("Incomplete value for 'text'.", "「text」の値が不完全です。"), "Translate parser errors")
	var converter := Studio.SceneConverter.new()
	converter.convert_scene(PackedScene.new())
	check(converter.error == localized("Empty and inherited scenes cannot be converted.", "空のシーンと継承シーンは変換できません。"), "Translate conversion errors")
	var catalog := load(Studio.I18n.DIRECTORY + "ja.po") as Translation
	var keys := FileAccess.get_file_as_string("res://tests/messages.json")
	var messages: Array = JSON.parse_string(keys)
	check(catalog.get_message_count() == messages.size(), "Match the catalog and the template")
	var specifiers := RegEx.create_from_string("%[a-z%]")
	var tokens := func(value): return specifiers.search_all(value).map(func(hit): return hit.get_string())
	for key: String in messages:
		var translated := String(catalog.get_message(key))
		check(not translated.is_empty(), "Missing translation for " + key)
		check(tokens.call(key) == tokens.call(translated), "Preserve placeholders in " + key)
		check(Studio.I18n.text(key) == localized(key, translated), "Resolve editor message " + key)
	check(Studio.I18n.text("Untranslated") == "Untranslated", "Fall back to English")
	if not failures:
		print("PASS: editor locale ", locale, " (", messages.size(), " messages)")

func localized(english: String, japanese: String) -> String:
	return japanese if TranslationServer.get_tool_locale().begins_with("ja") else english

func verify_script_fixes(studio: Studio) -> void:
	var code := studio.code
	var editor := EditorInterface.get_script_editor()
	var source := """VStack:
    Button("First").script(MyShared) # original
    HStack:
        CheckButton:
            script: MyShared
"""
	var file := "res://examples/quick_fixes.gdui"
	var handle := FileAccess.open(file, FileAccess.WRITE)
	handle.store_string(source)
	handle.close()
	studio._load_text(file, source)
	check(code._issues.size() == 2 and code.get_line_gutter_icon(1, code._gutter) == code._bulb, "Mark both unresolved script references")
	check(Studio.Compiler.common_script_base(code._document.script_users.MyShared) == "Button", "Infer shared base")
	var doc := Studio.Compiler.Document.new()
	doc.parse("VStack:\n    Text.script(Common)\n    Button.script(Common)\n")
	check(Studio.Compiler.common_script_base(doc.script_users.Common) == "Control", "Find shared native base across aliases")
	code._menu_ref = "MyShared"
	code._prepare_menu()
	check(code._actions.get_item_index(code.CREATE_EXTERNAL) != -1 and code._actions.get_item_index(code.CREATE_EMBEDDED) != -1, "Right-click to create either kind of script")
	code._go_to(Vector2i(31, 1))
	check(code._jump("MyShared") and code._fix_menu.item_count == 2, "Propose fixes instead of jumping to a missing definition")
	code._fix_menu.hide()
	code._fix_menu.id_pressed.emit(code.CREATE_EMBEDDED)
	check(code.text.count('@script("MyShared"):') == 1 and code.text.contains("    extends Button") and not studio._compiler.doc.error, "One embedded declaration for both users")
	check(editor.get_current_script() and editor.get_current_script().resource_path.ends_with("/MyShared.gd"), "Open newly created embedded script")
	if editor.get_current_script():
		editor.close_file(editor.get_current_script().resource_path)
	code.undo()
	check(studio._disk_text() == source, "Undo definition without deleting references")
	var external := "res://examples/my_shared.gd"
	check(code.suggested_filename("CountButton") == "count_button_2.gd", "Avoid existing script names")
	check(code.suggested_filename("MyShared") == "my_shared.gd", "Suggest a snake_case path")
	studio._external_id = "MyShared"
	studio._create_external(external)
	check(studio._disk_text() == source.replace("MyShared", JSON.stringify(external)), "Replace only the requested references")
	check(FileAccess.get_file_as_string(external) == "extends Button\n" and not studio._compiler.doc.error, "Create compatible external GDScript")
	if editor.get_current_script():
		check(editor.get_current_script().resource_path == external, "Open the new external file")
		editor.close_file(external)
	code.undo()
	check(studio._disk_text() == source and FileAccess.file_exists(external), "Undo external references as one change and retain the file")
	DirAccess.remove_absolute(external)
	for call in ["Text().script() # keep", "Text().script( # keep"]:
		var empty: String = call + '\n@script("TextScript"):\n    extends Label\n'
		studio._load_text(file, empty)
		code.set_caret_column(call.find("script(") + 7)
		code.request_code_completion(true)
		var create := -1
		var choices := code.get_code_completion_options()
		for i in choices.size():
			if choices[i].default_value.has("create_script"):
				create = i
		check(create >= 0, "Offer creation inside a blank call")
		if create >= 0:
			code.set_code_completion_selected_index(create)
			code.confirm_code_completion(false)
			check(code.text.begins_with("Text().script(TextScript2) # keep") and code.text.contains('@script("TextScript2"):\n    extends Label'), "Create a unique definition with a native base")
			if editor.get_current_script():
				editor.close_file(editor.get_current_script().resource_path)
			code.undo()
			check(code.text == empty, "Undo empty-argument completion and definition together")
	var unused := 'Label.script(Used)\n@script("Draft"):\n    extends Button\n    func unfinished(\n@script("Used"):\n    extends Label\n'
	studio._load_text(file, unused)
	check(code._issues.size() == 1 and code._issues[1].unused and studio.status.text.contains("Draft"), "Warn for an unused broken draft")
	check(code._get_tooltip(Vector2(4, code.get_line_height() * 1.5)).contains(localized("is unused", "参照されていません")), "Explain the unused marker on hover")
	var export_path := "user://quick_fixes_%d.tscn" % Time.get_ticks_usec()
	studio._action = "export"
	studio._file_selected(export_path)
	check(studio.status.text.contains("Draft") and not FileAccess.get_file_as_string(export_path).contains("Draft"), "Report unused definitions omitted on export")
	DirAccess.remove_absolute(export_path)
	code._gutter_action(1, code._gutter)
	check(code._fix_menu.item_count == 1 and code._fix_menu.get_item_id(0) == code.REMOVE_UNUSED, "Offer removal only for unused definitions")
	code._fix_menu.hide()
	code._fix_menu.id_pressed.emit(code.REMOVE_UNUSED)
	check(code.text == 'Label.script(Used)\n@script("Used"):\n    extends Label\n', "Remove only the unused declaration")
	code.undo()
	check(code.text == unused, "Undo unused script removal")
	studio._fix_script(code.REMOVE_UNUSED, "Used")
	check(code.text == unused, "Never remove a used definition from a stale menu")
	DirAccess.remove_absolute(file)

func verify_scripts(studio: Studio) -> void:
	var code := studio.code
	var resolver := code.completion
	var source := FileAccess.get_file_as_string("res://examples/embedded.gdui").replace("\r\n", "\n")
	var options := matches(resolver, 'Button().script(|)\n@script("A"):\n    extends Label\n@script("B"):\n    extends Button')
	check(options.has("B") and not options.has("A"), "Complete compatible embedded scripts")
	check("count" in matches(resolver, source.replace('("Count").script(CountButton)', '("Count").script(CountButton).cou|')), "Complete embedded exports")
	check(matches(resolver, source.replace("count += 1", "Button().di|")).is_empty(), "No DSL suggestions inside scripts")
	var file := "res://examples/script_edit_test.gdui"
	var handle := FileAccess.open(file, FileAccess.WRITE)
	handle.store_string(source)
	handle.close()
	studio._load_text(file, source)
	var pos := Vector2i(code.get_line(1).find("CountButton") + 2, 1)
	code._go_to(pos)
	code._highlight_scripts()
	check(code._marked == [6] and code.get_line_background_color(6).a > 0, "Highlight the declaration")
	check(code._jump(code._reference(pos)) and code.get_caret_line() == 6, "Go to definition")
	code._highlight_scripts()
	check(code._marked == [1, 3], "Highlight all shared references")
	check(code._back() and code._cursor() == pos, "Restore original line and column")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.ctrl_pressed = true
	click.pressed = true
	code.size = Vector2(740, 540)
	code.set_line_as_first_visible(0)
	# The headless editor has no rendered glyph rectangles during project import.
	for x in range(0, int(code.size.x), 2):
		click.position = Vector2(x, code.get_line_height() * 1.5)
		if code.get_line_column_at_pos(click.position, false) == pos:
			break
	check(code.get_line_column_at_pos(click.position, false) == pos, "Locate the script reference in the editor")
	code._gui_input(click)
	check(code.get_caret_line() == 6 and code._back(), "Ctrl-click the script reference")
	click.button_index = MOUSE_BUTTON_RIGHT
	click.ctrl_pressed = false
	code._gui_input(click)
	check(code._menu_ref == "CountButton", "Open context menu on the correct script")
	code._prepare_menu()
	code._prepare_menu()
	check(code._actions.item_count == 3, "Show script actions once on each context menu")
	code._go_to(Vector2i.ZERO)
	code._highlight_scripts()
	check(code._marked.is_empty(), "Clear highlights outside scripts")
	studio.outline.button_clicked.emit(studio._items[1], 0, 0, MOUSE_BUTTON_LEFT)
	var editor := EditorInterface.get_script_editor()
	var current := editor.get_current_script()
	check(editor.is_visible_in_tree(), "Show the script editor when opening an embedded script")
	check(current != null and current.resource_path.begins_with(Studio.ScriptWorkspace.CACHE), "Edit embedded script in Godot")
	if current and current.resource_path.begins_with(Studio.ScriptWorkspace.CACHE):
		var buffer: CodeEdit = editor.get_current_editor().get_base_editor()
		check(buffer.get_line(0) == "extends Button", "Open unindented GDScript")
		buffer.set_caret_line(buffer.get_line_count() - 1)
		buffer.insert_text_at_caret("func example():\n\tself.disa")
		buffer.request_code_completion(true)
		var names := buffer.get_code_completion_options().map(func(option): return option.display_text)
		check("disabled" in names, "Native Button completion in Godot's script editor")
		buffer.cancel_code_completion()
		buffer.undo()
		buffer.set_caret_line(0)
		buffer.set_caret_column(0)
		buffer.insert_text_at_caret("# saved from the script editor\n")
		editor.save_all_scripts()
		studio.workspace.sync(studio, current.resource_path)
		check(code.text.contains("    # saved from the script editor\n    extends Button") and code.text == FileAccess.get_file_as_string(file), "Sync a saved script back to its document")
		editor.close_file(current.resource_path)
		var saved := code.text
		var mirror := FileAccess.open(current.resource_path, FileAccess.WRITE)
		mirror.store_string("# second save\n" + current.source_code)
		mirror.close()
		code.text = saved.replace('Button("Add")', 'Button("Other")')
		studio.workspace.poll(studio)
		check(code.text.contains("Other") and code.text.contains("# second save") and studio.is_dirty(), "Merge into a dirty UI without losing unrelated edits")
		check(FileAccess.get_file_as_string(file) == saved, "Keep unrelated edits unsaved")
		studio.save_document()
		var merged := code.text
		mirror = FileAccess.open(current.resource_path, FileAccess.WRITE)
		mirror.store_string("# third save\n" + current.source_code)
		mirror.close()
		code.text = merged.replace("# second save", "# changed in UI")
		studio.workspace.poll(studio)
		check(code.text.contains("# changed in UI") and FileAccess.get_file_as_string(file) == merged and studio.status.text.contains(localized("Could not merge changes automatically", "自動統合できません")), "Preserve both versions when the same block changed")
		studio._load_text(file, merged)
		studio.workspace.poll(studio)
		check(code.text.contains("# third save"), "Resume sync once the original block is restored")
	var gd := "res://examples/extracted_count.gd"
	studio._extract_id = "CountButton"
	studio._extract_script(gd)
	check(FileAccess.get_file_as_string(gd).contains("extends Button") and code.text.count(JSON.stringify(gd)) == 2 and not code.text.contains("CountButton"), "Extract shared script once")
	code.undo()
	check(code.text.contains('@script("CountButton")'), "Undo extraction in one step")
	studio._load_text(file, FileAccess.get_file_as_string(file))
	studio._create_script(0)
	check(code.text.begins_with("VStack(spacing: 8).script(VStackScript):") and code.text.contains('@script("VStackScript"):\n    extends VBoxContainer'), "Create a script on an alias")
	if editor.get_current_script():
		editor.close_file(editor.get_current_script().resource_path)
	code.undo()
	check(not code.text.contains("VStackScript"), "Undo create in one step")
	studio._load_text(file, 'Button().script("res://examples/count_button.gd")')
	check(code._jump(code._reference(Vector2i(19, 0))), "Navigate an external script")
	if editor.get_current_script():
		check(editor.get_current_script().resource_path == "res://examples/count_button.gd", "Open the original external script")
		editor.close_file(editor.get_current_script().resource_path)
	else:
		check(false, "Missing external script editor")
	DirAccess.remove_absolute(gd)
	DirAccess.remove_absolute(file)

func verify_completion(studio: Studio) -> void:
	var code := studio.code
	var resolver := code.completion
	check("Button" in matches(resolver, "But|"), "Node name")
	check("VStack" in matches(resolver, "VS|"), "Alias")
	check("StudioTestMeter" in matches(resolver, "StudioT|"), "Named script class")
	var names := matches(resolver, 'VStack:\n    Button("Start").|')
	check(names.has_all(["disabled", "pressed", "font_size", "font_color", "font"]), "Members immediately after dot")
	check(names.disabled.type == "bool" and names.pressed.type == "signal", "Prefer actual members to conflicting style names")
	check(names.font_size.type == "int" and names.font_size.help.contains(localized("pixels", "ピクセル")), "Completion type and docs")
	check("font_size" in matches(resolver, 'Text("# .").ont_si|'), "Substring filtering ignores punctuation inside strings")
	check("font_size" in matches(resolver, 'Text("Hello")\n    .font_s|'), "Continuation modifier")
	check("disabled" in matches(resolver, 'Button("Hello", disa|)'), "Named arguments")
	check("disabled" in matches(resolver, 'Button:\n    disa|'), "Unfinished property")
	check("disabled" not in matches(resolver, 'Button:\n    Label:\n        disa|'), "Infer from indentation")
	check("disabled" in matches(resolver, "Button.di|"), "Bare node modifier")
	check("font_size" in matches(resolver, "Label.fontSi|"), "Filter by camel case")
	check(names.focus_mode.type == "FocusMode", "Resolve native enum types")
	check("center" in matches(resolver, "Label:\n    horizontal_alignment: ce|"), "Enum values")
	check("center" in matches(resolver, 'Text("X").horizontalAlignment(|)'), "Camel-case modifier")
	check("true" in matches(resolver, 'Button("X").disabled(t|)'), "Boolean values")
	check(matches(resolver, 'Text("a.fo|")').is_empty() and matches(resolver, 'Text("ok") # .fo|').is_empty(), "Ignore comments and ordinary strings")
	check("hp" in matches(resolver, "@state:\n    hp: 2\nText(bind(|))"), "Declared state")
	check("count" in matches(resolver, '@state:\n    items: []\nVStack:\n    ForEach(items, item):\n        Text(item.|)\n@preview("Example"):\n    items: [{"count": 1}]'), "Fields defined only in mock data")
	check("name" in matches(resolver, 'VStack:\n    ForEach(items, row):\n        Text(row.na|)\n@preview("Example"):\n    items: mock("res://examples/items.json")'), "Custom row names with external mocks")
	check("amount" in matches(resolver, 'Label:\n    am|\n    script: "res://tests/meter.gd"'), "Export on a later line")
	check("changed" in matches(resolver, 'StudioTestMeter().cha|'), "Custom signal")
	check("count_up" in matches(resolver, 'CenterContainer:\n    script: "res://examples/main_menu.gd"\n    Button().pressed(co|)'), "Root script method")
	check("display" in matches(resolver, 'StudioTestMeter:\n    changed: di|'), "Typed custom signal handler")
	check("display" in matches(resolver, 'Label.script("res://tests/meter.gd").changed("di|")'), "Quoted handler on the attached script")
	check(matches(resolver, 'StudioTestMeter().density(Fu|)').get("Full size", {}).get("insert") == '"Full size"', "Quote exported enum strings")
	check(matches(resolver, 'StudioTestMeter().density("Fu|")').get("Full size", {}).get("insert") == 'Full size', "Preserve existing enum quotes")
	check("display" not in matches(resolver, 'StudioTestMeter:\n    Button().pressed(di|)'), "Reject handlers with incompatible arity")
	check("hide" in matches(resolver, 'VStack:\n    Text("One").name("Status")\n    Button:\n        pressed: {"target":"Status","method":"hi|"}'), "Explicit signal target")
	check("set_text" in matches(resolver, 'VStack:\n    Label:\n    Button:\n        pressed: {"method":"set_t|","target":"Label","bind":["OK"]}'), "Target and binds after method")
	check("hide" in matches(resolver, 'LineEdit:\n    text_changed: {"unbind":1,"method":"hi|"}'), "Unbind before handler completion")
	resolver._files = {"res://mock/theme.tres": "Theme", "res://mock/icon.png": "CompressedTexture2D", "res://mock/ui.gd": "GDScript", "res://mock/panel.tscn": "PackedScene"}
	check(matches(resolver, 'Button().icon("res://mo|")').keys() == ["res://mock/icon.png"], "Filter by resource type")
	check(matches(resolver, 'VStack:\n    Scene("res://|")').keys() == ["res://mock/panel.tscn"], "Scene paths")
	check(matches(resolver, 'Control:\n    script: |').keys() == ["res://mock/ui.gd"], "Script paths")
	code.text = 'Button("Go").font_si'
	code.set_caret_column(code.text.length())
	code.request_code_completion(true)
	var choices := code.get_code_completion_options()
	check(not choices.is_empty(), "Show native candidates")
	if choices:
		code.confirm_code_completion(false)
		check(code.text == 'Button("Go").font_size()' and code.get_caret_column() == code.text.length() - 1, "Complete a modifier and put the caret inside")
		code.undo()
		check(code.text == 'Button("Go").font_si', "Completion is one undo operation")
	code.text = "Button().disa"
	code.set_caret_column(code.text.length())
	code._request_code_completion(false)
	code.confirm_code_completion(false)
	check(code.text == "Button().disabled()", "Complete the boolean property")
	code._request_code_completion(false)
	check(code.get_code_completion_options().size() == 2, "Offer both boolean values")
	code.set_code_completion_selected_index(1)
	code.confirm_code_completion(false)
	check(code.text == "Button().disabled(true)", "Accept the selected value")
	code._request_code_completion(false)
	check(code.get_code_completion_selected_index() == -1, "Do not reopen after accepting a value")
	code.text = "Label:\n    horizontal_alignment: ce"
	code.set_caret_line(1)
	code.set_caret_column(code.get_line(1).length())
	code.request_code_completion(true)
	code.confirm_code_completion(false)
	check(code.get_line(1) == "    horizontal_alignment: center", "Complete enum value")
	code.text = 'Button("X").font_si(28) # keep'
	code.set_caret_column(code.text.find("(28)"))
	code.request_code_completion(true)
	code.confirm_code_completion(false)
	check(code.text == 'Button("X").font_size(28) # keep' and code.get_caret_column() == code.text.find("28"), "Keep existing arguments and trailing comments")
	resolver.invalidate_files()

func matches(resolver, marked: String) -> Dictionary:
	var left := marked.get_slice("|", 0)
	var choices: Array = resolver.suggest(marked.replace("|", ""), left.count("\n"), left.split("\n")[-1].length())
	var result := {}
	for item in choices:
		result[item.key] = item
	return result

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func verify_folds(studio: Studio) -> void:
	studio._load_text("", 'VStack:\n    Text("A")\n@script("Draft"):\n    extends Label\n@preview("Test"):\n    score: 4\n')
	var code := studio.code
	for row in [0, 2, 4]:
		code.fold_line(row)
		check(code.is_line_folded(row), "Fold UI and directive blocks")
		code._go_to(Vector2i(4, row + 1))
		check(not code.is_line_folded(row), "Reveal folded target")

func verify_diagnostics(studio: Studio) -> void:
	studio._load_text("", "VStack:\n    Text().nonsense(4)")
	studio.code.fold_line(0)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	studio.status.gui_input.emit(click)
	check(studio.code._cursor() == Vector2i(4, 1) and not studio.code.is_line_folded(0), "Click error to reveal source")
	studio._load_text("", "Label:")
	check(studio._error_pos.y == -1, "Clear stale diagnostics")

func verify_hover(studio: Studio) -> void:
	var hints := studio.code.hints
	var info := hints.help_at("Button().disabled(true)", 0, 12)
	check("bool" in info and localized("Disable", "無効") in info and "false" in info, "Explain property type, default and use")
	check(localized("Theme default", "テーマの既定値") in hints.help_at("Text().font_size(24)", 0, 9), "Include the native theme fallback on hover")
	check(not hints.help_at('Text("disabled")', 0, 9), "No hover on ordinary strings")

func verify_zoom(studio: Studio) -> void:
	var view := studio.preview
	view.viewport.size = Vector2i(640, 360)
	view.size = Vector2(640, 360)
	var p := Vector2(173, 90)
	var anchor := view.canvas_point(p)
	view._zoom_at(p, 2)
	check(view.canvas_point(p).is_equal_approx(anchor), "Zoom keeps pointer anchor")
	view.pan += Vector2(10, 10)
	check(view.canvas_point(p + Vector2(10, 10)).is_equal_approx(anchor), "Pan and picking agree")
	view.fit()
	var down := InputEventMouseButton.new()
	down.position = view.canvas_rect().end
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	view._navigate(down)
	var move := InputEventMouseMotion.new()
	move.position = Vector2(320, 240)
	view._navigate(move)
	check(view.viewport.size == Vector2i(320, 240), "Resize viewport from handle")
	down.pressed = false
	view._navigate(down)
	view.viewport.size = Vector2i(640, 360)
	view.fit()

func verify_typed_fields(studio: Studio) -> void:
	studio._load_text("", 'Button("Ok", disabled: true).custom_minimum_size(Vector2(1, 2)).font_color("#ffaa00") # note')
	check(studio.inspector.find_children("*", "CheckBox", true, false).size() == 1, "Boolean inspector")
	check(studio.inspector.find_children("*", "SpinBox", true, false).size() == 2, "Vector inspector")
	check(studio.inspector.find_children("*", "ColorPickerButton", true, false).size() == 1, "Color inspector")
	studio._reset_property(0, "disabled")
	studio._reset_property(0, "font_color")
	check(studio.code.text == 'Button("Ok").custom_minimum_size(Vector2(1, 2)) # note', "Reset named arguments and modifiers")

func verify_drops(studio: Studio) -> void:
	studio._load_text("", "VStack:\n    Button()")
	studio._drop_resource("res://examples/count_button.gd", 1)
	check(studio.code.text.ends_with('.script("res://examples/count_button.gd")'), "Attach script on drop")
	studio._drop_resource("res://examples/panel.tscn", 0)
	check(studio.code.text.ends_with('Scene("res://examples/panel.tscn")'), "Insert dropped scene")
	studio.code.undo()
	check(not "Scene(" in studio.code.text, "Undo dropped child")

func verify_containers(studio: Studio) -> void:
	var source := 'VStack:\n    Button("First") # keep\n    Button("Second")\n    Text("Third")'
	studio._load_text("", source)
	studio.code.select(1, 0, 3, 0)
	studio._command("HStack")
	check(studio.code.text.contains('    HStack:\n        Button("First") # keep') and studio.code.get_line(4) == '    Text("Third")', "Wrap just the selection")
	studio._command("switch")
	check(studio.code.get_line(1) == "    VStack:", "Switch orientation")
	studio._command("unwrap")
	check(studio.code.text == source, "Remove grouping without losing siblings")

func verify_rename(studio: Studio) -> void:
	var src := '@state:\n    score: 2\nVStack:\n    Text(bind(score)).name("Score") # score\n    Button().pressed({"target":"Score","method":"hide"})\n@preview("Low"):\n    score: 1'
	studio._load_text("", src)
	var ref := Studio.Refactor.new(src)
	var next := ref.rename(Vector2i(6, 1), "points")
	check(next.count("points") == 3 and "# score" in next, "Rename state, binding and preview only")
	var renamed := Studio.Refactor.new(next).rename(Vector2i(31, 3), "Value")
	check(renamed.count('"Value"') == 2, "Rename scoped node and signal target")
	var with_binds := src.replace('"method":"hide"', '"method":"hide","bind":[{"target":"Score"}]')
	var scoped := Studio.Refactor.new(with_binds).rename(Vector2i(31, 3), "Value")
	check(scoped.count('"Value"') == 2 and scoped.count('"Score"') == 1, "Preserve unrelated target data in binds")
	var script := 'Button.script(MyAction)\n@script("MyAction"):\n    extends Button\n    # MyAction'
	check(Studio.Refactor.new(script).rename(Vector2i(16, 0), "Tap").count("Tap") == 2, "Rename script references only")

func verify_format(studio: Studio) -> void:
	var source := 'VStack(spacing:4):\n\tLabel( "a,b:#" ).font_size( 25 )   # note\n\n\n@script("Draft"):\n    extends Label\n    # keep  spaces\n'
	studio._load_text("", source)
	studio._command("format")
	check('VStack(spacing: 4):\n    Label("a,b:#").font_size(25)  # note' in studio.code.text and "# keep  spaces" in studio.code.text, "Format outside strings, comments and GDScript")
	check(Studio.Refactor.new(studio.code.text).formatted() == studio.code.text, "Idempotent format")
	studio.code.undo()
	check(studio.code.text == source, "Undo format once")
	var nested := 'VStack:\n    HStack:\n        Text("A")\n# unindented comment\n        Text("B")\n'
	check(Studio.Refactor.new(nested).formatted() == nested, "Comments never change the parent of following nodes")

func verify_tabs(studio: Studio) -> void:
	studio._load_text("", "Label:")
	studio._patch_property(0, "text", '"local"')
	var index := studio.tabs.current_tab
	studio._new_tab("user://tab_test.gdui", "Button:")
	check(studio.any_dirty() and not studio.is_dirty(), "Detect dirty background tab")
	studio._switch_tab(index)
	check(studio.code.text.contains("local"), "Retain unsaved buffer")
	studio.code.undo()
	check(studio.code.text == "Label:", "Keep each tab's undo history")
	studio._switch_tab(index + 1)
	studio._close_tab()
	check(studio.path == "", "Close without replacing another tab")
	studio._new_tab("user://invalid.gdui", "Missing:")
	check(not studio.preview._root, "Invalid tabs cannot display another document")
	studio._new_tab("user://third.gdui", "Text()")
	studio._switch_tab(index + 1)
	studio._close_tab()
	check(studio.path == "" and studio.preview._root, "Close invalid tab safely")
	studio._switch_tab(0)
	var expected := studio._buffers[1]
	studio._close_tab()
	check(studio.code == expected.edit and studio.code == studio._buffers[studio.tabs.current_tab].edit, "Keep active index when closing first tab")
	studio._switch_tab(studio.tabs.tab_count - 1)
	studio._close_tab()
	studio._load_text("", "Label:")

func verify_guides(studio: Studio) -> void:
	studio._load_text("", 'VStack:\n    Text("Size")\n')
	studio._select(1, false)
	studio._preview_option(0)
	var info := studio.preview.measure()
	check(studio.preview.guides and info.min.x > 0 and info.before + info.rect.size + info.after == info.bounds.size, "Measure selected bounds relative to the parent")
	studio._preview_option(0)

func verify_compare(studio: Studio) -> void:
	studio._load_text("", FileAccess.get_file_as_string("res://examples/inventory.gdui"))
	studio._compare(true)
	check(studio.grid.get_child_count() == 4 and studio.grid.get_child(1).get_child(0).text == "Empty", "Compare all mock datasets")
	check(studio.grid.get_child(1).get_child(0).auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED, "Keep dataset names verbatim")
	studio._compare(false)
	check(studio.grid.get_child(1).get_child(1).viewport.size == Vector2i(360, 640), "Compare portrait and landscape")
	studio._close_comparison()

func verify_references(studio: Studio) -> void:
	studio._load_text("", '@state:\n    hp: 2\nText(bind(hp))\n@preview("Empty"):\n    hp: 0\n')
	studio.code._go_to(Vector2i(5, 1))
	studio._command("references")
	check(studio.references.item_count == 3, "List state declaration and binding")
	studio.references.hide()
	studio.references.index_pressed.emit(1)
	check(studio.code.get_caret_line() == 2 and studio.code._back(), "Navigate reference and return")

func verify_snippets(studio: Studio) -> void:
	for key in studio.SourceEdit.SNIPPETS:
		studio._load_text("", "VStack\n")
		studio._command("snippet/" + key)
		check(studio._nodes.size() >= 4, "Insert template " + key)
		studio.code.undo()
		check(studio.code.text == "VStack\n", "Undo a nested template")

func verify_breadcrumbs(studio: Studio) -> void:
	studio._load_text("", 'VStack:\n    HStack:\n        Text("Path")\n')
	studio._select(2, true)
	check(studio.crumbs.get_child_count() == 3, "Show the parent path")
	studio.crumbs.get_child(1).pressed.emit()
	check(studio.code.get_caret_line() == 1, "Navigate to parent")

func verify_locales(studio: Studio) -> void:
	var before := TranslationServer.get_locale()
	var trans := Translation.new()
	trans.locale = "ja"
	trans.add_message("TITLE", "タイトル")
	trans.add_message("Save", "プロジェクトの保存")
	TranslationServer.get_or_add_domain(studio.preview_domain).add_translation(trans)
	studio._load_text("", 'VStack:\n    Text("TITLE")\n')
	studio.locale_menu.index_pressed.emit(2)
	check(studio.preview._root.get_child(0).tr("TITLE") == "タイトル" and TranslationServer.get_locale() == before, "Localize only preview children")
	check(studio.preview._root.get_child(0).tr("Save") == "プロジェクトの保存", "Preview uses the project catalog")
	check(Studio.I18n.text("Save") == localized("Save", "保存"), "The project cannot override editor messages")
	check(studio.play.text == localized("Interact", "操作"), "Changing the preview language keeps the editor language")
	studio.locale_menu.index_pressed.emit(0)

func verify_theme_override(studio: Studio) -> void:
	var theme := Theme.new()
	theme.default_font_size = 32
	ResourceSaver.save(theme, "user://sample_theme.tres")
	studio._load_text("", 'Text("Test")')
	studio._action = "theme"
	studio._file_selected("user://sample_theme.tres")
	check(studio.preview._root.theme.default_font_size == 32 and not studio.is_dirty(), "Try a theme without modifying the document")
	studio._preview_option(5)
	check(not studio.preview._root.theme, "Restore the UI theme")

func verify_temporary_state(studio: Studio) -> void:
	studio._load_text("", '@state:\n    hp: 7\nText(bind(hp))\n')
	studio._preview_option(6)
	studio.state_dialog.hide()
	studio.state_text.text = '{"hp": 3}'
	studio._update_state()
	check(studio.preview._root.text == "3" and not studio.is_dirty(), "Preview state remains temporary")
	studio.state_text.text = '{"hp": true}'
	studio._update_state()
	check(studio.preview._root.text == "3", "Reject invalid state type")
	studio._preview_option(7)
	check(studio.preview._root.text == "7", "Reset temporary state")

func verify_png(studio: Studio) -> void:
	studio._action = "png"
	studio._file_selected("res://invalid.gdui")
	check(studio.status.text.contains("PNG"), "Prevent overwriting non-PNG files")

func verify_duplicate(studio: Studio) -> void:
	studio._load_text("", 'VStack:\n    HStack().name("Row"):\n        Button("Copy")')
	studio._select(1, true)
	studio._command("duplicate")
	check(studio._nodes.size() == 5 and 'name("Row2")' in studio.code.text, "Duplicate a named subtree with a fresh name")
	studio.code.undo()
	check(not "Row2" in studio.code.text, "Undo subtree duplication")

func verify_component(studio: Studio) -> void:
	var ref := Studio.Refactor.new('VStack:\n    Button.script(Tap)\n@script("Tap"):\n    extends Button')
	var part := ref.component(1)
	check(part.begins_with("Button.script(Tap).full_rect(false)") and "@script" in part, "Extract an independent component with its script")
	ref = Studio.Refactor.new('@state:\n    hp: 1\nVStack:\n    Text(bind(hp))')
	check(not ref.component(3) and ref.error, "Prevent extraction of a dependent component")

func verify_embed_file(studio: Studio) -> void:
	var src := 'VStack:\n    Button.script("res://examples/count_button.gd")\n    Button.script("res://examples/count_button.gd")'
	studio._load_text("", src)
	studio.code._menu_ref = '"res://examples/count_button.gd"'
	studio.code._menu_command(studio.code.EMBED_SCRIPT)
	check(studio.code.text.count("@script") == 1 and studio.code.text.count("script(ButtonScript)") == 2 and "func _pressed" in studio.code.text, "Embed shared external scripts once")
	studio.code.undo()
	check(studio.code.text == src, "Restore shared paths on undo")

func verify_state_extraction(studio: Studio) -> void:
	studio._load_text("", 'Text("Health")')
	studio.code._go_to(Vector2i(7, 0))
	studio._command("state")
	check('text_text: "Health"' in studio.code.text and 'Text(bind(text_text))' in studio.code.text, "Bind literal and create state")
	studio._load_text("", '@state:\n    text_text: "X"\nText("Y")')
	studio.code._go_to(Vector2i(6, 2))
	studio._command("state")
	check('text_text_2: "Y"' in studio.code.text, "Keep existing keys")

func verify_syntax(studio: Studio) -> void:
	studio._load_text("", 'VStack(spacing: 8): # root\n    name: "Group" # keep\n    Button("B")')
	studio._command("inline")
	check('VStack(spacing: 8, name: "Group"): # root' in studio.code.text and "# keep" in studio.code.text, "Inline properties and retain comments")
	studio._command("block")
	check('    name: "Group"' in studio.code.text and studio._nodes.size() == 2, "Expand arguments into the block")

func verify_scrub(studio: Studio) -> void:
	studio._load_text("", 'Text("2026").font_size(16) # 123')
	var edit := studio.code
	check(not edit._start_number(Vector2i(7, 0)) and not edit._start_number(Vector2i(30, 0)), "Skip strings and comments")
	check(edit._start_number(Vector2i(24, 0)), "Start dragging a numeric property")
	edit._drag_number(8)
	studio._edited()
	check(studio.debounce.time_left <= 0.051, "Throttle the live preview during a gesture")
	studio._refresh()
	check(studio.preview._root.get_theme_font_size("font_size") == 18, "Refresh before releasing the drag")
	edit._drag_number(4)
	edit._end_literal()
	check("font_size(19)" in edit.text, "Scrub using cumulative movement")
	edit.undo()
	check("font_size(16)" in edit.text, "Undo a complete numeric drag")

func verify_swatch(studio: Studio) -> void:
	var src := 'ColorRect.color(Color(1, 0, 0, 1)) # "#112233"'
	studio._load_text("", src)
	var tokens := studio.code._color_tokens(0)
	check(tokens.size() == 1 and tokens[0].value == Color.RED, "Ignore commented swatches")
	studio.code._pick_color(tokens[0])
	studio.code._picker.color_changed.emit(Color.BLUE)
	studio.code._picker_popup.hide()
	check('"#0000ff"' in studio.code.text, "Pick a source color")
	studio.code.undo()
	check(studio.code.text == src, "Undo the color change")

func verify_hover_resource(studio: Studio) -> void:
	studio._load_text("", 'Scene("res://examples/panel.tscn")')
	check(studio.code._hover_file(Vector2i(12, 0)) == "res://examples/panel.tscn", "Resolve resource tooltip paths")
	var texture := GradientTexture2D.new()
	var tip := studio.code._texture_tip("res://test.tres", texture)
	check(tip.get_child(0).texture == texture and "test.tres" in tip.get_child(1).text, "Show image, dimensions and path")
	tip.free()

func verify_snippet_completion(studio: Studio) -> void:
	studio._load_text("", "VStack:\n    ConfirmB")
	var edit := studio.code
	edit._go_to(Vector2i(12, 1))
	edit._request_code_completion(true)
	edit._confirm_code_completion(false)
	check('    HStack(spacing: 8):\n        Spacer()' in edit.text and edit.get_caret_line() == 4, "Complete a multiline snippet with nested indentation")
	edit.undo()
	check(edit.text.ends_with("ConfirmB"), "Undo snippet completion")

func verify_asset_fields(studio: Studio) -> void:
	for key in ["texture", "theme", "font"]:
		var file: String = "res://test_drop_" + key + ".tres"
		studio._load_text("", "VStack" if key == "texture" else 'Text("Test")')
		studio._drop_resource(file, 0)
		check(file in studio.code.text and (key != "texture" or "Image().texture" in studio.code.text), "Assign dropped " + key)
		check(studio.inspector.find_children("*", "EditorResourcePicker", true, false).size() == 1, "Use resource picker for " + key)
	studio._load_text("", 'Text("Test").horizontal_alignment(center)')
	var options := studio.inspector.find_children("*", "OptionButton", true, false)
	check(options.size() == 1 and options[0].selected == 1, "Match enum labels with selected literal")
	studio._load_text("", 'Button("Test").disabled(true)')
	var toggle := studio.inspector.find_children("*", "CheckBox", true, false)[0] as CheckBox
	toggle.button_pressed = false
	check("disabled(false)" in studio.code.text, "Apply a typed toggle to source")
	studio._load_text("", FileAccess.get_file_as_string("res://examples/main_menu.gdui"))
	studio._select(5, true)
	var menus := studio.inspector.find_children("*", "MenuButton", true, false)
	check(menus.any(func(menu): return menu.text == localized("Choose Handler", "接続メソッドを選択") and menu.get_popup().item_count > 0), "Offer matching signal handlers")

func verify_display_modes(studio: Studio) -> void:
	studio._load_text("", 'Text("Before")')
	var edit := studio.code
	studio.view_buttons[0].pressed.emit()
	check(studio.center.visible and not studio.preview_pane.visible and not studio.hierarchy_pane.visible, "Code only")
	edit.select(0, 6, 0, 12)
	edit.insert_text_at_caret("After")
	studio.view_buttons[2].pressed.emit()
	check(studio.preview_pane.visible and not studio.properties_pane.visible and not studio.center.visible, "Preview only")
	check(studio.preview._root.text == "After", "Refresh pending edits when showing preview")
	studio.view_buttons[1].pressed.emit()
	check(studio.center.visible and studio.preview_pane.visible and studio.hierarchy_pane.visible and studio.properties_pane.visible, "Restore the full split view")
	check(studio.view_buttons.filter(func(button): return button.button_pressed) == [studio.view_buttons[1]], "Highlight only the active view")
	edit.undo()
	check(edit.text == 'Text("Before")' and studio.code == edit, "Keep source and undo history during layout switches")

func verify_photo_mode(studio: Studio) -> void:
	var source := FileAccess.get_file_as_string("res://examples/photo_mode.gdui").replace("\r\n", "\n")
	studio.preview.viewport.size = Vector2i(1280, 720)
	studio._load_text("res://examples/photo_mode.gdui", source)
	check(studio.preview._root and not studio._compiler.doc.error, "Open Overlook")
	if not studio._nodes:
		return
	for width in [416, 576, 400, 488]:
		var next := source.replace("panel_width: 416", "panel_width: " + str(width))
		studio.code.text = next
		studio._refresh()
		var root := studio.preview._root
		check(root.get_node("Settings").offset_right == width and root.get_node("Landscape").offset_left == width, "Connect both sides of the photo mode split")
	var anchor := "            Spacer().custom_minimum_size(Vector2(0, 20))"
	var initial_count := studio._nodes.size()
	var lines := ['            Text("Alpine Lake")', '            Button("Save shot")']
	for count in [1, 2, 1, 0]:
		studio.code.text = source.replace(anchor, "\n".join(lines.slice(0, count) + [anchor]))
		studio._refresh()
		check(studio._nodes.size() == initial_count + count, "Update the hierarchy when adding and removing controls")
		var settings := studio.preview._root.get_node("Settings").get_child(0)
		check((settings.get_child(3) is Label) == (count > 0), "Show or remove the photo caption")
		check((settings.get_child(4) is Button) == (count == 2), "Show or remove the photo button")
	var slider: HSlider = studio.preview._root.find_child("SunHeight", true, false)
	slider.value = 8
	check(studio.preview._root.find_child("Elevation", true, false).offset_top == 8, "Sun height controls the scene")
	var birds: CheckButton = studio.preview._root.find_child("Birds", true, false)
	birds.button_pressed = false
	check(not studio.preview._root.get_node("Landscape/Flock").visible, "Hide the flock with its switch")
	studio._load_text("", "Label:")
