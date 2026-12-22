extends "res://tests/test_case.gd"
## UnityMath: every rule with its edge cases, then the 32-bit helpers held against a dotnet 8 build
## of a C# generator (tests/fixtures/csharp_xorshift32.json, through tests/xorshift32_example.gd).

const Xorshift := preload("res://tests/xorshift32_example.gd")
const FIXTURE := "res://tests/fixtures/csharp_xorshift32.json"

var _buf := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])


func run() -> void:
	_rounding()
	_clamps_and_lerps()
	_integers()
	_f32()
	_store_rounding()
	_per_operation()
	_csharp_generator()
	finished = true


## A float as its 32-bit pattern (rounded to 32 bits first), signed.
func bits32(x: float) -> int:
	_buf.encode_float(0, x)
	return _buf.decode_s32(0)


## A float as its 64-bit pattern.
func bits64(x: float) -> int:
	_buf.encode_double(0, x)
	return _buf.decode_s64(0)


func _rounding() -> void:
	section("RoundToInt rounds a half to the even neighbour")
	eq(UnityMath.round_to_int(2.5), 2, "2.5")
	eq(UnityMath.round_to_int(3.5), 4, "3.5")
	eq(UnityMath.round_to_int(-2.5), -2, "-2.5")
	eq(UnityMath.round_to_int(0.5), 0, "0.5")
	eq(UnityMath.round_to_int(1.5), 2, "1.5")
	eq(UnityMath.round_to_int(-0.5), 0, "-0.5")
	eq(UnityMath.round_to_int(-1.5), -2, "-1.5")
	eq(UnityMath.round_to_int(-3.5), -4, "-3.5")
	eq(UnityMath.round_to_int(2.4999), 2, "just under a half")
	eq(UnityMath.round_to_int(2.5001), 3, "just over a half")
	eq(UnityMath.round_to_int(-2.5001), -3, "just past a negative half")
	eq(UnityMath.round_to_int(7.0), 7, "a whole number")
	eq(UnityMath.round_to_int(-7.0), -7, "a negative whole number")
	eq(UnityMath.round_to_int(0.0), 0, "zero")
	eq(UnityMath.round_to_int(-0.0), 0, "negative zero")
	eq(UnityMath.round_to_int(1000000000.5), 1000000000, "a large half, to even")
	eq(UnityMath.round_to_int(1000000001.5), 1000000002, "a large half, to even, upward")
	check(roundi(2.5) == 3 and roundi(-2.5) == -3, "GDScript's roundi() goes away from zero, which is why this exists")
	var same := true
	for i in range(-40, 41):
		var x := i / 8.0
		if absf(x - floorf(x) - 0.5) > 1e-9:
			same = same and UnityMath.round_to_int(x) == roundi(x)
	check(same, "away from a half it agrees with roundi()")
	eq(UnityMath.floor_to_int(2.9), 2, "FloorToInt 2.9")
	eq(UnityMath.floor_to_int(-0.5), -1, "FloorToInt -0.5")
	eq(UnityMath.floor_to_int(-3.0), -3, "FloorToInt -3")


func _clamps_and_lerps() -> void:
	section("Clamp, Lerp, InverseLerp, Repeat, SmoothStep, MoveTowards")
	eq(UnityMath.clamp01(-0.25), 0.0, "Clamp01 below")
	eq(UnityMath.clamp01(1.5), 1.0, "Clamp01 above")
	eq(UnityMath.clamp01(0.3), 0.3, "Clamp01 inside")
	check(is_nan(UnityMath.clamp01(NAN)), "Clamp01 passes NaN through")
	eq(bits64(UnityMath.clamp01(-0.0)), bits64(-0.0), "Clamp01 keeps a negative zero")
	eq(UnityMath.clamp01(INF), 1.0, "Clamp01 of +infinity")
	eq(UnityMath.clamp01(-INF), 0.0, "Clamp01 of -infinity")
	eq(UnityMath.clamp(5.0, 0.0, 3.0), 3.0, "Clamp above")
	eq(UnityMath.clamp(-5.0, -2.0, 3.0), -2.0, "Clamp below")
	eq(UnityMath.clamp(1.0, 0.0, 3.0), 1.0, "Clamp inside")
	check(is_nan(UnityMath.clamp(NAN, 0.0, 3.0)), "Clamp passes NaN through")

	eq(UnityMath.lerp(10.0, 20.0, 0.25), 12.5, "Lerp inside")
	eq(UnityMath.lerp(10.0, 20.0, 1.5), 20.0, "Lerp clamps t above 1")
	eq(UnityMath.lerp(10.0, 20.0, -1.0), 10.0, "Lerp clamps t below 0")
	eq(lerpf(10.0, 20.0, 1.5), 25.0, "GDScript's lerpf() does not clamp")
	eq(UnityMath.lerp_unclamped(10.0, 20.0, 1.5), 25.0, "LerpUnclamped above 1")
	eq(UnityMath.lerp_unclamped(10.0, 20.0, -1.0), 0.0, "LerpUnclamped below 0")
	check(is_nan(UnityMath.lerp(0.0, 1.0, NAN)), "Lerp with a NaN t is NaN")
	eq(UnityMath.lerp_vector2(Vector2(0, 0), Vector2(4, 8), 0.5), Vector2(2, 4), "Vector2.Lerp inside")
	eq(UnityMath.lerp_vector2(Vector2(0, 0), Vector2(4, 8), 3.0), Vector2(4, 8), "Vector2.Lerp clamps")
	eq(UnityMath.lerp_vector2(Vector2(1, 1), Vector2(4, 8), -3.0), Vector2(1, 1), "Vector2.Lerp clamps below")
	eq(UnityMath.lerp_color(Color(0, 0, 0, 0), Color(1, 0.5, 0.25, 1), 0.5), Color(0.5, 0.25, 0.125, 0.5), "Color.Lerp inside")
	eq(UnityMath.lerp_color(Color(0, 0, 0, 0), Color(1, 0.5, 0.25, 1), 9.0), Color(1, 0.5, 0.25, 1), "Color.Lerp clamps")

	eq(UnityMath.inverse_lerp(0.0, 10.0, 2.5), 0.25, "InverseLerp inside")
	eq(UnityMath.inverse_lerp(0.0, 10.0, 15.0), 1.0, "InverseLerp clamps above")
	eq(UnityMath.inverse_lerp(0.0, 10.0, -5.0), 0.0, "InverseLerp clamps below")
	eq(UnityMath.inverse_lerp(10.0, 0.0, 2.5), 0.75, "InverseLerp with a > b")
	eq(UnityMath.inverse_lerp(5.0, 5.0, 7.0), 0.0, "InverseLerp of an empty range is 0, not a division by zero")
	eq(inverse_lerp(0.0, 10.0, 15.0), 1.5, "GDScript's inverse_lerp() does not clamp")

	eq(UnityMath.repeat(-0.25, 1.0), 0.75, "Repeat of a negative is positive")
	eq(UnityMath.repeat(2.5, 1.0), 0.5, "Repeat wraps")
	eq(UnityMath.repeat(3.0, 3.0), 0.0, "Repeat of the length is 0")
	eq(UnityMath.repeat(-3.0, 3.0), 0.0, "Repeat of minus the length is 0")
	eq(UnityMath.repeat(370.0, 360.0), 10.0, "Repeat of an angle")
	eq(UnityMath.repeat(-10.0, 360.0), 350.0, "Repeat of a negative angle")
	eq(fmod(-0.25, 1.0), -0.25, "GDScript's fmod() keeps the sign")

	eq(UnityMath.smooth_step(0.0, 10.0, 0.5), 5.0, "SmoothStep halfway")
	eq(UnityMath.smooth_step(0.0, 10.0, 0.0), 0.0, "SmoothStep at 0")
	eq(UnityMath.smooth_step(0.0, 10.0, 1.0), 10.0, "SmoothStep at 1")
	eq(UnityMath.smooth_step(0.0, 10.0, 2.0), 10.0, "SmoothStep clamps above")
	eq(UnityMath.smooth_step(0.0, 10.0, -1.0), 0.0, "SmoothStep clamps below")
	eq(UnityMath.smooth_step(10.0, 0.0, 0.25), 8.4375, "SmoothStep with from > to")
	eq(UnityMath.smooth_step(0.0, 16.0, 0.25), 2.5, "SmoothStep is the Hermite curve (3t^2 - 2t^3)")

	eq(UnityMath.move_towards(0.0, 10.0, 3.0), 3.0, "MoveTowards steps up")
	eq(UnityMath.move_towards(0.0, -10.0, 3.0), -3.0, "MoveTowards steps down")
	eq(UnityMath.move_towards(0.0, 10.0, 30.0), 10.0, "MoveTowards never overshoots")
	eq(UnityMath.move_towards(4.0, 4.0, 1.0), 4.0, "MoveTowards at the target")


func _integers() -> void:
	section("C# 32-bit integers")
	eq(UnityMath.wrap32(2147483647 + 1), -2147483648, "int.MaxValue + 1 wraps to int.MinValue")
	eq(UnityMath.wrap32(-2147483648 - 1), 2147483647, "int.MinValue - 1 wraps to int.MaxValue")
	eq(UnityMath.wrap32(2147483647 * 2), -2, "int.MaxValue * 2")
	eq(UnityMath.wrap32(0xFFFFFFFF), -1, "0xFFFFFFFF as an int is -1")
	eq(UnityMath.wrap32(0x100000000), 0, "2^32 wraps to 0")
	eq(UnityMath.wrap32(5), 5, "a small int is itself")
	eq(UnityMath.wrap32(-5), -5, "a small negative int is itself")
	eq(UnityMath.wrap32(46341 * 46341), -2147479015, "46341 squared overflows an int")
	eq(UnityMath.mul32(0xFFFFFFFF, 0xFFFFFFFF), 1, "uint.MaxValue squared")
	eq(UnityMath.mul32(65536, 65536), 0, "2^16 * 2^16 wraps to 0")
	eq(UnityMath.mul32(123456789, 2654435761), 2146089093, "a hash-style multiply")
	eq(UnityMath.mul32(0xDEADBEEF, 0x9E3779B9), 2452025783, "two large values (the 64-bit product would overflow GDScript's int)")
	eq(UnityMath.mul32(-5 & 0xFFFFFFFF, 3), (-15) & 0xFFFFFFFF, "a negative int as its (uint) cast")
	eq(UnityMath.mul32(0, 12345), 0, "times zero")
	var r := UnityRandom.new(5)
	var same := true
	for i in 500:
		var a := r.next_uint() >> 1          # below 2^31, so a * b fits in 64 bits
		var b := r.next_uint()
		same = same and UnityMath.mul32(a, b) == (a * b) & 0xFFFFFFFF
	check(same, "mul32 equals the plain product wherever that fits in 64 bits (500 pairs)")

	eq(UnityMath.trunc_to_int(2.9), 2, "(int)2.9f")
	eq(UnityMath.trunc_to_int(-2.9), -2, "(int)-2.9f truncates toward zero")
	eq(UnityMath.float_to_int32(2.9), 2, "saturating cast, in range")
	eq(UnityMath.float_to_int32(-2.9), -2, "saturating cast, negative")
	eq(UnityMath.float_to_int32(NAN), 0, "NaN casts to 0")
	eq(UnityMath.float_to_int32(INF), 2147483647, "+infinity casts to int.MaxValue")
	eq(UnityMath.float_to_int32(-INF), -2147483648, "-infinity casts to int.MinValue")
	eq(UnityMath.float_to_int32(3.0e9), 2147483647, "too large saturates")
	eq(UnityMath.float_to_int32(-3.0e9), -2147483648, "too small saturates")
	eq(UnityMath.float_to_int32(-0.0), 0, "negative zero casts to 0")


func _f32() -> void:
	section("f32 rounds to a 32-bit float")
	check(UnityMath.is_single_precision_build(), "this build's Vector2 is 32-bit (f32 relies on it)")
	check(UnityMath.f32(0.1) != 0.1, "0.1f is not the double 0.1")
	eq(bits32(UnityMath.f32(0.1)), 0x3DCCCCCD, "0.1f is 0x3DCCCCCD")
	eq(UnityMath.f32(0.5), 0.5, "a value 32 bits hold exactly is unchanged")
	eq(UnityMath.f32(16777217.0), 16777216.0, "2^24 + 1 rounds to 2^24 (a tie, to even)")
	eq(UnityMath.f32(16777219.0), 16777220.0, "2^24 + 3 rounds to 2^24 + 4 (a tie, to even)")
	eq(bits64(UnityMath.f32(-0.0)), bits64(-0.0), "negative zero keeps its sign")
	eq(bits64(UnityMath.f32(0.0)), bits64(0.0), "zero stays positive")
	check(is_nan(UnityMath.f32(NAN)), "NaN stays NaN")
	eq(UnityMath.f32(INF), INF, "+infinity")
	eq(UnityMath.f32(-INF), -INF, "-infinity")
	eq(UnityMath.f32(1.0e39), INF, "past the 32-bit range is infinity")
	eq(UnityMath.f32(1.0e-46), 0.0, "below the smallest subnormal is zero")
	check(UnityMath.f32(1.0e-40) > 0.0 and UnityMath.f32(1.0e-40) < 1.2e-38, "a subnormal survives")
	var x := UnityMath.f32(1.0 / 3.0)
	eq(UnityMath.f32(x), x, "rounding twice changes nothing")
	var r := UnityRandom.new(2024)
	var same := true
	for i in 4000:
		# Doubles of every size: a random mantissa scaled across the 32-bit range and past it.
		var v := (r.value() - 0.5) * pow(10.0, r.range_int(-50, 45)) + r.value() * 1e-9
		same = same and bits64(UnityMath.f32(v)) == bits64(UnityMath.f32_via_array(v))
	for v: float in [0.0, -0.0, INF, -INF, 1.0e-45, -1.0e-45, 3.4028235e38, 3.4028236e38, 1.1754942e-38]:
		same = same and bits64(UnityMath.f32(v)) == bits64(UnityMath.f32_via_array(v))
	check(same, "f32 and f32_via_array agree bit for bit (4009 values: every magnitude, zeros, infinities, subnormals)")
	check(is_nan(UnityMath.f32_via_array(NAN)), "f32_via_array keeps NaN")


func _store_rounding() -> void:
	section("store rounding (Mono): one rounding per stored result")
	eq(UnityMath.v32(0.1, 0.2), Vector2(0.1, 0.2), "v32 is a Vector2 of the two floats")
	eq(UnityMath.vec32(Vector2(0.1, 0.2)), Vector2(0.1, 0.2), "vec32 changes nothing in a 32-bit Vector2")
	var a := UnityMath.v32(0.1, 0.7)
	var b := UnityMath.v32(0.3, 0.2)
	eq(UnityMath.v_add(a, b), UnityMath.v32(a.x + b.x, a.y + b.y), "v_add stores each component")
	eq(UnityMath.v_sub(a, b), UnityMath.v32(a.x - b.x, a.y - b.y), "v_sub stores each component")
	eq(UnityMath.v_mul(a, 3.0), UnityMath.v32(a.x * 3.0, a.y * 3.0), "v_mul stores each component")
	eq(UnityMath.v_sqr(Vector2(3, 4)), 25.0, "sqrMagnitude of (3, 4)")
	eq(UnityMath.v_mag(Vector2(3, 4)), 5.0, "magnitude of (3, 4)")
	eq(bits32(UnityMath.v_sqr(a)), bits32(a.x * a.x + a.y * a.y), "sqrMagnitude is the double sum, rounded once")
	eq(UnityMath.v_norm(Vector2(3, 4)), UnityMath.v32(0.6, 0.8), "normalized (3, 4)")
	eq(UnityMath.v_norm(Vector2.ZERO), Vector2.ZERO, "normalized zero is zero, not NaN")
	eq(UnityMath.v_norm(Vector2(1e-6, 0)), Vector2.ZERO, "normalized of a vector shorter than 1e-5 is zero")
	eq(UnityMath.v_norm(Vector2(1e-4, 0)), Vector2(1, 0), "normalized of a vector longer than 1e-5 is a unit vector")
	eq(UnityMath.sq_dist32(Vector2(1, 1), Vector2(4, 5)), 25.0, "the squared distance")
	eq(bits32(UnityMath.fsqrt(2.0)), 0x3FB504F3, "Mathf.Sqrt(2f)")
	eq(UnityMath.fsqrt(9.0), 3.0, "Mathf.Sqrt(9f)")
	eq(UnityMath.fsin(0.0), 0.0, "Mathf.Sin(0f)")
	eq(UnityMath.fcos(0.0), 1.0, "Mathf.Cos(0f)")
	eq(bits32(UnityMath.fatan2(1.0, 1.0)), 0x3F490FDB, "Mathf.Atan2(1f, 1f) is pi / 4 as a float")
	eq(bits32(UnityMath.fasin(1.0)), 0x3FC90FDB, "Mathf.Asin(1f) is pi / 2 as a float")
	eq(UnityMath.fpow(2.0, 10.0), 1024.0, "Mathf.Pow(2f, 10f)")
	eq(UnityMath.fsin(0.1), UnityMath.f32(sin(UnityMath.f32(0.1))), "Mathf.Sin rounds its argument, then its result")
	check(UnityMath.fsin(0.1) != sin(0.1), "so it is not the double sine")
	eq(UnityMath.frepeat(-0.25, 1.0), 0.75, "Repeat, stores rounded")
	eq(UnityMath.frepeat(2.5, 1.0), 0.5, "Repeat wraps, stores rounded")
	eq(UnityMath.finverse_lerp(5.0, 5.0, 7.0), 0.0, "InverseLerp of an empty range, stores rounded")
	eq(UnityMath.finverse_lerp(0.0, 10.0, 2.5), 0.25, "InverseLerp, stores rounded")
	eq(UnityMath.finverse_lerp(0.0, 10.0, 25.0), 1.0, "InverseLerp clamps, stores rounded")
	eq(UnityMath.flerp(0.0, 10.0, 2.0), 10.0, "Lerp clamps, stores rounded")
	var l := UnityMath.flerp(0.1, 0.7, 0.3)
	eq(UnityMath.f32(l), l, "Lerp's result is a 32-bit float")
	check(l != lerpf(0.1, 0.7, 0.3), "and not the double lerp")


func _per_operation() -> void:
	section("per-operation rounding (IL2CPP, RyuJIT): every step rounded")
	eq(UnityMath.dist32(Vector2(0, 0), Vector2(3, 4)), 5.0, "the distance (0,0) to (3,4)")
	eq(UnityMath.dist32(Vector2(2, 2), Vector2(2, 2)), 0.0, "the distance to itself")
	eq(UnityMath.cross32(Vector2(1, 0), Vector2(0, 1)), 1.0, "cross of x and y")
	eq(UnityMath.cross32(Vector2(0, 1), Vector2(1, 0)), -1.0, "cross of y and x")
	eq(UnityMath.cross32(Vector2(2, 4), Vector2(1, 2)), 0.0, "cross of parallel vectors")
	eq(UnityMath.closest32(Vector2(1, 1), Vector2(0, 0), Vector2(2, 0)), Vector2(1, 0), "the closest point, mid-segment")
	eq(UnityMath.closest32(Vector2(5, 1), Vector2(0, 0), Vector2(2, 0)), Vector2(2, 0), "the closest point clamps to the far end")
	eq(UnityMath.closest32(Vector2(-5, 1), Vector2(0, 0), Vector2(2, 0)), Vector2(0, 0), "the closest point clamps to the near end")
	eq(UnityMath.closest32(Vector2(5, 5), Vector2(1, 1), Vector2(1, 1)), Vector2(1, 1), "a segment of no length gives its start")
	eq(UnityMath.norm(Vector2(3, 4)), Vector2(3, 4) / 5.0, "norm (3, 4)")
	eq(UnityMath.norm(Vector2.ZERO), Vector2.ZERO, "norm of zero is zero")
	eq(UnityMath.norm(Vector2(1e-6, 0)), Vector2.ZERO, "norm of a vector shorter than 1e-5 is zero")
	check(Vector2(1e-6, 0).normalized() != Vector2.ZERO, "where Godot's normalized() keeps it")
	# The two families are different arithmetic: over many pairs some squared distances differ in
	# the last bit, and none by more.
	var r := UnityRandom.new(77)
	var differ := 0
	var far := 0
	for i in 5000:
		var p := UnityMath.v32(r.range_float(-9.0, 9.0), r.range_float(-9.0, 9.0))
		var q := UnityMath.v32(r.range_float(-9.0, 9.0), r.range_float(-9.0, 9.0))
		var once := bits32(UnityMath.sq_dist32(p, q))
		var dx := UnityMath.f32(p.x - q.x)
		var dy := UnityMath.f32(p.y - q.y)
		var each := bits32(UnityMath.f32(UnityMath.f32(dx * dx) + UnityMath.f32(dy * dy)))
		if once != each:
			differ += 1
			if absi(once - each) > 1:
				far += 1
	check(differ > 0, "store rounding and per-operation rounding disagree on some inputs (%d of 5000 squared distances)" % differ)
	eq(far, 0, "and never by more than one unit in the last place")


## The per-operation helpers, mul32 and the uint masking, against a real C# run.
func _csharp_generator() -> void:
	section("a C# xorshift32 with float draws matches its dotnet 8 output")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	if not check(parsed is Dictionary and (parsed as Dictionary).has("rng"), "the fixture reads"):
		return
	var seeds: Array = parsed["rng"]
	eq(seeds.size(), 11, "eleven seeds")
	var ulp := 0
	var directions := 0
	for e: Dictionary in seeds:
		var seed := int(e["seed"])
		var a := Xorshift.new(seed)
		var raw: Array[int] = []
		var want_raw: Array[int] = []
		for w: Variant in e["raw"]:
			raw.append(a.next_u())
			want_raw.append(int(w))
		eq(raw, want_raw, "seed %d: the raw uints" % seed)
		var b := Xorshift.new(seed)
		var vals: Array[int] = []
		var want_vals: Array[int] = []
		for w: Variant in e["value"]:
			vals.append(bits32(b.value()))
			want_vals.append(int(w))
		eq(vals, want_vals, "seed %d: Value, as float bits" % seed)
		var c := Xorshift.new(seed)
		var m: Array = e["mixed"]
		var k := 0
		var bad := 0
		for i in 6:
			var got := [bits32(c.range_f(0.2, 3.0)), c.range_i(0, 5), bits32(c.range_f(-1.5, 1.5))]
			var dir := c.direction()
			got.append_array([bits32(dir.x), bits32(dir.y), c.range_i(2, 13)])
			for j in got.size():
				var w := int(m[k])
				if j == 3 or j == 4:
					directions += 1
					if got[j] != w and absi(got[j] - w) <= 1:
						ulp += 1
					elif got[j] != w:
						bad += 1
				elif got[j] != w:
					bad += 1
				k += 1
		eq(bad, 0, "seed %d: float ranges and int ranges exactly, in a mixed order" % seed)
	# The direction is MathF.Cos / Sin of an angle. The angle is exact; the platform's 32-bit
	# cosine is not always correctly rounded, and GDScript has only the 64-bit one, rounded once.
	check(ulp <= 4, "cosines and sines within one unit in the last place (%d of %d differ by one)" % [ulp, directions])
