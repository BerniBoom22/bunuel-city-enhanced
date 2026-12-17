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
var interiors: Dictionary = {}  # key -> {spawn, exit_pos, label}
var vandal_props: Array = []    # {node, pos, done, kind}
var ring_points: Array = []     # checkpoints carrera de aros (Vector3)
# Fila de interiores apartados en el mismo mundo (sin pantallas de carga):
# salas cerradas con colisión al sur, lejos de los tres pueblos.
const INTERIOR_Z := 3300.0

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
		# Huella = radio de la base: con max() las torres de refrigeración
		# (17 arriba / 13 abajo) y los conos de carbón tenían pared invisible.
		cyl.radius = bottom_r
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
	l.pixel_size = pixel * 0.55
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(0.10, 0.07, 0.04, 0.92)
	l.position = pos
	l.visibility_range_end = 300.0
	signs_root.add_child(l)
	return l

func _interact(id_value: String, label: String, pos: Vector3, extra: Dictionary = {}) -> void:
	var entry := {"id": id_value, "label": label, "pos": pos}
	for k in extra.keys():
		entry[k] = extra[k]
	interactables.append(entry)

func build_all(calanda_calandina: Vector3, alcaniz_offset: Vector2, andorra_offset: Vector2,
		house_pos: Vector3) -> Dictionary:
	_build_calandina(calanda_calandina)
	_build_kebabs(alcaniz_offset)
	_build_thermal(andorra_offset)
	_build_house(house_pos)
	_build_interiors(calanda_calandina, alcaniz_offset, andorra_offset, house_pos)
	_build_activity_props(calanda_calandina, alcaniz_offset, andorra_offset)
	return {"interactables": interactables, "forklifts": forklifts, "eyes": eyes,
		"interiors": interiors, "vandal_props": vandal_props, "ring_points": ring_points}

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
	_door_prop(origin + Vector3(40, 0, 38.5), Color(0.30, 0.55, 0.70))
	_interact("door:laboratorio", "Acción: entrar al laboratorio", origin + Vector3(40, 0, 39.5))
	_interact("turno", "Acción: turno de palets", origin + Vector3(-20, 0, 12))
	_interact("carga", "Acción: cargar camión en el muelle", origin + Vector3(-8, 0, -4))
	# Carretillas de Don Patricio (amarilla) y Don Gitano (morada con calabaza).
	# Ruta por el pasillo entre filas de palets (pz 6 y 15): antes cruzaba
	# la fila z=15 y atravesaba cajas con la carga.
	_make_forklift(root, origin, "Don Patricio", Color(0.95, 0.75, 0.12),
		[Vector3(-42, 0, 11.3), Vector3(-42, 0, -2), Vector3(8, 0, -2), Vector3(8, 0, 11.3)], false)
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
		_door_prop(pos + Vector3(7.5, 0, 7.6), colors[i])
		_interact("door:kebab_%d" % i, "Acción: entrar al kebab", pos + Vector3(7.5, 0, 9.0))
		_interact("atraco:kebab_%d" % i, "Acción: atracar el kebab (delito)", pos + Vector3(-7.5, 0, 9.0))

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
	_interact("door:casa", "Acción: entrar en casa", pos + Vector3(0, 0, 7.5))
	# Garaje anexo: marquesina + plaza para guardar/recoger el coche.
	var garage := Node3D.new()
	garage.position = pos + Vector3(11, 0, 1)
	add_child(garage)
	_box(garage, Vector3(7, 0.25, 11), Vector3(0, 0.13, 0), MaterialsFactory.solid(Color(0.55, 0.54, 0.50), 0.95), 0, false)
	_box(garage, Vector3(7.6, 0.35, 11.6), Vector3(0, 3.6, 0), MaterialsFactory.solid(Color(0.62, 0.32, 0.22), 0.9), 0, false)
	for gx in [-3.3, 3.3]:
		for gz in [-5.2, 5.2]:
			_box(garage, Vector3(0.35, 3.6, 0.35), Vector3(gx, 1.8, gz), MaterialsFactory.solid(Color(0.40, 0.28, 0.18), 0.85))
	add_sign("GARAJE", pos + Vector3(11, 5.2, 5), 96, Color(1, 0.92, 0.75), 0.017)
	_interact("garaje", "Acción: guardar/recoger coche del garaje", pos + Vector3(11, 0, 8.5))

func add_eye(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos + Vector3(0, 1.6, 0)
	add_child(root)
	_sphere(root, 0.55, Vector3.ZERO, MaterialsFactory.solid(Color(0.97, 0.96, 0.92), 0.35), Vector3(1, 0.78, 0.55))
	_sphere(root, 0.30, Vector3(0, 0, -0.34), MaterialsFactory.solid(Color(0.18, 0.45, 0.62), 0.25, 0.2, 0.7), Vector3(1, 1, 0.5))
	_sphere(root, 0.14, Vector3(0, 0, -0.50), MaterialsFactory.solid(Color(0.05, 0.05, 0.08), 0.3), Vector3(1, 1, 0.5))
	animated.append({"node": root, "kind": "eye", "speed": 1.6,
		"base_y": pos.y + 1.6})
	eyes.append({"node": root, "taken": false, "pos": pos})

func _process(delta: float) -> void:
	delta = clampf(delta, 0.0, 0.05)  # un tirón no teletransporta carretillas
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
				# Absoluto desde la base: integrando con += el matraz derivaba.
				if not item.has("base_y"):
					item["base_y"] = node.position.y
				node.position.y = float(item["base_y"]) \
					+ sin(t * float(item["speed"]) * 3.0) * 0.07
			"eye":
				if node.visible:
					node.rotation.y += delta * float(item["speed"])
					node.position.y = float(item.get("base_y", 1.6)) \
						+ sin(t * 2.2 + node.position.x) * 0.22
			"steam":
				node.position.y += delta * float(item["speed"])
				if node.position.y > 62.0:
					node.position.y = 38.0
			"pulse":
				var s := 1.0 + sin(t * 4.0) * 0.35
				node.scale = Vector3(s, s, s)
			"vulca":
				pass # La animación de vuelco la dispara main.gd con un Tween.
			"cinema_eye":
				# Iris del ojo de Buñuel mirando de un lado a otro en la pantalla.
				node.position.x = float(item["base_x"]) + sin(t * 0.9) * 1.5
				node.position.y = float(item["base_y"]) + sin(t * 1.7) * 0.35
			"vagoneta":
				node.position.x = float(item["base_x"]) + sin(t * 0.55) * 2.6
	# Carretillas en ruta (cinemáticas; el conductor va sentado encima).
	for fork in forklifts:
		var root: Node3D = fork["root"]
		if not is_instance_valid(root) or (fork["route"] as Array).is_empty():
			continue
		if fork["pause"] > 0.0:
			fork["pause"] = maxf(0.0, float(fork["pause"]) - delta)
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


# ---------------------------------------------------------------- interiores
func _door_prop(pos: Vector3, color: Color) -> void:
	# Marco de puerta visible sobre la fachada/POI existente.
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	var mat := MaterialsFactory.solid(color, 0.7)
	_box(root, Vector3(0.35, 3.4, 0.35), Vector3(-1.05, 1.7, 0), mat, 0, false)
	_box(root, Vector3(0.35, 3.4, 0.35), Vector3(1.05, 1.7, 0), mat, 0, false)
	_box(root, Vector3(2.5, 0.4, 0.4), Vector3(0, 3.55, 0), mat, 0, false)
	_box(root, Vector3(1.8, 3.3, 0.16), Vector3(0, 1.65, -0.12),
		MaterialsFactory.solid(Color(0.32, 0.20, 0.12), 0.8), 0, false)

func _room(key: String, slot_x: float, w: float, d: float, h: float,
		wall: Color, floor_color: Color, label: String, exit_pos: Vector3) -> Node3D:
	# Sala cerrada apartada: suelo/paredes con colisión, puerta sur con hueco.
	var origin := Vector3(slot_x, 0, INTERIOR_Z)
	var root := Node3D.new()
	root.name = "Interior_" + key
	root.position = origin
	add_child(root)
	var wall_mat := MaterialsFactory.solid(wall, 0.92)
	_box(root, Vector3(w, 0.3, d), Vector3(0, 0.15, 0), MaterialsFactory.solid(floor_color, 0.9))
	_box(root, Vector3(w, h, 0.5), Vector3(0, h * 0.5, -d * 0.5), wall_mat)
	_box(root, Vector3(0.5, h, d), Vector3(-w * 0.5, h * 0.5, 0), wall_mat)
	_box(root, Vector3(0.5, h, d), Vector3(w * 0.5, h * 0.5, 0), wall_mat)
	var seg := (w - 2.4) * 0.5
	_box(root, Vector3(seg, h, 0.5), Vector3(-(1.2 + seg * 0.5), h * 0.5, d * 0.5), wall_mat)
	_box(root, Vector3(seg, h, 0.5), Vector3(1.2 + seg * 0.5, h * 0.5, d * 0.5), wall_mat)
	_box(root, Vector3(2.4, h - 3.2, 0.5), Vector3(0, 3.2 + (h - 3.2) * 0.5, d * 0.5), wall_mat)
	# Puerta cerrada con colisión en el hueco: sin ella se salía andando a la
	# fila de interiores (z=3300), con current_interior aún activo y el
	# truco deshecho. Salir es con [E] en la puerta, como dice el toast.
	_box(root, Vector3(2.4, 3.2, 0.32), Vector3(0, 1.6, d * 0.5),
		MaterialsFactory.solid(Color(0.38, 0.25, 0.15), 0.8))
	_box(root, Vector3(0.5, 0.14, 0.14), Vector3(0.82, 1.55, d * 0.5 - 0.24),
		MaterialsFactory.solid(Color(0.85, 0.70, 0.30), 0.35, 0.8), 0, false)
	_box(root, Vector3(w + 1.0, 0.4, d + 1.0), Vector3(0, h + 0.2, 0),
		MaterialsFactory.solid(wall.darkened(0.25), 0.95), 0, false)
	# Paneles de luz emisivos + una omni suave por sala.
	for lx in [-w * 0.28, w * 0.28]:
		_box(root, Vector3(3.2, 0.12, 1.2), Vector3(lx, h - 0.15, 0),
			MaterialsFactory.solid(Color(1, 0.94, 0.80), 0.4, 0.0, 1.6), 0, false)
	var omni := OmniLight3D.new()
	omni.position = Vector3(0, h - 1.2, 0)
	omni.light_color = Color(1.0, 0.90, 0.74)
	omni.omni_range = maxf(w, d) * 0.95
	omni.light_energy = 0.85
	omni.shadow_enabled = false
	root.add_child(omni)
	add_sign(label, origin + Vector3(0, h - 1.0, -d * 0.5 + 1.2), 110, Color(1, 0.93, 0.78), 0.02)
	var spawn := origin + Vector3(0, 0.8, d * 0.5 - 2.2)
	interiors[key] = {"spawn": spawn, "exit_pos": exit_pos, "label": label, "origin": origin}
	_interact("exit:" + key, "Acción: salir", origin + Vector3(0, 0, d * 0.5 - 1.6))
	return root

func _table(root: Node3D, pos: Vector3, color: Color = Color(0.62, 0.44, 0.28)) -> void:
	_cylinder(root, 0.85, 0.85, 0.12, pos + Vector3(0, 1.02, 0), MaterialsFactory.solid(color, 0.8), false, 14)
	_cylinder(root, 0.09, 0.09, 1.0, pos + Vector3(0, 0.5, 0), MaterialsFactory.solid(Color(0.25, 0.25, 0.28), 0.6, 0.5), true, 8)
	for a in range(3):
		var ang := float(a) / 3.0 * TAU
		_box(root, Vector3(0.55, 0.9, 0.55), pos + Vector3(cos(ang) * 1.25, 0.45, sin(ang) * 1.25),
			MaterialsFactory.solid(Color(0.45, 0.32, 0.20), 0.85), ang, false)

func _build_interiors(calandina: Vector3, alcaniz: Vector2, andorra: Vector2, house: Vector3) -> void:
	# --- Iglesia de Nuestra Señora de la Esperanza (POI OSM junto a la plaza)
	var iglesia_door := Vector3(52, 0, 128)
	_door_prop(iglesia_door + Vector3(0, 0, 2), Color(0.55, 0.42, 0.30))
	add_sign("IGLESIA · ENTRADA", iglesia_door + Vector3(0, 5.2, 2), 96, Color(1, 0.93, 0.78), 0.017)
	_interact("door:iglesia", "Acción: entrar a la iglesia", iglesia_door + Vector3(0, 0, 3.2))
	var ig := _room("iglesia", -1500, 20, 34, 11, Color(0.88, 0.82, 0.70), Color(0.58, 0.50, 0.40),
		"IGLESIA DE NUESTRA SEÑORA DE LA ESPERANZA", iglesia_door + Vector3(0, 1, 5.5))
	var wood := MaterialsFactory.solid(Color(0.42, 0.28, 0.16), 0.85)
	for row in range(6):
		for sx in [-4.6, 4.6]:
			_box(ig, Vector3(6.4, 0.55, 1.1), Vector3(sx, 0.75, 8.0 - float(row) * 2.6), wood)
			_box(ig, Vector3(6.4, 1.0, 0.25), Vector3(sx, 1.15, 8.65 - float(row) * 2.6), wood, 0, false)
	_box(ig, Vector3(7, 1.6, 2.6), Vector3(0, 1.1, -13.5), MaterialsFactory.solid(Color(0.94, 0.90, 0.82), 0.8))
	_box(ig, Vector3(0.35, 4.6, 0.35), Vector3(0, 5.4, -15.8), MaterialsFactory.solid(Color(0.75, 0.60, 0.28), 0.4, 0.7), 0, false)
	_box(ig, Vector3(2.6, 0.35, 0.35), Vector3(0, 6.2, -15.8), MaterialsFactory.solid(Color(0.75, 0.60, 0.28), 0.4, 0.7), 0, false)
	for i in range(4):
		var glass_col: Color = [Color(0.85, 0.30, 0.35), Color(0.30, 0.55, 0.95), Color(0.95, 0.75, 0.30), Color(0.40, 0.85, 0.50)][i]
		for sx in [-9.7, 9.7]:
			_box(ig, Vector3(0.18, 5.5, 2.2), Vector3(sx, 6.2, 9.0 - float(i) * 6.5),
				MaterialsFactory.solid(glass_col, 0.25, 0.1, 0.9), 0, false)
	_cylinder(ig, 0.9, 1.25, 1.8, Vector3(0, 8.6, 13.5), MaterialsFactory.solid(Color(0.72, 0.58, 0.30), 0.35, 0.8), false, 16)
	_interact("iglesia_visita", "Acción: visita tranquila (+salud)", Vector3(-1500, 0, INTERIOR_Z - 10.5))
	# --- Centro Buñuel / cine con pantalla del ojo animado
	var bunuel_door := Vector3(251, 0, 134)
	_door_prop(bunuel_door, Color(0.16, 0.16, 0.20))
	add_sign("CENTRO BUÑUEL · CINE", bunuel_door + Vector3(0, 5.2, 0), 96, Color(1, 0.90, 0.70), 0.017)
	_interact("door:bunuel", "Acción: entrar al Centro Buñuel", bunuel_door + Vector3(0, 0, 1.8))
	var ci := _room("bunuel", -1300, 24, 30, 9, Color(0.30, 0.26, 0.34), Color(0.24, 0.20, 0.26),
		"CENTRO BUÑUEL · SALA DE CINE", bunuel_door + Vector3(0, 1, 4.0))
	_box(ci, Vector3(16, 7, 0.4), Vector3(0, 4.6, -14.4), MaterialsFactory.solid(Color(0.96, 0.95, 0.92), 0.35, 0.0, 0.55), 0, false)
	_sphere(ci, 2.6, Vector3(0, 4.8, -14.0), MaterialsFactory.solid(Color(0.98, 0.97, 0.94), 0.3, 0.0, 0.35), Vector3(1.7, 1, 0.32))
	var iris := _sphere(ci, 1.15, Vector3(0, 4.8, -13.55), MaterialsFactory.solid(Color(0.18, 0.42, 0.62), 0.25, 0.2, 0.8), Vector3(1, 1, 0.4))
	animated.append({"node": iris, "kind": "cinema_eye", "base_x": 0.0, "base_y": 4.8, "speed": 1.0})
	_sphere(ci, 0.55, Vector3(0, 4.8, -13.30), MaterialsFactory.solid(Color(0.05, 0.05, 0.08), 0.3), Vector3(1, 1, 0.4))
	for row in range(4):
		for seat in range(7):
			_box(ci, Vector3(1.5, 1.15, 1.3), Vector3(-7.2 + float(seat) * 2.4, 0.85 + float(row) * 0.35, -4.0 + float(row) * 3.4),
				MaterialsFactory.solid(Color(0.62, 0.16, 0.20), 0.85), 0, false)
	_interact("cine", "Acción: ver el corto del ojo", Vector3(-1300, 0, INTERIOR_Z - 6))
	# --- Bar de la plaza (fachada propia en el borde norte de la plaza)
	var bar_pos := Vector3(36, 0, 104)
	var bar_facade := Node3D.new()
	bar_facade.position = bar_pos
	add_child(bar_facade)
	_box(bar_facade, Vector3(15, 6.5, 0.6), Vector3(0, 3.25, -1.5), MaterialsFactory.solid(Color(0.92, 0.84, 0.70), 0.9))
	_box(bar_facade, Vector3(15.6, 1.1, 1.2), Vector3(0, 6.4, -1.2), MaterialsFactory.solid(Color(0.55, 0.22, 0.16), 0.8), 0, false)
	for wx in [-4.6, 4.6]:
		_box(bar_facade, Vector3(3.4, 2.6, 0.2), Vector3(wx, 3.1, -1.15), MaterialsFactory.solid(Color(0.45, 0.65, 0.75), 0.15, 0.5, 0.5), 0, false)
	_door_prop(bar_pos + Vector3(0, 0, -0.6), Color(0.55, 0.22, 0.16))
	add_sign("BAR DE LA PLAZA", bar_pos + Vector3(0, 8.2, 0), 120, Color(1, 0.88, 0.60), 0.02)
	_interact("door:bar", "Acción: entrar al bar", bar_pos + Vector3(0, 0, 1.2))
	var bar := _room("bar", -1100, 20, 18, 6.5, Color(0.90, 0.82, 0.68), Color(0.52, 0.42, 0.32),
		"BAR DE LA PLAZA", bar_pos + Vector3(0, 1, 3.4))
	_box(bar, Vector3(13, 1.25, 1.8), Vector3(0, 0.95, -5.8), MaterialsFactory.solid(Color(0.48, 0.32, 0.20), 0.7))
	_box(bar, Vector3(13, 2.2, 0.5), Vector3(0, 3.4, -8.4), MaterialsFactory.solid(Color(0.38, 0.26, 0.17), 0.8), 0, false)
	for i in range(9):
		_cylinder(bar, 0.16, 0.16, 0.85, Vector3(-5.2 + float(i) * 1.3, 3.0, -8.1),
			MaterialsFactory.solid(Color(0.35 + 0.06 * float(i % 3), 0.55, 0.40), 0.2, 0.2, 0.4), false, 8)
	for tx in [-6.0, 0.0, 6.0]:
		_table(bar, Vector3(tx, 0, 1.5))
		_table(bar, Vector3(tx, 0, 5.5))
	# Separados 5,5 m del atraco central: con 4 m el «más cercano» de main
	# (radio 4,2) hacía fácil atracar queriendo un café.
	_interact("bar_cafe", "Acción: café solo (2 €, +salud)", Vector3(-1105.5, 0, INTERIOR_Z - 3.6))
	_interact("bar_bocadillo", "Acción: bocadillo de tortilla (5 €, +salud)", Vector3(-1094.5, 0, INTERIOR_Z - 3.6))
	_interact("atraco:bar", "Acción: atracar el bar (delito)", Vector3(-1100, 0, INTERIOR_Z - 3.4))
	# --- Casa del jugador (anónima, Virgen del Campo): dormir dentro
	var casa := _room("casa", -900, 18, 16, 6, Color(0.93, 0.88, 0.78), Color(0.62, 0.48, 0.34),
		"TU CASA · VIRGEN DEL CAMPO", house + Vector3(0, 1, 9.5))
	_box(casa, Vector3(3.4, 0.9, 6.2), Vector3(-6.2, 0.75, -3.6), MaterialsFactory.solid(Color(0.55, 0.62, 0.78), 0.9))
	_box(casa, Vector3(3.4, 0.5, 1.6), Vector3(-6.2, 1.25, -6.0), MaterialsFactory.solid(Color(0.96, 0.95, 0.92), 0.9), 0, false)
	_box(casa, Vector3(5.6, 1.5, 2.2), Vector3(4.8, 1.05, 3.8), MaterialsFactory.solid(Color(0.45, 0.55, 0.48), 0.95))
	_box(casa, Vector3(4.6, 2.7, 0.25), Vector3(4.8, 2.6, 6.6), MaterialsFactory.solid(Color(0.10, 0.16, 0.24), 0.2, 0.4, 0.7), 0, false)
	_box(casa, Vector3(6.5, 1.2, 1.6), Vector3(4.6, 0.9, -6.6), MaterialsFactory.solid(Color(0.88, 0.86, 0.82), 0.6))
	_table(casa, Vector3(-1.5, 0, 1.5))
	_interact("casa", "Acción: dormir y guardar", Vector3(-906.2, 0, INTERIOR_Z - 1.0))
	_interact("casa_cocina", "Acción: picar algo de la nevera (+salud)", Vector3(-895.4, 0, INTERIOR_Z - 4.6))
	# --- Tres kebabs de Alcañiz: interior con rollo girando y compra
	var kebab_names := ["KEBAB ALCAÑIZ", "DÖNER PALACE", "KEBAB EL CASTILLO"]
	var kebab_colors := [Color(0.85, 0.35, 0.18), Color(0.20, 0.55, 0.45), Color(0.55, 0.30, 0.70)]
	for i in range(3):
		var slot := -700.0 + float(i) * 200.0
		var exit_pos := Vector3(alcaniz.x - 250 + float(i) * 26.0 + 7.5, 1, alcaniz.y + 95 + 11.0)
		var kb := _room("kebab_%d" % i, slot, 18, 16, 6, Color(0.92, 0.87, 0.76), Color(0.60, 0.52, 0.42),
			kebab_names[i], exit_pos)
		_box(kb, Vector3(12, 1.2, 1.7), Vector3(0, 0.9, -4.6), MaterialsFactory.solid(Color(0.85, 0.88, 0.90), 0.35, 0.6))
		_box(kb, Vector3(12, 0.9, 0.3), Vector3(0, 5.0, -7.6), MaterialsFactory.solid(kebab_colors[i], 0.7), 0, false)
		var meat := _cylinder(kb, 0.55, 0.72, 2.5, Vector3(-4.6, 2.5, -6.2),
			MaterialsFactory.solid(Color(0.55, 0.32, 0.18), 0.75), false, 14)
		animated.append({"node": meat, "kind": "spin_y", "speed": 1.4})
		_box(kb, Vector3(0.25, 2.9, 1.4), Vector3(-5.75, 2.4, -6.2),
			MaterialsFactory.solid(Color(1, 0.35, 0.12), 0.5, 0.0, 2.2), 0, false)
		for tx in [-5.0, 0.0, 5.0]:
			_table(kb, Vector3(tx, 0, 2.5))
		_interact("kebab_%d" % i, "Acción: comprar kebab (6 €)", Vector3(slot, 0, INTERIOR_Z - 2.6))
	# --- Laboratorio del Cristalero (interior completo; fuera queda el frente)
	var lab := _room("laboratorio", -100, 22, 18, 7, Color(0.88, 0.92, 0.94), Color(0.62, 0.66, 0.70),
		"LABORATORIO DEL CRISTALERO", calandina + Vector3(40, 1, 42.5))
	_box(lab, Vector3(14, 1.1, 2.4), Vector3(0, 0.9, -4.5), MaterialsFactory.solid(Color(0.92, 0.94, 0.95), 0.4, 0.2))
	_box(lab, Vector3(14, 1.1, 2.4), Vector3(0, 0.9, 2.5), MaterialsFactory.solid(Color(0.92, 0.94, 0.95), 0.4, 0.2))
	var flask_colors := [Color(0.25, 0.75, 0.95), Color(0.55, 0.95, 0.45), Color(0.95, 0.45, 0.85), Color(1, 0.75, 0.3)]
	for i in range(8):
		var flask := _cylinder(lab, 0.16, 0.42, 1.1, Vector3(-5.6 + float(i) * 1.6, 2.0, -4.5 if i % 2 == 0 else 2.5),
			MaterialsFactory.solid(flask_colors[i % 4], 0.2, 0.1, 0.9), false, 12)
		animated.append({"node": flask, "kind": "bob", "speed": 1.5 + float(i) * 0.2})
	for i in range(6):
		var crystal := _cylinder(lab, 0.02, 0.36, 1.5, Vector3(-7.5 + float(i) * 1.5, 1.9, -7.6),
			MaterialsFactory.solid(Color(0.65, 0.90, 1.0), 0.12, 0.4, 0.8), false, 6)
		crystal.rotation.z = sin(float(i) * 2.0) * 0.22
	_box(lab, Vector3(10, 0.25, 1.6), Vector3(-3.8, 1.15, -7.6), MaterialsFactory.solid(Color(0.45, 0.50, 0.56), 0.5, 0.4), 0, false)
	_interact("laboratorio", "Acción: cristal con el Cristalero (3 pasos)", Vector3(-100, 0, INTERIOR_Z - 1.8))
	# --- Museo Minero de Andorra: castillete + vagoneta fuera y dentro
	var museo_door := Vector3(andorra.x - 330, 0, andorra.y + 158)
	_door_prop(museo_door, Color(0.35, 0.30, 0.26))
	add_sign("MUSEO MINERO DE ANDORRA", museo_door + Vector3(0, 7.5, 0), 120, Color(1, 0.88, 0.60), 0.02)
	_interact("door:museo", "Acción: entrar al Museo Minero", museo_door + Vector3(0, 0, 1.8))
	_castillete(Vector3(andorra.x - 312, 0, andorra.y + 156), 0.85)
	_vagoneta(Vector3(andorra.x - 320, 0, andorra.y + 166), false)
	var mu := _room("museo", 100, 26, 22, 9, Color(0.72, 0.66, 0.58), Color(0.45, 0.40, 0.34),
		"MUSEO MINERO DE ANDORRA", museo_door + Vector3(0, 1, 4.2))
	_castillete(Vector3(100 - 7.5, 0.3, INTERIOR_Z - 5), 0.62)
	_vagoneta(Vector3(100 + 5.5, 0.3, INTERIOR_Z - 3), true)
	for i in range(4):
		_box(mu, Vector3(3.6, 2.6, 0.25), Vector3(-9.0 + float(i) * 6.0, 3.2, -10.6),
			MaterialsFactory.solid(Color(0.92, 0.88, 0.78), 0.85), 0, false)
		_cylinder(mu, 0.5, 0.9, 1.1, Vector3(-9.0 + float(i) * 6.0, 0.85, -8.6),
			MaterialsFactory.solid(Color(0.12, 0.12, 0.13), 0.95), true, 12)
	_interact("museo_visita", "Acción: visita guiada del museo (+€)", Vector3(100, 0, INTERIOR_Z + 3.5))

func _castillete(base: Vector3, scale_v: float) -> void:
	var root := Node3D.new()
	root.position = base
	root.scale = Vector3.ONE * scale_v
	add_child(root)
	var steel := MaterialsFactory.solid(Color(0.38, 0.34, 0.30), 0.55, 0.6)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var leg := _box(root, Vector3(0.45, 13, 0.45), Vector3(sx * 2.6, 6.5, sz * 2.6), steel, 0, false)
			leg.rotation.z = -sx * 0.10
			leg.rotation.x = sz * 0.10
	_box(root, Vector3(4.6, 0.5, 4.6), Vector3(0, 12.6, 0), steel, 0, false)
	var wheel := _cylinder(root, 1.7, 1.7, 0.35, Vector3(0, 11.2, 0), steel, false, 20)
	wheel.rotation.x = PI * 0.5
	animated.append({"node": wheel, "kind": "spin", "speed": 0.35})
	_box(root, Vector3(3.2, 2.6, 3.2), Vector3(0, 1.6, 0), MaterialsFactory.solid(Color(0.20, 0.18, 0.17), 0.8), 0, true)

func _vagoneta(base: Vector3, animated_move: bool) -> void:
	var root := Node3D.new()
	root.position = base
	add_child(root)
	var steel := MaterialsFactory.solid(Color(0.42, 0.40, 0.38), 0.5, 0.6)
	_box(root, Vector3(2.4, 1.1, 1.5), Vector3(0, 0.95, 0), steel, 0, false)
	_cylinder(root, 0.2, 0.95, 0.7, Vector3(0, 1.75, 0), MaterialsFactory.solid(Color(0.10, 0.10, 0.11), 1.0), false, 12)
	for wx in [-0.85, 0.85]:
		for wz in [-0.62, 0.62]:
			var wheel := _cylinder(root, 0.34, 0.34, 0.16, Vector3(wx, 0.34, wz),
				MaterialsFactory.solid(Color(0.15, 0.15, 0.16), 0.6, 0.5), false, 14)
			wheel.rotation.x = PI * 0.5
	for rz in [-0.62, 0.62]:
		_box(root, Vector3(9, 0.14, 0.14), Vector3(0, 0.10, rz), steel, 0, false)
	if animated_move:
		animated.append({"node": root, "kind": "vagoneta", "base_x": base.x, "speed": 1.0})

# ------------------------------------------------------------- props actividad
func _vandal_prop(pos: Vector3, kind: String) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	if kind == "contenedor":
		_box(root, Vector3(2.2, 1.5, 1.3), Vector3(0, 0.95, 0), MaterialsFactory.solid(Color(0.20, 0.48, 0.28), 0.7))
		_box(root, Vector3(2.3, 0.22, 1.4), Vector3(0, 1.8, 0), MaterialsFactory.solid(Color(0.16, 0.38, 0.22), 0.7), 0, false)
	else:
		_cylinder(root, 0.09, 0.09, 3.0, Vector3(0, 1.5, 0), MaterialsFactory.solid(Color(0.45, 0.47, 0.50), 0.5, 0.6), true, 8)
		_box(root, Vector3(1.9, 1.3, 0.14), Vector3(0, 2.7, 0), MaterialsFactory.solid(Color(0.92, 0.80, 0.55), 0.85), 0, false)
	var idx := vandal_props.size()
	vandal_props.append({"node": root, "pos": pos, "done": false, "kind": kind})
	_interact("vandalismo_%d" % idx, "Acción: vandalizar " + kind + " (delito)", pos + Vector3(0, 0, 1.9), {"index": idx})

func _build_activity_props(calandina: Vector3, alcaniz: Vector2, andorra: Vector2) -> void:
	# Vandalismo: contenedores y carteles propios.
	_vandal_prop(Vector3(24, 0, 134), "contenedor")
	_vandal_prop(Vector3(64, 0, 116), "contenedor")
	_vandal_prop(Vector3(50, 0, 142), "cartel")
	_vandal_prop(calandina + Vector3(16, 0, 50), "contenedor")
	_vandal_prop(calandina + Vector3(-60, 0, 48), "cartel")
	_vandal_prop(Vector3(alcaniz.x - 268, 0, alcaniz.y + 108), "contenedor")
	_vandal_prop(Vector3(andorra.x - 338, 0, andorra.y + 176), "cartel")
	# Tambor/bombo de la Rompida en la plaza.
	var drum := Node3D.new()
	drum.position = Vector3(48, 0, 118)
	add_child(drum)
	var shell := _cylinder(drum, 1.05, 1.05, 1.15, Vector3(0, 1.05, 0),
		MaterialsFactory.solid(Color(0.55, 0.18, 0.16), 0.6), true, 20)
	shell.rotation.x = PI * 0.5
	_cylinder(drum, 0.95, 0.95, 0.10, Vector3(0, 1.05, 0.60),
		MaterialsFactory.solid(Color(0.94, 0.90, 0.82), 0.85), false, 20).rotation.x = PI * 0.5
	_box(drum, Vector3(1.8, 0.5, 1.2), Vector3(0, 0.28, 0), MaterialsFactory.solid(Color(0.35, 0.24, 0.15), 0.85))
	add_sign("🥁 BOMBO DE LA ROMPIDA", Vector3(48, 3.6, 118), 84, Color(1, 0.90, 0.72), 0.014)
	_interact("tambor", "Acción: tocar el bombo (ritmo con E)", Vector3(48, 0, 120.2))
	# Pista de petanca.
	var pista := Node3D.new()
	pista.position = Vector3(32, 0, 116)
	add_child(pista)
	_box(pista, Vector3(13, 0.16, 3.4), Vector3(0, 0.10, 0), MaterialsFactory.solid(Color(0.76, 0.66, 0.50), 1.0), 0, false)
	for bx in [-5.8, 5.8]:
		_box(pista, Vector3(0.3, 0.5, 3.4), Vector3(bx, 0.28, 0), MaterialsFactory.solid(Color(0.50, 0.38, 0.24), 0.9), 0, false)
	add_sign("PETANCA", Vector3(32, 2.8, 116), 84, Color(1, 0.93, 0.80), 0.014)
	_interact("petanca", "Acción: partida de petanca", Vector3(26.5, 0, 116))
	# Pesca junto a Los Arcos / Guadalope: muellecito y caña apoyada.
	var muelle := Node3D.new()
	muelle.position = Vector3(1268, 0, 768)
	add_child(muelle)
	_box(muelle, Vector3(7, 0.35, 3), Vector3(0, 0.55, 0), MaterialsFactory.solid(Color(0.52, 0.38, 0.24), 0.9))
	for px in [-3.0, 3.0]:
		_cylinder(muelle, 0.16, 0.16, 1.2, Vector3(px, 0.3, 1.2), MaterialsFactory.solid(Color(0.40, 0.30, 0.20), 0.9), false, 8)
	var rod := _cylinder(muelle, 0.03, 0.05, 3.4, Vector3(1.8, 1.7, 0.6),
		MaterialsFactory.solid(Color(0.25, 0.35, 0.55), 0.5), false, 6)
	rod.rotation.z = -0.7
	add_sign("🎣 PESCA · GUADALOPE", Vector3(1268, 4.2, 768), 96, Color(0.85, 0.95, 1), 0.016)
	_interact("pesca", "Acción: pescar en el Guadalope", Vector3(1268, 0, 771.5))
	# Miradores fotográficos.
	_mirador(Vector3(1283, 0, 758), "foto_arcos", "📸 MIRADOR DE LOS ARCOS")
	_mirador(Vector3(-3, 0, 166), "foto_pilar", "📸 MIRADOR DEL PILAR")
	_mirador(Vector3(andorra.x + 534, 0, andorra.y + 622), "foto_termica", "📸 MIRADOR DE LA TÉRMICA")
	# Carrera de aros por la plaza y alrededores.
	ring_points = [Vector3(42, 2.2, 134), Vector3(64, 2.2, 122), Vector3(52, 2.2, 104),
		Vector3(28, 2.2, 108), Vector3(20, 2.2, 128), Vector3(42, 2.2, 144)]
	for rp in ring_points:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.55
		torus.outer_radius = 1.85
		ring.mesh = torus
		ring.material_override = MaterialsFactory.solid(Color(1, 0.72, 0.20), 0.4, 0.2, 0.9)
		ring.position = rp
		add_child(ring)
		animated.append({"node": ring, "kind": "spin_y", "speed": 0.7})
	add_sign("🏁 CARRERA DE AROS", Vector3(42, 5.4, 134), 96, Color(1, 0.88, 0.55), 0.016)
	_interact("aros", "Acción: carrera de aros contrarreloj", Vector3(42, 0, 136.5))

func _mirador(pos: Vector3, id_value: String, label: String) -> void:
	var root := Node3D.new()
	root.position = pos
	add_child(root)
	_box(root, Vector3(3.4, 0.3, 3.4), Vector3(0, 0.18, 0), MaterialsFactory.solid(Color(0.66, 0.60, 0.50), 0.95), 0, false)
	_cylinder(root, 0.09, 0.09, 1.5, Vector3(0, 0.95, 0), MaterialsFactory.solid(Color(0.30, 0.32, 0.36), 0.5, 0.6), true, 8)
	_box(root, Vector3(0.85, 0.55, 0.45), Vector3(0, 1.85, 0), MaterialsFactory.solid(Color(0.16, 0.16, 0.18), 0.4, 0.5), 0, false)
	add_sign(label, pos + Vector3(0, 3.6, 0), 84, Color(0.90, 0.96, 1), 0.014)
	_interact(id_value, "Acción: hacer la foto del mirador", pos + Vector3(0, 0, 2.2))
