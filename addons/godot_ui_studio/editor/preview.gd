@tool
extends Control

const NAVIGATION_HINT := "ホイールで拡大縮小・中ドラッグで移動・中ダブルクリックで全体表示・右下でリサイズ"

signal file_dropped(path: String, point: Vector2)

signal picked(line: int)

var viewport := SubViewport.new()
var _highlight := ReferenceRect.new()
var _root: Control
var _controls := {}
var _selected: Control
var guides := false
var interactive := false
var _inside := false
var zoom := 1.0
var pan := Vector2.ZERO
var _panning := false
var _resizing := false
var _resize_origin := Vector2.ZERO
var _resize_scale := 1.0

func _navigation_hint() -> String:
	if TranslationServer.get_tool_locale().begins_with("ja"):
		return NAVIGATION_HINT
	return "Wheel to zoom, middle-drag to pan, double middle-click to fit. Drag the lower-right corner to resize."

func _ready() -> void:
	clip_contents = true
	resized.connect(queue_redraw)
	viewport.size_changed.connect(queue_redraw)
	tooltip_text = _navigation_hint()
	custom_minimum_size = Vector2(180, 110)
	size_flags_vertical = SIZE_EXPAND_FILL
	viewport.size = Vector2i(640, 360)
	viewport.disable_3d = true
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	add_child(viewport)
	mouse_exited.connect(_leave)
	var overlay := CanvasLayer.new()
	viewport.add_child(overlay)
	overlay.add_child(_highlight)
	_highlight.editor_only = false
	_highlight.border_color = Color("#51c6fa")
	_highlight.border_width = 2
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_highlight.hide()

func set_interactive(enabled: bool) -> void:
	interactive = enabled
	tooltip_text = "" if enabled else _navigation_hint()
	queue_redraw()
	viewport.gui_disable_input = not enabled
	focus_mode = FOCUS_CLICK if enabled else FOCUS_NONE
	if enabled:
		_highlight.hide()
	else:
		viewport.gui_release_focus()
		_leave()

func _leave() -> void:
	if _inside:
		viewport.notify_mouse_exited()
		_inside = false

func clear_preview() -> void:
	_selected = null
	_highlight.hide()
	queue_redraw()
	if _root:
		viewport.remove_child(_root)
		_root.queue_free()
	_root = null
	_controls = {}

func display(root: Control, controls: Dictionary) -> void:
	clear_preview()
	_root = root
	_controls = controls
	viewport.add_child(root)

func select(line: int) -> void:
	queue_redraw()
	var target = _controls.get(line)
	_selected = target as Control if is_instance_valid(target) else null
	_highlight.visible = not interactive and is_instance_valid(_selected) and _selected.is_visible_in_tree()

func _process(_delta: float) -> void:
	if _highlight.visible and (not is_instance_valid(_selected) or not _selected.is_visible_in_tree()):
		_highlight.hide()
		queue_redraw()
	if _highlight.visible:
		var rect := _selected.get_global_rect()
		if guides and (_highlight.position != rect.position or _highlight.size != rect.size):
			queue_redraw()
		_highlight.position = rect.position
		_highlight.size = rect.size

func _scale_factor() -> float:
	return maxf(0.001, minf(size.x / viewport.size.x, size.y / viewport.size.y) * zoom)

func canvas_rect() -> Rect2:
	var scaled := Vector2(viewport.size) * _scale_factor()
	return Rect2((size - scaled) * 0.5 + pan, scaled)

func canvas_point(point: Vector2) -> Vector2:
	return (point - canvas_rect().position) / _scale_factor()

func fit() -> void:
	zoom = 1.0
	pan = Vector2.ZERO
	queue_redraw()

func _zoom_at(point: Vector2, factor: float) -> void:
	var anchor := canvas_point(point)
	zoom = clampf(zoom * factor, 0.15, 16.0)
	pan += point - (canvas_rect().position + anchor * _scale_factor())
	queue_redraw()

func _draw() -> void:
	var rect := canvas_rect()
	draw_texture_rect(viewport.get_texture(), rect, false)
	if interactive:
		return
	var accent := get_theme_color("accent_color", "Editor")
	for n in [4, 8, 12]:
		draw_line(rect.end - Vector2(n, 1), rect.end - Vector2(1, n), accent, 2)
	if guides and _highlight.visible and is_instance_valid(_selected):
		_draw_guides(rect, accent)
	if _resizing:
		draw_string(get_theme_default_font(), Vector2(8, 19), "%d × %d" % [viewport.size.x, viewport.size.y])

func _navigate(event: InputEventMouse) -> bool:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = event.pressed
			if event.double_click:
				fit()
			return true
		if not interactive and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			_zoom_at(event.position, 1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2)
			return true
		if event.button_index == MOUSE_BUTTON_LEFT:
			if _resizing and not event.pressed:
				_resizing = false
				queue_redraw()
				return true
			if not interactive and event.pressed and event.position.distance_to(canvas_rect().end) < 17:
				_resizing = true
				_resize_origin = canvas_rect().position
				_resize_scale = _scale_factor()
				return true
	if event is InputEventMouseMotion:
		mouse_default_cursor_shape = CURSOR_FDIAGSIZE if not interactive and event.position.distance_to(canvas_rect().end) < 17 else CURSOR_ARROW
		if _panning:
			pan += event.relative
			queue_redraw()
			return true
		if _resizing:
			viewport.size = Vector2i((event.position - _resize_origin) / _resize_scale).clamp(Vector2i(32, 32), Vector2i(4096, 4096))
			zoom = 1.0
			zoom = _resize_scale / _scale_factor()
			pan = _resize_origin - (size - canvas_rect().size) * 0.5
			queue_redraw()
			return true
	return false

func _gui_input(event: InputEvent) -> void:
	if not _root:
		return
	if not event is InputEventMouse:
		if interactive and event is InputEventKey:
			viewport.push_input(event.duplicate(), true)
			accept_event()
		return
	if _navigate(event):
		accept_event()
		return
	if not interactive and (not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT):
		return
	var canvas := Vector2(viewport.size)
	var point := canvas_point(event.position)
	if interactive:
		var mapped: InputEventMouse = event.duplicate()
		mapped.position = point
		mapped.global_position = point
		if mapped is InputEventMouseMotion:
			mapped.relative /= _scale_factor()
		if not _inside:
			viewport.notify_mouse_entered()
			_inside = true
		viewport.push_input(mapped, true)
		accept_event()
		return
	if not Rect2(Vector2.ZERO, canvas).has_point(point):
		return
	var hit := _pick(_root, point)
	if hit:
		var line = _controls.find_key(hit)
		if hit.has_meta(&"_gdui_line"):
			line = hit.get_meta(&"_gdui_line")
			_controls[line] = hit
		if line != null:
			picked.emit(line)
	accept_event()

func _pick(control: Control, point: Vector2) -> Control:
	if not control.is_visible_in_tree():
		return null
	var inside := Rect2(Vector2.ZERO, control.size).has_point(control.get_global_transform().affine_inverse() * point)
	if control.clip_contents and not inside:
		return null
	for index in range(control.get_child_count() - 1, -1, -1):
		var child := control.get_child(index) as Control
		if child:
			var found := _pick(child, point)
			if found:
				return found
	return control if inside and (_controls.values().has(control) or control.has_meta(&"_gdui_line")) else null

func _can_drop_data(_point: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.get("type") == "files" and data.get("files", []).size() == 1 and data.files[0].get_extension().to_lower() in ["gd", "cs", "tscn", "gdui", "ttf", "otf", "png", "svg", "jpg", "webp", "tres", "res"]

func _drop_data(point: Vector2, data: Variant) -> void:
	file_dropped.emit(data.files[0], point)

func measure() -> Dictionary:
	var parent := _selected.get_parent_control()
	var bounds := parent.get_global_rect() if parent else Rect2(Vector2.ZERO, viewport.size)
	var rect := _selected.get_global_rect()
	return {"rect": rect, "bounds": bounds, "min": _selected.get_combined_minimum_size(),
		"before": rect.position - bounds.position, "after": bounds.end - rect.end}

func _draw_guides(canvas: Rect2, color: Color) -> void:
	var info := measure()
	var scale_factor := _scale_factor()
	var rect := Rect2(canvas.position + info.rect.position * scale_factor, info.rect.size * scale_factor)
	var outer := Rect2(canvas.position + info.bounds.position * scale_factor, info.bounds.size * scale_factor)
	draw_rect(outer, color, false, 1)
	var mid := rect.get_center()
	for x in [Vector2(outer.position.x, rect.position.x), Vector2(rect.end.x, outer.end.x)]:
		draw_line(Vector2(x.x, mid.y), Vector2(x.y, mid.y), color, 2)
	for y in [Vector2(outer.position.y, rect.position.y), Vector2(rect.end.y, outer.end.y)]:
		draw_line(Vector2(mid.x, y.x), Vector2(mid.x, y.y), color, 2)
	draw_rect(Rect2(0, 0, size.x, 46), Color(0, 0, 0, 0.8))
	draw_string(get_theme_default_font(), Vector2(5, 16), "%d×%d  min %d×%d" % [info.rect.size.x, info.rect.size.y, info.min.x, info.min.y], HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	draw_string(get_theme_default_font(), Vector2(5, 37), "← %d  ↑ %d  → %d  ↓ %d" % [info.before.x, info.before.y, info.after.x, info.after.y], HORIZONTAL_ALIGNMENT_LEFT, -1, 13)

func capture(file: String) -> Error:
	if not _root or DisplayServer.get_name() == "headless":
		return ERR_UNAVAILABLE
	var selected := _selected
	var visible_before := _highlight.visible
	_highlight.hide()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	_highlight.visible = visible_before and not interactive and selected == _selected
	var image := viewport.get_texture().get_image()
	return image.save_png(file) if image and not image.is_empty() else ERR_CANT_CREATE
