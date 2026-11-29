extends RefCounted

signal changed

const MAX_UNDO := 60
const MAX_FRAMES := 256
const MAX_ANIMATIONS := 32
const CLEAR := Color(0, 0, 0, 0)
const SMOOTH_FILL_TOLERANCE := 90
const UNDERPAINT_STEPS := 2

static var clipboard: Image
static var clipboard_at := Vector2i.ZERO

var size := Vector2i(64, 64)
var smooth := false
var animations: Array[Dictionary] = []
var animation := 0
var current := 0
## Frames selected in the timeline: sorted, and always holding `current`.
var marked: Array[int] = [0]
var dirty := false
var selection := Rect2i()
var floating: Image
var floating_at := Vector2i.ZERO

var frames: Array[Image]:
	get:
		return animations[animation]["frames"]
var durations: Array[float]:
	get:
		return animations[animation]["durations"]
var fps: float:
	get:
		return animations[animation]["fps"]
var loop: bool:
	get:
		return animations[animation]["loop"]
var animation_name: String:
	get:
		return animations[animation]["name"]

# Undo states share unchanged images: every paint goes through begin_stroke(), which paints on a copy.
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _stroke_base: Image
var _stroke_mask := PackedFloat32Array()
var _anchor := 0


static func create(frame_size: Vector2i) -> RefCounted:
	var doc := new()
	doc.size = frame_size
	doc.animations.append(_animation("default", [_blank(frame_size)], [1.0], 8.0, true))
	return doc


## Each source: { name, fps, loop, images: Array[Image], durations: Array }.
static func from_animations(sources: Array, smooth_lines := false) -> RefCounted:
	var doc := new()
	doc.smooth = smooth_lines
	var sized := false
	for source: Dictionary in sources.slice(0, MAX_ANIMATIONS):
		var images := []
		var holds := []
		var given: Array = source.get("durations", [])
		for image: Image in (source["images"] as Array).slice(0, MAX_FRAMES):
			var frame := image.duplicate() as Image
			if frame.is_compressed():
				frame.decompress()
			frame.convert(Image.FORMAT_RGBA8)
			if not sized:
				doc.size = frame.get_size()
				sized = true
			elif frame.get_size() != doc.size:
				frame.crop(doc.size.x, doc.size.y)
			holds.append(given[images.size()] if images.size() < given.size() else 1.0)
			images.append(frame)
		if not images.is_empty():
			doc.animations.append(_animation(source.get("name", "default"), images, holds, source.get("fps", 8.0), source.get("loop", true)))
	return doc if not doc.animations.is_empty() else null


static func _animation(title: String, images: Array, holds: Array, speed: float, looping: bool) -> Dictionary:
	var typed_frames: Array[Image] = []
	typed_frames.assign(images)
	var typed_holds: Array[float] = []
	typed_holds.assign(holds)
	return {"name": title, "fps": speed, "loop": looping, "frames": typed_frames, "durations": typed_holds}


static func _blank(frame_size: Vector2i) -> Image:
	return Image.create_empty(frame_size.x, frame_size.y, false, Image.FORMAT_RGBA8)


func begin_stroke() -> void:
	drop()
	_remember()
	_stroke_base = frames[current]
	frames[current] = _stroke_base.duplicate() as Image
	_stroke_mask = PackedFloat32Array()


func end_stroke() -> void:
	changed.emit()


func stamp(at: Vector2i, color: Color, diameter: int) -> void:
	var image := frames[current]
	if diameter <= 1:
		if _inside(at):
			image.set_pixelv(at, color)
		return
	var radius := diameter / 2.0
	var origin := at - Vector2i(floori(radius), floori(radius))
	for y in diameter:
		for x in diameter:
			if Vector2(x + 0.5 - radius, y + 0.5 - radius).length_squared() > radius * radius:
				continue
			var pixel := origin + Vector2i(x, y)
			if _inside(pixel):
				image.set_pixelv(pixel, color)


func draw_line(from: Vector2i, to: Vector2i, color: Color, diameter: int) -> void:
	var delta := (to - from).abs()
	var step := Vector2i(1 if from.x < to.x else -1, 1 if from.y < to.y else -1)
	var error := delta.x - delta.y
	var at := from
	while true:
		stamp(at, color, diameter)
		if at == to:
			return
		var doubled := error * 2
		if doubled > -delta.y:
			error -= delta.y
			at.x += step.x
		if doubled < delta.x:
			error += delta.x
			at.y += step.y


## An anti-aliased segment. The mask keeps overlapping segments of one stroke from darkening the edge.
func draw_smooth(from: Vector2, to: Vector2, color: Color, diameter: float) -> void:
	if _stroke_mask.is_empty():
		_stroke_mask.resize(size.x * size.y)
	var image := frames[current]
	var radius := diameter / 2.0
	var reach := radius + 1.0
	var left := maxi(floori(minf(from.x, to.x) - reach), 0)
	var right := mini(ceili(maxf(from.x, to.x) + reach), size.x - 1)
	var top := maxi(floori(minf(from.y, to.y) - reach), 0)
	var bottom := mini(ceili(maxf(from.y, to.y) + reach), size.y - 1)
	var along := to - from
	var length_squared := along.length_squared()
	var erasing := color.a == 0.0
	for y in range(top, bottom + 1):
		for x in range(left, right + 1):
			var point := Vector2(x + 0.5, y + 0.5)
			var t := 0.0 if length_squared == 0.0 else clampf((point - from).dot(along) / length_squared, 0.0, 1.0)
			var cover := clampf(radius + 0.5 - point.distance_to(from + along * t), 0.0, 1.0)
			var index := y * size.x + x
			if cover <= _stroke_mask[index]:
				continue
			_stroke_mask[index] = cover
			var pixel := _stroke_base.get_pixel(x, y)
			if erasing:
				pixel.a *= 1.0 - cover
			else:
				pixel = pixel.blend(Color(color, color.a * cover))
			image.set_pixel(x, y, pixel)


func fill(at: Vector2i, color: Color) -> bool:
	drop()
	if not _inside(at):
		return false
	var width := size.x
	var height := size.y
	var data := frames[current].get_data()
	var ink_r := color.r8
	var ink_g := color.g8
	var ink_b := color.b8
	var ink_a := color.a8
	var start := (at.y * width + at.x) * 4
	var target_a := data[start + 3]
	@warning_ignore("integer_division")
	var target_r := data[start] * target_a / 255
	@warning_ignore("integer_division")
	var target_g := data[start + 1] * target_a / 255
	@warning_ignore("integer_division")
	var target_b := data[start + 2] * target_a / 255
	if data[start] == ink_r and data[start + 1] == ink_g and data[start + 2] == ink_b and target_a == ink_a:
		return false

	var tolerance := SMOOTH_FILL_TOLERANCE if smooth else 0
	var seen := PackedByteArray()
	seen.resize(width * height)
	var todo := PackedInt32Array([at.y * width + at.x])
	var edge := PackedInt32Array()
	while not todo.is_empty():
		var pixel := todo[-1]
		todo.remove_at(todo.size() - 1)
		if seen[pixel]:
			continue
		var i := pixel * 4
		var a := data[i + 3]
		if a != 0 or target_a != 0:
			@warning_ignore("integer_division")
			var off := maxi(
				maxi(absi(data[i] * a / 255 - target_r), absi(data[i + 1] * a / 255 - target_g)),
				maxi(absi(data[i + 2] * a / 255 - target_b), absi(a - target_a)))
			if off > tolerance:
				edge.append(pixel)
				continue
		seen[pixel] = 1
		data[i] = ink_r
		data[i + 1] = ink_g
		data[i + 2] = ink_b
		data[i + 3] = ink_a
		var x := pixel % width
		if x > 0:
			todo.append(pixel - 1)
		if x < width - 1:
			todo.append(pixel + 1)
		if pixel >= width:
			todo.append(pixel - width)
		if pixel < width * (height - 1):
			todo.append(pixel + width)

	# Put the ink under the soft edge of the surrounding line, so no see-through ring is left.
	if smooth:
		for step in UNDERPAINT_STEPS:
			var next_edge := PackedInt32Array()
			for pixel in edge:
				var i := pixel * 4
				var a := data[i + 3]
				if seen[pixel] or a == 255:
					continue
				seen[pixel] = 1
				var over := a / 255.0
				var under := (ink_a / 255.0) * (1.0 - over)
				var total := over + under
				if total > 0.0:
					data[i] = roundi((data[i] * over + ink_r * under) / total)
					data[i + 1] = roundi((data[i + 1] * over + ink_g * under) / total)
					data[i + 2] = roundi((data[i + 2] * over + ink_b * under) / total)
					data[i + 3] = roundi(total * 255.0)
				var x := pixel % width
				if x > 0:
					next_edge.append(pixel - 1)
				if x < width - 1:
					next_edge.append(pixel + 1)
				if pixel >= width:
					next_edge.append(pixel - width)
				if pixel < width * (height - 1):
					next_edge.append(pixel + width)
			edge = next_edge

	begin_stroke()
	frames[current].set_data(width, height, false, Image.FORMAT_RGBA8, data)
	changed.emit()
	return true


func clear_frame() -> void:
	begin_stroke()
	frames[current].fill(CLEAR)
	changed.emit()


## Frames grow or shrink around their middle.
func resize(new_size: Vector2i) -> void:
	drop()
	if new_size == size or new_size.x < 1 or new_size.y < 1:
		return
	_remember()
	@warning_ignore("integer_division")
	var offset := (new_size - size) / 2
	var from := Vector2i(maxi(-offset.x, 0), maxi(-offset.y, 0))
	var to := Vector2i(maxi(offset.x, 0), maxi(offset.y, 0))
	var kept := Rect2i(from, Vector2i(mini(size.x, new_size.x), mini(size.y, new_size.y)))
	for entry in animations:
		var resized: Array[Image] = []
		for frame: Image in entry["frames"]:
			var image := _blank(new_size)
			image.blit_rect(frame, kept, to)
			resized.append(image)
		entry["frames"] = resized
	size = new_size
	selection = Rect2i()
	changed.emit()


func set_selection(area: Rect2i) -> void:
	drop()
	selection = area.intersection(Rect2i(Vector2i.ZERO, size))


func select_all() -> void:
	set_selection(Rect2i(Vector2i.ZERO, size))


func deselect() -> void:
	drop()
	selection = Rect2i()


func lift() -> void:
	if floating or not selection.has_area():
		return
	var area := selection
	begin_stroke()
	floating = frames[current].get_region(area)
	floating_at = area.position
	frames[current].fill_rect(area, CLEAR)


func move_floating(to: Vector2i) -> void:
	if floating:
		floating_at = to
		selection.position = to


func drop() -> void:
	if floating == null:
		return
	frames[current].blend_rect(floating, Rect2i(Vector2i.ZERO, floating.get_size()), floating_at)
	floating = null
	changed.emit()


func copy() -> void:
	if floating:
		clipboard = floating.duplicate() as Image
		clipboard_at = floating_at
	elif selection.has_area():
		clipboard = frames[current].get_region(selection)
		clipboard_at = selection.position
	else:
		clipboard = frames[current].duplicate() as Image
		clipboard_at = Vector2i.ZERO


func paste() -> bool:
	if clipboard == null:
		return false
	begin_stroke()
	floating = clipboard.duplicate() as Image
	floating_at = clipboard_at
	selection = Rect2i(floating_at, floating.get_size())
	changed.emit()
	return true


func delete_selection() -> void:
	if floating:
		floating = null
		selection = Rect2i()
	elif selection.has_area():
		var area := selection
		begin_stroke()
		frames[current].fill_rect(area, CLEAR)
	else:
		return
	changed.emit()


## `extend` selects the range from the last plain pick; `toggle` adds or removes one frame.
func select(index: int, extend := false, toggle := false) -> void:
	drop()
	index = clampi(index, 0, frames.size() - 1)
	if extend:
		marked.assign(range(mini(_anchor, index), maxi(_anchor, index) + 1))
		current = index
	elif toggle:
		if not marked.has(index):
			marked.append(index)
			marked.sort()
			current = index
		elif marked.size() > 1:
			marked.erase(index)
			if current == index:
				current = marked[-1]
		_anchor = current
	else:
		_pick(index)
	changed.emit()


func add_frame(copy_selected := false) -> void:
	drop()
	var count := marked.size() if copy_selected else 1
	if frames.size() + count > MAX_FRAMES:
		return
	_remember()
	if not copy_selected:
		frames.insert(current + 1, _blank(size))
		durations.insert(current + 1, 1.0)
		_pick(current + 1)
	else:
		var at := marked[-1] + 1
		for offset in count:
			frames.insert(at + offset, frames[marked[offset]].duplicate() as Image)
			durations.insert(at + offset, durations[marked[offset]])
		marked.assign(range(at, at + count))
		current = at
		_anchor = at
	changed.emit()


func delete_frame() -> void:
	drop()
	if marked.size() >= frames.size():
		return
	_remember()
	for i in range(marked.size() - 1, -1, -1):
		frames.remove_at(marked[i])
		durations.remove_at(marked[i])
	_pick(mini(marked[0], frames.size() - 1))
	changed.emit()


func move_frame(step: int) -> void:
	drop()
	if marked[0] + step < 0 or marked[-1] + step >= frames.size():
		return
	_remember()
	var order := marked.duplicate()
	if step > 0:
		order.reverse()
	for index: int in order:
		_swap(index, index + step)
	for i in marked.size():
		marked[i] += step
	current += step
	_anchor = current
	changed.emit()


func move_marked_to(target: int) -> void:
	drop()
	var together := marked[-1] - marked[0] == marked.size() - 1
	if together and target >= marked[0] and target <= marked[-1] + 1:
		return
	_remember()
	var images: Array[Image] = []
	var holds: Array[float] = []
	var at := clampi(target, 0, frames.size())
	var active := marked.find(current)
	for index in marked:
		images.append(frames[index])
		holds.append(durations[index])
		if index < target:
			at -= 1
	for i in range(marked.size() - 1, -1, -1):
		frames.remove_at(marked[i])
		durations.remove_at(marked[i])
	for offset in images.size():
		frames.insert(at + offset, images[offset])
		durations.insert(at + offset, holds[offset])
	marked.assign(range(at, at + images.size()))
	current = at + active
	_anchor = current
	changed.emit()


func split_to_animation() -> bool:
	drop()
	if marked.size() >= frames.size() or animations.size() >= MAX_ANIMATIONS:
		return false
	_remember()
	var images := []
	var holds := []
	for index in marked:
		images.append(frames[index])
		holds.append(durations[index])
	for i in range(marked.size() - 1, -1, -1):
		frames.remove_at(marked[i])
		durations.remove_at(marked[i])
	animations.insert(animation + 1, _animation(_free_name("animation"), images, holds, fps, loop))
	animation += 1
	_pick(0)
	changed.emit()
	return true


func set_duration(hold: float) -> void:
	for index in marked:
		durations[index] = hold
	dirty = true


func _pick(index: int) -> void:
	current = index
	_anchor = index
	marked.assign([index])


func _swap(a: int, b: int) -> void:
	var image := frames[a]
	frames[a] = frames[b]
	frames[b] = image
	var hold := durations[a]
	durations[a] = durations[b]
	durations[b] = hold


func select_animation(index: int) -> void:
	drop()
	animation = clampi(index, 0, animations.size() - 1)
	_pick(0)
	changed.emit()


func add_animation() -> void:
	drop()
	if animations.size() >= MAX_ANIMATIONS:
		return
	_remember()
	animations.append(_animation(_free_name("animation"), [_blank(size)], [1.0], fps, true))
	animation = animations.size() - 1
	_pick(0)
	changed.emit()


func delete_animation() -> void:
	drop()
	if animations.size() <= 1:
		return
	_remember()
	animations.remove_at(animation)
	animation = mini(animation, animations.size() - 1)
	_pick(0)
	changed.emit()


func rename_animation(title: String) -> bool:
	title = title.strip_edges()
	if title.is_empty() or title == animation_name or _has_animation(title):
		return false
	_remember()
	animations[animation]["name"] = title
	changed.emit()
	return true


func set_fps(speed: float) -> void:
	animations[animation]["fps"] = speed
	dirty = true


func set_loop(looping: bool) -> void:
	animations[animation]["loop"] = looping
	dirty = true


func _has_animation(title: String) -> bool:
	return animations.any(func(entry: Dictionary) -> bool: return entry["name"] == title)


func _free_name(base: String) -> String:
	var title := base
	var number := 2
	while _has_animation(title):
		title = "%s_%d" % [base, number]
		number += 1
	return title


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> void:
	if _undo.is_empty():
		return
	floating = null
	_redo.append(_state())
	_restore(_undo.pop_back())


func redo() -> void:
	if _redo.is_empty():
		return
	drop()
	_undo.append(_state())
	_restore(_redo.pop_back())


func _remember() -> void:
	_undo.append(_state())
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()
	dirty = true


func _state() -> Dictionary:
	var copies: Array[Dictionary] = []
	for entry in animations:
		var copy_of := entry.duplicate()
		copy_of["frames"] = (entry["frames"] as Array).duplicate()
		copy_of["durations"] = (entry["durations"] as Array).duplicate()
		copies.append(copy_of)
	return {"animations": copies, "animation": animation, "current": current, "size": size}


func _restore(state: Dictionary) -> void:
	animations.assign(state["animations"])
	size = state["size"]
	animation = state["animation"]
	_pick(state["current"])
	selection = Rect2i()
	dirty = true
	changed.emit()


func total_frames() -> int:
	var total := 0
	for entry in animations:
		total += (entry["frames"] as Array).size()
	return total


func sheet_columns() -> int:
	return ceili(sqrt(total_frames()))


func frame_region(sheet_index: int) -> Rect2i:
	var columns := sheet_columns()
	@warning_ignore("integer_division")
	return Rect2i(Vector2i(sheet_index % columns, sheet_index / columns) * size, size)


func sheet_size() -> Vector2i:
	return Vector2i(sheet_columns() * size.x, frame_region(total_frames() - 1).end.y)


func to_sheet() -> Image:
	drop()
	var sheet := _blank(sheet_size())
	var index := 0
	for entry in animations:
		for frame: Image in entry["frames"]:
			sheet.blit_rect(frame, Rect2i(Vector2i.ZERO, size), frame_region(index).position)
			index += 1
	if smooth:
		sheet.fix_alpha_edges()
	return sheet


func _inside(pixel: Vector2i) -> bool:
	return pixel.x >= 0 and pixel.y >= 0 and pixel.x < size.x and pixel.y < size.y
