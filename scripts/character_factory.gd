class_name CharacterFactory
extends RefCounted
## Personajes Kenney Mini Characters + Cube Pets (CC0, ver assets/kenney/*/LICENSE.txt)
## con accesorios procedurales; fallback a cuerpos primitivos si falta el asset
## o si use_kenney = false (opción en Pausa).
##
## Construcción:
##   build_person(shirt, pants, skin, hair, opts) -> Node3D
##   build_dog(color, opts = {}) -> Node3D
## Animación procedural (llamar una vez por frame físico):
##   animate(root, speed, delta, state = "")   # state: idle|walk|run|jump|fall|sit|hero
##   set_gesture(root, "wave"|"point"|"hero"|"clap"|"shrug"|"bow"|"punch", duration)
##   turn_towards(root, wish_dir, delta, rate) # giro suave del modelo
##   preset_opts("Don Manolito") -> Dictionary # opts reconocibles por personaje
##
## Nodos: Body > Torso > (ArmL/ArmR > ElbowL/ElbowR, Head, Cape), LegL/LegR > KneeL/KneeR.
## El personaje mira hacia -Z. Materiales y mallas primitivas se comparten (caché).

static var _mat_cache: Dictionary = {}
static var _mesh_cache: Dictionary = {}
static var use_kenney := true
static var _kenney_cache: Dictionary = {}
static var _tint_cache: Dictionary = {}
## Distancia de visibilidad de cuerpos y accesorios (main puede bajarla por
## calidad con set_visibility_range(); afecta también a los ya creados).
static var visibility_range := 220.0
static var _visibility_roots: Array = []  # WeakRef a cada raíz creada
const KENNEY_DIR := "res://assets/kenney/mini-characters/"
const KENNEY_MODELS := ["character-male-a", "character-male-b", "character-male-c",
	"character-male-d", "character-male-e", "character-male-f", "character-male-g",
	"character-female-a", "character-female-b", "character-female-c",
	"character-female-d", "character-female-e", "character-female-f",
	"character-worker", "character-soldier"]

# ------------------------------------------------------------------ utilidades

static func _mat(color: Color, rough: float = 0.85, metallic: float = 0.0,
		emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [color.to_html(), rough, metallic, emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := MaterialsFactory.solid(color, rough, metallic, emission)
	if color.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_cache[key] = m
	return m

static func _mesh(key: String, make: Callable) -> Mesh:
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var m: Mesh = make.call()
	_mesh_cache[key] = m
	return m

static func _box(size: Vector3) -> Mesh:
	return _mesh("b%s" % size, func() -> Mesh:
		var m := BoxMesh.new(); m.size = size; return m)

static func _sphere(radius: float) -> Mesh:
	return _mesh("s%.3f" % radius, func() -> Mesh:
		var m := SphereMesh.new(); m.radius = radius; m.height = radius * 2.0
		m.radial_segments = 14; m.rings = 8; return m)

static func _capsule(radius: float, height: float) -> Mesh:
	return _mesh("c%.3f/%.3f" % [radius, height], func() -> Mesh:
		var m := CapsuleMesh.new(); m.radius = radius; m.height = height
		m.radial_segments = 10; m.rings = 4; return m)

static func _cyl(top_r: float, bot_r: float, height: float, segs: int = 14) -> Mesh:
	return _mesh("y%.3f/%.3f/%.3f/%d" % [top_r, bot_r, height, segs], func() -> Mesh:
		var m := CylinderMesh.new(); m.top_radius = top_r; m.bottom_radius = bot_r
		m.height = height; m.radial_segments = segs; return m)

static func _torus(inner: float, outer: float) -> Mesh:
	return _mesh("t%.3f/%.3f" % [inner, outer], func() -> Mesh:
		var m := TorusMesh.new(); m.inner_radius = inner; m.outer_radius = outer
		m.rings = 16; m.ring_segments = 8; return m)

static func _part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3,
		part_name: String = "", scl: Vector3 = Vector3.ONE,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.rotation = rot
	if part_name != "":
		mi.name = part_name
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# Sin esto, a >220 m el cuerpo Kenney se culleaba pero gafas/capa/gorra
	# (piezas procedurales) quedaban flotando visibles por todo el mapa.
	mi.visibility_range_end = visibility_range
	parent.add_child(mi)
	return mi

static func _pivot(parent: Node3D, pos: Vector3, pivot_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = pivot_name
	n.position = pos
	parent.add_child(n)
	return n

static func _label(root: Node3D, text: String, y: float) -> void:
	var l := Label3D.new()
	l.name = "NameLabel"
	l.text = text
	l.font_size = 72
	l.pixel_size = 0.006
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = Color(1, 0.98, 0.9)
	l.outline_size = 10
	l.outline_modulate = Color(0.1, 0.07, 0.04, 0.9)
	l.position.y = y
	l.visibility_range_end = 90.0
	root.add_child(l)

static func _blob_shadow(root: Node3D, radius: float) -> void:
	# Sombra de contacto barata: además de la sombra real ayuda a "pegar" al suelo.
	var mi := MeshInstance3D.new()
	mi.name = "BlobShadow"
	mi.mesh = _cyl(radius, radius, 0.02, 20)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.02, 0.02, 0.03, 0.30)
	mi.material_override = m
	mi.position.y = 0.03  # sobre el suelo, sin z-fighting con la calzada
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = visibility_range
	root.add_child(mi)

static func _register_visibility(root: Node3D) -> void:
	_visibility_roots.append(weakref(root))
	if _visibility_roots.size() > 256:  # poda de referencias muertas
		_visibility_roots = _visibility_roots.filter(
			func(w: WeakRef) -> bool: return w.get_ref() != null)

## Ajuste por calidad (nota para main: llamar en _apply_quality, p. ej.
## [90, 140, 220, 300][quality]). Actualiza también los ya creados.
static func set_visibility_range(value: float) -> void:
	visibility_range = clampf(value, 30.0, 600.0)
	var alive: Array = []
	for w in _visibility_roots:
		var root := (w as WeakRef).get_ref() as Node3D
		if root == null:
			continue
		alive.append(w)
		for node in root.find_children("*", "MeshInstance3D", true, false):
			(node as MeshInstance3D).visibility_range_end = visibility_range
	_visibility_roots = alive

## Opts reconocibles para los personajes emblemáticos (content puede fusionarlas).
static func preset_opts(person_name: String) -> Dictionary:
	var n := person_name.to_lower()
	if n.contains("mohamed"):
		return {"hair_style": "curly", "beard": true}
	if n.contains("manolito"):
		return {"glasses": true, "teeth": true, "tie": true, "clipboard": true, "belt": true}
	if n.contains("cristalero"):
		return {"lab_coat": true, "safety_glasses": true, "gloves": true,
			"glove_color": Color(0.25, 0.75, 0.70)}
	if n.contains("síndrome") or n.contains("sindrome"):
		return {"hat": true, "cap_color": Color(0.80, 0.14, 0.14), "hood": true,
			"hood_color": Color(0.95, 0.78, 0.16)}
	if n.contains("juanito"):
		return {"cape": true, "mask": true, "emblem": true, "belt": true,
			"belt_color": Color(0.95, 0.75, 0.15), "boots": true, "gloves": true,
			"glove_color": Color(0.78, 0.12, 0.16)}
	if n.contains("yusuf") or n.contains("emre") or n.contains("karim") or n.contains("kebab"):
		return {"hair_style": "curly", "beard": true, "apron": true}
	if n.contains("guardia") or n.contains("polic"):
		return {"hat": true, "cap_color": Color(0.10, 0.16, 0.35), "badge": true,
			"belt": true, "boots": true}
	if n.contains("minero") or n.contains("guía") or n.contains("guia"):
		return {"hat": true, "hat_style": "helmet", "cap_color": Color(0.95, 0.75, 0.15),
			"hi_vis": true, "boots": true}
	if n.contains("abuel") or n.contains("yaya"):
		return {"old": true, "stoop": true, "cane": true, "hair_style": "bun"}
	if n.contains("niñ") or n.contains("nin"):
		return {"child": true}
	return {}

# ------------------------------------------------------------------ persona

static func build_person(shirt: Color, pants: Color, skin: Color, hair: Color,
		opts: Dictionary) -> Node3D:
	if use_kenney and not opts.get("procedural", false):
		var k := _build_kenney_person(shirt, pants, skin, hair, opts)
		if k != null:
			return k
	return _build_person_procedural(shirt, pants, skin, hair, opts)

static func _build_person_procedural(shirt: Color, pants: Color, skin: Color, hair: Color,
		opts: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Person"
	var child: bool = opts.get("child", false)
	var old: bool = opts.get("old", false) or opts.get("stoop", false)
	var scale_f: float = opts.get("scale", 0.62 if child else 1.0)
	root.scale = Vector3.ONE * scale_f
	root.set_meta("kind", "person")
	root.set_meta("anim_phase", randf() * TAU)
	root.set_meta("anim_seed", randf() * 100.0)
	root.set_meta("stoop", 0.30 if old else 0.0)
	root.set_meta("clipboard", bool(opts.get("clipboard", false)))
	root.set_meta("cane", bool(opts.get("cane", false)))
	root.set_meta("gesture", "")
	root.set_meta("gesture_t", 0.0)
	root.set_meta("gesture_dur", 1.0)
	root.set_meta("sit_blend", 0.0)
	root.set_meta("air_blend", 0.0)

	var shirt_mat := _mat(shirt, 0.85)
	var pants_mat := _mat(pants, 0.9)
	var skin_mat := _mat(skin, 0.65)
	var hair_c: Color = opts.get("hair_color", hair)
	var hair_mat := _mat(hair_c, 0.95)
	var dark_mat := _mat(Color(0.14, 0.13, 0.14), 0.7)
	var white_mat := _mat(Color(0.96, 0.96, 0.94), 0.8)
	var coat: bool = opts.get("lab_coat", false) or opts.get("coat", false)
	var coat_mat := _mat(opts.get("coat_color",
		Color(0.94, 0.95, 0.96) if opts.get("lab_coat", false) else shirt.darkened(0.25)), 0.85)
	var sleeve_mat := coat_mat if coat else shirt_mat
	var glove_mat := _mat(opts.get("glove_color", Color(0.20, 0.20, 0.22)), 0.8) \
		if opts.get("gloves", false) else skin_mat
	var skirt: bool = opts.get("skirt", false) or opts.get("dress", false)

	_blob_shadow(root, 0.44)
	var body := _pivot(root, Vector3.ZERO, "Body")

	# ---- Piernas: pivote en cadera, rodilla articulada, zapato/bota.
	for side in [-1.0, 1.0]:
		var leg := _pivot(body, Vector3(side * 0.16, 0.98, 0), "LegL" if side < 0 else "LegR")
		_part(leg, _capsule(0.135, 0.62), pants_mat, Vector3(0, -0.26, 0))
		var knee := _pivot(leg, Vector3(0, -0.50, 0), "KneeL" if side < 0 else "KneeR")
		var shin_mat := skin_mat if (skirt or opts.get("shorts", false)) else pants_mat
		_part(knee, _capsule(0.11, 0.55), shin_mat, Vector3(0, -0.23, 0))
		if opts.get("boots", false):
			var boot_mat := _mat(opts.get("boot_color", Color(0.16, 0.11, 0.08)), 0.6)
			_part(knee, _cyl(0.125, 0.135, 0.34), boot_mat, Vector3(0, -0.33, 0))
			_part(knee, _box(Vector3(0.21, 0.12, 0.38)), boot_mat, Vector3(0, -0.45, -0.07))
		else:
			var shoe_mat := _mat(opts.get("shoe_color", Color(0.14, 0.13, 0.14)), 0.7)
			_part(knee, _box(Vector3(0.20, 0.11, 0.35)), shoe_mat, Vector3(0, -0.44, -0.06))
			_part(knee, _box(Vector3(0.21, 0.04, 0.36)), white_mat, Vector3(0, -0.485, -0.06))

	if skirt:
		var skirt_mat := _mat(opts.get("skirt_color", shirt), 0.85)
		_part(body, _cyl(0.30, 0.50, 0.58, 18), skirt_mat, Vector3(0, 0.80, 0))

	# ---- Torso (pivote en cintura: balanceo, inclinación, encorvado).
	var torso := _pivot(body, Vector3(0, 0.98, 0), "Torso")
	_part(torso, _sphere(0.30), pants_mat, Vector3(0, 0.06, 0), "", Vector3(1.12, 0.72, 0.82))
	var chest := _part(torso, _capsule(0.31, 0.88), shirt_mat, Vector3(0, 0.42, 0))
	chest.scale = Vector3(1.18, 1.0, 0.78)
	_part(torso, _sphere(0.30), shirt_mat, Vector3(0, 0.72, 0), "", Vector3(1.30, 0.62, 0.80))
	_part(torso, _cyl(0.09, 0.10, 0.16), skin_mat, Vector3(0, 0.84, 0))  # cuello
	# Cremallera / botones y bolsillos dan lectura de ropa.
	_part(torso, _box(Vector3(0.045, 0.58, 0.02)), _mat(shirt.darkened(0.35), 0.8),
		Vector3(0, 0.44, -0.245))
	for side in [-1.0, 1.0]:
		_part(torso, _box(Vector3(0.15, 0.13, 0.02)), _mat(shirt.darkened(0.18), 0.85),
			Vector3(side * 0.19, 0.22, -0.225))
	if opts.get("belt", false):
		var belt_mat := _mat(opts.get("belt_color", Color(0.25, 0.16, 0.10)), 0.6)
		_part(torso, _cyl(0.345, 0.355, 0.11, 18), belt_mat, Vector3(0, 0.13, 0), "",
			Vector3(1.05, 1, 0.82))
		_part(torso, _box(Vector3(0.13, 0.09, 0.03)), _mat(Color(0.92, 0.75, 0.25), 0.3, 0.8),
			Vector3(0, 0.13, -0.29))
	if opts.get("hi_vis", false):
		var vest_mat := _mat(Color(0.95, 0.80, 0.10), 0.7, 0.0, 0.22)
		var refl := _mat(Color(0.85, 0.88, 0.90), 0.35, 0.5, 0.35)
		_part(torso, _box(Vector3(0.68, 0.56, 0.52)), vest_mat, Vector3(0, 0.40, 0))
		for y in [0.24, 0.52]:
			_part(torso, _box(Vector3(0.70, 0.07, 0.54)), refl, Vector3(0, y, 0))
	if opts.get("apron", false):
		var apron_mat := _mat(opts.get("apron_color", Color(0.92, 0.90, 0.85)), 0.9)
		_part(torso, _box(Vector3(0.52, 0.78, 0.03)), apron_mat, Vector3(0, 0.18, -0.26))
		_part(torso, _box(Vector3(0.30, 0.20, 0.035)), _mat(Color(0.80, 0.78, 0.72), 0.9),
			Vector3(0, 0.02, -0.27))
		_part(torso, _box(Vector3(0.56, 0.05, 0.03)), apron_mat, Vector3(0, 0.55, -0.24))
	if coat:
		# Bata/abrigo abierto: espalda, faldones laterales y solapas.
		_part(torso, _box(Vector3(0.66, 1.05, 0.06)), coat_mat, Vector3(0, 0.10, 0.25))
		for side in [-1.0, 1.0]:
			_part(torso, _box(Vector3(0.24, 1.02, 0.05)), coat_mat,
				Vector3(side * 0.24, 0.12, -0.24), "", Vector3.ONE, Vector3(0, side * -0.18, 0))
			_part(torso, _box(Vector3(0.05, 0.95, 0.44)), coat_mat, Vector3(side * 0.36, 0.12, 0))
			_part(torso, _box(Vector3(0.14, 0.16, 0.03)), _mat(Color(0.85, 0.87, 0.88), 0.85),
				Vector3(side * 0.25, -0.05, -0.275))
		if opts.get("lab_coat", false):  # bolígrafo en el bolsillo
			_part(torso, _cyl(0.018, 0.018, 0.14, 6), _mat(Color(0.15, 0.35, 0.85), 0.4),
				Vector3(0.25, 0.48, -0.28))
	if opts.get("tie", false):
		var tie_mat := _mat(opts.get("tie_color", Color(0.65, 0.12, 0.18)), 0.7)
		_part(torso, _box(Vector3(0.11, 0.10, 0.04)), tie_mat, Vector3(0, 0.74, -0.24))
		_part(torso, _box(Vector3(0.10, 0.46, 0.03)), tie_mat, Vector3(0, 0.46, -0.265),
			"", Vector3.ONE, Vector3(0.06, 0, 0))
		_part(torso, _cyl(0.001, 0.055, 0.12, 4), tie_mat, Vector3(0, 0.19, -0.27))
	if opts.get("badge", false):
		_part(torso, _sphere(0.055), _mat(Color(0.92, 0.75, 0.25), 0.3, 0.8, 0.2),
			Vector3(-0.20, 0.58, -0.25), "", Vector3(1, 1.2, 0.4))
	if opts.get("emblem", false):
		# Melocotón: esfera achatada con hoja y tallo.
		var peach := _mat(opts.get("emblem_color", Color(0.98, 0.62, 0.30)), 0.5, 0.0, 0.25)
		_part(torso, _sphere(0.145), peach, Vector3(0, 0.52, -0.25), "Emblem",
			Vector3(1, 1.05, 0.45))
		_part(torso, _sphere(0.07), _mat(Color(0.30, 0.65, 0.30), 0.7),
			Vector3(0.07, 0.68, -0.26), "", Vector3(1.4, 0.45, 0.3), Vector3(0, 0, -0.5))
		_part(torso, _cyl(0.015, 0.02, 0.08, 6), _mat(Color(0.35, 0.22, 0.12), 0.9),
			Vector3(0, 0.68, -0.26))
	if opts.get("backpack", false):
		var bp_mat := _mat(opts.get("backpack_color", Color(0.25, 0.45, 0.75)), 0.85)
		_part(torso, _box(Vector3(0.46, 0.62, 0.24)), bp_mat, Vector3(0, 0.42, 0.36))
		_part(torso, _box(Vector3(0.34, 0.30, 0.06)), _mat(Color(0.20, 0.20, 0.22), 0.85),
			Vector3(0, 0.30, 0.50))
	if opts.get("scarf", false):
		var scarf_mat := _mat(opts.get("scarf_color", Color(0.75, 0.20, 0.25)), 0.95)
		_part(torso, _torus(0.13, 0.21), scarf_mat, Vector3(0, 0.82, 0))
		_part(torso, _box(Vector3(0.14, 0.38, 0.04)), scarf_mat, Vector3(0.12, 0.58, -0.26))

	# ---- Capa con pivote en los hombros (animate la ondea).
	if opts.get("cape", false):
		var cape_mat := _mat(opts.get("cape_color", Color(0.78, 0.10, 0.14)), 0.85)
		var cape := _pivot(torso, Vector3(0, 0.74, 0.26), "Cape")
		_part(cape, _box(Vector3(0.74, 1.30, 0.045)), cape_mat, Vector3(0, -0.62, 0.03))
		_part(cape, _box(Vector3(0.74, 0.10, 0.05)), _mat(Color(0.95, 0.75, 0.15), 0.7),
			Vector3(0, -1.24, 0.03))
		for side in [-1.0, 1.0]:
			_part(torso, _sphere(0.055), _mat(Color(0.92, 0.75, 0.25), 0.3, 0.8),
				Vector3(side * 0.24, 0.74, -0.22))

	# ---- Brazos: pivote en hombro, codo articulado, mano/guante.
	for side in [-1.0, 1.0]:
		var arm := _pivot(torso, Vector3(side * 0.44, 0.70, 0), "ArmL" if side < 0 else "ArmR")
		_part(arm, _sphere(0.14), sleeve_mat, Vector3.ZERO)
		_part(arm, _capsule(0.105, 0.52), sleeve_mat, Vector3(0, -0.22, 0))
		var elbow := _pivot(arm, Vector3(0, -0.42, 0), "ElbowL" if side < 0 else "ElbowR")
		_part(elbow, _capsule(0.09, 0.48), sleeve_mat if coat else skin_mat, Vector3(0, -0.20, 0))
		_part(elbow, _sphere(0.10), glove_mat, Vector3(0, -0.46, 0), "", Vector3(0.9, 1.1, 0.9))
		if side < 0 and opts.get("clipboard", false):
			var board := _pivot(elbow, Vector3(0, -0.48, -0.10), "Clipboard")
			board.rotation.x = -0.45
			_part(board, _box(Vector3(0.36, 0.48, 0.03)), _mat(Color(0.55, 0.38, 0.22), 0.8),
				Vector3.ZERO)
			_part(board, _box(Vector3(0.31, 0.42, 0.015)), white_mat, Vector3(0, 0, -0.025))
			_part(board, _box(Vector3(0.14, 0.05, 0.04)), _mat(Color(0.75, 0.77, 0.80), 0.3, 0.8),
				Vector3(0, 0.25, -0.02))
			for i in range(4):  # líneas de la hoja
				_part(board, _box(Vector3(0.24, 0.018, 0.005)), _mat(Color(0.45, 0.50, 0.60), 0.9),
					Vector3(0, 0.12 - float(i) * 0.09, -0.035))
		if side > 0 and opts.get("cane", false):
			var cane := _pivot(elbow, Vector3(0.02, -0.46, -0.04), "Cane")
			_part(cane, _cyl(0.022, 0.026, 0.95, 8), _mat(Color(0.45, 0.30, 0.18), 0.8),
				Vector3(0, -0.42, 0))
			_part(cane, _torus(0.045, 0.075), _mat(Color(0.45, 0.30, 0.18), 0.8),
				Vector3(0, 0.06, 0), "", Vector3.ONE, Vector3(0, PI * 0.5, 0))

	# ---- Cabeza (pivote en el cuello).
	var head := _pivot(torso, Vector3(0, 0.86, 0), "Head")
	var head_r := 0.30 if child else 0.27
	_part(head, _sphere(head_r), skin_mat, Vector3(0, 0.22, 0))
	for side in [-1.0, 1.0]:
		_part(head, _sphere(0.055), skin_mat, Vector3(side * head_r, 0.22, 0), "",
			Vector3(0.45, 0.8, 0.6))
		_part(head, _sphere(0.036), _mat(Color(0.08, 0.06, 0.05), 0.35),
			Vector3(side * 0.10, 0.27, -0.245))
		_part(head, _box(Vector3(0.09, 0.022, 0.02)), hair_mat,
			Vector3(side * 0.10, 0.35, -0.25), "", Vector3.ONE, Vector3(0, 0, side * -0.12))
		if child:
			_part(head, _sphere(0.05), _mat(Color(0.95, 0.60, 0.55, 0.8), 0.8),
				Vector3(side * 0.16, 0.16, -0.21), "", Vector3(1, 0.7, 0.4))
	_part(head, _sphere(0.045), skin_mat, Vector3(0, 0.19, -0.27))
	if opts.get("teeth", false):
		_part(head, _box(Vector3(0.17, 0.10, 0.03)), white_mat, Vector3(0, 0.09, -0.25))
		_part(head, _box(Vector3(0.018, 0.10, 0.035)), _mat(Color(0.75, 0.72, 0.65), 0.8),
			Vector3(0, 0.09, -0.25))
	else:
		_part(head, _box(Vector3(0.10, 0.022, 0.02)), _mat(Color(0.55, 0.30, 0.28), 0.7),
			Vector3(0, 0.10, -0.255))
	if opts.get("beard", false):
		var beard_mat := _mat(opts.get("beard_color", hair_c), 0.95)
		_part(head, _sphere(0.24), beard_mat, Vector3(0, 0.02, -0.10), "",
			Vector3(0.95, 0.85, 0.85))
		_part(head, _box(Vector3(0.20, 0.05, 0.05)), beard_mat, Vector3(0, 0.145, -0.25))
	if opts.get("mustache", false) and not opts.get("beard", false):
		_part(head, _box(Vector3(0.20, 0.045, 0.05)), hair_mat, Vector3(0, 0.145, -0.25))

	var hair_style: String = opts.get("hair_style", "short")
	if opts.get("hood", false):
		var hood_mat := _mat(opts.get("hood_color", shirt), 0.9)
		_part(head, _sphere(0.32), hood_mat, Vector3(0, 0.24, 0.10), "", Vector3(1, 1.05, 1))
		_part(torso, _box(Vector3(0.34, 0.22, 0.04)), _mat(shirt.darkened(0.15), 0.9),
			Vector3(0, 0.14, -0.26))  # bolsillo canguro de sudadera
	elif hair_style == "curly":
		for i in range(11):
			var a := float(i) / 11.0 * TAU
			_part(head, _sphere(0.125), hair_mat,
				Vector3(cos(a) * 0.20, 0.40 + 0.05 * sin(a * 3.0), sin(a) * 0.20 + 0.02))
		_part(head, _sphere(0.21), hair_mat, Vector3(0, 0.46, 0.04))
		_part(head, _sphere(0.15), hair_mat, Vector3(0, 0.34, 0.20))
	elif hair_style == "long":
		_part(head, _sphere(0.29), hair_mat, Vector3(0, 0.30, 0.05), "", Vector3(1, 0.9, 1))
		_part(head, _capsule(0.20, 0.75), hair_mat, Vector3(0, -0.12, 0.20), "",
			Vector3(1.15, 1, 0.55))
	elif hair_style == "bun":
		_part(head, _sphere(0.285), hair_mat, Vector3(0, 0.31, 0.05), "", Vector3(1, 0.82, 1))
		_part(head, _sphere(0.13), hair_mat, Vector3(0, 0.50, 0.16))
	elif hair_style == "ponytail":
		_part(head, _sphere(0.285), hair_mat, Vector3(0, 0.31, 0.05), "", Vector3(1, 0.82, 1))
		_part(head, _capsule(0.09, 0.55), hair_mat, Vector3(0, 0.18, 0.30), "",
			Vector3.ONE, Vector3(0.35, 0, 0))
	elif hair_style == "mohawk":
		for i in range(5):
			_part(head, _sphere(0.11), hair_mat, Vector3(0, 0.50, -0.16 + float(i) * 0.09),
				"", Vector3(0.35, 1.1, 0.8))
	elif hair_style != "bald":
		_part(head, _sphere(0.285), hair_mat, Vector3(0, 0.31, 0.05), "", Vector3(1, 0.82, 1))

	if opts.get("glasses", false):
		var frame := _mat(Color(0.10, 0.10, 0.12), 0.35, 0.4)
		var lens := _mat(Color(0.55, 0.75, 0.85, 0.45), 0.1, 0.6)
		for side in [-1.0, 1.0]:
			_part(head, _box(Vector3(0.18, 0.16, 0.015)), lens, Vector3(side * 0.11, 0.28, -0.265))
			_part(head, _box(Vector3(0.19, 0.025, 0.02)), frame, Vector3(side * 0.11, 0.365, -0.265))
			_part(head, _box(Vector3(0.19, 0.025, 0.02)), frame, Vector3(side * 0.11, 0.195, -0.265))
			_part(head, _box(Vector3(0.02, 0.025, 0.24)), frame, Vector3(side * 0.205, 0.34, -0.14))
		_part(head, _box(Vector3(0.07, 0.025, 0.02)), frame, Vector3(0, 0.34, -0.265))
	if opts.get("safety_glasses", false):
		var shield := _mat(Color(0.65, 0.90, 0.95, 0.40), 0.08, 0.4)
		_part(head, _box(Vector3(0.44, 0.17, 0.02)), shield, Vector3(0, 0.28, -0.27))
		for side in [-1.0, 1.0]:
			_part(head, _box(Vector3(0.02, 0.15, 0.22)), shield, Vector3(side * 0.25, 0.28, -0.16))
		_part(head, _box(Vector3(0.46, 0.035, 0.03)), _mat(Color(0.15, 0.65, 0.60), 0.6),
			Vector3(0, 0.375, -0.26))
	if opts.get("mask", false):
		var mask_mat := _mat(opts.get("mask_color", Color(0.78, 0.12, 0.16)), 0.7)
		_part(head, _sphere(0.28), mask_mat, Vector3(0, 0.29, -0.10), "Mask",
			Vector3(1.02, 0.42, 0.82))
		for side in [-1.0, 1.0]:
			_part(head, _sphere(0.045), white_mat, Vector3(side * 0.10, 0.29, -0.30), "",
				Vector3(1.2, 0.8, 0.4))
			_part(head, _sphere(0.022), dark_mat, Vector3(side * 0.10, 0.29, -0.335))
	if opts.get("hat", false):
		var hat_mat := _mat(opts.get("cap_color", Color(0.75, 0.15, 0.15)), 0.8)
		var hat_style: String = opts.get("hat_style", "cap")
		if hat_style == "helmet":
			_part(head, _sphere(0.31), hat_mat, Vector3(0, 0.38, 0), "", Vector3(1, 0.72, 1))
			_part(head, _cyl(0.36, 0.36, 0.035, 20), hat_mat, Vector3(0, 0.36, 0))
			_part(head, _box(Vector3(0.10, 0.07, 0.44)), hat_mat, Vector3(0, 0.55, 0))
		elif hat_style == "beanie":
			_part(head, _sphere(0.295), hat_mat, Vector3(0, 0.36, 0.02), "", Vector3(1, 0.75, 1))
			_part(head, _cyl(0.29, 0.30, 0.09, 18), _mat(hat_mat.albedo_color.darkened(0.2), 0.95),
				Vector3(0, 0.34, 0.01))
			_part(head, _sphere(0.08), white_mat, Vector3(0, 0.58, 0.02))
		else:  # gorra
			_part(head, _sphere(0.295), hat_mat, Vector3(0, 0.38, 0.01), "", Vector3(1, 0.62, 1))
			_part(head, _box(Vector3(0.34, 0.035, 0.32)), hat_mat, Vector3(0, 0.37, -0.36))
			_part(head, _sphere(0.045), _mat(hat_mat.albedo_color.darkened(0.25), 0.8),
				Vector3(0, 0.56, 0.01))

	if opts.has("name_label") and String(opts["name_label"]) != "":
		_label(root, String(opts["name_label"]), 2.62)
	_register_visibility(root)
	return root

# ------------------------------------------------------------------ perro

static func build_dog(color: Color, opts: Dictionary = {}) -> Node3D:
	if use_kenney and not opts.get("procedural", false):
		var k := _build_kenney_dog(color, opts)
		if k != null:
			return k
	return _build_dog_procedural(color, opts)

static func _build_dog_procedural(color: Color, opts: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Dog"
	var scale_f: float = opts.get("scale", 1.0)
	root.scale = Vector3.ONE * scale_f
	root.set_meta("kind", "dog")
	root.set_meta("anim_phase", randf() * TAU)
	root.set_meta("anim_seed", randf() * 100.0)
	root.set_meta("gesture", "")
	root.set_meta("gesture_t", 0.0)
	root.set_meta("gesture_dur", 1.0)
	root.set_meta("sit_blend", 0.0)
	var fur := _mat(color, 0.95)
	var belly := _mat(opts.get("belly_color", color.lightened(0.35)), 0.95)
	var dark := _mat(Color(0.10, 0.08, 0.07), 0.5)
	_blob_shadow(root, 0.42)
	var body := _pivot(root, Vector3(0, 0.58, 0), "Body")
	var trunk := _part(body, _capsule(0.26, 0.95), fur, Vector3.ZERO, "Torso",
		Vector3(0.92, 1, 1), Vector3(PI * 0.5, 0, 0))
	trunk.scale = Vector3(0.92, 1.0, 0.95)
	_part(body, _sphere(0.24), belly, Vector3(0, -0.10, -0.05), "", Vector3(0.85, 0.8, 1.5))
	if opts.get("spot", true):
		_part(body, _sphere(0.20), _mat(opts.get("spot_color", color.darkened(0.35)), 0.95),
			Vector3(0.16, 0.10, 0.18), "", Vector3(0.45, 0.8, 1.1))
	var head := _pivot(body, Vector3(0, 0.20, -0.52), "Head")
	_part(head, _sphere(0.24), fur, Vector3(0, 0.06, -0.06))
	_part(head, _capsule(0.115, 0.34), belly, Vector3(0, -0.02, -0.30), "",
		Vector3.ONE, Vector3(PI * 0.5, 0, 0))
	_part(head, _sphere(0.055), dark, Vector3(0, 0.02, -0.47))
	_part(head, _box(Vector3(0.09, 0.16, 0.02)), _mat(Color(0.92, 0.45, 0.55), 0.6),
		Vector3(0, -0.16, -0.38), "Tongue", Vector3.ONE, Vector3(0.3, 0, 0))
	for side in [-1.0, 1.0]:
		_part(head, _sphere(0.038), dark, Vector3(side * 0.11, 0.14, -0.24))
		var ear := _pivot(head, Vector3(side * 0.17, 0.24, -0.02),
			"EarL" if side < 0 else "EarR")
		_part(ear, _capsule(0.085, 0.34), _mat(color.darkened(0.25), 0.95),
			Vector3(side * 0.04, -0.14, 0), "", Vector3(0.65, 1, 1))
		ear.rotation.z = side * 0.25
	_part(body, _torus(0.17, 0.225), _mat(opts.get("collar_color", Color(0.75, 0.15, 0.18)), 0.7),
		Vector3(0, 0.16, -0.44), "", Vector3.ONE, Vector3(0.5, 0, 0))
	var tail := _pivot(body, Vector3(0, 0.14, 0.50), "Tail")
	_part(tail, _capsule(0.06, 0.52), fur, Vector3(0, 0.20, 0.10), "",
		Vector3.ONE, Vector3(-0.7, 0, 0))
	_part(tail, _sphere(0.075), belly, Vector3(0, 0.38, 0.26))
	for spec in [["LegFL", -0.17, -0.34], ["LegFR", 0.17, -0.34],
			["LegBL", -0.17, 0.34], ["LegBR", 0.17, 0.34]]:
		var leg := _pivot(root, Vector3(spec[1], 0.52, spec[2]), spec[0])
		_part(leg, _capsule(0.085, 0.52), fur, Vector3(0, -0.24, 0))
		_part(leg, _box(Vector3(0.15, 0.09, 0.24)), belly, Vector3(0, -0.48, -0.04))
	if opts.has("name_label") and String(opts["name_label"]) != "":
		_label(root, String(opts["name_label"]), 1.25)
	_register_visibility(root)
	return root

# ------------------------------------------------------------------ animación

## Giro suave del modelo hacia la dirección de marcha (wish en espacio global).
static func turn_towards(root: Node3D, wish: Vector3, delta: float,
		rate: float = 10.0) -> void:
	if root == null or Vector2(wish.x, wish.z).length() < 0.05:
		return
	var target_yaw := atan2(-wish.x, -wish.z)
	# Si el modelo cuelga de un cuerpo ya girado, compensar con el yaw del padre.
	var parent := root.get_parent() as Node3D
	if parent != null and root.is_inside_tree():
		target_yaw -= parent.global_rotation.y
	root.rotation.y = lerp_angle(root.rotation.y, target_yaw,
		clampf(delta * rate, 0.0, 1.0))

## Gesto temporal que se superpone a la animación base sin romperla.
static func set_gesture(root: Node3D, gesture: String, duration: float = 1.6) -> void:
	if root == null:
		return
	root.set_meta("gesture", gesture)
	root.set_meta("gesture_t", 0.0)
	root.set_meta("gesture_dur", maxf(duration, 0.1))

static func animate(root: Node3D, speed: float, delta: float, state: String = "") -> void:
	if root == null:
		return
	delta = clampf(delta, 0.0, 0.1)
	# Lejos de cámara el cuerpo ni se dibuja (visibility_range): no gastar
	# CPU en clips/esqueleto de los ~45 NPC. Solo caduca el gesto.
	if root.is_inside_tree():
		var cam := root.get_viewport().get_camera_3d()
		if cam != null and cam.global_position.distance_squared_to(
				root.global_position) > pow(visibility_range + 30.0, 2.0):
			if String(root.get_meta("gesture", "")) != "":
				var gt: float = root.get_meta("gesture_t", 0.0) + delta
				if gt >= float(root.get_meta("gesture_dur", 1.0)):
					root.set_meta("gesture", "")
				else:
					root.set_meta("gesture_t", gt)
			return
	if root.has_meta("kenney_anim"):
		_animate_kenney(root, speed, delta, state)
	elif String(root.get_meta("kind", "person")) == "dog":
		_animate_dog(root, speed, delta, state)
	else:
		_animate_person(root, speed, delta, state)

static func _node(root: Node3D, path: String) -> Node3D:
	return root.get_node_or_null(path) as Node3D

static func _animate_person(root: Node3D, speed: float, delta: float, state: String) -> void:
	var body := _node(root, "Body")
	var torso := _node(root, "Body/Torso")
	var head := _node(root, "Body/Torso/Head")
	var arm_l := _node(root, "Body/Torso/ArmL")
	var arm_r := _node(root, "Body/Torso/ArmR")
	var elbow_l := _node(root, "Body/Torso/ArmL/ElbowL")
	var elbow_r := _node(root, "Body/Torso/ArmR/ElbowR")
	var leg_l := _node(root, "Body/LegL")
	var leg_r := _node(root, "Body/LegR")
	var knee_l := _node(root, "Body/LegL/KneeL")
	var knee_r := _node(root, "Body/LegR/KneeR")
	if body == null or torso == null:
		return
	var seed_v: float = root.get_meta("anim_seed", 0.0)
	var t := Time.get_ticks_msec() * 0.001 + seed_v
	var phase: float = root.get_meta("anim_phase", 0.0)
	var stoop: float = root.get_meta("stoop", 0.0)
	var moving := speed > 0.25 and state != "sit"
	if state == "":
		state = "run" if speed > 3.4 else ("walk" if moving else "idle")
	var sit_target := 1.0 if state == "sit" else 0.0
	var sit: float = lerpf(root.get_meta("sit_blend", 0.0), sit_target,
		clampf(delta * 7.0, 0.0, 1.0))
	root.set_meta("sit_blend", sit)
	var air_target := 1.0 if state in ["jump", "fall"] else 0.0
	var air: float = lerpf(root.get_meta("air_blend", 0.0), air_target,
		clampf(delta * 10.0, 0.0, 1.0))
	root.set_meta("air_blend", air)

	if moving and air < 0.5:
		phase += delta * clampf(speed * 2.1, 4.5, 13.0)
	else:
		# Al parar, las piernas vuelven a neutro sin salto.
		phase = lerpf(phase, roundf(phase / PI) * PI, clampf(delta * 9.0, 0.0, 1.0))
	root.set_meta("anim_phase", phase)
	var run_f := clampf((speed - 2.2) / 5.0, 0.0, 1.0)
	var amp := (0.52 + 0.38 * run_f) * clampf(speed / 2.4, 0.0, 1.0) * (1.0 - air)
	var swing := sin(phase) * amp
	var bob := absf(cos(phase)) * (0.035 + 0.075 * run_f) * clampf(speed / 2.4, 0.0, 1.0)
	var breathe := sin(t * 1.7) * 0.012 * (1.0 - clampf(speed / 2.0, 0.0, 1.0))

	# Pose base (variables; luego se mezclan sentado/aire/gesto).
	var body_y := bob + breathe
	var torso_x := stoop + 0.05 * clampf(speed / 3.0, 0.0, 1.0) + 0.16 * run_f
	var torso_z := sin(phase) * 0.045 * clampf(speed / 2.4, 0.0, 1.0)
	var torso_y := sin(phase) * 0.10 * clampf(speed / 2.4, 0.0, 1.0)
	var head_x := -stoop * 0.55 + sin(t * 0.9) * 0.03
	var head_y := sin(t * 0.45) * 0.22 * (1.0 - clampf(speed / 1.6, 0.0, 1.0))
	var arm_l_x := swing
	var arm_r_x := -swing
	var arm_l_z := -0.10 - 0.10 * run_f
	var arm_r_z := 0.10 + 0.10 * run_f
	var elbow_l_x := 0.18 + 0.55 * run_f + maxf(0.0, -swing) * 0.35
	var elbow_r_x := 0.18 + 0.55 * run_f + maxf(0.0, swing) * 0.35
	if root.get_meta("clipboard", false):
		elbow_l_x = 1.05  # antebrazo levantado sujetando el portapapeles
		arm_l_x = swing * 0.25
	if root.get_meta("cane", false):
		elbow_r_x = 0.10
		arm_r_x = -swing * 0.55
	var leg_l_x := -swing
	var leg_r_x := swing
	# La rodilla flexiona cuando la pierna avanza (fase de balanceo).
	var knee_l_x := -(0.08 + maxf(0.0, -cos(phase)) * (0.55 + 0.65 * run_f)) \
		* clampf(speed / 2.4, 0.0, 1.0)
	var knee_r_x := -(0.08 + maxf(0.0, cos(phase)) * (0.55 + 0.65 * run_f)) \
		* clampf(speed / 2.4, 0.0, 1.0)

	if air > 0.01:  # salto/caída: piernas recogidas, brazos abiertos
		var flail := sin(t * 11.0) * 0.18 if state == "fall" else 0.0
		leg_l_x = lerpf(leg_l_x, 0.55, air)
		leg_r_x = lerpf(leg_r_x, -0.35, air)
		knee_l_x = lerpf(knee_l_x, -0.95, air)
		knee_r_x = lerpf(knee_r_x, -0.45, air)
		arm_l_x = lerpf(arm_l_x, -0.7 + flail, air)
		arm_r_x = lerpf(arm_r_x, -0.7 - flail, air)
		arm_l_z = lerpf(arm_l_z, -1.15, air)
		arm_r_z = lerpf(arm_r_z, 1.15, air)
		torso_x = lerpf(torso_x, -0.08, air)
		body_y = lerpf(body_y, 0.0, air)
	if sit > 0.01:  # sentado: muslos al frente, rodillas a 90°, cuerpo baja
		body_y = lerpf(body_y, -0.46, sit)
		leg_l_x = lerpf(leg_l_x, 1.45, sit)
		leg_r_x = lerpf(leg_r_x, 1.45, sit)
		knee_l_x = lerpf(knee_l_x, -1.42, sit)
		knee_r_x = lerpf(knee_r_x, -1.42, sit)
		arm_l_x = lerpf(arm_l_x, 0.42, sit)
		arm_r_x = lerpf(arm_r_x, 0.42, sit)
		elbow_l_x = lerpf(elbow_l_x, 0.35, sit)
		elbow_r_x = lerpf(elbow_r_x, 0.35, sit)
		torso_x = lerpf(torso_x, stoop + 0.06, sit)
	if state == "hero":  # pose de superhéroe permanente (Don Juanito)
		arm_l_z = -0.95; arm_r_z = 0.95
		arm_l_x = -0.12; arm_r_x = -0.12
		elbow_l_x = 1.25; elbow_r_x = 1.25  # puños en la cintura
		torso_x = -0.07; head_x = -0.14; head_y = sin(t * 0.6) * 0.18
		leg_l_x = 0.10; leg_r_x = -0.10

	# ---- Gesto temporal con envolvente suave.
	var gesture: String = root.get_meta("gesture", "")
	if gesture != "":
		var gt: float = root.get_meta("gesture_t", 0.0) + delta
		var gd: float = root.get_meta("gesture_dur", 1.0)
		if gt >= gd:
			root.set_meta("gesture", "")
			gesture = ""
		else:
			root.set_meta("gesture_t", gt)
			var p := gt / gd
			var env := sin(clampf(p, 0.0, 1.0) * PI)
			match gesture:
				"wave":
					arm_r_z = lerpf(arm_r_z, 2.75 + sin(t * 13.0) * 0.38, env)
					arm_r_x = lerpf(arm_r_x, 0.0, env)
					elbow_r_x = lerpf(elbow_r_x, 0.25, env)
					head_y = lerpf(head_y, 0.15, env)
				"point":
					arm_r_x = lerpf(arm_r_x, 1.48, env)
					arm_r_z = lerpf(arm_r_z, 0.05, env)
					elbow_r_x = lerpf(elbow_r_x, 0.03, env)
					head_y = lerpf(head_y, -0.10, env)
				"hero":
					arm_l_z = lerpf(arm_l_z, -0.95, env)
					arm_r_z = lerpf(arm_r_z, 0.95, env)
					elbow_l_x = lerpf(elbow_l_x, 1.25, env)
					elbow_r_x = lerpf(elbow_r_x, 1.25, env)
					torso_x = lerpf(torso_x, -0.07, env)
					head_x = lerpf(head_x, -0.14, env)
				"clap":
					var cl := sin(t * 16.0) * 0.30
					arm_l_x = lerpf(arm_l_x, 1.05, env)
					arm_r_x = lerpf(arm_r_x, 1.05, env)
					arm_l_z = lerpf(arm_l_z, -0.35 - cl, env)
					arm_r_z = lerpf(arm_r_z, 0.35 + cl, env)
					elbow_l_x = lerpf(elbow_l_x, 0.30, env)
					elbow_r_x = lerpf(elbow_r_x, 0.30, env)
				"shrug":
					arm_l_z = lerpf(arm_l_z, -0.85, env)
					arm_r_z = lerpf(arm_r_z, 0.85, env)
					elbow_l_x = lerpf(elbow_l_x, 0.85, env)
					elbow_r_x = lerpf(elbow_r_x, 0.85, env)
					head_x = lerpf(head_x, 0.10, env)
				"bow":
					torso_x = lerpf(torso_x, 0.55, env)
					head_x = lerpf(head_x, 0.25, env)
					arm_l_x = lerpf(arm_l_x, -0.35, env)
					arm_r_x = lerpf(arm_r_x, -0.35, env)
				"punch":
					var ext := sin(clampf(p * 2.6, 0.0, 1.0) * PI)
					arm_r_x = lerpf(arm_r_x, 1.52, ext)
					elbow_r_x = lerpf(elbow_r_x, 0.02, ext)
					torso_y = lerpf(torso_y, -0.38, ext)
					arm_l_x = lerpf(arm_l_x, -0.45, ext)

	body.position.y = body_y
	body.rotation.z = torso_z * 0.5
	torso.rotation = Vector3(torso_x, torso_y, torso_z)
	if head:
		head.rotation = Vector3(head_x, head_y, sin(t * 0.7) * 0.03)
	if arm_l: arm_l.rotation = Vector3(arm_l_x, 0, arm_l_z)
	if arm_r: arm_r.rotation = Vector3(arm_r_x, 0, arm_r_z)
	if elbow_l: elbow_l.rotation.x = elbow_l_x
	if elbow_r: elbow_r.rotation.x = elbow_r_x
	if leg_l: leg_l.rotation.x = leg_l_x
	if leg_r: leg_r.rotation.x = leg_r_x
	if knee_l: knee_l.rotation.x = knee_l_x
	if knee_r: knee_r.rotation.x = knee_r_x

	var cape := _node(root, "Body/Torso/Cape")
	if cape:  # ondea con el viento/marcha y se abre en pose heroica
		var hero_f := 1.0 if state == "hero" or gesture == "hero" else 0.0
		cape.rotation.x = -0.10 - clampf(speed * 0.055, 0.0, 0.55) \
			- hero_f * 0.22 + sin(t * 3.4) * (0.05 + 0.03 * clampf(speed, 0.0, 3.0))
		cape.rotation.z = sin(t * 2.3) * 0.06 + torso_z * 1.6
		cape.rotation.y = sin(t * 1.9) * 0.05

static func _animate_dog(root: Node3D, speed: float, delta: float, state: String) -> void:
	var body := _node(root, "Body")
	var head := _node(root, "Body/Head")
	var tail := _node(root, "Body/Tail")
	var phase: float = root.get_meta("anim_phase", 0.0)
	var seed_v: float = root.get_meta("anim_seed", 0.0)
	var t := Time.get_ticks_msec() * 0.001 + seed_v
	var sit_target := 1.0 if state == "sit" else 0.0
	var sit: float = lerpf(root.get_meta("sit_blend", 0.0), sit_target,
		clampf(delta * 7.0, 0.0, 1.0))
	root.set_meta("sit_blend", sit)
	if speed > 0.25 and state != "sit":
		phase += delta * clampf(speed * 3.2, 6.0, 16.0)
	else:
		phase = lerpf(phase, roundf(phase / PI) * PI, clampf(delta * 9.0, 0.0, 1.0))
	root.set_meta("anim_phase", phase)
	var amp := 0.65 * clampf(speed / 2.6, 0.0, 1.0) * (1.0 - sit)
	var swing := sin(phase) * amp
	# Trote diagonal: FL+BR contra FR+BL.
	var legs := {"LegFL": swing, "LegBR": swing, "LegFR": -swing, "LegBL": -swing}
	for leg_name in legs:
		var leg := _node(root, leg_name)
		if leg:
			var rear: bool = leg_name in ["LegBL", "LegBR"]
			leg.rotation.x = lerpf(float(legs[leg_name]), 1.15 if rear else 0.12, sit)
	if body:
		var bounce := absf(cos(phase)) * 0.05 * clampf(speed / 2.6, 0.0, 1.0)
		body.position.y = 0.58 + bounce - sit * 0.20
		body.rotation.x = lerpf(sin(phase * 2.0) * 0.03 * clampf(speed / 2.6, 0.0, 1.0),
			-0.62, sit)
	if head:
		head.rotation = Vector3(sin(phase * 2.0) * 0.06 * clampf(speed / 2.6, 0.0, 1.0)
			+ sit * 0.45, sin(t * 0.8) * 0.16 * (1.0 - clampf(speed / 1.6, 0.0, 1.0)),
			sin(t * 1.3) * 0.05)
	if tail:
		var wag_speed := 7.0 + clampf(speed, 0.0, 5.0) * 1.6
		tail.rotation.z = sin(t * wag_speed) * (0.45 if speed < 0.25 else 0.28)
		tail.rotation.x = -0.15 * clampf(speed / 3.0, 0.0, 1.0) + sit * 0.5
	for ear_name in ["EarL", "EarR"]:
		var ear := _node(root, "Body/Head/" + ear_name)
		if ear:
			var side := -1.0 if ear_name == "EarL" else 1.0
			ear.rotation.x = sin(phase * 2.0 + (0.6 if side < 0 else 0.0)) * 0.22 \
				* clampf(speed / 2.6, 0.0, 1.0)
			ear.rotation.z = side * (0.25 + 0.12 * clampf(speed / 3.0, 0.0, 1.0))
	var gesture: String = root.get_meta("gesture", "")
	if gesture != "":
		var gt: float = root.get_meta("gesture_t", 0.0) + delta
		var gd: float = root.get_meta("gesture_dur", 1.0)
		if gt >= gd:
			root.set_meta("gesture", "")
		else:
			root.set_meta("gesture_t", gt)
			if gesture == "wave" and tail:  # en el perro, "saludar" = cola a tope
				tail.rotation.z = sin(t * 18.0) * 0.65

# ------------------------------------------------------------------ Kenney CC0
# Mini Characters / Cube Pets de Kenney (CC0). Modelos recortados a los clips
# usados (idle/walk/sprint/jump/fall/sit/drive/ataque/gestos) para web.

static func _kenney_scene(path: String) -> PackedScene:
	if _kenney_cache.has(path):
		return _kenney_cache[path]
	var scene: PackedScene = null
	if ResourceLoader.exists(path):
		scene = load(path) as PackedScene
	_kenney_cache[path] = scene
	return scene

static func _kenney_model_name(shirt: Color, opts: Dictionary) -> String:
	if opts.has("kenney_model"):
		return String(opts["kenney_model"])
	var n := String(opts.get("name_label", "")).to_lower()
	if n.contains("mohamed") or n.contains("yusuf"):
		return "character-male-a"
	if n.contains("manolito"):
		return "character-male-d"  # traje y corbata
	if n.contains("cristalero"):
		return "character-male-e"  # gafas
	if n.contains("síndrome") or n.contains("sindrome") or n.contains("karim"):
		return "character-male-b"
	if n.contains("juanito"):
		return "character-male-f"
	if n.contains("emre"):
		return "character-male-f"
	if n.contains("minero") or n.contains("guía") or n.contains("guia") \
			or opts.get("hi_vis", false):
		return "character-worker"
	if n.contains("guardia") or n.contains("polic") or opts.get("badge", false):
		return "character-male-c"  # gorra de policía
	if opts.get("skirt", false) or opts.get("dress", false) \
			or String(opts.get("hair_style", "")) in ["long", "bun", "ponytail"]:
		var females := ["character-female-a", "character-female-b", "character-female-c",
			"character-female-d", "character-female-e", "character-female-f"]
		return females[abs(hash(shirt.to_html())) % females.size()]
	if opts.get("backpack", false):
		return "character-male-f"  # jugador
	var pool := ["character-male-a", "character-male-b", "character-male-e",
		"character-male-f", "character-male-g", "character-female-a",
		"character-female-b", "character-female-c", "character-female-d",
		"character-female-e", "character-female-f", "character-worker"]
	return pool[abs(hash(shirt.to_html() + str(opts.get("seed", "")))) % pool.size()]

## Tinte cacheado: sin esto cada personaje duplicaba sus 2 materiales
## (~90 materiales con la misma textura para 45 NPC).
static func _tinted(mat: Material, color: Color, strength: float) -> Material:
	if not (mat is StandardMaterial3D):
		return mat
	var key := "%d|%s|%.2f" % [mat.get_instance_id(), color.to_html(), strength]
	if _tint_cache.has(key):
		return _tint_cache[key]
	var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
	dup.albedo_color = Color.WHITE.lerp(color, strength)
	_tint_cache[key] = dup
	return dup

## Raíz de accesorios anclada a un hueso (head/torso). En reposo coincide
## con Body (compensa escala 2,55, giro PI y pose del hueso), así las
## coordenadas autorales no cambian; al sentarse/conducir, gafas, dientes,
## capa, delantal o placa siguen al cuerpo en vez de flotar ~0,4 m.
static func _bone_accessory_root(model: Node3D, bone_name: String,
		root_name: String) -> Node3D:
	var skel := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		return null
	var idx := skel.find_bone(bone_name)
	if idx < 0:
		return null
	var attach := BoneAttachment3D.new()
	attach.name = "Acc_" + bone_name
	attach.bone_name = bone_name
	skel.add_child(attach)
	var acc := Node3D.new()
	acc.name = root_name
	attach.add_child(acc)
	var rest_global := model.transform * skel.transform \
		* skel.get_bone_global_rest(idx)
	acc.transform = rest_global.affine_inverse()
	return acc

static func _build_kenney_person(shirt: Color, pants: Color, skin: Color,
		hair: Color, opts: Dictionary) -> Node3D:
	var model_name := _kenney_model_name(shirt, opts)
	var scene := _kenney_scene(KENNEY_DIR + model_name + ".glb")
	if scene == null:
		return null
	var root := Node3D.new()
	root.name = "Person"
	var child: bool = opts.get("child", false)
	var scale_f: float = opts.get("scale", 0.62 if child else 1.0)
	root.scale = Vector3.ONE * scale_f
	root.set_meta("kind", "person")
	root.set_meta("anim_phase", randf() * TAU)
	root.set_meta("anim_seed", randf() * 100.0)
	root.set_meta("gesture", "")
	root.set_meta("gesture_t", 0.0)
	root.set_meta("gesture_dur", 1.0)
	root.set_meta("sit_blend", 0.0)
	root.set_meta("kenney_model", model_name)
	root.set_meta("drive_pose", bool(opts.get("drive_pose", false)))
	_blob_shadow(root, 0.44)
	var body := _pivot(root, Vector3.ZERO, "Body")
	var model := scene.instantiate() as Node3D
	if model == null:
		root.free()
		return null
	model.name = "KenneyModel"
	model.scale = Vector3.ONE * 2.55  # ~1,71 m, acorde a puertas/coches
	model.rotation.y = PI  # Kenney mira a +Z; el juego usa -Z
	body.add_child(model)
	# Recoloreado suave por tinte de material (la paleta Kenney se mantiene).
	var tint_strength: float = opts.get("kenney_tint", 0.30 if opts.has("name_label") else 0.16)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = visibility_range
		if mi.mesh == null:
			continue
		for surf in range(mi.mesh.get_surface_count()):
			var mat := mi.get_surface_override_material(surf)
			if mat == null:
				mat = mi.mesh.surface_get_material(surf)
			if mat != null:
				mi.set_surface_override_material(surf,
					_tinted(mat, shirt, tint_strength))
	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim == null:
		root.free()
		return null
	for clip in anim.get_animation_list():
		var a := anim.get_animation(clip)
		if a and clip in ["idle", "walk", "sprint", "drive", "sit"]:
			a.loop_mode = Animation.LOOP_LINEAR
	root.set_meta("kenney_anim", anim)
	root.set_meta("kenney_clip", "")
	if root.get_meta("drive_pose", false) and anim.has_animation("drive"):
		# Pose sentada desde el nacimiento (conductores de tráfico/carretilla
		# que main no anima cada frame: sin esto quedan de pie en el asiento).
		anim.play("drive")
		root.set_meta("kenney_clip", "drive")
	_kenney_accessories(body, model, model_name, shirt, pants, skin, hair, opts)
	if opts.has("name_label") and String(opts["name_label"]) != "":
		# 2,28: sobre casco de worker (2,10 m) y gorra de policía (2,02 m).
		_label(root, String(opts["name_label"]), 2.28)
	_register_visibility(root)
	return root

## Accesorios procedurales sobre el modelo Kenney (proporciones mini:
## cabeza grande centrada en y≈1,32, frente hacia -Z).
static func _kenney_accessories(body: Node3D, model: Node3D,
		model_name: String, shirt: Color, pants: Color,
		skin: Color, hair: Color, opts: Dictionary) -> void:
	# torso/head siguen a los huesos; si no hay esqueleto, caen a Body
	# (coordenadas autorales idénticas en reposo en ambos casos).
	var torso := _bone_accessory_root(model, "torso", "Torso")
	if torso == null:
		torso = body
	var head := _bone_accessory_root(model, "head", "HeadAcc")
	if head == null:
		head = body
	var white := _mat(Color(0.96, 0.96, 0.94), 0.8)
	var dark := _mat(Color(0.12, 0.11, 0.13), 0.5)
	var hair_mat := _mat(opts.get("hair_color", hair), 0.95)
	if opts.get("cape", false):
		var cape := _pivot(torso, Vector3(0, 1.08, 0.34), "Cape")
		if body.get_parent() != null:
			body.get_parent().set_meta("cape", cape)
		var cape_mat := _mat(opts.get("cape_color", Color(0.78, 0.10, 0.14)), 0.85)
		_part(cape, _box(Vector3(0.85, 1.15, 0.05)), cape_mat, Vector3(0, -0.55, 0.04))
		_part(cape, _box(Vector3(0.85, 0.10, 0.055)), _mat(Color(0.95, 0.75, 0.15), 0.7),
			Vector3(0, -1.10, 0.04))
	if opts.get("emblem", false):
		_part(torso, _sphere(0.17), _mat(Color(0.98, 0.62, 0.30), 0.5, 0.0, 0.25),
			Vector3(0, 0.92, -0.34), "Emblem", Vector3(1, 1.05, 0.45))
		_part(torso, _sphere(0.08), _mat(Color(0.30, 0.65, 0.30), 0.7),
			Vector3(0.08, 1.10, -0.35), "", Vector3(1.4, 0.45, 0.3), Vector3(0, 0, -0.5))
	if opts.get("lab_coat", false) or opts.get("coat", false):
		var coat_mat := _mat(Color(0.94, 0.95, 0.96), 0.85)
		_part(torso, _box(Vector3(0.78, 0.95, 0.06)), coat_mat, Vector3(0, 0.62, 0.30))
		for side in [-1.0, 1.0]:
			_part(torso, _box(Vector3(0.26, 0.92, 0.05)), coat_mat,
				Vector3(side * 0.27, 0.64, -0.30), "", Vector3.ONE, Vector3(0, side * -0.15, 0))
	if opts.get("hi_vis", false):
		_part(torso, _box(Vector3(0.72, 0.52, 0.58)), _mat(Color(0.95, 0.80, 0.10), 0.7, 0.0, 0.22),
			Vector3(0, 0.82, 0))
		for y in [0.68, 0.96]:
			_part(torso, _box(Vector3(0.74, 0.07, 0.60)), _mat(Color(0.85, 0.88, 0.90), 0.35, 0.5, 0.35),
				Vector3(0, y, 0))
	if opts.get("apron", false):
		_part(torso, _box(Vector3(0.58, 0.80, 0.04)), _mat(Color(0.92, 0.90, 0.85), 0.9),
			Vector3(0, 0.62, -0.32))
	if opts.get("tie", false):
		var tie_mat := _mat(opts.get("tie_color", Color(0.65, 0.12, 0.18)), 0.7)
		_part(torso, _box(Vector3(0.13, 0.52, 0.04)), tie_mat, Vector3(0, 0.86, -0.33))
	if opts.get("badge", false):
		_part(torso, _sphere(0.07), _mat(Color(0.92, 0.75, 0.25), 0.3, 0.8, 0.2),
			Vector3(-0.22, 0.98, -0.32), "", Vector3(1, 1.2, 0.4))
	if opts.get("belt", false):
		_part(torso, _cyl(0.40, 0.42, 0.12, 18),
			_mat(opts.get("belt_color", Color(0.95, 0.75, 0.15)), 0.6),
			Vector3(0, 0.58, 0), "", Vector3(1.05, 1, 0.82))
	if opts.get("backpack", false):
		_part(torso, _box(Vector3(0.52, 0.68, 0.26)),
			_mat(opts.get("backpack_color", Color(0.85, 0.45, 0.15)), 0.85),
			Vector3(0, 0.88, 0.38))
	if opts.get("clipboard", false):
		var board := _pivot(torso, Vector3(-0.58, 0.78, -0.18), "Clipboard")
		board.rotation = Vector3(-0.4, 0.3, 0)
		_part(board, _box(Vector3(0.38, 0.50, 0.03)), _mat(Color(0.55, 0.38, 0.22), 0.8), Vector3.ZERO)
		_part(board, _box(Vector3(0.32, 0.43, 0.015)), white, Vector3(0, 0, -0.025))
	if opts.get("cane", false):
		_part(torso, _cyl(0.025, 0.03, 1.0, 8), _mat(Color(0.45, 0.30, 0.18), 0.8),
			Vector3(0.58, 0.50, -0.10))
	if opts.get("pumpkin", false):
		_part(torso, _sphere(0.20), _mat(Color(0.92, 0.48, 0.10), 0.7),
			Vector3(0.55, 0.95, -0.25), "Pumpkin", Vector3(1, 0.85, 1))
		_part(torso, _cyl(0.03, 0.04, 0.10, 6), _mat(Color(0.30, 0.50, 0.20), 0.9),
			Vector3(0.55, 1.14, -0.25))
	# Cabeza: pelo rizado/barba/gafas/dientes/antifaz/gorra.
	if String(opts.get("hair_style", "")) == "curly":
		for i in range(9):
			var a := float(i) / 9.0 * TAU
			_part(head, _sphere(0.16), hair_mat,
				Vector3(cos(a) * 0.34, 1.62 + 0.05 * sin(a * 3.0), sin(a) * 0.34))
		_part(head, _sphere(0.28), hair_mat, Vector3(0, 1.72, 0.04))
	if opts.get("beard", false):
		_part(head, _sphere(0.34), hair_mat, Vector3(0, 1.08, -0.22), "",
			Vector3(1.05, 0.85, 0.85))
	if opts.get("teeth", false):
		_part(head, _box(Vector3(0.26, 0.16, 0.04)), white, Vector3(0, 1.10, -0.48))
		_part(head, _box(Vector3(0.025, 0.16, 0.045)), _mat(Color(0.75, 0.72, 0.65), 0.8),
			Vector3(0, 1.10, -0.48))
	if opts.get("glasses", false):
		var lens := _mat(Color(0.55, 0.75, 0.85, 0.45), 0.1, 0.6)
		for side in [-1.0, 1.0]:
			_part(head, _box(Vector3(0.26, 0.22, 0.02)), lens, Vector3(side * 0.20, 1.36, -0.50))
			_part(head, _box(Vector3(0.28, 0.035, 0.025)), dark, Vector3(side * 0.20, 1.48, -0.50))
			_part(head, _box(Vector3(0.28, 0.035, 0.025)), dark, Vector3(side * 0.20, 1.24, -0.50))
		_part(head, _box(Vector3(0.12, 0.035, 0.025)), dark, Vector3(0, 1.44, -0.50))
	if opts.get("safety_glasses", false):
		_part(head, _box(Vector3(0.72, 0.24, 0.03)), _mat(Color(0.65, 0.90, 0.95, 0.40), 0.08, 0.4),
			Vector3(0, 1.36, -0.50))
		_part(head, _box(Vector3(0.74, 0.05, 0.04)), _mat(Color(0.15, 0.65, 0.60), 0.6),
			Vector3(0, 1.50, -0.49))
	if opts.get("mask", false):
		_part(head, _sphere(0.50), _mat(opts.get("mask_color", Color(0.78, 0.12, 0.16)), 0.7),
			Vector3(0, 1.38, -0.16), "Mask", Vector3(1.02, 0.42, 0.82))
		for side in [-1.0, 1.0]:
			_part(head, _sphere(0.07), white, Vector3(side * 0.19, 1.38, -0.52), "",
				Vector3(1.2, 0.8, 0.4))
	# worker ya trae casco y male-c gorra de policía en la malla: no duplicar.
	if opts.get("hat", false) and model_name not in ["character-worker",
			"character-male-c"]:
		var hat_mat := _mat(opts.get("cap_color", Color(0.80, 0.14, 0.14)), 0.8)
		if String(opts.get("hat_style", "cap")) == "helmet":
			_part(head, _sphere(0.54), hat_mat, Vector3(0, 1.66, 0), "", Vector3(1, 0.62, 1))
			_part(head, _cyl(0.62, 0.62, 0.05, 20), hat_mat, Vector3(0, 1.62, 0))
		elif String(opts.get("hat_style", "cap")) == "beanie":
			_part(head, _sphere(0.52), hat_mat, Vector3(0, 1.64, 0.02), "", Vector3(1, 0.68, 1))
			_part(head, _sphere(0.11), white, Vector3(0, 1.98, 0.02))
		else:
			_part(head, _sphere(0.52), hat_mat, Vector3(0, 1.66, 0.02), "", Vector3(1, 0.55, 1))
			_part(head, _box(Vector3(0.55, 0.05, 0.45)), hat_mat, Vector3(0, 1.62, -0.62))

static func _build_kenney_dog(color: Color, opts: Dictionary) -> Node3D:
	var scene := _kenney_scene("res://assets/kenney/cube-pets/animal-dog.glb")
	if scene == null:
		return null
	var root := Node3D.new()
	root.name = "Dog"
	root.scale = Vector3.ONE * float(opts.get("scale", 0.62))
	root.set_meta("kind", "dog")
	root.set_meta("anim_phase", randf() * TAU)
	root.set_meta("anim_seed", randf() * 100.0)
	root.set_meta("gesture", "")
	root.set_meta("gesture_t", 0.0)
	root.set_meta("gesture_dur", 1.0)
	root.set_meta("sit_blend", 0.0)
	root.set_meta("kenney_model", "animal-dog")
	_blob_shadow(root, 0.55)
	var body := _pivot(root, Vector3.ZERO, "Body")
	var model := scene.instantiate() as Node3D
	if model == null:
		root.free()
		return null
	model.name = "KenneyModel"
	model.rotation.y = PI
	body.add_child(model)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visibility_range_end = visibility_range
		if mi.mesh == null:
			continue
		for surf in range(mi.mesh.get_surface_count()):
			var mat := mi.get_surface_override_material(surf)
			if mat == null:
				mat = mi.mesh.surface_get_material(surf)
			if mat != null:
				mi.set_surface_override_material(surf, _tinted(mat, color, 0.35))
	var anim := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim == null:
		root.free()
		return null
	for clip in anim.get_animation_list():
		var a := anim.get_animation(clip)
		if a and clip in ["idle", "walk", "run"]:
			a.loop_mode = Animation.LOOP_LINEAR
	root.set_meta("kenney_anim", anim)
	root.set_meta("kenney_clip", "")
	if opts.has("name_label") and String(opts["name_label"]) != "":
		_label(root, String(opts["name_label"]), 1.75)  # sobre las orejas
	_register_visibility(root)
	return root

static func _animate_kenney(root: Node3D, speed: float, delta: float, state: String) -> void:
	var anim := root.get_meta("kenney_anim") as AnimationPlayer
	if anim == null or not is_instance_valid(anim):
		return
	var is_dog := String(root.get_meta("kind", "person")) == "dog"
	# Gesto temporal -> clip Kenney equivalente.
	var gesture: String = root.get_meta("gesture", "")
	var clip := ""
	var speed_scale := 1.0
	if gesture != "":
		var gt: float = root.get_meta("gesture_t", 0.0) + delta
		var gd: float = root.get_meta("gesture_dur", 1.0)
		if gt >= gd:
			root.set_meta("gesture", "")
			gesture = ""
		else:
			root.set_meta("gesture_t", gt)
			clip = {"wave": "interact-right", "point": "interact-right",
				"punch": "attack-melee-right", "clap": "emote-yes",
				"hero": "idle", "shrug": "emote-yes", "bow": "pick-up"}.get(gesture, "idle")
			if is_dog:
				clip = "gesture-positive"
	if clip == "":
		if is_dog:
			clip = "idle" if state == "sit" or speed < 0.25 else ("run" if speed > 3.2 else "walk")
			speed_scale = clampf(speed / 1.7, 0.7, 1.8) if speed >= 0.25 else 1.0
		elif state == "sit":
			clip = "drive" if root.get_meta("drive_pose", false) else "sit"
		elif state in ["jump", "fall", "swim"]:
			clip = state if state != "swim" else "fall"
		elif state == "hero":
			clip = "idle"
		elif speed > 3.4:
			clip = "sprint"
			speed_scale = clampf(speed / 7.0, 0.8, 1.35)
		elif speed > 0.25:
			clip = "walk"
			speed_scale = clampf(speed / 2.2, 0.65, 1.9)
		else:
			clip = "idle"
	if not anim.has_animation(clip):
		clip = "idle"
	if String(root.get_meta("kenney_clip", "")) != clip or not anim.is_playing():
		anim.play(clip, 0.18)
		root.set_meta("kenney_clip", clip)
	anim.speed_scale = speed_scale
	# Capa de Don Juanito ondeando sobre el modelo (anclada al torso).
	var cape := (root.get_meta("cape") as Node3D) if root.has_meta("cape") else null
	if cape == null or not is_instance_valid(cape):
		cape = _node(root, "Body/Torso/Cape")
	if cape:
		var t := Time.get_ticks_msec() * 0.001 + float(root.get_meta("anim_seed", 0.0))
		cape.rotation.x = -0.10 - clampf(speed * 0.055, 0.0, 0.55) \
			+ sin(t * 3.4) * (0.05 + 0.03 * clampf(speed, 0.0, 3.0))
		cape.rotation.z = sin(t * 2.3) * 0.06
