extends RefCounted
## Reads a colour palette from .hex, .gpl, .pal (JASC), .txt (Paint.NET) or a .png of swatches.

const MAX_COLORS := 256
const FILTER := "*.hex, *.gpl, *.pal, *.txt, *.png ; Palettes"


static func load_file(path: String) -> PackedColorArray:
	if path.get_extension().to_lower() == "png":
		var image := Image.new()
		if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
			return PackedColorArray()
		return from_image(image)
	return parse(FileAccess.get_file_as_string(path))


static func parse(text: String) -> PackedColorArray:
	var hex := RegEx.create_from_string("^#?([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")
	var rgb := RegEx.create_from_string("^(\\d{1,3})\\s+(\\d{1,3})\\s+(\\d{1,3})(\\s|$)")
	var colors := PackedColorArray()
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		var color: Color
		var found := hex.search(line)
		if found:
			# Paint.NET writes AARRGGBB.
			color = Color.html(found.get_string(1).right(6))
		else:
			found = rgb.search(line)
			if found == null:
				continue
			color = Color8(mini(found.get_string(1).to_int(), 255), mini(found.get_string(2).to_int(), 255), mini(found.get_string(3).to_int(), 255))
		if not colors.has(color):
			colors.append(color)
			if colors.size() == MAX_COLORS:
				break
	return colors


static func from_image(image: Image) -> PackedColorArray:
	image.convert(Image.FORMAT_RGBA8)
	var colors := PackedColorArray()
	for y in image.get_height():
		for x in image.get_width():
			var color := image.get_pixel(x, y)
			if color.a < 0.5:
				continue
			color.a = 1.0
			if not colors.has(color):
				colors.append(color)
				if colors.size() == MAX_COLORS:
					return colors
	return colors
