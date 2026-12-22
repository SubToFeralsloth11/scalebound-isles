class_name HomeDragon
extends Node3D
## One dragon living on the farm: wanders, naps, plays, and reacts to care in its own way.

var d: Dictionary
var rig: DragonRig
var world: HomeWorld
var focus := false          ## the player is caring for this dragon
var busy := false           ## running a scripted reaction
var mode := ""
var target := Vector3.ZERO
var pace := 1.0
var cam: Camera3D
var carrying: Node3D

var _t := 0.0
var _yaw := 0.0
var _vel := 0.0
var _want := Vector3.INF
var _run := false
var _near := .35
var _token := 0
var _z := 0.0
var _purr := false
var hover := 0.0            ## lifts into the air when leaving for a trip


func setup(data: Dictionary, w: HomeWorld) -> void:
	d = data
	world = w
	rig = DragonRig.create(d.breed)
	add_child(rig)
	rig.personality = d.personality
	rig.voice = d.voice
	rig.cue.connect(_on_cue)
	position = w.spot()
	_yaw = randf() * TAU
	_t = randf_range(.5, 4.0)
	mode = "idle"
	_fit()


func _fit() -> void:
	rig.scale = Vector3.ONE * G.size_of(d)
	rig.mat.set_shader_parameter("dirt", clampf(d.dirt, 0, 1))
	rig.set_glow(.85 + d.level * .05)


func _on_cue(what: String) -> void:
	var far := cam and not focus and global_position.distance_to(cam.global_position) > 17.0
	if far and what in ["step", "land", "sniff", "roll", "shake", "chew", "coo", "giggle", "chirp", "huff"]:
		return
	Sfx.cue(what, d.voice * lerpf(1.35, 1.0, G.grown(d)), 0.0 if focus else -9.0)
	if what == "land":
		FX.dust(world, global_position + Vector3(0, .1, 0))
	elif what == "sneeze":
		FX.burst(world, rig.mouth_pos(), {"n": 14, "speed": 5.0, "dir": global_basis.z + Vector3(0, .15, 0), "spread": 16.0, "size": .35, "add": true,
			"color": Data.color(d.breed, "glow"), "life": .6, "gravity": Vector3.UP})
	elif what == "shake" and d.dirt < .05 and focus:
		FX.drops(world, global_position + Vector3(0, 1, 0), 22)


func _process(dt: float) -> void:
	rig.mood = lerpf(rig.mood, d.happy / 100.0, dt * 2.0)
	rig.energy = d.energy
	rig.detail = focus or not cam or global_position.distance_to(cam.global_position) < 24.0
	_z += dt
	if _z > .5:
		_z = 0.0
		_fit()
	if not busy and not focus:
		_live(dt)
	_move(dt)
	position.y = lerpf(position.y, hover, dt * 2.5)
	if carrying:
		carrying.global_position = rig.mouth_pos() - Vector3(0, .12, 0)


func _move(dt: float) -> void:
	var sp := 0.0
	if _want != Vector3.INF:
		var to := _want - position
		to.y = 0
		var dist := to.length()
		if dist > _near:
			var top := (3.7 if _run else .95) * pace
			sp = minf(top, dist * 2.4 + .3)
			var dir := to / dist
			for o in world.obstacles:
				var away: Vector3 = position - o[0]
				away.y = 0
				var gap: float = away.length() - o[1] - .8
				if gap < .7 and away.dot(dir) < 0:
					var side := Vector3(-away.z, 0, away.x).normalized()
					if side.dot(dir) < 0:
						side = -side
					dir = (dir + side * 1.6 + away.normalized() * maxf(0.0, .5 - gap)).normalized()
			_face(dir, dt, 5.0 if _run else 3.0)
			position += Vector3(sin(_yaw), 0, cos(_yaw)) * _vel * dt
		else:
			_want = Vector3.INF
	_vel = lerpf(_vel, sp, 1.0 - exp(-7.0 * dt))
	rig.speed = _vel / G.size_of(d) if _vel > .08 else 0.0
	rotation.y = _yaw


func _face(dir: Vector3, dt: float, rate := 3.0) -> float:
	var want := atan2(dir.x, dir.z)
	var diff := wrapf(want - _yaw, -PI, PI)
	var turn := clampf(diff * rate, -rate, rate)
	_yaw += turn * dt
	rig.turn_rate = lerpf(rig.turn_rate, turn, dt * 6.0)
	return absf(diff)


func go(p: Vector3, run := false, near := .35) -> void:
	_want = p
	_run = run
	_near = near
	if rig.state in ["sit", "lie", "sleep"]:
		rig.state = "idle"


func halt() -> void:
	_want = Vector3.INF


func _live(dt: float) -> void:
	_t -= dt
	if rig.state == "sleep":
		rig.look_w = 0.0
		if fmod(rig._time, 5.4) < dt:
			if cam and global_position.distance_to(cam.global_position) < 16.0:
				Sfx.cue("snore", d.voice, -14)
			FX.notes(world, rig.bone_pos("head") + Vector3(0, .5, 0), "sleep", 2)
	if _want == Vector3.INF and _vel < .2:
		rig.turn_rate = lerpf(rig.turn_rate, 0.0, dt * 4.0)
	if _t > 0.0:
		return
	# Choose what to do next. Personality, energy and mood weigh the options.
	var hour := randf()
	var tired: float = 1.0 - d.energy
	if rig.state in ["sit", "lie", "sleep"] and randf() < .55:
		rig.state = "idle"
		rig.play("stretch" if randf() < .6 else "yawn", 2.4)
		_t = 3.0
		return
	rig.state = "idle"
	rig.look_w = 0.0
	if hour < .40:
		go(world.spot(), randf() < d.energy * .35)
		_t = randf_range(3.0, 7.0)
	elif hour < .40 + .16 * tired + .05:
		rig.state = "sleep"
		_t = randf_range(12, 26)
	elif hour < .66:
		rig.state = "sit" if randf() < .5 else "lie"
		rig.look = (cam.global_position if cam and randf() < .4 else global_position + Vector3(randf_range(-6, 6), 1, randf_range(2, 6)))
		rig.look_w = .8
		_t = randf_range(5, 11)
	else:
		var fun := {"goofy": ["tail_chase", "roll", "trip", "hop", "sneeze"], "sassy": ["look_away", "yawn", "stretch", "shake", "sneeze"],
			"shy": ["sniff", "sniff", "yawn", "nuzzle", "wave"], "brave": ["roar", "pounce", "hop", "shake", "roar"]}
		var a: String = fun[d.personality].pick_random()
		if d.happy < 25:
			a = "sad"
		do(a)
		_t = 3.6


func do(a: String, dur := 0.0) -> void:
	if dur <= 0.0:
		dur = {"tail_chase": 2.2, "roll": 3.2, "trip": 2.6, "hop": 1.3, "sneeze": 1.5, "look_away": 2.8, "yawn": 2.2, "stretch": 2.4, "shake": 1.3, "sniff": 1.7,
			"nuzzle": 1.8, "wave": 1.8, "roar": 2.0, "pounce": 1.3, "sad": 2.2, "eat": 2.0, "love_food": 2.6, "yuck": 1.8, "giggle": 1.4, "shy": 1.9}.get(a, 1.5)
	rig.play(a, dur)
	if a == "tail_chase":
		var tw := create_tween()
		tw.tween_property(self, "_yaw", _yaw + TAU * 2, dur * .85).set_trans(Tween.TRANS_SINE)


## Takes over this dragon for a scripted moment, cancelling whatever it was doing.
func claim() -> void:
	busy = true
	_token += 1
	halt()
	rig.stop_action()
	rig.state = "idle"


## Sniffs around, then digs. Returns false if something else needed the dragon first.
func dig() -> bool:
	claim()
	var tk := _token
	do("sniff")
	await wait(1.6)
	if tk != _token:
		return false
	do("pounce", 1.0)
	await wait(.7)
	if tk != _token:
		return false
	busy = false
	_t = 2.5
	return true


func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func face_to(p: Vector3, t := .6) -> void:
	var dir := p - position
	var want := _yaw + wrapf(atan2(dir.x, dir.z) - _yaw, -PI, PI)
	var tw := create_tween()
	tw.tween_property(self, "_yaw", want, t).set_trans(Tween.TRANS_SINE)


# --- care reactions ------------------------------------------------------------------------------------

func enter_focus(c: Camera3D) -> void:
	focus = true
	_token += 1
	busy = false
	halt()
	rig.stop_action()
	var asleep := rig.state == "sleep"
	rig.state = "idle"
	rig.look_w = 1.0
	rig.look = c.global_position
	if asleep:
		do("yawn")
	else:
		do({"sassy": "look_away", "goofy": "hop", "shy": "shy", "brave": "roar"}[d.personality] if d.happy > 30 else "sad")


func leave_focus() -> void:
	focus = false
	busy = false
	_token += 1
	rig.look_w = 0.0
	rig.petting = 0.0
	purr(false)
	if carrying:
		carrying.queue_free()
		carrying = null
	_t = 1.0


func purr(on: bool) -> void:
	if on != _purr:
		_purr = on
		Sfx.loop("purr", on, -8, .3)


func eat(item: String) -> String:
	var res := G.feed(d, item)
	if res in ["none", "full"]:
		if res == "full":
			do("yuck", 1.4)
		return res
	busy = true
	var tk := _token
	match res:
		"love":
			do("love_food")
		"hate":
			do("yuck")
			Sfx.play("lick", -6)
		_:
			do("eat")
	if res != "hate":
		get_tree().create_timer(.42).timeout.connect(func():
			FX.burst(world, rig.mouth_pos(), {"n": 8, "speed": 2.2, "size": .13, "color": Data.FOODS[item].col, "gravity": Vector3(0, -7, 0), "life": .6}))
	await wait(2.0)
	if tk != _token:
		return res
	if res == "love":
		FX.hearts(world, rig.bone_pos("head") + Vector3(0, .5, 0), 8)
		Sfx.play("heart", -4)
	elif res != "hate":
		FX.hearts(world, rig.bone_pos("head") + Vector3(0, .5, 0), 3 if res == "ok" else 5)
	_after(res)
	busy = false
	return res


func _after(res: String) -> void:
	if res == "hate":
		return
	var p := randf()
	if d.personality == "sassy" and p < .5:
		do("look_away", 1.8)
	elif d.personality == "shy" and p < .5:
		do("nuzzle")
	elif d.personality == "goofy" and p < .4:
		do("sneeze")


## Ball fetch. Every personality has its own version; every one ends with the ball back at your feet.
func fetch(ball: Node3D, home_spot: Vector3) -> void:
	busy = true
	_token += 1
	var tk := _token
	rig.look = ball.global_position
	rig.look_w = 1.0
	var gone := func() -> bool: return tk != _token or not is_instance_valid(ball)
	match d.personality:
		"sassy":
			do("look_away", 2.8)
			await wait(2.9)
			if gone.call(): return
			do("sniff", .8)
			await wait(.7)
		"shy":
			do("shy", 1.6)
			await wait(1.5)
		"goofy":
			do("hop", .9)
			await wait(.8)
		_:
			do("pounce", 1.0)
			await wait(.85)
	if gone.call(): return
	go(ball.global_position, d.personality != "shy", .9 * G.size_of(d))
	if d.personality == "goofy":
		await wait(.55)
		if gone.call(): return
		var keep := _want
		halt()
		do("trip", 2.0)
		await wait(1.9)
		if gone.call(): return
		go(keep, true, .9 * G.size_of(d))
	var guard := 0.0
	while _want != Vector3.INF and guard < 6.0:
		await get_tree().process_frame
		if gone.call(): return
		_want = Vector3(ball.global_position.x, 0, ball.global_position.z)
		rig.look = ball.global_position
		guard += get_process_delta_time()
	if d.personality == "shy":
		do("sniff", 1.2)
		await wait(1.1)
		if gone.call(): return
	rig.play("eat", 1.6)
	await wait(.22)
	if gone.call(): return
	Sfx.play("ball_catch", -3)
	rig.stop_action()
	carrying = ball
	if d.personality == "goofy":
		do("roll", 2.4)
		await wait(2.3)
		if gone.call(): return
	go(home_spot, d.personality != "sassy", .3)
	guard = 0.0
	while _want != Vector3.INF and guard < 7.0:
		await get_tree().process_frame
		if gone.call(): return
		guard += get_process_delta_time()
	if cam:
		rig.look = cam.global_position
		face_to(Vector3(cam.global_position.x, 0, cam.global_position.z))
	await wait(.55)
	if gone.call(): return
	carrying = null
	Sfx.play("ball_bounce", -5)
	var tw := ball.create_tween()
	tw.tween_property(ball, "position:y", .02, .28).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	do({"sassy": "look_away", "shy": "nuzzle", "goofy": "hop", "brave": "roar"}[d.personality], 1.7)
	FX.hearts(world, rig.bone_pos("head") + Vector3(0, .5, 0), 6)
	Sfx.play("heart", -5)
	G.delight(d, 9.0 + d.playful * 6.0)
	await wait(1.6)
	if tk == _token:
		busy = false
		if is_instance_valid(ball):
			ball.queue_free()
