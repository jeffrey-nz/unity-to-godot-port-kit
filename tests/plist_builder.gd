extends RefCounted
## Builds binary property lists by hand, for the tests: add objects (each call returns the
## object's index, which arrays and dictionaries refer to), then bytes(top).
##
## Written from the format's layout, separately from the reader it tests: "bplist00", the
## objects, a table of their offsets, and a 32-byte trailer.

var objects: Array[PackedByteArray] = []
## Bytes per object reference inside arrays and dictionaries.
var ref_size := 1


func _add(b: PackedByteArray) -> int:
	objects.append(b)
	return objects.size() - 1


## `n` as `size` big-endian bytes.
static func be(n: int, size: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(size)
	for i in size:
		out[size - 1 - i] = (n >> (8 * i)) & 0xFF
	return out


## An int object's bytes: the smallest of 1, 2, 4 or 8 bytes (negatives take 8).
static func int_bytes(v: int) -> PackedByteArray:
	var p := 3
	if v >= 0 and v <= 0xFF:
		p = 0
	elif v >= 0 and v <= 0xFFFF:
		p = 1
	elif v >= 0 and v <= 0xFFFFFFFF:
		p = 2
	var out := PackedByteArray([0x10 | p])
	out.append_array(be(v, 1 << p))
	return out


## A marker with a count: in the low nibble below 15, else 0xF and an int object after it.
static func head(kind: int, count: int) -> PackedByteArray:
	if count < 15:
		return PackedByteArray([(kind << 4) | count])
	var out := PackedByteArray([(kind << 4) | 0x0F])
	out.append_array(int_bytes(count))
	return out


func null_() -> int:
	return _add(PackedByteArray([0x00]))


func bool_(v: bool) -> int:
	return _add(PackedByteArray([0x09 if v else 0x08]))


func int_(v: int) -> int:
	return _add(int_bytes(v))


## A 16-byte int: eight high bytes of sign, then the value.
func int128(v: int) -> int:
	var out := PackedByteArray([0x14])
	out.append_array(be(-1 if v < 0 else 0, 8))
	out.append_array(be(v, 8))
	return _add(out)


func real32(v: float) -> int:
	var raw := PackedByteArray([0, 0, 0, 0])
	raw.encode_float(0, v)
	raw.reverse()
	var out := PackedByteArray([0x22])
	out.append_array(raw)
	return _add(out)


func real64(v: float) -> int:
	return _add(_double(0x23, v))


## Seconds since 2001-01-01.
func date(seconds: float) -> int:
	return _add(_double(0x33, seconds))


static func _double(marker: int, v: float) -> PackedByteArray:
	var raw := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])
	raw.encode_double(0, v)
	raw.reverse()
	var out := PackedByteArray([marker])
	out.append_array(raw)
	return out


func data(v: PackedByteArray) -> int:
	var out := head(0x4, v.size())
	out.append_array(v)
	return _add(out)


func ascii(s: String) -> int:
	var raw := s.to_ascii_buffer()
	var out := head(0x5, raw.size())
	out.append_array(raw)
	return _add(out)


## UTF-16, big-endian; the count is in 16-bit units, so a character outside the basic plane
## counts two.
func utf16(s: String) -> int:
	var le := s.to_utf16_buffer()
	var out := head(0x6, le.size() / 2)
	for i in range(0, le.size(), 2):
		out.append(le[i + 1])
		out.append(le[i])
	return _add(out)


## A string the way a writer chooses: ASCII if it can be, else UTF-16.
func string(s: String) -> int:
	for i in s.length():
		if s.unicode_at(i) > 0x7F:
			return utf16(s)
	return ascii(s)


func uid(v: int) -> int:
	return _add(PackedByteArray([0x80, v & 0xFF]))


func array(refs: Array) -> int:
	var out := head(0xA, refs.size())
	for r: int in refs:
		out.append_array(be(r, ref_size))
	return _add(out)


## Keys and values as two lists of object indices.
func dict(key_refs: Array, value_refs: Array) -> int:
	var out := head(0xD, key_refs.size())
	for r: int in key_refs:
		out.append_array(be(r, ref_size))
	for r: int in value_refs:
		out.append_array(be(r, ref_size))
	return _add(out)


## A dictionary of plain values, each added as its natural object (a float as a 64-bit real).
func dict_of(values: Dictionary) -> int:
	var ks: Array = []
	var vs: Array = []
	for k: String in values:
		ks.append(string(k))
		vs.append(value(values[k]))
	return dict(ks, vs)


func value(v: Variant) -> int:
	match typeof(v):
		TYPE_BOOL:
			return bool_(v)
		TYPE_INT:
			return int_(v)
		TYPE_FLOAT:
			return real64(v)
		TYPE_STRING:
			return string(v)
		TYPE_PACKED_BYTE_ARRAY:
			return data(v)
		TYPE_ARRAY:
			var refs: Array = []
			for x: Variant in v:
				refs.append(value(x))
			return array(refs)
		TYPE_DICTIONARY:
			return dict_of(v)
	return null_()


## The finished file, with object `top` as its root.
func bytes(top: int, offset_size: int = 2) -> PackedByteArray:
	var out := "bplist00".to_ascii_buffer()
	var offsets: Array[int] = []
	for o in objects:
		offsets.append(out.size())
		out.append_array(o)
	var table := out.size()
	for at in offsets:
		out.append_array(be(at, offset_size))
	out.append_array(PackedByteArray([0, 0, 0, 0, 0, 0, offset_size, ref_size]))
	out.append_array(be(objects.size(), 8))
	out.append_array(be(top, 8))
	out.append_array(be(table, 8))
	return out
