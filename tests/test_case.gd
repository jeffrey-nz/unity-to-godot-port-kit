extends RefCounted
## The base of a test file: tests/test_*.gd extends this and does its checks in run().
## A failed check prints "    FAIL  [section] what"; the runner (tests/run.gd) sums them.
## run() must end with `finished = true`: a script error stops a function where it was, and the
## runner fails a test that never reached its end.

var passed := 0
var failed := 0
var finished := false
var _section := ""


func run() -> void:
	finished = true


func section(title: String) -> void:
	_section = title
	print("  · %s" % title)


func check(ok: bool, what: String) -> bool:
	if ok:
		passed += 1
	else:
		failed += 1
		print("    FAIL  %s%s" % [("[%s] " % _section) if _section != "" else "", what])
	return ok


func eq(actual: Variant, expected: Variant, what: String) -> bool:
	return check(actual == expected, "%s: %s, expected %s" % [what, actual, expected])
