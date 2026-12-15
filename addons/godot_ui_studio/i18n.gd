@tool
extends RefCounted

const DIRECTORY := "res://addons/godot_ui_studio/translations/"
static var _domain: TranslationDomain

static func setup() -> void:
	# Keep editor messages isolated from the project and all preview domains.
	clear()
	var locale := TranslationServer.get_tool_locale()
	var language := locale.get_slice("_", 0)
	var path := DIRECTORY + language + ".po"
	if language == "en" or not ResourceLoader.exists(path):
		return
	var catalog := load(path) as Translation
	if catalog:
		_domain = TranslationDomain.new()
		_domain.set_locale_override(locale)
		_domain.add_translation(catalog)

static func clear() -> void:
	_domain = null

static func text(message: String) -> String:
	return String(_domain.translate(message)) if _domain else message
