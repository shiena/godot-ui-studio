extends SceneTree

const Compiler = preload("res://addons/godot_ui_studio/language/compiler.gd")
const SceneConverter = preload("res://addons/godot_ui_studio/language/scene_converter.gd")
const SOURCE := "res://examples/main_menu.gdui"
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var compiler := Compiler.new()
	var sample := FileAccess.get_file_as_string(SOURCE)
	var preview := compiler.build(sample)
	check(preview != null, compiler.doc.error)
	if preview:
		check(preview.get_script() == null, "Preview must omit the game controller")
		check(preview.get_node("VStack/Button").get_script() == null, "Preview must omit the button script")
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

	var wrong_type := compiler.pack("StudioTestMeter(labels: [123])")
	check(wrong_type == null and compiler.doc.error.contains("labels"), "Reject incompatible typed exports")
	var custom := compiler.pack("StudioTestMeter(amount: 20)")
	check(custom != null, compiler.doc.error)
	if custom:
		var meter := custom.instantiate()
		check(meter is Label and meter.get("amount") == 20, "Resolve named Control scripts")
		meter.free()
	verify_mocks()
	verify_blocks()
	verify_state()
	verify_instances()
	verify_exports()
	verify_connections()
	verify_nested_scripts(compiler)
	verify_embedded(compiler)
	var imported := load(SOURCE) as PackedScene
	verify_counter(imported)
	var exported := compiler.pack(sample)
	check(exported != null, compiler.doc.error)
	if exported:
		var temp := "user://ui_studio_test_%d.tscn" % Time.get_ticks_usec()
		check(ResourceSaver.save(exported, temp) == OK, "Export .tscn")
		verify_counter(ResourceLoader.load(temp, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE))
		var converter := SceneConverter.new()
		var converted := converter.convert_file(temp)
		check(converted != "", "Convert exported scene: " + converter.error)
		if converted != "":
			verify_counter(compiler.pack(converted))
		DirAccess.remove_absolute(temp)
	verify_conversion()
	verify_overlook()
	if failures == 0:
		print("PASS: DSL, source ranges, diagnostics, preview, import, scene export and signals")
	quit(1 if failures else 0)

func verify_embedded(compiler: Compiler) -> void:
	var example := "res://examples/embedded.gdui"
	var source := FileAccess.get_file_as_string(example).replace("\r\n", "\n")
	var preview := compiler.build(source.replace("\n", "\r\n"))
	check(preview != null, "CRLF embedded preview: " + compiler.doc.error)
	if preview:
		check(not preview.get_child(0).get_script(), "Embedded scripts stay off preview nodes")
		preview.free()
	var scene := load(example) as PackedScene
	if scene:
		check_buttons(scene)
	else:
		check(false, "Import embedded GDScript")
	var packed := compiler.pack(source)
	check(packed != null, "Pack embedded scripts: " + compiler.doc.error)
	if not packed:
		return
	var tmp := "user://shared_scripts_%d.tscn" % Time.get_ticks_usec()
	check(ResourceSaver.save(packed, tmp) == OK, "Save scripts in a text scene")
	var text := FileAccess.get_file_as_string(tmp)
	check(text.count('sub_resource type="GDScript"') == 2 and not text.contains(".godot/ui_studio"), "One subresource per shared script")
	var converter := SceneConverter.new()
	var restored := converter.convert_file(tmp)
	DirAccess.remove_absolute(tmp)
	check(restored.count('@script("CountButton")') == 1 and restored.count("script: CountButton") == 2, "Restore script identity: " + converter.error)
	if restored:
		check_buttons(compiler.pack(restored))
	var original := packed.instantiate()
	original.get_child(0).get_script().resource_name = ""
	original.get_child(1).get_child(1).get_script().resource_name = ""
	original.free()
	var anonymous := converter.convert_scene(packed)
	check(anonymous.contains('@script("ButtonScript2")') and anonymous.count("script: ButtonScript\n") == 2, "Name anonymous scripts without merging distinct resources")
	var custom := """@script("View"):
    extends Label
    signal changed(value: int)
    @export var amount := 1
    func show_amount(value: int) -> void:
    \ttext = str(amount + value) # keep this

Label:
    script: View
    amount: 12
    changed: show_amount
"""
	var connected := compiler.pack(custom)
	check(connected != null, "Definition before root: " + compiler.doc.error)
	if connected:
		var label := connected.instantiate()
		label.emit_signal("changed", 30)
		check(label.text == "42", "Embedded signal, handler and export")
		label.free()
		var extracted := converter.convert_scene(connected)
		check(extracted.contains("\ttext = str(amount + value) # keep this"), "Preserve original indentation and comments")
	for invalid in ["Button.script(Missing)", "Button.script(A)\n@script(\"A\"):\n    extends Label", "Label:\n@script(\"A\"):\n    extends Label\n@script(\"A\"):\n    extends Label", "Label:\n@script(\"not valid\"):\n    extends Label", "Label.script(Empty)\n@script(\"Empty\"):", "Label.script()"]:
		var bad := compiler.build(invalid)
		check(not bad and compiler.doc.error != "", "Reject invalid script: " + invalid)
		if bad:
			bad.free()
	var draft := "Label:\n@script(\"Draft\"):\n    extends Label\n    func pending(\n@script(\"Blank\"):\n"
	var unfinished := compiler.build(draft)
	check(unfinished != null and compiler.doc.unused_scripts() == PackedStringArray(["Draft", "Blank"]), "Skip unused drafts, including empty bodies")
	if unfinished:
		unfinished.free()
	check(compiler.pack(draft) != null, "Allow exporting UI with unfinished unused definitions")
	var dynamic := compiler.pack("""@state:
    rows: [1, 2]
VStack:
    ForEach(rows, row):
        Button("Go").script(Action)
@script("Action"):
    extends Button
""")
	check(dynamic != null, "Resolve scripts in dynamic templates: " + compiler.doc.error)

func check_buttons(scene: PackedScene) -> void:
	check(scene != null, "Load scene with built-in scripts")
	if not scene:
		return
	var root := scene.instantiate()
	var first := root.get_child(0)
	var second := root.get_child(1).get_child(0)
	check(first.get_script() and first.get_script() == second.get_script() and first.get_script().is_built_in(), "Keep shared script in the scene")
	first.call("_pressed")
	check(first.text == "1" and second.count == 0, "Independent script instances")
	root.get_child(1).get_child(1).call("_pressed")
	check(first.text == "0" and second.text == "0", "Execute second embedded script")
	root.free()

func verify_mocks() -> void:
	var source := FileAccess.get_file_as_string("res://examples/inventory.gdui")
	var compiler := Compiler.new()
	for label in ["Empty", "Low HP", "Full inventory"]:
		compiler.preview_name = label
		var view := compiler.build(source)
		check(view != null, compiler.doc.error)
		if not view:
			return
		var expected: int = [0, 2, 4][compiler.preview_names.find(label)]
		check(view.get_node("UIState").get_value("items").size() == expected, "Use the selected mock dataset")
		check(view.find_children("*", "HBoxContainer", true, false).size() == expected + 1, "Render preview items")
		view.free()
	var packed := compiler.pack(source)
	check(packed != null, compiler.doc.error)
	if packed:
		var view := on_disk(packed).instantiate()
		root.add_child(view)
		check(view.get_node("UIState").get_value("hp") == 80 and view.get_node("UIState").get_value("items").size() == 1, "Keep preview data out of exports")
		view.free()

func verify_blocks() -> void:
	var source := """@state:
    visible_title: true
    items: [{"name":"Potion","count":3},{"name":"Ether","count":2}]
VStack:
    If(visible_title):
        Text("Inventory")
    ForEach(items, item):
        HStack:
            Text(item.name)
            Text(item.count)
"""
	var compiler := Compiler.new()
	var scene := compiler.pack(source)
	check(scene != null, compiler.doc.error)
	if not scene:
		return
	var view := on_disk(scene).instantiate()
	root.add_child(view)
	var state = view.get_node("UIState")
	var detached = state.get_value("items")
	detached.clear()
	check(state.get_value("items").size() == 2, "Do not expose mutable defaults or live arrays")
	var rows := view.find_children("*", "HBoxContainer", false, false)
	check(rows.size() == 2 and rows[1].get_child(0).text == "Ether", "Generate rows from state")
	state.set_value("visible_title", false)
	check(view.find_children("*", "Label", false, false).is_empty(), "Remove conditional content")
	state.set_value("items", [{"name":"New","count":7}])
	check(rows[0].get_child(1).text == "7" and rows[1].get_parent() == null, "Reuse and remove rows")
	state.set_value("items", [])
	check(view.find_children("*", "HBoxContainer", false, false).is_empty(), "Empty list")
	view.free()

func verify_state() -> void:
	var compiler := Compiler.new()
	var source := """@state:
    hp: 80
VStack:
    HSlider:
        value: bind(hp)
    Text(bind(hp))
"""
	var packed := compiler.pack(source)
	check(packed != null, compiler.doc.error)
	if not packed:
		return
	var copy := on_disk(packed)
	if not copy:
		return
	var early := copy.instantiate()
	early.get_node("UIState").set_value("hp", 80)
	root.add_child(early)
	check(early.get_node("Text").text == "80", "Initial writes must still render controls")
	early.free()
	var view := copy.instantiate()
	var state = view.get_node("UIState")
	root.add_child(view)
	check(view.get_node("Text").text == "80", "Bind initial state")
	view.get_node("HSlider").value = 47
	check(state.get_value("hp") == 47 and view.get_node("Text").text == "47.0", "Input updates other controls")
	state.set_value("hp", 28)
	check(view.get_node("HSlider").value == 28, "Script updates input")
	state.reset()
	check(state.get_value("hp") == 80, "Transient changes leave defaults intact")
	view.free()

func on_disk(scene: PackedScene) -> PackedScene:
	var path := "user://ui_studio_%d.tscn" % Time.get_ticks_usec()
	check(ResourceSaver.save(scene, path) == OK, "Save packed UI")
	var saved := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	DirAccess.remove_absolute(path)
	check(saved != null, "Reload packed UI")
	return saved

func verify_instances() -> void:
	var compiler := Compiler.new()
	var source := """VStack:
    Scene("res://examples/panel.tscn").name("First")
    Scene("res://examples/inventory.gdui").name("Bag")
    Scene("res://examples/main_menu.gdui").name("Second")
    Placeholder("res://examples/panel.tscn").name("Later")
"""
	var view := compiler.build(source)
	check(view != null, compiler.doc.error)
	if view:
		check(view.get_node("Bag").find_children("*", "HBoxContainer", true, false).size() == 2, "Render nested dynamic previews")
		check(view.get_node("Second").get_script() == null and view.get_node("Second/VStack/Button").get_script() == null, "No scripts in nested previews")
		view.free()
	var packed := compiler.pack(source)
	check(packed != null, compiler.doc.error)
	if not packed:
		return
	var converter := SceneConverter.new()
	var converted := converter.convert_scene(on_disk(packed))
	check(converted != "" and converted.contains("Placeholder"), "Nested scene conversion: " + converter.error)
	var copy := compiler.pack(converted)
	check(copy != null, compiler.doc.error)
	if copy:
		var result := copy.instantiate()
		check(result.get_node("First/Options/Title").text == "Audio" and result.get_node("Later") is InstancePlaceholder, "Preserve nested UI and placeholders")
		root.add_child(result)
		check(result.get_node("Bag").find_children("*", "HBoxContainer", true, false).size() == 2, "Render nested dynamic scenes")
		result.get_node("Second/VStack/Button").pressed.emit()
		check(result.get_node("Second/VStack/Count").text == "1", "Nested source keeps its controller")
		result.free()

func verify_exports() -> void:
	var source := """VStack:
    Label:
        amount: 42
        labels: ["HP", "MP"]
        stats: {"hp": 42}
        bounds: Rect2(1, 2, 3, 4)
        tags: ["HP", "MP"]
        values: {"numbers": [3, 5]}
        script: "res://tests/meter.gd"
        changed: {"method":"display","target":"Label"}
"""
	var compiler := Compiler.new()
	var preview := compiler.build(source)
	check(preview != null, compiler.doc.error)
	if preview:
		check(preview.get_child(0).get_script() == null, "Inspect exports without attaching scripts")
		preview.free()
	var packed := compiler.pack(source)
	check(packed != null, compiler.doc.error)
	if not packed:
		return
	var converter := SceneConverter.new()
	var converted := converter.convert_scene(on_disk(packed))
	check(converted != "", converter.error)
	var copy := compiler.pack(converted)
	check(copy != null, compiler.doc.error)
	if copy:
		var view := copy.instantiate()
		var meter = view.get_child(0)
		check(meter.bounds == Rect2(1, 2, 3, 4) and meter.tags == PackedStringArray(["HP", "MP"]) and meter.values.numbers[1] == 5, "Structured property values")
		check(meter.labels.size() == 2 and meter.stats.get("hp") == 42, "Keep typed script collections")
		meter.changed.emit(meter.amount)
		check(meter.text == "42", "Custom signals and exported properties survive conversion")
		view.free()

func verify_connections() -> void:
	var compiler := Compiler.new()
	var source := """VStack:
    Button("Hide"):
        pressed: [{"target":"Message","method":"hide","flags":4},{"target":"Other","method":"set_text","bind":["done"]}]
    Text("One").name("Message")
    Text("Two").name("Other")
    LineEdit:
        text_changed: {"target":"Other","method":"hide","unbind":1}
"""
	var scene := compiler.pack(source)
	check(scene != null, compiler.doc.error)
	if not scene:
		return
	var converter := SceneConverter.new()
	var converted := converter.convert_scene(on_disk(scene))
	check(converted != "", converter.error)
	var roundtrip := compiler.pack(converted)
	check(roundtrip != null, compiler.doc.error)
	if roundtrip:
		var view := roundtrip.instantiate()
		view.get_node("Button").pressed.emit()
		check(not view.get_node("Message").visible and view.get_node("Other").text == "done", "Multiple targets and bound arguments")
		check(view.get_node("Button").get_signal_connection_list("pressed").size() == 1, "One-shot connection")
		view.get_node("LineEdit").text_changed.emit("ignored")
		check(not view.get_node("Other").visible, "Unbound arguments")
		view.free()

func verify_nested_scripts(compiler: Compiler) -> void:
	var source := """VStack:
    Button("First"):
        script: "res://examples/count_button.gd"
    HStack:
        CheckButton("Second").script("res://examples/count_button.gd")
"""
	var packed := compiler.pack(source)
	check(packed != null, compiler.doc.error)
	if packed:
		var instance := packed.instantiate()
		var script := load("res://examples/count_button.gd")
		check(instance.get_script() == null and instance.get_node("HStack").get_script() == null, "Leave unscripted ancestors alone")
		check(instance.get_node("Button").get_script() == script and instance.get_node("HStack/CheckButton").get_script() == script, "Attach the same script at multiple depths without a root script")
		instance.free()

	for path in ["res://examples/main_menu.gd", "res://missing.gd", "user://outside.gd"]:
		var invalid := compiler.build("VStack:\n    Button:\n        script: " + JSON.stringify(path))
		check(invalid == null and compiler.doc.error_line == 2 and compiler.doc.error.contains("Button"), "Report the offending script line for " + path)
		if invalid:
			invalid.free()

func verify_conversion() -> void:
	var converter := SceneConverter.new()
	var original := FileAccess.get_sha256("res://examples/panel.tscn")
	var source := converter.convert_file("res://examples/panel.tscn")
	check(FileAccess.get_sha256("res://examples/panel.tscn") == original, "Keep the source scene unchanged")
	check(source != "", "Convert hand-authored scene: " + converter.error)
	if source != "":
		var compiler := Compiler.new()
		var panel := compiler.build(source)
		check(panel != null, compiler.doc.error)
		if panel:
			check(panel.name == &"Panel" and panel.anchor_right == 0 and panel.offset_left == 24 and panel.offset_bottom == 138, "Preserve native root layout")
			var title: Label = panel.get_node("%Title")
			check(title.text == "Audio" and title.get_theme_color("font_color") == Color(0.125, 0.625, 0.875), "Preserve unique names and exact theme colors")
			check(panel.get_node("Options/Music").button_pressed and title.get_index() == 0, "Preserve sibling order and control values")
			panel.free()
	check(converter.convert_file("res://examples/demo.tscn") == "" and converter.error.contains("Node"), "Report unsupported nodes")
	var scene := PackedScene.new()
	var group := Panel.new()
	group.name = "Root"
	var panel := Panel.new()
	panel.name = "Card"
	group.add_child(panel)
	panel.owner = group
	var style := StyleBoxFlat.new()
	style.bg_color = Color.RED
	panel.add_theme_stylebox_override("panel", style)
	group.add_theme_stylebox_override("panel", style)
	scene.pack(group)
	var resource_source := converter.convert_scene(scene)
	check(resource_source.contains("@resource("), converter.error)
	var resource_scene := on_disk(Compiler.new().pack(resource_source))
	check(resource_scene != null, "Repack embedded styles")
	if resource_scene:
		var view := resource_scene.instantiate()
		var shared: StyleBox = view.get_theme_stylebox("panel")
		check(shared == view.get_node("Card").get_theme_stylebox("panel") and shared.bg_color == Color.RED, "Preserve shared embedded resources")
		view.free()
	panel.remove_theme_stylebox_override("panel")
	group.remove_theme_stylebox_override("panel")
	panel.add_to_group("cards", true)
	scene.pack(group)
	var grouped := converter.convert_scene(scene)
	check(grouped.contains("cards"), "Convert persistent groups: " + converter.error)
	var compiler := Compiler.new()
	var packed := compiler.pack(grouped + "    Timer:\n        wait_time: 2.5\n    Control:\n        full_rect: true\n")
	check(packed != null, compiler.doc.error)
	if packed:
		var result := packed.instantiate()
		check(result.get_node("Card").is_in_group("cards") and result.get_node("Timer").wait_time == 2.5, "Preserve groups and nonvisual children")
		check(result.get_node("Control").anchor_right == 1, "Full rect on child controls")
		result.free()
	panel.set_meta("unsupportedKey", Vector2(1, 2))
	scene.pack(group)
	check(converter.convert_scene(scene) == "" and converter.error.contains("Card") and converter.error.contains("unsupportedKey"), "Reject property names that would change on import")
	group.free()

func verify_overlook() -> void:
	var scene := load("res://examples/overlook3d/Overlook3D.tscn") as PackedScene
	check(scene != null, "Import Overlook 3D")
	if not scene:
		return
	var screen := scene.instantiate()
	get_root().add_child(screen)
	var view := screen.get_node("Landscape").get_child(0) as SubViewport
	check(view != null and view.get_camera_3d() != null, "Create a dedicated 3D camera")
	var wind: HSlider = screen.find_child("wind", true, false)
	wind.value = 0
	check(view.get("wind") == 0.0, "Stop wind from the panel")
	wind.value = 92
	check(is_equal_approx(view.get("wind"), 0.92), "Pass the wind slider to the forest")
	var state := screen.get_node("UIState")
	state.set_value("show_birds", false)
	check(not view.get_node("Swallows").visible, "Hide the 3D flock")
	state.set_value("time_of_day", 18.75)
	check(screen.find_child("Clock", true, false).text == "18:45", "Format fractional hours")
	var grove: MultiMeshInstance3D = view.find_child("NearBoughs", true, false)
	var first := grove.multimesh.get_instance_transform(0)
	state.set_value("landscape_seed", 42)
	check(view.get("terrain_seed") == 42, "Regenerate on seed changes")
	state.set_value("landscape_seed", 17)
	grove = view.find_child("NearBoughs", true, false)
	check(grove.multimesh.get_instance_transform(0) == first, "Reproduce the same forest for a given seed")
	screen.free()

func verify_counter(scene: PackedScene) -> void:
	check(scene != null, "Load packed scene")
	if not scene:
		return
	var instance := scene.instantiate()
	var button: Button = instance.get_node("VStack/Button")
	check(button.get_script() == load("res://examples/count_button.gd"), "Preserve the nested button script")
	button.pressed.emit()
	check(instance.get_node("VStack/Count").text == "1", "Persistent handler increments the counter")
	instance.free()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
