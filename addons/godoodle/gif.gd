extends RefCounted
## Writes frames as an animated GIF: one shared palette, 1-bit transparency.

const MAX_COLORS := 255
const ALPHA_CUT := 128


static func encode(frames: Array[Image], delays: Array[float], loop: bool, scale: int) -> PackedByteArray:
	var size := frames[0].get_size()
	var data: Array[PackedByteArray] = []
	for frame in frames:
		data.append(frame.get_data())

	# Drop colour bits until every colour in use fits the palette. Index 0 is transparent.
	var palette := {}
	var bits := 8
	for candidate: int in [8, 6, 5, 4, 3, 2]:
		bits = candidate
		palette = _palette(data, candidate)
		if palette.size() <= MAX_COLORS:
			break
	var code_bits := 2
	while (1 << code_bits) < palette.size() + 1:
		code_bits += 1

	var out := PackedByteArray()
	out.append_array("GIF89a".to_ascii_buffer())
	_word(out, size.x * scale)
	_word(out, size.y * scale)
	out.append(0xF0 | (code_bits - 1))
	out.append(0)
	out.append(0)
	var table := PackedByteArray()
	table.resize((1 << code_bits) * 3)
	var top := (1 << bits) - 1
	for key: int in palette:
		var slot: int = palette[key] * 3
		@warning_ignore("integer_division")
		table[slot] = ((key >> (bits * 2)) & top) * 255 / top
		@warning_ignore("integer_division")
		table[slot + 1] = ((key >> bits) & top) * 255 / top
		@warning_ignore("integer_division")
		table[slot + 2] = (key & top) * 255 / top
	out.append_array(table)
	if loop:
		out.append_array(PackedByteArray([0x21, 0xFF, 0x0B]))
		out.append_array("NETSCAPE2.0".to_ascii_buffer())
		out.append_array(PackedByteArray([0x03, 0x01, 0x00, 0x00, 0x00]))

	var shift := 8 - bits
	for f in data.size():
		out.append_array(PackedByteArray([0x21, 0xF9, 0x04, 0x09]))
		_word(out, maxi(2, roundi(delays[f] * 100.0)))
		out.append_array(PackedByteArray([0x00, 0x00, 0x2C]))
		_word(out, 0)
		_word(out, 0)
		_word(out, size.x * scale)
		_word(out, size.y * scale)
		out.append(0)

		var bytes := data[f]
		var indices := PackedByteArray()
		for y in size.y:
			var row := PackedByteArray()
			for x in size.x:
				var i := (y * size.x + x) * 4
				var index := 0
				if bytes[i + 3] >= ALPHA_CUT:
					index = palette[((bytes[i] >> shift) << (bits * 2)) | ((bytes[i + 1] >> shift) << bits) | (bytes[i + 2] >> shift)]
				for repeat in scale:
					row.append(index)
			for repeat in scale:
				indices.append_array(row)

		out.append(code_bits)
		var packed := _lzw(indices, code_bits)
		var at := 0
		while at < packed.size():
			var length := mini(255, packed.size() - at)
			out.append(length)
			out.append_array(packed.slice(at, at + length))
			at += length
		out.append(0)
	out.append(0x3B)
	return out


static func _palette(data: Array[PackedByteArray], bits: int) -> Dictionary:
	var palette := {}
	var shift := 8 - bits
	for bytes in data:
		for i in range(0, bytes.size(), 4):
			if bytes[i + 3] < ALPHA_CUT:
				continue
			var key := ((bytes[i] >> shift) << (bits * 2)) | ((bytes[i + 1] >> shift) << bits) | (bytes[i + 2] >> shift)
			if not palette.has(key):
				palette[key] = palette.size() + 1
				if palette.size() > MAX_COLORS:
					return palette
	return palette


static func _word(out: PackedByteArray, value: int) -> void:
	out.append(value & 0xFF)
	out.append((value >> 8) & 0xFF)


static func _lzw(indices: PackedByteArray, min_bits: int) -> PackedByteArray:
	var clear := 1 << min_bits
	var stop := clear + 1
	var code_bits := min_bits + 1
	var next := stop + 1
	var known := {}
	var codes := PackedInt32Array([clear])
	var widths := PackedByteArray([code_bits])
	var prefix: int = indices[0]
	for i in range(1, indices.size()):
		var symbol := indices[i]
		var key := (prefix << 8) | symbol
		if known.has(key):
			prefix = known[key]
			continue
		codes.append(prefix)
		widths.append(code_bits)
		if next == 4096:
			codes.append(clear)
			widths.append(code_bits)
			code_bits = min_bits + 1
			next = stop + 1
			known.clear()
		else:
			if next >= (1 << code_bits):
				code_bits += 1
			known[key] = next
			next += 1
		prefix = symbol
	codes.append(prefix)
	widths.append(code_bits)
	codes.append(stop)
	widths.append(code_bits)

	var out := PackedByteArray()
	var buffer := 0
	var filled := 0
	for i in codes.size():
		buffer |= codes[i] << filled
		filled += widths[i]
		while filled >= 8:
			out.append(buffer & 0xFF)
			buffer >>= 8
			filled -= 8
	if filled > 0:
		out.append(buffer & 0xFF)
	return out
