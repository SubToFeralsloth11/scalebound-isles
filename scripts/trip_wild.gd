class_name TripWild
extends Node3D
## Wild food on trips: sky ponds with leaping fish, nut trees you ram, hives with angry bees, and
## glowcap rings that light up one at a time.

const POND_R := 2.3
const POND_Y := .21

var trip: Trip
var ponds: Array = []       ## {pos, fish}
var trees: Array = []       ## {node, pos, hits, cd}
var swarms: Array = []      ## {node, pos, t, wait}
var caps: Array = []        ## glowcaps waiting to be touched


func pond(at: Vector3) -> void:
	Props.put(self, "pond", at, 0, 1.4)
	var p := {"pos": at, "fish": []}
	for i in 4:
		var id := Data.roll_fish("sky")
		var s: float = 1.2 + Data.FISH[id].rarity * .14
		var body := Props.fish(id)
		body.visible = false
		body.scale = Vector3.ONE * s * 1.25
		add_child(body)
		p.fish.append({"id": id, "body": body, "shade": Props.put(self, "fish_shadow", at, 0, s, false), "a": i * TAU / 4 + randf(), "r": randf_range(.7, 1.7),
			"dir": 1.0 if randf() < .5 else -1.0, "next": randf_range(.5, 3.5), "leap": -1.0, "stun": 0.0, "pos": at})
	ponds.append(p)


func tree(at: Vector3) -> void:
	trees.append({"node": Props.put(self, "nuttree", at, randf() * TAU, 1.0), "pos": at, "hits": 2, "cd": 0.0})


func ring(at: Vector3) -> void:
	_cap(at, 0, randf() * TAU)


func _cap(c: Vector3, n: int, a: float) -> void:
	# Stepping two fifths round each time draws a star, so the next one is always a short dash away.
	var l := trip._loot("glowcap", c + Vector3(cos(a), 0, sin(a)) * 2.6)
	l.ring = {"c": c, "n": n, "a": a}
	l.t = INF if n == 0 else 3.4 - n * .25
	l.node.scale = Vector3.ONE * .1
	l.node.create_tween().tween_property(l.node, "scale", Vector3.ONE * 1.2, .25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	caps.append(l)


## A glowcap was picked: light the next one, or pay out the finished ring.
func capped(l: Dictionary, at: Vector2) -> void:
	caps.erase(l)
	var n: int = l.ring.n + 1
	Sfx.play("scales", -4, .9 + n * .12)
	if n < 5:
		_cap(l.ring.c, n, l.ring.a + TAU * .4)
		return
	trip._add("shroom", 2, at)
	trip._add("crystal", 1, at)
	Sfx.play("success", -3)
	FX.sparkle(self, l.ring.c + Vector3(0, 1, 0), Color("#5ff0ff"), 34, .45)
	trip.hud.toast("Whole ring! Bonus glowcaps and a crystal", "shroom")


## Someone took honey. Calm bees do not mind.
func anger(l: Dictionary) -> void:
	if l.get("calm", false):
		return
	var n := Node3D.new()
	n.position = l.pos + Vector3(0, 1.3, 0)
	add_child(n)
	for i in 9:
		Props.put(n, "bee", Vector3.ZERO, 0, 1.3, false)
	swarms.append({"node": n, "t": 6.0, "wait": .8})
	Sfx.loop("bees", true, -7, .2)
	trip.hud.toast("Angry bees! Fly!", "danger")


func quiet() -> void:
	Sfx.loop("bees", false, 0, .3)


func _exit_tree() -> void:
	quiet()


## A patch of breath landed. Lightning stuns fish, smoke and pollen calm hives.
func breathed(at: Vector3, el: String) -> void:
	if el == "storm":
		for p in ponds:
			if p.pos.distance_to(at) < POND_R + .6:
				for f in p.fish:
					if f.stun <= 0.0:
						f.stun = 6.0
						f.leap = -1.0
						Sfx.play("daze", -8)
						FX.sparkle(self, f.pos, Color("#ffe94d"), 6, .24)
	elif el in ["leaf", "ember"]:
		for l in trip.loot:
			if l.kind == "hive" and not l.got and not l.has("calm") and l.pos.distance_to(at) < 2.4:
				l.calm = true
				FX.notes(self, l.pos + Vector3(0, 2.0, 0), "sleep", 3)
				trip.hud.toast("The bees are sleepy. Take your time", "honey")


func dashed(p: Vector3) -> void:
	for q in ponds:
		if q.pos.distance_to(p) > POND_R + 2.5:
			continue
		for f in q.fish.duplicate():
			if _flat(f.pos, p) < (2.0 if f.leap >= 0.0 else 1.15):
				_catch(q, f)
	for t in trees:
		if t.cd <= 0.0 and t.hits > 0 and _flat(t.pos, p) < 2.1:
			_shake(t)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _catch(q: Dictionary, f: Dictionary) -> void:
	if trip.bag_n >= trip.bag_max:
		trip.hint("full", "Bag full! Fly home to the glowing ring", "bag")
		return
	q.fish.erase(f)
	f.body.queue_free()
	f.shade.queue_free()
	var r := G.catch_fish(f.id)
	trip.bag_n += 1
	trip.rigs[trip.cur].play("grab", .5)
	trip._add(r.food, r.n, trip.cam.unproject_position(f.pos + Vector3(0, .8, 0)))
	Sfx.play("splash", -2)
	Sfx.buzz(30)
	FX.drops(self, f.pos + Vector3(0, .3, 0), 24)
	FX.ripple(self, f.pos, 1.6)
	if r.first or r.record:
		trip.hud.toast("%s %s, %d cm!" % ["New fish:" if r.first else "Biggest yet:", Data.FISH[f.id].name, r.cm], "fish_" + f.id)
		if r.first:
			Sfx.play("discover", -7)


func _shake(t: Dictionary) -> void:
	t.cd = .7
	t.hits -= 1
	trip._shake = .3
	Sfx.play("hit", -5)
	Sfx.play("pluck", -2, .8)
	Sfx.buzz(25)
	var tw: Tween = t.node.create_tween()
	for k in 5:
		tw.tween_property(t.node, "rotation:z", .10 * (1 if k % 2 == 0 else -1) * (1.0 - k * .17), .06)
	tw.tween_property(t.node, "rotation:z", 0.0, .06)
	FX.burst(self, t.pos + Vector3(0, 2.6, 0), {"n": 14, "speed": 3.0, "size": .3, "color": Color("#e08f3a"), "gravity": Vector3(0, -3, 0), "radius": 1.0, "life": 1.2, "spread": 120.0})
	var a0 := randf() * TAU
	for i in 2:
		var a := a0 + i * 2.4
		var l := trip._loot("nut", t.pos + Vector3(cos(a), 0, sin(a)) * randf_range(2.3, 3.0))
		# Out of reach until it lands, so you see it fall.
		l.got = true
		l.node.scale = Vector3.ONE * 1.7
		var fall: Tween = l.node.create_tween()
		fall.tween_property(l.node, "position:y", 0.0, .6).from(2.6).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		fall.tween_callback(func(): l.got = false)


## Taps on fish and trees dive at them. Returns true if the tap was used.
func tap(screen: Vector2) -> bool:
	var me := trip.body.position
	var best := 90.0
	var goal := Vector3.INF
	for q in ponds:
		if q.pos.distance_to(me) < 14.0:
			for f in q.fish:
				var d: float = trip.cam.unproject_position(f.pos).distance_to(screen)
				if d < best:
					best = d
					goal = f.pos
	for t in trees:
		if t.hits > 0 and t.pos.distance_to(me) < 14.0:
			var d: float = trip.cam.unproject_position(t.pos + Vector3(0, 1.8, 0)).distance_to(screen)
			if d < best:
				best = d
				goal = t.pos
	if goal == Vector3.INF:
		return false
	if _flat(goal, me) > 7.5:
		trip.hint("close", "Fly closer, then tap to dive", "swap")
	else:
		trip.dive(Vector2(goal.x - me.x, goal.z - me.z).normalized())
	return true


func step(dt: float) -> void:
	var me := Vector3(trip.body.position.x, 0, trip.body.position.z)
	var t := Time.get_ticks_msec() * .001
	for q in ponds:
		var d: float = q.pos.distance_to(me)
		if d > 34.0:
			continue
		if d < 9.0:
			trip.hint("pond", "Dive at fish to catch them, best when they jump", "fish")
		for f in q.fish.duplicate():
			_fish(q, f, dt, t, d)
			if f.stun > 0.0 and _flat(f.pos, me) < 1.4 and not trip.over:
				_catch(q, f)
	for k in trees:
		k.cd = maxf(0.0, k.cd - dt)
		if k.hits > 0 and k.pos.distance_to(me) < 8.0:
			trip.hint("tree", "Dive into the nut tree to shake it", "nut")
	for l in trip.loot:
		if l.kind == "hive" and not l.got and l.pos.distance_to(me) < 8.0:
			trip.hint("hive", "Bees! Calm them with Leaf or Ember breath, or grab and run", "honey")
	for l in caps.duplicate():
		if l.ring.n == 0:
			if l.pos.distance_to(me) < 8.0:
				trip.hint("cap", "Grab the glowcap, then chase the next one", "shroom")
			continue
		l.t -= dt
		if l.t < .7:
			l.node.scale = Vector3.ONE * 1.2 * maxf(.05, l.t / .7)
		if l.t <= 0.0:
			caps.erase(l)
			l.got = true
			l.node.queue_free()
			trip.hud.toast("The ring went dark. Be quicker next time", "shroom")
	_swarm(dt, t)


func _fish(q: Dictionary, f: Dictionary, dt: float, t: float, d: float) -> void:
	if f.stun > 0.0:
		f.stun -= dt
		f.body.visible = true
		f.shade.visible = false
		f.body.position = f.pos + Vector3(0, .08 + sin(t * 3.0 + f.a) * .04, 0)
		f.body.rotation = Vector3(0, f.a, PI * .5)
		if f.stun <= 0.0:
			f.body.visible = false
			f.shade.visible = true
		return
	f.a += f.dir * dt * (1.5 if f.leap >= 0.0 else .75)
	f.pos = q.pos + Vector3(cos(f.a) * f.r, POND_Y, sin(f.a) * f.r)
	var yaw: float = -f.a + (0.0 if f.dir < 0.0 else PI)
	f.shade.position = f.pos
	f.shade.rotation.y = yaw + sin(t * 7.0 + f.r * 9.0) * .16
	if f.leap < 0.0:
		f.next -= dt
		if f.next <= 0.0:
			f.leap = 0.0
			f.body.visible = true
			FX.ripple(self, f.pos, .9)
			if d < 13.0:
				Sfx.play("splash", -14, 1.3)
				FX.drops(self, f.pos, 8)
		return
	f.leap += dt / 1.05
	var k: float = f.leap
	f.body.position = f.pos + Vector3(0, sin(k * PI) * 1.9 - .2, 0)
	f.body.rotation = Vector3(-cos(k * PI) * 1.0, yaw, 0)
	if k >= 1.0:
		f.leap = -1.0
		f.next = randf_range(1.6, 4.2)
		f.body.visible = false
		FX.ripple(self, f.pos, 1.1)


func _swarm(dt: float, t: float) -> void:
	for s in swarms.duplicate():
		s.t -= dt
		s.wait -= dt
		var n: Node3D = s.node
		var to := trip.body.position - n.position
		if s.wait <= 0.0:
			n.position += to.normalized() * minf(8.0 * dt, to.length())
		for i in n.get_child_count():
			var b: Node3D = n.get_child(i)
			var a := t * (4.0 + i * .3) + i * 2.1
			b.position = Vector3(cos(a) * .55, sin(a * 1.7) * .35, sin(a) * .55)
			b.rotation.y = -a
		var stung: bool = s.wait <= 0.0 and to.length() < 1.0 and trip._safe <= 0.0 and trip._dash <= 0.0 and not trip.over
		if stung or s.t <= 0.0 or trip.over:
			swarms.erase(s)
			n.create_tween().tween_property(n, "scale", Vector3.ONE * .05, .4)
			get_tree().create_timer(.45).timeout.connect(n.queue_free)
			if swarms.is_empty():
				quiet()
			if stung:
				trip._bumped(to.normalized() * Vector3(1, 0, 1))
			elif not trip.over:
				trip.hud.toast("You lost the bees!", "check")
