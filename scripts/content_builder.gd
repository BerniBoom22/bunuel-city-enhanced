class_name ContentBuilder
extends Node3D
## Contenido emblemático consistente con Classic/3D: La Calandina, kebabs de
## Alcañiz, central térmica de Andorra, casa anónima y coleccionables.
## Los personajes se crean en main.gd; aquí van edificios, máquinas y props.

var interactables: Array = []   # {id, label, pos}
var animated: Array = []        # {node, kind, speed}
var forklifts: Array = []       # {root, route, speed, phase, driver_name}
var eyes: Array = []            # {node, taken}
var signs_root: Node3D

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, yaw: float = 0.0, collide: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = yaw
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		body.position = pos
		body.rotation.y = yaw
		parent.add_child(body)
	return mi

func _cylinder(parent: Node3D, top_r: float, bottom_r: float, height: float, pos: Vector3,
		mat: Material, collide: bool = false, segments: int = 20) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bottom_r
	mesh.height = height
	mesh.radial_segments = segments
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	if collide:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(top_r, bottom_r)
		cyl.height = height
		shape.shape = cyl
		body.add_child(shape)
		body.position = pos
		parent.add_child(body)
	return mi

func _sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, scale_v: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 10
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_v
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func add_sign(text: String, pos: Vector3, size_px: int = 128, color: Color = Color(1, 0.97, 0.88),
		pixel: float = 0.02) -> Label3D:
	if signs_root == null:
		signs_root = Node3D.new()
		signs_root.name = "Signs"
		add_child(signs_root)
	var l := Label3D.new()
	l.text = text
	l.font_size = size_px
	l.pixel_size = pixel
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(0.10, 0.07, 0.04, 0.92)
	l.position = pos
	l.visibility_range_end = 900.0
	signs_root.add_child(l)
	return l

func _interact(id_value: String, label: String, pos: Vector3) -> void:
	interactables.append({"id": id_value, "label": label, "pos": pos})

func build_all(calanda_calandina: Vector3, alcaniz_offset: Vector2, andorra_offset: Vector2,
		house_pos: Vector3) -> Dictionary:
	_build_calandina(calanda_calandina)
	_build_kebabs(alcaniz_offset)
	_build_thermal(andorra_offset)
	_build_house(house_pos)
	return {"interactables": interactables, "forklifts": forklifts, "eyes": eyes}

func _build_calandina(origin: Vector3) -> void:
	# Mega complejo junto al nodo OSM «LA CALANDINA» (norte de Calanda).
	var root := Node3D.new()
	root.name = "LaCalandina"
	root.position = origin
	add_child(root)
	var steel := MaterialsFactory.solid(Color(0.72, 0.76, 0.80), 0.45, 0.55)
	var steel_dark := MaterialsFactory.solid(Color(0.38, 0.42, 0.48), 0.55, 0.5)
	var accent := MaterialsFactory.solid(Color(0.85, 0.45, 0.12), 0.6, 0.2)
	var concrete := MaterialsFactory.solid(Color(0.66, 0.64, 0.60), 0.95)
	# Explanada y valla con puerta.
	_box(root, Vector3(150, 0.18, 105), Vector3(0, 0.09, 0), concrete, 0, false)
	for i in range(16):
		var x := -72.0 + float(i) * 9.6
		if absf(x) > 8.0:
			_box(root, Vector3(9.2, 2.4, 0.18), Vector3(x, 1.2, 52), steel_dark, 0, true)
	_box(root, Vector3(0.18, 2.4, 104), Vector3(-75, 1.2, 0), steel_dark)
	_box(root, Vector3(0.18, 2.4, 104), Vector3(75, 1.2, 0), steel_dark)
	_box(root, Vector3(150, 2.4, 0.18), Vector3(0, 1.2, -52), steel_dark)
	add_sign("LA CALANDINA", origin + Vector3(0, 17, 30), 220, Color(1, 0.85, 0.45), 0.035)
	# Nave principal con muelles.
	_box(root, Vector3(92, 13, 34), Vector3(-8, 6.5, -28), steel)
	_box(root, Vector3(94, 1.2, 36), Vector3(-8, 13.4, -28), steel_dark, 0, false)
	for i in range(5):
		var x := -42.0 + float(i) * 17.0
		_box(root, Vector3(7, 5.5, 1.2), Vector3(x, 2.75, -10.4), steel_dark, 0, false)
		_box(root, Vector3(8, 0.5, 5), Vector3(x, 0.25, -7.5), concrete, 0, false)
	# Cámaras frigoríficas, oficinas, silos y báscula.
	_box(root, Vector3(34, 10, 26), Vector3(52, 5, -30), MaterialsFactory.solid(Color(0.85, 0.88, 0.90), 0.5, 0.3))
	add_sign("CÁMARAS FRIGORÍFICAS", origin + Vector3(52, 11.5, -16), 96, Color(0.75, 0.92, 1), 0.018)
	_box(root, Vector3(24, 8, 16), Vector3(-58, 4, 18), MaterialsFactory.solid(Color(0.90, 0.84, 0.72), 0.85))
	add_sign("OFICINAS", origin + Vector3(-58, 9.5, 27), 96, Color.WHITE, 0.018)
	for i in range(3):
		_cylinder(root, 3.2, 3.2, 16, Vector3(64, 8, -2 + float(i) * 9.0), steel, true)
	_box(root, Vector3(16, 0.35, 4.5), Vector3(0, 0.35, 44), steel_dark, 0, false)
	add_sign("BÁSCULA", origin + Vector3(0, 4.2, 44), 96, Color(1, 0.9, 0.6), 0.016)
	# Palets de cajas de melocotón.
	var crate_mat := MaterialsFactory.solid(Color(0.72, 0.52, 0.30), 0.9)
	var peach_mat := MaterialsFactory.solid(Color(0.98, 0.62, 0.30), 0.55)
	for i in range(14):
		var px := -46.0 + float(i % 7) * 8.0
		var pz := 6.0 + float(i / 7) * 9.0
		_box(root, Vector3(3.4, 1.5, 3.4), Vector3(px, 0.9, pz), crate_mat)
		for j in range(5):
			_sphere(root, 0.42, Vector3(px - 1.1 + float(j % 3) * 1.1, 1.95, pz - 0.8 + float(j / 3) * 1.5), peach_mat)
	# TORBA: tolva enorme.
	var torba := Node3D.new()
	torba.position = Vector3(30, 0, 18)
	root.add_child(torba)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box(torba, Vector3(0.7, 9, 0.7), Vector3(sx * 4.6, 4.5, sz * 4.6), steel_dark)
	_cylinder(torba, 7.2, 1.6, 8.5, Vector3(0, 13, 0), accent, true, 24)
	_cylinder(torba, 7.5, 7.5, 1.0, Vector3(0, 17.6, 0), steel_dark, false, 24)
	for j in range(9):
		_sphere(torba, 0.75, Vector3(sin(float(j) * 2.4) * 4.2, 18.3, cos(float(j) * 2.4) * 4.2), peach_mat)
	add_sign("TORBA", origin + Vector3(30, 22.5, 18), 240, Color(1, 0.80, 0.35), 0.04)
	_interact("torba", "Acción: usar la TORBA", origin + Vector3(30, 0, 27))
	# Línea de calibrado + VULCAPALOTS antes de la calibración.
	var line_root := Node3D.new()
	line_root.position = Vector3(-18, 0, 34)
	root.add_child(line_root)
	_box(line_root, Vector3(44, 1.1, 3.2), Vector3(8, 1.6, 0), steel_dark, 0, false)
	_box(line_root, Vector3(44, 0.25, 2.4), Vector3(8, 2.3, 0), MaterialsFactory.solid(Color(0.16, 0.16, 0.17), 0.9), 0, false)
	for i in range(7):
		_sphere(line_root, 0.38, Vector3(-8 + float(i) * 5.5, 2.75, sin(float(i)) * 0.6), peach_mat)
	add_sign("CALIBRADORA", origin + Vector3(-2, 6.5, 34), 110, Color(0.85, 1, 0.85), 0.02)
	_interact("calibrado", "Acción: trabajar en la calibradora", origin + Vector3(-2, 0, 39))
	# VULCAPALOTS: pórtico con caja basculante.
	var vulca := Node3D.new()
	vulca.position = Vector3(-38, 0, 34)
	root.add_child(vulca)
	for sx in [-1.0, 1.0]:
		_box(vulca, Vector3(0.8, 8.5, 0.8), Vector3(sx * 4.2, 4.25, -2.6), accent)
		_box(vulca, Vector3(0.8, 8.5, 0.8), Vector3(sx * 4.2, 4.25, 2.6), accent)
	_box(vulca, Vector3(9.6, 0.8, 6.2), Vector3(0, 8.7, 0), accent, 0, false)
	var crate := Node3D.new()
	crate.name = "VulcaCrate"
	crate.position = Vector3(0, 5.6, 0)
	vulca.add_child(crate)
	_box(crate, Vector3(5.6, 2.2, 4.2), Vector3.ZERO, crate_mat, 0, false)
	for j in range(8):
		_sphere(crate, 0.5, Vector3(-2.0 + float(j % 4) * 1.3, 1.35, -1.0 + float(j / 4) * 1.8), peach_mat)
	animated.append({"node": crate, "kind": "vulca", "speed": 1.0})
	add_sign("VULCAPALOTS", origin + Vector3(-38, 11.5, 34), 190, Color(1, 0.75, 0.35), 0.03)
	_interact("vulcapalots", "Acción: volcar con la VULCAPALOTS", origin + Vector3(-38, 0, 41))
	# Laboratorio del Cristalero (frente abierto).
	var lab := Node3D.new()
	lab.position = Vector3(48, 0, 30)
	root.add_child(lab)
	_box(lab, Vector3(20, 6.5, 0.5), Vector3(0, 3.25, -7), MaterialsFactory.solid(Color(0.88, 0.92, 0.94), 0.7))
	_box(lab, Vector3(0.5, 6.5, 14), Vector3(-10, 3.25, 0), MaterialsFactory.solid(Color(0.88, 0.92, 0.94), 0.7))
	_box(lab, Vector3(0.5, 6.5, 14), Vector3(10, 3.25, 0), MaterialsFactory.solid(Color(0.88, 0.92, 0.94), 0.7))
	_box(lab, Vector3(21, 0.6, 15), Vector3(0, 6.8, 0), steel_dark, 0, false)
	_box(lab, Vector3(12, 1.1, 2.2), Vector3(0, 0.9, -3.5), MaterialsFactory.solid(Color(0.92, 0.94, 0.95), 0.4, 0.2))
	var flask_colors := [Color(0.25, 0.75, 0.95), Color(0.55, 0.95, 0.45), Color(0.95, 0.45, 0.85), Color(1, 0.75, 0.3)]
	for i in range(6):
		var flask := _cylinder(lab, 0.16, 0.42, 1.1, Vector3(-4.5 + float(i) * 1.8, 2.0, -3.5),
			MaterialsFactory.solid(flask_colors[i % 4], 0.2, 0.1, 0.9), false, 12)
		animated.append({"node": flask, "kind": "bob", "speed": 1.5 + float(i) * 0.2})
	# Vitrina de cristales.
	for i in range(5):
		var crystal := _cylinder(lab, 0.02, 0.34, 1.3, Vector3(-6 + float(i) * 1.4, 1.8, 3.8),
			MaterialsFactory.solid(Color(0.65, 0.90, 1.0), 0.12, 0.4, 0.8), false, 6)
		crystal.rotation.z = sin(float(i) * 2.0) * 0.22
	add_sign("LABORATORIO", origin + Vector3(48, 9.0, 30), 130, Color(0.75, 0.95, 1), 0.024)
	_interact("laboratorio", "Acción: hacer un cristal con el Cristalero", origin + Vector3(48, 0, 38))
	_interact("turno", "Acción: turno de palets", origin + Vector3(-20, 0, 12))
	_interact("carga", "Acción: cargar camión en el muelle", origin + Vector3(-8, 0, -4))
	# Carretillas de Don Patricio (amarilla) y Don Gitano (morada con calabaza).
	_make_forklift(root, origin, "Don Patricio", Color(0.95, 0.75, 0.12),
		[Vector3(-44, 0, 14), Vector3(-44, 0, -2), Vector3(8, 0, -2), Vector3(8, 0, 14)], false)
	_make_forklift(root, origin, "Don Gitano", Color(0.48, 0.28, 0.72),
		[Vector3(18, 0, 40), Vector3(58, 0, 40), Vector3(58, 0, 8), Vector3(18, 0, 8)], true)

func _make_forklift(root: Node3D, origin: Vector3, driver: String, color: Color,
		route_local: Array, pumpkin: bool) -> void:
	var fork := Node3D.new()
	fork.name = "Forklift_" + driver
	root.add_child(fork)
	var mat := MaterialsFactory.solid(color, 0.5, 0.35)
	var dark := MaterialsFactory.solid(Color(0.12, 0.12, 0.13), 0.8)
	_box(fork, Vector3(1.5, 0.85, 2.7), Vector3(0, 0.75, 0.25), mat, 0, false)
	_box(fork, Vector3(1.4, 0.14, 1.5), Vector3(0, 2.25, 0.35), dark, 0, false)
	for sx in [-1.0, 1.0]:
		_box(fork, Vector3(0.12, 1.25, 0.12), Vector3(sx * 0.62, 1.65, -0.35), dark, 0, false)
		_box(fork, Vector3(0.12, 1.25, 0.12), Vector3(sx * 0.62, 1.65, 1.05), dark, 0, false)
		_box(fork, Vector3(0.14, 3.1, 0.14), Vector3(sx * 0.58, 1.55, -1.25), dark, 0, false)
		_box(fork, Vector3(0.16, 0.08, 1.5), Vector3(sx * 0.42, 0.16, -2.0), dark, 0, false)
	_box(fork, Vector3(1.35, 0.16, 0.14), Vector3(0, 3.05, -1.25), dark, 0, false)
	_box(fork, Vector3(1.9, 1.05, 1.5), Vector3(0, 0.78, -2.15),
		MaterialsFactory.solid(Color(0.72, 0.52, 0.30), 0.9), 0, false)
	for wx in [-0.72, 0.72]:
		for wz in [-0.85, 1.05]:
			var wheel := _cylinder(fork, 0.36, 0.36, 0.24, Vector3(wx, 0.36, wz), dark, false, 14)
			wheel.rotation.z = PI * 0.5
	if pumpkin:
		var pump := _sphere(fork, 0.42, Vector3(0, 2.62, 0.35),
			MaterialsFactory.solid(Color(0.95, 0.48, 0.10), 0.65, 0.0, 0.35), Vector3(1, 0.82, 1))
		_cylinder(fork, 0.06, 0.09, 0.3, Vector3(0, 3.02, 0.35),
			MaterialsFactory.solid(Color(0.25, 0.45, 0.18), 0.9), false, 8)
		animated.append({"node": pump, "kind": "spin", "speed": 0.8})
	var label := Label3D.new()
	label.text = driver
	label.font_size = 72
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(1, 0.98, 0.9)
	label.outline_size = 10
	label.outline_modulate = Color(0.1, 0.07, 0.04, 0.9)
	label.position = Vector3(0, 3.6, 0)
	label.visibility_range_end = 110.0
	fork.add_child(label)
	var route_world: Array = []
	for p in route_local:
		route_world.append(origin + p)
	fork.position = route_local[0]
	forklifts.append({"root": fork, "route": route_world, "index": 1, "speed": 3.2,
		"driver": driver, "pause": 0.0})

func _build_kebabs(offset: Vector2) -> void:
	# Tres kebabs junto a la plaza de Alcañiz (distrito OSM real, locales de ficción).
	var base := Vector3(offset.x - 250, 0, offset.y + 95)
	var names := ["KEBAB ALCAÑIZ", "DÖNER PALACE", "KEBAB EL CASTILLO"]
	var colors := [Color(0.85, 0.35, 0.18), Color(0.20, 0.55, 0.45), Color(0.55, 0.30, 0.70)]
	for i in range(3):
		var pos := base + Vector3(float(i) * 26.0, 0, 0)
		var root := Node3D.new()
		root.position = pos
		add_child(root)
		_box(root, Vector3(18, 7, 0.6), Vector3(0, 3.5, -7), MaterialsFactory.solid(Color(0.92, 0.86, 0.74), 0.85))
		_box(root, Vector3(0.6, 7, 14), Vector3(-9, 3.5, 0), MaterialsFactory.solid(Color(0.92, 0.86, 0.74), 0.85))
		_box(root, Vector3(0.6, 7, 14), Vector3(9, 3.5, 0), MaterialsFactory.solid(Color(0.92, 0.86, 0.74), 0.85))
		_box(root, Vector3(19, 0.7, 15), Vector3(0, 7.3, 0), MaterialsFactory.solid(colors[i], 0.7), 0, false)
		_box(root, Vector3(18, 2.2, 0.5), Vector3(0, 6.0, 7), MaterialsFactory.solid(colors[i], 0.65), 0, false)
		_box(root, Vector3(11, 1.15, 1.6), Vector3(0, 0.85, 3.4), MaterialsFactory.solid(Color(0.85, 0.88, 0.90), 0.35, 0.6))
		# Rollo de carne girando en el asador.
		var meat := _cylinder(root, 0.55, 0.72, 2.5, Vector3(-5.6, 2.4, 1.8),
			MaterialsFactory.solid(Color(0.55, 0.32, 0.18), 0.75), false, 14)
		animated.append({"node": meat, "kind": "spin_y", "speed": 1.4})
		_box(root, Vector3(0.25, 2.9, 1.4), Vector3(-6.75, 2.3, 1.8),
			MaterialsFactory.solid(Color(1, 0.35, 0.12), 0.5, 0.0, 2.2), 0, false)
		for t in range(3):
			_cylinder(root, 0.85, 0.85, 0.12, Vector3(-4 + float(t) * 4.0, 1.05, -2.5),
				MaterialsFactory.solid(Color(0.75, 0.58, 0.38), 0.8), false, 14)
		add_sign(names[i], pos + Vector3(0, 8.8, 4), 150, Color(1, 0.88, 0.55), 0.026)
		_interact("kebab_%d" % i, "Acción: comprar kebab (6 €)", pos + Vector3(0, 0, 9.5))

func _build_thermal(offset: Vector2) -> void:
	# Central térmica como complejo visitable al sureste del distrito de Andorra.
	var origin := Vector3(offset.x + 520, 0, offset.y + 560)
	var root := Node3D.new()
	root.position = origin
	add_child(root)
	var concrete := MaterialsFactory.solid(Color(0.68, 0.66, 0.62), 0.95)
	var steel := MaterialsFactory.solid(Color(0.55, 0.60, 0.66), 0.5, 0.5)
	_box(root, Vector3(190, 0.2, 150), Vector3(0, 0.1, 0), concrete, 0, false)
	_box(root, Vector3(86, 26, 44), Vector3(-25, 13, -25), steel)
	add_sign("CENTRAL TÉRMICA DE ANDORRA", origin + Vector3(0, 40, 20), 200, Color(1, 0.85, 0.55), 0.034)
	add_sign("1979–2020 · demolida en la realidad (2022) · aquí sigue en pie",
		origin + Vector3(0, 34, 20), 84, Color(0.9, 0.92, 0.95), 0.016)
	# Chimenea de 96 m con franjas.
	for i in range(8):
		var y := 6.0 + float(i) * 12.0
		var r := lerpf(6.4, 4.2, float(i) / 7.0)
		_cylinder(root, r - 0.25, r, 12.0, Vector3(38, y, -38),
			MaterialsFactory.solid(Color(0.82, 0.30, 0.22) if i % 2 == 0 else Color(0.92, 0.90, 0.86), 0.8),
			i == 0, 24)
	var beacon := _sphere(root, 0.8, Vector3(38, 97.5, -38),
		MaterialsFactory.solid(Color(1, 0.15, 0.12), 0.4, 0.0, 3.0))
	animated.append({"node": beacon, "kind": "pulse", "speed": 2.0})
	# Torres de refrigeración con vapor (esferas translúcidas animadas).
	for i in range(2):
		var tx := 52.0
		var tz := 18.0 + float(i) * 52.0
		_cylinder(root, 17.0, 13.0, 34.0, Vector3(tx, 17, tz), concrete, true, 26)
		for j in range(3):
			var steam := _sphere(root, 6.0 + float(j) * 2.0, Vector3(tx, 38 + float(j) * 6.0, tz),
				MaterialsFactory.solid(Color(0.95, 0.97, 1.0, 0.35), 1.0))
			steam.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			steam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			animated.append({"node": steam, "kind": "steam", "speed": 0.5 + float(j) * 0.18})
	# Parque de carbón y cintas.
	for i in range(5):
		var pile := _cylinder(root, 0.4, 9.0, 6.5, Vector3(-58 + float(i % 3) * 24.0, 3.25, 34 + float(i / 3) * 26.0),
			MaterialsFactory.solid(Color(0.10, 0.10, 0.11), 1.0), true, 18)
		pile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var belt := _box(root, Vector3(70, 1.6, 3), Vector3(-5, 12, 8), steel, 0.5, false)
	belt.rotation.z = 0.16
	_interact("termica", "Acción: visitar la central térmica", origin + Vector3(0, 0, 62))

func _build_house(pos: Vector3) -> void:
	# Casa anónima del jugador en la calle Virgen del Campo (nombre de calle real OSM).
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	_box(root, Vector3(11, 7.5, 10), Vector3(0, 3.75, 0), MaterialsFactory.solid(Color(0.93, 0.87, 0.75), 0.9))
	_box(root, Vector3(12, 0.7, 11), Vector3(0, 7.8, 0), MaterialsFactory.solid(Color(0.62, 0.32, 0.22), 0.9), 0, false)
	_box(root, Vector3(1.6, 3.2, 0.25), Vector3(0, 1.6, 5.1), MaterialsFactory.solid(Color(0.35, 0.20, 0.12), 0.8), 0, false)
	for sx in [-3.2, 3.2]:
		_box(root, Vector3(1.5, 1.6, 0.18), Vector3(sx, 4.6, 5.05),
			MaterialsFactory.solid(Color(0.35, 0.55, 0.70), 0.15, 0.6, 0.4), 0, false)
	add_sign("Tu casa · Calle de la Virgen del Campo", pos + Vector3(0, 10.2, 0), 96, Color(1, 0.95, 0.82), 0.017)
	_interact("casa", "Acción: dormir y guardar", pos + Vector3(0, 0, 7.5))

func add_eye(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos + Vector3(0, 1.6, 0)
	add_child(root)
	_sphere(root, 0.55, Vector3.ZERO, MaterialsFactory.solid(Color(0.97, 0.96, 0.92), 0.35), Vector3(1, 0.78, 0.55))
	_sphere(root, 0.30, Vector3(0, 0, -0.34), MaterialsFactory.solid(Color(0.18, 0.45, 0.62), 0.25, 0.2, 0.7), Vector3(1, 1, 0.5))
	_sphere(root, 0.14, Vector3(0, 0, -0.50), MaterialsFactory.solid(Color(0.05, 0.05, 0.08), 0.3), Vector3(1, 1, 0.5))
	animated.append({"node": root, "kind": "eye", "speed": 1.6})
	eyes.append({"node": root, "taken": false, "pos": pos})

func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	for item in animated:
		var node: Node3D = item["node"]
		if not is_instance_valid(node):
			continue
		match item["kind"]:
			"spin_y":
				node.rotation.y += delta * float(item["speed"])
			"spin":
				node.rotation.y += delta * float(item["speed"])
			"bob":
				node.position.y += sin(t * float(item["speed"]) * 3.0) * delta * 0.12
			"eye":
				if node.visible:
					node.rotation.y += delta * float(item["speed"])
					node.position.y = 1.6 + sin(t * 2.2 + node.position.x) * 0.22
			"steam":
				node.position.y += delta * float(item["speed"])
				if node.position.y > 62.0:
					node.position.y = 38.0
			"pulse":
				var s := 1.0 + sin(t * 4.0) * 0.35
				node.scale = Vector3(s, s, s)
			"vulca":
				pass # La animación de vuelco la dispara main.gd con un Tween.
	# Carretillas en ruta (cinemáticas; el conductor va sentado encima).
	for fork in forklifts:
		var root: Node3D = fork["root"]
		if fork["pause"] > 0.0:
			fork["pause"] -= delta
			continue
		var dest: Vector3 = fork["route"][fork["index"]]
		var to := dest - root.global_position
		to.y = 0
		if to.length() < 1.4:
			fork["index"] = (fork["index"] + 1) % fork["route"].size()
			fork["pause"] = 1.6
		else:
			var dir := to.normalized()
			root.global_position += dir * float(fork["speed"]) * delta
			var target_yaw := atan2(-dir.x, -dir.z)
			root.rotation.y = lerp_angle(root.rotation.y, target_yaw, delta * 3.5)
