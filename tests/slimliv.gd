extends Node
## every livery pattern drawn with the full shader and with its own small one (KartBuilder.slim_livery): they must match
func _ready() -> void:
	var full: Shader = load("res://shaders/livery.gdshader")
	var vps := []
	for k in 2:
		var vp := SubViewport.new()
		vp.size = Vector2i(320, 200)
		vp.own_world_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var mi := MeshInstance3D.new()
		var bm := CapsuleMesh.new()
		bm.radius = 1.6
		bm.height = 9.0
		mi.mesh = bm
		mi.rotation.z = PI / 2.0
		var cam := Camera3D.new()
		cam.position = Vector3(0, 3, 7)
		cam.rotation.x = -0.4
		var sun := DirectionalLight3D.new()
		sun.rotation = Vector3(-0.8, 0.4, 0)
		for n in [mi, cam, sun]:
			vp.add_child(n)
		add_child(vp)
		vps.append([vp, mi])
	var bad := 0
	var part := int(OS.get_environment("T_PART"))   # one of four, run side by side; empty: all of them (slow)
	for pat in range(1, 94):
		if part > 0 and pat % 4 != part - 1:
			continue
		for num in [false, true]:
			var code := KartBuilder.slim_livery(full.code.replace("\r", ""), pat, num)
			for k in 2:
				var m := ShaderMaterial.new()
				m.shader = full
				if k == 1:
					m.shader = Shader.new()
					m.shader.code = code
				m.set_shader_parameter("uLPat", float(pat))
				m.set_shader_parameter("uLNum", 3.0 if num else -1.0)
				m.set_shader_parameter("uLNumS", float(pat % 6))
				m.set_shader_parameter("uLNumTex", KartBuilder._texture("liv_num.png"))
				m.set_shader_parameter("uLDec", KartBuilder._texture("liv_dec.png"))
				(vps[k][1] as MeshInstance3D).material_override = m
			for i in 3:
				await RenderingServer.frame_post_draw
			var a: Image = vps[0][0].get_texture().get_image()
			var b: Image = vps[1][0].get_texture().get_image()
			a.convert(Image.FORMAT_RGB8)
			b.convert(Image.FORMAT_RGB8)
			var r := a.compute_image_metrics(b, false)
			if code == "" or float(r["mean"]) > 0.05:
				bad += 1
				print("pattern %d number %s differs: mean %.3f max %.0f" % [pat, num, r["mean"], r["max"]])
			if pat == 80 and num:
				a.save_png("E:/godot/res/slim_a.png")
				b.save_png("E:/godot/res/slim_b.png")
	print("SLIM ", "PASS" if bad == 0 else "FAIL %d" % bad)
	get_tree().quit()
