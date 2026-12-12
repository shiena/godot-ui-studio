extends SceneTree

const Compiler = preload("res://addons/godot_ui_studio/language/compiler.gd")
const SOURCE := "res://examples/main_menu.gdui"
var failures := 0

func _initialize() -> void:
	var compiler := Compiler.new()
	var sample := FileAccess.get_file_as_string(SOURCE)
	var preview := compiler.build(sample)
	check(preview != null, compiler.doc.error)
	if preview:
		check(preview.get_script() == null, "Preview must omit the game controller")
		check(preview.get_node("VStack/Button").get_signal_connection_list("pressed").is_empty(), "Preview must omit handlers")
		preview.free()

	var text := "VBoxContainer:\r\n\tLabel:\r\n\t\ttext: \"値 # (quoted), \\\"ok\\\"\" # keep\r\n\t\tfont_size: 26\r\n\t\tcustom_minimum_size: Vector2(120, 40)\r\n\tButton(\"Next\")\r\n\t\t.fontSize(15)\r\n"
	var root := compiler.build(text)
	check(root != null, compiler.doc.error)
	if root:
		var label: Label = root.get_child(0)
		check(label.text == "値 # (quoted), \"ok\"", "Escaped strings and inline comments")
		check(label.custom_minimum_size == Vector2(120, 40), "Nested vector constructor")
		check(label.get_theme_font_size("font_size") == 26, "Theme override")
		check(root.get_child(1).get_theme_font_size("font_size") == 15, "Continuation modifier")
		var span: Dictionary = compiler.doc.root.children[0].props.text
		var literal := text.split("\n")[span.line].substr(span.start, span.end - span.start)
		check(literal == span.raw and compiler.doc.owners[2] == 1, "Exact source span and selection")
		root.free()

	for invalid in ["Node2D:", "VStack:\n    Text(\"unclosed)", "VStack:\n    Text(\"a\")\n   Text(\"b\")",
			"Text(\"x\").text(\"twice\")", "Text(\"x\").unknown(7)", "Button(\"x\").pressed(missing)",
			"Label:\n    custom_minimum_size: Vector2(1, )", "Label:\nLabel:", "Text(\"x\") trailing"]:
		var bad := compiler.build(invalid)
		check(bad == null and compiler.doc.error != "", "Expected diagnostic: " + invalid)
		if bad:
			bad.free()

	var imported := load(SOURCE) as PackedScene
	verify_counter(imported)
	var exported := compiler.pack(sample)
	check(exported != null, compiler.doc.error)
	if exported:
		var temp := "user://ui_studio_test_%d.tscn" % Time.get_ticks_usec()
		check(ResourceSaver.save(exported, temp) == OK, "Export .tscn")
		verify_counter(ResourceLoader.load(temp, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE))
		DirAccess.remove_absolute(temp)
	if failures == 0:
		print("PASS: DSL, source ranges, diagnostics, preview, import, scene export and signals")
	quit(1 if failures else 0)

func verify_counter(scene: PackedScene) -> void:
	check(scene != null, "Load packed scene")
	if not scene:
		return
	var instance := scene.instantiate()
	var button: Button = instance.get_node("VStack/Button")
	button.pressed.emit()
	check(instance.get_node("VStack/Count").text == "1", "Persistent handler increments the counter")
	instance.free()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
