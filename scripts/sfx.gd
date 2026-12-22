extends Node
## Sound effects, ambience and music. Takes named <name>_1.wav, <name>_2.wav... are picked at random.

const PITCHY := ["chirp", "coo", "grumble", "huff", "whine", "giggle", "yawn", "snore", "sneeze", "roar_small", "roar_big", "baby_squeak", "yelp"]
var _cache := {}
var _last := {}
var _pool: Array[AudioStreamPlayer] = []
var _loops := {}
var _i := 0
var _recent := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 14:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)


func takes(n: String) -> Array:
	if not _cache.has(n):
		var a := []
		var base := "res://assets/sfx/%s" % n
		if ResourceLoader.exists(base + ".wav"):
			a.append(load(base + ".wav"))
		var i := 1
		while ResourceLoader.exists("%s_%d.wav" % [base, i]):
			a.append(load("%s_%d.wav" % [base, i]))
			i += 1
		_cache[n] = a
	return _cache[n]


func play(n: String, vol := 0.0, pitch := 1.0) -> void:
	if not G.settings.sfx:
		return
	var now := Time.get_ticks_msec()
	if now - int(_recent.get(n, -1000)) < 45:
		return
	_recent[n] = now
	var a := takes(n)
	if a.is_empty():
		push_warning("missing sound " + n)
		return
	var k := randi() % a.size()
	if a.size() > 1 and k == int(_last.get(n, -1)):
		k = (k + 1) % a.size()
	_last[n] = k
	var p := _pool[_i]
	for j in _pool.size():
		if not _pool[(_i + j) % _pool.size()].playing:
			p = _pool[(_i + j) % _pool.size()]
			break
	_i = (_i + 1) % _pool.size()
	p.stream = a[k]
	p.volume_db = vol
	p.pitch_scale = clampf(pitch * randf_range(.96, 1.04), .4, 2.2)
	p.play()


## Starts, stops or fades a named loop. on=false fades out.
func loop(n: String, on: bool, vol := 0.0, fade := .6) -> void:
	var is_music := n.begins_with("music")
	if on and not (G.settings.music if is_music else G.settings.sfx):
		on = false
	if on:
		if not _loops.has(n):
			var a := takes(n)
			if a.is_empty():
				return
			var s: AudioStreamWAV = a[0].duplicate()
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = int(s.get_length() * s.mix_rate)
			var p := AudioStreamPlayer.new()
			p.stream = s
			p.volume_db = -50
			add_child(p)
			p.play()
			_loops[n] = p
		var q: AudioStreamPlayer = _loops[n]
		_tween(q, vol, fade)
	elif _loops.has(n):
		var q: AudioStreamPlayer = _loops[n]
		_loops.erase(n)
		_tween(q, -50.0, fade).tween_callback(q.queue_free)


func _tween(q: AudioStreamPlayer, vol: float, fade: float) -> Tween:
	if q.has_meta("tw"):
		var old: Tween = q.get_meta("tw")
		if old and old.is_valid():
			old.kill()
	var tw := create_tween()
	tw.tween_property(q, "volume_db", vol, fade)
	q.set_meta("tw", tw)
	return tw


func scene(which: String) -> void:
	for n in ["amb_farm", "amb_sky", "music_home", "music_trip"]:
		loop(n, false)
	if which == "home":
		loop("amb_farm", true, -7, 1.5)
		loop("music_home", true, -13, 2.0)
	elif which == "trip":
		loop("amb_sky", true, -9, 1.5)
		loop("music_trip", true, -12, 1.5)


const CUES := {"step": ["step", -20], "flap": ["flap", -13], "land": ["land", -6], "roar": ["roar_big", -2], "bite": ["bite_soft", -3], "chew": ["bite_crunch", -9],
	"gulp": ["gulp", -5], "sniff": ["sniff", -5], "shake": ["shake", -4], "roll": ["roll", -6], "grab": ["grab", -4]}


## Plays a DragonRig cue with that dragon's voice pitch.
func cue(what: String, voice: float, vol := 0.0) -> void:
	var c: Array = CUES.get(what, [what, -5])
	var p := voice if c[0] in PITCHY else 1.0
	play(c[0], float(c[1]) + vol, p)


func buzz(ms := 12) -> void:
	if G.settings.haptics:
		Input.vibrate_handheld(ms)
