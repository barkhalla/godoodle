@tool
extends EditorPlugin

const Store := preload("store.gd")
const PANEL := preload("panel.tscn")
const InspectorPlugin := preload("inspector_plugin.gd")
const SCREEN := "Godoodle"
const IMPORT_WAIT_FRAMES := 600
const SETTINGS := {
	"godoodle/save_folder": ["res://assets/doodles", TYPE_STRING, PROPERTY_HINT_DIR],
	"godoodle/palette": ["", TYPE_STRING, PROPERTY_HINT_FILE, "*.hex,*.gpl,*.pal,*.txt,*.png"],
}

var _panel: Control
var _inspector: EditorInspectorPlugin
var _closing := false


func _enter_tree() -> void:
	for setting: String in SETTINGS:
		var spec: Array = SETTINGS[setting]
		if not ProjectSettings.has_setting(setting):
			ProjectSettings.set_setting(setting, spec[0])
		ProjectSettings.set_initial_value(setting, spec[0])
		ProjectSettings.add_property_info({"name": setting, "type": spec[1], "hint": spec[2], "hint_string": spec[3] if spec.size() > 3 else ""})

	_panel = PANEL.instantiate()
	_panel.import_png = _import_png
	_panel.saved.connect(_on_saved)
	_panel.add_to_scene_requested.connect(_add_to_scene)
	EditorInterface.get_editor_main_screen().add_child(_panel)
	_make_visible(false)

	_inspector = InspectorPlugin.new()
	_inspector.edit_requested.connect(_open_doodle)
	add_inspector_plugin(_inspector)


func _exit_tree() -> void:
	remove_inspector_plugin(_inspector)
	if _panel:
		_panel.queue_free()


func _has_main_screen() -> bool:
	return true


func _make_visible(visible: bool) -> void:
	if _panel:
		_panel.visible = visible


func _get_plugin_name() -> String:
	return SCREEN


func _get_plugin_icon() -> Texture2D:
	# Drawn at the editor scale, which an imported SVG doesn't follow.
	var image := Image.new()
	image.load_svg_from_string(FileAccess.get_file_as_string("res://addons/godoodle/icon.svg"), EditorInterface.get_editor_scale())
	return ImageTexture.create_from_image(image)


func _get_unsaved_status(for_scene: String) -> String:
	if not for_scene.is_empty() or not _panel.is_dirty():
		return ""
	_closing = true
	return "Save changes to the doodle \"%s\" before closing?" % _panel.doodle_name()


# Also runs on every scene save and before the game starts, so a doodle that was never
# saved is only written when the editor is closing.
func _save_external_data() -> void:
	if _panel and _panel.is_dirty() and (_panel.has_file() or _closing):
		_panel.save(false)
	_closing = false


func _open_doodle(path: String) -> void:
	EditorInterface.set_main_screen_editor(SCREEN)
	_panel.request_open(path)


# A file in a folder the editor has not seen yet needs a scan before it can be imported.
func _import_png(path: String) -> Texture2D:
	var files := EditorInterface.get_resource_filesystem()
	files.update_file(path)
	if files.get_file_type(path).is_empty():
		files.scan()
		var frames_left := IMPORT_WAIT_FRAMES
		while frames_left > 0 and (files.is_scanning() or not ResourceLoader.exists(path)):
			await get_tree().process_frame
			frames_left -= 1
	else:
		files.reimport_files(PackedStringArray([path]))
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


func _on_saved(path: String) -> void:
	EditorInterface.get_resource_filesystem().update_file(path)


func _add_to_scene(path: String) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		_panel.show_status("Saved. Open a scene first to add the doodle to it.")
		return
	var selected := EditorInterface.get_selection().get_selected_nodes()
	var parent: Node = selected[0] if selected.size() == 1 else root
	var sprite := _make_sprite(load(path), parent is Node3D)
	sprite.name = path.get_file().get_basename().to_pascal_case()

	var history := get_undo_redo()
	history.create_action("Add doodle")
	history.add_do_method(parent, "add_child", sprite, true)
	history.add_do_method(sprite, "set_owner", root)
	history.add_do_reference(sprite)
	history.add_undo_method(parent, "remove_child", sprite)
	history.commit_action()

	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(sprite)
	EditorInterface.set_main_screen_editor("3D" if sprite is Node3D else "2D")


func _make_sprite(frames: SpriteFrames, in_3d: bool) -> Node:
	var smooth := Store.is_smooth(frames)
	var first := StringName(frames.get_animation_names()[0])
	if in_3d:
		var cutout := AnimatedSprite3D.new()
		cutout.sprite_frames = frames
		cutout.animation = first
		cutout.autoplay = first
		cutout.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		cutout.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR if smooth else BaseMaterial3D.TEXTURE_FILTER_NEAREST
		cutout.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
		cutout.shaded = true
		return cutout
	var sprite := AnimatedSprite2D.new()
	sprite.sprite_frames = frames
	sprite.animation = first
	sprite.autoplay = first
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if smooth else CanvasItem.TEXTURE_FILTER_NEAREST
	return sprite
