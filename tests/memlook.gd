extends Node
## What fills the memory: CR_MAP=<map>. Prints the engine's own memory and the graphics card's at the home screen and on the track,
## and the biggest textures (grouped by size and format), as on a phone with CR_PHONE_MENU=1.
var main: Node
var _shaders := {}
var _shown := {}
var _plain := StandardMaterial3D.new()


func _mb(x: float) -> String:
	return "%.0f MB" % (x / 1048576.0)


func _say(at: String) -> void:
	print("MEM %s: own %s, textures %s, meshes and buffers %s" % [at, _mb(Performance.get_monitor(Performance.MEMORY_STATIC)),
		_mb(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)), _mb(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED))])
	var seen := {}
	var by := {}
	var sum := 0
	for t: Texture2D in _textures(get_tree().root, seen):
		var img := t.get_image() if not (t is ViewportTexture) else null
		if img == null:
			continue
		var n := img.get_data_size()
		var k := "%dx%d fmt %d %s" % [img.get_width(), img.get_height(), img.get_format(), "mips" if img.has_mipmaps() else ""]
		if not by.has(k):
			by[k] = [0, 0, {}]
		sum += n
		by[k][0] += n
		by[k][1] += 1
		by[k][2][t.resource_path.get_file() if t.resource_path != "" else (t.get_class() + ":" + t.resource_name)] = true
	var vps := {}
	for v in get_tree().root.find_children("*", "SubViewport", true, false):
		vps[String(v.get_path()).right(60)] = [v.size, v.render_target_update_mode, v.msaa_3d, v.positional_shadow_atlas_size]
	print("  sub-viewports: ", vps, " root ", get_viewport().size, " atlas ", get_viewport().positional_shadow_atlas_size)
	print("  textures found in the scene: %s" % _mb(sum))
	var ks := by.keys()
	ks.sort_custom(func(a, b): return by[a][0] > by[b][0])
	for k in ks.slice(0, 26):
		print("  %s  x%d  %s  %s" % [_mb(by[k][0]), by[k][1], k, ", ".join((by[k][2] as Dictionary).keys().slice(0, 6))])


func _ready() -> void:
	print("MEM start: own %s" % _mb(Performance.get_monitor(Performance.MEMORY_STATIC)))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(12.0).timeout
	_say("after loading, state %s map %s" % [main.state, main.map_id if "map_id" in main else "?"])
	if OS.get_environment("SHOW") == "1":
		print("SHADERS %d kinds" % _shaders.size())
		for r in _shown:
			print("  S x%d %s" % [_shaders[r], _shown[r]])
	get_tree().quit()


func _textures(root: Node, seen: Dictionary) -> Array:
	var out: Array = []
	var todo: Array = [root]
	for f in DirAccess.get_files_at("res://scripts"):      # (what scripts keep for themselves)
		if f.ends_with(".gd"):
			var sc: Script = load("res://scripts/" + f)
			for m in RegEx.create_from_string("(?m)^static var (\\w+)").search_all(sc.source_code):
				var v = sc.get(m.get_string(1))
				for w in ([v] if v is Object else (v if v is Array else ((v as Dictionary).values() if v is Dictionary else []))):
					if w is Object and is_instance_valid(w):
						todo.append(w)
					elif w is Dictionary or w is Array:
						for w2 in (w if w is Array else (w as Dictionary).values()):
							if w2 is Object and is_instance_valid(w2):
								todo.append(w2)
	while not todo.is_empty():
		var o: Object = todo.pop_back()
		if o == null or seen.has(o.get_instance_id()):
			continue
		seen[o.get_instance_id()] = true
		if o is Texture2D:
			out.append(o)
		if o is BaseMaterial3D:
			var bm := o as BaseMaterial3D
			var f := []
			for p in bm.get_property_list():
				if (int(p["usage"]) & PROPERTY_USAGE_STORAGE) and p["type"] in [TYPE_BOOL, TYPE_INT] and bm.get(p["name"]) != _plain.get(p["name"]):
					f.append("%s=%s" % [p["name"], bm.get(p["name"])])
			for t2 in ["albedo_texture", "normal_texture", "roughness_texture", "metallic_texture", "emission_texture", "ao_texture"]:
				if bm.get(t2) != null:
					f.append(t2.get_slice("_", 0) + "_tex")
			var sr = ", ".join(f)
			_shaders[sr] = int(_shaders.get(sr, 0)) + 1
			_shown[sr] = sr
		elif o is ShaderMaterial and (o as ShaderMaterial).shader != null:
			var sr2 := (o as ShaderMaterial).shader.get_rid()
			_shaders[sr2] = int(_shaders.get(sr2, 0)) + 1
			_shown[sr2] = (o as ShaderMaterial).shader.resource_path + (" (code %d)" % (o as ShaderMaterial).shader.code.hash() if (o as ShaderMaterial).shader.resource_path == "" else "")
		if o is Node:
			todo.append_array((o as Node).get_children())
		if o is MeshInstance3D and (o as MeshInstance3D).mesh != null:
			for i in (o as MeshInstance3D).get_surface_override_material_count():
				todo.append((o as MeshInstance3D).get_active_material(i))
		if o is ShaderMaterial and (o as ShaderMaterial).shader != null:
			for u in (o as ShaderMaterial).shader.get_shader_uniform_list():
				var v = (o as ShaderMaterial).get_shader_parameter(u["name"])
				if v is Object:
					todo.append(v)
		for p in o.get_property_list():
			if p["type"] in [TYPE_OBJECT, TYPE_ARRAY, TYPE_DICTIONARY] and (int(p["usage"]) & (PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE)):
				var v2 = o.get(p["name"])
				if v2 is Resource or v2 is Node:
					todo.append(v2)
				elif v2 is Array or v2 is Dictionary:
					for w in (v2 if v2 is Array else (v2 as Dictionary).values()):
						if w is Resource or w is Node:
							todo.append(w)
	return out
