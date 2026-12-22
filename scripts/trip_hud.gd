class_name TripHud
extends Hud
## Flying controls and HUD. Lower left: floating stick. Everywhere else: tap to grab, flick to dive,
## hold and drag to paint a line of breath.

var trip: Trip
var _hearts: HBoxContainer
var _bag: Control
var _bag_lbl: Label
var _breath: ProgressBar
var _swap: VBoxContainer
var _alarm: Control
var _alarm_bar: ProgressBar
var _arrow: Control
var _ring: ProgressBar
var _raid: Label
var _stick_id := -1
var _stick_from := Vector2.ZERO
var _stick_now := Vector2.ZERO
var _pad: Control
var _g := {}
var _fade: ColorRect
var _red: ColorRect
var _tips: Control
var _step := -1
var _banner: Control
var _step_t := 0.0


func _ready() -> void:
	super()
	_toasts.offset_top = 340
	_red = ColorRect.new()
	_red.color = Color(1, .1, .2, .45)
	_red.set_anchors_preset(Control.PRESET_FULL_RECT)
	_red.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_red.modulate.a = 0.0
	root.add_child(_red)
	_hearts = UI.row(0, false)
	top.add_child(_hearts)
	top.add_child(UI.spacer())
	if trip.mode == "trip":
		var p := UI.panel(Color(UI.NIGHT, .85), 26, 6)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var h := UI.row(8)
		_bag = UI.icon("bag", 58)
		_bag.pivot_offset = Vector2(29, 29)
		h.add_child(_bag)
		_bag_lbl = UI.text("0/0", 32, Color.WHITE)
		h.add_child(_bag_lbl)
		p.add_child(h)
		top.add_child(p)
	else:
		_raid = UI.text("", 32, Color.WHITE, true)
		top.add_child(_raid)
	_alarm = Control.new()
	_alarm.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alarm.offset_left = -190
	_alarm.offset_right = 190
	_alarm.offset_top = 104
	_alarm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_alarm)
	var ap := UI.panel(Color(UI.NIGHT, .85), 24, 8)
	ap.custom_minimum_size.x = 380
	ap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ah := UI.row(8)
	ah.add_child(UI.icon("horn", 48))
	_alarm_bar = UI.bar(UI.RED, 24, 290)
	_alarm_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ah.add_child(_alarm_bar)
	ap.add_child(ah)
	_alarm.add_child(ap)
	_alarm.visible = false
	_pad = Control.new()
	_pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad.draw.connect(_draw_pad)
	root.add_child(_pad)
	_swap = UI.col(10)
	_swap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_swap.offset_right = -16
	_swap.offset_bottom = -30
	_swap.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_swap.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_swap)
	_ring = UI.bar(Color("#7df3ff"), 26, 260)
	_ring.set_anchors_preset(Control.PRESET_CENTER)
	_ring.position += Vector2(0, 120)
	_ring.visible = false
	root.add_child(_ring)
	_fade = ColorRect.new()
	_fade.color = UI.NIGHT
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_fade)
	create_tween().tween_property(_fade, "modulate:a", 0.0, .5)
	refresh()
	if trip.mode == "trip" and G.trips < 2:
		_tutorial()


## Coaching, one move at a time. Each tip leaves once you have done it.
func _tutorial() -> void:
	_step = 0
	_tip()


func _tip() -> void:
	if _tips:
		var old := _tips
		var tw := old.create_tween()
		tw.tween_property(old, "modulate:a", 0.0, .2)
		tw.tween_callback(old.queue_free)
		_tips = null
	var steps := [["hand", "Drag here to fly"], ["scale", "Tap the scales to grab them"], ["swap", "Flick up here to dive"],
		[trip.element(), "Hold, then drag to paint your breath"], ["home", "Fill your bag, then fly back to the ring"]]
	if _step >= steps.size():
		_step = -1
		return
	_step_t = 0.0
	var p := UI.panel(Color(UI.CREAM, .97), 28, 12)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_bottom = -440
	var h := UI.row(12, false)
	h.add_child(UI.icon(steps[_step][0], 60))
	h.add_child(UI.text(steps[_step][1], 30))
	p.add_child(h)
	root.add_child(p)
	_tips = p
	UI.pop(p, .6)


func _coach(dt: float) -> void:
	_step_t += dt
	if _step_t < .8 or trip.over:
		return
	var done := false
	match _step:
		0: done = trip.vel.length() > 3.0 and _step_t > 1.4
		1: done = not trip.bag.is_empty()
		2: done = trip._dash > 0.0
		3: done = not trip.patches.is_empty()
		4: done = _step_t > 6.0
	if done:
		if _step < 4:
			Sfx.play("ui_tap", -4, 1.3)
		_step += 1
		_tip()


func refresh() -> void:
	UI.clear(_hearts)
	for i in trip.max_hearts:
		var h := UI.icon("heart", 58)
		if i >= trip.hearts:
			h.modulate = Color(.25, .2, .4, .7)
		_hearts.add_child(h)
	if _bag_lbl:
		_bag_lbl.text = "%d/%d" % [trip.bag_n, trip.bag_max]
	UI.clear(_swap)
	for i in trip.squad.size():
		var d: Dictionary = trip.squad[i]
		var on := i == trip.cur
		var el: String = Data.by_id[d.breed].element
		var s := 128.0 if on else 104.0
		var b := Btn.make("", "", Data.ELEMENTS[el].col if on else Color(Data.ELEMENTS[el].col.darkened(.35), .92), Vector2(s, s))
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
		var f := UI.picture(UI.face(d.breed), s - 10)
		f.position = Vector2(5, 0)
		f.size = Vector2(s - 10, s - 12)
		b.add_child(f)
		var e := UI.icon(el, 40)
		e.position = Vector2(-6, -6)
		e.size = Vector2(40, 40)
		b.add_child(e)
		b.button_down.connect(trip.swap.bind(i))
		_swap.add_child(b)
	_breath = UI.bar(Data.ELEMENTS[trip.element()].col, 24, 128)
	_swap.add_child(_breath)


func _process(dt: float) -> void:
	super(dt)
	if is_instance_valid(_breath):
		_breath.value = trip.breath
	if is_instance_valid(trip.cam):
		_pad.queue_redraw()
	if _step >= 0:
		_coach(dt)


func hurt() -> void:
	refresh()
	_red.modulate.a = 1.0
	_red.create_tween().tween_property(_red, "modulate:a", 0.0, .5)


func alarm(v: float) -> void:
	_alarm.visible = v >= 0.0
	if v >= 0.0:
		_alarm_bar.value = v
		if v >= 1.0:
			_alarm.modulate = Color.WHITE.lerp(Color(1, .5, .5), .5 + .5 * sin(Time.get_ticks_msec() * .015))


func ring(v: float) -> void:
	_ring.visible = v > 0.02
	_ring.value = v


func raid(left: int, saved: int) -> void:
	_raid.text = "Raiders left: %d" % left


func collect(ic: String, n: int, at: Vector2) -> void:
	fly(ic, at, _bag if _bag else _hearts, mini(6, 1 + n / 4), func():
		if _bag:
			var tw := _bag.create_tween()
			tw.tween_property(_bag, "scale", Vector2.ONE * 1.3, .07)
			tw.tween_property(_bag, "scale", Vector2.ONE, .2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	float_text("+%d" % n, at + Vector2(randf_range(-40, 40), randf_range(-30, 10)), Color("#ffe07a") if ic == "scale" else Color.WHITE)
	refresh()


func banner(title: String, sub: String, ic: String, col: Color, danger := 0) -> void:
	var p := UI.panel(col, 34, 16, 9)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.set_anchors_preset(Control.PRESET_CENTER_TOP)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.offset_top = 172
	if is_instance_valid(_banner):
		_banner.queue_free()
	_banner = p
	UI.clear(_toasts)
	var h := UI.row(14)
	h.add_child(UI.icon(ic, 82))
	var v := UI.col(0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(UI.text(title, 42, Color.WHITE, true))
	if danger > 0:
		var power := 0
		for d in trip.squad:
			power += G.power_of(d)
		var need := danger * 18
		var r := UI.row(4, false)
		r.add_child(UI.text("Danger ", 26, Color.WHITE))
		for i in 3:
			r.add_child(UI.icon("star" if i < danger else "star_off", 34))
		v.add_child(r)
		v.add_child(UI.text("Your squad is ready" if power >= need else "Careful, they are stronger than you", 23, Color.WHITE))
	if sub != "":
		v.add_child(UI.text(sub, 26, Color.WHITE))
	h.add_child(v)
	p.add_child(h)
	root.add_child(p)
	UI.pop(p, .4)
	var tw := p.create_tween()
	tw.tween_interval(2.4)
	tw.tween_property(p, "modulate:a", 0.0, .3)
	tw.tween_callback(p.queue_free)


func fade_out(delay: float) -> void:
	_fade.move_to_front()
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_property(_fade, "modulate:a", 1.0, .5)


# --- touch --------------------------------------------------------------------------------------------

func _unhandled_input(e: InputEvent) -> void:
	var vs := root.size
	if e is InputEventScreenTouch:
		if e.pressed:
			if _stick_id < 0 and e.position.x < vs.x * .56 and e.position.y > vs.y * .52:
				_stick_id = e.index
				_stick_from = e.position
				_stick_now = e.position
			else:
				_g[e.index] = {"from": e.position, "t": Time.get_ticks_msec(), "pts": [e.position], "paint": false, "last": e.position}
		elif e.index == _stick_id:
			_stick_id = -1
			trip.stick = Vector2.ZERO
			if _stick_from.distance_to(_stick_now) < 14.0:
				trip.tap_at(e.position)
		elif _g.has(e.index):
			var g: Dictionary = _g[e.index]
			_g.erase(e.index)
			var ms: int = Time.get_ticks_msec() - int(g.t)
			var way: Vector2 = e.position - g.from
			if g.paint:
				trip.paint_end()
			elif way.length() > 46.0:
				trip.dive(way.normalized())
			elif ms < 420:
				trip.tap_at(e.position)
	elif e is InputEventScreenDrag:
		if e.index == _stick_id:
			_stick_now = e.position
			var d := _stick_now - _stick_from
			if d.length() > 92.0:
				_stick_from = _stick_now - d.normalized() * 92.0
				d = d.normalized() * 92.0
			trip.stick = d / 92.0 if d.length() > 10.0 else Vector2.ZERO
		elif _g.has(e.index):
			var g: Dictionary = _g[e.index]
			g.last = e.position
			if g.paint:
				trip.paint(trip.ground(e.position))
			else:
				g.pts.append(e.position)
				if Time.get_ticks_msec() - int(g.t) > 170 and g.from.distance_to(e.position) > 14.0:
					g.paint = true
					trip.paint_end()
					for p in g.pts:
						trip.paint(trip.ground(p))
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode in [KEY_1, KEY_2, KEY_3]:
			trip.swap(e.keycode - KEY_1)
		elif e.keycode == KEY_SPACE:
			trip.dive(Vector2(sin(trip.yaw), cos(trip.yaw)))


func _draw_pad() -> void:
	var vs := root.size
	if trip.over:
		return
	var c := _stick_from
	var k := _stick_now
	var a := .85
	if _stick_id < 0:
		c = Vector2(minf(170, vs.x * .24), vs.y - 190)
		k = c
		a = .45
	_pad.draw_circle(c, 98, Color(UI.NIGHT, .38 * a))
	_pad.draw_arc(c, 98, 0, TAU, 48, Color(1, 1, 1, .55 * a), 6, true)
	var kn := c + (k - c).limit_length(92)
	_pad.draw_circle(kn, 46, Color(1, 1, 1, .88 * a))
	_pad.draw_circle(kn, 36, Color(Data.ELEMENTS[trip.element()].col, .9 * a))
	if trip.mode == "trip":
		_marker(Vector3.ZERO, Color("#7df3ff"), "home", vs)
		for m in trip.camps:
			if not m.seen and trip.body.position.distance_to(m.pos) < 70.0:
				_marker(m.pos, UI.ORANGE, "danger", vs)
				break
	else:
		for r in trip.raiders:
			if r.state in ["in", "grab", "flee"]:
				_marker(r.rig.position, UI.RED, "crate" if r.sack else "danger", vs)


## Arrow on the edge of the screen pointing at something out of view.
func _marker(at: Vector3, col: Color, ic: String, vs: Vector2) -> void:
	var lo := Vector2(66, 250)
	var hi := Vector2(vs.x - 66, vs.y - 330)
	var away := at - trip.body.position
	if away.z < 12.0:
		var p := trip.cam.unproject_position(at)
		if p.x > lo.x and p.x < hi.x and p.y > lo.y and p.y < hi.y:
			return
	if Vector2(away.x, away.z).length() < 9.0:
		return
	var n := Vector2(away.x, away.z).normalized()
	var mid := trip.cam.unproject_position(trip.body.position).clamp(lo, hi)
	var sx := ((hi.x if n.x > 0 else lo.x) - mid.x) / n.x if absf(n.x) > .001 else 1e6
	var sy := ((hi.y if n.y > 0 else lo.y) - mid.y) / n.y if absf(n.y) > .001 else 1e6
	var q := mid + n * minf(sx, sy)
	var t := Vector2(-n.y, n.x)
	_pad.draw_colored_polygon(PackedVector2Array([q + n * 58, q + n * 26 + t * 26, q + n * 26 - t * 26]), col)
	_pad.draw_circle(q, 38, Color(UI.NIGHT, .9))
	_pad.draw_arc(q, 38, 0, TAU, 32, col, 6, true)
	_pad.draw_texture_rect(UI.tex(ic), Rect2(q - Vector2(25, 25), Vector2(50, 50)), false)
