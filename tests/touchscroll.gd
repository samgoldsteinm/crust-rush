extends Node
## Finger scrolling in the garage list, as an iPhone sends it: touch events only (the engine makes the mouse ones).
## Logs the list's scroll each frame and whether anything got picked.

var main: Node
var f := 0
var plan: Array = []   # [frame, kind, pos]
var log_rows: Array = []
var last_list: Object = null
var _last := ""

func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)

func _win(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p

func _touch(pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = _win(pos)
	e.pressed = pressed
	Input.parse_input_event(e)

func _drag(pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = _win(pos)
	e.relative = rel * get_viewport().get_final_transform().get_scale()
	e.screen_relative = e.relative
	Input.parse_input_event(e)

func _process(_dt: float) -> void:
	f += 1
	var m = main.menu
	if f == 10:
		m.g_tab = String(OS.get_environment("CR_TAB")) if OS.get_environment("CR_TAB") != "" else "car"
		m.open("garage")
	if f < 30:
		return
	var sc: ScrollContainer = m._g_list
	if sc != last_list:
		print("F%d LIST REBUILT" % f)
		last_list = sc
	if f == 30:
		print("touchscreen=", DisplayServer.is_touchscreen_available(), " emu_mouse=", ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch"))
		var r := sc.get_global_rect()
		print("list rect ", r, " max ", sc.get_v_scroll_bar().max_value, " build ", m.build)
		# scroll 1: finger down on a card, up by 300 px over 20 frames, let go
		var start := Vector2(r.position.x + r.size.x * 0.3, r.position.y + r.size.y * 0.75)
		var p := start
		plan.append([31, "down", p])
		for i in 20:
			var np := p + Vector2(0, -15)
			plan.append([33 + i, "drag", np, np - p])
			p = np
		plan.append([54, "up", p])
		# scroll 2 later: down by 200
		var p2 := Vector2(r.position.x + r.size.x * 0.6, r.position.y + r.size.y * 0.3)
		plan.append([120, "down", p2])
		for i in 10:
			var np2 := p2 + Vector2(0, 20)
			plan.append([122 + i, "drag", np2, np2 - p2])
			p2 = np2
		plan.append([133, "up", p2])
		# a fast flick up: 4 big moves, let go while moving
		var p3 := Vector2(r.position.x + r.size.x * 0.8, r.position.y + r.size.y * 0.8)
		plan.append([160, "down", p3])
		for i in 4:
			var np3 := p3 + Vector2(0, -45)
			plan.append([161 + i, "drag", np3, np3 - p3])
			p3 = np3
		plan.append([165, "up", p3])
		# while it's still gliding: a tap stops it and picks nothing
		var pg := Vector2(r.position.x + r.size.x * 0.4, r.position.y + r.size.y * 0.4)
		plan.append([170, "down", pg])
		plan.append([172, "up", pg])
		# a plain tap with a little finger wobble (3 px): this one should pick
		var tp := Vector2(r.position.x + r.size.x * 0.4, r.position.y + r.size.y * 0.5)
		plan.append([230, "down", tp])
		plan.append([232, "drag", tp + Vector2(2, 2), Vector2(2, 2)])
		plan.append([234, "up", tp + Vector2(2, 2)])
		# a short scroll (14 px) on a card: no pick
		var p4 := Vector2(r.position.x + r.size.x * 0.15, r.position.y + r.size.y * 0.6)
		plan.append([280, "down", p4])
		plan.append([282, "drag", p4 + Vector2(0, 7), Vector2(0, 7)])
		plan.append([283, "drag", p4 + Vector2(0, 14), Vector2(0, 7)])
		plan.append([285, "up", p4 + Vector2(0, 14)])
	for s in plan:
		if int(s[0]) == f:
			match String(s[1]):
				"down": _touch(s[2], true)
				"up": _touch(s[2], false)
				"drag": _drag(s[2], s[3])
			print("F%d %s %s" % [f, s[1], s[2]])
	if is_instance_valid(sc):
		var fo := get_viewport().gui_get_focus_owner()
		var row := "scroll=%d focus=%s b=%s fy=%d list=%s" % [sc.scroll_vertical, (String(fo.get_meta("gkey")) if fo != null and fo.has_meta("gkey") else "-"), str(m.build["b"]) + "/" + str(m.build.get("t","")), (int(fo.get_global_rect().position.y) if fo != null else -1), str(sc.get_global_rect())]
		if row != _last:
			print("F%d %s" % [f, row])
			_last = row
	if OS.get_environment("CR_SHOTS") != "" and f in [45, 171, 233, 234, 235, 236, 237]:
		RenderingServer.frame_post_draw.connect(func():
			get_viewport().get_texture().get_image().save_png(OS.get_environment("CR_SHOTS") + "/ts_%d.png" % f), CONNECT_ONE_SHOT)
	if f == 330:
		get_tree().quit()
