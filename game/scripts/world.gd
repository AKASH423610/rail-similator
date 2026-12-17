extends Node3D
## Streams the landscape in 500 m chunks around the train. Track is level; scenery is stylised.

const CHUNK := 500.0
const BEHIND := 900.0
const AHEAD := 2600.0
const GAUGE := 1.676
# lon0, lon1, lat0, lat1, relief
const HILLS := [[73.0, 74.3, 15.0, 20.5, 1.0], [74.0, 77.3, 8.5, 15.0, 0.6], [75.5, 81.0, 30.2, 34.0, 1.6],
	[91.5, 95.5, 23.5, 27.0, 1.0], [82.0, 84.0, 17.5, 20.0, 0.8], [75.0, 81.0, 21.4, 23.4, 0.4], [72.8, 76.0, 24.0, 27.0, 0.3]]

var route
var ops
var chunks := {}          # index -> {node, x, z, signals}
var noise := FastNoiseLite.new()
var mats := {}
var meshes := {}

func setup(r, o) -> void:
	route = r
	ops = o
	noise.frequency = 0.004
	for n in ["tree", "palm", "house", "block"]:
		meshes[n] = model_mesh(n)

static func model_mesh(n: String) -> Mesh:
	var scene: Node = load("res://models/%s.glb" % n).instantiate()
	var mi: MeshInstance3D = scene if scene is MeshInstance3D else scene.find_children("*", "MeshInstance3D", true, false)[0]
	var m := mi.mesh
	scene.free()
	return m

func mat(c: Color, unshaded := false) -> StandardMaterial3D:
	var key := [c, unshaded]
	if not mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.9
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mats[key] = m
	return mats[key]

func relief(s: float) -> float:
	var p: Vector2 = route.lonlat(s)
	for h in HILLS:
		if p.x > h[0] and p.x < h[1] and p.y > h[2] and p.y < h[3]:
			return h[4]
	return 0.0

func arid(s: float) -> bool:
	var p: Vector2 = route.lonlat(s)
	return p.x < 75.8 and p.y > 23.5 and p.y < 30.0

func coastal(s: float) -> bool:
	var p: Vector2 = route.lonlat(s)
	return p.y < 20.0 and (p.x < 75.5 or p.x > 79.5)

func river_dist(s: float) -> float:
	var best := INF
	for r in route.rivers:
		best = minf(best, absf(r - s))
	return best

func station_dist(s: float) -> float:
	var best := INF
	for st in route.stations:
		best = minf(best, absf(st.s - s))
	return best

## Tunnels of 350 m, placed where the surrounding relief is high.
func tunnel_at(s: float) -> bool:
	var k := floorf(s / 7000.0)
	var mid := k * 7000.0 + 3500.0
	return absf(s - mid) < 175.0 and relief(mid) >= 0.8 and station_dist(mid) > 900.0 and river_dist(mid) > 600.0

## Point at distance s, offset d metres to the right of the direction of travel, relative to (ox, oz).
func at(s: float, d: float, y: float, ox: float, oz: float) -> Vector3:
	var p: Array = route.sample(s)
	return Vector3(p[0] - ox - p[3] * d, y, p[1] - oz + p[2] * d)

func yaw(s: float) -> float:
	var p: Array = route.sample(s)
	return atan2(-p[2], -p[3])

func update(train_s: float) -> void:
	var lo := maxi(0, int((train_s - BEHIND) / CHUNK))
	var hi := mini(int((train_s + AHEAD) / CHUNK), int(route.length / CHUNK))
	for k in chunks.keys():
		if k < lo or k > hi:
			chunks[k].node.queue_free()
			chunks.erase(k)
	var budget := 8 if chunks.is_empty() else 1
	for k in range(lo, hi + 1):
		if not chunks.has(k) and budget > 0:
			chunks[k] = _build(k)
			budget -= 1
	var o: Array = route.sample(train_s)
	for c in chunks.values():
		c.node.position = Vector3(c.x - o[0], 0, c.z - o[1])
		for sig in c.signals:
			var a: int = ops.aspect(sig.block)
			var lit := [a == 0, a == 1 or a == 2, a == 3, a == 2]   # red, yellow, green, second yellow
			for i in 4:
				sig.lamps[i].visible = lit[i]

func _ribbon(st: SurfaceTool, s0: float, s1: float, cross: Array, col: Color, ox: float, oz: float) -> void:
	var s := s0
	while s < s1 - 0.1:
		var e := minf(s + 25.0, s1)
		for i in range(cross.size() - 1):
			var a := at(s, cross[i].x, cross[i].y, ox, oz)
			var b := at(s, cross[i + 1].x, cross[i + 1].y, ox, oz)
			var c := at(e, cross[i].x, cross[i].y, ox, oz)
			var d := at(e, cross[i + 1].x, cross[i + 1].y, ox, oz)
			_quad(st, a, c, d, b, col)
		s = e

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for t in [[a, b, c], [a, c, d]]:
		var n: Vector3 = (t[2] - t[0]).cross(t[1] - t[0]).normalized()
		for v in t:
			st.set_color(col)
			st.set_normal(n)
			st.add_vertex(v)

func _commit(parent: Node3D, st: SurfaceTool, shadows := false) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.95
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

func _multi(parent: Node3D, mesh: Mesh, xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	parent.add_child(n)

func _box(parent: Node3D, pos: Vector3, size: Vector3, col: Color, rot := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = mat(col)
	mi.position = pos
	mi.rotation.y = rot
	parent.add_child(mi)
	return mi

func _build(k: int) -> Dictionary:
	var s0 := k * CHUNK
	var s1 := minf(s0 + CHUNK, route.length)
	var o: Array = route.sample(s0)
	var ox: float = o[0]
	var oz: float = o[1]
	var node := Node3D.new()
	add_child(node)
	var rng := RandomNumberGenerator.new()
	rng.seed = k * 7919 + 13
	_terrain(node, s0, s1, ox, oz)
	_track(node, s0, s1, ox, oz)
	_scenery(node, rng, s0, s1, ox, oz)
	_structures(node, s0, s1, ox, oz)
	for st in route.stations:
		if st.s >= s0 and st.s < s1:
			_station(node, st, ox, oz)
	var signals := []
	var block := int(ceil(s0 / 1500.0))
	while block * 1500.0 < s1:
		if block > 0 and not tunnel_at(block * 1500.0):
			signals.append(_signal(node, block, ox, oz))
		block += 1
	return {"node": node, "x": ox, "z": oz, "signals": signals}

func _terrain(node: Node3D, s0: float, s1: float, ox: float, oz: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var offs := [-600.0, -350.0, -180.0, -80.0, -30.0, -12.0, 12.0, 30.0, 80.0, 180.0, 350.0, 600.0]
	var mid := (s0 + s1) * 0.5
	var p: Array = route.sample(mid)
	var sea = route.coast_near(Vector2(p[0], p[1]))
	var sea_side := 0.0
	if sea != null:
		sea_side = signf((sea - Vector2(p[0], p[1])).dot(Vector2(-p[3], p[2])))
	var s := s0
	while s < s1 - 0.1:
		var e := minf(s + 25.0, s1)
		for i in range(offs.size() - 1):
			var v := []
			for c in [[s, offs[i]], [e, offs[i]], [e, offs[i + 1]], [s, offs[i + 1]]]:
				v.append(at(c[0], c[1], _height(c[0], c[1], sea_side), ox, oz))
			var d: float = (offs[i] + offs[i + 1]) * 0.5
			var y: float = (v[0].y + v[2].y) * 0.5
			var col := Color(0.36, 0.47, 0.22)
			if arid(s):
				col = Color(0.68, 0.57, 0.36)
			elif y > 25.0:
				col = Color(0.25, 0.36, 0.2)
			elif int(s / 100.0) % 3 == 0 and absf(d) > 30.0:
				col = Color(0.55, 0.55, 0.24)    # crop field
			if y < -3.0:
				col = Color(0.42, 0.36, 0.26)
			col = col.darkened(0.06 * noise.get_noise_2d(s * 3.0, d * 3.0))
			_quad(st, v[0], v[1], v[2], v[3], col)
		s = e
	_commit(node, st)
	var water := SurfaceTool.new()
	water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	if sea_side != 0.0:
		_ribbon(water, s0, s1, [Vector2(sea_side * 90.0, -1.2), Vector2(sea_side * 600.0, -1.2)], Color(0.14, 0.38, 0.52), ox, oz)
		any = true
	for r in route.rivers:
		if r >= s0 - 150.0 and r < s1 + 150.0 and r >= s0 and r < s1:
			_ribbon(water, r - 120.0, r + 120.0, [Vector2(-600, -4.5), Vector2(600, -4.5)], Color(0.18, 0.4, 0.5), ox, oz)
			any = true
	if any:
		_commit(node, water)

func _height(s: float, d: float, sea_side: float) -> float:
	var rd := river_dist(s)
	if rd < 130.0:
		return -7.0
	if sea_side != 0.0 and d * sea_side > 70.0:
		return -3.0
	if absf(d) < 20.0:
		return -0.55
	var h := relief(s) * clampf((absf(d) - 25.0) / 200.0, 0.0, 1.0) * clampf((rd - 130.0) / 200.0, 0.0, 1.0)
	var p: Array = route.sample(s)
	var hill := h * (55.0 + 75.0 * noise.get_noise_2d(p[0] - p[3] * d, p[1] + p[2] * d))
	return -0.55 + maxf(hill, 0.0) * (0.3 if station_dist(s) < 600.0 else 1.0)

func _track(node: Node3D, s0: float, s1: float, ox: float, oz: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ribbon(st, s0, s1, [Vector2(-3.2, -0.56), Vector2(-1.7, -0.22), Vector2(1.7, -0.22), Vector2(3.2, -0.56)], Color(0.4, 0.37, 0.33), ox, oz)
	for side in [-1.0, 1.0]:
		var c: float = side * (GAUGE * 0.5 + 0.035)
		_ribbon(st, s0, s1, [Vector2(c - 0.036, -0.17), Vector2(c - 0.036, 0.0), Vector2(c + 0.036, 0.0), Vector2(c + 0.036, -0.17)], Color(0.55, 0.52, 0.5), ox, oz)
	_ribbon(st, s0, s1, [Vector2(-0.03, 5.6), Vector2(0.03, 5.6)], Color(0.15, 0.1, 0.08), ox, oz)   # contact wire
	_commit(node, st)
	var sleeper := BoxMesh.new()
	sleeper.size = Vector3(2.75, 0.1, 0.27)
	sleeper.material = mat(Color(0.55, 0.53, 0.5))
	var xf := []
	var s := s0
	while s < s1:
		xf.append(Transform3D(Basis(Vector3.UP, yaw(s)), at(s, 0.0, -0.2, ox, oz)))
		s += 0.65
	_multi(node, sleeper, xf)
	var mast := BoxMesh.new()
	mast.size = Vector3(0.22, 7.0, 0.22)
	mast.material = mat(Color(0.5, 0.52, 0.55))
	var arm := BoxMesh.new()
	arm.size = Vector3(3.6, 0.09, 0.09)
	arm.material = mast.material
	var masts := []
	var arms := []
	s = s0 + 20.0
	while s < s1:
		if not tunnel_at(s):
			var b := Basis(Vector3.UP, yaw(s))
			masts.append(Transform3D(b, at(s, -3.4, 3.0, ox, oz)))
			arms.append(Transform3D(b, at(s, -1.7, 5.9, ox, oz)))
		s += 60.0
	_multi(node, mast, masts)
	_multi(node, arm, arms)

func _scenery(node: Node3D, rng: RandomNumberGenerator, s0: float, s1: float, ox: float, oz: float) -> void:
	var put := {"tree": [], "palm": [], "house": [], "block": []}
	var mid := (s0 + s1) * 0.5
	var near_station := station_dist(mid)
	var city := false
	for st in route.stations:
		if st.major and absf(st.s - mid) < 2000.0:
			city = true
	var p: Array = route.sample(mid)
	var sea = route.coast_near(Vector2(p[0], p[1]))
	var add := func(kind: String, s: float, d: float, sc: float, turn: float) -> void:
		var y := _height(s, d, 0.0)
		if y < -3.0 or (sea != null and (sea - Vector2(p[0], p[1])).dot(Vector2(-p[3], p[2])) * d > 0.0 and absf(d) > 60.0):
			return
		var pos := at(s, d, y, ox, oz)
		put[kind].append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * sc), pos))
	var count := 25 if arid(s0) else (130 if relief(s0) > 0.0 else 80)
	for i in count:
		var s := rng.randf_range(s0, s1)
		var d := rng.randf_range(14.0, 420.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		var kind := "palm" if coastal(s) and rng.randf() < 0.65 else "tree"
		add.call(kind, s, d, rng.randf_range(0.7, 1.35), rng.randf() * TAU)
	if city:
		for i in 45:
			var s := rng.randf_range(s0, s1)
			var d := rng.randf_range(40.0, 330.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			add.call("block" if rng.randf() < 0.5 else "house", s, d, rng.randf_range(0.7, 1.2), yaw(s))
	elif rng.randf() < 0.3 or near_station < 500.0:
		var vs := rng.randf_range(s0 + 80.0, s1 - 80.0)
		var vd := rng.randf_range(70.0, 220.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		for i in 18:
			add.call("house", vs + rng.randf_range(-70, 70), vd + rng.randf_range(-45, 45), rng.randf_range(0.8, 1.1), rng.randf() * TAU)
	for kind in put:
		_multi(node, meshes[kind], put[kind])

func _structures(node: Node3D, s0: float, s1: float, ox: float, oz: float) -> void:
	for r in route.rivers:
		if r >= s0 and r < s1:
			var s: float = r - 140.0
			while s < r + 140.0:
				var rot := yaw(s + 10.0)
				for d in [-2.9, 2.9]:
					_box(node, at(s + 10, d, 4.2, ox, oz), Vector3(0.35, 0.35, 20.0), Color(0.45, 0.5, 0.55), rot)
					_box(node, at(s + 10, d, -0.35, ox, oz), Vector3(0.45, 0.7, 20.0), Color(0.35, 0.4, 0.45), rot)
					_box(node, at(s, d, 2.0, ox, oz), Vector3(0.28, 4.6, 0.28), Color(0.45, 0.5, 0.55), rot)
					var brace := _box(node, at(s + 10, d, 2.0, ox, oz), Vector3(0.18, 0.18, 20.4), Color(0.45, 0.5, 0.55), rot)
					brace.rotation.x = atan2(4.4, 20.0) * (1.0 if int(s / 20.0) % 2 == 0 else -1.0)
				if int((s - r + 140.0) / 20.0) % 3 == 0:
					_box(node, at(s, 0.0, -4.0, ox, oz), Vector3(6.5, 6.6, 2.0), Color(0.6, 0.57, 0.52), rot)
				s += 20.0
	# tunnels
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var used := false
	var s := s0
	while s < s1:
		if tunnel_at(s + 12.0):
			used = true
			_ribbon(st, s, s + 25.0, [Vector2(-4.2, -0.55), Vector2(-4.2, 5.0), Vector2(-2.5, 6.8), Vector2(2.5, 6.8), Vector2(4.2, 5.0), Vector2(4.2, -0.55)], Color(0.22, 0.2, 0.19), ox, oz)
			_ribbon(st, s, s + 25.0, [Vector2(-22, -0.55), Vector2(-12, 11), Vector2(0, 14), Vector2(12, 11), Vector2(22, -0.55)], Color(0.34, 0.33, 0.24), ox, oz)
			if not tunnel_at(s - 13.0) or not tunnel_at(s + 37.0):
				var e := s if not tunnel_at(s - 13.0) else s + 25.0
				for side in [-1.0, 1.0]:
					_quad(st, at(e, side * 4.2, -0.55, ox, oz), at(e, side * 4.2, 6.8, ox, oz), at(e, side * 14.0, 10.0, ox, oz), at(e, side * 22.0, -0.55, ox, oz), Color(0.55, 0.5, 0.43))
				_quad(st, at(e, -4.2, 6.8, ox, oz), at(e, -10.0, 12.0, ox, oz), at(e, 10.0, 12.0, ox, oz), at(e, 4.2, 6.8, ox, oz), Color(0.55, 0.5, 0.43))
		s += 25.0
	if used:
		_commit(node, st)
	# level crossings
	var k := floorf(s0 / 4500.0)
	var x := k * 4500.0 + 2100.0
	if x >= s0 and x < s1 and station_dist(x) > 700.0 and river_dist(x) > 300.0 and relief(x) == 0.0:
		var rot := yaw(x)
		_box(node, at(x, 0.0, -0.13, ox, oz), Vector3(3.4, 0.2, 7.0), Color(0.2, 0.2, 0.2), rot)
		for side in [-1.0, 1.0]:
			_box(node, at(x, side * 41.0, -0.45, ox, oz), Vector3(79.0, 0.16, 6.0), Color(0.2, 0.2, 0.2), rot)
			for i in 6:
				_box(node, at(x - 3.0 + i * 1.2, side * 5.0, 1.0, ox, oz), Vector3(0.12, 0.12, 1.2), Color(0.85, 0.1, 0.1) if i % 2 == 0 else Color.WHITE, rot)
			_box(node, at(x + side * 3.8, side * 5.0, 0.4, ox, oz), Vector3(0.3, 1.9, 0.3), Color(0.9, 0.8, 0.1), rot)

func _station(node: Node3D, stn: Dictionary, ox: float, oz: float) -> void:
	var half := 320.0 if stn.major else 180.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ribbon(st, stn.s - half, stn.s + half, [Vector2(-9.5, -0.55), Vector2(-9.5, 0.75), Vector2(-2.2, 0.75), Vector2(-2.2, -0.55)], Color(0.62, 0.6, 0.57), ox, oz)
	_ribbon(st, stn.s - half, stn.s + half, [Vector2(-2.55, 0.76), Vector2(-2.2, 0.76)], Color(0.95, 0.8, 0.1), ox, oz)
	_commit(node, st)
	var s: float = stn.s - half * 0.5
	while s <= stn.s + half * 0.5:
		var rot := yaw(s)
		_box(node, at(s, -7.0, 2.3, ox, oz), Vector3(0.22, 3.2, 0.22), Color(0.2, 0.35, 0.5), rot)
		_box(node, at(s, -6.0, 3.95, ox, oz), Vector3(5.0, 0.14, 24.2), Color(0.65, 0.22, 0.18), rot)
		_box(node, at(s + 8.0, -5.0, 1.15, ox, oz), Vector3(0.6, 0.45, 2.2), Color(0.3, 0.2, 0.12), rot)
		s += 24.0
	if stn.major:
		var rot := yaw(stn.s)
		_box(node, at(stn.s, -18.0, 3.4, ox, oz), Vector3(12.0, 8.0, 60.0), Color(0.78, 0.42, 0.3), rot)
		_box(node, at(stn.s, -18.0, 7.7, ox, oz), Vector3(13.0, 0.6, 62.0), Color(0.93, 0.88, 0.75), rot)
		for i in range(-7, 8):
			_box(node, at(stn.s + i * 4.0, -11.9, 3.0, ox, oz), Vector3(0.15, 2.4, 1.6), Color(0.15, 0.22, 0.3), rot)
	# yellow station name boards at both platform ends
	for end in [-half + 30.0, 0.0, half - 30.0]:
		var bs: float = stn.s + end
		var rot := yaw(bs)
		_box(node, at(bs, -8.8, 2.6, ox, oz), Vector3(0.12, 1.5, 5.0), Color(0.98, 0.82, 0.08), rot)
		for leg in [-2.0, 2.0]:
			_box(node, at(bs + leg, -8.8, 1.4, ox, oz), Vector3(0.1, 1.3, 0.1), Color(0.2, 0.2, 0.2), rot)
		var l := Label3D.new()
		l.text = "%s\n%s" % [stn.name.to_upper(), stn.code]
		l.font_size = 64
		l.pixel_size = minf(0.0085, 0.13 / maxf(stn.name.length(), 8))
		l.modulate = Color.BLACK
		l.outline_size = 0
		l.double_sided = false
		l.position = at(bs, -8.72, 2.6, ox, oz)
		l.rotation.y = rot + PI * 0.5
		node.add_child(l)

func _signal(node: Node3D, block: int, ox: float, oz: float) -> Dictionary:
	var s := block * 1500.0
	var rot := yaw(s)
	_box(node, at(s, -2.9, 2.0, ox, oz), Vector3(0.18, 5.0, 0.18), Color(0.7, 0.7, 0.72), rot)
	_box(node, at(s, -2.9, 5.0, ox, oz), Vector3(0.5, 1.7, 0.3), Color(0.06, 0.06, 0.06), rot)
	var lamps := []
	var cols := [Color(1, 0.05, 0.03), Color(1, 0.7, 0.0), Color(0.05, 1, 0.3), Color(1, 0.7, 0.0)]
	var ys := [4.4, 4.8, 5.2, 5.6]
	for i in 4:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.17
		sm.height = 0.34
		mi.mesh = sm
		mi.material_override = mat(cols[i], true)
		mi.position = at(s - 0.18, -2.9, ys[i], ox, oz)
		node.add_child(mi)
		lamps.append(mi)
	return {"block": block, "lamps": lamps}
