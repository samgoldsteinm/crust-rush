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


## an Android device's first 3D resolution, from how many pixels its screen has: about 1.7 million drawn (1.1 on a weaker one).
## A share alone won't do: 75% of a 1080 x 2400 phone is 1.5 million, but of a 3504 x 2190 tablet (the owner's Lenovo Idea Tab
## Pro Gen 2) 4.3 million, more than an iPhone 17 Pro Max draws at 100%. Settings > Test my phone finds the best for each
static func first_res(screen: Vector2i, tier: int) -> float:
	var px := maxf(1.0, float(screen.x) * float(screen.y))
	return clampf(snappedf(sqrt((1.7e6 if tier >= 1 else 1.1e6) / px), 0.05), 0.5, 1.0)


## Qualcomm's Adreno 825 (the owner's Lenovo Idea Tab Pro Gen 2) scrambles two bands of pixels across the menus and the race's
## display, where its drawing tiles meet: a fault in the chip's driver, reported to Godot as issue 125943 and not fixed there.
## Drawing the flat layer with 2x edge smoothing avoids it, so every Adreno gets that (others of the 7 and 8 series are reported
## with bands too, issue 115217), and so do the emulators, so that the build's check covers it. Settings > Graphics turns it off.
## The see-through sheet under everything: before the final colour pass reads the screen, Godot saves the smoothed 3D picture
## with a drawing step that has nothing in it, and the tablet skipped that step: the race stayed black, with old frames piling up
## (2026-12-26). With something to draw all over the screen, the step is done
static var _sheet: CanvasLayer = null


static func needs_steady() -> bool:
	var gpu := RenderingServer.get_video_adapter_name().to_lower()
	return OS.get_environment("CR_2DMSAA") == "1" or (on() and (gpu.contains("adreno") or gpu.contains("llvmpipe") or gpu.contains("goldfish")))


static func steady_2d(host: Node, want: bool) -> void:
	var yes := want and needs_steady()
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
