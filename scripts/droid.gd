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
