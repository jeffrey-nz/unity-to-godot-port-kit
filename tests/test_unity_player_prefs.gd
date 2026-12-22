extends "res://tests/test_case.gd"
## UnityPlayerPrefs: where the plist is looked for, reading and backing one up, the registry
## text parser and value names, and choosing and carrying values over.
##
## Reading the real registry (`reg query`) and `defaults read` only happen on their own
## platforms; here they are checked to return {} wherever they cannot apply, and the parsing is
## tested from text.

const Builder := preload("res://tests/plist_builder.gd")
const TMP := "user://prefs_test"


func run() -> void:
	_paths()
	_plist_files()
	_registry_text()
	_registry_names()
	_platform_guards()
	_pick()
	_carry_over()
	finished = true


func _paths() -> void:
	section("where the plist is looked for")
	eq(UnityPlayerPrefs.plist_domain("Example Studio", "Example Game"), "unity.Example Studio.Example Game",
			"the macOS domain keeps spaces")
	var ios := "/var/mobile/Containers/Data/Application/0000-AAAA"
	eq(Array(UnityPlayerPrefs.plist_paths("Example Studio", "Example Game", "com.example.game", "iOS", ios + "/Documents")),
			[ios + "/Library/Preferences/com.example.game.plist"], "iOS: the container is the folder above Documents")
	eq(Array(UnityPlayerPrefs.plist_paths("Example Studio", "Example Game", "com.example.game", "iOS", ios + "/Documents/saves/slot")),
			[ios + "/Library/Preferences/com.example.game.plist"], "iOS: user:// in a folder inside Documents")
	eq(Array(UnityPlayerPrefs.plist_paths("Example Studio", "Example Game", "com.example.game", "iOS", ios + "/Data")),
			[ios + "/Library/Preferences/com.example.game.plist"], "iOS: no Documents on the way up, so the folder above user://")
	eq(UnityPlayerPrefs.plist_paths("Example Studio", "Example Game", "", "iOS", ios + "/Documents").size(), 0,
			"iOS: no bundle id, nowhere to look")
	eq(Array(UnityPlayerPrefs.plist_paths("Example Studio", "Example Game", "com.example.game", "macOS", "", "/home/player")), [
			"/home/player/Library/Preferences/unity.Example Studio.Example Game.plist",
			"/home/player/Library/Containers/com.example.game/Data/Library/Preferences/unity.Example Studio.Example Game.plist",
			], "macOS: the user's preferences, then a sandboxed build's container")
	eq(Array(UnityPlayerPrefs.plist_paths("Example Studio", "Example Game", "", "macOS", "", "/home/player")),
			["/home/player/Library/Preferences/unity.Example Studio.Example Game.plist"], "macOS: no bundle id, no container path")
	for os_name: String in ["Windows", "Android", "Linux", "Web"]:
		eq(UnityPlayerPrefs.plist_paths("Example Studio", "Example Game", "com.example.game", os_name, "/x/Documents", "/home/player").size(),
				0, "%s: no plist" % os_name)
	eq(UnityPlayerPrefs.registry_key("Example Studio", "Example Game"), "HKCU\\Software\\Example Studio\\Example Game", "the registry key")


func _plist_files() -> void:
	section("reading a plist and keeping a copy")
	_wipe()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TMP))
	var b := Builder.new()
	var bytes := b.bytes(b.dict_of({"game.music_on": 0, "game.volume": 0.75, "game.slot.0": "level=3;stars=7",
			"game.name": "Zoë".to_utf8_buffer(), "unity.cloud_userid": "0123456789abcdef"}))
	var plist := TMP.path_join("source/com.example.game.plist")
	_write(plist, bytes)
	var junk := TMP.path_join("source/junk.plist")
	_write(junk, "not a plist".to_utf8_buffer())
	var missing := TMP.path_join("source/missing.plist")
	var backups := TMP.path_join("backups/deeper")

	var d := UnityPlayerPrefs.read_plists(PackedStringArray([missing, junk, plist]), backups)
	eq(d.size(), 5, "the first file that parses is read (a missing one and an unreadable one come first)")
	eq(d.get("game.slot.0"), "level=3;stars=7", "a save kept as a string")
	eq(FileAccess.get_file_as_bytes(backups.path_join("com.example.game.plist")), bytes, "the plist is copied byte for byte, the folder made")
	eq(FileAccess.get_file_as_bytes(backups.path_join("junk.plist")), "not a plist".to_utf8_buffer(),
			"a file that would not parse is kept too")
	check(not FileAccess.file_exists(backups.path_join("missing.plist")), "nothing is made for a missing file")

	var b2 := Builder.new()
	_write(plist, b2.bytes(b2.dict_of({"game.music_on": 1})))
	eq(UnityPlayerPrefs.read_plists(PackedStringArray([plist]), backups), {"game.music_on": 1}, "a second read sees the file as it now is")
	eq(FileAccess.get_file_as_bytes(backups.path_join("com.example.game.plist")), bytes, "and the first backup is never overwritten")
	check(UnityPlayerPrefs.backup(plist, backups.path_join("com.example.game.plist")), "backup() says a copy is there")
	check(not UnityPlayerPrefs.backup(missing, backups.path_join("other.plist")), "backup() of a missing file is false")
	eq(UnityPlayerPrefs.read_plists(PackedStringArray([missing, junk])), {}, "nothing readable: {}")
	eq(UnityPlayerPrefs.read_plists(PackedStringArray()), {}, "nowhere to look: {}")
	var before := _count(backups)
	UnityPlayerPrefs.read_plists(PackedStringArray([plist]))
	eq(_count(backups), before, "no backup folder given, no copy made")
	_wipe()


## `reg query` text. The first block is the shape the tool prints (CRLF line ends, a blank line,
## the key, one line per value, then any subkeys); its "Screenmanager", "Unity" and "unity." lines
## are the engine's own and are as a real registry holds them.
func _registry_text() -> void:
	section("the registry: parsing `reg query` output")
	var text := FileAccess.get_file_as_string("res://tests/fixtures/reg_query.txt").replace("\r", "").replace("\n", "\r\n")
	var r := UnityPlayerPrefs.parse_registry(text)
	eq(r, {"settings.music_on": 1, "settings.volume_step": 6, "score.delta": -10, "player.venue": "blue", "player.name": "Zoë"},
			"the game's own values: REG_DWORD as a signed int, REG_BINARY as UTF-8 text without its closing zero")
	eq(typeof(r.get("settings.music_on")), TYPE_INT, "a REG_DWORD is an int")
	eq(typeof(r.get("player.venue")), TYPE_STRING, "a REG_BINARY is a String")
	check(not r.has("Screenmanager Resolution Width") and not r.has("UnitySelectMonitor") and not r.has("unity.player_session_count"),
			"the engine's own keys are left behind")
	check(not r.has("notes"), "a value of another type (REG_SZ) is skipped")
	var all := UnityPlayerPrefs.parse_registry(text, true)
	eq(all.size(), 11, "with include_engine_keys: all eleven DWORD and BINARY values")
	eq(all.get("Screenmanager Resolution Width"), 0x640, "an engine key, when asked for")
	eq(all.get("unity.player_session_count"), "7", "an engine string, when asked for")
	eq(UnityPlayerPrefs.parse_registry(text.replace("\r\n", "\n")), r, "LF line ends read the same")

	var plain := "HKEY_CURRENT_USER\\Software\\Example Studio\\Example Game\n    key_Drive_0_h1234    REG_DWORD    0x5\n    neg_h99    REG_DWORD    0xffffffff\n    name_h77    REG_BINARY    4a4b00\n    UnitySelectMonitor_h5    REG_DWORD    0x1\n    Screenmanager Resolution_h6    REG_DWORD    0x1\n"
	var p := UnityPlayerPrefs.parse_registry(plain)
	eq(p.get("key_Drive_0", -1), 5, "a REG_DWORD (a key with underscores of its own)")
	eq(p.get("neg", 0), -1, "0xffffffff is -1: the ints are signed 32-bit")
	eq(p.get("name", ""), "JK", "a REG_BINARY string in lower-case hex, its closing zero dropped")
	check(not p.has("UnitySelectMonitor") and not p.has("Screenmanager Resolution"), "the engine's own keys are left behind")
	eq(p.size(), 3, "three values")

	eq(UnityPlayerPrefs.parse_registry(""), {}, "empty text")
	eq(UnityPlayerPrefs.parse_registry("ERROR: The system was unable to find the specified registry key or value.\r\n"), {},
			"the tool's error message")
	eq(UnityPlayerPrefs.parse_registry("    (Default)    REG_SZ    (value not set)\n    plain_name    REG_DWORD    0x1\n    name_hxyz    REG_DWORD    0x1\n"),
			{}, "value names without _h<number> are not PlayerPrefs")
	eq(UnityPlayerPrefs.parse_registry("    max_h1    REG_DWORD    0x7fffffff\n    min_h2    REG_DWORD    0x80000000\n    none_h3    REG_BINARY    00\n"),
			{"max": 2147483647, "min": -2147483648, "none": ""}, "int.MaxValue, int.MinValue and an empty string")


func _registry_names() -> void:
	section("the registry: value names (<key>_h<hash>)")
	var lines := FileAccess.get_file_as_string("res://tests/fixtures/registry_names.txt").strip_edges().split("\n")
	eq(lines.size(), 23, "23 names read from a real registry")
	for line in lines:
		var name := line.strip_edges()
		var key := UnityPlayerPrefs.key_of_value_name(name)
		check(key != "" and name.begins_with(key + "_h"), "%s: the key is cut from the name" % name)
		eq(UnityPlayerPrefs.value_name_of_key(key), name, "the value name of '%s'" % key)
		check(UnityPlayerPrefs.is_engine_key(key), "'%s' is one of the engine's own keys" % key)
	eq(UnityPlayerPrefs.key_of_value_name("score_h123"), "score", "a key")
	eq(UnityPlayerPrefs.key_of_value_name("high_hat_h123"), "high_hat", "a key that itself contains _h: the LAST one is cut")
	eq(UnityPlayerPrefs.key_of_value_name("score"), "", "no hash: not a PlayerPrefs name")
	eq(UnityPlayerPrefs.key_of_value_name("score_h"), "", "nothing after _h")
	eq(UnityPlayerPrefs.key_of_value_name("score_h12x"), "", "not a number after _h")
	eq(UnityPlayerPrefs.key_of_value_name("_h123"), "", "no key before _h")
	eq(UnityPlayerPrefs.key_hash(""), 5381, "the hash of an empty key is its starting value")
	check(not UnityPlayerPrefs.is_engine_key("settings.music_on"), "a game's key is not an engine key")
	check(UnityPlayerPrefs.is_engine_key("unity_style"), "a game's key that starts with 'unity' is taken for one")


func _platform_guards() -> void:
	section("the platform readers are guarded")
	var here := OS.get_name()
	var nobody := "No Such Studio 5f1c9e"
	if here == "Windows":
		eq(UnityPlayerPrefs.read_registry(UnityPlayerPrefs.registry_key(nobody, "No Such Game")), {},
				"Windows: a registry key that does not exist reads as {}")
	else:
		eq(UnityPlayerPrefs.read_registry(UnityPlayerPrefs.registry_key(nobody, "No Such Game")), {},
				"%s: read_registry does nothing off Windows" % here)
	if here == "macOS":
		eq(UnityPlayerPrefs.read_defaults(UnityPlayerPrefs.plist_domain(nobody, "No Such Game"), PackedStringArray(["a"])), {},
				"macOS: a domain that does not exist reads as {}")
	else:
		eq(UnityPlayerPrefs.read_defaults("unity.%s.No Such Game" % nobody, PackedStringArray(["a"])), {},
				"%s: read_defaults does nothing off macOS" % here)
	eq(UnityPlayerPrefs.read(nobody, "No Such Game", "invalid.no-such-studio.no-such-game"), {},
			"%s: read() of a game that was never installed is {}" % here)


func _pick() -> void:
	section("pick: which keys, and their types")
	var found := {
		"game.music_on": false, "game.shots": 137, "game.volume": 0.75, "game.slot.0": "level=3",
		"game.name": PackedByteArray([0x5A, 0x6F, 0xC3, 0xAB, 0, 0]), "game.list": [1, 2], "game.inner": {"a": 1},
		"game.nothing": null, "other.key": 5, "unity.cloud_userid": "abc",
	}
	eq(UnityPlayerPrefs.pick(found, "game."),
			{"game.music_on": 0, "game.shots": 137, "game.volume": 0.75, "game.slot.0": "level=3", "game.name": "Zoë"},
			"by prefix: a bool as an int, data as text without closing zeros; arrays, dictionaries and null left out")
	eq(typeof(UnityPlayerPrefs.pick(found, "game.").get("game.music_on")), TYPE_INT, "a bool becomes an int")
	eq(UnityPlayerPrefs.pick(found, "game.").keys(), ["game.music_on", "game.name", "game.shots", "game.slot.0", "game.volume"],
			"in key order")
	eq(UnityPlayerPrefs.pick(found).size(), 7, "no rule keeps every key that has a storable value")
	eq(UnityPlayerPrefs.pick(found, ["game.shots", "other.key", "absent"]), {"game.shots": 137, "other.key": 5}, "by a list of keys")
	eq(UnityPlayerPrefs.pick(found, PackedStringArray(["game.volume"])), {"game.volume": 0.75}, "by a PackedStringArray")
	eq(UnityPlayerPrefs.pick(found, func(k: String) -> bool: return k.ends_with("_on") or k == "other.key"),
			{"game.music_on": 0, "other.key": 5}, "by a callable")
	eq(UnityPlayerPrefs.pick(found, 42), {}, "a rule of another type keeps nothing")

	var typed := {"a": 1.0, "b": true, "c": "7", "d": 3, "e": 2, "f": "x", "g": false, "h": 4.9}
	var types := {"a": TYPE_INT, "b": TYPE_INT, "c": TYPE_INT, "d": TYPE_FLOAT, "f": TYPE_FLOAT, "g": TYPE_FLOAT, "h": TYPE_INT}
	var got := UnityPlayerPrefs.pick(typed, "", types)
	eq(got, {"a": 1, "b": 1, "d": 3.0, "e": 2, "h": 4}, "typed keys: a float or bool to an int, an int to a float; a wrong type is left out")
	check(typeof(got.get("a")) == TYPE_INT and typeof(got.get("d")) == TYPE_FLOAT and typeof(got.get("h")) == TYPE_INT,
			"and the stored types are the ones asked for")
	check(not got.has("c") and not got.has("f") and not got.has("g"), "a string for an int key, a string or bool for a float key: skipped")


func _carry_over() -> void:
	section("carry_over: into your own store, never overwriting")
	var store := {"game.volume": 0.2}
	var order: Array[String] = []
	var has_key := func(k: String) -> bool: return store.has(k)
	var set_key := func(k: String, v: Variant) -> void:
		store[k] = v
		order.append(k)
	var n := UnityPlayerPrefs.carry_over({"game.volume": 0.75, "game.shots": 137, "game.music_on": 0}, has_key, set_key)
	eq(n, 2, "two of three came over")
	eq(store, {"game.volume": 0.2, "game.shots": 137, "game.music_on": 0}, "a key the new build already wrote is not overwritten")
	eq(order, ["game.music_on", "game.shots"] as Array[String], "in key order")
	eq(UnityPlayerPrefs.carry_over({"game.shots": 1}, has_key, set_key), 0, "a second run changes nothing")
	eq(store.get("game.shots"), 137, "the first value stays")

	var tidy := func(_k: String, v: Variant) -> Variant:
		var clean := ""
		for ch in str(v).to_upper():
			if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
				clean += ch
		return clean.substr(0, 3) if clean != "" else null
	var names := {}
	n = UnityPlayerPrefs.carry_over({"initials": "a.b!c7", "nick": "!!!"}, func(k: String) -> bool: return names.has(k),
			func(k: String, v: Variant) -> void: names[k] = v, tidy)
	eq(n, 1, "the sanitiser dropped one")
	eq(names, {"initials": "ABC"}, "each value goes through the sanitiser; null leaves the key out")

	var all := {"a": 1}
	n = UnityPlayerPrefs.carry_over({"a": 2, "b": 3}, Callable(), func(k: String, v: Variant) -> void: all[k] = v)
	eq(n, 2, "with no has_key, everything is stored")
	eq(all, {"a": 2, "b": 3}, "and existing values are replaced")
	eq(UnityPlayerPrefs.carry_over({}, has_key, set_key), 0, "nothing found, nothing stored")

	# The whole path: a plist as the old build left it, into a ConfigFile.
	var b := Builder.new()
	var bytes := b.bytes(b.dict_of({"game.music_on": 0, "game.volume": 0.75, "game.slot.0": "level=3;stars=7",
			"Screenmanager Is Fullscreen mode": 1}))
	var cfg := ConfigFile.new()
	cfg.set_value("prefs", "game.volume", 1.0)
	n = UnityPlayerPrefs.carry_over(UnityPlayerPrefs.pick(AppleBinaryPlist.read_bytes(bytes), "game."),
			func(k: String) -> bool: return cfg.has_section_key("prefs", k),
			func(k: String, v: Variant) -> void: cfg.set_value("prefs", k, v))
	eq(n, 2, "plist to ConfigFile: two values carried over")
	check(cfg.get_value("prefs", "game.music_on") == 0 and cfg.get_value("prefs", "game.slot.0") == "level=3;stars=7"
			and cfg.get_value("prefs", "game.volume") == 1.0 and not cfg.has_section_key("prefs", "Screenmanager Is Fullscreen mode"),
			"the settings and the save are there, the newer volume kept, the engine's key left behind")


func _write(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _count(dir: String) -> int:
	return DirAccess.get_files_at(dir).size()


func _wipe() -> void:
	_wipe_dir(ProjectSettings.globalize_path(TMP))


func _wipe_dir(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_wipe_dir(dir.path_join(d))
	DirAccess.remove_absolute(dir)
