class_name Studio
extends RefCounted
## Sky, sun and ground light shared by every 3D view.

static func environment(sky_top := Color("#5fb4f0"), sky_low := Color("#d9f3ff")) -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = sky_low.lerp(sky_top, .35)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#a9b8ee")
	e.ambient_light_energy = .58
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	return e


static func sun(shadows := true) -> DirectionalLight3D:
	var s := DirectionalLight3D.new()
	s.light_color = Color("#fff0d2")
	s.light_energy = .82
	s.rotation_degrees = Vector3(-50, 38, 0)
	s.shadow_enabled = shadows
	s.shadow_opacity = .62
	s.shadow_blur = .8
	s.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	s.directional_shadow_max_distance = 60
	return s


static func build(root: Node, shadows := true) -> void:
	var we := WorldEnvironment.new()
	we.environment = environment()
	root.add_child(we)
	root.add_child(sun(shadows))
	var g := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 4
	c.bottom_radius = 4
	c.height = .1
	c.radial_segments = 40
	g.mesh = c
	g.position.y = -.05
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#8fd46a")
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	g.material_override = m
	root.add_child(g)
