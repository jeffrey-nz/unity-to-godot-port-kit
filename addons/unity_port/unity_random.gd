class_name UnityRandom
extends RefCounted
## The sequence UnityEngine.Random produces, bit for bit: xorshift128, seeded the way
## Random.InitState seeds it.
##
## Why not Godot's own generator: a level dealt from a fixed seed is a fixed level only while the
## generator stays the same. Another generator deals different levels from the same seeds, and a
## player who learnt a layout meets a new one after the update.
##
## An independent reimplementation, checked against values recorded from the engine (Unity 6000.5):
## four seeds, Range(int, int), Range(float, float), value and the raw state. The recorded values
## are tests/fixtures/unity_random.txt.
##
##   InitState(seed): s0 = seed; s(n+1) = s(n) * 1812433253 + 1   (32-bit)
##   next():          t = s0 ^ (s0 << 11); shift the state down; s3 = s3 ^ (s3 >> 19) ^ t ^ (t >> 8)
##   Range(a, b):     a + next() % (b - a)             (int, b exclusive)
##   value:           (next() & 0x7FFFFF) / 8388607    (0..1 inclusive)
##   Range(a, b):     b + (a - b) * value              (float: it counts DOWN from max)
##
## Each instance holds its own state. Unity's generator is one global: to port code that shares
## it, share one instance and keep the calls in the same order.

const MASK := 0xFFFFFFFF

var _s0 := 0
var _s1 := 0
var _s2 := 0
var _s3 := 0


func _init(seed: int = 0) -> void:
	init_state(seed)


## Random.InitState(seed). A negative seed is its 32-bit two's complement.
func init_state(seed: int) -> void:
	_s0 = seed & MASK
	_s1 = (_s0 * 1812433253 + 1) & MASK
	_s2 = (_s1 * 1812433253 + 1) & MASK
	_s3 = (_s2 * 1812433253 + 1) & MASK


## The next raw 32-bit value (0 .. 4294967295). Every other draw is made from one of these.
func next_uint() -> int:
	var t := (_s0 ^ ((_s0 << 11) & MASK)) & MASK
	_s0 = _s1
	_s1 = _s2
	_s2 = _s3
	_s3 = (_s3 ^ (_s3 >> 19) ^ t ^ (t >> 8)) & MASK
	return _s3


## Random.Range(int min, int max): max exclusive. A range of 0 or less returns min and draws
## nothing.
func range_int(lo: int, hi: int) -> int:
	if hi <= lo:
		return lo
	return lo + next_uint() % (hi - lo)


## Random.value: 0..1, both ends inclusive.
func value() -> float:
	return float(next_uint() & 0x7FFFFF) / 8388607.0


## Random.Range(float min, float max), both ends inclusive.
func range_float(lo: float, hi: float) -> float:
	return hi + (lo - hi) * value()


## Random.state, as the four signed 32-bit words (s0..s3) the engine's JSON serialiser prints.
func get_state() -> PackedInt64Array:
	return PackedInt64Array([_signed(_s0), _signed(_s1), _signed(_s2), _signed(_s3)])


## Restore a state saved with get_state(), or one a save file holds as s0..s3.
func set_state(st: PackedInt64Array) -> void:
	_s0 = st[0] & MASK
	_s1 = st[1] & MASK
	_s2 = st[2] & MASK
	_s3 = st[3] & MASK


static func _signed(v: int) -> int:
	return v - 0x100000000 if v & 0x80000000 else v
