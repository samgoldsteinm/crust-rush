extends Node
## The Achievements sheet at phone size: top and scrolled to the bottom, to build/menu/ach_*.png
var main: Node
var f := 0
func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/menu"))
func _shot(n: String) -> void:
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://build/menu/ach_%s.png" % n))
func _process(_d: float) -> void:
	f += 1
	if f == 10:
		if OS.get_environment("CR_ACH_HALF") != "":
			for i in Ach.LIST.size():
				if i % 2 == 0:
					(Ach.d["u"] as Dictionary)[String(Ach.LIST[i][0])] = 1
		main.menu.show_modal("ach")
	if f == 20:
		_shot("top")
		for sc in main.menu.modal.find_children("*", "ScrollContainer", true, false):
			(sc as ScrollContainer).scroll_vertical = 100000
	if f == 26:
		_shot("bottom")
		get_tree().quit()
