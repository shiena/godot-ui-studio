@tool
extends TextureRect

signal picked(line: int)

var viewport := SubViewport.new()
var _highlight := ReferenceRect.new()
var _root: Control
var _controls := {}
var _selected: Control
var interactive := false
var _inside := false

func _ready() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	custom_minimum_size = Vector2(180, 110)
	size_flags_vertical = SIZE_EXPAND_FILL
	viewport.size = Vector2i(640, 360)
	viewport.disable_3d = true
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	add_child(viewport)
	mouse_exited.connect(_leave)
	texture = viewport.get_texture()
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

func display(root: Control, controls: Dictionary) -> void:
	_selected = null
	_highlight.hide()
	if _root:
		viewport.remove_child(_root)
		_root.queue_free()
	_root = root
	_controls = controls
	viewport.add_child(root)

func select(line: int) -> void:
	var target = _controls.get(line)
	_selected = target as Control if is_instance_valid(target) else null
	_highlight.visible = not interactive and is_instance_valid(_selected) and _selected.is_visible_in_tree()

func _process(_delta: float) -> void:
	if is_instance_valid(_selected) and _highlight.visible:
		var rect := _selected.get_global_rect()
		_highlight.position = rect.position
		_highlight.size = rect.size

func _gui_input(event: InputEvent) -> void:
	if not _root:
		return
	if not event is InputEventMouse:
		if interactive and event is InputEventKey:
			viewport.push_input(event.duplicate(), true)
			accept_event()
		return
	if not interactive and (not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT):
		return
	var canvas := Vector2(viewport.size)
	var zoom := minf(size.x / canvas.x, size.y / canvas.y)
	if zoom <= 0:
		return
	var point: Vector2 = (event.position - (size - canvas * zoom) / 2) / zoom
	if interactive:
		var mapped: InputEventMouse = event.duplicate()
		mapped.position = point
		mapped.global_position = point
		if mapped is InputEventMouseMotion:
			mapped.relative /= zoom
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
