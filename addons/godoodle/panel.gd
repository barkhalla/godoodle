@tool
extends MarginContainer

signal saved(path: String)
signal add_to_scene_requested(path: String)
signal _answered(yes: bool)

const Document := preload("document.gd")
const Store := preload("store.gd")
const Gif := preload("gif.gd")
const Palette := preload("palette.gd")
const THUMB := preload("frame_thumb.tscn")
const SWATCH := preload("swatch.tscn")
const SAVE_FOLDER_SETTING := "godoodle/save_folder"
const PALETTE_SETTING := "godoodle/palette"
const DEFAULT_SAVE_FOLDER := "res://assets/doodles"

@export var max_import_frame := 1024
## GIFs are scaled up by a whole number until they are at least this many pixels.
@export var gif_min_size := 256
@export var max_sheet_size := 16384
## Palettes with more colours than this get smaller swatches.
@export var big_palette := 16
@export var big_palette_columns := 8
@export var small_swatch := Vector2(18, 18)

## Set by the plugin: takes a PNG path, returns its imported Texture2D.
var import_png := Callable()

var _doc: Document
var _dir := ""
var _path := ""
var _saving := false
var _import_image: Image
var _import_name := ""
var _default_colors := PackedColorArray()
var _palette_path := ""


func _ready() -> void:
	if _is_being_edited():
		return
	for swatch in %Palette.get_children():
		_default_colors.append(swatch.color)
	_apply_palette()
	ProjectSettings.settings_changed.connect(_apply_palette)
	_new_doodle()


func show_status(text: String) -> void:
	%Status.text = text


func is_dirty() -> bool:
	return _doc != null and _doc.dirty


func has_file() -> bool:
	return not _path.is_empty()


func doodle_name() -> String:
	return %NameEdit.text


func save(ask_before_overwrite := true) -> String:
	if _saving:
		return ""
	var title: String = %NameEdit.text.strip_edges().validate_filename()
	if title.is_empty():
		title = "doodle"
	%NameEdit.text = title
	var sheet := _doc.sheet_size()
	if maxi(sheet.x, sheet.y) > max_sheet_size:
		show_status("Too many frames for one sheet at this size (%d x %d px)" % [sheet.x, sheet.y])
		return ""
	var target := _dir.path_join(title + ".tres")
	if ask_before_overwrite and target != _path and FileAccess.file_exists(target):
		%OverwriteDialog.dialog_text = "%s already exists. Replace it?" % target
		%OverwriteDialog.popup_centered()
		if not await _answered:
			return ""
	_saving = true
	var path: String = await Store.save(_doc, _dir, title, import_png)
	_saving = false
	if path.is_empty():
		show_status("Could not save to %s" % _dir)
		return ""
	if path.ends_with(".tres"):
		_path = path
	show_status("Saved %s" % path)
	saved.emit(path)
	return path


func open(path: String) -> void:
	var doc := Store.open(path)
	if doc == null:
		show_status("%s has no frames to open" % path.get_file())
		return
	# Only overwrite files this tool wrote. Anything else is opened as a copy.
	if Store.is_doodle(path):
		%NameEdit.text = path.get_file().get_basename()
		_start(doc, path.get_base_dir(), path)
		show_status("Opened %s" % path)
	else:
		%NameEdit.text = _free_name(path.get_file().get_basename())
		_start(doc, _save_folder(), "")
		show_status("Opened a copy of %s" % path.get_file())


func request_open(path: String) -> void:
	if path != _path and await _discard_ok():
		open(path)


func _new_doodle() -> void:
	var pixels: int = %SizeOption.get_selected_id() if %SizeOption.selected >= 0 else 64
	%NameEdit.text = _free_name("doodle")
	var doc: Document = Document.create(Vector2i(pixels, pixels))
	doc.smooth = %Smooth.button_pressed
	_start(doc, _save_folder(), "")


func _start(doc: Document, dir: String, path: String) -> void:
	%Play.button_pressed = false
	_doc = doc
	_dir = dir
	_path = path
	%Smooth.set_pressed_no_signal(_doc.smooth)
	_doc.changed.connect(_refresh)
	%Canvas.document = _doc
	_refresh()


func _refresh() -> void:
	var count := _doc.frames.size()
	while %Frames.get_child_count() < count:
		var thumb := THUMB.instantiate()
		%Frames.add_child(thumb)
		thumb.pressed.connect(_on_thumb_pressed.bind(thumb))
		thumb.frame_dropped.connect(_on_frame_dropped)
	while %Frames.get_child_count() > count:
		var extra := %Frames.get_child(-1)
		%Frames.remove_child(extra)
		extra.queue_free()
	for i in count:
		%Frames.get_child(i).show_frame(i + 1, _doc.frames[i], _doc.marked.has(i), i == _doc.current)

	var listed: int = %SizeOption.get_item_index(_doc.size.x) if _doc.size.x == _doc.size.y else -1
	%SizeOption.select(listed)
	if listed < 0:
		%SizeOption.text = "%d x %d px" % [_doc.size.x, _doc.size.y]

	%AnimOption.clear()
	for entry in _doc.animations:
		%AnimOption.add_item(entry["name"])
	%AnimOption.select(_doc.animation)
	if not %AnimName.has_focus():
		%AnimName.text = _doc.animation_name
	%DeleteAnim.disabled = _doc.animations.size() <= 1
	%NewAnim.disabled = _doc.animations.size() >= Document.MAX_ANIMATIONS
	%Loop.set_pressed_no_signal(_doc.loop)
	%Fps.set_value_no_signal(_doc.fps)
	%Hold.set_value_no_signal(_doc.durations[_doc.current])

	%Undo.disabled = not _doc.can_undo()
	%Redo.disabled = not _doc.can_redo()
	var some := _doc.marked.size() < count
	%DeleteFrame.disabled = not some
	%MoveLeft.disabled = _doc.marked[0] == 0
	%MoveRight.disabled = _doc.marked[-1] == count - 1
	%AddFrame.disabled = count >= Document.MAX_FRAMES
	%CopyFrame.disabled = count + _doc.marked.size() > Document.MAX_FRAMES
	%SplitFrames.disabled = not some or _doc.animations.size() >= Document.MAX_ANIMATIONS


func _save_folder() -> String:
	return ProjectSettings.get_setting(SAVE_FOLDER_SETTING, DEFAULT_SAVE_FOLDER)


func _free_name(base: String) -> String:
	var title := base
	var number := 2
	var dir := _save_folder()
	while FileAccess.file_exists(dir.path_join(title + ".tres")) or FileAccess.file_exists(dir.path_join(title + ".png")):
		title = "%s_%d" % [base, number]
		number += 1
	return title


func _is_being_edited() -> bool:
	if not Engine.is_editor_hint():
		return false
	var edited := get_tree().edited_scene_root
	return edited != null and (edited == self or edited.is_ancestor_of(self))


func _discard_ok() -> bool:
	if not _doc.dirty:
		return true
	%DiscardDialog.popup_centered()
	return await _answered


func _on_dialog_answered(yes: bool) -> void:
	_answered.emit(yes)


func _on_new_pressed() -> void:
	if await _discard_ok():
		_new_doodle()
		show_status("New doodle")


func _on_open_pressed() -> void:
	if await _discard_ok():
		%OpenDialog.popup_centered_ratio(0.6)


func _on_save_pressed() -> void:
	save()


func _on_add_to_scene_pressed() -> void:
	var path: String = await save()
	if path.ends_with(".tres"):
		add_to_scene_requested.emit(path)


func _on_import_pressed() -> void:
	if await _discard_ok():
		%ImportDialog.popup_centered_ratio(0.6)


func _on_import_file_selected(path: String) -> void:
	_import_image = Image.new()
	if _import_image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		show_status("Could not read %s" % path.get_file())
		return
	_import_name = path.get_file().get_basename()
	%SliceAcross.value = 1
	%SliceDown.value = 1
	%SliceDialog.popup_centered()


func _on_slice_confirmed() -> void:
	var across := int(%SliceAcross.value)
	var down := int(%SliceDown.value)
	@warning_ignore("integer_division")
	var frame := Vector2i(_import_image.get_width() / across, _import_image.get_height() / down)
	if frame.x < 1 or frame.y < 1 or maxi(frame.x, frame.y) > max_import_frame:
		show_status("Frames of %d x %d px can't be imported (the limit is %d px)" % [frame.x, frame.y, max_import_frame])
		return
	var by_row: bool = %SliceRows.button_pressed
	var sources := []
	var images := []
	var wanted := 0
	for row in down:
		for column in across:
			images.append(_import_image.get_region(Rect2i(Vector2i(column, row) * frame, frame)))
		if by_row or row == down - 1:
			while not images.is_empty() and (images[-1] as Image).is_invisible():
				images.pop_back()
			if not images.is_empty():
				sources.append({"name": "row_%d" % (row + 1) if by_row else "default", "images": images})
				wanted += images.size()
			images = []
	var doc: Document = Document.from_animations(sources, %Smooth.button_pressed)
	if doc == null:
		show_status("%s has only empty frames" % _import_name)
		return
	%NameEdit.text = _free_name(_import_name)
	_start(doc, _save_folder(), "")
	_doc.dirty = true
	var count := _doc.total_frames()
	var summary := "Imported %d %s of %d x %d px" % [count, "frame" if count == 1 else "frames", frame.x, frame.y]
	if _doc.animations.size() > 1:
		summary += " in %d animations" % _doc.animations.size()
	var left_out := wanted - _doc.total_frames()
	if left_out > 0:
		summary += ". %d frames were left out: the limit is %d frames in each of %d animations" % [left_out, Document.MAX_FRAMES, Document.MAX_ANIMATIONS]
	show_status(summary)


func _on_gif_pressed() -> void:
	%GifDialog.current_file = "%s_%s.gif" % [doodle_name(), _doc.animation_name]
	%GifDialog.popup_centered_ratio(0.6)


func _on_gif_file_selected(path: String) -> void:
	_doc.drop()
	var delays: Array[float] = []
	for hold in _doc.durations:
		delays.append(hold / _doc.fps)
	var scale := clampi(ceili(float(gif_min_size) / maxi(_doc.size.x, _doc.size.y)), 1, 8)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		show_status("Could not write %s" % path)
		return
	file.store_buffer(Gif.encode(_doc.frames, delays, _doc.loop, scale))
	file.close()
	show_status("Exported %s" % path)


func _on_tool_pressed(tool: int) -> void:
	%Canvas.tool = tool


func _on_canvas_tool_requested(tool: int) -> void:
	var buttons: Array[Button] = [%Brush, %Eraser, %Fill, %Pick, %Select]
	buttons[tool].button_pressed = true
	%Canvas.tool = tool


func _on_size_changed(value: float) -> void:
	%Canvas.brush_size = int(value)
	%SizeLabel.text = "Size %d" % int(value)


func _on_size_option_selected(index: int) -> void:
	var pixels: int = %SizeOption.get_item_id(index)
	var smaller := pixels < maxi(_doc.size.x, _doc.size.y)
	%Play.button_pressed = false
	_doc.resize(Vector2i(pixels, pixels))
	show_status("Frames are now %d x %d px%s" % [pixels, pixels, ". Undo brings back what was cut off" if smaller else ""])


func _on_smooth_toggled(on: bool) -> void:
	_doc.smooth = on
	_doc.dirty = true
	%Canvas.queue_redraw()


func _on_color_changed(color: Color) -> void:
	%Canvas.color = color


func _on_color_picked(color: Color) -> void:
	%ColorButton.color = color
	%Canvas.color = color


func _apply_palette() -> void:
	var path: String = ProjectSettings.get_setting(PALETTE_SETTING, "")
	if path == _palette_path:
		return
	_palette_path = path
	%DefaultPalette.disabled = path.is_empty()
	var colors := _default_colors
	if not path.is_empty():
		colors = Palette.load_file(path)
		if colors.is_empty():
			show_status("No colours found in %s" % path)
			colors = _default_colors
	for old in %Palette.get_children():
		%Palette.remove_child(old)
		old.queue_free()
	var big := colors.size() > big_palette
	%Palette.columns = big_palette_columns if big else 4
	for color in colors:
		var swatch := SWATCH.instantiate()
		swatch.color = color
		swatch.tooltip_text = "#" + color.to_html(false)
		if big:
			swatch.custom_minimum_size = small_swatch
			swatch.inset = 1.0
		swatch.picked.connect(_on_color_picked)
		%Palette.add_child(swatch)


func _on_load_palette_pressed() -> void:
	%PaletteDialog.popup_centered_ratio(0.6)


func _on_palette_file_selected(path: String) -> void:
	var colors := Palette.load_file(path)
	if colors.is_empty():
		show_status("No colours found in %s" % path.get_file())
		return
	var local := ProjectSettings.localize_path(path)
	if not local.begins_with("res://"):
		local = _save_folder().path_join("palettes").path_join(path.get_file())
		DirAccess.make_dir_recursive_absolute(local.get_base_dir())
		if DirAccess.copy_absolute(path, local) != OK:
			show_status("Could not copy the palette to %s" % local)
			return
		if Engine.is_editor_hint():
			EditorInterface.get_resource_filesystem().scan()
	_set_palette(local)
	show_status("Palette %s: %d colours" % [local.get_file(), colors.size()])


func _on_default_palette_pressed() -> void:
	_set_palette("")
	show_status("Default colours")


func _set_palette(path: String) -> void:
	ProjectSettings.set_setting(PALETTE_SETTING, path)
	ProjectSettings.save()
	_apply_palette()


func _on_onion_toggled(on: bool) -> void:
	%Canvas.onion = on


func _on_pressure_toggled(on: bool) -> void:
	%Canvas.pressure = on


func _on_undo_pressed() -> void:
	_doc.undo()


func _on_redo_pressed() -> void:
	_doc.redo()


func _on_clear_pressed() -> void:
	_doc.clear_frame()


func _on_zoom_pressed(steps: int) -> void:
	%Canvas.zoom_by(steps, %Canvas.size / 2.0)


func _on_fit_pressed() -> void:
	%Canvas.fit_view()


func _on_canvas_view_changed() -> void:
	%ZoomLabel.text = "%d%%" % roundi(%Canvas.zoom * 100.0)


func _on_animation_selected(index: int) -> void:
	%Play.button_pressed = false
	_doc.select_animation(index)


func _on_new_animation_pressed() -> void:
	%Play.button_pressed = false
	_doc.add_animation()


func _on_delete_animation_pressed() -> void:
	%Play.button_pressed = false
	_doc.delete_animation()


func _on_animation_renamed(_text := "") -> void:
	if not _doc.rename_animation(%AnimName.text):
		%AnimName.text = _doc.animation_name
	%AnimName.release_focus()


func _on_loop_toggled(on: bool) -> void:
	_doc.set_loop(on)


func _on_play_toggled(on: bool) -> void:
	if on:
		%Canvas.preview_index = _doc.current
		_wait_for_frame()
	else:
		%PlayTimer.stop()
		%Canvas.preview_index = -1


func _on_play_timer_timeout() -> void:
	var next: int = %Canvas.preview_index + 1
	if next >= _doc.frames.size():
		if not _doc.loop:
			%Play.button_pressed = false
			return
		next = 0
	%Canvas.preview_index = next
	_wait_for_frame()


func _wait_for_frame() -> void:
	%PlayTimer.start(_doc.durations[%Canvas.preview_index] / _doc.fps)


func _on_fps_changed(value: float) -> void:
	_doc.set_fps(value)


func _on_hold_changed(value: float) -> void:
	_doc.set_duration(value)


func _on_add_frame_pressed() -> void:
	_doc.add_frame()


func _on_copy_frame_pressed() -> void:
	_doc.add_frame(true)


func _on_delete_frame_pressed() -> void:
	_doc.delete_frame()


func _on_move_frame_pressed(step: int) -> void:
	_doc.move_frame(step)


func _on_split_frames_pressed() -> void:
	%Play.button_pressed = false
	if _doc.split_to_animation():
		%AnimName.grab_focus()
		%AnimName.select_all()
		show_status("Type a name for the new animation")


func _on_thumb_pressed(thumb: Button) -> void:
	var toggle := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)
	_doc.select(thumb.get_index(), Input.is_key_pressed(KEY_SHIFT), toggle)


func _on_frame_dropped(from: int, to: int) -> void:
	if not _doc.marked.has(from):
		_doc.select(from)
	_doc.move_marked_to(to)
