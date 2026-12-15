@tool
extends RefCounted

const I18n = preload("../i18n.gd")
const Document = preload("../language/document.gd")
const CACHE := "res://.godot/ui_studio/"
const SECTION := "ui_studio"
const KEY := "script_buffers"

var _settings := EditorInterface.get_editor_settings()
var _buffers: Dictionary = _settings.get_project_metadata(SECTION, KEY, {})
var _watch := {}
var _reported := {}

# A real .gd gives Godot's script editor its normal language services and save action.
# Only the source block, never the cache path, enters an imported or exported scene.
func edit(file: String, block: Dictionary) -> String:
	if not block.indent:
		return I18n.text("Fix the script indentation before opening it.")
	var digest: String = block.source.sha256_text()
	var path := ""
	for key in _buffers:
		var entry: Dictionary = _buffers[key]
		if entry.file == file and entry.id == block.id and entry.digest == digest and FileAccess.file_exists(key):
			path = key
			break
	if not path:
		var base := CACHE + (file + ":" + str(block.id) + ":" + digest).sha256_text().left(24)
		var folder := base
		var version := 1
		# Undo or a branch switch can bring an earlier script revision back.
		while FileAccess.file_exists(folder.path_join(block.id + ".gd")):
			version += 1
			folder = base + "_" + str(version)
		if DirAccess.make_dir_recursive_absolute(folder) != OK:
			return I18n.text("Could not create the working directory.")
		path = folder.path_join(block.id + ".gd")
		var buffer := FileAccess.open(path, FileAccess.WRITE)
		if not buffer or not buffer.store_string(block.source):
			return I18n.text("Could not save the working file %s") % path
		buffer.close()
		_buffers[path] = {"file": file, "id": block.id, "digest": digest}
		_settings.set_project_metadata(SECTION, KEY, _buffers)
	_watch[path] = true
	var script := load(path) as GDScript
	if not script:
		return I18n.text("Cannot open script %s") % path
	open_script(script)
	return ""

static func open_script(script: Script) -> void:
	EditorInterface.edit_script(script)
	if EditorInterface.get_script_editor().get_current_script() == script:
		EditorInterface.set_main_screen_editor("Script")

func poll(studio) -> void:
	for path in _watch:
		sync(studio, path)

func sync(studio, path: String) -> void:
	if not path.begins_with(CACHE) or not _buffers.has(path) or not FileAccess.file_exists(path):
		return
	var entry: Dictionary = _buffers[path]
	var body := FileAccess.get_file_as_string(path).replace("\r\n", "\n")
	if not body.ends_with("\n"):
		body += "\n"
	var digest := body.sha256_text()
	if digest == entry.digest:
		return
	var file: String = entry.file
	if not file.begins_with("res://") or file.simplify_path() != file or file.get_extension() != "gdui":
		return
	var active: bool = file == studio.path
	var disk := FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else ""
	var source: String = studio.code.text if active else disk.replace("\r\n", "\n")
	var doc := Document.new()
	doc.parse(source)
	var block: Dictionary = doc.scripts.get(entry.id, {})
	if doc.error or not block or (not active and studio.dirty_file(file)) or not body.strip_edges() or block.source.sha256_text() not in [entry.digest, digest] or (active and studio.baseline != disk):
		var warning := I18n.text("Could not merge changes automatically. Your edits are in the working file %s → %s") % [path, file]
		if _reported.get(path) != digest:
			if not active or not studio.is_visible_in_tree():
				push_warning(warning)
			_reported[path] = digest
		if active:
			studio.status.text = warning
		return
	if block.source != body:
		var replacement := Document.indent_script(body, block.indent)
		var lines := source.split("\n")
		if active:
			var clean: bool = not studio.is_dirty()
			var pos: Vector2i = studio.code._cursor()
			if block.line == block.last:
				var end := lines[block.line].length()
				studio._replace(block.line, end, block.line, end, "\n" + replacement)
			else:
				studio._replace(block.line + 1, 0, block.last, lines[block.last].length(), replacement)
			if pos.y > block.last:
				pos.y += replacement.count("\n") + 1 - (block.last - block.line)
			studio.code._go_to(pos, false)
			if clean:
				studio.save_document()
			else:
				studio._refresh()
		else:
			var updated := "\n".join(lines.slice(0, block.line + 1)) + "\n" + replacement
			if block.last + 1 < lines.size():
				updated += "\n" + "\n".join(lines.slice(block.last + 1))
			if not studio._write(file, updated.replace("\n", "\r\n") if disk.contains("\r\n") else updated):
				return
	entry.digest = digest
	_reported.erase(path)
	_settings.set_project_metadata(SECTION, KEY, _buffers)
