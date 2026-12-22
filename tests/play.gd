extends Node
## Plays the real game through its real screens and saves screenshots. Args: run=start|farm|trip|defend
var main: Node
var run := "start"
var shot_n := 0
var fail := 0

func _ready() -> void:
	G.no_save = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("run="): run = a.substr(4)
	get_window().size = Vector2i(540, 960)
	G.reset()
	if run != "start":
		var i := 0
		for b in ["emberpup", "mossback", "puddlepuff", "sparkwing", "pebblejaw", "moonwisp"]:
			var d := G.make_dragon(b, .6)
			d.grow = 1.0
			d.happy = 80.0
			d.personality = ["goofy", "sassy", "shy", "brave", "goofy", "shy"][i]
			G.add_dragon(d)
			i += 1
		G.scales = 2400; G.wood = 60; G.crystal = 20
		G.squad = [1, 4, 5]
		G.trips = 0 if run == "trip" else 4
		G.plots[0] = {"crop": "berry", "t0": G.now() - 100}
		G.plots[1] = {"crop": "melon", "t0": G.now() - 200}
		G.plots[2] = {"crop": "pepper", "t0": G.now() - 20}
		G.add_egg(G.make_dragon("cinderdrake"))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	get_tree().create_timer(75).timeout.connect(func(): print("PLAY timeout"); get_tree().quit(1))
	while not (main.view is Home): await get_tree().process_frame
	await wait(1.2)
	await call("_" + run)
	print("PLAY done fail=%d" % fail)
	get_tree().quit(fail)

func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	shot_n += 1
	get_viewport().get_texture().get_image().save_png("res://shots/%s_%02d_%s.png" % [run, shot_n, n])

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fail += 1

func btn(txt: String) -> Btn:
	for b in get_tree().root.find_children("*", "Button", true, false):
		if b is Btn and b.label and b.label.text == txt and b.is_visible_in_tree(): return b
	return null

func touch(p: Vector2, down: bool, i := 0) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i; e.position = _px(p); e.pressed = down
	Input.parse_input_event(e)

func drag(p: Vector2, rel: Vector2, vel := Vector2.ZERO, i := 0) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i; e.position = _px(p); e.relative = rel * _k(); e.velocity = vel * _k()
	Input.parse_input_event(e)

func _k() -> float:
	return get_viewport().get_screen_transform().get_scale().x

func _px(p: Vector2) -> Vector2:
	return get_viewport().get_screen_transform() * p

func tap(p: Vector2) -> void:
	touch(p, true); await wait(.05); touch(p, false); await wait(.05)

func _start() -> void:
	await shot("eggs")
	for b in get_tree().root.find_children("*", "Button", true, false):
		if b is Btn and b.custom_minimum_size == Vector2(188, 246):
			b.pressed.emit(); break
	await wait(1.6)
	for i in 3:
		main.view.hud.tapped.emit(); await wait(.45)
	await shot("crack")
	await wait(.6)
	await shot("born")
	while not btn("Welcome home!"): await wait(.1)
	await wait(.5)
	await shot("card")
	check(G.dragons.size() + G.eggs.size() + G.egg_bag.size() == 2, "second egg is already safe if you quit on the first card")
	btn("Welcome home!").pressed.emit()
	await wait(1.6)
	check(G.dragons.size() == 1 and G.eggs.size() == 1, "starter hatched, second egg in nest")
	await shot("farm")

func _farm() -> void:
	var h: Home = main.view
	await shot("farm")
	await tap(h._screen(HomeWorld.PLOTS[0] + Vector3(0, .3, 0)))
	await wait(.3)
	check(G.plots[0].crop == "", "tapping a ripe plot harvests it")
	await shot("harvest")
	h.hud.open_plant(0); await wait(.6); await shot("plant"); h.hud._close(); await wait(.3)
	h.hud.open_dragons(); await wait(.8); await shot("dragons"); h.hud._close(); await wait(.3)
	h.hud.open_breed(); await wait(.5)
	h.hud._pair = [G.dragons[0], G.dragons[2]]
	h.hud._breed_view(h.hud._sheet.body); await wait(.4); await shot("breed"); h.hud._close(); await wait(.3)
	h.hud.open_book(); await wait(.8); await shot("book"); h.hud._close(); await wait(.3)
	h.hud.open_build(); await wait(.6); await shot("build"); h.hud._close(); await wait(.3)
	h.hud.open_fly(); await wait(.6); await shot("fly"); h.hud._close(); await wait(.3)
	# care: feed by dragging from the tray to the mouth, for every personality
	for k in 4:
		var d: Dictionary = G.dragons[k]
		h.care(h.actor(d)); await wait(3.0)
		if k == 0: await shot("care")
		var before: float = d.full
		d.full = 40.0
		var food: String = d.love
		G.food[food] = 9
		d.happy = 60.0
		var from: Vector2 = h.hud._food_btn[food].get_global_rect().get_center()
		touch(from, true); await wait(.12)
		check(h._held == food, "%s: pressing food picks it up" % d.personality)
		for s in 34:
			if h._held == "": break
			var m := h._screen(h.cared.rig.mouth_pos()) + Vector2(0, 40)
			drag(from.lerp(m, minf(1.0, s / 12.0)), Vector2(4, -4), Vector2(100, -100)); await wait(.04)
			if s == 10 and k == 0: await shot("feed")
		touch(h._held_pos, false); await wait(.3)
		check(d.full > 40.0, "%s: food dragged to the mouth is eaten" % d.personality)
		if k == 1: await shot("eat")
		await wait(2.6)
		# rub the favourite spot
		var hearts0: int = int(G.st.get("petted", 0))
		h._rub_react = 0
		var sp := h._screen(h.cared.rig.spot_pos(d.spot))
		touch(sp, true)
		for s in 60:
			sp = h._screen(h.cared.rig.spot_pos(d.spot))
			drag(sp + Vector2(sin(s) * 26, 0), Vector2(36, 0)); await wait(.02)
			if s == 28 and k == 2: await shot("rub")
		touch(sp, false)
		check(int(G.st.get("petted", 0)) > hearts0, "%s: scratching the favourite spot (%s) counts" % [d.personality, d.spot])
		await wait(.6)
	h.end_care()
	await wait(1.0)
	# wash
	var w: Dictionary = G.dragons[3]
	w.dirt = .9
	h.care(h.actor(w)); await wait(2.4); await shot("dirty")
	h.cared.busy = false
	h.hold("sponge", Vector2(360, 1000))
	for s in 200:
		var c := h._screen(h.cared.rig.spot_pos("belly"))
		drag(c + Vector2(sin(s * .5) * 60, cos(s * .4) * 40), Vector2(20, 5), Vector2(700, 100)); await wait(.025)
		if s == 40: await shot("wash")
		if w.dirt <= 0.0: break
	check(w.dirt <= 0.01, "sponge cleans a muddy dragon")
	await wait(2.0)
	touch(Vector2(360, 800), false)
	# fetch
	h.care(h.actor(G.dragons[0])); await wait(1.8)
	h.cared.busy = false
	h.hold("ball", Vector2(360, 900))
	h._held_v = Vector2(100, -1700)
	h._release()
	await wait(.8); await shot("throw")
	var t0 := Time.get_ticks_msec()
	while h.cared.busy and Time.get_ticks_msec() - t0 < 16000:
		await wait(.1)
		if h.cared.carrying and shot_n < 21: await shot("fetch")
	check(not h.cared.busy, "fetch finishes and the dragon is free again")

func _trip() -> void:
	main._trip("trip")
	while not (main.view is Trip): await get_tree().process_frame
	var t: Trip = main.view
	await wait(1.6)
	await shot("start")
	var l0: Dictionary = {}
	for l in t.loot:
		if l.kind == "logs": l0 = l; break
	t.body.position = l0.pos + Vector3(3, 1.5, 3); t._cam_pos = t.body.position
	await wait(.4); await shot("forage")
	await tap(t.cam.unproject_position(l0.pos + Vector3(0, .4, 0)))
	await wait(1.2)
	check(int(t.bag.get("wood", 0)) > 0, "tapping logs swoops and grabs them")
	# stick
	var p0 := t.body.position
	touch(Vector2(170, 1080), true); await wait(.03)
	for s in 14:
		drag(Vector2(170, 1080 - s * 8), Vector2(0, -8)); await wait(.03)
	await wait(.5)
	check(t.body.position.z < p0.z - 2.0, "stick flies the dragon")
	touch(Vector2(170, 980), false)
	await wait(.3)
	# camp
	var c: Dictionary = t.camps[0]
	t.body.position = c.pos + Vector3(0, 1.5, 15); t._cam_pos = t.body.position; t.vel = Vector3.ZERO
	await wait(.8); await shot("camp")
	var blk: Dictionary = {}
	for b in t.blocks:
		if b.camp == c: blk = b; break
	var want: String = Trip.BLOCKS[blk.kind]
	for i in t.squad.size():
		if Data.by_id[t.squad[i].breed].element == want: t._swap_cd = 0; t.swap(i)
	check(t.element() == want, "swap to the dragon that opens the %s" % blk.kind)
	t.breath = 1.0
	if blk.kind == "boulder":
		t.body.position = blk.pos + Vector3(0, 1.5, 4)
		t.dive(Vector2(0, -1)); await wait(.2); await shot("dive")
	else:
		for tries in 3:
			t.breath = 1.0
			touch(Vector2(500, 500), true); await wait(.2)
			for s in 12:
				var q := t.cam.unproject_position(blk.pos + Vector3(-2.2 + s * .4, 0, 0))
				drag(q, Vector2(10, 0)); await wait(.03)
			touch(Vector2(500, 500), false)
			await wait(.35)
			if tries == 0: await shot("breath")
			await wait(1.6)
			if blk.hp <= 0: break
	check(blk.hp <= 0.0, "matching breath opens the way in")
	await wait(.4)
	# guard
	var g: Dictionary = c.guards[0]
	t.body.position = c.pos + Vector3(0, 1.5, 5); t._cam_pos = t.body.position
	await wait(.6); await shot("inside")
	var h0 := t.hearts
	g.state = "chase"; g.camp.alarm = .5
	g.rig.position = t.body.position + Vector3(2.5, 0, 0)
	await wait(.9); await shot("chased")
	check(t.hearts < h0, "a guard's bump costs a heart")
	t._safe = 5.0
	t.breath = 1.0
	t.patches.append({"node": Props.put(t, "fx_frost", g.rig.position), "pos": Vector3(g.rig.position.x, 0, g.rig.position.z), "t": 3.0, "el": "frost"})
	await wait(.2)
	check(g.state == "dazed", "breath dazes a guard")
	await shot("frozen")
	for l in t.loot:
		if l.kind == "chest" and l.camp == c: t._take(l)
	await wait(.5)
	c.alarm = 1.0
	await wait(.7); await shot("alarm")
	check(c.bell, "full alarm wakes the camp")
	t._left_ring = true
	t.body.position = Vector3(0, 1.5, 0); t._cam_pos = t.body.position
	await wait(1.2); await shot("ring")
	while not (main.view is Home): await wait(.1)
	await wait(2.2); await shot("results")
	check(btn("Collect") != null, "results card shows")
	var s0 := G.scales
	btn("Collect").pressed.emit()
	await wait(1.5)
	check(G.scales > s0 and int(G.st.get("raids", 0)) == 1, "loot is paid out and the camp counts")
	await shot("home")

func _defend() -> void:
	main._trip("defend")
	while not (main.view is Trip): await get_tree().process_frame
	var t: Trip = main.view
	await wait(5.5); await shot("raiders")
	var n := 0
	while not t.over and n < 260:
		n += 1
		for r in t.raiders:
			if r.state in ["grab", "flee"]:
				t.body.position = r.rig.position + Vector3(0, .4, 1.6)
				t._dash_cd = 0; t.dive(Vector2(0, -1))
				if t.saved == 1: await shot("foil")
				break
		await wait(.12)
	check(t.over and t.saved > 0, "raiders can be driven off (saved %d)" % t.saved)
	while not (main.view is Home): await wait(.1)
	await wait(2.0); await shot("result")
	check(G.defended == 1, "defence counted")
