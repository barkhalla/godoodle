@tool
extends Button

signal frame_dropped(from: int, to: int)

const DRAG_KEY := "godoodle_frame"

@export var drag_preview_size := Vector2(48, 48)
## How strong the bar under a selected frame is when it is not the one being edited.
@export_range(0.0, 1.0) var selected_bar_alpha := 0.4

var _image: Image


func show_frame(number: int, image: Image, marked: bool, is_current: bool) -> void:
	%Number.text = str(number)
	# The current frame can be painted in place, so its picture is always refreshed.
	if image != _image or is_current:
		_image = image
		%Picture.texture = ImageTexture.create_from_image(image)
	%Current.visible = marked
	%Current.modulate.a = 1.0 if is_current else selected_bar_alpha
	set_pressed_no_signal(marked)


func _get_drag_data(_at: Vector2) -> Variant:
	var preview: TextureRect = %Picture.duplicate()
	preview.set_anchors_preset(Control.PRESET_TOP_LEFT)
	preview.size = drag_preview_size
	set_drag_preview(preview)
	return {DRAG_KEY: get_index()}


func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has(DRAG_KEY)


func _drop_data(at: Vector2, data: Variant) -> void:
	frame_dropped.emit(data[DRAG_KEY], get_index() + (1 if at.x > size.x / 2.0 else 0))
