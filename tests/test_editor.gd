@tool
extends EditorPlugin

const Studio = preload("res://addons/godot_ui_studio/editor/studio.gd")
var failures := 0

func _enter_tree() -> void:
	run.call_deferred()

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
	studio.free()
	if failures == 0:
		print("PASS: inspector, undo, reorder, CRLF, save, reload and conflict detection")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
