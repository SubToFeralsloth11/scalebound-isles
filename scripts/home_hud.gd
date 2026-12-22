class_name HomeHud
extends Hud
## All farm interface: nav bar, goal card, care tray and every sheet.

signal tapped

var home: Home
var nav: Control
var goal_btn: Button
var goal_text: Label
var goal_bar: ProgressBar
var goal_num: Label
var care_top: Control
var care_tray: Control
var _nav_btns := {}
var _bars := {}
var _food_lbl := {}
var _food_btn := {}
var _sheet: Dictionary = {}
var _hint: Label
var _egg_panel: Control
var _egg_i := -1
var _say: Control
var _cards := 0


func _ready() -> void:
	super()
	add_pill("scales", "scale", 176)
	add_pill("wood", "wood", 138)
	add_pill("crystal", "crystal", 138)
	top.add_child(UI.spacer())
	var gear := Btn.make("", "gear", UI.PURPLE, Vector2(76, 72))
	gear.pressed.connect(open_settings)
	top.add_child(gear)
	_goal_card()
	_nav()
	_hint = UI.text("", 52, Color.WHITE, true)
	_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint.offset_top = 250
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_hint)
	G.changed.connect(refresh)
	refresh()


func _exit_tree() -> void:
	tapped.emit()


func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.pressed:
		tapped.emit()


# --- frame --------------------------------------------------------------------------------------------

func _goal_card() -> void:
	goal_btn = Button.new()
	goal_btn.focus_mode = Control.FOCUS_NONE
	for s in ["normal", "hover", "pressed"]:
		goal_btn.add_theme_stylebox_override(s, UI.box(Color(UI.NIGHT, .80), 26, 0, 3, Color(1, 1, 1, .16)))
	goal_btn.position = Vector2(14, 96)
	goal_btn.size = Vector2(474, 86)
	root.add_child(goal_btn)
	goal_btn.pressed.connect(_claim_goal)


func _nav() -> void:
	nav = Control.new()
	nav.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	nav.offset_left = -346
	nav.offset_right = 346
	nav.offset_top = -138
	nav.offset_bottom = -14
	nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(nav)
	var bg := Panel.new()
	bg.add_theme_stylebox_override("panel", UI.box(Color(UI.NIGHT, .90), 38, 0, 4, Color(1, 1, 1, .14)))
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.offset_top = 14
	nav.add_child(bg)
	var defs := [["dragons", "Dragons", "paw", UI.ORANGE, open_dragons], ["breed", "Breed", "egg", UI.PINK, open_breed], ["fly", "FLY", "fly", UI.BLUE, open_fly],
		["book", "Book", "book", UI.PURPLE, open_book], ["build", "Build", "hammer", UI.GREEN, open_build]]
	var x := 14.0
	for q in defs:
		var big: bool = q[0] == "fly"
		var w := 156.0 if big else 121.0
		var b := Btn.make(q[1], q[2], q[3], Vector2(w, 134.0 if big else 96.0), 32 if big else 22, true)
		b.position = Vector2(x, -22 if big else 24)
		b.size = b.custom_minimum_size
		x += w + 6
		b.pressed.connect(q[4])
		nav.add_child(b)
		_nav_btns[q[0]] = b


func bars(on: bool) -> void:
	if not is_inside_tree():
		return
	var tw := create_tween().set_parallel()
	for q in [[nav, nav], [goal_btn, goal_btn], [top, top]]:
		tw.tween_property(q[0], "modulate:a", 1.0 if on else 0.0, .2)
	nav.visible = on
	goal_btn.visible = on and not G.goal().is_empty()


func quiet() -> bool:
	return _cards == 0 and (_sheet.is_empty() or not is_instance_valid(_sheet.root)) and nav.visible


func refresh() -> void:
	if not is_inside_tree():
		return
	var g := G.goal()
	goal_btn.visible = not g.is_empty() and nav.visible
	if not g.is_empty():
		var key := "%d_%d" % [G.guide, G.goal_progress()]
		if goal_btn.get_meta("k", "") != key:
			goal_btn.set_meta("k", key)
			UI.clear(goal_btn)
			var done := G.goal_done()
			var h := UI.row(10, false)
			h.set_anchors_preset(Control.PRESET_FULL_RECT)
			h.offset_left = 10
			h.offset_right = -12
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(UI.icon("check" if done else g.icon, 58))
			var v := UI.col(2)
			v.alignment = BoxContainer.ALIGNMENT_CENTER
			v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			v.add_child(UI.text("Tap to collect!" if done else g.text, 23, Color("#b8ff8a") if done else Color.WHITE))
			var r := UI.row(8, false)
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var b := UI.bar(UI.GREEN if done else UI.ORANGE, 18, 190)
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			b.value = float(mini(G.goal_progress(), g.n)) / g.n
			b.add_theme_stylebox_override("background", UI.box(Color(1, 1, 1, .22), 9))
			r.add_child(b)
			r.add_child(UI.text("%d/%d" % [mini(G.goal_progress(), g.n), g.n], 20, Color.WHITE))
			r.add_child(UI.icon("scale", 28))
			r.add_child(UI.text(str(int(g.scales)), 20, Color("#ffe08a")))
			v.add_child(r)
			h.add_child(v)
			goal_btn.add_child(h)
			if done:
				Sfx.play("success", -8)
				goal_btn.pivot_offset = goal_btn.size / 2
				var tw := goal_btn.create_tween().set_loops(4)
				tw.tween_property(goal_btn, "scale", Vector2.ONE * 1.05, .22)
				tw.tween_property(goal_btn, "scale", Vector2.ONE, .22)
	var free := G.free_nest() and G.dragons.size() >= 2
	_nav_btns.breed.badge(free and G.st.get("trips", 0) > 0 or not G.egg_bag.is_empty() and G.free_nest())
	var can := false
	for k in Data.UPGRADES:
		var l := int(G.up[k])
		if l < Data.UPGRADES[k].max and G.can_pay({"scales": Data.UPGRADES[k].cost[l], "wood": Data.UPGRADES[k].wood[l]}):
			can = true
	_nav_btns.build.badge(can)
	for f in _food_lbl:
		if is_instance_valid(_food_lbl[f]):
			_food_lbl[f].text = str(int(G.food.get(f, 0)))
			_food_btn[f].modulate = Color.WHITE if int(G.food.get(f, 0)) > 0 else Color(1, 1, 1, .45)


func _claim_goal() -> void:
	if not G.goal_done():
		Sfx.play("ui_tap", -8)
		toast(G.goal().text, G.goal().icon)
		return
	var n := int(G.goal().scales)
	G.guide += 1
	gain("scales", n, goal_btn.get_global_rect().get_center())
	Sfx.play("loot", -4)
	refresh()


func tick() -> void:
	if care_top and is_instance_valid(home.cared):
		var d := home.cared.d
		for q in [["happy", d.happy / 100.0], ["full", d.full / 100.0], ["clean", 1.0 - d.dirt]]:
			var b: ProgressBar = _bars[q[0]]
			b.value = lerpf(b.value, q[1], .5)
	if _egg_panel:
		if _egg_i >= G.eggs.size() or home.mode != "farm":
			_egg_panel.queue_free()
			_egg_panel = null
		else:
			var e: Dictionary = G.eggs[_egg_i]
			var left := G.egg_left(e)
			(_egg_panel.get_meta("time") as Label).text = "Ready!" if left <= 0 else UI.time(left)
			(_egg_panel.get_meta("bar") as ProgressBar).value = 1.0 - left / e.dur


func hint(t: String) -> void:
	_hint.text = t
	if t != "":
		UI.pop(_hint, .4)


func flash(c: Color) -> void:
	var r := ColorRect.new()
	r.color = Color.WHITE.lerp(c, .25)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(r)
	var tw := r.create_tween()
	tw.tween_property(r, "modulate:a", 0.0, .55)
	tw.tween_callback(r.queue_free)


func gain_food(k: String, n: int, at: Vector2) -> void:
	G.gain(k, n)
	fly(k, at, _nav_btns.dragons if not _food_btn.has(k) or not is_instance_valid(_food_btn[k]) else _food_btn[k], n + 1)
	float_text("+%d" % n, at)


## Speech banner used while caring for a dragon.
func say(t: String, ic: String) -> void:
	if _say and is_instance_valid(_say):
		_say.queue_free()
	_say = UI.panel(Color.WHITE, 26, 14)
	_say.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := UI.row(10)
	h.add_child(UI.icon(ic, 48))
	var l := UI.text(t, 28)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = minf(480, l.get_minimum_size().x + 420 if t.length() > 32 else t.length() * 17.0)
	h.add_child(l)
	_say.add_child(h)
	_say.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_say.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_say.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_say.offset_bottom = -362
	root.add_child(_say)
	UI.pop(_say, .6)
	var s := _say
	var tw := s.create_tween()
	tw.tween_interval(2.8)
	tw.tween_property(s, "modulate:a", 0.0, .3)
	tw.tween_callback(s.queue_free)


func _open(title: String, ic: String, color: Color, h := .74, scroll := true) -> VBoxContainer:
	if not _sheet.is_empty() and is_instance_valid(_sheet.root):
		_sheet.root.queue_free()
	_sheet = UI.sheet(root, title, ic, color, h, scroll)
	return _sheet.body


func _close() -> void:
	if not _sheet.is_empty() and is_instance_valid(_sheet.root):
		_sheet.close.call()


# --- care ---------------------------------------------------------------------------------------------

func open_care(a: HomeDragon) -> void:
	bars(false)
	_drop_care()
	var d := a.d
	var b: Dictionary = Data.by_id[d.breed]
	care_top = Control.new()
	care_top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	care_top.offset_left = -346
	care_top.offset_right = 346
	care_top.offset_top = 96
	care_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(care_top)
	top.visible = true
	top.modulate.a = 1.0
	var p := UI.panel(Color(UI.CREAM, .96), 32, 14)
	p.custom_minimum_size.x = 692
	care_top.add_child(p)
	var v := UI.col(8)
	p.add_child(v)
	var h := UI.row(10, false)
	v.add_child(h)
	var nm := UI.text(d.name, 38)
	h.add_child(nm)
	h.add_child(UI.chip("Lv %d" % d.level, UI.BLUE))
	h.add_child(UI.chip(Data.PERSONALITIES[d.personality].name, Data.RARITY_COL[b.rarity], b.element))
	h.add_child(UI.spacer())
	var info := Btn.make("", "info", UI.BLUE, Vector2(66, 62))
	info.pressed.connect(func(): open_dragon(d))
	h.add_child(info)
	var x := Btn.make("", "close", UI.RED, Vector2(66, 62))
	x.sound = "ui_back"
	x.pressed.connect(home.end_care)
	h.add_child(x)
	var r := UI.row(12)
	v.add_child(r)
	for q in [["happy", "heart", UI.PINK], ["full", "food", UI.ORANGE], ["clean", "sponge", UI.BLUE]]:
		var c := UI.row(4)
		c.add_child(UI.icon(q[1], 40))
		var pb := UI.bar(q[2], 24, 164)
		pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pb.value = {"happy": d.happy / 100.0, "full": d.full / 100.0, "clean": 1.0 - d.dirt}[q[0]]
		_bars[q[0]] = pb
		c.add_child(pb)
		r.add_child(c)
	UI.pop(p, .8)
	care_tray = Control.new()
	care_tray.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	care_tray.offset_left = -346
	care_tray.offset_right = 346
	care_tray.offset_top = -340
	care_tray.offset_bottom = -14
	care_tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(care_tray)
	var tp := UI.panel(Color(UI.NIGHT, .90), 36, 14)
	tp.custom_minimum_size = Vector2(692, 326)
	care_tray.add_child(tp)
	var tv := UI.col(10)
	tp.add_child(tv)
	var tools := UI.row(10)
	tv.add_child(tools)
	var prev := Btn.make("", "back", UI.PURPLE, Vector2(74, 92))
	prev.pressed.connect(home.care_step.bind(-1))
	tools.add_child(prev)
	for q in [["sponge", "Wash", UI.BLUE], ["ball", "Fetch", UI.PINK]]:
		var t := Btn.make(q[1], q[0], q[2], Vector2(152, 92), 27)
		t.button_down.connect(func(): home.hold(q[0], t.get_global_rect().get_center()))
		tools.add_child(t)
	var cost := G.level_cost(d)
	if d.level < 10:
		var lv := UI.buy_button("Level up", cost, Vector2(178, 92))
		lv.pressed.connect(func(): _level(d))
		tools.add_child(lv)
	var next := Btn.make("", "next", UI.PURPLE, Vector2(74, 92))
	next.pressed.connect(home.care_step.bind(1))
	tools.add_child(next)
	var foods := GridContainer.new()
	foods.columns = 5
	foods.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	foods.add_theme_constant_override("h_separation", 8)
	foods.add_theme_constant_override("v_separation", 8)
	tv.add_child(foods)
	_food_lbl.clear()
	_food_btn.clear()
	for f in Data.FOOD_ORDER:
		var t := Btn.make("", f, Color("#5a4fa0"), Vector2(125, 90))
		t.icon_rect.custom_minimum_size = Vector2(62, 62)
		t.button_down.connect(func(): home.hold(f, t.get_global_rect().get_center()))
		var l := UI.text(str(int(G.food.get(f, 0))), 24, Color.WHITE, true)
		l.position = Vector2(90, 44)
		t.add_child(l)
		_food_lbl[f] = l
		_food_btn[f] = t
		if d.known.get("love", false) and d.love == f or d.known.get("hate", false) and d.hate == f:
			var m := UI.icon("heart" if d.love == f else "close", 36)
			m.position = Vector2(-4, -6)
			m.size = Vector2(36, 36)
			t.add_child(m)
		foods.add_child(t)
	refresh()
	UI.pop(tp, .85)


func _level(d: Dictionary) -> void:
	if home.cared and home.cared.busy:
		return
	if not G.pay(G.level_cost(d)):
		Sfx.play("ui_error", -5)
		toast("Not enough yet. Trips bring home scales.", "scale")
		return
	d.level += 1
	home.levelled(d)
	G.save_game()
	if home.cared:
		open_care(home.cared)


func _drop_care() -> void:
	for c in [care_top, care_tray]:
		if c and is_instance_valid(c):
			c.queue_free()
	care_top = null
	care_tray = null


func close_care() -> void:
	_drop_care()
	_food_lbl.clear()
	_food_btn.clear()
	bars(true)
	refresh()


# --- dragons ------------------------------------------------------------------------------------------

func _dragon_tile(d: Dictionary, w := 214.0) -> Btn:
	var b: Dictionary = Data.by_id[d.breed]
	var t := Btn.make("", "", Data.RARITY_COL[b.rarity], Vector2(w, 258))
	var v := UI.col(0)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_top = 6
	v.offset_bottom = -12
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f := UI.picture(UI.face(d.breed), 148)
	v.add_child(f)
	var n := UI.text(d.name, 27, Color.WHITE, true)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.clip_text = true
	v.add_child(n)
	var s := UI.stars(d.stars, 24)
	s.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(s)
	t.add_child(v)
	var l := UI.text("Lv %d" % d.level, 22, Color.WHITE, true)
	l.position = Vector2(12, 8)
	t.add_child(l)
	var e := UI.icon(b.element, 42)
	e.position = Vector2(w - 50, 6)
	e.size = Vector2(42, 42)
	t.add_child(e)
	return t


func open_dragons() -> void:
	var body := _open("My dragons  %d/%d" % [G.dragons.size(), G.barn_count()], "paw", UI.ORANGE)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	var list := G.dragons.duplicate()
	list.sort_custom(func(a, b): return G.power_of(a) > G.power_of(b))
	for i in list.size():
		var d: Dictionary = list[i]
		var t := _dragon_tile(d)
		t.pressed.connect(func():
			_close()
			home.care(home.actor(d)))
		g.add_child(t)
		UI.pop(t, .7, minf(.3, i * .03))


func open_dragon(d: Dictionary) -> void:
	var b: Dictionary = Data.by_id[d.breed]
	var body := _open(d.name, b.element, Data.RARITY_COL[b.rarity], .80)
	var h := UI.row(16, false)
	h.add_child(UI.picture(UI.face(d.breed), 210))
	var v := UI.col(8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(UI.text(b.name, 34))
	var r := UI.row(8, false)
	r.add_child(UI.chip(Data.RARITY[b.rarity], Data.RARITY_COL[b.rarity]))
	r.add_child(UI.chip(Data.ELEMENTS[b.element].name, Data.ELEMENTS[b.element].col, b.element))
	v.add_child(r)
	v.add_child(UI.stars(d.stars, 38))
	h.add_child(v)
	body.add_child(h)
	body.add_child(UI.para(b.desc, 25))
	var g := UI.row(10)
	for q in [["Power", str(G.power_of(d)), UI.ORANGE], ["Size", "%d%%" % int(d.size * 100), UI.BLUE], ["Level", str(int(d.level)), UI.GREEN], ["Grown", "%d%%" % int(G.grown(d) * 100), UI.PINK]]:
		var p := UI.panel(q[2], 22, 10, 6)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var c := UI.col(-6)
		for k in 2:
			var l := UI.text(q[1 - k] if k else q[0], 34 if k else 20, Color.WHITE)
			if k:
				l.text = q[1]
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			c.add_child(l)
		p.add_child(c)
		g.add_child(p)
	body.add_child(g)
	var facts := UI.panel(UI.SAND, 26, 16)
	var fv := UI.col(8)
	facts.add_child(fv)
	var kn: Dictionary = d.known
	var pe: Dictionary = Data.PERSONALITIES[d.personality]
	var spot: String = Data.SPOTS[d.spot]
	for q in [["smile", "%s. %s" % [pe.name, pe.desc]],
			["heart", "Loves " + Data.FOODS[d.love].name if kn.get("love", false) else "Favourite food: feed it to find out"],
			["close", "Hates " + Data.FOODS[d.hate].name if kn.get("hate", false) else "Least favourite food: not found yet"],
			["hand", "Loves scratches " + spot if kn.get("spot", false) else "Best scratch spot: rub around to find it"],
			["info", d.habit]]:
		var rr := UI.row(12, false)
		rr.add_child(UI.icon(q[0], 40))
		rr.add_child(UI.para(q[1], 25))
		fv.add_child(rr)
	body.add_child(facts)
	var pw := UI.panel(Color("#e6defc"), 26, 16)
	var pv := UI.row(12, false)
	pv.add_child(UI.icon(b.element, 52))
	var t: String = "%s: %s." % [Data.ELEMENTS[b.element].power, Data.ELEMENTS[b.element].help]
	if d.special != "":
		t += "\n%s: %s." % [Data.POWERS[d.special].name, Data.POWERS[d.special].desc]
	pv.add_child(UI.para(t, 25))
	pw.add_child(pv)
	body.add_child(pw)
	var acts := UI.row(12)
	var rn := Btn.make("New name", "swap", UI.BLUE, Vector2(250, 84), 27)
	rn.pressed.connect(func():
		d.name = Data.NAMES.pick_random()
		_sheet.title.text = d.name
		G.save_game()
		if home.cared:
			open_care(home.cared))
	acts.add_child(rn)
	if G.dragons.size() > 2:
		var rel := Btn.make("Set free", "fly", UI.RED, Vector2(250, 84), 27)
		var armed := [false]
		rel.pressed.connect(func():
			if not armed[0]:
				armed[0] = true
				rel.set_text2("Sure?")
				return
			G.dragons.erase(d)
			G.squad.erase(d.id)
			for o in G.dragons:
				if G.squad.size() < 3 and not G.squad.has(o.id):
					G.squad.append(o.id)
			home.end_care()
			_close()
			gain("scales", 30 + 40 * int(b.rarity), root.size / 2)
			toast("%s flew off to see the world" % d.name, "fly")
			G.save_game())
		acts.add_child(rel)
	body.add_child(acts)


# --- farm ---------------------------------------------------------------------------------------------

func open_plant(i: int) -> void:
	var pr := G.plot_progress(i)
	if pr >= 0.0 and pr < 1.0:
		var left: float = Data.FOODS[G.plots[i].crop].grow * (1.0 - pr)
		toast("%s: %s" % [Data.FOODS[G.plots[i].crop].name, UI.time(left)], G.plots[i].crop)
		return
	var body := _open("Plant something", "sprout", UI.GREEN, .60)
	for f in Data.FOOD_ORDER:
		var q: Dictionary = Data.FOODS[f]
		if q.grow == 0:
			continue
		var p := UI.panel(UI.SAND, 28, 12)
		var h := UI.row(12, false)
		h.add_child(UI.icon(f, 84))
		var v := UI.col(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_child(UI.text(q.name, 29))
		var r := UI.row(6, false)
		r.add_child(UI.icon("clock", 30))
		r.add_child(UI.text(UI.time(q.grow), 23, INK2))
		r.add_child(UI.icon("bag", 30))
		r.add_child(UI.text("x%d" % q.yield, 23, INK2))
		v.add_child(r)
		h.add_child(v)
		var one := UI.buy_button("Plant", {"scales": q.cost}, Vector2(140, 86))
		one.pressed.connect(func():
			if home.plant(i, f):
				_close()
			else:
				toast("You need %d scales" % q.cost, "scale"))
		h.add_child(one)
		var all := Btn.make("Fill all", "", UI.BLUE, Vector2(130, 86), 25)
		all.pressed.connect(func():
			var n := 0
			for k in G.plots.size():
				if G.plots[k].crop == "" and home.plant(k, f):
					n += 1
			if n:
				_close())
		h.add_child(all)
		p.add_child(h)
		body.add_child(p)


const INK2 := Color("#7a6a9a")


func open_build() -> void:
	var body := _open("Build your base", "hammer", UI.GREEN, .78)
	var i := 0
	for k in Data.UPGRADES:
		var u: Dictionary = Data.UPGRADES[k]
		var l := int(G.up[k])
		var p := UI.panel(UI.SAND, 28, 14)
		var h := UI.row(14, false)
		h.add_child(UI.icon(u.icon, 88))
		var v := UI.col(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tr := UI.row(8, false)
		tr.add_child(UI.text(u.name, 30))
		for s in u.max:
			tr.add_child(UI.icon("star" if s < l else "star_off", 24))
		v.add_child(tr)
		v.add_child(UI.para(u.desc, 23, INK2))
		h.add_child(v)
		if l < u.max:
			var c := {"scales": u.cost[l], "wood": u.wood[l]}
			var b := UI.buy_button("Upgrade", c, Vector2(214, 94))
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			b.pressed.connect(func():
				if G.buy_upgrade(k):
					_close()
					home.world.refresh()
					Sfx.play("build", -1)
					Sfx.buzz(40)
					flash(Color("#fff0b0"))
					toast("%s upgraded!" % u.name, u.icon)
				else:
					Sfx.play("ui_error", -5)
					toast("Trips bring home wood and scales", "wood"))
			h.add_child(b)
		else:
			var m := UI.chip("MAX", UI.ORANGE)
			m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(m)
		p.add_child(h)
		body.add_child(p)
		UI.pop(p, .85, i * .04)
		i += 1
	body.add_child(UI.para("Your vault keeps %d scales safe from raiders." % G.vault(), 24, INK2))


# --- breeding -----------------------------------------------------------------------------------------

var _pair: Array = [null, null]


func open_breed() -> void:
	_pair = [null, null]
	_breed_view(_open("Breeding nest", "egg", UI.PINK, .84))


func _breed_view(body: VBoxContainer) -> void:
	UI.clear(body)
	if not G.egg_bag.is_empty():
		var p := UI.panel(Color("#ffe3ee"), 28, 12)
		var h := UI.row(12, false)
		h.add_child(UI.icon("egg", 76))
		h.add_child(UI.para("Found eggs waiting: %d" % G.egg_bag.size(), 28))
		var b := Btn.make("Put in nest", "", UI.PINK if G.free_nest() else Color("#a7a9c4"), Vector2(220, 80), 26)
		b.pressed.connect(func():
			if not G.free_nest():
				toast("All nests are full", "egg")
				return
			var e: Dictionary = G.egg_bag.pop_front()
			G.add_egg(G.make_dragon(e.breed, e.luck))
			Sfx.play("egg_lay", -2)
			home.world.update_eggs()
			_breed_view(body))
		h.add_child(b)
		p.add_child(h)
		body.add_child(p)
	for i in G.eggs.size():
		var e: Dictionary = G.eggs[i]
		var p := UI.panel(UI.SAND, 28, 12)
		var h := UI.row(12, false)
		h.add_child(UI.icon("egg", 60))
		var left := G.egg_left(e)
		h.add_child(UI.para("Ready to hatch!" if left <= 0 else "Hatches in " + UI.time(left), 27))
		var b := Btn.make("Hatch" if left <= 0 else "Go to nest", "", UI.GREEN if left <= 0 else UI.BLUE, Vector2(200, 76), 26)
		b.pressed.connect(func():
			_close()
			home._focus = HomeWorld.NESTS[i]
			home.tap_egg(i))
		h.add_child(b)
		p.add_child(h)
		body.add_child(p)
	var stage := UI.row(12)
	for k in 2:
		var d = _pair[k]
		if d:
			var t := _dragon_tile(d, 206)
			t.pressed.connect(func():
				_pair[k] = null
				_breed_view(body))
			stage.add_child(t)
			UI.pop(t, .7)
		else:
			var e := UI.panel(Color(UI.INK, .12), 26, 0)
			e.custom_minimum_size = Vector2(206, 258)
			var c := CenterContainer.new()
			c.add_child(UI.icon("plus", 80))
			e.add_child(c)
			stage.add_child(e)
		if k == 0:
			stage.add_child(UI.icon("heart", 66))
	body.add_child(stage)
	if _pair[0] and _pair[1]:
		var a: Dictionary = _pair[0]
		var b: Dictionary = _pair[1]
		var known: String = G.recipes.get(G.recipe_key(a.breed, b.breed), "")
		var has: bool = Data.recipe(a.breed, b.breed) != "" and a.breed != b.breed
		var msg := "Same breed: the baby will match, with new luck."
		if known != "":
			msg = "Known pair: may hatch a %s!" % Data.breed_name(known)
		elif has:
			msg = "The nest hums... something new could hatch here."
		elif a.breed != b.breed:
			msg = "These two feel calm. The baby will take after one parent."
		var pc := UI.panel(Color("#ffe3ee"), 24, 12)
		var pr := UI.row(10, false)
		pr.add_child(UI.icon("star" if has else "info", 46))
		pr.add_child(UI.para(msg, 26))
		pc.add_child(pr)
		body.add_child(pc)
		var cost := G.breed_cost(a, b)
		var go := UI.buy_button("Make an egg", cost, Vector2(360, 104), UI.PINK)
		go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		go.pressed.connect(func(): _do_breed(a, b))
		body.add_child(go)
	else:
		body.add_child(UI.para("Pick two dragons. Happier parents have luckier babies.", 25, INK2))
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	for d in G.dragons:
		if _pair.has(d):
			continue
		var t := _dragon_tile(d)
		if G.grown(d) < .5:
			t.modulate = Color(1, 1, 1, .55)
		t.pressed.connect(func():
			if G.grown(d) < .5:
				toast("%s is still a baby. Feed and play to help it grow." % d.name, "clock")
				return
			if _pair[0] == null:
				_pair[0] = d
			else:
				_pair[1] = d
			_breed_view(body))
		g.add_child(t)


func _do_breed(a: Dictionary, b: Dictionary) -> void:
	if not G.free_nest():
		Sfx.play("ui_error", -5)
		toast("All nests are full", "egg")
		return
	if G.dragons.size() + G.eggs.size() >= G.barn_count():
		Sfx.play("ui_error", -5)
		toast("The barn is full. Upgrade it in Build.", "home")
		return
	if G.breed_pair(a, b) == "":
		Sfx.play("ui_error", -5)
		toast("Not enough scales", "scale")
		return
	G.count("bred")
	_close()
	var i := G.eggs.size() - 1
	home._focus = HomeWorld.NESTS[i] + Vector3(0, 0, 1.5)
	home._dist = 17
	home.world.update_eggs()
	Sfx.play("egg_lay", -1)
	FX.hearts(home, HomeWorld.NESTS[i] + Vector3(0, 1.2, 0), 10)
	show_egg(i)


func show_egg(i: int) -> void:
	if _egg_panel:
		_egg_panel.queue_free()
	_egg_i = i
	var e: Dictionary = G.eggs[i]
	_egg_panel = UI.panel(Color(UI.CREAM, .97), 30, 14)
	_egg_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_egg_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_egg_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_egg_panel.offset_bottom = -176
	var h := UI.row(12)
	h.add_child(UI.icon("egg", 76))
	var v := UI.col(4)
	var t := UI.text(UI.time(G.egg_left(e)), 32)
	v.add_child(t)
	var b := UI.bar(UI.PINK, 22, 280)
	v.add_child(b)
	v.add_child(UI.text("Tap the egg to warm it", 22, INK2))
	h.add_child(v)
	_egg_panel.add_child(h)
	_egg_panel.set_meta("time", t)
	_egg_panel.set_meta("bar", b)
	_egg_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_egg_panel)
	UI.pop(_egg_panel, .8)
	var me := _egg_panel
	get_tree().create_timer(5.0).timeout.connect(func():
		if is_instance_valid(me) and me == _egg_panel:
			me.queue_free()
			_egg_panel = null)


## Card shown when an egg hatches. Returns when the player taps Welcome.
func hatched(d: Dictionary) -> void:
	_cards += 1
	var b: Dictionary = Data.by_id[d.breed]
	var c := UI.card(root, Data.RARITY_COL[b.rarity])
	(c.root.get_child(0) as ColorRect).color.a = .28
	var center: CenterContainer = c.root.get_child(1)
	center.anchor_top = .42
	var body: VBoxContainer = c.body
	if d.get("first", false):
		var n := UI.text("NEW BREED!", 34, Color.WHITE, true)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		n.add_theme_color_override("font_color", Color("#ffd23f"))
		body.add_child(n)
	var h := UI.row(16)
	h.add_child(UI.picture(UI.face(d.breed), 190))
	var v := UI.col(6)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(UI.text(b.name, 40))
	var r := UI.row(8, false)
	r.add_child(UI.chip(Data.RARITY[b.rarity], Data.RARITY_COL[b.rarity], b.element))
	r.add_child(UI.chip(Data.PERSONALITIES[d.personality].name, UI.BLUE))
	v.add_child(r)
	v.add_child(UI.stars(d.stars, 40))
	h.add_child(v)
	body.add_child(h)
	if d.special != "":
		body.add_child(UI.para("Special power: %s (%s)" % [Data.POWERS[d.special].name, Data.POWERS[d.special].desc], 25))
	var nr := UI.row(12)
	nr.add_child(UI.text("Name:", 28, INK2))
	var nm := UI.text(d.name, 38)
	nm.custom_minimum_size.x = 180
	nr.add_child(nm)
	var dice := Btn.make("", "swap", UI.BLUE, Vector2(84, 74))
	dice.pressed.connect(func():
		d.name = Data.NAMES.pick_random()
		nm.text = d.name)
	nr.add_child(dice)
	body.add_child(nr)
	var ok := Btn.make("Welcome home!", "heart", UI.GREEN, Vector2(420, 100), 36)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(ok)
	d.erase("first")
	await ok.pressed
	c.close.call()
	_cards -= 1
	G.save_game()


## First launch: choose one of three eggs.
func starter() -> void:
	_cards += 1
	bars(false)
	var c := UI.card(root, UI.PINK, 660)
	(c.root.get_child(0) as ColorRect).color.a = .35
	var body: VBoxContainer = c.body
	var t := UI.text("Three eggs on your doorstep", 38)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(t)
	var s := UI.para("Pick one to raise first. Every dragon is different: its own temper, favourite food and best scratch spot.", 25, INK2)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(s)
	var r := UI.row(12)
	body.add_child(r)
	var picked := [""]
	for q in ["emberpup", "mossback", "puddlepuff"]:
		var b: Dictionary = Data.by_id[q]
		var tile := Btn.make("", "", Data.ELEMENTS[b.element].col, Vector2(188, 246))
		var v := UI.col(2)
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_bottom = -10
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(UI.picture(UI.face(q), 150))
		var n := UI.text(b.name, 25, Color.WHITE, true)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(n)
		tile.add_child(v)
		tile.pressed.connect(func(): picked[0] = q)
		r.add_child(tile)
	while picked[0] == "":
		await get_tree().process_frame
	c.close.call()
	_cards -= 1
	# A second friend is on its way, so squads and breeding open up early. It waits with the found eggs
	# until the first has hatched, so closing the game midway never loses it.
	var rest := ["emberpup", "mossback", "puddlepuff"]
	rest.erase(picked[0])
	G.egg_bag.append({"breed": rest.pick_random(), "luck": .5})
	var one := G.make_dragon(picked[0], .8)
	one.grow = .75
	G.add_egg(one)
	G.eggs[0].dur = 1.0
	G.eggs[0].t0 = G.now() - 5
	home.world.update_eggs()
	await home.hatch(G.eggs[0], home.world.egg_nodes[0])
	var next: Dictionary = G.egg_bag.pop_front()
	var two := G.make_dragon(next.breed, next.luck)
	two.grow = .6
	G.add_egg(two)
	G.eggs[0].dur = 45.0
	home.world.update_eggs()
	toast("Another egg is warming in the nest", "egg")


# --- book ---------------------------------------------------------------------------------------------

func open_book() -> void:
	var body := _open("Dragon book  %d/%d" % [G.book.size(), Data.breeds.size()], "book", UI.PURPLE, .82)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	for i in Data.breeds.size():
		var b: Dictionary = Data.breeds[i]
		var own: bool = G.book.has(b.id)
		var met: bool = own or G.seen.has(b.id)
		var t := Btn.make("", "", Data.RARITY_COL[b.rarity] if own else Color("#8580b0"), Vector2(214, 232))
		var v := UI.col(0)
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_bottom = -10
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var f := UI.picture(UI.face(b.id), 148)
		if not own:
			f.modulate = Color(.13, .10, .28, .9)
		v.add_child(f)
		var n := UI.text(b.name if met else "???", 25, Color.WHITE, true)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(n)
		var rr := UI.text(Data.RARITY[b.rarity], 19, Color.WHITE)
		rr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(rr)
		t.add_child(v)
		t.pressed.connect(func():
			toast(b.desc if own else _clue(b), b.element))
		g.add_child(t)
		UI.pop(t, .7, i * .025)


func _clue(b: Dictionary) -> String:
	for r in Data.RECIPES:
		if r[2] == b.id:
			var a: Dictionary = Data.by_id[r[0]]
			var c: Dictionary = Data.by_id[r[1]]
			return "They say it hatches from %s and %s..." % [Data.ELEMENTS[a.element].name.to_lower(), Data.ELEMENTS[c.element].name.to_lower()]
	return "Found in the wild. Look for nests on your trips."


# --- fishing ------------------------------------------------------------------------------------------

func open_fish_log() -> void:
	var body := _open("Fish log  %d/%d" % [G.fish_log.size(), Data.FISH.size()], "fish", UI.BLUE, .80)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	var i := 0
	for id in Data.FISH:
		var f: Dictionary = Data.FISH[id]
		var own: bool = G.fish_log.has(id)
		var t := Btn.make("", "", Data.RARITY_COL[f.rarity] if own else Color("#8580b0"), Vector2(328, 216))
		var v := UI.col(0)
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.offset_bottom = -10
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pic := UI.icon("fish_" + id, 112)
		if not own:
			pic.modulate = Color(.13, .10, .28, .9)
		v.add_child(pic)
		for q in [[f.name if own else "???", 27], ["Best %d cm, caught %d" % [G.fish_log[id].best, G.fish_log[id].n] if own else Data.RARITY[f.rarity], 20]]:
			var l := UI.text(q[0], q[1], Color.WHITE, true)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			v.add_child(l)
		t.add_child(v)
		t.pressed.connect(func():
			toast(f.desc if own else "Lives in sky ponds. Dive for it on trips." if f.where == "sky" else "Lurks in your own pond.", "fish_" + id if own else "fish"))
		g.add_child(t)
		UI.pop(t, .7, i * .03)
		i += 1


## Card for a landed fish. Returns true if the player hands it to the watching dragon.
func caught(r: Dictionary, watcher: String) -> bool:
	_cards += 1
	var f: Dictionary = Data.FISH[r.id]
	var c := UI.card(root, Data.RARITY_COL[f.rarity], 600)
	(c.root.get_child(0) as ColorRect).color.a = .22
	(c.root.get_child(1) as Control).anchor_top = .40
	var body: VBoxContainer = c.body
	if r.first or r.record:
		var n := UI.text("NEW FISH!" if r.first else "NEW RECORD!", 34, Color("#ffd23f"), true)
		n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(n)
	var h := UI.row(16)
	h.add_child(UI.icon("fish_" + r.id, 150))
	var v := UI.col(6)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(UI.text(f.name, 38))
	var cr := UI.row(8, false)
	cr.add_child(UI.chip(Data.RARITY[f.rarity], Data.RARITY_COL[f.rarity]))
	cr.add_child(UI.chip("%d cm" % r.cm, UI.BLUE))
	v.add_child(cr)
	h.add_child(v)
	body.add_child(h)
	var p := UI.para(f.desc, 25, INK2)
	p.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(p)
	var row := UI.row(12)
	var pick := [0]
	var keep := Btn.make("Keep +%d" % r.n, r.food, UI.GREEN, Vector2(240, 96), 30)
	keep.pressed.connect(func(): pick[0] = 1)
	row.add_child(keep)
	if watcher != "":
		var give := Btn.make("Feed %s" % watcher, "heart", UI.PINK, Vector2(290, 96), 27)
		give.pressed.connect(func(): pick[0] = 2)
		row.add_child(give)
	body.add_child(row)
	while pick[0] == 0:
		await get_tree().process_frame
	c.close.call()
	_cards -= 1
	gain_food(r.food, r.n, root.size * Vector2(.5, .4))
	G.save_game()
	return pick[0] == 2


# --- trips --------------------------------------------------------------------------------------------

func open_fly() -> void:
	if G.dragons.is_empty():
		return
	var body := _open("Pick your squad", "fly", UI.BLUE, .84)
	_squad_view(body)


func _squad_view(body: VBoxContainer) -> void:
	UI.clear(body)
	var r := UI.row(12)
	for i in 3:
		var sq := G.squad_dragons()
		if i < sq.size():
			var d: Dictionary = sq[i]
			var t := _dragon_tile(d, 206)
			t.pressed.connect(func():
				if G.squad.size() > 1:
					G.squad.erase(d.id)
					_squad_view(body))
			r.add_child(t)
		else:
			var e := UI.panel(Color(UI.INK, .12), 26, 0)
			e.custom_minimum_size = Vector2(206, 258)
			var c := CenterContainer.new()
			c.add_child(UI.icon("plus", 80))
			e.add_child(c)
			r.add_child(e)
	body.add_child(r)
	var el := UI.panel(Color("#dcebff"), 24, 12)
	var ev := UI.col(6)
	for d in G.squad_dragons():
		var k: String = Data.by_id[d.breed].element
		var h := UI.row(10, false)
		h.add_child(UI.icon(k, 38))
		h.add_child(UI.para("%s: %s" % [d.name, Data.ELEMENTS[k].help.to_lower()], 24))
		ev.add_child(h)
	el.add_child(ev)
	body.add_child(el)
	var go := Btn.make("Fly out!", "fly", UI.BLUE, Vector2(420, 112), 42)
	go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	go.pressed.connect(func():
		_close()
		home.take_off())
	body.add_child(go)
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 12)
	g.add_theme_constant_override("v_separation", 14)
	body.add_child(g)
	for d in G.dragons:
		if G.squad.has(d.id):
			continue
		var t := _dragon_tile(d)
		t.pressed.connect(func():
			if G.squad.size() >= 3:
				G.squad.pop_back()
			G.squad.append(d.id)
			_squad_view(body))
		g.add_child(t)


# --- misc ---------------------------------------------------------------------------------------------

func offline_report(r: Dictionary) -> void:
	_cards += 1
	var c := UI.card(root, UI.GREEN if r.won else UI.ORANGE)
	var t := UI.text("Raiders came while you were away", 34)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.body.add_child(t)
	var ic := UI.icon("shield" if r.won else "crate", 130)
	c.body.add_child(ic)
	var msg: String
	if r.won:
		msg = "%s chased them off! They dropped %d scales as they ran." % [r.hero, r.scales]
	else:
		msg = "They got away with %d scales and %d wood. %s wants a rematch. Stronger walls and a bigger vault will help." % [r.lost.scales, r.lost.wood, r.hero]
	var p := UI.para(msg, 27)
	p.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.body.add_child(p)
	var ok := Btn.make("Okay", "", UI.GREEN, Vector2(260, 90), 34)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.pressed.connect(func():
		_cards -= 1
		c.close.call())
	c.body.add_child(ok)


func open_settings() -> void:
	var body := _open("Settings", "gear", UI.PURPLE, .70)
	for q in [["music", "Music", "music"], ["sfx", "Sounds", "sound"], ["haptics", "Vibration", "hand"], ["shadows", "Shadows (off runs smoother)", "gear"]]:
		var h := UI.row(14, false)
		h.add_child(UI.icon(q[2], 54))
		h.add_child(UI.para(q[1], 30))
		var b := Btn.make("ON" if G.settings[q[0]] else "OFF", "", UI.GREEN if G.settings[q[0]] else UI.RED, Vector2(140, 78), 30)
		b.pressed.connect(func():
			G.settings[q[0]] = not G.settings[q[0]]
			b.set_text2("ON" if G.settings[q[0]] else "OFF")
			b.set_color(UI.GREEN if G.settings[q[0]] else UI.RED)
			Sfx.scene("home")
			for s in home.find_children("*", "DirectionalLight3D", false, false):
				s.shadow_enabled = G.settings.shadows
			G.save_game())
		h.add_child(b)
		body.add_child(h)
	body.add_child(UI.para("Your game is saved in this browser. Copy a backup code to move it or keep it safe.", 24, INK2))
	var r := UI.row(12)
	var cp := Btn.make("Copy backup", "bag", UI.BLUE, Vector2(300, 86), 27)
	cp.pressed.connect(func():
		DisplayServer.clipboard_set(G.export_code())
		toast("Backup code copied", "check"))
	r.add_child(cp)
	var pa := Btn.make("Load backup", "up", UI.ORANGE, Vector2(300, 86), 27)
	pa.pressed.connect(_import)
	r.add_child(pa)
	body.add_child(r)


func _import() -> void:
	var c := UI.card(root, UI.ORANGE)
	c.body.add_child(UI.text("Paste your backup code", 32))
	var t := LineEdit.new()
	t.custom_minimum_size = Vector2(540, 80)
	t.max_length = 0
	t.add_theme_font_size_override("font_size", 26)
	t.text = DisplayServer.clipboard_get() if not OS.has_feature("web") else ""
	c.body.add_child(t)
	var r := UI.row(12)
	var no := Btn.make("Cancel", "", UI.RED, Vector2(230, 86), 30)
	no.pressed.connect(c.close)
	r.add_child(no)
	var ok := Btn.make("Load", "", UI.GREEN, Vector2(230, 86), 30)
	ok.pressed.connect(func():
		if G.import_code(t.text):
			get_tree().reload_current_scene()
		else:
			Sfx.play("ui_error", -4)
			toast("That code doesn't work", "close"))
	r.add_child(ok)
	c.body.add_child(r)
