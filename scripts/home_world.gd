class_name HomeWorld
extends Node3D
## The player's island: walled farm, barn, nests, pond, plots and crates. Also the arena for invasions.

const WALL := 14.0
const POND := Vector3(6.6, 0, -5.6)
const HIVE := Vector3(10.6, 0, -.2)
const TREE := Vector3(-10.0, 0, -6.9)
const NESTS := [Vector3(-7.6, 0, -4.6), Vector3(-10.6, 0, -1.2), Vector3(-4.6, 0, -8.6)]
const PLOTS := [Vector3(-8.6, 0, 4.2), Vector3(-6.4, 0, 4.2), Vector3(-8.6, 0, 6.4), Vector3(-6.4, 0, 6.4), Vector3(-4.2, 0, 4.2), Vector3(-4.2, 0, 6.4),
	Vector3(-6.4, 0, 8.6), Vector3(-4.2, 0, 8.6), Vector3(-10.8, 0, 4.2), Vector3(-10.4, 0, 6.4)]
const CRATES := [Vector3(7.2, 0, 4.0), Vector3(8.2, 0, 4.3), Vector3(7.7, .76, 4.1), Vector3(9.4, 0, 5.6), Vector3(6.6, 0, 6.6), Vector3(9.0, 0, 7.0),
	Vector3(10.2, 0, 3.0), Vector3(7.5, 0, 7.8), Vector3(9.9, .0, 7.0), Vector3(9.4, .76, 7.0)]

var obstacles: Array = [[Vector3(0, 0, -9.6), 3.0], [POND, 3.2], [HIVE, .8], [TREE, .8], [Vector3(-7.6, 0, -4.6), 1.5], [Vector3(-10.6, 0, -1.2), 1.4],
	[Vector3(-4.6, 0, -8.6), 1.4], [Vector3(-6.8, 0, 5.8), 3.6], [Vector3(8.4, 0, 5.4), 2.9], [Vector3(2.6, 0, -6.2), 1.0]]
var crops: Array = []
var nest_nodes: Array = []
var egg_nodes: Array = []
var plot_nodes: Array = []
var crate_nodes: Array = []
var gates: Array = []
var hive: Node3D
var tree: Node3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	Props.put(self, "isle_home", Vector3.ZERO, 0, 1.32)
	_walls()
	Props.put(self, "barn", Vector3(0, 0, -9.8), 0, 1.35)
	Props.put(self, "pond", POND, 0, 1.5)
	hive = Props.put(self, "hive", HIVE, -.5, 1.35)
	tree = Props.put(self, "nuttree", TREE, .4, 1.1)
	Props.put(self, "trough", Vector3(2.6, 0, -6.2), .1, 1.1)
	for q in [[Vector3(-2.6, 0, -8.0), .4], [Vector3(3.2, 0, -8.6), -.3]]:
		Props.put(self, "haybale", q[0], q[1])
	Props.put(self, "haybale", Vector3(3.9, 0, -8.0), 1.2, .9)
	for q in [Vector3(-3.6, 0, 11.4), Vector3(3.6, 0, 11.4), Vector3(-3.6, 0, -4.4), Vector3(5.4, 0, .6)]:
		Props.put(self, "lantern", q, _rng.randf() * 6, 1.2)
		var h := halo(Color("#ffd070"), 2.4, .5)
		h.position = q + Vector3(0, 1.5, 0)
		add_child(h)
	Props.put(self, "plaza", Vector3(0, 0, .5))
	for i in 5:
		Props.put(self, "path", Vector3(0, 0, 4.6 + i * 2.1), i * 1.3, .95)
	for i in 2:
		Props.put(self, "path", Vector3(0, 0, -4.0 - i * 2.0), i * 2.2 + .6, .95)
	_crates()
	_nature()
	refresh()
	for i in 10:
		var a := i * TAU / 10 + _rng.randf() * .4
		var c := Props.put(self, "cloud", Vector3(cos(a) * _rng.randf_range(34, 58), _rng.randf_range(-17, -9), sin(a) * _rng.randf_range(34, 58)), _rng.randf() * 6, _rng.randf_range(2.4, 4.2), false)
		var tw := c.create_tween().set_loops()
		var x := c.position.x
		tw.tween_property(c, "position:x", x + 5, _rng.randf_range(16, 26)).set_trans(Tween.TRANS_SINE)
		tw.tween_property(c, "position:x", x, _rng.randf_range(16, 26)).set_trans(Tween.TRANS_SINE)
	for q in [[Vector3(-44, -8, -52), .8, "isle_c"], [Vector3(42, -12, -64), 1.0, "isle_b"], [Vector3(52, -20, 10), .7, "isle_c"]]:
		Props.put(self, q[2], q[0], 1.0, q[1], false)
		for k in 4:
			Props.put(self, ["tree_0", "tree_1", "pine"][k % 3], q[0] + Vector3(_rng.randf_range(-5, 5), 0, _rng.randf_range(-5, 5)), 0, 1.6, false)


static func halo(col: Color, size: float, strength := .5) -> MeshInstance3D:
	var h := MeshInstance3D.new()
	h.mesh = QuadMesh.new()
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/halo.gdshader")
	m.set_shader_parameter("color", col)
	m.set_shader_parameter("strength", strength)
	h.material_override = m
	h.scale = Vector3.ONE * size
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return h


func _walls() -> void:
	var side := 2.0 * WALL * tan(PI / 8.0)
	for i in 8:
		var a := i * PI / 4.0
		var out := Vector3(sin(a), 0, cos(a))
		var along := Vector3(cos(a), 0, -sin(a))
		for k in 3:
			if i == 0 and k == 1:
				continue
			var p := out * WALL + along * (k - 1) * side / 3.0
			var w := Props.put(self, "wall", p, a)
			w.scale = Vector3(side / 9.0, 1.0, 1.0)
		var corner := out.rotated(Vector3.UP, PI / 8.0) * WALL / cos(PI / 8.0)
		Props.put(self, "tower", corner, a, 1.05)
		Props.put(self, "banner", corner, a + .6, 1.05, false)
	for s: float in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.position = Vector3(s * side / 6.0, 0, WALL)
		add_child(hinge)
		var g := Props.put(hinge, "gate_l", Vector3.ZERO, 0, 1.12)
		if s > 0:
			g.scale.x = -g.scale.x
		gates.append(hinge)


func open_gate(on := true) -> void:
	Sfx.play("gate_open", -4)
	for i in 2:
		var tw := create_tween()
		tw.tween_property(gates[i], "rotation:y", (1.9 if i == 0 else -1.9) if on else 0.0, .9).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _crates() -> void:
	for i in CRATES.size():
		var n: String = ["crate", "crate_open", "crate", "barrel", "crate", "crate_open", "barrel", "sack", "crate", "sack"][i]
		crate_nodes.append(Props.put(self, n, CRATES[i], _rng.randf_range(-.3, .3), 1.1))


func _nature() -> void:
	var isle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/isles.json"))["isle_home"]
	var groups := {"tree_0": [], "tree_1": [], "tree_2": [], "pine": [], "bush": [], "rock_a": []}
	for i in 46:
		var a := i * TAU / 46.0 + _rng.randf_range(-.05, .05)
		if absf(wrapf(a - PI / 2, -PI, PI)) < .34:
			continue
		var r := Props.isle_edge(isle, a) * 1.32
		var d := _rng.randf_range(17.4, maxf(17.6, r - 1.6))
		var keys: Array = groups.keys()
		var k: String = keys[[0, 0, 1, 2, 3, 3, 4, 4, 5][_rng.randi() % 9]]
		# keep the view from the front low
		if sin(a) > .35:
			k = "bush" if _rng.randf() < .6 else "rock_a"
		var s := _rng.randf_range(.85, 1.35)
		groups[k].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(cos(a) * d, 0, sin(a) * d)))
	for k in groups:
		if groups[k].size():
			Props.scatter(self, k, groups[k], true)
	for k in ["grass", "flower_0", "flower_1", "flower_2", "mushroom"]:
		var xs := []
		for i in {"grass": 150, "mushroom": 7}.get(k, 26):
			var a := _rng.randf() * TAU
			var d := sqrt(_rng.randf()) * 19.5
			var p := Vector3(cos(a) * d, 0, sin(a) * d)
			if blocked(p, .2) or absf(d - WALL) < 1.2 or absf(p.x) < 1.7 or p.length() < 3.6:
				continue
			xs.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(.9, 1.6)), p))
		Props.scatter(self, k, xs)


func blocked(p: Vector3, pad := 0.0) -> bool:
	for o in obstacles:
		if Vector2(p.x - o[0].x, p.z - o[0].z).length() < o[1] + pad:
			return true
	return false


## Random free spot inside the walls.
func spot(pad := .9) -> Vector3:
	for i in 40:
		var a := randf() * TAU
		var d := sqrt(randf()) * 11.0
		var p := Vector3(cos(a) * d, 0, sin(a) * d)
		if not blocked(p, pad):
			return p
	return Vector3(0, 0, 1)


func refresh() -> void:
	while plot_nodes.size() < G.plot_count():
		var i := plot_nodes.size()
		var n := Props.put(self, "plot", PLOTS[i])
		plot_nodes.append(n)
		crops.append(null)
	while nest_nodes.size() < G.nest_count():
		nest_nodes.append(Props.put(self, "nest", NESTS[nest_nodes.size()]))
		egg_nodes.append(null)
	for i in plot_nodes.size():
		update_plot(i)
	update_eggs()


func update_plot(i: int) -> void:
	var pr := G.plot_progress(i)
	var want := ""
	if pr >= 0.0:
		want = "sprout" if pr < .4 else "crop_" + String(G.plots[i].crop)
	var n = crops[i]
	if n and (n as Node).get_meta("k") != want:
		n.queue_free()
		n = null
		crops[i] = null
	if want != "" and not n:
		n = Props.put(self, want, PLOTS[i])
		n.set_meta("k", want)
		crops[i] = n
		n.scale = Vector3.ONE * .2
	if n:
		var s := lerpf(.7, 1.15, pr / .4) if pr < .4 else lerpf(.55, 1.0, (pr - .4) / .6)
		if pr >= 1.0:
			s = 1.0 + sin(Time.get_ticks_msec() * .005 + i) * .045
		n.scale = n.scale.lerp(Vector3(s, s, s), .18)


func update_eggs() -> void:
	for i in egg_nodes.size():
		var has := i < G.eggs.size()
		if egg_nodes[i] and (not has or egg_nodes[i].get_meta("egg") != G.eggs[i].baby.id):
			egg_nodes[i].queue_free()
			egg_nodes[i] = null
		if has and not egg_nodes[i]:
			var e := make_egg(G.eggs[i].breed)
			e.position = NESTS[i] + Vector3(0, .2, 0)
			e.set_meta("egg", G.eggs[i].baby.id)
			add_child(e)
			egg_nodes[i] = e
			e.scale = Vector3.ONE * .1
			e.create_tween().tween_property(e, "scale", Vector3.ONE * 1.5, .5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func make_egg(breed: String) -> Node3D:
	var root := Node3D.new()
	for q in [["egg", "body", .0], ["egg_spots", "glow", 1.0]]:
		var m := Props.make(q[0])
		var mt := ShaderMaterial.new()
		mt.shader = Props.mat.shader
		var c := Data.color(breed, q[1])
		mt.set_shader_parameter("tint", Color(c.lightened(.15) if q[0] == "egg" else c, .82))
		m.material_override = mt
		root.add_child(m)
	var h := halo(Data.color(breed, "glow"), 2.2, .45)
	h.position.y = .4
	root.add_child(h)
	return root
