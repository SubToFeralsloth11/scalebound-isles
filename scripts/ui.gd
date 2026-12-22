class_name UI
extends RefCounted
## Look and helpers for the whole interface.

const INK := Color("#33295c")
const CREAM := Color("#fff6e4")
const SAND := Color("#f3e2c4")
const GREEN := Color("#57c84d")
const BLUE := Color("#4b8dff")
const ORANGE := Color("#ff9a34")
const PINK := Color("#ff6f9c")
const RED := Color("#ff5564")
const PURPLE := Color("#8b63f0")
const NIGHT := Color("#2c2560")

static var _font: FontVariation
static var _heavy: FontVariation
static var _icons := {}
static var _faces := {}


static func font(heavy := true) -> Font:
	if not _font:
		var base: Font = load("res://assets/fonts/Nunito.ttf")
		var wg := TextServerManager.get_primary_interface().name_to_tag("wght")
		_font = FontVariation.new()
		_font.base_font = base
		_font.variation_opentype = {wg: 800}
		_heavy = FontVariation.new()
		_heavy.base_font = base
		_heavy.variation_opentype = {wg: 1000}
	return _heavy if heavy else _font


static func box(col: Color, r := 24, lip := 0, border := 0, bcol := Color.TRANSPARENT, pad := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(r)
	s.corner_detail = 10
	if lip > 0:
		s.border_width_bottom = lip
		s.border_color = Color.from_hsv(col.h, minf(1.0, col.s * 1.1), col.v * .72, col.a)
	if border > 0:
		s.set_border_width_all(border)
		s.border_color = bcol
	s.set_content_margin_all(pad)
	return s


static func text(t: String, size := 28, col := INK, outline := false, heavy := true) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", font(heavy))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if outline:
		l.add_theme_color_override("font_outline_color", Color(INK, .85))
		l.add_theme_constant_override("outline_size", maxi(6, int(size * .28)))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func para(t: String, size := 26, col := INK, width := 0.0) -> Label:
	var l := text(t, size, col, false, false)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if width > 0:
		l.custom_minimum_size.x = width
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func tex(n: String) -> Texture2D:
	if not _icons.has(n):
		_icons[n] = load("res://assets/icons/%s.svg" % n)
	return _icons[n]


static func face(breed: String) -> Texture2D:
	if not _faces.has(breed):
		_faces[breed] = load("res://assets/portraits/%s.png" % breed)
	return _faces[breed]


static func icon(n: String, size := 48.0) -> TextureRect:
	return picture(tex(n), size)


static func picture(t: Texture2D, size := 48.0) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(size, size)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func panel(col := CREAM, r := 28, pad := 18, lip := 0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(col, r, lip, 0, Color.TRANSPARENT, pad))
	return p


static func row(sep := 12, center := true) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	if center:
		h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	return h


static func col(sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	return v


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func bar(col_: Color, h := 24, w := 160.0) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(w, h)
	b.max_value = 1.0
	b.step = 0.001
	b.add_theme_stylebox_override("background", box(Color(INK, .22), h / 2))
	var f := box(col_, h / 2)
	f.border_width_top = maxi(3, h / 5)
	f.border_color = col_.lightened(.35)
	b.add_theme_stylebox_override("fill", f)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


static func stars(n: int, size := 26.0, total := 5) -> HBoxContainer:
	var h := row(-2, false)
	for i in total:
		h.add_child(icon("star" if i < n else "star_off", size))
	return h


static func chip(txt: String, col_: Color, ic := "", size := 22) -> PanelContainer:
	var p := PanelContainer.new()
	var s := box(col_, 18)
	s.content_margin_left = 12
	s.content_margin_right = 14
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", s)
	var h := row(6)
	if ic != "":
		h.add_child(icon(ic, size * 1.35))
	h.add_child(text(txt, size, Color.WHITE))
	p.add_child(h)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func pop(c: Control, from := .6, delay := 0.0) -> void:
	c.scale = Vector2.ONE * from
	c.modulate.a = 0.0
	var tw := c.create_tween()
	tw.tween_interval(maxf(.001, delay))
	tw.tween_callback(func(): c.pivot_offset = c.size / 2)
	tw.set_parallel()
	tw.tween_property(c, "scale", Vector2.ONE, .38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, .14)


## Bottom sheet with a header, a close button and a scrolling body. Returns {root, body, close, title}.
static func sheet(parent: Node, title: String, ic: String, color: Color, height := .74, scroll := true) -> Dictionary:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(.10, .07, .24, .62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(dim)
	var card := PanelContainer.new()
	var st := box(CREAM, 40, 0, 6, color)
	st.corner_radius_bottom_left = 0
	st.corner_radius_bottom_right = 0
	st.border_width_bottom = 0
	st.content_margin_left = 22
	st.content_margin_right = 22
	st.content_margin_top = 14
	st.content_margin_bottom = 20
	card.add_theme_stylebox_override("panel", st)
	root.add_child(card)
	var v := col(12)
	card.add_child(v)
	var head := row(12)
	head.add_child(icon(ic, 60))
	var tl := text(title, 40)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tl)
	var x := Btn.make("", "close", RED, Vector2(76, 76))
	x.sound = "ui_back"
	head.add_child(x)
	v.add_child(head)
	var body := col(14)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if scroll:
		var sc := ScrollContainer.new()
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		sc.scroll_deadzone = 14
		sc.add_child(body)
		v.add_child(sc)
	else:
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(body)
	var fit := func():
		var vs := root.size
		var w := minf(vs.x, 760.0)
		var h := vs.y * height
		card.size = Vector2(w, h)
		card.position = Vector2((vs.x - w) / 2, vs.y - h)
	fit.call_deferred()
	root.resized.connect(fit)
	var closing := [false]
	var close := func():
		if closing[0]:
			return
		closing[0] = true
		Sfx.play("ui_close", -8)
		var tw := root.create_tween().set_parallel()
		tw.tween_property(card, "position:y", root.size.y + 30, .20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(dim, "modulate:a", 0.0, .20)
		tw.chain().tween_callback(root.queue_free)
	x.pressed.connect(close)
	dim.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseButton and e.pressed:
			close.call())
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	Sfx.play("ui_open", -8)
	dim.modulate.a = 0.0
	card.modulate.a = 0.0
	(func():
		var y := card.position.y
		card.position.y = y + 420
		card.modulate.a = 1.0
		var tw := root.create_tween().set_parallel()
		tw.tween_property(dim, "modulate:a", 1.0, .2)
		tw.tween_property(card, "position:y", y, .36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)).call_deferred()
	return {"root": root, "body": body, "close": close, "title": tl, "card": card}


## Centered pop-up card for big moments. Returns {root, body, close}.
static func card(parent: Node, color: Color, width := 620.0) -> Dictionary:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(.10, .07, .24, .66)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(CREAM, 44, 0, 7, color, 28))
	p.custom_minimum_size.x = width
	c.add_child(p)
	var v := col(14)
	p.add_child(v)
	pop(p, .5)
	var close := func():
		var tw := root.create_tween()
		tw.tween_property(root, "modulate:a", 0.0, .16)
		tw.tween_callback(root.queue_free)
	return {"root": root, "body": v, "close": close, "panel": p}


static func cost_row(cost: Dictionary, size := 26) -> HBoxContainer:
	var h := row(10)
	var have := {"scales": G.scales, "wood": G.wood, "crystal": G.crystal}
	for k in ["scales", "wood", "crystal"]:
		var n := int(cost.get(k, 0))
		if n > 0:
			var c := row(3)
			c.add_child(icon("scale" if k == "scales" else k, size * 1.35))
			c.add_child(text(str(n), size, Color.WHITE if have[k] >= n else Color("#ffc4c4"), true))
			h.add_child(c)
	return h


## Button whose face shows a price.
static func buy_button(txt: String, cost: Dictionary, size := Vector2(230, 86), color := GREEN) -> Btn:
	var b := Btn.make("", "", color if G.can_pay(cost) else Color("#a7a9c4"), size)
	var v: BoxContainer = b.get_child(0)
	var c := col(-6)
	c.alignment = BoxContainer.ALIGNMENT_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if txt != "":
		var l := text(txt, 24, Color.WHITE, true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		c.add_child(l)
	var cr := cost_row(cost, 24)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for q in cr.get_children():
		q.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(cr)
	v.add_child(c)
	return b


static func time(s: float) -> String:
	var n := int(ceil(s))
	if n >= 3600:
		return "%dh %02dm" % [n / 3600, n / 60 % 60]
	if n >= 60:
		return "%dm %02ds" % [n / 60, n % 60]
	return "%ds" % n


static func short(n: int) -> String:
	if n >= 1000000:
		return "%.1fM" % (n / 1000000.0)
	if n >= 10000:
		return "%.1fK" % (n / 1000.0)
	return str(n)


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()
