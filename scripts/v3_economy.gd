class_name V3Economy
extends Node3D
## Bloque 3 v3: economía, negocios, propiedades y vehículos nuevos.
##
## Integración (la hace main.gd, aquí NO se toca main):
##   var eco := V3Economy.new(); add_child(eco)   # en el origen, sin offset
##   eco.state = <dict guardado o {}>             # opcional, antes de build
##   eco.build(self)
##   interactables += eco.interactables           # {id, label, pos} como siempre
##   vehicles += eco.new_vehicles                 # quad / tractor / bomberos
##   # en _process: eco.update(delta, _actor_pos())
##   #   y si eco.last_event != "": _toast(eco.last_event); eco.last_event = ""
##   # en _do_action: si id.begins_with("v3:"): _toast(eco.handle_action(id, self))
##   # al dormir/cambiar de día: money += eco.daily_income(day_index)
##   # pausa: eco.economy_text() · guardar: eco.state (Dictionary plano)
##
## Todo el dinero/salud se toca con get/set defensivo sobre main_ref.
## Precios pensados para misiones de 80-240 €: ahorrar varias misiones
## por propiedad, negocio que se paga solo en ~9 días de juego.

const PLAZA := Vector3(42, 0, 126)
const HOUSE_POS := Vector3(-71, 0, 8)
const CALANDINA := Vector3(63, 0, -498)
const ALCANIZ := Vector2(3000, -2200)
const ANDORRA := Vector2(-3200, -2000)

const PRICE_GARAJE := 600
const PRICE_CASA_ALCANIZ := 1500
const PRICE_CASA_ANDORRA := 1200
const PRICE_KEBAB := [800, 600, 1000]        # nivel 1, mejora a 2, mejora a 3
const INCOME_KEBAB := [0, 90, 160, 260]      # €/día según nivel
const PRICE_PINTAR := 80
const PRICE_MOTOR := 300
const MOTOR_MAX := 3
const PRICE_EXAMEN := 40
const PRICE_EXAMEN_REPETIR := 20
const COSECHA_LOTE := 5                      # cajas por compra
const COSECHA_MAX := 50
const PAINT_PALETTE := [
	Color(0.85, 0.16, 0.14), Color(0.16, 0.42, 0.85), Color(0.18, 0.62, 0.30),
	Color(0.98, 0.62, 0.18), Color(0.55, 0.28, 0.78), Color(0.95, 0.90, 0.82),
	Color(0.12, 0.12, 0.14), Color(0.98, 0.45, 0.62),
]

var interactables: Array = []
var new_vehicles: Array = []
var state: Dictionary = {}
var peach_price := 12.5                      # €/caja, fluctúa 8..20
var last_event := ""                         # toast pendiente para main
var hose_active := false
var exam_active := false
var exam_index := 0

var _main: Node = null
var _built := false
var _elapsed := 0.0
var _price_timer := 0.0
var _trade_block := 0.0                      # anti-flip compra->venta instantánea
var _kebab_free_timer := 0.0
var _mat_cache: Dictionary = {}
var _signs: Dictionary = {}                  # clave -> Label3D actualizable
var _garaje_extra: Node3D = null
var _price_sign: Label3D = null
var _hose: GPUParticles3D = null
var _hose_truck: GameVehicle = null
var _hose_timer := 0.0
var _wet_cooldowns: Dictionary = {}
var _exam_points: Array = []
var _exam_rings: Array = []
var _exam_cones: Array = []
var _exam_timer := 0.0
var _exam_hits := 0
var _exam_attempts := 0
var _cone_cooldowns: Dictionary = {}
var _prev_actor := Vector3.ZERO
var _world_probe_timer := 0.0

# ------------------------------------------------------------------ estado
func _ensure_state() -> void:
	var defaults := {
		"garaje_ampliado": false, "casa_alcaniz": false, "casa_andorra": false,
		"negocio_nivel": 0, "cosecha": 0, "coche_color": [], "coche_mejora": 0,
		"autoescuela_aprobada": false, "dia_cobrado": -1,
	}
	for key in defaults.keys():
		if not state.has(key):
			state[key] = defaults[key]
	# Guardado corrupto/editado no debe romper índices ni precios.
	state["negocio_nivel"] = clampi(int(state["negocio_nivel"]), 0, 3)
	state["cosecha"] = clampi(int(state["cosecha"]), 0, COSECHA_MAX)
	state["coche_mejora"] = clampi(int(state["coche_mejora"]), 0, MOTOR_MAX)
	state["dia_cobrado"] = int(state["dia_cobrado"])
	for key in ["garaje_ampliado", "casa_alcaniz", "casa_andorra",
			"autoescuela_aprobada"]:
		state[key] = bool(state[key])
	if not (state["coche_color"] is Array) \
			or (state["coche_color"] as Array).size() < 3:
		state["coche_color"] = []

func _has(obj: Object, prop: String) -> bool:
	if obj == null:
		return false
	for p in obj.get_property_list():
		if String(p.get("name", "")) == prop:
			return true
	return false

func _money(main_ref: Node) -> int:
	if _has(main_ref, "money"):
		return int(main_ref.get("money"))
	return 0

func _spend(main_ref: Node, price: int) -> bool:
	if _money(main_ref) < price:
		return false
	main_ref.set("money", _money(main_ref) - price)
	return true

func _earn(main_ref: Node, amount: int) -> void:
	if _has(main_ref, "money"):
		main_ref.set("money", _money(main_ref) + amount)

func _heal(main_ref: Node, amount: float) -> void:
	if _has(main_ref, "health"):
		main_ref.set("health", minf(100.0, float(main_ref.get("health")) + amount))

func _no_money(price: int, main_ref: Node) -> String:
	return "No te llega: cuesta %d € y llevas %d €. A por misiones 🍑" % [
		price, _money(main_ref)]

# ------------------------------------------------------------------ build
func build(main_ref: Node) -> void:
	_ensure_state()
	_main = main_ref
	if _built:
		_refresh_signs()
		return
	_built = true
	_build_market()
	_build_taller()
	_build_autoescuela()
	_build_garaje_ampliado()
	_build_casa_venta("alcaniz", Vector3(ALCANIZ.x - 200, 0, ALCANIZ.y + 145),
		PRICE_CASA_ALCANIZ, "Alcañiz")
	_build_casa_venta("andorra", Vector3(ANDORRA.x - 300, 0, ANDORRA.y + 215),
		PRICE_CASA_ANDORRA, "Andorra")
	_build_kebab_propio()
	_build_parque_bomberos()
	_spawn_new_vehicles()
	_build_hose()
	_refresh_signs()
	apply_car_upgrades(main_ref)

func _mat(color: Color, rough: float = 0.85, emission: float = 0.0) -> Material:
	var key := "%s|%.2f|%.2f" % [color.to_html(), rough, emission]
	if not _mat_cache.has(key):
		_mat_cache[key] = MaterialsFactory.solid(color, rough, 0.0, emission)
	return _mat_cache[key]

func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color,
		yaw: float = 0.0, collide: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _mat(color)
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

func _cyl(parent: Node3D, radius: float, height: float, pos: Vector3,
		color: Color, top_radius: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius if top_radius < 0.0 else top_radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 14
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func _sign(text: String, pos: Vector3, color: Color = Color(1, 0.95, 0.82),
		size_px: int = 96) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size_px
	l.pixel_size = 0.011
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(0.10, 0.07, 0.04, 0.92)
	l.position = pos
	l.visibility_range_end = 300.0
	add_child(l)
	return l

func _board(text: String, pos: Vector3, color: Color) -> Label3D:
	# Cartelito de venta a altura de ojos + poste.
	_cyl(self, 0.05, 1.7, pos + Vector3(0, 0.85, 0), Color(0.35, 0.25, 0.16))
	_box(self, Vector3(1.9, 0.95, 0.08), pos + Vector3(0, 1.75, 0), color)
	return _sign(text, pos + Vector3(0, 1.78, 0), Color.WHITE, 64)

func _interact(id_value: String, label: String, pos: Vector3) -> void:
	interactables.append({"id": id_value, "label": label, "pos": pos})

func _build_market() -> void:
	var base := PLAZA + Vector3(-14, 0, 10)  # (28,0,136)
	var root := Node3D.new()
	root.position = base
	add_child(root)
	_box(root, Vector3(6.4, 1.05, 2.2), Vector3(0, 0.55, 0),
		Color(0.62, 0.44, 0.26), 0, true)
	for sx in [-2.9, 2.9]:
		for sz in [-1.5, 1.5]:
			_cyl(root, 0.07, 3.1, Vector3(sx, 1.55, sz), Color(0.40, 0.28, 0.16))
	for i in range(6):  # toldo a rayas melocotón/blanco
		_box(root, Vector3(1.15, 0.10, 3.8), Vector3(-2.9 + float(i) * 1.16, 3.2, 0),
			Color(0.98, 0.55, 0.25) if i % 2 == 0 else Color(0.97, 0.94, 0.88))
	for i in range(4):  # cajas con melocotones
		var cx := -2.4 + float(i) * 1.6
		_box(root, Vector3(1.35, 0.55, 1.35), Vector3(cx, 1.35, 0),
			Color(0.72, 0.52, 0.30))
		for j in range(4):
			var s := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.21
			sm.height = 0.42
			sm.radial_segments = 10
			sm.rings = 6
			s.mesh = sm
			s.material_override = _mat(Color(0.98, 0.62, 0.30), 0.55)
			s.position = Vector3(cx - 0.3 + float(j % 2) * 0.6, 1.78,
				-0.3 + float(j / 2) * 0.6)
			root.add_child(s)
	_sign("MERCADO DEL MELOCOTÓN", base + Vector3(0, 4.3, 0),
		Color(1, 0.80, 0.50), 110)
	_price_sign = _sign("", base + Vector3(0, 3.55, 1.9), Color(0.85, 1, 0.85), 72)
	_board("COMPRAR\nCOSECHA", base + Vector3(-4.6, 0, 3.2), Color(0.20, 0.50, 0.28))
	_interact("v3:mercado_melocoton",
		"Acción: vender tu cosecha al precio del día", base + Vector3(0, 0, 3.4))
	_interact("v3:mercado_comprar",
		"Acción: comprar %d cajas baratas para revender" % COSECHA_LOTE,
		base + Vector3(-4.6, 0, 3.4))

func _build_taller() -> void:
	var base := HOUSE_POS + Vector3(28, 0, 18)  # (-43,0,26)
	var root := Node3D.new()
	root.position = base
	add_child(root)
	_box(root, Vector3(15, 6.5, 0.6), Vector3(0, 3.25, -5.5),
		Color(0.78, 0.74, 0.68), 0, true)
	for sx in [-7.2, 7.2]:
		_box(root, Vector3(0.6, 6.5, 11), Vector3(sx, 3.25, 0),
			Color(0.78, 0.74, 0.68), 0, true)
	_box(root, Vector3(16, 0.5, 12.5), Vector3(0, 6.7, 0), Color(0.30, 0.32, 0.38))
	_box(root, Vector3(15, 1.6, 0.4), Vector3(0, 5.6, 5.5), Color(0.85, 0.45, 0.12))
	# Elevador con un coche paciente encima.
	for sx in [-2.6, 2.6]:
		_box(root, Vector3(0.45, 3.4, 0.45), Vector3(sx - 2.5, 1.7, 0),
			Color(0.20, 0.45, 0.75), 0, true)
	_box(root, Vector3(3.6, 0.18, 5.2), Vector3(-2.5, 1.55, 0), Color(0.35, 0.37, 0.42))
	_box(root, Vector3(1.8, 0.6, 4.2), Vector3(-2.5, 2.0, 0), Color(0.45, 0.55, 0.65))
	_box(root, Vector3(1.6, 0.55, 2.0), Vector3(-2.5, 2.55, 0.1), Color(0.15, 0.22, 0.32))
	for sx in [-0.82, 0.82]:
		for wz in [-1.4, 1.4]:
			var w := _cyl(root, 0.36, 0.26, Vector3(-2.5 + sx, 1.78, wz),
				Color(0.10, 0.10, 0.11))
			w.rotation.z = PI * 0.5
	for i in range(3):  # pila de neumáticos
		_cyl(root, 0.42, 0.30, Vector3(5.6, 0.16 + float(i) * 0.32, 3.6),
			Color(0.10, 0.10, 0.11))
	_sign("TALLER EL MELOCOTÓN", base + Vector3(0, 7.9, 4), Color(1, 0.85, 0.45), 120)
	_board("PINTAR\n%d €" % PRICE_PINTAR, base + Vector3(-3, 0, 7.6),
		Color(0.55, 0.28, 0.78))
	_board("MOTOR\n%d €" % PRICE_MOTOR, base + Vector3(3, 0, 7.6),
		Color(0.75, 0.22, 0.18))
	_interact("v3:taller", "Acción: pintar tu coche guardado (%d €)" % PRICE_PINTAR,
		base + Vector3(-3, 0, 7.8))
	_interact("v3:taller_motor",
		"Acción: mejora de motor (%d €, máx. %d)" % [PRICE_MOTOR, MOTOR_MAX],
		base + Vector3(3, 0, 7.8))

func _build_autoescuela() -> void:
	var base := PLAZA + Vector3(30, 0, -22)  # (72,0,104)
	var root := Node3D.new()
	root.position = base
	add_child(root)
	_box(root, Vector3(9, 4.6, 7), Vector3(0, 2.3, -6), Color(0.92, 0.90, 0.82), 0, true)
	_box(root, Vector3(9.8, 0.5, 7.8), Vector3(0, 4.85, -6), Color(0.20, 0.45, 0.75))
	_box(root, Vector3(7.5, 1.1, 0.3), Vector3(0, 3.6, -2.4), Color(0.20, 0.45, 0.75))
	_sign("AUTOESCUELA EL BOMBO", base + Vector3(0, 6.2, -4), Color(0.75, 0.88, 1), 110)
	_board("EXAMEN\n%d €" % PRICE_EXAMEN, base + Vector3(0, 0, 1.5),
		Color(0.20, 0.45, 0.75))
	_interact("v3:autoescuela",
		"Acción: examen de conducir (%d €, 4 aros)" % PRICE_EXAMEN,
		base + Vector3(0, 0, 1.8))
	# Circuito: 4 aros en rectángulo + slalom de conos en el lado sur.
	_exam_points = [base + Vector3(6, 0, 8), base + Vector3(30, 0, 8),
		base + Vector3(30, 0, 34), base + Vector3(6, 0, 34)]
	for p in _exam_points:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.55
		torus.outer_radius = 1.85
		torus.rings = 24
		torus.ring_segments = 8
		ring.mesh = torus
		ring.material_override = _mat(Color(0.55, 0.55, 0.58), 0.6)
		ring.position = p + Vector3(0, 1.9, 0)
		add_child(ring)
		_exam_rings.append(ring)
	for i in range(6):
		var cone_pos := base + Vector3(9 + float(i) * 3.6, 0, 21)
		_cyl(self, 0.30, 0.75, cone_pos + Vector3(0, 0.38, 0),
			Color(0.98, 0.45, 0.12), 0.03)
		_cyl(self, 0.19, 0.18, cone_pos + Vector3(0, 0.42, 0),
			Color(0.97, 0.96, 0.93), 0.15)
		_exam_cones.append(cone_pos)

func _build_garaje_ampliado() -> void:
	# Marquesina extra al norte del garaje actual; visible solo si se compra.
	_garaje_extra = Node3D.new()
	_garaje_extra.position = HOUSE_POS + Vector3(11, 0, -9)
	add_child(_garaje_extra)
	_box(_garaje_extra, Vector3(7, 0.25, 11), Vector3(0, 0.13, 0),
		Color(0.55, 0.54, 0.50))
	_box(_garaje_extra, Vector3(7.6, 0.35, 11.6), Vector3(0, 3.6, 0),
		Color(0.35, 0.50, 0.35))
	for gx in [-3.3, 3.3]:
		for gz in [-5.2, 5.2]:
			_box(_garaje_extra, Vector3(0.35, 3.6, 0.35), Vector3(gx, 1.8, gz),
				Color(0.40, 0.28, 0.18), 0, true)
	_signs["garaje"] = _board("AMPLIAR GARAJE\n%d €" % PRICE_GARAJE,
		HOUSE_POS + Vector3(11, 0, 13.2), Color(0.35, 0.50, 0.35))
	_interact("v3:garaje_ampliado",
		"Acción: ampliar el garaje (%d €)" % PRICE_GARAJE,
		HOUSE_POS + Vector3(11, 0, 13.6))

func _build_casa_venta(key: String, base: Vector3, price: int, town: String) -> void:
	var root := Node3D.new()
	root.position = base
	add_child(root)
	_box(root, Vector3(11, 7, 10), Vector3(0, 3.5, 0), Color(0.93, 0.87, 0.75), 0, true)
	_box(root, Vector3(12, 0.7, 11), Vector3(0, 7.3, 0), Color(0.62, 0.32, 0.22))
	_box(root, Vector3(1.6, 3.2, 0.25), Vector3(0, 1.6, 5.1), Color(0.35, 0.20, 0.12))
	for sx in [-3.2, 3.2]:
		_box(root, Vector3(1.5, 1.6, 0.18), Vector3(sx, 4.4, 5.05),
			Color(0.35, 0.55, 0.70))
	_signs["casa_" + key] = _sign("SE VENDE · %d €" % price,
		base + Vector3(0, 9.2, 0), Color(1, 0.85, 0.45), 120)
	_board("SE VENDE\n%d €" % price, base + Vector3(4.5, 0, 7.5),
		Color(0.75, 0.22, 0.18))
	_interact("v3:casa_" + key,
		"Acción: comprar casa en %s (%d €)" % [town, price], base + Vector3(0, 0, 7.8))

func _build_kebab_propio() -> void:
	# El cuarto kebab de Alcañiz: el tuyo, junto a los tres de siempre
	# (base existente en offset+(-250,95), locales cada 26 m).
	var base := Vector3(ALCANIZ.x - 172, 0, ALCANIZ.y + 95)  # (2828,0,-2105)
	var root := Node3D.new()
	root.position = base
	add_child(root)
	_box(root, Vector3(18, 7, 0.6), Vector3(0, 3.5, -7), Color(0.92, 0.86, 0.74), 0, true)
	for sx in [-9.0, 9.0]:
		_box(root, Vector3(0.6, 7, 14), Vector3(sx, 3.5, 0),
			Color(0.92, 0.86, 0.74), 0, true)
	_box(root, Vector3(19, 0.7, 15), Vector3(0, 7.3, 0), Color(0.85, 0.55, 0.12))
	_box(root, Vector3(18, 2.2, 0.5), Vector3(0, 6.0, 7), Color(0.85, 0.55, 0.12))
	_box(root, Vector3(11, 1.15, 1.6), Vector3(0, 0.85, 3.4), Color(0.85, 0.88, 0.90))
	var meat := _cyl(root, 0.72, 2.5, Vector3(-5.6, 2.4, 1.8),
		Color(0.55, 0.32, 0.18), 0.55)
	meat.rotation.z = 0.0
	_signs["kebab"] = _sign("SE TRASPASA · KEBAB %d €" % PRICE_KEBAB[0],
		base + Vector3(0, 9.0, 4), Color(1, 0.80, 0.50), 120)
	_interact("v3:negocio_kebab",
		"Acción: comprar/mejorar tu kebab de Alcañiz", base + Vector3(0, 0, 10.5))

func _build_parque_bomberos() -> void:
	var base := Vector3(110, 0, 150)
	var root := Node3D.new()
	root.position = base
	add_child(root)
	_box(root, Vector3(18, 7.5, 0.6), Vector3(0, 3.75, -6), Color(0.88, 0.84, 0.78), 0, true)
	for sx in [-8.8, 8.8]:
		_box(root, Vector3(0.6, 7.5, 12), Vector3(sx, 3.75, 0),
			Color(0.88, 0.84, 0.78), 0, true)
	_box(root, Vector3(19, 0.6, 13), Vector3(0, 7.8, 0), Color(0.65, 0.16, 0.14))
	for sx in [-4.4, 4.4]:  # portones rojos
		_box(root, Vector3(6.4, 5.2, 0.35), Vector3(sx, 2.6, 6.0),
			Color(0.78, 0.14, 0.12), 0, true)
		for i in range(4):
			_box(root, Vector3(6.4, 0.12, 0.1), Vector3(sx, 1.1 + float(i) * 1.2, 6.22),
				Color(0.45, 0.08, 0.07))
	_box(root, Vector3(18, 1.5, 0.4), Vector3(0, 6.4, 6.0), Color(0.65, 0.16, 0.14))
	_sign("PARQUE DE BOMBEROS", base + Vector3(0, 9.6, 4), Color(1, 0.75, 0.65), 120)
	_board("MANGUERA\n¡AGUA!", base + Vector3(-6, 0, 10.5), Color(0.16, 0.42, 0.85))
	_interact("v3:bomberos_manguera",
		"Acción: manguera del camión de bomberos (chorro jugable)",
		base + Vector3(-6, 0, 10.8))

func _spawn_new_vehicles() -> void:
	# NO se añaden a main.vehicles: eso lo hace main con new_vehicles.
	var specs := [
		[Color(0.25, 0.55, 0.30), "Quad de la huerta", "quad",
			PLAZA + Vector3(18, 1.2, 26), 0.7],
		[Color(0.20, 0.50, 0.22), "Tractor de La Calandina", "tractor",
			CALANDINA + Vector3(-58, 1.2, 42), 1.57],
		[Color(0.80, 0.12, 0.10), "Camión de bomberos", "bomberos",
			Vector3(118, 1.2, 163), PI],  # mirando al sur, salida libre
	]
	for spec in specs:
		var v := GameVehicle.create(spec[0], false, spec[1], {"variant": spec[2]})
		add_child(v)
		v.position = spec[3]
		v.rotation.y = spec[4]
		v.process_mode = Node.PROCESS_MODE_PAUSABLE
		new_vehicles.append(v)
		if spec[2] == "bomberos":
			_hose_truck = v

func _build_hose() -> void:
	_hose = GPUParticles3D.new()
	_hose.amount = 240
	_hose.lifetime = 1.15
	_hose.local_coords = false
	_hose.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.32, -1).normalized()
	pm.spread = 3.5
	pm.initial_velocity_min = 16.0
	pm.initial_velocity_max = 20.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.damping_min = 0.4
	pm.damping_max = 0.8
	pm.scale_min = 0.7
	pm.scale_max = 1.5
	_hose.process_material = pm
	var drop := SphereMesh.new()
	drop.radius = 0.07
	drop.height = 0.14
	drop.radial_segments = 6
	drop.rings = 4
	drop.material = MaterialsFactory.solid(Color(0.45, 0.75, 1.0, 0.75), 0.15, 0.0, 0.6)
	_hose.draw_pass_1 = drop
	_hose.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 30, 60))
	add_child(_hose)

func _refresh_signs() -> void:
	_ensure_state()
	if _garaje_extra:
		_garaje_extra.visible = bool(state["garaje_ampliado"])
	if _signs.has("garaje"):
		(_signs["garaje"] as Label3D).text = "GARAJE AMPLIADO ✓" \
			if state["garaje_ampliado"] else "AMPLIAR GARAJE\n%d €" % PRICE_GARAJE
	for key in ["alcaniz", "andorra"]:
		if _signs.has("casa_" + key):
			var price := PRICE_CASA_ALCANIZ if key == "alcaniz" else PRICE_CASA_ANDORRA
			(_signs["casa_" + key] as Label3D).text = "TU CASA ✓" \
				if state["casa_" + key] else "SE VENDE · %d €" % price
	if _signs.has("kebab"):
		var nivel := int(state["negocio_nivel"])
		(_signs["kebab"] as Label3D).text = \
			"SE TRASPASA · KEBAB %d €" % PRICE_KEBAB[0] if nivel == 0 else \
			"KEBAB DE LA CASA · NIVEL %d 🌯" % nivel
	if _price_sign:
		_price_sign.text = "🍑 %.1f €/caja · tienes %d" % [
			peach_price, int(state["cosecha"])]

# ------------------------------------------------------------------ precios
func buy_price() -> int:
	return maxi(4, int(round(peach_price * 0.7)))

func prices_text() -> String:
	_ensure_state()
	var nivel := int(state["negocio_nivel"])
	var kebab := "sin comprar (%d €)" % PRICE_KEBAB[0] if nivel == 0 else \
		"nivel %d · %d €/día" % [nivel, INCOME_KEBAB[nivel]]
	if nivel > 0 and nivel < 3:
		kebab += " · mejora %d €" % PRICE_KEBAB[nivel]
	return "🍑 Melocotón: %.1f €/caja (compra a %d €) · Cosecha: %d cajas\n" \
		% [peach_price, buy_price(), int(state["cosecha"])] \
		+ "🌯 Kebab propio: %s · Garaje ampliado: %d € · Casas: Alcañiz %d € / Andorra %d €" \
		% [kebab, PRICE_GARAJE, PRICE_CASA_ALCANIZ, PRICE_CASA_ANDORRA]

func economy_text() -> String:
	_ensure_state()
	var nivel := int(state["negocio_nivel"])
	var color_txt := "de serie"
	var col: Array = state["coche_color"]
	if col.size() >= 3:
		color_txt = "#%02x%02x%02x" % [int(float(col[0]) * 255.0),
			int(float(col[1]) * 255.0), int(float(col[2]) * 255.0)]
	return "[b]Economía[/b]\n" \
		+ "🍑 Melocotón: [b]%.1f €/caja[/b] (fluctúa 8-20) · tu cosecha: %d cajas\n" \
		% [peach_price, int(state["cosecha"])] \
		+ "🌯 Kebab de Alcañiz: %s\n" % ("sin comprar" if nivel == 0 else
			"nivel %d · %d €/día" % [nivel, INCOME_KEBAB[nivel]]) \
		+ "🏠 Casas: Calanda ✓ · Alcañiz %s · Andorra %s\n" % [
			"✓" if state["casa_alcaniz"] else "—",
			"✓" if state["casa_andorra"] else "—"] \
		+ "🚗 Garaje ampliado: %s · coche: %s · motor +%d\n" % [
			"✓" if state["garaje_ampliado"] else "—", color_txt,
			int(state["coche_mejora"])] \
		+ "🎓 Autoescuela: %s" % ("aprobada ✓" if state["autoescuela_aprobada"]
			else "sin aprobar")

func daily_income(day_index: int) -> int:
	_ensure_state()
	if day_index <= int(state["dia_cobrado"]):
		return 0
	state["dia_cobrado"] = day_index
	# Solo devuelve el importe: main lo suma a money (y puede toastear).
	return INCOME_KEBAB[clampi(int(state["negocio_nivel"]), 0, 3)]

# ------------------------------------------------------------------ acciones
func handle_action(id_value: String, main_ref: Node) -> String:
	if main_ref == null:
		return ""
	_ensure_state()
	if main_ref != null:
		_main = main_ref
	match id_value:
		"v3:garaje_ampliado":
			if state["garaje_ampliado"]:
				return "Garaje ampliado: cabe otro coche y hasta el quad 🏠"
			if not _spend(main_ref, PRICE_GARAJE):
				return _no_money(PRICE_GARAJE, main_ref)
			state["garaje_ampliado"] = true
			_refresh_signs()
			return "¡Garaje ampliado! Marquesina nueva al norte (-%d €) 🏠" % PRICE_GARAJE
		"v3:casa_alcaniz", "v3:casa_andorra":
			var key := "casa_alcaniz" if id_value.ends_with("alcaniz") else "casa_andorra"
			var town := "Alcañiz" if key == "casa_alcaniz" else "Andorra"
			var price := PRICE_CASA_ALCANIZ if key == "casa_alcaniz" else PRICE_CASA_ANDORRA
			if state[key]:
				_heal(main_ref, 100.0)
				return "Tu casa de %s: siesta, ducha y salud a tope 🏠" % town
			if not _spend(main_ref, price):
				return _no_money(price, main_ref)
			state[key] = true
			_refresh_signs()
			return "¡Casa comprada en %s! Escrituras y llaves (-%d €) 🔑" % [town, price]
		"v3:negocio_kebab":
			var nivel := int(state["negocio_nivel"])
			if nivel >= 3:
				if _kebab_free_timer > 0.0:
					return "Tu kebab nivel 3: el rollo gira y la caja canta 🌯"
				_kebab_free_timer = 120.0
				_heal(main_ref, 45.0)
				return "Kebab de la casa, gratis para el jefe 🌯 (+45 salud)"
			var price: int = PRICE_KEBAB[nivel]
			if not _spend(main_ref, price):
				return _no_money(price, main_ref)
			state["negocio_nivel"] = nivel + 1
			_refresh_signs()
			return "¡Kebab propio nivel %d! Ingreso: %d €/día (-%d €) 🌯" % [
				nivel + 1, INCOME_KEBAB[nivel + 1], price]
		"v3:mercado_melocoton":
			var cajas := int(state["cosecha"])
			if cajas <= 0:
				return "Sin cosecha que vender. Compra cajas baratas o a la huerta 🍑"
			if _trade_block > 0.0:
				return "El mercado abre por tandas: espera %d s a que suden las cajas 🍑" \
					% int(ceil(_trade_block))
			var sold_price := peach_price
			var total := int(round(sold_price * float(cajas)))
			state["cosecha"] = 0
			_earn(main_ref, total)
			peach_price = clampf(peach_price * 0.88, 8.0, 20.0)  # saturas el mercado
			_refresh_signs()
			return "Vendidas %d cajas a %.1f €: +%d € 🍑" % [cajas, sold_price, total]
		"v3:mercado_comprar":
			var cajas := int(state["cosecha"])
			if cajas + COSECHA_LOTE > COSECHA_MAX:
				return "Almacén lleno (%d cajas máx.). Vende antes de comprar 🍑" % COSECHA_MAX
			var total := buy_price() * COSECHA_LOTE
			if not _spend(main_ref, total):
				return _no_money(total, main_ref)
			state["cosecha"] = cajas + COSECHA_LOTE
			_trade_block = 45.0
			_refresh_signs()
			return "Compradas %d cajas a %d € (-%d €). Revéndelas cuando suba el precio 🍑" \
				% [COSECHA_LOTE, buy_price(), total]
		"v3:taller":
			return _paint_car(main_ref)
		"v3:taller_motor":
			var mejora := int(state["coche_mejora"])
			if mejora >= MOTOR_MAX:
				return "Motor al máximo (+%d). Ya vuela, con cabeza 🏎️" % MOTOR_MAX
			if not _spend(main_ref, PRICE_MOTOR):
				return _no_money(PRICE_MOTOR, main_ref)
			state["coche_mejora"] = mejora + 1
			apply_car_upgrades(main_ref)
			return "Mejora de motor +%d instalada (-%d €) 🔧" % [mejora + 1, PRICE_MOTOR]
		"v3:autoescuela":
			return _start_exam(main_ref)
		"v3:bomberos_manguera":
			if not hose_active and _hose_truck != null \
					and is_instance_valid(_hose_truck) \
					and _hose_truck.is_inside_tree() \
					and _hose_truck.global_position.distance_to(
						Vector3(104, 0, 160.8)) > 45.0:
				# El chorro sale del camión: si está al otro lado del mapa,
				# abrir desde el cartel mojaba un sitio invisible.
				return "El camión está lejos: tráelo al parque para abrir la manguera 🚒"
			hose_active = not hose_active
			_hose_timer = 0.0
			if _hose:
				_hose.emitting = hose_active
			return "¡Manguera abierta! El chorro sale del camión 🚒💦" if hose_active \
				else "Manguera cerrada. Charcos de comedia incluidos 🚒"
	return ""

func _find_garage_vehicle(main_ref: Node) -> GameVehicle:
	var candidates: Array = []
	if _has(main_ref, "vehicles"):
		candidates.append_array(main_ref.get("vehicles"))
	candidates.append_array(new_vehicles)
	if _has(main_ref, "garage_saved"):
		var saved: Dictionary = main_ref.get("garage_saved")
		var saved_name := String(saved.get("name", ""))
		if saved_name != "":
			for v in candidates:
				if v is GameVehicle and (v as GameVehicle).display_name == saved_name:
					return v
	if _has(main_ref, "current_vehicle"):
		var cur: Variant = main_ref.get("current_vehicle")
		if cur is GameVehicle:
			return cur
	var best: GameVehicle = null
	var best_d := 1e9
	for v in candidates:
		if v is GameVehicle and not (v as GameVehicle).is_police:
			var vpos: Vector3 = (v as GameVehicle).global_position \
				if (v as Node).is_inside_tree() else (v as GameVehicle).position
			var d := (HOUSE_POS + Vector3(11, 0, 1)).distance_to(vpos)
			if d < best_d:
				best_d = d
				best = v
	return best

func _repaint(vehicle: GameVehicle, color: Color) -> int:
	var mat := MaterialsFactory.solid(color, 0.32, 0.65)
	mat.metallic_specular = 0.9
	var done := 0
	for child in vehicle.get_children():
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		var is_paint := bool(mi.get_meta("paint", false))
		if not is_paint:
			# Respaldo para vehículos construidos sin meta: pintura =
			# metálica con rugosidad media (cristal 0.08, cromo 0.25/0.9).
			var m := mi.material_override as StandardMaterial3D
			is_paint = m != null and m.metallic > 0.5 \
				and m.roughness > 0.2 and m.roughness < 0.45
		if is_paint:
			mi.material_override = mat
			mi.set_meta("paint", true)
			done += 1
	vehicle.set_meta("paint_color", color)
	return done

func _paint_car(main_ref: Node) -> String:
	var vehicle := _find_garage_vehicle(main_ref)
	if vehicle == null:
		return "No hay coche que pintar: guarda uno en el garaje primero 🚗"
	if _money(main_ref) < PRICE_PINTAR:
		return _no_money(PRICE_PINTAR, main_ref)
	# Siguiente color de la paleta tras el actual (si lo hay).
	var idx := 0
	var col: Array = state["coche_color"]
	if col.size() >= 3:
		var cur := Color(float(col[0]), float(col[1]), float(col[2]))
		for i in range(PAINT_PALETTE.size()):
			if PAINT_PALETTE[i].is_equal_approx(cur):
				idx = (i + 1) % PAINT_PALETTE.size()
				break
	var color: Color = PAINT_PALETTE[idx]
	var parts := _repaint(vehicle, color)
	if parts <= 0:
		return "Este vehículo no admite pintura en el taller 🚗"
	_spend(main_ref, PRICE_PINTAR)
	state["coche_color"] = [color.r, color.g, color.b]
	if _has(main_ref, "garage_saved"):
		var saved: Dictionary = main_ref.get("garage_saved")
		saved["color"] = [color.r, color.g, color.b]
		main_ref.set("garage_saved", saved)
	return "«%s» pintado de nuevo (-%d €, %d piezas) 🎨" % [
		vehicle.display_name, PRICE_PINTAR, parts]

## Reaplica color y motor guardados (llamar tras cargar partida / build).
func apply_car_upgrades(main_ref: Node) -> void:
	_ensure_state()
	var vehicle := _find_garage_vehicle(main_ref)
	if vehicle == null:
		return
	var col: Array = state["coche_color"]
	if col.size() >= 3:
		_repaint(vehicle, Color(float(col[0]), float(col[1]), float(col[2])))
	var base := float(vehicle.get_meta("base_engine", 460.0))
	vehicle.max_engine = base * (1.0 + 0.18 * float(int(state["coche_mejora"])))

func _start_exam(main_ref: Node) -> String:
	if state["autoescuela_aprobada"]:
		return "Carnet en la cartera. El examinador aún te saluda 🎓"
	if exam_active:
		return "Examen en curso: aro %d/4, quedan %d s 🎓" % [
			exam_index + 1, int(ceil(_exam_timer))]
	var price := PRICE_EXAMEN if _exam_attempts == 0 else PRICE_EXAMEN_REPETIR
	if not _spend(main_ref, price):
		return _no_money(price, main_ref)
	_exam_attempts += 1
	exam_active = true
	exam_index = 0
	_exam_hits = 0
	_exam_timer = 90.0
	_cone_cooldowns.clear()
	_refresh_rings()
	return "¡Examen! En coche, pasa por los 4 aros en orden, sin tirar conos (-%d €) 🎓" % price

func _refresh_rings() -> void:
	for i in range(_exam_rings.size()):
		var ring := _exam_rings[i] as MeshInstance3D
		var active := exam_active and i == exam_index
		ring.material_override = _mat(Color(0.98, 0.78, 0.20), 0.4, 1.6) if active \
			else _mat(Color(0.55, 0.55, 0.58), 0.6)

# ------------------------------------------------------------------ update
func update(delta: float, actor_pos: Vector3) -> void:
	delta = clampf(delta, 0.0, 0.05)
	_elapsed += delta
	_trade_block = maxf(0.0, _trade_block - delta)
	_kebab_free_timer = maxf(0.0, _kebab_free_timer - delta)
	# Precio del melocotón: paseo aleatorio suave cada 15 s, 8..20 €.
	_price_timer += delta
	if _price_timer >= 15.0:
		_price_timer = 0.0
		peach_price = clampf(peach_price + randf_range(-1.4, 1.4), 8.0, 20.0)
		_refresh_signs()
	_update_exam(delta, actor_pos)
	_update_hose(delta)
	_prev_actor = actor_pos

func _update_exam(delta: float, actor_pos: Vector3) -> void:
	for i in range(_exam_rings.size()):
		var ring := _exam_rings[i] as MeshInstance3D
		ring.rotation.y += delta * (1.6 if exam_active and i == exam_index else 0.4)
	if not exam_active:
		return
	_exam_timer -= delta
	if _exam_timer <= 0.0:
		exam_active = false
		_refresh_rings()
		last_event = "Examen suspendido por tiempo. El bombo no espera 🎓"
		return
	# A pie no cuenta: antes se aprobaba corriendo entre aros.
	if _has(_main, "current_vehicle") and _main.get("current_vehicle") == null:
		return
	# Conos: pisarlos cuenta como golpe (con enfriamiento por cono).
	for i in range(_exam_cones.size()):
		var cd := float(_cone_cooldowns.get(i, 0.0)) - delta
		_cone_cooldowns[i] = cd
		if cd <= 0.0 and actor_pos.distance_to(_exam_cones[i]) < 1.15:
			_cone_cooldowns[i] = 2.5
			_exam_hits += 1
			if _exam_hits > 2:
				exam_active = false
				_refresh_rings()
				last_event = "Tercer cono al suelo: suspendido. A practicar 🎓"
				return
			last_event = "¡Cono! Golpe %d/3, con cuidado 🎓" % _exam_hits
	if exam_index < _exam_points.size():
		var target: Vector3 = _exam_points[exam_index]
		var flat := Vector3(actor_pos.x - target.x, 0, actor_pos.z - target.z)
		if flat.length() < 2.6:
			exam_index += 1
			if exam_index >= _exam_points.size():
				exam_active = false
				state["autoescuela_aprobada"] = true
				_refresh_rings()
				last_event = "¡APROBADO! Carnet de conducir del Bajo Aragón 🎓🚗"
			else:
				_refresh_rings()
				last_event = "Aro %d/4, ¡sigue! 🎓" % exam_index

func _update_hose(delta: float) -> void:
	# Sirenas del camión: parpadeo si siren_on (vehicle.gd solo lo hace
	# para policía; aquí sin tocar su _process).
	if _hose_truck and is_instance_valid(_hose_truck) and _hose_truck.siren_on:
		var phase := sin(_elapsed * 10.0) > 0.0
		if _hose_truck.beacon_r:
			(_hose_truck.beacon_r.material_override as StandardMaterial3D) \
				.emission_energy_multiplier = 5.0 if phase else 0.3
		if _hose_truck.beacon_b:
			(_hose_truck.beacon_b.material_override as StandardMaterial3D) \
				.emission_energy_multiplier = 0.3 if phase else 5.0
	if not hose_active or _hose == null:
		return
	_hose_timer += delta
	if _hose_timer > 60.0:
		hose_active = false
		_hose.emitting = false
		last_event = "Depósito vacío: manguera cerrada 🚒"
		return
	var origin := Vector3(118, 2.2, 163)
	var forward := Vector3.FORWARD
	if _hose_truck and is_instance_valid(_hose_truck):
		origin = _hose_truck.global_position + Vector3(0, 2.1, 0)
		forward = -_hose_truck.global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	_hose.global_position = origin
	_hose.rotation.y = atan2(-forward.x, -forward.z)
	var target := origin + forward * 15.0
	target.y = 0.0
	# Hogueras de V3World si existe (interfaz defensiva, sin acoplarse):
	# se prueba extinguish_near(pos, radio) y variantes; si devuelve
	# true/>0 se anuncia. Sin V3World, el chorro moja peatones (comedia).
	_world_probe_timer -= delta
	if _world_probe_timer <= 0.0:
		_world_probe_timer = 0.5
		if _try_extinguish(target):
			last_event = "¡Hoguera apagada a manguerazos! 🚒💦"
		_wet_pedestrians(target, delta)

func _try_extinguish(target: Vector3) -> bool:
	var world: Object = null
	if _has(_main, "v3_world"):
		world = _main.get("v3_world")
	if world == null and _main != null:
		world = _main.get_node_or_null("V3World")
	if world == null and _main != null:
		for child in _main.get_children():
			var script: Script = child.get_script()
			if script and script.get_global_name() == "V3World":
				world = child
				break
	if world == null and is_inside_tree():
		var group := get_tree().get_nodes_in_group("v3_world")
		if not group.is_empty():
			world = group[0]
	if world == null:
		return false
	for method in ["extinguish_near", "apagar_hogueras", "extinguish_fires"]:
		if world.has_method(method):
			var result: Variant = world.call(method, target, 7.0)
			return result == true or (result is int and int(result) > 0) \
				or (result is float and float(result) > 0.0)
	# Respaldo real de V3World: _fires = [{root, cone, cone2, light,
	# particles}] (hogueras de San Antón). Se apaga la llama visible;
	# V3World la restaura en su próximo refresco de fiesta.
	if _has(world, "_fires"):
		var fires_v3: Variant = world.get("_fires")
		if fires_v3 is Array:
			var put_out_v3 := false
			for fire in fires_v3:
				if not (fire is Dictionary):
					continue
				var root_node := fire.get("root") as Node3D
				var cone := fire.get("cone") as MeshInstance3D
				if root_node == null or cone == null or not cone.visible:
					continue
				if root_node.global_position.distance_to(target) > 7.0:
					continue
				cone.visible = false
				var cone2 := fire.get("cone2") as MeshInstance3D
				if cone2:
					cone2.visible = false
				var sparks := fire.get("particles") as GPUParticles3D
				if sparks == null:
					var cpu := fire.get("particles") as CPUParticles3D
					if cpu:
						cpu.emitting = false
				else:
					sparks.emitting = false
				var light := fire.get("light") as OmniLight3D
				if light:
					light.visible = false
				put_out_v3 = true
			if put_out_v3:
				return true
	# Respaldo: array `hogueras` de dicts/nodos con flag encendida/lit.
	if _has(world, "hogueras"):
		var fires: Variant = world.get("hogueras")
		if fires is Array:
			var put_out := false
			for fire in fires:
				var pos := Vector3.INF
				if fire is Dictionary and fire.has("pos"):
					pos = fire["pos"]
				elif fire is Node3D:
					pos = (fire as Node3D).global_position
				if pos.distance_to(target) > 7.0:
					continue
				if fire is Dictionary:
					for flag in ["encendida", "lit", "activa"]:
						if fire.has(flag) and bool(fire[flag]):
							fire[flag] = false
							put_out = true
				elif fire is Node:
					for flag in ["encendida", "lit", "activa"]:
						if _has(fire, flag) and bool(fire.get(flag)):
							fire.set(flag, false)
							put_out = true
					if put_out and fire is Node3D:
						(fire as Node3D).visible = false
			return put_out
	return false

func _wet_pedestrians(target: Vector3, _delta: float) -> void:
	if not _has(_main, "npcs"):
		return
	var npcs: Variant = _main.get("npcs")
	if not (npcs is Array):
		return
	for npc in npcs:
		if npc is Node3D:
			var node := npc as Node3D
			var id := node.get_instance_id()
			if float(_wet_cooldowns.get(id, 0.0)) > _elapsed:
				continue
			if node.global_position.distance_to(target) < 4.5:
				_wet_cooldowns[id] = _elapsed + 20.0
				var who := "Un peatón"
				if _has(npc, "display_name") and String(npc.get("display_name")) != "":
					who = String(npc.get("display_name"))
				last_event = "¡Perdón, %s! Duchazo de comedia 🚒💦" % who
				return

# ------------------------------------------------------------------ smoke
## Compra negocio/garaje, vende y compra cosecha, pinta, cobra un día y
## comprueba los vehículos nuevos. Restaura dinero, state, precio y el
## color/materiales del coche, examen, manguera y last_event.
func smoke(main_ref: Node) -> Dictionary:
	var checks := {}
	if main_ref == null:
		return {"ok": false, "error": "main_ref nulo"}
	if not _built:
		build(main_ref)
	_ensure_state()
	var money_before := _money(main_ref)
	var state_before := state.duplicate(true)
	var price_before := peach_price
	var vehicle := _find_garage_vehicle(main_ref)
	var paint_before: Variant = vehicle.get_meta("paint_color", null) \
		if vehicle and vehicle.has_meta("paint_color") else null
	var mats_before: Array = []
	if vehicle:
		for child in vehicle.get_children():
			var mi := child as MeshInstance3D
			mats_before.append([mi, mi.material_override] if mi else [null, null])
	var event_before := last_event
	var exam_before := [exam_active, exam_index, _exam_timer, _exam_attempts]
	var hose_before := hose_active
	var saved_before: Variant = null
	if _has(main_ref, "garage_saved"):
		saved_before = (main_ref.get("garage_saved") as Dictionary).duplicate(true)

	state = {"garaje_ampliado": false, "casa_alcaniz": false,
		"casa_andorra": false, "negocio_nivel": 0, "cosecha": 10,
		"coche_color": [], "coche_mejora": 0, "autoescuela_aprobada": false,
		"dia_cobrado": -1}
	peach_price = 14.0
	_trade_block = 0.0
	if _has(main_ref, "money"):
		main_ref.set("money", 10000)
	var t1 := handle_action("v3:negocio_kebab", main_ref)
	checks["negocio_nivel_1"] = int(state["negocio_nivel"]) == 1 \
		and _money(main_ref) == 10000 - PRICE_KEBAB[0]
	var t2 := handle_action("v3:garaje_ampliado", main_ref)
	checks["garaje_ampliado"] = bool(state["garaje_ampliado"]) \
		and _garaje_extra != null and _garaje_extra.visible
	var money_mid := _money(main_ref)
	var t3 := handle_action("v3:mercado_melocoton", main_ref)
	checks["vende_cosecha"] = int(state["cosecha"]) == 0 \
		and _money(main_ref) == money_mid + 140
	_trade_block = 0.0  # en juego hay espera anti-flip; aquí se salta
	var t4 := handle_action("v3:mercado_comprar", main_ref)
	checks["compra_cosecha"] = int(state["cosecha"]) == COSECHA_LOTE
	var t5 := handle_action("v3:taller", main_ref)
	checks["pinta_coche"] = vehicle != null \
		and (state["coche_color"] as Array).size() == 3
	checks["daily_income_una_vez"] = daily_income(7) == INCOME_KEBAB[1] \
		and daily_income(7) == 0
	if _has(main_ref, "money"):
		main_ref.set("money", 10)
	var t6 := handle_action("v3:casa_alcaniz", main_ref)
	checks["sin_dinero_no_cobra"] = not bool(state["casa_alcaniz"]) \
		and _money(main_ref) == 10
	checks["vehiculos_nuevos"] = new_vehicles.size() == 3
	var variants := []
	for v in new_vehicles:
		checks["vehiculos_nuevos"] = checks["vehiculos_nuevos"] \
			and v is GameVehicle
		if v is GameVehicle:
			variants.append((v as GameVehicle).variant)
	checks["variantes"] = variants == ["quad", "tractor", "bomberos"]
	checks["interactables_v3"] = interactables.size() >= 10
	checks["textos"] = prices_text() != "" and economy_text() != ""

	# Restaurar todo lo tocado.
	state = state_before
	peach_price = price_before
	_trade_block = 0.0
	if _has(main_ref, "money"):
		main_ref.set("money", money_before)
	if saved_before != null:
		main_ref.set("garage_saved", saved_before)
	for pair in mats_before:
		if pair[0] != null and is_instance_valid(pair[0]):
			(pair[0] as MeshInstance3D).material_override = pair[1]
	if vehicle and paint_before is Color:
		vehicle.set_meta("paint_color", paint_before)
	exam_active = exam_before[0]
	exam_index = exam_before[1]
	_exam_timer = exam_before[2]
	_exam_attempts = exam_before[3]
	hose_active = hose_before
	if _hose:
		_hose.emitting = hose_active
	_refresh_signs()
	_refresh_rings()
	last_event = event_before
	var ok := true
	for key in checks.keys():
		ok = ok and bool(checks[key])
	return {"ok": ok, "checks": checks,
		"toasts": [t1, t2, t3, t4, t5, t6], "variants": variants}
