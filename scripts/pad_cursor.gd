class_name PadCursor
extends Node
## The controller's cursor in the menus (web v194, tools/mini/patch29.py). The owner: "instead of the yellow boxes on controller it
## should just be an on screen cursor and mouse ... the mouse will be controlled with the left stick and make scrolling a right stick
## function as well"; held against the top or bottom of something that scrolls, it scrolls it.
##
## While a menu, the pause sheet or the results are up, the LEFT STICK (and the D-pad) moves the real mouse pointer, and A is the
## mouse's left button at the pointer (held, it drags: a slider follows the stick). So everything that works with a mouse works
## with a controller, and nothing is ringed in yellow: the focus a screen gives its main button when it opens only tells the
## pointer where to start, and is then let go. B (back), Start, the bumpers and the right stick's scrolling are the menus' own,
## as before. A keyboard still walks the focus from button to button.
## This node is the last child of main, so it sees every input before the menus do and takes the stick, the D-pad and A.

var main: Node
var _pad := false          # the controller was the last thing used (not the keyboard)
var _held := false         # A is down: the mouse button is down
var _since_click := 99.0
var _edge := 0.0           # what is left over of an edge scroll, in pixels
var pos := Vector2(-1, -1) # where the pointer is (kept here: the last place it was put, or the real mouse moved it to)
const DEAD := 0.16
# a phone has no mouse pointer of its own to move, so the arrow is drawn here (the web's #padCur: a white arrow, dark edge, soft
# shadow, 30 CSS pixels). On a PC the system's own pointer is the cursor.
var _layer: CanvasLayer = null
var _arrow: Control = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.has_feature("mobile") or OS.get_environment("CR_PHONE_MENU") == "1":
		_layer = CanvasLayer.new()
		_layer.layer = 128
		add_child(_layer)
		_arrow = _Arrow.new()
		_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_arrow.visible = false
		_layer.add_child(_arrow)


class _Arrow extends Control:
	const PTS := [Vector2(3, 2), Vector2(3, 23), Vector2(8.8, 17.8), Vector2(13, 27), Vector2(16.8, 25.3), Vector2(12.6, 16.2), Vector2(20.5, 16.2)]
	var k := 1.0
	func _draw() -> void:
		var shape := PackedVector2Array()
		for p in PTS:
			shape.append((p - Vector2(3, 2)) * k)
		var sh := PackedVector2Array()
		for p in shape:
			sh.append(p + Vector2(0, 2.0 * k))
		draw_colored_polygon(sh, Color(0, 0, 0, 0.45))
		draw_colored_polygon(shape, Color.WHITE)
		var ring := shape.duplicate()
		ring.append(shape[0])
		draw_polyline(ring, Color("#1b0f0b"), 2.2 * k, true)


## where the drawn arrow is and whether it shows: out while the controller drives a menu, gone at a touch
func _show_arrow() -> void:
	if _arrow == null:
		return
	var on := _pad and ui_up() and pos.x >= 0.0
	_arrow.visible = on
	if on:
		var m = main.get("menu") if main != null else null
		var k := float(m.get("Z")) if m != null and m.get("Z") != null else 1.0
		if absf((_arrow as _Arrow).k - k) > 0.001:
			(_arrow as _Arrow).k = k
			_arrow.queue_redraw()
		_arrow.position = pos


func ui_up() -> bool:
	if main == null or bool(main.get("spec_on")):
		return false
	var m = main.get("menu")
	if m != null and (m as Control).visible:
		return true
	for nm in ["panel_pause", "panel_results"]:
		var p = main.get(nm)
		if p != null and (p as Control).visible:
			return true
	return false


# ---- touch scrolling (iPhone). Godot's scroll areas only follow a finger that lands on empty space: every button takes the touch
# for itself, so a list made of buttons (driver select, the garage, Settings) could not be dragged. Here a finger that moves
# mostly up or down scrolls the list it started on, whatever it landed on; the button under it is let go, so lifting the finger
# does not press it; a flick keeps it gliding, and a finger put down on a gliding list only stops it (as on an iPhone). A finger
# that barely moves is still a tap.
# (2026-12-05, the owner: "it's reading the scrollings as clicking". The button used to be let go with a made-up pointer move
# far off screen, but Godot holds pointer moves back and merges them, so the card never heard it, still thought the finger was
# on it, and was picked on the lift. Now the button itself is told to drop the press: switched off and straight back on.)
var _t_sc: ScrollContainer = null   # the list under the finger
var _t_from := Vector2.ZERO
var _t_down := Vector2.ZERO         # where the finger went down
var _t_start := 0.0
var _t_sv0 := 0.0                   # the list's scroll when it went down
var _t_on := false                  # the finger is scrolling it
var _t_no := false                  # it went sideways first (a slider): not a scroll
var _t_stop := false                # it went down on a gliding list: it only stops it
var _t_btn: BaseButton = null       # the button it went down on
var _t_vel := 0.0
var _t_us := 0
var _fl_sc: ScrollContainer = null  # gliding after a flick
var _fl_v := 0.0
var _fl_y := 0.0
# Enter in a text box (the phone keyboard's return key): the lists around it are kept where they were
var _keep: Array = []


func _touch_scroll(ev: InputEvent) -> bool:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			var gliding := _fl_sc if _fl_sc != null and is_instance_valid(_fl_sc) else null
			_fl_sc = null
			_t_on = false
			_t_no = false
			_t_vel = 0.0
			_t_from = mb.position
			_t_down = mb.position
			_t_btn = null
			_t_sc = _scroll_at(mb.position)
			_t_stop = gliding != null and _t_sc == gliding
			if _t_sc != null:
				_t_start = float(_t_sc.scroll_vertical)
				_t_sv0 = _t_start
				# the button it lands on, once the press has reached it (the menus get this press after this node)
				_find_btn.call_deferred()
			return false
		# the finger is lifted: a scroll (or a stop) lets go of the button first, so the lift that follows presses nothing
		var was := _t_on or _t_stop
		if _t_on and _t_sc != null and is_instance_valid(_t_sc) and absf(_t_vel) > 120.0:
			_fl_sc = _t_sc
			_fl_v = clampf(_t_vel, -6000.0, 6000.0)
			_fl_y = float(_t_sc.scroll_vertical)
		if was:
			_let_go()
		_t_on = false
		_t_stop = false
		_t_sc = null
		_t_btn = null
		return false   # (the lift still goes on, so Godot lets go of the finger as usual)
	var mm := ev as InputEventMouseMotion
	if _t_sc == null or not is_instance_valid(_t_sc) or not _t_sc.is_visible_in_tree() or (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
		return false
	var d := mm.position - _t_from
	var now := Time.get_ticks_usec()
	if not _t_on:
		if _t_no:
			return _t_stop
		var vs := get_viewport().get_visible_rect().size
		var dz := maxf(8.0, minf(vs.x, vs.y) * 0.022)
		if OS.has_feature("mobile"):
			var ss := DisplayServer.screen_get_size()
			dz = slop(minf(vs.x, vs.y), float(mini(ss.x, ss.y)), DisplayServer.screen_get_scale())
		if absf(d.x) > dz and absf(d.x) > absf(d.y):
			_t_no = true
			return _t_stop
		if absf(d.y) <= dz:
			return _t_stop   # (a finger that stopped a glide doesn't wobble the card under it either)
		_t_on = true
		_t_from = mm.position
		_t_start = float(_t_sc.scroll_vertical)
		_t_us = now
		_let_go()
	_t_sc.scroll_vertical = int(round(_t_start - (mm.position.y - _t_from.y)))
	var dt := float(now - _t_us) / 1000000.0
	_t_us = now
	if dt > 0.0005:
		_t_vel = lerpf(_t_vel, -mm.relative.y / dt, 0.45)
	return true


## how far a finger moves before it scrolls, in the menus' own units: 10 points on the glass, as in the phone's other apps. (A share
## of the screen's height was right on a phone and twice too far on a tablet: a short scroll picked the card under it)
static func slop(view_short: float, screen_short: float, dpr: float) -> float:
	if screen_short < 1.0 or dpr < 0.5:
		return maxf(8.0, view_short * 0.022)
	return clampf(10.0 * dpr * view_short / screen_short, 4.0, view_short * 0.03)


## the list under a point: the innermost one that can scroll, in the topmost window of the menus
func _scroll_at(p: Vector2) -> ScrollContainer:
	var best: ScrollContainer = null
	var still: ScrollContainer = null   # a list with everything in view (a tablet's garage): nothing to scroll, but a swipe over it is no tap either
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasItem and not (n as CanvasItem).visible:
			continue
		if n is ScrollContainer:
			var sc := n as ScrollContainer
			var bar := sc.get_v_scroll_bar()
			if sc.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED and sc.get_global_rect().has_point(p) \
					and not (bar.visible and bar.get_global_rect().has_point(p)):
				if bar.max_value - bar.page > 1.0:
					best = sc
				else:
					still = sc
		var kids := n.get_children()
		kids.reverse()
		stack.append_array(kids)
	if best == null:
		best = still
	# something else drawn over the list (a window on top) has the touch: leave it alone
	var fo := get_viewport().gui_get_focus_owner()
	if best != null and fo != null and fo.is_visible_in_tree() and fo.get_global_rect().has_point(p) and not best.is_ancestor_of(fo) and not fo.is_ancestor_of(best):
		return null
	return best


## the button the finger went down on: the innermost one under that point, in the list
func _btn_at(p: Vector2) -> BaseButton:
	if _t_sc == null or not is_instance_valid(_t_sc):
		return null
	var best: BaseButton = null
	for n in _t_sc.find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		if b.is_visible_in_tree() and not b.disabled and b.get_global_rect().has_point(p):
			best = b   # (later in the list = drawn on top / deeper)
	return best


func _find_btn() -> void:
	if _t_btn == null and _t_sc != null:
		_t_btn = _btn_at(_t_down)
		if _t_stop:
			_let_go()


## the button under the finger drops its press without being pressed. Godot's buttons forget a press in the making when they are
## switched off, so it is switched off and straight back on (in the same moment: nothing shows).
func _let_go() -> void:
	if _t_btn == null and _t_sc != null and is_instance_valid(_t_sc):
		# not looked at yet (all in one moment): where that card is now the list has moved
		_t_btn = _btn_at(_t_down - Vector2(0, float(_t_sc.scroll_vertical) - _t_sv0))
	var b := _t_btn
	if b == null or not is_instance_valid(b) or b.disabled:
		return
	b.disabled = true
	b.disabled = false
	if b.has_focus():
		b.release_focus()   # (a scroll highlights nothing: the finger only gave it the focus by landing on it)


func _glide(dt: float) -> void:
	if _fl_sc == null:
		return
	if not is_instance_valid(_fl_sc) or not _fl_sc.is_visible_in_tree():
		_fl_sc = null
		return
	_fl_y += _fl_v * dt
	var before := _fl_sc.scroll_vertical
	_fl_sc.scroll_vertical = int(round(_fl_y))
	_fl_v *= exp(-dt * 3.2)
	if absf(_fl_v) < 40.0 or (_fl_sc.scroll_vertical == before and absf(_fl_v * dt) >= 1.0):
		_fl_sc = null


func _input(ev: InputEvent) -> void:
	if (ev is InputEventMouseButton or ev is InputEventMouseMotion) and ev.device == InputEvent.DEVICE_ID_EMULATION:
		if ev is InputEventMouseMotion:
			pos = (ev as InputEventMouseMotion).position
		if _touch_scroll(ev):
			get_viewport().set_input_as_handled()
		return
	if ev is InputEventKey and (ev as InputEventKey).pressed and ((ev as InputEventKey).keycode == KEY_ENTER or (ev as InputEventKey).keycode == KEY_KP_ENTER):
		var fo := get_viewport().gui_get_focus_owner()
		if fo is LineEdit:
			_keep.clear()
			var n: Node = fo.get_parent()
			while n != null:
				if n is ScrollContainer:
					_keep.append([n, (n as ScrollContainer).scroll_vertical])
				n = n.get_parent()
			_hold_scroll.call_deferred(4)
	if ev is InputEventScreenTouch or ev is InputEventScreenDrag:
		_pad = false          # a finger on the screen: the arrow goes away until the controller is used again
		_show_arrow()
		return
	if ev is InputEventMouseMotion:
		pos = (ev as InputEventMouseMotion).position
		return
	if ev is InputEventKey and (ev as InputEventKey).pressed:
		_pad = false
		return
	if not (ev is InputEventJoypadButton or ev is InputEventJoypadMotion):
		return
	if not ui_up():
		if _held:
			_button(false)
		return
	if ev is InputEventJoypadMotion:
		var jm := ev as InputEventJoypadMotion
		if jm.axis == JOY_AXIS_LEFT_X or jm.axis == JOY_AXIS_LEFT_Y:
			if absf(jm.axis_value) > DEAD:
				_pad = true
			get_viewport().set_input_as_handled()     # the stick is the pointer's: it does not walk the focus
		return
	var jb := ev as InputEventJoypadButton
	match jb.button_index:
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			_pad = true
			get_viewport().set_input_as_handled()
		JOY_BUTTON_A:
			_pad = true
			get_viewport().set_input_as_handled()
			if jb.pressed != _held:
				_button(jb.pressed)


## the mouse's left button, at the pointer
func _button(down: bool) -> void:
	_held = down
	_since_click = 0.0
	var vp := get_viewport()
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	if pos.x < 0.0:
		pos = vp.get_mouse_position()
	e.position = vp.get_final_transform() * pos     # (an event handed to Input is in the window's own pixels; the menus' places are the viewport's)
	e.global_position = e.position
	Input.parse_input_event(e)


## puts the lists back where they were for a few frames after Enter in a text box (the keyboard going away let the screen jump)
func _hold_scroll(frames: int) -> void:
	for k in _keep:
		if is_instance_valid(k[0]):
			(k[0] as ScrollContainer).scroll_vertical = int(k[1])
	if frames > 0:
		await get_tree().process_frame
		_hold_scroll(frames - 1)
	else:
		_keep.clear()


func _process(dt: float) -> void:
	_since_click += dt
	_glide(dt)
	_show_arrow()
	if not ui_up():
		return
	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	# the stick, faster the further it is pushed; the D-pad, a steady walk
	var v := Vector2.ZERO
	for j in Input.get_connected_joypads():
		var a := Vector2(Input.get_joy_axis(j, JOY_AXIS_LEFT_X), Input.get_joy_axis(j, JOY_AXIS_LEFT_Y))
		var m := a.length()
		if m > DEAD:
			var f := minf(1.0, (m - DEAD) / (1.0 - DEAD))
			v += a / m * (200.0 + 1300.0 * f * f)
		var d := Vector2(float(Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_RIGHT)) - float(Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_LEFT)), float(Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_DOWN)) - float(Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_UP)))
		v += d * 430.0
	v *= clampf(minf(size.x, size.y) / 720.0, 0.7, 2.2)
	v *= float(main.get("curs") if main != null and main.get("curs") != null else 70) / 100.0   # Settings > Controller cursor speed (web v209)
	if _pad:
		# a screen that has just opened gave its main button the focus: the pointer starts there, and the focus (its yellow ring) is let go.
		# A box being typed in keeps it.
		var fo := vp.gui_get_focus_owner()
		if fo != null and not (fo is LineEdit or fo is TextEdit):
			if _since_click > 0.35 and not _held and fo.is_visible_in_tree():
				_move_to(fo.get_global_rect().get_center())
			if not _held:
				vp.gui_release_focus()
	if v == Vector2.ZERO:
		return
	_pad = true
	if pos.x < 0.0:
		pos = vp.get_mouse_position()
	var to := (pos + v * dt).clamp(Vector2(2, 2), size - Vector2(3, 3))
	_move_to(to)
	# held against the top or bottom of what scrolls under it, the pointer scrolls it
	var sc := _scroller(vp.gui_get_hovered_control())
	if sc != null:
		var r := sc.get_global_rect()
		var zone := maxf(36.0, size.y * 0.075)
		var top := maxf(0.0, r.position.y)
		var bot := minf(size.y, r.end.y)
		var pull := 0.0
		if v.y > 0.0 and to.y > bot - zone:
			pull = 260.0 + 1100.0 * clampf((to.y - (bot - zone)) / zone, 0.0, 1.0)
		elif v.y < 0.0 and to.y < top + zone:
			pull = -(260.0 + 1100.0 * clampf((top + zone - to.y) / zone, 0.0, 1.0))
		if pull != 0.0:
			_edge += pull * dt
			var whole := int(_edge)
			if whole != 0:
				sc.scroll_vertical += whole
				_edge -= float(whole)
		else:
			_edge = 0.0


func _move_to(to: Vector2) -> void:
	var vp := get_viewport()
	var was := pos if pos.x >= 0.0 else to
	pos = to
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	vp.warp_mouse(to)
	var e := InputEventMouseMotion.new()        # (the pointer's move as the menus hear it: what is under it lights up, a held slider follows)
	var xf := vp.get_final_transform()
	e.position = xf * to
	e.global_position = e.position
	e.relative = xf.basis_xform(to - was)
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if _held else 0
	Input.parse_input_event(e)


func _scroller(c: Control) -> ScrollContainer:
	var n: Node = c
	while n != null:
		if n is ScrollContainer and (n as ScrollContainer).get_v_scroll_bar().max_value > (n as ScrollContainer).size.y + 4.0:
			return n as ScrollContainer
		n = n.get_parent()
	return null
