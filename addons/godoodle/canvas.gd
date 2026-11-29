@tool
extends Control

signal tool_requested(tool: int)
signal color_picked(color: Color)
signal view_changed

enum Tool { BRUSH, ERASER, FILL, PICK, SELECT }

const Document := preload("document.gd")
const ZOOMS: Array[float] = [0.25, 0.5, 1.0, 2.0, 3.0, 4.0, 6.0, 8.0, 12.0, 16.0, 24.0, 32.0, 48.0, 64.0]

@export var onion_color := Color(1, 1, 1, 0.3)
@export var border_color := Color(0, 0, 0, 0.6)
@export var cursor_color := Color(1, 1, 1, 0.9)
## How quickly a smooth line follows the pointer. Lower is steadier and lags more.
@export_range(0.05, 1.0) var smoothing := 0.4
@export var pan_gesture_speed := 12.0
@export var magnify_step := 1.15

var document: Document: set = set_document
var tool := Tool.BRUSH:
	set(value):
		tool = value
		queue_redraw()
var color := Color.BLACK
var brush_size := 3
var onion := true:
	set(value):
		onion = value
		queue_redraw()
var pressure := false
var preview_index := -1:
	set(value):
		preview_index = value
		refresh()
var zoom := 1.0

var _checker: Texture2D
var _texture: ImageTexture
var _onion_texture: ImageTexture
var _floating_texture: ImageTexture
var _pan := Vector2.ZERO
var _fit := true
var _panning := false
var _magnify := 1.0
var _drawing := false
var _ink := Color.BLACK
var _last := Vector2i.ZERO
var _smooth_at := Vector2.ZERO
var _hover := Vector2(-1, -1)
var _selecting := false
var _select_from := Vector2i.ZERO
var _drag_area := Rect2i()
var _moving := false
var _grab := Vector2i.ZERO
var _shown_size := Vector2i.ZERO


func _ready() -> void:
	# Loaded here, not preloaded, so the script still compiles before the first import.
	_checker = load("res://addons/godoodle/checker.png")


func set_document(value: Document) -> void:
	if document and document.changed.is_connected(refresh):
		document.changed.disconnect(refresh)
	document = value
	_drawing = false
	_selecting = false
	_moving = false
	if document:
		document.changed.connect(refresh)
		fit_view()
	refresh()


func refresh() -> void:
	if document == null:
		return
	if document.size != _shown_size:
		_shown_size = document.size
		fit_view()
	var playing := preview_index >= 0
	var shown := clampi(preview_index, 0, document.frames.size() - 1) if playing else document.current
	_texture = _show(_texture, document.frames[shown])
	if playing or document.current == 0:
		_onion_texture = null
	else:
		_onion_texture = _show(_onion_texture, document.frames[document.current - 1])
	_floating_texture = ImageTexture.create_from_image(document.floating) if document.floating and not playing else null
	queue_redraw()


func fit_view() -> void:
	if document == null:
		return
	_fit = true
	_pan = Vector2.ZERO
	var frame := Vector2(document.size)
	var room := minf(size.x / frame.x, size.y / frame.y)
	zoom = ZOOMS[0]
	for level in ZOOMS:
		if level <= room:
			zoom = level
	view_changed.emit()
	queue_redraw()


func zoom_by(steps: int, anchor: Vector2) -> void:
	if document == null:
		return
	var level := clampi(ZOOMS.find(zoom) + steps, 0, ZOOMS.size() - 1)
	if ZOOMS[level] == zoom:
		return
	var kept := _position_at(anchor)
	zoom = ZOOMS[level]
	_fit = false
	_pan = anchor - kept * zoom - (size - Vector2(document.size) * zoom) / 2.0
	view_changed.emit()
	queue_redraw()


func _show(texture: ImageTexture, image: Image) -> ImageTexture:
	if texture and Vector2i(texture.get_size()) == image.get_size():
		texture.update(image)
		return texture
	return ImageTexture.create_from_image(image)


func _origin() -> Vector2:
	return ((size - Vector2(document.size) * zoom) / 2.0 + _pan).floor()


func _position_at(at: Vector2) -> Vector2:
	return (at - _origin()) / zoom


func _on_canvas(area: Rect2i) -> Rect2:
	return Rect2(_origin() + Vector2(area.position) * zoom, Vector2(area.size) * zoom)


func _draw() -> void:
	if document == null or _texture == null:
		return
	var frame := _on_canvas(Rect2i(Vector2i.ZERO, document.size))
	draw_texture_rect(_checker, frame, true)
	if onion and _onion_texture:
		draw_texture_rect(_onion_texture, frame, false, onion_color)
	draw_texture_rect(_texture, frame, false)
	if _floating_texture:
		draw_texture_rect(_floating_texture, _on_canvas(Rect2i(document.floating_at, document.floating.get_size())), false)
	draw_rect(frame.grow(1.0), border_color, false, 1.0)

	var marked := _drag_area if _selecting else document.selection
	if marked.has_area() and preview_index < 0:
		draw_rect(_on_canvas(marked), border_color, false, 3.0)
		draw_rect(_on_canvas(marked), cursor_color, false, 1.0)

	var painting := tool == Tool.BRUSH or tool == Tool.ERASER
	if not painting or preview_index >= 0 or not Rect2(Vector2.ZERO, document.size).has_point(_hover):
		return
	if document.smooth:
		var center := _origin() + _hover * zoom
		var radius := maxf(brush_size * zoom / 2.0, 1.0)
		draw_arc(center, radius, 0.0, TAU, 32, border_color, 3.0)
		draw_arc(center, radius, 0.0, TAU, 32, cursor_color, 1.0)
	else:
		var corner := Vector2i(_hover.floor()) - Vector2i(floori(brush_size / 2.0), floori(brush_size / 2.0))
		var outline := _on_canvas(Rect2i(corner, Vector2i(brush_size, brush_size)))
		draw_rect(outline, border_color, false, 3.0)
		draw_rect(outline, cursor_color, false, 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = Vector2(-1, -1)
		queue_redraw()
	elif what == NOTIFICATION_RESIZED and _fit:
		fit_view()


func _gui_input(event: InputEvent) -> void:
	if document == null:
		return
	if event is InputEventMouseButton:
		_mouse_button(event)
	elif event is InputEventMouseMotion:
		_mouse_motion(event)
	elif event is InputEventPanGesture:
		if event.is_command_or_control_pressed():
			zoom_by(-signi(roundi(event.delta.y)), event.position)
		else:
			_pan -= event.delta * pan_gesture_speed
			_fit = false
			queue_redraw()
		accept_event()
	elif event is InputEventMagnifyGesture:
		_magnify *= event.factor
		if _magnify > magnify_step or _magnify < 1.0 / magnify_step:
			zoom_by(1 if _magnify > 1.0 else -1, event.position)
			_magnify = 1.0
		accept_event()
	elif event is InputEventKey and event.pressed:
		_key(event)


func _mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				zoom_by(1, event.position)
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				zoom_by(-1, event.position)
		MOUSE_BUTTON_MIDDLE:
			_panning = event.pressed
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			if not event.pressed:
				_panning = false
				_release(event)
			else:
				grab_focus()
				if event.button_index == MOUSE_BUTTON_LEFT and Input.is_key_pressed(KEY_SPACE):
					_panning = true
				else:
					_press(event)
		_:
			return
	accept_event()


func _press(event: InputEventMouseButton) -> void:
	if preview_index >= 0 or _drawing:
		return
	var at := _position_at(event.position)
	var pixel := Vector2i(at.floor())
	var erasing := tool == Tool.ERASER or event.button_index == MOUSE_BUTTON_RIGHT
	if not erasing:
		if tool == Tool.PICK or event.alt_pressed:
			_pick(pixel)
			return
		if tool == Tool.FILL:
			document.fill(pixel, color)
			return
		if tool == Tool.SELECT:
			_press_select(pixel)
			return
	document.begin_stroke()
	_drawing = true
	_ink = Document.CLEAR if erasing else color
	_last = pixel
	_smooth_at = at
	# A click has no pressure yet, so a pressure stroke starts thin.
	if document.smooth:
		document.draw_smooth(at, at, _ink, 1.0 if pressure else float(brush_size))
	else:
		document.stamp(pixel, _ink, 1 if pressure else brush_size)
	_texture.update(document.frames[document.current])
	queue_redraw()


func _press_select(pixel: Vector2i) -> void:
	if document.selection.has_point(pixel):
		document.lift()
		_moving = true
		_grab = pixel - document.floating_at
		refresh()
	else:
		document.deselect()
		_selecting = true
		_select_from = pixel
		_drag_area = Rect2i()
		queue_redraw()


func _mouse_motion(event: InputEventMouseMotion) -> void:
	if _panning:
		_pan += event.relative
		_fit = false
		queue_redraw()
		return
	_hover = _position_at(event.position)
	var pixel := Vector2i(_hover.floor())
	if _drawing:
		if document.smooth:
			var next := _smooth_at.lerp(_hover, smoothing)
			document.draw_smooth(_smooth_at, next, _ink, _width(event.pressure))
			_smooth_at = next
		else:
			document.draw_line(_last, pixel, _ink, roundi(_width(event.pressure)))
			_last = pixel
		_texture.update(document.frames[document.current])
	elif _moving:
		document.move_floating(pixel - _grab)
	elif _selecting:
		var low := Vector2i(mini(_select_from.x, pixel.x), mini(_select_from.y, pixel.y))
		var high := Vector2i(maxi(_select_from.x, pixel.x), maxi(_select_from.y, pixel.y))
		_drag_area = Rect2i(low, high - low + Vector2i.ONE) if low != high else Rect2i()
	queue_redraw()


func _release(event: InputEventMouseButton) -> void:
	if _drawing:
		_drawing = false
		if document.smooth:
			document.draw_smooth(_smooth_at, _position_at(event.position), _ink, float(brush_size) if not pressure else 1.0)
		document.end_stroke()
	if _selecting:
		_selecting = false
		document.set_selection(_drag_area)
	_moving = false
	queue_redraw()


func _pick(pixel: Vector2i) -> void:
	if not Rect2i(Vector2i.ZERO, document.size).has_point(pixel):
		return
	var found := document.frames[document.current].get_pixelv(pixel)
	if found.a > 0.0:
		color_picked.emit(Color(found, 1.0))


func _width(pen_pressure: float) -> float:
	if pressure and pen_pressure > 0.0:
		return maxf(1.0, brush_size * pen_pressure)
	return float(brush_size)


func _key(event: InputEventKey) -> void:
	if _drawing:
		return
	if event.is_command_or_control_pressed():
		match event.keycode:
			KEY_Z:
				if event.shift_pressed:
					document.redo()
				else:
					document.undo()
			KEY_C:
				document.copy()
			KEY_X:
				document.copy()
				document.delete_selection()
			KEY_V:
				if document.paste():
					tool_requested.emit(Tool.SELECT)
			KEY_A:
				document.select_all()
				tool_requested.emit(Tool.SELECT)
			_:
				return
	else:
		match event.keycode:
			KEY_B:
				tool_requested.emit(Tool.BRUSH)
			KEY_E:
				tool_requested.emit(Tool.ERASER)
			KEY_G:
				tool_requested.emit(Tool.FILL)
			KEY_I:
				tool_requested.emit(Tool.PICK)
			KEY_M:
				tool_requested.emit(Tool.SELECT)
			KEY_LEFT:
				document.select(document.current - 1, event.shift_pressed)
			KEY_RIGHT:
				document.select(document.current + 1, event.shift_pressed)
			KEY_DELETE, KEY_BACKSPACE:
				document.delete_selection()
			KEY_ESCAPE:
				document.deselect()
			KEY_EQUAL, KEY_PLUS:
				zoom_by(1, size / 2.0)
			KEY_MINUS:
				zoom_by(-1, size / 2.0)
			_:
				return
	queue_redraw()
	accept_event()
