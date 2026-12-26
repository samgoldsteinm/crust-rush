extends Node
## Drawing the picture smaller than the window (Droid.fit_drawing, for sharp Android tablets): the menu fills the picture, a tap
## lands on the button under it, and the same for a race. CR_SCREEN_PX=0.8 CR_WIN=1752x1095 CR_PHONE_MENU=1 CR_DPR=1.1; the pictures go to T_OUT

var bad := 0


func _say(what: String, good: bool) -> void:
	print("SMALL %s: %s" % [what, "ok" if good else "BAD"])
	bad += 0 if good else 1


func _shot(n: String) -> Image:
	await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	im.save_png(OS.get_environment("T_OUT") + "/" + n + ".png")
	return im


func _ready() -> void:
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1752, 1095)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(5.0).timeout
	get_window().size = Vector2i(1752, 1095)
	await get_tree().create_timer(1.0).timeout
	var im: Image = await _shot("small_menu")
	_say("drawn %s of %s" % [im.get_size(), get_window().size], im.get_width() < get_window().size.x * 0.9)
	var m = main.menu
	m.show_modal("set")
	await get_tree().create_timer(0.6).timeout
	var b: Button = null
	for n in m.modal.find_children("*", "Button", true, false):
		if String(n.text).to_lower() == "done":
			b = n
	var at := get_viewport().get_final_transform() * b.get_global_rect().get_center()
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	_say("a tap on Done closes Settings", m.modal == null)
	main.free()
	main = load("res://scenes/main.tscn").instantiate()
	main.auto_drive = true
	add_child(main)
	await get_tree().create_timer(9.0).timeout
	im = await _shot("small_race")
	_say("the race is drawn small too", im.get_width() < get_window().size.x * 0.9)
	print("SMALL ", "PASS" if bad == 0 else "FAIL")
	get_tree().quit()
