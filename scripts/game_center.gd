class_name GameCenter
extends RefCounted
## Game Center on the iPhone: the game's own achievements (Ach.LIST) are reported to it with how far along each one is,
## so they also show in Apple's Game Center with its "Achievement earned" banner. The iPhone side is ios_native/CRGame.m;
## the two talk through the process's environment (CR_GC_CMD out, CR_GC_STATE back). Nothing on the PC or the web.

static var _last := ""


static func available() -> bool:
	return OS.get_name() == "iOS" and OS.get_environment("CR_GC_NATIVE") == "1"


static func signed_in() -> bool:
	return OS.get_environment("CR_GC_STATE") == "in"


static func _send(line: String) -> void:
	var cur := OS.get_environment("CR_GC_CMD")
	OS.set_environment("CR_GC_CMD", line if cur == "" else cur + "\n" + line)


## every achievement's progress, 0-100 (sent only when something changed; the iPhone side sends only what moved on)
static func sync() -> void:
	if not available() or Ach.cheat:
		return
	var parts: PackedStringArray = []
	for a in Ach.LIST:
		var id := String(a[0])
		var pct := 100.0 if Ach.unlocked(id) else clampf(Ach.value(a) / maxf(1.0, float(Ach.need(a))) * 100.0, 0.0, 99.0)
		parts.append("%s=%d" % [id, int(pct)])
	var s := ",".join(parts)
	if s != _last:
		_last = s
		_send("sync " + s)


## Apple's Game Center screen (achievements, friends)
static func show() -> void:
	if available():
		_send("show")
