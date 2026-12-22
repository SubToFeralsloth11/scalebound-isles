class_name Home
extends Node3D
## The farm screen: pan and zoom around the base, tap things, care for dragons, hatch eggs.

signal fly_away
signal invaded

const MAX_SHOWN := 8

var world: HomeWorld
var cam: Camera3D
var hud: HomeHud
var fishing: Fishing
var digs: Array = []        ## snacks dragons dug up: {food, node, pos}
var actors: Array[HomeDragon] = []
var mode := "farm"          ## farm, care, fish, scene
var cared: HomeDragon

var _focus := Vector3(0, 0, 1.5)
var _dist := 23.0
var _pitch := 50.0
var _look := Vector3.ZERO
var _cam_goal := Transform3D()
var _pan_v := Vector3.ZERO
var _touch := {}
var _moved := 0.0
var _press_t := 0.0
var _press_pos := Vector2.ZERO
var _pinch := 0.0
var _harvest_drag := false
var _held := ""
var _held_node: Node3D
var _held_pos := Vector2.ZERO
var _held_v := Vector2.ZERO
var _near_t := 0.0
var _rub := 0.0
var _rub_idle := 1.0
var _rub_spot := ""
var _rub_react := 0.0
var _scrub := 0.0
var _ball_v := Vector3.ZERO
var _ball: Node3D
var _bubbles := {}
var _tick := 0.0
var _shake := 0.0
var _dig_t := 14.0
var _bee_t := 0.0


func _ready() -> void:
	var we := WorldEnvironment.new()
	we.environment = Studio.environment()
	add_child(we)
	add_child(Studio.sun(G.settings.shadows))
	world = HomeWorld.new()
	add_child(world)
	cam = Camera3D.new()
	cam.fov = 42
	cam.far = 160
	add_child(cam)
	hud = HomeHud.new()
	hud.home = self
	add_child(hud)
	fishing = Fishing.new()
	fishing.home = self
	add_child(fishing)
	sync_dragons()
	_cam_goal = _farm_cam()
	cam.global_transform = _cam_goal
	G.changed.connect(_on_changed)
	Sfx.scene("home")
	if not G.report.is_empty():
		hud.offline_report.call_deferred(G.report)
		G.report = {}


func _on_changed() -> void:
	if actors.size() != mini(MAX_SHOWN, G.dragons.size()):
		sync_dragons()


func sync_dragons() -> void:
	var ids := {}
	for a in actors.duplicate():
		if G.dragon(a.d.id).is_empty():
			actors.erase(a)
			a.queue_free()
		else:
			ids[a.d.id] = true
	# Squad first, then the newest dragons.
	var order: Array = G.squad_dragons()
	for i in range(G.dragons.size() - 1, -1, -1):
		if not order.has(G.dragons[i]):
			order.append(G.dragons[i])
	for d in order:
		if actors.size() >= MAX_SHOWN:
			break
		if not ids.has(d.id):
			spawn(d)


func spawn(d: Dictionary) -> HomeDragon:
	var a := HomeDragon.new()
	add_child(a)
	a.setup(d, world)
	a.cam = cam
	actors.append(a)
	return a


func actor(d: Dictionary) -> HomeDragon:
	for a in actors:
		if a.d.id == d.id:
			return a
	if actors.size() >= MAX_SHOWN:
		var o: HomeDragon = actors[-1]
		actors.erase(o)
		o.queue_free()
	return spawn(d)


# --- camera -------------------------------------------------------------------------------------------

func _farm_cam() -> Transform3D:
	var p := deg_to_rad(_pitch)
	var off := Vector3(0, sin(p), cos(p)) * _dist
	return Transform3D(Basis(), _focus + off).looking_at(_focus, Vector3.UP)


func _care_cam() -> Transform3D:
	var a := cared
	var s := G.size_of(a.d)
	var dist: float = {"chonk": 5.6, "drake": 8.4, "serpent": 7.2}[a.rig.shape] * maxf(s, .62)
	var h: float = a.rig.meta.height * s
	var vs := get_viewport().get_visible_rect().size
	if vs.x > vs.y:
		dist *= .85
	var t := Vector3(a.position.x, h * .42, a.position.z)
	if _ball or a.carrying:
		dist *= 1.55
	var p := t + Vector3(.0, dist * .24, dist)
	return Transform3D(Basis(), p).looking_at(t - Vector3(0, h * .10, 0), Vector3.UP)


func _process(dt: float) -> void:
	_tick += dt
	if mode == "farm":
		_focus += _pan_v * dt
		_pan_v = _pan_v.lerp(Vector3.ZERO, 1.0 - exp(-5.0 * dt))
		var flat := Vector2(_focus.x, _focus.z)
		if flat.length() > 11.0:
			flat = flat.normalized() * 11.0
			_focus = Vector3(flat.x, 0, flat.y)
		_cam_goal = _farm_cam()
	elif mode == "care" and is_instance_valid(cared):
		_cam_goal = _care_cam()
		_care(dt)
	elif mode == "fish":
		_cam_goal = fishing.camera(get_viewport().get_visible_rect().size)
		# Nobody wanders between you and the water.
		for o in actors:
			o.visible = o.position.z < HomeWorld.POND.z + 1.0 or absf(o.position.x - HomeWorld.POND.x) > 6.0
	var k := 1.0 - exp(-(16.0 if mode == "farm" and _touch.size() else 5.5) * dt)
	cam.global_transform = cam.global_transform.interpolate_with(_cam_goal, k)
	if _shake > .001:
		_shake = lerpf(_shake, 0.0, dt * 8.0)
		cam.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * _shake
	if _ball:
		_ball_step(dt)
	if _tick > .25:
		_tick = 0.0
		_slow()
	for i in world.crops.size():
		if world.crops[i]:
			world.update_plot(i)


func _slow() -> void:
	for i in G.plots.size():
		var pr := G.plot_progress(i)
		_bubble("p%d" % i, HomeWorld.PLOTS[i] + Vector3(0, 1.7, 0), String(G.plots[i].crop) if pr >= 1.0 else "")
	world.update_eggs()
	for i in G.eggs.size():
		var ready := G.egg_left(G.eggs[i]) <= 0.0
		_bubble("e%d" % i, HomeWorld.NESTS[i] + Vector3(0, 2.3, 0), "egg" if ready else "")
		if ready and world.egg_nodes[i] and randf() < .35:
			_wobble(world.egg_nodes[i], .16)
	for i in range(G.eggs.size(), 3):
		_bubble("e%d" % i, Vector3.ZERO, "")
	_bubble("pond", HomeWorld.POND + Vector3(0, 2.0, 0), "rod" if G.stock("pond") >= 3 else "")
	_bubble("hive", HomeWorld.HIVE + Vector3(0, 2.9, 0), "honey" if G.stock("hive") >= 2 else "")
	_bubble("tree", HomeWorld.TREE + Vector3(0, 4.6, 0), "nut" if G.stock("tree") >= 3 else "")
	for q in digs:
		_bubble("g%d" % q.node.get_instance_id(), q.pos + Vector3(0, 1.5, 0), q.food)
	_bee_t -= .25
	if _bee_t <= 0.0 and mode == "farm" and G.stock("hive") > 0:
		_bee_t = 1.4
		_bees(1)
	if mode == "farm":
		_dig_t -= .25
		if _dig_t <= 0.0:
			_dig_t = randf_range(35, 70)
			_dig()
	for a in actors:
		var want := ""
		if mode == "farm" and a.rig.state != "sleep":
			if a.d.full < 22:
				want = "food"
			elif a.d.dirt > .72:
				want = "sponge"
			elif a.d.happy < 25:
				want = "heart"
		_bubble("d%d" % a.d.id, a.position + Vector3(0, a.rig.meta.height * a.rig.scale.y + .75, 0), want)
	hud.tick()
	# Raiders turn up now and then, only while you are looking at the farm.
	if mode == "farm" and G.trips >= 3 and G.dragons.size() >= 2 and G.now() > G.raid_at and hud.quiet():
		G.raid_at = G.now() + randf_range(420, 800) * (1.0 + G.up.walls * .25)
		invaded.emit()


func _bubble(key: String, pos: Vector3, ic: String) -> void:
	var b = _bubbles.get(key)
	if ic == "" or mode != "farm":
		if b:
			b.queue_free()
			_bubbles.erase(key)
		return
	if not b:
		b = Node3D.new()
		add_child(b)
		var bg := Sprite3D.new()
		bg.texture = FX.dot()
		bg.modulate = Color(1, 1, 1, .95)
		bg.pixel_size = .032
		bg.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		bg.no_depth_test = true
		bg.render_priority = 1
		b.add_child(bg)
		var s := Sprite3D.new()
		s.pixel_size = .0088
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.no_depth_test = true
		s.render_priority = 2
		b.add_child(s)
		_bubbles[key] = b
		b.scale = Vector3.ONE * .1
		b.create_tween().tween_property(b, "scale", Vector3.ONE, .4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	b.get_child(1).texture = UI.tex(ic)
	b.position = pos + Vector3(0, sin(Time.get_ticks_msec() * .004) * .08, 0)


# --- input --------------------------------------------------------------------------------------------

func _input(e: InputEvent) -> void:
	if _held == "":
		return
	if e is InputEventScreenDrag:
		_held_v = _held_v.lerp(e.velocity, .5)
		_held_pos = e.position
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenTouch and not e.pressed:
		_held_pos = e.position
		_release()
		get_viewport().set_input_as_handled()


func _unhandled_input(e: InputEvent) -> void:
	if mode == "scene":
		return
	if mode == "fish":
		if e is InputEventScreenTouch and e.index == 0:
			if e.pressed:
				fishing.press(e.position)
			else:
				fishing.release()
		return
	if e is InputEventMouseButton and e.pressed and mode == "farm":
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = clampf(_dist * .93, 13, 36)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = clampf(_dist * 1.07, 13, 36)
	if e is InputEventScreenTouch:
		if e.pressed:
			_touch[e.index] = e.position
			_moved = 0.0
			_press_t = Time.get_ticks_msec() * .001
			_press_pos = e.position
			_pan_v = Vector3.ZERO
			_harvest_drag = false
			if mode == "farm" and _touch.size() == 1:
				var p := _plot_at(e.position)
				if p >= 0 and G.plot_progress(p) >= 1.0:
					_harvest_drag = true
					_harvest(p)
		else:
			_touch.erase(e.index)
			_pinch = 0.0
			if _moved < 16.0 and not _harvest_drag and Time.get_ticks_msec() * .001 - _press_t < .4:
				_tap(e.position)
	elif e is InputEventScreenDrag and _touch.has(e.index):
		_touch[e.index] = e.position
		_moved += e.relative.length()
		if mode == "farm":
			if _touch.size() >= 2:
				var v: Array = _touch.values()
				var d: float = (v[0] as Vector2).distance_to(v[1])
				if _pinch > 0.0:
					_dist = clampf(_dist * _pinch / maxf(d, 1.0), 13, 36)
				_pinch = d
			elif _harvest_drag:
				var p := _plot_at(e.position)
				if p >= 0 and G.plot_progress(p) >= 1.0:
					_harvest(p)
			elif _moved > 10.0:
				var k := _dist / get_viewport().get_visible_rect().size.y * .92
				var m := Vector3(-e.relative.x, 0, -e.relative.y * 1.3) * k
				_focus += m
				_pan_v = Vector3(-e.velocity.x, 0, -e.velocity.y * 1.3) * k * .7
		elif mode == "care":
			_rub_at(e.position, e.relative)


func _screen(p: Vector3) -> Vector2:
	return cam.unproject_position(p)


func _px(p: Vector3, r: float) -> float:
	return _screen(p).distance_to(_screen(p + cam.global_basis.x * r))


func _plot_at(s: Vector2) -> int:
	for i in G.plots.size():
		var p: Vector3 = HomeWorld.PLOTS[i] + Vector3(0, .3, 0)
		if _screen(p).distance_to(s) < _px(p, 1.05):
			return i
	return -1


func _tap(s: Vector2) -> void:
	if mode == "care":
		var h := cared.rig.bone_pos("head")
		if _screen(h).distance_to(s) < _px(h, .6):
			cared.do("nuzzle" if cared.d.personality != "sassy" else "look_away")
			Sfx.play("rub", -8)
		return
	var best := 1.0
	var pick := Callable()
	var tests: Array = []
	for a in actors:
		tests.append([a.position + Vector3(0, .8 * a.rig.scale.y, 0), 1.25, care.bind(a)])
	for i in G.eggs.size():
		tests.append([HomeWorld.NESTS[i] + Vector3(0, .7, 0), 1.3, tap_egg.bind(i)])
	for i in range(G.eggs.size(), G.nest_count()):
		tests.append([HomeWorld.NESTS[i] + Vector3(0, .4, 0), 1.2, hud.open_breed])
	for i in G.plots.size():
		tests.append([HomeWorld.PLOTS[i] + Vector3(0, .3, 0), 1.1, hud.open_plant.bind(i)])
	for q in digs:
		tests.append([q.pos + Vector3(0, .4, 0), 1.3, tap_dig.bind(q)])
	tests.append([HomeWorld.POND + Vector3(0, .4, 0), 2.8, start_fish])
	tests.append([HomeWorld.HIVE + Vector3(0, 1.0, 0), 1.4, tap_hive])
	tests.append([HomeWorld.TREE + Vector3(0, 2.0, 0), 2.2, tap_tree])
	tests.append([Vector3(0, 1.6, -9.8), 2.6, hud.open_dragons])
	tests.append([Vector3(8.2, .6, 5.0), 2.4, hud.open_build])
	tests.append([Vector3(0, 1.0, HomeWorld.WALL), 2.2, hud.open_fly])
	for t in tests:
		var d := _screen(t[0]).distance_to(s) / maxf(1.0, _px(t[0], t[1]))
		if d < best:
			best = d
			pick = t[2]
	if pick.is_valid():
		Sfx.buzz(8)
		pick.call()
	else:
		var from := cam.project_ray_origin(s)
		var dir := cam.project_ray_normal(s)
		if dir.y < -.05:
			var g := from - dir * (from.y / dir.y)
			FX.sparkle(self, g + Vector3(0, .2, 0), Color("#e8ffb0"), 6, .14)


func start_fish() -> void:
	mode = "fish"
	_touch.clear()
	_pan_v = Vector3.ZERO
	hud.bars(false)
	Sfx.play("splash", -9)
	fishing.start()
	_slow()


func end_fish() -> void:
	if mode != "fish" or fishing.state == "show":
		return
	fishing.stop()
	mode = "farm"
	for o in actors:
		o.visible = true
	_focus = HomeWorld.POND + Vector3(-1.5, 0, 2.0)
	hud.bars(true)
	hud.refresh()


## Every tap shakes a couple of nuts loose; they bounce, then fly into the bag.
func tap_tree() -> void:
	var tr := world.tree
	var tw := tr.create_tween()
	for k in 5:
		tw.tween_property(tr, "rotation:z", .07 * (1 if k % 2 == 0 else -1) * (1.0 - k * .17), .06)
	tw.tween_property(tr, "rotation:z", 0.0, .06)
	Sfx.play("pluck", -4, .8)
	FX.burst(self, HomeWorld.TREE + Vector3(0, 2.8, 0), {"n": 9, "speed": 2.0, "size": .24, "color": Color("#e08f3a"), "gravity": Vector3(0, -3, 0), "radius": 1.0, "life": 1.3, "spread": 120.0})
	var n := G.take_wild("tree", 2)
	if n == 0:
		hud.toast("Shaken bare. Nuts grow back soon.", "clock")
		return
	G.count("gathered", n)
	for i in n:
		var a := randf_range(-.4, 1.9)
		var from := HomeWorld.TREE + Vector3(cos(a) * .9, 2.5, sin(a) * .9)
		var to := HomeWorld.TREE + Vector3(cos(a) * 2.1, .02, sin(a) * 2.1)
		var nut := Props.put(self, "nut", from, a, 1.5)
		var fall := nut.create_tween()
		fall.tween_interval(i * .12 + .01)
		fall.tween_property(nut, "position", to, .75).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		fall.tween_callback(func():
			hud.gain_food("nut", 1, _screen(to + Vector3(0, .4, 0)))
			nut.queue_free())


func tap_hive() -> void:
	var h := world.hive
	var tw := h.create_tween()
	tw.tween_property(h, "scale", Vector3(1.45, 1.22, 1.45), .09)
	tw.tween_property(h, "scale", Vector3.ONE * 1.35, .3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_bees(3)
	var n := G.take_wild("hive", 99)
	if n == 0:
		hud.toast("The bees are still working on it.", "clock")
		return
	Sfx.play("lick", -5)
	G.count("gathered", n)
	FX.sparkle(self, HomeWorld.HIVE + Vector3(0, 1.4, .4), Color("#ffc02e"), 14, .28)
	hud.gain_food("honey", n, _screen(HomeWorld.HIVE + Vector3(0, 1.4, 0)))


## Bees loop once around the hive and duck back in.
func _bees(n: int) -> void:
	for i in n:
		var b := Props.put(self, "bee", HomeWorld.HIVE + Vector3(0, 1.2, .5), 0, .8, false)
		var a0 := randf() * TAU
		var hi := randf_range(1.3, 2.1)
		var tw := b.create_tween()
		tw.tween_method(func(k: float):
			var a := a0 + k * TAU
			var r := .4 + sin(k * PI) * .9
			b.position = HomeWorld.HIVE + Vector3(cos(a) * r, hi + sin(k * 17.0) * .12, sin(a) * r)
			b.rotation.y = -a, 0.0, 1.0, randf_range(2.0, 3.2))
		tw.tween_callback(b.queue_free)


## A happy dragon noses around and turns up a snack.
func _dig() -> void:
	if digs.size() >= 3:
		return
	var ready := actors.filter(func(a: HomeDragon): return not a.busy and a.rig.state != "sleep" and a.d.happy > 40.0)
	if ready.is_empty():
		return
	var a: HomeDragon = ready.pick_random()
	if not await a.dig() or not is_instance_valid(a):
		return
	var at := a.position + Vector3(sin(a._yaw), 0, cos(a._yaw)) * 1.2
	at.y = 0
	var f: String = Data.DIGS[Data.by_id[a.d.breed].element].pick_random()
	Sfx.play("dig", -9)
	FX.burst(self, at + Vector3(0, .2, 0), {"n": 12, "speed": 3.6, "size": .22, "color": Color("#a86f4a"), "gravity": Vector3(0, -9, 0), "radius": .3})
	var n := Props.put(self, "food_" + f, at, randf() * TAU, .1)
	n.create_tween().tween_property(n, "scale", Vector3.ONE * 1.5, .5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	digs.append({"food": f, "node": n, "pos": at})
	if mode == "farm":
		hud.toast("%s dug something up!" % a.d.name, "paw")


func tap_dig(q: Dictionary) -> void:
	digs.erase(q)
	_bubble("g%d" % q.node.get_instance_id(), Vector3.ZERO, "")
	q.node.queue_free()
	Sfx.play("pluck", -4)
	FX.sparkle(self, q.pos + Vector3(0, .4, 0), Data.FOODS[q.food].col, 10, .24)
	G.count("gathered")
	hud.gain_food(q.food, 1, _screen(q.pos + Vector3(0, .6, 0)))


func _harvest(i: int) -> void:
	var crop: String = G.plots[i].crop
	var p: Vector3 = HomeWorld.PLOTS[i]
	var n := G.harvest(i)
	G.food[crop] -= n
	Sfx.play("pluck", -3)
	Sfx.buzz(14)
	FX.burst(self, p + Vector3(0, .6, 0), {"n": 10, "speed": 3.2, "size": .2, "color": Data.FOODS[crop].col, "gravity": Vector3(0, -8, 0), "radius": .5})
	hud.gain_food(crop, n, _screen(p + Vector3(0, .8, 0)))
	G.count("harvested")
	world.update_plot(i)


func plant(i: int, crop: String) -> bool:
	if not G.plant(i, crop):
		Sfx.play("ui_error", -6)
		return false
	G.count("planted")
	Sfx.play("dig", -4)
	FX.burst(self, HomeWorld.PLOTS[i] + Vector3(0, .4, 0), {"n": 9, "speed": 2.4, "size": .2, "color": Color("#a86f4a"), "gravity": Vector3(0, -8, 0), "radius": .5})
	world.update_plot(i)
	return true


# --- eggs ---------------------------------------------------------------------------------------------

func _wobble(n: Node3D, amt := .22) -> void:
	var tw := n.create_tween()
	for k in 4:
		tw.tween_property(n, "rotation:z", amt * (1 if k % 2 == 0 else -1) * (1.0 - k * .2), .07)
	tw.tween_property(n, "rotation:z", 0.0, .08)


func tap_egg(i: int) -> void:
	var e: Dictionary = G.eggs[i]
	var n: Node3D = world.egg_nodes[i]
	if G.egg_left(e) > 0.0:
		_wobble(n)
		Sfx.play("egg_wobble", -4)
		if G.warm_egg(e, maxf(2.0, e.dur * .01)):
			FX.hearts(self, n.position + Vector3(0, 1.0, 0), 2)
		else:
			hud.toast("Warm and cosy. It just needs time.", "clock")
		hud.show_egg(i)
	else:
		hatch(e, n)


## Camera swoops in, the egg cracks as you tap, then the baby bursts out.
func hatch(e: Dictionary, n: Node3D) -> void:
	mode = "scene"
	hud.bars(false)
	var p := n.position
	_cam_goal = Transform3D(Basis(), p + Vector3(0, 2.4, 5.2)).looking_at(p + Vector3(0, .8, 0))
	hud.hint("Tap the egg!")
	Sfx.play("egg_wobble", -2)
	_wobble(n)
	for k in 3:
		await hud.tapped
		_wobble(n, .3 + k * .1)
		Sfx.play("egg_crack", -1, 1.0 - k * .08)
		Sfx.buzz(20 + k * 10)
		_shake = .04 + k * .03
		FX.burst(self, p + Vector3(0, .9, 0), {"n": 5 + k * 3, "speed": 2.6, "size": .16, "color": Data.color(e.breed, "body"), "gravity": Vector3(0, -7, 0), "spread": 90.0})
	hud.hint("")
	await get_tree().create_timer(.35).timeout
	Sfx.play("egg_hatch", 0)
	Sfx.buzz(70)
	_shake = .2
	hud.flash(Data.color(e.breed, "glow"))
	var d := G.hatch(e)
	world.update_eggs()
	FX.burst(self, p + Vector3(0, .8, 0), {"n": 26, "speed": 5.5, "size": .24, "color": Data.color(d.breed, "body").lightened(.3), "gravity": Vector3(0, -8, 0), "spread": 110.0})
	FX.sparkle(self, p + Vector3(0, .9, 0), Data.color(d.breed, "glow"), 26, .34)
	var a := actor(d)
	a.position = p + Vector3(0, .3, 0)
	a._yaw = 0.0
	a.busy = true
	a.halt()
	a.rig.stop_action()
	a.rig.state = "idle"
	a.rig.look = cam.global_position
	a.rig.look_w = 1.0
	a.rig.scale = Vector3.ONE * .1
	a.set_process(false)
	a.rotation.y = 0
	var tw := a.create_tween()
	tw.tween_property(a.rig, "scale", Vector3.ONE * G.size_of(d), .55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	a.rig.play("shake", 1.2)
	Sfx.cue("baby_squeak", 1.0, 3)
	await get_tree().create_timer(1.3).timeout
	a.rig.play("hop", 1.2)
	await get_tree().create_timer(1.0).timeout
	Sfx.play("discover" if d.first else "success", -3)
	await hud.hatched(d)
	a.set_process(true)
	a.busy = false
	a.go(p + Vector3(randf_range(1, 2.4), 0, 2.4))
	mode = "farm"
	_focus = Vector3(p.x * .6, 0, p.z + 3)
	hud.bars(true)


# --- care ---------------------------------------------------------------------------------------------

func care(a: HomeDragon) -> void:
	if cared:
		cared.leave_focus()
	cared = a
	mode = "care"
	# Grooming happens on the plaza, where nothing blocks the view.
	a.position = Vector3(0, 0, 1.0)
	for o in actors:
		o.visible = true
	a.enter_focus(cam)
	var ang := .42 if a.d.id % 2 == 0 else -.42
	a.face_to(a.position + Vector3(sin(ang), 0, cos(ang)), .5)
	_slow()
	hud.open_care(a)


func care_step(dir: int) -> void:
	var i := actors.find(cared)
	care(actors[wrapi(i + dir, 0, actors.size())])


func end_care() -> void:
	if cared:
		cared.leave_focus()
		_focus = Vector3(cared.position.x, 0, cared.position.z)
	cared = null
	mode = "farm"
	for o in actors:
		o.visible = true
	_drop()
	if _ball:
		_ball.queue_free()
		_ball = null
	hud.close_care()


func hold(kind: String, at: Vector2) -> void:
	if mode != "care" or _held != "" or cared.busy:
		return
	if Data.FOODS.has(kind) and int(G.food.get(kind, 0)) <= 0:
		Sfx.play("ui_error", -8)
		hud.toast("No %s left. Grow or find more." % Data.FOODS[kind].name, kind)
		return
	_held = kind
	_held_pos = at
	_held_v = Vector2.ZERO
	_near_t = 0.0
	_held_node = Props.make("food_" + kind if Data.FOODS.has(kind) else kind)
	add_child(_held_node)
	_held_node.scale = Vector3.ONE * .1
	_held_node.create_tween().tween_property(_held_node, "scale", Vector3.ONE * 1.1, .2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_place_held()
	cared.rig.look_w = 1.0


func _place_held() -> void:
	var depth := cam.global_position.distance_to(cared.rig.mouth_pos()) * .93
	_held_node.global_position = cam.project_position(_held_pos - Vector2(0, 40), depth)
	_held_node.rotation.y += get_process_delta_time() * 1.5


func _drop() -> void:
	_held = ""
	if _held_node:
		_held_node.queue_free()
		_held_node = null


func _care(dt: float) -> void:
	var a := cared
	for o in actors:
		if o != a:
			o.visible = o.position.z < a.position.z - 5.0 or absf(o.position.x - a.position.x) > 7.0
	_rub_idle += dt
	_rub_react -= dt
	if _held != "":
		_place_held()
		a.rig.look = _held_node.global_position
		var head := _screen(a.rig.mouth_pos())
		var dist := head.distance_to(_held_pos - Vector2(0, 40))
		var reach := maxf(110.0, _px(a.rig.mouth_pos(), .55))
		if Data.FOODS.has(_held):
			var near := dist < reach * 1.9
			a.rig._t[DragonRig.JAW] = .0
			if near:
				_near_t += dt
				a.rig._v[DragonRig.JAW] = lerpf(a.rig._v[DragonRig.JAW], .55, dt * 9.0)
			# Bold dragons snatch it, gentle ones need a moment, the rest want it at their lips.
			var take: bool = {"brave": near, "shy": dist < reach and _near_t > .8, "sassy": dist < reach and _near_t > .45, "goofy": dist < reach}[a.d.personality]
			if take:
				_feed(_held)
		elif _held == "sponge":
			var s := _nearest_spot(_held_pos)
			if s[1] < 1.5 and _held_v.length() > 60.0:
				_scrub += dt
				a.rig.petting = lerpf(a.rig.petting, .5, dt * 4.0)
				a.rig.lean = Vector3(signf(_held_pos.x - head.x), 0, 0)
				if _scrub > .16:
					_scrub = 0.0
					Sfx.play("scrub", -7)
					FX.bubbles(self, _held_node.global_position, 5)
					var was: float = a.d.dirt
					a.d.dirt = maxf(0.0, a.d.dirt - .055)
					a.rig.mat.set_shader_parameter("dirt", a.d.dirt)
					a.rig.mat.set_shader_parameter("wet", 1.0)
					if was > 0.0 and a.d.dirt <= 0.0:
						_washed()
			else:
				a.rig.petting = lerpf(a.rig.petting, 0.0, dt * 4.0)
		_held_v = _held_v.lerp(Vector2.ZERO, dt * 5.0)
	else:
		if not a.busy and not _ball:
			a.rig.look = a.rig.look.lerp(cam.global_position, dt * 5.0)
		var on := _rub_idle < .25
		a.rig.petting = lerpf(a.rig.petting, 1.0 if on else 0.0, dt * (5.0 if on else 3.0))
		a.purr(on and a.rig.petting > .4)


func _washed() -> void:
	var a := cared
	_drop()
	a.do("shake")
	a.d.dirt = 0.0
	G.count("washed")
	G.delight(a.d, 12)
	FX.sparkle(self, a.position + Vector3(0, 1, 0), Color("#d8fbff"), 22, .3)
	await get_tree().create_timer(1.1).timeout
	if is_instance_valid(a):
		a.rig.mat.set_shader_parameter("wet", 0.0)
		Sfx.play("success", -6)
		hud.gain("scales", 8, _screen(a.rig.bone_pos("head")))


func _feed(item: String) -> void:
	_drop()
	var a := cared
	var res := await a.eat(item)
	if is_instance_valid(a):
		fed(a, item, res)


## Tells the player how a dragon took its food, and counts the meal.
func fed(a: HomeDragon, item: String, res: String) -> void:
	match res:
		"love":
			hud.say("%s LOVES %s!" % [a.d.name, Data.FOODS[item].name], "heart")
		"hate":
			hud.say("%s hates %s. Noted." % [a.d.name, Data.FOODS[item].name], item)
		"full":
			hud.say("%s is full. Time to play?" % a.d.name, "ball")
	if res in ["love", "like", "ok"]:
		G.count("fed")


func _nearest_spot(s: Vector2) -> Array:
	var best := ["head", 99.0]
	for k in Data.SPOTS:
		var p := cared.rig.spot_pos(k)
		var d := _screen(p).distance_to(s) / maxf(40.0, _px(p, .5 * G.size_of(cared.d)))
		if d < best[1]:
			best = [k, d]
	return best


func _rub_at(s: Vector2, rel: Vector2) -> void:
	var a := cared
	if a.busy:
		return
	var n := _nearest_spot(s)
	if n[1] > 1.35:
		return
	if n[0] != _rub_spot:
		_rub_spot = n[0]
		_rub = 0.0
	if _rub_idle > .35:
		Sfx.play("rub", -8)
	_rub_idle = 0.0
	_rub += rel.length() / 420.0
	var c := _screen(a.rig.bone_pos("head"))
	a.rig.lean = a.rig.lean.lerp(Vector3(clampf((s.x - c.x) / 90.0, -1, 1), 0, 0), .2)
	if fmod(_rub, .45) < rel.length() / 420.0:
		Sfx.play("rub", -12)
		G.delight(a.d, .5)
	if _rub < 1.0 or _rub_react > 0.0:
		return
	_rub = 0.0
	_rub_react = 1.6
	var pos := a.rig.spot_pos(n[0]) + Vector3(0, .35, 0)
	if n[0] == a.d.spot:
		var first: bool = not a.d.known.get("spot", false)
		a.d.known.spot = true
		FX.hearts(self, pos, 9)
		Sfx.play("heart", -2)
		Sfx.buzz(25)
		Sfx.cue("coo", a.d.voice)
		G.delight(a.d, 9)
		G.count("petted")
		if first:
			hud.say("That's the spot! %s loves scratches %s." % [a.d.name, Data.SPOTS[n[0]]], "heart")
		if a.d.personality in ["goofy", "shy"] and randf() < .5:
			a.do("roll")
	elif n[0] == a.d.tickle:
		if not a.d.known.get("tickle", false):
			a.d.known.tickle = true
			hud.say("%s is ticklish there!" % a.d.name, "smile")
		a.do("giggle")
		G.delight(a.d, 5)
	else:
		FX.hearts(self, pos, 2)
		G.delight(a.d, 2.5)


func _release() -> void:
	var kind := _held
	if kind == "ball" and _held_v.y < -260.0:
		_throw()
		return
	if kind == "ball":
		hud.toast("Flick the ball up to throw it", "ball")
	if kind == "sponge" and cared:
		cared.rig.petting = 0.0
	_drop()


func _throw() -> void:
	_ball = _held_node
	_held_node = null
	_held = ""
	Sfx.play("ball_throw", -3)
	var p := minf(1.0, _held_v.length() / 3200.0)
	_ball_v = Vector3(clampf(_held_v.x / 520.0, -3.5, 3.5), 5.2 + p * 1.5, -(4.0 + p * 4.5))
	var home_spot := cared.position
	G.count("fetched")
	cared.fetch(_ball, home_spot)


func _ball_step(dt: float) -> void:
	if not is_instance_valid(_ball):
		_ball = null
		return
	if not is_instance_valid(cared) or cared.carrying == _ball or _ball_v == Vector3.ZERO:
		return
	_ball_v.y -= 15.0 * dt
	_ball.position += _ball_v * dt
	_ball.rotate_x(-_ball_v.length() * dt * 2.0)
	if _ball.position.y < .02:
		_ball.position.y = .02
		if absf(_ball_v.y) > 1.2:
			Sfx.play("ball_bounce", -5 - 8.0 / maxf(1.0, absf(_ball_v.y)))
			_ball_v = Vector3(_ball_v.x * .7, -_ball_v.y * .55, _ball_v.z * .7)
		else:
			_ball_v = _ball_v * Vector3(.94, 0, .94)
			if _ball_v.length() < .3:
				_ball_v = Vector3.ZERO
	var flat := Vector2(_ball.position.x, _ball.position.z)
	if flat.length() > 11.5:
		flat = flat.normalized() * 11.5
		_ball_v.x *= -.5
		_ball_v.z *= -.5
		_ball.position = Vector3(flat.x, _ball.position.y, flat.y)
	for o in world.obstacles:
		var off := Vector2(_ball.position.x - o[0].x, _ball.position.z - o[0].z)
		if off.length() < o[1] and _ball.position.y < 2.0:
			off = off.normalized() * (o[1] + .3) if off.length() > .01 else Vector2(0, o[1] + .3)
			_ball.position.x = o[0].x + off.x
			_ball.position.z = o[0].z + off.y
			_ball_v.x *= -.4
			_ball_v.z *= -.4


func levelled(d: Dictionary) -> void:
	var a := actor(d)
	G.count("levels")
	Sfx.play("level_up", -2)
	Sfx.buzz(40)
	a.do("roar")
	FX.sparkle(self, a.position + Vector3(0, 1, 0), Data.color(d.breed, "glow"), 30, .4)
	var tw := a.create_tween()
	tw.tween_method(func(v: float): a.rig.mat.set_shader_parameter("flash", v), .8, 0.0, .6)


## Squad lifts off through the gate before the trip starts.
func take_off() -> void:
	mode = "scene"
	hud.bars(false)
	world.open_gate()
	var i := 0
	for d in G.squad_dragons():
		var a := actor(d)
		a.claim()
		a.position = Vector3((i - (G.squad.size() - 1) * .5) * 3.0, 0, 3.5 - absf(i - 1) * .8)
		a._yaw = 0.0
		a.halt()
		a.rig.state = "fly"
		a.rig.fly_speed = .1
		a.hover = 1.2
		var tw := a.create_tween()
		tw.tween_interval(.7 + i * .12)
		tw.tween_callback(func():
			a.rig.fly_speed = 1.0
			a.hover = 7.5
			Sfx.play("whoosh_dive", -5))
		tw.tween_property(a, "position:z", 34.0, 1.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		i += 1
	_cam_goal = Transform3D(Basis(), Vector3(0, 5.5, 15.5)).looking_at(Vector3(0, 2.0, 2.0))
	await get_tree().create_timer(1.9).timeout
	fly_away.emit()
