extends RefCounted
## A drivable route: evenly spaced samples in metres. Positions are kept in 64-bit floats and
## rendered relative to the train (floating origin), so routes of 2000+ km stay jitter free.

const DS := 25.0
const PAD := 700.0        # straight run-off beyond both terminals

var xs := PackedFloat64Array()
var zs := PackedFloat64Array()
var lons := PackedFloat64Array()
var lats := PackedFloat64Array()
var length := 0.0
var stations := []        # {s, name, code, major, stop}
var rivers := []          # distances along route where a river is crossed
var coast := {}           # spatial hash of coastline points (metres)
var lon0 := 0.0
var lat0 := 0.0
var kx := 111320.0
const KY := 110570.0

func to_m(lon: float, lat: float) -> Vector2:
	# Vector2 is 32-bit; adequate (< 0.5 m) for station/river lookup, not used for rendering.
	return Vector2((lon - lon0) * kx, -(lat - lat0) * KY)

func build(points: Array) -> void:
	lon0 = points[0][0]
	lat0 = points[0][1]
	var mid: float = (points[0][1] + points[-1][1]) * 0.5
	kx = 111320.0 * cos(deg_to_rad(mid))
	var px := PackedFloat64Array()
	var pz := PackedFloat64Array()
	for p in points:
		var x: float = (p[0] - lon0) * kx
		var z: float = -(p[1] - lat0) * KY
		if px.is_empty() or Vector2(x - px[-1], z - pz[-1]).length() > 1.0:
			px.append(x)
			pz.append(z)
	var d0 := Vector2(px[1] - px[0], pz[1] - pz[0]).normalized()
	var d1 := Vector2(px[-1] - px[-2], pz[-1] - pz[-2]).normalized()
	px.insert(0, px[0] - d0.x * PAD)
	pz.insert(0, pz[0] - d0.y * PAD)
	px.append(px[-1] + d1.x * PAD)
	pz.append(pz[-1] + d1.y * PAD)
	# resample at DS
	var rx := PackedFloat64Array([px[0]])
	var rz := PackedFloat64Array([pz[0]])
	var carry := 0.0
	for i in range(1, px.size()):
		var seg := Vector2(px[i] - px[i - 1], pz[i] - pz[i - 1]).length()
		var t := DS - carry
		while t <= seg:
			rx.append(lerpf(px[i - 1], px[i], t / seg))
			rz.append(lerpf(pz[i - 1], pz[i], t / seg))
			t += DS
		carry = fmod(carry + seg, DS)
	# round off the corners of the simplified survey line (three moving-average passes, ~600 m)
	for _pass in 3:
		rx = _smooth(rx, 12)
		rz = _smooth(rz, 12)
	xs = rx
	zs = rz
	length = (xs.size() - 1) * DS
	for i in xs.size():
		lons.append(lon0 + xs[i] / kx)
		lats.append(lat0 - zs[i] / KY)

func _smooth(a: PackedFloat64Array, w: int) -> PackedFloat64Array:
	var n := a.size()
	var cum := PackedFloat64Array([0.0])
	for v in a:
		cum.append(cum[-1] + v)
	var out := a.duplicate()
	for i in n:
		var h := mini(w, mini(i, n - 1 - i))
		out[i] = (cum[i + h + 1] - cum[i - h]) / (2 * h + 1)
	return out

## Returns [x, z, dir_x, dir_z] at distance s.
func sample(s: float) -> Array:
	var f := clampf(s / DS, 0.0, xs.size() - 1.001)
	var i := int(f)
	var t := f - i
	var dx := xs[i + 1] - xs[i]
	var dz := zs[i + 1] - zs[i]
	var l := sqrt(dx * dx + dz * dz)
	return [xs[i] + dx * t, zs[i] + dz * t, dx / l, dz / l]

func lonlat(s: float) -> Vector2:
	var i := clampi(int(s / DS), 0, lons.size() - 1)
	return Vector2(lons[i], lats[i])

## Curve radius in metres around s (large on straight track).
func radius(s: float) -> float:
	var a := sample(s - 150.0)
	var b := sample(s + 150.0)
	var ang := absf(Vector2(a[2], a[3]).angle_to(Vector2(b[2], b[3])))
	return 300.0 / maxf(ang, 0.001)

func _hash_route() -> Dictionary:
	var h := {}
	for i in range(0, xs.size(), 4):
		var k := Vector2i(floori(xs[i] / 3000.0), floori(zs[i] / 3000.0))
		h.get_or_add(k, []).append(i)
	return h

func place_stations(halts: Array, major_codes: Dictionary, a: Dictionary, b: Dictionary) -> void:
	var h := _hash_route()
	var found := []
	for st in halts:
		if st[3] == a.code or st[3] == b.code:
			continue
		var p := to_m(st[0], st[1])
		var k := Vector2i(floori(p.x / 3000.0), floori(p.y / 3000.0))
		var best := 2200.0
		var at := -1
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for i in h.get(k + Vector2i(dx, dy), []):
					var d := p.distance_to(Vector2(xs[i], zs[i]))
					if d < best:
						best = d
						at = i
		if at >= 0:
			found.append({"s": at * DS, "name": st[2], "code": st[3], "major": false, "stop": false})
	found.sort_custom(func(x, y): return x.s < y.s)
	var first := {"s": PAD, "name": a.name, "code": a.code, "major": true, "stop": true}
	var last := {"s": length - PAD, "name": b.name, "code": b.code, "major": true, "stop": true}
	stations = [first]
	var last_stop := PAD
	for st in found:
		if st.s < PAD + 3000.0 or st.s > last.s - 3000.0:
			continue
		st.major = major_codes.has(st.code)
		if st.major and st.s - last_stop > 20000.0 and last.s - st.s > 8000.0:
			st.stop = true
			last_stop = st.s
		if st.stop or st.s - stations[-1].s > 2500.0:
			stations.append(st)
	stations.append(last)

func find_rivers(lines: Array) -> void:
	var h := _hash_route()
	var hits := []
	for line in lines:
		for k in range(1, line.size()):
			var a := to_m(line[k - 1][0], line[k - 1][1])
			var b := to_m(line[k][0], line[k][1])
			var c := Vector2i(floori((a.x + b.x) / 6000.0), floori((a.y + b.y) / 6000.0))
			var reach := int(a.distance_to(b) / 6000.0) + 1
			for dx in range(-reach, reach + 1):
				for dy in range(-reach, reach + 1):
					for i in h.get(c + Vector2i(dx, dy), []):
						var j := mini(i + 4, xs.size() - 1)
						var x = Geometry2D.segment_intersects_segment(a, b, Vector2(xs[i], zs[i]), Vector2(xs[j], zs[j]))
						if x != null:
							hits.append(i * DS + Vector2(xs[i], zs[i]).distance_to(x))
	hits.sort()
	for s: float in hits:
		var clear := s > PAD + 900.0 and s < length - PAD - 900.0
		if clear and (rivers.is_empty() or s - rivers[-1] > 700.0):
			rivers.append(s)

func index_coast(lines: Array) -> void:
	for line in lines:
		for k in range(1, line.size()):
			var a := to_m(line[k - 1][0], line[k - 1][1])
			var b := to_m(line[k][0], line[k][1])
			var n := int(a.distance_to(b) / 250.0) + 1
			for i in n:
				var p := a.lerp(b, float(i) / n)
				coast.get_or_add(Vector2i(floori(p.x / 1500.0), floori(p.y / 1500.0)), []).append(p)

## Nearest coastline point within ~1.5 km, or null.
func coast_near(p: Vector2):
	var k := Vector2i(floori(p.x / 1500.0), floori(p.y / 1500.0))
	var best = null
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for q in coast.get(k + Vector2i(dx, dy), []):
				if p.distance_to(q) < 1500.0 and (best == null or p.distance_to(q) < p.distance_to(best)):
					best = q
	return best
