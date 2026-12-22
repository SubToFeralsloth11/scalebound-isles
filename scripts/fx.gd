class_name FX
extends RefCounted
## Small 3D effects: hearts, sparkles, bubbles, dust, breath streams.

static var _quad: QuadMesh
static var _mats := {}
static var _dot: GradientTexture2D


static func dot() -> Texture2D:
	if not _dot:
		var g := Gradient.new()
		g.set_color(0, Color.WHITE)
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(.55, Color(1, 1, 1, .85))
		_dot = GradientTexture2D.new()
		_dot.gradient = g
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(.5, .5)
		_dot.fill_to = Vector2(1, .5)
		_dot.width = 48
		_dot.height = 48
	return _dot


static func _mat(key: String, tex: Texture2D, add: bool) -> StandardMaterial3D:
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = tex
		m.no_depth_test = key.begins_with("i_")
		if add:
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_mats[key] = m
	return _mats[key]


static func burst(parent: Node, pos: Vector3, opt: Dictionary) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	if not _quad:
		_quad = QuadMesh.new()
	p.mesh = _quad
	var ic: String = opt.get("icon", "")
	p.material_override = _mat("i_" + ic, UI.tex(ic), false) if ic != "" else _mat("dot" + str(opt.get("add", false)), dot(), opt.get("add", false))
	p.amount = opt.get("n", 8)
	p.lifetime = opt.get("life", .9)
	p.one_shot = not opt.get("stream", false)
	p.explosiveness = opt.get("explode", .9)
	p.direction = opt.get("dir", Vector3.UP)
	p.spread = opt.get("spread", 60.0)
	p.initial_velocity_min = opt.get("speed", 2.0) * .6
	p.initial_velocity_max = opt.get("speed", 2.0)
	p.gravity = opt.get("gravity", Vector3(0, -2, 0))
	p.damping_min = opt.get("damp", 0.0)
	p.damping_max = opt.get("damp", 0.0)
	var s: float = opt.get("size", .25)
	p.scale_amount_min = s * .6
	p.scale_amount_max = s
	var c := Curve.new()
	c.add_point(Vector2(0, .3))
	c.add_point(Vector2(.18, 1))
	c.add_point(Vector2(.7, .8))
	c.add_point(Vector2(1, 0))
	p.scale_amount_curve = c
	p.color = opt.get("color", Color.WHITE)
	if opt.has("color2"):
		var g := Gradient.new()
		g.set_color(0, opt.color)
		g.set_color(1, opt.color2)
		p.color = Color.WHITE
		p.color_ramp = g
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = opt.get("radius", .15)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	if p.one_shot:
		p.finished.connect(p.queue_free)
	return p


static func hearts(parent: Node, pos: Vector3, n := 5) -> void:
	burst(parent, pos, {"icon": "heart", "n": n, "speed": 1.5, "gravity": Vector3(0, .7, 0), "size": .34, "life": 1.2, "spread": 40.0, "radius": .3, "explode": .6})


static func sparkle(parent: Node, pos: Vector3, col := Color("#fff3a8"), n := 10, size := .22) -> void:
	burst(parent, pos, {"n": n, "speed": 2.6, "gravity": Vector3(0, -1.5, 0), "size": size, "color": col, "add": true, "spread": 180.0, "damp": 1.5})


static func dust(parent: Node, pos: Vector3, n := 6) -> void:
	burst(parent, pos, {"n": n, "speed": 1.4, "gravity": Vector3(0, .3, 0), "size": .42, "color": Color("#f4ecd0", .75), "spread": 80.0, "damp": 2.0, "life": .6})


static func bubbles(parent: Node, pos: Vector3, n := 6) -> void:
	burst(parent, pos, {"n": n, "speed": 1.0, "gravity": Vector3(0, .9, 0), "size": .26, "color": Color("#eafcff", .92), "spread": 70.0, "life": 1.1, "radius": .25})


static func drops(parent: Node, pos: Vector3, n := 14) -> void:
	burst(parent, pos, {"n": n, "speed": 4.0, "gravity": Vector3(0, -9, 0), "size": .15, "color": Color("#8fe0ff"), "spread": 80.0, "life": .8, "radius": .4})


## A ring spreading over water.
static func ripple(parent: Node3D, pos: Vector3, size := .8, time := .8) -> void:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = .86
	t.outer_radius = 1.0
	t.rings = 24
	t.ring_segments = 3
	m.mesh = t
	var mt := StandardMaterial3D.new()
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.albedo_color = Color(1, 1, 1, .75)
	m.material_override = mt
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = pos
	m.scale = Vector3(.08, .02, .08)
	parent.add_child(m)
	var tw := m.create_tween().set_parallel()
	tw.tween_property(m, "scale", Vector3(size, .02, size), time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mt, "albedo_color:a", 0.0, time)
	tw.chain().tween_callback(m.queue_free)


static func notes(parent: Node, pos: Vector3, ic: String, n := 3) -> void:
	burst(parent, pos, {"icon": ic, "n": n, "speed": 1.0, "gravity": Vector3(0, .5, 0), "size": .32, "life": 1.3, "spread": 30.0, "explode": .3})
