extends Node
## Settings > Graphics > Test my phone (the owner, 2026-12-04: "add a graphics test for mobile to pick the best settings for your
## phone ... after the graphics test give me a downloadable file with the results on it that i can upload to you so you can
## attempt to optimize the issues").
##
## The computer drives your kart on the track that is loaded while the game tries six set-ups, heaviest first, measuring each
## for a few seconds: frame rate, the slowest frames, the graphics chip's and the processor's time, what is drawn and the memory
## used. On a 120 Hz screen it keeps the best-looking set-up with shadows that holds close to 120 frames a second (the owner,
## 2026-12-04: "run the game at 120fps for new phones without sacrificing quality"); failing that, the best-looking that holds a
## steady 60 (your frame-rate setting is left as it was),
## saves a results file (in the Files app: On My iPhone > Crust Rush) and shows what it found. The track is built again when the
## quality changes, so the models' detail is measured too. Stop puts everything back as it was.
## Loaded by its path (a fresh checkout has no class list yet).

var main: Node
const STEPS := [
	[2, 1.0, "Ultra · 100%"],
	[2, 0.8, "Ultra · 80%"],       # (an iPhone: under 100% is Apple's MetalFX upscaler, sharp close to the full size)
	[1, 1.0, "Balanced · 100%"],
	[1, 0.8, "Balanced · 80%"],
	[1, 0.67, "Balanced · 67%"],
	[0, 0.67, "Fast · 67%"],
]
const SETTLE := 2.5    # seconds after a change before measuring (the first frames build things)
const MEASURE := 5.0
const GOOD_AVG := 57.0
const GOOD_LOW := 50.0   # the slowest 5% of frames (the slowest 1% is mostly one-off hitches: a shader built the first time something shows)

var running := false
var last := {}           # the last test: {"text", "file", "pick", "rows", ...}
var _stop := false
var _ms: Array = []      # this step's frame times (ms)
var _gpu: Array = []
var _cpu: Array = []
var _measuring := false
var _layer: CanvasLayer = null
var _lbl: Label = null
var _goal := 60.0
var _hit := false   # the pick holds the fast screen's rate


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(dt: float) -> void:
	if not _measuring:
		return
	if main.kart != null:
		main.kart.ai["auto"] = true   # (the computer drives your kart while it measures)
	_ms.append(dt * 1000.0)
	var rid: RID = get_viewport().get_viewport_rid()
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid))


func run() -> void:
	if running:
		return
	running = true
	_stop = false
	var saved := {"q": main.quality, "res": main.res_scale, "fps": main.fps_cap}
	var map0: String = main.map_id
	var rid: RID = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	Engine.max_fps = 0
	_overlay()
	var rows: Array = []
	var built_q := -1
	var t0 := Time.get_ticks_msec()
	for i in STEPS.size():
		if _stop:
			break
		var st: Array = STEPS[i]
		_say("Testing graphics  %d of %d  ·  %s" % [i + 1, STEPS.size(), st[2]])
		main.quality = int(st[0])
		main.res_scale = float(st[1])
		if int(st[0]) != built_q:
			# the track again at this quality (its models' detail is chosen as it is built)
			await main._with_loading("Testing your phone…", map0)
			if not main.load_map(map0):
				break
			main.loading.visible = false
			main._start_race({})
			main.state = "race"
			main.race.state = "race"
			main.hud_race.visible = true
			built_q = int(st[0])
		main._apply_res()
		main._apply_quality()
		Engine.max_fps = 0
		await get_tree().create_timer(SETTLE, true, false, true).timeout
		if _stop:
			break
		_ms.clear()
		_gpu.clear()
		_cpu.clear()
		_measuring = true
		await get_tree().create_timer(MEASURE, true, false, true).timeout
		_measuring = false
		var r := _summary(_ms, _gpu, _cpu)
		r["label"] = st[2]
		r["quality"] = st[0]
		r["res"] = st[1]
		r["draw_calls"] = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		r["objects"] = Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		r["primitives"] = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		r["video_mem_mb"] = snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1)
		# (an iPhone: Metal reports no graphics-chip time and a nonsense texture figure, and a release build no RAM: left out)
		var tm := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0
		r["texture_mem_mb"] = snappedf(tm, 0.1) if tm >= 0.0 and tm < 1e6 else null
		var rm := OS.get_static_memory_usage() / 1048576.0
		r["ram_mb"] = snappedf(rm, 0.1) if rm > 0.0 else null
		if float(r["gpu_ms_avg"]) <= 0.0:
			r["gpu_ms_avg"] = null
			r["gpu_ms_p95"] = null
		r["upscaler"] = main._scaler_name()
		rows.append(r)
	RenderingServer.viewport_set_measure_render_time(rid, false)
	_measuring = false
	if _layer != null:
		_layer.queue_free()
		_layer = null
	var stopped := _stop or rows.size() < STEPS.size()
	# the pick: on a fast screen (and no lower cap), the best-looking set-up with shadows that holds close to its rate; else
	# the first (best-looking) that holds 60 steadily; none: the lightest
	var pick := -1
	var hz := DisplayServer.screen_get_refresh_rate()
	var goal := minf(hz, float(saved["fps"])) if int(saved["fps"]) > 0 else hz
	_goal = goal
	_hit = false
	if not stopped:
		if goal >= 100.0:
			for i in rows.size():
				if int(rows[i]["quality"]) >= 1 and float(rows[i]["fps_avg"]) >= goal * 0.92 and float(rows[i]["fps_low5"]) >= goal * 0.75:
					pick = i
					break
		_hit = pick >= 0
		if pick < 0:
			for i in rows.size():
				if float(rows[i]["fps_avg"]) >= GOOD_AVG and float(rows[i]["fps_low5"]) >= GOOD_LOW:
					pick = i
					break
		if pick < 0:
			pick = rows.size() - 1
	if pick >= 0:
		main.quality = int(rows[pick]["quality"])
		main.res_scale = float(rows[pick]["res"])
	else:
		main.quality = int(saved["q"])
		main.res_scale = float(saved["res"])
	main.fps_cap = int(saved["fps"])
	main._apply_display()
	main._save_settings()
	last = _report(rows, pick, stopped, map0, (Time.get_ticks_msec() - t0) / 1000.0)
	running = false
	main._to_menu("")
	main.menu.visible = true
	main.menu.show_modal("gfx")


func stop() -> void:
	_stop = true


## Check every map (the owner, 2026-12-04: "Yes to the graphics test"): the setting the test picked, driven for a few seconds on
## every race track, so a track that falls short of the screen's rate shows up (and gets lighter scenery, not a lower setting
## for every track). A separate button, so the phone can cool down after the test first.
const MAP_MEASURE := 6.0
func run_maps() -> void:
	if running:
		return
	running = true
	_stop = false
	var map0: String = main.map_id
	var rid: RID = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	_overlay()
	var hz := DisplayServer.screen_get_refresh_rate()
	var goal := minf(hz, float(main.fps_cap)) if int(main.fps_cap) > 0 else hz
	var ids: Array = []
	for m in main.maps:
		if not bool(m.get("battle", false)):
			ids.append(m)
	var rows: Array = []
	var t0 := Time.get_ticks_msec()
	for i in ids.size():
		if _stop:
			break
		var m: Dictionary = ids[i]
		_say("Checking maps  %d of %d  ·  %s" % [i + 1, ids.size(), String(m["name"])])
		await main._with_loading("Checking every map…", String(m["id"]))
		if not main.load_map(String(m["id"])):
			continue
		main.loading.visible = false
		main._start_race({})
		main.state = "race"
		main.race.state = "race"
		main.hud_race.visible = true
		main._apply_res()
		main._apply_quality()
		Engine.max_fps = 0
		await get_tree().create_timer(SETTLE, true, false, true).timeout
		if _stop:
			break
		_ms.clear()
		_gpu.clear()
		_cpu.clear()
		_measuring = true
		await get_tree().create_timer(MAP_MEASURE, true, false, true).timeout
		_measuring = false
		var r := _summary(_ms, _gpu, _cpu)
		r["label"] = String(m["name"])
		r["id"] = String(m["id"])
		r["draw_calls"] = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		r["primitives"] = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		r["short"] = float(r["fps_avg"]) < goal * 0.92 or float(r["fps_low5"]) < goal * 0.75
		rows.append(r)
	RenderingServer.viewport_set_measure_render_time(rid, false)
	_measuring = false
	if _layer != null:
		_layer.queue_free()
		_layer = null
	main._apply_display()
	_goal = goal
	last = _map_report(rows, _stop or rows.size() < ids.size(), (Time.get_ticks_msec() - t0) / 1000.0)
	running = false
	if map0 != "" and main.map_id != map0:
		main.load_map(map0)
	main._to_menu("")
	main.menu.visible = true
	main.menu.show_modal("gfx")


## What costs what (after the owner's map check, 2026-12-04, every track short of 120 fps on an iPhone 17 Pro Max and the phone's
## graphics chip giving no timings of its own): the race stops at one spot and the game switches one thing off at a time
## (shadows, scenery, karts, glow, smoothing, resolution), with the full picture measured again between each, so the phone
## warming up does not count as a saving. On Hawaiian Bay and on Bedroom Blitz (a toy room: its shadows cover the whole room).
const COST_MAPS := ["bay", "bedroom"]
const COST_SETTLE := 1.0
const COST_MEASURE := 3.0
func run_costs() -> void:
	if running:
		return
	running = true
	_stop = false
	var map0: String = main.map_id
	_overlay()
	var maps: Array = []
	var t0 := Time.get_ticks_msec()
	for id in (COST_MAPS if OS.get_environment("CR_COST_MAPS") == "" else Array(OS.get_environment("CR_COST_MAPS").split("+"))):
		if _stop:
			break
		if main._map_info(id).is_empty():
			continue
		_say("What costs what  ·  %s  ·  driving to a spot" % String(main._map_info(id)["name"]))
		await main._with_loading("Measuring what costs what…", id)
		if not main.load_map(id):
			continue
		main.loading.visible = false
		main._start_race({})
		main.state = "race"
		main.race.state = "race"
		main.hud_race.visible = true
		main._apply_res()
		main._apply_quality()
		Engine.max_fps = 0
		_measuring = false
		await get_tree().create_timer(6.0, true, false, true).timeout   # (into the race: karts round the camera, scenery ahead)
		if main.kart != null:
			main.kart.ai["auto"] = true
		get_tree().paused = true
		var rows: Array = []
		var tests := ["shadows", "scenery", "karts", "glow", "msaa", "res67"]
		var names := {"shadows": "No shadows", "scenery": "No scenery (track, hills, buildings)", "karts": "No karts, drivers, items or effects",
			"glow": "No glow", "msaa": "No edge smoothing (MSAA)", "res67": "Resolution 67%",
			"props": "No trees, bushes or rocks", "ground": "No ground, hills or buildings (trees stay)", "propsh": "Trees cast no shadow", "hud": "No race display", "post": "No final colour pass", "res50": "Resolution 50%"}
		if OS.get_environment("CR_COST_MAPS") != "":   # (over the cable: finer, for one track)
			tests = ["props", "ground", "propsh", "shadows", "karts", "hud", "post", "glow", "msaa", "res50"]
		var bases: Array = []
		bases.append(await _cost_measure())
		for k in tests:
			if _stop:
				break
			_say("What costs what  ·  %s  ·  %s" % [String(main._map_info(id)["name"]), names[k]])
			var undo: Callable = _cost_off(k)
			var off := await _cost_measure()
			undo.call()
			var base_after := await _cost_measure()
			bases.append(base_after)
			var base := (float(bases[bases.size() - 2]["ms_avg"]) + float(base_after["ms_avg"])) * 0.5
			rows.append({"what": names[k], "key": k, "base_ms": snappedf(base, 0.01), "off_ms": off["ms_avg"], "saves_ms": snappedf(base - float(off["ms_avg"]), 0.01),
				"off_fps": off["fps_avg"], "gpu_on": base_after["gpu_ms_avg"], "gpu_off": off["gpu_ms_avg"], "off_primitives": off["primitives"], "off_draws": off["draw_calls"]})
		get_tree().paused = false
		maps.append({"id": id, "name": String(main._map_info(id)["name"]), "base": bases[0], "rows": rows})
	get_tree().paused = false
	if _layer != null:
		_layer.queue_free()
		_layer = null
	main._apply_display()
	main._apply_quality()
	last = _cost_report(maps, _stop, (Time.get_ticks_msec() - t0) / 1000.0)
	running = false
	if map0 != "" and main.map_id != map0:
		main.load_map(map0)
	main._to_menu("")
	main.menu.visible = true
	main.menu.show_modal("gfx")


func _cost_measure() -> Dictionary:
	await get_tree().create_timer(COST_SETTLE, true, false, true).timeout
	_ms.clear()
	_gpu.clear()
	_cpu.clear()
	_measuring = true
	await get_tree().create_timer(COST_MEASURE, true, false, true).timeout
	_measuring = false
	var r := _summary(_ms, _gpu, _cpu)
	r["primitives"] = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	r["draw_calls"] = Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	return r


## switches one thing off; gives back what switches it on again
func _cost_off(k: String) -> Callable:
	var vp := get_viewport()
	match k:
		"shadows":
			var lights: Array = []
			for l in main.world.find_children("*", "DirectionalLight3D", true, false):
				if (l as DirectionalLight3D).shadow_enabled:
					lights.append(l)
					(l as DirectionalLight3D).shadow_enabled = false
			return func():
				for l in lights:
					if is_instance_valid(l):
						l.shadow_enabled = true
		"scenery":
			var hid: Array = []
			for c in main.world.get_children():
				if c is Node3D and not (c is Light3D) and (c as Node3D).visible:
					hid.append(c)
					(c as Node3D).visible = false
			return func():
				for c in hid:
					if is_instance_valid(c):
						c.visible = true
		"karts":
			var hid: Array = []
			var cam := vp.get_camera_3d()
			for c in main.get_children():
				if c is Node3D and c != main.world and c != cam and (c as Node3D).visible:
					hid.append(c)
					(c as Node3D).visible = false
			return func():
				for c in hid:
					if is_instance_valid(c):
						c.visible = true
		"glow":
			var was: bool = main.env.glow_enabled
			main.env.glow_enabled = false
			return func(): main.env.glow_enabled = was
		"msaa":
			var was := vp.msaa_3d
			vp.msaa_3d = Viewport.MSAA_DISABLED
			return func(): vp.msaa_3d = was
		"props", "ground":
			var hid: Array = []
			for c in main.world.get_children():
				if c is Node3D and not (c is Light3D) and (c as Node3D).visible and (String(c.name).begins_with("Props") == (k == "props")):
					hid.append(c)
					(c as Node3D).visible = false
			return func():
				for c in hid:
					if is_instance_valid(c):
						c.visible = true
		"propsh":
			var cast: Array = []
			for c in main.world.find_children("*", "MultiMeshInstance3D", true, false):
				if (c as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
					cast.append(c)
					(c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			return func():
				for c in cast:
					if is_instance_valid(c):
						c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		"hud":
			main.hud.visible = false
			return func(): main.hud.visible = true
		"post":
			var was: bool = main.post.visible
			main.post.visible = false
			return func(): main.post.visible = was
		"res67", "res50":
			var was: float = main.res_scale
			main.res_scale = 0.67 if k == "res67" else 0.5
			main._apply_res()
			return func():
				main.res_scale = was
				main._apply_res()
	return func(): pass


func _cost_report(maps: Array, stopped: bool, secs: float) -> Dictionary:
	var when := Time.get_datetime_string_from_system(false, true)
	var setup := "%s · %d%%" % [["Fast", "Balanced", "Ultra"][clampi(int(main.quality), 0, 2)], int(round(main.res_scale * 100.0))]
	var lines := PackedStringArray()
	lines.append("CRUST RUSH WHAT COSTS WHAT")
	lines.append("%s · %s · %s · %.0f s%s" % [when, Menu.build_info(), setup, secs, " · STOPPED EARLY" if stopped else ""])
	lines.append("Device: %s · %s · screen %d Hz" % [OS.get_model_name(), OS.get_name() + " " + OS.get_version(), int(DisplayServer.screen_get_refresh_rate())])
	for m in maps:
		lines.append("")
		lines.append("%s: everything on %.1f fps, %.2f ms a frame, %d triangles, %d draws" % [m["name"], m["base"]["fps_avg"], m["base"]["ms_avg"], int(m["base"]["primitives"]), int(m["base"]["draw_calls"])])
		lines.append("  %-38s %9s %9s %9s" % ["Switched off", "ms then", "saves ms", "fps then"])
		for r in m["rows"]:
			lines.append("  %-38s %9.2f %9.2f %9.1f" % [r["what"], r["off_ms"], r["saves_ms"], r["off_fps"]])
	lines.append("")
	lines.append("The screen shows a new picture every 8.3 ms at 120 Hz, so times move in steps; the full picture is measured again after each switch.")
	lines.append("")
	lines.append("--- data (for Claude) ---")
	lines.append(JSON.stringify({"kind": "costs", "when": when, "setup": setup, "seconds": secs, "stopped": stopped, "model": OS.get_model_name(), "maps": maps}, "  "))
	var text := "\n".join(lines)
	var file := _save(text, when, "crust-rush-what-costs-what")
	return {"kind": "costs", "text": text, "file": file, "pick": -1, "rows": [], "maps": maps, "stopped": stopped, "setup": setup}


func _costs_panel(v: VBoxContainer) -> Control:
	var M = main.menu
	v.add_child(M.para(("Stopped before the end. " if bool(last["stopped"]) else "") + "What each part of the picture costs your phone on %s:" % String(last["setup"]), 15.0, Color("#fff4dc"), 600.0))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, M.z(190))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", M.zi(18))
	g.add_theme_constant_override("v_separation", M.zi(4))
	for m in last["maps"]:
		g.add_child(M.label(String(m["name"]).to_upper(), M.f_bold, 11.0, Color("#c2a58c")))
		g.add_child(M.label("%d FPS" % int(round(float(m["base"]["fps_avg"]))), M.f_bold, 11.0, Color("#c2a58c")))
		g.add_child(M.label("SAVES", M.f_bold, 11.0, Color("#c2a58c")))
		for r in m["rows"]:
			g.add_child(M.label(String(r["what"]), M.f_semi, 14.0, Color("#fff4dc")))
			g.add_child(M.label("%d fps" % int(round(float(r["off_fps"]))), M.f_semi, 14.0, Color("#fff4dc")))
			g.add_child(M.label("%.1f ms" % float(r["saves_ms"]), M.f_semi, 14.0, Color("#f7c948")))
	sc.add_child(g)
	v.add_child(sc)
	var where := "Results saved: %s > " % ("Files app > Documents" if Droid.on() else "Files app > On My iPhone > Crust Rush") + String(last["file"]).get_file() if String(last["file"]) != "" else "The results file could not be saved; use Copy results."
	if not OS.has_feature("mobile") and String(last["file"]) != "":
		where = "Results saved: " + String(last["file"])
	v.add_child(M.para(where + " Send it to Claude.", 13.0, Color("#c2a58c"), 600.0))
	var row: HBoxContainer = M.hbox(10)
	var cp: Button = M.button("Copy results", "ghost", 15.0, Vector4(16, 10, 16, 10))
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(String(last["text"]))
		cp.text = "Copied")
	row.add_child(cp)
	row.add_child(_maps_button())
	row.add_child(_costs_button())
	v.add_child(row)
	return v


func _costs_button() -> Button:
	var M = main.menu
	var b: Button = M.button("What costs what", "ghost", 15.0, Vector4(16, 10, 16, 10))
	b.pressed.connect(func():
		M.close_modal()
		run_costs())
	return b


func _map_report(rows: Array, stopped: bool, secs: float) -> Dictionary:
	var when := Time.get_datetime_string_from_system(false, true)
	var setup := "%s · %d%%" % [["Fast", "Balanced", "Ultra"][clampi(int(main.quality), 0, 2)], int(round(main.res_scale * 100.0))]
	var lines := PackedStringArray()
	lines.append("CRUST RUSH MAP CHECK")
	lines.append("%s · %s · %s · goal %d fps · %.0f s%s" % [when, Menu.build_info(), setup, int(_goal), secs, " · STOPPED EARLY" if stopped else ""])
	lines.append("Device: %s · %s · screen %d Hz" % [OS.get_model_name(), OS.get_name() + " " + OS.get_version(), int(DisplayServer.screen_get_refresh_rate())])
	lines.append("")
	lines.append("%-22s %6s %6s %7s %7s %6s %10s" % ["Map", "fps", "5%low", "ms p50", "ms p95", "draws", "triangles"])
	var short := 0
	for r in rows:
		lines.append("%-22s %6.1f %6.1f %7.2f %7.2f %6d %10d%s" % [String(r["label"]), r["fps_avg"], r["fps_low5"], r["ms_p50"], r["ms_p95"], int(r["draw_calls"]), int(r["primitives"]), "   <- short of the goal" if r["short"] else ""])
		short += 1 if r["short"] else 0
	lines.append("")
	lines.append("%d of %d maps fall short of %d fps." % [short, rows.size(), int(_goal)] if short > 0 else "Every map holds about %d fps." % int(_goal))
	lines.append("")
	lines.append("--- data (for Claude) ---")
	lines.append(JSON.stringify({"kind": "maps", "when": when, "setup": setup, "goal": _goal, "seconds": secs, "stopped": stopped, "model": OS.get_model_name(), "rows": rows}, "  "))
	var text := "\n".join(lines)
	var file := _save(text, when, "crust-rush-map-check")
	return {"kind": "maps", "text": text, "file": file, "pick": -1, "rows": rows, "stopped": stopped, "setup": setup, "short": short}


static func _pct(a: Array, p: float) -> float:
	if a.is_empty():
		return 0.0
	var s := a.duplicate()
	s.sort()
	return float(s[clampi(int(round((s.size() - 1) * p)), 0, s.size() - 1)])


static func _avg(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var t := 0.0
	for v in a:
		t += float(v)
	return t / a.size()


func _summary(ms: Array, gpu: Array, cpu: Array) -> Dictionary:
	var tot := 0.0
	for v in ms:
		tot += float(v)
	var worst := ms.duplicate()
	worst.sort()
	worst.reverse()
	var n1 := maxi(1, int(ms.size() * 0.01))
	var w1 := _avg(worst.slice(0, n1))
	var n5 := maxi(1, int(ms.size() * 0.05))
	var w5 := _avg(worst.slice(0, n5))
	return {
		"frames": ms.size(),
		"fps_avg": snappedf(ms.size() / maxf(0.001, tot / 1000.0), 0.1),
		"fps_low1": snappedf(1000.0 / maxf(0.001, w1), 0.1),
		"fps_low5": snappedf(1000.0 / maxf(0.001, w5), 0.1),
		"ms_avg": snappedf(_avg(ms), 0.01),
		"ms_p50": snappedf(_pct(ms, 0.5), 0.01),
		"ms_p95": snappedf(_pct(ms, 0.95), 0.01),
		"ms_p99": snappedf(_pct(ms, 0.99), 0.01),
		"ms_max": snappedf(_pct(ms, 1.0), 0.01),
		"gpu_ms_avg": snappedf(_avg(gpu), 0.01),
		"gpu_ms_p95": snappedf(_pct(gpu, 0.95), 0.01),
		"cpu_ms_avg": snappedf(_avg(cpu), 0.01),
		"cpu_ms_p95": snappedf(_pct(cpu, 0.95), 0.01),
		"over_16ms": ms.filter(func(v): return float(v) > 16.7).size(),
		"over_33ms": ms.filter(func(v): return float(v) > 33.4).size(),
	}


func _report(rows: Array, pick: int, stopped: bool, map0: String, secs: float) -> Dictionary:
	var dev := {
		"model": OS.get_model_name(),
		"os": OS.get_name() + " " + OS.get_version(),
		"cpu": OS.get_processor_name(),
		"cores": OS.get_processor_count(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
		"renderer": RenderingServer.get_current_rendering_method() + " / " + RenderingServer.get_current_rendering_driver_name(),
		"ram_gb": snappedf(Droid.memory_gb(), 0.1),
		"screen": "%dx%d @ %d Hz" % [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y, int(DisplayServer.screen_get_refresh_rate())],
		"window": "%dx%d" % [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"scale": Droid.scale(),
		"phone_tier": main.phone_tier(),
	}
	var build := Menu.build_info()
	var when := Time.get_datetime_string_from_system(false, true)
	var lines := PackedStringArray()
	lines.append("CRUST RUSH GRAPHICS TEST")
	lines.append("%s · %s · track %s · %.0f s%s" % [when, build, map0, secs, " · STOPPED EARLY" if stopped else ""])
	lines.append("")
	lines.append("Device: %s · %s · %s (%d cores) · %s %s · %s · %.1f GB · screen %s · window %s · scale %.1f · tier %d" % [dev["model"], dev["os"], dev["cpu"], dev["cores"], dev["gpu_vendor"], dev["gpu"], dev["renderer"], dev["ram_gb"], dev["screen"], dev["window"], dev["scale"], dev["phone_tier"]])
	lines.append("")
	lines.append("%-17s %6s %6s %6s %7s %7s %7s %7s %6s %7s %7s %9s" % ["Set-up", "fps", "1%low", "5%low", "ms p50", "ms p95", "GPU ms", "CPU ms", "draws", "VRAM MB", "RAM MB", "upscaler"])
	var nf := func(v, f: String) -> String: return "–" if v == null else (f % float(v))
	for i in rows.size():
		var r: Dictionary = rows[i]
		lines.append("%-17s %6.1f %6.1f %6.1f %7.2f %7.2f %7s %7.2f %6d %7.1f %7s %9s%s" % [String(r["label"]).replace("·", "-"), r["fps_avg"], r["fps_low1"], r["fps_low5"], r["ms_p50"], r["ms_p95"], nf.call(r["gpu_ms_avg"], "%.2f"), r["cpu_ms_avg"], int(r["draw_calls"]), r["video_mem_mb"], nf.call(r["ram_mb"], "%.1f"), String(r.get("upscaler", "")), "   <- picked" if i == pick else ""])
	lines.append("")
	if pick >= 0:
		var hit := _hit
		lines.append("Picked: %s, %s (frame rate setting left as it was)." % [rows[pick]["label"], ("holds about %d fps" % int(_goal)) if hit and _goal >= 100.0 else ("nothing held %d fps with shadows: the best at 60" % int(_goal) if _goal >= 100.0 else "holds 60 fps")])
		lines.append("The phone warms as the test goes on, and a warm phone slows down: the later set-ups are measured a little hot.")
	else:
		lines.append("Stopped before the end: your settings are as they were.")
	var data := {"when": when, "build": build, "track": map0, "seconds": secs, "stopped": stopped, "device": dev, "rows": rows, "pick": pick}
	lines.append("")
	lines.append("--- data (for Claude) ---")
	lines.append(JSON.stringify(data, "  "))
	var text := "\n".join(lines)
	var file := _save(text, when, "crust-rush-graphics-test")
	return {"text": text, "file": file, "pick": pick, "rows": rows, "stopped": stopped}


## the results file: in the app's Documents folder, which the Files app shows (On My iPhone > Crust Rush); CR_GFX_DIR for the tests
func _save(text: String, when: String, prefix: String) -> String:
	var dir := OS.get_environment("CR_GFX_DIR")
	if dir == "":
		dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS) if OS.has_feature("mobile") else ""
	if dir == "":
		dir = OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := when.replace("-", "").replace(":", "").replace(" ", "-").left(13)
	var path := dir.path_join("%s-%s.txt" % [prefix, stamp])
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(text)
	f.close()
	return path


func _overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 95
	add_child(_layer)
	var M = main.menu
	var pc: PanelContainer = M.panel(M.glass(14.0, Vector4(16, 8, 10, 8)))
	pc.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.position.y = M.z(70)
	var h: HBoxContainer = M.hbox(12)
	pc.add_child(h)
	_lbl = M.label("Testing graphics", M.f_bold, 15.0, Color("#fff4dc"))
	_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(_lbl)
	var b: Button = M.button("Stop", "ghost", 14.0, Vector4(14, 6, 14, 6))
	b.pressed.connect(stop)
	h.add_child(b)
	_layer.add_child(pc)


func _say(t: String) -> void:
	if _lbl != null:
		_lbl.text = t


## Settings' row: what the test does, and the last result
func settings_row() -> Control:
	var M = main.menu
	var cr: HBoxContainer = M.hbox(20)
	var cv: VBoxContainer = M.vbox(2)
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cv.add_child(M.label("Test my phone", M.f_bold, 16.0, Color("#fff4dc")))
	var d := "About a minute: the computer drives while the game tries each quality and resolution, then keeps the best that runs smoothly and saves a results file."
	if not last.is_empty() and int(last.get("pick", -1)) >= 0:
		d += " Last test picked " + String(last["rows"][int(last["pick"])]["label"]) + "."
	cv.add_child(M.para(d, 13.0, Color("#c2a58c"), 420.0))
	cr.add_child(cv)
	var b: Button = M.button("Run test", "cta", 14.0, Vector4(16, 8, 16, 8))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(run)
	var bx: VBoxContainer = M.vbox(6)
	bx.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bx.add_child(b)
	var bm: Button = M.button("Check every map", "ghost", 13.0, Vector4(12, 6, 12, 6))
	bm.pressed.connect(run_maps)
	bx.add_child(bm)
	var bc: Button = M.button("What costs what", "ghost", 13.0, Vector4(12, 6, 12, 6))
	bc.pressed.connect(run_costs)
	bx.add_child(bc)
	cr.add_child(bx)
	return cr


## the results window
func results_panel() -> Control:
	var M = main.menu
	var v: VBoxContainer = M.vbox(10)
	if last.is_empty():
		v.add_child(M.para("No test yet.", 15.0, Color("#c2a58c"), 520.0))
		return v
	var rows: Array = last["rows"]
	var pick := int(last["pick"])
	if String(last.get("kind", "")) == "maps":
		return _maps_panel(v)
	if String(last.get("kind", "")) == "costs":
		return _costs_panel(v)
	var head := "Stopped before the end: your settings are as they were." if pick < 0 else ("Your phone runs best on %s. That is set now; change anything in Settings > Graphics." % String(rows[pick]["label"]))
	v.add_child(M.para(head, 15.0, Color("#fff4dc"), 600.0))
	var g := GridContainer.new()
	g.columns = 5
	g.add_theme_constant_override("h_separation", M.zi(18))
	g.add_theme_constant_override("v_separation", M.zi(4))
	for t in ["Set-up", "Frame rate", "Slowest 5%", "Middle frame", ""]:
		g.add_child(M.label(t.to_upper(), M.f_bold, 11.0, Color("#c2a58c")))
	for i in rows.size():
		var r: Dictionary = rows[i]
		var col := Color("#f7c948") if i == pick else Color("#fff4dc")
		g.add_child(M.label(String(r["label"]), M.f_semi, 14.0, col))
		g.add_child(M.label("%d fps" % int(round(float(r["fps_avg"]))), M.f_semi, 14.0, col))
		g.add_child(M.label("%d fps" % int(round(float(r["fps_low5"]))), M.f_semi, 14.0, col))
		g.add_child(M.label("%.1f ms" % float(r["ms_p50"]), M.f_semi, 14.0, col))   # (Metal gives no graphics-chip time)
		g.add_child(M.label("✓ picked" if i == pick else "", M.f_bold, 13.0, Color("#7fe07a")))
	v.add_child(g)
	var where := "Results saved: %s > " % ("Files app > Documents" if Droid.on() else "Files app > On My iPhone > Crust Rush") + String(last["file"]).get_file() if String(last["file"]) != "" else "The results file could not be saved; use Copy results."
	if not OS.has_feature("mobile") and String(last["file"]) != "":
		where = "Results saved: " + String(last["file"])
	v.add_child(M.para(where + " Send it to Claude to tune the game for your phone.", 13.0, Color("#c2a58c"), 600.0))
	var row: HBoxContainer = M.hbox(10)
	var cp: Button = M.button("Copy results", "ghost", 15.0, Vector4(16, 10, 16, 10))
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(String(last["text"]))
		cp.text = "Copied")
	row.add_child(cp)
	var again: Button = M.button("Test again", "ghost", 15.0, Vector4(16, 10, 16, 10))
	again.pressed.connect(func():
		M.close_modal()
		run())
	row.add_child(again)
	if pick >= 0:
		row.add_child(_maps_button())
	v.add_child(row)
	if pick >= 0:
		v.add_child(M.para("Check every map drives a few seconds on each track at this setting (a few minutes). Let the phone cool for a minute first.", 13.0, Color("#c2a58c"), 600.0))
	return v


func _maps_button() -> Button:
	var M = main.menu
	var b: Button = M.button("Check every map", "cta", 15.0, Vector4(16, 10, 16, 10))
	b.pressed.connect(func():
		M.close_modal()
		run_maps())
	return b


func _maps_panel(v: VBoxContainer) -> Control:
	var M = main.menu
	var rows: Array = last["rows"]
	var short := int(last.get("short", 0))
	var head := ("Every map holds about %d fps on %s." % [int(_goal), String(last["setup"])]) if short == 0 else ("%d of %d maps fall short of %d fps on %s (in red)." % [short, rows.size(), int(_goal), String(last["setup"])])
	if bool(last["stopped"]):
		head = "Stopped before the end. " + head
	v.add_child(M.para(head, 15.0, Color("#fff4dc"), 600.0))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, M.z(190))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", M.zi(18))
	g.add_theme_constant_override("v_separation", M.zi(4))
	for t in ["Map", "Frame rate", "Slowest 5%", "Middle frame"]:
		g.add_child(M.label(t.to_upper(), M.f_bold, 11.0, Color("#c2a58c")))
	for r in rows:
		var col := Color("#ff7a6b") if r["short"] else Color("#fff4dc")
		g.add_child(M.label(String(r["label"]), M.f_semi, 14.0, col))
		g.add_child(M.label("%d fps" % int(round(float(r["fps_avg"]))), M.f_semi, 14.0, col))
		g.add_child(M.label("%d fps" % int(round(float(r["fps_low5"]))), M.f_semi, 14.0, col))
		g.add_child(M.label("%.1f ms" % float(r["ms_p50"]), M.f_semi, 14.0, col))
	sc.add_child(g)
	v.add_child(sc)
	var where := "Results saved: %s > " % ("Files app > Documents" if Droid.on() else "Files app > On My iPhone > Crust Rush") + String(last["file"]).get_file() if String(last["file"]) != "" else "The results file could not be saved; use Copy results."
	if not OS.has_feature("mobile") and String(last["file"]) != "":
		where = "Results saved: " + String(last["file"])
	v.add_child(M.para(where + " Send it to Claude to fix the slow maps.", 13.0, Color("#c2a58c"), 600.0))
	var row: HBoxContainer = M.hbox(10)
	var cp: Button = M.button("Copy results", "ghost", 15.0, Vector4(16, 10, 16, 10))
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(String(last["text"]))
		cp.text = "Copied")
	row.add_child(cp)
	var again: Button = M.button("Test graphics again", "ghost", 15.0, Vector4(16, 10, 16, 10))
	again.pressed.connect(func():
		M.close_modal()
		run())
	row.add_child(again)
	row.add_child(_maps_button())
	row.add_child(_costs_button())
	v.add_child(row)
	return v
