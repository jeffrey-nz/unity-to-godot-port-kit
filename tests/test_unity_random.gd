extends "res://tests/test_case.gd"
## UnityRandom against the values a batch run of the engine's own Random printed (Unity 6000.5):
## tests/fixtures/unity_random.txt, one line per seed. Each line was drawn in this order from one
## InitState(seed): 12 of Range(0, 97), 6 of Range(0, 7), 4 of Range(-5, 5), 4 of value,
## 4 of Range(-0.55f, 0.55f), then Random.state as JSON.

const FIXTURE := "res://tests/fixtures/unity_random.txt"


func run() -> void:
	_recorded()
	_rules()
	finished = true


func _recorded() -> void:
	section("UnityRandom matches the recorded engine values")
	var lines := FileAccess.get_file_as_string(FIXTURE).strip_edges().split("\n")
	eq(lines.size(), 4, "the reference has four seeds")
	for line in lines:
		var parts := line.strip_edges().split(" | ")
		var seed := int(parts[0].split(" ")[1])
		var r := UnityRandom.new(seed)
		var n := 0
		for w in parts[0].split(": ")[1].split(" "):
			n += 1
			eq(r.range_int(0, 97), int(w), "seed %d Range(0, 97) #%d" % [seed, n])
		n = 0
		for w in parts[1].split(": ")[1].split(" "):
			n += 1
			eq(r.range_int(0, 7), int(w), "seed %d Range(0, 7) #%d" % [seed, n])
		n = 0
		for w in parts[2].split(": ")[1].split(" "):
			n += 1
			eq(r.range_int(-5, 5), int(w), "seed %d Range(-5, 5) #%d" % [seed, n])
		n = 0
		for w in parts[3].split(": ")[1].split(" "):
			n += 1
			var got := r.value()
			check(absf(got - float(w)) < 1e-6, "seed %d value #%d: %s, expected %s" % [seed, n, got, w])
		n = 0
		for w in parts[4].split(": ")[1].split(" "):
			n += 1
			var got := r.range_float(-0.55, 0.55)
			check(absf(got - float(w)) < 1e-6, "seed %d Range(-0.55, 0.55) #%d: %s, expected %s" % [seed, n, got, w])
		var st := r.get_state()
		var js: Dictionary = JSON.parse_string(parts[5].split(": ", true, 1)[1])
		eq([st[0], st[1], st[2], st[3]], [int(js["s0"]), int(js["s1"]), int(js["s2"]), int(js["s3"])],
				"seed %d: the state after those 30 draws" % seed)


## Properties of the port itself (not recorded from the engine).
func _rules() -> void:
	section("UnityRandom: seeding, state and ranges")
	var a := UnityRandom.new(1234567)
	var b := UnityRandom.new(0)
	b.init_state(1234567)
	eq(b.get_state(), a.get_state(), "init_state reseeds like the constructor")
	eq(a.get_state()[0], 1234567, "s0 is the seed")
	for i in 5:
		a.next_uint()
	var saved := a.get_state()
	var want: Array[int] = []
	for i in 8:
		want.append(a.next_uint())
	var c := UnityRandom.new(99)
	c.set_state(saved)
	var got: Array[int] = []
	for i in 8:
		got.append(c.next_uint())
	eq(got, want, "set_state(get_state()) resumes the same sequence")
	var in_range := true
	for i in 2000:
		var u := a.next_uint()
		in_range = in_range and u >= 0 and u <= 0xFFFFFFFF
	check(in_range, "next_uint stays in 0 .. 2^32 - 1")
	var neg := UnityRandom.new(-1)
	eq(neg.get_state()[0], -1, "a negative seed is kept as its 32-bit two's complement")
	eq(UnityRandom.new(-1).next_uint(), UnityRandom.new(0xFFFFFFFF).next_uint(), "seed -1 and seed 4294967295 are the same seed")
	var d := UnityRandom.new(7)
	var before := d.get_state()
	eq(d.range_int(5, 5), 5, "an empty int range returns min")
	eq(d.range_int(9, 2), 9, "a backwards int range returns min")
	eq(d.get_state(), before, "and neither draws from the generator")
	var ok := true
	for i in 2000:
		var v := d.value()
		var k := d.range_int(-3, 4)
		var f := d.range_float(2.0, 5.0)
		ok = ok and v >= 0.0 and v <= 1.0 and k >= -3 and k < 4 and f >= 2.0 and f <= 5.0
	check(ok, "value is 0..1, Range(int) excludes max, Range(float) stays inside")
	var two := UnityRandom.new(42)
	var one := UnityRandom.new(42)
	one.next_uint()
	two.value()
	eq(two.get_state(), one.get_state(), "every draw consumes exactly one raw value")
