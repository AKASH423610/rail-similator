extends SceneTree
## Headless checks: godot --headless -s test_run.gd
const RailData = preload("res://scripts/rail_data.gd")
const TrainSim = preload("res://scripts/train_sim.gd")
const Operations = preload("res://scripts/operations.gd")

var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", what)

func _init() -> void:
	var d := RailData.new()
	d.load_map()
	check(d.map.states.size() == 36, "36 states and UTs")
	var unreachable := []
	for code in d.majors:
		if code != "NDLS" and d.find_path("NDLS", code).is_empty() and code != "DLI":
			unreachable.append(code)
	print("stations ", d.majors.size(), " unreachable from NDLS: ", unreachable)
	check(unreachable.is_empty(), "all stations reachable")
	var runs := [["NDLS", "AGC", "express", 12], ["CSTM", "PUNE", "vb", 7], ["MAS", "SBC", "diesel", 10],
		["HWH", "PNBE", "goods", 40], ["MAQ", "MAO", "express", 8]]
	for run in runs:
		var t0 := Time.get_ticks_msec()
		var r = d.build_route(run[0], run[1])
		var ms := Time.get_ticks_msec() - t0
		var sim := TrainSim.new()
		sim.setup(run[2], run[3])
		var ops := Operations.new()
		ops.setup(r, sim)
		var top := 0.0
		var steps := 0
		while not ops.finished and steps < 2000000:
			ops.autopilot()
			ops.step(0.1)
			top = maxf(top, sim.v * 3.6)
			steps += 1
		var stops: int = r.stations.filter(func(s): return s.stop).size()
		print("%s-%s %s: %.0f km, %d stations (%d stops), %d river bridges, built in %d ms; finished=%s in %.0f min, top %.0f km/h, score %d, %s" % [
			run[0], run[1], run[2], r.length / 1000.0, r.stations.size(), stops, r.rivers.size(), ms, ops.finished, ops.clock / 60.0, top, ops.score, ops.message])
		check(ops.finished, "journey finishes " + run[0])
		check(ops.score >= 100, "autopilot drives cleanly " + run[0])
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
