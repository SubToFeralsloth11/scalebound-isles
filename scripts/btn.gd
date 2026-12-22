class_name Btn
extends Button
## Chunky mobile button: coloured face, darker lip, icon and label, squash on press.

var icon_rect: TextureRect
var label: Label
var face := Color.WHITE
var sound := "ui_tap"
var _badge: Control
var _tw: Tween


static func make(txt: String, ic := "", col := UI.GREEN, size := Vector2(200, 84), font := 30, vertical := false) -> Btn:
	var b := Btn.new()
	b.custom_minimum_size = size
	b.focus_mode = Control.FOCUS_NONE
	b.set_color(col, mini(26, int(size.y * .32)))
	var box: BoxContainer = VBoxContainer.new() if vertical else HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", -4 if vertical else 8)
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_bottom = -8
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	if ic != "":
		b.icon_rect = UI.icon(ic, size.y * (.52 if vertical else .60) if txt != "" else size.y * .66)
		b.icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.icon_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		box.add_child(b.icon_rect)
	if txt != "":
		b.label = UI.text(txt, font, Color.WHITE, true)
		b.label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		box.add_child(b.label)
	b.button_down.connect(b._down)
	b.button_up.connect(b._up)
	b.resized.connect(func(): b.pivot_offset = b.size / 2)
	return b


func set_color(col: Color, r := 24) -> void:
	face = col
	add_theme_stylebox_override("normal", UI.box(col, r, 9))
	add_theme_stylebox_override("hover", UI.box(col.lightened(.05), r, 9))
	add_theme_stylebox_override("pressed", UI.box(col.darkened(.08), r, 4))
	add_theme_stylebox_override("disabled", UI.box(Color("#a7a9c4"), r, 9))


func set_text2(t: String) -> void:
	if label:
		label.text = t


func badge(on: bool, txt := "!") -> void:
	if on and not _badge:
		_badge = PanelContainer.new()
		_badge.add_theme_stylebox_override("panel", UI.box(UI.RED, 18, 0, 3, Color.WHITE))
		_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_badge.custom_minimum_size = Vector2(36, 36)
		var l := UI.text(txt, 22, Color.WHITE)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_badge.add_child(l)
		add_child(_badge)
		_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_badge.offset_left = -32
		_badge.offset_right = 6
		_badge.offset_top = -10
		_badge.offset_bottom = 28
		var tw := _badge.create_tween().set_loops()
		_badge.pivot_offset = Vector2(18, 18)
		tw.tween_property(_badge, "scale", Vector2.ONE * 1.15, .4).set_trans(Tween.TRANS_SINE)
		tw.tween_property(_badge, "scale", Vector2.ONE, .4).set_trans(Tween.TRANS_SINE)
	elif _badge:
		if not on:
			_badge.queue_free()
			_badge = null
		else:
			(_badge.get_child(0) as Label).text = txt


func _down() -> void:
	Sfx.play(sound, -6)
	Sfx.buzz(8)
	_go(Vector2(.93, .90), .06)


func _up() -> void:
	_go(Vector2.ONE, .32)


func _go(s: Vector2, t: float) -> void:
	if _tw:
		_tw.kill()
	_tw = create_tween().set_trans(Tween.TRANS_BACK if s == Vector2.ONE else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tw.tween_property(self, "scale", s, t)
