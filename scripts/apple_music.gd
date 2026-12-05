class_name AppleMusic
extends RefCounted
## Settings > Sound > Your own music: Apple Music controls on the iPhone, and buttons that open Spotify and YouTube Music.
## The iPhone side is ios_native/CRMusic.m, compiled into the app by .github/workflows/ios.yml. The two talk through the
## process's environment (both on the main thread): commands go out in CR_MUSIC_CMD, what's playing comes back as JSON
## in CR_MUSIC_STATE. Nothing to sign in to: the Music app plays the songs itself and the game's sound mixes over them.

static var _raw := ""
static var _st := {}
static var _watchers := 0


## the iPhone app with the Apple Music code in it
static func available() -> bool:
	return (OS.get_name() == "iOS" and OS.get_environment("CR_MUSIC_NATIVE") == "1") or OS.get_environment("CR_MUSIC_FAKE") != ""


static func send(cmd: String, arg := "") -> void:
	if not available():
		return
	var line := cmd if arg == "" else cmd + " " + arg
	var cur := OS.get_environment("CR_MUSIC_CMD")
	OS.set_environment("CR_MUSIC_CMD", line if cur == "" else cur + "\n" + line)


static func state() -> Dictionary:
	var r := OS.get_environment("CR_MUSIC_STATE")
	if r != _raw:
		_raw = r
		var j = JSON.parse_string(r) if r != "" else null
		_st = j if typeof(j) == TYPE_DICTIONARY else {}
	return _st


## Spotify, YouTube Music: the app when it's installed (its website when not; on a PC, the website)
static func open_app(which: String) -> void:
	if available():
		send("open", which)
		return
	match which:
		"spotify":
			OS.shell_open("https://open.spotify.com")
		"ytmusic":
			OS.shell_open("https://music.youtube.com")
		"applemusic":
			OS.shell_open("https://music.apple.com")


static func _watch(on: bool) -> void:
	_watchers = maxi(0, _watchers + (1 if on else -1))
	send("watch", "1" if _watchers > 0 else "0")


static func fmt(t: float) -> String:
	var s := maxi(0, int(t))
	return "%d:%02d" % [s / 60, s % 60]


## the Apple Music card: what's playing (cover, song, artist, a progress bar), previous / play / next, shuffle, repeat,
## your playlists and the system's song picker. Updates itself while it's on screen.
class Card extends PanelContainer:
	var menu
	var on_play: Callable          # (main) playing anything here switches "Use my own music" on
	var _body: VBoxContainer
	var _mode := ""                # which body is showing: "ask", "denied", "player"
	var _art: TextureRect
	var _art_path := ""
	var _title: Label
	var _artist: Label
	var _bar: ProgressBar
	var _time: Label
	var _play: Button
	var _shuf: Button
	var _rep: Button
	var _list_name: Label
	var _left: Label               # time left, as the Music app shows it ("-0:23")
	var _icons := {}               # Apple's control symbols, loaded from the pictures the iPhone draws: name -> texture
	var _iconed: Array = []        # [button, symbol name] still waiting for its symbol
	var _shuf_on := false
	var _rep_mode := "off"
	var _list_i := 0
	var _lists: Array = []
	var _pos := 0.0
	var _dur := 0.0
	var _playing := false
	var _last_raw := ""

	func _init(m, play_cb: Callable) -> void:
		menu = m
		on_play = play_cb
		add_theme_stylebox_override("panel", menu.glass(14.0, Vector4(14, 12, 14, 12)))
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_body = menu.vbox(10)
		add_child(_body)

	func _enter_tree() -> void:
		AppleMusic._watch(true)
		_refresh(true)

	func _exit_tree() -> void:
		AppleMusic._watch(false)

	func _btn(t: String, f: Callable, kind := "ghost") -> Button:
		var b: Button = menu.button(t, kind, 14.0, Vector4(14, 8, 14, 8))
		b.pressed.connect(f)
		return b

	func _go(cmd: String, arg := "") -> void:
		AppleMusic.send(cmd, arg)
		if cmd in ["play", "playlist", "pick"] or (cmd == "toggle" and not _playing):
			if on_play.is_valid():
				on_play.call()

	func _clear() -> void:
		for c in _body.get_children():
			c.queue_free()
		_art = null
		_title = null
		_artist = null
		_bar = null
		_time = null
		_play = null
		_shuf = null
		_rep = null
		_list_name = null
		_left = null
		_iconed.clear()

	func _build(mode: String) -> void:
		_clear()
		_mode = mode
		var head: Label = menu.label("Apple Music", menu.f_bold, 16.0, Color("#fff4dc"))
		_body.add_child(head)
		if mode == "ask":
			_body.add_child(menu.para("Play and skip your Apple Music songs and playlists from here while you race. iPhone asks once whether Crust Rush may use Apple Music.", 13.0, Color("#c2a58c"), 520.0))
			var h: HBoxContainer = menu.hbox(10)
			h.add_child(_btn("Connect Apple Music", func(): AppleMusic.send("allow"), "pill"))
			h.add_child(_btn("Open Music", func(): AppleMusic.open_app("applemusic")))
			_body.add_child(h)
			return
		if mode == "denied":
			_body.add_child(menu.para("Crust Rush isn't allowed to use Apple Music. Turn on Media & Apple Music for Crust Rush in the Settings app to control it from here.", 13.0, Color("#c2a58c"), 520.0))
			var h2: HBoxContainer = menu.hbox(10)
			h2.add_child(_btn("Open Settings", func(): AppleMusic.send("settings"), "pill"))
			h2.add_child(_btn("Open Music", func(): AppleMusic.open_app("applemusic")))
			_body.add_child(h2)
			return
		# the player, laid out as the Music app's: the cover and song, the progress bar with the time gone and the time
		# left, then the controls in Apple's own symbols (drawn by the iPhone, so they're the real ones)
		var top: HBoxContainer = menu.hbox(14)
		_art = TextureRect.new()
		_art.custom_minimum_size = Vector2(menu.z(72), menu.z(72))
		_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# (a soft square behind the cover, so a song without one still has its place)
		var ab: PanelContainer = menu.panel(menu.box([Color(1, 0.957, 0.863, 0.08), Color(1, 0.957, 0.863, 0.03)], 160.0, 10.0))
		ab.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ab.add_child(_art)
		top.add_child(ab)
		var tv: VBoxContainer = menu.vbox(3)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		_title = menu.label("", menu.f_bold, 17.0, Color("#fff4dc"))
		_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_title.clip_text = true
		_artist = menu.label("", menu.f_med, 14.0, Color("#c2a58c"))
		_artist.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_artist.clip_text = true
		tv.add_child(_title)
		tv.add_child(_artist)
		top.add_child(tv)
		_body.add_child(top)
		var pv: VBoxContainer = menu.vbox(4)
		_bar = ProgressBar.new()
		_bar.show_percentage = false
		_bar.max_value = 1.0
		_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bar.custom_minimum_size.y = menu.z(6)
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(1, 1, 1, 0.16)
		bg.set_corner_radius_all(menu.zi(3))
		var fg := StyleBoxFlat.new()
		fg.bg_color = Color(1, 1, 1, 0.62)
		fg.set_corner_radius_all(menu.zi(3))
		_bar.add_theme_stylebox_override("background", bg)
		_bar.add_theme_stylebox_override("fill", fg)
		pv.add_child(_bar)
		var tr: HBoxContainer = menu.hbox(0)
		_time = menu.label("", menu.f_med, 12.0, Color(1, 1, 1, 0.45))
		_time.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_left = menu.label("", menu.f_med, 12.0, Color(1, 1, 1, 0.45))
		tr.add_child(_time)
		tr.add_child(_left)
		pv.add_child(tr)
		_body.add_child(pv)
		# back 15 s, previous, play / pause, next, ahead 15 s
		var ctl: HBoxContainer = menu.hbox(26)
		ctl.alignment = BoxContainer.ALIGNMENT_CENTER
		ctl.add_child(_sym("gobackward.15", "-15", 26.0, func(): AppleMusic.send("seek", str(maxf(0.0, _pos - 15.0)))))
		ctl.add_child(_sym("backward.fill", "Previous", 34.0, func(): AppleMusic.send("prev")))
		_play = _sym("play.fill", "Play", 40.0, func(): _go("toggle"))
		ctl.add_child(_play)
		ctl.add_child(_sym("forward.fill", "Next", 34.0, func(): AppleMusic.send("next")))
		ctl.add_child(_sym("goforward.15", "+15", 26.0, func(): AppleMusic.send("seek", str(_pos + 15.0))))
		_body.add_child(ctl)
		# shuffle and repeat: the Music app's pills, lit when on
		var pills: HBoxContainer = menu.hbox(12)
		_shuf = _pill("shuffle", "Shuffle", func(): AppleMusic.send("shuffle"))
		_rep = _pill("repeat", "Repeat", func(): AppleMusic.send("repeat"))
		pills.add_child(_shuf)
		pills.add_child(_rep)
		_body.add_child(pills)
		# your playlists: step through them and play one; or pick songs in iPhone's own list
		var pl: HBoxContainer = menu.hbox(8)
		pl.add_child(_sym("chevron.left", "<", 14.0, func(): _step_list(-1)))
		_list_name = menu.label("", menu.f_bold, 14.0, Color("#fff4dc"))
		_list_name.custom_minimum_size.x = menu.z(170)
		_list_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_list_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_list_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_list_name.clip_text = true
		pl.add_child(_list_name)
		pl.add_child(_sym("chevron.right", ">", 14.0, func(): _step_list(1)))
		var lb := _pill("music.note.list", "Play list", func():
			if _list_i < _lists.size():
				_go("playlist", String((_lists[_list_i] as Array)[1])), true)
		var pk := _pill("music.note", "Pick songs", func(): _go("pick"), true)
		pl.add_child(lb)
		pl.add_child(pk)
		_body.add_child(pl)
		_last_raw = ""

	## a bare control symbol, as the Music app's transport (words until the iPhone's symbol has loaded)
	func _sym(name_: String, fallback: String, size_css: float, f: Callable) -> Button:
		var b := Button.new()
		b.text = fallback
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(menu.z(size_css + 14.0), menu.z(size_css + 10.0))
		b.add_theme_font_override("font", menu.f_bold)
		b.add_theme_font_size_override("font_size", menu.zi(14))
		var none := StyleBoxEmpty.new()
		var hov := StyleBoxFlat.new()
		hov.bg_color = Color(1, 1, 1, 0.08)
		hov.set_corner_radius_all(menu.zi(999))
		for st in ["normal", "disabled"]:
			b.add_theme_stylebox_override(st, none)
		for st in ["hover", "pressed", "hover_pressed", "focus"]:
			b.add_theme_stylebox_override(st, hov)
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
			b.add_theme_color_override(c, Color(1, 1, 1, 0.95))
		b.pressed.connect(f)
		b.set_meta("sym_px", size_css)
		_iconed.append([b, name_])
		return b

	## a rounded pill with a symbol (shuffle, repeat), light with a dark symbol when it's on, as in the Music app
	func _pill(name_: String, fallback: String, f: Callable, with_text := false) -> Button:
		var b := Button.new()
		b.text = fallback
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.expand_icon = false
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if not with_text else HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(menu.z(150.0 if not with_text else 0.0), menu.z(44))
		if not with_text:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_override("font", menu.f_bold)
		b.add_theme_font_size_override("font_size", menu.zi(14))
		b.add_theme_constant_override("icon_max_width", menu.zi(26 if not with_text else 20))
		b.add_theme_constant_override("h_separation", menu.zi(8))
		b.set_meta("with_text", with_text)
		_pill_style(b, false)
		b.pressed.connect(f)
		_iconed.append([b, name_])
		return b

	func _pill_style(b: Button, on: bool) -> void:
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			var a := 0.62 if on else 0.10
			if st in ["hover", "focus", "hover_pressed"]:
				a += 0.08
			sb.bg_color = Color(1, 1, 1, a)
			sb.set_corner_radius_all(menu.zi(999))
			sb.content_margin_left = menu.z(18)
			sb.content_margin_right = menu.z(18)
			if st == "focus":
				sb.draw_center = false
				sb.border_color = Color("#f7c948")
				sb.set_border_width_all(menu.zi(2))
			b.add_theme_stylebox_override(st, sb)
		var ic := Color(0.13, 0.11, 0.16) if on else Color(1, 1, 1, 0.95)
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
			b.add_theme_color_override(c, ic)

	func _tex(name_: String) -> Texture2D:
		if _icons.has(name_):
			return _icons[name_]
		var path := String((AppleMusic.state().get("icons", {}) as Dictionary).get(name_, ""))
		if path == "":
			return null
		var img := Image.load_from_file(path)
		if img == null or img.is_empty():
			return null
		img.generate_mipmaps()
		var t := ImageTexture.create_from_image(img)
		_icons[name_] = t
		return t

	## put Apple's symbols on the buttons once the iPhone has drawn them
	func _apply_icons() -> void:
		var still: Array = []
		for e in _iconed:
			var b: Button = e[0]
			if not is_instance_valid(b):
				continue
			var t := _tex(String(e[1]))
			if t == null:
				still.append(e)
				continue
			b.icon = t
			if not bool(b.get_meta("with_text", false)):
				b.text = ""
			if b.has_meta("sym_px"):
				var px: float = menu.z(float(b.get_meta("sym_px")))
				b.add_theme_constant_override("icon_max_width", int(px))
				b.expand_icon = false
		_iconed = still

	func _set_icon(b: Button, name_: String, fallback: String) -> void:
		var t := _tex(name_)
		if t != null:
			b.icon = t
			if not bool(b.get_meta("with_text", false)):
				b.text = ""
		else:
			b.text = fallback

	func _step_list(d: int) -> void:
		if _lists.is_empty():
			return
		_list_i = posmod(_list_i + d, _lists.size())
		_show_list()

	func _show_list() -> void:
		if _list_name == null:
			return
		if _lists.is_empty():
			_list_name.text = "No playlists in your library"
		else:
			_list_i = clampi(_list_i, 0, _lists.size() - 1)
			_list_name.text = "%s  (%d/%d)" % [String((_lists[_list_i] as Array)[0]), _list_i + 1, _lists.size()]

	func _show_time() -> void:
		if _dur > 0.0:
			_bar.value = _pos / _dur
			_time.text = AppleMusic.fmt(_pos)
			_left.text = "-" + AppleMusic.fmt(_dur - _pos)
		else:
			_bar.value = 0.0
			_time.text = ""
			_left.text = ""

	func _process(dt: float) -> void:
		_refresh(false)
		if _playing and _bar != null and _dur > 0.0:
			_pos = minf(_dur, _pos + dt)
			_show_time()

	func _refresh(force: bool) -> void:
		var st := AppleMusic.state()
		var auth := String(st.get("auth", "ask"))
		var want := "player" if auth == "ok" else ("denied" if auth in ["denied", "restricted"] else "ask")
		if want != _mode:
			_build(want)
			force = true
		if _mode != "player" or (AppleMusic._raw == _last_raw and not force):
			return
		_last_raw = AppleMusic._raw
		if not _iconed.is_empty():
			_apply_icons()
		_playing = String(st.get("state", "")) == "playing"
		_set_icon(_play, "pause.fill" if _playing else "play.fill", "Pause" if _playing else "Play")
		_shuf_on = bool(st.get("shuffle", false))
		_pill_style(_shuf, _shuf_on)
		_rep_mode = String(st.get("repeat", "off"))
		_set_icon(_rep, "repeat.1" if _rep_mode == "one" else "repeat", "Repeat one" if _rep_mode == "one" else "Repeat")
		_pill_style(_rep, _rep_mode != "off")
		if st.has("title"):
			_title.text = String(st["title"]) if String(st["title"]) != "" else "Untitled"
			_artist.text = String(st.get("artist", ""))
			_dur = float(st.get("dur", 0.0))
			_pos = float(st.get("pos", 0.0))
		else:
			_title.text = "Nothing playing"
			_artist.text = "Press play, or pick a playlist or songs below"
			_dur = 0.0
			_pos = 0.0
		_show_time()
		var ap := String(st.get("art", ""))
		if ap != _art_path:
			_art_path = ap
			_art.texture = null
			if ap != "":
				var img := Image.load_from_file(ap)
				if img != null and not img.is_empty():
					_art.texture = ImageTexture.create_from_image(img)
		var ls: Array = st.get("lists", [])
		if ls != _lists:
			_lists = ls
			_show_list()
		elif force:
			_show_list()
