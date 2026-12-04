extends Control
## The loading screen (the web's #loader and #raceLd): the oven-glow background, the Crust Rush logo (or, loading a track,
## the track's name over its picture, dimmed), a spinning pizza, the oven bar and a line of text. Shown when the game starts
## and while a track loads. Drawn on its own, so it can be up before the menus exist.
##
## The loading itself holds the game's one thread, so the pizza turns and the bar moves between the steps of a load, not
## during one: the bar creeps forward on its own (as the web's does), and done() fills it before the screen goes.

const BG_IN := Color("#4a2414")
const BG_OUT := Color("#160c09")
const CREAM := Color("#fff4dc")
const MUTED := Color("#c2a58c")
const CHEESE := Color("#f7c948")

var _t := 0.0
var _bar := 0.03            # 0..1, as drawn
var _bar_to := 0.42         # where it creeps to on its own
var _txt: Label
var _sub: Label
var _logo: Control
var _name: Label
var _pic: TextureRect
var _art: Control           # the background, pizza and bar are drawn on this, over the track's picture
var _f_disp: Font
var _f_med: Font
var _f_bold: Font


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	_f_disp = load("res://assets/fonts/Bungee-Regular.ttf")
	_f_med = load("res://assets/fonts/ChakraPetch-Medium.ttf")
	_f_bold = load("res://assets/fonts/ChakraPetch-Bold.ttf")
	# the track's picture, blurred and dimmed (web .rl-bg), under everything
	_pic = TextureRect.new()
	_pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_pic.modulate = Color(0.38, 0.38, 0.38)
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic.visible = false
	add_child(_pic)
	_art = _Art.new()
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)
	_sub = _label(_f_bold, CREAM * Color(1, 1, 1, 0.75))
	_name = _label(_f_disp, CHEESE)
	_name.add_theme_color_override("font_shadow_color", Color(125.0 / 255, 29.0 / 255, 14.0 / 255, 0.9))
	_name.visible = false
	_sub.visible = false
	_logo = _Logo.new()
	(_logo as _Logo).font = _f_disp
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)
	add_child(_sub)
	add_child(_name)
	_txt = _label(load("res://assets/fonts/ChakraPetch-SemiBold.ttf"), MUTED)
	_txt.text = "Preheating the oven…"
	add_child(_txt)
	set_meta("txt", _txt)
	resized.connect(_layout)
	visibility_changed.connect(func():
		if visible:
			_t = 0.0
			_bar = 0.03
			_bar_to = 0.42)


func _label(f: Font, c: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", f)
	l.add_theme_color_override("font_color", c)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## the line under the bar
func set_text(t: String) -> void:
	_txt.text = t


## loading a track: its name (and a line above it, e.g. the cup), over its picture; "" for the plain logo screen
func set_track(name_: String, sub := "", pic: Texture2D = null) -> void:
	_name.text = name_
	_name.visible = name_ != ""
	_logo.visible = name_ == ""
	_sub.text = sub.to_upper()
	_sub.visible = sub != "" and name_ != ""
	_pic.texture = _soft(pic)
	_pic.visible = pic != null and name_ != ""
	_layout()


## how far the load has got (0..1): the bar goes at least this far
func set_progress(p: float) -> void:
	_bar_to = maxf(_bar_to, clampf(p, 0.0, 1.0))
	_bar = maxf(_bar, _bar_to * 0.85)
	_redraw()


## the load is finished: the bar full
func done() -> void:
	_bar_to = 1.0
	_bar = 1.0
	_redraw()


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	# the bar eases toward where it may go, as the web's does over its first seconds
	_bar = lerpf(_bar, _bar_to, 1.0 - exp(-dt * 0.9))
	_redraw()


## sizes are in the web's CSS pixels: on a phone its points (as the HUD: the density over the game's own stretching of the
## screen; CR_DPR shows it on a PC), elsewhere a 720-tall screen's
func _u() -> float:
	var e := OS.get_environment("CR_DPR")
	if OS.has_feature("mobile") or e != "":
		var ws := Vector2(DisplayServer.window_get_size())
		var dpr := float(e) if e != "" else DisplayServer.screen_get_scale()
		if ws.x > 1.0 and dpr > 0.0 and size.x > 1.0:
			return dpr * size.x / ws.x
	return size.y / 720.0 if size.y > 1.0 else 1.0


func _layout() -> void:
	var u := _u()
	var cx := size.x * 0.5
	var cw := size.x / u    # the screen in CSS pixels
	var chh := size.y / u
	# web .ld-in: a column (gap 18) min(380px, 80vw) wide, in the middle of the screen
	var col := minf(380.0, cw * 0.8) * u
	var ls := clampf(minf(cw * 0.09, chh * 0.13), 34.0, 72.0) * u   # .ld-logo: clamp(34px, min(9vw, 13vh), 72px), line-height 1
	var y := size.y * 0.5 - (ls + (18.0 + 76.0 + 18.0 + 10.0 + 18.0 + 18.0) * u) * 0.5
	if _logo.visible:
		(_logo as _Logo).size_px = ls
		(_logo as _Logo).drop = 4.0 * u
		var w := _f_disp.get_string_size("CRUST RUSH", HORIZONTAL_ALIGNMENT_LEFT, -1, int(ls)).x
		_logo.size = Vector2(w, ls * 1.15)
		_logo.position = Vector2(cx - w * 0.5, y - ls * 0.04)
		_logo.queue_redraw()
		y += ls + 18.0 * u
	else:
		if _sub.visible:
			_sub.add_theme_font_size_override("font_size", int(12.0 * u))
			_sub.size = Vector2(col, 16.0 * u)
			_sub.position = Vector2(cx - col * 0.5, y)
			y += 22.0 * u
		var ns := clampf(minf(size.x * 0.07, size.y * 0.11), 28.0 * u, 56.0 * u)
		_name.add_theme_font_size_override("font_size", int(ns))
		_name.add_theme_constant_override("shadow_offset_y", int(4.0 * u))
		_name.size = Vector2(size.x * 0.9, ns * 1.2)
		_name.position = Vector2(cx - size.x * 0.45, y)
		y += ns * 1.2 + 12.0 * u
	# the pizza (76) and the bar (10) are drawn in _draw at these places
	set_meta("pz", Vector2(cx, y + 38.0 * u))
	y += 76.0 * u + 18.0 * u
	set_meta("bar", Rect2(cx - col * 0.5, y, col, 10.0 * u))
	y += 10.0 * u + 16.0 * u
	_txt.add_theme_font_size_override("font_size", int(round(14.0 * u)))   # #ldTxt: 14px, weight 600
	_txt.size = Vector2(maxf(col, 600.0 * u), 18.0 * u)
	_txt.position = Vector2(cx - _txt.size.x * 0.5, y)


func _paint(ci: Control) -> void:
	var u := _u()
	# the oven's glow: radial-gradient(ellipse at 50% 30%, #4a2414, #160c09 70%), as rings
	if not _pic.visible:
		# radial-gradient(ellipse at 50% 30%, #4a2414, #160c09 70%): the ellipse through the farthest corner has radii
		# .707 x width and .99 x height, so the last stop is at .495 x width, .693 x height
		ci.draw_rect(Rect2(Vector2.ZERO, size), BG_OUT)
		var c := Vector2(size.x * 0.5, size.y * 0.3)
		var ry := size.y * 0.693
		var rx := size.x * 0.495
		var n := 72
		ci.draw_set_transform(c, 0.0, Vector2(rx / maxf(1.0, ry), 1.0))
		for i in n:
			var f := 1.0 - float(i) / n
			ci.draw_circle(Vector2.ZERO, ry * f, BG_OUT.lerp(BG_IN, 1.0 - f))
		ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# the pizza (web .ld-pizza: cheese, crust rings, six pepperoni), turning
	if has_meta("pz"):
		var p: Vector2 = get_meta("pz")
		var r := 38.0 * u
		# box-shadow: 0 8px 24px rgba(0,0,0,.4): a soft dark halo, a little low
		for k in 13:
			ci.draw_circle(p + Vector2(0, 8.0 * u), r + (12.0 - 2.0 * k) * u, Color(0, 0, 0, 0.038), true, -1.0, true)
		# radial-gradient(circle, #f7c948 58%, #c98b4e 60% 70%, #8a5530 72%) over the 76 px disc: the percentages are of
		# the box's corner distance (53.7 px), so cheese to 31 px and the tan crust out to the edge (the dark brown is
		# past the disc's edge and never shows); turning once every 1.4 s (web ldspin)
		ci.draw_circle(p, r, Color("#c98b4e"), true, -1.0, true)
		ci.draw_circle(p, 31.7 * u, CHEESE, true, -1.0, true)
		for q in [Vector2(20, 18), Vector2(44, 16), Vector2(30, 36), Vector2(50, 40), Vector2(16, 44), Vector2(36, 54)]:
			var at: Vector2 = p + ((q + Vector2(6.5, 6.5) - Vector2(38, 38)) * u).rotated(_t * TAU / 1.4)
			# 13 px, #c8261b, with an inset shadow (-2px -2px, black at .2): darker round its lower right edge
			ci.draw_circle(at, 6.5 * u, Color("#c8261b").darkened(0.2), true, -1.0, true)
			ci.draw_circle(at + (Vector2(-1.0, -1.0) * u).rotated(_t * TAU / 1.4), 5.5 * u, Color("#c8261b"), true, -1.0, true)
	# the oven bar (web .ld-bar)
	if has_meta("bar"):
		var b: Rect2 = get_meta("bar")
		var rad := b.size.y * 0.5
		var trk := StyleBoxFlat.new()
		trk.bg_color = Color(1, 0.957, 0.863, 0.12)
		trk.set_corner_radius_all(int(rad))
		trk.anti_aliasing = true
		ci.draw_style_box(trk, b)
		var w := maxf(b.size.y, b.size.x * clampf(_bar, 0.0, 1.0))
		var steps := 24
		var fill := Rect2(b.position, Vector2(w, b.size.y))
		_pill(ci, fill, rad, Color("#ff8a1f"))
		# the gradient #f7c948 > #ff8a1f > #e0452c along the fill
		for i in steps:
			var t := float(i) / steps
			var cc := CHEESE.lerp(Color("#ff8a1f"), t * 2.0) if t < 0.5 else Color("#ff8a1f").lerp(Color("#e0452c"), (t - 0.5) * 2.0)
			var x0 := fill.position.x + rad + (fill.size.x - 2.0 * rad) * t
			var x1 := fill.position.x + rad + (fill.size.x - 2.0 * rad) * (t + 1.0 / steps)
			if x1 > x0:
				ci.draw_rect(Rect2(x0, fill.position.y, x1 - x0 + 0.5, fill.size.y), cc)
		ci.draw_circle(fill.position + Vector2(rad, rad), rad, CHEESE)
		ci.draw_circle(fill.position + Vector2(fill.size.x - rad, rad), rad, Color("#e0452c") if _bar > 0.5 else Color("#ff8a1f"))


func _redraw() -> void:
	if _art != null:
		_art.queue_redraw()


func _pill(ci: Control, r: Rect2, rad: float, c: Color) -> void:
	if r.size.x <= 2.0 * rad:
		ci.draw_circle(r.get_center(), rad, c)
		return
	ci.draw_rect(Rect2(r.position + Vector2(rad, 0), Vector2(r.size.x - 2.0 * rad, r.size.y)), c)
	ci.draw_circle(r.position + Vector2(rad, rad), rad, c)
	ci.draw_circle(r.position + Vector2(r.size.x - rad, rad), rad, c)


## the picture shrunk to a few dozen pixels across: drawn full screen with smooth filtering it reads as a blur
static func _soft(pic: Texture2D) -> Texture2D:
	if pic == null:
		return null
	var img := pic.get_image()
	if img == null:
		return pic
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	# halve step by step (each step averages 2x2, so nothing is skipped), then grow back smoothly
	while img.get_width() > 48:
		img.resize(img.get_width() / 2, maxi(4, img.get_height() / 2), Image.INTERPOLATE_BILINEAR)
	for i in 3:
		img.resize(img.get_width() * 2, img.get_height() * 2, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


class _Art extends Control:
	func _draw() -> void:
		get_parent().call("_paint", self)


## the logo (web .ld-logo): the four-stop gradient text over its hard dark-red drop
class _Logo extends Control:
	var font: Font
	var size_px := 72.0
	var drop := 4.0
	var _mat: ShaderMaterial = null
	var _fill: Control = null

	func _draw() -> void:
		var base := Vector2(0, size_px * 0.86)
		draw_string(font, base + Vector2(0, drop), "CRUST RUSH", HORIZONTAL_ALIGNMENT_LEFT, -1, int(size_px), Color(125.0 / 255, 29.0 / 255, 14.0 / 255, 0.95))
		if _fill == null:
			_fill = _Fill.new()
			_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_mat = ShaderMaterial.new()
			_mat.shader = load("res://shaders/gradtext.gdshader")
			_mat.set_shader_parameter("c0", Color("#fff6cf"))
			_mat.set_shader_parameter("c1", Color("#f7c948"))
			_mat.set_shader_parameter("c2", Color("#ff8a1f"))
			_mat.set_shader_parameter("c3", Color("#e0452c"))
			_mat.set_shader_parameter("stops", Vector3(0.45, 0.8, 1.0))
			_fill.material = _mat
			add_child(_fill)
		_mat.set_shader_parameter("y0", size_px * 0.06)
		_mat.set_shader_parameter("y1", size_px * 0.84)
		(_fill as _Fill).font = font
		(_fill as _Fill).size_px = size_px
		_fill.size = size
		_fill.queue_redraw()


class _Fill extends Control:
	var font: Font
	var size_px := 72.0
	func _draw() -> void:
		draw_string(font, Vector2(0, size_px * 0.86), "CRUST RUSH", HORIZONTAL_ALIGNMENT_LEFT, -1, int(size_px), Color.WHITE)
