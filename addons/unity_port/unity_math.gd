class_name UnityMath
extends RefCounted
## The number rules a game written for Unity was measured under, where they differ from
## GDScript's built-ins. An independent reimplementation for compatibility; everything is static.
##
## 1. MATHF RULES
##      round_to_int      a half goes to the EVEN neighbour; roundi() sends it away from zero
##      lerp, inverse_lerp, lerp_vector2, lerp_color     CLAMP t; lerp() and inverse_lerp() do not
##      repeat            a floored modulo, never negative
##      smooth_step       Hermite on a clamped t, and it works with from > to
##      move_towards, clamp, clamp01
##
## 2. C# INTEGERS. GDScript ints are signed 64-bit; C#'s int and uint are 32-bit and wrap.
##      wrap32, mul32, float_to_int32, trunc_to_int
##
## 3. 32-BIT FLOATS. GDScript floats are 64-bit; C#'s float is 32-bit. It matters wherever two
##    results are COMPARED and a tie decides something (which of two equidistant points wins),
##    because a tie in 32 bits is usually not a tie in 64. f32() rounds a value to the nearest
##    32-bit float. WHERE to round depends on what ran the C#, and there are two families here
##    because two different runtimes were measured:
##
##    STORE ROUNDING (Mono, the editor's and a Mono player's runtime). Measured against a dump from
##    Unity 6000.5: a float expression is evaluated in DOUBLE precision and rounded to 32 bits only
##    when it is STORED: into a local, a field, a vector component, a float parameter or a Mathf
##    result. Every float literal is itself a 32-bit constant. Rounding after every operation
##    instead matched 142 of 149 points of a generated grid; rounding at stores matched all 149.
##    So wrap each store and each literal in f32() and leave the arithmetic between them in double:
##
##        C#   float u = c * colStep + stagger;
##        GD   var u := UnityMath.f32(c * col_step + stagger)
##
##    The helpers for this family: v32, vec32, v_add, v_sub, v_mul, v_sqr, v_mag, v_norm,
##    sq_dist32, fsin, fcos, fatan2, fsqrt, fasin, fpow, frepeat, finverse_lerp, flerp.
##
##    PER-OPERATION ROUNDING (IL2CPP device builds, and the dotnet RyuJIT). Both do 32-bit float
##    arithmetic, rounding after every operation. One operation on 32-bit operands computed in
##    double and rounded once gives the 32-bit result exactly, so wrap each STEP in f32():
##
##        C#   float t = lo + (hi - lo) * v;
##        GD   var t := UnityMath.f32(lo + UnityMath.f32(UnityMath.f32(hi - lo) * v))
##
##    and write every float literal that matters as f32(0.2), since 0.2f is not the double 0.2.
##    The helpers for this family: dist32, closest32, cross32, norm. The rule itself (f32 around
##    each step, with mul32 and the uint masks) is held bit for bit against a dotnet 8 build of a
##    C# generator (tests/fixtures/csharp_xorshift32.json); the three helpers are checked against
##    their definitions.
##
##    Godot's Vector2 is 32-bit too (in a standard build), and its + - * / are the same
##    component-wise 32-bit arithmetic as a C# struct of two floats, so a position kept in a
##    Vector2 is already rounded where the C# rounded it. Its length() and distance_to() can
##    differ in the last bit, because the engine is built with fused multiply-adds allowed: use
##    dist32 where a distance decides something.

const MASK32 := 0xFFFFFFFF


# ── 32-bit floats ───────────────────────────────────────────────────────────────────────────

## A value rounded to the nearest 32-bit float, as C# stores a float.
##
## A Vector2's components are 32-bit floats, so building one rounds `x` exactly as a float store
## does. This has no shared state, so it is safe on any thread. It needs a standard build of
## Godot: in a double-precision build (precision=double) a Vector2 does not round, and
## f32_via_array() is the one to use. is_single_precision_build() says which this is.
static func f32(x: float) -> float:
	return Vector2(x, 0.0).x


## The same rounding through a PackedFloat32Array, which is 32-bit in every build. Slower: it
## makes an array per call (a shared static array would be faster, and a race between threads).
static func f32_via_array(x: float) -> float:
	var a := PackedFloat32Array([x])
	return a[0]


## True when Vector2 holds 32-bit floats, which f32() relies on.
static func is_single_precision_build() -> bool:
	return Vector2(0.1, 0.0).x != 0.1


# ── Mathf rules ─────────────────────────────────────────────────────────────────────────────

## Mathf.RoundToInt (and C#'s Math.Round): a half rounds to the EVEN neighbour.
## 2.5 is 2, 3.5 is 4, -2.5 is -2. Not defined for NaN or infinity.
static func round_to_int(x: float) -> int:
	var f := floorf(x)
	var d := x - f
	if d > 0.5:
		return int(f) + 1
	if d < 0.5:
		return int(f)
	return int(f) if int(f) % 2 == 0 else int(f) + 1


## Mathf.FloorToInt.
static func floor_to_int(x: float) -> int:
	return int(floorf(x))


## Mathf.Clamp, written as comparisons: NaN passes through, and so does a negative zero.
static func clamp(v: float, lo: float, hi: float) -> float:
	return lo if v < lo else (hi if v > hi else v)


## Mathf.Clamp01.
static func clamp01(v: float) -> float:
	return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


## Mathf.Lerp: t is CLAMPED to 0..1.
static func lerp(a: float, b: float, t: float) -> float:
	return a + (b - a) * clamp01(t)


## Mathf.LerpUnclamped, and what a C# `a + (b - a) * t` of your own does.
static func lerp_unclamped(a: float, b: float, t: float) -> float:
	return a + (b - a) * t


## Vector2.Lerp: t is clamped.
static func lerp_vector2(a: Vector2, b: Vector2, t: float) -> Vector2:
	return a + (b - a) * clamp01(t)


## Color.Lerp: t is clamped, each channel on its own.
static func lerp_color(a: Color, b: Color, t: float) -> Color:
	var k := clamp01(t)
	return Color(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, a.a + (b.a - a.a) * k)


## Mathf.InverseLerp: clamped to 0..1, and 0 when a equals b.
static func inverse_lerp(a: float, b: float, v: float) -> float:
	if a == b:
		return 0.0
	return clamp01((v - a) / (b - a))


## Mathf.Repeat: a floored modulo, 0..length, never negative.
static func repeat(t: float, length: float) -> float:
	return clampf(t - floorf(t / length) * length, 0.0, length)


## Mathf.SmoothStep(from, to, t): the Hermite curve between two VALUES, t clamped. (GDScript's
## smoothstep(from, to, x) is the other thing: where x lies between two edges.)
static func smooth_step(from: float, to: float, t: float) -> float:
	var k := clamp01(t)
	k = -2.0 * k * k * k + 3.0 * k * k
	return to * k + from * (1.0 - k)


## Mathf.MoveTowards.
static func move_towards(current: float, target: float, max_delta: float) -> float:
	if absf(target - current) <= max_delta:
		return target
	return current + signf(target - current) * max_delta


# ── C# integers ─────────────────────────────────────────────────────────────────────────────

## An int wrapped to the signed 32-bit range, as C#'s unchecked int arithmetic leaves it:
## wrap32(2147483647 + 1) is -2147483648.
static func wrap32(x: int) -> int:
	x &= MASK32
	return x - 0x100000000 if x >= 0x80000000 else x


## a * b modulo 2^32, for unsigned 32-bit values (C#'s uint * uint). GDScript ints are signed
## 64-bit, and the full product of two 32-bit values can overflow them, so it is done in halves.
## Pass a negative int as its two's complement: mul32(x & 0xFFFFFFFF, ...) is C#'s (uint)x.
static func mul32(a: int, b: int) -> int:
	a &= MASK32
	b &= MASK32
	var lo := (a * (b & 0xFFFF)) & MASK32
	var hi := ((a * (b >> 16)) & 0xFFFF) << 16
	return (lo + hi) & MASK32


## C#'s (int) cast of a float in range: truncation toward zero.
static func trunc_to_int(x: float) -> int:
	return int(x)


## C#'s (int) cast of a float as dotnet 8 does it: toward zero, SATURATING at the int range
## (so +infinity is int.MaxValue), and NaN is 0.
static func float_to_int32(x: float) -> int:
	if is_nan(x):
		return 0
	if x >= 2147483647.0:
		return 2147483647
	if x <= -2147483648.0:
		return -2147483648
	return int(x)


# ── Store rounding (Mono): each stored result is rounded once ───────────────────────────────

## new Vector2(x, y): each component is stored.
static func v32(x: float, y: float) -> Vector2:
	return Vector2(f32(x), f32(y))


static func vec32(v: Vector2) -> Vector2:
	return Vector2(f32(v.x), f32(v.y))


## Vector2's operators: each component of the result is stored.
static func v_sub(a: Vector2, b: Vector2) -> Vector2:
	return v32(a.x - b.x, a.y - b.y)


static func v_add(a: Vector2, b: Vector2) -> Vector2:
	return v32(a.x + b.x, a.y + b.y)


static func v_mul(a: Vector2, d: float) -> Vector2:
	return v32(a.x * d, a.y * d)


## Vector2.sqrMagnitude.
static func v_sqr(a: Vector2) -> float:
	return f32(a.x * a.x + a.y * a.y)


## Vector2.magnitude.
static func v_mag(a: Vector2) -> float:
	return f32(sqrt(a.x * a.x + a.y * a.y))


## Vector2.normalized: zero for a vector no longer than 1e-5.
static func v_norm(a: Vector2) -> Vector2:
	var m := v_mag(a)
	return v32(a.x / m, a.y / m) if m > f32(1e-05) else Vector2.ZERO


## (a - b).sqrMagnitude.
static func sq_dist32(a: Vector2, b: Vector2) -> float:
	return v_sqr(v_sub(a, b))


## Mathf.Sin / Cos / Atan2 / Sqrt / Asin / Pow: the argument is stored as a float, the result too.
static func fsin(x: float) -> float:
	return f32(sin(f32(x)))


static func fcos(x: float) -> float:
	return f32(cos(f32(x)))


static func fatan2(y: float, x: float) -> float:
	return f32(atan2(f32(y), f32(x)))


static func fsqrt(x: float) -> float:
	return f32(sqrt(f32(x)))


static func fasin(x: float) -> float:
	return f32(asin(f32(x)))


static func fpow(x: float, y: float) -> float:
	return f32(pow(f32(x), f32(y)))


## Mathf.Repeat / InverseLerp / Lerp with every store rounded.
static func frepeat(t: float, length: float) -> float:
	var tt := f32(t)
	var ll := f32(length)
	return clampf(f32(tt - f32(floorf(f32(tt / ll))) * ll), 0.0, ll)


static func finverse_lerp(a: float, b: float, value: float) -> float:
	if f32(a) == f32(b):
		return 0.0
	return clamp01(f32((f32(value) - f32(a)) / (f32(b) - f32(a))))


static func flerp(a: float, b: float, t: float) -> float:
	return f32(f32(a) + (f32(b) - f32(a)) * clamp01(f32(t)))


# ── Per-operation rounding (IL2CPP, RyuJIT): every step is rounded ──────────────────────────

## The distance between two points exactly as 32-bit C# computes
## MathF.Sqrt(dx * dx + dy * dy), each step rounded.
static func dist32(a: Vector2, b: Vector2) -> float:
	var dx := f32(a.x - b.x)
	var dy := f32(a.y - b.y)
	return f32(sqrt(f32(f32(dx * dx) + f32(dy * dy))))


## a.x * b.y - a.y * b.x, each step rounded.
static func cross32(a: Vector2, b: Vector2) -> float:
	return f32(f32(a.x * b.y) - f32(a.y * b.x))


## The closest point to `p` on the segment ab, each step rounded (the squared length, the dot,
## the clamp, the lerp). A segment shorter than 1e-4 (a squared length under 1e-8) gives `a`.
static func closest32(p: Vector2, a: Vector2, b: Vector2) -> Vector2:
	var abx := f32(b.x - a.x)
	var aby := f32(b.y - a.y)
	var len2 := f32(f32(abx * abx) + f32(aby * aby))
	if len2 < 1e-8:
		return a
	var t := clamp01(f32(f32(f32(f32(p.x - a.x) * abx) + f32(f32(p.y - a.y) * aby)) / len2))
	return Vector2(f32(a.x + f32(abx * t)), f32(a.y + f32(aby * t)))


## A vector normalised as a C# struct of two floats does it with Godot's own 32-bit Vector2
## arithmetic: zero for a vector shorter than 1e-5, never NaN. (Godot's normalized() keeps any
## non-zero vector.)
static func norm(v: Vector2) -> Vector2:
	var l := v.length()
	return v / l if l > 1e-5 else Vector2.ZERO
