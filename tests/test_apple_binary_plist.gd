extends "res://tests/test_case.gd"
## AppleBinaryPlist against binary plists built by hand in the test (tests/plist_builder.gd):
## every supported type, the extended lengths, both reference sizes, and files it must refuse.

const Builder := preload("res://tests/plist_builder.gd")
const TMP := "user://plist_test"


func run() -> void:
	_types()
	_structure()
	_refusals()
	_xml()
	_files()
	finished = true


## One of each object, in a 21-key dictionary (more than 14 keys takes the extended length).
func _everything() -> PackedByteArray:
	var b := Builder.new()
	var keys: Array = []
	var vals: Array = []
	var add := func(k: int, v: int) -> void:
		keys.append(k)
		vals.append(v)
	add.call(b.ascii("count"), b.int_(137))
	add.call(b.ascii("zero"), b.int_(0))
	add.call(b.ascii("two_bytes"), b.int_(40000))
	add.call(b.ascii("four_bytes"), b.int_(3000000000))
	add.call(b.ascii("eight_bytes"), b.int_(5000000000))
	add.call(b.ascii("negative"), b.int_(-3))
	add.call(b.ascii("sixteen_bytes"), b.int128(-42))
	add.call(b.ascii("volume"), b.real64(0.75))
	add.call(b.ascii("single"), b.real32(0.1))
	add.call(b.ascii("on"), b.bool_(true))
	add.call(b.ascii("off"), b.bool_(false))
	add.call(b.ascii("name"), b.ascii("hello"))
	add.call(b.ascii("a key longer than fourteen characters"), b.ascii("a value longer than fourteen characters"))
	add.call(b.utf16("héllo"), b.utf16("wörld ✓ 😀"))
	add.call(b.ascii("blob"), b.data(PackedByteArray([0, 1, 2])))
	add.call(b.ascii("when"), b.date(86400.5))
	add.call(b.ascii("list"), b.array([b.int_(1), b.ascii("two"), b.bool_(true)]))
	add.call(b.ascii("inner"), b.dict_of({"a": 1, "deep": {"b": "c", "pi": 3.25}}))
	add.call(b.ascii("uid"), b.uid(7))
	add.call(b.ascii("nothing"), b.null_())
	add.call(b.ascii("empty"), b.ascii(""))
	return b.bytes(b.dict(keys, vals))


func _types() -> void:
	section("every supported type")
	var bytes := _everything()
	check(AppleBinaryPlist.is_binary(bytes), "the fixture starts with bplist00")
	var v: Variant = AppleBinaryPlist.parse(bytes)
	if not check(v is Dictionary, "it parses to a dictionary"):
		return
	var d: Dictionary = v
	eq(d.size(), 21, "all 21 keys (a dictionary longer than 14 takes the extended length)")
	eq(d.get("count"), 137, "a 1-byte int")
	eq(d.get("zero"), 0, "zero")
	eq(d.get("two_bytes"), 40000, "a 2-byte int is unsigned")
	eq(d.get("four_bytes"), 3000000000, "a 4-byte int is unsigned")
	eq(d.get("eight_bytes"), 5000000000, "an 8-byte int")
	eq(d.get("negative"), -3, "a negative int (8 bytes, signed)")
	eq(d.get("sixteen_bytes"), -42, "a 16-byte int: its low 8 bytes")
	eq(typeof(d.get("count")), TYPE_INT, "an int is an int")
	eq(d.get("volume"), 0.75, "an 8-byte real")
	eq(typeof(d.get("volume")), TYPE_FLOAT, "a real is a float")
	eq(d.get("single"), UnityMath.f32(0.1), "a 4-byte real is that 32-bit float")
	eq(d.get("on"), true, "true")
	eq(d.get("off"), false, "false")
	eq(typeof(d.get("on")), TYPE_BOOL, "a bool is a bool")
	eq(d.get("name"), "hello", "an ASCII string")
	eq(d.get("a key longer than fourteen characters"), "a value longer than fourteen characters",
			"an ASCII key and value past 14 characters (extended length)")
	eq(d.get("héllo"), "wörld ✓ 😀", "a UTF-16 key and value, a surrogate pair joined")
	eq((d.get("héllo", "") as String).length(), 9, "the pair is one character")
	eq(d.get("blob"), PackedByteArray([0, 1, 2]), "data")
	eq(d.get("when"), 86400.5, "a date, as seconds since 2001-01-01")
	eq(d.get("list"), [1, "two", true], "an array")
	eq(d.get("inner"), {"a": 1, "deep": {"b": "c", "pi": 3.25}}, "a dictionary nested two deep")
	eq(d.get("uid"), 7, "a UID, as its number")
	check(d.has("nothing") and d.get("nothing") == null, "null is kept as null")
	eq(d.get("empty"), "", "an empty string")


func _structure() -> void:
	section("layouts")
	var b := Builder.new()
	b.ref_size = 2
	var top := b.dict_of({"x": 1, "label": "two-byte references", "nested": {"y": [1.5, false]}})
	eq(AppleBinaryPlist.parse(b.bytes(top, 4)), {"x": 1, "label": "two-byte references", "nested": {"y": [1.5, false]}},
			"2-byte object references and 4-byte offsets")
	eq(AppleBinaryPlist.parse(b.bytes(top, 1)), {"x": 1, "label": "two-byte references", "nested": {"y": [1.5, false]}},
			"1-byte offsets")

	var many := {}
	for i in 300:
		many["key %03d" % i] = i * 1000
	b = Builder.new()
	b.ref_size = 2
	var got: Variant = AppleBinaryPlist.parse(b.bytes(b.dict_of(many), 2))
	eq(got, many, "300 keys: more objects than one byte can number")

	b = Builder.new()
	var text := "x".repeat(300)
	eq(AppleBinaryPlist.parse(b.bytes(b.dict_of({"long": text, "wide": "é".repeat(70000)}), 4)),
			{"long": text, "wide": "é".repeat(70000)}, "strings whose length takes 2 and 4 bytes")

	b = Builder.new()
	var arr := b.value([1, 2, 3])
	eq(AppleBinaryPlist.parse(b.bytes(arr)), [1, 2, 3], "parse() returns a top-level array")
	eq(AppleBinaryPlist.read_bytes(b.bytes(arr)), {}, "read_bytes() wants a dictionary on top")
	b = Builder.new()
	eq(AppleBinaryPlist.parse(b.bytes(b.ascii("alone"))), "alone", "a top-level string")
	b = Builder.new()
	eq(AppleBinaryPlist.parse(b.bytes(b.dict([], []))), {}, "an empty dictionary")

	b = Builder.new()
	var k1 := b.ascii("kept")
	var k2 := b.int_(5)
	var one := b.int_(1)
	eq(AppleBinaryPlist.parse(b.bytes(b.dict([k1, k2], [one, one]))), {"kept": 1}, "an entry whose key is not a string is dropped")

	# The same object referred to twice (writers share equal values).
	b = Builder.new()
	var shared := b.ascii("same")
	eq(AppleBinaryPlist.parse(b.bytes(b.dict([b.ascii("a"), b.ascii("b")], [shared, shared]))), {"a": "same", "b": "same"},
			"one object referred to twice")

	b = Builder.new()
	var set_marker := b._add(PackedByteArray([0xC1, 0x00]))
	check(AppleBinaryPlist.parse(b.bytes(set_marker)) == null, "a set is not supported: null")


func _refusals() -> void:
	section("what is not a plist is refused, not crashed on")
	var bytes := _everything()
	check(AppleBinaryPlist.parse(PackedByteArray()) == null, "empty bytes")
	check(AppleBinaryPlist.parse("just some text, not a property list at all, forty bytes".to_utf8_buffer()) == null, "a text file")
	check(not AppleBinaryPlist.is_binary("PNG and friends".to_utf8_buffer()), "is_binary says no to another format")
	check(AppleBinaryPlist.parse("bplist00".to_ascii_buffer()) == null, "the signature and nothing else")
	var other := bytes.duplicate()
	other[7] = 0x31
	check(AppleBinaryPlist.parse(other) == null, "another version (bplist01)")
	check(AppleBinaryPlist.parse(bytes.slice(0, bytes.size() - 10)) == null, "a truncated file")
	var cut_ok := true
	for n in range(0, bytes.size(), 7):
		var v: Variant = AppleBinaryPlist.parse(bytes.slice(0, n))
		cut_ok = cut_ok and (v == null or v is Dictionary)
	check(cut_ok, "cut at any length: null or a dictionary, never an error")
	var junk := bytes.duplicate()
	for i in range(bytes.size() - 32, bytes.size()):
		junk[i] = 0xFF
	check(AppleBinaryPlist.parse(junk) == null, "a garbage trailer")
	var zero := bytes.duplicate()
	for i in range(bytes.size() - 32, bytes.size()):
		zero[i] = 0
	check(AppleBinaryPlist.parse(zero) == null, "a zeroed trailer")
	var far := bytes.duplicate()
	far[bytes.size() - 9] = 0x7F   # the top object: a number past the object count
	check(AppleBinaryPlist.parse(far) == null, "a top object that does not exist")
	var noise_ok := true
	var r := UnityRandom.new(31)
	for i in 200:
		var noisy := bytes.duplicate()
		for j in 12:
			noisy[r.range_int(8, noisy.size())] = r.range_int(0, 256)
		var v: Variant = AppleBinaryPlist.parse(noisy)
		noise_ok = noise_ok and (v == null or typeof(v) in [TYPE_DICTIONARY, TYPE_ARRAY, TYPE_STRING, TYPE_INT,
				TYPE_FLOAT, TYPE_BOOL, TYPE_PACKED_BYTE_ARRAY])
	check(noise_ok, "200 copies with 12 random bytes overwritten each: every one returns, none hangs")

	# An array that contains itself twice: a cycle that fans out.
	var b := Builder.new()
	var self_ref := PackedByteArray([0xA2, 0x00, 0x00])
	b._add(self_ref)
	var started := Time.get_ticks_msec()
	var cyc: Variant = AppleBinaryPlist.parse(b.bytes(0))
	check(cyc is Array and Time.get_ticks_msec() - started < 2000, "a reference cycle ends (depth is capped at %d)" % AppleBinaryPlist.MAX_DEPTH)
	var depth := 0
	var at: Variant = cyc
	while at is Array and not (at as Array).is_empty():
		depth += 1
		at = (at as Array)[0]
	eq(depth, AppleBinaryPlist.MAX_DEPTH, "nested to the cap, then null")


func _xml() -> void:
	section("the XML subset")
	var xml := "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\"><dict>" \
			+ "<key>seen</key><integer>1</integer><key>volume</key><real>0.5</real>" \
			+ "<key>name</key><string>Zoë</string><key>on</key><true/><key>off</key><false/>" \
			+ "<key>inner</key><dict><key>skipped</key><integer>9</integer></dict>" \
			+ "<key>after</key><integer>-4</integer></dict></plist>"
	eq(AppleBinaryPlist.parse_xml(xml), {"seen": 1, "volume": 0.5, "name": "Zoë", "on": true, "off": false, "after": -4},
			"integer, real, string, true and false; a nested dictionary is skipped")
	eq(AppleBinaryPlist.read_bytes(xml.to_utf8_buffer()), AppleBinaryPlist.parse_xml(xml), "read_bytes() takes XML too")
	eq(AppleBinaryPlist.parse_xml(""), {}, "empty text")
	eq(AppleBinaryPlist.parse_xml("<plist><array><integer>1</integer></array></plist>"), {}, "no top-level dictionary")


func _files() -> void:
	section("read_file")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TMP))
	var good := TMP.path_join("good.plist")
	var b := Builder.new()
	_write(good, b.bytes(b.dict_of({"music": 0, "volume": 0.25, "name": "Zoë"})))
	eq(AppleBinaryPlist.read_file(good), {"music": 0, "volume": 0.25, "name": "Zoë"}, "a binary plist from disk")
	var text := TMP.path_join("notes.txt")
	_write(text, "This is a text file. It is not a property list of either kind.\n".to_utf8_buffer())
	eq(AppleBinaryPlist.read_file(text), {}, "a file that is not a plist reads as {}")
	var image := TMP.path_join("image.bin")
	_write(image, PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0xFF, 0xFE, 0x00, 0x80]))
	eq(AppleBinaryPlist.read_file(image), {}, "a binary file that is not a plist reads as {}")
	var cut := TMP.path_join("cut.plist")
	var whole := FileAccess.get_file_as_bytes(good)
	_write(cut, whole.slice(0, whole.size() - 5))
	eq(AppleBinaryPlist.read_file(cut), {}, "a truncated plist reads as {}")
	eq(AppleBinaryPlist.read_file(TMP.path_join("missing.plist")), {}, "a missing file reads as {}")
	for f in [good, text, image, cut]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP))


func _write(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
