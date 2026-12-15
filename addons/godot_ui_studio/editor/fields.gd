@tool
extends RefCounted

const I18n = preload("../i18n.gd")

static func number(value: float, integral: bool, commit: Callable) -> SpinBox:
	var box := SpinBox.new()
	box.allow_greater = true
	box.allow_lesser = true
	box.step = 1 if integral else 0.001
	box.value = value
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.value_changed.connect(func(n): commit.call(str(int(n)) if integral else str(n)))
	return box

static func make(raw: String, prop: Dictionary, commit: Callable) -> Control:
	var type: int = prop.get("type", TYPE_NIL)
	if type == TYPE_BOOL and raw in ["true", "false"]:
		var toggle := CheckBox.new()
		toggle.button_pressed = raw == "true"
		toggle.text = raw
		toggle.toggled.connect(func(on): commit.call(str(on)))
		return toggle
	if prop.get("hint") == PROPERTY_HINT_ENUM and (raw.is_valid_identifier() or raw.is_valid_int() or raw.begins_with('"')):
		var select := OptionButton.new()
		var index := 0
		select.fit_to_longest_item = false
		for entry in str(prop.hint_string).split(","):
			var label := entry.get_slice(":", 0)
			if ":" in entry:
				index = entry.get_slice(":", 1).to_int()
			var literal := label.to_snake_case().replace(" ", "_") if type == TYPE_INT else JSON.stringify(label)
			select.add_item(label)
			select.set_item_metadata(select.item_count - 1, literal)
			if raw == literal or raw == str(index):
				select.select(select.item_count - 1)
			index += 1
		select.item_selected.connect(func(i): commit.call(select.get_item_metadata(i)))
		return select
	if type in [TYPE_FLOAT, TYPE_INT] and raw.is_valid_float():
		var spin := number(raw.to_float(), type == TYPE_INT, commit)
		if prop.get("hint") == PROPERTY_HINT_RANGE:
			var parts := str(prop.hint_string).split(",")
			if parts.size() >= 2 and parts[0].to_float() <= spin.value and spin.value <= parts[1].to_float():
				var pair := VBoxContainer.new()
				var slider := HSlider.new()
				slider.min_value = parts[0].to_float()
				slider.max_value = parts[1].to_float()
				slider.step = parts[2].to_float() if parts.size() > 2 else spin.step
				slider.value = spin.value
				slider.drag_ended.connect(func(changed):
					if changed:
						spin.value = slider.value)
				pair.add_child(spin)
				pair.add_child(slider)
				return pair
		return spin
	if type in [TYPE_VECTOR2, TYPE_VECTOR2I] and raw.begins_with("Vector2"):
		var row := HBoxContainer.new()
		var parts := raw.get_slice("(", 1).trim_suffix(")").split(",")
		for axis in 2:
			var field := number(parts[axis].to_float(), type == TYPE_VECTOR2I, func(n):
				parts[axis] = n
				commit.call("%s(%s, %s)" % [type_string(type), parts[0].strip_edges(), parts[1].strip_edges()]))
			field.prefix = "XY"[axis]
			row.add_child(field)
		return row
	if type == TYPE_COLOR and (raw.begins_with('"') or raw.begins_with("Color(")):
		var picker := ColorPickerButton.new()
		picker.color = preload("../language/compiler.gd").new()._value(raw, {"type": TYPE_COLOR})
		var initial := picker.color
		picker.popup_closed.connect(func():
			if initial != picker.color:
				commit.call(JSON.stringify("#" + picker.color.to_html(picker.color.a < 1))))
		return picker
	if type == TYPE_OBJECT and raw.begins_with('"') and prop.get("hint_string", ""):
		var resource := EditorResourcePicker.new()
		resource.base_type = prop.hint_string
		resource.edited_resource = load(JSON.parse_string(raw))
		resource.resource_changed.connect(func(value):
			if value and value.resource_path.begins_with("res://"):
				commit.call(JSON.stringify(value.resource_path)))
		return resource
	var line := LineEdit.new()
	line.text = raw
	line.tooltip_text = I18n.text("Enter a value and press Enter to apply it.")
	line.text_submitted.connect(commit)
	return line
