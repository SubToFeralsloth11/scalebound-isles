class_name Hud
extends CanvasLayer
## Shared HUD: currency pills, toasts, flying rewards, screen fades.

var root: Control
var top: HBoxContainer
var pills := {}
var _shown := {}
var _toasts: VBoxContainer


func _ready() -> void:
	layer = 5
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	top = UI.row(8, false)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 14
	top.offset_right = -14
	top.offset_top = 16
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	_toasts = UI.col(8)
	_toasts.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toasts.offset_top = 190
	_toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toasts)
	G.toast.connect(toast)


func add_pill(key: String, ic: String, w := 146.0) -> void:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(w, 64)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := PanelContainer.new()
	var st := UI.box(Color(UI.NIGHT, .82), 24, 0, 3, Color(1, 1, 1, .16))
	st.content_margin_left = 44
	st.content_margin_right = 12
	p.add_theme_stylebox_override("panel", st)
	p.position = Vector2(16, 9)
	p.size = Vector2(w - 16, 46)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UI.text("0", 27, Color.WHITE)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	wrap.add_child(p)
	var i := UI.icon(ic, 60)
	i.position = Vector2(0, 2)
	i.size = Vector2(60, 60)
	i.pivot_offset = Vector2(30, 30)
	wrap.add_child(i)
	top.add_child(wrap)
	pills[key] = {"label": l, "icon": i, "wrap": wrap}
	_shown[key] = float(G.get(key))


func _process(dt: float) -> void:
	for k in pills:
		var want := float(G.get(k))
		if absf(_shown[k] - want) > .01:
			_shown[k] = move_toward(_shown[k], want, maxf(12.0, absf(want - _shown[k]) * 6.0) * dt)
		pills[k].label.text = UI.short(int(round(_shown[k])))


func bump(key: String) -> void:
	if pills.has(key):
		var i: Control = pills[key].icon
		var tw := i.create_tween()
		tw.tween_property(i, "scale", Vector2.ONE * 1.35, .07)
		tw.tween_property(i, "scale", Vector2.ONE, .25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Icons burst out from a screen point, then stream into a pill or any control.
func fly(ic: String, from: Vector2, to: Control, n := 6, done := Callable()) -> void:
	n = clampi(n, 1, 12)
	for i in n:
		var t := UI.icon(ic, 54)
		t.size = Vector2(54, 54)
		t.pivot_offset = Vector2(27, 27)
		t.position = from - Vector2(27, 27)
		t.scale = Vector2.ONE * .3
		root.add_child(t)
		var mid := from + Vector2.from_angle(randf() * TAU) * randf_range(30, 110) - Vector2(27, 27)
		var tw := t.create_tween()
		tw.tween_interval(i * .025 + .001)
		tw.tween_property(t, "position", mid, .24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(t, "scale", Vector2.ONE, .24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var last := i == n - 1
		tw.tween_callback(func():
			var end := to.get_global_rect().get_center() - Vector2(27, 27) if is_instance_valid(to) else mid
			var t2 := t.create_tween()
			t2.tween_property(t, "position", end, .36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			t2.parallel().tween_property(t, "scale", Vector2.ONE * .55, .36)
			t2.tween_callback(func():
				t.queue_free()
				Sfx.play("scales" if ic == "scale" else "ui_tap", -13, randf_range(1.0, 1.25))
				if last and done.is_valid():
					done.call()))


func gain(key: String, n: int, from: Vector2) -> void:
	if n <= 0:
		return
	G.gain(key, n)
	if pills.has(key):
		_shown[key] = minf(_shown[key], float(G.get(key)) - n)
		fly("scale" if key == "scales" else key, from, pills[key].icon, mini(10, 3 + n / 8), func(): bump(key))
	float_text("+%d" % n, from)


func float_text(t: String, at: Vector2, col := Color.WHITE, size := 40) -> void:
	var l := UI.text(t, size, col, true)
	root.add_child(l)
	l.position = at - Vector2(l.get_minimum_size().x / 2, 60)
	l.pivot_offset = l.get_minimum_size() / 2
	l.scale = Vector2.ONE * .4
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, .22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "position:y", l.position.y - 70, .9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, .25)
	tw.tween_callback(l.queue_free)


func toast(t: String, ic := "info") -> void:
	if not is_instance_valid(_toasts) or not visible:
		return
	while _toasts.get_child_count() > (0 if self is TripHud else 1):
		var o := _toasts.get_child(0)
		_toasts.remove_child(o)
		o.queue_free()
	var p := UI.panel(Color(UI.NIGHT, .93), 26, 12)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := UI.row(10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ic != "":
		h.add_child(UI.icon(ic, 46))
	var l := UI.text(t, 27, Color.WHITE)
	if UI.font().get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 27).x > 520:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 520
	h.add_child(l)
	p.add_child(h)
	_toasts.add_child(p)
	UI.pop(p, .7)
	var tw := p.create_tween()
	tw.tween_interval(2.3 + t.length() * .02)
	tw.tween_property(p, "modulate:a", 0.0, .3)
	tw.tween_callback(p.queue_free)
