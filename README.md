# Unity to Godot Port Kit

For carrying a shipped Unity game over to Godot 4 without your players noticing the engine
changed: their settings and saves come with them, seeded levels stay the levels they learnt, and
numbers round the way they did before.

Four small GDScript classes, a twenty-line C++ fix for iOS, and the tests that hold them to values
recorded from the engine.

## What breaks for players when a game changes engine

Rewriting the game is your problem. These three are your players' problems, and they arrive with
the update:

1. **Saved settings vanish.** Unity keeps `PlayerPrefs` in a place that belongs to the operating
   system: a property list on iOS and macOS, the registry on Windows. A Godot build reads none of
   them, so the player who muted the music two years ago is greeted by the music, and a game that
   kept its saves in `PlayerPrefs` starts everyone from the beginning.
2. **Seeded levels change.** A level dealt from `Random.InitState(1234)` is a fixed level only
   while the generator is the same one. Godot's generator deals something else from the same seed.
   Daily challenges, hand-picked seeds and anything a player memorised are gone.
3. **Numbers round differently.** `Mathf.RoundToInt(2.5f)` is 2; `roundi(2.5)` is 3. `Mathf.Lerp`
   clamps; `lerp()` does not. C#'s `float` is 32-bit and its `int` wraps at 32 bits; GDScript's are
   64-bit. A score, a spawn count or a tie between two equidistant points comes out one off, and
   the game is subtly not the one that shipped.

On iOS there is a fourth, worse one: the update can hang on the launch screen. See
[The iOS launch fix](#the-ios-launch-fix).

## What is in the box

| Class | What it does |
|---|---|
| `UnityRandom` | The sequence `UnityEngine.Random` produces, bit for bit. |
| `UnityMath` | `Mathf`'s rounding and clamping rules, C#'s 32-bit int wrapping, and 32-bit float rounding. |
| `UnityPlayerPrefs` | Finds and reads the PlayerPrefs a Unity build left behind on iOS, macOS and Windows. |
| `AppleBinaryPlist` | A reader for Apple binary property lists (`bplist00`), which Godot does not have. |
| `extras/ios/ios_forget_scene_sessions.cpp` | Stops an updated install hanging on the launch screen on iOS. |

All of it is an independent reimplementation written for compatibility and verified against
values recorded from the engine. It contains no Unity source code.

The output shown in the examples below was produced by running them on Godot 4.6.2.

### UnityRandom

```gdscript
var rng := UnityRandom.new(13)          # Random.InitState(13)
print([rng.range_int(0, 97), rng.range_int(0, 97), rng.range_int(0, 97)])
```

```
[5, 21, 93]
```

Those are the first three values of `Random.Range(0, 97)` after `Random.InitState(13)` in Unity
6000.5; the test fixture holds thirty draws for each of four seeds.

| Member | Unity |
|---|---|
| `UnityRandom.new(seed)`, `init_state(seed)` | `Random.InitState(seed)` |
| `range_int(min, max)` | `Random.Range(int, int)`, max exclusive |
| `range_float(min, max)` | `Random.Range(float, float)` |
| `value()` | `Random.value`, 0 to 1 with both ends included |
| `get_state()`, `set_state(state)` | `Random.state`, as the four signed 32-bit words `s0`..`s3` the engine's JSON serialiser prints |
| `next_uint()` | the raw 32-bit draw the others are made from |

`UnityRandom.new(13).get_state()` prints `[13, 2086795810, -1334714005, -595774920]`, so a state a
save file holds can be put straight back with `set_state`.

Unity's generator is one global object and this is an instance. Code that shared the global must
share one instance and keep its calls in the same order, since every draw moves the state.
`range_int` with an empty or backwards range returns `min` and draws nothing.

Not included: `insideUnitCircle`, `insideUnitSphere`, `onUnitSphere`, `rotation`,
`rotationUniform` and `ColorHSV`. No values were recorded for them, so they were not written.

### UnityMath

```gdscript
print(roundi(2.5), " ", UnityMath.round_to_int(2.5), " ", UnityMath.round_to_int(3.5), " ", UnityMath.round_to_int(-2.5))
print(lerpf(10.0, 20.0, 1.5), " ", UnityMath.lerp(10.0, 20.0, 1.5))
print(fmod(-0.25, 1.0), " ", UnityMath.repeat(-0.25, 1.0))
print(UnityMath.wrap32(2147483647 + 1), " ", UnityMath.mul32(0xDEADBEEF, 0x9E3779B9), " ", UnityMath.float_to_int32(INF))
print(0.1 + 0.2, " ", UnityMath.f32(UnityMath.f32(0.1) + UnityMath.f32(0.2)))
```

```
3 2 4 -2
25.0 20.0
-0.25 0.75
-2147483648 2452025783 2147483647
0.3 0.30000001192093
```

**Mathf rules**

| Function | Rule |
|---|---|
| `round_to_int(x)` | `Mathf.RoundToInt`: a half goes to the even neighbour (banker's rounding). |
| `floor_to_int(x)` | `Mathf.FloorToInt`. |
| `clamp(v, lo, hi)`, `clamp01(v)` | `Mathf.Clamp`, `Mathf.Clamp01`. NaN and negative zero pass through. |
| `lerp(a, b, t)` | `Mathf.Lerp`: `t` is clamped to 0..1. |
| `lerp_unclamped(a, b, t)` | `Mathf.LerpUnclamped`. |
| `lerp_vector2`, `lerp_color` | `Vector2.Lerp`, `Color.Lerp`: clamped. |
| `inverse_lerp(a, b, v)` | `Mathf.InverseLerp`: clamped, and 0 when `a == b`. |
| `repeat(t, length)` | `Mathf.Repeat`: a floored modulo, never negative. |
| `smooth_step(from, to, t)` | `Mathf.SmoothStep`: the Hermite curve between two values, `t` clamped. |
| `move_towards(current, target, max_delta)` | `Mathf.MoveTowards`. |

**C# integers**

| Function | Rule |
|---|---|
| `wrap32(x)` | An int wrapped to 32 bits, as unchecked C# `int` arithmetic leaves it. |
| `mul32(a, b)` | `uint * uint` modulo 2^32, without overflowing GDScript's 64-bit int on the way. |
| `trunc_to_int(x)` | `(int)x` for a value in range: toward zero. |
| `float_to_int32(x)` | `(int)x` as .NET 8 does it: saturating at the int range, NaN to 0. |

**32-bit floats.** `f32(x)` rounds a value to the nearest 32-bit float. It matters wherever two
results are compared and a tie decides something, because a tie in 32 bits is usually not a tie in
64. Where to round depends on what ran your C#:

- *Mono (the editor, and a Mono player)* evaluates a float expression in double precision and
  rounds only when the value is stored: into a local, a field, a vector component, a float
  parameter or a `Mathf` result. Every float literal is a 32-bit constant. Wrap each store and each
  literal: `var u := UnityMath.f32(c * col_step + stagger)`. Helpers: `v32`, `vec32`, `v_add`,
  `v_sub`, `v_mul`, `v_sqr`, `v_mag`, `v_norm`, `sq_dist32`, `fsin`, `fcos`, `fatan2`, `fsqrt`,
  `fasin`, `fpow`, `frepeat`, `finverse_lerp`, `flerp`.
- *IL2CPP device builds and the .NET JIT* round after every operation. Wrap each step:
  `UnityMath.f32(lo + UnityMath.f32(UnityMath.f32(hi - lo) * v))`. Helpers: `dist32`, `cross32`,
  `closest32`, `norm`.

The two really do differ: over 5,000 random pairs of points in the tests, the squared distance
comes out one unit in the last place apart for some of them. Pick the family that matches the
build your players had, and check it against a dump from that build.

`f32` relies on Godot's `Vector2` being 32-bit, which it is in a standard build. In a
double-precision build use `f32_via_array`; `is_single_precision_build()` tells you which you
have.

### UnityPlayerPrefs

```gdscript
# Once, on the first run of the Godot build, before anything reads your settings.
func import_unity_settings(cfg: ConfigFile) -> void:
	if cfg.get_value("meta", "unity_import_done", false):
		return
	var found := UnityPlayerPrefs.read("Example Studio", "Example Game", "com.example.game",
			"user://unity_backup")
	var mine := UnityPlayerPrefs.pick(found, "settings.")
	UnityPlayerPrefs.carry_over(mine,
			func(key: String) -> bool: return cfg.has_section_key("prefs", key),
			func(key: String, value: Variant) -> void: cfg.set_value("prefs", key, value))
	cfg.set_value("meta", "unity_import_done", true)     # also when nothing was found
	cfg.save("user://settings.cfg")
```

The class reads and hands you a `Dictionary`; where the values go is yours, through two callables.

- `read(company, product, bundle_id, backup_dir)` picks the store for the platform it is running
  on and returns `{}` when there is nothing there, the platform is not one it reads, or the store
  cannot be read. It never raises an error, so record that the import ran even when it found
  nothing. `company` and `product` are the Company Name and Product Name from the Unity project's
  Player settings, exactly as typed.
- `backup_dir`: on iOS and macOS the plist is copied there byte for byte before it is parsed, once,
  never overwritten. If the import gets something wrong, the player's data is still on the device
  for a later version to read properly.
- `pick(values, keep, types)` chooses keys by prefix, by a list or by a callable, and makes the
  types uniform: a bool becomes an int (as PlayerPrefs has no bool), text stored as data becomes a
  String. `types` forces `TYPE_INT` or `TYPE_FLOAT` on named keys and leaves out a value of the
  wrong type.
- `carry_over(values, has_key, set_key, sanitise)` stores each value unless `has_key` says the new
  build already wrote that key, so an import can never undo a choice the player made in the Godot
  build. `sanitise` can change a value or return `null` to drop it.

Parsing `reg query` output works on any platform, which is how it is tested:

```gdscript
print(UnityPlayerPrefs.parse_registry(FileAccess.get_file_as_string("res://tests/fixtures/reg_query.txt")))
print(UnityPlayerPrefs.value_name_of_key("Screenmanager Resolution Width"))
```

```
{ "settings.music_on": 1, "settings.volume_step": 6, "score.delta": -10, "player.venue": "blue", "player.name": "Zoë" }
Screenmanager Resolution Width_h182942802
```

### AppleBinaryPlist

```gdscript
print(AppleBinaryPlist.parse(bytes))                               # a 112-byte binary plist
print(AppleBinaryPlist.parse("not a plist".to_utf8_buffer()))
```

```
{ "music_on": false, "volume": 0.75, "best": 137, "name": "Zoë" }
<null>
```

`parse(bytes)` returns the top object of a binary plist, or `null` if the bytes are not a
well-formed one. `read_file(path)` and `read_bytes(bytes)` return the top-level dictionary of a
binary or XML plist, or `{}`. A text file, a truncated plist, a garbage trailer and a file with a
reference cycle are all refused without an error from the script. (Godot itself prints a "Unicode
parsing error" line when it is handed bytes that are not text; that is the engine's message, and
the result is still `{}`.)

Exactly what is supported, in a binary plist:

| Plist type | Becomes |
|---|---|
| dictionary | `Dictionary`. An entry whose key is not a string is dropped. |
| array | `Array` |
| ASCII string | `String` |
| UTF-16 string | `String`, surrogate pairs joined |
| integer | `int`. 1, 2 and 4 bytes are unsigned and 8 bytes signed, as the format defines. Of a 16-byte integer the low 8 bytes are kept. |
| real | `float` (4-byte and 8-byte) |
| true, false | `bool` |
| date | `float`: seconds since 2001-01-01 UTC. It is not told apart from a real. |
| data | `PackedByteArray` |
| UID | `int` |
| null | `null` |
| set, or anything else | `null` |

Objects nested more than 64 deep read as `null`. Extended lengths (more than 14 items or
characters) and object references of any size from 1 to 8 bytes are handled.

The XML reader (`parse_xml`) is a deliberately small subset: one top-level `<dict>` of
`<integer>`, `<real>`, `<string>`, `<true/>` and `<false/>`. It is there because a binary plist
converted by hand for debugging comes back as XML. Nested dictionaries, arrays, `<data>` and
`<date>` are skipped.

## Where Unity keeps PlayerPrefs, and what this reads

| Platform | Where | Read here |
|---|---|---|
| iOS | `<app container>/Library/Preferences/<bundle id>.plist`, a binary plist | Yes. Godot's `user://` on iOS is inside `<container>/Documents`, so the container is found by walking up from it. |
| macOS | `~/Library/Preferences/unity.<company>.<product>.plist` | Yes. A sandboxed build's `~/Library/Containers/<bundle id>/Data/Library/Preferences/` is tried second. `read_defaults(domain, keys)` asks the `defaults` tool instead, one key at a time, and returns strings. |
| Windows | Registry, `HKCU\Software\<company>\<product>`, one value per key named `<key>_h<hash>` | Yes, by running `reg query`. Ints (`REG_DWORD`, signed 32-bit) and strings (`REG_BINARY`, UTF-8 with a closing zero). |
| Android | `shared_prefs/<package>.v2.playerprefs.xml` in the app's private data | No. |
| Linux | `~/.config/unity3d/<company>/<product>/prefs` | No. |
| Web | The browser's IndexedDB | No. |
| Windows Store apps | A `playerprefs.dat` file in the app package's `LocalState` folder | No. |

The locations in the last four rows are as Unity's documentation describes them and are listed
so you know where to look. Nothing in this kit reads them, and they were not checked here.

On Windows the engine's own values (names starting `Screenmanager`, `unity` or `Unity`: the window
size, session counters) are left out unless you pass `include_engine_keys = true`. If your own
keys start with one of those, pass it and filter with `pick`.

## The iOS launch fix

**Symptom.** A player updates from the Unity build to the Godot build and the game never gets past
the launch screen. The process is alive, there is no crash log, and no window is ever made. A
fresh install works. So does the same build under a different bundle id. You will not see it
unless you test an update over the old build on a real device.

**Cause.** The Unity build runs a UIKit scene and leaves its scene session in
`Library/Saved Application State` inside the app's container. Godot 4.6 boots as a SwiftUI app
whose scene delegate is chosen only when a new session connects, so the session inherited from the
Unity build is restored with no delegate.

**Fix.** `extras/ios/ios_forget_scene_sessions.cpp` deletes the saved sessions in a constructor
that runs before UIKit reads them. Godot never restores UI state, so nothing is lost.

**Where it goes.** Godot's iOS export writes an Xcode project containing a `dummy.cpp`. Append the
file to it after exporting and before building:

```sh
godot --headless --path . --export-release "iOS" "$OUT/game.xcodeproj"     # or your own export step
cat extras/ios/ios_forget_scene_sessions.cpp >> "$OUT/game/dummy.cpp"
xcodebuild -project "$OUT/game.xcodeproj" ...
```

`dummy.cpp` is in the folder named after the Xcode scheme, beside the `-Info.plist`. Every export
writes the project again, so the append belongs in your build script, for development builds and
store builds alike. It was found and cured replacing a Unity 6000.5 build with a Godot 4.6 one.

## Install

Copy `addons/unity_port/` into your project's `addons/` folder. There is no editor plugin to
enable: each script declares a `class_name`, so `UnityRandom`, `UnityMath`, `UnityPlayerPrefs` and
`AppleBinaryPlist` are available everywhere once the editor has scanned the files. The scripts do
not depend on anything outside the folder. `UnityPlayerPrefs` uses `AppleBinaryPlist`; the other
two stand alone, so you can take only the files you need.

Copy `extras/ios/ios_forget_scene_sessions.cpp` somewhere your build script can reach if you ship
on iOS.

Godot 4.6 is what the tests run on. Older versions of Godot 4 are not tested.

## Running the tests

The tests need only Godot; there is no test framework to install.

```
godot --headless --path . --import
godot --headless --path . --script tests/run.gd
```

The first command registers the `class_name` scripts and is needed once in a fresh checkout. The
second loads every script as a compile check, runs every `tests/test_*.gd`, and exits non-zero if
anything failed. The same two commands run in GitHub Actions on Godot 4.6.2
(`.github/workflows/tests.yml`).

What the tests hold the code to:

- `tests/fixtures/unity_random.txt`: printed by a batch run of `UnityEngine.Random` in Unity
  6000.5. Four seeds (13, 10020, 70062, 1234567); for each, 12 draws of `Range(0, 97)`, 6 of
  `Range(0, 7)`, 4 of `Range(-5, 5)`, 4 of `value`, 4 of `Range(-0.55f, 0.55f)`, then
  `Random.state`.
- `tests/fixtures/csharp_xorshift32.json`: the output of a game's own C# generator (a 32-bit
  xorshift with `float` draws) built with .NET 8, for eleven seeds including negative ones and both
  ends of the int range. Floats are stored as bit patterns and compared exactly.
  `tests/xorshift32_example.gd` is that generator ported with `mul32` and `f32`, and doubles as a
  worked example of porting 32-bit C# arithmetic.
- `tests/fixtures/registry_names.txt`: 23 value names of the engine's own keys, read from the
  registry of a Windows PC on which Unity players had run. `value_name_of_key` reproduces all 23.
- `tests/fixtures/reg_query.txt`: `reg query` output in the shape the tool prints. The engine's
  lines are real; the game's keys are made up for the test.
- The binary plists are built by hand in the tests (`tests/plist_builder.gd`), one object at a
  time, by code written separately from the reader.

## Limits

Be clear about what has and has not been checked against the real thing.

- **Unity version.** The `UnityRandom` values were recorded from Unity 6000.5 and no other
  version. The store-rounding rule for floats was measured on Unity 6000.5 too. If your game
  shipped on another version, record a few values from it and compare before you trust either.
- **Float rounding is not proven here for your game.** The store-rounding rule was established
  against a dump of generated level data from Unity 6000.5 (149 of 149 points matched; rounding
  after every operation matched 142). That dump belongs to a game and is not in this repository,
  so the tests check that family's helpers against their definitions, not against recorded
  values. The per-operation family is held bit for bit against a .NET 8 build of C#, not against
  an IL2CPP device build. Treat both as the right tools and verify your own layouts with them.
- **Sines and cosines.** A platform's 32-bit `cosf` and `sinf` are not always correctly rounded;
  GDScript has only the 64-bit ones, rounded once. Against the recorded generator output, 2 of
  132 cosines and sines differ by one unit in the last place (the test allows up to 4).
- **`round_to_int`** is not defined for NaN or infinity. `float_to_int32` describes .NET 8's cast;
  what `(int)` did with an out-of-range float in your Unity build was not measured.
- **Windows registry.** Only `REG_DWORD` as an int and `REG_BINARY` as a string are read, because
  that is all the games this came from stored. A value written with `PlayerPrefs.SetFloat` has
  never been met by this code and is not decoded: check what `reg query` shows for yours. A key
  name containing four spaces in a row is not parsed. The hash in the value name is verified for
  ASCII keys only, and the Unity version that wrote the 23 recorded names was not noted. Reading
  does not need the hash at all: it is cut off the name.
- **macOS.** The sandboxed-container path has never been seen on disk by this code; it is where
  such a build should keep the file. `read_defaults` returns every value as a string.
- **Property lists.** The reader was written for what a game stores. It reads the types in the
  table above and nothing else, keeps dates as plain numbers, and does not write plists.
- **Reading the real registry and running `defaults`** are only exercised on their own platforms.
  Elsewhere the tests check that they return `{}` and test the parsing from text.
- **The iOS fix** was observed with Unity 6000.5 and Godot 4.6. Whether other versions need it was
  not tested; it is harmless where it is not needed.
- This kit moves settings, seeds and rounding. It does not convert scenes, assets, shaders or C#.

## Licence and trademarks

MIT; see `LICENSE`.

Unity is a trademark of Unity Technologies. Godot is a trademark of the Godot Foundation. Apple,
iOS and macOS are trademarks of Apple Inc., and Windows is a trademark of Microsoft Corporation.
They are used here only to say what this code is compatible with; this project is not affiliated
with or endorsed by any of them, and it is an independent reimplementation that contains no code
from Unity.
