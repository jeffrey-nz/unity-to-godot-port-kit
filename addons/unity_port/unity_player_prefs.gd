class_name UnityPlayerPrefs
extends RefCounted
## Reads what a Unity build of your game left in PlayerPrefs, so the Godot build that replaces it
## can keep the player's settings (and saves, if the game kept them there).
##
##   var found := UnityPlayerPrefs.read("My Company", "My Game", "com.mycompany.mygame",
##           "user://unity_prefs_backup")
##   var mine := UnityPlayerPrefs.pick(found, "mygame.")          # which keys, by prefix
##   UnityPlayerPrefs.carry_over(mine, has_key, set_key)          # into your own store
##
## It only READS Unity's values and hands them to you as a Dictionary; where they go (a
## ConfigFile, your save file) is yours, through two callables. Call it once, on the first run,
## before anything reads your settings, and record that it ran: a missing or unreadable store
## gives {} and never an error, so "nothing found" must also count as done.
##
## WHERE UNITY KEPT THEM, AND WHAT THIS READS
##   iOS      <app container>/Library/Preferences/<bundle id>.plist, a binary property list.
##            Godot's user:// on iOS is inside <container>/Documents, so the container is the
##            folder above Documents. Read with AppleBinaryPlist.
##   macOS    ~/Library/Preferences/unity.<company>.<product>.plist (spaces kept), and for a
##            sandboxed build ~/Library/Containers/<bundle id>/Data/Library/Preferences/ with the
##            same file name. Read the same way. read_defaults() asks the `defaults` tool instead,
##            for one key at a time.
##   Windows  the registry, HKCU\Software\<company>\<product>, one value per key named
##            "<key>_h<hash>": ints as REG_DWORD (signed 32-bit), strings as REG_BINARY (UTF-8
##            with a closing zero). Read by running `reg query`.
##   Android, Linux, the web      not read.
##
## `company` and `product` are the Company Name and Product Name from the Unity project's Player
## settings, exactly as typed; `bundle_id` is the iOS / macOS bundle identifier.


# ── One call ────────────────────────────────────────────────────────────────────────────────

## Everything the Unity build stored on this platform, as key -> value: {} when there is nothing,
## on a platform that is not read, or when the store cannot be read.
##
## Values are as the platform kept them: from a plist an int, float, bool, String or
## PackedByteArray; from the registry an int or String. pick() makes them uniform.
##
## `backup_dir` (iOS and macOS): a folder (user:// is fine) that gets an untouched byte-for-byte
## copy of the plist before it is parsed, named as the original, once, never overwritten, so the
## player's data survives whatever the import gets wrong. "" keeps no copy.
static func read(company: String, product: String, bundle_id: String = "", backup_dir: String = "") -> Dictionary:
	match OS.get_name():
		"Windows":
			return read_registry(registry_key(company, product))
		"iOS", "macOS":
			return read_plists(plist_paths(company, product, bundle_id), backup_dir)
	return {}


# ── iOS and macOS: property lists ───────────────────────────────────────────────────────────

## The macOS preferences domain: "unity.<company>.<product>".
static func plist_domain(company: String, product: String) -> String:
	return "unity.%s.%s" % [company, product]


## Where the plist would be, most likely first. The last three arguments are for tests: the
## platform name, Godot's user data folder and the HOME folder.
static func plist_paths(company: String, product: String, bundle_id: String, os_name: String = "",
		user_data_dir: String = "", home: String = "") -> PackedStringArray:
	if os_name == "":
		os_name = OS.get_name()
	var out := PackedStringArray()
	if os_name == "iOS":
		if bundle_id == "":
			return out
		if user_data_dir == "":
			user_data_dir = OS.get_user_data_dir()
		# The container: the folder holding Documents (user:// is Documents, or a folder inside
		# it). If no folder on the way up is called Documents, the folder above user://.
		var container := user_data_dir.get_base_dir()
		var at := user_data_dir
		while at.length() > 1:
			if at.get_file() == "Documents":
				container = at.get_base_dir()
				break
			at = at.get_base_dir()
		out.append(container.path_join("Library/Preferences/%s.plist" % bundle_id))
	elif os_name == "macOS":
		if home == "":
			home = OS.get_environment("HOME")
		if home != "":
			var domain := plist_domain(company, product)
			out.append(home.path_join("Library/Preferences/%s.plist" % domain))
			if bundle_id != "":
				out.append(home.path_join("Library/Containers/%s/Data/Library/Preferences/%s.plist" % [bundle_id, domain]))
	return out


## The first of `paths` that exists and parses to a non-empty dictionary. Each file that exists
## is backed up first (see read()), whether or not it then parses.
static func read_plists(paths: PackedStringArray, backup_dir: String = "") -> Dictionary:
	for p in paths:
		if not FileAccess.file_exists(p):
			continue
		if backup_dir != "":
			backup(p, backup_dir.path_join(p.get_file()))
		var d := AppleBinaryPlist.read_file(p)
		if not d.is_empty():
			return d
	return {}


## Copy `src` byte for byte to `dst`, unless something is already at `dst`. Makes the folder,
## and reads the copy back to prove it. True if a whole copy is at `dst` afterwards.
static func backup(src: String, dst: String) -> bool:
	if FileAccess.file_exists(dst):
		return true
	if not FileAccess.file_exists(src):
		return false
	var bytes := FileAccess.get_file_as_bytes(src)
	if bytes.is_empty() and FileAccess.get_open_error() != OK:
		push_warning("UnityPlayerPrefs: could not read %s to back it up" % src.get_file())
		return false
	var folder := dst.get_base_dir()
	if folder != "" and not DirAccess.dir_exists_absolute(_absolute(folder)):
		DirAccess.make_dir_recursive_absolute(_absolute(folder))
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		push_warning("UnityPlayerPrefs: could not write the backup %s" % dst)
		return false
	f.store_buffer(bytes)
	f.close()
	var ok := FileAccess.get_file_as_bytes(dst) == bytes
	if not ok:
		push_warning("UnityPlayerPrefs: the backup %s does not match its source" % dst)
	return ok


## macOS only: ask `defaults read <domain> <key>` for each of `keys`. Every value found comes
## back as a String (a number as its digits); a key that is missing or empty is left out.
## {} on any other platform.
static func read_defaults(domain: String, keys: PackedStringArray) -> Dictionary:
	var found := {}
	if OS.get_name() != "macOS":
		return found
	for k in keys:
		var out: Array = []
		if OS.execute("defaults", ["read", domain, k], out, true) == 0 and not out.is_empty():
			var v := String(out[0]).strip_edges()
			if v != "":
				found[k] = v
	return found


# ── Windows: the registry ───────────────────────────────────────────────────────────────────

## "HKCU\Software\<company>\<product>".
static func registry_key(company: String, product: String) -> String:
	return "HKCU\\Software\\%s\\%s" % [company, product]


## Windows only: the PlayerPrefs under `reg_key`, as parse_registry() reads them. {} on any other
## platform, when the key does not exist, or when `reg` cannot be run.
static func read_registry(reg_key: String, include_engine_keys: bool = false) -> Dictionary:
	if OS.get_name() != "Windows":
		return {}
	var out: Array = []
	if OS.execute("reg", ["query", reg_key], out, true) != 0 or out.is_empty():
		return {}
	return parse_registry(String(out[0]), include_engine_keys)


## The output of `reg query <key>` as key -> int or String. Pure, so it can be tested anywhere.
##
## Each value line is "    <key>_h<hash>    <type>    <data>". The "_h<hash>" is cut off the name.
## REG_DWORD is a signed 32-bit int; REG_BINARY is UTF-8 text with its closing zero dropped.
## Lines of any other shape or type are skipped, and so are the engine's own keys (those starting
## "Screenmanager", "unity" or "Unity": the window size, session counters), unless
## `include_engine_keys` is true. A key of your own that starts with one of those needs it true.
static func parse_registry(text: String, include_engine_keys: bool = false) -> Dictionary:
	var out := {}
	for line in text.split("\n"):
		var parts := line.strip_edges().split("    ", false)
		if parts.size() != 3:
			continue
		var raw: String = parts[0].strip_edges()
		var kind: String = parts[1].strip_edges()
		var data: String = parts[2].strip_edges()
		var key := key_of_value_name(raw)
		if key == "":
			continue
		if not include_engine_keys and is_engine_key(key):
			continue
		if kind == "REG_DWORD":
			var v := data.hex_to_int()
			if v >= 0x80000000:
				v -= 0x100000000
			out[key] = v
		elif kind == "REG_BINARY":
			var bytes := data.hex_decode()
			if bytes.size() > 0 and bytes[bytes.size() - 1] == 0:
				bytes = bytes.slice(0, bytes.size() - 1)
			out[key] = bytes.get_string_from_utf8()
	return out


## "<key>_h<hash>" as its key, or "" if the name does not have that shape.
static func key_of_value_name(value_name: String) -> String:
	var cut := value_name.rfind("_h")
	if cut <= 0 or not value_name.substr(cut + 2).is_valid_int():
		return ""
	return value_name.substr(0, cut)


## True for the keys the engine writes for itself.
static func is_engine_key(key: String) -> bool:
	return key.begins_with("Screenmanager") or key.begins_with("unity") or key.begins_with("Unity")


## The number after "_h" in a key's registry value name: hash = 5381, then for each byte of the
## key's UTF-8, hash = (hash * 33) XOR byte, in 32 bits. Checked against 23 names read from a
## real registry (tests/fixtures/registry_names.txt), all of them ASCII.
static func key_hash(key: String) -> int:
	var h := 5381
	for c in key.to_utf8_buffer():
		h = ((h * 33) ^ c) & 0xFFFFFFFF
	return h


## The registry value name of a key: "<key>_h<hash>".
static func value_name_of_key(key: String) -> String:
	return "%s_h%d" % [key, key_hash(key)]


# ── Choosing keys and carrying them over ────────────────────────────────────────────────────

## The entries of `values` you want, with uniform types. Returns a new Dictionary.
##
## `keep` says which keys:
##   a String                 every key that starts with it ("" keeps all)
##   an Array or PackedStringArray       exactly those keys
##   a Callable(key: String) -> bool     your own rule
##
## Each value is then typed by what the platform stored:
##   String -> String      int, bool -> int      float -> float
##   PackedByteArray -> String (text kept as data: UTF-8, closing zeros dropped)
##   anything else (an array, a nested dictionary, null) is left out.
##
## `types` overrides that for keys whose type you know, as {key: TYPE_INT or TYPE_FLOAT}:
##   TYPE_INT      an int, float or bool becomes an int; anything else is left out
##   TYPE_FLOAT    an int or float becomes a float; anything else is left out
## Use it for a key list that must not take a wrongly typed value.
static func pick(values: Dictionary, keep: Variant = "", types: Dictionary = {}) -> Dictionary:
	var out := {}
	var keys: Array = values.keys()
	keys.sort()
	for k: Variant in keys:
		if typeof(k) != TYPE_STRING or not _wanted(k, keep):
			continue
		var x: Variant = values[k]
		if types.has(k):
			match int(types[k]):
				TYPE_INT:
					if typeof(x) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
						out[k] = int(x)
				TYPE_FLOAT:
					if typeof(x) in [TYPE_INT, TYPE_FLOAT]:
						out[k] = float(x)
			continue
		match typeof(x):
			TYPE_STRING:
				out[k] = x
			TYPE_INT, TYPE_BOOL:
				out[k] = int(x)
			TYPE_FLOAT:
				out[k] = x
			TYPE_PACKED_BYTE_ARRAY:
				var b: PackedByteArray = x
				while not b.is_empty() and b[b.size() - 1] == 0:
					b = b.slice(0, b.size() - 1)
				out[k] = b.get_string_from_utf8()
	return out


static func _wanted(key: String, keep: Variant) -> bool:
	match typeof(keep):
		TYPE_STRING:
			return key.begins_with(keep)
		TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY:
			return key in keep
		TYPE_CALLABLE:
			return (keep as Callable).is_valid() and bool((keep as Callable).call(key))
	return false


## Hand each of `values` to your own store, in key order, WITHOUT overwriting: a key for which
## `has_key.call(key)` is true is left alone, so nothing the Godot build has already written is
## replaced. Returns how many were stored.
##
##   has_key     func(key: String) -> bool
##   set_key     func(key: String, value: Variant) -> void
##   sanitise    optional func(key: String, value: Variant) -> Variant: what to store instead,
##               or null to leave the key out (trim a name, clamp a volume)
static func carry_over(values: Dictionary, has_key: Callable, set_key: Callable, sanitise: Callable = Callable()) -> int:
	var n := 0
	var keys: Array = values.keys()
	keys.sort()
	for k: Variant in keys:
		if has_key.is_valid() and has_key.call(k):
			continue
		var v: Variant = values[k]
		if sanitise.is_valid():
			v = sanitise.call(k, v)
			if v == null:
				continue
		set_key.call(k, v)
		n += 1
	return n


static func _absolute(p: String) -> String:
	return ProjectSettings.globalize_path(p) if p.begins_with("user://") or p.begins_with("res://") else p
