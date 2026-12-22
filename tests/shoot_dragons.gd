extends Node3D
## Contact sheets of dragons in poses. Args after --: mode=breeds|poses|anim breed=id state/action list
var cells: Array = []
var opts := {"mode": "breeds", "breed": "emberpup"}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		opts[kv[0]] = kv[1]
	get_window().size = Vector2i(1500, 1120)
	var list: Array = []
	if opts.mode == "breeds":
		for b in Data.breeds:
			list.append([b.id, opts.get("state", "idle"), "", 0.0])
	elif opts.mode == "poses":
		for s in ["idle", "sit", "lie", "sleep", "walk", "run", "fly", "dazed"]:
			list.append([opts.breed, s, "", 0.0])
		for a in ["eat:.12", "roar:.5", "roll:.5", "look_away:.5"]:
			list.append([opts.breed, "idle", a.split(":")[0], float(a.split(":")[1])])
	else:
		for i in 12:
			list.append([opts.breed, opts.get("state", "idle"), opts.get("action", ""), (i + .5) / 12.0])
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 0)
	grid.add_theme_constant_override("v_separation", 0)
	add_child(grid)
	for c in list:
		var vc := SubViewportContainer.new()
		var vp := SubViewport.new()
		vp.size = Vector2i(375, 373)
		vp.own_world_3d = true
		vp.msaa_3d = Viewport.MSAA_4X
		vc.add_child(vp)
		grid.add_child(vc)
		Studio.build(vp)
		var d := DragonRig.create(c[0])
		vp.add_child(d)
		var cam := Camera3D.new()
		vp.add_child(cam)
		cam.fov = 28
		var h: float = d.meta.height
		var tgt := Vector3(0, h * (.95 if c[1] == "fly" else .50), -.25)
		var ang := deg_to_rad(float(opts.get("yaw", "32")))
		var dist: float = {"chonk": 5.4, "drake": 8.6, "serpent": 7.6}[d.shape] * float(opts.get("zoom", "1"))
		if opts.get("head", "") != "":
			tgt = Vector3(0, d._rest["head"].y + .1, d._rest["head"].z)
			dist *= .42
		cam.look_at_from_position(tgt + Vector3(sin(ang) * dist, dist * .22, cos(ang) * dist), tgt)
		d.set_process(false)
		d.mat.set_shader_parameter("dirt", float(opts.get("dirt", "0")))
		match c[1]:
			"walk": d.speed = .9
			"run": d.speed = 3.4
			"fly": d.state = "fly"; d.fly_speed = float(opts.get("fly", ".5"))
			_: d.state = c[1]
		for i in 50 + cells.size() * 4:
			d._time += .0166
			d.step(.0166)
		if c[2] != "":
			var dur := 2.0
			d.play(c[2], dur)
			while d._act_n < c[3]:
				d._time += .0166
				d.step(.0166)
		elif opts.mode == "anim":
			for i in cells.size() * 4:
				d._time += .0166
				d.step(.0166)
		cells.append(d)
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://shots/%s.png" % opts.get("out", "dragons"))
	get_tree().quit()
