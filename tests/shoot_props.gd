extends Node3D
func _ready() -> void:
	get_window().size = Vector2i(1600, 1100)
	add_child(Studio.sun())
	var we := WorldEnvironment.new(); we.environment = Studio.environment(); add_child(we)
	Props.mesh("crate")
	var i := 0
	for n in Props._meshes:
		if n.begins_with("isle"): continue
		Props.put(self, n, Vector3((i % 10) * 3.6, 0, (i / 10) * 4.2))
		i += 1
	Props.put(self, "isle_home", Vector3(16, -.02, 12), 0, 1.6)
	var c := Camera3D.new(); add_child(c); c.fov = 32
	c.look_at_from_position(Vector3(16, 30, 48), Vector3(16, 0, 12.5))
	for k in 5: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://shots/props.png")
	get_tree().quit()
