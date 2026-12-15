@tool
extends EditorPlugin

const I18n = preload("i18n.gd")
const Studio = preload("editor/studio.gd")
const Importer = preload("importer.gd")

var studio: Studio
var importer: Importer
var dock: EditorDock
var menu: FileMenu

class FileMenu extends EditorContextMenuPlugin:
	signal requested(path: String)

	func _get_menu_options(data: Dictionary) -> void:
		var paths: PackedStringArray = data.get("selected_files", PackedStringArray())
		if paths.size() == 1 and paths[0].get_extension().to_lower() == "gdui":
			add_context_menu_item(I18n.text("Open in UI Studio"), func(_context): requested.emit(paths[0]))
		elif paths.size() == 1 and paths[0].get_extension().to_lower() == "tscn":
			add_context_menu_item(I18n.text("Convert to .gdui"), func(_context): requested.emit(paths[0]))

func _enter_tree() -> void:
	I18n.setup()
	importer = Importer.new()
	add_import_plugin(importer)
	dock = EditorDock.new()
	dock.title = "UI Studio"
	dock.layout_key = "GodotUIStudio"
	dock.icon_name = "Control"
	dock.default_slot = EditorDock.DOCK_SLOT_MAIN_SCREEN
	dock.available_layouts = EditorDock.DOCK_LAYOUT_MAIN_SCREEN | EditorDock.DOCK_LAYOUT_FLOATING
	studio = Studio.new()
	resource_saved.connect(_script_saved)
	dock.add_child(studio)
	add_dock(dock)
	menu = FileMenu.new()
	menu.requested.connect(_open_source)
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, menu)

func _exit_tree() -> void:
	remove_context_menu_plugin(menu)
	remove_import_plugin(importer)
	remove_dock(dock)
	dock.free()
	I18n.clear()

func _open_source(path: String) -> void:
	dock.make_visible()
	studio.open_document(path)

func _script_saved(resource: Resource) -> void:
	if resource is GDScript and is_instance_valid(studio):
		studio.workspace.sync(studio, resource.resource_path)

func _get_unsaved_status(for_scene: String) -> String:
	if for_scene == "" and studio and studio.any_dirty():
		return I18n.text("UI Studio has unsaved changes.")
	return ""

func _save_external_data() -> void:
	if studio:
		studio.preserve_changes()
