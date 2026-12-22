extends Node3D
## Renders assets/portraits/<breed>.png with a transparent background.
func _ready() -> void:
	get_window().size = Vector2i(300, 300)
	for b in Data.breeds:
		var vp := SubViewport.new()
		vp.size = Vector2i(320, 320)
		vp.own_world_3d = true
		vp.transparent_bg = true
		vp.msaa_3d = Viewport.MSAA_8X
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
		var we := WorldEnvironment.new()
		we.environment = Studio.environment()
		we.environment.background_mode = Environment.BG_CLEAR_COLOR
		vp.add_child(we)
		vp.add_child(Studio.sun(false))
		var d := DragonRig.create(b.id)
		vp.add_child(d)
		for h in d.halos: h.visible = false
		d.set_process(false)
		d.mood = .8
		for i in 60:
			d._time += .0166
			d.step(.0166)
		var cam := Camera3D.new()
		vp.add_child(cam)
		cam.fov = 26
		var head: Vector3 = d._rest["head"]
		var k: float = {"chonk": 1.0, "drake": .92, "serpent": .92}[d.shape]
		var tgt := head + Vector3(.0, {"chonk": .06, "drake": .10, "serpent": .14}[d.shape], .02)
		cam.look_at_from_position(tgt + Vector3(2.0, .75, 3.6) * k, tgt)
		for i in 4: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png("res://assets/portraits/%s.png" % b.id)
		vp.queue_free()
	get_tree().quit()
