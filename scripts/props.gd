class_name Props
extends RefCounted
## Named low-poly props from props.glb, all drawn with one shared material.

static var _meshes := {}
static var mat: ShaderMaterial


static func _load() -> void:
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/world.gdshader")
	var s: Node = (load("res://assets/models/props.glb") as PackedScene).instantiate()
	for m in s.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(m.name)] = (m as MeshInstance3D).mesh
	s.free()


static func mesh(n: String) -> Mesh:
	if _meshes.is_empty():
		_load()
	return _meshes[n]


static func has(n: String) -> bool:
	if _meshes.is_empty():
		_load()
	return _meshes.has(n)


static func make(n: String, shadow := true) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh(n)
	m.material_override = mat
	if not shadow:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return m


static func put(parent: Node3D, n: String, pos: Vector3, yaw := 0.0, s := 1.0, shadow := true) -> MeshInstance3D:
	var m := make(n, shadow)
	m.position = pos
	m.rotation.y = yaw
	m.scale = Vector3.ONE * s
	parent.add_child(m)
	return m


## The plain white fish, dyed for one species.
static func fish(id: String) -> MeshInstance3D:
	var m := make("fish_white", false)
	var mt := ShaderMaterial.new()
	mt.shader = mat.shader
	mt.set_shader_parameter("dye", Data.FISH[id].col)
	m.material_override = mt
	return m


## Many copies in one draw call.
static func scatter(parent: Node3D, n: String, xforms: Array, shadow := false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh(n)
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Radius of an island's walkable top in direction a.
static func isle_edge(info: Dictionary, a: float) -> float:
	return float(info.r) * (1.0 + .07 * sin(2.0 * a + info.ph[0]) + .05 * sin(3.0 * a + info.ph[1]) + .035 * sin(5.0 * a + info.ph[2]))
