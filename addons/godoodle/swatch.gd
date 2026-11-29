@tool
extends Button

signal picked(color: Color)

@export var color := Color.BLACK:
	set(value):
		color = value
		queue_redraw()
@export var inset := 3.0


func _draw() -> void:
	draw_rect(Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0), color)


func _pressed() -> void:
	picked.emit(color)
