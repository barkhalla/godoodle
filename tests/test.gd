extends Node
## Headless checks of the doodle rules. Prints "GODOODLE: OK" on success.

const Document := preload("res://addons/godoodle/document.gd")
const Gif := preload("res://addons/godoodle/gif.gd")
const Palette := preload("res://addons/godoodle/palette.gd")
const INK := Color(1, 0, 0, 1)

var _failed := 0


func _ready() -> void:
	_painting()
	_smooth_lines()
	_frames_and_undo()
	_selection()
	_several_frames()
	_animations_and_sheet()
	_gif()
	_palettes()
	_resize()
	print("GODOODLE: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	get_tree().quit(1 if _failed else 0)


func _painting() -> void:
	var doc: Document = Document.create(Vector2i(16, 16))
	doc.begin_stroke()
	doc.draw_line(Vector2i(2, 2), Vector2i(12, 2), INK, 1)
	doc.end_stroke()
	_check(doc.frames[0].get_pixel(7, 2) == INK, "a line paints the pixels between its ends")
	_check(doc.frames[0].get_pixel(7, 3).a == 0.0, "a 1 px line stays 1 px wide")
	doc.begin_stroke()
	doc.draw_line(Vector2i(-5, 8), Vector2i(30, 8), INK, 4)
	doc.end_stroke()
	_check(doc.frames[0].get_pixel(0, 8) == INK, "a stroke that leaves the frame is clipped")
	_check(doc.fill(Vector2i(8, 12), Color.BLUE), "fill paints an empty area")
	_check(doc.frames[0].get_pixel(15, 15) == Color.BLUE, "fill reaches the corner")
	_check(doc.frames[0].get_pixel(8, 0).a == 0.0, "fill stops at the line")
	_check(not doc.fill(Vector2i(8, 12), Color.BLUE), "filling with the same colour changes nothing")
	doc.undo()
	_check(doc.frames[0].get_pixel(15, 15).a == 0.0, "undo takes the fill back")
	doc.redo()
	_check(doc.frames[0].get_pixel(15, 15) == Color.BLUE, "redo brings it back")


func _smooth_lines() -> void:
	var doc: Document = Document.create(Vector2i(32, 32))
	doc.smooth = true
	doc.begin_stroke()
	for i in 24:
		var from := Vector2(16, 16) + Vector2.from_angle(TAU * i / 24.0) * 10.0
		var to := Vector2(16, 16) + Vector2.from_angle(TAU * (i + 1) / 24.0) * 10.0
		doc.draw_smooth(from, to, Color.BLACK, 3.0)
	doc.end_stroke()
	var soft := 0
	for y in 32:
		for x in 32:
			var alpha := doc.frames[0].get_pixel(x, y).a
			if alpha > 0.05 and alpha < 0.95:
				soft += 1
	_check(soft > 20, "a smooth line has soft edge pixels")
	_check(doc.frames[0].get_pixel(26, 16).a > 0.95, "a smooth line is solid in the middle")
	doc.fill(Vector2i(16, 16), INK)
	var holes := 0
	for y in 32:
		for x in 32:
			if Vector2(x + 0.5, y + 0.5).distance_to(Vector2(16, 16)) < 9.5 and doc.frames[0].get_pixel(x, y).a < 0.99:
				holes += 1
	_check(holes == 0, "fill leaves no see-through ring inside a smooth outline")
	_check(doc.frames[0].get_pixel(1, 1).a == 0.0, "fill stays inside a smooth outline")


func _frames_and_undo() -> void:
	var doc: Document = Document.create(Vector2i(16, 16))
	doc.begin_stroke()
	doc.stamp(Vector2i(7, 2), INK, 1)
	doc.end_stroke()
	doc.add_frame(true)
	doc.add_frame()
	_check(doc.frames.size() == 3 and doc.current == 2, "new frames go after the current one")
	_check(doc.frames[1].get_pixel(7, 2) == INK, "a duplicated frame has the same pixels")
	doc.begin_stroke()
	doc.stamp(Vector2i(4, 4), INK, 1)
	doc.end_stroke()
	_check(doc.frames[1].get_pixel(4, 4).a == 0.0, "painting one frame leaves the others alone")
	doc.set_duration(3.0)
	doc.move_frame(-1)
	_check(doc.current == 1 and doc.frames[1].get_pixel(4, 4) == INK, "a moved frame keeps its pixels")
	_check(doc.durations[1] == 3.0 and doc.durations[2] == 1.0, "a moved frame keeps its hold")
	doc.delete_frame()
	_check(doc.frames.size() == 2 and doc.durations.size() == 2, "delete removes a frame and its hold")
	doc.undo()
	doc.undo()
	_check(doc.frames.size() == 3 and doc.frames[2].get_pixel(4, 4) == INK, "undo restores frames and order")


func _several_frames() -> void:
	var doc: Document = Document.create(Vector2i(4, 4))
	for i in 5:
		doc.add_frame()
	for i in 6:
		doc.select(i)
		doc.fill(Vector2i(0, 0), Color(i / 10.0, 0, 0, 1))
	var reds := func() -> Array:
		return doc.frames.map(func(frame: Image) -> int: return roundi(frame.get_pixel(0, 0).r * 10.0))

	doc.select(1)
	doc.select(3, true)
	_check(doc.marked == [1, 2, 3] and doc.current == 3, "shift selects a range")
	doc.select(5, false, true)
	doc.select(2, false, true)
	_check(doc.marked == [1, 3, 5], "ctrl adds and removes single frames")

	doc.select(1)
	doc.select(2, true)
	doc.move_frame(1)
	_check(reds.call() == [0, 3, 1, 2, 4, 5] and doc.marked == [2, 3], "selected frames move together")
	doc.move_marked_to(6)
	_check(reds.call() == [0, 3, 4, 5, 1, 2] and doc.marked == [4, 5], "selected frames can be dropped at the end")
	doc.move_marked_to(0)
	_check(reds.call() == [1, 2, 0, 3, 4, 5] and doc.marked == [0, 1], "and at the start")
	doc.set_duration(2.0)
	_check(doc.durations == [2.0, 2.0, 1.0, 1.0, 1.0, 1.0], "a hold applies to every selected frame")
	doc.add_frame(true)
	_check(reds.call() == [1, 2, 1, 2, 0, 3, 4, 5] and doc.marked == [2, 3], "duplicate copies every selected frame")
	doc.delete_frame()
	_check(reds.call() == [1, 2, 0, 3, 4, 5], "delete removes every selected frame")

	doc.select(3)
	doc.select(5, true)
	_check(doc.split_to_animation(), "selected frames can become a new animation")
	_check(doc.animations.size() == 2 and doc.animation == 1 and reds.call() == [3, 4, 5], "the new animation holds the selected frames")
	_check((doc.animations[0]["frames"] as Array).size() == 3, "and they leave the old animation")
	doc.select(0)
	doc.select(2, true)
	_check(not doc.split_to_animation(), "an animation can't give away all its frames")
	doc.undo()
	_check(doc.animations.size() == 1 and reds.call() == [1, 2, 0, 3, 4, 5], "undo puts the frames back")


func _selection() -> void:
	var doc: Document = Document.create(Vector2i(16, 16))
	doc.begin_stroke()
	doc.stamp(Vector2i(2, 2), INK, 1)
	doc.stamp(Vector2i(10, 10), Color.BLUE, 1)
	doc.end_stroke()
	doc.set_selection(Rect2i(1, 1, 3, 3))
	doc.lift()
	_check(doc.frames[0].get_pixel(2, 2).a == 0.0, "lifting cuts the pixels out")
	doc.move_floating(Vector2i(9, 9))
	doc.drop()
	_check(doc.frames[0].get_pixel(10, 10) == INK, "dropped pixels land at the new place")
	doc.undo()
	_check(doc.frames[0].get_pixel(2, 2) == INK and doc.frames[0].get_pixel(10, 10) == Color.BLUE, "one undo takes the whole move back")

	doc.set_selection(Rect2i(1, 1, 3, 3))
	doc.copy()
	doc.add_frame()
	_check(doc.paste(), "paste works on another frame")
	doc.deselect()
	_check(doc.frames[1].get_pixel(2, 2) == INK, "pasted pixels keep their place")
	_check(doc.frames[1].get_pixel(10, 10).a == 0.0, "only the copied area is pasted")
	doc.select_all()
	doc.delete_selection()
	_check(doc.frames[1].get_pixel(2, 2).a == 0.0, "delete clears the selection")


func _animations_and_sheet() -> void:
	var doc: Document = Document.create(Vector2i(16, 16))
	doc.begin_stroke()
	doc.stamp(Vector2i(7, 2), INK, 1)
	doc.end_stroke()
	for i in 4:
		doc.add_frame()
	doc.add_animation()
	_check(doc.animations.size() == 2 and doc.animation == 1 and doc.frames.size() == 1, "a new animation starts with one frame")
	_check(doc.rename_animation("walk") and doc.animation_name == "walk", "an animation can be renamed")
	_check(not doc.rename_animation("default"), "two animations can't share a name")
	doc.begin_stroke()
	doc.stamp(Vector2i(1, 1), Color.BLUE, 1)
	doc.end_stroke()
	_check(doc.total_frames() == 6 and doc.sheet_columns() == 3, "6 frames make a sheet 3 columns wide")
	var sheet := doc.to_sheet()
	_check(sheet.get_size() == Vector2i(48, 32), "the sheet is 3 columns by 2 rows")
	_check(sheet.get_pixelv(doc.frame_region(0).position + Vector2i(7, 2)) == INK, "the sheet starts with the first animation")
	_check(sheet.get_pixelv(doc.frame_region(5).position + Vector2i(1, 1)) == Color.BLUE, "the second animation follows it")
	doc.delete_animation()
	_check(doc.animations.size() == 1 and doc.animation_name == "default", "an animation can be deleted")
	doc.undo()
	_check(doc.animations.size() == 2 and doc.animations[1]["name"] == "walk", "undo brings the animation back")

	var copy: Document = Document.from_animations([{"name": "a", "images": doc.animations[0]["frames"], "durations": [2.0]}])
	_check(copy.frames.size() == 5 and copy.durations[0] == 2.0 and copy.durations[1] == 1.0, "a doodle can be built from images")


func _gif() -> void:
	var doc: Document = Document.create(Vector2i(8, 8))
	doc.fill(Vector2i(0, 0), INK)
	doc.add_frame()
	var bytes := Gif.encode(doc.frames, [0.1, 0.1], true, 2)
	_check(bytes.slice(0, 6).get_string_from_ascii() == "GIF89a", "a GIF starts with its signature")
	_check(bytes.decode_u16(6) == 16 and bytes.decode_u16(8) == 16, "the GIF is scaled by whole pixels")
	_check(bytes[bytes.size() - 1] == 0x3B, "the GIF ends with its trailer")
	if OS.has_environment("GODOODLE_GIF_OUT"):
		var big: Document = Document.create(Vector2i(64, 64))
		big.smooth = true
		for f in 3:
			big.begin_stroke()
			for i in 40:
				big.draw_smooth(Vector2(4 + i, 10 + f * 15), Vector2(5 + i, 12 + f * 15 + sin(i * 0.4) * 6.0), Color.from_hsv(i / 40.0, 0.8, 0.9), 5.0)
			big.end_stroke()
			big.fill(Vector2i(60, 60), Color(0.1, 0.2, 0.6))
			big.add_frame()
		var file := FileAccess.open(OS.get_environment("GODOODLE_GIF_OUT"), FileAccess.WRITE)
		file.store_buffer(Gif.encode(big.frames, [0.2, 0.2, 0.2, 0.5], true, 4))


func _palettes() -> void:
	var hex := Palette.parse("3f4328\r\n5F7132\n#94ad39\n\n3f4328\n")
	_check(hex == PackedColorArray([Color("3f4328"), Color("5f7132"), Color("94ad39")]), "a .hex palette is read in order, without repeats")
	var gpl := Palette.parse("GIMP Palette\nName: test\nColumns: 8\n#\n 63  67  40\tdark\n255 255 255\n")
	_check(gpl == PackedColorArray([Color8(63, 67, 40), Color.WHITE]), "a .gpl palette skips its header")
	var jasc := Palette.parse("JASC-PAL\n0100\n2\n63 67 40\n0 0 0\n")
	_check(jasc == PackedColorArray([Color8(63, 67, 40), Color.BLACK]), "a JASC .pal palette skips its header")
	var paint := Palette.parse(";paint.net Palette File\n;Colors: 1\nFF3F4328\n")
	_check(paint == PackedColorArray([Color("3f4328")]), "a Paint.NET palette drops the alpha byte")
	var image := Image.create(4, 2, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(0, 0, 2, 2), Color.RED)
	image.fill_rect(Rect2i(2, 0, 2, 1), Color.BLUE)
	_check(Palette.from_image(image) == PackedColorArray([Color.RED, Color.BLUE]), "a .png palette gives each colour once, skipping clear pixels")


func _resize() -> void:
	var doc: Document = Document.create(Vector2i(8, 8))
	doc.frames[0].set_pixel(0, 0, INK)
	doc.frames[0].set_pixel(4, 4, INK)
	doc.add_animation()
	doc.resize(Vector2i(16, 16))
	_check(doc.size == Vector2i(16, 16) and doc.animations[0]["frames"][0].get_size() == Vector2i(16, 16), "resize changes every frame of every animation")
	_check(doc.animations[1]["frames"][0].get_size() == Vector2i(16, 16), "resize reaches the other animations")
	_check(doc.animations[0]["frames"][0].get_pixel(4, 4) == INK, "growing keeps the drawing in the middle")
	doc.resize(Vector2i(4, 4))
	_check(doc.animations[0]["frames"][0].get_pixel(2, 2) == INK, "shrinking keeps the middle")
	doc.undo()
	_check(doc.size == Vector2i(16, 16) and doc.animations[0]["frames"][0].get_pixel(4, 4) == INK, "undo brings back the bigger frames")
	doc.undo()
	_check(doc.size == Vector2i(8, 8) and doc.animations[0]["frames"][0].get_pixel(0, 0) == INK, "undo brings back the first size")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAILED: ", what)
