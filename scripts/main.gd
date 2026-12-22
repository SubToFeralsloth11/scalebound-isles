extends Node
## Boot, loading screens, and switching between the farm, trips and invasions.

const TIPS := ["Sassy dragons ignore the ball on purpose. Wait for it.", "Rub slowly to find each dragon's best scratch spot.",
	"Moon dragons are hard to see. Great for sneaking.", "Happy parents have luckier babies.", "Every camp has one open gate. It's usually guarded.",
	"Warm an egg by tapping it.", "Boulders crack faster for Stone dragons.", "A full belly helps babies grow.",
	"Fish hide from splashes. Cast beside a shadow, not on top of it.", "Honey on the hook tempts rarer fish.", "Leaf and Ember breath calm angry bees.",
	"Happy dragons dig up snacks around the farm.", "Lightning in a sky pond stuns every fish at once.", "Dragons never leave you, even if you forget to feed them."]

var view: Node
var _load: CanvasLayer
var _prog: ProgressBar
var _tip: Label


func _ready() -> void:
	get_tree().root.size_changed.connect(_fit)
	_fit()
	_loading()
	await get_tree().process_frame
	await get_tree().process_frame
	# Warm up models and shaders behind the loading screen so nothing stutters later.
	Props.mesh("crate")
	var warm := Node3D.new()
	add_child(warm)
	var c := Camera3D.new()
	warm.add_child(c)
	warm.add_child(Studio.sun(true))
	var n := Data.breeds.size()
	for i in n:
		var b: String = Data.breeds[i].id
		var r := DragonRig.create(b)
		warm.add_child(r)
		r.position = Vector3((i - n / 2.0) * .8, -1, -14)
		UI.face(b)
		_prog.value = (i + 1.0) / (n + 2.0)
		await get_tree().process_frame
	FX.sparkle(warm, Vector3(0, 0, -8))
	FX.hearts(warm, Vector3(0, 0, -8))
	FX.dust(warm, Vector3(0, 0, -8))
	await get_tree().process_frame
	await get_tree().process_frame
	warm.queue_free()
	_prog.value = 1.0
	await go_home()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.gameReady = true", true)


## Phones draw at 3x density; cap the 3D resolution so frames stay smooth.
func _fit() -> void:
	var s := Vector2(get_tree().root.size)
	var px := s.x * s.y
	get_viewport().scaling_3d_scale = clampf(sqrt(1300000.0 / maxf(px, 1.0)), .45, 1.0) * float(G.settings.scale)


func _loading() -> void:
	_load = CanvasLayer.new()
	_load.layer = 50
	add_child(_load)
	var bg := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color("#4a55d8"))
	g.set_color(1, Color("#8b4fc4"))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(0, 1)
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load.add_child(cc)
	var v := UI.col(18)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	cc.add_child(v)
	var egg := TextureRect.new()
	egg.texture = load("res://icon.svg")
	egg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	egg.custom_minimum_size = Vector2(220, 220)
	egg.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	egg.pivot_offset = Vector2(110, 200)
	v.add_child(egg)
	var tw := egg.create_tween().set_loops()
	for a in [.12, -.12, .08, -.08, 0.0]:
		tw.tween_property(egg, "rotation", a, .11).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(.55)
	for q in [["Scalebound", 92, Color("#ffd86b")], ["Isles", 92, Color.WHITE]]:
		var l := UI.text(q[0], q[1], q[2], true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_constant_override("line_spacing", -20)
		v.add_child(l)
	_prog = UI.bar(Color("#ffc83d"), 34, 460)
	_prog.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_prog)
	_tip = UI.para(TIPS.pick_random(), 27, Color.WHITE, 560)
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_tip)


func _show_load(on: bool) -> void:
	if on:
		_load.visible = true
		_tip.text = TIPS.pick_random()
		_prog.value = .2
		for c in _load.get_children():
			(c as Control).modulate.a = 1.0
	else:
		_prog.value = 1.0
		var tw := create_tween().set_parallel()
		for c in _load.get_children():
			tw.tween_property(c, "modulate:a", 0.0, .4)
		tw.chain().tween_callback(func(): _load.visible = false)


func _swap(n: Node) -> void:
	if view:
		view.queue_free()
		await get_tree().process_frame
	view = n
	add_child(n)


func go_home(res := {}) -> void:
	var h := Home.new()
	h.fly_away.connect(func(): _trip("trip"))
	h.invaded.connect(_invaded)
	await _swap(h)
	await get_tree().process_frame
	await get_tree().process_frame
	_show_load(false)
	if not res.is_empty():
		_results(h, res)
	elif G.fresh():
		await get_tree().create_timer(.3).timeout
		h.hud.starter()


func _trip(mode: String) -> void:
	_show_load(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var t := Trip.new()
	t.mode = mode
	t.finished.connect(_done)
	await _swap(t)
	await get_tree().process_frame
	await get_tree().process_frame
	_show_load(false)


func _invaded() -> void:
	var h: Home = view
	Sfx.play("horn", -1)
	Sfx.buzz(80)
	h.mode = "scene"
	h.hud._cards += 1
	var c := UI.card(h.hud.root, UI.RED)
	c.body.add_child(UI.icon("horn", 140))
	var t := UI.text("Raiders incoming!", 44)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.body.add_child(t)
	var p := UI.para("They're after your crates. Fly up and chase them off before they carry sacks away.", 27)
	p.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.body.add_child(p)
	var b := Btn.make("Defend!", "shield", UI.RED, Vector2(360, 108), 42)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	c.body.add_child(b)
	await b.pressed
	_trip("defend")


func _done(res: Dictionary) -> void:
	_show_load(true)
	await get_tree().process_frame
	await get_tree().process_frame
	if res.mode == "trip":
		G.trips += 1
		G.count("trips")
		if res.camps > 0:
			G.raids_won += res.camps
			G.count("raids", res.camps)
		for d in G.squad_dragons():
			d.full = maxf(0.0, d.full - 12)
			d.dirt = minf(1.0, d.dirt + randf_range(.15, .35))
			G.delight(d, 6 if res.ok else 1)
		for e in res.eggs:
			G.egg_bag.append(e)
	else:
		G.defended += 1
		G.count("defended")
	await go_home(res)
	G.save_game()


func _results(h: Home, res: Dictionary) -> void:
	h.hud._cards += 1
	var ok: bool = res.ok
	var c := UI.card(h.hud.root, UI.GREEN if ok else UI.ORANGE)
	var title := "Home safe!" if ok else "Limped home"
	if res.mode == "defend":
		title = "Farm defended!"
	var t := UI.text(title, 52)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.body.add_child(t)
	if res.mode == "defend":
		var s := "You stopped %d of them." % res.saved
		if res.lost.scales + res.lost.wood > 0:
			s += " They got away with %d scales and %d wood." % [res.lost.scales, res.lost.wood]
		var p := UI.para(s, 27)
		p.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		c.body.add_child(p)
	elif not ok:
		var p := UI.para("You dropped half the loot on the way. Next time, leave a little earlier.", 26)
		p.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		c.body.add_child(p)
	var g := GridContainer.new()
	g.columns = 3
	g.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 12)
	c.body.add_child(g)
	var i := 0
	var rows: Array = []
	for k in ["scales", "wood", "crystal"] + Data.FOOD_ORDER:
		if int(res.loot.get(k, 0)) > 0:
			rows.append(["scale" if k == "scales" else k, res.loot[k]])
	if res.eggs.size():
		rows.append(["egg", res.eggs.size()])
	for q in rows:
		var p := UI.panel(UI.SAND, 26, 10)
		p.custom_minimum_size = Vector2(172, 130)
		var v := UI.col(-4)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var ic := UI.icon(q[0], 74)
		v.add_child(ic)
		var l := UI.text("+%d" % q[1], 34)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		p.add_child(v)
		g.add_child(p)
		UI.pop(p, .3, .35 + i * .13)
		get_tree().create_timer(.35 + i * .13).timeout.connect(func(): Sfx.play("scales", -7, 1.0 + i * .06))
		i += 1
	if rows.is_empty():
		c.body.add_child(UI.para("An empty bag this time. The islands are still out there.", 26))
	var b := Btn.make("Collect", "check", UI.GREEN, Vector2(340, 104), 40)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	c.body.add_child(b)
	await b.pressed
	var from := b.get_global_rect().get_center()
	for k in res.loot:
		if k in ["scales", "wood", "crystal"]:
			h.hud.gain(k, int(res.loot[k]), from + Vector2(randf_range(-90, 90), randf_range(-160, 0)))
		else:
			h.hud.gain_food(k, int(res.loot[k]), from + Vector2(randf_range(-90, 90), -80))
	Sfx.play("loot", -3)
	c.close.call()
	h.hud._cards -= 1
	if res.eggs.size():
		h.hud.toast("New egg! Put it in a nest from Breed", "egg")
	G.save_game()
