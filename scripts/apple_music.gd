class_name AppleMusic
extends RefCounted
## Settings > Sound > Your own music: Apple Music controls on the iPhone, and buttons that open Spotify and YouTube Music.
## The iPhone side is ios_native/CRMusic.m, compiled into the app by .github/workflows/ios.yml. The two talk through the
## process's environment (both on the main thread): commands go out in CR_MUSIC_CMD, what's playing comes back as JSON
## in CR_MUSIC_STATE. Nothing to sign in to: the Music app plays the songs itself and the game's sound mixes over them.

static var _raw := ""
static var _st := {}
static var _watchers := 0
static var last_q := ""          # the last Apple Music search and its songs, kept while Settings redraws
static var results: Array = []
static var covers := {}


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
	var _waiting := ""             # the words sent to the Music app's search, until its answer comes back
	var _wait_t := 0.0
	var _icons := {}               # Apple's control symbols, loaded from the pictures the iPhone draws: name -> texture
	var _iconed: Array = []        # [button, symbol name] still waiting for its symbol
	var _shuf_on := false
	var _rep_mode := "off"
	var _q: LineEdit
	var _results: VBoxContainer
	var _http: HTTPRequest
	var _status := ""
	var _list_i := 0
	var _lists: Array = []
	var _pos := 0.0
	var _dur := 0.0
	var _playing := false
	var _last_raw := ""

	var compact := false           # the pause menu's: what's playing, the controls and your playlists, no search

	func _init(m, play_cb: Callable, small := false) -> void:
		menu = m
		on_play = play_cb
		compact = small
		process_mode = Node.PROCESS_MODE_ALWAYS   # (it keeps time and takes presses while the race is paused)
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
		if cmd in ["play", "playlist", "store"] or (cmd == "toggle" and not _playing):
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
		_q = null
		_results = null
		_iconed.clear()

	func _build(mode: String) -> void:
		_clear()
		_mode = mode
		var head: Label = menu.label("Apple Music", menu.f_bold, 16.0, Color("#fff4dc"))
		_body.add_child(head)
		if mode == "ask":
			_body.add_child(menu.para("Play and skip your Apple Music songs and playlists from here while you race. iPhone asks once whether Crust Rush may use Apple Music.", 13.0, Color("#c2a58c"), 440.0 if compact else 520.0))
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
		# back 15 s, previous, play / pause, next, ahead 15 s, shuffle, repeat: the game's own buttons with Apple's
		# symbols on them (words until the iPhone has drawn the symbols)
		var ctl: HFlowContainer = HFlowContainer.new()
		ctl.alignment = FlowContainer.ALIGNMENT_CENTER
		ctl.add_theme_constant_override("h_separation", menu.zi(8))
		ctl.add_theme_constant_override("v_separation", menu.zi(8))
		ctl.add_child(_sym("gobackward.15", "-15s", func(): AppleMusic.send("seek", str(maxf(0.0, _pos - 15.0)))))
		ctl.add_child(_sym("backward.fill", "Previous", func(): AppleMusic.send("prev")))
		_play = _sym("play.fill", "Play", func(): _go("toggle"), "pill")
		ctl.add_child(_play)
		ctl.add_child(_sym("forward.fill", "Next", func(): AppleMusic.send("next")))
		ctl.add_child(_sym("goforward.15", "+15s", func(): AppleMusic.send("seek", str(_pos + 15.0))))
		_shuf = _sym("shuffle", "Shuffle", func(): AppleMusic.send("shuffle"))
		_rep = _sym("repeat", "Repeat", func(): AppleMusic.send("repeat"))
		ctl.add_child(_shuf)
		ctl.add_child(_rep)
		_body.add_child(ctl)
		# your playlists: step through them and play one
		var pl: HBoxContainer = menu.hbox(8)
		pl.add_child(_sym("chevron.left", "<", func(): _step_list(-1)))
		_list_name = menu.label("", menu.f_bold, 14.0, Color("#fff4dc"))
		_list_name.custom_minimum_size.x = menu.z(170)
		_list_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_list_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_list_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_list_name.clip_text = true
		pl.add_child(_list_name)
		pl.add_child(_sym("chevron.right", ">", func(): _step_list(1)))
		pl.add_child(_sym("music.note.list", "Play list", func():
			if _list_i < _lists.size():
				_go("playlist", String((_lists[_list_i] as Array)[1]))))
		_body.add_child(pl)
		if compact:
			_last_raw = ""
			return
		# search Apple Music's whole catalogue (Apple's free iTunes search: no account or key) and play a song now or next
		_body.add_child(menu.label("Search Apple Music", menu.f_bold, 14.0, Color("#fff4dc")))
		var sr: HBoxContainer = menu.hbox(8)
		_q = LineEdit.new()
		_q.text = AppleMusic.last_q
		_q.placeholder_text = "Song or artist"
		_q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_q.add_theme_font_override("font", menu.f_med)
		_q.add_theme_font_size_override("font_size", menu.zi(15))
		_q.add_theme_stylebox_override("normal", menu.glass(12.0, Vector4(12, 8, 12, 8)))
		_q.add_theme_stylebox_override("focus", menu.box([Color(1, 0.957, 0.863, 0.08)], 180.0, 12.0, Color("#f7c948"), 2.0, Vector4(12, 8, 12, 8)))
		_q.text_submitted.connect(func(_t): _search())
		sr.add_child(_q)
		sr.add_child(_sym("magnifyingglass", "Search", func(): _search(), "pill"))
		_body.add_child(sr)
		_results = menu.vbox(6)
		_body.add_child(_results)
		_show_results()
		_last_raw = ""

	## one of the game's buttons with an Apple symbol on it instead of a word
	func _sym(name_: String, fallback: String, f: Callable, kind := "ghost") -> Button:
		var b: Button = menu.button(fallback, kind, 14.0, Vector4(14, 8, 14, 8))
		b.custom_minimum_size = Vector2(menu.z(54), menu.z(40))
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", menu.zi(22))
		for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
			b.add_theme_color_override(c, Color("#fff4dc"))
		b.set_meta("kind", kind)
		b.pressed.connect(f)
		_iconed.append([b, name_])
		return b

	## shuffle and repeat light up as the game's orange pill when they're on
	func _lit(b: Button, on: bool) -> void:
		var kind := "pill" if on else "ghost"
		if String(b.get_meta("kind", "")) == kind:
			return
		b.set_meta("kind", kind)
		var nb: Button = menu.button("", kind, 14.0, Vector4(14, 8, 14, 8))
		for st in ["normal", "hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(st, nb.get_theme_stylebox(st))
		nb.free()

	## searching: the results come back as a list of songs, each with play now and play next
	func _search() -> void:
		var term := _q.text.strip_edges() if _q != null else ""
		if term == "":
			return
		AppleMusic.last_q = term
		AppleMusic.results = []
		_status = "Searching..."
		_show_results()
		if _q != null:
			_q.release_focus()
		# on the iPhone: the Music app's own search first (MusicKit); Apple's public song search if that can't answer
		if AppleMusic.available() and OS.get_environment("CR_MUSIC_FAKE") == "":
			OS.set_environment("CR_MUSIC_SEARCH", "")
			_waiting = term
			_wait_t = 0.0
			AppleMusic.send("search", term)
			return
		_web_search(term)

	## the Music app's answer, read each frame while waiting (CR_MUSIC_SEARCH); falls back after 6 s or on an error
	func _poll_search(dt: float) -> void:
		if _waiting == "":
			return
		_wait_t += dt
		var raw := OS.get_environment("CR_MUSIC_SEARCH")
		var j = JSON.parse_string(raw) if raw != "" else null
		if typeof(j) == TYPE_DICTIONARY and String(j.get("q", "")) == _waiting:
			var term := _waiting
			_waiting = ""
			if bool(j.get("ok", false)):
				var out: Array = []
				for r in j.get("results", []):
					if typeof(r) == TYPE_DICTIONARY and String(r.get("id", "")) != "":
						out.append({"id": String(r["id"]), "title": String(r.get("title", "")), "artist": String(r.get("artist", "")), "art": String(r.get("art", ""))})
				AppleMusic.results = out
				_status = "" if not out.is_empty() else "No songs found"
				_show_results()
			else:
				print("Apple Music search: ", j.get("err", ""), " - using the public song search")
				_web_search(term)
		elif _wait_t > 6.0:
			var term := _waiting
			_waiting = ""
			_web_search(term)

	## Apple's public song search (no MusicKit needed)
	func _web_search(term: String) -> void:
		if _http == null:
			_http = HTTPRequest.new()
			add_child(_http)
			_http.request_completed.connect(_on_results)
		_http.cancel_request()
		var cc := OS.get_locale().get_slice("_", 1).left(2).to_upper()
		if cc.length() != 2:
			cc = "US"
		_http.request("https://itunes.apple.com/search?media=music&entity=song&limit=100&country=%s&term=%s" % [cc, term.uri_encode()])

	func _on_results(res: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		var out: Array = []
		if res == HTTPRequest.RESULT_SUCCESS and code == 200:
			var j = JSON.parse_string(body.get_string_from_utf8())
			if typeof(j) == TYPE_DICTIONARY:
				# the same song comes back once per album it is on: keep one of each, then put the
				# songs whose artist or title holds the words typed first (the real artist before covers)
				var words := AppleMusic.last_q.to_lower().split(" ", false)
				var seen := {}
				var scored: Array = []
				for r in j.get("results", []):
					if typeof(r) != TYPE_DICTIONARY or not r.has("trackId"):
						continue
					var title := String(r.get("trackName", ""))
					var artist := String(r.get("artistName", ""))
					var key := (title + "|" + artist).to_lower()
					if seen.has(key):
						continue
					seen[key] = true
					var score := 0
					var la := artist.to_lower()
					var lt := title.to_lower()
					for w in words:
						if la.contains(w):
							score += 3
						if lt.contains(w):
							score += 2
					for junk in ["kidz bop", "lullab", "rockabye", "string quartet", "karaoke", "tribute"]:
						if la.contains(junk) or lt.contains(junk):
							score -= 6
					scored.append([score, scored.size(), {"id": str(int(r["trackId"])), "title": title, "artist": artist, "art": String(r.get("artworkUrl100", ""))}])
				scored.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
				for e in scored.slice(0, 25):
					out.append(e[2])
			_status = "" if not out.is_empty() else "No songs found"
		else:
			_status = "Couldn't reach Apple Music. Check the connection."
		AppleMusic.results = out
		_show_results()

	func _show_results() -> void:
		if _results == null:
			return
		for c in _results.get_children():
			c.queue_free()
		if _status != "":
			_results.add_child(menu.para(_status, 13.0, Color("#c2a58c"), 520.0))
		for r in AppleMusic.results:
			var row: HBoxContainer = menu.hbox(10)
			var art := TextureRect.new()
			art.custom_minimum_size = Vector2(menu.z(40), menu.z(40))
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(art)
			_cover(art, String(r["art"]))
			var tv: VBoxContainer = menu.vbox(1)
			tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tv.alignment = BoxContainer.ALIGNMENT_CENTER
			var t: Label = menu.label(String(r["title"]), menu.f_bold, 14.0, Color("#fff4dc"))
			t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			t.clip_text = true
			var a: Label = menu.label(String(r["artist"]), menu.f_med, 12.0, Color("#c2a58c"))
			a.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			a.clip_text = true
			tv.add_child(t)
			tv.add_child(a)
			row.add_child(tv)
			var id := String(r["id"])
			row.add_child(_sym("text.line.first.and.arrowtriangle.forward", "Next", func(): _go("upnext", id)))
			row.add_child(_sym("play.fill", "Play", func(): _go("store", id), "pill"))
			_results.add_child(row)
		_apply_icons()

	## a search result's cover, fetched once and kept for the session
	func _cover(tr: TextureRect, url: String) -> void:
		if url == "":
			return
		if AppleMusic.covers.has(url):
			tr.texture = AppleMusic.covers[url]
			return
		var h := HTTPRequest.new()
		add_child(h)
		h.request_completed.connect(func(res: int, code: int, _hd: PackedStringArray, body: PackedByteArray):
			h.queue_free()
			if res != HTTPRequest.RESULT_SUCCESS or code != 200:
				return
			var img := Image.new()
			if img.load_jpg_from_buffer(body) != OK and img.load_png_from_buffer(body) != OK:
				return
			var tx := ImageTexture.create_from_image(img)
			AppleMusic.covers[url] = tx
			if is_instance_valid(tr):
				tr.texture = tx)
		h.request(url)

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
		_poll_search(dt)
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
		_lit(_shuf, _shuf_on)
		_rep_mode = String(st.get("repeat", "off"))
		_set_icon(_rep, "repeat.1" if _rep_mode == "one" else "repeat", "Repeat 1" if _rep_mode == "one" else "Repeat")
		_lit(_rep, _rep_mode != "off")
		if st.has("title"):
			_title.text = String(st["title"]) if String(st["title"]) != "" else "Untitled"
			_artist.text = String(st.get("artist", ""))
			_dur = float(st.get("dur", 0.0))
			_pos = float(st.get("pos", 0.0))
		else:
			_title.text = "Nothing playing"
			_artist.text = "Press play, pick a playlist or search for a song below"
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
