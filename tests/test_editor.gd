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
	check(options.keys() == ["res://examples/count_button.gd"], "Offer compatible project scripts only")
	var scenes := matches(resolver, 'VStack:\n    Scene("res://examples/|")')
	check(scenes.has_all(["res://examples/inventory.gdui", "res://examples/panel.tscn"]), "Index project scenes")
	if not failures:
		print("PASS: project path completion")

func run() -> void:
	var studio := Studio.new()
	add_child(studio)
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
	verify_completion(studio)
	studio.free()
	if failures == 0:
		print("PASS: inspector, undo, reorder, CRLF, save, reload and conflict detection")

func verify_completion(studio: Studio) -> void:
	var code := studio.code
	var resolver := code.completion
	check("Button" in matches(resolver, "But|"), "Node name")
	check("VStack" in matches(resolver, "VS|"), "Alias")
	check("StudioTestMeter" in matches(resolver, "StudioT|"), "Named script class")
	var names := matches(resolver, 'VStack:\n    Button("Start").|')
	check(names.has_all(["disabled", "pressed", "font_size", "font_color", "font"]), "Members immediately after dot")
	check(names.disabled.type == "bool" and names.pressed.type == "signal", "Prefer actual members to conflicting style names")
	check(names.font_size.type == "int" and names.font_size.help.contains("ピクセル"), "Completion type and docs")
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
