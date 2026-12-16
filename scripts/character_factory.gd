class_name CharacterFactory
extends RefCounted
## Personajes low-poly articulados hechos con primitivas (sin assets externos).
## Opciones: hat, cap_color, glasses, teeth, cape, mask, hi_vis, hair_style, name_label

static func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, part_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	if part_name != "":
		mi.name = part_name
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

static func _capsule(radius: float, height: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = radius
	m.height = height
	m.radial_segments = 10
	m.rings = 5
	return m

static func _sphere(radius: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 14
	m.rings = 8
	return m

static func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m

static func build_person(shirt: Color, pants: Color, skin: Color, hair: Color, opts: Dictionary) -> Node3D:
	var root := Node3D.new()
	var shirt_mat := MaterialsFactory.solid(shirt, 0.85)
	var pants_mat := MaterialsFactory.solid(pants, 0.9)
	var skin_mat := MaterialsFactory.solid(skin, 0.65)
	var hair_mat := MaterialsFactory.solid(hair, 0.95)
	# Piernas con pivote en la cadera.
	for side in [-1.0, 1.0]:
		var leg := _part(root, _capsule(0.13, 0.85), pants_mat, Vector3(side * 0.16, 0.48, 0),
			"LegL" if side < 0 else "LegR")
		leg.position.y = 0.92
		var leg_mesh := leg
		leg_mesh.position = Vector3(side * 0.16, 0.92, 0)
		# Desplaza la malla hacia abajo usando un hijo visual.
		var visual := MeshInstance3D.new()
		visual.mesh = _capsule(0.13, 0.85)
		visual.material_override = pants_mat
		visual.position.y = -0.44
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		leg.add_child(visual)
		leg.mesh = null
		var shoe := MeshInstance3D.new()
		shoe.mesh = _box(Vector3(0.20, 0.11, 0.34))
		shoe.material_override = MaterialsFactory.solid(Color(0.14, 0.13, 0.14), 0.7)
		shoe.position = Vector3(0, -0.86, -0.05)
		leg.add_child(shoe)
	# Torso.
	var torso := _part(root, _capsule(0.30, 0.95), shirt_mat, Vector3(0, 1.32, 0), "Torso")
	torso.scale = Vector3(1.15, 1.0, 0.78)
	if opts.get("hi_vis", false):
		var vest := _part(root, _box(Vector3(0.66, 0.55, 0.50)),
			MaterialsFactory.solid(Color(0.95, 0.80, 0.10), 0.7, 0.0, 0.25), Vector3(0, 1.35, 0))
		vest.scale = Vector3(1, 1, 1)
	if opts.get("emblem", false):
		_part(root, _sphere(0.14), MaterialsFactory.solid(Color(0.98, 0.62, 0.30), 0.5, 0.0, 0.3),
			Vector3(0, 1.48, -0.26))
	# Brazos con pivote en el hombro.
	for side in [-1.0, 1.0]:
		var arm := MeshInstance3D.new()
		arm.name = "ArmL" if side < 0 else "ArmR"
		arm.position = Vector3(side * 0.42, 1.68, 0)
		root.add_child(arm)
		var visual := MeshInstance3D.new()
		visual.mesh = _capsule(0.105, 0.78)
		visual.material_override = shirt_mat
		visual.position.y = -0.34
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		arm.add_child(visual)
		var hand := MeshInstance3D.new()
		hand.mesh = _sphere(0.10)
		hand.material_override = skin_mat
		hand.position.y = -0.74
		arm.add_child(hand)
	# Cabeza, pelo, cara.
	_part(root, _sphere(0.27), skin_mat, Vector3(0, 2.02, 0), "Head")
	var hair_style: String = opts.get("hair_style", "short")
	if hair_style == "curly":
		for i in range(9):
			var a := float(i) / 9.0 * TAU
			_part(root, _sphere(0.13), hair_mat,
				Vector3(cos(a) * 0.19, 2.20 + 0.05 * sin(a * 3.0), sin(a) * 0.19))
		_part(root, _sphere(0.20), hair_mat, Vector3(0, 2.26, 0.03))
	elif hair_style != "bald":
		var cap_hair := _part(root, _sphere(0.285), hair_mat, Vector3(0, 2.09, 0.045))
		cap_hair.scale = Vector3(1, 0.82, 1)
	for side in [-1.0, 1.0]:
		_part(root, _sphere(0.035), MaterialsFactory.solid(Color(0.08, 0.06, 0.05), 0.35),
			Vector3(side * 0.10, 2.05, -0.245))
	_part(root, _sphere(0.045), skin_mat, Vector3(0, 1.97, -0.27))
	if opts.get("teeth", false):
		_part(root, _box(Vector3(0.16, 0.09, 0.03)), MaterialsFactory.solid(Color(0.98, 0.97, 0.92), 0.35),
			Vector3(0, 1.88, -0.255))
	if opts.get("glasses", false):
		var gm := MaterialsFactory.solid(Color(0.10, 0.10, 0.12), 0.35, 0.4)
		for side in [-1.0, 1.0]:
			var lens := _part(root, _box(Vector3(0.17, 0.15, 0.02)), gm, Vector3(side * 0.11, 2.06, -0.26))
			lens.material_override = MaterialsFactory.solid(Color(0.55, 0.75, 0.85, 0.55), 0.1, 0.6)
		_part(root, _box(Vector3(0.08, 0.025, 0.02)), gm, Vector3(0, 2.08, -0.26))
	if opts.get("mask", false):
		_part(root, _box(Vector3(0.46, 0.16, 0.06)), MaterialsFactory.solid(Color(0.75, 0.12, 0.14), 0.7),
			Vector3(0, 2.07, -0.22))
	if opts.get("hat", false):
		var hat_mat := MaterialsFactory.solid(opts.get("cap_color", Color(0.75, 0.15, 0.15)), 0.8)
		var dome := _part(root, _sphere(0.29), hat_mat, Vector3(0, 2.17, 0))
		dome.scale = Vector3(1, 0.62, 1)
		_part(root, _box(Vector3(0.34, 0.04, 0.30)), hat_mat, Vector3(0, 2.16, -0.34))
	if opts.get("cape", false):
		var cape := _part(root, _box(Vector3(0.72, 1.35, 0.05)),
			MaterialsFactory.solid(Color(0.78, 0.10, 0.14), 0.85), Vector3(0, 1.25, 0.34), "Cape")
		cape.rotation.x = 0.16
	if opts.has("name_label"):
		var l := Label3D.new()
		l.text = opts["name_label"]
		l.font_size = 72
		l.pixel_size = 0.006
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.modulate = Color(1, 0.98, 0.9)
		l.outline_size = 10
		l.outline_modulate = Color(0.1, 0.07, 0.04, 0.9)
		l.position.y = 2.62
		l.visibility_range_end = 90.0
		root.add_child(l)
	return root
