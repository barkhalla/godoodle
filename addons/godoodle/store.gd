extends RefCounted

const Document := preload("document.gd")
const META := &"godoodle"
const META_SMOOTH := &"godoodle_smooth"


## Returns the saved path, or "" on failure. Call with `await`.
static func save(doc: Document, dir: String, doodle_name: String, import_png: Callable) -> String:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return ""
	var png_path := dir.path_join(doodle_name + ".png")
	if doc.to_sheet().save_png(png_path) != OK:
		return ""
	if not import_png.is_valid():
		doc.dirty = false
		return png_path
	var sheet := await import_png.call(png_path) as Texture2D
	if sheet == null:
		return ""

	# Reusing the loaded resource makes sprites in open scenes update at once.
	var tres_path := dir.path_join(doodle_name + ".tres")
	var sprite_frames: SpriteFrames = null
	if ResourceLoader.exists(tres_path):
		sprite_frames = load(tres_path) as SpriteFrames
	if sprite_frames == null:
		sprite_frames = SpriteFrames.new()

	var kept: Array[StringName] = []
	var index := 0
	for entry in doc.animations:
		var title := StringName(entry["name"])
		kept.append(title)
		if not sprite_frames.has_animation(title):
			sprite_frames.add_animation(title)
		sprite_frames.clear(title)
		sprite_frames.set_animation_speed(title, entry["fps"])
		sprite_frames.set_animation_loop(title, entry["loop"])
		for hold: float in entry["durations"]:
			var frame := AtlasTexture.new()
			frame.atlas = sheet
			frame.region = Rect2(doc.frame_region(index))
			frame.filter_clip = true
			sprite_frames.add_frame(title, frame, hold)
			index += 1
	for existing in sprite_frames.get_animation_names():
		if not kept.has(StringName(existing)):
			sprite_frames.remove_animation(existing)
	sprite_frames.set_meta(META, true)
	sprite_frames.set_meta(META_SMOOTH, doc.smooth)
	if ResourceSaver.save(sprite_frames, tres_path) != OK:
		return ""
	doc.dirty = false
	return tres_path


static func open(path: String) -> Document:
	var sprite_frames := load(path) as SpriteFrames
	if sprite_frames == null:
		return null
	var sources := []
	for title in sprite_frames.get_animation_names():
		var images := []
		var holds := []
		for i in sprite_frames.get_frame_count(title):
			var texture := sprite_frames.get_frame_texture(title, i)
			var image := texture.get_image() if texture else null
			if image:
				images.append(image)
				holds.append(sprite_frames.get_frame_duration(title, i))
		sources.append({
			"name": String(title),
			"fps": sprite_frames.get_animation_speed(title),
			"loop": sprite_frames.get_animation_loop(title),
			"images": images,
			"durations": holds,
		})
	return Document.from_animations(sources, is_smooth(sprite_frames))


static func is_doodle(path: String) -> bool:
	var resource := load(path) as SpriteFrames
	return resource != null and resource.has_meta(META)


static func is_smooth(sprite_frames: SpriteFrames) -> bool:
	return sprite_frames != null and sprite_frames.get_meta(META_SMOOTH, false)
