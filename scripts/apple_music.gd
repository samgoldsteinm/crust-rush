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
		# the player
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
		_title = menu.label("", menu.f_bold, 16.0, Color("#fff4dc"))
		_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_title.clip_text = true
		_artist = menu.label("", menu.f_med, 13.0, Color("#c2a58c"))
		_artist.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_artist.clip_text = true
		tv.add_child(_title)
		tv.add_child(_artist)
		var pr: HBoxContainer = menu.hbox(10)
		_bar = ProgressBar.new()
		_bar.show_percentage = false
		_bar.max_value = 1.0
		_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_bar.custom_minimum_size.y = menu.z(6)
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(1, 0.957, 0.863, 0.14)
		bg.set_corner_radius_all(menu.zi(3))
		var fg := StyleBoxFlat.new()
		fg.bg_color = Color("#ff7a24")
		fg.set_corner_radius_all(menu.zi(3))
		_bar.add_theme_stylebox_override("background", bg)
		_bar.add_theme_stylebox_override("fill", fg)
		pr.add_child(_bar)
		_time = menu.label("", menu.f_med, 12.0, Color("#c2a58c"))
		pr.add_child(_time)
		tv.add_child(pr)
		top.add_child(tv)
		_body.add_child(top)
		var ctl: HFlowContainer = HFlowContainer.new()
		ctl.add_theme_constant_override("h_separation", menu.zi(8))
		ctl.add_theme_constant_override("v_separation", menu.zi(8))
		ctl.add_child(_btn("Back 15s", func(): AppleMusic.send("seek", str(maxf(0.0, _pos - 15.0)))))
		ctl.add_child(_btn("Previous", func(): AppleMusic.send("prev")))
		_play = _btn("Play", func(): _go("toggle"), "pill")
		ctl.add_child(_play)
		ctl.add_child(_btn("Next", func(): AppleMusic.send("next")))
		ctl.add_child(_btn("Ahead 15s", func(): AppleMusic.send("seek", str(_pos + 15.0))))
		_shuf = _btn("Shuffle: Off", func(): AppleMusic.send("shuffle"))
		ctl.add_child(_shuf)
		_rep = _btn("Repeat: Off", func(): AppleMusic.send("repeat"))
		ctl.add_child(_rep)
		_body.add_child(ctl)
		# your playlists: step through them and play one; or pick songs in iPhone's own list
		var pl: HBoxContainer = menu.hbox(8)
		pl.add_child(_btn("<", func(): _step_list(-1)))
		_list_name = menu.label("", menu.f_bold, 14.0, Color("#fff4dc"))
		_list_name.custom_minimum_size.x = menu.z(170)
		_list_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_list_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_list_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_list_name.clip_text = true
		pl.add_child(_list_name)
		pl.add_child(_btn(">", func(): _step_list(1)))
		pl.add_child(_btn("Play list", func():
			if _list_i < _lists.size():
				_go("playlist", String((_lists[_list_i] as Array)[1]))))
		pl.add_child(_btn("Pick songs", func(): _go("pick")))
		_body.add_child(pl)
		_last_raw = ""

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

	func _process(dt: float) -> void:
		_refresh(false)
		if _playing and _bar != null and _dur > 0.0:
			_pos = minf(_dur, _pos + dt)
			_bar.value = _pos / _dur
			_time.text = "%s / %s" % [AppleMusic.fmt(_pos), AppleMusic.fmt(_dur)]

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
		_playing = String(st.get("state", "")) == "playing"
		_play.text = "Pause" if _playing else "Play"
		_shuf.text = "Shuffle: On" if bool(st.get("shuffle", false)) else "Shuffle: Off"
		_rep.text = "Repeat: " + {"all": "All", "one": "One"}.get(String(st.get("repeat", "off")), "Off")
		if st.has("title"):
			_title.text = String(st["title"]) if String(st["title"]) != "" else "Untitled"
			var sub := String(st.get("artist", ""))
			if String(st.get("album", "")) != "":
				sub += (" · " if sub != "" else "") + String(st["album"])
			_artist.text = sub
			_dur = float(st.get("dur", 0.0))
			_pos = float(st.get("pos", 0.0))
		else:
			_title.text = "Nothing playing"
			_artist.text = "Press Play, or pick a playlist or songs below"
			_dur = 0.0
			_pos = 0.0
		_bar.value = _pos / _dur if _dur > 0.0 else 0.0
		_time.text = "%s / %s" % [AppleMusic.fmt(_pos), AppleMusic.fmt(_dur)] if _dur > 0.0 else ""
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
