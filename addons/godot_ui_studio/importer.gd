@tool
extends EditorImportPlugin

const I18n = preload("i18n.gd")
const Compiler = preload("language/compiler.gd")

func _get_importer_name() -> String:
	return "godot_ui_studio.scene"

func _get_visible_name() -> String:
	return "Godot UI Studio"

func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray(["gdui"])

func _get_save_extension() -> String:
	return "scn"

func _get_resource_type() -> String:
	return "PackedScene"

func _get_import_order() -> int:
	return ResourceImporter.IMPORT_ORDER_SCENE

func _get_preset_count() -> int:
	return 1

func _get_preset_name(_index: int) -> String:
	return I18n.text("Default")

func _get_import_options(_path: String, _index: int) -> Array[Dictionary]:
	return []

func _get_option_visibility(_path: String, _name: StringName, _options: Dictionary) -> bool:
	return true

func _import(source_file: String, save_path: String, _options: Dictionary, _variants: Array[String], _generated: Array[String]) -> Error:
	var file := FileAccess.open(source_file, FileAccess.READ)
	if not file:
		return FileAccess.get_open_error()
	var compiler := Compiler.new()
	var scene := compiler.pack(file.get_as_text())
	if not scene:
		push_error("%s:%d: %s" % [source_file, compiler.doc.error_line + 1, compiler.doc.error])
		return ERR_PARSE_ERROR
	return ResourceSaver.save(scene, save_path + ".scn")
