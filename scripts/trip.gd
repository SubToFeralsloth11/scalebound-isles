class_name Trip
extends Node3D
## Top-down flying. "trip": explore islands, sneak into rival camps, bring loot home.
## "defend": raiders come for your crates and you chase them off.

signal finished(result: Dictionary)

const BLOCKS := {"thorns": "ember", "boulder": "stone", "rune_bars": "storm"}
const LOW := 1.5

var mode := "trip"
var hud: TripHud
var cam: Camera3D
var world: HomeWorld
var wild: TripWild

var squad: Array = []
var rigs: Array[DragonRig] = []
var cur := 0
var body: Node3D
var vel := Vector3.ZERO
var stick := Vector2.ZERO
var yaw := PI
var hearts := 3
var max_hearts := 3
var breath := 1.0
var bag := {}
var bag_eggs: Array = []
var bag_n := 0
var bag_max := 14
var from_camps := 0
var over := false

var loot: Array = []
var guards: Array = []
var camps: Array = []
var segs: Array = []        ## wall segments {a, b, block}
var blocks: Array = []
var patches: Array = []
var raiders: Array = []
var saved := 0
var lost := {"scales": 0, "wood": 0}

var _dash := 0.0
var _dash_cd := 0.0
var _dash_dir := Vector3.ZERO
var _dash_hit := {}
var _safe := 0.0
var _swap_cd := 0.0
var _grab: Dictionary = {}
var _grab_t := 0.0
var _paint: Array = []
var _paint_t := 0.0
var _paint_last := Vector3.INF
var _breath_snd := 0.0
var _left_ring := false
var _ring_t := 0.0
var _shake := 0.0
var _camp: Dictionary = {}
var _bell := false
var _hints := {}
var _cam_pos := Vector3.ZERO
var _spawn_t := 1.5
var _to_spawn := 0
var _rng := RandomNumberGenerator.new()
var _time := 0.0
var _end_t := -1.0
var _cone_mesh: ArrayMesh


func _ready() -> void:
	_rng.randomize()
	var we := WorldEnvironment.new()
	we.environment = Studio.environment(Color("#58a8f0"), Color("#bfe6ff"))
	add_child(we)
	var sun := Studio.sun(G.settings.shadows)
	sun.rotation_degrees = Vector3(-62, 30, 0)
	sun.directional_shadow_max_distance = 44
	add_child(sun)
	squad = G.squad_dragons()
	if squad.is_empty():
		squad = [G.dragons[0]]
	body = Node3D.new()
	add_child(body)
	for d in squad:
		var r := DragonRig.create(d.breed)
		r.personality = d.personality
		r.mood = .8
		r.energy = d.energy
		r.voice = d.voice
		r.state = "fly"
		r.scale = Vector3.ONE * G.size_of(d) * .92
		r.visible = false
		r.set_process(false)
		r.cue.connect(func(w: String): Sfx.cue(w, d.voice, -3))
		body.add_child(r)
		rigs.append(r)
		if d.special == "tough":
			max_hearts = 4
	hearts = max_hearts
	bag_max = 12
	for d in squad:
		bag_max += 1 + int(G.power_of(d) / 12.0)
		if Data.by_id[d.breed].element == "stone":
			bag_max += 4
		if d.special == "strong":
			bag_max += 3
	cam = Camera3D.new()
	cam.fov = 48
	cam.far = 130
	add_child(cam)
	if mode == "defend":
		world = HomeWorld.new()
		add_child(world)
		body.position = Vector3(0, LOW, 4)
		_to_spawn = 3 + mini(4, G.defended)
	else:
		wild = TripWild.new()
		wild.trip = self
		add_child(wild)
		_build_isles()
		body.position = Vector3(0, LOW, 0)
	hud = TripHud.new()
	hud.trip = self
	add_child(hud)
	_show(0)
	_cam_pos = body.position
	_camera(1.0)
	Sfx.scene("trip")
	if mode == "defend":
		Sfx.play("horn", 0)
		hud.banner("Raiders!", "Dive into them to win your loot back", "horn", UI.RED)
	else:
		hud.banner("Meadow Isles", "Fly out, fill your bag, come home", "fly", UI.BLUE)


func _show(i: int) -> void:
	cur = i
	for k in rigs.size():
		rigs[k].visible = k == i
		rigs[k].set_process(k == i)


func me() -> Dictionary:
	return squad[cur]


func element() -> String:
	return Data.by_id[me().breed].element


func speed() -> float:
	var s: float = {"chonk": 9.2, "drake": 10.6, "serpent": 10.0}[rigs[cur].shape]
	return s * (1.12 if me().special == "swift" else 1.0) * (.94 + me().happy * .0010) * (.88 if bag_n >= bag_max else 1.0)


# --- world --------------------------------------------------------------------------------------------

func _build_isles() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/isles.json"))
	var side := 1.0 if _rng.randf() < .5 else -1.0
	var plan := [["isle_c", Vector3(0, 0, 0), "start"], ["isle_b", Vector3(11 * side, 0, -34), "forage"], ["isle_a", Vector3(-9 * side, 0, -74), "camp"],
		["isle_b", Vector3(13 * side, 0, -116), "nest"], ["isle_a", Vector3(-12 * side, 0, -158), "camp"], ["isle_b", Vector3(10 * side, 0, -200), "gems"],
		["isle_a", Vector3(-4 * side, 0, -242), "camp"], ["isle_c", Vector3(-24 * side, 0, -30), "gems"], ["isle_c", Vector3(24 * side, 0, -84), "forage"]]
	var groups := {}
	var danger := 0
	for q in plan:
		Props.put(self, q[0], q[1], 0.0)
		var inf: Dictionary = info[q[0]]
		var keep := 0.0
		if q[2] == "camp":
			danger += 1
			keep = 12.5
			_camp_at(q[1], danger)
		elif q[2] == "start":
			keep = 4.0
			var ring := Props.put(self, "home_ring", q[1])
			ring.name = "Ring"
			var h := HomeWorld.halo(Color("#7df3ff"), 7.0, .35)
			h.position = Vector3(0, .8, 0)
			add_child(h)
		elif q[2] == "forage":
			keep = 4.4
			wild.pond(q[1])
		_nature(q[1], inf, keep, groups, 3.4 if q[2] == "forage" else maxf(keep * .3, 1.0))
		_stock(q[1], inf, q[2], absf(q[1].z) / 90.0)
	for k in groups:
		Props.scatter(self, k, groups[k], not (k.begins_with("grass") or k.begins_with("flower")))
	for i in 26:
		var p := Vector3(_rng.randf_range(-48, 48), _rng.randf_range(-15, -8), _rng.randf_range(-280, 30))
		var c := Props.put(self, "cloud", p, _rng.randf() * 6, _rng.randf_range(1.8, 3.6), false)
		var tw := c.create_tween().set_loops()
		tw.tween_property(c, "position:x", p.x + 6, _rng.randf_range(14, 22)).set_trans(Tween.TRANS_SINE)
		tw.tween_property(c, "position:x", p.x, _rng.randf_range(14, 22)).set_trans(Tween.TRANS_SINE)


func _on_isle(c: Vector3, inf: Dictionary, lo: float, hi := .86) -> Vector3:
	var a := _rng.randf() * TAU
	var r := Props.isle_edge(inf, a) * hi
	return c + Vector3(cos(a), 0, sin(a)) * _rng.randf_range(minf(lo, r - .5), r)


func _nature(c: Vector3, inf: Dictionary, keep: float, groups: Dictionary, keep_low: float) -> void:
	var r: float = inf.r
	for k in {"tree_0": .30, "tree_1": .12, "pine": .22, "bush": .3, "rock_a": .15, "grass": 7.0, "flower_0": 1.1, "flower_1": 1.1, "flower_2": .9, "mushroom": .35}.keys():
		var n := int({"tree_0": .30, "tree_1": .12, "pine": .22, "bush": .3, "rock_a": .15, "grass": 7.0, "flower_0": 1.1, "flower_1": 1.1, "flower_2": .9, "mushroom": .35}[k] * r)
		for i in n:
			var p := _on_isle(c, inf, keep_low if k.begins_with("grass") or k.begins_with("flower") else maxf(keep, r * .45), .92)
			if not groups.has(k):
				groups[k] = []
			groups[k].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(.8, 1.25)), p))


## A spot on the island with some elbow room from everything else you can collect.
func _spot(c: Vector3, inf: Dictionary, lo: float) -> Vector3:
	var p := _on_isle(c, inf, lo, .74)
	for t in 12:
		var ok := true
		for l in loot + wild.trees:
			if l.pos.distance_to(p) < 2.6:
				ok = false
		if ok:
			break
		p = _on_isle(c, inf, lo, .74)
	return p


func _stock(c: Vector3, inf: Dictionary, kind: String, depth: float) -> void:
	var add := func(k: String, n: int, lo := 1.5):
		for i in n:
			_loot(k, _spot(c, inf, lo), 1.0 + depth)
	match kind:
		"forage":
			wild.tree(_spot(c, inf, 5.0))
			add.call("hive", 1, 4.4)
			add.call("berrybush", 2, 4.4)
			add.call("logs", 2, 4.4)
			add.call("scalepile", 3, 4.4)
			if _rng.randf() < .7:
				add.call("wild", 1, 4.6)
		"nest":
			wild.tree(_spot(c, inf, 5.0))
			wild.ring(_on_isle(c, inf, 3.0, .5))
			add.call("wildnest", 1, 0.0)
			add.call("logs", 2)
			add.call("berrybush", 2)
			add.call("scalepile", 3)
			add.call("wild", 1)
		"gems":
			wild.ring(_on_isle(c, inf, 0.0, .4))
			if _rng.randf() < .5:
				add.call("hive", 1)
			add.call("ore", 3)
			add.call("scalepile", 2)
			if depth > 1.5:
				add.call("wildnest", 1, 0.0)
		"camp":
			for i in 3:
				_loot("scalepile", _on_isle(c, inf, 14.0, .85), 1.0 + depth)
		"start":
			_loot("scalepile", c + Vector3(3.5, 0, -6.5), 1.0)


func _loot(kind: String, pos: Vector3, mul := 1.0, camp := {}) -> Dictionary:
	var l := {"kind": kind, "pos": pos, "got": false, "mul": mul, "camp": camp, "r": 1.0}
	if kind == "wild":
		var pool: Array = []
		for b in Data.breeds:
			if b.rarity <= int(mul):
				pool.append(b.id)
		var r := DragonRig.create(pool.pick_random())
		add_child(r)
		r.position = pos
		r.rotation.y = _rng.randf() * TAU
		r.scale = Vector3.ONE * .85
		r.state = ["sit", "lie", "sleep", "idle"].pick_random()
		r.mood = .7
		l.node = r
		l.r = 1.4
	else:
		l.node = Props.put(self, kind, pos, _rng.randf() * TAU, {"crate": 1.05, "hive": 1.25}.get(kind, 1.0))
		if kind == "wildnest":
			var d := int(mul)
			var pool: Array = []
			for b in Data.breeds:
				var w: int = [8, 6, 3, 1, 0][b.rarity] if d <= 2 else [3, 5, 6, 3, 1][b.rarity]
				for i in w:
					pool.append(b.id)
			l.breed = pool.pick_random()
			var e := HomeWorld.make_egg(l.breed)
			e.position = Vector3(0, .1, 0)
			e.scale = Vector3.ONE * 1.25
			l.node.add_child(e)
		var shine := {"ore": Color("#a58bff"), "scalepile": Color("#ffd860"), "chest": Color("#ffd860"), "berrybush": Color("#fff08a"), "hive": Color("#ffc02e"), "glowcap": Color("#5ff0ff")}
		if shine.has(kind):
			var h := HomeWorld.halo(shine[kind], 2.6, .32)
			h.position.y = .5
			l.node.add_child(h)
	loot.append(l)
	return l


# --- camps --------------------------------------------------------------------------------------------

func _camp_at(c: Vector3, danger: int) -> void:
	var names := ["Grizzle", "Morwen", "Tuck", "Bramblefoot", "Old Sorrel", "Vex", "Pinch", "Lady Flint", "Rook", "Soot"]
	var camp := {"pos": c, "danger": danger, "name": names[_rng.randi() % names.size()] + "'s Camp", "alarm": 0.0, "bell": false, "looted": 0, "seen": false, "guards": []}
	camps.append(camp)
	var R := 9.6
	var half := R * tan(PI / 8.0)
	var kinds: Array = BLOCKS.keys()
	kinds.shuffle()
	# One of the blocked doors always suits somebody in the squad, if anyone can open one.
	for d in squad:
		for k in BLOCKS:
			if BLOCKS[k] == Data.by_id[d.breed].element:
				kinds.erase(k)
				kinds.push_front(k)
	var open: int = [2, 3, 5, 6][_rng.randi() % 4]
	var doors := {0: kinds[0], open: "open"}
	if danger > 1:
		doors[4] = kinds[1]
	for i in 8:
		var a := i * PI / 4.0
		var out := Vector3(sin(a), 0, cos(a))
		var along := Vector3(cos(a), 0, -sin(a))
		var mid := c + out * R
		if doors.has(i):
			for s: float in [-1.0, 1.0]:
				var w := Props.put(self, "palisade", mid + along * s * half * .73, a)
				w.scale = Vector3(half * .54 / 3.0, 1.0, 1.0)
				segs.append({"a": mid + along * s * half, "b": mid + along * s * half * .46, "off": false})
			var kind: String = doors[i]
			if kind == "open":
				for s: float in [-1.0, 1.0]:
					Props.put(self, "lantern", mid + along * s * half * .5 + out * .5, a)
				camp.gate = mid
			else:
				var n := Props.put(self, kind, mid, a, 1.0 if kind != "boulder" else 1.25)
				if kind == "rune_bars":
					Props.put(self, "rune_gate", mid, a)
				var seg := {"a": mid + along * half * .46, "b": mid - along * half * .46, "off": false}
				segs.append(seg)
				blocks.append({"kind": kind, "node": n, "pos": mid, "hp": 1.0, "seg": seg, "camp": camp})
		else:
			for s: float in [-.5, .5]:
				var w := Props.put(self, "palisade", mid + along * s * half, a)
				w.scale = Vector3(half / 3.0, 1.0, 1.0)
			segs.append({"a": mid + along * half, "b": mid - along * half, "off": false})
	Props.put(self, "tent", c + Vector3(-3.4, 0, -3.2), .3, 1.15)
	if danger > 1:
		Props.put(self, "tent", c + Vector3(3.6, 0, -3.6), -.4, 1.0)
	Props.put(self, "bench_target", c + Vector3(0, 0, .4), 0, 1.1)
	var h := HomeWorld.halo(Color("#ffb060"), 6.0, .3)
	h.position = c + Vector3(0, 1.0, .4)
	add_child(h)
	_loot("chest", c + Vector3(0, .24, .4), danger, camp)
	for i in 3 + danger:
		var a := _rng.randf() * TAU
		_loot("crate" if i % 3 else "sack", c + Vector3(cos(a) * 6.4, 0, sin(a) * 6.4) + Vector3(_rng.randf_range(-.5, .5), 0, _rng.randf_range(-.5, .5)), danger, camp)
	var pool: Array = []
	for b in Data.breeds:
		if b.rarity <= danger:
			pool.append(b.id)
	for i in 1 + danger:
		var r := DragonRig.create(pool.pick_random())
		add_child(r)
		r.scale = Vector3.ONE * .80
		r.mood = .4
		r.personality = "brave"
		r.detail = false
		var asleep := i > 0 and _rng.randf() < .45
		var a0 := _rng.randf() * TAU
		var path: Array = []
		var dir := 1.0 if _rng.randf() < .5 else -1.0
		if i == 0:
			var g: Vector3 = (camp.gate - c).normalized()
			path = [c + g * 7.2, c + g.rotated(Vector3.UP, .9 * dir) * 5.2, c + g * 4.0, c + g.rotated(Vector3.UP, -.9 * dir) * 5.2]
		else:
			for k in 5:
				path.append(c + Vector3(cos(a0 + dir * k * TAU / 5), 0, sin(a0 + dir * k * TAU / 5)) * _rng.randf_range(4.2, 6.2))
		r.position = path[0]
		var g2 := {"rig": r, "path": path, "i": 1, "state": "sleep" if asleep else "patrol", "yaw": _rng.randf() * TAU, "sus": 0.0, "t": 0.0, "cd": 0.0, "camp": camp,
			"asleep": asleep, "cone": _cone(), "pause": 0.0, "lost": 0.0}
		add_child(g2.cone)
		r.cue.connect(func(w: String):
			if w in ["roar", "flap", "yelp"] and r.global_position.distance_to(body.position) < 14.0:
				Sfx.cue(w, .9, -10))
		guards.append(g2)
		camp.guards.append(g2)


func _cone() -> MeshInstance3D:
	if not _cone_mesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var n := 14
		for i in n:
			var a := lerpf(-.56, .56, i / float(n))
			var b := lerpf(-.56, .56, (i + 1) / float(n))
			for q in [[Vector3.ZERO, .75], [Vector3(sin(a), 0, cos(a)), .12], [Vector3(sin(b), 0, cos(b)), .12]]:
				st.set_color(Color(1, 1, 1, q[1]))
				st.add_vertex(q[0])
		_cone_mesh = st.commit()
	var m := MeshInstance3D.new()
	m.mesh = _cone_mesh
	var mt := StandardMaterial3D.new()
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.vertex_color_use_as_albedo = true
	mt.cull_mode = BaseMaterial3D.CULL_DISABLED
	mt.albedo_color = Color("#fff27a")
	m.material_override = mt
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.scale = Vector3(6.4, 1, 6.4)
	return m


func _guards(dt: float) -> void:
	var p := Vector3(body.position.x, 0, body.position.z)
	for g in guards:
		var r: DragonRig = g.rig
		var c: Vector3 = g.camp.pos
		var near := p.distance_to(c) < 34.0
		r.visible = near
		r.set_process(near)
		g.cone.visible = near and g.state in ["patrol", "sus"]
		if not near:
			continue
		var pos := Vector3(r.position.x, 0, r.position.z)
		var to := p - pos
		var dist := to.length()
		g.cd = maxf(0.0, g.cd - dt)
		var goal := Vector3.INF
		var sp := 0.0
		var sees := false
		if g.state in ["patrol", "sus"] and _dash <= 0.0 and not over:
			var ang := absf(wrapf(atan2(to.x, to.z) - g.yaw, -PI, PI))
			sees = dist < 6.4 and ang < .60 and _clear(pos, p)
			var rate := 1.45
			if element() == "moon":
				rate *= .40
			if me().special == "soft":
				rate *= .65
			g.sus = clampf(g.sus + (rate * (1.3 - dist / 9.0) if sees else -.5) * dt, 0.0, 1.0)
			if sees and g.sus > .15:
				hint("cone", "A guard is looking! Slip out of the light", "danger")
		match g.state:
			"sleep":
				r.state = "sleep"
				if dist < 2.3 and _dash > 0.0 or g.camp.bell:
					_alert(g)
			"patrol":
				r.state = "idle"
				g.pause -= dt
				if g.sus > .12:
					r.look = body.position
					r.look_w = lerpf(r.look_w, 1.0, dt * 5.0)
					g.yaw += clampf(wrapf(atan2(to.x, to.z) - g.yaw, -PI, PI), -1, 1) * dt * 1.6
				else:
					r.look_w = lerpf(r.look_w, 0.0, dt * 3.0)
					if g.pause <= 0.0:
						goal = g.path[g.i]
						sp = 1.9
						if pos.distance_to(goal) < .5:
							g.i = (g.i + 1) % g.path.size()
							g.pause = _rng.randf_range(.5, 1.9)
							if _rng.randf() < .4:
								r.play("sniff", 1.4)
				if g.sus >= 1.0:
					_alert(g)
			"chase":
				r.state = "fly"
				r.fly_speed = .9
				goal = p
				sp = (7.6 + g.camp.danger * .55)
				g.lost = g.lost + dt if dist > 9.0 or not _clear(pos, p) else 0.0
				if g.lost > 3.0 or p.distance_to(c) > 24.0 and not g.camp.bell or p.distance_to(c) > 30.0 or over:
					g.state = "back"
				if dist < 1.7 and g.cd <= 0.0 and _safe <= 0.0 and _dash <= 0.0:
					g.cd = 1.8
					r.play("pounce", .7)
					_bumped(to.normalized())
			"back":
				r.state = "fly"
				r.fly_speed = .5
				goal = g.path[0]
				sp = 6.0
				if pos.distance_to(goal) < .8:
					g.state = "patrol"
					g.sus = 0.0
			"dazed":
				r.state = "dazed"
				g.t -= dt
				if g.t <= 0.0:
					r.mat.set_shader_parameter("tint", Color(1, 1, 1, 0))
					r.play("shake", 1.0)
					g.state = "patrol" if not g.camp.bell else "chase"
					g.sus = 0.0
		var v := Vector3.ZERO
		if goal != Vector3.INF:
			var d2 := goal - pos
			if d2.length() > .1:
				var want := atan2(d2.x, d2.z)
				var df := wrapf(want - g.yaw, -PI, PI)
				g.yaw += clampf(df * 5.0, -5, 5) * dt
				r.turn_rate = clampf(df * 3.0, -3, 3)
				r.bank = clampf(df, -.6, .6)
				v = Vector3(sin(g.yaw), 0, cos(g.yaw)) * minf(sp, d2.length() * 3.0 + .4) * (1.0 - minf(.7, absf(df) * .4))
		pos += v * dt
		if g.state != "back":
			pos = _collide(pos, .8, true)
		r.speed = v.length() / .8 if r.state == "idle" else 0.0
		var y := lerpf(r.position.y, .9 if r.state == "fly" else 0.0, dt * 4.0)
		r.position = Vector3(pos.x, y, pos.z)
		r.rotation.y = g.yaw
		g.cone.position = Vector3(pos.x, .07, pos.z) + Vector3(sin(g.yaw), 0, cos(g.yaw)) * .5
		g.cone.rotation.y = g.yaw
		(g.cone.material_override as StandardMaterial3D).albedo_color = Color("#fff27a").lerp(Color("#ff3b3b"), g.sus)


func _alert(g: Dictionary) -> void:
	if g.state in ["chase", "dazed"]:
		return
	g.state = "chase"
	g.lost = 0.0
	g.camp.alarm = minf(1.0, g.camp.alarm + .30)
	Sfx.play("alert", -2)
	Sfx.cue("roar", 1.0, -8)
	Sfx.buzz(30)
	(g.rig as DragonRig).play("roar", .8)
	FX.notes(self, g.rig.position + Vector3(0, 2.4, 0), "danger", 1)


func daze(g: Dictionary, el: String) -> void:
	if g.state == "dazed":
		return
	g.state = "dazed"
	g.t = 9.0 if el == "frost" else 5.0
	g.sus = 0.0
	g.rig.stop_action()
	g.rig.mat.set_shader_parameter("tint", Color(Data.ELEMENTS[el].col, .72 if el == "frost" else .28) if el != "" else Color(1, 1, 1, 0))
	Sfx.play("freeze_crack" if el == "frost" else "daze", -4)
	FX.notes(self, g.rig.position + Vector3(0, 1.8, 0), "star", 4)


func _bumped(dir: Vector3) -> void:
	hearts -= 1
	_safe = 1.7
	_shake = .5
	vel = dir * 13.0
	Sfx.play("hit", -1)
	Sfx.buzz(60)
	rigs[cur].play("hurt", .8)
	hud.hurt()
	_grab = {}
	# A bump shakes some loot out of the bag.
	var drop := mini(int(bag.get("scales", 0)), 6 + int(int(bag.get("scales", 0)) * .10))
	if drop > 0:
		bag.scales -= drop
		FX.burst(self, body.position, {"icon": "scale", "n": 7, "speed": 5.0, "gravity": Vector3(0, -9, 0), "size": .5, "life": .9})
	if hearts <= 0:
		_finish(false)


# --- collisions ---------------------------------------------------------------------------------------

func _collide(p: Vector3, r: float, guard := false) -> Vector3:
	for s in segs:
		if s.off:
			continue
		var a: Vector3 = s.a
		var ab: Vector3 = s.b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var q := a + ab * t
		var o := Vector3(p.x - q.x, 0, p.z - q.z)
		var l := o.length()
		if l < r and l > .001:
			p = Vector3(q.x, p.y, q.z) + o / l * r
	return p


func _clear(a: Vector3, b: Vector3) -> bool:
	var A := Vector2(a.x, a.z)
	var B := Vector2(b.x, b.z)
	for s in segs:
		if not s.off and Geometry2D.segment_intersects_segment(A, B, Vector2(s.a.x, s.a.z), Vector2(s.b.x, s.b.z)) != null:
			return false
	return true


# --- player -------------------------------------------------------------------------------------------

func _process(dt: float) -> void:
	dt = minf(dt, .05)
	_time += dt
	if not over:
		_player(dt)
		_painting(dt)
		_pickups(dt)
		_camps(dt)
	if mode == "trip":
		_guards(dt)
		wild.step(dt)
		_ring(dt)
	else:
		_raid(dt)
	_patches(dt)
	_camera(dt)
	if _end_t > 0.0:
		_end_t -= dt
		if _end_t <= 0.0:
			finished.emit(_result)


func _player(dt: float) -> void:
	_dash_cd = maxf(0.0, _dash_cd - dt)
	_safe = maxf(0.0, _safe - dt)
	_swap_cd = maxf(0.0, _swap_cd - dt)
	breath = minf(1.0, breath + dt * .17)
	var r := rigs[cur]
	var in_v := stick
	var k := Vector2(Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
	k += Vector2(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)), float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	if k.length() > .1:
		in_v = k.limit_length(1.0)
	var want := Vector3(in_v.x, 0, in_v.y) * speed()
	if not _grab.is_empty():
		var to: Vector3 = _grab.pos - body.position
		to.y = 0
		_grab_t += dt
		if in_v.length() > .5 and _grab_t > .25 and to.length() > 2.5:
			_grab = {}
		else:
			want = to.normalized() * minf(speed() * 1.15, to.length() * 7.0)
			if to.length() < 1.0:
				_take(_grab)
				_grab = {}
	if _dash > 0.0:
		_dash -= dt
		vel = _dash_dir * lerpf(12.0, 27.0, clampf(_dash / .36, 0, 1))
		_dash_hits()
	else:
		vel = vel.lerp(want, 1.0 - exp(-6.5 * dt))
	var p := body.position + vel * dt
	p = _collide(p, .85)
	if mode == "defend":
		var f := Vector2(p.x, p.z)
		if f.length() > 25.0:
			f = f.normalized() * 25.0
		p = Vector3(f.x, p.y, f.y)
	else:
		p.x = clampf(p.x, -46, 46)
		p.z = clampf(p.z, -272, 22)
	p.y = LOW - (.75 if _dash > 0.0 else 0.0) * sin(clampf(_dash / .36, 0, 1) * PI)
	body.position = p
	var sp := Vector2(vel.x, vel.z).length()
	var face := vel
	if not _paint.is_empty():
		face = _paint[0] - body.position
	if face.length() > .6:
		var df := wrapf(atan2(face.x, face.z) - yaw, -PI, PI)
		yaw += df * (1.0 - exp(-9.0 * dt))
		r.turn_rate = lerpf(r.turn_rate, clampf(df * 7.0, -4, 4), dt * 8.0)
		r.bank = lerpf(r.bank, clampf(df * 1.3, -.8, .8), dt * 7.0)
	else:
		r.turn_rate = lerpf(r.turn_rate, 0.0, dt * 6.0)
		r.bank = lerpf(r.bank, 0.0, dt * 6.0)
	body.rotation.y = yaw
	r.fly_speed = clampf(sp / speed(), 0.0, 1.0)
	r.mat.set_shader_parameter("flash", .5 if _safe > 0.0 and fmod(_safe, .2) > .1 else 0.0)


func dive(dir: Vector2) -> void:
	if over or _dash_cd > 0.0:
		return
	_dash_dir = Vector3(dir.x, 0, dir.y).normalized()
	_dash = .36
	_dash_cd = .85
	_dash_hit = {}
	_grab = {}
	yaw = atan2(_dash_dir.x, _dash_dir.z)
	rigs[cur].play("dive", .5)
	Sfx.play("whoosh_dive", -3)
	Sfx.buzz(15)
	FX.burst(self, body.position, {"n": 10, "speed": 3.0, "size": .5, "color": Color(1, 1, 1, .6), "gravity": Vector3.ZERO, "damp": 3.0, "spread": 180.0, "life": .45})


func _dash_hits() -> void:
	var p := body.position
	if wild:
		wild.dashed(p)
	for i in guards.size():
		var g: Dictionary = guards[i]
		if g.state != "dazed" and not _dash_hit.has(i) and g.rig.position.distance_to(p) < 2.4:
			_dash_hit[i] = true
			daze(g, "")
			g.t = 3.0
			g.camp.alarm = minf(1.0, g.camp.alarm + .12)
			_shake = .3
			Sfx.play("hit", -3)
	for b in blocks:
		if b.hp > 0.0 and b.kind == "boulder" and not _dash_hit.has(b.pos) and b.pos.distance_to(Vector3(p.x, 0, p.z)) < 2.8:
			_dash_hit[b.pos] = true
			_shake = .45
			_block_hurt(b, 1.0 if element() == "stone" else .26)
			if b.hp > 0.0:
				hint("boulder", "Cracked it! Stone dragons smash these in one dive", "stone")
	for l in loot:
		if not l.got and l.kind in ["crate", "sack"] and l.pos.distance_to(Vector3(p.x, 0, p.z)) < 1.6:
			_take(l)
			Sfx.play("crate_break", -3)
			if not l.camp.is_empty():
				l.camp.alarm = minf(1.0, l.camp.alarm + .10)
	for r in raiders:
		if r.state in ["in", "grab", "flee"] and r.rig.position.distance_to(p) < 2.7 and not _dash_hit.has(r.id):
			_dash_hit[r.id] = true
			_foil(r, "")


func swap(i: int) -> void:
	if over or i == cur or i >= squad.size() or _swap_cd > 0.0:
		return
	_swap_cd = .5
	var old := rigs[cur]
	_show(i)
	var r := rigs[i]
	r._v[DragonRig.BY] += 1.8
	r._v[DragonRig.SQ] = .2
	r.play("dive", .4)
	Sfx.play("ui_swipe", -4)
	Sfx.cue("chirp", squad[i].voice, -2)
	Sfx.buzz(12)
	FX.sparkle(self, body.position + Vector3(0, .8, 0), Data.color(squad[i].breed, "glow"), 18, .4)
	old.stop_action()
	hud.refresh()


# --- breath -------------------------------------------------------------------------------------------

func paint(p: Vector3) -> void:
	if over or breath < .05:
		return
	if _paint_last != Vector3.INF:
		var d := p - _paint_last
		if d.length() < .85:
			return
		p = _paint_last + d.limit_length(1.6)
	var cost := .055 * (.6 if me().special == "deep" else 1.0)
	if breath < cost:
		return
	breath -= cost
	_paint_last = p
	_paint.append(p)


func paint_end() -> void:
	_paint_last = Vector3.INF


func _painting(dt: float) -> void:
	_breath_snd -= dt
	if _paint.is_empty():
		return
	_paint_t -= dt
	var r := rigs[cur]
	if r.action != "breath":
		r.play("breath", .9)
		if _breath_snd <= 0.0:
			_breath_snd = 1.1
			Sfx.play({"ember": "breath_fire"}.get(element(), "breath_" + element()), -4)
	if _paint_t > 0.0:
		return
	_paint_t = .045
	var p: Vector3 = _paint.pop_front()
	var el := element()
	var m := r.mouth_pos()
	var col: Color = Data.ELEMENTS[el].col
	var way := p - m
	FX.burst(self, m, {"n": 7, "speed": maxf(6.0, way.length() / .28), "dir": way.normalized(), "spread": 5.0, "size": .55, "color": col.lightened(.3), "color2": Color(col, 0), "add": true,
		"gravity": Vector3.ZERO, "life": .32, "explode": .4, "radius": .1})
	var n := Props.put(self, "fx_" + el, p, _rng.randf() * TAU, .1, false)
	var tw := n.create_tween()
	tw.tween_interval(.16)
	tw.tween_property(n, "scale", Vector3.ONE * _rng.randf_range(1.05, 1.45), .22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	patches.append({"node": n, "pos": Vector3(p.x, 0, p.z), "t": 3.4, "el": el})


func _patches(dt: float) -> void:
	for i in range(patches.size() - 1, -1, -1):
		var q: Dictionary = patches[i]
		q.t -= dt
		if q.t < .3:
			q.node.scale = q.node.scale.lerp(Vector3.ONE * .01, dt * 12.0)
		if q.t <= 0.0:
			q.node.queue_free()
			patches.remove_at(i)
			continue
		if q.t > 3.15:
			continue
		if wild:
			wild.breathed(q.pos, q.el)
		for g in guards:
			if g.state != "dazed" and Vector2(g.rig.position.x - q.pos.x, g.rig.position.z - q.pos.z).length() < 1.35:
				daze(g, q.el)
		for r in raiders:
			if r.state in ["in", "grab", "flee"] and Vector2(r.rig.position.x - q.pos.x, r.rig.position.z - q.pos.z).length() < 1.5:
				_foil(r, q.el)
		for b in blocks:
			if b.hp > 0.0 and b.pos.distance_to(q.pos) < 2.5:
				if BLOCKS[b.kind] == q.el:
					_block_hurt(b, dt * .55)
				elif not _hints.has(b.kind):
					hint(b.kind, {"thorns": "Thorns only burn. Swap to an Ember dragon, or find the open gate",
						"rune_bars": "These runes need lightning. Swap to a Storm dragon, or find the open gate",
						"boulder": "Dive into the boulder to crack it"}[b.kind], BLOCKS[b.kind])


func _block_hurt(b: Dictionary, n: float) -> void:
	var was: float = b.hp
	b.hp -= n
	if int(was * 6) != int(b.hp * 6):
		FX.burst(self, b.pos + Vector3(0, .8, 0), {"n": 8, "speed": 3.5, "size": .3, "color": Data.ELEMENTS[BLOCKS[b.kind]].col, "gravity": Vector3(0, -6, 0), "radius": .8})
	b.node.scale = Vector3.ONE * lerpf(.55, 1.0, maxf(0.0, b.hp)) * (1.25 if b.kind == "boulder" else 1.0)
	if b.hp <= 0.0:
		b.seg.off = true
		var nd: Node3D = b.node
		nd.create_tween().tween_property(nd, "scale", Vector3.ONE * .01, .25)
		Sfx.play({"thorns": "thorns_burn", "boulder": "rock_smash", "rune_bars": "rune_charge"}[b.kind], -1)
		Sfx.buzz(40)
		_shake = .4
		FX.burst(self, b.pos + Vector3(0, .8, 0), {"n": 24, "speed": 6.0, "size": .45, "color": Data.ELEMENTS[BLOCKS[b.kind]].col, "gravity": Vector3(0, -8, 0), "radius": 1.0, "spread": 110.0})
		b.camp.alarm = minf(1.0, b.camp.alarm + .08)
		hud.toast("Way in!", "check")
	elif was == 1.0:
		Sfx.play("rock_smash" if b.kind == "boulder" else "ui_tap", -6)


# --- loot ---------------------------------------------------------------------------------------------

func tap_at(screen: Vector2) -> void:
	if over:
		return
	if wild and wild.tap(screen):
		return
	var best := 1.0
	var pick := {}
	for l in loot:
		if l.got or l.pos.distance_to(body.position) > 15.0:
			continue
		var s := cam.unproject_position(l.pos + Vector3(0, .4, 0))
		var px := maxf(64.0, s.distance_to(cam.unproject_position(l.pos + Vector3(1.5, .4, 0))))
		var d := s.distance_to(screen) / px
		if d < best:
			best = d
			pick = l
	if pick.is_empty():
		return
	if not _clear(Vector3(body.position.x, 0, body.position.z), pick.pos):
		Sfx.play("ui_error", -8)
		hint("wall", "There's a wall in the way. Find a way in", "shield")
		return
	if bag_n >= bag_max and pick.kind != "wild":
		Sfx.play("ui_error", -6)
		hud.toast("Bag full! Fly home to the glowing ring", "bag")
		return
	Sfx.play("ui_tap", -8)
	_grab = pick
	_grab_t = 0.0


func _pickups(dt: float) -> void:
	var p := Vector3(body.position.x, 0, body.position.z)
	for l in loot:
		if l.got:
			continue
		var d: float = p.distance_to(l.pos)
		var on := d < 32.0
		if l.kind == "wild":
			l.node.visible = on
			l.node.set_process(on)
			continue
		if l.kind in ["scalepile", "nut", "glowcap"] and d < 1.7 and bag_n < bag_max:
			_take(l)
		elif l.kind != "hive" and d < 1.15 and bag_n < bag_max and vel.length() < 2.6:
			l.hold = float(l.get("hold", 0.0)) + dt
			if l.hold > .35:
				_take(l)


func _add(k: String, n: int, at: Vector2) -> void:
	bag[k] = int(bag.get(k, 0)) + n
	hud.collect("scale" if k == "scales" else k, n, at)


func _take(l: Dictionary) -> void:
	if l.got:
		return
	l.got = true
	var at := cam.unproject_position(l.pos + Vector3(0, .8, 0))
	var m: float = l.mul
	var luck := 1.2 if me().special == "magnet" else 1.0
	rigs[cur].play("grab", .55)
	Sfx.buzz(18)
	match l.kind:
		"scalepile":
			_add("scales", int(_rng.randf_range(6, 11) * m * luck), at)
			Sfx.play("scales", -4)
		"crate":
			_add("scales", int(_rng.randf_range(9, 15) * (.6 + m * .6) * luck), at)
			_add("wood", 1 + int(m * .7), at)
			bag_n += 1
			Sfx.play("crate_open", -4)
		"sack":
			var f: String = Data.SACK_FOODS.pick_random()
			_add(f, 2 + int(m * .5), at)
			bag_n += 1
		"chest":
			_add("scales", int(36 * m * luck), at)
			_add("crystal", 1 + int(m), at)
			bag_n += 3
			Sfx.play("loot", -2)
			hud.toast("Treasure! Now get out", "star")
		"ore":
			_add("crystal", 1 + int(m * .5), at)
			bag_n += 1
			Sfx.play("freeze_crack", -6)
		"logs":
			_add("wood", 2 + int(m), at)
			bag_n += 1
			Sfx.play("crate_open", -6)
		"berrybush":
			_add("berry", 2 * (2 if element() == "leaf" else 1), at)
			if _rng.randf() < (.7 if element() == "leaf" else .3):
				_add("honey", 1, at)
			bag_n += 1
			Sfx.play("pluck", -3)
		"nut":
			_add("nut", 2, at)
			bag_n += 1
			G.count("gathered", 2)
			Sfx.play("pluck", -5)
		"hive":
			_add("honey", 3, at)
			bag_n += 1
			G.count("gathered", 3)
			Sfx.play("lick", -3)
			wild.anger(l)
		"glowcap":
			_add("shroom", 1, at)
			if l.ring.n == 0:
				bag_n += 1
			G.count("gathered")
			wild.capped(l, at)
		"wildnest":
			var lucky := .5 if me().special == "lucky" else .15
			bag_eggs.append({"breed": l.breed, "luck": lucky + m * .15})
			bag_n += 2
			hud.collect("egg", 1, at)
			hud.toast("A wild egg! Keep it safe", "egg")
			Sfx.play("egg_lay", -2)
			G.seen[l.breed] = true
			l.node.get_child(0).queue_free()
			return
		"wild":
			var r: DragonRig = l.node
			G.seen[r.breed] = true
			r.state = "idle"
			r.look = body.position
			r.look_w = 1.0
			r.play("hop", 1.2)
			Sfx.cue("chirp", 1.0, 0)
			FX.hearts(self, l.pos + Vector3(0, 2.2, 0), 6)
			_add("scales", int(12 * m), at)
			_add("crystal", 1, at)
			hud.toast("A wild %s says hello, and gives you a gift" % Data.breed_name(r.breed), Data.by_id[r.breed].element)
			return
	if not l.camp.is_empty():
		l.camp.looted += 1
		l.camp.alarm = minf(1.0, l.camp.alarm + .05)
	FX.sparkle(self, l.pos + Vector3(0, .6, 0), Color("#ffe07a"), 12, .32)
	var n: Node3D = l.node
	var tw := n.create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector3.ONE * .05, .22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(n, "position", body.position, .22)
	tw.chain().tween_callback(n.queue_free)
	hud.refresh()
	if bag_n >= bag_max:
		hint("full", "Bag full! Fly home to the glowing ring", "bag")


func _camps(dt: float) -> void:
	var p := Vector3(body.position.x, 0, body.position.z)
	var now := {}
	for c in camps:
		var d: float = p.distance_to(c.pos)
		if d < 21.0 and not c.seen:
			c.seen = true
			hud.banner(c.name, "", "danger", UI.ORANGE if c.danger < 3 else UI.RED, c.danger)
			hint("sneak", "Stay out of the yellow light, grab loot, get out", "danger")
		if d < 9.6:
			now = c
			c.alarm = minf(1.0, c.alarm + dt / (62.0 - c.danger * 8.0) * (.6 if element() == "moon" else 1.0))
			if c.alarm >= 1.0 and not c.bell:
				c.bell = true
				_shake = .4
				Sfx.loop("alarm", true, -9, .1)
				_bell = true
				hud.banner("They're awake!", "Get out with your loot", "horn", UI.RED)
				for g in c.guards:
					if g.state != "dazed":
						g.state = "chase"
						g.lost = 0.0
		elif c.bell and d > 27.0:
			c.bell = false
			c.alarm = .35
			hud.toast("You lost them!", "check")
			Sfx.play("success", -6)
	var any := false
	for c in camps:
		any = any or c.bell
	if _bell and not any:
		_bell = false
		Sfx.loop("alarm", false)
	_camp = now
	hud.alarm(now.get("alarm", 0.0) if not now.is_empty() else -1.0)


# --- going home ---------------------------------------------------------------------------------------

func _ring(dt: float) -> void:
	if over:
		return
	var d := Vector2(body.position.x, body.position.z).length()
	if d > 9.0:
		_left_ring = true
	if _left_ring and d < 2.6:
		_ring_t += dt
		hud.ring(_ring_t / .9)
		if _ring_t >= .9:
			_finish(true)
	else:
		_ring_t = 0.0
		hud.ring(0.0)


var _result := {}


func _finish(ok: bool) -> void:
	if over:
		return
	over = true
	Sfx.loop("alarm", false)
	_paint.clear()
	var keep := 1.0 if ok else .5
	var res := {"ok": ok, "loot": {}, "eggs": [], "mode": mode, "camps": 0}
	for k in bag:
		var n := int(ceil(bag[k] * keep))
		if n > 0:
			res.loot[k] = n
	res.eggs = bag_eggs if ok else bag_eggs.slice(0, bag_eggs.size() / 2)
	for c in camps:
		if c.looted > 0 and ok:
			res.camps += 1
	_result = res
	_end_t = 1.7
	var r := rigs[cur]
	if ok:
		Sfx.play("success", -2)
		r.play("hop", 1.2)
		FX.sparkle(self, body.position, Color("#7df3ff"), 34, .5)
	else:
		Sfx.cue("whine", me().voice)
		hud.banner("%s is worn out" % me().name, "Flying home with half the loot", "heart", UI.ORANGE)
	var tw := body.create_tween()
	tw.tween_interval(.7)
	tw.tween_property(body, "position:y", 15.0, 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	hud.fade_out(1.1)


# --- invasion -----------------------------------------------------------------------------------------

func _raid(dt: float) -> void:
	if over:
		return
	_spawn_t -= dt
	if _to_spawn > 0 and _spawn_t <= 0.0:
		_to_spawn -= 1
		_spawn_t = _rng.randf_range(1.6, 3.4)
		var pool: Array = []
		for b in Data.breeds:
			if b.rarity <= 1 + int(G.defended / 3.0):
				pool.append(b.id)
		var r := DragonRig.create(pool.pick_random())
		add_child(r)
		var a := _rng.randf() * TAU
		r.position = Vector3(cos(a) * 30, 3.5, sin(a) * 30)
		r.scale = Vector3.ONE * .85
		r.state = "fly"
		r.fly_speed = .9
		r.mat.set_shader_parameter("rim_color", Color("#ff6060"))
		r.cue.connect(func(w: String): Sfx.cue(w, 1.1, -12))
		var c: Vector3 = HomeWorld.CRATES[_rng.randi() % HomeWorld.CRATES.size()]
		raiders.append({"id": raiders.size(), "rig": r, "state": "in", "goal": Vector3(c.x, 0, c.z) + Vector3(_rng.randf_range(-1.5, 1.5), 0, _rng.randf_range(-1.5, 1.5)), "t": 0.0, "sack": null, "yaw": atan2(-r.position.x, -r.position.z)})
		Sfx.cue("roar", 1.15, -9)
	var left := _to_spawn
	for r in raiders:
		if r.state == "gone":
			continue
		left += 1
		var rig: DragonRig = r.rig
		var pos := Vector3(rig.position.x, 0, rig.position.z)
		var sp := 6.6
		var y := 1.4
		match r.state:
			"in":
				if pos.distance_to(r.goal) < .9:
					r.state = "grab"
					r.t = 1.5
			"grab":
				sp = 0.0
				y = .5
				r.t -= dt
				if r.t <= 0.0:
					r.state = "flee"
					rig.play("grab", .5)
					var s := Props.make("sack")
					rig.add_child(s)
					s.position = Vector3(0, .1, .3)
					r.sack = s
					var out := pos.normalized() if pos.length() > .5 else Vector3.RIGHT
					r.goal = out.rotated(Vector3.UP, _rng.randf_range(-.7, .7)) * 34.0
					hint("sack", "It has a sack! Dive into it or paint a line in its path", "crate")
			"flee":
				sp = 5.4
				if pos.length() > 27.0:
					r.state = "gone"
					var took := G.steal(.045)
					lost.scales += took.scales
					lost.wood += took.wood
					hud.toast("One got away with a sack", "crate")
					Sfx.play("ui_error", -4)
			"dazed":
				sp = 0.0
				y = .1
				rig.state = "dazed"
				r.t -= dt
				if r.t <= 0.0:
					rig.state = "fly"
					rig.mat.set_shader_parameter("tint", Color(1, 1, 1, 0))
					r.state = "scared"
					r.goal = (pos.normalized() if pos.length() > .5 else Vector3.RIGHT) * 36.0
					Sfx.cue("yelp", 1.2, -4)
			"scared":
				sp = 11.0
				y = 4.0
				if pos.length() > 28.0:
					r.state = "gone"
		if r.state == "gone":
			rig.queue_free()
			continue
		var to: Vector3 = r.goal - pos
		if sp > 0.0 and to.length() > .2:
			var df := wrapf(atan2(to.x, to.z) - r.yaw, -PI, PI)
			r.yaw += clampf(df * 5.0, -4, 4) * dt
			rig.bank = clampf(df, -.6, .6)
			pos += Vector3(sin(r.yaw), 0, cos(r.yaw)) * minf(sp, to.length() * 3.0 + .5) * dt
		rig.position = Vector3(pos.x, lerpf(rig.position.y, y, dt * 3.0), pos.z)
		rig.rotation.y = r.yaw
	hud.raid(left, saved)
	if left == 0:
		over = true
		_result = {"ok": true, "mode": "defend", "saved": saved, "lost": lost, "loot": {"scales": saved * 22}, "eggs": [], "camps": 0}
		_end_t = 1.6
		Sfx.play("success", -2)
		rigs[cur].play("roar", 1.4)
		hud.fade_out(1.2)


func _foil(r: Dictionary, el: String) -> void:
	r.state = "dazed"
	r.t = 1.5
	saved += 1
	_shake = .35
	Sfx.play("hit", -2)
	Sfx.play("daze", -6)
	Sfx.buzz(35)
	if el != "":
		r.rig.mat.set_shader_parameter("tint", Color(Data.ELEMENTS[el].col, .4))
	FX.notes(self, r.rig.position + Vector3(0, 1.8, 0), "star", 4)
	if r.sack:
		r.sack.queue_free()
		r.sack = null
		FX.burst(self, r.rig.position, {"icon": "scale", "n": 9, "speed": 5.0, "gravity": Vector3(0, -9, 0), "size": .5, "life": .9})
		Sfx.play("loot", -4)


# --- camera -------------------------------------------------------------------------------------------

func hint(key: String, t: String, ic: String) -> void:
	if not _hints.has(key):
		_hints[key] = true
		hud.toast(t, ic)


func _camera(dt: float) -> void:
	var goal := body.position if not over else Vector3(body.position.x, LOW, body.position.z)
	goal += Vector3(vel.x, 0, vel.z) * .26
	_cam_pos = _cam_pos.lerp(goal, 1.0 - exp(-5.0 * dt))
	_shake = lerpf(_shake, 0.0, dt * 7.0)
	var vs := get_viewport().get_visible_rect().size
	var tall := clampf(vs.y / vs.x, .5, 2.2)
	var k := lerpf(.86, 1.06, clampf((tall - .6) / 1.2, 0, 1))
	var off := Vector3(0, 18.5, 9.8) * k
	# Keep the dragon above the thumbs in portrait.
	var push := Vector3(0, 0, lerpf(.3, 1.9, clampf((tall - .6) / 1.2, 0, 1)))
	cam.position = _cam_pos + off + push + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)) * _shake
	cam.look_at(cam.position - off + Vector3(0, 0, 0), Vector3.UP)


func ground(screen: Vector2) -> Vector3:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	return o - d * (o.y / minf(d.y, -.05))
