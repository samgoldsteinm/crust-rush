class_name KartBuilder
extends RefCounted
## Builds any kart the web game's garage can make, from parts exported by tools/rungarage.py:
## a body (paint, dark trim and stripe kept as their own materials), a wheel type, a glider and a
## driver, placed where the web's buildKart puts them for that body and wheel. Recolours the paint
## for the chosen paint or livery (shaders/livery.gdshader runs the web's livery patterns).
## Also works out the build's stats the way the web does (statMods) for the physics.

const DIR := "res://assets/garage/"

static var info := {}
static var _scenes := {}
static var _tex := {}


static func ready() -> bool:
	if not info.is_empty():
		return true
	var p := DIR + "garage.json"
	if not FileAccess.file_exists(p):
		return false
	var j = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(j) != TYPE_DICTIONARY:
		return false
	info = j
	_merge_pc()
	return true


## web liveries the PC's garage list leaves out (still drawn when a browser player or an old save uses one)
static var hidden := {}
## PC-only livery -> the web livery a browser player sees in its place
static var web_of := {}


## assets/liveries_pc.json: the PC's own liveries (patterns 67 on in shaders/livery.gdshader) and the plain web
## ones it leaves out of the list. The web's list has one id twice; the first wins, as the web's own lookup does.
static func _merge_pc() -> void:
	var seen := {}
	var out: Array = []
	for l in info.get("liveries", []):
		var id := String((l as Dictionary).get("id", ""))
		if seen.has(id):
			continue
		seen[id] = true
		out.append(l)
	var p := "res://assets/liveries_pc.json"
	if FileAccess.file_exists(p):
		var pj = JSON.parse_string(FileAccess.get_file_as_string(p))
		if pj is Dictionary:
			for id in (pj as Dictionary).get("hide", []):
				hidden[String(id)] = true
			for l in (pj as Dictionary).get("add", []):
				var d: Dictionary = (l as Dictionary).duplicate()
				var id2 := String(d.get("id", ""))
				if id2 == "" or seen.has(id2):
					continue
				seen[id2] = true
				d["pc"] = true
				web_of[id2] = String(d.get("web", ""))
				out.append(d)
	info["liveries"] = out


## the garage's list for a body: everything it can wear except the left-out web ones (the one on the car stays)
static func list_for(body_id: String, current := "") -> Array:
	var out: Array = []
	for l in liveries_for(body_id):
		var id := String(l["id"])
		if hidden.has(id) and id != current:
			continue
		out.append(l)
	return out


## a build as a browser sees it: a PC-only livery becomes its nearest web one (online rooms with web players)
static func web_build(b) -> Dictionary:
	if not (b is Dictionary):
		return {}
	var d: Dictionary = (b as Dictionary).duplicate()
	var t := String(d.get("t", ""))
	if web_of.has(t):
		d["t"] = String(web_of[t])
	return d


static func _scene(file: String) -> Node3D:
	if not _scenes.has(file):
		var ps: PackedScene = load(DIR + file) if ResourceLoader.exists(DIR + file) else null
		_scenes[file] = ps
	var ps2: PackedScene = _scenes[file]
	return ps2.instantiate() as Node3D if ps2 != null else null


static func _texture(name_: String) -> Texture2D:
	if not _tex.has(name_):
		_tex[name_] = load(DIR + name_) if ResourceLoader.exists(DIR + name_) else null
	return _tex[name_]


## the web's shade(hex, amt): towards black (amt < 0) or white
static func shade(c: Color, amt: float) -> Color:
	var tg := 0.0 if amt < 0.0 else 1.0
	var a := absf(amt)
	return Color(roundf((c.r + (tg - c.r) * a) * 255.0) / 255.0, roundf((c.g + (tg - c.g) * a) * 255.0) / 255.0, roundf((c.b + (tg - c.b) * a) * 255.0) / 255.0)


static func livery(id: String) -> Dictionary:
	if id == "":
		return {}
	for l in info.get("liveries", []):
		if l["id"] == id:
			return l
	return {}


## liveries this body can wear (web liveriesFor)
static func liveries_for(body_id: String) -> Array:
	var out: Array = []
	for l in info.get("liveries", []):
		var only = l.get("only")
		if only == null or String(only) == body_id:
			out.append(l)
	return out


## web randomBuild: a rival's kart for this race (or Grand Prix): any body, usually standard wheels,
## any glider, mostly their own colour, sometimes a livery that isn't a reward
static func random_build() -> Dictionary:
	if not ready():
		return {}
	var nb := (info["bodies"] as Array).size()
	var b := randi() % nb
	var lv: Array = []
	for l in list_for(String(info["bodies"][b]["id"])):
		if l.get("lock") == null or not l.get("lock"):
			lv.append(l)
	var np := (info.get("paints", []) as Array).size()
	return {"b": b, "w": 0 if randf() < 0.35 else randi() % (info["wheels"] as Array).size(), "g": randi() % (info["gliders"] as Array).size(),
		"p": 0 if randf() < 0.65 or np < 2 else 1 + randi() % (np - 1), "t": String(lv[randi() % lv.size()]["id"]) if randf() < 0.45 and not lv.is_empty() else "",
		# (web patch 65: CPU karts sometimes wear a glow or coloured smoke, for show)
		"st": {"gl": randi() % 9, "sm": (randi() % 9) if randf() < 0.5 else 0} if randf() < 0.3 else {}}


static func wheel_of(spec: Dictionary) -> Dictionary:
	var bd: Dictionary = info["bodies"][int(spec["b"])]
	if bool(bd.get("bike", false)) and bd.get("bw") != null:
		for w in info["wheels"]:
			if w["id"] == bd["bw"]:
				return w
	return info["wheels"][clampi(int(spec.get("w", 0)), 0, (info["wheels"] as Array).size() - 1)]


## The stats of a build (web statBody / statE / statMods / statBarsOf, tools/mini/patch32.py there; the same sums).
## The wheels' and the glider's cards read like "+2 speed", and the garage's bars must move by exactly that many, so
## the parts STACK: the vehicle alone is soft-capped as it always was, and every point on a wheel's or a glider's card is
## one more bar. The driving follows the same numbers: e is in the engine's own units, 1.5 bars to one.
##   e_body[i] = 4 * tanh(1.5 * body.st[i] / 4)
##   e[i]      = clamp(e_body[i] + (wheel.st[i] + glider.st[i]) / 1.5, -4, 4)      (wheel = wheel_of: a bike's built-in set)
## The garage export's "statW" is no longer used.
static var stats_on := true   # Settings > Kart stats: off makes every part cosmetic


static func _e_body(spec: Dictionary, i: int) -> float:
	return 4.0 * tanh(1.5 * float(info["bodies"][int(spec["b"])]["st"][i]) / 4.0)


static func stat_e(spec: Dictionary) -> Array:
	var w: Dictionary = wheel_of(spec)
	var g: Dictionary = info["gliders"][int(spec.get("g", 0))]
	var e: Array = []
	for i in 5:
		e.append(clampf(_e_body(spec, i) + (float(w["st"][i]) + float(g["st"][i])) / 1.5, -4.0, 4.0))
	return e


static func stat_mods(spec: Dictionary) -> Dictionary:
	var e: Array = stat_e(spec) if stats_on else [0.0, 0.0, 0.0, 0.0, 0.0]
	# (web v216 patch 60: a point is worth about the same in a race in every stat; speed .014 -> .0035, weight .12 -> .234 held to .4..1.6, off-road .9 -> 2.88)
	return {"spd": 1.0 + 0.0035 * e[0], "acc": maxf(0.62, 1.0 + 0.09 * e[1]), "hnd": 1.0 + 0.05 * e[2], "wgt": clampf(1.0 + 0.234 * e[3], 0.4, 1.6), "off": e[4] * 2.88}


## the 0..12 bars the garage shows (web STAT_MID 6): the vehicle's own, plus one for every point on the wheels' and the glider's cards
static func stat_bars(spec: Dictionary) -> Array:
	return _bars(spec, true)


## the vehicle on its own: the body (and a bike's built-in wheels), before the wheels and glider you pick
static func base_bars(spec: Dictionary) -> Array:
	return _bars(spec, false)


static func _bars(spec: Dictionary, parts: bool) -> Array:
	var bd: Dictionary = info["bodies"][int(spec["b"])]
	var bike := bool(bd.get("bike", false)) and bd.get("bw") != null
	var w: Dictionary = wheel_of(spec)
	var g: Dictionary = info["gliders"][int(spec.get("g", 0))]
	var out: Array = []
	for i in 5:
		# (floor(x + .5) is the web's Math.round)
		var v := int(floor(6.0 + _e_body(spec, i) * 1.5 + 0.5))
		if parts or bike:
			v += int(w["st"][i])
		if parts:
			v += int(g["st"][i])
		out.append(clampi(v, 0, 12))
	return out


## the colours a build wears: paint, dark trim, stripe (web buildKart's M.paint / M.dark / M.stripe)
static func colours(spec: Dictionary, ri: int) -> Dictionary:
	var rc: Dictionary = info["racers"][ri]
	var lv := livery(String(spec.get("t", "")))
	var paints: Array = info.get("paints", [])
	var p := int(spec.get("p", 0))
	var col := Color(String(rc["color"]))
	if not lv.is_empty():
		col = Color(String(lv["A"]))
	elif p > 0 and p < paints.size() and paints[p] != null:
		col = Color(String(paints[p]))
	var dark := Color(String(lv["C"])) if not lv.is_empty() else shade(col, -0.45)
	var stripe := Color(String(rc["stripe"]))
	if not lv.is_empty():
		stripe = Color(String(lv["B"]))
	elif Color(String(rc["stripe"])).to_html(false) == col.to_html(false):
		stripe = Color(String(rc["top"]))
	# the style shop (web patch 65): trim and accent on the code-built karts; a car body's part classes repainted (vcre: class -> colour)
	var vcre := {}
	var vcpbr := {}
	var rimre := {}
	var rimpbr := {}
	var rimall := {}
	var rimallpbr := {}
	var rimc = null
	var S := preload("res://scripts/style.gd")
	if spec.get("st") is Dictionary:
		var t: Dictionary = S.pick(spec, "tr")
		var ac: Dictionary = S.pick(spec, "ac")
		var inn: Dictionary = S.pick(spec, "in")
		if t["h"] != null:
			dark = Color(String(t["h"]))
			for ci in [1, 6, 7, 15]:   # (pc72: the interior's metal trim too)
				vcre[ci] = dark
				if t.has("m"):
					vcpbr[ci] = [float(t.get("r", 0.22)), 0.9]   # (pc72: silver, chrome, gold... shine as metal)
		if ac["h"] != null:
			stripe = Color(String(ac["h"]))
			# (pc86, web patch 89) also the chrome trim and the carbon (ahead of the trim colour), and the body's own extra class
			var abid := String(info["bodies"][int(spec.get("b", 0))]["id"])
			var acl: Array = [2, 13, 17, 10]
			if not ACC_NO6.has(abid):
				acl.append(6)
			if ACC_X.has(abid):
				acl.append(int(ACC_X[abid]))
			for ci in acl:
				vcre[ci] = stripe
				vcpbr.erase(ci)
		if inn["h"] != null:
			vcre[9] = Color(String(inn["h"]))
			if inn.has("m"):
				vcpbr[9] = [0.28, 0.45]   # (web patch 72: interior metal, not a black mirror)
		# (pc85, web patch 82) the Rims colour on each wheel's spokes (its own class), the Calipers colour on its calipers
		var rmc: Dictionary = S.pick(spec, "rm")
		var clc: Dictionary = S.pick(spec, "cl")
		var bid := String(info["bodies"][int(spec.get("b", 0))]["id"])
		var wid := String(wheel_of(spec).get("id", ""))
		if rmc["h"] != null:
			rimc = Color(String(rmc["h"]))
			var fin: Array = [float(rmc.get("r", 0.2)), 0.95] if rmc.has("m") else [0.38, 0.3]
			for ci in WHEEL_SPOKES.get(bid, [11]):
				rimre[ci] = rimc
				rimpbr[ci] = fin
			for ci in WHEEL_SPOKES.get(wid, []):
				rimall[ci] = rimc
				rimallpbr[ci] = fin
		if clc["h"] != null:
			var cc := Color(String(clc["h"]))
			vcre[13] = cc   # a car body's calipers
			for ci in WHEEL_CAL.get(wid, []):
				rimall[ci] = cc
	var accm: Dictionary = {}
	var acc_c = null
	if spec.get("st") is Dictionary:
		accm = S.pick(spec, "ac")
		if accm["h"] != null:
			acc_c = Color(String(accm["h"]))
	return {"pmet": PAINT_MET.get(p, []) if lv.is_empty() else [], "acc": acc_c, "accm": accm, "paint": col, "dark": dark, "stripe": stripe, "lv": lv, "vcre": vcre, "vcpbr": vcpbr, "rimre": rimre, "rimpbr": rimpbr, "rimall": rimall, "rimallpbr": rimallpbr, "rimc": rimc, "rimm": S.pick(spec, "rm") if spec.get("st") is Dictionary else {},
		"cut": WHEEL_SPOKES.get(String(info["bodies"][int(spec.get("b", 0))]["id"]), [11]) if ["monster", "concept"].has(String(info["bodies"][int(spec.get("b", 0))]["id"])) else [],   # (pc89: the Concept too)
		"cutw": [11] if String(wheel_of(spec).get("id", "")) == "monster" else []}   # (pc88, web patch 93: the limit at the tyre only on the Monster wheel)


## (pc86, web patch 88) a held part's colours: its caliper classes (13, the pack's own HOLD_K, the wheel's calipers and spoke classes)
## take the Calipers colour; nothing else is repainted
const HOLD_K := {"monster": [12, 11], "muscle": [12], "retrogt": [7], "hatch": [9], "suv": [7, 1], "redline": [16, 17, 18], "emerald": [16, 17, 18], "stealth": [16, 17, 18],
	"turbo": [16, 17, 18], "forged": [16, 17, 18]}   # (pc87: the wheel sets' calipers)
static func hold_cols(cols: Dictionary, spec: Dictionary, hid: String) -> Dictionary:
	var c := cols.duplicate()
	var re := {}
	var clc: Dictionary = preload("res://scripts/style.gd").pick(spec, "cl")
	if spec.get("st") is Dictionary and clc["h"] != null:
		var cl: Array = [13]
		for ci in HOLD_K.get(hid, []) + WHEEL_CAL.get(hid, []):   # (pc87: not the spoke classes)
			if not cl.has(ci):
				cl.append(ci)
		for ci in cl.slice(0, 4):
			re[ci] = Color(String(clc["h"]))
	c["rimre"] = re
	c["rimc"] = null   # (pc94: held paint keeps the paint, not the rims colour)
	c["rimall"] = re
	c["rimpbr"] = {}
	c["rimallpbr"] = {}
	c["cut"] = []
	c["cutw"] = []
	return c


## (pc86, web patch 89 ACC_X / ACC_NO6) a body's own extra accent class; the Slip's carbon is most of its body
const ACC_X := {"bike_neutron": 7, "bike_mx": 7, "bike_rocket": 7, "retrogt": 7, "coupe": 1, "muscle": 1}
const ACC_NO6 := ["slip", "onyx"]


## (pc85, web patch 82 WHEEL_SPOKES / WHEEL_CAL) each wheel's spokes and calipers: its colour classes, measured; not listed: spokes 11
const WHEEL_SPOKES := {"suv": [10], "retrogt": [10, 15], "concept": [1], "chariot": [1, 6, 2, 0, 8, 7, 9, 10, 11], "tourer": [11, 10, 7], "onyx": [11, 6], "skywing": [6],
	"bike_mx": [10], "bike_moto": [10], "rollpin": [21, 12], "grater": [21, 12], "comet": [21, 12], "oilcan": [21, 12],
	"redline": [1, 6, 17], "emerald": [6, 15, 16, 11], "stealth": [6, 15, 16], "turbo": [1, 18, 15], "forged": [19]}   # (pc87, web patch 91: measured on the rolling part)
## (pc87, web patch 91 PAINT_MET) the metal paints: [metalness, roughness]
const PAINT_MET := {24: [0.85, 0.26], 25: [0.85, 0.22], 26: [0.85, 0.3]}
const WHEEL_CAL := {"forged": [17]}


## the classes' own colours, as the web's CAR_PBR (the baked vertex colour is this times the shading)
const CAR_BASE := {1: "#161618", 6: "#161618", 15: "#3b3e44", 2: "#ffffff", 13: "#c8321e", 17: "#c0180c", 9: "#1c1918", 16: "#3f9a1a", 18: "#1d7fe6",
	7: "#76777d", 10: "#e9e9ee", 11: "#b5b7be", 19: "#8a6232", 21: "#c4c7cd"}   # (pc72: the rims' and metal trim's classes)
static var _vc_cache := {}


## web styleVC (patch 65), done once on a copy of the mesh: each vertex of the chosen classes takes the new colour times its own shading
static func _style_vc(m3: MeshInstance3D, si: int, re: Dictionary, cut_cls: Array = []) -> void:
	var mesh := m3.mesh as ArrayMesh
	if mesh == null:
		return
	var ks: Array = re.keys()
	ks.sort()
	var key := "%d|%d|%s" % [mesh.get_rid().get_id(), si, str(cut_cls)]
	for c in ks:
		key += "|%d:%s" % [c, (re[c] as Color).to_html(false)]
	var nm: ArrayMesh = _vc_cache.get(key)
	if nm == null:
		nm = ArrayMesh.new()
		for j in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(j)
			if j == si and arr[Mesh.ARRAY_COLOR] != null and arr[Mesh.ARRAY_TEX_UV] != null:
				var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
				var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
				# (pc85, web rimVC uCut) a wheel's spoke class only inside the tyre: its lip and barrel are the same class
				var cut := 1e9
				var vx: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				if not cut_cls.is_empty():
					var rr: Array = []
					var rm := 0.0
					for q in vx.size():
						var d := Vector2(vx[q].x, vx[q].y).length()
						rm = maxf(rm, d)
						if int(uv[q].x * 32.0) == 8:
							rr.append(d)
					if rr.size() > 20:
						rr.sort()
						cut = maxf(0.45 * rm, float(rr[int(rr.size() * 0.02)]) - 0.05 * rm)
				for q in cs.size():
					var ci := int(uv[q].x * 32.0)
					if re.has(ci) and not (cut_cls.has(ci) and Vector2(vx[q].x, vx[q].y).length() >= cut):
						var b := Color(String(CAR_BASE.get(ci, "#808080"))).srgb_to_linear()
						var bm := maxf(0.004, maxf(b.r, maxf(b.g, b.b)))
						var c0: Color = cs[q]
						var ao := clampf(maxf(c0.r, maxf(c0.g, c0.b)) / bm, 0.3, 1.2)
						var t: Color = (re[ci] as Color).srgb_to_linear() * ao
						t.a = c0.a
						cs[q] = t
				arr[Mesh.ARRAY_COLOR] = cs
			nm.add_surface_from_arrays(mesh.surface_get_primitive_type(j), arr)
			nm.surface_set_material(j, mesh.surface_get_material(j))
		_vc_cache[key] = nm
	var ov: Array = []
	for j in mesh.get_surface_count():
		ov.append(m3.get_surface_override_material(j))
	m3.mesh = nm
	for j in ov.size():
		if ov[j] != null:
			m3.set_surface_override_material(j, ov[j])


static func _mat4(a: Array) -> Transform3D:
	# three.js Matrix4.toArray(): column-major
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[4], a[5], a[6]), Vector3(a[8], a[9], a[10])), Vector3(a[12], a[13], a[14]))


## what the race needs to know about a build without making its model: {meta, sm, glider}
static func describe(spec: Dictionary, ri: int) -> Dictionary:
	if not ready():
		return {}
	var b := clampi(int(spec.get("b", 0)), 0, (info["bodies"] as Array).size() - 1)
	var bd: Dictionary = info["bodies"][b]
	var wd := wheel_of(spec)
	var w := (info["wheels"] as Array).find(wd)
	var gi := clampi(int(spec.get("g", 0)), 0, (info["gliders"] as Array).size() - 1)
	var pl: Dictionary = info["placeBW"][b][w]
	var wl: Array = []
	for q in pl["wheels"]:
		var z := float(q["z"])
		wl.append({"name": "wheel_" + ("F" if bool(q["front"]) else "R") + ("L" if z < 0.0 else "R"), "front": bool(q["front"]), "x": float(q["x"]), "y": float(q["y"]), "z": z, "r": float(q["r"])})
	var sf := float(bd.get("sf", 1.0))
	var meta := {"scale": 1.76 * sf, "sf": sf, "id": String(bd["id"]), "wheels": wl, "top": float(pl["top"]), "axF": float(pl["axF"]), "axR": float(pl["axR"]), "axW": float(pl["axW"]),
		"hover": float(pl.get("hover", 0.0)), "bike": bool(pl.get("bike", false)), "fxL": pl.get("fxL", []), "fxP": pl.get("fxP", []), "smoke": pl.get("smoke"), "bub": pl.get("bub"),
		"flames": pl.get("flames", []), "fglow": pl.get("fglow"), "glY": float(pl.get("glY", 0.0)), "spec": spec}
	var gd: Dictionary = info["gliders"][gi]
	return {"meta": meta, "sm": stat_mods(spec), "glider": {"id": gd["id"], "sink": gd["sink"], "air": gd["air"]}, "spec": spec, "body": bd["id"], "bodyName": bd["name"]}


## the kart for one build and driver. Returns {node, meta, sm, glider, glider_node}
## seats the web's fit gets wrong. The Formula (web fit open, rim 1.75, scale .36) puts every driver's eyes at 2.2, the exact
## height of the halo bar, so the bar ran through their faces and the bigger ones sat up on top of the car. Here they are a
## little smaller with their eyes just under the bar, down in the cockpit. [scale, eye height] for the web's [scale, eye, x]
const SEAT_FIX := {"formula": [0.30, 2.04, 0.36, 2.2, 0.35]}
static func _seat_fix(id: String, xf: Transform3D) -> Transform3D:
	if not SEAT_FIX.has(id):
		return xf
	var F: Array = SEAT_FIX[id]
	var k := float(F[0]) / float(F[2])
	var e := (float(F[3]) - xf.origin.y) / float(F[2])   # the character's eye height, in its own units
	xf.basis = xf.basis.scaled_local(Vector3.ONE * k)
	xf.origin.x = float(F[4]) + (xf.origin.x - float(F[4])) * k
	xf.origin.y = float(F[1]) - e * float(F[0])
	return xf


static func build(spec: Dictionary, ri: int) -> Dictionary:
	if not ready():
		return {}
	var b := clampi(int(spec.get("b", 0)), 0, (info["bodies"] as Array).size() - 1)
	var bd: Dictionary = info["bodies"][b]
	var wd := wheel_of(spec)
	var w := (info["wheels"] as Array).find(wd)
	var gi := clampi(int(spec.get("g", 0)), 0, (info["gliders"] as Array).size() - 1)
	var pl: Dictionary = info["placeBW"][b][w]
	var pl0: Dictionary = info["placeBW"][b][0]
	var lift := float(pl["L"]) - float(pl0["L"])
	var cols := colours(spec, ri)
	var root := Node3D.new()
	root.name = "kart"
	# the body (exported on its standard wheels: lift it for bigger ones)
	var bsrc := _scene("body_%s.glb" % bd["id"])
	var body: Node3D = null
	if bsrc != null:
		body = bsrc.find_child("body", true, false) as Node3D
		if body != null:
			body = body.duplicate() as Node3D
			body.position = Vector3(0, lift, 0)
			root.add_child(body)
	var liv = (info.get("liv", []) as Array)[b] if b < (info.get("liv", []) as Array).size() else null
	if body != null:
		_paint(body, cols, liv, ri)
	# (pc93, web patch 101) a car's own calipers: not on a wheel type that brings its own
	if bsrc != null and String(wd["id"]) == "standard":
		var bc := bsrc.find_child("bcal", true, false) as Node3D
		if bc != null:
			bc = bc.duplicate() as Node3D
			bc.position = Vector3(0, lift, 0)
			root.add_child(bc)
			_paint(bc, cols, liv, ri)
	# hover bikes: the cyan glow pooled under them (web cfg.glow; the exporter leaves it out of the model)
	var hglow: MeshInstance3D = null
	if float(pl.get("hover", 0.0)) > 0.0 and body != null:
		hglow = _hover_glow(String(bd["id"]), body)
		if hglow != null:
			root.add_child(hglow)
	# wheels: the body's own (cars on standard wheels, bikes) or the chosen wheel type
	var meta_wheels: Array = []
	var wsrc := _scene("wheel_%s.glb" % wd["id"])
	for q in pl["wheels"]:
		var wq: Dictionary = q
		var z := float(wq["z"])
		var nm := "wheel_" + ("F" if bool(wq["front"]) else "R") + ("L" if z < 0.0 else "R")
		var yaw := Node3D.new()
		yaw.name = nm
		yaw.position = Vector3(float(wq["x"]), float(wq["y"]), z)
		root.add_child(yaw)
		var own := String(wd["id"]) == "standard" and bsrc != null and bsrc.find_child("pw%d" % int(wq["i"]), true, false) != null and (bool(bd.get("car", false)) or bool(bd.get("bike", false)))
		var wm: Node3D = null
		if own:
			wm = (bsrc.find_child("pw%d" % int(wq["i"]), true, false) as Node3D).duplicate() as Node3D
			wm.transform = Transform3D.IDENTITY
		elif wsrc != null:
			var src := wsrc.find_child("wheel_" + ("L" if z < 0.0 else "R"), true, false) as Node3D
			if src == null:
				src = wsrc.find_child("wheel_R", true, false) as Node3D
			if src != null:
				wm = src.duplicate() as Node3D
				var sc: Array = wq["s"]
				wm.transform = Transform3D(Basis.from_scale(Vector3(sc[0], sc[1], sc[2])), Vector3.ZERO)
		if wm != null:
			yaw.add_child(wm)
			_paint(wm, cols, null, ri, false, true, not own)   # (pc72: a wheel takes the rims' colour, never the trim's; pc82: a kart's wheel set all over)
			# (pc86, web patch 88 holdOut) the caliper / hub carrier: beside the wheel, it steers but does not roll
			var hsrc: Node3D = null
			if own:
				hsrc = bsrc.find_child("ph%d" % int(wq["i"]), true, false) as Node3D
			elif wsrc != null:
				# (pc93, web patch 101) the corner's caliper, turned (front: behind the axle, rear: ahead); on its own truck, as modelled
				var sd := "L" if z < 0.0 else "R"
				if String(wd["id"]) == String(bd["id"]):
					hsrc = wsrc.find_child("hold0_" + sd, true, false) as Node3D
				if hsrc == null:
					hsrc = wsrc.find_child("hold_" + ("F" if bool(wq["front"]) else "R") + sd, true, false) as Node3D
				if hsrc == null:
					hsrc = wsrc.find_child("hold_" + sd, true, false) as Node3D
			if hsrc != null:
				var hn := Node3D.new()
				hn.name = nm + "_hold"
				hn.position = yaw.position
				root.add_child(hn)
				var hm := hsrc.duplicate() as Node3D
				hm.transform = wm.transform
				hn.add_child(hm)
				_paint(hm, hold_cols(cols, spec, String(bd["id"]) if own else String(wd["id"])), null, ri, false, true, not own)
		meta_wheels.append({"name": nm, "front": bool(wq["front"]), "x": float(wq["x"]), "y": float(wq["y"]), "z": z, "r": float(wq["r"])})
	# the driver in their seat
	var dsrc := _scene("driver_%d.glb" % ri)
	if dsrc != null:
		var dn := dsrc.find_child("driver", true, false) as Node3D
		if dn != null:
			dn = dn.duplicate() as Node3D
			var xf := _seat_fix(String(bd["id"]), _mat4(info["placeDrv"][b][ri]))
			xf.origin.y += lift
			dn.transform = xf
			root.add_child(dn)
			_paint(dn, cols, null, ri)   # vertex colours on (the importer leaves them off)
	# the glider, folded away until a glide
	var glider: Node3D = null
	var gsrc := _scene("glider_%s.glb" % info["gliders"][gi]["id"])
	if gsrc != null:
		var gn := gsrc.find_child("glider", true, false) as Node3D
		if gn != null:
			glider = gn.duplicate() as Node3D
			glider.position = Vector3(0, float(pl["glY"]), 0)
			glider.visible = false
			_paint(glider, cols, null, ri, true)
	for c in [bsrc, wsrc, dsrc, gsrc]:
		if c != null:
			(c as Node).free()
	var sf := float(bd.get("sf", 1.0))
	var meta := {"scale": 1.76 * sf, "sf": sf, "id": String(bd["id"]), "wheels": meta_wheels, "top": float(pl["top"]), "axF": float(pl["axF"]), "axR": float(pl["axR"]), "axW": float(pl["axW"]),
		"hover": float(pl.get("hover", 0.0)), "bike": bool(pl.get("bike", false)), "fxL": pl.get("fxL", []), "fxP": pl.get("fxP", []), "smoke": pl.get("smoke"), "bub": pl.get("bub"),
		"flames": pl.get("flames", []), "fglow": pl.get("fglow"), "spec": spec, "hglow": hglow}
	var gd: Dictionary = info["gliders"][gi]
	return {"node": root, "meta": meta, "sm": stat_mods(spec), "glider": {"id": gd["id"], "sink": gd["sink"], "air": gd["air"]}, "glider_node": glider}


static var _hg_cache := {}


## the web's hoverGlowFor: the body's outline seen from above, rasterised into a 128 x 64 grid, softened, and coloured
## from a white-cyan core to a blue fringe, on a flat additive sheet a little above the ground
static func _hover_glow(id: String, body: Node3D) -> MeshInstance3D:
	if not _hg_cache.has(id):
		_hg_cache[id] = _hover_glow_tex(body)
	var hg: Dictionary = _hg_cache[id]
	if hg.is_empty():
		return null
	var pm := PlaneMesh.new()
	pm.size = Vector2(float(hg["w"]), float(hg["h"]))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.albedo_texture = hg["tex"]
	m.albedo_color = Color(0.498, 0.847, 1.0, 0.55)   # #7fd8ff
	m.render_priority = 2
	var mi := MeshInstance3D.new()
	mi.name = "hglow"
	mi.mesh = pm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(float(hg["cx"]), 0.25, float(hg["cz"]))
	return mi


static func _hover_glow_tex(body: Node3D) -> Dictionary:
	var tris: Array = []      # [ax, az, bx, bz, cx, cz] in the kart's own frame
	var x0 := 1e9
	var x1 := -1e9
	var z0 := 1e9
	var z1 := -1e9
	var ms: Array = body.find_children("*", "MeshInstance3D", true, false)
	if body is MeshInstance3D:
		ms.push_front(body)
	for n in ms:
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := body.transform * (Transform3D.IDENTITY if mi == body else Menu._rel_xf(mi, body))
		for si in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var ix = a[Mesh.ARRAY_INDEX]
			var pts := PackedVector2Array()
			pts.resize(vs.size())
			for i in vs.size():
				var p := xf * vs[i]
				pts[i] = Vector2(p.x, p.z)
				x0 = minf(x0, p.x)
				x1 = maxf(x1, p.x)
				z0 = minf(z0, p.z)
				z1 = maxf(z1, p.z)
			var cnt: int = (ix as PackedInt32Array).size() if ix != null else vs.size()
			for t in range(0, cnt - 2, 3):
				var i0: int = (ix as PackedInt32Array)[t] if ix != null else t
				var i1: int = (ix as PackedInt32Array)[t + 1] if ix != null else t + 1
				var i2: int = (ix as PackedInt32Array)[t + 2] if ix != null else t + 2
				tris.append([pts[i0], pts[i1], pts[i2]])
	if not (x1 > x0):
		return {}
	var M := 1.7
	var W := 128
	var H := 64
	var w := x1 - x0 + M * 2.0
	var h := z1 - z0 + M * 2.0
	var ox := x0 - M
	var oz := z0 - M
	var sx := W / w
	var sz := H / h
	var O := PackedFloat32Array()
	O.resize(W * H)
	for tr in tris:
		var A: Vector2 = tr[0]
		var B: Vector2 = tr[1]
		var C: Vector2 = tr[2]
		var ax := (A.x - ox) * sx
		var az := (A.y - oz) * sz
		var bx := (B.x - ox) * sx
		var bz := (B.y - oz) * sz
		var cx := (C.x - ox) * sx
		var cz := (C.y - oz) * sz
		var d := (bx - ax) * (cz - az) - (bz - az) * (cx - ax)
		if absf(d) < 1e-6:
			continue
		var gx0 := maxi(0, floori(minf(ax, minf(bx, cx))))
		var gx1 := mini(W - 1, ceili(maxf(ax, maxf(bx, cx))))
		var gz0 := maxi(0, floori(minf(az, minf(bz, cz))))
		var gz1 := mini(H - 1, ceili(maxf(az, maxf(bz, cz))))
		for zz in range(gz0, gz1 + 1):
			for xx in range(gx0, gx1 + 1):
				var px := xx + 0.5
				var pz := zz + 0.5
				var u := ((bx - px) * (cz - pz) - (bz - pz) * (cx - px)) / d
				var v := ((cx - px) * (az - pz) - (cz - pz) * (ax - px)) / d
				if u >= -0.02 and v >= -0.02 and u + v <= 1.04:
					O[zz * W + xx] = 1.0
	var wide := _box_blur(O.duplicate(), W, H, 3, 3)
	var core := _box_blur(O.duplicate(), W, H, 1, 2)
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	for z in H:
		for x in W:
			var i := z * W + x
			var edge := minf(1.0, minf(minf(x, W - 1 - x) / 6.0, minf(z, H - 1 - z) / 6.0))
			var k := minf(1.0, wide[i] * 1.25 + core[i] * 0.35) * edge
			var hot := minf(1.0, core[i] * 0.9) * edge
			img.set_pixel(x, z, Color8(int(round(40 + 180 * hot)), int(round(150 + 100 * maxf(k, hot) * 0.8 + 20 * hot)), 255, int(round(255 * minf(1.0, k * 0.95 + hot * 0.25)))))
	img.generate_mipmaps()
	return {"tex": ImageTexture.create_from_image(img), "w": w, "h": h, "cx": ox + w / 2.0, "cz": oz + h / 2.0}


## the web's running-sum box blur: `pass` times, radius r, rows then columns
static func _box_blur(A: PackedFloat32Array, W: int, H: int, r: int, passes: int) -> PackedFloat32Array:
	var B := PackedFloat32Array()
	B.resize(A.size())
	for p in passes:
		for z in H:
			var acc := 0.0
			for x in range(-r, W + r):
				var xa := x + r
				var xb := x - r - 1
				if xa < W and xa >= 0:
					acc += A[z * W + xa]
				if xb >= 0 and xb < W:
					acc -= A[z * W + xb]
				if x >= 0 and x < W:
					B[z * W + x] = acc / (2 * r + 1)
		for x in W:
			var acc2 := 0.0
			for z in range(-r, H + r):
				var za := z + r
				var zb := z - r - 1
				if za < H and za >= 0:
					acc2 += B[za * W + x]
				if zb >= 0 and zb < H:
					acc2 -= B[zb * W + x]
				if z >= 0 and z < H:
					A[z * W + x] = acc2 / (2 * r + 1)
	return A


## a built kart repainted for another paint or livery (the garage's livery pictures): body and wheels
static func repaint(root: Node3D, spec: Dictionary, ri: int) -> void:
	var b := clampi(int(spec.get("b", 0)), 0, (info["bodies"] as Array).size() - 1)
	var cols := colours(spec, ri)
	var liv = (info.get("liv", []) as Array)[b] if b < (info.get("liv", []) as Array).size() else null
	for c in root.get_children():
		var nm := String(c.name)
		if nm == "body":
			_paint(c, cols, liv, ri)
		elif nm.ends_with("_hold"):
			pass   # (pc86) a held part: painted when built
		elif nm.begins_with("wheel_"):
			_paint(c, cols, null, ri, false, true)


## recolour the exported marker materials: paint (or the livery), dark trim, stripe
static func _paint(n: Node, cols: Dictionary, liv, ri: int, cloth := false, wheel := false, wset := false) -> void:
	var lv: Dictionary = cols["lv"]
	var meshes := n.find_children("*", "MeshInstance3D", true, false)
	if n is MeshInstance3D:
		meshes.push_front(n)   # the node itself (a body or wheel exported as one mesh)
	for mi in meshes:
		var m3 := mi as MeshInstance3D
		var mesh := m3.mesh
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var sm := mesh.surface_get_material(si) as BaseMaterial3D
			if sm == null:
				continue
			var nm := _marker(sm)
			var fmt: int = mesh.surface_get_format(si)
			if not nm.begins_with("g_") and _is_car_vc(sm, fmt):
				var re: Dictionary = cols.get(("rimall" if wset else "rimre") if wheel else "vcre", {})
				var pbr: Dictionary = cols.get(("rimallpbr" if wset else "rimpbr") if wheel else "vcpbr", {})
				m3.set_surface_override_material(si, car_vc_mat_pbr(pbr) if not pbr.is_empty() else car_vc_mat())
				if not re.is_empty():
					_style_vc(m3, si, re, (cols.get("cutw" if wset else "cut", []) as Array) if wheel else [])
				continue
			if (fmt & Mesh.ARRAY_FORMAT_COLOR) != 0 and not sm.vertex_color_use_as_albedo and not nm.begins_with("g_"):
				var c0 := sm.duplicate() as BaseMaterial3D
				c0.vertex_color_use_as_albedo = true
				m3.set_surface_override_material(si, c0)
			if wheel and cols.get("rimc") != null and nm.begins_with("g_paint"):
				# (pc82 / pc84, web patch 82) a code-built wheel: its spokes take the rim colour (its rim keeps the trim's)
				var rmm: Dictionary = cols.get("rimm", {})
				var rw := StandardMaterial3D.new()
				rw.albedo_color = cols["rimc"]
				rw.vertex_color_use_as_albedo = true
				rw.metallic = 0.95 if rmm.has("m") else 0.3
				rw.roughness = float(rmm.get("r", 0.2)) if rmm.has("m") else 0.38
				m3.set_surface_override_material(si, rw)
			elif nm.begins_with("g_paint"):
				var wrap: Texture2D = _texture("liv_%s.jpg" % String(lv["tex"])) if lv.has("tex") else null
				if wrap != null:
					# a wrap painted from a picture, on the body's own UVs (web liveryMaterial with lv.tex)
					var wm2 := StandardMaterial3D.new()
					wm2.albedo_texture = wrap
					wm2.vertex_color_use_as_albedo = true
					wm2.metallic = float(lv.get("m", 0.3))
					wm2.roughness = float(lv.get("r", 0.22))
					wm2.clearcoat_enabled = true
					wm2.clearcoat = 1.0
					wm2.clearcoat_roughness = 0.03
					wm2.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					m3.set_surface_override_material(si, wm2)
				elif not lv.is_empty() and liv != null and not lv.has("tex"):
					m3.set_surface_override_material(si, _livery_mat(lv, liv, ri))
				else:
					var pm := StandardMaterial3D.new()
					var pcol: Color = cols["paint"]
					# bright white paint keeps a little room so the clear coat's reflections show on it (as the liveries)
					pcol = pcol * (1.0 - 0.24 * smoothstep(0.6, 1.0, pcol.get_luminance()))
					pcol.a = 1.0
					pm.albedo_color = pcol
					pm.vertex_color_use_as_albedo = true
					# (a solid colour: a non-metal base under a sharp clear coat, as real paint: web v217 patch 62)
					pm.roughness = float(lv.get("r", 0.2)) if not lv.is_empty() else 0.36
					pm.metallic = minf(float(lv.get("m", 0.14)), 0.62) if not lv.is_empty() else 0.0
					var pmet: Array = cols.get("pmet", [])
					if not pmet.is_empty():
						pm.metallic = float(pmet[0])   # (pc87, web patch 91: gold, silver, bronze)
						pm.roughness = float(pmet[1])
						pm.clearcoat_roughness = 0.04
					pm.clearcoat_enabled = true
					pm.clearcoat = 1.0
					pm.clearcoat_roughness = 0.03 if not lv.is_empty() else 0.02
					m3.set_surface_override_material(si, pm)
			elif nm.begins_with("g_acc"):
				# (pc86, web patch 89 accM) an accent spot on a code-built kart: its own material until an accent is picked
				if cols.get("acc") != null:
					var am := sm.duplicate() as BaseMaterial3D
					am.albedo_color = cols["acc"]
					am.albedo_texture = null
					var amm: Dictionary = cols.get("accm", {})
					am.metallic = 0.9 if amm.has("m") else 0.35
					am.roughness = float(amm.get("r", 0.22)) if amm.has("m") else 0.32
					m3.set_surface_override_material(si, am)
			elif nm.begins_with("g_dark") or nm.begins_with("g_stripe"):
				var dm := StandardMaterial3D.new()
				var dark := nm.begins_with("g_dark")
				dm.albedo_color = cols["dark"] if dark else cols["stripe"]
				dm.vertex_color_use_as_albedo = true
				dm.roughness = 0.4 if dark else 0.3
				dm.metallic = 0.3 if dark else 0.1
				m3.set_surface_override_material(si, dm)
			elif cloth and sm.albedo_texture != null:
				m3.set_surface_override_material(si, _cloth(sm, cols))


## The imported cars, bikes and wheels draw every part but the paint with one material (the web's SH.carVC): the part's
## colour is in the vertex colours, and its finish (clear coat, roughness, metalness) comes from a 32 x 1 lookup picture,
## one pixel per kind of part, picked by the vertex's u coordinate. That picture isn't in the exported models, which then
## read as fully metal and fully rough everywhere: dark, flat metal all over. The table is the web's CAR_PBR.
const CAR_CLS := ["paint", "dark", "stripe", "tail", "light", "glass", "carbon", "metal", "rubber", "seat", "chrome", "rim",
	"disc", "caliper", "blue", "gunmetal", "green", "red", "bluem", "bronze", "white", "steel", "wood"]
const CAR_PBR := {"paint": [0.36, 0.0, 1.0],   # (web v217 patch 62: the solid finish)
	 "dark": [0.36, 0.25, 1.0], "stripe": [0.2, 0.32, 1.0],   # (paint and stripe glossier, less metal: web v210 patch49c)
	 "tail": [0.4, 0.0, 0.0],
	"light": [0.2, 0.0, 0.0], "glass": [0.05, 0.0, 1.0], "carbon": [0.36, 0.25, 1.0], "metal": [0.32, 0.9, 0.0],
	"rubber": [0.9, 0.0, 0.0], "seat": [0.8, 0.0, 0.0], "chrome": [0.1, 1.0, 0.0], "rim": [0.24, 0.95, 0.0],
	"disc": [0.45, 0.85, 0.0], "caliper": [0.35, 0.2, 0.8], "blue": [0.3, 0.0, 0.0], "gunmetal": [0.26, 0.9, 0.4],
	"green": [0.34, 0.6, 0.8], "red": [0.3, 0.5, 0.9], "bluem": [0.22, 0.85, 0.6], "bronze": [0.3, 0.95, 0.3], "white": [0.3, 0.0, 0.9],
	"steel": [0.42, 0.45, 0.3], "wood": [0.55, 0.0, 0.5]}   # (web v217: the Blender karts)
static var _car_vc: StandardMaterial3D = null


static func _is_car_vc(sm: BaseMaterial3D, fmt: int) -> bool:
	return sm.metallic > 0.99 and sm.roughness > 0.99 and sm.albedo_texture == null \
		and (fmt & Mesh.ARRAY_FORMAT_TEX_UV) != 0 and (fmt & Mesh.ARRAY_FORMAT_COLOR) != 0


## the parts' material: vertex colour, with roughness and metalness read from the lookup (green and blue, as the web's
## roughnessMap and metalnessMap) and the clear coat from a second one (its red)
static func car_vc_mat() -> StandardMaterial3D:
	if _car_vc != null:
		return _car_vc
	var rm := Image.create(32, 1, false, Image.FORMAT_RGBA8)
	var cc := Image.create(32, 1, false, Image.FORMAT_RGBA8)
	rm.fill(Color(1, 1, 0, 1))
	cc.fill(Color(0, 1, 0, 1))
	for i in CAR_CLS.size():
		var p: Array = CAR_PBR[CAR_CLS[i]]
		rm.set_pixel(i, 0, Color(1, float(p[0]), float(p[1]), 1))
		cc.set_pixel(i, 0, Color(float(p[2]), 1, 0, 1))
	var m := StandardMaterial3D.new()
	m.resource_name = "car_vc"
	m.vertex_color_use_as_albedo = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var rt := ImageTexture.create_from_image(rm)
	m.roughness = 1.0
	m.roughness_texture = rt
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic = 1.0
	m.metallic_texture = rt
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.metallic_specular = 0.5
	m.clearcoat_enabled = true
	m.clearcoat = 1.0
	m.clearcoat_roughness = 0.03
	m.clearcoat_texture = ImageTexture.create_from_image(cc)
	_car_vc = m
	return m


## (pc72) the parts' material with some classes' roughness and metalness changed (over: class -> [roughness, metalness]), cached
static var _car_vc_pbr := {}
static func car_vc_mat_pbr(over: Dictionary) -> StandardMaterial3D:
	var ks: Array = over.keys()
	ks.sort()
	var key := ""
	for c in ks:
		key += "%d:%.2f,%.2f|" % [c, float(over[c][0]), float(over[c][1])]
	if _car_vc_pbr.has(key):
		return _car_vc_pbr[key]
	var base := car_vc_mat()
	var m := base.duplicate() as StandardMaterial3D
	var img := (base.roughness_texture as ImageTexture).get_image()
	img = img.duplicate() as Image
	for c in ks:
		img.set_pixel(int(c), 0, Color(1, float(over[c][0]), float(over[c][1]), 1))
	var rt := ImageTexture.create_from_image(img)
	m.roughness_texture = rt
	m.metallic_texture = rt
	_car_vc_pbr[key] = m
	return m


## which marker a material is: kart bodies name theirs (g_paint, g_dark, g_stripe); the imported cars carry the marker colour
static func _marker(sm: BaseMaterial3D) -> String:
	var nm := String(sm.resource_name)
	if nm.begins_with("g_"):
		return nm
	var tags: Dictionary = info.get("mark", {}).get("tags", {})
	var c := sm.albedo_color
	for key in ["paint", "stripe", "dark"]:
		var t: PackedStringArray = String(tags.get(key, "")).split(",")
		if t.size() != 3:
			continue
		var lin := Color(float(t[0]) / 1000.0, float(t[1]) / 1000.0, float(t[2]) / 1000.0)
		var srgb := lin.linear_to_srgb()
		for want in [lin, srgb]:
			if absf(c.r - want.r) < 0.02 and absf(c.g - want.g) < 0.02 and absf(c.b - want.b) < 0.02:
				return "g_" + key
	return nm


## The livery shader holds all ninety-odd patterns, and the owner's Android tablet (Adreno 825) drew it with black blocks all over the
## paint (2026-12-26). There, each livery gets a shader with only its own pattern in it (and the race number only if it has one)
static var _liv_slim := {}
static func _livery_shader(pat: int, num: bool) -> Shader:
	var full: Shader = load("res://shaders/livery.gdshader")
	if not Droid.on() and OS.get_environment("CR_SLIM") != "1":
		return full
	var key := pat * 2 + int(num)
	if not _liv_slim.has(key):
		var code := slim_livery(full.code.replace("\r", ""), pat, num)
		var sh := Shader.new()
		sh.code = code
		_liv_slim[key] = sh if code != "" else full
	return _liv_slim[key]


static func slim_livery(code: String, pat: int, num: bool) -> String:
	var a := code.find("  if(lpat<34){switch(lpat){")
	var z := code.find("  if(uLNum>-.5&&abs(lnn.z)>.6){")
	var z2 := code.find("  if(abs(lnn.z)>.55){")
	if a < 0 or z < a or z2 < z:
		return ""
	var body := ""
	var c := code.find("  case %d:" % pat, a)
	if c >= 0 and c < z:
		var e := code.find("\n  case ", c + 4)
		var d := code.find("\n  default:", c)
		e = d if e < 0 or (d >= 0 and d < e) else e
		body = code.substr(c, e - c).strip_edges()
		body = body.substr(body.find(":") + 1)
		var b := body.rfind("break;")
		body = body.substr(0, b) + body.substr(b + 6)
	return code.substr(0, a) + body + "\n" + code.substr(z if num else z2)


static func _livery_mat(lv: Dictionary, liv: Dictionary, ri: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _livery_shader(int(lv.get("pat", 1)), bool(lv.get("num", false)))
	m.set_shader_parameter("uLA", Color(String(lv["A"])))
	m.set_shader_parameter("uLB", Color(String(lv["B"])))
	m.set_shader_parameter("uLC", Color(String(lv["C"])))
	m.set_shader_parameter("uLPat", float(lv.get("pat", 1)))
	var box: Array = liv["box"]
	m.set_shader_parameter("uLBox", Vector4(box[0], box[1], box[2], box[3]))
	m.set_shader_parameter("uLBelt", float(liv["belt"]))
	m.set_shader_parameter("uLNum", float(ri) if bool(lv.get("num", false)) else -1.0)
	if bool(lv.get("num", false)):
		# PC: each livery its own number (digits 1 to 8, one or two) and number design, unless the list sets them
		var hn := _hash(String(lv["id"]) + "#n")
		var nv := 1 + hn % 8
		if (hn >> 4) % 3 != 0:
			nv = nv * 10 + 1 + (hn >> 8) % 8
		m.set_shader_parameter("uLNumV", float(lv.get("nv", nv)))
		m.set_shader_parameter("uLNumS", float(lv.get("ns", (hn >> 12) % 6)))
	var np: Array = liv["numPos"]
	m.set_shader_parameter("uLNumPos", Vector2(np[0], np[1]))
	m.set_shader_parameter("uLNumTex", _texture("liv_num.png"))
	m.set_shader_parameter("uLDec", _texture("liv_dec.png"))
	var id := String(lv["id"])
	var h := _hash(id)
	var hw := _hash(id + "w")
	var dec := float(lv["dec"]) if lv.get("dec") != null else (-1.0 if h % 9 == 8 else float(h % 8))
	var word := float(lv["word"]) if lv.get("word") != null else (-1.0 if hw % 3 == 0 else float(hw % 8))
	m.set_shader_parameter("uLDecI", Vector3(dec, word, (float(box[1]) - float(box[0])) * 0.11))
	m.set_shader_parameter("uLQ", 2.0)
	var mm := float(lv.get("m", 0.3))
	var rr := float(lv.get("r", 0.3))
	var chrome := bool(lv.get("chrome", false)) or id == "chrome"
	m.set_shader_parameter("uLFl", 0.35 if chrome else minf(0.85, maxf(0.25, mm * 1.3)) * (0.55 if rr > 0.6 else 1.0))
	m.set_shader_parameter("metal", minf(mm, 0.92 if chrome else 0.62))
	m.set_shader_parameter("rough", rr)
	m.set_shader_parameter("coat", 1.0 if rr < 0.6 else 0.2)
	var xf := _mat4(liv["xf"])
	m.set_shader_parameter("liv_xf", Projection(xf))
	return m


## the web's hashS: h = h*31 + char, unsigned 32-bit, starting at 7
static func _hash(s: String) -> int:
	var h := 7
	for ch in s.to_utf8_buffer():
		h = (h * 31 + ch) & 0xffffffff
	return h


## glider cloth drawn in the marker colours: the PC recolours it with a small shader
static func _cloth(sm: BaseMaterial3D, cols: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/marker_tex.gdshader")
	m.set_shader_parameter("tex", sm.albedo_texture)
	m.set_shader_parameter("tint", sm.albedo_color)
	m.set_shader_parameter("mk_paint", Color(String(info["mark"]["paint"])))
	m.set_shader_parameter("mk_stripe", Color(String(info["mark"]["stripe"])))
	m.set_shader_parameter("mk_dark", Color(String(info["mark"]["dark"])))
	m.set_shader_parameter("c_paint", cols["paint"])
	m.set_shader_parameter("c_stripe", cols["stripe"])
	m.set_shader_parameter("c_dark", cols["dark"])
	m.set_shader_parameter("rough", sm.roughness)
	m.set_shader_parameter("double", sm.cull_mode == BaseMaterial3D.CULL_DISABLED)
	return m
