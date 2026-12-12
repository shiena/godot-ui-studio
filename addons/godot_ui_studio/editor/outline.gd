@tool
extends Tree

signal move_requested(source_line: int, target_line: int, after: bool)

func _get_drag_data(point: Vector2) -> Variant:
	var item := get_item_at_position(point)
	if not item or not item.get_parent():
		return null
	var label := Label.new()
	label.text = item.get_text(0)
	set_drag_preview(label)
	return item

func _can_drop_data(point: Vector2, data: Variant) -> bool:
	drop_mode_flags = Tree.DROP_MODE_INBETWEEN
	var target := get_item_at_position(point)
	return data is TreeItem and target != null and target != data and data.get_parent() != null and data.get_parent() == target.get_parent()

func _drop_data(point: Vector2, data: Variant) -> void:
	if _can_drop_data(point, data):
		var target := get_item_at_position(point)
		move_requested.emit(data.get_metadata(0), target.get_metadata(0), get_drop_section_at_position(point) > 0)
