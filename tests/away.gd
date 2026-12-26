extends Node
## Leaving in the middle of a cup, the device closing the game, and "Carry on?" at the next start (scripts/main.gd _away_*).
var fails := 0


func _ok(what: String, good: bool) -> void:
	print("AWAY %s %s" % ["ok  " if good else "FAIL", what])
	if not good:
		fails += 1


func _up() -> Node:
	var m: Node = load("res://scenes/main.tscn").instantiate()
	add_child(m)
	for i in 400:
		await get_tree().process_frame
		if m.state == "menu" and m.menu != null and m.menu.visible:
			break
	for i in 10:
		await get_tree().process_frame
	return m


func _ready() -> void:
	var m := await _up()
	m._away_forget()
	_ok("nothing offered after an ordinary start", m.away_ui == null)
	m.sel["mode"] = "gp"
	m.sel["players"] = 1
	var ts := ["bedroom", "backyard", "kitchen", "garage"]
	m.gp = {"cup": 4, "race": 1, "pts": [3, 22, 0, 0, 0, 0, 0, 0], "tracks": ts, "scored": true}
	m._start_race({})
	await get_tree().process_frame
	m.gp["scored"] = false
	m.notification(NOTIFICATION_APPLICATION_PAUSED)
	_ok("leaving pauses the race", m.paused)
	_ok("leaving writes it down", FileAccess.file_exists(m.AWAY))
	m.notification(NOTIFICATION_APPLICATION_RESUMED)
	_ok("coming back throws the note away", not FileAccess.file_exists(m.AWAY))
	m.notification(NOTIFICATION_APPLICATION_PAUSED)
	m.queue_free()
	for i in 5:
		await get_tree().process_frame
	m = await _up()
	_ok("the next start offers to carry on", m.away_ui != null)
	if m.away_ui != null:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/menu"))
		if DisplayServer.get_name() != "headless":
			for i in 40:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://build/menu/%saway.png" % OS.get_environment("T_PRE"))
		for b in m.away_ui.find_children("*", "Button", true, false):
			if (b as Button).text.to_lower() == "carry on":
				(b as Button).pressed.emit()
		for i in 900:
			await get_tree().process_frame
			if m.state in ["race", "countdown"] and m.map_id == "backyard" and not m.loading.visible:
				break
		_ok("on race 2's track, in the cup, with the points", m.map_id == "backyard" and int(m.gp.get("race", -1)) == 1 and int(m.gp["pts"][1]) == 22 and m.state in ["race", "countdown"])
	_ok("offered once", not FileAccess.file_exists(m.AWAY))
	print("AWAY PASS" if fails == 0 else "AWAY FAIL %d" % fails)
	get_tree().quit()
