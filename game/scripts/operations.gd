extends RefCounted
## Signalling, speed limits, station stops, scoring and the autopilot. No rendering here.

const BLOCK := 1500.0
const PLATFORM_HALF := 320.0
enum { RED, YELLOW, DOUBLE_YELLOW, GREEN }

var route
var sim
var ahead_s := 0.0        # the train running ahead of us
var ahead_wait := 0.0
var ahead_next := 1
var next_stop := 1        # index into route.stations
var dwell := 0.0
var clock := 0.0
var score := 100
var message := "Release the brake and apply power to depart."
var limits := PackedFloat32Array()
var finished := false
var overspeed := 0.0
var last_block := 0

func setup(r, t) -> void:
	route = r
	sim = t
	sim.s = stop_point(0)
	ahead_s = sim.s + BLOCK * 4.0
	last_block = int(sim.s / BLOCK)
	for i in int(route.length / 500.0) + 2:
		var v: float = 4.27 * sqrt(route.radius(i * 500.0 + 250.0))
		limits.append(maxf(30.0, floorf(minf(v, sim.spec.vmax) / 5.0) * 5.0))

## Where the front of the train should stop at station i.
func stop_point(i: int) -> float:
	return route.stations[i].s + minf(sim.total_length() * 0.5, PLATFORM_HALF - 40.0)

func limit_at(s: float) -> float:
	return limits[clampi(int(s / 500.0), 0, limits.size() - 1)]

## Limit that applies to the whole train (rear must also be clear of a restriction).
func current_limit() -> float:
	return minf(limit_at(sim.s), limit_at(sim.s - sim.total_length()))

## Aspect of the signal at the start of block k.
func aspect(k: int) -> int:
	if ahead_s >= route.length:
		return GREEN
	var free := int((ahead_s - 400.0) / BLOCK) - k
	return clampi(free, RED, GREEN)

func step(dt: float) -> void:
	sim.step(dt)
	if finished:
		return
	clock += dt
	_move_train_ahead(dt)
	var block := int(sim.s / BLOCK)
	if block > last_block:
		if aspect(block) == RED:
			score -= 30
			sim.brake = 5
			sim.throttle = 0
			message = "Signal passed at danger. Emergency brake applied."
		last_block = block
	if sim.v * 3.6 > current_limit() + 5.0:
		overspeed += dt
		if overspeed > 5.0:
			overspeed = 0.0
			score -= 2
			message = "Overspeed. Slow down."
	_station_work(dt)
	if sim.s >= route.length - 30.0:
		sim.v = 0.0
		_finish()

func _move_train_ahead(dt: float) -> void:
	if ahead_s >= route.length:
		return
	if ahead_wait > 0.0:
		ahead_wait -= dt
		return
	# keeps a sensible headway, pausing at stops so the player meets cautionary signals
	if ahead_s - sim.s < 12000.0:
		ahead_s += limit_at(ahead_s) / 3.6 * dt
	if ahead_next < route.stations.size() and ahead_s >= route.stations[ahead_next].s:
		if route.stations[ahead_next].stop:
			ahead_wait = 30.0
		ahead_next += 1

func _station_work(dt: float) -> void:
	while next_stop < route.stations.size() and not route.stations[next_stop].stop:
		next_stop += 1
	if next_stop >= route.stations.size():
		return
	var st = route.stations[next_stop]
	var err: float = sim.s - stop_point(next_stop)
	if absf(err) <= 120.0 and sim.v < 0.1:
		if dwell == 0.0:
			var pts := 10 if absf(err) < 15.0 else (5 if absf(err) < 50.0 else 2)
			score += pts
			message = "Arrived at %s, %.0f m from the marker. +%d" % [st.name, absf(err), pts]
		dwell += dt
		if dwell >= 20.0:
			_advance("Doors closed. Depart when the signal allows.")
	elif err > 120.0:
		score -= 15
		_advance("Missed the stop at %s. -15" % st.name)

func _advance(msg: String) -> void:
	dwell = 0.0
	message = msg
	if next_stop == route.stations.size() - 1:
		_finish()
	next_stop += 1

func _finish() -> void:
	if not finished:
		finished = true
		message = "Journey complete. Score %d" % score

func autopilot() -> void:
	if finished:
		sim.throttle = 0
		sim.brake = 4
		return
	var decel: float = sim.spec.decel * 0.35
	var lead: float = sim.v * sim.spec.lag
	var target := current_limit() / 3.6 - 1.0
	var d := 0.0
	while d < 4000.0:
		var lim := limit_at(sim.s + d) / 3.6 - 1.0
		target = minf(target, sqrt(lim * lim + 2.0 * decel * maxf(d - lead - 500.0, 0.0)))
		d += 500.0
	var block := int(sim.s / BLOCK)
	for k in range(block + 1, block + 4):
		var a := aspect(k)
		var dist: float = k * BLOCK - sim.s - lead
		if a == RED:
			target = minf(target, sqrt(2.0 * decel * maxf(dist - 80.0, 0.0)))
		elif a == YELLOW:
			target = minf(target, sqrt(196.0 + 2.0 * decel * maxf(dist, 0.0)))
	if next_stop < route.stations.size():
		var left: float = stop_point(next_stop) - sim.s
		if dwell > 0.0 or (absf(left) < 8.0 and sim.v < 1.0):
			target = 0.0
		else:
			var t := sqrt(2.0 * decel * maxf(left - lead, 0.0))
			if left > 3.0:
				t = maxf(t, 1.5)
			target = minf(target, t)
	var diff: float = target - sim.v
	if target < 0.2:
		sim.throttle = 0
		sim.brake = 4
	elif diff < -0.3:
		sim.throttle = 0
		sim.brake = clampi(int(-diff / 0.7) + 1, 1, 4)
	else:
		sim.brake = 0
		sim.throttle = clampi(int(diff * 2.0) + (2 if diff > 0.0 else 0), 0, 8)
