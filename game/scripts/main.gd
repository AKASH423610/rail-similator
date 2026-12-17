extends Node
## Entry point: swaps between the India map menu and the driving screen.

const RailData = preload("res://scripts/rail_data.gd")
const MapMenu = preload("res://scripts/map_menu.gd")
const Drive = preload("res://scripts/drive.gd")

var data := RailData.new()
var screen: Node
var last := {"from": "NDLS", "to": "AGC", "train": "express", "coaches": 10}

func _ready() -> void:
	data.load_map()
	show_menu()

func show_menu() -> void:
	_swap(MapMenu.new())
	screen.start_requested.connect(start_drive)
	screen.setup(data, last)

func start_drive(choice: Dictionary) -> void:
	last = choice
	var route = data.build_route(choice.from, choice.to)
	if route == null:
		return
	_swap(Drive.new())
	screen.quit_requested.connect(show_menu)
	screen.setup(data, route, choice)

func _swap(n: Node) -> void:
	if screen:
		screen.queue_free()
	screen = n
	add_child(n)
