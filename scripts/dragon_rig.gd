class_name DragonRig
extends Node3D
## Procedural dragon animation. Every pose is a set of target "controls" (body height, spine bend, foot
## positions, lids...). Springs chase the targets, so any two poses blend with natural overshoot, and leg IK
## keeps the paws planted. The model faces +Z.

signal cue(what: String)          ## sound and effect moments: step, flap, land, roar...
signal action_done(what: String)

enum {
	BX, BY, BZ, PITCH, YAW, ROLL, SPY, SPP, NP, NY, NR, HP, HY, HR, JAW,
	LUL, LUR, LD, BROW, EX, EY, EAR, TP, TY, TWAVE, TCURL,
	WF, WR, WM, WTIP, WSW,
	F0X, F0Y, F0Z, F1X, F1Y, F1Z, F2X, F2Y, F2Z, F3X, F3Y, F3Z,  # hind l, hind r, front l, front r
	FBODY, FPITCH, SQ, COUNT
}

const LEGS := ["hind_l", "hind_r", "front_l", "front_r"]

var breed := ""
var shape := ""
var meta: Dictionary
var skel: Skeleton3D
var mesh: MeshInstance3D
var mat: ShaderMaterial
var halos: Array[MeshInstance3D] = []

var state := "idle"        ## idle, sit, lie, sleep, fly, play_dead
var speed := 0.0           ## ground speed in model units per second, drives walk and gallop
var fly_speed := 0.0       ## 0 hover .. 1 fast glide
var bank := 0.0
var turn_rate := 0.0
var mood := 0.7            ## 0 sad .. 1 delighted
var energy := 0.5
var personality := "goofy"
var look := Vector3.ZERO   ## world point to look at when look_w > 0
var look_w := 0.0
var lean := Vector3.ZERO   ## body leans into scratches (local)
var petting := 0.0
var action := ""
var detail := true         ## false: update at half rate
var voice := 1.0

var _v := PackedFloat32Array()
var _d := PackedFloat32Array()
var _t := PackedFloat32Array()
var _k := PackedFloat32Array()
var _time := 0.0
var _act_t := 0.0
var _act_n := 0.0
var _act_dur := 1.0
var _act_prev := 0.0
var _phase := 0.0
var _flap := 0.0
var _blink := 1.0
var _blink_t := 2.0
var _dart := Vector2.ZERO
var _dart_t := 0.5
var _ear_tw := 0.0
var _idx := {}
var _rest := {}
var _tail_y := PackedFloat32Array()
var _tail_yv := PackedFloat32Array()
var _tail_p := PackedFloat32Array()
var _tail_pv := PackedFloat32Array()
var _legs: Array = []
var _h := 1.0              # hip height, scales vertical motion
var _seed := 0.0
var _acc := 0.0
var _down := 0.0           # how far the body drops to lie on its belly
var _air := 0.0
var _root_i := 0
var _state_t := 0.0
var _last_state := ""
var _chain_n := ["spine1", "spine2", "chest", "neck1", "neck2", "neck3", "head"]
var _chain_i := PackedInt32Array()
var _chain_o: Array[Vector3] = []
var _tail_i := PackedInt32Array()
var _long := 1.0

static var _scenes := {}
static var _quad: QuadMesh


static func create(breed_id: String) -> DragonRig:
	var r := DragonRig.new()
	r.setup(breed_id)
	return r


func setup(breed_id: String) -> void:
	breed = breed_id
	var data: Node = Engine.get_main_loop().root.get_node("Data")
	meta = data.rigs[breed]
	shape = meta.shape
	if not _scenes.has(breed):
		_scenes[breed] = load("res://assets/models/dragons/%s.glb" % breed)
	var scene: Node3D = _scenes[breed].instantiate()
	add_child(scene)
	skel = scene.find_children("*", "Skeleton3D", true, false)[0]
	mesh = scene.find_children("*", "MeshInstance3D", true, false)[0]
	mat = ShaderMaterial.new()
	mat.shader = preload("res://shaders/dragon.gdshader")
	var p: Dictionary = data.by_id[breed].pal
	var cols := PackedColorArray([Color(p.body), Color(p.belly), Color(p.accent), Color(p.wing), Color(p.horn), Color(p.glow),
		Color(p.eye), Color("#120c1c"), Color("#fbfdff"), Color("#8e2f4c"), Color(p.extra)])
	mat.set_shader_parameter("pal", cols)
	mesh.material_override = mat
	mesh.custom_aabb = AABB(Vector3(-3, -1, -4), Vector3(6, 5, 8))
	_seed = randf() * 100.0
	mat.set_shader_parameter("pulse_phase", _seed)
	for n in meta.bones:
		var a: Array = meta.bones[n]
		_rest[n] = Vector3(a[0], a[1], a[2])
		_idx[n] = skel.find_bone(n)
	_root_i = _idx["pelvis"]
	var prev: Vector3 = _rest["pelvis"]
	for n in _chain_n:
		_chain_i.append(_idx[n])
		_chain_o.append(_rest[n] - prev)
		prev = _rest[n]
	for i in 6:
		_tail_i.append(_idx["tail%d" % (i + 1)])
	for l in 4:
		var s: String = LEGS[l]
		var q: PackedStringArray = s.split("_")
		var a: Vector3 = _rest["%s_a_%s" % [q[0], q[1]]]
		var b: Vector3 = _rest["%s_b_%s" % [q[0], q[1]]]
		var c: Vector3 = _rest["%s_c_%s" % [q[0], q[1]]]
		var par: Vector3 = _rest["pelvis"] if l < 2 else _rest["chest"]
		var dir := (c - a).normalized()
		var pole := (b - a) - dir * (b - a).dot(dir)
		_legs.append({"ia": _idx["%s_a_%s" % [q[0], q[1]]], "ib": _idx["%s_b_%s" % [q[0], q[1]]], "ic": _idx["%s_c_%s" % [q[0], q[1]]],
			"off": a - par, "ab": b - a, "bc": c - b, "l1": (b - a).length(), "l2": (c - b).length(), "foot": c, "pole": pole.normalized()})
	_h = _rest["pelvis"].y
	_down = _h - {"chonk": .40, "drake": .33, "serpent": .21}[shape]
	_long = {"chonk": 1.0, "drake": 1.25, "serpent": 1.0}[shape]
	for a: PackedFloat32Array in [_v, _d, _t, _k]:
		a.resize(COUNT)
	_v.resize(COUNT); _d.resize(COUNT); _t.resize(COUNT); _k.resize(COUNT)
	_tail_y.resize(6); _tail_yv.resize(6); _tail_p.resize(6); _tail_pv.resize(6)
	_k.fill(11.0)
	for i in range(F0X, F3Z + 1):
		_k[i] = 26.0
	for i in [LUL, LUR, LD]:
		_k[i] = 34.0
	for i in [EX, EY, JAW]:
		_k[i] = 24.0
	for i in [WR, WM, WTIP]:
		_k[i] = 30.0
	_k[SQ] = 16.0
	_k[BY] = 14.0
	_k[EAR] = 14.0
	_targets(0.0)
	for i in COUNT:
		_v[i] = _t[i]
	if not _quad:
		_quad = QuadMesh.new()
	for g in meta.glows:
		var at := BoneAttachment3D.new()
		at.bone_name = g[0]
		skel.add_child(at)
		var hm := MeshInstance3D.new()
		hm.mesh = _quad
		var m := ShaderMaterial.new()
		m.shader = preload("res://shaders/halo.gdshader")
		m.set_shader_parameter("color", Color(p.glow))
		m.set_shader_parameter("strength", .42)
		hm.material_override = m
		hm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		at.add_child(hm)
		hm.position = Vector3(g[1][0], g[1][1], g[1][2]) - _rest[g[0]]
		hm.scale = Vector3.ONE * float(g[2])
		halos.append(hm)
	_solve()


func set_glow(v: float) -> void:
	mat.set_shader_parameter("glow_power", v)
	for h in halos:
		(h.material_override as ShaderMaterial).set_shader_parameter("strength", .42 * v)


func bone_pos(n: String) -> Vector3:
	return skel.global_transform * skel.get_bone_global_pose(_idx[n]).origin


func mouth_pos() -> Vector3:
	var m: Array = meta.mouth
	return skel.global_transform * (skel.get_bone_global_pose(_idx["head"]) * (Vector3(m[0], m[1], m[2]) - _rest["head"]))


func spot_pos(spot: String) -> Vector3:
	var bone: String = {"head": "head", "chin": "head", "back": "spine1", "belly": "spine2", "tail": "tail2"}[spot]
	var a: Array = meta.spots[spot]
	return skel.global_transform * (skel.get_bone_global_pose(_idx[bone]) * (Vector3(a[0], a[1], a[2]) - _rest[bone]))


func play(what: String, dur := 1.0) -> void:
	action = what
	_act_dur = dur
	_act_t = 0.0
	_act_n = 0.0
	_act_prev = -0.001


func stop_action() -> void:
	action = ""


func snap() -> void:
	_targets(0.016)
	for i in COUNT:
		_v[i] = _t[i]
		_d[i] = 0.0
	_solve()


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_acc += dt
	if not detail and _acc < 0.03:
		return
	dt = _acc
	_acc = 0.0
	_time += dt
	step(dt)


func step(dt: float) -> void:
	if state != _last_state:
		_last_state = state
		_state_t = 0.0
	_state_t += dt
	_targets(dt)
	var sub := 2 if dt > 0.02 else 1
	var h := dt / sub
	for s in sub:
		for i in COUNT:
			var w := _k[i]
			# Slightly underdamped: damping ratio .78 gives a soft settle.
			_d[i] += (w * w * (_t[i] - _v[i]) - 1.56 * w * _d[i]) * h
			_v[i] += _d[i] * h
	_tail(dt)
	_solve()


# --- timing helpers -----------------------------------------------------------------------------------

func _hit(at: float) -> bool:
	return _act_prev < at and _act_n >= at


static func ease_io(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


## 0 before a, rises to 1 at b, holds, falls from c to 0 at d.
static func env(x: float, a: float, b: float, c: float, d: float) -> float:
	return ease_io((x - a) / maxf(b - a, .0001)) * (1.0 - ease_io((x - c) / maxf(d - c, .0001)))


# --- pose targets -------------------------------------------------------------------------------------

func _targets(dt: float) -> void:
	var t := _time + _seed
	_t.fill(0.0)
	_t[WF] = 1.0
	_t[EAR] = lerpf(-.35, .15, mood)
	_t[TWAVE] = lerpf(.12, .34, mood * energy + .2)
	_t[TP] = .05
	_t[LUL] = .10
	_t[LUR] = .10
	_t[LD] = maxf(0.0, mood - .75) * .9
	_t[BROW] = lerpf(-1.35, -1.0, clampf(mood * 1.6, 0, 1))
	match personality:
		"sassy":
			_t[LUL] = .34; _t[LUR] = .34; _t[HP] = -.10; _t[BROW] += .62
		"brave":
			_t[NP] = -.08; _t[BROW] += .42; _t[EAR] += .1
		"shy":
			_t[NP] = .12; _t[HP] = .06; _t[BROW] -= .12; _t[EAR] -= .15
	# Breathing lifts the ribs, the neck counters it.
	var br := sin(t * (1.6 + energy)) 
	_t[SPP] += br * .012
	_t[BY] += br * .010 * _h
	_t[SQ] += br * .012
	_t[NP] += br * .016
	_t[WR] = .10 + br * .015
	match state:
		"sit": _p_sit(t)
		"lie": _p_lie(t)
		"sleep": _p_sleep(t)
		"fly": _p_fly(t, dt)
		"dazed": _p_dazed(t)
		_:
			if speed > .05:
				_p_walk(t, dt)
			else:
				_p_idle(t)
	if action != "":
		_act_prev = _act_n
		_act_t += dt
		_act_n = _act_t / _act_dur
		call("_a_" + action, clampf(_act_n, 0, 1), t)
		if _act_n >= 1.0:
			var a := action
			action = ""
			action_done.emit(a)
	_face(t, dt)


func _feet(l: int, x: float, y: float, z: float) -> void:
	_t[F0X + l * 3] = x
	_t[F0X + l * 3 + 1] = y
	_t[F0X + l * 3 + 2] = z


func _p_idle(t: float) -> void:
	# Weight shifts from side to side, with the tail and spine answering.
	var s := sin(t * .55) * .7 + sin(t * .31 + 1.3) * .5
	_t[BX] = s * .030
	_t[ROLL] = s * .022
	_t[SPY] = sin(t * .4) * .07
	_t[NY] = -sin(t * .4) * .06
	if shape == "serpent":
		_t[SPY] = sin(t * .7) * .16
		_t[NY] = -sin(t * .7) * .12
		_t[NP] += sin(t * .9) * .05
	if personality == "goofy":
		_t[HR] = sin(t * .8) * .14
		_t[TWAVE] += .12


func _p_sit(t: float) -> void:
	var lift := {"chonk": -.42, "drake": -.50, "serpent": -.22}[shape] as float
	_t[PITCH] = lift
	_t[BY] = -_down * .92
	_t[BZ] = -.04
	_t[NP] += -lift * .42
	_t[HP] += -lift * .50
	_t[TP] = -lift * .35
	_t[TCURL] = .16
	var r := .10 * _long
	_feet(0, r, 0, .20 * _long)
	_feet(1, -r, 0, .20 * _long)
	_feet(2, -.02, 0, -.10 * _long)
	_feet(3, .02, 0, -.10 * _long)
	_t[NY] = sin(t * .5) * .08
	_t[TWAVE] *= 1.2


func _p_lie(t: float) -> void:
	_t[BY] = -_down * {"chonk": 1.12, "drake": 1.10, "serpent": 1.0}[shape]
	_t[PITCH] = {"chonk": .13, "drake": .10, "serpent": .06}[shape]
	_t[ROLL] = .06
	_t[NP] += .02
	_t[TCURL] = .20
	_t[TP] = .02
	var o := .14 * _long
	_feet(0, o, 0, .22 * _long)
	_feet(1, -o, 0, .22 * _long)
	_feet(2, o * .5, 0, .26 * _long)
	_feet(3, -o * .5, 0, .26 * _long)
	_t[LUL] += .12
	_t[LUR] += .12
	_t[NY] = sin(t * .35) * .10
	_t[TWAVE] *= .6
	_t[WF] = .93


func _p_sleep(t: float) -> void:
	_p_lie(t)
	var b := sin(t * 1.15)
	_t[SPP] = b * .030
	_t[BY] += (b * .022 + .012) * _h
	_t[SQ] = b * .025
	var nd := {"chonk": .26, "drake": .66, "serpent": .50}[shape] as float
	_t[NP] = nd
	_t[HP] = -nd * .92 + b * .02
	_t[NY] = .34
	_t[HR] = .12
	_t[SPY] = .14
	_t[TCURL] = .30
	_t[LUL] = 1.0; _t[LUR] = 1.0; _t[LD] = .15
	_t[EAR] = -.40
	_t[BROW] = -.1
	_t[TWAVE] = .03
	_t[JAW] = maxf(0.0, b) * .05


func _p_dazed(t: float) -> void:
	_p_lie(t)
	_t[HR] = sin(t * 3.2) * .30
	_t[HP] = cos(t * 3.2) * .16
	_t[NY] = cos(t * 3.2) * .20
	_t[LUL] = .55; _t[LUR] = .35
	_t[JAW] = .18
	_t[EAR] = -.35
	_t[EX] = cos(t * 5.0) * .3
	_t[EY] = sin(t * 5.0) * .25


func _p_walk(t: float, dt: float) -> void:
	var run := clampf((speed - 1.5 * _long) / (1.4 * _long), 0.0, 1.0)
	var stride := lerpf(.62, 1.25, run) * (_long if shape != "serpent" else .8)
	var stance := lerpf(.62, .38, run)
	var prev := _phase
	_phase = fposmod(_phase + dt * speed / stride, 1.0)
	var walk_o := [0.0, .5, .25, .75]
	var run_o := [0.0, .12, .52, .64]
	var lift := lerpf(.13, .24, run) * _h
	for l in 4:
		var o := lerpf(walk_o[l], run_o[l], run)
		var p := fposmod(_phase + o, 1.0)
		var reach := stride * stance
		var y := 0.0
		var z := 0.0
		if p < stance:
			z = lerpf(.5, -.5, p / stance) * reach
		else:
			var q := (p - stance) / (1.0 - stance)
			z = lerpf(-.5, .5, ease_io(q)) * reach
			y = sin(q * PI) * lift
		var pp := fposmod(prev + o, 1.0)
		if pp > p and dt > 0.0:
			cue.emit("step")
		_feet(l, 0.0, y, z)
	var a := _phase * TAU
	var wad := .11 if shape == "chonk" else .05
	_t[BY] += (sin(a * 2.0) * .022 - .02) * _h * (1.0 - run) + sin(a + .6) * .09 * _h * run
	_t[ROLL] += sin(a) * wad * (1.0 - run * .7)
	_t[BX] += -sin(a) * wad * .30 * (1.0 - run)
	_t[SPY] += cos(a) * lerpf(.10, .03, run)
	_t[SPP] += sin(a + 2.2) * .13 * run
	_t[PITCH] += sin(a + 1.8) * .10 * run
	_t[NP] += sin(a * 2.0 + 1.0) * .035 * (1.0 - run) - sin(a + 2.6) * .14 * run - .05 * run
	_t[HP] += -sin(a * 2.0 + .4) * .04 * (1.0 - run) + sin(a + 2.4) * .10 * run
	_t[NY] = -cos(a) * .06 * (1.0 - run)
	_t[EAR] -= run * .45
	_t[TP] += .10 * run
	_t[TWAVE] += .15
	_t[SPY] += clampf(turn_rate * .10, -.35, .35)
	_t[NY] += clampf(turn_rate * .12, -.45, .45)
	_t[TY] -= clampf(turn_rate * .10, -.4, .4)
	_t[WR] += .06 * run + sin(a * 2.0) * .04
	if shape == "serpent":
		_t[SPY] += sin(a) * .20
		_t[NY] -= sin(a) * .16


func _p_fly(t: float, dt: float) -> void:
	var glide := ease_io((fly_speed - .72) / .25) * (0.5 + 0.5 * sin(t * .9))
	var rate: float = lerpf(9.5, 6.4, clampf(fly_speed, 0, 1)) * {"chonk": 1.30, "drake": .92, "serpent": 1.2}[shape]
	var prev := _flap
	_flap = fposmod(_flap + dt * rate, TAU)
	if prev < 1.9 and _flap >= 1.9 and glide < .6:
		cue.emit("flap")
	var a := (1.0 - glide * .85)
	var amp := {"chonk": .72, "drake": .62, "serpent": .75}[shape] as float
	_t[WF] = (.05 + .24 * maxf(0.0, -cos(_flap))) * a
	_t[WR] = (sin(_flap) * amp + .14) * a + .16 * glide
	_t[WM] = sin(_flap - .85) * amp * .55 * a - .04 * glide
	_t[WTIP] = sin(_flap - 1.6) * amp * .62 * a + .07 * glide
	_t[WSW] = lerpf(.0, .16, fly_speed) + cos(_flap) * .10 * a
	var up := {"chonk": .55, "drake": .55, "serpent": .7}[shape] as float
	_t[BY] = up * _h - cos(_flap + .5) * .075 * a + sin(t * 1.3) * .03
	_t[PITCH] = lerpf(-.30, .05, fly_speed) + cos(_flap) * .035 * a
	_t[ROLL] = -bank * .75
	_t[NP] = lerpf(.12, .26, fly_speed) - cos(_flap) * .05 * a
	_t[HP] = lerpf(.12, -.30, fly_speed) + cos(_flap) * .03
	if shape != "chonk":
		_t[NP] += .30 * fly_speed
		_t[HP] -= .22 * fly_speed
	_t[NY] = clampf(turn_rate * .10, -.4, .4)
	_t[SPY] = clampf(turn_rate * .08, -.3, .3)
	_t[TY] = -clampf(turn_rate * .10, -.4, .4)
	_t[TP] = lerpf(-.10, .05, fly_speed) + sin(_flap - 1.0) * .05
	_t[TWAVE] = .20
	_t[EAR] = -.30 * fly_speed
	_t[FBODY] = 1.0
	_t[FPITCH] = lerpf(.5, 1.05, fly_speed)
	var hang := sin(_flap - 1.2) * .025
	var tuck := lerpf(.10, .32, fly_speed) * _h
	_feet(0, .02, tuck * .7 + hang, -.16 * _long * fly_speed)
	_feet(1, -.02, tuck * .7 + hang, -.16 * _long * fly_speed)
	_feet(2, -.03, tuck + hang, -.05 * _long)
	_feet(3, .03, tuck + hang, -.05 * _long)
	if shape == "serpent":
		_t[SPY] += sin(t * 3.4) * .22
		_t[NY] -= sin(t * 3.4 + .4) * .16
		_t[SPP] += sin(t * 2.6) * .05


# --- actions: n runs 0..1 -----------------------------------------------------------------------------

func _a_eat(n: float, _t2: float) -> void:
	# Lunge, snap, then chew with a happy head bob, gulp.
	var go := env(n, 0, .14, .22, .36)
	_t[NP] += go * .16
	_t[BZ] += go * .08
	_t[JAW] = env(n, 0, .10, .14, .19) * .62
	if _hit(.17): cue.emit("bite")
	var chew := env(n, .24, .30, .78, .86)
	_t[JAW] += chew * maxf(0.0, sin(n * 62.0)) * .24
	_t[HP] += chew * sin(n * 62.0 + .8) * .05
	_t[HR] += chew * sin(n * 31.0) * .07
	_t[LD] = maxf(_t[LD], chew * .55)
	_t[LUL] += chew * .22
	_t[LUR] += chew * .22
	if _hit(.42) or _hit(.60): cue.emit("chew")
	var gulp := env(n, .82, .88, .90, .98)
	_t[HP] -= gulp * .30
	_t[NP] -= gulp * .10
	if _hit(.88): cue.emit("gulp")
	_t[TWAVE] += .25


func _a_love_food(n: float, t: float) -> void:
	_a_eat(minf(n * 1.6, 1.0), t)
	var j := env(n, .60, .66, .94, 1.0)
	var hop := absf(sin((n - .6) * 24.0)) * j
	_t[BY] += hop * .30 * _h
	_t[SQ] += (hop - .4) * .10 * j
	_t[LD] = maxf(_t[LD], j * .95)
	_t[EAR] += j * .4
	_t[WF] -= j * .45
	_t[WR] += j * sin(n * 60.0) * .4
	for l in 4:
		_t[F0X + l * 3 + 1] += hop * .22 * _h
	if _hit(.66): cue.emit("giggle")
	if _hit(.73) or _hit(.86): cue.emit("land")


func _a_yuck(n: float, _t2: float) -> void:
	var s := env(n, 0, .12, .7, 1.0)
	_t[NP] -= s * .16
	_t[HY] += s * .55 + sin(n * 40.0) * env(n, .2, .28, .5, .62) * .25
	_t[HP] -= s * .10
	_t[LUL] = lerpf(_t[LUL], .55, s)
	_t[LUR] = lerpf(_t[LUR], .42, s)
	_t[BROW] += s * .30
	_t[EAR] -= s * .5
	_t[JAW] += env(n, .22, .28, .46, .55) * .25
	_t[BZ] -= s * .06
	if _hit(.24): cue.emit("huff")


func _a_giggle(n: float, t: float) -> void:
	var s := env(n, 0, .1, .85, 1)
	_t[LD] = maxf(_t[LD], s)
	_t[LUL] += s * .25
	_t[LUR] += s * .25
	_t[JAW] += s * (.16 + .10 * sin(t * 24.0))
	_t[SQ] += s * sin(t * 24.0) * .025
	_t[HR] += s * sin(t * 9.0) * .16
	_t[ROLL] += s * sin(t * 12.0) * .05
	_t[TWAVE] += s * .4
	if _hit(.05): cue.emit("giggle")


func _a_hop(n: float, _t2: float) -> void:
	# Crouch, spring, hang, squash on landing. Two bounces.
	var m := fposmod(n * 2.0, 1.0)
	var crouch := env(m, 0, .16, .18, .30)
	var fly := sin(clampf((m - .24) / .50, 0, 1) * PI)
	var land := env(m, .72, .78, .82, 1.0)
	_t[BY] += (fly * .55 - crouch * .24 - land * .20) * _h
	_t[SQ] += fly * .07 - crouch * .13 - land * .14
	_t[PITCH] += -fly * .16 + land * .05
	_t[WF] -= fly * .75
	_t[WR] += fly * .55
	_t[EAR] += fly * .5
	_t[LD] = maxf(_t[LD], .75)
	_t[JAW] += fly * .25
	_t[TP] -= fly * .3
	for l in 4:
		_t[F0X + l * 3 + 1] += fly * .46 * _h
	if _hit(.12): cue.emit("chirp")
	if _hit(.37) or _hit(.87): cue.emit("land")


func _a_shake(n: float, t: float) -> void:
	# Wave of shaking that starts at the head and runs to the tail.
	var a := env(n, .02, .18, .55, .72)
	var b := env(n, .14, .30, .68, .86)
	_t[HR] += a * sin(t * 34.0) * .55
	_t[NR] += a * sin(t * 34.0 - .7) * .28
	_t[ROLL] += b * sin(t * 34.0 - 1.4) * .20
	_t[SPY] += b * sin(t * 34.0 - 1.8) * .10
	_t[WF] -= b * .30
	_t[WR] += b * sin(t * 34.0) * .22
	_t[LUL] = 1.0 if a > .1 else _t[LUL]
	_t[LUR] = 1.0 if a > .1 else _t[LUR]
	_t[EAR] += a * sin(t * 34.0) * .8
	_t[TWAVE] += b * .5
	if _hit(.08): cue.emit("shake")


func _a_sneeze(n: float, _t2: float) -> void:
	var wind := env(n, .05, .42, .50, .55)
	var fire := env(n, .52, .56, .62, .85)
	_t[NP] += -wind * .34 + fire * .42
	_t[HP] += -wind * .30 + fire * .30
	_t[JAW] += wind * .20 + fire * .60
	_t[LUL] = maxf(_t[LUL], maxf(wind * .75, fire)); _t[LUR] = _t[LUL]
	_t[SQ] += wind * .05 - fire * .10
	_t[BZ] -= fire * .10
	_t[EAR] += wind * .3 - fire * .7
	if _hit(.53): cue.emit("sneeze")


func _a_roar(n: float, t: float) -> void:
	var wind := env(n, 0, .16, .20, .28)
	var s := env(n, .22, .30, .74, .92)
	_t[PITCH] += -s * .14 + wind * .08
	_t[BY] -= wind * .12 * _h
	_t[NP] += wind * .25 - s * .12
	_t[HP] += wind * .20 - s * .10 + s * sin(t * 40.0) * .02
	_t[JAW] = s * .85
	_t[WF] -= s * .85
	_t[WR] += s * .62
	_t[WTIP] += s * .15
	_t[BROW] += s * .35
	_t[LUL] += s * .15
	_t[LUR] += s * .15
	_t[EAR] -= s * .5
	_t[TP] -= s * .25
	if _hit(.22): cue.emit("roar")


func _a_yawn(n: float, _t2: float) -> void:
	var s := env(n, .05, .40, .62, .90)
	_t[NP] -= s * .22
	_t[HP] -= s * .32
	_t[JAW] = s * .92
	_t[LUL] = maxf(_t[LUL], s * .95); _t[LUR] = _t[LUL]
	_t[LD] = maxf(_t[LD], s * .5)
	_t[EAR] -= s * .5
	_t[SPP] -= s * .08
	_t[HR] += s * .10
	_t[WF] -= s * .18
	if _hit(.10): cue.emit("yawn")


func _a_stretch(n: float, _t2: float) -> void:
	# Play bow: chest down, paws forward, tail high, wings open.
	var s := env(n, .04, .30, .62, .92)
	_t[PITCH] += s * .34
	_t[BY] += s * .10 * _h
	_t[NP] -= s * .42
	_t[HP] -= s * .20
	_feet(2, .03, 0, s * .34 * _long)
	_feet(3, -.03, 0, s * .34 * _long)
	_t[TP] -= s * .55
	_t[WF] -= s * .55
	_t[WR] += s * .45
	_t[LUL] = maxf(_t[LUL], s * .85); _t[LUR] = _t[LUL]
	_t[JAW] += env(n, .3, .4, .5, .62) * .4
	if _hit(.30): cue.emit("coo")


func _a_roll(n: float, t: float) -> void:
	# Flop onto the side, wriggle on the back with paws in the air, roll back up.
	var down := ease_io(n / .18)
	var over := ease_io((n - .10) / .20) - ease_io((n - .78) / .16)
	var up := 1.0 - ease_io((n - .86) / .14)
	var on := down * up
	var wig := env(n, .28, .36, .70, .78)
	_t[ROLL] = over * PI * .92 + wig * sin(t * 7.0) * .22
	_t[BY] = -on * _down * (1.0 - over) + over * (-_h + float({"chonk": .47, "drake": .42, "serpent": .27}[shape]))
	_t[FBODY] = over
	_t[NP] = over * float({"chonk": .52, "drake": .86, "serpent": .80}[shape])
	_t[HP] = -over * .42 + wig * sin(t * 7.0 + 1.0) * .10
	_t[HR] = wig * sin(t * 7.0) * .28
	_t[SPY] = wig * sin(t * 7.0) * .26
	_t[LD] = maxf(_t[LD], wig)
	_t[JAW] += wig * .28
	_t[WF] = lerpf(1.0, .42, over)
	_t[WR] = lerpf(.1, -.15, over)
	_t[TWAVE] += wig * .4
	for l in 4:
		var q := sin(t * 9.0 + l * 1.7)
		_t[F0X + l * 3 + 1] = over * (.16 + q * .09) * _h
		_t[F0X + l * 3 + 2] = over * (q * .08 + (.05 if l < 2 else -.04))
	if _hit(.12) or _hit(.80): cue.emit("roll")
	if _hit(.36): cue.emit("giggle")


func _a_look_away(n: float, t: float) -> void:
	# Sassy: chin up, turn away, side-eye the ball, sigh.
	var s := env(n, .02, .16, .80, .95)
	_t[NY] += s * .62
	_t[HY] += s * .55
	_t[HP] -= s * .22
	_t[HR] -= s * .12
	_t[LUL] = lerpf(_t[LUL], .62, s)
	_t[LUR] = lerpf(_t[LUR], .62, s)
	var peek := env(n, .42, .46, .62, .66)
	_t[EX] -= peek * .75
	_t[LUL] -= peek * .28
	_t[LUR] -= peek * .28
	_t[EAR] -= s * .3 - peek * .5
	_t[TWAVE] *= 1.0 - s * .7
	_t[TY] += s * sin(t * 5.0) * .15
	if _hit(.12): cue.emit("huff")
	if _hit(.78): cue.emit("grumble")


func _a_shy(n: float, _t2: float) -> void:
	var s := env(n, .02, .18, .72, .95)
	_t[BY] -= s * .22 * _h
	_t[NP] += s * .34
	_t[HP] += s * .10
	_t[HR] += s * .20
	_t[WF] -= s * .22
	_t[WR] += s * .10
	_t[EAR] -= s * .55
	_t[BROW] -= s * .25
	_t[EY] += s * .35
	_t[TCURL] += s * .15
	if _hit(.2): cue.emit("whine")


func _a_pounce(n: float, t: float) -> void:
	# Bum wiggle, then launch.
	var c := env(n, 0, .14, .54, .60)
	var f := sin(clampf((n - .56) / .30, 0, 1) * PI)
	_t[BY] += (-c * .34 + f * .55) * _h
	_t[PITCH] += c * .16 - f * .22
	_t[NP] -= c * .12
	_t[BX] += c * sin(t * 17.0) * .05
	_t[ROLL] += c * sin(t * 17.0) * .06
	_t[TY] += c * sin(t * 17.0 - 1.0) * .30
	_t[LUL] = lerpf(_t[LUL], .0, c); _t[LUR] = _t[LUL]
	_t[EAR] += c * .4
	_t[WF] -= f * .7
	_t[WR] += f * .5
	_feet(2, 0, f * .4 * _h, f * .22 * _long)
	_feet(3, 0, f * .4 * _h, f * .22 * _long)
	_feet(0, 0, f * .3 * _h, -f * .16 * _long)
	_feet(1, 0, f * .3 * _h, -f * .16 * _long)
	_t[JAW] += f * .5
	if _hit(.58): cue.emit("chirp")
	if _hit(.88): cue.emit("land")


func _a_trip(n: float, t: float) -> void:
	# Goofy face-plant, a beat of confusion, then a proud look.
	var f := env(n, .02, .12, .48, .64)
	_t[PITCH] += f * .42
	_t[BY] -= f * _down * .55
	_t[NP] += f * .10
	_t[HP] -= f * .22
	_feet(2, .10 * f, 0, -.20 * f * _long)
	_feet(3, -.10 * f, 0, -.20 * f * _long)
	_t[TP] -= f * .7
	_t[EAR] -= f * .5
	_t[LUL] = lerpf(_t[LUL], .9, env(n, .06, .1, .26, .32)); _t[LUR] = _t[LUL]
	_t[HR] += env(n, .28, .36, .48, .56) * .35
	var p := env(n, .70, .78, .92, 1.0)
	_t[NP] -= p * .15
	_t[LD] = maxf(_t[LD], p)
	_t[EAR] += p * .4
	_t[TY] += p * sin(t * 14.0) * .25
	if _hit(.10): cue.emit("land")
	if _hit(.13): cue.emit("yelp")
	if _hit(.74): cue.emit("giggle")


func _a_tail_chase(n: float, _t2: float) -> void:
	var s := env(n, .05, .16, .84, .95)
	_t[SPY] += s * .34
	_t[NY] += s * .55
	_t[HY] += s * .35
	_t[TY] -= s * .42
	_t[JAW] += s * .22
	_t[LD] = maxf(_t[LD], s * .6)
	if _hit(.2): cue.emit("chirp")
	if _hit(.86): cue.emit("land")


func _a_sniff(n: float, _t2: float) -> void:
	var s := env(n, .02, .16, .80, .96)
	_t[NP] += s * .32
	_t[HP] += s * .05
	_t[HP] += s * sin(n * 44.0) * .035
	_t[EY] += s * .2
	_t[EAR] += s * .25
	if _hit(.2): cue.emit("sniff")


func _a_wave(n: float, _t2: float) -> void:
	var s := env(n, .05, .2, .8, .95)
	_t[ROLL] += s * .06
	_t[BX] -= s * .04
	_feet(3, -.06 * s, s * .42 * _h, s * (.20 + sin(n * 40.0) * .10) * _long)
	_t[HR] -= s * .16
	_t[LD] = maxf(_t[LD], s * .8)
	if _hit(.2): cue.emit("chirp")


func _a_breath(n: float, t: float) -> void:
	var s := env(n, .0, .08, .86, 1.0)
	_t[JAW] = s * .72
	_t[NP] += s * .05
	_t[HP] -= s * .08
	_t[NP] += s * sin(t * 46.0) * .012
	_t[BROW] += s * .3
	_t[EAR] -= s * .3


func _a_dive(n: float, _t2: float) -> void:
	var s := env(n, .0, .12, .70, 1.0)
	_t[WF] = maxf(_t[WF], s * .72)
	_t[WR] = lerpf(_t[WR], .30, s)
	_t[PITCH] += s * .30
	_t[ROLL] += ease_io(n / .75) * TAU * (1.0 if n < .999 else 0.0) if shape != "drake" else 0.0
	_t[BY] -= s * .30 * _h
	_t[EAR] -= s * .4
	_t[JAW] += s * .2


func _a_grab(n: float, _t2: float) -> void:
	var s := env(n, .0, .35, .50, 1.0)
	_t[BY] -= s * .55 * _h
	_t[PITCH] -= s * .30
	_t[NP] += s * .25
	for l in 4:
		_t[F0X + l * 3 + 1] -= s * .25 * _h
	_feet(2, 0, _t[F2Y], .20 * s * _long)
	_feet(3, 0, _t[F3Y], .20 * s * _long)
	_t[WR] += s * .5
	if _hit(.40): cue.emit("grab")


func _a_hurt(n: float, t: float) -> void:
	var s := env(n, .0, .05, .30, 1.0)
	_t[PITCH] -= s * .35
	_t[ROLL] += s * sin(t * 28.0) * .30
	_t[LUL] = 1.0 if s > .3 else _t[LUL]
	_t[LUR] = 1.0 if s > .3 else _t[LUR]
	_t[JAW] += s * .5
	_t[EAR] -= s * .6
	if _hit(.01): cue.emit("yelp")


func _a_nuzzle(n: float, _t2: float) -> void:
	var s := env(n, .04, .22, .78, .96)
	_t[BZ] += s * .12
	_t[NP] += s * .12
	_t[HP] -= s * .15
	_t[HR] += s * sin(n * 19.0) * .30
	_t[LUL] = maxf(_t[LUL], s); _t[LUR] = _t[LUL]
	_t[LD] = maxf(_t[LD], s * .6)
	_t[EAR] += s * .1
	if _hit(.16): cue.emit("coo")


func _a_sad(n: float, _t2: float) -> void:
	var s := env(n, .04, .22, .78, .96)
	_t[NP] += s * .36
	_t[HP] += s * .12
	_t[EAR] -= s * .7
	_t[BROW] -= s * .5
	_t[TWAVE] *= 1.0 - s * .8
	_t[TP] += s * .2
	if _hit(.2): cue.emit("whine")


# --- face, gaze, pets ---------------------------------------------------------------------------------

func _face(_time2: float, dt: float) -> void:
	_blink_t -= dt
	if _blink_t <= 0.0:
		_blink = 0.0
		_blink_t = randf_range(1.6, 4.8) if randf() > .2 else .28
	_blink += dt * 7.0
	var b := 1.0 - absf(clampf(_blink, 0, 1) * 2.0 - 1.0)
	_t[LUL] = maxf(_t[LUL], b)
	_t[LUR] = maxf(_t[LUR], b)
	_dart_t -= dt
	if _dart_t <= 0.0:
		_dart_t = randf_range(.4, 2.2)
		_dart = Vector2(randf_range(-.3, .3), randf_range(-.14, .14)) * (.4 + energy)
		if randf() < .3:
			_ear_tw = 1.0
	_ear_tw = maxf(0.0, _ear_tw - dt * 4.0)
	_t[EAR] += sin(_ear_tw * 9.0) * _ear_tw * .22
	if look_w > .01 and state != "sleep":
		var l := to_local(look) - Vector3(0, _rest["head"].y + _v[BY], _rest["head"].z)
		var yaw := clampf(atan2(l.x, l.z), -1.5, 1.5) * look_w
		var pit := clampf(atan2(-l.y, Vector2(l.x, l.z).length()), -.8, .9) * look_w
		_t[NY] += yaw * .42
		_t[HY] += yaw * .42
		_t[HR] += -yaw * .10
		_t[NP] += pit * .35
		_t[HP] += pit * .50
		_t[EX] += clampf(yaw * .5, -.5, .5)
		_t[EY] += clampf(-pit * .5, -.4, .4)
	else:
		_t[EX] += _dart.x
		_t[EY] += _dart.y
	if petting > .01:
		var p := petting
		_t[LUL] = lerpf(_t[LUL], .88, p * .9)
		_t[LUR] = lerpf(_t[LUR], .88, p * .9)
		_t[LD] = maxf(_t[LD], p * .75)
		_t[BX] += lean.x * .10 * p
		_t[ROLL] -= lean.x * .10 * p
		_t[HR] += -lean.x * .28 * p
		_t[NY] += lean.x * .22 * p
		_t[HP] -= .10 * p
		_t[SQ] -= .03 * p
		_t[TWAVE] += .30 * p


func _tail(dt: float) -> void:
	var t := _time + _seed
	var f := 2.4 + energy * 2.2 + mood * 1.4
	for i in 6:
		var goal_y := _v[TY] * .30 + sin(t * f - i * .75) * _v[TWAVE] * (.35 + i * .13) + _v[TCURL] - turn_rate * .015 * i
		var goal_p := _v[TP] * (.35 + .1 * i) + sin(t * f * .5 - i * .6) * .03 - _d[BY] * .025 * (1 + i * .3)
		var w := 15.0 - i * 1.4
		_tail_yv[i] += (w * w * (goal_y - _tail_y[i]) - 1.1 * w * _tail_yv[i]) * dt
		_tail_pv[i] += (w * w * (goal_p - _tail_p[i]) - 1.1 * w * _tail_pv[i]) * dt
		_tail_y[i] = clampf(_tail_y[i] + _tail_yv[i] * dt, -1.1, 1.1)
		_tail_p[i] = clampf(_tail_p[i] + _tail_pv[i] * dt, -.8, .8)


# --- solve bones --------------------------------------------------------------------------------------

static func _e(p: float, y: float, r: float) -> Basis:
	return Basis.from_euler(Vector3(p, y, r))


func _solve() -> void:
	var v := _v
	var sq := clampf(v[SQ], -.25, .25)
	skel.scale = Vector3(1.0 - sq * .5, 1.0 + sq, 1.0 - sq * .5)
	# Body pivots around its middle, not the hips, so pitch and roll look balanced.
	var mid: Vector3 = (_rest["pelvis"] + _rest["chest"]) * .5
	var piv := .0 if state == "sit" else .75
	var body := _e(v[PITCH], v[YAW], v[ROLL])
	var to_mid: Vector3 = (mid - _rest["pelvis"]) * piv
	var pelvis := Transform3D(body, _rest["pelvis"] + to_mid - body * to_mid + Vector3(v[BX], v[BY], v[BZ]))
	skel.set_bone_pose_position(_root_i, pelvis.origin)
	skel.set_bone_pose_rotation(_root_i, body.get_rotation_quaternion())
	var g := pelvis
	var chest := pelvis
	for i in 7:
		var b: Basis
		if i < 3:
			b = _e(v[SPP], v[SPY], 0)
		elif i < 6:
			b = _e(v[NP] * .5, v[NY] * .40, v[NR] * .34)
		else:
			b = _e(v[HP], v[HY], v[HR])
		skel.set_bone_pose_rotation(_chain_i[i], b.get_rotation_quaternion())
		if i < 3:
			g = g * Transform3D(b, _chain_o[i])
			if i == 2:
				chest = g
	for i in 6:
		skel.set_bone_pose_rotation(_tail_i[i], Quaternion.from_euler(Vector3(_tail_p[i], _tail_y[i], 0)))
	var fb := clampf(v[FBODY], 0, 1)
	for l in 4:
		var L: Dictionary = _legs[l]
		var par := pelvis if l < 2 else chest
		var hip: Vector3 = par * (L.off as Vector3)
		var o := Vector3(v[F0X + l * 3], v[F0X + l * 3 + 1], v[F0X + l * 3 + 2])
		var foot: Vector3 = L.foot + o
		if fb > .001:
			var rp: Vector3 = _rest["pelvis"] if l < 2 else _rest["chest"]
			foot = foot.lerp(par * (foot - rp), fb)
		var d := foot - hip
		var l1: float = L.l1
		var l2: float = L.l2
		var len := clampf(d.length(), absf(l1 - l2) + .02, (l1 + l2) * .995)
		var n := d.normalized()
		var pole: Vector3 = par.basis * (L.pole as Vector3)
		pole = (pole - n * pole.dot(n)).normalized()
		var a := (l1 * l1 - l2 * l2 + len * len) / (2.0 * len)
		var k := hip + n * a + pole * sqrt(maxf(0.0, l1 * l1 - a * a))
		var end := hip + n * len
		var qa := _arc(par.basis * (L.ab as Vector3), k - hip) * par.basis
		var qb := _arc(par.basis * (L.bc as Vector3), end - k) * par.basis
		var qc := Basis(Vector3.RIGHT, v[FPITCH] * (1.0 if l < 2 else .8))
		if fb > .001:
			qc = Basis(Quaternion().slerp(par.basis.get_rotation_quaternion(), fb)) * qc
		skel.set_bone_pose_rotation(L.ia, (par.basis.transposed() * qa).get_rotation_quaternion())
		skel.set_bone_pose_rotation(L.ib, (qa.transposed() * qb).get_rotation_quaternion())
		skel.set_bone_pose_rotation(L.ic, (qb.transposed() * qc).get_rotation_quaternion())
	skel.set_bone_pose_rotation(_idx["jaw"], Quaternion(Vector3.RIGHT, clampf(v[JAW], 0, 1.05) * .72))
	var yaw: float = meta.yaw
	for s in 2:
		var sx := 1.0 if s == 0 else -1.0
		var sd := "l" if s == 0 else "r"
		var f := Vector3(sx * sin(yaw), .06, cos(yaw)).normalized()
		var r := Vector3.UP.cross(f).normalized()
		var up := clampf(v[LUL + s], -.1, 1.0)
		var brow := Basis(f, sx * v[BROW] * .55)
		skel.set_bone_pose_rotation(_idx["lidu_" + sd], (brow * Basis(r, up * 1.02 + ease_io((up - .6) / .4) * .55)).get_rotation_quaternion())
		skel.set_bone_pose_rotation(_idx["lidd_" + sd], Quaternion(r, -clampf(v[LD], 0, 1) * .62))
		skel.set_bone_pose_rotation(_idx["eye_" + sd], (Basis(Vector3.UP, clampf(v[EX], -.6, .6) * .6) * Basis(r, -clampf(v[EY], -.5, .5) * .6)).get_rotation_quaternion())
		skel.set_bone_pose_rotation(_idx["ear_" + sd], Quaternion.from_euler(Vector3(-v[EAR] * .35, -sx * v[EAR] * .45, sx * v[EAR] * .60)))
		var fo := clampf(v[WF], 0, 1.06)
		var ex := 1.0 - fo
		var bk := sx * v[BROW] * 0.0
		var arm := Basis(Vector3.BACK, sx * (v[WR] + fo * .42) + bk) * Basis(Vector3.RIGHT, fo * .16) * Basis(Vector3.UP, sx * (fo * .84 + v[WSW]))
		skel.set_bone_pose_rotation(_idx["wing_a_" + sd], arm.get_rotation_quaternion())
		skel.set_bone_pose_rotation(_idx["wing_b_" + sd], (Basis(Vector3.BACK, sx * v[WM] * ex) * Basis(Vector3.UP, -sx * fo * 1.97)).get_rotation_quaternion())
		var fy := [2.34, 1.90, 1.47]
		for q in 3:
			skel.set_bone_pose_rotation(_idx["wing_%d_%s" % [q + 1, sd]],
				(Basis(Vector3.BACK, sx * v[WTIP] * ex * (1.0 - q * .12)) * Basis(Vector3.UP, sx * fo * fy[q])).get_rotation_quaternion())


static func _arc(a: Vector3, b: Vector3) -> Basis:
	a = a.normalized()
	b = b.normalized()
	if a.dot(b) < -.9995:
		return Basis(Vector3.RIGHT, PI)
	return Basis(Quaternion(a, b))
