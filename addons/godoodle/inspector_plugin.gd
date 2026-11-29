@tool
extends EditorInspectorPlugin

signal edit_requested(path: String)

const BUTTON := preload("edit_button.tscn")


func _can_handle(object: Object) -> bool:
	return object is AnimatedSprite2D or object is AnimatedSprite3D or object is SpriteFrames


func _parse_begin(object: Object) -> void:
	var frames: SpriteFrames = object if object is SpriteFrames else object.get("sprite_frames")
	if frames == null:
		return
	var path := frames.resource_path
	var button: Button = BUTTON.instantiate()
	if path.is_empty() or path.contains("::"):
		button.disabled = true
		button.tooltip_text = "Save the SpriteFrames as its own file to edit it in Godoodle"
	button.pressed.connect(func() -> void: edit_requested.emit(path))
	add_custom_control(button)
