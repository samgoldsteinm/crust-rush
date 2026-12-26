class_name Droid
extends RefCounted
## The Android side of the phone game (built by .github/workflows/android.yml): how hot the phone is, and leaving the game with
## the Back button. Everything here does nothing on the iPhone and the PC.

static var _heat := 0
static var _heat_at := -100000
static var _power: Object = null


static func on() -> bool:
	return OS.get_name() == "Android"


static func _rt() -> Object:
	return Engine.get_singleton("AndroidRuntime") if on() and Engine.has_singleton("AndroidRuntime") else null


## the phone's heat on the iPhone's scale (CR_THERMAL): 0 fine, 1 warm, 2 hot. Android 10 and later say; 0 on older ones.
## Asked every five seconds. Android's own steps: 2 is "moderate", 3 "severe" and up
static func heat() -> int:
	var now := Time.get_ticks_msec()
	if now - _heat_at < 5000:
		return _heat
	_heat_at = now
	if _power == null:
		var rt := _rt()
		if rt == null:
			return 0
		var ctx = rt.getApplicationContext()
		_power = ctx.getSystemService("power") if ctx != null else null
	if _power != null and _power.has_java_method("getCurrentThermalStatus"):
		_heat = clampi(int(_power.getCurrentThermalStatus()) - 1, 0, 2)
	return _heat


## a headset button's press for the music app that played last: 85 play / pause, 87 next, 88 previous (KeyEvent.KEYCODE_MEDIA_...)
static func can_media() -> bool:
	return on() or OS.get_environment("CR_MEDIA_FAKE") == "1"


static func media_key(code: int) -> void:
	var rt := _rt()
	var ke = JavaClassWrapper.wrap("android.view.KeyEvent") if rt != null else null
	var ctx = rt.getApplicationContext() if rt != null else null
	var am = ctx.getSystemService("audio") if ctx != null else null
	if ke == null or am == null:
		return
	for act in [0, 1]:   # (down, up)
		am.dispatchMediaKeyEvent(ke.KeyEvent(act, code))
	say("music key %d" % code)


## to the phone's home screen, with the game left open behind it (what Back does on an app's first screen)
static func leave() -> void:
	var rt := _rt()
	var act = rt.getActivity() if rt != null else null
	if act != null:
		act.moveTaskToBack(true)


## how many of the screen's pixels make one point. Android's own answer is rounded to 2, 3 or 4 (2 on a phone that is really
## 2.6, which drew the race's display too small), so there it's worked out from the dots per inch
static func scale() -> float:
	return DisplayServer.screen_get_dpi() / 160.0 if on() else DisplayServer.screen_get_scale()


## a line in Android's log on how starting up is going (tools/android_check.sh reads it)
static func say(t: String) -> void:
	if on():
		print("ANDROID ", t)


## an Android device's first 3D resolution, from how many pixels its screen has: about 1.5 million drawn (1.1 on a weaker one).
## A share alone won't do: 75% of a 1080 x 2400 phone is 1.5 million, but of a 3504 x 2190 tablet (the owner's Lenovo Idea Tab
## Pro Gen 2) 4.3 million, more than an iPhone 17 Pro Max draws at 100%. Settings > Test my phone finds the best for each
static func first_res(screen: Vector2i, tier: int) -> float:
	var px := maxf(1.0, float(screen.x) * float(screen.y)) * pow(draw_share(screen), 2.0)
	return clampf(snappedf(sqrt((1.5e6 if tier >= 1 else 1.1e6) / px), 0.05), 0.5, 1.0)


## a frame of a race that took over a tenth of a second, in Android's log with what the drawing server built meanwhile (graphics
## programs: each new kind of surface or drawing size needs its own the first time) and what the game's own code took
static var _hx_at := 0
static var _hx_t := 0.0
static var _hx_n := 0


static func _built() -> int:
	var n := 0
	for k in [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW]:
		n += RenderingServer.get_rendering_info(k)
	return n


static func watch(dt: float, racing: bool, where: String) -> void:
	if not on() and OS.get_environment("CR_HITCH") == "":
		return
	var now := Time.get_ticks_usec()
	var ms := (now - _hx_at) / 1000.0
	_hx_at = now
	_hx_t += dt
	if racing and ms > 100.0 and ms < 20000.0:
		print("ANDROID slow frame: %d ms, %s, %d programs built, game code %.0f ms, physics %.0f ms" % [int(ms), where, _built() - _hx_n, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
		_hx_t = 1.0
	if _hx_t >= 0.5:
		_hx_t = 0.0
		_hx_n = _built()


## the phone's memory in GB (Godot answers -1 on Android, so the system is asked: its number of memory pages times their size)
static func memory_gb() -> float:
	if not on():
		return float(OS.get_memory_info().get("physical", 0)) / 1073741824.0
	if _mem < 0.0:
		_mem = 0.0
		var c = JavaClassWrapper.wrap("android.system.Os")
		if c != null:
			_mem = float(c.sysconf(98)) * float(c.sysconf(39)) / 1073741824.0   # (_SC_PHYS_PAGES, _SC_PAGESIZE)
	return _mem


static var _mem := -1.0


## tests on a real device: `adb shell setprop debug.crustrush CR_SCREEN_PX=2.4,CR_STEADY=0` before the game starts sets these (only
## these; the setting is gone when the device restarts)
static func test_args() -> void:
	if not on():
		return
	var got := []
	OS.execute("/system/bin/getprop", ["debug.crustrush"], got)
	for a in "".join(got).strip_edges().split(",", false):
		var k := a.get_slice("=", 0)
		if a.contains("=") and k in ["CR_SCREEN_PX", "CR_STEADY", "CR_RES", "CR_QUALITY", "CR_COST_MAPS", "CR_NO", "CR_MEDIA_KEY"]:
			OS.set_environment(k, a.get_slice("=", 1))
			say("test setting " + a)
	if OS.get_environment("CR_MEDIA_KEY") != "":   # (127, "pause", tries the way there without starting anybody's music)
		media_key(int(OS.get_environment("CR_MEDIA_KEY")))


## A sharp tablet's screen has more pixels than its graphics chip can fill: the owner's Lenovo Idea Tab Pro Gen 2 has 7.7 million
## (twice an iPhone 17 Pro Max's), and with the race's display, the final colour pass and the menus' glass drawn at all of them a
## race ran at 26 to 41 frames a second even on Fast (2026-12-26). It also cures that chip's scrambled bands (below): they came
## with 3.6 million pixels, not with 2.6. Above SCREEN_PX the whole picture is drawn at a share of the
## screen's size and the screen's own last step stretches it. Only the drawing server is told: every place and touch in the game
## stays in the window's own size. CR_SCREEN_PX (millions) tries another limit
const SCREEN_PX := 2.5e6


static func draw_share(screen: Vector2i) -> float:
	var e := OS.get_environment("CR_SCREEN_PX")
	if not on() and e == "":
		return 1.0
	var most := float(e) * 1e6 if e != "" else SCREEN_PX
	return minf(1.0, sqrt(most / maxf(1.0, float(screen.x) * float(screen.y))))


## after every change of the window's size (Godot sets its own size then), and once at the start
static func fit_drawing(vp: Viewport) -> void:
	var win := vp as Window
	if win == null or DisplayServer.get_name() == "headless":
		return
	var k := draw_share(win.size)
	if k > 0.97:
		return
	var st := vp.get_stretch_transform()
	var want := st.get_scale().x * k
	if absf(vp.oversampling_override - want) > 0.001:
		vp.oversampling_override = want   # (letters drawn at the size they show; Godot sets its own size again and says so: we come back)
	var px := Vector2i((Vector2(win.size) * k).round())
	px -= px % 2
	var rid := vp.get_viewport_rid()
	RenderingServer.viewport_set_size(rid, px.x, px.y)
	RenderingServer.viewport_set_global_canvas_transform(rid, Transform2D(0.0, Vector2(px) / Vector2(win.size), 0.0, Vector2.ZERO) * st * vp.global_canvas_transform)
	if px != _drawn:
		_drawn = px
		say("drawing %s of the screen's %s" % [px, win.size])


static var _drawn := Vector2i.ZERO


## Qualcomm's Adreno 825 (the owner's Lenovo Idea Tab Pro Gen 2) scrambles two bands of pixels across the menus and the race's
## display, where its drawing tiles meet: a fault in the chip's driver, reported to Godot as issue 125943 and not fixed there.
## Drawing the picture smaller (fit_drawing) cures it on the owner's tablet. Drawing the flat layer with 2x edge smoothing does too,
## but took a race there from 60 frames a second to 40, so it is only the "Screen fix" in Settings > Graphics, off to start, for
## another chip that still shows bands (others of the 7 and 8 series are reported with them, issue 115217).
## The see-through sheet under everything: before the final colour pass reads the screen, Godot saves the smoothed 3D picture
## with a drawing step that has nothing in it, and the tablet skipped that step: the race stayed black, with old frames piling up
## (2026-12-26). With something to draw all over the screen, the step is done
static var _sheet: CanvasLayer = null


static func needs_steady() -> bool:
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	return OS.get_environment("CR_2DMSAA") == "1" or (on() and gpu.contains("adreno"))


static func steady_2d(host: Node, want: bool) -> void:
	var yes := want and needs_steady() or OS.get_environment("CR_STEADY") == "1"
	host.get_viewport().msaa_2d = Viewport.MSAA_2X if yes else Viewport.MSAA_DISABLED
	if yes and not is_instance_valid(_sheet):
		_sheet = CanvasLayer.new()
		_sheet.layer = -128
		var r := ColorRect.new()
		r.color = Color(0, 0, 0, 0.001)   # (rounds to no change at all)
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sheet.add_child(r)
		host.add_child(_sheet)
	if is_instance_valid(_sheet):
		_sheet.visible = yes
	say("graphics chip: %s, 2D smoothing %d" % [RenderingServer.get_video_adapter_name(), host.get_viewport().msaa_2d])
