class_name Fishing
extends Node3D
## The farm pond. Shadows swim in it all the time; while `active` you cast at them, wait for the
## tug, then hold and let go to land the fish before the line snaps.

const C := HomeWorld.POND
const R := 1.95             ## how far from the middle fish swim
const Y := .235             ## water surface

var home: Home
var active := false
var state := "idle"         ## idle, cast, wait, bite, reel, show
var fish: Array = []        ## {id, node, pos, yaw, goal, wary}
var bait := ""
var line := 0.0             ## strain on the line, snaps at 1
var pulled := 0.0           ## how far in the fish is, landed at 1
var holding := false

var _f: Dictionary = {}     ## the fish that is interested or hooked
var _t := 0.0
var _nibbles := 0
var _dip := 0.0
var _surge := false
var _surge_t := 0.0
var _click := 0.0
var _from := Vector3.ZERO
var _rod: Node3D
var _bob: Node3D
var _string: MeshInstance3D
var _buddy: HomeDragon
var _ui: Control
var _hint: Label
var _gauge: Control
var _line_bar: ProgressBar
var _pull_bar: ProgressBar
var _bait_btn := {}


func _ready() -> void:
	_rod = Props.put(self, "rod", C + Vector3(1.0, .5, 3.5), 0, 1.0)
	_rod.rotation = Vector3(-.75, .25, 0)
	_bob = Props.put(self, "bobber", C, 0, 1.25, false)
	_string = MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(.022, .022, 1)
	_string.mesh = b
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color.WHITE
	_string.material_override = m
	_string.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_string)
	_rod.visible = false
	_bob.visible = false
	_string.visible = false


func camera(vs: Vector2) -> Transform3D:
	var dist := maxf(9.5, 6.3 / (2.0 * tan(deg_to_rad(21.0)) * vs.x / vs.y))
	var at := C + Vector3(0, 0, .35)
	return Transform3D(Basis(), at + Vector3(0, .80, .60) * dist).looking_at(at, Vector3.UP)


func start() -> void:
	active = true
	state = "idle"
	_rod.visible = true
	var sq := G.squad_dragons()
	_buddy = home.actor(sq[0]) if sq.size() else null
	if _buddy:
		# Your lead dragon watches from the far bank.
		_buddy.claim()
		_buddy.position = C + Vector3(-.7, 0, -3.9)
		_buddy._yaw = .1
		_buddy.rig.state = "sit"
		_buddy.rig.look_w = .9
	_build_ui()
	say("Tap the water next to a shadow" if fish.size() else "The pond is empty. Fish swim back soon.")


func stop() -> void:
	active = false
	state = "idle"
	holding = false
	_f = {}
	for n: Node3D in [_rod, _bob, _string]:
		n.visible = false
	if is_instance_valid(_buddy):
		_buddy.busy = false
		_buddy.rig.state = "idle"
		_buddy.rig.look_w = 0.0
		_buddy.position = C + Vector3(-4.2, 0, .8)
		_buddy.go(home.world.spot())
	_buddy = null
	_ui.queue_free()
	_ui = null


# --- interface ----------------------------------------------------------------------------------------

func _build_ui() -> void:
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home.hud.root.add_child(_ui)
	var head := UI.row(10, false)
	head.set_anchors_preset(Control.PRESET_TOP_WIDE)
	head.offset_left = 14
	head.offset_right = -14
	head.offset_top = 16
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(head)
	var book := Btn.make("Fish log", "book", UI.PURPLE, Vector2(220, 78), 28)
	book.pressed.connect(home.hud.open_fish_log)
	head.add_child(book)
	head.add_child(UI.spacer())
	var x := Btn.make("", "close", UI.RED, Vector2(82, 78))
	x.sound = "ui_back"
	x.pressed.connect(home.end_fish)
	head.add_child(x)
	var col := UI.col(12)
	col.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.offset_bottom = -18
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(col)
	var hp := UI.panel(Color(UI.NIGHT, .88), 28, 12)
	hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hint = UI.text("", 29, Color.WHITE)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hp.add_child(_hint)
	col.add_child(hp)
	_gauge = UI.panel(Color(UI.CREAM, .97), 32, 16)
	_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gauge.visible = false
	col.add_child(_gauge)
	var gv := UI.col(8)
	_gauge.add_child(gv)
	_pull_bar = _bar_row(gv, "fish", "Fish", UI.BLUE)
	_line_bar = _bar_row(gv, "rod", "Line", UI.GREEN)
	var bp := UI.panel(Color(UI.NIGHT, .88), 34, 12)
	col.add_child(bp)
	var bv := UI.row(10)
	bp.add_child(bv)
	_bait_btn.clear()
	for k: String in Data.BAITS:
		var b := Btn.make("Hook" if k == "" else "", Data.BAITS[k].icon, UI.BLUE, Vector2(200, 96), 27)
		if k != "":
			b.label = UI.text("", 27, Color.WHITE, true)
			b.get_child(0).add_child(b.label)
		b.pressed.connect(_pick_bait.bind(k))
		bv.add_child(b)
		_bait_btn[k] = b
	_baits()


func _bar_row(to: Control, ic: String, txt: String, col: Color) -> ProgressBar:
	var h := UI.row(10)
	h.add_child(UI.icon(ic, 46))
	var l := UI.text(txt, 26)
	l.custom_minimum_size.x = 70
	h.add_child(l)
	var b := UI.bar(col, 32, 420)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(b)
	to.add_child(h)
	return b


func _pick_bait(k: String) -> void:
	if k != "" and int(G.food.get(k, 0)) <= 0:
		Sfx.play("ui_error", -6)
		say("No %s left to use as bait" % Data.FOODS[k].name)
		return
	bait = k
	_baits()
	if state == "idle":
		say(Data.BAITS[k].text)


func _baits() -> void:
	if bait != "" and int(G.food.get(bait, 0)) <= 0:
		bait = ""
	for k in _bait_btn:
		var b: Btn = _bait_btn[k]
		b.set_color(UI.GREEN if k == bait else Color("#5a4fa0"), 26)
		if k != "":
			b.set_text2("x%d" % int(G.food.get(k, 0)))


func say(t: String) -> void:
	if _hint and _hint.text != t:
		_hint.text = t
		UI.pop(_hint.get_parent(), .85)


# --- touch --------------------------------------------------------------------------------------------

func press(screen: Vector2) -> void:
	match state:
		"idle":
			var o := home.cam.project_ray_origin(screen)
			var d := home.cam.project_ray_normal(screen)
			var p := o - d * ((o.y - Y) / minf(d.y, -.05)) - C
			p.y = 0
			if p.length() > R + 1.2:
				return
			if fish.is_empty():
				Sfx.play("ui_error", -8)
				say("The pond is empty. Fish swim back soon.")
				return
			_cast(C + p.limit_length(R) + Vector3(0, Y, 0))
		"wait":
			if not _f.is_empty() and _nibbles >= 0:
				_spook(_f)
				say("Too soon! Wait for the big tug")
			else:
				say("Tap the water next to a shadow")
			_reel_back()
		"bite":
			state = "reel"
			holding = true
			line = .15
			pulled = .18
			_surge = false
			_surge_t = 1.0
			_from = _bob.position
			_gauge.visible = true
			Sfx.play("splash", -5)
			Sfx.buzz(35)
			FX.drops(self, _bob.position, 16)
			say("Hold to reel. Let go when it fights!")
		"reel":
			holding = true


func release() -> void:
	holding = false


func _tip() -> Vector3:
	return _rod.to_global(Vector3(0, 2.68, 0))


func _cast(p: Vector3) -> void:
	state = "cast"
	Sfx.play("ball_throw", -5)
	_bob.visible = true
	_string.visible = true
	if bait == "honey":
		_tempt()
	var a := _tip()
	var tw := _rod.create_tween()
	tw.tween_property(_rod, "rotation:x", -.25, .12)
	tw.tween_property(_rod, "rotation:x", -.95, .16).set_trans(Tween.TRANS_BACK)
	tw.tween_property(_rod, "rotation:x", -.75, .3)
	var fly := _bob.create_tween()
	_bob.position = a
	fly.tween_interval(.12)
	fly.tween_method(func(k: float): _bob.position = a.lerp(p, k) + Vector3(0, sin(k * PI) * 1.3, 0), 0.0, 1.0, .48)
	fly.tween_callback(_landed)


func _landed() -> void:
	if state != "cast":
		return
	state = "wait"
	_f = {}
	_nibbles = -1
	_t = randf_range(.5, 1.5)
	_dip = .2
	Sfx.play("bubble_pop", -2, .8)
	FX.ripple(self, _bob.position, .9)
	FX.drops(self, _bob.position, 6)
	say("Wait for the big tug...")
	for f in fish:
		if _flat(_bob.position).distance_to(f.pos) < .42:
			_spook(f)
			say("Plop! Right on its head. Cast beside them")


func _reel_back() -> void:
	state = "idle"
	_f = {}
	holding = false
	_gauge.visible = false
	_bob.visible = false
	_string.visible = false
	_rod.rotation = Vector3(-.75, .25, 0)
	_baits()


## Honey swaps the plainest fish in the pond for a luckier pick.
func _tempt() -> void:
	var worst: Dictionary = {}
	for f in fish:
		if worst.is_empty() or Data.FISH[f.id].rarity < Data.FISH[worst.id].rarity:
			worst = f
	if worst.is_empty() or Data.FISH[worst.id].rarity >= 2:
		return
	var id := Data.roll_fish("home", true)
	if Data.FISH[id].rarity > Data.FISH[worst.id].rarity:
		worst.id = id
		worst.node.scale = Vector3.ONE * _scale(id)
		FX.sparkle(self, _world(worst.pos), Color("#ffd76a"), 14, .24)


# --- fish ---------------------------------------------------------------------------------------------

func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x - C.x, p.z - C.z)


func _world(p: Vector2) -> Vector3:
	return C + Vector3(p.x, Y, p.y)


func _scale(id: String) -> float:
	return .62 + Data.FISH[id].rarity * .17 + float(Data.FISH[id].size[1]) * .0022


func _spook(f: Dictionary) -> void:
	f.wary = 3.0
	var away: Vector2 = f.pos - _flat(_bob.position)
	f.goal = (f.pos + (away.normalized() if away.length() > .01 else Vector2.RIGHT) * 2.0).limit_length(R)
	Sfx.play("bubble_pop", -8, 1.3)


func _spawn() -> void:
	var id := Data.roll_fish("home")
	var p := Vector2.from_angle(randf() * TAU) * randf_range(.3, R)
	var n := Props.put(self, "fish_shadow", _world(p), 0, .05, false)
	n.create_tween().tween_property(n, "scale", Vector3.ONE * _scale(id), .6)
	fish.append({"id": id, "node": n, "pos": p, "yaw": randf() * TAU, "goal": p, "wary": 0.0})


func _swim(f: Dictionary, dt: float) -> void:
	f.wary = maxf(0.0, f.wary - dt)
	var to: Vector2 = f.goal - f.pos
	if to.length() < .25 and is_same(f, _f):
		return
	if to.length() < .25:
		f.goal = Vector2.from_angle(randf() * TAU) * randf_range(.2, R)
		return
	var sp := 2.2 if f.wary > 2.0 else .75 if is_same(f, _f) else .34
	var df := wrapf(atan2(to.x, to.y) - f.yaw, -PI, PI)
	f.yaw += clampf(df * 5.0, -4.5, 4.5) * dt * (1.0 + sp)
	f.pos += Vector2(sin(f.yaw), cos(f.yaw)) * sp * dt * maxf(.25, cos(df))
	f.pos = f.pos.limit_length(R + .1)


func _process(dt: float) -> void:
	if state == "idle" or state == "wait":
		if fish.size() < G.stock("pond"):
			_spawn()
	var t := Time.get_ticks_msec() * .001
	for f in fish:
		if state == "reel" and is_same(f, _f):
			continue
		_swim(f, dt)
		f.node.position = _world(f.pos)
		f.node.rotation.y = f.yaw + sin(t * 7.0 + f.goal.x * 9.0) * .16
	if not active:
		return
	_dip = lerpf(_dip, 0.0, dt * 7.0)
	match state:
		"wait":
			_wait(dt)
		"bite":
			_t -= dt
			_dip = maxf(_dip, .16)
			if _t <= 0.0:
				_spook(_f)
				say("It got away with the bait" if bait != "" else "Too slow! It swam off")
				_reel_back()
		"reel":
			_fight(dt)
	if state in ["wait", "bite"]:
		_bob.position.y = Y - _dip + sin(t * 2.4) * .015
	if _string.visible:
		var a := _tip()
		var b := _bob.position + Vector3(0, .28, 0)
		_string.look_at_from_position((a + b) * .5, b, Vector3.UP if absf((b - a).normalized().y) < .98 else Vector3.RIGHT)
		_string.scale = Vector3(1, 1, a.distance_to(b))
	if is_instance_valid(_buddy) and state != "show":
		_buddy.rig.look = _bob.position if _bob.visible else home.cam.global_position


func _wait(dt: float) -> void:
	_t -= dt
	var at := _flat(_bob.position)
	if _f.is_empty():
		if _t > 0.0:
			return
		var best := 3.4 if bait == "berry" else 1.5
		for f in fish:
			var d: float = at.distance_to(f.pos)
			if f.wary <= 0.0 and d < best:
				best = d
				_f = f
		if _f.is_empty():
			_t = .4
			_nibbles -= 1
			if _nibbles < -14:
				_nibbles = -1
				say("Nothing near. Tap to pull in and cast again")
			return
		_nibbles = -1
	var from: Vector2 = _f.pos - at
	_f.goal = at + from.normalized() * .30
	if _nibbles < 0:
		if from.length() < .58:
			_nibbles = randi_range(0, 3)
			_t = randf_range(.35, .9)
		return
	if _t > 0.0:
		return
	if _nibbles > 0:
		_nibbles -= 1
		_t = randf_range(.45, 1.1)
		_dip = .075
		Sfx.play("bubble_pop", -9, 1.15)
		FX.ripple(self, Vector3(_bob.position.x, Y, _bob.position.z), .4, .5)
		return
	state = "bite"
	_t = .95 - Data.FISH[_f.id].rarity * .07
	_dip = .3
	if bait != "":
		G.food[bait] = maxi(0, int(G.food[bait]) - 1)
	Sfx.play("splash", -8, 1.25)
	Sfx.buzz(60)
	FX.ripple(self, Vector3(_bob.position.x, Y, _bob.position.z), 1.2, .6)
	FX.burst(self, _bob.position + Vector3(0, 1.0, 0), {"icon": "danger", "n": 1, "speed": .5, "gravity": Vector3.ZERO, "size": 1.5, "life": .9, "spread": 1.0, "radius": .01})
	say("NOW! Tap!")


func _fight(dt: float) -> void:
	var pull: float = Data.FISH[_f.id].pull
	_surge_t -= dt
	if _surge_t <= 0.0:
		_surge = not _surge
		_surge_t = randf_range(.6, .8 + pull * .5) if _surge else randf_range(1.0, 2.3 - pull)
		if _surge:
			Sfx.play("splash", -11, 1.3)
			Sfx.buzz(25)
	if holding:
		line += (.24 + (.55 + pull * .8 if _surge else 0.0)) * dt
		pulled += (.34 - pull * .13) * (.35 if _surge else 1.0) * dt
		_click -= dt
		if _click <= 0.0:
			_click = .17
			Sfx.play("reel", -9, .9 + line * .35)
	else:
		line = maxf(0.0, line - .75 * dt)
		pulled -= (.05 + pull * (.16 if _surge else .05)) * dt
	var t := Time.get_ticks_msec() * .001
	var side := sin(t * (6.5 if _surge else 2.6)) * (.55 if _surge else .22)
	var p := _flat(_from).lerp(Vector2(.6, R - .1), clampf(pulled, 0, 1)) + Vector2(side, 0)
	p = p.limit_length(R)
	_f.pos = _f.pos.lerp(p, 1.0 - exp(-9.0 * dt))
	_f.yaw = lerp_angle(_f.yaw, atan2(_f.pos.x - .6, _f.pos.y - R) + side, dt * 8.0)
	_f.node.position = _world(_f.pos)
	_f.node.rotation.y = _f.yaw + sin(t * 18.0) * .25
	_bob.position = _world(_f.pos) + Vector3(0, -.05 - .06 * absf(sin(t * 9.0)), 0)
	_rod.rotation.x = -.75 - line * .38 + (randf_range(-.02, .02) if line > .7 else 0.0)
	if _surge and randf() < dt * 14.0:
		FX.drops(self, _bob.position, 5)
		FX.ripple(self, _world(_f.pos), .7, .5)
	_pull_bar.value = pulled
	_line_bar.value = line
	_line_bar.modulate = Color.WHITE if line < .55 else Color(2.2, 1.0, .5) if line < .8 else Color(2.6, .45, .5)
	say("It's fighting! Let go!" if _surge and holding else "Let it tire..." if _surge else "Hold to reel!" if not holding else "Reel it in!" if line < .7 else "Careful, the line!")
	if line >= 1.0:
		Sfx.play("line_snap", -2)
		Sfx.buzz(80)
		home._shake = .12
		_spook(_f)
		_reel_back()
		say("Snap! The line broke. Let go when it fights")
	elif pulled <= 0.0:
		_spook(_f)
		_reel_back()
		say("It wriggled free. Hold a bit longer next time")
	elif pulled >= 1.0:
		_caught()


func _caught() -> void:
	state = "show"
	var f := _f
	var at := _world(f.pos)
	G.take_wild("pond")
	fish.erase(f)
	f.node.queue_free()
	var res := G.catch_fish(f.id)
	_reel_back()
	state = "show"
	say("Got it!")
	Sfx.play("splash", -1)
	Sfx.buzz(70)
	FX.drops(self, at, 26)
	FX.ripple(self, at, 1.6)
	var n := Props.fish(f.id)
	add_child(n)
	var s: float = 1.1 + Data.FISH[f.id].rarity * .22
	var end := home.cam.global_position.lerp(C + Vector3(0, 0, .35), .55)
	var tw := n.create_tween().set_parallel()
	n.scale = Vector3.ONE * .4
	n.rotation = Vector3(-.9, 1.2, 0)
	tw.tween_property(n, "position", end, .75).from(at).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "scale", Vector3.ONE * s, .6)
	tw.tween_property(n, "rotation", Vector3(-.6, PI / 2 + TAU, 0), 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if is_instance_valid(_buddy):
		_buddy.rig.state = "idle"
		_buddy.do("hop" if not res.first else "love_food")
	await get_tree().create_timer(1.0).timeout
	Sfx.play("discover" if res.first else "success", -4)
	FX.sparkle(self, n.position, Data.FISH[f.id].col.lightened(.3), 26, .3)
	await get_tree().create_timer(.45).timeout
	var give: bool = await home.hud.caught(res, _buddy.d.name if is_instance_valid(_buddy) else "")
	n.queue_free()
	state = "idle"
	if give and is_instance_valid(_buddy):
		var r := await _buddy.eat(res.food)
		if active:
			home.fed(_buddy, res.food, r)
			_buddy.busy = true
			_buddy.rig.state = "sit"
	if active:
		_baits()
		say("Tap the water next to a shadow" if fish.size() else "The pond is empty. Fish swim back soon.")
