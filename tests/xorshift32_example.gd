extends RefCounted
## A worked example, not part of the add-on: a game's own C# generator (a uint xorshift32 with
## 32-bit float draws) ported with UnityMath's helpers, and held bit for bit against what a
## dotnet 8 build of the C# printed (tests/fixtures/csharp_xorshift32.json).
##
## It is here because it exercises mul32, the uint masking and per-operation f32() rounding
## against real recorded output. The C# it reproduces:
##
##     uint s;
##     Rng(int seed) { s = (uint)seed * 2654435761u + 0x9E3779B9u; if (s == 0) s = 1; Next(); Next(); }
##     uint Next() { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return s; }
##     float Value => (Next() & 0xFFFFFF) / 16777216f;
##     float Range(float lo, float hi) => lo + (hi - lo) * Value;
##     int Range(int lo, int hiExclusive) => lo + (int)(Value * (hiExclusive - lo));
##     V2 Direction() { float a = Value * MathF.PI * 2f; return new V2(MathF.Cos(a), MathF.Sin(a)); }

const MASK := 0xFFFFFFFF
## MathF.PI * 2f, as the 32-bit constant the C# folds it to.
static var TWO_PI_F := UnityMath.f32(UnityMath.f32(PI) * 2.0)

var _s := 0


func _init(seed: int = 1) -> void:
	# A negative seed is its two's complement, as C#'s (uint) cast makes it.
	_s = (UnityMath.mul32(seed & MASK, 2654435761) + 0x9E3779B9) & MASK
	if _s == 0:
		_s = 1
	next_u()
	next_u()


func next_u() -> int:
	_s ^= (_s << 13) & MASK
	_s ^= _s >> 17
	_s ^= (_s << 5) & MASK
	return _s


## 0..1, exclusive of 1: 24 bits over 2^24, exact in 32 bits and in 64.
func value() -> float:
	return float(next_u() & 0xFFFFFF) / 16777216.0


func range_f(lo: float, hi: float) -> float:
	var l := UnityMath.f32(lo)
	var h := UnityMath.f32(hi)
	return UnityMath.f32(l + UnityMath.f32(UnityMath.f32(h - l) * value()))


func range_i(lo: int, hi_exclusive: int) -> int:
	return lo + int(UnityMath.f32(value() * float(hi_exclusive - lo)))


func direction() -> Vector2:
	var a := UnityMath.f32(value() * TWO_PI_F)
	return Vector2(cos(a), sin(a))
