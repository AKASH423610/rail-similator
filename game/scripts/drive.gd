extends Node
## Driving screen: scene, cameras, controls and HUD.

signal quit_requested

const TrainSim = preload("res://scripts/train_sim.gd")
const Operations = preload("res://scripts/operations.gd")
const World = preload("res://scripts/world.gd")
const Sound = preload("res://scripts/sound.gd")
const CAMS := ["Cab", "Chase", "Lineside", "Overhead"]
const ASPECTS := ["RED", "YELLOW", "DOUBLE YELLOW", "GREEN"]
const ASPECT_COL := [Color(1, .25, .2), Color(1, .8, .1), Color(1, .8, .1), Color(.2, 1, .4)]

var route
var data
var sim := TrainSim.new()
var ops := Operations.new()
var world := World.new()
var sound := Sound.new()
var camera := Camera3D.new()
var vehicles := []        # [node, offset from front to vehicle centre]
var cab := Node3D.new()
var cam_mode := 1
var time_scale := 1
var auto := false
var orbit := Vector2(0.55, 0.22)
var trackside_s := 0.0
var labels := {}
var last_s := 0.0
var finish_shown := false

func setup(d, r, choice: Dictionary) -> void:
	data = d
	route = r
	sim.setup(choice.train, choice.coaches)
	ops.setup(route, sim)
	last_s = sim.s
	_environment()
	add_child(world)
	world.setup(route, ops)
	add_child(sound)
	_build_train()
	camera.far = 3000.0
	camera.fov = 65.0
	add_child(camera)
	_build_hud()
	_refresh(0.0)

func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.28, 0.5, 0.82)
	sm.sky_horizon_color = Color(0.78, 0.8, 0.82)
	sm.ground_horizon_color = Color(0.7, 0.68, 0.6)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.3
	env.fog_enabled = true
	env.fog_light_color = Color(0.75, 0.77, 0.8)
	env.fog_density = 0.00035
	env.fog_sky_affect = 0.15
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 0.7
	sun.shadow_enabled = not OS.has_feature("mobile")
	sun.directional_shadow_max_distance = 150.0
	add_child(sun)

func _build_train() -> void:
	var offset := 0.0
	for i in sim.cars + 1:
		var name: String = sim.spec.loco if i == 0 else sim.spec.car
		var length: float = sim.spec.loco_len if i == 0 else sim.spec.car_len
		var mi := MeshInstance3D.new()
		mi.mesh = World.model_mesh(name)
		var holder := Node3D.new()
		holder.add_child(mi)
		# a trainset has a second driving car at the rear, facing backwards
		if sim.spec.loco == "vb_head" and i == sim.cars:
			mi.mesh = World.model_mesh("vb_head")
			mi.rotation.y = PI
		add_child(holder)
		vehicles.append([holder, offset + length * 0.5])
		offset += length
	# windscreen frame and desk, placed around the driver's eye point
	for part in [[Vector3(0, -0.85, -1.5), Vector3(3.6, 0.55, 0.5)], [Vector3(0, 1.02, -1.5), Vector3(3.6, 0.3, 0.1)],
			[Vector3(-1.45, 0.1, -1.5), Vector3(0.14, 2.0, 0.1)], [Vector3(1.45, 0.1, -1.5), Vector3(0.14, 2.0, 0.1)],
			[Vector3(-0.55, -0.55, -1.45), Vector3(0.5, 0.12, 0.3)], [Vector3(0.55, -0.55, -1.45), Vector3(0.5, 0.12, 0.3)]]:
		var b := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = part[1]
		b.mesh = box
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.09, 0.1, 0.12)
		b.material_override = m
		b.position = part[0]
		cab.add_child(b)
	add_child(cab)

func _pose(s: float) -> Transform3D:
	# position relative to the train front, which sits at the world origin
	var a: Array = route.sample(s + 7.0)
	var b: Array = route.sample(s - 7.0)
	var o: Array = route.sample(sim.s)
	var pos := Vector3((a[0] + b[0]) * 0.5 - o[0], 0.0, (a[1] + b[1]) * 0.5 - o[1])
	return Transform3D(Basis(Vector3.UP, atan2(-(a[0] - b[0]), -(a[1] - b[1]))), pos)

func _process(delta: float) -> void:
	var dt := minf(delta, 0.1) * time_scale
	while dt > 0.0001:
		var h := minf(dt, 0.1)
		if auto:
			ops.autopilot()
		ops.step(h)
		dt -= h
	_refresh(delta)

func _refresh(delta: float) -> void:
	world.update(sim.s)
	for v in vehicles:
		v[0].transform = _pose(sim.s - v[1])
	var front := _pose(sim.s - 0.1)
	var fwd := -front.basis.z
	var right := front.basis.x
	var in_cab := cam_mode == 0
	vehicles[0][0].visible = not in_cab
	cab.visible = in_cab
	cab.transform = Transform3D(front.basis, front.origin - fwd * 0.3 + Vector3(0, 3.35, 0))
	match CAMS[cam_mode]:
		"Cab":
			camera.position = front.origin - fwd * 0.3 + Vector3(0, 3.35, 0)
			camera.look_at(camera.position + fwd * 40.0 + Vector3(0, -2.0, 0))
		"Chase":
			var dir := (-fwd).rotated(Vector3.UP, orbit.x)
			camera.position = -fwd * 14.0 + dir * 32.0 * cos(orbit.y) + Vector3(0, 3.0 + 32.0 * sin(orbit.y), 0)
			camera.look_at(-fwd * 14.0 + Vector3(0, 2.0, 0))
		"Lineside":
			if sim.s - trackside_s > 90.0 + sim.total_length() * 0.3 or trackside_s - sim.s > 200.0:
				trackside_s = sim.s + 50.0
			camera.position = world.at(trackside_s, 9.0, 3.2, route.sample(sim.s)[0], route.sample(sim.s)[1])
			camera.look_at(-fwd * 20.0 + Vector3(0, 2.0, 0))
		"Overhead":
			camera.position = -fwd * 90.0 + right * 60.0 + Vector3(0, 110, 0)
			camera.look_at(-fwd * 40.0)
	sound.update(sim.v if delta > 0.0 else 0.0, sim.throttle, absf(sim.s - last_s))
	last_s = sim.s
	_update_hud()

func _label(parent: Node, size: int, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l

func _button(parent: Node, text: String, f: Callable, w := 110.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(w, 62)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(f)
	parent.add_child(b)
	return b

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var left := VBoxContainer.new()
	left.position = Vector2(18, 10)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(left)
	labels.speed = _label(left, 52)
	labels.limit = _label(left, 22)
	labels.signal = _label(left, 22)
	labels.stop = _label(left, 22)
	labels.info = _label(left, 18, Color(0.85, 0.9, 1.0))
	labels.msg = _label(root, 22, Color(1, 0.93, 0.6))
	labels.msg.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	labels.msg.offset_top = 270
	labels.msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var top := HBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	top.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top.offset_top = 12
	top.offset_right = -12
	root.add_child(top)
	labels.cam = _button(top, "Camera", next_camera)
	labels.auto = _button(top, "Autopilot", toggle_auto, 140)
	labels.time = _button(top, "Time x1", next_time)
	_button(top, "Skip ahead", skip_ahead, 130)
	_button(top, "Map", func(): quit_requested.emit(), 80)

	var bottom := HBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 14
	bottom.offset_right = -14
	bottom.offset_bottom = -14
	bottom.add_theme_constant_override("separation", 10)
	root.add_child(bottom)
	_button(bottom, "BRAKE +", brake_more, 150)
	_button(bottom, "BRAKE -", brake_less, 150)
	_button(bottom, "EMERGENCY", emergency, 150).modulate = Color(1, 0.5, 0.45)
	var mid := _label(bottom, 24)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	labels.notch = mid
	_button(bottom, "HORN", sound.sound_horn, 120)
	_button(bottom, "POWER -", power_less, 150)
	_button(bottom, "POWER +", power_more, 150)

func _update_hud() -> void:
	labels.speed.text = "%d km/h" % roundi(sim.v * 3.6)
	var lim := ops.current_limit()
	labels.limit.text = "Limit %d   (ahead %d)" % [lim, ops.limit_at(sim.s + 1200.0)]
	labels.limit.add_theme_color_override("font_color", Color(1, .35, .3) if sim.v * 3.6 > lim + 2 else Color.WHITE)
	var k := int(sim.s / Operations.BLOCK) + 1
	var a := ops.aspect(k)
	labels.signal.text = "Signal %s in %d m" % [ASPECTS[a], k * Operations.BLOCK - sim.s]
	labels.signal.add_theme_color_override("font_color", ASPECT_COL[a])
	if ops.finished or ops.next_stop >= route.stations.size():
		labels.stop.text = "Terminated"
	else:
		var st = route.stations[ops.next_stop]
		var left: float = ops.stop_point(ops.next_stop) - sim.s
		labels.stop.text = "Stop: %s  %s" % [st.name, ("%.1f km" % (left / 1000.0)) if left > 1000 else ("%d m" % left)]
		if ops.dwell > 0.0:
			labels.stop.text = "Boarding at %s: %d s" % [st.name, ceili(20.0 - ops.dwell)]
	var next := ""
	for st in route.stations:
		if st.s > sim.s:
			next = "Next: %s (%s)" % [st.name, st.code]
			break
	labels.info.text = "%s\nDistance %.1f / %.0f km   Time %02d:%02d   Score %d" % [next,
		(sim.s - ops.stop_point(0)) / 1000.0, (route.length - 2 * route.PAD) / 1000.0, int(ops.clock) / 60, int(ops.clock) % 60, ops.score]
	labels.msg.text = ops.message
	labels.notch.text = "Power %d/8    Brake %s" % [sim.throttle, "EMERG" if sim.brake == 5 else str(sim.brake) + "/4"]
	labels.auto.text = "Auto: ON" if auto else "Autopilot"
	labels.cam.text = CAMS[cam_mode]
	labels.time.text = "Time x%d" % time_scale

func power_more() -> void:
	if sim.brake > 0:
		ops.message = "Release the brake before applying power."
	else:
		sim.throttle = mini(sim.throttle + 1, 8)

func power_less() -> void:
	sim.throttle = maxi(sim.throttle - 1, 0)

func brake_more() -> void:
	sim.throttle = 0
	sim.brake = mini(sim.brake + 1, 4)

func brake_less() -> void:
	sim.brake = maxi(mini(sim.brake, 4) - 1, 0)

func emergency() -> void:
	sim.throttle = 0
	sim.brake = 5

func next_camera() -> void:
	cam_mode = (cam_mode + 1) % CAMS.size()

func toggle_auto() -> void:
	auto = not auto

func next_time() -> void:
	time_scale = {1: 4, 4: 10, 10: 1}[time_scale]

## Jump to 2.5 km before the next booked stop (long journeys).
func skip_ahead() -> void:
	if ops.finished or ops.next_stop >= route.stations.size():
		return
	var target: float = ops.stop_point(ops.next_stop) - 2500.0
	if target > sim.s + 500.0:
		ops.ahead_s += target - sim.s
		sim.s = target
		sim.v = minf(ops.limit_at(target), 80.0) / 3.6
		ops.last_block = int(target / Operations.BLOCK)
		last_s = target
		for c in world.chunks.values():
			c.node.queue_free()
		world.chunks.clear()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_W, KEY_UP: power_more()
			KEY_S, KEY_DOWN: power_less()
			KEY_D, KEY_RIGHT: brake_more()
			KEY_A, KEY_LEFT: brake_less()
			KEY_SPACE: emergency()
			KEY_H: sound.sound_horn()
			KEY_C: next_camera()
			KEY_P: toggle_auto()
			KEY_T: next_time()
			KEY_K: skip_ahead()
			KEY_ESCAPE: quit_requested.emit()
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
		orbit.x -= e.relative.x * 0.006
		orbit.y = clampf(orbit.y + e.relative.y * 0.004, 0.02, 1.3)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		quit_requested.emit()
