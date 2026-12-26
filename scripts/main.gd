extends Node3D
## Race scene: Hawaiian Bay, eight karts, items. The simulation is in race.gd and kart.gd (ported
## from the web game, 120 Hz in _physics_process); this file draws it, interpolating between
## steps, and handles input, the HUD and the race flow.
## Keyboard (as on the web): arrows/WASD steer, Space/Down/S drift-brake, X/E/Enter first item,
## Z/Q/V second item, Shift/B keep an item behind, F look back, P or Esc pause, F11 full screen.
## Controller: left stick or d-pad, RT gas, LT drift, A/LB first item, B/RB second item, X look back, Start pause.

const LoadingView := preload("res://scripts/loading_view.gd")   # (by its file: a fresh checkout has no class list yet)
const BUILTIN_DIR := "res://assets/track"   # Hawaiian Bay ships inside the game; the other tracks sit in a "maps" folder
const ROSTER_JSON := "res://assets/kart/roster.json"
const ITEMS_SCENE := "res://assets/items/items.glb"
const CULL_DIST := 2600.0   # far clutter cells hide beyond this (the web uses 1500-2250 by preset)
const TRICK_NAMES := ["Backflip", "360 Spin", "Frontflip", "Barrel roll", "Barrel roll"]

var T: TrackData
var map_id := ""              # which track; "" = the CR_MAP setting, else Hawaiian Bay
var maps: Array = []         # {id, name, mi, theme, dir, builtin}
var world: Node3D            # everything that belongs to the loaded track (sky, lights, scenery)
var haz_lib: Node3D          # the track's moving hazards (traffic, walkers...), copied into each race
var race: Race
var roster := {}
var net_prefs := {}       # host: each joined player's chosen driver and kart
var item_set := {}        # Settings > Items: {name: false} for items switched off
var last_run := {}        # the player's last finished run against their best: {t, old, pb}
var ghost: Ghost          # your best run, raced against you
var ghost_on := true      # Settings > Best-run ghost
var was_last := false     # dropped to last place this race (for Comeback Kid)
var found_sc := {}        # hidden shortcuts found this race
var spec_k: Kart = null   # Last Slice: the kart the camera watches once you are out
var kart: Kart               # the player's kart (kept for the tests)
var kart_scenes := {}        # file -> PackedScene
var view: View
var fx: Fx
var hud: Hud
var rim: DirectionalLight3D
var post: ColorRect
var post_mat: ShaderMaterial
var water_mats: Array = []
var portraits := {}
var items_lib: Node3D
var cam: Camera3D
var sun: DirectionalLight3D
var env: Environment

var state := "countdown"     # countdown | race | finished | results
var cd := 3.2
var fin_t := 0.0
var cam_a := 0.0
var cam_base := Vector3.ZERO
var cam_look := Vector3.ZERO
var toy_room := AABB()   # a toy track's room (its walls and ceiling), for the sun's shadow range
var toy_room_on := false
var cam_sb := 0.0   # toy tracks: how much higher the road behind the kart is, and the slope ahead (eased)
var cam_sa := 0.0
var cam_snap := true
var shake_imp := 0.0
var cam_gp := 0.0
var cam_gr := 0.0
var cam_sx := 0.0
var cam_oy := 0.0
var cam_vy := 0.0
var cam_pvz := 0.0
var cam_pspd := 0.0
var cam_occ := 1.0
var cam_lb := false
var cam_bo := false
var cam_up := Vector3.UP
var fin_punch := 0.0
# (pc98) the cinematic finish (web patch 110)
var fin_on := false
var fin_tt := 0.0
var fin_shot := -1
var fin_cp := Vector3()
var fin_lk := Vector3()
var fin_side := 1.0
var fin_sp := 0.0
var fin_grp: Node3D = null
var fin_born := 0.0
var fin_ui: CanvasLayer = null
var fin_hud := true
var edge_c := Color.WHITE
var edge_a := 0.0
var edge_t := 0.0
var spd_fx := 0.0
var cull_list: Array = []    # {node, rect: Rect2 in ground x/z}
var cull_t := 0.0
var auto_drive := false      # set by the tests: the computer drives the player's kart
var gfx: Node                # Settings > Graphics > Test my phone (scripts/gfx_test.gd)
var paused := false
var time := 0.0
var last_lap := 1

var sfx: Sfx
var roll_tick := 0.0

# input
var touches := {}            # index -> "l" | "r" | "pedal"
var pad_used_at := -1e9
var item_queued := ""        # "fwd" | "fwd2" | "hold" | "hold2"
var pad_held := [false, false, false]
var pad_hold := [0, 0, 0]
var look_back := false         # the camera turned round (X, or the look key)
var aim_back := false          # the next item goes behind (look back, or the left stick pulled back)

# HUD
var ui_root: Control
var lbl_info: Label
var btn_fps: Button
var btn_res: Button
var panel_results: PanelContainer
var results_box: VBoxContainer
var panel_pause: PanelContainer
var icons := {}
var fps_cap := 60
var res_scale := 1.0
var is_phone := false
var steady2 := false   # Android: the slow way round scrambled bands on Adreno chips (Droid.steady_2d); drawing smaller cures them without it
var quality := 2             # 0 Low (the web look), 1 High, 2 Ultra
var hud_race: Control
var panel_menu: PanelContainer
var menu: Menu
var loading: Control
var sel := {"mode": "gp", "cls": "medium", "ri": 1, "cup": 0, "cpus": 7}   # the menu's choices
var gp := {}                 # Grand Prix in progress: {cup, race, pts: [8], tracks: [ids]}
const CLASS_MUL := {"small": 0.86, "medium": 1.0, "large": 1.14, "reverse": 1.14}
const CLASS_AI := {"small": "easy", "medium": "normal", "large": "hard", "reverse": "hard"}
var lbl_menu: Label
var ip_edit: LineEdit
var btn_start_net: Button
var btn_leave_net: Button
var btn_again: Button
var skip_menu := false       # tests go straight to the race
var test_look := false       # tests: look back
var test_hold := false       # tests: the race only moves when the test steps it (the screenshots match the web's step for step)
var shown_finish := false

# online, PC to PC: the host runs the race; everyone else sends their controls and draws what the host sends back
const NET_PORT := 24680
const SNAP_EVERY := 4        # physics steps between snapshots (30 a second)
var net_role := ""           # "" | "host" | "client"
var net_peers: Array[int] = []
var net_tick := 0
var net_snaps := 0
var net_snap_at := 0.0
var net_snap_dt := 1.0 / 30.0
var net_fresh := true
var net_out: Array = []
var net_addr := ""
var net_ready := false       # client: the connection to the host is up
var upnp_thread: Thread
var stats := {"used": {}, "spins": 0, "boxes": 0, "player_spins": 0, "abilities": {}}


## Godot 4.7's built-in menu actions have no controller buttons for accept and back: A presses the focused button
## and B goes back (the web: A selects, B back), as on every console
static func pad_menu_actions() -> void:
	for pair in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var have := false
		for e in InputMap.action_get_events(pair[0]):
			if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == pair[1]:
				have = true
		if not have:
			var jb := InputEventJoypadButton.new()
			jb.button_index = pair[1]
			jb.device = -1
			InputMap.action_add_event(pair[0], jb)


## how much a phone can draw (0 older, 1 middling, 2 recent), for its first graphics settings; the player can change them all in
## Settings. From the model ("iPhone18,2": its family number) and its memory: 2 is an A17 Pro or newer with 8 GB (iPhone 15 Pro
## and later), 1 an A15 or A16 (iPhone 13 and 14 families), 0 anything older (down to the iPhone 8 that iOS 16 still runs on).
static func phone_tier() -> int:
	var model := OS.get_model_name()
	var fam := 0
	if model.begins_with("iPhone"):
		fam = int(model.trim_prefix("iPhone").get_slice(",", 0))
	var gb := Droid.memory_gb()
	if fam >= 16 and gb >= 7.0:
		return 2
	if fam >= 14 and gb >= 3.5:
		return 1
	if fam == 0 and gb >= 7.0:     # (not an iPhone: an iPad or an Android phone, by its memory)
		return 2 if gb >= 11.0 and not Droid.on() else 1   # (Android: a lot of memory doesn't mean fast graphics, so 75% and no more to start)
	return 0


## a phone's first graphics settings for its tier: [quality, resolution, frame cap]
static func phone_defaults() -> Array:
	if Droid.on():
		var t := phone_tier()
		return [mini(t, 1), Droid.first_res(DisplayServer.screen_get_size(), t), 0]
	match phone_tier():
		2:
			return [1, 0.85, 0]      # shadows and glow, 85%, Auto: the ProMotion screen's 120 Hz, 60 once the phone warms up
		1:
			return [1, 0.75, 0]      # (0: no cap, as fast as the screen shows; Settings > Frame rate caps it)
		_:
			return [0, 0.67, 0]      # no shadows, 67%


func _ready() -> void:
	pad_menu_actions()
	Droid.test_args()
	is_phone = OS.has_feature("mobile") or DisplayServer.is_touchscreen_available() and OS.get_name() in ["iOS", "Android"]
	quality = int(phone_defaults()[0]) if is_phone else 2
	process_mode = Node.PROCESS_MODE_ALWAYS
	if auto_drive or skip_menu:
		Sandbox.no_save = true   # (the tests: nothing is read from or written to the player's Sandbox save)
	web = WebNet.new()
	web.name = "WebNet"
	web.main = self
	add_child(web)
	web.changed.connect(_web_changed)
	if not auto_drive and not skip_menu:
		_load_settings()
		_fit_window.call_deferred(true)
		GameCenter.sync()   # (iPhone) the achievements already won, to Game Center once the player is signed in
	Droid.steady_2d(self, steady2)
	if OS.get_environment("CR_QUALITY") != "" and Droid.on():
		quality = int(OS.get_environment("CR_QUALITY"))
	if OS.get_environment("CR_RES") != "" and Droid.on():
		res_scale = float(OS.get_environment("CR_RES"))
	get_viewport().size_changed.connect(func(): Droid.fit_drawing(get_viewport()))
	Droid.fit_drawing(get_viewport())
	# On a phone, put a loading screen up and let it be drawn before the heavy loading below: iOS closes an app that
	# takes about 20 seconds to show its first picture, and the first launches (building the shaders) took longer.
	# The loading screen goes up first and is drawn before the heavy loading below: iOS closes an app that takes about 20 seconds to
	# show its first picture (the first launches, building the shaders, took longer), and on a PC it beats a blank window.
	# (Not in the tests, where main is not the scene's root.)
	var boot_layer: CanvasLayer = null
	var boot: LoadingView = null
	if not auto_drive and not skip_menu and get_parent() == get_tree().root and DisplayServer.get_name() != "headless":
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		boot_layer = CanvasLayer.new()
		boot_layer.layer = 100
		boot = LoadingView.new()
		boot_layer.add_child(boot)
		add_child(boot_layer)
		for i in 2:
			await RenderingServer.frame_post_draw
	scan_maps()
	if map_id == "":
		map_id = OS.get_environment("CR_MAP")
	if OS.get_environment("CR_MODE") != "":
		sel["mode"] = OS.get_environment("CR_MODE")
	_bb_boot()
	_sb_boot()
	if map_id == "" or _map_info(map_id).is_empty():
		map_id = "bay"
	var f := FileAccess.open(ROSTER_JSON, FileAccess.READ)
	if f:
		roster = JSON.parse_string(f.get_as_text())
	_new_cpu_builds()
	_build_post()
	if boot != null:
		boot.set_text("Rolling out the dough…")
		boot.set_progress(0.25)
		Droid.say("%s at %d ms" % ["track", Time.get_ticks_msec()])
		await RenderingServer.frame_post_draw
	if not load_map(map_id):
		return
	if boot != null:
		boot.set_text("Adding the toppings…")
		boot.set_progress(0.7)
		Droid.say("%s at %d ms" % ["items", Time.get_ticks_msec()])
		await RenderingServer.frame_post_draw
	_load_items()
	fx = Fx.new()
	add_child(fx)
	fx.cam = cam
	view = View.new()
	add_child(view)
	sfx = Sfx.new()
	add_child(sfx)
	music = Music.new()
	add_child(music)
	music.on = music_on and not own_music
	music.level = music_level
	_build_hud()
	_apply_display()
	if sfx_vol < 0.99:
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, sfx_vol)))
		AudioServer.set_bus_mute(0, sfx_vol < 0.01)
	multiplayer.peer_connected.connect(_on_peer_in)
	multiplayer.peer_disconnected.connect(_on_peer_out)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	if skip_menu or auto_drive:
		sb_next = String(sel.get("mode", "")) == "sb"
		_start_race({})
	else:
		_to_menu("")
	if boot_layer != null:
		set_process(true)
		set_physics_process(true)
		set_process_input(true)
		boot.set_text("Out of the oven!")
		boot.done()
		# (kept up one more frame so the menu's first, slowest picture is drawn behind it)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		boot_layer.queue_free()
		if Droid.on():
			print("ANDROID READY: %d tracks, tier %d, %.1f GB, scale %.2f, %s, safe %s, heat %d" % [maps.size(), phone_tier(), Droid.memory_gb(), Droid.scale(), DisplayServer.window_get_size(), DisplayServer.get_display_safe_area(), Droid.heat()])   # (tools/android_check.sh waits for this)


# ---------------------------------------------------------------- world

func _hex(s, fallback: Color) -> Color:
	if typeof(s) == TYPE_STRING and String(s).begins_with("#"):
		return Color.html(s)
	return fallback


## where the exported tracks live: CR_MAPS, a "maps" folder next to the game, or res://maps while developing
static func maps_dirs() -> Array:
	var out: Array = []
	var e := OS.get_environment("CR_MAPS")
	if e != "":
		out.append(e)
	out.append(OS.get_executable_path().get_base_dir().path_join("maps"))
	out.append("res://maps" if Droid.on() else ProjectSettings.globalize_path("res://maps"))   # (Android: inside the app, tools/android_pack.py)
	return out


## the track folders in a maps folder. Android can't list the files inside an app, so they come with a list
static func _map_subs(d: String) -> Array:
	var lp := d.path_join("list.json")
	if d.begins_with("res://") and FileAccess.file_exists(lp):
		var j = JSON.parse_string(FileAccess.get_file_as_string(lp))
		return j if j is Array else []
	var da := DirAccess.open(d)
	return Array(da.get_directories()) if da != null else []


func scan_maps() -> void:
	maps.clear()
	var seen := {}
	for d in maps_dirs():
		for sub in _map_subs(String(d)):
			var dir: String = String(d).path_join(sub)
			if seen.has(sub) or not FileAccess.file_exists(dir.path_join(sub + ".json")) or not FileAccess.file_exists(dir.path_join(sub + ".gltf")):
				continue
			var info := {"id": sub, "name": sub.capitalize(), "mi": 99, "theme": "bay", "dir": dir, "builtin": false}
			var ip := dir.path_join(sub + ".info.json")
			if FileAccess.file_exists(ip):
				var j = JSON.parse_string(FileAccess.get_file_as_string(ip))
				if typeof(j) == TYPE_DICTIONARY:
					for key in ["name", "mi", "theme", "cup", "battle", "sb"]:   # ("battle": a Balloon Battle arena, never a race track; "sb": the place's Sandbox card)
						if (j as Dictionary).has(key):
							info[key] = j[key]
			seen[sub] = true
			maps.append(info)
	if not seen.has("bay") and FileAccess.file_exists(BUILTIN_DIR + "/bay.json"):
		maps.append({"id": "bay", "name": "Hawaiian Bay", "mi": 1, "theme": "bay", "cup": 0, "dir": BUILTIN_DIR, "builtin": true})
	maps.sort_custom(func(a, b): return int(a["mi"]) < int(b["mi"]))


func _map_info(id: String) -> Dictionary:
	for m in maps:
		if m["id"] == id:
			return m
	return {}


# ---------------------------------------------------------------- Balloon Battle: its one arena (web MAPS[..].battle)

## the Balloon Battle arena's id, or "" when this copy's maps folder has none
func _bb_map() -> String:
	for m in maps:
		if bool(m.get("battle", false)):
			return String(m["id"])
	return ""


## the first real track (the web's map 0): where the game goes when it leaves the arena
func _first_track() -> String:
	for m in maps:
		if not bool(m.get("battle", false)):
			return String(m["id"])
	return ""


## how many tracks there are to race on (the arena is not one of them)
func _n_tracks() -> int:
	var n := 0
	for m in maps:
		if not bool(m.get("battle", false)):
			n += 1
	return n


## at start-up the mode and the map come back from the settings separately (web boot: if(mode==='bb')mapIdx=bi; else
## if(MAPS[mapIdx].battle)mapIdx=0). The arena is only ever loaded in its own mode, and the mode only with its arena.
func _bb_boot() -> void:
	var arena := _bb_map()
	if String(sel.get("mode", "")) == "bb":
		if arena == "":
			sel["mode"] = "single"   # this copy has no arena in its maps folder
		else:
			map_id = arena
	elif map_id != "" and bool(_map_info(map_id).get("battle", false)):
		map_id = ""   # (the usual first track is chosen just below)


## the menu's mode changed (web modeSeg): choosing Balloon Battle loads its arena behind the menu, leaving the mode leaves the arena
func _bb_mode_map() -> void:
	if state != "menu" or T == null:
		return
	if String(sel.get("mode", "")) == "bb":
		var arena := _bb_map()
		if arena != "" and (arena != map_id or _preview_busy):
			_menu_preview_map(arena)
	elif T.battle or (_preview_busy and bool(_map_info(_preview_want).get("battle", false))):
		var id := _first_track()
		if id != "":
			_menu_preview_map(id)


## web bbNoNet: Balloon Battle is played off line for now. Hosting or joining a friends' race leaves the mode and its arena
## (called from _web_host_room, _web_join, _menu_host and _menu_join; nothing in webnet.gd knows about the mode).
func _bb_no_net() -> void:
	_sb_no_net()   # (Sandbox is off line too: web bbNoNet covers both modes)
	if String(sel.get("mode", "")) == "bb":
		sel["mode"] = "single"
		if menu != null:
			menu.mode = "single"
	if menu != null and bool(_map_info(menu.map_id).get("battle", false)):
		menu.map_id = _first_track()
	if T == null or not T.battle:
		return
	var id := _first_track()
	if id == "":
		return
	# the arena is behind the menu: put the first track there instead, and bring back the sheet this was asked from
	var in_menu := state == "menu"
	var sheet := menu.modal_kind if (menu != null and menu.modal != null) else ""
	if not load_map(id):
		return
	_start_race({}, in_menu)
	if in_menu:
		state = "menu"
		hud_race.visible = false
		menu.visible = true
		if sheet != "":
			menu.show_modal(sheet)


# ---------------------------------------------------------------- Sandbox (scripts/sandbox.gd; web tools/mini/sandbox.js)
## Free roam: one kart, no clock, no laps, every track a place, places joined by passages. The mode's own logic is in
## scripts/sandbox.gd (ground, walls, coins, gates), its drawing in scripts/sandbox_view.gd, its map in
## scripts/sandbox_map.gd. Here: starting it, travelling, the race from the start line and the way back, Park, the keys.
## Off line only. Everything below is reached only with sel["mode"] == "sb" or race.sb != null.
const Sandbox := preload("res://scripts/sandbox.gd")           # (by their files, not class names: a fresh checkout has no class list yet)
const SandboxView := preload("res://scripts/sandbox_view.gd")
const SandboxActs := preload("res://scripts/sandbox_acts.gd")
const SandboxMap := preload("res://scripts/sandbox_map.gd")
var _sb_hops := {}
## (pc76, web SB_COST from tools/neon/sbcost.py) each place's driving distances: "a>b" from the gate to a to the gate to b, "@flag" the start line
const SB_COST := {"backyard": {"kitchen>@flag": 1174}, "basil": {"margherita>@flag": 3068, "margherita>mozz": 3359, "margherita>spiral": 3510, "mozz>@flag": 1600, "mozz>margherita": 3359, "mozz>spiral": 3643, "spiral>@flag": 2057, "spiral>margherita": 3510, "spiral>mozz": 3643}, "bay": {"lagoon>@flag": 3700, "lagoon>margherita": 3744, "margherita>@flag": 2573, "margherita>lagoon": 3744}, "bedroom": {"garage>@flag": 1195, "garage>kitchen": 1623, "kitchen>@flag": 1054, "kitchen>garage": 1623}, "burn": {"frosty>@flag": 3009, "frosty>glacier": 4013, "glacier>@flag": 1928, "glacier>frosty": 4013}, "calzone": {"lagoon>@flag": 1371, "lagoon>tour": 4272, "tour>@flag": 3398, "tour>lagoon": 4272}, "frosty": {"burn>@flag": 2446, "burn>spiral": 3649, "spiral>@flag": 3101, "spiral>burn": 3649}, "garage": {"bedroom>@flag": 1472, "bedroom>margherita": 1686, "margherita>@flag": 231, "margherita>bedroom": 1686}, "glacier": {"burn>@flag": 3844, "burn>peak": 4241, "peak>@flag": 399, "peak>burn": 4241}, "grid": {"holo>@flag": 3167, "holo>laser": 4766, "laser>@flag": 3167, "laser>holo": 4766}, "holo": {"grid>@flag": 5056, "grid>napoli": 7633, "napoli>@flag": 5056, "napoli>grid": 7633}, "kitchen": {"backyard>@flag": 1199, "backyard>bedroom": 650, "bedroom>@flag": 1525, "bedroom>backyard": 650}, "lagoon": {"bay>@flag": 1982, "bay>calzone": 4127, "calzone>@flag": 2536, "calzone>bay": 4127}, "laser": {"grid>@flag": 5385, "grid>synth": 7113, "synth>@flag": 5145, "synth>grid": 7113}, "margherita": {"basil>@flag": 255, "basil>bay": 3490, "basil>garage": 3054, "basil>oven": 2080, "bay>@flag": 3281, "bay>basil": 3490, "bay>garage": 3345, "bay>oven": 2080, "garage>@flag": 2831, "garage>basil": 3054, "garage>bay": 3345, "garage>oven": 3813, "oven>@flag": 1992, "oven>basil": 2080, "oven>bay": 2080, "oven>garage": 3813}, "moon": {"napoli>@flag": 1559, "napoli>peaks": 4272, "peaks>@flag": 3290, "peaks>napoli": 4272}, "mozz": {"basil>@flag": 2683, "basil>napoli": 4030, "napoli>@flag": 1985, "napoli>basil": 4030}, "napoli": {"holo>@flag": 552, "holo>moon": 3808, "holo>mozz": 3283, "moon>@flag": 3595, "moon>holo": 3808, "moon>mozz": 3680, "mozz>@flag": 2731, "mozz>holo": 3283, "mozz>moon": 3680}, "oven": {"margherita>@flag": 3461, "margherita>spiral": 4189, "spiral>@flag": 2304, "spiral>margherita": 4189}, "peak": {"glacier>@flag": 2046, "glacier>synth": 4330, "synth>@flag": 2675, "synth>glacier": 4330}, "peaks": {"moon>@flag": 604}, "spiral": {"basil>@flag": 4455, "basil>frosty": 2736, "basil>oven": 1824, "frosty>@flag": 1952, "frosty>basil": 2736, "frosty>oven": 4559, "oven>@flag": 2631, "oven>basil": 1824, "oven>frosty": 4559}, "synth": {"laser>@flag": 4585, "laser>peak": 6914, "peak>@flag": 4585, "peak>laser": 6914}, "tour": {"calzone>@flag": 1124}}
var _sb_rt := {}


## (pc76, web sbRouteNext) the first place on the quickest drivable way to `to`'s start line; "" when the table does not know it
func _sb_route_next(sb, to: String) -> String:
	var now := Time.get_ticks_msec()
	if not _sb_rt.is_empty() and String(_sb_rt["to"]) == to and String(_sb_rt["reg"]) == String(sb.id) and now - int(_sb_rt["t"]) < 500:
		return String(_sb_rt["v"])
	var v := ""
	if SB_COST.has(to):
		var T0: TrackData = T
		var road := String(sb.kind) == "road"
		var kj := 0
		var cum: Array = []
		if road:
			cum.append(0.0)
			for j in range(1, T0.N + 1):
				cum.append(float(cum[j - 1]) + Vector2(T0.px[j % T0.N] - T0.px[j - 1], T0.py[j % T0.N] - T0.py[j - 1]).length())
			var bd := 1e18
			for j in range(0, T0.N, 2):
				var d := Vector2(T0.px[j] - kart.x, T0.py[j] - kart.y).length_squared()
				if d < bd:
					bd = d
					kj = j
		var Q: Array = []
		for g in sb.gates:
			var c := 0.0
			if road and int(g.get("j", -1)) >= 0:
				var L: float = cum[T0.N]
				var dd: float = absf(float(cum[kj]) - float(cum[int(g["j"])]))
				c = minf(dd, L - dd)
			else:
				c = Vector2(float(g["x"]) - kart.x, float(g["z"]) - kart.y).length() * 1.15
			Q.append({"r": String(g["to"]), "f": String(sb.id), "c": c, "first": String(g["to"])})
		var seen := {}
		var best := {}
		while not Q.is_empty():
			Q.sort_custom(func(a, b): return float(a["c"]) < float(b["c"]))
			var q: Dictionary = Q.pop_front()
			var key := String(q["r"]) + "|" + String(q["f"])
			if seen.has(key):
				continue
			seen[key] = true
			if not best.is_empty() and float(q["c"]) >= float(best["c"]):
				break
			var T: Dictionary = SB_COST.get(String(q["r"]), {})
			if String(q["r"]) == to:
				var c2 := float(q["c"]) + float(T.get(String(q["f"]) + ">@flag", 0.0))
				if best.is_empty() or c2 < float(best["c"]):
					best = {"c": c2, "first": q["first"]}
				continue
			for kk in T:
				var ab := String(kk).split(">")
				if ab[0] != String(q["f"]) or ab[1] == "@flag" or not Sandbox.has_place(ab[1]):
					continue
				Q.append({"r": ab[1], "f": String(q["r"]), "c": float(q["c"]) + float(T[kk]), "first": q["first"]})
		if not best.is_empty():
			v = String(best["first"])
	_sb_rt = {"to": to, "reg": String(sb.id), "t": now, "v": v}
	return v


## (pc74, web sbNextHop) the next place on the shortest way from one place to another, over the map's links, both ways
func _sb_next_hop(from: String, to: String) -> String:
	var key := from + ">" + to
	if _sb_hops.has(key):
		return _sb_hops[key]
	var adj := {}
	var add := func(a: String, b: String) -> void:
		if not Sandbox.has_place(a) or not Sandbox.has_place(b):
			return
		if not adj.has(a):
			adj[a] = {}
		if not adj.has(b):
			adj[b] = {}
		adj[a][b] = true
		adj[b][a] = true
	for a in SandboxMap.LINKS:
		for b in SandboxMap.LINKS[a]:
			add.call(String(a), String(b))
	for a in SandboxMap.HOUSE_GATES:
		for g in SandboxMap.HOUSE_GATES[a]:
			add.call(String(a), String(g[3]))
	var prev := {from: ""}
	var q: Array = [from]
	while not q.is_empty():
		var c: String = q.pop_front()
		if c == to:
			break
		for n in (adj.get(c, {}) as Dictionary).keys():
			if not prev.has(n):
				prev[n] = c
				q.append(n)
	var hop := ""
	if prev.has(to):
		var c2 := to
		while String(prev[c2]) != from and String(prev[c2]) != "":
			c2 = String(prev[c2])
		hop = c2
	_sb_hops[key] = hop
	return hop


## (pc74, web sbDelAim / sbDelArrow) the delivery's arrow: [angle on the screen, what it points at]
func _sb_del_arrow(sb) -> Array:
	var A: Dictionary = SandboxActs.act
	if A.is_empty() or String(A["a"]["kind"]) != "deliver" or kart == null or cam == null or sb_trav:
		_sb_arrow3d(false)
		return []
	var to := String(A["a"]["to"])
	var tx := 0.0
	var tz := 0.0
	var say := ""
	if String(sb.id) == to:
		if not sb.has_flag:
			_sb_arrow3d(false)
			return []
		tx = float(sb.flag[0])
		tz = float(sb.flag[2])
		say = "Start line"
	else:
		var hop := _sb_route_next(sb, to)   # (pc76: the quickest drivable way)
		if hop == "":
			hop = _sb_next_hop(String(sb.id), to)
		var gate = null
		for g in sb.gates:
			if String(g["to"]) == hop:
				gate = g
		if gate == null:
			_sb_arrow3d(false)
			return []
		tx = float(gate["x"])
		tz = float(gate["z"])
		var m := _map_info(hop)
		say = "To " + String(m.get("name", hop))
	var dx := tx - kart.x
	var dz := tz - kart.y
	_sb_arrow3d(true, atan2(-dz, dx))
	return [0.0, "%s · %d m" % [say, int(round(Vector2(dx, dz).length() * 0.25))]]


## (pc74, web sbDel3D; the owner: "make the arrow a 3d orange arrow that changes direction based on where you need to go and the
## direction the car is facing") a 3D orange arrow floating above the kart, turned in the world toward where to drive; it bobs a little
var _sb_a3: Node3D = null
func _sb_arrow3d(on: bool, yaw := 0.0) -> void:
	if not on or kart == null or cam == null:
		if _sb_a3 != null:
			_sb_a3.visible = false
		return
	if _sb_a3 == null or not is_instance_valid(_sb_a3):
		_sb_a3 = Node3D.new()
		var poly := CSGPolygon3D.new()
		poly.polygon = PackedVector2Array([Vector2(9, 0), Vector2(1.5, 5.6), Vector2(1.5, 1.7), Vector2(-5, 1.7), Vector2(-5, -1.7), Vector2(1.5, -1.7), Vector2(1.5, -5.6)])
		poly.depth = 1.0
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("#ff7a12")
		m.emission_enabled = true
		m.emission = Color("#ff5a00")
		m.emission_energy_multiplier = 0.12   # (lit and shaded by the scene: the owner asked for lighting and shadows)
		m.roughness = 0.35
		poly.material = m
		poly.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		poly.rotation = Vector3(-PI / 2.0, 0, 0)   # (the outline lies flat, pointing +x)
		poly.position = Vector3(0, 0.8, 0)
		var tilt := Node3D.new()
		tilt.rotation = Vector3(0, 0, -0.75)
		tilt.add_child(poly)
		_sb_a3.add_child(tilt)
		_sb_a3.scale = Vector3.ONE * 0.8
	var host: Node = (view.views[kart]["g"] as Node3D).get_parent() if view != null and view.views.has(kart) else null   # (beside the kart's own model: the same space)
	if host == null:
		return
	if _sb_a3.get_parent() != host:
		if _sb_a3.get_parent() != null:
			_sb_a3.get_parent().remove_child(_sb_a3)
		host.add_child(_sb_a3)
	_sb_a3.visible = true
	var tt := Time.get_ticks_msec() / 1000.0
	_sb_a3.position = Vector3(kart.x, kart.wy + 19.0 + sin(tt * 2.4) * 0.5, kart.y)
	_sb_a3.rotation.y += wrapf(yaw - _sb_a3.rotation.y, -PI, PI) * 0.2
const SandboxWarp := preload("res://scripts/sandbox_warp.gd")
const WorldBuild := preload("res://scripts/world_build.gd")
var sb_next := false       # the race about to be set up is a drive in Sandbox (never the menu's background race)
var sb_back := ""          # the place a race from the start line goes back to (web SB.back)
var sb_trav := false       # travelling: from the moment a journey starts until the kart is in the next place (web SB.trav)
var sb_warp: Node3D = null # the one tunnel behind every passage (scripts/sandbox_warp.gd)
var sb_tun = null          # the corridor of the journey in hand (Sandbox.Tun), until the camera has followed the kart out
var sb_go := {}            # the journey in hand: {mode "gate" | "map", to, at, wb (the place being built), stage, n ...}
var sb_trash: Array = []   # the place left behind, freed a little every frame
var sb_view: Node3D = null # the coins, the flag, the gates of the place
var sb_cover: Control = null
var sb_map_ui = null       # the map sheet while it is open
var sb_map_from := ""      # "drive" or "pause": where closing the map goes back to (web SBM.from)
var sb_pgas := false       # the controller's throttle last frame (pressing it again lets Park off)
var sb_pdl := false        # the D-pad's left and right last frame (in Sandbox they step the speed slider)
var sb_pdr := false
var sb_spd_drag := -2      # the slider being dragged: -1 by the mouse, a touch's index, -2 nobody


## the speed slider is on the screen: Sandbox, driving or counting down, not under the map or the pause menu, not
## travelling (web sbSpdUi: show)
func _sb_spd_shown() -> bool:
	return race != null and race.sb != null and (state == "race" or state == "countdown") and not paused and not sb_trav 		and sb_map_ui == null and not (menu != null and menu.visible) and hud != null and hud_race.visible


## the slider set from where the pointer is on its track (web sbSpdUi: at)
func _sb_spd_at(p: Vector2) -> void:
	var r: Rect2 = hud.sb_spd_track()
	Sandbox.spd_set(0.25 + 0.75 * clampf((r.end.y - p.y) / maxf(1.0, r.size.y), 0.0, 1.0))
var sb_arrived := 0        # counts arrivals (the tests wait on it)


## the places this copy has: the maps exported with a Sandbox block (their info card says so)
func _sb_places() -> void:
	var pl := {}
	for m in maps:
		if m.get("sb") is Dictionary and not bool(m.get("battle", false)):
			pl[String(m["id"])] = m["sb"]
	Sandbox.places = pl


func _sb_has(id: String) -> bool:
	return _map_info(id).get("sb") is Dictionary


## where Sandbox starts when the chosen track is not a place: the back garden, else the first place there is
## (web: sbRegOf(MAPS[mapIdx].id) ? mapIdx : backyard)
func _sb_first() -> String:
	if _sb_has("backyard"):
		return "backyard"
	for m in maps:
		if _sb_has(String(m["id"])):
			return String(m["id"])
	return ""


## at start-up: the mode needs a place. With none in the maps folder the mode falls back to a single race.
func _sb_boot() -> void:
	_sb_places()
	if String(sel.get("mode", "")) != "sb":
		return
	if _sb_first() == "":
		sel["mode"] = "single"
	elif map_id == "" or not _sb_has(map_id):
		map_id = _sb_first()


## hosting or joining a friends' race leaves the mode (web bbNoNet: if(mode!=='bb'&&mode!=='sb')return)
func _sb_no_net() -> void:
	sb_back = ""
	if String(sel.get("mode", "")) == "sb":
		sel["mode"] = "single"
		if menu != null:
			menu.mode = "single"


## Sandbox has just been set up on this place (called from _start_race): its drawing, its HUD, a short countdown
func _sb_started() -> void:
	var sb = race.sb
	_sb_view_clear()
	sb_view = SandboxView.new()
	sb_view.name = "SandboxView"
	add_child(sb_view)
	sb_view.setup(sb, T, maps)
	if sb_warp == null:
		sb_warp = SandboxWarp.new()
		sb_warp.name = "SandboxWarp"
		add_child(sb_warp)
		# (the water's shader and its wave pictures, made now, under the loading screen: the first place with water that
		#  is travelled to would otherwise have the main thread make them in the middle of a tunnel)
		if hd_on and quality >= 1 and OS.get_environment("CR_HD") != "0":
			HdWater.prewarm()
	if sb_shop_put:
		sb_shop_put = false
		sb.shop_put(kart)
	hud.pb_text = ""
	hud.sb_race = ""
	hud.sb_hold = []
	hud.sb_cls = String({"small": "50cc", "medium": "100cc", "large": "200cc", "reverse": "Reverse"}.get(String(sel["cls"]), "100cc"))
	sb_pgas = false
	sb_cam_f = 1.0


func _sb_view_clear() -> void:
	if sb_view != null and is_instance_valid(sb_view):
		sb_view.queue_free()
	sb_view = null
	_sb_peers_clear()


# ---------------------------------------------------------------- Sandbox on line (web patch 46)
## a friends' room starts Sandbox here (the host chose it; or the host's 'sbgo' to this guest)
func _web_sb_start(mid: String) -> void:
	sel["mode"] = "sb"
	if menu != null:
		menu.mode = "sb"
		menu.close_modal()
		menu.visible = false
	_race_on(mid)


## this PC's place for the room (webnet _sb_send)
func _sb_mine() -> Dictionary:
	if race == null or race.sb == null or kart == null:
		return {}
	return {"reg": map_id, "x": snappedf(kart.x, 0.01), "y": snappedf(kart.y, 0.01), "z": snappedf(kart.wy, 0.01), "a": snappedf(kart.ma, 0.0001),
		"sp": snappedf(kart.speed, 0.01), "nm": web.name_, "ri": int(sel["ri"]), "tr": 1 if (sb_trav or state != "race") else 0}


var sb_peer_nodes := {}    # id -> {g, key, tag}
func _sb_peers_clear() -> void:
	for id in sb_peer_nodes:
		var n: Dictionary = sb_peer_nodes[id]
		if is_instance_valid(n["g"]):
			(n["g"] as Node).queue_free()
	sb_peer_nodes.clear()


## each frame: friends in this place drawn 100 ms behind, between the places they sent (web sbnRender); others in the corner list
func _sb_peers_frame() -> void:
	if not web.sbx or race == null or race.sb == null or world == null:
		if not sb_peer_nodes.is_empty():
			_sb_peers_clear()
		if hud != null:
			hud.sb_friends = ""
		return
	var now := Time.get_ticks_msec()
	var lines: Array = []
	for id in web.sb_peers.keys():
		var P: Dictionary = web.sb_peers[id]
		if now - int(P["at"]) > 5000:
			web.sb_peers.erase(id)
			if sb_peer_nodes.has(id):
				(sb_peer_nodes[id]["g"] as Node).queue_free()
				sb_peer_nodes.erase(id)
			continue
		var here := String(P["reg"]) == map_id
		lines.append(String(P["nm"]) + " · " + ("here" if here else String(_sb_place_name(String(P["reg"])))))
		var show := here and not bool(P["tr"]) and state == "race" and not sb_trav and not (P["s"] as Array).is_empty()
		var key := JSON.stringify([int(P["ri"]), P.get("b")])
		var N: Dictionary = sb_peer_nodes.get(id, {})
		if show and (N.is_empty() or String(N["key"]) != key):
			if not N.is_empty():
				(N["g"] as Node).queue_free()
			var g := Node3D.new()
			var spec = P.get("b")
			var built: Dictionary = KartBuilder.build(spec if spec is Dictionary else {"b": 0, "w": 0, "g": 0, "p": 0, "t": ""}, int(P["ri"])) if KartBuilder.ready() else {}
			if built.is_empty():
				continue
			g.add_child(built["node"])
			var meta: Dictionary = built.get("meta", {})
			g.scale = Vector3.ONE * float(meta.get("scale", 1.76))
			var tag := Label3D.new()
			tag.text = String(P["nm"])
			tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			tag.no_depth_test = true
			tag.font_size = 48
			tag.outline_size = 10
			tag.modulate = Color("#fff4dc")
			tag.pixel_size = 0.004
			tag.position = Vector3(0, 9.0, 0)
			g.add_child(tag)
			world.add_child(g)
			N = {"g": g, "key": key}
			sb_peer_nodes[id] = N
		if N.is_empty():
			continue
		var gn: Node3D = N["g"]
		gn.visible = show
		if not show:
			continue
		var S: Array = P["s"]
		var t := float(now - 100)
		var A: Dictionary = S[0]
		var B: Dictionary = S[S.size() - 1]
		for i in range(S.size() - 1, 0, -1):
			if float(S[i - 1]["t"]) <= t:
				A = S[i - 1]
				B = S[i]
				break
		var x: float
		var y: float
		var z: float
		var a: float
		if t >= float(B["t"]):
			var e := minf(0.2, (t - float(B["t"])) / 1000.0)
			x = float(B["x"]) + cos(float(B["a"])) * float(B["sp"]) * e
			y = float(B["y"]) + sin(float(B["a"])) * float(B["sp"]) * e
			z = float(B["z"])
			a = float(B["a"])
		else:
			var f := clampf((t - float(A["t"])) / maxf(1.0, float(B["t"]) - float(A["t"])), 0.0, 1.0)
			x = lerpf(float(A["x"]), float(B["x"]), f)
			y = lerpf(float(A["y"]), float(B["y"]), f)
			z = lerpf(float(A["z"]), float(B["z"]), f)
			a = lerp_angle(float(A["a"]), float(B["a"]), f)
		gn.transform = Transform3D(Basis(Vector3.UP, -a) * Basis.from_scale(gn.scale), Vector3(x, z, y))
	if hud != null:
		hud.sb_friends = "
".join(lines)


func _sb_place_name(id: String) -> String:
	var info := _map_info(id)
	return String(info.get("name", id))


## each physics step in Sandbox, after the race's own: what the mode asks of the game
func _sb_tick() -> void:
	var sb = race.sb
	if sb.travel != null and sb_go.is_empty() and kart.tun != null and not kart.tun.swapped:
		_sb_go_gate(sb.travel)
	if sb.arrived:
		sb.arrived = false
		_sb_out()
	hud.sb_race = ("Race here: " + T.title) if (sb.race_near and state == "race" and not sb_trav) else ""
	if hud.sb_race == "" and not sbi_ask.is_empty():
		_sbi_pick("c")
	# things to do (scripts/sandbox_acts.gd): the offer at a marker, the bar while one runs, the panel when one ends
	hud.sb_act = sb.acts.offer() if (sb.acts != null and state == "race" and not sb_trav and hud.sb_race == "") else []
	hud.sb_bar = SandboxActs.bar() if state == "race" and not sb_trav else []
	hud.sb_arrow = _sb_del_arrow(sb) if not hud.sb_bar.is_empty() else []   # (pc74, web patch 74)
	if hud.sb_bar.is_empty():
		_sb_arrow3d(false)
	if not SandboxActs.ended.is_empty() and sb_act_ui == null:
		_sb_act_end(SandboxActs.ended)
	if sb.shop_want:
		sb.shop_want = false
		_sb_cine_start()   # (pulling in: web v205 patch 41; then the driver screen)


# ---------------------------------------------------------------- Sandbox: travelling without a stop
## The owner: "i dont want the streaks to freeze for a second it should be the player continusously driving and eventually
## the new map will load and the driver will drive out but the game will never freeze or stop to load it will be one fluid
## drive through the tunnel right out to the other side".
##
## THROUGH A GATE. The kart commits to a gate (scripts/sandbox.gd tick -> _commit): from then on it drives the tunnel's
## own corridor (Sandbox.Tun), drawn by the one tunnel that belongs to no place (scripts/sandbox_warp.gd), for as long as
## the next place takes. That place is built on another thread (scripts/world_build.gd). What is left for this thread is
## spread over many frames, each stage hidden by the tunnel, which by then is all the camera can see:
##   build   the thread is at work; the kart drives on
##   ready   wait until the camera is deep inside (the tunnel's own light fully on, sandbox_warp.gd `f` = 1)
##           then: the old place leaves the tree (to be freed a little a frame) and the new one's sky and lights come in
##   in      the new place's pieces walk into the tree, a few milliseconds' worth a frame
##   warm    a few frames for the renderer to have drawn all of it once, behind the tunnel
##   swap    the corridor is laid onto the gate the kart comes out of, and the kart, the camera and the sparks are moved
##           by the same step: the same picture before and after. The kart itself is kept (its model, its speed, its
##           wheels, its sound) and handed to the new place's Race
##   after   the new place's item boxes, pads and hazards, one a frame
## The kart then drives the rest of the tunnel and out of the mouth (sandbox.gd _leave_tun -> _sb_out); the tunnel is put
## away once the camera has followed it (_sb_tun_over).
## BY THE MAP. The same build and the same stages under a cover whose streaks keep moving (nothing blocks any more);
## the kart is set down at the start line and the cover lifts.
## IF IT FAILS the kart comes back out of the gate it went in by, with a word; nothing of the old place has been touched.
## An ordinary race's loading (load_map, blocking) is not changed by any of this.

## a place to be built on another thread, started
func _sb_build_start(to: String, at: String) -> Variant:
	var wb = WorldBuild.new()
	wb.id = to
	wb.at = at
	wb.info = _map_info(to)
	wb.opt = {"look": look, "is_phone": is_phone, "hd": hd_on, "quality": quality, "plus": pc_plus and quality >= 2 and not is_phone}
	wb.maps = maps
	wb.roster = roster
	wb.pri = int(sel["ri"])
	wb.cls = String(sel["cls"])
	wb.build = _my_build().duplicate(true)
	if music != null and music.ready() and not auto_drive:
		# (the place's song, read on the thread too: the music then finds it already loaded)
		var mk := String(music.info.get("maps", {}).get(to, ""))
		var ms: Dictionary = music.info.get("songs", {}).get(mk, {})
		if not ms.is_empty():
			wb.song = Music.DIR + String(ms["file"])
	wb.start()
	return wb


## the kart has committed to a gate (it is in the corridor already): the next place is started
func _sb_go_gate(g: Dictionary) -> void:
	sb_tun = kart.tun
	sb_warp.tun = sb_tun
	sb_trav = true
	hud.sb_hold = race.sb.readout()
	var to := String(g["to"])
	sb_go = {"mode": "gate", "to": to, "at": String(g.get("at", "")), "stage": "build", "n": 0, "t0": Time.get_ticks_msec(), "wb": null}
	if _sb_has(to):
		sb_go["wb"] = _sb_build_start(to, String(g.get("at", "")))
	else:
		sb_go["stage"] = "fail"
		sb_go["err"] = "that place is not here"


## by the map (and from the tests): the next place under the cover, the kart set down at gate `at`, or behind the start
## line when `at` is "" (web sbTravel)
func _sb_travel(to: String, at: String) -> void:
	if sb_trav or race == null or race.sb == null or not sb_go.is_empty():
		return
	if not _sb_has(to):
		return
	if SandboxActs.retry == "" and not SandboxActs.act.is_empty():
		_toast("No fast travel during a mission: drive there")   # (pc74: refused, not the mission ended)
		return
	sb_trav = true
	_sb_cover_on()
	sb_go = {"mode": "map", "to": to, "at": at, "stage": "build", "n": 0, "t0": Time.get_ticks_msec(), "wb": null, "sp": maxf(70.0, absf(kart.speed))}
	if to == map_id:
		sb_go["stage"] = "same"   # (this place's own start line: nothing to build)
	else:
		sb_go["wb"] = _sb_build_start(to, at)


## every frame: the journey in hand, one stage at a time (see above), and the old place's pieces freed a few at a time
func _sb_go_tick(dt: float) -> void:
	_sb_trash_tick()
	if sb_go.is_empty():
		return
	var wb = sb_go.get("wb")
	var gate: bool = String(sb_go["mode"]) == "gate"
	sb_go["n"] = int(sb_go["n"]) + 1
	match String(sb_go["stage"]):
		"build":
			if wb.done():
				wb.join()
				sb_go["ms_build"] = Time.get_ticks_msec() - int(sb_go["t0"])
				if not wb.ok:
					sb_go["err"] = String(wb.err)
					wb.discard()
					sb_go["wb"] = null
					sb_go["stage"] = "fail"
				else:
					sb_go["stage"] = "ready"
		"ready":
			if gate:
				# the tunnel takes the size of the gate ahead while it waits
				if not sb_go.has("fout"):
					sb_go["fout"] = _sb_frame_out(wb.race.sb, String(sb_go["at"]))
					sb_tun.hw_to = float(sb_go["fout"]["hw"])
					sb_tun.rx_to = float(sb_go["fout"]["rx"])
					sb_tun.ry_to = float(sb_go["fout"]["ry"])
				if sb_warp.on and sb_warp.cam_s > 60.0:
					sb_tun.sealed = true
				if not (sb_tun.sealed and sb_warp.on and sb_warp.f >= 0.999):
					return
			var u0 := Time.get_ticks_usec()
			_sb_world_out()
			var u1 := Time.get_ticks_usec()
			_sb_world_shell(wb)
			sb_go["us"] = {"old place out": u1 - u0, "sky and lights in": Time.get_ticks_usec() - u1}
			if gate:
				# The new place is on its own layer (scripts/world_build.gd). The game's camera stops looking at that
				# layer until the kart is nearly out (_sb_reveal): a place may stand just where this tunnel runs. A small
				# second camera, set where the kart will come out, looks at it meanwhile, so the renderer has drawn all of
				# it once before the player sees any of it (without that, the first sight of it was one 60 ms frame).
				cam.cull_mask = 0xFFFFF & ~2
				_sb_warm(sb_go["fout"])
			sb_go["stage"] = "in"
		"in":
			var t0 := Time.get_ticks_usec()
			var pend: Array = wb.pending
			var i := int(sb_go.get("pi", 0))
			# (a few a frame, and never all in one: the renderer meets each piece's meshes and pictures for the first time
			#  in the frame after it comes in)
			var most := maxi(1, int(ceil(pend.size() / 30.0)))
			var got := 0
			while i < pend.size() and got < most and Time.get_ticks_usec() - t0 < 2500:
				(pend[i][0] as Node).add_child(pend[i][1])
				i += 1
				got += 1
			sb_go["pi"] = i
			sb_go["in_n"] = int(sb_go.get("in_n", 0)) + 1
			if i >= pend.size():
				sb_go["stage"] = "warm"
				sb_go["n"] = 0
		"warm":
			# (a toy room's mirror picture is taken a side a frame once the room is in: it is given the time)
			var need := 14 if wb.toy_room_on else 6
			if int(sb_go["n"]) >= need and (dt < 0.022 or int(sb_go["n"]) > 60):
				sb_go["stage"] = "swap"
		"swap":
			if gate:
				if kart.tun == null or sb_tun == null:
					_sb_abort()
					return
				if sb_tun.s < 120.0 or absf(sb_tun.hw - sb_tun.hw_to) > 0.01 or absf(sb_tun.rx - sb_tun.rx_to) > 0.01 or absf(sb_tun.ry - sb_tun.ry_to) > 0.01 or sb_warp.f < 0.999:
					return
				var fout: Dictionary = sb_go["fout"]
				var u2 := Time.get_ticks_usec()
				var mv: Array = sb_tun.swap(fout, float(sb_warp.end_s) - float(sb_tun.s) + float(fout["e_off"]))
				sb_tun.at = String(fout.get("gid", sb_go["at"]))
				_sb_rigid(mv)
				_sb_adopt(wb, true)
				sb_go["us"]["swap"] = Time.get_ticks_usec() - u2
			else:
				var u3 := Time.get_ticks_usec()
				_sb_adopt(wb, true)
				sb_go["us"]["swap"] = Time.get_ticks_usec() - u3
				race.sb.arrive(kart, String(sb_go["at"]), float(sb_go["sp"]))
				cam_a = kart.ma
				cam_snap = true
			sb_go["stage"] = "after"
			sb_go["n"] = 0
		"after":
			match int(sb_go["n"]):
				1:
					var u4 := Time.get_ticks_usec()
					view.build_pads()
					sb_go["us"]["pads"] = Time.get_ticks_usec() - u4
				2:
					var u5 := Time.get_ticks_usec()
					view.build_world_haz(haz_lib)
					sb_go["us"]["hazards"] = Time.get_ticks_usec() - u5
				3:
					_sb_adopt_rest(0)
				4:
					_sb_adopt_rest(1)
				5:
					_sb_warm_off()
					sb_go["ms"] = Time.get_ticks_msec() - int(sb_go["t0"])
					print("sandbox: %s built in %d ms on its thread %s; in the game after %d ms%s; this thread's own steps (microseconds) %s, and %d frames bringing %d pieces in" % [map_id, int(sb_go.get("ms_build", 0)), str(wb.ms), int(sb_go["ms"]),
						"" if gate else " (by the map)", str(sb_go["us"]), int(sb_go.get("in_n", 0)), (wb.pending as Array).size()])
					sb_go = {}
					if not gate:
						_sb_arrived_map()
		"same":
			if int(sb_go["n"]) >= 2:
				race.sb.arrive(kart, String(sb_go["at"]), float(sb_go["sp"]))
				cam_a = kart.ma
				cam_snap = true
				sb_go = {}
				_sb_arrived_map()
		"fail":
			if gate:
				# back out of the gate the kart went in by, once it is deep enough for the turn not to show
				if kart.tun == null or sb_tun == null:
					_sb_abort()
					return
				if sb_tun.s < 120.0 or not sb_warp.on or sb_warp.f < 0.999:
					return
				var fo: Dictionary = race.sb.frame_out(sb_tun.from_gate)
				var mv2: Array = sb_tun.swap(fo, float(sb_warp.end_s) - float(sb_tun.s) + float(fo["e_off"]))
				sb_tun.at = String(sb_tun.from_gate.get("id", ""))
				_sb_rigid(mv2)
				_toast("That way is closed just now", 2.4)
				print("sandbox: could not travel to %s: %s" % [String(sb_go["to"]), String(sb_go.get("err", ""))])
				sb_go = {}
			else:
				print("sandbox: could not travel to %s: %s" % [String(sb_go["to"]), String(sb_go.get("err", ""))])
				sb_go = {}
				sb_trav = false
				_sb_cover_off()
				_toast("Couldn't load that place", 2.4)


## the gate a kart comes out of in a place, as a tunnel's frame; a place with no such gate: its first; with none at
## all: a tunnel that ends a little behind the start line
func _sb_frame_out(sbn, at: String) -> Dictionary:
	var g = sbn.gate_by_id(at)
	if g == null and not (sbn.gates as Array).is_empty():
		g = sbn.gates[0]
	if g != null:
		var f: Dictionary = sbn.frame_out(g)
		f["gid"] = String(g["id"])
		return f
	var nt: TrackData = sbn.T
	var j := (nt.N - int(round(40.0 / (nt.L / nt.N)))) % nt.N
	return {"dx": nt.tx[j], "dz": nt.ty[j], "ox": nt.px[j], "oz": nt.py[j], "y": (0.0 if sbn.toy else nt.ground(nt.px[j], nt.py[j])) + nt.ey[j], "hw": 17.0, "rx": 21.0, "ry": 34.0,
		"e_off": 1.0, "room": false, "road": true, "j": j, "gid": ""}


## the place left behind goes out of the tree, to be freed a little a frame (nothing of it can be seen any more: by the
## map it is under the cover, through a gate the camera is deep in the tunnel)
func _sb_world_out() -> void:
	_sb_view_clear()
	if world != null:
		remove_child(world)
		sb_trash.append(world)
		world = null
	if haz_lib != null:
		sb_trash.append(haz_lib)
		haz_lib = null
	water_mats = []
	cull_list = []


## the new place's sky and lights come in, and it becomes "the world" (its scenery follows, stage "in")
func _sb_world_shell(wb) -> void:
	world = wb.world
	env = wb.env
	sun = wb.sun
	rim = wb.rim
	toy_room = wb.toy_room
	toy_room_on = wb.toy_room_on
	water_mats = wb.water_mats
	cull_list = wb.cull_list
	haz_lib = wb.haz_lib
	add_child(world)
	# (the sun's shadows as the settings have them: cheap, and it must be before the scenery is first drawn)
	_apply_quality()
	if sb_warp != null:
		sb_warp.rebase(env, sun, rim, wb.grade)
	if not sb_warp.on:
		# (by the map: no tunnel to ease the look through; the place's own grade at once, under the cover)
		for key in ["sat", "con", "tint", "vig"]:
			post_mat.set_shader_parameter(key, wb.grade[key])


## moves the kart, the camera and the sparks by the step the corridor has just been moved by (Tun.swap): a turn about
## the upright and a shift. Everything on the screen keeps its place against everything else.
func _sb_rigid(mv: Array) -> void:
	var dth: float = mv[0]
	var bas := Basis(Vector3.UP, -dth)
	var m := Transform3D(bas, (mv[2] as Vector3) - bas * (mv[1] as Vector3))
	var k := kart
	var p := m * Vector3(k.x, k.wy, k.y)
	var q := m * Vector3(k.ox, k.owy, k.oy)
	k.x = p.x
	k.wy = p.y
	k.y = p.z
	k.ox = q.x
	k.owy = q.y
	k.oy = q.z
	k.a += dth
	k.ma += dth
	k.oa += dth
	k.oma += dth
	k.last_g = sb_tun.y
	k.bpx = k.x
	k.bpy = k.y
	cam_base = m * cam_base
	cam_look = m * cam_look
	cam_up = bas * cam_up
	cam_a += dth
	cam_pvz += (mv[2] as Vector3).y - (mv[1] as Vector3).y
	fx.xform(m)
	if view.views.has(k):
		var v: Dictionary = view.views[k]
		var r := m * Vector3(float(v["rx"]), float(v["rz"]), float(v["ry"]))
		v["rx"] = r.x
		v["rz"] = r.y
		v["ry"] = r.z
		v["rma"] = float(v["rma"]) + dth


## the place built on the thread becomes the game's: its track data, its Race (with the kart that is already driving
## handed to it in place of the one it was made with), the HUD's and the view's references. No model is rebuilt.
func _sb_adopt(wb, spread := false) -> void:
	var nr: Race = wb.race
	var old_sb = race.sb
	var k := kart
	var nk: Kart = nr.player
	nr.karts[nr.karts.find(nk)] = k
	nr.player = k
	k.T = wb.T
	k.race = nr
	k.sb = nr.sb
	k.sbf = nr.sb.free
	k.base_max = nk.base_max
	k.idx = 0
	k.prog = 0
	k.sc = -1
	k.loop = {}
	k.loop_th = 0.0
	k.r_bk = 0
	k.sb_off = k.tun != null
	nr.sb.park = old_sb.park if old_sb != null else false
	if not spread:
		nr.sb.sync_save()
	nr.items_off = items_off()
	nr.mode = "sb"
	nr.net_on = false
	nr.state = "race"
	nr.race_time = race.race_time
	nr.stand = nr.standings()
	race = nr
	T = wb.T
	map_id = wb.id
	T.LAPS = T.laps0
	state = "race"
	cd = 0.0
	view.rebind(T, race)
	hud.race = race
	hud.T = T
	hud.me = k
	cam.far = wb.cam_far
	_toy_dof()
	sb_view = wb.sb_view
	sb_cam_f = 1.0
	if not spread:
		_sb_adopt_rest()
	print("track %s: %s, hazards %s" % [map_id, String(_map_info(map_id).get("name", map_id)), "yes" if haz_lib != null else "none"])


## the parts of taking a place over that can wait a frame or two (in a journey they are done one a frame, after the
## swap: the tunnel still hides the place): what Sandbox draws there, the save, the settings file
func _sb_adopt_rest(part := -1) -> void:
	if part < 0 or part == 0:
		if sb_view != null and not sb_view.is_inside_tree():
			add_child(sb_view)
	if part < 0 or part == 1:
		race.sb.sync_save()
		if not auto_drive and not skip_menu:
			_save_settings()


## the small second camera that looks at a place before the player does (see stage "ready"): set a little way inside
## the tunnel the kart will come out of, looking out into the place
var sb_warm_vp: SubViewport = null
var sb_warm_cam: Camera3D = null


func _sb_warm(fo: Dictionary) -> void:
	if sb_warm_vp == null:
		sb_warm_vp = SubViewport.new()
		sb_warm_vp.size = Vector2i(128, 72)
		sb_warm_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(sb_warm_vp)
		sb_warm_cam = Camera3D.new()
		sb_warm_cam.fov = 92.0
		sb_warm_vp.add_child(sb_warm_cam)
	var at := Vector3(float(fo["ox"]) - float(fo["dx"]) * 30.0, float(fo["y"]) + 13.0, float(fo["oz"]) - float(fo["dz"]) * 30.0)
	sb_warm_cam.far = cam.far
	sb_warm_cam.look_at_from_position(at, at + Vector3(float(fo["dx"]), -0.1, float(fo["dz"])) * 50.0, Vector3.UP)
	sb_warm_cam.current = true
	sb_warm_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _sb_warm_off() -> void:
	if sb_warm_vp != null:
		sb_warm_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


## the camera has reached the bright picture at the tunnel's way out: from here it looks at the place itself
## (called by scripts/sandbox_warp.gd)
func _sb_reveal() -> void:
	cam.cull_mask = 0xFFFFF


## the kart is out of the mouth, in the next place (sandbox.gd _leave_tun)
func _sb_out() -> void:
	sb_trav = false
	sb_arrived += 1
	hud.sb_hold = []
	_show_center(race.sb.title, 2.0, "sm")


## the camera has followed the kart out: the tunnel is put away (called by scripts/sandbox_warp.gd)
func _sb_tun_over() -> void:
	if cam != null:
		cam.cull_mask = 0xFFFFF
	sb_tun = null
	if sb_warp != null:
		sb_warp.tun = null


## set down by the map: the cover lifts
func _sb_arrived_map() -> void:
	state = "race"
	race.state = "race"
	cd = 0.0
	if SandboxActs.retry != "":
		_sb_act_put_start.call_deferred(SandboxActs.retry)
		SandboxActs.retry = ""
	if sb_shop_put and race.sb != null:
		sb_shop_put = false
		race.sb.shop_put(kart)
	sb_trav = false
	sb_arrived += 1
	hud.sb_hold = []
	_show_center(race.sb.title, 2.0, "sm")
	_sb_cover_off()


## a journey that cannot go on (the kart is no longer in the corridor): whatever was built is dropped
func _sb_abort() -> void:
	var wb = sb_go.get("wb")
	if wb != null:
		wb.cancel()
		wb.join()
		wb.discard()
	sb_go = {}
	sb_trav = false
	_sb_warm_off()
	if kart != null:
		kart.tun = null
	_sb_tun_over()
	_sb_cover_off()


## Before anything that rebuilds the race or the world the ordinary way (the menu, a restart, a race from the start
## line, leaving the game): a journey in hand is brought to its end at once. If the next place is already standing in
## for the old one it is taken over whole; otherwise the build is dropped and the old place stays. Either way no thread
## is left running and the kart is in no tunnel.
func _sb_go_finish() -> void:
	if sb_go.is_empty() and sb_tun == null and (kart == null or kart.tun == null):
		return
	var wb = sb_go.get("wb")
	var stage := String(sb_go.get("stage", ""))
	if wb != null and stage in ["in", "warm", "swap"]:
		# (the old place is gone from the tree already: the new one comes in whole)
		var pend: Array = wb.pending
		for i in range(int(sb_go.get("pi", 0)), pend.size()):
			(pend[i][0] as Node).add_child(pend[i][1])
		_sb_adopt(wb)
		view.build_pads()
		view.build_world_haz(haz_lib)
	elif wb != null and stage == "after":
		_sb_adopt_rest()
	elif wb != null and stage in ["build", "ready"]:
		wb.cancel()
		wb.join()
		wb.discard()
	sb_go = {}
	sb_trav = false
	_sb_warm_off()
	if kart != null and kart.tun != null:
		kart.tun = null
		if race != null and race.sb != null:
			race.sb.travel = null
			race.sb.arrive(kart, "", 0.0)
	_sb_tun_over()
	if sb_warp != null:
		sb_warp.reset()
	if hud != null:
		hud.sb_hold = []
	_sb_cover_off()


## the place left behind, freed a little every frame: one long frame for all of it would be a stutter in the tunnel
func _sb_trash_tick(all := false) -> void:
	if sb_trash.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	while not sb_trash.is_empty() and (all or Time.get_ticks_usec() - t0 < 1200):
		var n: Node = sb_trash[sb_trash.size() - 1]
		if not is_instance_valid(n):
			sb_trash.pop_back()
			continue
		var c := n.get_child_count()
		if c > 0:
			# (its children first, one at a time, each taken out and put on the pile)
			var ch := n.get_child(c - 1)
			n.remove_child(ch)
			sb_trash.append(ch)
		else:
			sb_trash.pop_back()
			n.free()


## the cover over fast travel from the map (web sbCover / #sbDuct): dark, with light streaks flying out of its middle;
## they keep moving for the whole of the load
func _sb_cover_on() -> void:
	if sb_cover == null:
		sb_cover = SandboxView.Cover.new()
		sb_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		sb_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui_root.add_child(sb_cover)
	sb_cover.show_at(Vector2(0.5, 0.46))


func _sb_cover_off() -> void:
	if sb_cover != null and sb_cover.visible:
		sb_cover.fade()


## the start line's offer, taken: an ordinary single race on this track at the chosen speed class; leaving it or its
## results comes back to Sandbox here (web sbRaceHere)
func _sb_race_here() -> void:
	if race == null or race.sb == null or sb_trav or state != "race" or paused or not race.sb.race_near:
		return
	if Time.get_ticks_msec() - sbi_pick_t < 600:
		return
	if web.sbx and web.role != "":
		# a friends' room (web patch 52): race with friends (an invite to everyone) or alone
		if not sbi_ask.is_empty():
			_sbi_pick("f")
		elif sbi_wait.is_empty() and sbi_inv.is_empty():
			_sbi_ask_open()
		return
	_sb_race_solo()


## the start line's race, off line (in a room too: the room is not asked)
## Sandbox's D-pad up (the race or activity on offer; Join / Race with friends) and down (Park; No / Race alone)
func _sb_dpad(up: bool) -> void:
	if race == null or race.sb == null or state != "race" or paused:
		return
	if not sbi_ask.is_empty():
		_sbi_pick("f" if up else "a")
	elif not sbi_inv.is_empty() and sbi_inv.get("ans") == null:
		_sbi_answer(up)
	elif not up:
		_sb_park()
	elif race.sb.race_near:
		_sb_race_here()
	elif sb_act_ui == null and race.sb.acts != null and not race.sb.acts.near.is_empty():
		_sb_act_take()


func _sb_race_solo() -> void:
	SandboxActs.finish("cancel")
	sb_back = map_id
	gp = {}
	_new_cpu_builds()
	_start_race({})


# ---------------------------------------------------------------- a room's Sandbox race from a start line (web v213 patch 52)
# Anyone at a start line in a friends' room's Sandbox can ask everyone to race there. The host's game runs the race, so the host has
# to join; guests who join are taken to the start line, the rest keep driving. After it, Back to Sandbox puts each racer there.
var sbi_ask := {}       # the start line's question on screen: {mi}
var sbi_inv := {}       # an invite on screen: {id, mi, t0, ans}
var sbi_wait := {}      # asked, waiting for the answers: {mi, t0, n}
var sbi_host := {}      # the host: the invite out: {id, mi, by, ans: {pid: bool}, t0}
var sbi_pick_t := 0
# ---- the developer options (web patch 68): DEVELOPER unlocks them; user://dev.json
const DEV_DEF := {"on": 1, "spd": 1.0, "acc": 1.0, "hnd": 1.0, "wgt": 1.0, "off": 0.0, "drift": 1.0, "grav": 1.0, "abil": 1.0, "abilReady": 0, "cpu": 1.0,
	"hz": {"traffic": 1, "train": 1, "walk": 1, "pool": 1, "city": 1}, "speed": 1.0, "fov": 58.0, "hud": 1, "fly": 0, "inv": 0, "item": "", "infPep": 0}
var dev_u := false
var dev := {}
var _dev_l3 := false
var race_pay := 0       # coins paid for this race (web patch 65 racePay)
var race_taint := false   # (pc79, web RTAINT) this race used auto-drive or a developer setting: it does not count towards records


## (pc79, web devAlt) a developer setting in force that changes the game (not its looks: field of view, the HUD)
func _dev_alt() -> bool:
	for D in [race.dev if race != null else {}, dev_here()]:
		for k in DEV_DEF:
			if k in ["on", "fov", "hud"] or not (D as Dictionary).has(k):
				continue
			if _dev_ne(D[k], DEV_DEF[k]):
				return true
	return false


func _dev_ne(a, b) -> bool:
	if b is Dictionary:
		for k in b:
			if a is Dictionary and (a as Dictionary).has(k) and _dev_ne(a[k], b[k]):
				return true
		return false
	if b is String:
		return String(a if a != null else "") != b
	return absf(float(a) - float(b)) > 1e-6


func _dev_load() -> void:
	dev = DEV_DEF.duplicate(true)
	var f := FileAccess.open("user://dev.json", FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			dev_u = bool((d as Dictionary).get("u", false))
			for k in DEV_DEF:
				if (d as Dictionary).has(k):
					dev[k] = d[k]
			var hz: Dictionary = DEV_DEF["hz"].duplicate()
			if d.get("hz") is Dictionary:
				hz.merge(d["hz"], true)
			dev["hz"] = hz


func _dev_save() -> void:
	var d := dev.duplicate(true)
	d["u"] = dev_u
	var f := FileAccess.open("user://dev.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d))


## web devR (off line) / devLocal / devPack
func dev_race() -> Dictionary:
	return dev if dev_u and int(dev.get("on", 1)) == 1 else {}


func dev_here() -> Dictionary:
	return dev if dev_u and int(dev.get("on", 1)) == 1 and net_role == "" and web.role == "" else {}


func dev_pack():
	var D := dev_race()
	if D.is_empty():
		return null
	return {"spd": D["spd"], "acc": D["acc"], "hnd": D["hnd"], "wgt": D["wgt"], "off": D["off"], "drift": D["drift"], "grav": D["grav"], "abil": D["abil"],
		"abilReady": 1 if int(D["abilReady"]) == 1 else 0, "cpu": D["cpu"], "hz": (D["hz"] as Dictionary).duplicate()}


func _dev_frame() -> void:
	var D := dev_here()
	var racing := race != null and state == "race"
	Engine.time_scale = float(D.get("speed", 1.0)) if (racing and not D.is_empty()) else 1.0
	if hud_race != null and racing:
		var show := D.is_empty() or int(D.get("hud", 1)) == 1
		if hud_race.modulate.a != (1.0 if show else 0.0):
			hud_race.modulate.a = 1.0 if show else 0.0
	if D.is_empty() or not racing or kart == null:
		return
	if int(D.get("infPep", 0)) == 1 and not kart.finished and kart.item == "" and kart.held.is_empty():
		kart.item = "pepperoni"
	if int(D.get("fly", 0)) != 1 and kart.fly:
		kart.fly = false
	var pads := Input.get_connected_joypads()
	var l3 := pads.size() > 0 and Input.is_joy_button_pressed(pads[0], JOY_BUTTON_LEFT_STICK)
	if l3 and not _dev_l3:
		_dev_fly_toggle()
	_dev_l3 = l3


func _dev_fly_toggle() -> void:
	var D := dev_here()
	if D.is_empty() or int(D.get("fly", 0)) != 1 or kart == null or state != "race":
		return
	kart.fly = not kart.fly
	if kart.fly:
		kart.wvy = 0.0
		kart.spin = 0.0
	_toast("Flying" if kart.fly else "Landing")


func _dev_fly_axis() -> float:
	var up := (1.0 if Keys.held("flyup") else 0.0) - (1.0 if Keys.held("flydown") else 0.0)
	var pads := Input.get_connected_joypads()
	if pads.size() > 0:
		var ay := Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_Y)
		if absf(ay) > 0.2:
			up -= ay
	return clampf(up, -1.0, 1.0)


## web racePay (patch 65): coins for a finished race, into the Sandbox save's purse
func _race_pay() -> void:
	if race == null or kart == null or kart.est or race_pay != 0:
		return
	var n := race.karts.size()
	var p := kart.place if kart.place > 0 else n
	var cm: float = {"small": 1.0, "medium": 1.2, "large": 1.5, "reverse": 1.5}.get(String(sel["cls"]), 1.0)
	var amt := int(round((8.0 + maxf(0.0, n - p) * 3.0 + (10.0 if p == 1 else (5.0 if p == 2 else (2.0 if p == 3 else 0.0)))) * cm)) if n > 1 else 6
	var sv := Sandbox.load_save()
	sv["c"] = int(sv.get("c", 0)) + amt
	Sandbox.keep()
	race_pay = amt


var hl_mode = null      # Sandbox's headlights by hand (web patch 54): null by themselves, true on, false off
var sb_pdu := false     # the D-pad's up and down last frame, in Sandbox (read every frame)
var sb_pdd := false
var sbi_ui: Control = null
var sbi_tl: Label = null    # the card's clock line


func _sbi_card(lines: Array, buttons: Array, clock := false) -> void:
	_sbi_close_ui()
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", menu.box([Color(24.0 / 255, 12.0 / 255, 8.0 / 255, 0.93)], 0.0, 16.0, Color("#f5b62e"), 2.0, Vector4(16, 12, 16, 12)))
	pc.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := menu.vbox(6)
	pc.add_child(v)
	for i in lines.size():
		var l := menu.label(String(lines[i]), menu.f_bold if i == 0 else menu.f_med, 16.0 if i == 0 else 13.0, Color("#fff4dc") if i == 0 else Color("#c2a58c"))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	if not buttons.is_empty():
		var row := menu.hbox(8)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		for b in buttons:
			var bt := menu.button(String(b[0]), "cta" if bool(b[2]) else "ghost", 15.0, Vector4(14, 9, 14, 9))
			bt.pressed.connect(b[1])
			row.add_child(bt)
		v.add_child(row)
	sbi_tl = null
	if clock:
		sbi_tl = menu.label("", menu.f_med, 11.0, Color(1, 0.96, 0.86, 0.6))
		sbi_tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(sbi_tl)
	pc.anchor_left = 0.5
	pc.anchor_right = 0.5
	pc.anchor_top = 1.0
	pc.anchor_bottom = 1.0
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BEGIN
	pc.offset_bottom = -menu.z(150)
	hud_race.add_child(pc)
	sbi_ui = pc


func _sbi_close_ui() -> void:
	if sbi_ui != null and is_instance_valid(sbi_ui):
		sbi_ui.queue_free()
	sbi_ui = null
	sbi_tl = null


func _sbi_clear() -> void:
	sbi_ask = {}
	sbi_inv = {}
	sbi_wait = {}
	_sbi_close_ui()


func _sbi_title(mi: int) -> String:
	var id := _map_by_mi(mi)
	return String(_map_info(id).get("name", "a track")) if id != "" else "a track"


func _sbi_ask_open() -> void:
	var mi := int(_map_info(map_id).get("mi", -1))
	sbi_ask = {"mi": mi}
	_sbi_card(["Race on " + _sbi_title(mi), "With friends: everyone in the room is asked to join you here.", "Controller: up friends, down alone" if is_phone else "1 friends · 2 alone · Esc cancel · controller: up friends, down alone"],
		[["Race with friends", _sbi_pick.bind("f"), true], ["Race alone", _sbi_pick.bind("a"), false], ["Cancel", _sbi_pick.bind("c"), false]])


func _sbi_pick(w: String) -> void:
	var a := sbi_ask
	sbi_ask = {}
	sbi_pick_t = Time.get_ticks_msec()
	_sbi_close_ui()
	if a.is_empty() or w == "c":
		return
	if w == "a":
		_sb_race_solo()
		return
	if web.role == "host":
		_sbi_start(int(a["mi"]), 0)
	else:
		web._send({"t": "sbinv", "mi": int(a["mi"])})
		_sbi_wait_open(int(a["mi"]))


## the host: an invite out (by: 0 the host, else the guest who asked)
func _sbi_start(mi: int, by: int) -> void:
	var bc := {}
	for ch in web.guests_open():
		if int(ch["pid"]) == by:
			bc = ch
	var in_sb := race != null and race.sb != null and (state == "race" or state == "paused")
	if not sbi_host.is_empty() or not web.cfg.is_empty() or _map_by_mi(mi) == "" or (by == 0 and not in_sb):
		if not bc.is_empty():
			web._send_to(bc, {"t": "sbinvx", "why": "busy"})
		else:
			_toast("A race is already being set up")
		return
	var nm: String = web.name_ if by == 0 else String(web._player(by).get("name", "A friend"))
	var id := WebNet.rid()
	sbi_host = {"id": id, "mi": mi, "by": by, "ans": {by: true}, "t0": Time.get_ticks_msec()}
	for ch in web.guests_open():
		web._send_to(ch, {"t": "sbinv", "id": id, "mi": mi, "by": by, "name": nm, "me": 1 if int(ch["pid"]) == by else 0})
	if by == 0:
		_sbi_wait_open(mi)
	elif in_sb and state == "race":
		_sbi_show({"id": id, "mi": mi, "name": nm})
	else:
		sbi_host["ans"][0] = false


func _sbi_ans(pid: int, id: String, yes: bool) -> void:
	if not sbi_host.is_empty() and String(sbi_host["id"]) == id:
		sbi_host["ans"][pid] = yes


## every frame: the invite's clocks; the host decides when everyone has answered or the time is up
func _sbi_tick() -> void:
	var now := Time.get_ticks_msec()
	if not sbi_inv.is_empty():
		var left := maxf(0.0, 10.0 - float(now - int(sbi_inv["t0"])) / 1000.0)
		if sbi_tl != null and is_instance_valid(sbi_tl):
			sbi_tl.text = ("Joined: waiting for the others" if sbi_inv.get("ans") == true else "%d s" % ceili(left)) + " · J join · N no · controller: up join, down no"
		if left <= 0.0 and sbi_inv.get("ans") == null:
			_sbi_answer(false)
	if not sbi_wait.is_empty():
		if sbi_tl != null and is_instance_valid(sbi_tl):
			sbi_tl.text = ("%d in so far · " % int(sbi_wait["n"]) if sbi_wait.get("n") != null else "") + "%d s" % maxi(0, ceili(10.0 - float(now - int(sbi_wait["t0"])) / 1000.0))
		if now - int(sbi_wait["t0"]) > 16000:
			_sbi_off("host")
	if sbi_host.is_empty():
		return
	var H := sbi_host
	var ans: Dictionary = H["ans"]
	var ids: Array = []
	var all := ans.has(0)
	for ch in web.guests_open():
		ids.append(int(ch["pid"]))
		if not ans.has(int(ch["pid"])):
			all = false
	if not sbi_wait.is_empty():
		var n := 0
		for v in ans.values():
			if v == true:
				n += 1
		sbi_wait["n"] = n
	var late := now - int(H["t0"]) > 10500
	if ans.get(0) != false and not all and not late:
		return
	sbi_host = {}
	if ans.get(0) != true:
		# the host is not racing: no race on line
		_sbi_clear()
		for ch in web.guests_open():
			web._send_to(ch, {"t": "sbinvx", "why": "host"})
		return
	var go_ids: Array = []
	for i in ids:
		if ans.get(i) == true:
			go_ids.append(i)
	_sbi_clear()
	SandboxActs.finish("cancel")
	var err: String = web.sb_race_start(int(H["mi"]), go_ids)
	if err != "":
		_toast(err)


## a guest: an invite in
func _sbi_got(d: Dictionary) -> void:
	if int(d.get("me", 0)) == 1:
		return
	var in_sb := race != null and race.sb != null and (state == "race" or state == "paused")
	if not in_sb or not web.cfg.is_empty():
		web._send({"t": "sbans", "id": String(d.get("id", "")), "yes": false})
		return
	_sbi_show(d)


func _sbi_show(d: Dictionary) -> void:
	sbi_inv = {"id": String(d.get("id", "")), "mi": int(d.get("mi", -1)), "t0": Time.get_ticks_msec(), "ans": null}
	_sbi_card([String(d.get("name", "A friend")) + " wants to race on " + _sbi_title(int(d.get("mi", -1))) + "!", "Join and you go straight to the start line."],
		[["Join", _sbi_answer.bind(true), true], ["No thanks", _sbi_answer.bind(false), false]], true)


func _sbi_answer(yes: bool) -> void:
	if sbi_inv.is_empty() or sbi_inv.get("ans") != null:
		return
	sbi_inv["ans"] = yes
	if web.role == "host":
		if not sbi_host.is_empty() and String(sbi_host["id"]) == String(sbi_inv["id"]):
			sbi_host["ans"][0] = yes
	else:
		web._send({"t": "sbans", "id": String(sbi_inv["id"]), "yes": yes})
	if not yes:
		sbi_inv = {}
		_sbi_close_ui()


func _sbi_wait_open(mi: int) -> void:
	sbi_wait = {"mi": mi, "t0": Time.get_ticks_msec()}
	_sbi_card(["Asking everyone in the room to race on " + _sbi_title(mi) + "..."], [], true)


func _sbi_alone_now() -> void:
	_sbi_close_ui()
	_sb_race_solo()


## the host's answer: no race on line (host: the host said no; busy: one is being set up; go: it started without you)
func _sbi_off(why: String) -> void:
	var asked := not sbi_wait.is_empty()
	_sbi_clear()
	if why == "busy":
		_toast("A race is already being set up")
	elif why == "host" and asked:
		_sbi_card(["The room's host can't race right now", "A race on line is run by the host's game, so the host has to join it."],
			[["Race alone", _sbi_alone_now, true], ["OK", _sbi_close_ui, false]])


## a guest: the host went back to Sandbox, so the race is over
func _sbi_end() -> void:
	if sb_back == "" and not web.cfg.is_empty():
		sb_back = _map_by_mi(int(web.cfg.get("mi", -1)))
	_to_menu("")




## leaving a race that began at a start line in Sandbox: back to Sandbox there (web sbBack; _to_menu asks this first)
func _sb_return() -> bool:
	if sb_back == "":
		return false
	var id := sb_back
	sb_back = ""
	if net_role != "" or (web.role != "" and not web.sbx) or not _sb_has(id):
		return false
	if not web.cfg.is_empty():
		if web.cfg.get("sbr") == null:
			return false
		if web.role == "host":
			web.sb_race_end()   # (the race ends for everyone still in it)
		else:
			web.quit_race()
	if id != map_id and not load_map(id):
		return false
	sb_next = true
	_start_race({})
	return race != null and race.sb != null


## the Park button (K, D-pad down, or the button on the screen): the car stops where it is until it is pressed again
## (web sbPark)
func _sb_park(on: Variant = null) -> void:
	if race == null or race.sb == null:
		return
	race.sb.park = (not race.sb.park) if on == null else bool(on)


## the map: opened while driving (M or Select) or from the pause menu (Map, under Resume); the game stops under it
## exactly as under the pause menu (web sbMap)
func _sb_map(open: bool, from := "drive") -> void:
	if open == (sb_map_ui != null):
		return
	if open:
		if race == null or race.sb == null or sb_trav or state != "race" or net_role != "":
			return
		sb_map_from = from
		paused = true
		panel_pause.visible = true
		for c in panel_pause.get_children():
			c.queue_free()
		sb_map_ui = SandboxMap.new()
		sb_map_ui.setup(self, menu, race.sb, maps, map_id, kart)
		panel_pause.add_child(sb_map_ui)
	else:
		sb_map_ui = null
		if sb_map_from == "pause" and paused:
			_build_pause()
		else:
			for c in panel_pause.get_children():
				c.queue_free()
			paused = false
			panel_pause.visible = false


## fast travel from the map: to a place's start line (web sbMapTravel)
func _sb_map_travel(id: String) -> void:
	if not SandboxActs.act.is_empty() and SandboxActs.retry == "":
		_toast("No fast travel during a mission: drive there")   # (pc74)
		return
	if id == "shop":
		# the mechanic's shop: to the garage, set down at its door (web v200)
		id = String(Sandbox.SHOP["id"])
		sb_shop_put = true
	if not _sb_has(id):
		return
	sb_map_from = "drive"
	_sb_map(false)
	if state != "race" or race == null or race.sb == null:
		return
	_sb_park(false)
	_sb_travel(id, "")


## Sandbox's camera must not look from inside a fence, a wall or the shed: walk from the kart out to where the camera
## wants to be and stop short of the first solid thing at that height. It closes in at once and eases back out (web sbCam)
var sb_cam_f := 1.0


func _sb_cam(k: Kart, rx: float, ry: float, rz: float) -> void:
	var sb = race.sb
	if not k.loop.is_empty():
		sb_cam_f = 1.0   # (inside a loop its own hoop would be "in the way": the loop's camera is left alone)
		return
	var ty := rz + 7.0
	var c := cam.position
	var ok := 1.0
	for i in range(1, 17):
		var f := i / 16.0
		var g := minf(1.06, f + 0.06)
		if sb.solid(rx + (c.x - rx) * g, ry + (c.z - ry) * g, ty + (c.y - ty) * g):
			ok = (i - 1) / 16.0
			break
	sb_cam_f = ok if ok < sb_cam_f else minf(ok, sb_cam_f + 0.02)
	var f2 := maxf(0.16, sb_cam_f)
	if f2 >= 0.999:
		return
	cam.position = Vector3(rx + (c.x - rx) * f2, ty + (c.y - ty) * f2 + (1.0 - f2) * 9.0, ry + (c.z - ry) * f2)
	# pulled in close, it looks more and more at the kart itself, so the kart stays in the picture
	var w := minf(1.0, (1.0 - f2) * 1.6)
	var lk := Vector3(cam_look.x + (rx - cam_look.x) * w, cam_look.y + cam_oy * 0.45 + (ty - 2.0 - cam_look.y - cam_oy * 0.45) * w, cam_look.z + (ry - cam_look.z) * w)
	if cam.position.distance_to(lk) > 0.1:
		cam.look_at(lk, cam_up)


## a glTF file from disk (the tracks exported from the web game), or the built-in copy
func _load_gltf(path: String) -> Node3D:
	if path.begins_with("res://") and ResourceLoader.exists(path):   # (the built-in track; Android's tracks are plain files in there)
		var ps: PackedScene = load(path)
		return ps.instantiate() as Node3D if ps != null else null
	if not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := OK
	if path.ends_with(".gltf"):
		# tell the loader which images are JPEGs (older exports left the type out, so it tried them as PNGs first)
		var txt := FileAccess.get_file_as_string(path)
		if txt.find("\"mimeType\"") < 0:
			var re := RegEx.new()
			re.compile("\"uri\":\"([^\"]+\\.(jpg|png))\"")
			txt = re.sub(txt, "\"uri\":\"$1\",\"mimeType\":\"image/$2\"", true).replace("image/jpg", "image/jpeg")
		err = doc.append_from_buffer(txt.to_utf8_buffer(), path.get_base_dir() + "/", st)
	else:
		err = doc.append_from_file(path, st)
	if err != OK:
		push_error("Could not read %s" % path)
		return null
	WorldBuild.make_lods(st, path)   # (phone: lighter shapes for the distance, worked out on the loading screen)
	var n := doc.generate_scene(st) as Node3D
	# textures read at run time come without mipmaps: make them, or distant ground shimmers
	var done := {}
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var am := (mi as MeshInstance3D).mesh
		if am == null:
			continue
		for si in am.get_surface_count():
			var sm := am.surface_get_material(si) as BaseMaterial3D
			if sm == null:
				continue
			for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ORM, BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_EMISSION]:
				var tx := sm.get_texture(slot) as ImageTexture
				if tx == null or done.has(tx):
					continue
				done[tx] = true
				var img := tx.get_image()
				if img != null and not img.has_mipmaps():
					if img.is_compressed():
						continue
					img.generate_mipmaps()
					tx.set_image(img)
	return n


## loads a track: its data, sky, lights and scenery. Returns false if it can't be read.
func load_map(id: String) -> bool:
	var info := _map_info(id)
	if info.is_empty():
		return false
	if not sb_go.is_empty() or sb_tun != null:
		_sb_go_finish()   # (a Sandbox journey in hand is ended first; in a race there never is one)
	if sb_warp != null:
		sb_warp.reset()
	_sb_trash_tick(true)
	var dir: String = info["dir"]
	var nt := TrackData.load_from(dir.path_join(id + ".json"))
	if nt == null:
		return false
	if race != null:
		_clear_race_nodes()
		race = null
	if world != null:
		world.free()
	if haz_lib != null:
		haz_lib.free()
		haz_lib = null
	water_mats.clear()
	cull_list.clear()
	T = nt
	map_id = id
	_dyn_load(id)
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	_build_world()
	if bool(info.get("builtin", false)):
		WorldBuild.lod_tree(world, id)   # (the phone: lighter shapes far off for the scenery built in code)
	var hp := dir.path_join(id + "_haz.glb")
	haz_lib = _load_gltf(hp)
	if haz_lib != null:
		_use_vertex_colours(haz_lib)
	print("track %s: %s, hazards %s" % [id, info["name"], "yes" if haz_lib != null else "none"])
	return true


## inverse of Godot's ACES (tonemap_aces in the renderer): the HDR colour that comes out as `t`
static func _aces_inv(t: Vector3) -> Vector3:
	const A := 0.0245786
	const B := 0.000090537
	const C := 0.983729
	const D := 0.432951
	const E := 0.238081
	var bias := 1.8
	var w := 16.0 * bias
	var wt := (w * (w + A) - B) / (w * (C * w + D) + E)
	var odt := Basis(Vector3(1.60475, -0.10208, -0.00327), Vector3(-0.53108, 1.10813, -0.07276), Vector3(-0.07367, -0.00605, 1.07602))
	var rrt := Basis(Vector3(0.59719, 0.07600, 0.02840), Vector3(0.35458, 0.90834, 0.13383), Vector3(0.04823, 0.01566, 0.83777))
	var z := odt.inverse() * (t * wt)
	var u := Vector3.ZERO
	for i in 3:
		var y := clampf(z[i], 0.0, 0.995)
		# y = (u(u+A)-B)/(u(Cu+D)+E)  ->  (1-yC)u^2 + (A-yD)u - (B+yE) = 0
		var a := 1.0 - y * C
		var b := A - y * D
		var c := -(B + y * E)
		u[i] = (-b + sqrt(maxf(0.0, b * b - 4.0 * a * c))) / (2.0 * a)
	var x := rrt.inverse() * u / bias
	return Vector3(maxf(0.0, x.x), maxf(0.0, x.y), maxf(0.0, x.z))


func _build_world() -> void:
	var L: Dictionary = T.light
	var S: Dictionary = T.sky
	# sky, fog, tone mapping
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/sky.gdshader")
	sm.set_shader_parameter("top_col", _hex(S.get("top"), Color(0.24, 0.43, 0.7)))
	sm.set_shader_parameter("hor_col", _hex(S.get("hor"), Color(1, 0.7, 0.54)))
	sm.set_shader_parameter("bot_col", _hex(S.get("bot"), Color(0.16, 0.44, 0.52)))
	sm.set_shader_parameter("sun_col", _hex(S.get("sunCol"), Color(1, 0.85, 0.63)))
	# a toy track's sky is a dome 16 000 units out (the web game's: over the Backyard, and seen through the garage's open door):
	# the camera must see past it there
	cam.far = 26000.0 if T.toy else 14000.0
	if T.toy and T.toyenv == null and typeof(L.get("bg")) == TYPE_STRING:
		# a toy track out of doors (the Backyard: it names no room to photograph for reflections): the web game shows its
		# plain sky colour there, not the theme's sunset
		var skyc := _hex(L.get("bg"), Color(0.66, 0.8, 0.95))
		sm.set_shader_parameter("top_col", skyc.darkened(0.2))
		sm.set_shader_parameter("hor_col", skyc.lightened(0.4))
		sm.set_shader_parameter("bot_col", skyc.lightened(0.25))
		sm.set_shader_parameter("sun_col", Color(1, 0.96, 0.86))
	WorldBuild.sky_env(sm, T.theme)   # (pc112)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky = sky
	Menu.relit(self, sky)   # (on a phone: the sky's light and reflections again once its shaders are ready)
	# the web game's lighting: a hemisphere fill (warm cream from above), the sun, ACES tone mapping in every
	# material, then its own grade (saturation, contrast, vignette: shaders/post.gdshader)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.25
	env.ambient_light_color = _hex(L.get("hemiSky"), Color(1, 0.89, 0.77))
	if T.toy:
		# a room is lit from below as much as from above (the floor throws the light back up, warm): the web game's
		# fill is a cool sky colour over a warm floor colour, so here the two are mixed
		env.ambient_light_color = env.ambient_light_color.lerp(_hex(L.get("hemiGround"), Color(0.7, 0.58, 0.48)), 0.45)
	# Settings > Look: Vivid (a darker base, a stronger sun, more contrast and colour) or Classic (web applyLook)
	var night := T.theme == "night"
	var vivid := look != "classic"
	# a toy track is a room: the soft light off its walls and ceiling stays as bright as the web game has it
	env.ambient_light_energy = float(L.get("hemiI", 0.52)) * (1.25 if T.toy else ((0.88 if night else 0.7) if vivid else 1.0))
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	# Godot's ACES pre-scales by 1.8 and normalises to its white point; three.js pre-scales by 1/0.6 and
	# doesn't normalise. A high white point and exposure x(1.667/1.8) make the two curves match.
	env.tonemap_white = 16.0
	env.tonemap_exposure = float(L.get("exposure", 0.92)) * ((1.0 if night or T.toy else 0.96) if vivid else 1.0) * (1.0 / 0.6) / 1.8
	# the frozen tracks are snow, ice and pale paving: with Vivid's stronger sun they burned out to white (the owner, 2026-11-16, on
	# the PC: "this map is also super bright ... make sure the snowy maps are not super bright"): less exposure and fill there
	var frozen := T.theme == "freezer" and not T.toy
	if frozen:
		env.tonemap_exposure *= 0.84
		env.ambient_light_energy *= 0.85
	# Ultra's screen-space ambient occlusion (radius 7, strong) and its bloom (threshold .94, strength .3)
	env.ssao_enabled = not is_phone
	env.ssao_radius = 2.5
	env.ssao_intensity = 1.6
	env.ssao_light_affect = 0.6   # the web multiplies the whole picture by its AO, lit faces included
	env.glow_enabled = not is_phone
	env.glow_intensity = 0.3
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.glow_hdr_threshold = 1.6
	env.glow_hdr_scale = 2.0
	for i in 7:
		env.set_glow_level(i, 1.0 if i == 2 or i == 4 else 0.0)
	var fog = L.get("fog")
	if typeof(fog) == TYPE_DICTIONARY:
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		var fd: Dictionary = fog
		# the web mixes fog in after tone mapping (three.js r149 applies fog last), Godot before: pick the
		# fog light so a fully fogged pixel comes out of Godot's ACES as the web's fog colour
		var fc := _hex(fd.get("color"), Color(0.94, 0.69, 0.55))
		var hdr := _aces_inv(Vector3(fc.r, fc.g, fc.b)) / maxf(0.05, env.tonemap_exposure)
		var mx := maxf(hdr.x, maxf(hdr.y, hdr.z))
		env.fog_light_color = Color(hdr.x / mx, hdr.y / mx, hdr.z / mx).linear_to_srgb()
		env.fog_light_energy = mx
		env.fog_depth_begin = float(fd.get("near", 2600))
		env.fog_depth_end = float(fd.get("far", 11000))
		env.fog_depth_curve = 1.0
		env.fog_density = 1.0
		env.fog_sky_affect = 0.0
	we.environment = env
	world.add_child(we)

	# the sun: one 4096 shadow map covering ±150 around a point 80 ahead of your kart (web snapSun, Ultra)
	sun = DirectionalLight3D.new()
	var sd: Array = L.get("sunDir", [0.84, 0.47, 0.26])
	var to_sun := Vector3(sd[0], sd[1], sd[2]).normalized()
	world.add_child(sun)
	sun.look_at_from_position(to_sun * 100.0, Vector3.ZERO, Vector3.UP)
	sun.light_color = _hex(L.get("sunColor"), Color(1, 0.84, 0.66))
	sun.light_energy = float(L.get("sunI", 3.25)) * (0.5 if T.toy else ((1.12 if T.theme == "night" else (1.0 if T.theme == "freezer" else 1.25)) if look != "classic" else 1.0))   # (no Vivid boost on the snow: see the exposure above)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 300.0
	sun.directional_shadow_fade_start = 0.9
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.0
	sun.shadow_blur = 1.2
	# the web's rim light: a cool light from behind the camera, opposite the sun
	rim = DirectionalLight3D.new()
	rim.light_color = _hex(T.rim.get("c"), Color("#a8ccff"))
	rim.light_energy = float(T.rim.get("i", 0.55)) * 1.25
	rim.shadow_enabled = false
	world.add_child(rim)
	var rd := Vector3(to_sun.x * 400.0, -300.0, to_sun.z * 400.0).normalized()
	rim.look_at_from_position(Vector3.ZERO - rd, Vector3.ZERO, Vector3.UP)
	# (phone) the light the ground throws back up: the fill picks up the ground's colour (see _phone_light)
	_amb_base = env.ambient_light_color
	_amb_ground = _hex(L.get("hemiGround"), Color(0.7, 0.58, 0.48))
	_amb_e_base = env.ambient_light_energy

	# the track: exported cells; clutter cells ("_d") get distance culling like the web game
	var track := _load_gltf(String(_map_info(map_id)["dir"]).path_join(map_id + ".gltf"))
	if track != null:
		world.add_child(track)
		_prepare_track(track)
	# the Neon Cup's lights: beams and the hologram glow, the hologram turns, stars overhead (all settings)
	# toy tracks: the room's walls and ceiling throw no shadow (all settings)
	if track != null and T.toy:
		print("toy room: %d" % HdToy.upgrade(track))
		if track.has_meta("toy_room"):
			toy_room = track.get_meta("toy_room")
			toy_room_on = true
			_toy_sun()
			HdToy.add_probe(world, track, env.ambient_light_color, env.ambient_light_energy, T.toyenv)
	if track != null and T.theme == "night":
		var nn := HdNeon.upgrade(track)
		if nn > 0:
			print("neon: %d" % nn)
	var hd := hd_on and quality >= 1 and OS.get_environment("CR_HD") != "0"   # CR_HD=0: tests that only need the race
	# the ground: the same picture with depth, gloss and a fine grain up close
	if track != null and hd:
		print("ground: %d finished" % HdGround.upgrade(track, String(_map_info(map_id)["dir"]).path_join(map_id + "_hd.json")))
		print("road: %d finished" % HdLook.road(track, T))   # (pc117)
		# the sea, lakes and pools as real water (first, so the surface finish below leaves them alone)
		print("water: %d surfaces" % HdWater.upgrade(track, T.theme, T))
		# the web's plain-coloured scenery: a fine surface so nothing reads as flat untextured colour
		print("surfaces: %d finished" % HdSurface.upgrade(track))
		# the web's hand-built set pieces that read as painted boxes, built again properly (after the finish above)
		var st0 := Time.get_ticks_msec()
		print("set pieces: %d triangles replaced (%d ms)" % [HdSet.upgrade(track, T), Time.get_ticks_msec() - st0])
		# the background mountains: the far ranges and the sculpted mountains, finely rebuilt
		var mt0 := Time.get_ticks_msec()
		var mst := HdMount.upgrade(track, 2 if quality >= 2 else 1, T.theme)
		print("mountains: %d ranges, %d sculpted (%d ms)" % [mst["rings"], mst["mounts"], Time.get_ticks_msec() - mt0])
		# the kitchen tracks' room: a tiled kitchen wall, wall cabinets, and the things along the counter
		if T.theme == "kitchen" and not T.toy:
			print("kitchen: %d pieces" % HdKitchen.upgrade(track))
			# the oven's wood fires: real flames, embers, sparks and a flickering light
			print("fires: %d" % HdFire.upgrade(track))
	# the dough-ball walls round the bends: all of them, from the track data (the export missed many)
	print("wall balls: %d" % WallBalls.build(world, T))
	# trees, palms, bushes and rocks: finished models on PC (the web game's own shapes far away, and when off)
	if not T.props.is_empty():
		var pr := Props.new()
		pr.name = "Props"
		world.add_child(pr)
		var pst := pr.build(T.props, 2 if hd else 0)
		print("props: %d kinds, %d placed, %d finished" % [pst["kinds"], pst["items"], pst["hd"]])
	# the web's colour grade for this theme (bloom strength and threshold too)
	var G: Dictionary = T.grade
	if post_mat != null:
		var tn: Array = G.get("tint", [1.0, 1.0, 1.0])
		# the exported grade is the Vivid one; Classic takes its extra contrast and colour back out
		var nt := T.theme == "night"
		var cl := look == "classic"
		post_mat.set_shader_parameter("sat", float(G.get("sat", 1.07)) - ((0.02 if nt else 0.035) if cl else 0.0))
		post_mat.set_shader_parameter("con", float(G.get("con", 1.04)) - ((0.03 if nt else 0.06) if cl else 0.0))
		post_mat.set_shader_parameter("tint", Vector3(float(tn[0]), float(tn[1]), float(tn[2])))
		post_mat.set_shader_parameter("vig", float(G.get("vig", 0.16)))
	env.glow_intensity = float(G.get("bloom", 0.3))
	env.glow_hdr_threshold = 1.6 * float(G.get("thr", 0.94)) / 0.94
	# (pc117) the baked bounce light, last: everything on the track is in place
	baked_gi = null
	if light_mode == "baked" and quality >= 2 and not is_phone and OS.get_environment("CR_NOGI") != "1":
		baked_gi = HdLook.bake_gi(world, T)
	if fx != null:
		fx.marks_on = marks_on
	_apply_quality()


func _build_post() -> void:
	# the web's final grade, drawn over the 3D view (under the HUD)
	var pl := CanvasLayer.new()
	pl.layer = -1
	add_child(pl)
	post = ColorRect.new()
	post.set_anchors_preset(Control.PRESET_FULL_RECT)
	post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_mat = ShaderMaterial.new()
	post_mat.shader = load("res://shaders/post.gdshader")
	post.material = post_mat
	pl.add_child(post)
func _use_vertex_colours(root: Node) -> int:
	var n := 0
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var am := (node as MeshInstance3D).mesh as ArrayMesh
		if am == null:
			continue
		for si in am.get_surface_count():
			var sm := am.surface_get_material(si) as StandardMaterial3D
			if sm != null and (am.surface_get_format(si) & Mesh.ARRAY_FORMAT_COLOR) != 0 and not sm.vertex_color_use_as_albedo:
				sm.vertex_color_use_as_albedo = true
				n += 1
	return n


func _prepare_track(root: Node) -> void:
	print("vertex colours switched on for %d track materials" % _use_vertex_colours(root))
	HdGround.triplanar(root)   # (pc109)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nm := String(mi.name)
		if nm.find("noshadow") >= 0:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var far := (mi.global_transform * mi.get_aabb()).get_center()
		if Vector2(far.x, far.z).length() > T.R + 3000.0 and mi.mesh != null:
			for si2 in mi.mesh.get_surface_count():
				var cm := mi.mesh.surface_get_material(si2) as BaseMaterial3D
				if cm != null and cm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and cm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					cm.disable_fog = true
		var am := mi.mesh as ArrayMesh
		if am != null:
			var bb0 := mi.get_aabb()
			for si in am.get_surface_count():
				var wm := am.surface_get_material(si) as StandardMaterial3D
				if wm != null and bb0.size.y < 3.0 and bb0.size.x > T.R and wm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and wm.albedo_texture != null:
					water_mats.append(wm)
		var cell_name := String(mi.get_parent().name) if mi.get_parent() else ""
		if nm.find("_d_") >= 0 or nm.ends_with("_d") or cell_name.ends_with("_d"):
			var bb := mi.global_transform * mi.get_aabb()
			if is_phone:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (small clutter: its shadows cost the phone a whole extra pass of 600k triangles)
			cull_list.append({"node": mi, "rect": Rect2(bb.position.x, bb.position.z, bb.size.x, bb.size.z), "vis": true})


func _load_items() -> void:
	var ps: PackedScene = load(ITEMS_SCENE)
	if ps == null:
		return
	items_lib = ps.instantiate()
	_use_vertex_colours(items_lib)
	for ri in 8:
		for ext in ["jpg", "png"]:
			var pp := "res://assets/kart/portrait%d.%s" % [ri, ext]
			if ResourceLoader.exists(pp):
				# with mipmaps: the HUD draws these small (the special button, the progress bar), where a
				# full-size picture without them comes out grainy
				var ptx: Texture2D = load(pp)
				var pim := ptx.get_image() if ptx != null else null
				if pim != null and not pim.is_empty():
					if pim.is_compressed():
						pim.decompress()
					pim.generate_mipmaps()
					portraits[ri] = ImageTexture.create_from_image(pim)
				else:
					portraits[ri] = ptx
				break
	for k in ITEM_NAMES:
		var p := "res://assets/items/icon_%s.png" % k
		if ResourceLoader.exists(p):
			icons[k] = load(p)


# ---------------------------------------------------------------- karts

func _clear_race_nodes() -> void:
	if view != null:
		view.clear()
	if fx != null:
		fx.clear()


# ---------------------------------------------------------------- HUD

## anchors (0..1) and pixel offsets from them, like CSS positioning
func _place(c: Control, al: float, at: float, ar: float, ab: float, ol: float, ot: float, o_r: float, ob: float) -> void:
	c.anchor_left = al
	c.anchor_top = at
	c.anchor_right = ar
	c.anchor_bottom = ab
	c.offset_left = ol
	c.offset_top = ot
	c.offset_right = o_r
	c.offset_bottom = ob


func _label(size: int, pos: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(1, 0.96, 0.86))
	l.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.03))
	l.add_theme_constant_override("outline_size", 8)
	l.position = pos
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _box_style(bg: Color, border: Color, radius: int, bw := 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	return sb


func _button(text: String, pos: Vector2) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 20)
	_place(b, 1, 0, 1, 0, pos.x, pos.y, pos.x + 140, pos.y + 44)
	b.focus_mode = Control.FOCUS_NONE
	return b


func _build_hud() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)
	ui_root = root
	hud_race = Control.new()
	hud_race.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_race.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud_race)
	hud = Hud.new()
	hud.kmh = opt_kmh
	# the on-screen pedals and steering arrows are for touch screens: off on a PC until a real touch arrives
	hud.show_touch = OS.has_feature("mobile")
	hud_race.add_child(hud)
	# the frame counter (Settings): on every screen, menus too, above everything (the owner: "frame counter should work for all modes")
	var fl := CanvasLayer.new()
	fl.layer = 120
	add_child(fl)
	fps_lbl = Label.new()
	fps_lbl.position = Vector2(10, 5)
	fps_lbl.add_theme_font_size_override("font_size", 13)
	fps_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	fps_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	fps_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fps_lbl.visible = false
	fl.add_child(fps_lbl)
	lbl_info = _label(13, Vector2(0, 0), HORIZONTAL_ALIGNMENT_CENTER)
	_place(lbl_info, 0.5, 0, 0.5, 0, -300, 4, 300, 22)
	lbl_info.modulate.a = 0.8
	lbl_info.visible = false
	hud_race.add_child(lbl_info)
	btn_fps = Button.new()
	btn_res = Button.new()

	# results and pause: full-screen sheets in the menus' style, filled in when shown
	panel_results = PanelContainer.new()
	panel_results.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	panel_results.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel_results.visible = false
	root.add_child(panel_results)
	results_box = VBoxContainer.new()
	panel_pause = PanelContainer.new()
	panel_pause.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	panel_pause.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel_pause.visible = false
	root.add_child(panel_pause)

	# main menu
	panel_menu = PanelContainer.new()
	panel_menu.add_theme_stylebox_override("panel", _box_style(Color(0.12, 0.06, 0.04, 0.88), Color(1, 0.82, 0.3), 30, 4))
	_place(panel_menu, 0.5, 0.5, 0.5, 0.5, -300, -330, 300, 330)
	var mg3 := MarginContainer.new()
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		mg3.add_theme_constant_override(side, 30)
	panel_menu.add_child(mg3)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 14)
	mg3.add_child(mv)
	var title := _label(72, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	title.text = "CRUST RUSH"
	title.add_theme_color_override("font_color", Color(1, 0.82, 0.3))
	title.add_theme_constant_override("outline_size", 14)
	mv.add_child(title)
	lbl_menu = _label(20, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	lbl_menu.text = "Hawaiian Bay  ·  3 laps  ·  8 racers"
	lbl_menu.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_menu.custom_minimum_size = Vector2(520, 0)
	mv.add_child(lbl_menu)
	var mb := func(text: String, fn: Callable) -> Button:
		var b2 := Button.new()
		b2.text = text
		b2.add_theme_font_size_override("font_size", 28)
		b2.custom_minimum_size = Vector2(0, 58)
		b2.pressed.connect(fn)
		mv.add_child(b2)
		return b2
	var race_btn: Button = mb.call("Race", _menu_race)
	mb.call("Host an online race", _menu_host)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	ip_edit = LineEdit.new()
	ip_edit.placeholder_text = "Host's address, e.g. 192.168.1.20"
	ip_edit.add_theme_font_size_override("font_size", 22)
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_edit.custom_minimum_size = Vector2(0, 54)
	ip_edit.text_submitted.connect(func(_t): _menu_join())
	row.add_child(ip_edit)
	var jb := Button.new()
	jb.text = "Join"
	jb.add_theme_font_size_override("font_size", 26)
	jb.custom_minimum_size = Vector2(120, 54)
	jb.pressed.connect(_menu_join)
	row.add_child(jb)
	mv.add_child(row)
	btn_start_net = mb.call("Start the online race", _net_start)
	btn_leave_net = mb.call("Leave online", _menu_leave)
	mb.call("Quit", _quit)
	btn_start_net.visible = false
	btn_leave_net.visible = false
	panel_menu.visible = false
	root.add_child(panel_menu)
	race_btn.grab_focus.call_deferred()
	# the web's menus, over the live track
	var ml := CanvasLayer.new()
	ml.layer = 5
	add_child(ml)
	menu = Menu.new()
	menu.visible = false
	ml.add_child(menu)
	menu.go.connect(_menu_go)
	menu.modal_closed.connect(func():
		if state != "menu":
			menu.visible = false)
	menu.setting_changed.connect(func(k, v):
		if k == "toast":
			_toast(String(v))   # (the style shop's messages, web patch 65)
			return
		sel[k] = v
		if k == "p2_ri":
			# a new driver for player 2 starts from that driver's own kart (pc122)
			sel["p2_build"] = _p2_default(int(v))
			menu.p2_build = (sel["p2_build"] as Dictionary).duplicate()
		if k == "favs" or k == "players" or k == "p2_ri" or k == "p2_guid" or k == "p2_build":
			_save_settings()
		if k == "mode":
			_bb_mode_map()   # Balloon Battle's arena comes in behind the menu, and goes again with the mode
		if k == "items":
			# the menu's Items On / Off (web v209): Off switches every item off in Settings > Items, On puts them all back
			sel.erase("items")
			if v == false:
				for it in ITEM_NAMES:
					item_set[it] = false
			elif all_items_off():
				item_set.clear()
			_save_settings()
		pass)
	menu.modal_builders["mp"] = _mp_panel
	menu.shop_done.connect(_sb_shop_done)
	# a friends' room (web rooms): the steps lead back to it, as the web's room screen does
	menu.net_ready.connect(func():
		web.set_ready(true)
		_mp_back())
	menu.net_cup.connect(func(c):
		# a Grand Prix for the room (web: the host starts the cup, cfg.gp goes out with every race)
		var ts: Array = []
		for m in maps:
			if int(m.get("cup", -1)) == int(c):
				ts.append(String(m["id"]))
		if ts.is_empty():
			return
		gp = {"cup": int(c), "race": 0, "pts": [0, 0, 0, 0, 0, 0, 0, 0], "np": {}, "tracks": ts, "net": true}
		web.pend_map = String(ts[0])
		sel["map"] = String(ts[0])
		web._lobby_sync()
		_mp_back())
	menu.net_track.connect(func(m):
		gp = {}
		web.pend_map = String(m)
		sel["map"] = String(m)
		web._lobby_sync()
		_mp_back())
	menu.net_room.connect(_mp_back)
	menu.modal_builders["set"] = _settings_panel
	menu.modal_builders["netlog"] = _netlog_panel
	# world leaderboards and usernames (web v207/v209: scripts/lb.gd); the Records cards open a track's board
	lb = preload("res://scripts/lb.gd").new()
	lb.name = "Lb"
	lb.main = self
	add_child(lb)
	menu.modal_builders["lb"] = lb.board_panel
	menu.modal_builders["lbname"] = lb.name_panel
	# Settings > Graphics > Test my phone (scripts/gfx_test.gd)
	gfx = preload("res://scripts/gfx_test.gd").new()
	gfx.name = "GfxTest"
	gfx.main = self
	add_child(gfx)
	menu.modal_builders["gfx"] = gfx.results_panel
	menu.lb_open.connect(func(mid, mname, c): lb.open_board(mid, mname, c))
	if not auto_drive:
		get_tree().create_timer(2.5).timeout.connect(func():
			# the first time the menu is up: pick a username (once a run of the game; Settings > More changes it)
			if lb.name_ == "" and state == "menu" and menu != null and menu.visible and menu.modal == null:
				lb.open_name(""))
	# the controller's cursor in the menus (scripts/pad_cursor.gd): the last child, so it hears every input before the menus do
	var pcur: Node = preload("res://scripts/pad_cursor.gd").new()   # (by its file, not its class name: a fresh checkout has no class list yet)
	pcur.name = "PadCursor"
	pcur.main = self
	add_child(pcur)
	loading = _loading_screen()
	loading.visible = false
	ml.add_child(loading)


func _apply_display() -> void:
	if not settings_loaded:
		var pd := phone_defaults()
		fps_cap = int(pd[2]) if is_phone else 0
		res_scale = float(pd[1]) if is_phone else 1.0
	_apply_fps()
	_apply_res()
	var vp := get_viewport()
	_apply_quality()
	vp.use_debanding = true


func _toggle_fps() -> void:
	fps_cap = 120 if fps_cap == 60 else (0 if fps_cap == 120 else 60)
	_apply_fps()


func _apply_fps() -> void:
	var cap := 60 if (fps_cap <= 0 and _auto60) else fps_cap
	Engine.max_fps = (60 if cap <= 0 else mini(60, cap)) if _menu_lite else cap
	btn_fps.text = ("Frame rate: %d" % fps_cap) if fps_cap > 0 else "Frame rate: max"


## the phone's Auto frame rate: as fast as the screen shows (120), but 60 once the phone gets hot, or gets warm and a
## race can't hold its frame rate. A phone pushed for 120 heats up within a minute or two and then slows itself down
## (the frame-rate test showed 16 ms frames becoming 31); a steady 60 runs cooler and smoother than a 120 that stutters.
## Back to 120 after two minutes cool. iOS's heat reading comes from ios_native/CRGame.m (CR_THERMAL).
var _auto60 := false
var _auto60_why := ""
var _fps_hist: Array = []        # the race's frames a second, one a second, the last ten
var _fps_hist_t := 0.0
var _cool_t := 0.0


## Android, Frame rate on Auto: a track whose race couldn't hold 60 frames a second draws its 3D view a step smaller the next time it
## loads, down to three steps, and goes back up when a step brought nothing. (The chips differ so much, and the tracks too: the
## owner's tablet draws a neon track in 9 ms and a snowy one in 24.) Only while a track loads: a new size makes the chip build all
## its picture buffers again, which froze a race there for 0.4 to 1.3 seconds (2026-12-26). The graphics tests measure without it
var _dyn := 1.0
var _dyn_map := ""
var _dyn_by := {}        # track -> its share of the resolution, for as long as the game is open
var _dyn_was := {}       # track -> the frame rate of its race before the last step
var _dyn_stop := {}      # track -> settled
var _dyn_n := 0
var _dyn_t := 0.0


func _auto_res(dt: float) -> void:
	if not Droid.on() and OS.get_environment("CR_DYN") == "":
		return
	if gfx != null and gfx.running:
		_dyn_t = 0.0
		_dyn_n = 0
		return
	if state == "race" and not paused:
		if fps_cap == 0:
			_dyn_t += dt
			_dyn_n += 1
		return
	if state == "countdown" or paused or _dyn_map == "" or _dyn_t < 30.0:
		return
	var f := _dyn_n / _dyn_t   # a whole race's, once it is over
	_dyn_t = 0.0
	_dyn_n = 0
	if f >= 56.0 or _dyn_stop.has(_dyn_map):
		return
	var was := float(_dyn_was.get(_dyn_map, 0.0))
	var k := float(_dyn_by.get(_dyn_map, 1.0))
	if was > 0.0 and f < was * 1.04:
		_dyn_by[_dyn_map] = minf(1.0, k + 0.1)   # (the last step brought nothing: the processor is slow here, not the pixels)
		_dyn_stop[_dyn_map] = true
	elif k > 0.75:
		_dyn_by[_dyn_map] = k - 0.1
		_dyn_was[_dyn_map] = f
	print("ANDROID %s ran at %.1f fps: next time its 3D view at %d%% of the setting" % [_dyn_map, f, int(round(float(_dyn_by[_dyn_map]) * 100.0))])


## a track is loading (behind the loading picture)
func _dyn_load(id: String) -> void:
	_dyn_map = id
	_dyn_t = 0.0
	_dyn_n = 0
	var k := float(_dyn_by.get(id, 1.0)) if fps_cap == 0 else 1.0
	if absf(k - _dyn) > 0.01:
		_dyn = k
		_apply_res()


func _auto_fps(dt: float) -> void:
	_auto_res(dt)
	if not is_phone or fps_cap != 0:
		if _auto60:
			_auto60 = false
			_apply_fps()
		return
	var th := int(OS.get_environment("CR_THERMAL")) if OS.get_environment("CR_THERMAL") != "" else Droid.heat()
	_fps_hist_t += dt
	if _fps_hist_t >= 1.0:
		_fps_hist_t = 0.0
		if state == "race" and not paused and not _auto60:
			_fps_hist.append(Engine.get_frames_per_second())
			if _fps_hist.size() > 10:
				_fps_hist.pop_front()
		elif state != "race":
			_fps_hist.clear()
	var avg := 0.0
	for f in _fps_hist:
		avg += float(f)
	avg = avg / _fps_hist.size() if _fps_hist.size() >= 8 else 999.0
	if not _auto60:
		var why := ""
		if th >= 2:
			why = "hot"
		elif th >= 1 and avg < 100.0:
			why = "warm"
		elif avg < 75.0 and not (Droid.on() and DisplayServer.screen_get_refresh_rate() < 75.0):   # (many Android screens are 60 Hz)
			why = "slow"
		if why != "":
			_auto60 = true
			_auto60_why = why
			_cool_t = 0.0
			_fps_hist.clear()
			print("frame rate: Auto now 60 (", why, ", heat ", th, ", race fps ", avg, ")")
			_apply_fps()
	elif _auto60_why != "slow":
		_cool_t = _cool_t + dt if th == 0 else 0.0
		if _cool_t > 120.0:
			_auto60 = false
			print("frame rate: Auto back to the screen's full rate (cool again)")
			_apply_fps()


func _fps_note() -> String:
	if not is_phone:
		return "Auto runs as fast as your monitor shows (with G-SYNC or FreeSync, up to its refresh rate), so the graphics card works flat out. A cap lets it rest between frames: 90 still feels smooth and takes a good share of the load off."
	var now := ""
	if fps_cap == 0 and _auto60:
		now = " Now at 60: " + {"hot": "the phone is hot.", "warm": "the phone is warm and races were slipping below 100.", "slow": "races couldn't hold more than 75."}.get(_auto60_why, "")
	return "Auto runs at the screen's " + ("full rate" if Droid.on() else "120") + " and drops to 60 when the phone warms up or a race can't keep up, which keeps it cooler and steadier." + now


func _toggle_res() -> void:
	var steps := [0.5, 0.67, 0.8, 1.0]
	var i := steps.find(res_scale)
	res_scale = steps[(i + 1) % steps.size()]
	_apply_res()


## below full size on a Forward+ graphics card, AMD FSR 2 draws the 3D view: it rebuilds a sharp full-size picture from
## several smaller frames and is the anti-aliasing too, so multisampling goes off (at 85% it looks close to full size
## and takes a good share of the work off the graphics card). Elsewhere, FSR 1.
func _fsr2() -> bool:
	return res_scale < 0.99 and RenderingServer.get_current_rendering_method() == "forward_plus"


func _msaa() -> Viewport.MSAA:
	if _fsr2():
		return Viewport.MSAA_DISABLED
	return Viewport.MSAA_4X if quality >= 2 else (Viewport.MSAA_2X if quality >= 1 else Viewport.MSAA_DISABLED)   # web Ultra: 4x


## an iPhone (Metal): Apple's own upscaler. FSR on the phone cost more than the pixels it saved: the owner's iPhone 17 Pro
## Max ran 62 fps at 100%, 42 at 85% and 34 at 75% (graphics test, 2026-12-04)
func _metalfx() -> bool:
	return OS.get_name() == "iOS" and RenderingServer.get_current_rendering_driver_name() == "metal"


func _scaler_name() -> String:
	if res_scale >= 0.99:
		return "native"
	return "FSR2" if _fsr2() else ("MetalFX" if _metalfx() else ("bilinear" if is_phone else "FSR"))


## A phone's menus (the owner, 2026-12-04: "Make the menu run at 60fps"): they hold a steady 60 frames a second instead of
## chasing the race's rate, and the track behind them, which a phone's menus always blur, is drawn at half size (the blur
## hides it). The garage's own car view is lighter too (menu.gd _garage_px).
var _menu_lite := false
func _menu_perf() -> void:
	if not is_phone:
		return
	var lite: bool = menu != null and menu.visible and state != "race" and state != "countdown" and not (gfx != null and gfx.running)
	if lite == _menu_lite:
		return
	_menu_lite = lite
	_apply_fps()
	_apply_res()


func _apply_res() -> void:
	var vp := get_viewport()
	if _menu_lite:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.scaling_3d_scale = minf(res_scale, 0.5)
		return
	if res_scale < 0.99:
		if _fsr2():
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		elif _metalfx():
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL
		elif is_phone:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR   # (another phone: FSR's extra pass costs more than it saves)
		else:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	else:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.msaa_3d = _msaa()
	vp.mesh_lod_threshold = (4.0 if Droid.on() else 2.0) if is_phone else 1.0   # (phone: karts and drivers swap to their lighter shapes a little sooner)
	vp.scaling_3d_scale = res_scale if gfx != null and gfx.running else maxf(res_scale * _dyn, minf(res_scale, 0.5))
	vp.fsr_sharpness = 0.25 if sharpen_on else 2.0
	btn_res.text = "Resolution: %d%%" % int(round(res_scale * 100.0))


func _toggle_fullscreen() -> void:
	var w := get_window()
	fs_on = not (w.mode == Window.MODE_FULLSCREEN or w.mode == Window.MODE_EXCLUSIVE_FULLSCREEN)
	_fit_window(false)
	_save_settings()


## the window covers the screen it is on (full screen), or sits inside that screen's free area. Full screen is
## Godot's own (what G-SYNC and the driver expect), put on the screen holding most of the window and checked a few
## times after switching. (A hand-made borderless window, checked every second, made the game choppy: it lost the
## driver's full-screen path, and any mismatch it saw resized the window again. The menus that ran off the right
## edge in full screen were a layout too wide for a 1280 x 720 screen, fixed in the layout itself.)
func _fit_window(startup: bool) -> void:
	if OS.has_feature("mobile") or OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	var w := get_window()
	var cw := OS.get_environment("CR_WIN")   # (tests: CR_WIN=1434x660 is an iPhone 17 Pro Max's shape, for the phone screenshots)
	if cw != "":
		w.mode = Window.MODE_WINDOWED
		w.size = Vector2i(int(cw.get_slice("x", 0)), int(cw.get_slice("x", 1)))
		return
	var scr := _window_screen(w)
	if fs_on:
		w.borderless = false
		if w.mode != Window.MODE_FULLSCREEN and w.mode != Window.MODE_EXCLUSIVE_FULLSCREEN:
			w.mode = Window.MODE_WINDOWED
			var ur := DisplayServer.screen_get_usable_rect(scr)
			w.position = ur.position
			w.size = ur.size
			w.mode = Window.MODE_FULLSCREEN
		_fs_screen = scr
		_fs_check.call_deferred(0)
	else:
		var ur := DisplayServer.screen_get_usable_rect(scr)
		w.mode = Window.MODE_WINDOWED
		w.borderless = false
		w.position = ur.position
		w.size = ur.size
		w.mode = Window.MODE_MAXIMIZED


var _fs_screen := -1
var _fs_t := 0.0


## the screen holding the biggest part of the window (not Godot's guess)
func _window_screen(w: Window) -> int:
	var wr := Rect2i(w.position, w.size)
	var best := w.current_screen
	var best_a := -1
	for i in DisplayServer.get_screen_count():
		var sr := Rect2i(DisplayServer.screen_get_position(i), DisplayServer.screen_get_size(i))
		var a := wr.intersection(sr).get_area()
		if a > best_a:
			best_a = a
			best = i
	return best


## full screen: the window must be its screen's size and place (checked for a moment after switching)
func _fs_check(n: int) -> void:
	var w := get_window()
	if not fs_on or (w.mode != Window.MODE_FULLSCREEN and w.mode != Window.MODE_EXCLUSIVE_FULLSCREEN):
		return
	var scr := _fs_screen if _fs_screen >= 0 and _fs_screen < DisplayServer.get_screen_count() else _window_screen(w)
	var sp := DisplayServer.screen_get_position(scr)
	var ss := DisplayServer.screen_get_size(scr)
	# a pixel or two off (Godot keeps full screen a hair from exclusive) is fine; a different screen's size isn't
	if absi(w.size.x - ss.x) > 4 or absi(w.size.y - ss.y) > 4 or absi(w.position.x - sp.x) > 4 or absi(w.position.y - sp.y) > 4:
		w.mode = Window.MODE_WINDOWED
		w.position = sp
		w.size = ss
		w.mode = Window.MODE_FULLSCREEN
	if n < 3:
		await get_tree().create_timer(0.25).timeout
		_fs_check(n + 1)


## what F3 shows about the window: its size and place against each screen's
func _win_info() -> String:
	var w := get_window()
	var t := "window %dx%d at %d,%d (%s) · drawn %dx%d" % [w.size.x, w.size.y, w.position.x, w.position.y, ["windowed", "minimized", "maximized", "full", "exclusive"][w.mode], int(get_viewport().get_visible_rect().size.x), int(get_viewport().get_visible_rect().size.y)]
	for i in DisplayServer.get_screen_count():
		var sp := DisplayServer.screen_get_position(i)
		var ss := DisplayServer.screen_get_size(i)
		t += " · screen %d: %dx%d at %d,%d x%.2f%s" % [i, ss.x, ss.y, sp.x, sp.y, DisplayServer.screen_get_scale(i), " (this one)" if i == _window_screen(w) else ""]
	return t


func _toggle_pause() -> void:
	if state == "results" or state == "menu":
		return
	if rst_ui != null:
		_rst_no()   # "Restart the race?" is up: Esc / P / Start answer Keep racing
		return
	if sb_map_ui != null:
		_sb_map(false)   # Sandbox's map is up: pause and Start close it (web togglePause)
		return
	if sb_back_ui != null:
		_sb_back_close()   # "Back to the track?" is up: Esc / Start answer Cancel
		return
	if sb_trav and not sb_go.is_empty() and String(sb_go["mode"]) == "map":
		return   # (under the map's cover: there is nothing to pause)
	if net_role != "":
		# an online race carries on for everyone: this only opens the menu
		panel_pause.visible = not panel_pause.visible
		if panel_pause.visible:
			_build_pause()
		return
	paused = not paused
	panel_pause.visible = paused
	if paused:
		_build_pause()


## a centred sheet over a dark wash (the web: .overlay > .panel, 520 CSS px wide)
func _sheet(host: Control, width_css := 520.0, sep_css := 14.0) -> VBoxContainer:
	for c in host.get_children():
		c.queue_free()
	var bg := Menu._Backdrop.new()
	bg.dim = 1.2
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(bg)
	# centred; taller than the window (eight racers and a cup table), it scrolls: the wheel, the right stick,
	# and the highlight moving down to the lower buttons all bring them into view
	var cc := CenterContainer.new()
	host.add_child(Menu.scroll_wrap(cc))
	var mc := MarginContainer.new()
	for side in ["margin_top", "margin_bottom"]:
		mc.add_theme_constant_override(side, menu.zi(10))
	cc.add_child(mc)
	var v := menu.vbox(sep_css)
	v.custom_minimum_size.x = menu.z(width_css)
	mc.add_child(v)
	return v


func _build_pause() -> void:
	var v := _sheet(panel_pause)
	v.add_child(menu.label("PAUSED", menu.f_disp, 48.0, Color("#f7c948"), Color("#7d1d0e"), Vector2(0, 4)))
	var res := menu.button("Resume", "cta", 22.0, Vector4(16, 14, 16, 14))
	res.pressed.connect(_toggle_pause)
	v.add_child(res)
	var in_sb := race != null and race.sb != null
	if in_sb:
		# Sandbox: Map, directly under Resume (web sbMapBtn)
		var mapb := menu.button("Map", "ghost", 20.0, Vector4(14, 12, 14, 12))
		mapb.pressed.connect(func(): _sb_map(true, "pause"))
		v.add_child(mapb)
		# Back to the track, under Map, asked first (web v199 sbBackBtn)
		var backb := menu.button("Back to the track", "ghost", 20.0, Vector4(14, 12, 14, 12))
		backb.pressed.connect(_sb_back_ask)
		v.add_child(backb)
	var row := menu.hbox(10)
	for spec in [["Back to the start line" if in_sb else "Restart race", _restart], ["Settings", _pause_settings], ["Back to Sandbox" if sb_back != "" else "Quit to menu", _to_menu.bind("")]]:
		var b := menu.button(String(spec[0]), "ghost", 15.0, Vector4(12, 12, 12, 12))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(spec[1])
		row.add_child(b)
	v.add_child(row)
	# your own music, controlled from here in any race or mode (iPhone: Apple Music; Settings > Sound has the rest)
	if AppleMusic.available():
		v.add_child(AppleMusic.Card.new(menu, _own_music_on, true))
	elif Droid.can_media():
		v.add_child(_media_row())
	res.grab_focus.call_deferred()


## The restart key (web patch 69, Backspace by default): the first press pauses and asks, the same key again restarts.
## Off line races only (never a room, Sandbox or Balloon Battle). Esc / P / Start, or Keep racing, resume the race.
var rst_ui: Control = null
func _rst_ok() -> bool:
	return (state == "race" or state == "countdown") and net_role == "" and race != null and race.sb == null and T != null and not T.battle \
		and not (menu != null and menu.visible) and sb_go.is_empty()


func _rst_key() -> void:
	if rst_ui != null:
		_rst_go()
		return
	if not _rst_ok():
		return
	paused = true
	panel_pause.visible = true
	var dim := Control.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	for c in panel_pause.get_children():
		c.queue_free()   # (the pause menu is not shown under it: web rstKey hides pauseOv)
	panel_pause.add_child(dim)
	var v := _sheet(dim, 440.0)
	v.add_child(menu.label("Restart the race?", menu.f_disp, 30.0, Color("#fff4dc")))
	var t := menu.label("Press %s again to restart." % Keys.list("restart"), menu.f_med, 17.0, Color("#fff4dc"))
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(380, 0)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var row := menu.hbox(10)
	var yes := menu.button("Restart", "cta", 19.0, Vector4(14, 12, 14, 12))
	var no := menu.button("Keep racing", "ghost", 19.0, Vector4(14, 12, 14, 12))
	yes.pressed.connect(_rst_go)
	no.pressed.connect(_rst_no)
	row.add_child(yes)
	row.add_child(no)
	v.add_child(row)
	rst_ui = dim
	yes.grab_focus.call_deferred()


func _rst_go() -> void:
	if rst_ui != null:
		rst_ui.queue_free()
		rst_ui = null
	_restart()


func _rst_no() -> void:
	if rst_ui != null:
		rst_ui.queue_free()
		rst_ui = null
	paused = false
	panel_pause.visible = false


## "Back to the track?": a small sheet over the pause menu; Move me sets the kart on the road and resumes, Cancel (or Esc / B, which
## the pause menu's own back handling sends here first) goes back to the pause menu
var sb_back_ui: Control = null
func _sb_back_ask() -> void:
	if sb_back_ui != null or race == null or race.sb == null:
		return
	var dim := Control.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	panel_pause.add_child(dim)
	var v := _sheet(dim, 440.0)
	v.add_child(menu.label("Back to the track?", menu.f_disp, 30.0, Color("#fff4dc")))
	var t := menu.label("Your kart will be moved to the nearest part of the track, standing still.", menu.f_med, 17.0, Color("#fff4dc"))
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(380, 0)
	v.add_child(t)
	var row := menu.hbox(10)
	var yes := menu.button("Move me", "cta", 19.0, Vector4(14, 12, 14, 12))
	var no := menu.button("Cancel", "ghost", 19.0, Vector4(14, 12, 14, 12))
	yes.pressed.connect(func():
		_sb_back_close()
		if race != null and race.sb != null and race.player != null:
			race.sb.back_to_track(race.player)
			if paused:
				_toggle_pause()
			_toast("Back on the track"))
	no.pressed.connect(_sb_back_close)
	row.add_child(yes)
	row.add_child(no)
	v.add_child(row)
	sb_back_ui = dim
	no.grab_focus.call_deferred()


func _sb_back_close() -> void:
	if sb_back_ui != null:
		sb_back_ui.queue_free()
		sb_back_ui = null


## ---- things to do (scripts/sandbox_acts.gd; web activities.js) ----
var sb_act_ui: Control = null
func _sb_act_take() -> void:
	if race == null or race.sb == null or race.sb.acts == null or race.sb.acts.near.is_empty() or state != "race" or paused or sb_trav:
		return
	race.sb.acts.start(String(race.sb.acts.near["id"]))


## the end of one: what happened, the coins, Retry and Close (Enter / A retries, Esc / B closes: the buttons have the focus)
func _sb_act_end(o: Dictionary) -> void:
	SandboxActs.ended = {}
	var w: Array = SandboxActs.end_words(o)
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_race.add_child(host)
	var v := _sheet(host, 380.0)
	v.add_child(menu.label(String(w[0]), menu.f_disp, 30.0, Color("#fff4dc")))
	var t := menu.label(String(w[1]), menu.f_med, 17.0, Color("#fff4dc"))
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(340, 0)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var row := menu.hbox(10)
	var again := menu.button("Retry", "cta", 19.0, Vector4(14, 12, 14, 12))
	var close := menu.button("Close", "ghost", 19.0, Vector4(14, 12, 14, 12))
	again.pressed.connect(func():
		_sb_act_close()
		_sb_act_retry(o))
	close.pressed.connect(_sb_act_close)
	row.add_child(again)
	row.add_child(close)
	v.add_child(row)
	sb_act_ui = host
	again.grab_focus.call_deferred()


func _sb_act_close() -> void:
	if sb_act_ui != null:
		sb_act_ui.queue_free()
		sb_act_ui = null


## Retry: a challenge starts again where you are (in its place); a delivery goes back to its marker by fast travel
func _sb_act_retry(o: Dictionary) -> void:
	if race == null or race.sb == null or state != "race":
		return
	var aid := String(o["id"])
	var a: Dictionary = o["a"]
	if String(race.sb.id) == String(a["at"]):
		if String(a["kind"]) == "deliver":
			_sb_act_put_start(aid)
		else:
			race.sb.acts.start(aid)
		return
	SandboxActs.retry = aid
	_sb_travel(String(a["at"]), "")


## set the kart down on an activity's marker, standing, and start it
func _sb_act_put_start(aid: String) -> void:
	if race == null or race.sb == null or race.sb.acts == null:
		return
	for m in race.sb.acts.marks:
		if String(m["id"]) == aid:
			var j: int = m["j"]
			kart.x = float(m["x"])
			kart.y = float(m["z"])
			kart.a = atan2(T.ty[j], T.tx[j])
			kart.ma = kart.a
			kart.idx = j
			kart.speed = 0.0
			kart.wy = float(m["y"])
			kart.last_g = kart.wy
			kart._save_prev()
			break
	race.sb.acts.start(aid)


## how many computer racers the next race has (web v200 cpuCount): the menu's choice; Last Slice and Balloon Battle at least one
func _cpu_count() -> int:
	var n := clampi(int(sel.get("cpus", 7)), 0, 7)
	var md := String(sel.get("mode", ""))
	return maxi(1, n) if (md == "lss" or md == "bb") else n


## ---- pulling into the mechanic's shop (web v205 patch 41: sbShopTick / sbShopFrame) ----
## Through the door the shop takes over: the kart rolls slowly onto the lift bay and stops, the camera cuts to a low shot inside
## behind the lift, the kart's name comes up, and after a moment (or at any key or button) the driver screen opens as before.
var sb_cine := {}


func _sb_cine_start() -> void:
	if race == null or race.sb == null or kart == null or not sb_cine.is_empty():
		return
	var S: Dictionary = Sandbox.SHOP
	var bay := float(sb_view.shop_meta.get("bay", -4.1)) if sb_view != null and sb_view.get("shop_meta") is Dictionary else -4.1
	sb_cine = {"t": 0.0, "fx": kart.x, "fy": kart.y, "tx": float(S["x"]), "ty": float(S["z"]) + bay}
	var bd: Dictionary = KartBuilder.info["bodies"][int(_my_build()["b"])] if KartBuilder.ready() else {}
	_show_center(String(bd.get("name", "Your kart")), 2.4)


func _sb_cine_tick(dt: float) -> void:
	if sb_cine.is_empty() or kart == null or race == null or race.sb == null:
		sb_cine = {}
		return
	var t: float = float(sb_cine["t"]) + dt
	sb_cine["t"] = t
	var S: Dictionary = Sandbox.SHOP
	var u := clampf(t / 1.5, 0.0, 1.0)
	var e := 1.0 - (1.0 - u) * (1.0 - u)
	kart.x = lerpf(float(sb_cine["fx"]), float(sb_cine["tx"]), e)
	kart.y = lerpf(float(sb_cine["fy"]), float(sb_cine["ty"]), e)
	kart.a = lerp_angle(kart.a, -PI / 2.0, minf(1.0, dt * 6.0))
	kart.ma = kart.a
	kart.speed = 0.0
	kart.wy = race.sb.ground(kart.x, kart.y, 2.0)
	kart._save_prev()
	# inside, low, behind the lift and to one side, looking at the kart as it rolls on
	var cp := Vector3(float(S["x"]) + 26.0, 11.0, float(S["z"]) - float(S["d"]) / 2.0 + 14.0)
	cam.global_position = cp.lerp(cp + Vector3(-4.0, 1.5, 3.0), clampf(t / 2.6, 0.0, 1.0))
	cam.look_at(Vector3(kart.x, kart.wy + 5.0, kart.y), Vector3.UP)
	if t > 2.6:
		sb_cine = {}
		_sb_shop_open()


## ---- the mechanic's shop (web v200 sbShopOpen / sbShopDone) ----
var sb_shop_put := false
func _sb_shop_open() -> void:
	if race == null or race.sb == null or sb_trav:
		return
	SandboxActs.finish("cancel")
	_to_menu("")
	menu.shop = true
	menu.visible = true
	menu.open("driver")


func _sb_shop_done() -> void:
	sb_shop_put = true
	sb_back = String(Sandbox.SHOP["id"])
	if not _sb_return():
		sb_shop_put = false
		menu.open("home")


func _pause_settings() -> void:
	menu.visible = true
	menu.show_modal("set")


var _back_at := -1000


## Android's Back: Esc everywhere (closes a pop-up, goes back a screen, pauses the race); on the home screen it leaves the game
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and Droid.on():
		Droid.fit_drawing(get_viewport())
	# leaving for another app in the middle of a race pauses it: coming back, the kart was off again at once. (Not on line: the
	# others race on)
	if what == NOTIFICATION_APPLICATION_PAUSED and race != null and state in ["race", "countdown"] and not paused and net_role == "" and web.role == "" and not (gfx != null and gfx.running):
		_toggle_pause()
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	# Godot tells of one press twice (as a key, and as Android's own Back): a race paused and went on again at once
	var now := Time.get_ticks_msec()
	if now - _back_at < 250:
		return
	_back_at = now
	if menu != null and menu.visible and menu.cur == "home" and menu.modal == null:
		Droid.leave()
		return
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_ESCAPE
		e.physical_keycode = KEY_ESCAPE
		e.pressed = down
		Input.parse_input_event(e)


func _quit() -> void:
	get_tree().quit()


# ---------------------------------------------------------------- race flow

func _restart() -> void:
	if net_role == "host":
		_net_start()
	elif net_role == "client":
		_toast("Only the host can restart the race")
	else:
		sb_next = race != null and race.sb != null   # (in Sandbox: set down at the start line again, still in Sandbox)
		_start_race({})


## builds the grid: a one-player race, or (online) the configuration the host sent
func _start_race(cfg: Dictionary, bg := false) -> void:
	var cpu_n := 7 if bg else _cpu_count()   # (bg: the menu's background race, always a full grid; a race started from the menu is not one)
	if not sb_go.is_empty() or sb_tun != null:
		_sb_go_finish()   # (a Sandbox journey in hand is ended first; in a race there never is one)
	if menu != null:
		menu.visible = false
		menu.close_modal()
	paused = false
	panel_pause.visible = false
	panel_results.visible = false
	panel_menu.visible = false
	hud_race.visible = true
	_split_stop()
	_clear_race_nodes()
	if cfg.has("map") and String(cfg["map"]) != map_id:
		if not load_map(String(cfg["map"])):
			_to_menu("This race is on %s, which isn't in your maps folder." % String(cfg["map"]))
			return
	race = Race.new()
	race_pay = 0
	# the developer options' race settings (web patch 68): in a room the host's (cfg "dev", every kart), off line yours (your kart only)
	var wcfg: Dictionary = web.cfg if (web.role != "" and not web.cfg.is_empty()) else cfg
	if not bg and (web.role != "" or net_role != "") and not wcfg.is_empty():
		race.dev = (wcfg["dev"] as Dictionary).duplicate(true) if wcfg.get("dev") is Dictionary else {}
		race.dev_all = true
	elif not bg and cfg.is_empty():
		race.dev = dev_race().duplicate(true)
	race.dev_local = dev_here().duplicate(true) if (not bg and cfg.is_empty()) else {}
	# Sandbox: only when it was asked for by a real start (never for the menu's background race), off line
	race.sb_want = sb_next and cfg.is_empty() and net_role == "" and (web.role == "" or web.sbx)   # (web.sbx: a friends' room's Sandbox, web patch 46)
	sb_next = false
	_sb_view_clear()
	var pri := int(sel["ri"])
	var two := not bg and cfg.is_empty() and _split_want()
	if two:
		# split screen (pc120): two people in the middle of the grid, as an online room seats them
		var cf := race.make_cfg(roster, pri, [1, 2], (randi() & 0x7fffffff) + 1, String(sel["cls"]), _my_build(), {2: {"ri": int(sel.get("p2_ri", -1)), "build": sel.get("p2_build", {}) if sel.get("p2_build") is Dictionary else {}}})
		Race.trim_cpus(cf, cpu_n)
		race.setup_cfg(T, roster, cf, 1)
	elif cfg.is_empty():
		race.setup(T, roster, pri, 0, String(sel["cls"]), _my_build(), cpu_n)
	else:
		race.setup_cfg(T, roster, cfg, (web.me + 1) if (web.role != "" and not web.cfg.is_empty()) else multiplayer.get_unique_id())
		if web.hosting():
			for k in race.karts:
				if k.peer > 1:
					k.web = true
	kart = race.player
	kart2 = null
	if two:
		for k in race.karts:
			if k.peer == 2:
				kart2 = k
		if kart2 != null:
			kart2.remote = false
			kart2.is_player = true
			kart2.ai["auto"] = auto_drive
			race.player2 = kart2
	race.net_on = net_role != "" or web.role != ""
	if auto_drive and net_role != "client":
		kart.ai["auto"] = true
	race.items_off = items_off()
	if race.bb != null:
		# a battle gives the bowling meatball to everyone, unlocked or not, unless it is switched off in Settings
		# (items_off cannot tell "locked" from "switched off")
		race.bb.meat_off = item_set.get("meatball", true) == false
		bb_cam_f = 1.0
		bb_fin = 2.4
	# the network log: a row a second of every online race (Settings > More > Network log)
	NetLog.stop(_net_names())
	if (net_role != "" or web.racing()) and not cfg.is_empty():
		NetLog.start("client" if web.racing() else net_role, map_id, ["fast", "balanced", "ultra"][clampi(quality, 0, 2)], _net_names())
	var lss := String(cfg.get("mode", "")) == "lss" if not cfg.is_empty() else (String(sel.get("mode", "")) == "lss" and gp.is_empty())
	# an arena map is a Balloon Battle (the race set that up itself, scripts/race.gd setup_cfg); otherwise as before
	race.mode = "bb" if race.bb != null else ("lss" if lss else "")
	if race.sb != null:
		race.mode = "sb"   # (the race set Sandbox up itself, scripts/race.gd setup_cfg)
	# a race without items (web v209, patch 47): every item switched off in Settings > Items (off line), or the host's choice (cfg "ni");
	# never the menu's background race, Last Slice, Balloon Battle or Sandbox. No boxes at all: none drawn, none taken, none guessed.
	race.noitm = false
	if not bg and race.mode == "":
		if web.role != "" and not web.cfg.is_empty():
			race.noitm = bool(web.cfg.get("ni", false))
		elif net_role != "" and not cfg.is_empty():
			race.noitm = bool(cfg.get("ni", false))
		elif cfg.is_empty() and net_role == "" and web.role == "":
			race.noitm = all_items_off()
	if race.noitm:
		race.boxes.clear()
	T.LAPS = 99 if race.mode == "lss" else T.laps0   # (pc99: LSS goes by the clock; 99 is a safety net)
	spec_k = null
	_spec_reset()
	if sfx != null and kart != null:
		sfx.set_body(String(kart.info.get("body", "")))
	view.setup(T, race, fx, cam, items_lib)
	view.contact_decals = view.contact_decals.filter(func(d): return is_instance_valid(d))
	for k in race.karts:
		view.add_kart(k, _kart_scene)
	if env != null:
		view.set_contact(not env.ssao_enabled)
	view.build_boxes()
	view.build_world_haz(haz_lib)
	view.build_pads()
	hud.race = race
	hud.me = kart
	hud.T = T
	# your best run on this track and class: its time under the clock, and its ghost (not in Last Slice Standing)
	if ghost == null:
		ghost = Ghost.new()
		ghost.name = "Ghost"
		add_child(ghost)
	var best := Ach.best(map_id, String(cfg.get("cls", sel["cls"])) if not cfg.is_empty() else String(sel["cls"]))
	hud.pb_text = (("Old-rules best " if Ach.old_rules(best) else "Best ") + Hud._fmt(float(best["t"]))) if not best.is_empty() else ""   # (pc91)
	if race.mode == "bb" or race.mode == "sb":
		# a battle has no lap time: no best under the clock, no ghost, nothing recorded (nor has Sandbox: web if(mode!=='lss'&&!SBX)ghostStart())
		hud.pb_text = ""
		ghost.start({}, false, kart.ri, {})
		ghost.recording = false
	elif race.mode == "lss" or auto_drive or kart2 != null:   # (split screen: no ghost on either half)
		ghost.start({}, false, kart.ri, {})
		ghost.recording = not auto_drive and kart2 == null
	else:
		ghost.start(best, ghost_on, kart.ri, _my_build())
	hud.icons = icons
	hud.portraits = portraits
	hud.racer_cols = []
	for r in T.racers:
		hud.racer_cols.append(Color.html(String((r as Dictionary)["color"])))
	if kart2 != null:
		_split_start()
	state = "countdown"
	cd = 3.2
	fin_t = 0.0
	last_lap = 1
	shown_finish = false
	was_last = false
	last_run = {}
	race_taint = false
	found_sc = {}
	net_fresh = true
	net_out.clear()
	cam_a = kart.ma
	cam_snap = true
	shake_imp = 0.0
	fin_punch = 0.0
	_fin_clear()   # (pc98)
	stats = {"used": {}, "spins": 0, "boxes": 0, "player_spins": 0, "abilities": {}}
	if race.sb != null:
		# Sandbox: the place's name and a short wait, no "3, 2, 1" (web: cd=SBX?.9:3.4; showBanner(SB.reg.name,2.2,'md'))
		_sb_started()
		cd = 0.9
		_show_center(race.sb.title, 2.2, "md" if String(race.sb.title).length() <= 18 else "sm")   # (a long name at the larger size is wider than the screen)
		return
	_show_both("3", 0.9)


func _show_center(t: String, dur: float, kind := "md") -> void:
	if hud != null:
		hud.banner(t, dur, kind)


func _kart_scene(file: String) -> PackedScene:
	if not kart_scenes.has(file):
		kart_scenes[file] = load("res://assets/kart/" + file)
	return kart_scenes[file]


## web shake(): impulses add up (to 1.6) and fade at the camera
func _shake(a: float) -> void:
	shake_imp = minf(1.6, shake_imp + a)


## web edgeFx: a colour flash creeping in from the screen edges
func _edge(col: Color, soft := false) -> void:
	edge_c = col
	edge_a = 0.5 if soft else 0.8
	edge_t = 0.3


func _toast(t: String, dur := 1.6) -> void:
	if hud != null:
		hud.banner(t, dur, "sm")


func _ordinal(n: int) -> String:
	var suf := "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suf]


func _physics_process(dt: float) -> void:
	if T == null or race == null:
		return
	if state == "menu":
		return
	if (state == "race" or state == "countdown") and (test_drive or _dev_alt()):   # (pc79)
		race_taint = true
		var SA = preload("res://scripts/sandbox_acts.gd")
		if not SA.act.is_empty():
			SA.act["cheat"] = true
	bb_dt = dt
	if web.racing():
		_web_physics(dt)
		return
	if web.hosting():
		# hosting browser friends: wait until everyone has the track loaded, then race with their controls fed in
		if not web.go:
			for k in race.karts:
				k._save_prev()
			return
		web.host_pre()
		_sim_tick(dt)
		web.host_post()
		return
	if net_role == "client":
		if state != "results":
			race.haz_guest_step(dt)
		_net_client_tick()
		return
	if paused or test_hold:
		return
	_sim_tick(dt * (_fin_ts() if fin_on and net_role == "" else 1.0))   # (pc98: the finish's slow motion, off line only)
	if net_role == "host":
		_net_host_tick()


func _sim_tick(dt: float) -> void:
	if auto_drive and kart != null:
		kart.ai["auto"] = true
	if state == "countdown":
		var before := ceili(cd)
		cd -= dt
		var after := ceili(cd)
		if after != before and after > 0:
			_show_both(str(after), 0.9)
			sfx.play("beep")
		if cd <= 0.0:
			state = "race"
			race.state = "race"
			if race.sb == null:   # (Sandbox: the place's name stays up, nothing is started)
				_show_both("Go!", 1.0)
				sfx.play("go")
		for k in race.karts:
			k._save_prev()
		return
	if sb_trav and not sb_go.is_empty() and String(sb_go["mode"]) == "map":
		# Sandbox, fast travel from the map: the game stands still under the cover until the kart is set down
		for k in race.karts:
			k._save_prev()
		return
	if split_live and kart2 != null:
		race.p2_inp = _p2_input()
	race.update(dt, _input_state())
	sfx.dedupe.clear()
	var two_up := split_live and kart2 != null
	_keep_ev = two_up   # (player 2's pass reads the same events, then they are cleared)
	_drain_events()
	_keep_ev = false
	if two_up:
		_p2_drain()
	if race.sb != null:
		_sb_tick()
	if state == "race":
		if _counts() and kart != null and not kart.finished:
			if kart.glide:
				Ach.add("glide", dt)
			if race.race_time > 8.0 and race.stand.size() > 1 and race.stand[race.stand.size() - 1] == kart:
				was_last = true
		_finish_check()
		if split_live and kart2 != null:
			_p2_checks()
		# the race is over once every person has finished (the computer drivers get estimated times)
		var all_done := true
		for k in race.karts:
			if k.peer != 0 and not k.finished:
				all_done = false
			elif k.peer != 0 and k.remote:
				k.ai["auto"] = true
		if race.mode == "lss":
			all_done = race.lss_done
		elif race.mode == "bb":
			all_done = race.bb.over   # (the player going out does not end the round: the others play on)
		if all_done:
			state = "finished"
			fin_t = bb_fin if race.mode == "bb" else 3.5   # (the web shows a battle's results 2.4 s after its last banner; .7 s when the round was played out fast)
	elif state == "finished":
		if not fin_on:   # (pc98: the cinematic finish first)
			fin_t -= dt
		if fin_t <= 0.0:
			race.finalize()
			state = "results"
			_show_results()
	if state == "race":
		_lap_check()


func _finish_check() -> void:
	if race.mode == "lss" or race.mode == "bb":   # (a battle ends on the clock, with "Time!": no best time, no race achievements)
		return
	if kart.finished and not shown_finish:
		shown_finish = true
		_progress_finish()
		kart.ai["auto"] = true
		_show_center("Finish!", 2.4)
		fin_punch = 0.0001
		_shake(0.5)
		sfx.play("finish")
		_fin_start()


## (pc98) the cinematic finish, as the web's patch 110: A trackside (0-2.3 s), B the driver (2.3-4.6), C the sign (4.6-7.2)
const FIN_COL := [[Color("#ffcf40"), Color("#8a5a00")], [Color("#e2e7ef"), Color("#4a5260")], [Color("#d98a48"), Color("#6a3410")], [Color("#fff4dc"), Color("#7a3a10")]]


## (pc99) "lap 2 of 3"; in Last Slice Standing (no lap total) "lap 2"
func _lap_of(k: Kart) -> String:
	var lp := mini(T.LAPS, int(floor(maxf(0.0, float(k.prog)) / T.N)) + 1)
	return ("lap %d" % lp) if race != null and race.mode == "lss" else ("lap %d of %d" % [lp, T.LAPS])


func _mmss(t: float) -> String:
	return "%d:%02d" % [int(t / 60.0), int(fmod(t, 60.0))]


func _fin_start() -> void:
	_fin_clear()
	if split_live or spec_on or kart == null or race == null or race.mode == "lss" or race.mode == "bb" or race.sb != null or T.battle or auto_drive:
		return
	fin_on = true
	fin_tt = 0.0
	fin_shot = -1
	_fin_ui(true)


func _fin_end() -> void:
	if not fin_on:
		return
	fin_on = false
	_fin_ui(false)
	cam_snap = true
	fin_t = minf(fin_t, 0.35)


func _fin_clear() -> void:
	if fin_grp != null and is_instance_valid(fin_grp):
		fin_grp.queue_free()
	fin_grp = null
	if fin_on:
		fin_on = false
		_fin_ui(false)


func _fin_ts() -> float:
	return 0.28 if fin_tt < 2.3 else (0.4 if fin_tt < 4.6 else 0.4 + 0.45 * minf(1.0, (fin_tt - 4.6) / 2.6))


func _fin_ui(on: bool) -> void:
	if fin_ui == null:
		if not on:
			return
		fin_ui = CanvasLayer.new()
		fin_ui.layer = 40
		add_child(fin_ui)
		for i in 2:
			var r := ColorRect.new()
			r.color = Color.BLACK
			r.anchor_left = 0.0
			r.anchor_right = 1.0
			r.anchor_top = 0.0 if i == 0 else 0.895
			r.anchor_bottom = 0.105 if i == 0 else 1.0
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			fin_ui.add_child(r)
		var l := Label.new()
		l.text = "Tap to skip" if is_phone else "Press any key to skip"
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", Color(1, 0.96, 0.86, 0.66))
		l.anchor_left = 1.0
		l.anchor_right = 1.0
		l.anchor_top = 1.0
		l.anchor_bottom = 1.0
		l.offset_left = -240.0
		l.offset_right = -18.0
		l.offset_top = -38.0
		l.offset_bottom = -14.0
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		fin_ui.add_child(l)
	fin_ui.visible = on
	if hud_race != null:
		if on:
			fin_hud = hud_race.visible
			hud_race.visible = false
		else:
			hud_race.visible = fin_hud


## a word in 3D letters (Bungee), centred, one node per letter (so each can pop in); size = the font's em in world units
func _fin_word(s: String, size: float, depth: float, c: Array) -> Node3D:
	var g := Node3D.new()
	var font: Font = load("res://assets/fonts/Bungee-Regular.ttf")
	var fs := 64
	var px := size / float(fs)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c[0]
	mat.metallic = 0.55
	mat.roughness = 0.28
	mat.emission_enabled = true
	mat.emission = c[1]
	mat.emission_energy_multiplier = 0.55
	var x := 0.0
	var parts: Array = []
	for ch in s.to_upper():
		var w := font.get_char_size(ch.unicode_at(0), fs).x * px
		if ch != " ":
			var tm := TextMesh.new()
			tm.text = ch
			tm.font = font
			tm.font_size = fs
			tm.depth = depth
			tm.pixel_size = px
			tm.material = mat
			var piv := Node3D.new()
			var mi := MeshInstance3D.new()
			mi.mesh = tm
			piv.add_child(mi)
			piv.position.x = x + w / 2.0
			g.add_child(piv)
			parts.append(piv)
		x += w
	for n in g.get_children():
		(n as Node3D).position.x -= x / 2.0
	g.set_meta("w", x)
	g.set_meta("L", parts)
	return g


func _fin_ord(n: int) -> String:
	var v := n % 100
	if v > 10 and v < 14:
		return str(n) + "TH"
	return str(n) + (["TH", "ST", "ND", "RD"][v % 10] if v % 10 < 4 else "TH")


## the point `dist` ahead along the track from the kart's lap point, the way it is going: [x, y, tx, ty]
func _fin_ahead(k: Kart, dist: float) -> Array:
	var j := k.idx
	var dir := 1 if cos(k.ma) * T.tx[j] + sin(k.ma) * T.ty[j] >= 0.0 else -1
	var acc := 0.0
	var n := 0
	while acc < dist and n < T.N:
		var j2 := (j + dir + T.N) % T.N
		acc += Vector2(T.px[j2] - T.px[j], T.py[j2] - T.py[j]).length()
		j = j2
		n += 1
	return [T.px[j], T.py[j], T.tx[j] * dir, T.ty[j] * dir, j]   # (pc113: and which point, for the road's height there)


func _fin_cam(dt: float, k: Kart, rx: float, ry: float, rz: float, rma: float) -> void:
	var t := fin_tt
	var fx := cos(rma)
	var fy := sin(rma)
	var sh := 0 if t < 2.3 else (1 if t < 4.6 else 2)
	var cut := sh != fin_shot
	var ez := func(q: float) -> float: return 2.0 * q * q if q < 0.5 else 1.0 - pow(-2.0 * q + 2.0, 2.0) / 2.0
	var online := net_role != "" or web.racing()
	if cut:
		fin_shot = sh
		fin_sp = absf(k.speed)
		fin_side = 1.0 if randf() < 0.5 else -1.0
		if sh == 0:
			var a := _fin_ahead(k, maxf(40.0, fin_sp * (0.9 if online else 0.32)))
			var nxa := -float(a[3])
			var nya := float(a[2])
			var lat := T.lateral(k.idx, k.x, k.y)
			var side := 1.0 if lat >= 0.0 else -1.0
			var cl := lat + side * 20.0
			if absf(cl) > T.RW * 0.95:
				cl = lat - side * 20.0
			var x := float(a[0]) + nxa * cl
			var y := float(a[1]) + nya * cl
			fin_cp = Vector3(x, T.ground(x, y) + T.ey[int(a[4])] + 3.2, y)   # (pc113) on the road, raised decks too
		if sh == 2:
			var d := clampf(fin_sp * (2.1 if online else 1.25), 70.0, 420.0)
			var a := _fin_ahead(k, d)
			var pl := maxi(1, k.place)
			var top := _fin_word(_fin_ord(pl), 15.0, 4.2, FIN_COL[mini(pl, 4) - 1])
			var nm := _fin_word(_web_name(), 7.2, 2.4, FIN_COL[3])
			top.position.y = 11.5
			var g := Node3D.new()
			g.add_child(top)
			g.add_child(nm)
			g.scale = Vector3.ONE * minf(1.0, T.RW * 1.7 / maxf(1.0, maxf(float(top.get_meta("w")), float(nm.get_meta("w")))))
			add_child(g)
			g.global_position = Vector3(float(a[0]), T.ground(float(a[0]), float(a[1])) + T.ey[int(a[4])] + 14.0, float(a[1]))   # (pc113)
			g.rotation.y = atan2(-float(a[2]), -float(a[3]))
			var L: Array = (top.get_meta("L") as Array) + (nm.get_meta("L") as Array)
			for l in L:
				(l as Node3D).scale = Vector3.ONE * 0.001
			g.set_meta("L", L)
			fin_born = t
			fin_grp = g
	if fin_grp != null and is_instance_valid(fin_grp):
		var L: Array = fin_grp.get_meta("L")
		for i in L.size():
			var u := clampf((t - fin_born - i * 0.05) / 0.45, 0.0, 1.0)
			var o := 1.0 + sin(u * PI) * 0.35 * (1.0 - u) if u < 1.0 else 1.0
			(L[i] as Node3D).scale = Vector3.ONE * maxf(0.001, float(ez.call(u)) * o)
			(L[i] as Node3D).rotation.y = (1.0 - u) * 1.2
	var fov := 48.0
	var kp := Vector3(rx, rz, ry)
	if sh == 0:
		cam.global_position = fin_cp
		var tg := kp + Vector3(0, 2.6, 0)
		fin_lk = tg if cut else fin_lk.lerp(tg, 1.0 - exp(-10.0 * dt))
		if cam.global_position.distance_to(fin_lk) > 0.1:
			cam.look_at(fin_lk, Vector3.UP)
		var dd := cam.global_position.distance_to(fin_lk)
		fov = clampf(rad_to_deg(2.0 * atan(15.0 / maxf(1.0, dd))), 16.0, 52.0)
	elif sh == 1:
		var hd := kp + Vector3(0, 4.0, 0)
		var v: Dictionary = view.views.get(k, {})
		var drv: Node3D = (v["model"] as Node3D).find_child("driver", true, false) as Node3D if v.get("model") is Node3D else null
		if drv != null:
			hd = drv.global_position
		hd.y += 1.4
		var u := clampf((t - 2.3) / 2.3, 0.0, 1.0)
		var an := rma + fin_side * (0.14 + 0.22 * float(ez.call(u))) * PI   # (pc100) round to the front quarter, not past side-on
		var R := (14.0 - 2.0 * u) * k.sf
		var up := maxf(3.0, R * 0.58)   # looking down into the cockpit, so the face shows over the door
		var cx := hd.x + cos(an) * R
		var cz := hd.z + sin(an) * R
		cam.global_position = Vector3(cx, maxf(hd.y + up, T.ground(cx, cz) + 1.5), cz)
		cam.look_at(hd, Vector3.UP)
		fov = 34.0
	else:
		var u := float(ez.call(clampf((t - 4.6) / 2.6, 0.0, 1.0)))
		var bx := rx - fx * (24.0 + 10.0 * u)
		var by := ry - fy * (24.0 + 10.0 * u)
		fin_cp = Vector3(bx, maxf(rz, T.ground(bx, by)) + 6.0 + 14.0 * u, by)
		cam.global_position = fin_cp if cut else cam.global_position.lerp(fin_cp, 1.0 - exp(-8.0 * dt))
		var tg := Vector3(rx + fx * 8.0, rz + 4.0, ry + fy * 8.0)
		if fin_grp != null and is_instance_valid(fin_grp):
			tg = tg.lerp(fin_grp.global_position + Vector3(0, 4.0, 0), 0.35 + 0.25 * u)
		fin_lk = tg if cut else fin_lk.lerp(tg, 1.0 - exp(-6.0 * dt))
		cam.look_at(fin_lk, Vector3.UP)
		fov = 50.0
	cam.fov = fov if (cut or sh == 0) else cam.fov + (fov - cam.fov) * minf(1.0, dt * 6.0)


## whether what your kart does counts towards your records and awards: not while a test drives it (the automatic tests, and
## Settings > Test my phone, Check every map and What costs what, which used to earn awards for you, 2026-12-26)
func _counts() -> bool:
	return not auto_drive and not (gfx != null and gfx.running)


## the player's run is in: personal best, recent races, achievements (not in the automatic test drives)
func _progress_finish() -> void:
	last_run = {}
	if not _counts() or kart == null or kart.est:
		return
	var cls := String(sel["cls"])
	var run := ghost.finish() if ghost != null and race.mode != "lss" else {}
	if race_taint:
		last_run = {"cheat": true}   # (pc79) not counted: no best, no recent race, no leaderboard run
	else:
		last_run = Ach.record(map_id, cls, kart.finish_time, kart.place, kart.ri, _my_build(), run)
	# the world leaderboard (scripts/lb.gd): every race counts, on line or off; alone = no other kart on the grid; no items = race.noitm
	if lb != null and not test_drive and not race_taint and race.mode == "":
		var bd: Dictionary = KartBuilder.info["bodies"][int(_my_build()["b"])] if KartBuilder.ready() else {}
		lb.run(map_id, cls, kart.finish_time, kart.racer_name, String(bd.get("name", "Kart")), race.karts.size() == 1, race.noitm or not race.itm_used)   # (web patch 64: no item used counts too)
	_race_pay()
	Ach.n_tracks = maxi(1, _n_tracks())   # (the tracks there are to race on: the Balloon Battle arena is not one)
	Ach.race_done(kart.place, was_last, cls, kart.ri, map_id, gp)
	_ach_toasts()


## a toast for each achievement just won, one after another (web achToast)
func _ach_toasts() -> void:
	var i := 0
	while not Ach.fresh.is_empty():
		var a: Array = Ach.fresh.pop_front()
		var lv := KartBuilder.livery(String(a[5])) if KartBuilder.ready() else {}
		var txt := "Achievement: %s" % String(a[1]) + (" · %s livery unlocked" % String(lv.get("name", "")) if not lv.is_empty() else "")
		if String(a[6]) != "":
			txt += " · %s item unlocked" % String(Ach.ITEM_NAMES.get(String(a[6]), a[6]))
		get_tree().create_timer(0.4 + i * 4.2).timeout.connect(func():
			hud.toast(txt, 3.8)
			sfx.play("lap", 0.8, 1.2))
		i += 1


func _lap_check() -> void:
	if race.mode == "bb" or race.mode == "sb":
		return   # no laps in a battle: circling the middle of the table must not call "Lap 2" or the final-lap music (nor in Sandbox: web !BATTLE&&!SBX)
	var lp := kart.lap()
	if lp != last_lap and not kart.finished:
		last_lap = lp
		var split := ghost.lap(race.race_time, lp) if ghost != null else ""
		_toast(("Final lap" if lp == T.LAPS else "Lap %d" % lp) + (" · " + split if split != "" else ""), 2.0 if split != "" else 1.4)
		if lp == T.LAPS and music != null:
			music.final_lap()
		sfx.play("lap", 1.0, 1.2 if lp == T.LAPS else 1.0)


func _drain_events() -> void:
	if net_role == "host" and not net_peers.is_empty():
		for i in race.karts.size():
			for e in race.karts[i].events:
				net_out.append(["e", i, e])
		for e in race.fx:
			var d: Dictionary = (e as Dictionary).duplicate()
			for key in ["k", "a", "b", "by"]:
				if d.has(key) and d[key] is Kart:
					d[key] = race.karts.find(d[key])
			net_out.append(d)
	for k in race.karts:
		for e in k.events:
			if not _in_p2:
				view.kart_event(k, e)
			var mine := k == kart
			if e.begins_with("boost") and e.length() == 6:
				var tier := int(e.right(1))
				if mine and tier == 3 and _counts() and state == "race":
					Ach.add("drift3")
				if mine:
					_shake(0.15 + tier * 0.05)
					sfx.play("boost", 0.8, 1.0 + 0.12 * tier)
			elif e == "pad":
				if mine:
					_shake(0.25)
					sfx.play("boost", 0.7)
			elif e == "sc" or e == "sc_new":
				if mine and _counts() and state == "race":
					Ach.add("routes")
				if mine and e == "sc_new" and not found_sc.has(k.sc):
					# a hidden shortcut found for the first time this race
					found_sc[k.sc] = true
					sfx.play("tier", 0.9, 1.3)
					_edge(Color("#7dff8a"), true)
			elif e == "loopout":
				if mine and _counts() and state == "race":
					Ach.add("loops")
				if mine:
					_shake(0.5)
					sfx.play("boost", 0.8, 1.3)
			elif e == "loopin":
				if mine:
					sfx.play("boost", 0.6, 1.2)
			elif e == "wall":
				if mine:
					_shake(0.25)
					sfx.play("bump", 0.7)
			elif e == "bump":
				if mine:
					_shake(0.5)
				sfx.play("bump", _near(k))
			elif e == "respawn":
				if mine:
					cam_snap = true
					_shake(0.4)
					_edge(Color.WHITE, true)
					sfx.play("bump")
			elif e == "land":
				if mine:
					_shake(0.55)
				sfx.play("land", 0.7 * maxf(_near(k), 0.4 if mine else 0.0))
			elif e == "hop":
				if mine:
					sfx.play("hop", 0.6)
			elif e == "ring":
				# a glide ring (web SFX.ring and a small shake)
				if mine:
					_shake(0.15)
					sfx.play("ring", 0.9)
			elif e.begins_with("tier"):
				if mine:
					sfx.play("tier", 0.6, 0.8 + 0.2 * int(e.right(1)))
			elif e == "trick":
				if mine:
					sfx.play("trick", 0.7)
					var tn: String = TRICK_NAMES[clampi(k.trick_k, 0, 4)]
					_show_center(tn + (" x%d" % k.g_tr if k.g_tr > 1 else "") + "!", 0.6, "sm")
			elif e == "ready":
				if mine:
					sfx.play("ready", 0.8)
		if not _keep_ev:
			k.events.clear()
	for e in race.fx:
		var ed: Dictionary = e
		view.race_event(ed)
		var t: String = ed["t"]
		if t == "spin":
			var k: Kart = ed["k"]
			stats["spins"] = int(stats["spins"]) + 1
			sfx.play("hit", _near(k))
			if k == kart:
				stats["player_spins"] = int(stats["player_spins"]) + 1
				_shake(1.1)
				hud.hit_flash()
		elif t == "box":
			stats["boxes"] = int(stats["boxes"]) + 1
			sfx.play("pickup", 0.8 if ed["k"] == kart else _near(ed["k"]) * 0.3)
		elif t == "use":
			var it: String = ed["it"]
			if ed["k"] == kart and _counts() and state == "race":
				Ach.add("items")
			stats["used"][it] = int(stats["used"].get(it, 0)) + 1
			var k2: Kart = ed["k"]
			sfx.play("boost" if it in ["chili", "rush", "jalapeno", "shroom", "cannon", "magnet"] else ("shield" if it in ["ghost", "garlic2"] else "throw"), 0.9 if k2 == kart else _near(k2) * 0.5)
			if k2 == kart and it == "cannon":
				_shake(1.2)
			elif k2 == kart and it == "shroom":
				_shake(0.4)
			if k2 == kart:
				_shake(0.18)
		elif t == "shield":
			stats["used"]["garlic"] = int(stats["used"].get("garlic", 0)) + 1
			sfx.play("shield", 0.8 if ed["k"] == kart else _near(ed["k"]) * 0.4)
			if ed["k"] == kart:
				_edge(Color("#fff3c4"), true)
		elif t == "unshield" or t == "absorb":
			var k3: Kart = ed["k"]
			if k3 == kart and t == "absorb" and _counts():
				Ach.add("blocks")
			sfx.play("block", 0.9 if k3 == kart else _near(k3) * 0.5)
			if k3 == kart:
				_shake(0.35)
				_edge(Color("#fff3c4"), t == "absorb")
		elif t == "flour":
			var p := Vector3(float(ed["x"]), float(ed.get("h", T.ground(float(ed["x"]), float(ed["y"])))) + 5.0, float(ed["y"]))
			sfx.play("boom", clampf(1.0 - p.distance_to(cam.global_position) / 500.0, 0.0, 1.0))
			if Vector2(p.x - cam.global_position.x, p.z - cam.global_position.z).length() < 120.0:
				_shake(0.5)
		elif t == "clash":
			sfx.play("bump", 0.5)
		elif t == "hzbump":
			var k5: Kart = ed["k"]
			if k5 == kart:
				_shake(0.6)
			sfx.play("bump", _near(k5))
		elif t == "bump":
			if ed["a"] == kart or ed["b"] == kart:
				_shake(0.22)
				sfx.play("bump", 0.55)
		elif t == "slice":
			var k4: Kart = ed["k"]
			sfx.play("boom", maxf(0.3, _near(k4)))
			if k4 == kart:
				_shake(1.6)
		elif t == "wind":
			if ed["k"] == kart:
				sfx.play("warn")
		elif t == "oily":
			if ed["k"] == kart:
				_show_center("Slicked!", 0.9, "sm")
				_edge(Color("#c8b23a"), true)
				_shake(0.6)
			sfx.play("bump", maxf(_near(ed["k"]), 0.3) * 0.8)
		elif t == "ability":
			var ka: Kart = ed["k"]
			stats["abilities"][String(ed["id"])] = int(stats["abilities"].get(String(ed["id"]), 0)) + 1
			var A: Array = Race.ABIL.get(String(ed["id"]), ["", "", "#ffe066"])
			if ka == kart:
				sfx.play("ability", 0.9)
				_show_center(String(A[0]), 1.1, "sm")
				_shake(0.6)
				hud.abil_flash(Color(String(A[2])))
			elif _near(ka) > 0.0:
				sfx.play("ability", _near(ka) * 0.6)
		elif t == "ability_ready":
			if ed["k"] == kart:
				sfx.play("ready", 0.8)
		elif t == "melt":
			if ed["k"] == kart:
				sfx.play("shield", 0.9)
				sfx.play("block", 0.6)
				_shake(0.2)
		elif t == "flat":
			var kf: Kart = ed["k"]
			if kf == kart:
				_shake(0.55)
			elif ed.get("by") == kart:
				_shake(0.3)
			sfx.play("bump", maxf(_near(kf), 0.4))
		elif t == "hit_toast":
			# you got them (web hitToast): the item, an arrow, their portrait. Hosting, a friend who got someone is told
			# (web hitNote) so their own screen shows it
			var by = ed.get("by")
			if ed.get("k") is Kart and by is Kart and ed["k"] != by and state == "race":
				if by == kart:
					show_hit_toast(String(ed.get("type", "")), ed["k"])
				elif web.racing() and web.role == "host" and (by as Kart).web and (by as Kart).remote:
					web.send_toast(by, String(ed.get("type", "")), race.karts.find(ed["k"]))
				elif net_role == "host" and (by as Kart).peer != 0 and not (by as Kart).web:
					_net_toast.rpc_id((by as Kart).peer, String(ed.get("type", "")), race.karts.find(ed["k"]))
		elif t == "blast":
			var bsc := maxf(1.0, float(ed["r"]) / 130.0)
			var bp := Vector2(float(ed["x"]), float(ed["y"]))
			var cd2 := Vector2(cam.global_position.x, cam.global_position.z).distance_to(bp)
			sfx.play("boom", maxf(0.3, clampf(1.0 - cd2 / 420.0, 0.0, 1.0)))
			if cd2 < 160.0 * bsc:
				_shake(0.9 * minf(1.6, bsc))
		elif t == "dodge":
			if ed["k"] == kart:
				_show_center("Dodged!", 0.6, "sm")
		elif t == "elim":
			var ke: Kart = ed["k"]
			if bool(ed["loud"]):
				_show_center(("You\u2019re out" if ke == kart else ke.shown_name() + " is out") + " \u00b7 " + _ordinal(int(ed["place"])), 2.2, "sm")
				sfx.play("hit", 0.8, 0.7)
			if ke == kart:
				kart.ai["auto"] = true
		elif t == "lss_win":
			var kw: Kart = ed["k"]
			sfx.play("finish")
			if kw == kart:
				_show_center("Last Slice Standing!", 2.6, "md")
				if not auto_drive:
					Ach.race_done(1, was_last, String(sel["cls"]), kart.ri, map_id, {})
					_ach_toasts()
			else:
				_show_center(kw.shown_name() + " wins!", 2.4, "md")
			kart.ai["auto"] = true
		elif t == "frozen":
			if ed["k"] == kart:
				_edge(Color("#bfe6ff"))
				sfx.play("block", 0.7, 1.4)
		elif t == "sauced":
			if ed["k"] == kart:
				hud.sauce_on()
				sfx.play("hit", 0.6, 0.8)
		elif t == "heat":
			hud.heat_flash()
			sfx.play("boom", 0.6, 1.3)
			if kart != null and kart.shrink_t > 0.0:
				_shake(0.8)
		elif t == "robbed":
			if ed["k"] == kart:
				_edge(Color("#b26bff"))
				sfx.play("block", 0.7)
		elif t == "swap":
			if ed["k"] == kart or ed["by"] == kart:
				cam_snap = true
				sfx.play("tier", 0.8, 0.7)
			if ed["by"] == kart:
				_edge(Color("#b26bff"))
		elif t == "ricochet":
			var rp := Vector3(float(ed["x"]), T.ground(float(ed["x"]), float(ed["y"])), float(ed["y"]))
			sfx.play("bump", clampf(1.0 - rp.distance_to(cam.global_position) / 420.0, 0.0, 1.0) * 0.45)
		# ---- Balloon Battle (scripts/battle.gd): the web's banners and sounds from battleHit, bbPop and battleTick
		elif t == "bb_pop":
			var kp: Kart = ed["k"]
			var np := _near(kp)
			if np > 0.0:
				sfx.play("bump", np * 0.8)
		elif t == "bb_point":
			if ed["k"] == kart:
				sfx.play("ring")
				_show_center("+1", 0.5, "sm")
		elif t == "bb_out":
			# the last balloon of a set (web bbSetLost)
			if ed["k"] == kart:
				_show_center("All popped! Back with %d" % int(ed["next"]), 1.6, "sm")
		elif t == "bb_edge":
			if ed["k"] == kart:
				_show_center("Off the table!", 1.4, "sm")
		elif t == "bb_back":
			if ed["k"] == kart and bool(ed.get("last", false)):
				_show_center("Last balloon!", 1.5, "sm")
			if ed["k"] == _cam_kart():
				cam_snap = true
		elif t == "bb_elim":
			# out for good (web bbElim)
			var kx: Kart = ed["k"]
			if kx == kart or clampf(1.0 - Vector3(float(ed["x"]), float(ed["h"]), float(ed["y"])).distance_to(cam.global_position) / 420.0, 0.0, 1.0) > 0.0:
				sfx.play("hit", 0.8, 0.7)
			_show_center(("Out! \u00b7 " + _ordinal(int(ed["place"]))) if kx == kart else kx.shown_name() + " is out", 2.2 if kx == kart else 1.3, "sm")
		elif t == "bb_watch":
			_bb_watch()
		elif t == "bb_skip":
			_show_center("Finishing the round...", 1.4, "sm")
		elif t == "bb_end":
			# the round is over (web bbFinish)
			_show_center("Time!" if bool(ed["time"]) else ("Last one standing!" if ed["first"] == kart else (ed["first"] as Kart).shown_name() + " wins!"), 2.4, "md")
			sfx.play("finish")
			bb_fin = 0.7 if bool(ed["fast"]) else 2.4
		# ---- Sandbox (scripts/sandbox.gd): a coin taken (web sbTick)
		elif t == "sb_coin":
			fx.burst(float(ed["x"]), float(ed["h"]), float(ed["y"]), 5, [Color("#ffd65a"), Color("#fff4dc")], 34.0, 1.4)
			sfx.play("ring", 0.3, 1.7)
		elif t == "sb_act":
			_show_center(String(ed["text"]), 3.0, "sm")
			sfx.play("ready")
		elif t == "sb_egg":
			fx.burst(float(ed["x"]), float(ed["h"]) + 8.0, float(ed["y"]), 26, [Color("#ffd65a"), Color("#ffffff"), Color("#7bd14a")], 70.0, 2.4)
			_show_center(String(ed["text"]), 3.2, "sm")
			sfx.play("ready")
		elif t == "sb_rare":
			fx.burst(float(ed["x"]), float(ed["h"]), float(ed["y"]), 26, [Color("#ffd65a"), Color("#d8402a"), Color("#ffffff")], 70.0, 2.4)
			fx.ring(float(ed["x"]), float(ed["h"]), float(ed["y"]), Color("#ffd65a"), 26.0, 0.5, false)
			_show_center("Pepperoni coin! %d of %d" % [int(ed["n"]), int(ed["of"])], 1.6, "sm")
			sfx.play("ready")
	if not _keep_ev:
		race.fx.clear()


func _kpos(k: Kart) -> Vector3:
	return Vector3(k.x, k.wy, k.y)


## how loud something at a kart sounds from the camera: 1 next to it, 0 far away
func _near(k: Kart) -> float:
	return clampf(1.0 - _kpos(k).distance_to(cam.global_position) / 420.0, 0.0, 1.0)


# ---------------------------------------------------------------- cross-play with the browser version (scripts/webnet.gd)

func _map_by_mi(mi: int) -> String:
	for m in maps:
		if int(m.get("mi", -1)) == mi:
			return String(m["id"])
	return ""


func _web_name() -> String:
	if lb != null and lb.name_ != "":
		return lb.name_   # (the username is your name in rooms too, as on the web: netName uses lbName)
	if net_name != "":
		return net_name
	for q in roster.get("racers", []):
		if int((q as Dictionary).get("ri", -1)) == int(sel["ri"]):
			return String((q as Dictionary).get("name", "PC racer"))
	return "PC racer"


func _web_join() -> void:
	# (web v208: Balloon Battle and Sandbox are on line in a friends' room too)
	_net_close()
	web.join(web_code_text, _web_name())


func _web_changed(msg: String) -> void:
	if menu == null:
		return
	menu.net = web.role
	if msg != "":
		mp_err = msg
	# the room sheet shows the room as it is now: rebuild it while it is open
	if menu.visible and menu.modal_kind == "mp":
		menu.show_modal("mp")

## the host started loading a race: load the same track and grid, then wait for everyone (web netBeginLoad)
func _web_load(c: Dictionary) -> String:
	if String(c.get("cls", "")) == "reverse":
		return "This race runs the track in reverse, which this version can't do yet. Ask the host for 50cc, 100cc or 200cc."
	var mid := _map_by_mi(int(c.get("mi", -1)))
	if mid == "":
		return "This race is on a track that isn't in your maps folder."
	var pc := web.pc_cfg(c)
	pc["map"] = mid
	if String(c.get("mode", "")) == "lss":
		pc["mode"] = "lss"
	gp = _gp_from_wire(c.get("gp"))   # the host's cup, if this race is one of a Grand Prix
	if menu != null:
		menu.close_modal()
	_start_race(pc)
	if race == null or kart == null or map_id != mid:
		return "Could not start that race."
	cd = 3.2
	_show_center("Waiting for racers…", 30.0)
	return ""


## hosting: the race you start for the room (the browser friends load it at the same time)
## a Grand Prix on line: the cup as the host sends it with every race (web cfg.gp). A computer racer's points are kept under the racer,
## as off line; a player's under the player (np, by the room's number for them): two friends may drive the same racer.
func _gp_from_wire(g) -> Dictionary:
	if typeof(g) != TYPE_DICTIONARY:
		return {}
	var ci := int(g.get("cup", 0))
	var ts: Array = []
	for m in maps:
		if int(m.get("cup", -1)) == ci:
			ts.append(String(m["id"]))
	var pts: Array = [0, 0, 0, 0, 0, 0, 0, 0]
	var gv = g.get("pts", [])
	if typeof(gv) == TYPE_ARRAY:
		for i in mini(8, (gv as Array).size()):
			pts[i] = int(gv[i])
	var np := {}
	var gn = g.get("np", {})
	if typeof(gn) == TYPE_DICTIONARY:
		for k in gn:
			np[str(k)] = int(gn[k])
	if ts.is_empty():
		ts = [map_id]
	return {"cup": ci, "race": int(g.get("race", 0)), "pts": pts, "np": np, "tracks": ts, "net": true}


## the cup for the race's settings (webnet._build_cfg), or null when the room is not in a Grand Prix
func gp_wire():
	if gp.is_empty() or not bool(gp.get("net", false)):
		return null
	return {"cup": int(gp["cup"]), "race": int(gp["race"]), "pts": gp["pts"], "last": [0, 0, 0, 0, 0, 0, 0, 0], "np": gp.get("np", {})}


## this race's points by the standings as they are, and the cup with them added (web netGpNow). The cup itself is only moved on when
## the host starts the next race, so a friend who finishes late is counted.
func _gp_net_now() -> Dictionary:
	var st := race.standings()
	var pts: Array = (gp["pts"] as Array).duplicate()
	var np: Dictionary = (gp.get("np", {}) as Dictionary).duplicate()
	var rows: Array = []
	for i in st.size():
		var k: Kart = st[i]
		var pt: int = Race.PTS[i] if i < Race.PTS.size() else 0
		var tot := 0
		if k.peer > 0:
			var key := str(k.peer - 1)
			np[key] = int(np.get(key, 0)) + pt
			tot = int(np[key])
		else:
			pts[k.ri] = int(pts[k.ri]) + pt
			tot = int(pts[k.ri])
		rows.append([k, tot])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	return {"pts": pts, "np": np, "rows": rows}


func _web_host_load(pc: Dictionary) -> String:
	if not bool(gp.get("net", false)):
		gp = {}
	if menu != null:
		menu.close_modal()
		menu.visible = false
	pc["map"] = web.pend_map if web.pend_map != "" else map_id
	if String(web.cfg.get("mode", "")) == "lss":
		pc["mode"] = "lss"
	_start_race(pc)
	if race == null or kart == null:
		return "Could not start that race."
	cd = 3.2
	if not web.guests_open().is_empty():
		_show_center("Waiting for racers…", 30.0)
	return ""


func _web_host_room() -> void:
	_net_close()
	web.host(_web_name())


func _web_host_start() -> void:
	var e := web.host_start()
	if e != "":
		_web_changed(e)


func _web_go() -> void:
	_show_center("", 0.0)


func _web_race_on() -> void:
	if state != "countdown":
		return
	state = "race"
	race.state = "race"
	_show_center("Go!", 1.0)
	sfx.play("go")


func _web_menu() -> void:
	if state != "menu":
		_to_menu("")
	if menu != null:
		menu.show_modal("mp")
	_web_changed("")


func _web_lost(msg: String, was_race: bool) -> void:
	if was_race and state != "menu":
		_to_menu("")
		if menu != null:
			menu.show_modal("mp")
	_web_changed(msg)


## a browser friend's race, every 120 Hz step: your kart drives here and its controls go to the host
func _web_physics(dt: float) -> void:
	race.haz_guest_step(dt)
	if state == "countdown":
		kart._save_prev()
		if web.go:
			var before := ceili(cd)
			cd -= dt
			var after := ceili(cd)
			if after != before and after > 0:
				_show_center(str(after), 0.9)
				sfx.play("beep")
			if cd <= 0.0:
				_web_race_on()
		return
	if state == "results":
		return
	# a roller, a walker or the train touching your kart shows on your own screen at once (the host, who decides,
	# finds the same on the same control: the hazards run off the shared clock)
	if state == "race" and not kart.finished and race.haz_hits_kart(kart):
		web.world_hit = true
	var o := _input_state()
	web.step(dt, o)
	_drain_events()
	if state == "race" or state == "finished":
		_finish_check()
		_lap_check()
	if state == "race" and kart.finished:
		var all_done := true
		for k in race.karts:
			if k.peer != 0 and not k.finished:
				all_done = false
		if race.bb != null:
			all_done = race.bb.over   # (a battle on line: out of the round is not the end of it; the round ends when the host says so)
		if all_done or (race.bb == null and Time.get_ticks_msec() - web.snap_at > 4000):
			state = "finished"
			fin_t = bb_fin if race.bb != null else 3.5
	elif state == "finished":
		if not fin_on:
			fin_t -= dt
		if fin_t <= 0.0:
			race.finalize()
			state = "results"
			_show_results()


## the online racers' names, for the network log
func _net_names() -> Array:
	var out: Array = []
	if race != null:
		for k in race.karts:
			if k.peer != 0:
				out.append(k.shown_name() + (" (me)" if k == kart else ""))
	return out


func _show_results() -> void:
	if spec_on:
		_spec_exit(false)
	live_open = false
	NetLog.stop(_net_names())
	var st := race.standings()
	var me_place := st.find(kart) + 1
	var gp_done := false
	var gp_rows: Array = []
	if bool(gp.get("net", false)):
		# a Grand Prix on line: the cup with this race counted, by the table as it stands (added to the cup when the host goes on)
		gp_rows = _gp_net_now()["rows"]
		gp_done = int(gp["race"]) >= (gp["tracks"] as Array).size() - 1
	elif not gp.is_empty():
		# points for this race, then the cup table
		if not bool(gp.get("scored", false)):
			for i in st.size():
				var ri := st[i].ri
				gp["pts"][ri] = int(gp["pts"][ri]) + (Race.PTS[i] if i < Race.PTS.size() else 0)
			gp["scored"] = true
		for k in race.karts:
			gp_rows.append([k, int(gp["pts"][k.ri])])
		gp_rows.sort_custom(func(a, b): return a[1] > b[1])
		gp_done = int(gp["race"]) >= (gp["tracks"] as Array).size() - 1
	var v := _sheet(panel_results, 820.0 if not gp.is_empty() else 520.0, 10.0)
	var title := "%s place!" % _ordinal(me_place)
	if split_live and kart2 != null:
		title = "P1 %s · P2 %s" % [_ordinal(me_place), _ordinal(kart2.place if kart2.place > 0 else race.position_of(kart2))]
	if gp_done:
		var cp := 1
		for i in gp_rows.size():
			if gp_rows[i][0] == kart:
				cp = i + 1
		title = ("You win the %s!" % Menu.CUPS[int(gp["cup"])][0]) if cp == 1 else ("%s in the cup" % _ordinal(cp))
		if not auto_drive and not bool(gp.get("net", false)):
			Ach.cup_done(gp, cp, String(sel["cls"]))
			_ach_toasts()
	v.add_child(menu.label(title, menu.f_disp, 48.0, Color("#f7c948"), Color("#7d1d0e"), Vector2(0, 4)))
	var sub := "%s · %s" % [String(_map_info(map_id).get("name", map_id)), String({"small": "50cc", "medium": "100cc", "large": "200cc", "reverse": "Reverse"}.get(String(sel["cls"]), "100cc"))]
	if not gp.is_empty():
		sub += " · race %d of %d" % [int(gp["race"]) + 1, (gp["tracks"] as Array).size()]
	v.add_child(menu.label(sub, menu.f_semi, 15.0, Color("#c2a58c")))
	if not last_run.is_empty():
		var lr := last_run
		var pbt := ""
		if lr.has("cheat"):
			pbt = "Not counted for records: auto-drive or developer options were on"   # (pc79)
		elif bool(lr["pb"]):
			pbt = ("First time logged · " + _fmt(float(lr["t"]))) if float(lr["old"]) < 0.0 else ("New personal best! %s (−%.2fs)" % [_fmt(float(lr["t"])), float(lr["old"]) - float(lr["t"])])
		else:
			pbt = "Personal best %s · +%.2fs" % [_fmt(float(lr["old"])), float(lr["t"]) - float(lr["old"])]
		v.add_child(menu.label(pbt, menu.f_bold, 15.0, Color("#7fe07a") if bool(lr.get("pb", false)) else Color("#c2a58c")))
	if race_pay > 0:
		v.add_child(menu.label("+%d coins" % race_pay, menu.f_bold, 15.0, Color("#7fe07a")))   # (web patch 65)
	var cols := menu.hbox(14)
	v.add_child(cols)
	var c1 := menu.vbox(5)
	c1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(c1)
	c1.add_child(menu.section_label("Battle" if race.mode == "bb" else "Race"))
	for i in st.size():
		var k := st[i]
		var rtxt := ("~" if k.est else "") + _fmt(k.finish_time)
		if race.mode == "lss":
			rtxt = ("out at " + _mmss(k.finish_time)) if k.elim else ("last slice" if k.place == 1 else _fmt(k.finish_time))
		elif race.mode == "bb":
			rtxt = race.bb.res_row(k)   # the points, and "out" before them for the eliminated (web bbResRow)
		c1.add_child(_result_row(i + 1, k, rtxt, "+%d" % (Race.PTS[i] if i < Race.PTS.size() else 0) if not gp.is_empty() else ""))
	if not gp.is_empty():
		var c2 := menu.vbox(5)
		c2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(c2)
		c2.add_child(menu.section_label("Cup standings"))
		for i in gp_rows.size():
			c2.add_child(_result_row(i + 1, gp_rows[i][0], "%d pts" % int(gp_rows[i][1]), ""))
	var again_text := "Battle again" if race.mode == "bb" else "Race again"
	if not gp.is_empty():
		again_text = "New Grand Prix" if gp_done else "Next race  ›"
	if net_role == "client" or web.racing():
		again_text = "Waiting for the host…"
	var again := menu.button(again_text, "cta", 22.0, Vector4(16, 14, 16, 14))
	again.disabled = net_role == "client" or web.racing()
	again.pressed.connect(_results_primary)
	v.add_child(again)
	var row := menu.hbox(10)
	var tb := menu.button("Choose another track", "ghost", 15.0, Vector4(12, 12, 12, 12))
	tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tb.pressed.connect(func():
		_to_menu("")
		menu.open("track"))
	row.add_child(tb)
	var mb := menu.button("Change mode or driver" if race.mode == "bb" else "Change track or driver", "ghost", 15.0, Vector4(12, 12, 12, 12))
	if sb_back != "":
		mb.text = "Back to Sandbox"   # this race began at a start line in Sandbox (web: toMenuBtn = SB.back ? 'Back to Sandbox')
	mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mb.pressed.connect(_to_menu.bind(""))
	row.add_child(mb)
	v.add_child(row)
	# down from the big button goes to the first of the two under it
	again.focus_neighbor_bottom = again.get_path_to(tb)
	if not web.cfg.is_empty() and web.cfg.get("sbr") != null:
		again.visible = false   # (a room's Sandbox race: everyone goes back to Sandbox from here)
		mb.grab_focus.call_deferred()
	if race.mode == "bb" or sb_back != "":
		# a battle has one arena: nothing else to choose (web: trackBtn hidden)
		tb.visible = false
		again.focus_neighbor_bottom = again.get_path_to(mb)
	if net_role != "" or web.racing():
		var nb := menu.button("Network log", "ghost", 14.0, Vector4(12, 8, 12, 8))
		nb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		nb.pressed.connect(func():
			# the sheet lives in the menu layer, which is hidden during a race: show it (closing the sheet hides it again)
			menu.netlog_back = ""
			menu.visible = true
			menu.show_modal("netlog"))
		v.add_child(nb)
	panel_results.visible = true
	if not auto_drive and net_role != "client" and not web.racing():
		again.grab_focus.call_deferred()


## one line of a results table: place, the racer's colour, name, time or points
func _result_row(place: int, k: Kart, right: String, add: String) -> Control:
	var me := k == kart or (split_live and k == kart2)
	var st := menu.glass(10.0, Vector4(12, 5, 12, 5))
	if me:
		st = menu.box([Color(0.97, 0.79, 0.28, 0.2), Color(0.88, 0.27, 0.17, 0.14)], 135.0, 10.0, Color("#f7c948"), 1.0, Vector4(12, 5, 12, 5))
	var p := menu.panel(st)
	var h := menu.hbox(10)
	p.add_child(h)
	var pc := [Color("#ffd54a"), Color("#d8dde3"), Color("#e09a5a")]
	var pl := menu.label(str(place), menu.f_disp, 16.0, pc[place - 1] if place <= 3 else Color("#f7c948"))
	pl.custom_minimum_size.x = menu.z(26)
	h.add_child(pl)
	var sw := ColorRect.new()
	sw.color = hud._racer_col(k)
	sw.custom_minimum_size = Vector2(menu.z(12), menu.z(12))
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(sw)
	var nm := menu.label(k.shown_name() + ((("  (P1)" if k == kart else "  (P2)") if split_live and me else ("  (you)" if me else ""))), menu.f_bold, 15.0, Color("#fff4dc"))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(nm)
	if add != "":
		h.add_child(menu.label(add, menu.f_bold, 14.0, Color("#7fe07a")))
	h.add_child(menu.label(right, menu.f_semi, 14.0, Color("#c2a58c")))
	return p


## the results screen's main button: race again, the next Grand Prix race, or a new cup
func _results_primary() -> void:
	if net_role == "client" or web.racing():
		return
	if web.role == "host":
		panel_results.visible = false
		if bool(gp.get("net", false)):
			# a Grand Prix on line: the race just run is added to the cup now, and the next of its tracks is the one to load
			var now := _gp_net_now()
			if int(gp["race"]) >= (gp["tracks"] as Array).size() - 1:
				gp = {"cup": int(gp["cup"]), "race": 0, "pts": [0, 0, 0, 0, 0, 0, 0, 0], "np": {}, "tracks": gp["tracks"], "net": true}
			else:
				gp["pts"] = now["pts"]
				gp["np"] = now["np"]
				gp["race"] = int(gp["race"]) + 1
			web.pend_map = String(gp["tracks"][int(gp["race"])])
		var e := web.host_start()
		if e != "":
			_to_menu("")
			_web_changed(e)
		return
	if gp.is_empty():
		_restart()
		return
	var n := (gp["tracks"] as Array).size()
	if int(gp["race"]) >= n - 1:
		gp = {"cup": int(gp["cup"]), "race": 0, "pts": [0, 0, 0, 0, 0, 0, 0, 0], "tracks": gp["tracks"]}
	else:
		gp["race"] = int(gp["race"]) + 1
		gp["scored"] = false
	panel_results.visible = false
	await _race_on(String(gp["tracks"][int(gp["race"])]))


# ---------------------------------------------------------------- input

func _input_state() -> Dictionary:
	var steer := 0.0
	var brake := false
	var nb := false
	var mul := 1.0
	var look := false
	var stick_back := false
	# keyboard (the keys set in Settings > Controls; the web game's by default)
	var typing := _in_p2 or get_viewport().gui_get_focus_owner() is LineEdit   # (player 2 has no keyboard)
	if Keys.held("left") and not typing:
		steer -= 1.0
	if Keys.held("right") and not typing:
		steer += 1.0
	var kb_brake := Keys.held("brake") and not typing
	if kb_brake:
		brake = true
	if Keys.held("look") and not typing:
		look = true
	# controller, mapped as on the web: left stick (20% dead zone) or d-pad, RT gas, LT drift, A/LB and B/RB items, X look back
	var j: int = _my_pad()   # (pc120: with two players each has their own)
	if j >= 0:
		var ax := Input.get_joy_axis(j, JOY_AXIS_LEFT_X)
		var ay := Input.get_joy_axis(j, JOY_AXIS_LEFT_Y)
		var rt := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT)
		var lt := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
		var any := absf(ax) > 0.5 or absf(ay) > 0.5 or rt > 0.5 or lt > 0.5
		for bi in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
			if Input.is_joy_button_pressed(j, bi):
				any = true
		if any:
			pad_used_at = Time.get_ticks_msec()
		var act := Time.get_ticks_msec() - pad_used_at < 20000
		var dz := 0.2
		var sx := 0.0 if absf(ax) < dz else signf(ax) * (absf(ax) - dz) / (1.0 - dz)
		var dl := Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_LEFT)
		var dr := Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_RIGHT)
		if race != null and race.sb != null:
			# Sandbox: the D-pad's left and right are the speed slider; the stick steers (web patch32: PAD.steer=SBX?sx:...)
			steer += clampf(sx, -1.0, 1.0)
			if state == "race" and _sb_spd_shown():
				if dl and not sb_pdl:
					Sandbox.spd_step(-1)
				if dr and not sb_pdr:
					Sandbox.spd_step(1)
			sb_pdl = dl
			# D-pad up: the race or the activity on offer (or Join / Race with friends); down: Park (or No / Race alone). Read every
			# frame from the pad itself, as the web's sbTick does (the owner: "d pad up is not working to start races on sandbox in pc")
			var du := Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_UP)
			var dd := Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_DOWN)
			if state == "race" and not paused and not (menu != null and menu.visible):
				if du and not sb_pdu:
					_sb_dpad.call_deferred(true)
				elif dd and not sb_pdd:
					_sb_dpad.call_deferred(false)
			sb_pdu = du
			sb_pdd = dd
			sb_pdr = dr
		else:
			steer += clampf(sx + (1.0 if dr else 0.0) - (1.0 if dl else 0.0), -1.0, 1.0)
		var gas := rt > 0.5
		var drift := lt > 0.5
		if race != null and race.sb != null:
			# Sandbox: pressing the throttle again lets Park off (web sbStop)
			if race.sb.park and act and gas and not sb_pgas and state == "race":
				race.sb.park = false
			sb_pgas = act and gas
		if drift:
			brake = true
		if not kb_brake and gas and drift:
			nb = true      # drift trigger with the throttle held: drift only, never brake
		if act and not gas:
			mul = 0.0
		if Input.is_joy_button_pressed(j, JOY_BUTTON_X) or (Input.is_joy_button_pressed(j, JOY_BUTTON_BACK) and not (race != null and race.sb != null)):   # (in Sandbox Select opens the map)
			look = true
		if ay > 0.55 and act:
			stick_back = true   # stick pulled back: the next item goes behind (it never turns the camera round)
		# items: slot 1 (A or LB) and slot 2 (B or RB); hold to keep a holdable item behind, let go to fire it
		var groups := [[], [JOY_BUTTON_A, JOY_BUTTON_LEFT_SHOULDER], [JOY_BUTTON_B, JOY_BUTTON_RIGHT_SHOULDER]]
		for sl in [1, 2]:
			var down := false
			for bi2 in groups[sl]:
				if Input.is_joy_button_pressed(j, bi2):
					down = true
			if down == pad_held[sl]:
				continue
			pad_held[sl] = down
			var it: String = kart.item if sl == 1 else kart.item2
			var suf := "2" if sl == 2 else ""
			var holding_this: bool = not kart.held.is_empty() and int(kart.held["sl"]) == sl
			if down:
				if holding_this:
					item_queued = "fwd" + suf
					pad_hold[sl] = 0
				elif it != "" and it in Race.HOLDABLE and race.mode != "bb":   # (a battle throws on the press: web patch 56)
					item_queued = "hold" + suf
					pad_hold[sl] = 1
				else:
					item_queued = "fwd" + suf
					pad_hold[sl] = 0
			elif pad_hold[sl] == 1:
				pad_hold[sl] = 0
				if holding_this:
					item_queued = ("hold" if ay > 0.6 else "fwd") + suf
	# touch
	var l := false
	var r := false
	for k in ({} if _in_p2 else touches):
		var z: String = touches[k]
		if z == "pedal":
			brake = true
		elif z == "look":
			look = true
		elif z == "l":
			l = true
		elif z == "r":
			r = true
	if l:
		steer -= 1.0
	if r:
		steer += 1.0
	# X (or the look key) turns the camera round; the stick pulled back only aims the next item behind (web PAD.back)
	look_back = look or test_look
	aim_back = look_back or stick_back
	# "look": the special goes behind you too (race.gd reads it for use_ability: Pepperoni Storm, School of Fish). It was never
	# set here, so on the PC off line and when hosting every special went forward (the owner, 2026-11-16: "the pepperoni special
	# ability needs to be able to go backwards as well"); the same as an item: looking back, or the left stick pulled back
	var o := {"steer": clampf(steer, -1.0, 1.0), "brake": brake, "nb": nb, "mul": mul, "use": false, "back": false, "hold": false, "hold_sl": 1, "release": null, "look": aim_back,
		"flyup": _dev_fly_axis() if kart != null and kart.fly else 0.0}
	if race != null and race.sb != null:
		# Sandbox: parked, or both brake pedals held on a touch screen: no throttle, and no brake either (held, it would
		# reverse); sandbox.gd's tick takes the speed down to nothing (web playerInput: if(SBX&&sbStop()))
		var pedals := 0
		for k2 in touches:
			if touches[k2] == "pedal":
				pedals += 1
		race.sb.brake_both = pedals >= 2
		if race.sb.stopped():
			o["brake"] = false
			o["nb"] = false
			o["mul"] = 0.0
		elif float(o["mul"]) > 0.0:
			o["mul"] = float(o["mul"]) * Sandbox.spd()   # the speed slider: the share of its top speed the car may reach (web patch32)
	var it2 := item_queued
	item_queued = ""
	if auto_drive and (net_role == "client" or web.racing()) and kart != null:
		var tj := (kart.idx + 14) % T.N
		o["steer"] = clampf(Kart.ang_diff(atan2(T.py[tj] - kart.y, T.px[tj] - kart.x), kart.a) * 2.5, -1.0, 1.0)
		o["mul"] = 1.0
		if kart.item != "" and kart.roll <= 0.0 and net_tick % 240 == 0:
			it2 = "fwd"
	if it2 != "" and kart != null and web.racing():
		web.press(it2, aim_back)
	elif it2 != "" and kart != null:
		if net_role == "client":
			if net_ready:
				_net_item.rpc_id(1, it2)
		else:
			race.item_intent(kart, it2, o)
	if bool(o["use"]) and kart.item != "" and aim_back and not kart.item in Race.NOBACK:
		o["back"] = true
	if kart != null and kart.tun != null:
		o["steer"] = 0.0   # (in Sandbox's tunnels the kart goes straight: web v210 patch 48)
	# the TESTING cheat: the kart drives itself; your items are still yours
	if test_drive and kart != null and race != null and state == "race" and not kart.finished and race.mode != "bb" and race.mode != "sb":   # (it follows the road: there is none in a battle; Sandbox is driven by hand)
		race.td_drive(kart, o)
	return o


func _input(ev: InputEvent) -> void:
	if fin_on and fin_tt > 0.5 and ((ev is InputEventKey and ev.pressed) or (ev is InputEventJoypadButton and ev.pressed) or (ev is InputEventMouseButton and ev.pressed) or (ev is InputEventScreenTouch and ev.pressed)):
		_fin_end()   # (pc98: skip the cinematic finish)
		get_viewport().set_input_as_handled()
		return
	if not sb_cine.is_empty() and float(sb_cine["t"]) > 0.4 and ((ev is InputEventKey and ev.pressed) or (ev is InputEventJoypadButton and ev.pressed) or (ev is InputEventMouseButton and ev.pressed)):
		sb_cine["t"] = 99.0   # (skip the pull-in)
		get_viewport().set_input_as_handled()
		return
	if spec_on and _spec_input(ev):
		get_viewport().set_input_as_handled()
		return
	# the pause and results sheets: a controller or key press with nothing on them focused only puts the yellow
	# border on their first button (A then presses what's highlighted), as the menus do
	if (ev is InputEventJoypadButton or ev is InputEventKey or ev is InputEventJoypadMotion) and not (menu != null and menu.visible):
		var acc := ev.is_action_pressed("ui_accept")
		var nav := ev.is_action_pressed("ui_up") or ev.is_action_pressed("ui_down") or ev.is_action_pressed("ui_left") or ev.is_action_pressed("ui_right")
		var host: Control = panel_pause if panel_pause != null and panel_pause.visible else (panel_results if panel_results != null and panel_results.visible else null)
		var vdir := Menu.fresh_vdir(ev)
		if host != null and vdir != 0:
			Menu.nav_scroll.call_deferred(host, get_viewport().gui_get_focus_owner(), vdir)
		if host != null and (acc or nav):
			var fo := get_viewport().gui_get_focus_owner()
			if fo == null or not fo.is_visible_in_tree() or not host.is_ancestor_of(fo):
				var t := Menu._first_focusable(host)
				if t != null:
					t.grab_focus()
					get_viewport().set_input_as_handled()
					return
	if ev is InputEventScreenTouch:
		var t := ev as InputEventScreenTouch
		if t.device != InputEvent.DEVICE_ID_EMULATION and hud != null:
			hud.show_touch = true
			if t.pressed:
				pad_used_at = -1e9   # a finger on the screen: the controller's button badges go (web body.pad)
		if hud != null and not hud.show_touch:
			return     # a mouse click on a PC: no touch steering
		if t.pressed and _sb_spd_shown() and hud.sb_spd_rect().has_point(t.position):
			sb_spd_drag = t.index   # the speed slider: it is not steering
			_sb_spd_at(t.position)
			return
		if not t.pressed and sb_spd_drag == t.index:
			sb_spd_drag = -2
			return
		if t.pressed:
			touches[t.index] = _zone(t.position)
		else:
			touches.erase(t.index)
	elif ev is InputEventScreenDrag:
		var d := ev as InputEventScreenDrag
		if sb_spd_drag == d.index:
			if _sb_spd_shown():
				_sb_spd_at(d.position)
			return
		if hud != null and not hud.show_touch:
			return
		if touches.has(d.index) and touches[d.index] != "pedal":
			touches[d.index] = _zone(d.position)
	elif ev is InputEventMouseMotion and sb_spd_drag == -1:
		if _sb_spd_shown() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_sb_spd_at((ev as InputEventMouseMotion).position)
		else:
			sb_spd_drag = -2
	elif ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if not mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and sb_spd_drag == -1:
			sb_spd_drag = -2
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and _sb_spd_shown() and hud.sb_spd_rect().has_point(mb.position):
			sb_spd_drag = -1   # Sandbox's speed slider, dragged by the mouse
			_sb_spd_at(mb.position)
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and hud != null and hud_race.visible and state != "menu":
			if hud.td_take_r.has_area() and hud.td_take_r.has_point(mb.position):
				race.td_pick(true)
			elif hud.td_skip_r.has_area() and hud.td_skip_r.has_point(mb.position):
				race.td_pick(false)
			elif race != null and race.sb != null and not paused and state == "race" and hud.sb_park_rect().has_point(mb.position):
				_sb_park()     # Sandbox: the Park button on the screen
			elif race != null and race.sb != null and not paused and not hud.sb_act.is_empty() and hud.sb_act_rect().has_point(mb.position):
				_sb_act_take()
			elif race != null and race.sb != null and not paused and hud.sb_race != "" and hud.sb_race_rect().has_point(mb.position):
				_sb_race_here()
			elif hud.pause_rect().has_point(mb.position):
				_toggle_pause()
			elif hud.special_rect().has_point(mb.position):
				item_queued = "ability"
			elif hud.item_rect(1).has_point(mb.position):
				item_queued = "fwd"
			elif hud.item_rect(2).has_point(mb.position):
				item_queued = "fwd2"
	elif ev is InputEventKey:
		var kev := ev as InputEventKey
		var code := kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode
		if kev.pressed and not kev.echo and not Keys.wait.is_empty():
			# Settings > Controls is waiting for a new key
			Keys.capture(code)
			_save_settings()
			get_viewport().set_input_as_handled()
			if menu != null and menu.visible:
				menu.show_modal("set")
			return
		if kev.pressed and not kev.echo:
			if code == KEY_F3:
				lbl_info.visible = not lbl_info.visible
				# the graphics card's own time per frame (and the processor's), measured only while this shows
				RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), lbl_info.visible)
				return
			if code == KEY_F11:
				_toggle_fullscreen()
				return
			if get_viewport().gui_get_focus_owner() is LineEdit:
				return
			# the TESTING bar: Y takes the shortcut, N ignores it
			if test_drive and state == "race" and race != null and bool(hud.td.get("show", false)) and (code == KEY_Y or code == KEY_N):
				race.td_pick(code == KEY_Y)
				return
			var act := Keys.action_of(code)
			var racing := not (state == "menu" or state == "results" or paused)
			if race != null and race.sb != null and not (menu != null and menu.visible):
				# Sandbox's own keys. Enter takes the race on offer at the start line (whatever else Enter does: the web's
				# rule); K parks and M opens and closes the map, unless the player has given the key to something else in
				# Settings > Controls
				# a friends' room's start line question and invite (web patch 52): 1 / 2 / Esc, J / N
				if not sbi_ask.is_empty() and (code == KEY_1 or code == KEY_KP_1 or code == KEY_2 or code == KEY_KP_2 or code == KEY_ESCAPE):
					_sbi_pick("f" if (code == KEY_1 or code == KEY_KP_1) else ("a" if (code == KEY_2 or code == KEY_KP_2) else "c"))
					return
				if not sbi_inv.is_empty() and sbi_inv.get("ans") == null and (code == KEY_J or code == KEY_N):
					_sbi_answer(code == KEY_J)
					return
				if (code == KEY_ENTER or code == KEY_KP_ENTER) and racing and state == "race" and race.sb.race_near:
					_sb_race_here()
					return
				if (code == KEY_ENTER or code == KEY_KP_ENTER) and racing and state == "race" and sb_act_ui == null and race.sb.acts != null and not race.sb.acts.near.is_empty():
					_sb_act_take()
					return
				# [ and ] step the speed slider, unless the player has bound them to something (web sbSpdUi's keydown)
				if act == "" and (code == KEY_BRACKETLEFT or code == KEY_BRACKETRIGHT) and state == "race" and _sb_spd_shown():
					Sandbox.spd_step(-1 if code == KEY_BRACKETLEFT else 1)
					return
				if act == "" and code == KEY_K and racing and state == "race":
					_sb_park()
					return
				if act == "" and code == KEY_M and (sb_map_ui != null or (racing and state == "race")):
					_sb_map(sb_map_ui == null)
					return
				# Back to the track (web v212 patch 51: a key of its own, T by default): pauses and asks, as the pause menu's button does
				# the headlights by hand (web patch 54: L by default)
				if act == "fly" and racing:
					_dev_fly_toggle()   # (web patch 68)
					return
				if act == "lights" and racing:
					var now: bool = bool(hl_mode) if hl_mode != null else float(preload("res://scripts/sandbox_clock.gd").f(float(race.sb.save.get("t", 0.4)))["L"]) > 0.65
					hl_mode = not now
					_toast("Headlights on" if hl_mode else "Headlights off")
					return
				if act == "sbback" and racing and state == "race" and sb_go.is_empty():
					_toggle_pause()
					_sb_back_ask()
					return
			match act:
				"item1":
					if racing:
						item_queued = "fwd"
				"item2":
					if racing:
						item_queued = "fwd2"
				"hold":
					if racing:
						item_queued = "hold"
				"ability":
					if state == "race":
						item_queued = "ability"
				"pause":
					if not (menu != null and menu.visible):
						_toggle_pause()
				"restart":
					_rst_key()   # (web patch 69)
				"":
					if code == KEY_ESCAPE and not (menu != null and menu.visible):
						_toggle_pause()
	elif ev is InputEventJoypadButton:
		var jb := ev as InputEventJoypadButton
		if jb.pressed and split_live and kart2 != null and jb.device == p2_pad:
			# split screen: player 2's controller (its stick, triggers and item buttons are read in _input_state)
			p2["pad_used_at"] = Time.get_ticks_msec()
			if jb.button_index == JOY_BUTTON_Y and state == "race" and not paused:
				p2["item_queued"] = "ability"
			if jb.button_index == JOY_BUTTON_START:
				if state == "results":
					_results_primary()
				elif not (menu != null and menu.visible):
					_toggle_pause()
			return
		if jb.pressed:
			pad_used_at = Time.get_ticks_msec()
			if race != null and race.sb != null and state == "race" and not (menu != null and menu.visible):
				# Sandbox on a controller: Select opens and closes the map (Y is the special ability, as in a race: web v201),
				# D-pad down is Park, D-pad up takes the race or the activity on offer
				if jb.button_index == JOY_BUTTON_BACK:
					_sb_map(sb_map_ui == null)
					return
				# D-pad up and down: here on the press, and read every frame in _read_input as well (as the web does), in case the press
				# was taken by something else first; sb_pdu / sb_pdd keep the two from both acting on the same press
				if (jb.button_index == JOY_BUTTON_DPAD_UP and not sb_pdu) or (jb.button_index == JOY_BUTTON_DPAD_DOWN and not sb_pdd):
					var up_ := jb.button_index == JOY_BUTTON_DPAD_UP
					if up_:
						sb_pdu = true
					else:
						sb_pdd = true
					if not paused:
						_sb_dpad(up_)
					return
			if jb.button_index == JOY_BUTTON_Y and state == "race" and not paused:
				item_queued = "ability"
			if jb.button_index == JOY_BUTTON_START:
				if state == "results":
					_results_primary()
				elif not (menu != null and menu.visible):
					_toggle_pause()


func _zone(p: Vector2) -> String:
	if hud.pedal_rect(0).has_point(p) or hud.pedal_rect(1).has_point(p):
		return "pedal"
	if state == "race" and hud.rear_rect().has_point(p):
		return "look"   # (held: the camera looks back, as the web's Rear button)
	if hud.special_rect().has_point(p) or hud.item_rect(1).has_point(p) or hud.item_rect(2).has_point(p) or hud.pause_rect().has_point(p):
		return "btn"    # a button (its tap is the mouse click): not steering as well
	return "l" if p.x < get_viewport().get_visible_rect().size.x * 0.5 else "r"


# ---------------------------------------------------------------- drawing

func _process(dt: float) -> void:
	_auto_fps(dt)
	Droid.watch(dt, (state == "race" or state == "countdown") and not paused, "%s %s at %.1f s" % [map_id, state, race.race_time if race != null else 0.0] if race != null else "")
	if web != null:
		web.poll()
	_dev_frame()
	_sbi_tick()
	if fps_lbl != null:
		fps_lbl.visible = fps_counter
		_fps_t -= dt
		if fps_counter and _fps_t <= 0.0:
			_fps_t = 0.25
			fps_lbl.text = "%d fps" % Engine.get_frames_per_second()
			# on a phone: inside the screen's safe area (past the notch and the rounded corner), not the PC's corner
			var ins := Menu.safe_insets(get_viewport().get_visible_rect().size)
			fps_lbl.position = Vector2(10.0 + ins.x, 5.0 + ins.y + (6.0 if ins.x > 0.0 else 0.0))
	_menu_perf()
	if music != null and not auto_drive:
		music.want(map_id, "loading" if (loading != null and loading.visible) else state, paused, dt)
	if not (menu != null and menu.visible):
		if panel_results != null and panel_results.visible:
			Menu.stick_scroll(panel_results, dt)
		elif panel_pause != null and panel_pause.visible:
			Menu.stick_scroll(panel_pause, dt)
	if T == null or race == null:
		return
	_bb_fast()
	if hud != null:
		hud.sb_spd = Sandbox.spd() if _sb_spd_shown() else -1.0   # Sandbox's speed slider on the screen, or not
	_sb_peers_frame()   # (Sandbox on line: friends drawn where they are)
	if not sb_go.is_empty() or not sb_trash.is_empty():
		_sb_go_tick(dt)   # Sandbox: a journey in hand, a stage a frame
	if not paused:
		time += dt
	if NetLog.on:
		NetLog.frame(state)
		NetLog.tick(multiplayer.multiplayer_peer, net_peers, web if web.racing() else null)
	var al := 1.0 if (paused or state == "menu") else Engine.get_physics_interpolation_fraction()
	if net_role == "client":
		al = clampf((Time.get_ticks_msec() / 1000.0 - net_snap_at) / net_snap_dt, 0.0, 1.0)
	# a browser friend's race: the others between the host's last two pictures, your own kart between its own steps
	view.own_k = null
	if web.racing() and not paused:
		view.own_k = kart
		view.own_al = al
		al = web.alpha()
	view.draw(al, dt, state == "race", paused)
	if kart.elim and race.mode == "lss" and state == "race":
		var st0 := race.standings()
		for q in st0:
			if not q.finished:
				spec_k = q
				break
	var ck: Kart = _cam_kart()
	var v: Dictionary = view.views[ck]
	if fin_on and not paused:
		fin_tt += dt
		if fin_tt >= 7.2:
			_fin_end()
	_camera(dt, float(v["rx"]), float(v["ry"]), float(v["rz"]), float(v["rma"]))
	if fin_on and kart != null and view.views.has(kart):
		var fv: Dictionary = view.views[kart]
		_fin_cam(dt, kart, float(fv["rx"]), float(fv["ry"]), float(fv["rz"]), float(fv["rma"]))
	_sb_cine_tick(dt)
	if ghost != null:
		if state == "race" and not paused:
			ghost.record(race.race_time, (view.views[kart]["tilt"] as Node3D).global_transform, kart.finished)
		ghost.tick(race.race_time if state == "race" else 0.0, state == "race" or state == "countdown", cam.global_position)
	# shadows follow your kart (the web re-centres its shadow camera 80 ahead of it)
	# far clutter cells, five times a second
	cull_t -= dt
	if cull_t <= 0.0 and sb_go.is_empty():   # (not during a Sandbox journey: the place coming in is not yet where its list says)
		cull_t = 0.2
		var cp := Vector2(cam.global_position.x, cam.global_position.z)
		for c in cull_list:
			var rect: Rect2 = c["rect"]
			var q := Vector2(clampf(cp.x, rect.position.x, rect.end.x), clampf(cp.y, rect.position.y, rect.end.y))
			var dd := cp.distance_to(q)
			var was: bool = c["vis"]
			var cdist: float = CULL_DIST * [0.6, 1.0, 1.5][clampi(scenery, 0, 2)]
			var vis: bool = dd < (cdist * 1.08 if was else cdist)
			if vis != was:
				c["vis"] = vis
				(c["node"] as Node3D).visible = vis
	# the sea drifts and breathes (web buildWater animator)
	for wm in water_mats:
		var w: StandardMaterial3D = wm
		w.uv1_offset += Vector3(dt * 0.004, dt * 0.003, 0.0) * (0.0 if paused else 1.0)
	_post_tick(dt)
	_hud(dt)
	if split_live and kart2 != null and view.views.has(kart2):
		_p2_pass(dt)


## the web game's close chase camera: it eases round behind the kart, hangs on a sprung mount, leans
## into turns and with the ground, shakes with speed and hits, and rides round the loop-the-loop
func _camera(dt: float, rx: float, ry: float, rz: float, rma: float) -> void:
	var k: Kart = _cam_kart()
	var v: Dictionary = view.views[k]
	if state == "menu":
		var oa := time * 0.18 + k.a + 2.4
		cam.position = Vector3(rx + cos(oa) * 62.0, rz + 17.0 + sin(time * 0.3) * 3.0, ry + sin(oa) * 62.0)
		cam.look_at(Vector3(rx, rz + 6.0, ry), Vector3.UP)
		cam.fov = 55.0
		cam_snap = true
		cam_a = k.ma
		_fp_camera(k, 0.0, 0.0)     # (puts a hidden driver back)
		return
	cam_a = lerp_angle(cam_a, rma, 1.0 - exp(-5.5 * dt))
	var ex := maxf(0.0, float(v["top"]) - 7.2) * T.KS
	var cS := cam_d / 100.0
	var dist := ((44.0 if cam_far else 30.0) + ((4.0 if cam_far else 5.0) if k.boost > 0.0 else 0.0) + ex * 1.1) * cS
	var h := ((17.4 if cam_far else 12.6) + ex * 0.8) * (0.4 + 0.6 * cS)
	var lb := look_back and state == "race" and k.loop.is_empty()
	if lb != cam_lb:
		cam_lb = lb
		cam_snap = true
	var fx_ := cos(cam_a) * (-1.0 if lb else 1.0)
	var fy := sin(cam_a) * (-1.0 if lb else 1.0)
	# the road under the kart: the ground plus the raised deck it is on (web rg = groundAt + kEy). Without the deck
	# the camera sat well below the kart on every raised road
	var rg := T.ground(rx, ry) + (T.k_ey(k.idx, rx, ry) if T.multi else 0.0)
	if T.battle:
		rg = race.bb.ground(rx, ry)   # the arena's own ground: the boxes, a ramp, the kitchen floor past the edge (web rg = battleG)
	var sbf: bool = k.sbf and race.sb != null   # Sandbox, free driving (web SBF; BATTLE is on with it)
	if sbf:
		rg = race.sb.ground(rx, ry, rz)   # Sandbox's own ground under the kart, at the kart's level (web rg = battleG(x,y,z) -> sbG)
	var in_tun: bool = sb_tun != null and sb_warp != null and sb_warp.on   # Sandbox: the camera is in the tunnel between two places
	if k.tun != null:
		rg = k.tun.y   # (the tunnel's level floor)
	if not T.glide.is_empty():
		var gyy := T.glide_y(rx, ry)
		if rg < gyy - 20.0:
			rg = minf(rz, gyy)
	var cy := rz - 8.0 if k.fly else (rz - 4.0 if k.glide else rg + (rz - rg) * 0.45)   # (pc83: flying, at the kart's height)
	if (T.battle or sbf or k.tun != null) and not k.glide and not k.fly:
		# free driving: a kart can drop a long way, off the boxes or off the table. The race's rule aims between the kart
		# and the ground under it, which then is far below: the kart left the picture. Here the camera keeps to the kart's
		# own height, a little under it, all the way down (web: cy = rz - min(8, (rz - rg) * .55))
		cy = rz - minf(8.0, (rz - rg) * 0.55)
	# a toy track: the camera rises over the road behind on a descent and looks down the slope ahead (web cSA)
	var c_sa := 0.0
	# (Sandbox: this look up or down the track's slope is for a kart driving ALONG the track; one that is off it, or
	#  crossing it, reads the height of a lap point that has nothing to do with where it is: web !(SBX&&(camT.sbOff||...)))
	var sb_along := cos(k.ma) * T.tx[k.idx] + sin(k.ma) * T.ty[k.idx] if race.sb != null else 1.0
	if T.toy and T.multi and k.loop.is_empty() and not k.glide and not (k.z > 3.0) and not (race.sb != null and (k.sb_off or absf(sb_along) < 0.5)):
		var sp := T.L / float(T.N)
		var e0 := T.ey[k.idx]
		var eb := T.ey[((k.idx - int(round(dist / sp))) % T.N + T.N) % T.N]
		var ea2 := T.ey[(k.idx + int(round(40.0 / sp))) % T.N]
		var f5 := minf(1.0, dt * 5.0)
		if race.sb != null and sb_along < 0.0:
			# (Sandbox: driving the track the other way round, "ahead" is behind)
			var sw := eb
			eb = ea2
			ea2 = sw
		cam_sb += (maxf(0.0, (ea2 if lb else eb) - e0) - cam_sb) * f5
		cam_sa += (((eb if lb else ea2) - e0) - cam_sa) * f5
		h += cam_sb * 1.15 + maxf(0.0, -cam_sa) * 0.6
		c_sa = cam_sa * 0.75
	var tv2 := Vector3(rx - fx_ * dist, cy + h, ry - fy * dist)
	var tv := Vector3(rx + fx_ * 32.0, cy + 6.2 + ex * 0.5 + c_sa, ry + fy * 32.0)
	var in_loop := not k.loop.is_empty() and k.loop.has("p")
	var up_t := Vector3.UP
	if in_loop:
		var P: Dictionary = k.loop["p"]
		var th := k.loop_th
		var F := Vector3(float(P["tx"]) * cos(th), sin(th), float(P["ty"]) * cos(th)).normalized()
		var U := Vector3(-float(P["tx"]) * sin(th), cos(th), -float(P["ty"]) * sin(th))
		var lrv := k.loop.has("rev")   # Sandbox: the loop ridden the other way round: the camera faces the way the kart goes
		if lrv:
			F = -F
		var kp := Vector3(rx, rz, ry)
		tv2 = kp - F * 30.0 + U * 13.0
		tv = kp + F * 16.0 + U * 3.0
		cam_base = cam_base.lerp(tv2, 1.0 - exp(-16.0 * dt))
		cam_look = cam_look.lerp(tv, 1.0 - exp(-18.0 * dt))
		cam_up = cam_up.lerp(U, 1.0 - exp(-12.0 * dt)).normalized()
		cam_a = float(P["ang"]) + (PI if lrv else 0.0)
	else:
		cam_up = cam_up.lerp(Vector3.UP, 1.0 - exp(-8.0 * dt)).normalized()
		if cam_snap:
			cam_base = tv2
			cam_look = tv
			cam_snap = false
		else:
			cam_base = cam_base.lerp(tv2, 1.0 - exp(-12.0 * dt))
			cam_look = cam_look.lerp(tv, 1.0 - exp(-16.0 * dt))
		# hills and banks beside the road: pull the camera in along its line of sight instead of sinking into the ground
		# (not in the tunnel between two Sandbox places: the ground "there" is the last place's or the next one's, and has
		#  nothing to do with the tunnel)
		var t := 1.0
		while t > 0.3 and not in_tun:
			var x := cam_look.x + (cam_base.x - cam_look.x) * t
			var z := cam_look.z + (cam_base.z - cam_look.z) * t
			var y := cam_look.y + (cam_base.y - cam_look.y) * t
			if y >= T.ground(x, z) + 2.5:
				break
			t -= 0.1
		cam_occ = t if t < cam_occ else cam_occ + (t - cam_occ) * minf(1.0, dt * 3.0)
		if cam_occ < 0.999:
			cam_base = cam_look + (cam_base - cam_look) * cam_occ
		var fl := T.ground(cam_base.x, cam_base.z) + 2.5
		if cam_base.y < fl and not in_tun:
			cam_base.y = fl
	var spn := minf(1.4, absf(k.speed) / k.base_max)
	var lat := absf(T.lateral(k.idx, k.x, k.y))
	var sf := 2 if lat < T.RW else (1 if lat < T.CURB else 0)
	if sbf or k.tun != null:
		sf = 2   # (free driving: there is no road to be off, so no off-road rumble)
	var amp := 0.03 + 0.09 * spn + (0.32 if sf == 0 and spn > 0.25 else (0.12 if sf == 1 and spn > 0.25 else 0.0)) + (0.24 if k.boost > 0.0 else 0.0) + shake_imp
	shake_imp *= exp(-6.0 * dt)
	if not shake_on:
		amp = 0.0
	var bo := k.boost > 0.0
	if bo and not cam_bo and state == "race":
		_shake(0.75)
	cam_bo = bo
	if state == "countdown":
		amp = 0.02
	var n1 := sin(time * 29.0) * 0.5 + sin(time * 47.3 + 1.3) * 0.3 + sin(time * 11.7 + 0.7) * 0.2
	var n2 := sin(time * 33.1 + 2.0) * 0.5 + sin(time * 53.0 + 0.4) * 0.3 + sin(time * 9.3 + 1.1) * 0.2
	var n3 := sin(time * 26.7 + 4.0) * 0.5 + sin(time * 41.0 + 2.2) * 0.5
	var G := 0.0 if (state == "countdown" or in_loop or dt <= 0.0) else 1.0
	var ff := func(kk: float) -> float: return 1.0 - exp(-kk * dt)
	var acc := (k.speed - cam_pspd) / dt if dt > 0.0 else 0.0
	cam_pspd = k.speed
	cam_gp += ((float(v["tp"]) * 0.4 - clampf(acc * 0.00016, -0.035, 0.035)) * G - cam_gp) * ff.call(6.0)
	cam_gr += ((float(v["tr"]) * 0.5 - k.steer * 0.04 - (k.steer * 0.035 * k.d_amt if k.drift != 0 else 0.0)) * G - cam_gr) * ff.call(5.0)
	cam_sx += (k.steer * 2.4 * spn * G - cam_sx) * ff.call(3.0)
	var vz := (rz - cam_pvz) / dt if dt > 0.0 else 0.0
	cam_pvz = rz
	var f := (-cam_oy * 55.0 - cam_vy * 9.0) + clampf(-vz * 0.9, -40.0, 40.0) * G * (0.25 if k.air else 1.0)
	cam_vy += f * dt
	cam_oy = clampf(cam_oy + cam_vy * dt, -2.6, 2.6)
	var sx_ := sin(cam_a)
	var sz_ := -cos(cam_a)
	cam.position = Vector3(cam_base.x + n1 * amp * 0.3 - sx_ * cam_sx, cam_base.y + n2 * amp * 0.35 + cam_oy, cam_base.z + n3 * amp * 0.3 - sz_ * cam_sx)
	var look := Vector3(cam_look.x, cam_look.y + cam_oy * 0.45, cam_look.z)
	if cam.position.distance_to(look) > 0.1:
		cam.look_at(look, cam_up)
	cam.rotate_object_local(Vector3(1, 0, 0), -cam_gp)
	cam.rotate_object_local(Vector3(0, 0, 1), cam_gr + n3 * amp * 0.006)
	if T.battle:
		_bb_cam(rx, ry, rz)
	if sbf and not in_tun:
		_sb_cam(k, rx, ry, rz)
	var vs := get_viewport().get_visible_rect().size
	var aspect := vs.x / maxf(1.0, vs.y)
	var hf := deg_to_rad((96.0 if cam_far else 100.0) if k.boost > 0.0 else (90.0 if cam_far else 92.0))
	var vf := clampf(rad_to_deg(2.0 * atan(tan(hf / 2.0) / aspect)), 52.0, 100.0)
	var fp := 0.0
	if fin_punch > 0.0:
		fin_punch += dt
		fp = sin(minf(1.0, fin_punch / 0.8) * PI) * (fin_punch / 0.12 if fin_punch < 0.12 else 1.0) * 14.0
		if fin_punch > 0.8:
			fin_punch = 0.0
	vf += fp
	if absf(cam.fov - vf) > 0.05:
		cam.fov += (vf - cam.fov) * minf(1.0, (18.0 if fp > 0.0 else 5.0) * dt)
	# the sun's shadow box follows the kart (centred 80 ahead of it)
	var sc := Vector3(rx + cos(cam_a) * 80.0, rg, ry + sin(cam_a) * 80.0)
	sun.global_position = sc
	# watching the race: the track cameras or the blimp take over
	if spec_on and spec_mode > 0:
		_spec_camera(dt, rx, ry, rz, rma)
	_fp_camera(k, n1 * amp, n2 * amp)


## Balloon Battle's chase camera must not sit inside the boxes, the bins or a wall (web bbCam): walk from the kart out to
## where the camera wants to be and stop short of the first thing of the arena that is higher than the camera there. It
## closes in at once and eases back out. (The race's own pull-in above reads the bare table, as on the web.)
## The kart here is where it is drawn (between physics steps); the web uses the step's own position: the same to the eye.
var bb_cam_f := 1.0
var bb_fin := 2.4          # how long after the round's last banner the results come
var bb_dt := 1.0 / 120.0   # one physics step (for playing a round out fast)


## the player is out and the 1.6 s on the spot are over: watch the others (web bbWatch: the engine's spectating, with
## its Results button reading "Skip to results")
func _bb_watch() -> void:
	if state == "race" and race.bb != null and not race.bb.over and not spec_on:
		_spec_enter()


## "Skip to results" was pressed: the rest of the round is PLAYED OUT at once, up to 11 ms of game steps each frame with
## no sound, so the final order is a real one; then the results come by themselves (web bbFast, called every frame)
func _bb_fast() -> void:
	if race == null or race.bb == null or not race.bb.skip or race.bb.over or state != "race" or paused:
		return
	var t0 := Time.get_ticks_usec()
	var n := 0
	sfx.silent = true
	while not race.bb.over and state == "race" and n < 6000 and Time.get_ticks_usec() - t0 < 11000:
		_sim_tick(bb_dt)
		n += 1
	sfx.silent = false


func _bb_cam(rx: float, ry: float, rz: float) -> void:
	var ty := rz + 7.0
	var c := cam.position
	var ok := 1.0
	for i in range(1, 17):
		var f := i / 16.0
		var g := minf(1.05, f + 0.05)
		if race.bb.ground(rx + (c.x - rx) * g, ry + (c.z - ry) * g) > ty + (c.y - ty) * g - 2.0:
			ok = (i - 1) / 16.0
			break
	bb_cam_f = ok if ok < bb_cam_f else minf(ok, bb_cam_f + 0.02)
	var f2 := maxf(0.16, bb_cam_f)
	if f2 >= 0.999:
		return
	cam.position = Vector3(rx + (c.x - rx) * f2, ty + (c.y - ty) * f2 + (1.0 - f2) * 9.0, ry + (c.z - ry) * f2)
	var look := Vector3(cam_look.x, cam_look.y + cam_oy * 0.45, cam_look.z)
	if cam.position.distance_to(look) > 0.1:
		cam.look_at(look, cam_up)


## web incomingTick: the nearest item closing on you, shown at the bottom with an arrow toward it and a beep that
## quickens as it comes
const PROJ_ITEM := {"pep": "pepperoni", "dough": "dough", "lob": "oil", "flour": "flour", "wheel": "wheel", "meat2": "meatball", "torp": "torpedo", "bomb": "bomb", "twist": "twister"}
const PROJ_COL := {"pep": "#ff5a2a", "dough": "#ffe2a0", "lob": "#e8b23a", "flour": "#ffffff", "wheel": "#ff3b1a", "meat2": "#b8743e", "torp": "#8fd8ff", "bomb": "#ff3030", "twist": "#c99aff"}
const PROJ_TONE := {"pep": 880.0, "dough": 520.0, "lob": 420.0, "flour": 1250.0, "wheel": 300.0, "meat2": 220.0, "torp": 1500.0, "bomb": 660.0, "twist": 980.0}
var inc_beep := 0.0


func _incoming(dt: float) -> void:
	var k := kart
	hud.inc_on = false
	if k == null or race == null or state != "race" or paused:
		inc_beep = 0.0
		return
	var best: Dictionary = {}
	var bd := 1e9
	var ca := cos(k.ma)
	var sa := sin(k.ma)
	for p in race.projectiles:
		var pd: Dictionary = p
		var ty := String(pd.get("type", ""))
		if pd.get("dead", false) or not PROJ_ITEM.has(ty) or (pd.get("owner") == k and float(pd.get("safe", 0.0)) > 0.0):
			continue
		var dx := k.x - float(pd["x"])
		var dy := k.y - float(pd["y"])
		var d := sqrt(dx * dx + dy * dy)
		if d > 260.0 or d < 4.0:
			continue
		var vx := float(pd.get("vx", 0.0)) - ca * k.speed
		var vy := float(pd.get("vy", 0.0)) - sa * k.speed
		var closing := (vx * dx + vy * dy) / d
		if pd.get("target") != k and closing < 25.0 and not (ty == "bomb" and d < 60.0):
			continue
		if d < bd:
			bd = d
			best = pd
	if best.is_empty():
		inc_beep = 0.0
		return
	var ty2 := String(best["type"])
	var near := clampf(1.0 - bd / 260.0, 0.0, 1.0)
	hud.inc_on = true
	hud.inc_icon = icons.get(PROJ_ITEM[ty2])
	hud.inc_col = Color(String(PROJ_COL.get(ty2, "#ffe066")))
	hud.inc_near = near
	# on screen: ahead is up, behind is down, your right is right
	var rel := atan2(float(best["y"]) - k.y, float(best["x"]) - k.x) - k.ma
	hud.inc_ang = atan2(-cos(rel), sin(rel))
	inc_beep -= dt
	if inc_beep <= 0.0:
		sfx.play("beep", 0.25 + 0.45 * near, float(PROJ_TONE.get(ty2, 800.0)) / 440.0 * (1.0 + near * 0.35))
		inc_beep = 0.55 - 0.42 * near


func _hud(dt: float) -> void:
	if not _in_p2:
		_spec_tick(dt)
	var k := kart
	hud.fps_on = fps_counter
	_incoming(dt)
	if lbl_info.visible and not _in_p2:
		var vr := get_viewport().get_viewport_rid()
		var vp := get_viewport()
		lbl_info.text = Menu.build_info() + "\n%d fps · %s · graphics card %.1f ms · processor %.1f ms\nview %dk tris %d draws · shadows %dk tris %d draws\n%s" % [Engine.get_frames_per_second(), RenderingServer.get_current_rendering_driver_name(),
			RenderingServer.viewport_get_measured_render_time_gpu(vr), RenderingServer.viewport_get_measured_render_time_cpu(vr) + RenderingServer.get_frame_setup_time_cpu(),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) / 1000, vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) / 1000, vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME), _win_info()]
	if _in_p2 and sfx2 != null:
		sfx2.silent = sfx.silent
		sfx2.drive(absf(k.speed) / k.base_max, true, k.boost > 0.0, k.drift != 0 and not k.air, k.tier, state != "countdown" and state != "results" and state != "menu" and not paused)
	elif not _in_p2:
		sfx.drive(absf(k.speed) / k.base_max, true, k.boost > 0.0, k.drift != 0 and not k.air, k.tier, state != "countdown" and state != "results" and state != "menu" and not paused)
	if k.roll > 0.0 and not paused and not _in_p2:
		roll_tick -= dt
		if roll_tick <= 0.0:
			roll_tick = 0.09
			sfx.play("roll", 0.5)
	# wrong way: moving against the track for most of a second
	var back := state == "race" and not k.finished and k.spin <= 0.0 and k.speed > 15.0 and (cos(k.ma) * T.tx[k.idx] + sin(k.ma) * T.ty[k.idx]) < -0.4
	if T.battle or race.sb != null:
		back = false   # an arena has no right way round, and Sandbox is driven both ways (web: back&&!BATTLE&&!SBX)
	hud.wrong_t = hud.wrong_t + dt if back else 0.0
	var st := 0
	for z in touches.values():
		if z == "l":
			st = -1
		elif z == "r":
			st = 1
	if st == 0:
		st = -1 if k.steer < -0.3 else (1 if k.steer > 0.3 else 0)
	hud.steer_dir = st
	hud.braking = k.brake > 0.04
	hud.look = look_back
	hud.pad_mode = Time.get_ticks_msec() - pad_used_at < 20000
	hud.tick(dt)
	hud.td = {}
	if not _in_p2 and test_drive and kart != null and race != null and state == "race" and not kart.finished and spec_k == null and race.mode != "bb" and race.mode != "sb":
		hud.td = race.td_tick(kart)
		hud.td["on"] = true


func _fmt(t: float) -> String:
	var m := int(t / 60.0)
	var s := t - m * 60.0
	return "%d:%05.2f" % [m, s]


# ---------------------------------------------------------------- menu and online

func _to_menu(note: String) -> void:
	# leaving a race that began at a start line in Sandbox goes back to Sandbox, not to the menu (web toMenu: if(sbBack())return)
	if note == "" and sb_back != "" and _sb_return():
		return
	sb_back = ""
	sb_map_ui = null
	_sb_go_finish()   # (a Sandbox journey in hand is ended first: no thread is left building a place)
	SandboxActs.finish("left", true)   # (leaving Sandbox ends anything under way, quietly)
	SandboxActs.retry = ""
	_sb_act_close()
	if sb_cover != null:
		sb_cover.visible = false
	NetLog.stop(_net_names())
	_net_close()
	if web.racing():
		web.quit_race()
	elif web.hosting() and not web.cfg.is_empty():
		web.host_menu()   # (a room race only: in a room's Sandbox the others stay where they are, as on the web)
	gp = {}
	_start_race({}, true)
	state = "menu"
	hud_race.visible = false
	hud.banner("", 0.0)
	panel_menu.visible = false
	panel_results.visible = false
	panel_pause.visible = false
	_menu_sync()
	menu.open("home")
	if note != "":
		menu.show_modal("mp")
		_menu_refresh(note)


## hand the menu what it shows: tracks, drivers, portraits, the current choices
func _menu_sync() -> void:
	menu.maps = maps
	menu.roster = roster
	menu.portraits = portraits
	var rj := FileAccess.get_file_as_string("res://assets/racers.json")
	var ra = JSON.parse_string(rj) if rj != "" else null
	menu.racers_info = ra if ra is Array else T.racers
	menu.mode = String(sel["mode"])
	menu.cls = String(sel["cls"])
	menu.cpus = clampi(int(sel.get("cpus", 7)), 0, 7)
	menu.players = clampi(int(sel.get("players", 1)), 1, 2)
	menu.p2_ri = int(sel.get("p2_ri", -1))
	menu.p2_pad = int(sel.get("p2_pad", -1))
	menu.p2_build = (sel["p2_build"] as Dictionary).duplicate() if (sel.get("p2_build") is Dictionary and not (sel["p2_build"] as Dictionary).is_empty()) else _p2_default(int(sel.get("p2_ri", -1)))
	menu.p2_guid = String(sel.get("p2_guid", ""))
	menu.no_items = all_items_off()
	menu.ri = int(sel["ri"])
	menu.cup = int(sel["cup"])
	menu.map_id = map_id
	menu.build = _my_build() if KartBuilder.ready() else menu.build
	if sel.get("favs") is Dictionary:
		menu.favs = (sel["favs"] as Dictionary).duplicate(true)


## the player's kart build: the garage's choice, else the build the web game gave this driver
func _my_build() -> Dictionary:
	if not KartBuilder.ready():
		return {}
	var b = sel.get("build")
	if b is Dictionary and not (b as Dictionary).is_empty():
		return b
	var pl: Dictionary = roster.get("player", {})
	return {"b": int(pl.get("b", 0)), "w": int(pl.get("w", 0)), "g": int(pl.get("g", 0)), "p": int(pl.get("p", 0)), "t": String(pl.get("t", ""))}


## the track menu: show the chosen track behind the menu
var _preview_busy := false
var _preview_want := ""


## the track you pick on the track screen is loaded behind the menu. Loading it starts the background race, which
## hid the menu and left it hidden: the screen froze on the new track with the camera circling the grid. The menu
## now comes back when the track is in, a quick second pick waits for the first, and Start waits for both
func _menu_preview_map(id: String) -> void:
	if state != "menu":
		return
	_preview_want = id
	if _preview_busy:
		return
	_preview_busy = true
	while _preview_want != "" and _preview_want != map_id and state == "menu":
		var want := _preview_want
		await _with_loading("Preheating the oven…", want)
		if state != "menu":
			break
		if load_map(want):
			_start_race({}, true)
			state = "menu"
			hud_race.visible = false
		loading.visible = false
	_preview_want = ""
	_preview_busy = false
	loading.visible = false
	if state == "menu" and menu != null:
		menu.visible = true
		menu.pad_refocus()


## every item you have switched off in Settings > Items (locked ones do not count): a race without items, no boxes (web itemsOff, patch 47)
func all_items_off() -> bool:
	for it in ITEM_NAMES:
		var locked := Race.ITEM_AWARD.has(it) and not Ach.unlocked(String(Race.ITEM_AWARD[it]))
		if not locked and item_set.get(it, true) != false:
			return false
	return true


## items left out of races: the award items until their achievement is won, and any switched off in Settings
func items_off() -> Dictionary:
	var off := {}
	for it in Race.ITEM_AWARD:
		if not Ach.unlocked(String(Race.ITEM_AWARD[it])):
			off[it] = true
	for it in item_set:
		if item_set[it] == false:
			off[it] = true
	return off


## the rivals get new karts each time a race or Grand Prix starts from the menu (web cpuBuilds)
func _new_cpu_builds() -> void:
	if not KartBuilder.ready():
		return
	for r in roster.get("racers", []):
		(r as Dictionary)["build"] = KartBuilder.random_build()


## the menu's Start: a single race, Last Slice, or a whole Grand Prix cup
func _menu_go(o: Dictionary) -> void:
	sel.merge(o, true)
	_new_cpu_builds()
	var id := String(o.get("map", map_id))
	if String(o["mode"]) == "gp":
		var ts: Array = []
		for m in maps:
			if int(m.get("cup", -1)) == int(o.get("cup", 0)):
				ts.append(String(m["id"]))
		if ts.is_empty():
			ts = [map_id]
		gp = {"cup": int(o.get("cup", 0)), "race": 0, "pts": [0, 0, 0, 0, 0, 0, 0, 0], "tracks": ts}
		id = ts[0]
	else:
		gp = {}
		# Balloon Battle has one arena, chosen for you, and nothing else is ever raced on it. Off line only: in a
		# friends' race (or with no arena in the maps folder) the mode falls back to a single race.
		var arena := _bb_map()
		if String(o["mode"]) == "bb" and (arena == "" or net_role != "" or web.role != ""):
			sel["mode"] = "single"
		if String(sel["mode"]) == "bb":
			id = arena
		elif bool(_map_info(id).get("battle", false)):
			id = _first_track()
		# Sandbox starts in the chosen track when it is a place, else in the back garden. Off line only; with no place
		# in the maps folder the mode falls back to a single race (web sbArm: mode==='sb'&&!NET.cfg&&!!R)
		if String(sel["mode"]) == "sb":
			if _sb_first() == "" or net_role != "" or web.role != "":
				sel["mode"] = "single"
			elif not _sb_has(id):
				id = _sb_first()
	menu.visible = false
	while _preview_busy:
		await get_tree().process_frame
	await _race_on(id)


func _race_on(id: String) -> void:
	if id != map_id:
		await _with_loading("Preheating the oven…", id)
		if not load_map(id):
			loading.visible = false
			_to_menu("Couldn't load that track.")
			return
		# the bar full for a moment before the race shows
		(loading as LoadingView).set_text("Ready!")
		(loading as LoadingView).done()
		await RenderingServer.frame_post_draw
	loading.visible = false
	if net_role == "host":
		_net_start()
	else:
		sb_back = ""
		sb_next = String(sel.get("mode", "")) == "sb" and gp.is_empty() and (web.role == "" or web.sbx)
		_start_race({})


func _with_loading(text: String, id := "") -> void:
	var lv := loading as LoadingView
	if lv != null:
		lv.set_text(text)
		# the web's loader for a track too: the logo, the pizza, the bar (the owner's pick, 2026-12-04: not the track's
		# name over its blurred picture)
		lv.set_track("", "", null)
		lv.set_progress(0.15)
	else:
		(loading.get_meta("txt") as Label).text = text
	loading.visible = true
	await get_tree().process_frame
	await get_tree().process_frame


## the web's loading screen: logo, spinning pizza, the oven bar
func _loading_screen() -> Control:
	return LoadingView.new()   # (scripts/loading_view.gd: the web's #loader and #raceLd)


## Play with friends (PC to PC): host or join, the address, who has joined, start
## Settings > More > Network log (web #netLogOv): the last online races, one shown in full, Copy and Delete
func _netlog_panel() -> Control:
	var v := menu.vbox(12)
	var logs := NetLog.load_all()
	if logs.is_empty():
		v.add_child(menu.para("No online races logged yet. A log is written every second during a race with friends.", 15.0, Color("#c2a58c"), 700.0))
		return v
	var list := menu.vbox(6)
	v.add_child(list)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "Menlo", "DejaVu Sans Mono", "Liberation Mono", "monospace"])
	var txt := TextEdit.new()
	txt.editable = false
	txt.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	txt.custom_minimum_size.y = menu.z(300)
	txt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	txt.add_theme_font_override("font", mono)
	txt.add_theme_font_size_override("font_size", menu.zi(12))
	txt.add_theme_color_override("font_readonly_color", Color("#fff4dc"))
	txt.add_theme_stylebox_override("read_only", menu.glass(12.0, Vector4(12, 10, 12, 10)))
	txt.add_theme_stylebox_override("normal", menu.glass(12.0, Vector4(12, 10, 12, 10)))
	txt.add_theme_stylebox_override("focus", menu.glass(12.0, Vector4(12, 10, 12, 10)))
	var btns: Array = []
	var show := func(i: int) -> void:
		txt.text = NetLog.text(logs[i])
		txt.scroll_vertical = 0
		for j in btns.size():
			(btns[j] as Button).modulate = Color(1, 1, 1, 1.0 if j == i else 0.6)
	for i in logs.size():
		var e: Dictionary = logs[i]
		var pl: Array = e.get("players", [])
		var b := menu.button("%s · %s     %s · %s · %d s" % [String(e.get("map", "?")), String(e.get("role", "?")), String(e.get("when", "")).replace("T", " ").substr(0, 16),
			", ".join(PackedStringArray(pl)), int(e.get("secs", 0))], "ghost", 13.0, Vector4(12, 7, 12, 7))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.pressed.connect(show.bind(i))
		list.add_child(b)
		btns.append(b)
	v.add_child(txt)
	var row := menu.hbox(10)
	var cp := menu.button("Copy this log", "cta", 15.0, Vector4(16, 9, 16, 9))
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(txt.text)
		cp.text = "Copied"
		get_tree().create_timer(1.5).timeout.connect(func():
			if is_instance_valid(cp):
				cp.text = "Copy this log"))
	row.add_child(cp)
	var dl := menu.button("Delete logs", "ghost", 15.0, Vector4(16, 9, 16, 9))
	dl.pressed.connect(func():
		NetLog.clear()
		menu.show_modal("netlog"))
	row.add_child(dl)
	v.add_child(row)
	show.call(0)
	return v


func _mp_panel() -> Control:
	var v := menu.vbox(12)
	var card := menu.panel(menu.glass(18.0, Vector4(18, 16, 18, 16)))
	v.add_child(card)
	var cv := menu.vbox(12)
	card.add_child(cv)
	menu.net = web.role
	web_lbl = null
	web_code = null
	var err := mp_err
	mp_err = ""
	if err != "":
		cv.add_child(menu.para(err, 15.0, Color("#ff8a6a"), 640.0))
	if web.role == "":
		# the web's room screen: one person hosts and shares the code, on phones or PCs alike
		cv.add_child(menu.para("Race together on any phones or PCs: the same Wi-Fi works best, but anywhere online works too. One person hosts and shares the room code.", 15.0, Color("#c2a58c"), 640.0))
		var nr := menu.hbox(10)
		nr.add_child(menu.label("Your name", menu.f_bold, 15.0, Color("#fff4dc")))
		var ne := _mp_edit(net_name if net_name != "" else _web_name(), "Your name", 14, menu.f_semi, 16.0)
		ne.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ne.text_changed.connect(func(t):
			net_name = String(t).strip_edges().substr(0, 14)
			_save_settings())
		nr.add_child(ne)
		cv.add_child(nr)
		var row := menu.hbox(10)
		var hb := menu.button("Host a room", "cta", 18.0, Vector4(20, 12, 20, 12))
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.pressed.connect(_web_host_room)
		row.add_child(hb)
		web_code = _mp_edit(web_code_text, "CODE", 4, menu.f_disp, 20.0)
		web_code.custom_minimum_size.x = menu.z(130)
		web_code.text_changed.connect(func(t): web_code_text = String(t))
		web_code.text_submitted.connect(func(_t): _web_join())
		row.add_child(web_code)
		var jb := menu.button("Join", "cta", 18.0, Vector4(22, 12, 22, 12))
		jb.pressed.connect(_web_join)
		row.add_child(jb)
		cv.add_child(row)
	elif web.role == "guest" and web.chan.is_empty():
		cv.add_child(menu.para("Looking for room %s… This can take a few seconds." % web.code, 16.0, Color("#fff4dc"), 640.0))
		var cb := menu.button("Cancel", "ghost", 15.0, Vector4(18, 10, 18, 10))
		cb.pressed.connect(func():
			web.leave()
			_web_changed(""))
		cv.add_child(cb)
	else:
		var host := web.role == "host"
		var hdr := menu.hbox(10)
		hdr.add_child(menu.label("Room code" if host else "Joined room", menu.f_bold, 14.0, Color("#c2a58c")))
		hdr.add_child(menu.label(web.code, menu.f_disp, 30.0, Color("#f7c948"), Color("#7d1d0e"), Vector2(0, 3)))
		cv.add_child(hdr)
		var tk := ""
		if host and web.pend_map != "":
			tk = String(_map_info(web.pend_map).get("name", web.pend_map))
		elif not host:
			tk = web.host_tk
		for p in web.pl:
			var pd: Dictionary = p
			var pid := int(pd.get("id", -1))
			var rdy: bool = (tk != "") if pid == 0 else bool(pd.get("ready", false))
			var r := menu.hbox(10)
			var dot := Menu._Dot.new()
			dot.col = Color("#3fbf5f") if rdy else Color("#7a6a5c")
			dot.at = Vector2(menu.z(8), menu.z(10))
			dot.custom_minimum_size = Vector2(menu.z(18), menu.z(20))
			r.add_child(dot)
			r.add_child(menu.label(String(pd.get("name", "?")), menu.f_bold, 16.0, Color("#fff4dc")))
			var tag := "host" if pid == 0 else ("you" if (not host and pid == web.me) else "")
			if tag != "":
				r.add_child(menu.label(tag, menu.f_med, 13.0, Color("#c2a58c")))
			var sp := Control.new()
			sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r.add_child(sp)
			var st := ("ready · " + tk if tk != "" else "picks the track") if pid == 0 else ("ready" if rdy else "in the garage")
			r.add_child(menu.label(st, menu.f_med, 14.0, Color("#3fbf5f") if rdy else Color("#c2a58c")))
			cv.add_child(r)
		var btns := menu.hbox(10)
		var lead := ""
		if host and web.pend_map == "":
			lead = "Friends open Crust Rush on a phone or PC, tap Play with friends and enter the code. When everyone shows ready, choose your driver, kart and track and start the race. Up to 4 racers; the computer fills the other spots. Keep the game open until everyone has joined."
			btns.add_child(_mp_btn("Choose driver and track  ›", "cta", func(): _mp_steps()))
			btns.add_child(_mp_btn("Close room", "ghost", func():
				web.leave()
				_web_changed("")))
		elif host:
			var waiting := 0
			for p in web.pl:
				if int(p["id"]) != 0 and not bool(p.get("ready", false)):
					waiting += 1
			lead = "Track: %s. %s" % [tk, "Everyone is ready." if waiting == 0 else "Waiting for %d friend%s to finish in the garage and tap Ready." % [waiting, "" if waiting == 1 else "s"]]
			var sb := _mp_btn("Start race  ›", "cta", func():
				if web.all_ready():
					_web_host_start())
			sb.disabled = waiting > 0
			btns.add_child(sb)
			btns.add_child(_mp_btn("Change driver or track", "ghost", func():
				web.pend_map = ""
				web._lobby_sync()
				_mp_steps()))
			if waiting > 0:
				btns.add_child(_mp_btn("Start without waiting", "ghost", func(): _web_host_start()))
		elif web.ready_:
			lead = "You are ready. " + (("Track: %s. The race starts when everyone is ready and the host taps Start." % tk) if tk != "" else "Waiting for the host to pick the track…")
			btns.add_child(_mp_btn("Change driver or kart", "ghost", func():
				web.set_ready(false)
				_mp_steps()))
		else:
			lead = "Choose your driver and kart, then tap Ready in the garage. " + (("The host has picked %s and is waiting for you." % tk) if tk != "" else "The host picks the track.")
			btns.add_child(_mp_btn("Choose driver  ›", "cta", func(): _mp_steps()))
		if not host:
			btns.add_child(_mp_btn("Leave room", "ghost", func():
				web.leave()
				_web_changed("")))
		web_lbl = menu.para(lead, 15.0, Color("#c2a58c"), 640.0)
		cv.add_child(web_lbl)
		cv.add_child(btns)
	# PC to PC over a local network (the older way; a room code above works for everyone)
	var card2 := menu.panel(menu.glass(18.0, Vector4(18, 14, 18, 14)))
	v.add_child(card2)
	var c2 := menu.vbox(10)
	card2.add_child(c2)
	c2.add_child(menu.section_label("Direct connection, PC to PC"))
	lbl_menu = menu.para("", 13.0, Color("#c2a58c"), 640.0)
	c2.add_child(lbl_menu)
	var lr := menu.hbox(10)
	var lh := menu.button("Host on this network", "ghost", 14.0, Vector4(14, 8, 14, 8))
	lh.pressed.connect(_menu_host)
	lr.add_child(lh)
	ip_edit = _mp_edit(net_addr_last, "Host's address, e.g. 192.168.1.20", 64, menu.f_semi, 14.0)
	ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lr.add_child(ip_edit)
	var lj := menu.button("Join", "ghost", 14.0, Vector4(16, 8, 16, 8))
	lj.pressed.connect(_menu_join)
	lr.add_child(lj)
	c2.add_child(lr)
	var row2 := menu.hbox(10)
	btn_start_net = menu.button("Start the online race", "cta", 16.0, Vector4(18, 10, 18, 10))
	btn_start_net.pressed.connect(func():
		menu.close_modal()
		menu.visible = false
		_net_start())
	row2.add_child(btn_start_net)
	btn_leave_net = menu.button("Leave", "ghost", 14.0, Vector4(16, 8, 16, 8))
	btn_leave_net.pressed.connect(_menu_leave)
	row2.add_child(btn_leave_net)
	c2.add_child(row2)
	_menu_refresh("")
	return v


var mp_err := ""
var web_code_text := ""
var net_name := ""


func _mp_edit(txt: String, ph: String, maxlen: int, font: Font, size_css: float) -> LineEdit:
	var e := LineEdit.new()
	e.text = txt
	e.placeholder_text = ph
	e.max_length = maxlen
	e.add_theme_font_override("font", font)
	e.add_theme_font_size_override("font_size", menu.zi(size_css))
	e.add_theme_stylebox_override("normal", menu.glass(12.0, Vector4(12, 8, 12, 8)))
	e.add_theme_stylebox_override("focus", menu.box([Color(1, 0.957, 0.863, 0.08)], 180.0, 12.0, Color("#f7c948"), 2.0, Vector4(12, 8, 12, 8)))
	return e


func _mp_btn(t: String, kind: String, f: Callable) -> Button:
	var b := menu.button(t, kind, 16.0 if kind == "cta" else 15.0, Vector4(18, 10, 18, 10))
	b.pressed.connect(f)
	return b


func _mp_back() -> void:
	menu.open("home")
	menu.visible = true
	menu.show_modal("mp")


## from the room to the driver, kart and (host) track screens, as the web's room does
func _mp_steps() -> void:
	menu.net = web.role
	menu.close_modal()
	menu.visible = true
	menu.mode = "single"
	sel["mode"] = "single"
	menu.open("driver")


var net_addr_last := ""


## Settings: the PC version's options, laid out like the web's (tabs, a title and a note per row)
## web #settings: Graphics, Sound, Gameplay, Controls, Items & specials, More
func _settings_panel() -> Control:
	var v := menu.vbox(12)
	var tabs := [["graphics", "Graphics"], ["sound", "Sound"], ["gameplay", "Gameplay"], ["controls", "Controls"], ["items", "Items & specials"], ["stats", "Kart stats"], ["more", "More"]]
	var small: bool = menu.small_sheet()
	var th := menu.hbox(0)
	th.add_child(menu.seg("settab", tabs, set_tab, func(k):
		set_tab = String(k)
		menu.show_modal("set"), 15.0 if small else 14.0, 6.0))
	if small:
		v.set_meta("head", th)   # (menu puts the tabs in the title's row)
	else:
		v.add_child(th)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sc)
	var card := menu.panel(menu.glass(18.0, Vector4(14, 10, 14, 10) if small else Vector4(16, 16, 16, 16)))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(card)
	var c := menu.vbox(8 if small else 12)
	card.add_child(c)
	var on_off := [["1", "On"], ["0", "Off"]]
	match set_tab:
		"graphics":
			if Menu.phone_menu():
				c.add_child(menu.section_label("Your phone"))
				c.add_child(gfx.settings_row())
			c.add_child(menu.section_label("Graphics"))
			c.add_child(_set_rows([
				["Quality", "Ultra: the most detail, sharper shadows and reflections. Balanced: shadows and glow, lighter on the battery. Fast: no shadows, the coolest and longest-lasting." if Menu.phone_menu() else "Ultra: every racer and building in high detail, ambient occlusion, shadows across the whole view, 4x anti-aliasing and bloom. Balanced: lighter shadows and no ambient occlusion. Fast: the lightest, for older laptops.", "q", [["0", "Fast"], ["1", "Balanced"], ["2", "Ultra"]], str(quality)],
				["Shadows", "Real-time shadows from karts and scenery.", "shadows", on_off, "1" if shadows_on else "0"],
				null if Menu.phone_menu() else ["PC extras", "A step past the web game's Ultra: shadows reach more than twice as far and soften with distance like real sunlight, a little light bounces between nearby surfaces, and textures and reflections are sharper. Off matches the web game's Ultra exactly. Ultra only.", "pcx", on_off, "1" if pc_plus else "0"],
				["Finished models", "Trees, palms, bushes, rocks and the ground as finished models: leafy crowns that sway in the wind, bark, stone and a cheese surface with real depth. Far away, and when off, the web game's own shapes. Balanced and Ultra; applies from the next race.", "hd", on_off, "1" if hd_on else "0"],
				["Look", "Vivid: a darker base tone with a stronger sun, deeper shadows and richer colour, so lit faces and light sources stand out. Classic: the softer, brighter balance. Applies from the next race.", "look", [["vivid", "Vivid"], ["classic", "Classic"]], look],
				["Bounced light", "Light bounces off the road, the hills and the walls onto everything near them, so shade picks up the colour around it, the way real light does. Baked: worked out while the race loads (a few seconds), light on the frame rate. Live: worked out every frame round the camera, the heaviest. Ultra only; Baked applies from the next race.", "gi", [["off", "Off"], ["baked", "Baked"], ["live", "Live"]], light_mode],
				["Screen reflections", "Glossy surfaces (toy-track plastic, water, polished floors, the road's worn patches) reflect the karts and scenery on screen. Ultra only.", "ssr", on_off, "1" if ssr_on else "0"],
				["Tyre marks", "Drifts and hard launches leave dark rubber marks on the road.", "marks", on_off, "1" if marks_on else "0"],
				["Film grade", "A colour grade for each kind of track, like a film's: cool shade and warm light, deep blue nights. Off is the web game's colours.", "grade", on_off, "1" if grade_on else "0"],
				["Ambient occlusion", "Soft contact shading in corners and crevices, computed every frame. The single most expensive effect: turn it off to run Ultra's detail at a higher frame rate.", "ao", on_off, "1" if ao_on else "0"],
				["Motion blur", "The edges of the picture streak with speed and wind lines rush past; your kart and the road ahead stay sharp.", "mblur", on_off, "1" if mblur_on else "0"],
				["Background blur", "On the toy tracks the far side of the room goes soft, like a close-up photo of a model; the track ahead stays sharp. Ultra.", "dof", on_off, "1" if dof_on else "0"],
				["Sharpening", "When the 3D view is drawn below screen size to hold the frame rate, a sharpening pass brings the detail back. Turn off if you prefer a softer picture.", "sharp", on_off, "1" if sharpen_on else "0"],
				["Scenery distance", "How far away trackside props are drawn.", "scenery", [["0", "Near"], ["1", "Normal"], ["2", "Far"]], str(scenery)],
				["Frame rate", _fps_note(), "fps", [["0", "Auto"], ["60", "60"], ["90", "90"], ["120", "120"]] if is_phone else [["0", "Auto"], ["60", "60"], ["90", "90"], ["120", "120"], ["144", "144"]], str(fps_cap)],
				["Resolution", "Draw the 3D view smaller and scale it up: a higher, steadier frame rate and a cooler phone. 85% looks close to full size." if Menu.phone_menu() else "Draw the 3D view smaller and scale it up for a higher frame rate. On most graphics cards AMD FSR 2 rebuilds the full-size picture (it does the anti-aliasing too): 85% looks close to full size and eases the load a lot.", "res", {"lo": 50, "hi": 100, "step": 5, "fmt": "%d%%", "mul": 0.01}, res_scale],
				null if Menu.phone_menu() else ["Full screen", "F11 switches too.", "fs", on_off, "1" if DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN] else "0"],
				["Screen fix", "Only for scrambled lines across the screen, which some graphics chips draw. It makes races a good deal slower.", "steady2", on_off, "1" if steady2 else "0"] if Droid.needs_steady() else null,
				["Frame counter", "Show frames per second in the corner, on every screen.", "fpsc", on_off, "1" if fps_counter else "0"],
			]))
		"sound":
			c.add_child(menu.section_label("Sound"))
			c.add_child(_set_rows([
				["Sound", "Engine, effects and music cues.", "snd", on_off, "1" if sfx_vol > 0.01 else "0"],
				["Volume", "How loud everything plays.", "vol", {"lo": 0, "hi": 100, "step": 5, "fmt": "%d%%", "mul": 0.01}, snd_level],
				["Music", "A different soundtrack on every track, four that take turns on the menus.", "music", on_off, "1" if music_on else "0"],
				["Music volume", "How loud the soundtrack sits under the engine and effects.", "mvol", {"lo": 0, "hi": 100, "step": 5, "fmt": "%d%%", "mul": 0.01}, music_level],
			]))
			# your own music over the game: Apple Music right here on the iPhone, Spotify and YouTube Music a tap away
			c.add_child(menu.section_label("Your own music"))
			c.add_child(_set_rows([
				["Use my own music", "Turns the game's soundtrack off so your own music plays over the race; engine and effects stay on. Comes on by itself when you play something below.", "own", on_off, "1" if own_music else "0"],
			]))
			if AppleMusic.available():
				c.add_child(AppleMusic.Card.new(menu, _own_music_on))
			elif Droid.can_media():
				c.add_child(_media_row())
			var om := menu.hbox(10)
			om.add_child(menu.label("Other apps", menu.f_bold, 15.0, Color("#fff4dc")))
			for oa in ([["applemusic", "Open Apple Music"]] if Droid.on() else []) + [["spotify", "Open Spotify"], ["ytmusic", "Open YouTube Music"]]:
				var ob := menu.button(String(oa[1]), "ghost", 14.0, Vector4(14, 8, 14, 8))
				var which := String(oa[0])
				ob.pressed.connect(func():
					_own_music_on()
					AppleMusic.open_app(which))
				om.add_child(ob)
			c.add_child(om)
			c.add_child(menu.para("Start a playlist there and come back: it keeps playing under the race. Volume is your phone's buttons." if is_phone else "Opens the website, or the app if you have it; it plays alongside the race.", 12.5, Color("#c2a58c"), 720.0))
		"gameplay":
			c.add_child(menu.section_label("Gameplay"))
			c.add_child(_set_rows([
				["Kart stats", "Off makes every part cosmetic, so all karts drive the same. Applies from the next race.", "stats", on_off, "1" if KartBuilder.stats_on else "0"],
				["Speed units", "", "units", [["mph", "mph"], ["kmh", "km/h"]], "kmh" if hud.kmh else "mph"],
				["Camera", "Close sits right behind your driver. First person: from the driver's seat.", "cam", [["close", "Close"], ["far", "Far"], ["fp", "First person"]], "fp" if cam_fp else ("far" if cam_far else "close")],
				["Camera distance", "How far behind your kart the camera sits.", "camd", {"lo": 75, "hi": 150, "step": 5, "fmt": "%d%%", "mul": 1.0}, cam_d],
				["Controller cursor speed", "How fast the on-screen cursor moves in menus when you use a controller.", "curs", {"lo": 25, "hi": 200, "step": 5, "fmt": "%d%%", "mul": 1.0}, curs],
				["Camera shake", "Shake on bumps, boosts and hits.", "shake", on_off, "1" if shake_on else "0"],
				["Best-run ghost", "Race a see-through copy of your personal best.", "ghost", on_off, "1" if ghost_on else "0"],
			]))
		"controls":
			c.add_child(menu.section_label("Controls"))
			c.add_child(_controls_table())
		"items":
			c.add_child(menu.section_label("Items"))
			c.add_child(menu.para("Hold up to two items and use either slot. Items marked drop land on the road behind you; everything else fires or works forward. " + ("Tap" if is_phone else "Click") + " an item to switch it on or off for races; your choice is saved, and in a friends' race the host's choice is used. Locked items are rewards from Awards.", 13.0, Color("#c2a58c"), 720.0))
			c.add_child(_item_grid())
			var all_on := menu.button("Turn all items back on", "ghost", 14.0, Vector4(14, 8, 14, 8))
			all_on.pressed.connect(func():
				item_set.clear()
				_save_settings()
				menu.show_modal("set"))
			c.add_child(all_on)
			c.add_child(menu.section_label("Special abilities"))
			c.add_child(menu.para("Every driver has their own special. It recharges over 30 seconds; the ring around the button fills as it charges. Use it when it glows.", 13.0, Color("#c2a58c"), 720.0))
			var g := GridContainer.new()
			g.columns = 2
			g.add_theme_constant_override("h_separation", menu.zi(10))
			g.add_theme_constant_override("v_separation", menu.zi(10))
			for r in roster.get("racers", []):
				var A: Array = Race.ABIL.get(String(r["name"]).to_lower(), [])
				if A.is_empty():
					continue
				var pc := menu.panel(menu.glass(12.0, Vector4(12, 10, 12, 10)))
				pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var pv := menu.vbox(2)
				pc.add_child(pv)
				pv.add_child(menu.label("%s · %s" % [String(r["name"]), String(A[0])], menu.f_bold, 14.0, Color(String(A[2]))))
				pv.add_child(menu.para(String(A[1]), 12.0, Color("#c2a58c"), 340.0))
				g.add_child(pc)
			c.add_child(g)
		"stats":
			# what each stat does to the driving, in the engine's own numbers (web v198, tools/mini/patch33.py: keep the two the same;
			# the numbers come from KartBuilder.stat_mods, the off-road share in kart.gd's step, the bump push and spin time in race.gd)
			c.add_child(menu.section_label("Kart stats"))
			c.add_child(menu.para("Every stat has 12 bars; 6 is the middle, a normal kart. The vehicle sets the starting bars, and each +1 or −1 on the wheels and the glider is exactly one bar more or less: they add up, and the bars stop at 0 and 12. What the garage shows is exactly how the kart drives. Kart stats can be switched off under Gameplay, so every kart drives the same.", 13.0, Color("#c2a58c"), 720.0))
			for st in [["Speed", "Top speed. Each bar is about 0.25%: full is 1.4% faster than the middle, empty 1.4% slower. Every stat is weighed so a point is worth about the same in a race: a kart, a car and a bike can all match the Classic."],
					["Acceleration", "How fast you get up to top speed, from the start and after a hit or a wall. Each bar is about 6%: full is 36% quicker, empty 36% slower."],
					["Handling", "How sharply the kart turns, in normal steering and in a drift. Each bar is about 3%: full turns 20% sharper, empty 20% wider."],
					["Weight", "Only matters against other karts. In a bump the heavier kart is pushed aside less (full against empty: about a quarter as far), and a kart over 15% lighter also loses a little speed while they touch. A heavier kart also loses less speed against a wall and recovers sooner from an item hit: a spin lasts 0.94 s at full, 1.1 s in the middle, 1.27 s at empty. It does not change speed, turning or jumps."],
					["Off-road", "Only matters with your wheels off the road. Off it every kart is held to a share of its top speed: on grass, sand, dirt or the floor beside a toy track 86% at full, 58% in the middle, 36% at empty (a few bars either way make most of that difference); on the kerb 100%, 86%, 70%. On the road, gliding, on a shortcut lane or with a boost it does nothing (a boost always keeps at least 93%)."]]:
				var sv := menu.vbox(2)
				sv.add_child(menu.label(String(st[0]), menu.f_bold, 15.0, Color("#fff4dc")))
				sv.add_child(menu.para(String(st[1]), 12.5, Color("#c2a58c"), 720.0))
				c.add_child(sv)
		"more":
			c.add_child(menu.section_label("Credits"))   # (pc96, web Settings > More > Credits)
			c.add_child(menu.para("Night Tank: based on \"Batmobile-The Dark Knight Tumbler\" by Gravity Jack, licensed under Creative Commons Attribution (CC BY 4.0). Scenery photo-scans from Poly Haven (CC0).", 12.5, Color("#c2a58c"), 720.0))
			c.add_child(menu.section_label("Username"))
			var ur := menu.hbox(20)
			var uv := menu.vbox(2)
			uv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			uv.add_child(menu.label(lb.name_ if lb != null and lb.name_ != "" else "Not picked yet", menu.f_bold, 16.0, Color("#fff4dc")))
			uv.add_child(menu.para("Your name on the world leaderboards and in online rooms. The account code puts the same username on another device: keep it private.", 13.0, Color("#c2a58c"), 420.0))
			ur.add_child(uv)
			var ub := menu.button("Change", "ghost", 14.0, Vector4(14, 8, 14, 8))
			ub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			ub.pressed.connect(func(): lb.open_name("set"))
			ur.add_child(ub)
			var uc := menu.button("Copy account code", "ghost", 14.0, Vector4(14, 8, 14, 8))
			uc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			uc.pressed.connect(func():
				DisplayServer.clipboard_set(lb.token)
				uc.text = "Copied")
			ur.add_child(uc)
			c.add_child(ur)
			c.add_child(menu.section_label("Online"))
			var nr := menu.hbox(20)
			var nv := menu.vbox(2)
			nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nv.add_child(menu.label("Network log", menu.f_bold, 16.0, Color("#fff4dc")))
			nv.add_child(menu.para("A second-by-second record of your last online races: round trip, lost packets, snapshot flow. Copy it to share when a race was laggy.", 13.0, Color("#c2a58c"), 420.0))
			nr.add_child(nv)
			var nlb := menu.button("Open", "ghost", 14.0, Vector4(14, 8, 14, 8))
			nlb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			nlb.pressed.connect(func():
				menu.netlog_back = "set"
				menu.show_modal("netlog"))
			nr.add_child(nlb)
			c.add_child(nr)
			c.add_child(menu.section_label("Reset"))
			var rr := menu.hbox(20)
			var rv := menu.vbox(2)
			rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rv.add_child(menu.label("Reset settings", menu.f_bold, 16.0, Color("#fff4dc")))
			rv.add_child(menu.para("Puts these settings back to how they started. Your progress and karts are kept.", 13.0, Color("#c2a58c"), 420.0))
			rr.add_child(rv)
			var rb := menu.button("Reset to defaults", "ghost", 14.0, Vector4(14, 8, 14, 8))
			rb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			rb.pressed.connect(func():
				_reset_settings()
				menu.show_modal("set"))
			rr.add_child(rb)
			c.add_child(rr)
			# web .cheat: codes for testing that last until the game closes
			c.add_child(menu.section_label("Cheat code"))
			var cr := menu.hbox(20)
			var cv2 := menu.vbox(2)
			cv2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cv2.add_child(menu.label("Enter a code", menu.f_bold, 16.0, Color("#fff4dc")))
			cv2.add_child(menu.para("For testing only. A cheat lasts until you close the game and never touches your real achievements or progress.", 13.0, Color("#c2a58c"), 420.0))
			cr.add_child(cv2)
			var ce := LineEdit.new()
			ce.placeholder_text = "Code"
			ce.max_length = 24
			ce.custom_minimum_size.x = menu.z(170)
			ce.add_theme_font_override("font", menu.f_semi)
			ce.add_theme_font_size_override("font_size", menu.zi(15))
			ce.add_theme_stylebox_override("normal", menu.glass(12.0, Vector4(12, 8, 12, 8)))
			ce.add_theme_stylebox_override("focus", menu.box([Color(1, 0.957, 0.863, 0.08)], 180.0, 12.0, Color("#f7c948"), 2.0, Vector4(12, 8, 12, 8)))
			ce.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cr.add_child(ce)
			var cb := menu.button("Enter", "cta", 14.0, Vector4(16, 8, 16, 8))
			cb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cr.add_child(cb)
			c.add_child(cr)
			var cm := menu.para(cheat_msg, 13.0, Color("#7fe07a") if cheat_ok else Color("#ff8a6a"), 720.0)
			c.add_child(cm)
			var go := func(_t = ""):
				_apply_cheat(ce.text)
				menu.show_modal("set")
			cb.pressed.connect(go)
			ce.text_submitted.connect(go)
			if dev_u:
				_dev_rows(c, on_off)
	return v


## Settings > More: the developer rows (web devUI, the same table)
func _dev_rows(c: Control, on_off: Array) -> void:
	c.add_child(menu.section_label("Developer"))
	# (sliders show their raw value: shares as percentages, the field of view in degrees)
	var sl := func(lab: String, key: String, lo: float, hi: float, step: float, unit := "%") -> Array:
		var v: float = float(dev[key])
		if unit == "°":
			return [lab, "", "dev_" + key, {"lo": lo, "hi": hi, "step": step, "fmt": "%d°", "mul": 1.0}, v]
		return [lab, "", "dev_" + key, {"lo": lo * 100.0, "hi": hi * 100.0, "step": step * 100.0, "fmt": "%+d%%" if unit == "+" else "%d%%", "mul": 0.01}, v]
	var tg := func(lab: String, key: String) -> Array:
		var v: int = int(dev["hz"][key.substr(3)]) if key.begins_with("hz.") else int(dev[key])
		return [lab, "", "dev_" + key, on_off, str(v)]
	c.add_child(_set_rows([["Developer options", "Every setting below; off puts the game back to normal without losing them.", "dev_on", on_off, str(int(dev["on"]))]]))
	c.add_child(menu.para("Race settings: yours off line (your vehicle only). In a room you host they go to everyone's karts at the start of each race; a guest's are not used there.", 13.0, Color("#c2a58c"), 720.0))
	c.add_child(_set_rows([sl.call("Top speed", "spd", 0.5, 2.0, 0.05), sl.call("Acceleration", "acc", 0.25, 3.0, 0.05), sl.call("Handling", "hnd", 0.25, 3.0, 0.05),
		sl.call("Weight", "wgt", 0.4, 2.5, 0.05), sl.call("Off-road grip", "off", -1.0, 2.0, 0.1, "+"), sl.call("Drift boost", "drift", 0.0, 3.0, 0.1), sl.call("Gravity", "grav", 0.2, 2.0, 0.05),
		sl.call("Ability charge speed", "abil", 0.25, 10.0, 0.25), tg.call("Ability always ready", "abilReady"), sl.call("Rival skill", "cpu", 0.5, 1.5, 0.05)]))
	c.add_child(menu.para("Mobs and obstacles: the moving hazards, on the tracks that have them. Also sent to everyone in a room you host.", 13.0, Color("#c2a58c"), 720.0))
	c.add_child(_set_rows([tg.call("Traffic", "hz.traffic"), tg.call("Trains", "hz.train"), tg.call("Walkers", "hz.walk")]))
	c.add_child(menu.para("This device (off line only).", 13.0, Color("#c2a58c"), 720.0))
	c.add_child(_set_rows([sl.call("Game speed", "speed", 0.25, 2.0, 0.05), sl.call("Field of view", "fov", 40.0, 100.0, 1.0, "°"), tg.call("Show the HUD", "hud"),
		tg.call("Flying (left stick press, or G)", "fly"), tg.call("Invincible", "inv"), tg.call("Unlimited pepperoni", "infPep")]))
	var ir := menu.hbox(20)
	var il := menu.label("Always this item", menu.f_bold, 16.0, Color("#fff4dc"))
	il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ir.add_child(il)
	var ob := OptionButton.new()
	ob.add_item("Normal boxes")
	ob.set_item_metadata(0, "")
	var its: Array = Race.ITEM_POWER.keys()
	for i in its.size():
		ob.add_item(String(ITEM_NAMES.get(its[i], Ach.ITEM_NAMES.get(its[i], its[i]))))
		ob.set_item_metadata(i + 1, String(its[i]))
		if String(its[i]) == String(dev["item"]):
			ob.select(i + 1)
	ob.item_selected.connect(func(ix):
		dev["item"] = String(ob.get_item_metadata(ix))
		_dev_save())
	ir.add_child(ob)
	c.add_child(ir)
	var br := menu.hbox(10)
	for b in [["+1000 coins", "coins"], ["Unlock the style shop", "shop"], ["Reset all", "reset"]]:
		var bt := menu.button(String(b[0]), "ghost", 14.0, Vector4(14, 8, 14, 8))
		var what := String(b[1])
		bt.pressed.connect(func():
			if what == "coins":
				var sv := Sandbox.load_save()
				sv["c"] = int(sv.get("c", 0)) + 1000
				Sandbox.keep()
				_toast("+1000 coins · %d now" % int(sv["c"]))
			elif what == "shop":
				preload("res://scripts/style.gd").own_all()
				_toast("The whole style shop is yours")
			else:
				dev = DEV_DEF.duplicate(true)
				_dev_save()
				menu.show_modal("set"))
		br.add_child(bt)
	c.add_child(br)


func _dev_set(key: String, val: String) -> void:
	var v = float(val)
	if key.begins_with("hz."):
		(dev["hz"] as Dictionary)[key.substr(3)] = int(v)
	elif key in ["on", "abilReady", "hud", "fly", "inv", "infPep"]:
		dev[key] = int(v)
	else:
		dev[key] = v
	_dev_save()
	# racing alone: a vehicle setting at once (web devSet -> devKart)
	if race != null and kart != null and state == "race" and net_role == "" and web.role == "":
		race.dev = dev_race().duplicate(true)
		race.dev_local = dev_here().duplicate(true)


var cheat_msg := ""
var cheat_ok := false
var test_drive := false     # the TESTING code: your kart drives itself


## web applyCheat
func _apply_cheat(code: String) -> void:
	var c := code.strip_edges().to_upper()
	if c == "DEVELOPER":
		dev_u = not dev_u
		_dev_save()
		cheat_ok = true
		cheat_msg = "Developer options unlocked: they are just below this box. Enter DEVELOPER again to hide them." if dev_u else "Developer options hidden."
		sfx.play("lap", 0.8, 1.2)
	elif c == "UNLOCK":
		Ach.cheat = true
		cheat_ok = true
		cheat_msg = "Unlocked! Every achievement, livery, car, track, reward item and everything in the style shop is open until you close the game. No coins are spent and your real progress is untouched."
		sfx.play("lap", 0.8, 1.2)
	elif c == "TESTING":
		test_drive = not test_drive
		cheat_ok = true
		cheat_msg = "Auto-drive on: your kart drives itself perfectly and steering is ignored. About 10 seconds before a shortcut you choose to take it or skip it. Enter TESTING again to turn it off." if test_drive else "Auto-drive off."
		sfx.play("lap", 0.8, 1.2)
	else:
		cheat_ok = false
		cheat_msg = "That code does nothing." if c != "" else "Type a code first."


## web .ctl: what does what, on the keyboard and on a controller
func _controls_table() -> Control:
	# the keyboard column shows your current keys (web kbHelp)
	var esc := "" if Keys.action_of(KEY_ESCAPE) != "" else " or Esc"
	var rows := [["Steer", Keys.list("left") + " / " + Keys.list("right"), "Left stick or D-pad"], ["Accelerate", "Automatic", "Hold RT (right trigger)"], ["Brake / reverse", "Hold " + Keys.list("brake") + " when slow", "Hold LT (left trigger) when slow"],
		["Drift / trick in the air", Keys.list("brake"), "LT (left trigger) \u00b7 GameCube R"], ["Use first item", Keys.list("item1"), "A or LB \u00b7 GameCube A"], ["Use second item", Keys.list("item2"), "B or RB \u00b7 GameCube B"],
		["Keep an item behind you", Keys.list("hold"), "Hold the item button"], ["Throw the item you're holding", Keys.list("item1"), "Let go of the item button"], ["Drop it behind you", Keys.list("hold") + " again", "Stick down as you let go"],
		["Throw an item behind you", "Hold " + Keys.list("look") + ", then " + Keys.list("item1"), "Pull the left stick back as you press the item, or hold X"], ["Special ability", Keys.list("ability"), "Y"], ["Look back", "Hold " + Keys.list("look"), "Hold X"], ["Pause", Keys.list("pause") + esc, "Start / Menu"]]
	# (a phone: no keyboard; the on-screen buttons explain themselves, so the table is the controller's)
	var ph := Menu.phone_menu()
	var g := GridContainer.new()
	g.columns = 2 if ph else 3
	g.add_theme_constant_override("h_separation", menu.zi(18))
	g.add_theme_constant_override("v_separation", menu.zi(6 if ph else 8))
	for hcol in (["Action", "Controller"] if ph else ["Action", "Keyboard", "Controller"]):
		g.add_child(menu.label(hcol.to_upper(), menu.f_bold, 11.0, Color("#c2a58c")))
	for r in rows:
		g.add_child(menu.label(String(r[0]), menu.f_bold, 14.0, Color("#fff4dc")))
		if not ph:
			g.add_child(menu.para(String(r[1]), 13.0, Color("#c2a58c"), 220.0))
		g.add_child(menu.para(String(r[2]), 13.0, Color("#c2a58c"), 420.0 if ph else 260.0))
	var v := menu.vbox(10)
	v.add_child(g)
	if ph:
		v.add_child(menu.para("Xbox, PlayStation, Backbone and GameCube controllers work. In menus the stick or D-pad moves, A selects and B goes back.", 13.0, Color("#c2a58c"), 720.0))
	else:
		v.add_child(menu.para("Xbox, PlayStation, Backbone and GameCube controllers work. In menus the stick or D-pad moves, A selects and B goes back. F11 switches full screen.", 13.0, Color("#c2a58c"), 720.0))
		v.add_child(_key_box())
	return v


## web .kb-box: every racing action's keys, up to three each; click a box, then press the new key
func _key_box() -> Control:
	var card := menu.panel(menu.box([Color(1, 0.957, 0.863, 0.04), Color(1, 0.957, 0.863, 0.015)], 160.0, 14.0, Color(1, 0.957, 0.863, 0.1), 1.0, Vector4(14, 12, 14, 12)))
	var v := menu.vbox(8)
	card.add_child(v)
	var hd := menu.hbox(16)
	var tv := menu.vbox(2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(menu.label("Keyboard keys", menu.f_bold, 16.0, Color("#fff4dc")))
	tv.add_child(menu.para("Press the new key now. Esc cancels, Backspace or Delete clears this box." if not Keys.wait.is_empty() else "Click a box, then press a key. Each action can have up to three keys.", 13.0, Color("#c2a58c"), 520.0))
	hd.add_child(tv)
	var rb := menu.button("Reset keys", "ghost", 13.0, Vector4(12, 6, 12, 6))
	rb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rb.pressed.connect(func():
		Keys.reset()
		_save_settings()
		menu.show_modal("set"))
	hd.add_child(rb)
	v.add_child(hd)
	for a in Keys.ACTS:
		var row := menu.hbox(12)
		var nm := menu.label(String(a[1]), menu.f_bold, 14.0, Color("#e9d8c2"))
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		var slots := menu.hbox(5)
		slots.custom_minimum_size.x = menu.z(260)
		var keys_now: Array = Keys.bind.get(String(a[0]), [])
		for i in 3:
			var waiting := not Keys.wait.is_empty() and String(Keys.wait[0]) == String(a[0]) and int(Keys.wait[1]) == i
			var has := i < keys_now.size()
			var b := Button.new()
			b.text = "Press a key" if waiting else (Keys.name_of(int(keys_now[i])) if has else "+")
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size = Vector2(0, menu.z(38))
			b.clip_text = true
			b.focus_mode = Control.FOCUS_ALL
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var bc := Color("#ffd24a") if waiting else Color("#3a2218")
			var bg := Color(1, 0.824, 0.29, 0.14) if waiting else Color("#25150f")
			var st := menu.box([bg], 180.0, 9.0, bc, 2.0, Vector4(6, 4, 6, 4))
			for sn in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
				b.add_theme_stylebox_override(sn, st if sn != "focus" else menu.box([Color(0, 0, 0, 0)], 180.0, 9.0, Color("#f7c948"), 2.0))
			b.add_theme_font_override("font", menu.f_bold if (has or waiting) else menu.f_semi)
			b.add_theme_font_size_override("font_size", menu.zi(11.5 if waiting else 13.0))
			var fc := Color("#ffd24a") if waiting else (Color("#fff4dc") if has else Color("#c2a58c"))
			for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(cn, fc)
			var act := String(a[0])
			b.pressed.connect(func():
				Keys.wait = [] if waiting else [act, i]
				menu.show_modal("set"))
			slots.add_child(b)
		row.add_child(slots)
		v.add_child(row)
	return card


const ITEM_NAMES := {"chili": "Chili Boost", "pepperoni": "Pepperoni", "oil": "Olive Oil", "dough": "Dough Ball", "trio": "Pepperoni Trio", "garlic": "Garlic Shield", "flour": "Flour Bomb", "wheel": "Pizza Wheel", "rush": "Delivery Rush",
	"freezer": "Freezer Blast", "jalapeno": "Jalape\u00f1o Triple", "meatball": "Bowling Meatball", "torpedo": "Anchovy Torpedo", "shroom": "Spring Shroom", "magnet": "Pizza Magnet", "cutter": "Cutter Orbit", "sauce": "Sauce Splat",
	"heat": "Heat Wave", "bomb": "Calzone Bomb", "forks": "Fork Spikes", "ghost": "Ghost Pepper", "cannon": "Pizza Cannon", "twister": "Dough Twister", "swap": "Topping Swap", "boxes": "Box Barricade"}


## the item switches: every item's icon and name; on, off, or locked until its achievement
func _item_grid() -> Control:
	var g := GridContainer.new()
	g.columns = 5
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # (the whole row: at 128 wide the longest names ran out of their boxes)
	g.add_theme_constant_override("h_separation", menu.zi(8))
	g.add_theme_constant_override("v_separation", menu.zi(8))
	for it in ITEM_NAMES:
		var locked := Race.ITEM_AWARD.has(it) and not Ach.unlocked(String(Race.ITEM_AWARD[it]))
		var on: bool = not locked and item_set.get(it, true) != false
		var b := Button.new()
		b.custom_minimum_size = Vector2(menu.z(128), menu.z(46))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_contents = true
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var st := menu.glass(10.0, Vector4(6, 4, 6, 4))
		if on:
			st = menu.box([Color(0.97, 0.79, 0.28, 0.18), Color(0.88, 0.27, 0.17, 0.12)], 135.0, 10.0, Color(0.97, 0.79, 0.28, 0.55), 1.0, Vector4(6, 4, 6, 4))
		for sn in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(sn, st)
		var h := menu.hbox(6)
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = menu.z(6)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		var ic := TextureRect.new()
		ic.texture = load("res://assets/items/icon_%s.png" % it) if ResourceLoader.exists("res://assets/items/icon_%s.png" % it) else null
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.custom_minimum_size = Vector2(menu.z(30), menu.z(30))
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		ic.modulate = Color(1, 1, 1, 1.0 if on else 0.4)
		h.add_child(ic)
		var nv := menu.vbox(0)
		nv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var nl := menu.label(String(ITEM_NAMES[it]), menu.f_bold, 11.0, Color("#fff4dc") if on else Color("#c2a58c"))
		nv.add_child(nl)
		nv.add_child(menu.label("locked" if locked else ("drop" if it in Race.DROPS else ("on" if on else "off")), menu.f_med, 10.0, Color("#7fe07a") if on else Color("#c2a58c")))
		h.add_child(nv)
		var iid: String = it
		b.pressed.connect(func():
			if locked:
				return
			if item_set.get(iid, true) == false:
				item_set.erase(iid)
			else:
				item_set[iid] = false
			_save_settings()
			menu.show_modal("set"))
		g.add_child(b)
	return g


func _reset_settings() -> void:
	quality = 2
	shadows_on = true
	pc_plus = true
	hd_on = true
	look = "vivid"
	ao_on = true
	sharpen_on = true
	mblur_on = false
	dof_on = true
	scenery = 1
	fps_cap = 0
	res_scale = 1.0
	fps_counter = false
	snd_level = 1.0
	sfx_vol = 1.0
	KartBuilder.stats_on = true
	hud.kmh = false
	cam_far = false
	cam_fp = false
	cam_d = 100
	curs = 70
	shake_on = true
	ghost_on = true
	music_on = true
	own_music = false
	music_level = 0.45
	if music != null:
		music.on = true
		music.level = 0.45
	item_set.clear()
	_apply_quality()
	_apply_fps()
	_apply_res()
	_apply_volume()
	_save_settings()


var set_tab := "graphics"
var music: Music
var music_on := true
var music_level := 0.45
var own_music := false    # Settings > Sound > Use my own music: the game's soundtrack stays off, its sounds stay on


## (Settings > Sound) playing your own music: Apple Music from the card, or Spotify / YouTube Music opened from here
## Android: previous, play / pause and next for whichever music app played last (Apple Music, Spotify, YouTube Music...), as a
## headset's buttons work. The iPhone has Apple Music's whole player here (AppleMusic.Card)
func _media_row() -> Control:
	var h := menu.hbox(8)
	var l := menu.label("Your music app", menu.f_bold, 15.0, Color("#fff4dc"))
	h.add_child(l)
	for m in [["Previous", 88], ["Play / pause", 85], ["Next", 87]]:
		var b := menu.button(String(m[0]), "pill" if int(m[1]) == 85 else "ghost", 14.0, Vector4(14, 8, 14, 8))
		var code := int(m[1])
		b.pressed.connect(func():
			Droid.media_key(code)
			if code == 85:
				_own_music_on())
		h.add_child(b)
	return h


func _own_music_on() -> void:
	if own_music:
		return
	own_music = true
	if music != null:
		music.on = false
	_save_settings()
	if menu != null and menu.modal_kind == "set" and menu.modal != null and is_instance_valid(menu.modal):
		menu.show_modal("set")
var shadows_on := true
var pc_plus := true       # Settings > PC extras
var web: WebNet           # cross-play with the browser version (a room code)
var web_lbl: Label
var web_code: LineEdit
var web_join_b: Button
var web_leave_b: Button
var web_host_b: Button
var web_start_b: Button
var hd_on := true         # Settings > Finished models
var look := "vivid"
var ao_on := true
var gi_on := false      # (pc116) Settings > Bounced light (SDFGI), Ultra only, off by default; (pc117) only read from old settings
var light_mode := "baked"   # (pc117) Settings > Bounced light: off | baked (VoxelGI, baked at load) | live (SDFGI)
var fog_on := false         # (pc117; pc119: removed, the owner: "it doesn't look good") always off
var ssr_on := true          # (pc117) Settings > Screen reflections (Ultra)
var marks_on := true        # (pc117) Settings > Tyre marks
var grade_on := true        # (pc117) Settings > Film grade
var baked_gi: VoxelGI = null
var sharpen_on := true
var mblur_on := false   # Settings > Motion blur
var dof_on := true      # Settings > Background blur (toy tracks, Ultra)
var mb_fx := 0.0
var scenery := 1          # 0 near, 1 normal, 2 far
var fps_counter := false
var fps_lbl: Label = null
var _fps_t := 0.0
var snd_level := 1.0
var cam_far := false
var cam_fp := false       # first person: from the driver's seat (Settings > Camera)
var cam_d := 100
var lb: Node = null            # scripts/lb.gd: world leaderboards and usernames
var curs := 70              # Settings > Controller cursor speed, % (web v209 CFG.curs: 70 by default, the old speed was too fast)
var shake_on := true
var fs_on := true         # full screen (saved; F11 switches too)


var sfx_vol := 1.0


func _set_rows(rows: Array) -> Control:
	var v := menu.vbox(0)
	# (a phone: Settings is drawn at a smaller scale, so the words go up a little to stay readable, and the rows sit closer)
	var small: bool = menu.small_sheet()
	for r in rows:
		if r == null:
			continue
		var h := menu.hbox(16 if small else 20)
		var tv := menu.vbox(1 if small else 2)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(menu.label(String(r[0]), menu.f_bold, 17.0 if small else 16.0, Color("#fff4dc")))
		tv.add_child(menu.para(String(r[1]), 14.0 if small else 13.0, Color("#c2a58c"), 520.0 if small else 420.0))
		h.add_child(tv)
		var key: String = r[2]
		var sg: Control
		if r[3] is Dictionary:
			# a slider, as on the web (volume, music volume, camera distance, resolution)
			var sp: Dictionary = r[3]
			var mul := float(sp["mul"])
			sg = menu.slider(float(sp["lo"]), float(sp["hi"]), float(sp["step"]), roundf(float(r[4]) / mul), String(sp["fmt"]), func(v): _apply_setting(key, str(float(v) * mul)))
		else:
			sg = menu.seg("set_" + key, r[3], String(r[4]), func(val): _apply_setting(key, String(val)), 16.0 if small else 15.0, 6.0 if small else 8.0)
		sg.custom_minimum_size.x = menu.z(340 if small else 330)
		sg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(sg)
		var mg := MarginContainer.new()
		mg.add_theme_constant_override("margin_top", menu.zi(6 if small else 10))
		mg.add_theme_constant_override("margin_bottom", menu.zi(6 if small else 10))
		mg.add_child(h)
		v.add_child(mg)
	return v


func _apply_setting(key: String, val: String) -> void:
	if key.begins_with("dev_"):
		_dev_set(key.substr(4), val)
		return
	match key:
		"q":
			quality = int(val)
			_apply_quality()
		"fps":
			fps_cap = int(val)
			_apply_fps()
		"steady2":
			steady2 = val == "1"
			Droid.steady_2d(self, steady2)
		"res":
			res_scale = float(val)
			_apply_res()
		"fs":
			var want := val == "1"
			var is_fs := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
			if want != is_fs:
				_toggle_fullscreen()
			else:
				_fit_window(false)
		"snd":
			sfx_vol = snd_level if val == "1" else 0.0
			_apply_volume()
		"vol":
			snd_level = float(val)
			if sfx_vol > 0.01:
				sfx_vol = snd_level
			_apply_volume()
		"shadows":
			shadows_on = val == "1"
			_apply_quality()
		"pcx":
			pc_plus = val == "1"
			_apply_quality()
		"hd":
			hd_on = val == "1"
		"ao":
			ao_on = val == "1"
			_apply_quality()
		"gi":
			light_mode = val
			_apply_quality()
		"fog":
			fog_on = val == "1"
			_apply_quality()
		"ssr":
			ssr_on = val == "1"
			_apply_quality()
		"marks":
			marks_on = val == "1"
			if fx != null:
				fx.marks_on = marks_on
		"grade":
			grade_on = val == "1"
			_apply_quality()
		"sharp":
			sharpen_on = val == "1"
			_apply_res()
		"mblur":
			mblur_on = val == "1"
		"dof":
			dof_on = val == "1"
			_toy_dof()
		"scenery":
			scenery = int(val)
		"look":
			look = val
		"fpsc":
			fps_counter = val == "1"
		"stats":
			KartBuilder.stats_on = val == "1"
			menu.stats_on = KartBuilder.stats_on
		"units":
			hud.kmh = val == "kmh"
		"cam":
			cam_far = val == "far"
			cam_fp = val == "fp"
		"camd":
			cam_d = int(round(float(val)))
		"curs":
			curs = int(round(float(val)))
		"shake":
			shake_on = val == "1"
		"ghost":
			ghost_on = val == "1"
		"music":
			music_on = val == "1"
			if music != null:
				music.on = music_on and not own_music
		"own":
			own_music = val == "1"
			if music != null:
				music.on = music_on and not own_music
		"mvol":
			music_level = float(val)
			if music != null:
				music.level = music_level
	_save_settings()


func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, sfx_vol)))
	AudioServer.set_bus_mute(0, sfx_vol < 0.01)


## Ultra: everything; High: no ambient occlusion, shorter shadows; Low: no shadows, glow or ambient occlusion
func _apply_quality() -> void:
	var vp := get_viewport()
	# PC extras (Ultra on a computer): a step past the web's Ultra, drawing only. Shadows reach more than twice
	# as far in four cascades, so the hills and buildings in the distance are shaded too and the ones up close
	# are crisper, with edges that soften the further a shadow falls from what casts it (like real sunlight);
	# a little light bounces between nearby surfaces; textures stay sharp at a glance along the road; and glossy
	# paint reflects a finer sky. Off is the web's Ultra exactly.
	var plus := pc_plus and quality >= 2 and not is_phone
	vp.anisotropic_filtering_level = Viewport.ANISOTROPY_16X if plus else (Viewport.ANISOTROPY_4X if Droid.on() else Viewport.ANISOTROPY_8X)
	if env == null or sun == null:
		return
	env.ssao_enabled = quality >= 2 and not is_phone and ao_on
	if view != null:
		view.set_contact(not env.ssao_enabled)
	env.glow_enabled = quality >= 1 or not is_phone
	# (2026-11-16) SSIL off for good: a friend of the owner's on Ultra saw the picture break into spreading black squares (bad values
	# from the screen-space effects, spread by the glow); Fast, with no SSIL or SSAO, was "fixed for the most part"
	env.ssil_enabled = false
	# (pc116) bounced light: SDFGI round the camera, six cascades from 2-unit cells (reaches across a toy room)
	var ultra := quality >= 2 and not is_phone
	var gi := light_mode == "live" and ultra
	# (pc117) the baked bounce light, fog and light rays, screen reflections, the film grade
	if baked_gi != null and is_instance_valid(baked_gi):
		baked_gi.visible = light_mode == "baked" and ultra
	if T != null:
		HdLook.fog(env, T, false)   # (pc119) no fog
		HdLook.ssr(env, ssr_on and ultra)
		HdLook.grade(post_mat, T, grade_on)
	if env.sdfgi_enabled != gi:
		env.sdfgi_enabled = gi
	if gi:
		env.sdfgi_use_occlusion = true
		env.sdfgi_min_cell_size = 2.0
		env.sdfgi_cascades = 6
		env.sdfgi_energy = 1.0
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.55
	env.ssil_sharpness = 0.98
	env.ssil_normal_rejection = 1.0
	if env.sky != null:
		# (the phone's Ultra too: the sky is worked out once, so the finer reflections in glossy paint cost nothing per frame)
		var rs := Sky.RADIANCE_SIZE_256 if plus or (is_phone and quality >= 2) else Sky.RADIANCE_SIZE_64
		if env.sky.radiance_size != rs:
			env.sky.radiance_size = rs
	sun.shadow_enabled = quality >= 1 and shadows_on
	if plus:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_max_distance = 700.0
		sun.directional_shadow_split_1 = 0.05
		sun.directional_shadow_split_2 = 0.14
		sun.directional_shadow_split_3 = 0.38
		sun.directional_shadow_blend_splits = true
		sun.directional_shadow_fade_start = 0.8
		sun.light_angular_distance = 0.25
		sun.shadow_blur = 1.0
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		sun.directional_shadow_max_distance = 300.0 if quality >= 2 else 200.0
		sun.directional_shadow_blend_splits = false
		sun.directional_shadow_fade_start = 0.9
		if is_phone or OS.get_environment("CR_LODS") != "":
			# the phone: the first 24 m (the karts round the camera) get a shadow of their own, sharp enough to have
			# the car's shape; one shadow over the whole 300 m drew each car's as a dark smudge
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_split_1 = 0.08
			sun.directional_shadow_blend_splits = true
			if Droid.on() and quality < 2:   # (the same first 24 m; beyond 120 m the shadows cost an Android tablet more than they show)
				sun.directional_shadow_max_distance = 120.0
				sun.directional_shadow_split_1 = 0.2
		sun.light_angular_distance = 0.0
		sun.shadow_blur = 1.2
	_toy_sun()
	_phone_light()
	vp.msaa_3d = _msaa()


## The phone's stand-in for the PC's bounced light, free on the frame rate: on its Ultra (with "Bounced light" on) the
## fill light takes on a quarter of the ground's colour, so shade picks up the colour round it as it does on the PC.
## (2026-12-04, the owner: "don't sacrifice performance either": the phone's own ambient occlusion pass, an extra fill
## light and soft sun shadows were tried and taken out again, each costing frames on a phone already short of 120)
var _amb_base := Color(1, 1, 1)
var _amb_ground := Color(1, 1, 1)
var _amb_e_base := 1.0
const PHONE_FILL := 1.5


func _phone_light() -> void:
	if env == null or not is_phone:
		return
	var on := quality >= 2 and light_mode != "off"
	var tinted := _amb_base.lerp(_amb_ground, 0.25)
	if env.ambient_light_color.is_equal_approx(_amb_base) or env.ambient_light_color.is_equal_approx(tinted):   # (not while the Sandbox clock has it)
		env.ambient_light_color = tinted if on else _amb_base
		# and stronger, standing in for the light the PC's bounce throws into the shade (lit faces barely change)
		env.ambient_light_energy = _amb_e_base * (PHONE_FILL if on else 1.0)


## A toy track's room: the walls and the ceiling keep the sun out, so the sun's shadows have to reach right across the
## room (four ranges, the nearest still sharp round the karts) instead of a few hundred units round the camera, and
## they stay on at every graphics setting: without them the whole room would stand in full sun.
func _toy_sun() -> void:
	if not toy_room_on or sun == null:
		return
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = toy_room.size.length() * 1.05
	sun.directional_shadow_split_1 = 0.07
	sun.directional_shadow_split_2 = 0.2
	sun.directional_shadow_split_3 = 0.5
	if is_phone or OS.get_environment("CR_LODS") != "":
		# (phone: two ranges, not four. Each range draws the room again for its shadows: on Bedroom Blitz that was 2.2
		# million triangles a frame for the shadows alone (the owner's "What costs what", 2026-12-05). The near range still
		# covers the karts sharply)
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_split_1 = 0.16
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.95
	_toy_dof()


## Background blur on toy tracks (web v165, Ultra): things far across the room go soft, as in a close-up photograph of a
## miniature; everything within a few seconds' drive stays sharp. Settings > Graphics > Background blur.
func _toy_dof() -> void:
	if cam == null:
		return
	if T != null and T.toy and dof_on and quality >= 2:
		var ca := CameraAttributesPractical.new()
		ca.dof_blur_far_enabled = true
		ca.dof_blur_far_distance = 420.0
		ca.dof_blur_far_transition = 1800.0
		ca.dof_blur_amount = 0.055
		cam.attributes = ca
	else:
		cam.attributes = null


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("gfx", "quality", quality)
	cf.set_value("gfx", "fps", fps_cap)
	cf.set_value("gfx", "phone2", true)
	cf.set_value("gfx", "phone3", true)
	cf.set_value("gfx", "droid2", true)
	cf.set_value("gfx", "res", res_scale)
	cf.set_value("snd", "vol", sfx_vol)
	cf.set_value("snd", "level", snd_level)
	for k2 in ["shadows_on", "pc_plus", "hd_on", "ao_on", "light_mode", "ssr_on", "marks_on", "grade_on", "sharpen_on", "mblur_on", "dof_on", "scenery", "fps_counter", "cam_far", "cam_fp", "cam_d", "curs", "shake_on", "ghost_on", "item_set", "music_on", "own_music", "music_level", "look", "fs_on", "net_name", "steady2"]:
		cf.set_value("opt", k2, get(k2))
	cf.set_value("opt", "stats_on", KartBuilder.stats_on)
	Keys.save_to(cf)
	cf.set_value("opt", "kmh", hud.kmh if hud != null else false)
	for k in sel:
		cf.set_value("menu", k, sel[k])
	cf.set_value("menu", "map", map_id)
	cf.save("user://settings.cfg")


var settings_loaded := false
var opt_kmh := false


func _load_settings() -> void:
	_dev_load()   # (web patch 68: the developer options keep their own file)
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") != OK:
		Keys.load_from(null)
		return
	Keys.load_from(cf)
	settings_loaded = true
	quality = int(cf.get_value("gfx", "quality", quality))
	fps_cap = int(cf.get_value("gfx", "fps", fps_cap))
	res_scale = float(cf.get_value("gfx", "res", res_scale))
	# a phone that saved the old defaults (the lowest quality, 67%, 60 fps): its tier's, once; a choice made after that is kept
	if is_phone and not cf.has_section_key("gfx", "phone2"):
		var pd := phone_defaults()
		if quality == 0:
			quality = int(pd[0])
		if res_scale < 0.7:
			res_scale = float(pd[1])
		if fps_cap == 60:
			fps_cap = int(pd[2])
	# (droid2) Android before the picture was drawn smaller than a very sharp screen: every setting it had was found, by the game or by its
	# test, while races ran at half the speed they do now, so they start again once
	if Droid.on() and not cf.has_section_key("gfx", "droid2"):
		var dd := phone_defaults()
		quality = int(dd[0])
		res_scale = float(dd[1])
		fps_cap = int(dd[2])
	# (phone3) the phone's 120 default became Auto (120, and 60 once it warms up); 144 is gone on a phone
	if is_phone and not cf.has_section_key("gfx", "phone3") and (fps_cap == 120 or fps_cap > 120):
		fps_cap = 0
	sfx_vol = float(cf.get_value("snd", "vol", 1.0))
	snd_level = float(cf.get_value("snd", "level", 1.0))
	for k2 in ["shadows_on", "pc_plus", "hd_on", "ao_on", "light_mode", "ssr_on", "marks_on", "grade_on", "sharpen_on", "mblur_on", "dof_on", "scenery", "fps_counter", "cam_far", "cam_fp", "cam_d", "curs", "shake_on", "ghost_on", "item_set", "music_on", "own_music", "music_level", "look", "fs_on", "net_name", "steady2"]:
		var vv = cf.get_value("opt", k2, get(k2))
		if typeof(vv) == typeof(get(k2)):
			set(k2, vv)
	KartBuilder.stats_on = bool(cf.get_value("opt", "stats_on", true))
	if bool(cf.get_value("opt", "gi_on", false)) and not cf.has_section_key("opt", "light_mode"):
		light_mode = "live"   # (pc117) pc116's Bounced light "On"
	opt_kmh = bool(cf.get_value("opt", "kmh", false))
	for k in ["mode", "cls", "ri", "cup"]:
		sel[k] = cf.get_value("menu", k, sel[k])
	for k in ["players", "p2_ri", "p2_pad", "p2_guid", "p2_build"]:   # (pc120: split screen's choices)
		if cf.has_section_key("menu", k):
			sel[k] = cf.get_value("menu", k)
	var fv = cf.get_value("menu", "favs", {})
	if fv is Dictionary:
		sel["favs"] = fv
	var bb = cf.get_value("menu", "build", {})
	if bb is Dictionary:
		# (web patch 70) the UNLOCK code lasts one session: a style picked only under it goes back to the free default
		var stv = bb.get("st")
		if stv is Dictionary and not Ach.cheat:
			var S := preload("res://scripts/style.gd")
			for sl in (stv as Dictionary).keys():
				if S.SLOTS.has(sl) and not S.is_owned(String(sl), int(stv[sl])):
					stv[sl] = 0
		sel["build"] = bb
	var mid := String(cf.get_value("menu", "map", ""))
	if mid != "" and map_id == "" and OS.get_environment("CR_MAP") == "":
		map_id = mid


func _menu_refresh(note := "") -> void:
	if btn_start_net != null and is_instance_valid(btn_start_net):
		btn_start_net.visible = net_role == "host"
		btn_start_net.text = "Start the online race (%d player%s)" % [net_peers.size() + 1, "" if net_peers.is_empty() else "s"]
	if btn_leave_net != null and is_instance_valid(btn_leave_net):
		btn_leave_net.visible = net_role != ""
	if lbl_menu == null or not is_instance_valid(lbl_menu):
		return
	var t := "Everyone plays on the PC version. One player hosts; the others type the host's address and join. The host picks the track (Choose driver, then the track) and starts the race here."
	if net_role == "host":
		t = "Hosting on %s. Friends on the PC version join with your address%s\n%d joined so far." % [String(_map_info(map_id).get("name", map_id)), net_addr, net_peers.size()]
	elif net_role == "client":
		t = "Connected. Waiting for the host to start the race." if net_ready else "Connecting..."
	if note != "":
		t = note
	lbl_menu.text = t


func _menu_race() -> void:
	_net_close()
	_start_race({})


func _menu_leave() -> void:
	_net_close()
	_menu_refresh("")


func _menu_host() -> void:
	if net_role == "host":
		return
	_bb_no_net()
	_net_close()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(NET_PORT, 7) != OK:
		_menu_refresh("Could not open port %d. Is another copy of the game already hosting?" % NET_PORT)
		return
	multiplayer.multiplayer_peer = peer
	net_role = "host"
	net_peers.clear()
	var ips := PackedStringArray()
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			ips.append(ip)
	net_addr = ":\nsame Wi-Fi or network: %s" % ("  or  ".join(ips) if not ips.is_empty() else "(no network found)")
	_menu_refresh()
	if not auto_drive and upnp_thread == null:
		upnp_thread = Thread.new()
		upnp_thread.start(_upnp_work)


## asks the router to pass the game's port through, so friends elsewhere can join with the public address
func _upnp_work() -> void:
	var u := UPNP.new()
	var ext := ""
	if u.discover(2000, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS and u.get_gateway() != null and u.get_gateway().is_valid_gateway():
		if u.add_port_mapping(NET_PORT, NET_PORT, "Crust Rush", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS:
			ext = u.query_external_address()
	_upnp_done.call_deferred(ext)


func _upnp_done(ext: String) -> void:
	upnp_thread.wait_to_finish()
	upnp_thread = null
	if net_role != "host":
		return
	if ext != "":
		net_addr += "\nover the internet: %s" % ext
	else:
		net_addr += "\nover the internet: your router did not open the port by itself (forward UDP %d to this PC)" % NET_PORT
	if state == "menu":
		_menu_refresh()


func _menu_join() -> void:
	var ip := ip_edit.text.strip_edges()
	if ip == "":
		_menu_refresh("Type the host's address first (they see it after choosing Host an online race)")
		return
	_bb_no_net()   # (after the address is read: leaving the arena rebuilds this sheet)
	_net_close()
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(ip, NET_PORT) != OK:
		_menu_refresh("That address did not work: %s" % ip)
		return
	multiplayer.multiplayer_peer = peer
	net_role = "client"
	net_addr_last = ip
	_menu_refresh("Connecting to %s..." % ip)


func _net_close() -> void:
	if net_role != "":
		var mp := multiplayer.multiplayer_peer
		if mp != null:
			mp.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	net_role = ""
	net_ready = false
	net_peers.clear()
	net_out.clear()


func _on_peer_in(id: int) -> void:
	NetLog.ev("join", id)
	if net_role == "host":
		net_peers.append(id)
		if state == "menu":
			_menu_refresh()


func _on_peer_out(id: int) -> void:
	NetLog.ev("leave", id)
	if net_role != "host":
		return
	net_peers.erase(id)
	net_prefs.erase(id)
	if race != null:
		for k in race.karts:
			if k.peer == id:      # the computer takes over a kart whose driver left
				k.peer = 0
				k.remote = false
				k.ai["auto"] = true
	if state == "menu":
		_menu_refresh()


func _on_connected() -> void:
	net_ready = true
	# tell the host which driver and kart we picked
	# (our name rides in the build: an older host ignores it, so the call stays the same)
	var pb: Dictionary = _my_build().duplicate()
	pb["nm"] = _web_name()
	_net_pref.rpc_id(1, int(sel["ri"]), pb)
	if state == "menu":
		_menu_refresh("Connected. Waiting for the host to start the race.")


func _on_failed() -> void:
	_net_close()
	_menu_refresh("Could not reach that address. Check it, and that the host has chosen Host an online race.")


func _on_server_gone() -> void:
	NetLog.ev("host-left", 0)
	_to_menu("The host left the race.")


func _net_start() -> void:
	if net_role != "host":
		return
	if T != null and T.battle:
		# never an online race on the Balloon Battle arena (it is off line only): the first track instead
		var ft := _first_track()
		if ft == "" or not load_map(ft):
			return
	var peers: Array = [1]
	peers.append_array(net_peers)
	var pri := int(sel["ri"])
	var cfg := Race.new().make_cfg(roster, pri, peers, int(randi() & 0x7fffffff) + 1, String(sel["cls"]), _my_build(), net_prefs)
	Race.trim_cpus(cfg, _cpu_count())
	# every player's own name goes with the race, so the standings and results show it (web k.netName)
	for sl in cfg["slots"]:
		var pid := int((sl as Dictionary)["peer"])
		if pid == 1:
			sl["name"] = _web_name()
		elif pid != 0:
			sl["name"] = String((net_prefs.get(pid, {}) as Dictionary).get("nm", ""))
	cfg["ni"] = all_items_off()   # (web v209: a race without items is the host's choice)
	cfg["map"] = map_id
	if String(sel.get("mode", "")) == "lss" and gp.is_empty():
		cfg["mode"] = "lss"
	_net_begin.rpc(cfg)
	_start_race(cfg)


# ---------------------------------------------------------------- watching the race (web spectating)
## After you finish an online race (or are knocked out of Last Slice Standing) while others still race: the standings
## so far with "Watch the race", then the spectator view. Pick the racer (‹ ›, left/right, A/D, the bumpers), change
## camera (Camera, C, Y or X): chase, track cameras (tall posts round the course; the nearest follows the racer and
## zooms in) and a blimp view high above and behind; back to the standings (Results, Esc, B). Only the progress bar
## stays on screen. Watching changes nothing in the race.
const SPEC_MODES := ["Chase camera", "Track cameras", "Blimp view"]
var spec_on := false
var spec_mode := 0
var spec_kart: Kart = null
var spec_tv: Array = []
var spec_tv_i := -1
var spec_lk := Vector3.ZERO
var spec_bp := Vector3.ZERO
var spec_snap := true
var spec_fov := 58.0
var spec_bar: PanelContainer = null
var spec_res_btn: Button = null   # its Results button ("Skip to results" in a Balloon Battle)
var spec_lab: Array = []          # the camera's name, the racer's name, place and lap
var spec_lab_t := 0.0
var live_open := false            # the standings so far are up (while the others still race)
var live_rows: VBoxContainer = null
var live_t := 0.0


func _cam_kart() -> Kart:
	if spec_on and spec_kart != null:
		return spec_kart
	if spec_k != null and kart.elim:
		return spec_k
	return kart


func _spec_reset() -> void:
	if spec_on:
		_spec_exit(false)
	spec_on = false
	spec_kart = null
	spec_tv = []
	live_open = false
	if hud != null:
		hud.spectating = false


func _spec_online() -> bool:
	return net_role != "" or web.racing() or (race != null and (race.mode == "lss" or race.mode == "bb"))


func _spec_can_watch() -> bool:
	if race == null or kart == null or state != "race" or not _spec_online() or not (kart.finished or kart.elim):
		return false
	for k in race.karts:
		if k != kart and not k.finished and not k.elim:
			return true
	return false


## the racers to watch: friends still racing first (everyone still in, in Last Slice), then the rest, by place
func _spec_targets() -> Array:
	var st: Array = race.standings()
	var out: Array = []
	for k in st:
		if k != kart and _spec_live(k):
			out.append(k)
	for k in st:
		if k != kart and not _spec_live(k) and not k.elim:
			out.append(k)
	return out


func _spec_live(k: Kart) -> bool:
	return not k.finished and not k.elim and (k.peer != 0 or k.remote or k.web or race.mode == "lss" or race.mode == "bb")   # (a driver still in a battle can be watched)


func _spec_tick(dt: float) -> void:
	if spec_on:
		if state != "race" or _spec_targets().is_empty():
			_spec_exit(false)
		else:
			if spec_kart == null or spec_kart.elim:
				_spec_set(0)
			spec_lab_t -= dt
			if spec_lab_t <= 0.0:
				_spec_label()
		return
	if race != null and race.mode == "bb":
		return   # a battle has no standings-so-far sheet: out, 1.6 s on the spot, then straight to watching (_bb_watch)
	var can := _spec_can_watch()
	if can and not live_open and not panel_results.visible and not panel_pause.visible:
		_live_show()
	elif live_open and not can:
		live_open = false
		if state == "race":
			panel_results.visible = false
	elif live_open:
		live_t -= dt
		if live_t <= 0.0:
			live_t = 0.5
			_live_rows()


## the standings so far, with "Watch the race" (web renderResultsNet while others still race)
func _live_show() -> void:
	live_open = true
	var v := _sheet(panel_results, 520.0, 10.0)
	var me_place: int = race.standings().find(kart) + 1
	var title := ("You’re out · %s" % _ordinal(me_place)) if kart.elim else ("%s place!" % _ordinal(me_place))
	v.add_child(menu.label(title, menu.f_disp, 48.0, Color("#f7c948"), Color("#7d1d0e"), Vector2(0, 4)))
	v.add_child(menu.label("%s · the others are still racing" % String(_map_info(map_id).get("name", map_id)), menu.f_semi, 15.0, Color("#c2a58c")))
	live_rows = menu.vbox(5)
	v.add_child(live_rows)
	_live_rows()
	var w := menu.button("Watch the race  ›", "cta", 20.0, Vector4(16, 12, 16, 12))
	w.pressed.connect(_spec_enter)
	v.add_child(w)
	if net_role != "" or web.racing():
		var nb := menu.button("Network log", "ghost", 14.0, Vector4(12, 8, 12, 8))
		nb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		nb.pressed.connect(func():
			menu.netlog_back = ""
			menu.visible = true
			menu.show_modal("netlog"))
		v.add_child(nb)
	panel_results.visible = true
	w.grab_focus.call_deferred()


func _live_rows() -> void:
	if live_rows == null or not is_instance_valid(live_rows):
		return
	for c in live_rows.get_children():
		c.queue_free()
	var st: Array = race.standings()
	for i in st.size():
		var k: Kart = st[i]
		var rt := ""
		if k.elim:
			rt = "out at " + _mmss(k.finish_time)
		elif k.finished:
			rt = ("~" if k.est else "") + _fmt(k.finish_time)
		else:
			rt = "racing · " + _lap_of(k)
		live_rows.add_child(_result_row(i + 1, k, rt, ""))


func _spec_enter() -> void:
	if split_live:
		return   # (split screen: each half stays on its own kart)
	if not _spec_can_watch():
		return
	spec_on = true
	live_open = false
	panel_results.visible = false
	hud.spectating = true
	_spec_bar_build()
	spec_bar.visible = true
	var in_bb: bool = race.mode == "bb"
	if in_bb and spec_mode == 1:
		spec_mode = 0   # no "Track cameras" in a battle: they stand round a lap, the arena has none (web specEnter)
	if spec_res_btn != null and is_instance_valid(spec_res_btn):
		spec_res_btn.text = "Skip to results" if in_bb else "Results"   # (web bbSpecBtn)
	_spec_set(0)


func _spec_set(i: int) -> void:
	var L := _spec_targets()
	if L.is_empty():
		_spec_exit()
		return
	spec_kart = L[posmod(i, L.size())]
	hud.spec_k = spec_kart
	spec_snap = true
	cam_snap = true
	spec_tv_i = -1
	_spec_label()


func _spec_next(d: int) -> void:
	var L := _spec_targets()
	var cur := L.find(spec_kart)
	_spec_set((0 if cur < 0 else cur) + d)


func _spec_cam() -> void:
	spec_mode = (spec_mode + 1) % SPEC_MODES.size()
	if race != null and race.mode == "bb" and spec_mode == 1:
		spec_mode = 2   # chase and blimp only in a battle (web specCam)
	spec_snap = true
	cam_snap = true
	spec_tv_i = -1
	_spec_label()


func _spec_exit(to_results := true) -> void:
	if not spec_on:
		return
	if race != null and race.mode == "bb":
		# a battle still on: the rest of it is played out at once, then the results come by themselves (web specExit -> bbSkip)
		if to_results and state == "race" and race.bb.skip_on():
			return
		# the round is over: the camera stays on whoever was being watched until the results come (your own kart is
		# parked far off the table)
		if kart != null and kart.elim:
			spec_k = spec_kart if (spec_kart != null and not spec_kart.elim) else race.standings()[0]
	spec_on = false
	spec_kart = null
	cam_snap = true
	if hud != null:
		hud.spectating = false
		hud.spec_k = null
	if spec_bar != null:
		spec_bar.visible = false
	if to_results and _spec_can_watch():
		_live_show()


func _spec_label() -> void:
	spec_lab_t = 0.4
	var k := spec_kart
	if k == null or spec_lab.size() < 3:
		return
	var pl: int = race.standings().find(k) + 1
	(spec_lab[0] as Label).text = String(SPEC_MODES[spec_mode]).to_upper()
	(spec_lab[1] as Label).text = k.shown_name() + ("" if (k.peer != 0 or k.remote or k.web) else " (CPU)")
	var info := "%s place · " % _ordinal(pl)
	if race.mode == "bb":
		info = race.bb.spec_info(k)   # balloons and points, not a lap (web bbSpecInfo)
	elif k.finished:
		info += "finished" if k.est else "finished %s" % _fmt(k.finish_time)
	else:
		info += _lap_of(k)
	(spec_lab[2] as Label).text = info


## the bar at the bottom: ‹ who › · Camera · Results (web #specBar)
func _spec_bar_build() -> void:
	if spec_bar != null and is_instance_valid(spec_bar):
		return
	spec_bar = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(22.0 / 255.0, 14.0 / 255.0, 9.0 / 255.0, 0.82)
	sb.set_corner_radius_all(menu.zi(18))
	sb.set_content_margin_all(menu.z(8))
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = menu.zi(12)
	spec_bar.add_theme_stylebox_override("panel", sb)
	spec_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	spec_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	spec_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	spec_bar.offset_bottom = -menu.z(14)
	var row := menu.hbox(8)
	spec_bar.add_child(row)
	var mk := func(text: String, f: Callable, wide := false) -> Button:
		var b := menu.button(text, "ghost", 16.0 if not wide else 14.0, Vector4(12, 10, 12, 10) if wide else Vector4(14, 10, 14, 10))
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(f)
		row.add_child(b)
		return b
	mk.call("‹", _spec_next.bind(-1))
	var who := VBoxContainer.new()
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	who.custom_minimum_size.x = menu.z(190)
	who.add_theme_constant_override("separation", 0)
	spec_lab = []
	for spec in [[menu.f_bold, 10.0, Color("#ffd24a")], [menu.f_disp, 17.0, Color("#fff4dc")], [menu.f_semi, 12.0, Color(1, 0.957, 0.863, 0.8)]]:
		var l := menu.label("", spec[0], spec[1], spec[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		who.add_child(l)
		spec_lab.append(l)
	row.add_child(who)
	mk.call("›", _spec_next.bind(1))
	mk.call("Camera", _spec_cam, true)
	spec_res_btn = mk.call("Results", _spec_exit.bind(true), true)
	panel_results.get_parent().add_child(spec_bar)
	spec_bar.visible = false


## keys and the controller while watching (web: left/right or the bumpers, Y or X, B)
func _spec_input(ev: InputEvent) -> bool:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		match (ev as InputEventKey).physical_keycode:
			KEY_LEFT, KEY_A:
				_spec_next(-1)
			KEY_RIGHT, KEY_D:
				_spec_next(1)
			KEY_C, KEY_V, KEY_TAB:
				_spec_cam()
			KEY_ESCAPE, KEY_BACKSPACE:
				_spec_exit(true)
			_:
				return false
		return true
	if ev is InputEventJoypadButton and ev.pressed:
		match (ev as InputEventJoypadButton).button_index:
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_LEFT_SHOULDER:
				_spec_next(-1)
			JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_RIGHT_SHOULDER:
				_spec_next(1)
			JOY_BUTTON_Y, JOY_BUTTON_X:
				_spec_cam()
			JOY_BUTTON_B, JOY_BUTTON_START:
				_spec_exit(true)
			_:
				return false
		return true
	if ev is InputEventJoypadMotion and (ev as InputEventJoypadMotion).axis == JOY_AXIS_LEFT_X:
		var d := Menu.fresh_axis(ev as InputEventJoypadMotion)
		if d != 0:
			_spec_next(d)
		return true
	return false


## first person (Settings > Camera, web fpCam): the camera sits in the driver's head and looks where the kart points
## (where it is going while it spins out); the driver is hidden so you see the bonnet and the wheels. Your own kart
## only, not while watching others
var _fp_hid: Node3D = null


func _fp_camera(k: Kart, j1: float, j2: float) -> void:
	var v: Dictionary = view.views.get(k, {})
	var on := cam_fp and k == kart and not spec_on and state != "menu" and not v.is_empty()
	var drv: Node3D = null
	if on:
		if not v.has("fp_drv"):
			v["fp_drv"] = (v["model"] as Node3D).find_child("driver", true, false) if v.get("model") is Node3D else null
		drv = v["fp_drv"] as Node3D
	if _fp_hid != null and is_instance_valid(_fp_hid) and _fp_hid != drv:
		_fp_hid.visible = true
		_fp_hid = null
	if not on:
		return
	var tilt: Node3D = v["tilt"]
	var txf := tilt.global_transform
	if not v.has("fp_eye"):
		# the driver's head in the kart's own space: near the top of the driver, a little forward of their middle
		var eye := Vector3(0.0, float(v.get("top", 7.0)) * 0.8, 0.0)
		if drv != null:
			var bb := AABB()
			var first := true
			var inv := txf.affine_inverse()
			for m in drv.find_children("*", "MeshInstance3D", true, false) + ([drv] if drv is MeshInstance3D else []):
				var mi := m as MeshInstance3D
				if mi.mesh == null:
					continue
				var ab: AABB = (inv * mi.global_transform) * mi.mesh.get_aabb()
				bb = ab if first else bb.merge(ab)
				first = false
			if not first:
				eye = Vector3(bb.position.x + bb.size.x * 0.62 + 0.4, bb.position.y + bb.size.y * 0.84, 0.0)
		# a closed car (the driver sits under a roof): just over the roof, so the view isn't the inside of the cabin
		eye.y = maxf(eye.y, float(v.get("top", 7.0)) * 0.97)
		v["fp_eye"] = eye
	if drv != null:
		drv.visible = false
		_fp_hid = drv
	var e: Vector3 = v["fp_eye"]
	var lb := look_back and state == "race"
	var pos := txf * e
	var up := txf.basis.y.normalized()
	var tgt := txf * (e + Vector3(-40.0 if lb else 40.0, -2.2, 0.0))
	if k.spin > 0.0:
		var a := float(v.get("rma", k.ma))
		var d := -40.0 if lb else 40.0
		tgt = Vector3(pos.x + cos(a) * d, pos.y - 2.0, pos.z + sin(a) * d)
		up = Vector3.UP
	cam.global_position = pos + Vector3(j1 * 0.08, j2 * 0.08, 0.0)
	if cam.global_position.distance_to(tgt) > 0.1:
		cam.look_at(tgt, up)


## the track cameras and the blimp (the chase camera is the usual one); runs after it and takes over
func _spec_camera(dt: float, kx: float, ky: float, kz: float, kma: float) -> void:
	var sn := spec_snap
	spec_snap = false
	if spec_mode == 1:
		if spec_tv.is_empty():
			var n := 14
			for i in n:
				var q: int = int(floor(i * T.N / float(n)))
				var sd := 1.0 if i % 2 == 1 else -1.0
				var px: float = T.px[q] + T.nx[q] * sd * (T.WALLD + 46.0)
				var py: float = T.py[q] + T.ny[q] * sd * (T.WALLD + 46.0)
				spec_tv.append(Vector3(px, maxf(T.ground(px, py), T.ground(T.px[q], T.py[q])) + 60.0, py))
		var best := 0
		var bd := 1e18
		for i in spec_tv.size():
			var c: Vector3 = spec_tv[i]
			var d := (c.x - kx) ** 2 + (c.z - ky) ** 2
			if d < bd:
				bd = d
				best = i
		var cut := sn or spec_tv_i < 0
		if not cut and best != spec_tv_i:
			var cc: Vector3 = spec_tv[spec_tv_i]
			if bd < ((cc.x - kx) ** 2 + (cc.z - ky) ** 2) * 0.6:
				cut = true
		if cut:
			spec_tv_i = best
		var c2: Vector3 = spec_tv[spec_tv_i]
		var tgt := Vector3(kx, kz + 4.0, ky)
		spec_lk = tgt if cut else spec_lk.lerp(tgt, 1.0 - exp(-9.0 * dt))
		cam.global_position = c2
		cam.look_at(spec_lk, Vector3.UP)
		var dd := c2.distance_to(Vector3(kx, kz, ky))
		var fov := clampf(2.0 * atan(34.0 / maxf(1.0, dd)) * 180.0 / PI, 14.0, 58.0)
		spec_fov = fov if cut else spec_fov + (fov - spec_fov) * minf(1.0, dt * 5.0)
		cam.fov = spec_fov
	elif spec_mode == 2:
		var bx := kx - cos(kma) * 100.0
		var by := ky - sin(kma) * 100.0
		var tgt2 := Vector3(bx, maxf(kz, T.ground(bx, by)) + 160.0, by)
		spec_bp = tgt2 if sn else spec_bp.lerp(tgt2, 1.0 - exp(-2.5 * dt))
		cam.global_position = spec_bp
		cam.look_at(Vector3(kx + cos(kma) * 10.0, kz, ky + sin(kma) * 10.0), Vector3.UP)
		cam.fov = 58.0


## the item, an arrow and the portrait of whoever it hit (web hitToast)
func show_hit_toast(ty: String, vk: Kart) -> void:
	if vk == null or vk == kart or state != "race" or hud == null:
		return
	var key: String = {"pep": "pepperoni", "meat": "meatball", "meat2": "meatball", "lob": "bomb", "olive": "oil", "torp": "torpedo", "twist": "twister", "shroom": "shroom"}.get(ty, ty)
	var acol := Color("#ffe066")
	if Race.ABIL.has(key):
		acol = Color(String(Race.ABIL[key][2]))
	var rc := Color.WHITE
	if vk.ri < T.racers.size():
		rc = Color.html(String((T.racers[vk.ri] as Dictionary)["color"]))
	hud.hit_toast(key, icons.get(key), acol, portraits.get(vk.ri), rc)


## a friend's screen (PC to PC): the host says one of your items or traps got someone
@rpc("authority", "call_remote", "reliable")
func _net_toast(ty: String, vi: int) -> void:
	if net_role == "client" and race != null and vi >= 0 and vi < race.karts.size():
		show_hit_toast(ty, race.karts[vi])


@rpc("authority", "call_remote", "reliable")
func _net_begin(cfg: Dictionary) -> void:
	if net_role == "client":
		_start_race(cfg)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _net_input(steer: float, bits: int) -> void:
	if net_role != "host" or race == null:
		return
	var id := multiplayer.get_remote_sender_id()
	NetLog.got_input(id)
	for k in race.karts:
		if k.peer == id:
			k.net_inp = {"steer": clampf(steer, -1.0, 1.0), "brake": (bits & 1) != 0, "nb": (bits & 2) != 0, "mul": 1.0 if (bits & 4) != 0 else 0.0, "look": (bits & 8) != 0}


## a joined player's chosen driver and kart (checked: only small numbers and a livery id get through)
@rpc("any_peer", "call_remote", "reliable")
func _net_pref(ri: int, build: Dictionary) -> void:
	if net_role != "host":
		return
	var b := {}
	for key in ["b", "w", "g", "p"]:
		if build.has(key) and typeof(build[key]) in [TYPE_INT, TYPE_FLOAT]:
			b[key] = clampi(int(build[key]), 0, 255)
	if build.has("t") and typeof(build["t"]) == TYPE_STRING and String(build["t"]).length() < 40:
		b["t"] = String(build["t"])
	var nm := String(build["nm"]).strip_edges().substr(0, 14) if build.has("nm") and typeof(build["nm"]) == TYPE_STRING else ""
	net_prefs[multiplayer.get_remote_sender_id()] = {"ri": clampi(ri, 0, 7), "build": b if b.size() >= 4 else {}, "nm": nm}


@rpc("any_peer", "call_remote", "reliable")
func _net_item(it: String) -> void:
	if net_role != "host" or race == null or not it in ["fwd", "fwd2", "hold", "hold2", "ability"]:
		return
	var id := multiplayer.get_remote_sender_id()
	for k in race.karts:
		if k.peer == id and k.net_items.size() < 4:
			k.net_items.append(it)


## host: thirty times a second, everything the other screens need to draw the race
func _net_host_tick() -> void:
	net_tick += 1
	if net_peers.is_empty():
		net_out.clear()
		return
	if not net_out.is_empty():
		_net_fx.rpc(net_out.duplicate())
		net_out.clear()
	if net_tick % SNAP_EVERY != 0:
		return
	var ks: Array = []
	for k in race.karts:
		ks.append([k.x, k.y, k.wy, k.a, k.ma, k.speed, k.steer, k.boost, k.spin, k.inv, k.rush, k.z, k.drift, k.tier, k.d_amt,
			(1 if k.air else 0) | (2 if k.glide else 0) | (4 if k.big else 0) | (8 if k.finished else 0) | (16 if k.est else 0) | (32 if k.elim else 0),
			k.item, k.item2, String(k.held.get("it", "")), int(k.held.get("sl", 1)), k.sh_l, k.prog, k.idx, k.place, k.finish_time,
			k.loop_th if not k.loop.is_empty() else -1.0, k.roll, k.trick_t, k.trick_k, k.acc,
			k.shield, k.mz_h, k.ab_c, k.mega_t, k.flat_t, k.pesto_t, k.chili_t, k.olive_t, k.burn_t, k.ab_fx, k.ab_col.to_html(false),
			k.frozen, k.ghost_t, k.sauce_t, k.shrink_t, k.cannon_t, k.cut_t, k.cut_a, k.mag_t, race.karts.find(k.mag_tg) if k.mag_tg != null else -1, k.jal_n])
	var bx := PackedFloat32Array()
	for b in race.boxes:
		bx.append(float(b["r"]))
	var pr: Array = []
	for p in race.projectiles:
		pr.append([p["id"], p["type"], p["x"], p["y"], p["vx"], p["vy"], p["t"], p["t0"], p.get("ph", ""), p.get("pt", 0.0), p.get("dir", 0.0), p.get("spin", 0.0), p.get("age", 0.0), 1 if p.get("storm", false) else 0, 1 if p.get("landed", true) else 0, p.get("fuse", 0.0)])
	var hz: Array = []
	for h in race.hazards:
		hz.append([h["id"], h["x"], h["y"], h["t"], h["born"], "olive" if h.get("olive", false) else String(h.get("kind", ""))])
	_net_snap.rpc([state, cd, race.race_time, ks, bx, pr, hz, race.haz_snap()])
	NetLog.sent_snap(net_peers)


@rpc("authority", "call_remote", "reliable")
func _net_fx(list: Array) -> void:
	if net_role != "client" or race == null:
		return
	for e in list:
		if e is Array:
			var i: int = e[1]
			if i >= 0 and i < race.karts.size():
				race.karts[i].events.append(String(e[2]))
		elif e is Dictionary:
			var d: Dictionary = e
			var ok := true
			for key in ["k", "a", "b", "by"]:
				if d.has(key):
					var ki := int(d[key])
					if ki >= 0 and ki < race.karts.size():
						d[key] = race.karts[ki]
					else:
						ok = false
			if ok:
				race.fx.append(d)


@rpc("authority", "call_remote", "unreliable_ordered")
func _net_snap(s: Array) -> void:
	if net_role != "client" or race == null or state == "menu":
		return
	NetLog.got_snap()
	net_snaps += 1
	var now := Time.get_ticks_msec() / 1000.0
	net_snap_dt = lerpf(net_snap_dt, clampf(now - net_snap_at, 1.0 / 60.0, 0.2), 0.2)
	net_snap_at = now
	var st: String = s[0]
	var ncd: float = s[1]
	if st == "countdown" and ceili(ncd) != ceili(cd) and ceili(ncd) > 0 and ncd < 3.0:
		_show_center(str(ceili(ncd)), 1.0)
		sfx.play("beep")
	if st != "countdown" and state == "countdown":
		_show_center("GO!", 0.8)
		sfx.play("go")
	cd = ncd
	race.race_time = s[2]
	race.state = "countdown" if st == "countdown" else "race"
	var ks: Array = s[3]
	for i in mini(ks.size(), race.karts.size()):
		var k := race.karts[i]
		var q: Array = ks[i]
		k.ox = k.x
		k.oy = k.y
		k.owy = k.wy
		k.oa = k.a
		k.oma = k.ma
		k.o_th = k.loop_th
		k.o_loop = not k.loop.is_empty()
		k.x = q[0]
		k.y = q[1]
		k.wy = q[2]
		k.a = q[3]
		k.ma = q[4]
		k.speed = q[5]
		k.steer = q[6]
		k.boost = q[7]
		k.spin = q[8]
		k.inv = q[9]
		k.rush = q[10]
		k.z = q[11]
		k.drift = q[12]
		k.tier = q[13]
		k.d_amt = q[14]
		var fl: int = q[15]
		k.air = (fl & 1) != 0
		k.glide = (fl & 2) != 0
		k.big = (fl & 4) != 0
		k.finished = (fl & 8) != 0
		k.est = (fl & 16) != 0
		k.elim = (fl & 32) != 0
		k.item = q[16]
		k.item2 = q[17]
		k.held = {"it": q[18], "sl": q[19], "t": 0.0} if String(q[18]) != "" else {}
		k.sh_l = q[20]
		k.prog = q[21]
		k.idx = q[22]
		k.place = q[23]
		k.finish_time = q[24]
		var th: float = q[25]
		k.loop = {"th": th} if th >= 0.0 else {}
		k.loop_th = maxf(0.0, th)
		k.roll = q[26]
		k.trick_t = q[27]
		k.trick_k = q[28]
		k.acc = q[29]
		if q.size() > 40:
			k.shield = q[30]
			k.mz_h = q[31]
			k.ab_c = q[32]
			k.mega_t = q[33]
			k.flat_t = q[34]
			k.pesto_t = q[35]
			k.chili_t = q[36]
			k.olive_t = q[37]
			k.burn_t = q[38]
			k.ab_fx = q[39]
			k.ab_col = Color(String(q[40]))
		if q.size() > 50:
			k.frozen = q[41]
			k.ghost_t = q[42]
			k.sauce_t = q[43]
			k.shrink_t = q[44]
			k.cannon_t = q[45]
			k.cut_t = q[46]
			k.cut_a = q[47]
			k.mag_t = q[48]
			var mi2 := int(q[49])
			k.mag_tg = race.karts[mi2] if mi2 >= 0 and mi2 < race.karts.size() else null
			k.jal_n = q[50]
		if net_fresh or Vector2(k.x - k.ox, k.y - k.oy).length() > 120.0:
			k._save_prev()      # first picture, or a jump (a respawn): don't slide there
	net_fresh = false
	var bx: PackedFloat32Array = s[4]
	for i in mini(bx.size(), race.boxes.size()):
		race.boxes[i]["r"] = bx[i]
	var old := {}
	for p in race.projectiles:
		old[p["id"]] = p
	race.projectiles.clear()
	for q2 in s[5]:
		var prev = old.get(q2[0])
		race.projectiles.append({"id": q2[0], "type": q2[1], "x": q2[2], "y": q2[3], "px": prev["x"] if prev != null else q2[2], "py": prev["y"] if prev != null else q2[3],
			"vx": q2[4], "vy": q2[5], "t": q2[6], "t0": q2[7], "ph": q2[8], "pt": q2[9], "dir": q2[10], "spin": q2[11], "age": q2[12], "storm": q2.size() > 13 and int(q2[13]) == 1, "landed": q2.size() <= 14 or int(q2[14]) == 1, "fuse": float(q2[15]) if q2.size() > 15 else 0.0, "owner": null, "target": null})
	race.hazards.clear()
	for q3 in s[6]:
		var hk := String(q3[5]) if q3.size() > 5 else ""
		var hd := {"id": q3[0], "x": q3[1], "y": q3[2], "t": q3[3], "born": q3[4]}
		if hk == "olive":
			hd["olive"] = true
		elif hk != "":
			hd["kind"] = hk
		race.hazards.append(hd)
	if s.size() > 7:
		race.haz_unsnap(s[7])
	race.stand = race.standings()
	if st == "results" and state != "results":
		state = "results"
		_show_results()
	elif st != "results":
		if state == "results":
			panel_results.visible = false
		state = st


## everyone but the host: send the controls sixty times a second, and play what the host reported
func _net_client_tick() -> void:
	net_tick += 1
	if kart == null or not net_ready:
		return
	var o := _input_state()
	if net_tick % 2 == 0 and state != "results":
		var bits := (1 if bool(o["brake"]) else 0) | (2 if bool(o["nb"]) else 0) | (4 if float(o["mul"]) > 0.0 else 0) | (8 if aim_back else 0)
		_net_input.rpc_id(1, float(o["steer"]), bits)
	_drain_events()
	if state == "race" or state == "finished":
		_finish_check()
		_lap_check()


func _exit_tree() -> void:
	# a place being built for a Sandbox journey: its thread is asked to stop and waited for, and what it made is freed
	var wb = sb_go.get("wb")
	if wb != null:
		wb.cancel()
		wb.join()
		RenderingServer.force_sync()   # (what the thread handed to the renderer last is taken in before it is freed)
		wb.discard()
	sb_go = {}
	_sb_trash_tick(true)
	if haz_lib != null:
		haz_lib.free()
		haz_lib = null
	if upnp_thread != null:
		upnp_thread.wait_to_finish()


func _enter_tree() -> void:
	cam = Camera3D.new()
	cam.near = 0.5
	cam.far = 14000.0
	cam.fov = 70.0
	add_child(cam)
	cam.current = true


## the grade's per-frame settings (edge flash, boost streaks, motion blur); split screen runs it for each half
func _post_tick(dt: float) -> void:
	# post: edge flash, speed streaks while boosting
	if edge_t > 0.0:
		edge_t -= dt
	var ea := edge_a * clampf(edge_t / 0.3, 0.0, 1.0)
	post_mat.set_shader_parameter("edge_c", Vector3(edge_c.r, edge_c.g, edge_c.b))
	post_mat.set_shader_parameter("edge_a", ea)
	spd_fx += ((1.0 if (kart.boost > 0.0 and state == "race") else 0.0) - spd_fx) * minf(1.0, dt / 0.25)
	post_mat.set_shader_parameter("spd", spd_fx)
	post_mat.set_shader_parameter("rbw", 1.0 if T.neon else 0.0)
	var mb_t := (pow(minf(1.5, maxf(0.0, kart.speed) / maxf(1.0, kart.base_max)), 2.0) * 0.8) if (mblur_on and state == "race" and kart.spin <= 0.0) else 0.0
	mb_fx += (mb_t - mb_fx) * minf(1.0, dt * 7.0)
	post_mat.set_shader_parameter("mb", mb_fx)
	post_mat.set_shader_parameter("tm", time)


# ---------------------------------------------------------------- split screen (pc120)
## Two players on one screen: player 1 on top, player 2 below. Each half is a SubViewport over the same world with its own
## camera, grade (post) and HUD. Player 2's kart is race.player2, driven by race.p2_inp from the controller p2_pad. The camera,
## HUD and input code is the one-player code run a second time with player 2's state swapped in (P_VARS, _p_swap).
const P_VARS := ["kart", "hud", "cam", "post_mat", "cam_a", "cam_base", "cam_look", "cam_sb", "cam_sa", "cam_snap", "shake_imp", "cam_gp",
	"cam_gr", "cam_sx", "cam_oy", "cam_vy", "cam_pvz", "cam_pspd", "cam_occ", "cam_lb", "cam_bo", "cam_up", "bb_cam_f", "look_back", "aim_back",
	"spec_k", "pad_held", "pad_hold", "item_queued", "pad_used_at", "last_lap", "shown_finish", "edge_c", "edge_a", "edge_t", "spd_fx", "mb_fx",
	"fin_punch", "inc_beep", "roll_tick"]
var split_live := false
var kart2: Kart = null
var hud2: Hud = null
var cam2: Camera3D = null
var post2: ColorRect = null
var p2 := {}                  # player 2's copy of P_VARS while player 1's are in place
var p2_pad := -1              # player 2's controller
var _in_p2 := false           # the code is running for player 2 now
var sv_layer: CanvasLayer = null
var sv_ports: Array = []      # the two halves (SubViewport)
var sv_hud: Array = []        # each half's HUD holder
var sv_post: Array = []       # each half's grade layer
var cam_home: Node = null     # where the camera, the grade and the HUD live with one player
var post_home: Node = null
var _sv_sync_t := 0.0
var sfx2: Sfx = null           # player 2's engine (pc122)


## a driver's own kart (the build the web game gives that driver), for player 2
func _p2_default(ri: int) -> Dictionary:
	for q in roster.get("racers", []):
		if int((q as Dictionary).get("ri", -1)) == ri and (q as Dictionary).get("build") is Dictionary:
			return ((q as Dictionary)["build"] as Dictionary).duplicate()
	return {"b": 0, "w": 0, "g": 0, "p": 0, "t": ""}


func _p_swap() -> void:
	for n in P_VARS:
		var a = get(n)
		set(n, p2[n])
		p2[n] = a


## a race started from the menu with Players 2 (CR_SPLIT=1 for the tests), off line, with a controller for player 2
func _split_want() -> bool:
	var forced := OS.get_environment("CR_SPLIT") == "1"
	if not (forced or int(sel.get("players", 1)) == 2):
		return false
	if net_role != "" or web.role != "" or not ["gp", "single", "bb"].has(String(sel.get("mode", ""))):
		return false
	if Input.get_connected_joypads().is_empty() and not forced:
		_toast("Plug in a controller for player 2", 2.4)
		return false
	return true


## the controller this player drives with: player 2 their own, player 1 the first of the others
func _my_pad() -> int:
	var pads := Input.get_connected_joypads()
	if _in_p2:
		return p2_pad if pads.has(p2_pad) else -1
	for j in pads:
		if not (split_live and int(j) == p2_pad):
			return int(j)
	return -1


func _sv_sync() -> void:
	var r := get_viewport()
	for sv in sv_ports:
		for pn in ["msaa_3d", "screen_space_aa", "use_taa", "use_debanding", "scaling_3d_mode", "scaling_3d_scale", "fsr_sharpness", "mesh_lod_threshold",
				"use_occlusion_culling", "positional_shadow_atlas_size", "anisotropic_filtering_level", "texture_mipmap_bias"]:
			if pn in r and pn in sv:
				(sv as SubViewport).set(pn, r.get(pn))


func _split_start() -> void:
	# player 2's controller: the one chosen on the menu's player 2 screen, else the last one plugged in
	p2_pad = Menu.pad_for_p2(int(sel.get("p2_pad", -1)), String(sel.get("p2_guid", "")))
	if sv_layer == null:
		sv_layer = CanvasLayer.new()
		sv_layer.layer = -2
		add_child(sv_layer)
		var bg := ColorRect.new()
		bg.color = Color(0.03, 0.02, 0.02)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sv_layer.add_child(bg)
		var box := VBoxContainer.new()
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		box.add_theme_constant_override("separation", 4)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sv_layer.add_child(box)
		for i in 2:
			var c := SubViewportContainer.new()
			c.stretch = true
			c.size_flags_vertical = Control.SIZE_EXPAND_FILL
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(c)
			var sv := SubViewport.new()
			sv.audio_listener_enable_3d = false
			c.add_child(sv)
			var pl := CanvasLayer.new()
			pl.layer = -1
			sv.add_child(pl)
			var hl := CanvasLayer.new()
			hl.layer = 1
			sv.add_child(hl)
			var holder := Control.new()
			holder.set_anchors_preset(Control.PRESET_FULL_RECT)
			holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hl.add_child(holder)
			sv_ports.append(sv)
			sv_post.append(pl)
			sv_hud.append(holder)
		cam2 = Camera3D.new()
		(sv_ports[1] as SubViewport).add_child(cam2)
		post2 = ColorRect.new()
		post2.set_anchors_preset(Control.PRESET_FULL_RECT)
		post2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		(sv_post[1] as CanvasLayer).add_child(post2)
		hud2 = Hud.new()
		(sv_hud[1] as Control).add_child(hud2)
	sv_layer.visible = true
	var w := get_viewport().find_world_3d()
	for sv in sv_ports:
		(sv as SubViewport).world_3d = w
	_sv_sync()
	_sv_sync_t = 1.0
	# player 1's camera, grade and HUD move into the top half
	cam_home = cam.get_parent()
	post_home = post.get_parent()
	cam.reparent(sv_ports[0], false)
	post.reparent(sv_post[0], false)
	hud.reparent(sv_hud[0], false)
	cam.make_current()
	cam2.near = cam.near
	cam2.far = cam.far
	cam2.fov = cam.fov
	cam2.attributes = cam.attributes
	cam2.environment = cam.environment
	cam2.cull_mask = cam.cull_mask
	cam2.compositor = cam.compositor
	cam2.make_current()
	post2.material = post_mat.duplicate()
	hud2.kmh = hud.kmh
	hud2.show_touch = false
	hud2.race = race
	hud2.me = kart2
	hud2.T = T
	hud2.icons = icons
	hud2.portraits = portraits
	hud2.racer_cols = hud.racer_cols
	hud2.pb_text = ""
	hud2.banner("", 0.0)
	view.me2 = kart2
	if sfx2 == null:
		sfx2 = Sfx.new()
		add_child(sfx2)
	sfx2.set_body(String(kart2.info.get("body", "")))
	p2 = {}
	for n in P_VARS:
		var a = get(n)
		p2[n] = a.duplicate() if (a is Array or a is Dictionary) else a
	p2["kart"] = kart2
	p2["hud"] = hud2
	p2["cam"] = cam2
	p2["post_mat"] = post2.material
	p2["spec_k"] = null
	p2["cam_a"] = kart2.ma
	p2["cam_snap"] = true
	p2["shake_imp"] = 0.0
	p2["item_queued"] = ""
	p2["last_lap"] = 1
	p2["shown_finish"] = false
	p2["look_back"] = false
	p2["aim_back"] = false
	p2["pad_held"] = [false, false, false]
	p2["pad_hold"] = [0, 0, 0]
	p2["pad_used_at"] = Time.get_ticks_msec()
	get_viewport().disable_3d = true   # (the halves draw the world; the window itself only shows them)
	split_live = true


func _split_stop() -> void:
	if not split_live:
		return
	split_live = false
	kart2 = null
	view.me2 = null
	if sfx2 != null:
		sfx2.drive(0.0, false, false, false, 0, false)   # (player 2's engine stops)
	cam.reparent(cam_home, false)
	post.reparent(post_home, false)
	hud.reparent(hud_race, false)
	hud_race.move_child(hud, 0)
	cam.make_current()
	sv_layer.visible = false
	get_viewport().disable_3d = false


func _p2_input() -> Dictionary:
	_p_swap()
	_in_p2 = true
	var o := _input_state()
	_in_p2 = false
	_p_swap()
	return o


## player 2's own shakes and hit flash (the rest of the race's events are drained once, for player 1)
func _p2_events() -> void:
	for e in kart2.events:
		if String(e).begins_with("boost"):
			p2["shake_imp"] = minf(1.6, float(p2["shake_imp"]) + 0.2)
	for ed in race.fx:
		if ed is Dictionary and String((ed as Dictionary).get("t", "")) == "spin" and (ed as Dictionary).get("k") == kart2:
			p2["shake_imp"] = minf(1.6, float(p2["shake_imp"]) + 1.1)
			hud2.hit_flash()


## the race's events again from player 2's side (pc123): their shakes, flashes, toasts and sounds; no stats or awards
var _keep_ev := false   # player 1's pass leaves the events for player 2's


func _p2_drain() -> void:
	var st: Dictionary = stats.duplicate(true)
	var ad := auto_drive
	_p_swap()
	_in_p2 = true
	auto_drive = true
	sfx.second = true
	_drain_events()
	sfx.second = false
	auto_drive = ad
	_in_p2 = false
	_p_swap()
	stats = st


## player 2's laps and finish, on their own half
func _p2_checks() -> void:
	if race.mode == "lss" or race.mode == "bb" or race.mode == "sb":
		return
	if kart2.finished and not bool(p2["shown_finish"]):
		p2["shown_finish"] = true
		kart2.ai["auto"] = true
		hud2.banner("Finish!", 2.4, "md")
		sfx.play("finish")
	var lp := kart2.lap()
	if lp != int(p2["last_lap"]) and not kart2.finished:
		p2["last_lap"] = lp
		hud2.banner("Final lap" if lp == T.LAPS else "Lap %d" % lp, 1.4, "sm")
		sfx.play("lap", 0.8, 1.2 if lp == T.LAPS else 1.0)


func _show_both(t: String, dur: float, kind := "md") -> void:
	_show_center(t, dur, kind)
	if split_live and hud2 != null:
		hud2.banner(t, dur, kind)


## player 2's camera, grade and HUD: player 1's code with player 2's state swapped in
func _p2_pass(dt: float) -> void:
	_sv_sync_t -= dt
	if _sv_sync_t <= 0.0:
		_sv_sync_t = 1.0
		_sv_sync()
	var sp := sun.global_position
	_p_swap()
	_in_p2 = true
	var v: Dictionary = view.views[kart]
	_camera(dt, float(v["rx"]), float(v["ry"]), float(v["rz"]), float(v["rma"]))
	_post_tick(dt)
	_hud(dt)
	_in_p2 = false
	_p_swap()
	sun.global_position = sp
