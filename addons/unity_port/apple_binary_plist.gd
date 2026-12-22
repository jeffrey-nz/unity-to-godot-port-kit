class_name AppleBinaryPlist
extends RefCounted
## A reader for Apple property lists: the binary format ("bplist00") and a small subset of the
## XML one. Godot has neither, and on iOS and macOS a property list is where a Unity game's
## PlayerPrefs live.
##
##   AppleBinaryPlist.parse(bytes)       the top object of a binary plist, or null
##   AppleBinaryPlist.read_file(path)    the top-level dictionary of a binary or XML plist, or {}
##
## Nothing here throws or crashes on a bad file: a file that is not a plist, a truncated one and
## one with a garbage trailer all come back as null (or {}).
##
## WHAT A BINARY PLIST BECOMES
##   dict                 Dictionary (entries whose key is not a string are dropped)
##   array                Array
##   ASCII string         String
##   UTF-16 string        String (big-endian, surrogate pairs joined)
##   int                  int: 1, 2 and 4 bytes unsigned, 8 bytes signed; of a 16-byte int the
##                        low 8 bytes are kept
##   real                 float (4 or 8 bytes)
##   true / false         bool
##   date                 float, seconds since 2001-01-01 UTC (not told apart from a real)
##   data                 PackedByteArray
##   UID                  int
##   null, fill, a set, or anything else      null
##
## THE FORMAT. "bplist00", the objects, an offset table, and a 32-byte trailer:
##   [6] offset size  [7] object-ref size  [8..15] object count  [16..23] top object
##   [24..31] offset-table offset          (all big-endian)
## Each object starts with a marker byte, high nibble the type, low nibble a size (0xF: the size
## follows as an int object):
##   0x00 null  0x08 false  0x09 true  0x1n int (2^n bytes)  0x2n real (2^n bytes)  0x33 date
##   0x4n data  0x5n ASCII  0x6n UTF-16BE  0x8n UID  0xAn array  0xDn dict (n keys, n values)

const MAGIC := "bplist00"
## Objects nested deeper than this read as null (a reference cycle in a hostile file).
const MAX_DEPTH := 64


## True if the bytes start with the binary plist signature.
static func is_binary(bytes: PackedByteArray) -> bool:
	return bytes.size() >= 8 and bytes.slice(0, 8).get_string_from_ascii() == MAGIC


## The top-level dictionary of the plist at `path` (binary, or the XML subset parse_xml reads), or
## {} if the file is missing, empty, not a plist, or its top object is not a dictionary.
static func read_file(path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return {}
	return read_bytes(bytes)


## read_file() for bytes already in memory.
static func read_bytes(bytes: PackedByteArray) -> Dictionary:
	if is_binary(bytes):
		var v: Variant = parse(bytes)
		return v if typeof(v) == TYPE_DICTIONARY else {}
	return parse_xml(bytes.get_string_from_utf8())


## The parsed top object of a binary plist (Dictionary, Array, String, int, float, bool,
## PackedByteArray), or null if the bytes are not a well-formed bplist00.
static func parse(b: PackedByteArray) -> Variant:
	var n := b.size()
	if n < 40 or b.slice(0, 8).get_string_from_ascii() != MAGIC:
		return null
	var t := n - 32
	var off_size := b[t + 6]
	var ref_size := b[t + 7]
	var count := _be(b, t + 8, 8)
	var top := _be(b, t + 16, 8)
	var table := _be(b, t + 24, 8)
	if off_size < 1 or off_size > 8 or ref_size < 1 or ref_size > 8 or count <= 0 or count > 1 << 20:
		return null
	if table < 8 or table + count * off_size > t or top < 0 or top >= count:
		return null
	var offsets := PackedInt64Array()
	offsets.resize(count)
	for i in count:
		offsets[i] = _be(b, table + i * off_size, off_size)
	var ctx := {"b": b, "off": offsets, "ref": ref_size, "end": table, "depth": 0}
	return _obj(ctx, top)


static func _obj(ctx: Dictionary, idx: int) -> Variant:
	var b: PackedByteArray = ctx["b"]
	var offsets: PackedInt64Array = ctx["off"]
	if idx < 0 or idx >= offsets.size():
		return null
	ctx["depth"] = int(ctx["depth"]) + 1
	if int(ctx["depth"]) > MAX_DEPTH:
		# Left raised on purpose: once a file has gone this deep, every later reference reads
		# as null at once, so a cycle that fans out ([self, self]) ends in linear time.
		return null
	var v: Variant = _obj_at(ctx, b, int(offsets[idx]))
	ctx["depth"] = int(ctx["depth"]) - 1
	return v


static func _obj_at(ctx: Dictionary, b: PackedByteArray, o: int) -> Variant:
	var end: int = ctx["end"]
	if o < 8 or o >= end:
		return null
	var marker := b[o]
	var kind := marker >> 4
	var low := marker & 0x0F
	match kind:
		0x0:
			if marker == 0x08:
				return false
			if marker == 0x09:
				return true
			return null
		0x1:
			var nb := 1 << low
			if o + 1 + nb > end or nb > 16:
				return null
			if nb == 16:   # a 128-bit int: the low 8 bytes carry any value a game writes
				return _be(b, o + 9, 8)
			# 1, 2 and 4 bytes are unsigned; 8 bytes are signed (two's complement), which
			# shifting eight bytes into a 64-bit int already gives.
			return _be(b, o + 1, nb)
		0x2:
			var nb := 1 << low
			if o + 1 + nb > end:
				return null
			if nb == 4:
				var r := b.slice(o + 1, o + 5)
				r.reverse()
				return float(r.decode_float(0))
			if nb == 8:
				var r := b.slice(o + 1, o + 9)
				r.reverse()
				return r.decode_double(0)
			return null
		0x3:
			if o + 9 > end:
				return null
			var r := b.slice(o + 1, o + 9)
			r.reverse()
			return r.decode_double(0)   # seconds since 2001-01-01
		0x4, 0x5, 0x6, 0xA, 0xD:
			var head := _len(b, o, low, end)
			if head.is_empty():
				return null
			var count: int = head[0]
			var at: int = head[1]
			if count < 0:
				return null
			match kind:
				0x4:
					return b.slice(at, at + count) if at + count <= end else null
				0x5:
					return b.slice(at, at + count).get_string_from_ascii() if at + count <= end else null
				0x6:
					if at + count * 2 > end:
						return null
					# UTF-16BE, surrogate pairs joined.
					var s := ""
					var i := 0
					while i < count:
						var u := (b[at + i * 2] << 8) | b[at + i * 2 + 1]
						i += 1
						if u >= 0xD800 and u <= 0xDBFF and i < count:
							var lo := (b[at + i * 2] << 8) | b[at + i * 2 + 1]
							if lo >= 0xDC00 and lo <= 0xDFFF:
								u = 0x10000 + ((u - 0xD800) << 10) + (lo - 0xDC00)
								i += 1
						s += char(u)
					return s
				0xA:
					var ref: int = ctx["ref"]
					if at + count * ref > end:
						return null
					var arr := []
					for i in count:
						arr.append(_obj(ctx, _be(b, at + i * ref, ref)))
					return arr
				0xD:
					var ref: int = ctx["ref"]
					if at + count * 2 * ref > end:
						return null
					var d := {}
					for i in count:
						var k: Variant = _obj(ctx, _be(b, at + i * ref, ref))
						var val: Variant = _obj(ctx, _be(b, at + (count + i) * ref, ref))
						if typeof(k) == TYPE_STRING:
							d[k] = val
					return d
		0x8:
			var nb := low + 1
			return _be(b, o + 1, nb) if o + 1 + nb <= end else null
	return null


## [count, first byte] for a sized object, reading a following int when the nibble is 0xF.
static func _len(b: PackedByteArray, o: int, low: int, end: int) -> Array:
	if low != 0x0F:
		return [low, o + 1]
	if o + 1 >= end:
		return []
	var m := b[o + 1]
	if m >> 4 != 0x1:
		return []
	var nb := 1 << (m & 0x0F)
	if nb > 8 or o + 2 + nb > end:
		return []
	return [_be(b, o + 2, nb), o + 2 + nb]


## A big-endian integer of `n` bytes (unsigned up to 7; 8 bytes fill a signed 64-bit int).
static func _be(b: PackedByteArray, at: int, n: int) -> int:
	var v := 0
	for i in n:
		if at + i >= b.size():
			return 0
		v = (v << 8) | b[at + i]
	return v


## An XML plist, the subset: one top-level <dict> of <integer>, <real>, <string>, <true/> and
## <false/> values. Nested dictionaries, arrays, <data> and <date> are skipped. {} if the text is
## not XML.
static func parse_xml(text: String) -> Dictionary:
	var out := {}
	var p := XMLParser.new()
	if text.strip_edges() == "" or p.open_buffer(text.to_utf8_buffer()) != OK:
		return out
	var depth := 0
	var key := ""
	var in_tag := ""
	while p.read() == OK:
		match p.get_node_type():
			XMLParser.NODE_ELEMENT:
				var nm := p.get_node_name()
				if nm == "dict":
					depth += 1
				elif depth == 1:
					if nm == "true" or nm == "false":
						if key != "":
							out[key] = nm == "true"
							key = ""
					else:
						in_tag = nm
			XMLParser.NODE_ELEMENT_END:
				if p.get_node_name() == "dict":
					depth -= 1
				in_tag = ""
			XMLParser.NODE_TEXT:
				if depth != 1 or in_tag == "":
					continue
				var s := p.get_node_data()
				match in_tag:
					"key":
						key = s
					"integer":
						if key != "":
							out[key] = int(s)
							key = ""
					"real":
						if key != "":
							out[key] = float(s)
							key = ""
					"string":
						if key != "":
							out[key] = s
							key = ""
	return out
