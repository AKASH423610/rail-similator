extends SceneTree
## Renders screenshots for visual checks: godot -s shots.gd -- <outdir>
var main
var out := ""

func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0]
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func shot(name: String) -> void:
	for i in 14:
		await process_frame
	root.get_texture().get_image().save_png(out + "/" + name + ".png")
	print("saved ", name)

func drive(from: String, to: String, train: String, n: int, at_s: float, cam: int, name: String) -> void:
	main.start_drive({"from": from, "to": to, "train": train, "coaches": n})
	await process_frame
	var d = main.screen
	d.cam_mode = cam
	if at_s > 0.0:
		d.sim.s = at_s
		d.ops.ahead_s = at_s + 2400.0
		d.last_s = at_s
		for c in d.world.chunks.values():
			c.node.queue_free()
		d.world.chunks.clear()
	await shot(name)

func _run() -> void:
	await shot("menu")
	await drive("NDLS", "AGC", "express", 10, 0.0, 1, "station_chase")
	await drive("NDLS", "AGC", "express", 10, 30000.0, 0, "cab")
	await drive("NDLS", "AGC", "vb", 7, 0.0, 2, "vb_lineside")
	var r = main.data.build_route("MAS", "SBC")
	await drive("MAS", "SBC", "diesel", 8, r.rivers[0] + 60.0, 3, "bridge")
	await drive("MAQ", "MAO", "goods", 20, 60000.0, 1, "coast_goods")
	quit()
