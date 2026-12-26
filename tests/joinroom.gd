extends Node
## A second player for a room that is already open (hosted on a phone, a tablet or a browser): joins it by its code, taps Ready at
## once and drives by itself. CR_ROOM=<code>, T_FOR=<seconds> (default 90). Uses the real room service, so nothing runs it by itself.
## Prints "ROOM" lines (the state, both karts, the round trip) and "ROOM PASS" when a race ran with both karts moving.

var main: Node
var t := 0.0
var nxt := 0.0
var seen := {}
var far := 0.0


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(2.0).timeout
	main.web.join(OS.get_environment("CR_ROOM"), "PC test")


func _process(dt: float) -> void:
	t += dt
	var w = main.web
	if w == null:
		return
	if w.role == "guest" and not w.chan.is_empty() and not w.ready_ and main.state != "race":
		main.auto_drive = true
		w.set_ready(true)
	if main.race != null and main.state == "race":
		for k in main.race.karts:
			var p := Vector2(k.x, k.y)
			if seen.has(k.racer_name):
				seen[k.racer_name][1] += p.distance_to(seen[k.racer_name][0])
				seen[k.racer_name][0] = p
			else:
				seen[k.racer_name] = [p, 0.0]
	if t > nxt:
		nxt = t + 5.0
		var o := []
		for n in seen:
			o.append("%s %d" % [n, int(seen[n][1])])
		print("ROOM %.0f s: role %s, state %s, map %s, players %s, moved %s" % [t, w.role, main.state, main.map_id, w.pl.map(func(p): return p.get("name", "?")), o])
	if t > (float(OS.get_environment("T_FOR")) if OS.get_environment("T_FOR") != "" else 90.0):
		var n := 0
		for k in seen:
			n += 1 if seen[k][1] > 500.0 else 0
		print("ROOM ", "PASS" if n >= 2 else "FAIL", " ", n, " karts moving")
		w.leave()
		await get_tree().create_timer(1.0).timeout
		get_tree().quit(0 if n >= 2 else 1)
