extends Control
## India map with all states and union territories, rail network and route picker.

signal start_requested(choice: Dictionary)

const RailData = preload("res://scripts/rail_data.gd")
const TrainSim = preload("res://scripts/train_sim.gd")
const PANEL_W := 420.0
const FEATURED := [["Delhi - Agra", "NDLS", "AGC"], ["Mumbai - Pune (Ghats)", "CSTM", "PUNE"],
	["Chennai - Bengaluru", "MAS", "SBC"], ["Howrah - Patna", "HWH", "PNBE"]]

var data
var zoom := 20.0
var centre := Vector2(82.5, 22.5)
var from_box := OptionButton.new()
var to_box := OptionButton.new()
var train_box := OptionButton.new()
var coach_box := SpinBox.new()
var info := Label.new()
var go := Button.new()
var codes := []
var kinds := []
var path := {}
var picked_state := ""
var pick_from := true
var touches := {}
var dragged := 0.0
var view: Control

func setup(d, last: Dictionary) -> void:
	data = d
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	view = Control.new()
	view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	view.offset_right = -PANEL_W
	view.clip_contents = true
	view.draw.connect(_draw_map)
	view.gui_input.connect(_map_input)
	add_child(view)
	_build_panel(last)
	view.resized.connect(_fit, CONNECT_ONE_SHOT)
	_fit.call_deferred()

func _fit() -> void:
	zoom = maxf(view.size.y / 33.0, 8.0)
	view.queue_redraw()

func project(lon: float, lat: float) -> Vector2:
	return view.size * 0.5 + Vector2((lon - centre.x) * zoom * 0.92, (centre.y - lat) * zoom)

func _build_panel(last: Dictionary) -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(PRESET_RIGHT_WIDE)
	panel.offset_left = -PANEL_W
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.11, 0.16)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	panel.add_child(v)
	var title := Label.new()
	title.text = "BHARAT RAIL SIMULATOR 2.0"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1, 0.72, 0.25))
	v.add_child(title)
	var list: Array = data.map.majors.duplicate()
	list.sort_custom(func(a, b): return a.state + a.name < b.state + b.name)
	for m in list:
		codes.append(m.code)
		var t := "%s - %s (%s)" % [m.state.replace("Dadra and Nagar Haveli and Daman and Diu", "DNH and DD"), m.name, m.code]
		from_box.add_item(t)
		to_box.add_item(t)
	for k in TrainSim.TRAINS:
		kinds.append(k)
		train_box.add_item(TrainSim.TRAINS[k].label)
	for pair in [["From", from_box], ["To", to_box], ["Train", train_box]]:
		var l := Label.new()
		l.text = pair[0]
		v.add_child(l)
		pair[1].fit_to_longest_item = false
		pair[1].clip_text = true
		pair[1].custom_minimum_size.y = 40
		v.add_child(pair[1])
	var row := HBoxContainer.new()
	var cl := Label.new()
	cl.text = "Coaches / wagons"
	cl.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(cl)
	coach_box.min_value = 2
	coach_box.max_value = 45
	row.add_child(coach_box)
	v.add_child(row)
	var grid := GridContainer.new()
	grid.columns = 2
	for f in FEATURED:
		var b := Button.new()
		b.text = f[0]
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 36
		b.pressed.connect(func(): select(f[1], f[2]))
		grid.add_child(b)
	v.add_child(grid)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.size_flags_vertical = SIZE_EXPAND_FILL
	info.clip_text = true
	v.add_child(info)
	go.text = "START DRIVING"
	go.custom_minimum_size.y = 62
	go.add_theme_font_size_override("font_size", 24)
	go.pressed.connect(func(): start_requested.emit(choice()))
	v.add_child(go)
	var credit := Label.new()
	credit.text = "Map: DataMeet (boundaries CC BY 4.0, rail data), Natural Earth.\nNot affiliated with Indian Railways. Trains are approximations."
	credit.add_theme_font_size_override("font_size", 11)
	v.add_child(credit)
	train_box.item_selected.connect(func(i): coach_box.value = TrainSim.TRAINS[kinds[i]].coaches)
	train_box.select(kinds.find(last.train))
	coach_box.value = last.coaches
	from_box.item_selected.connect(func(_i): _route_changed())
	to_box.item_selected.connect(func(_i): _route_changed())
	select(last.from, last.to)

func select(a: String, b: String) -> void:
	from_box.select(codes.find(a))
	to_box.select(codes.find(b))
	_route_changed()

func choice() -> Dictionary:
	return {"from": codes[from_box.selected], "to": codes[to_box.selected],
		"train": kinds[train_box.selected], "coaches": int(coach_box.value)}

func _route_changed() -> void:
	var c := [codes[from_box.selected], codes[to_box.selected]]
	path = data.find_path(c[0], c[1])
	go.disabled = path.is_empty()
	if path.is_empty():
		info.text = "Choose two different stations."
	else:
		info.text = "%s to %s: about %d km." % [data.majors[c[0]].name, data.majors[c[1]].name, roundi(path.km)]
		if path.approx_km > 1.0:
			info.text += "\n%d km of this is an approximate link (not surveyed track)." % roundi(path.approx_km)
		info.text += "\nTap a station on the map to set From, then To."
	if view:
		view.queue_redraw()

func _draw_map() -> void:
	view.draw_rect(Rect2(Vector2.ZERO, view.size), Color(0.13, 0.25, 0.36))
	var i := 0
	for st in data.map.states:
		var col := Color.from_hsv(fmod(i * 0.137, 1.0), 0.22, 0.52 if st.name != picked_state else 0.85)
		for poly in st.polys:
			var pts := PackedVector2Array()
			for k in poly.size() - 1:
				pts.append(project(poly[k][0], poly[k][1]))
			if pts.size() > 2 and not Geometry2D.triangulate_polygon(pts).is_empty():
				view.draw_colored_polygon(pts, col)
			pts.append(pts[0])
			view.draw_polyline(pts, Color(1, 1, 1, 0.45), 1.0)
		i += 1
	for line in data.map.rivers:
		_line(line, Color(0.35, 0.65, 0.95, 0.8), 1.0)
	for e in data.map.edges:
		_line(e[2], Color(0.12, 0.12, 0.14, 0.9), 1.4)
	if not path.is_empty():
		_line(path.points, Color(1, 0.55, 0.05), 4.0)
	var font := ThemeDB.fallback_font
	var used := []
	for m in data.map.majors:
		var p := project(m.p[0], m.p[1])
		var sel: bool = m.code == codes[from_box.selected] or m.code == codes[to_box.selected]
		view.draw_circle(p, 5.0 if sel else 2.6, Color(1, 0.55, 0.05) if sel else Color.WHITE)
		if sel or (zoom > 60.0 and used.all(func(q): return q.distance_to(p) > 80.0)):
			used.append(p)
			view.draw_string_outline(font, p + Vector2(7, 4), m.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color.BLACK)
			view.draw_string(font, p + Vector2(7, 4), m.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
	if picked_state != "":
		view.draw_string(font, Vector2(16, 30), picked_state, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
	view.draw_string(font, Vector2(16, view.size.y - 14), "Drag to pan, wheel or pinch to zoom. 28 states, 8 union territories.", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.8))

func _line(line: Array, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for p in line:
		pts.append(project(p[0], p[1]))
	if pts.size() > 1:
		view.draw_polyline(pts, col, w)

func _zoom_by(f: float) -> void:
	zoom = clampf(zoom * f, 10.0, 600.0)
	view.queue_redraw()

func _pan(rel: Vector2) -> void:
	centre -= Vector2(rel.x / (zoom * 0.92), -rel.y / zoom)
	dragged += rel.length()
	view.queue_redraw()

func _map_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			touches[e.index] = e.position
		else:
			touches.erase(e.index)
	elif e is InputEventScreenDrag:
		if touches.size() == 2:
			var other: Vector2 = touches[touches.keys()[0] if touches.keys()[0] != e.index else touches.keys()[1]]
			var before: float = touches[e.index].distance_to(other)
			if before > 10.0:
				_zoom_by(e.position.distance_to(other) / before)
		touches[e.index] = e.position
	elif e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_zoom_by(1.2)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_zoom_by(1.0 / 1.2)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				dragged = 0.0
			elif dragged < 8.0:
				_tap(e.position)
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and touches.size() < 2:
		_pan(e.relative)

func _tap(pos: Vector2) -> void:
	var best := 22.0
	var hit := ""
	for m in data.map.majors:
		var d := pos.distance_to(project(m.p[0], m.p[1]))
		if d < best:
			best = d
			hit = m.code
	if hit != "":
		(from_box if pick_from else to_box).select(codes.find(hit))
		pick_from = not pick_from
		_route_changed()
		return
	picked_state = ""
	for st in data.map.states:
		for poly in st.polys:
			var pts := PackedVector2Array()
			for p in poly:
				pts.append(project(p[0], p[1]))
			if Geometry2D.is_point_in_polygon(pos, pts):
				picked_state = st.name
	view.queue_redraw()
