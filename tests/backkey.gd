extends Node
## Android's Back: closes Settings, goes back from the driver screen, stays on the home screen, and pauses and resumes a race.

func _back(main) -> void:
	main._notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await get_tree().process_frame
	main._notification(NOTIFICATION_WM_GO_BACK_REQUEST)   # (a phone's Back key comes twice, a frame apart)
	await get_tree().create_timer(0.4).timeout


func _ready() -> void:
	var ok := []
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(1.0).timeout
	var m = main.menu
	m.show_modal("set")
	await get_tree().process_frame
	await _back(main)
	ok.append(["closes settings", m.modal == null and m.cur == "home"])
	m.open("driver")
	await _back(main)
	ok.append(["driver to home", m.cur == "home"])
	await _back(main)
	ok.append(["stays on home", m.cur == "home" and m.modal == null and m.visible])
	main.free()
	main = load("res://scenes/main.tscn").instantiate()
	main.skip_menu = true
	add_child(main)
	await get_tree().create_timer(1.0).timeout
	await _back(main)
	ok.append(["pauses", main.paused and main.panel_pause.visible])
	await _back(main)
	ok.append(["resumes", not main.paused and not main.panel_pause.visible])
	var bad := 0
	for r in ok:
		print("BACK %s: %s" % [r[0], "ok" if r[1] else "BAD"])
		bad += 0 if r[1] else 1
	print("BACK ", "PASS" if bad == 0 else "FAIL")
	get_tree().quit()
