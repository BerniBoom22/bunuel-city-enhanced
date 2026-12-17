class_name WorldBuilder
extends Node3D
## Genera el mundo 3D desde datos reales de OpenStreetMap (data/*.json).
## © OpenStreetMap contributors, ODbL 1.0. Coordenadas ya convertidas a metros
## locales (x = este, z = sur) por tools/osm_to_world.py.
##
## Rendimiento (web móvil, calidad Media): todo el decorado va fusionado en
## mallas por material Y rejilla de chunks (buckets "material@cx,cz";
## 512 m, 1024 m superficies planas, 2048 m suelo base; los chunks
## dispersos se fusionan en superceldas al volcar). Cada
## MeshInstance lleva su origen en el centro del chunk y vértices relativos,
## así el frustum culling, las cascadas de sombra y el visibility_range de
## los materiales de detalle (ventanas/puertas/props) descartan por barrio
## y no por pueblo entero. Árboles, hierba y farolas van instanciados
## (MultiMesh) también por chunk, con tronco+copa y farola fusionados en
## una sola malla con color de vértice (mitad de draw calls).
## Los quads comparten vértices (4 vértices/quad, no 6) y las ventanas se
## espacian más que en la v1 para pagar balcones/tejados/props sin disparar
## el total de vértices. Cifras en stats/perf_stats() (print de arranque).

var mats: Dictionary = {}
var buckets: Dictionary = {}        # "material@cx,cz" -> {v,n,uv,c,i,key,origin}
var collision_faces: PackedVector3Array = PackedVector3Array()
var pois: Array = []                # {name, pos:Vector3, town}
var road_segments: Array = []       # {a:Vector2, b:Vector2, kind, name}
var road_polylines: Array = []      # {pts:Array[Vector2], kind, name}
var street_points: Array = []       # Vector3 sobre calles residenciales
var stats := {
	"buildings": 0, "infill": 0, "roads": 0, "trees": 0, "windows": 0,
	"labels": 0, "roofs_gable": 0, "roofs_flat": 0, "balconies": 0,
	"shutters": 0, "awnings": 0, "shops": 0, "sign_labels": 0, "props": 0,
	"parked_cars": 0, "crosswalks": 0, "chimneys": 0, "antennas": 0,
	"solar": 0, "clothes": 0, "terraces": 0, "fountains": 0, "grass": 0,
	"lamps": 0, "verts": 0, "tris": 0, "buckets": 0,
	# Rendimiento (Bloque A): chunks/nodos/draw calls estimados y tiempos.
	"chunks": 0, "mesh_nodes": 0, "mm_nodes": 0, "draw_est": 0,
	"collision_faces": 0, "collision_shapes": 0,
	"gen_ms": 0, "mats_ms": 0, "flush_ms": 0,
}
## Estadísticas de rendimiento accesibles para main/smoke (ver perf_stats()).
var perf: Dictionary = {}
var rng := RandomNumberGenerator.new()
var vegetation: Node3D
var label_root: Node3D
var region := ""                    # pueblo en curso (para buckets/culling)
var trees_by_region: Dictionary = {}   # region -> {plaza:[], olive:[], pine:[]}
var grass_by_region: Dictionary = {}   # region -> [Transform3D]
var lamps_by_region: Dictionary = {}   # region -> [Transform3D con yaw]
var _veg_multimeshes: Array = []       # {mm, full, kind} para calidades
var _grass_nodes: Array = []
var _fountain_done: Dictionary = {}
var _plaza_candidate: Dictionary = {}  # town -> {pos, prio}
var _graffiti_done: Dictionary = {}
var _region_counts: Dictionary = {}  # region -> {clave: n} para topes por pueblo
var _building_obstacles: Array = []    # Vector3(x, z, radio) del pueblo en curso
var _poi_seen: Dictionary = {}         # "nombre@pueblo" -> true (dedupe O(1))
var _ranged_nodes: Array = []          # {node, base} para set_visibility_scale

# Topes de decorado POR PUEBLO (Calanda se construye primero y no debe
# comerse el presupuesto de Alcañiz/Andorra): protegen la calidad Media.
const CAP_BALCONIES := 430
const CAP_SHUTTERS := 650
const CAP_AWNINGS := 175
const CAP_SHOP_LABELS := 18
const CAP_PROPS := 385
const CAP_PARKED := 128
const CAP_CROSSWALKS := 95
const CAP_CHIMNEYS := 270
const CAP_ANTENNAS := 175
const CAP_SOLAR := 125
const CAP_CLOTHES := 155
const CAP_TERRACES := 36
const CAP_GRASS := 1100
const CAP_LAMPS := 285
const TREE_CAPS := {"plaza": 330, "olive": 680, "pine": 430}

# Rejilla de chunks para culling/LOD. 512 m equilibra draw calls visibles
# (~decenas) con vértices descartados; las superficies planas (sin sombra,
# pocos tris por m2) usan celdas de 1024 m para no multiplicar nodos.
const CHUNK_SIZE := 512.0
const CHUNK_SIZE_FLAT := 1024.0
const FLAT_KEYS := ["ground", "field", "asphalt", "sidewalk", "water"]
# Solo estos proyectan sombra: el resto ni entra en el pase de sombras.
const SHADOW_KEYS := ["wall", "brick", "stone", "roof", "industrial"]
# Distancia máxima (m, desde el centro del chunk) de los materiales de
# detalle: a esa distancia una ventana/persiana mide 1-2 px y la niebla ya
# la tapa; la estructura (muros/tejados/calles) no tiene límite.
# Ojo: visibility_range mide desde el ORIGEN del nodo (centro del chunk),
# no desde el AABB (verificado en Godot 4.8): la geometría del borde
# cercano se oculta ~256 m antes de la cifra nominal.
const VIS_RANGE := {
	"window": 820.0, "door": 820.0, "shutter": 680.0, "awning": 680.0,
	"detail": 620.0, "railing": 720.0, "solar": 760.0, "graffiti": 600.0,
}
const VIS_TREE := 1500.0
const VIS_GRASS := 380.0
const VIS_LAMP := 700.0

const SHOP_NAMES := [
	"PANADERÍA LA ESPIGA", "BAR EL TAMBOR", "CARNICERÍA LA HUERTA",
	"PELUQUERÍA MARINA", "FERRETERÍA EL ARCO", "CAFÉ PLAZA",
	"MERCERÍA PILAR", "TALLER GUADALOPE", "FRUTERÍA EL MELOCOTÓN",
	"PAPELERÍA DEL PUEBLO", "BAR LA ROMPIDA", "ULTRAMARINOS CARMEN",
	"ESTANCO MAYOR", "FLORISTERÍA AZAHAR", "PESCADERÍA DEL BAJO ARAGÓN",
	"BAR EL CALVARIO", "DROGUERÍA LA FUENTE", "ZAPATERÍA ANDAR",
]
const ROAD_WIDTH := {
	"trunk": 11.0, "primary": 9.0, "secondary": 8.0, "tertiary": 7.0,
	"residential": 6.0, "unclassified": 5.5, "living_street": 5.0,
	"service": 4.0, "pedestrian": 4.5, "footway": 2.0, "path": 1.8, "track": 3.2,
}

# ------------------------------------------------------------- primitivas

func _chunk_size(key: String) -> float:
	if key == "ground":
		return 2048.0  # plano base: celdas grandes, apenas tris por m2
	return CHUNK_SIZE_FLAT if key in FLAT_KEYS else CHUNK_SIZE

## Bucket del chunk que contiene `center` (centroide de la primitiva; las
## primitivas que cruzan el borde van enteras a un chunk, su AABB real lo
## refleja). Los vértices se guardan relativos a "origin" (centro del
## chunk) para que el MeshInstance nazca ya colocado y el
## visibility_range mida desde el chunk, no desde el origen del mundo.
func _bucket(key: String, center: Vector3) -> Dictionary:
	var size := _chunk_size(key)
	var cx := floori(center.x / size)
	var cz := floori(center.z / size)
	# Sin región en la clave: la celda ya es espacial y así el suelo global,
	# el de pueblo y la carretera de enlace comparten bucket si coinciden.
	var full := key + "@" + str(cx) + "," + str(cz)
	if not buckets.has(full):
		buckets[full] = {"v": PackedVector3Array(), "n": PackedVector3Array(),
			"uv": PackedVector2Array(), "c": PackedColorArray(),
			"i": PackedInt32Array(), "key": key, "cell": Vector2i(cx, cz),
			"size": size, "region": region,
			"origin": Vector3((float(cx) + 0.5) * size, 0.0, (float(cz) + 0.5) * size)}
	return buckets[full]

func _auto_uv(p: Vector3, n: Vector3, s: float) -> Vector2:
	if absf(n.y) > 0.55:
		return Vector2(p.x, p.z) * s
	if absf(n.x) > absf(n.z):
		return Vector2(p.z, -p.y) * s
	return Vector2(p.x, -p.y) * s

func _push_vert(b: Dictionary, p: Vector3, n: Vector3, col: Color, uv: Vector2,
		origin: Vector3) -> void:
	b["v"].append(p - origin)
	b["n"].append(n)
	b["c"].append(col)
	b["uv"].append(uv)

func add_tri(key: String, a: Vector3, b: Vector3, c: Vector3, col: Color, uv_scale: float = 0.12) -> void:
	var n := (b - a).cross(c - a)
	if n.length() < 0.0001:
		return
	n = n.normalized()
	var bk := _bucket(key, (a + b + c) / 3.0)
	var o: Vector3 = bk["origin"]
	var base: int = bk["v"].size()
	_push_vert(bk, a, n, col, _auto_uv(a, n, uv_scale), o)
	_push_vert(bk, b, n, col, _auto_uv(b, n, uv_scale), o)
	_push_vert(bk, c, n, col, _auto_uv(c, n, uv_scale), o)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2]))

func add_tri_uv(key: String, a: Vector3, b: Vector3, c: Vector3, col: Color,
		ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var n := (b - a).cross(c - a)
	if n.length() < 0.0001:
		return
	n = n.normalized()
	var bk := _bucket(key, (a + b + c) / 3.0)
	var o: Vector3 = bk["origin"]
	var base: int = bk["v"].size()
	_push_vert(bk, a, n, col, ua, o)
	_push_vert(bk, b, n, col, ub, o)
	_push_vert(bk, c, n, col, uc, o)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2]))

## Quad con vértices compartidos (4 en vez de 6). Orden a-b-c-d en el perímetro.
func add_quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, uv_scale: float = 0.12) -> void:
	var n := (b - a).cross(d - a)
	if n.length() < 0.0001:
		return
	n = n.normalized()
	var bk := _bucket(key, (a + c) * 0.5)
	var o: Vector3 = bk["origin"]
	var base: int = bk["v"].size()
	_push_vert(bk, a, n, col, _auto_uv(a, n, uv_scale), o)
	_push_vert(bk, b, n, col, _auto_uv(b, n, uv_scale), o)
	_push_vert(bk, c, n, col, _auto_uv(c, n, uv_scale), o)
	_push_vert(bk, d, n, col, _auto_uv(d, n, uv_scale), o)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))

func add_quad_uv(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	var n := (b - a).cross(d - a)
	if n.length() < 0.0001:
		return
	n = n.normalized()
	var bk := _bucket(key, (a + c) * 0.5)
	var o: Vector3 = bk["origin"]
	var base: int = bk["v"].size()
	_push_vert(bk, a, n, col, ua, o)
	_push_vert(bk, b, n, col, ub, o)
	_push_vert(bk, c, n, col, uc, o)
	_push_vert(bk, d, n, col, ud, o)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))

## Quad con normal explícita y orden de vértices tal cual (Godot: frente CW).
func _quad_lit(key: String, pts: Array, uvs: Array, col: Color, normal: Vector3) -> void:
	var bk := _bucket(key, (pts[0] + pts[2]) * 0.5)
	var o: Vector3 = bk["origin"]
	var base: int = bk["v"].size()
	for i in range(4):
		_push_vert(bk, pts[i], normal, col, uvs[i], o)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))

## Quad garantizando que la normal mira hacia `desired` (invierte si hace falta).
func _quad_toward(key: String, pts: Array, uvs: Array, col: Color, desired: Vector3) -> void:
	var n: Vector3 = (pts[1] - pts[0]).cross(pts[3] - pts[0])
	if n.dot(desired) < 0.0:
		pts = [pts[0], pts[3], pts[2], pts[1]]
		uvs = [uvs[0], uvs[3], uvs[2], uvs[1]]
	add_quad_uv(key, pts[0], pts[1], pts[2], pts[3], col, uvs[0], uvs[1], uvs[2], uvs[3])

## Como _quad_toward pero con color por vértice (AO/grime de zócalo en
## fachadas sin coste: mismo quad, degradado interpolado por la GPU).
func _quad_toward_cols(key: String, pts: Array, uvs: Array, cols: Array,
		desired: Vector3) -> void:
	var n: Vector3 = (pts[1] - pts[0]).cross(pts[3] - pts[0])
	if n.length() < 0.0001:
		return
	if n.dot(desired) < 0.0:
		pts = [pts[0], pts[3], pts[2], pts[1]]
		uvs = [uvs[0], uvs[3], uvs[2], uvs[1]]
		cols = [cols[0], cols[3], cols[2], cols[1]]
	n = n.normalized()
	if n.dot(desired) < 0.0:
		n = -n
	var bk := _bucket(key, (pts[0] + pts[2]) * 0.5)
	var o: Vector3 = bk["origin"]
	var base: int = bk["v"].size()
	for i in range(4):
		_push_vert(bk, pts[i], n, cols[i], uvs[i], o)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))

## Quad vertical centrado mirando hacia `outward` (ventanas, puertas, rótulos…).
func _quad_facing(key: String, center: Vector3, outward: Vector3, w: float, h: float,
		col: Color, uv_rect: Rect2 = Rect2(0, 0, 1, 1)) -> void:
	var right := Vector3.UP.cross(outward).normalized()
	if right.length() < 0.1:
		right = Vector3.RIGHT
	var hw := right * w * 0.5
	var hh := Vector3.UP * h * 0.5
	# Orden bl-tl-tr-br: con bl-br-tr-tl Godot lo trata como cara trasera y
	# lo descarta (ventanas invisibles). Normal explícita hacia fuera.
	var pts := [center - hw - hh, center - hw + hh, center + hw + hh, center + hw - hh]
	var uvs := [Vector2(uv_rect.position.x, uv_rect.end.y), Vector2(uv_rect.position.x, uv_rect.position.y),
		Vector2(uv_rect.end.x, uv_rect.position.y), Vector2(uv_rect.end.x, uv_rect.end.y)]
	var bk := _bucket(key, center)
	var o: Vector3 = bk["origin"]
	var base: int = bk["v"].size()
	for i in range(4):
		_push_vert(bk, pts[i], outward, col, uvs[i], o)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))

func _collide_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	collision_faces.append_array(PackedVector3Array([a, b, c, a, c, d]))

func add_box_basis(key: String, center: Vector3, basis: Basis, size: Vector3, col: Color, collide: bool = false, uv_scale: float = 0.35) -> void:
	var h := size * 0.5
	var corners: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(center + basis * Vector3(sx * h.x, sy * h.y, sz * h.z))
	var faces := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for f in faces:
		var a: Vector3 = corners[f[0]]; var b: Vector3 = corners[f[1]]
		var c: Vector3 = corners[f[2]]; var d: Vector3 = corners[f[3]]
		add_quad(key, a, b, c, d, col, uv_scale)
		if collide:
			_collide_quad(a, b, c, d)

## Caja sin tapa/fondo (zócalos, cornisas): 4 quads laterales (+tapa opcional).
func _box_shell(key: String, center: Vector3, basis: Basis, size: Vector3, col: Color,
		include_top: bool = false) -> void:
	var h := size * 0.5
	var corners: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(center + basis * Vector3(sx * h.x, sy * h.y, sz * h.z))
	var faces := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 2, 6, 4], [1, 5, 7, 3]]
	if include_top:
		faces.append([2, 3, 7, 6])
	for f in faces:
		add_quad(key, corners[f[0]], corners[f[1]], corners[f[2]], corners[f[3]], col, 0.35)

func add_box(key: String, center: Vector3, size: Vector3, yaw: float, col: Color, collide: bool = false) -> void:
	add_box_basis(key, center, Basis(Vector3.UP, yaw), size, col, collide)

## Tejado a dos aguas sobre rectángulo local (cumbrera en el eje X local).
func add_gable_roof(center: Vector3, size: Vector2, base_y: float, height: float, yaw: float, col: Color) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var u := basis * Vector3.RIGHT
	var v := basis * Vector3.BACK
	_gable(Vector2(center.x, center.z), Vector2(u.x, u.z), Vector2(v.x, v.z),
		size.x * 0.5, size.y * 0.5, base_y, height, col, col.darkened(0.08))

## Dos aguas genérico: centro 2D, ejes u (cumbrera) y v, semiejes, alero incluido.
func _gable(center: Vector2, u: Vector2, v: Vector2, hu: float, hv: float,
		base_y: float, ridge_h: float, roof_col: Color, gable_col: Color) -> void:
	var over := 0.5
	var p := func(su: float, sv: float, y: float) -> Vector3:
		var q := center + u * su + v * sv
		return Vector3(q.x, y, q.y)
	var ridge_y := base_y + ridge_h
	for sgn in [-1.0, 1.0]:
		var eave_a: Vector3 = p.call(-hu - over, sgn * (hv + over), base_y - 0.06)
		var eave_b: Vector3 = p.call(hu + over, sgn * (hv + over), base_y - 0.06)
		var ridge_b: Vector3 = p.call(hu + over, 0.0, ridge_y)
		var ridge_a: Vector3 = p.call(-hu - over, 0.0, ridge_y)
		var slope_len := sqrt(pow(hv + over, 2.0) + pow(ridge_h + 0.06, 2.0))
		var slope_n := Vector3(v.x * sgn * ridge_h, hv + over, v.y * sgn * ridge_h).normalized()
		var uv_ea := Vector2(0, slope_len * 0.42)
		var uv_eb := Vector2((hu * 2.0 + 1.0) * 0.42, slope_len * 0.42)
		var uv_rb := Vector2((hu * 2.0 + 1.0) * 0.42, 0)
		var uv_ra := Vector2(0, 0)
		if sgn > 0.0:
			_quad_lit("roof", [eave_a, eave_b, ridge_b, ridge_a],
				[uv_ea, uv_eb, uv_rb, uv_ra], roof_col, slope_n)
		else:
			_quad_lit("roof", [eave_a, ridge_a, ridge_b, eave_b],
				[uv_ea, uv_ra, uv_rb, uv_eb], roof_col, slope_n)
		# Canalón/fascia bajo el alero.
		var f_a: Vector3 = p.call(-hu - over, sgn * (hv + over), base_y - 0.30)
		var f_b: Vector3 = p.call(hu + over, sgn * (hv + over), base_y - 0.30)
		_quad_toward("detail", [f_a, f_b, eave_b, eave_a],
			[Vector2.ZERO, Vector2.ONE, Vector2.ONE, Vector2.ZERO],
			Color(0.36, 0.27, 0.20), Vector3(v.x * sgn, 0, v.y * sgn))
	for sgn in [-1.0, 1.0]:
		var a: Vector3 = p.call(sgn * hu, -hv, base_y)
		var b: Vector3 = p.call(sgn * hu, hv, base_y)
		var apex: Vector3 = p.call(sgn * hu, 0.0, ridge_y - 0.04)
		var n := (b - a).cross(apex - a)
		if n.dot(Vector3(u.x * sgn, 0, u.y * sgn)) < 0.0:
			var tmp := a; a = b; b = tmp
		add_tri("wall", a, b, apex, gable_col, 0.14)
	# Cumbrera: caballete de 2 quads (no caja).
	for sgn in [-1.0, 1.0]:
		_quad_toward("roof",
			[p.call(-hu - over, sgn * 0.24, ridge_y - 0.05), p.call(hu + over, sgn * 0.24, ridge_y - 0.05),
				p.call(hu + over, 0.0, ridge_y + 0.10), p.call(-hu - over, 0.0, ridge_y + 0.10)],
			[Vector2(0, 0.2), Vector2(hu * 0.84, 0.2), Vector2(hu * 0.84, 0), Vector2(0, 0)],
			roof_col.darkened(0.18), Vector3(v.x * sgn, 0.8, v.y * sgn))

func _disc_h(key: String, center: Vector3, radius: float, col: Color, seg: int = 12) -> void:
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := center + Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var p1 := center + Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		add_tri(key, center, p1, p0, col, 0.3)

func _cylinder(key: String, center: Vector3, r_bot: float, r_top: float, height: float,
		col: Color, seg: int = 10, cap_top: bool = true, collide: bool = false) -> void:
	var y0 := center.y - height * 0.5
	var y1 := center.y + height * 0.5
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var p0 := Vector3(center.x, y0, center.z) + d0 * r_bot
		var p1 := Vector3(center.x, y0, center.z) + d1 * r_bot
		var p2 := Vector3(center.x, y1, center.z) + d1 * r_top
		var p3 := Vector3(center.x, y1, center.z) + d0 * r_top
		_quad_toward(key, [p0, p1, p2, p3],
			[Vector2(0, 1), Vector2(0.4, 1), Vector2(0.4, 0), Vector2(0, 0)], col, (d0 + d1) * 0.5)
		if collide:
			_collide_quad(p0, p1, p2, p3)
	if cap_top and r_top > 0.02:
		_disc_h(key, Vector3(center.x, y1, center.z), r_top, col, seg)

func _cone(key: String, base_center: Vector3, radius: float, height: float, col: Color, seg: int = 10) -> void:
	_cylinder(key, base_center + Vector3(0, height * 0.5, 0), radius, 0.03, height, col, seg, false)

func _octa(key: String, center: Vector3, r: Vector3, col: Color) -> void:
	var top := center + Vector3(0, r.y, 0)
	var bot := center - Vector3(0, r.y, 0)
	var ring: Array = []
	for i in range(4):
		var a := TAU * float(i) / 4.0 + PI * 0.25
		ring.append(center + Vector3(cos(a) * r.x, 0, sin(a) * r.z))
	for i in range(4):
		add_tri(key, ring[i], ring[(i + 1) % 4], top, col, 0.4)
		add_tri(key, ring[(i + 1) % 4], ring[i], bot, col.darkened(0.15), 0.4)

func _signed_area(pts: Array) -> float:
	var a := 0.0
	for i in range(pts.size()):
		var p: Vector2 = pts[i]
		var q: Vector2 = pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5

func _centroid(pts: Array) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / maxf(1.0, float(pts.size()))

## Hash determinista 0..1 (estable entre ejecuciones, sin depender del orden).
func _h01(id_value: int, salt: int) -> float:
	var h: int = (abs(id_value) % 1000003) * 374761393 + salt * 668265263
	h = (h ^ (h >> 13)) & 0x7fffffff
	h = (h * 1274126177) & 0x7fffffff
	return float(h % 10000) / 10000.0

func _pick(id_value: int, salt: int, palette: Array) -> Color:
	return palette[int(_h01(id_value, salt) * float(palette.size())) % palette.size()]

func _under_cap(key: String, cap: int) -> bool:
	return int(_region_counts.get(region, {}).get(key, 0)) < cap

func _bump(key: String) -> void:
	if not _region_counts.has(region):
		_region_counts[region] = {}
	_region_counts[region][key] = int(_region_counts[region].get(key, 0)) + 1

## Caja orientada mínima (eje principal) de una huella: centro, u, v, semiejes, cobertura.
func _obb(pts: Array, area: float) -> Dictionary:
	var best := {}
	var best_area := INF
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		var edge := b - a
		if edge.length() < 2.0:
			continue
		var u := edge.normalized()
		var v := Vector2(-u.y, u.x)
		var min_u := INF; var max_u := -INF; var min_v := INF; var max_v := -INF
		for p in pts:
			var du: float = (p as Vector2).dot(u)
			var dv: float = (p as Vector2).dot(v)
			min_u = minf(min_u, du); max_u = maxf(max_u, du)
			min_v = minf(min_v, dv); max_v = maxf(max_v, dv)
		var rect_area := (max_u - min_u) * (max_v - min_v)
		if rect_area < best_area:
			best_area = rect_area
			best = {"u": u, "v": v, "hu": (max_u - min_u) * 0.5, "hv": (max_v - min_v) * 0.5,
				"center": u * (min_u + max_u) * 0.5 + v * (min_v + max_v) * 0.5}
	if best.is_empty():
		var c := _centroid(pts)
		return {"u": Vector2.RIGHT, "v": Vector2.DOWN, "hu": 4.0, "hv": 4.0,
			"center": c, "coverage": 0.0}
	if float(best["hu"]) < float(best["hv"]):
		var tu: Vector2 = best["u"]
		best["u"] = best["v"]
		best["v"] = Vector2(-tu.y, tu.x)
		var th: float = best["hu"]
		best["hu"] = best["hv"]
		best["hv"] = th
	best["coverage"] = clampf(area / maxf(1.0, best_area), 0.0, 1.0)
	return best

# ------------------------------------------------------------------ build

func build(towns: Array) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	rng.seed = 20261216
	mats = MaterialsFactory.make_all()
	stats["mats_ms"] = Time.get_ticks_msec() - t0
	vegetation = Node3D.new()
	vegetation.name = "Vegetation"
	add_child(vegetation)
	label_root = Node3D.new()
	label_root.name = "Labels"
	add_child(label_root)
	region = ""
	_ground()
	for town in towns:
		_build_town(town)
	region = "link"
	_connecting_roads(towns)
	region = ""
	var t_flush := Time.get_ticks_msec()
	_flush_meshes()
	_flush_vegetation()
	_flush_collision()
	stats["flush_ms"] = Time.get_ticks_msec() - t_flush
	stats["gen_ms"] = Time.get_ticks_msec() - t0
	perf = perf_stats()
	print("WorldBuilder: ", stats, " vegetation=", vegetation_counts())
	return {"pois": pois, "road_segments": road_segments, "road_polylines": road_polylines,
		"street_points": street_points, "stats": stats, "materials": mats,
		"perf": perf}

## Resumen de rendimiento para que main lo imprima en arranque/smoke sin
## tocar stats: chunks y nodos de malla/MultiMesh, draw calls estimados si
## todo estuviera en pantalla (el culling por chunk/visibility_range deja
## los visibles en decenas), vértices/triángulos y tiempos de generación.
func perf_stats() -> Dictionary:
	return {
		"chunks": stats["chunks"], "chunk_size": CHUNK_SIZE,
		"mesh_nodes": stats["mesh_nodes"], "mm_nodes": stats["mm_nodes"],
		"label_nodes": stats["labels"] + stats["sign_labels"],
		"draw_est_total": stats["draw_est"],
		"verts": stats["verts"], "tris": stats["tris"],
		"materials": mats.size(),
		"collision_faces": stats["collision_faces"],
		"collision_shapes": stats["collision_shapes"],
		"gen_ms": stats["gen_ms"], "mats_ms": stats["mats_ms"],
		"flush_ms": stats["flush_ms"],
	}

## Escala los visibility_range de detalle/vegetación/rótulos según
## calidad (main puede llamar p. ej. [0.65, 0.85, 1.0, 1.25][quality]
## desde _apply_quality). La estructura no tiene rango y no se toca.
func set_visibility_scale(factor: float) -> void:
	for entry in _ranged_nodes:
		var node: GeometryInstance3D = entry["node"]
		if is_instance_valid(node):
			node.visibility_range_end = float(entry["base"]) * factor
	if label_root:
		for l in label_root.get_children():
			if l.has_meta("vis_base"):
				(l as Label3D).visibility_range_end = float(l.get_meta("vis_base")) * factor

## Calidad de vegetación sin romper main: main hoy hace vegetation.visible =
## quality > 0; si pasa a llamar a esto, Baja conserva árboles ralos en vez
## de quedarse sin nada y la hierba solo entra desde Media.
func set_vegetation_quality(level: int) -> void:
	if vegetation == null:
		return
	vegetation.visible = true
	var tree_frac: float = [0.4, 0.75, 1.0, 1.0][clampi(level, 0, 3)]
	var grass_frac: float = [0.0, 0.5, 1.0, 1.0][clampi(level, 0, 3)]
	for entry in _veg_multimeshes:
		if entry["kind"] in ["lamp", "lamp_bulb"]:
			continue  # las farolas no se adelgazan con la vegetación
		var mm: MultiMesh = entry["mm"]
		var frac: float = grass_frac if entry["kind"] == "grass" else tree_frac
		mm.visible_instance_count = int(float(entry["full"]) * frac)
	for node in _grass_nodes:
		(node as Node3D).visible = level >= 1

func vegetation_counts() -> Dictionary:
	var out := {"plaza": 0, "olive": 0, "pine": 0, "grass": 0, "lamps": 0}
	for reg in trees_by_region.keys():
		for kind in out.keys():
			if kind in ["plaza", "olive", "pine"]:
				out[kind] += (trees_by_region[reg].get(kind, []) as Array).size()
	for reg in grass_by_region.keys():
		out["grass"] += (grass_by_region[reg] as Array).size()
	for reg in lamps_by_region.keys():
		out["lamps"] += (lamps_by_region[reg] as Array).size()
	return out

## Plano de suelo en rejilla de celdas ~chunk: un solo quad gigante tendría
## un AABB de 10 km que anula el frustum culling de su bucket.
func _ground_plane(center: Vector2, half: Vector2, y: float, col: Color,
		uv_scale: float, cell: float) -> void:
	var nx := maxi(1, int(ceil(half.x * 2.0 / cell)))
	var nz := maxi(1, int(ceil(half.y * 2.0 / cell)))
	for ix in range(nx):
		for iz in range(nz):
			var x0 := center.x - half.x + half.x * 2.0 * float(ix) / float(nx)
			var x1 := center.x - half.x + half.x * 2.0 * float(ix + 1) / float(nx)
			var z0 := center.y - half.y + half.y * 2.0 * float(iz) / float(nz)
			var z1 := center.y - half.y + half.y * 2.0 * float(iz + 1) / float(nz)
			_quad_lit("ground", [Vector3(x0, y, z0), Vector3(x1, y, z0),
				Vector3(x1, y, z1), Vector3(x0, y, z1)],
				[Vector2(x0, z0) * uv_scale, Vector2(x1, z0) * uv_scale,
					Vector2(x1, z1) * uv_scale, Vector2(x0, z1) * uv_scale],
				col, Vector3.UP)

func _ground() -> void:
	_ground_plane(Vector2.ZERO, Vector2(5200, 4200), -0.08,
		Color(0.68, 0.61, 0.47), 0.02, 2048.0)
	# Una sola caja de colisión con la misma cobertura y cota superior
	# (y=-0.05) que las 572 baldosas anteriores: menos nodos y broadphase.
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	add_child(body)
	var box := BoxShape3D.new()
	box.size = Vector3(10400.0, 1.0, 8800.0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = Vector3(0, -0.55, 0)
	body.add_child(shape)
	stats["collision_shapes"] += 1

func _load_town(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("No se pudo abrir " + path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}

func _build_town(town: Dictionary) -> void:
	region = String(town["name"])
	_building_obstacles.clear()
	var offset: Vector2 = town["offset"]
	var data := _load_town(town["path"])
	if data.is_empty():
		return
	_ground_plane(offset, Vector2(1500, 1300), -0.04,
		Color(0.72, 0.66, 0.52), 0.03, CHUNK_SIZE_FLAT)
	var infill_candidates: Array = []
	for el in data.get("elements", []):
		var tags: Dictionary = el.get("tags", {})
		var raw: Array = el.get("pts", [])
		var pts: Array = []
		for p in raw:
			pts.append(Vector2(float(p[0]), float(p[1])) + offset)
		if pts.is_empty():
			continue
		if tags.has("building") and pts.size() >= 4:
			_building(el, tags, pts, town)
		elif tags.has("highway") and pts.size() >= 2:
			_road(tags, pts, town)
			if town.get("infill", false) and tags["highway"] == "residential":
				infill_candidates.append(pts)
		elif tags.has("waterway") and pts.size() >= 2:
			var w := 16.0 if tags["waterway"] == "river" else 6.0
			_ribbon(pts, w, 0.05, "water", Color.WHITE, 0.08)
			if tags.has("name"):
				_add_poi(tags["name"], pts[pts.size() / 2], town["name"], false)
		elif (tags.has("landuse") or tags.has("natural") or tags.has("leisure")) and pts.size() >= 4:
			_landuse(tags, pts, town)
		elif tags.get("amenity", "") in ["fountain", "parking", "marketplace"] and pts.size() >= 4:
			_landuse(tags, pts, town)
		if tags.has("name") and pts.size() == 1:
			_add_poi(tags["name"], pts[0], town["name"], true)
			var nm := String(tags["name"])
			if nm.contains("Mirador del Castillo"):
				_castle(pts[0], false)
			elif nm == "Castillo de Calanda":
				_castle(pts[0], true)
	# Fuente + terrazas de la Plaza de España (si no vino como polígono leisure).
	if _plaza_candidate.has(town["name"]) and not _fountain_done.has(town["name"]):
		var pos: Vector2 = _plaza_candidate[town["name"]]["pos"]
		_fountain(pos, 3.1)
		_fountain_done[town["name"]] = true
		_plaza_furniture(pos, 13.0, int(offset.x) + 55)
	if town.get("infill", false):
		_infill(infill_candidates, offset, int(town.get("infill_cap", 700)))

func _add_poi(name_value: String, p: Vector2, town_name: String, label: bool) -> void:
	var seen_key := name_value + "@" + town_name
	if _poi_seen.has(seen_key):
		return
	_poi_seen[seen_key] = true
	pois.append({"name": name_value, "pos": Vector3(p.x, 0, p.y), "town": town_name})
	if label and stats["labels"] < 90:
		stats["labels"] += 1
		var l := Label3D.new()
		l.text = name_value
		l.font_size = 96
		l.pixel_size = 0.013
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = false
		l.modulate = Color(1, 0.98, 0.90)
		l.outline_size = 18
		l.outline_modulate = Color(0.10, 0.06, 0.03, 0.92)
		l.position = Vector3(p.x, 11.5, p.y)
		# A más de ~460 m el texto ya no se lee y solo suma draw calls.
		l.visibility_range_end = 460.0
		l.visibility_range_end_margin = 60.0
		l.set_meta("vis_base", 460.0)
		label_root.add_child(l)

## Rótulo plano sobre fachada (no billboard), legible desde `outward`.
func _sign_label(text: String, pos: Vector3, outward: Vector3, pixel: float, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = pixel
	l.modulate = col
	l.outline_size = 14
	l.outline_modulate = Color(0.08, 0.05, 0.03, 0.92)
	var z_axis := outward.normalized()
	var x_axis := Vector3.UP.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	l.transform = Transform3D(Basis(x_axis, y_axis, z_axis), pos)
	l.visibility_range_end = 300.0
	l.visibility_range_end_margin = 40.0
	l.set_meta("vis_base", 300.0)
	label_root.add_child(l)
	stats["sign_labels"] += 1
	_bump("sign_labels")

# ------------------------------------------------------------------ calles

func _ribbon(pts: Array, width: float, y: float, key: String, col: Color,
		uv_scale: float = 0.12, offset: float = 0.0) -> void:
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var dir := b - a
		var seg_len := dir.length()
		if seg_len < 0.5:
			continue
		dir = dir / seg_len
		var side := Vector2(-dir.y, dir.x)
		var s := side * width * 0.5
		# Subdividir tramos largos (carreteras/ríos con nodos OSM escasos):
		# cada sub-quad cae en su chunk y el AABB no arrastra kilómetros.
		# Las UV son de mundo, así que la subdivisión es invisible.
		var steps := maxi(1, int(ceil(seg_len / 220.0)))
		for st in range(steps):
			var pa := a.lerp(b, float(st) / float(steps))
			var pb := a.lerp(b, float(st + 1) / float(steps))
			var a2 := pa - dir * width * 0.28 + side * offset
			var b2 := pb + dir * width * 0.28 + side * offset
			var pts4 := [Vector3(a2.x - s.x, y, a2.y - s.y), Vector3(b2.x - s.x, y, b2.y - s.y),
				Vector3(b2.x + s.x, y, b2.y + s.y), Vector3(a2.x + s.x, y, a2.y + s.y)]
			var uvs4: Array = []
			for q in pts4:
				uvs4.append(Vector2(q.x, q.z) * uv_scale)
			_quad_lit(key, pts4, uvs4, col, Vector3.UP)

func _road(tags: Dictionary, pts: Array, town: Dictionary) -> void:
	var kind: String = tags.get("highway", "residential")
	if tags.has("tunnel"):
		return
	var width: float = ROAD_WIDTH.get(kind, 5.0)
	var y := 0.06
	var col := Color(0.29, 0.29, 0.31)  # asfalto no tan negro: se lee con sol
	var key := "asphalt"
	match kind:
		"pedestrian", "living_street":
			col = Color(0.62, 0.55, 0.45); y = 0.07; key = "sidewalk"
		"footway", "path":
			col = Color(0.66, 0.59, 0.46); y = 0.05; key = "ground"
		"track":
			col = Color(0.62, 0.52, 0.38); y = 0.04; key = "ground"
		"service":
			col = Color(0.38, 0.38, 0.40)
	if tags.get("surface", "") in ["unpaved", "dirt", "earth", "compacted"]:
		col = Color(0.64, 0.54, 0.40); key = "ground"
	var urban := kind in ["residential", "primary", "secondary", "tertiary",
		"trunk", "unclassified", "living_street"]
	if urban:
		# Acera + bordillo claro a cada lado (el bordillo vende la calle).
		_ribbon(pts, width + 3.4, y - 0.025, "sidewalk", Color(0.70, 0.67, 0.62), 0.30)
		if kind in ["residential", "living_street", "pedestrian"]:
			for sgn in [-1.0, 1.0]:
				_ribbon(pts, 0.30, y + 0.012, "sidewalk", Color(0.86, 0.84, 0.80),
					0.4, sgn * (width * 0.5 + 0.15))
	_ribbon(pts, width, y, key, col, 0.30)
	stats["roads"] += 1
	road_polylines.append({"pts": pts, "kind": kind, "name": tags.get("name", "")})
	for i in range(pts.size() - 1):
		road_segments.append({"a": pts[i], "b": pts[i + 1], "kind": kind, "name": tags.get("name", "")})
		if kind in ["residential", "living_street", "pedestrian"]:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var steps := int(a.distance_to(b) / 18.0)
			for s in range(steps + 1):
				var p := a.lerp(b, float(s) / maxf(1.0, float(steps)))
				street_points.append(Vector3(p.x, 0, p.y))
	# Marcas viales: eje discontinuo + líneas de borde en vías principales.
	if kind in ["primary", "secondary", "trunk", "tertiary"]:
		for sgn in [-1.0, 1.0]:
			_ribbon(pts, 0.13, y + 0.014, "detail", Color(0.88, 0.87, 0.82),
				0.5, sgn * (width * 0.5 - 0.35))
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var length := a.distance_to(b)
			if length < 6.0:
				continue
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x) * 0.14
			var d := 2.0
			while d < length - 2.0:
				var p1 := a + dir * d
				var p2 := a + dir * minf(d + 3.0, length)
				_quad_lit("detail", [Vector3(p1.x - side.x, y + 0.016, p1.y - side.y),
					Vector3(p2.x - side.x, y + 0.016, p2.y - side.y),
					Vector3(p2.x + side.x, y + 0.016, p2.y + side.y),
					Vector3(p1.x + side.x, y + 0.016, p1.y + side.y)],
					[Vector2.ZERO, Vector2.ONE, Vector2.ONE, Vector2.ZERO],
					Color(0.95, 0.93, 0.85), Vector3.UP)
				d += 7.0
	_street_life(kind, pts, width)
	if tags.has("name"):
		if tags["name"] == "Plaza de España":
			var prio := 2 if kind == "pedestrian" else 1
			var cur: Dictionary = _plaza_candidate.get(town["name"], {})
			if prio > int(cur.get("prio", 0)):
				_plaza_candidate[town["name"]] = {"pos": _centroid(pts), "prio": prio}
		if kind in ["residential", "pedestrian", "living_street"]:
			_add_poi(tags["name"], pts[pts.size() / 2], town["name"], false)

## Farolas, coches aparcados, pasos cebra, bancos, contenedores, señales,
## macetas y arbolado de calle. Todo fusionado/instanciado y con topes.
func _street_life(kind: String, pts: Array, width: float) -> void:
	var urban := kind in ["residential", "primary", "secondary", "tertiary",
		"unclassified", "living_street", "pedestrian"]
	if not urban:
		return
	var lamp_acc := rng.randf() * 40.0
	var prop_acc := rng.randf() * 30.0
	var tree_acc := rng.randf() * 36.0
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var length := a.distance_to(b)
		if length < 4.0:
			continue
		var dir := (b - a) / length
		var side_dir := Vector2(-dir.y, dir.x)
		# Farolas alternando lado, brazo hacia la calzada.
		lamp_acc += length
		if kind in ["residential", "primary", "secondary", "living_street"] \
				and lamp_acc > 44.0 and _under_cap("lamps", CAP_LAMPS):
			lamp_acc = 0.0
			var sgn := 1.0 if rng.randf() < 0.5 else -1.0
			var p := (a + b) * 0.5 + side_dir * sgn * (width * 0.5 + 1.1)
			var to_road := -side_dir * sgn
			var yaw := atan2(to_road.x, to_road.y)
			if not lamps_by_region.has(region):
				lamps_by_region[region] = []
			lamps_by_region[region].append(Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, 0, p.y)))
			stats["lamps"] += 1
			_bump("lamps")
		# Coches aparcados estáticos (fusionados, sin física ni colisión).
		if kind in ["residential", "tertiary", "secondary", "unclassified"] and length > 26.0:
			var d := 9.0
			while d < length - 9.0 and _under_cap("parked", CAP_PARKED):
				if rng.randf() < 0.40:
					var sgn := 1.0 if rng.randf() < 0.5 else -1.0
					var p := a + dir * d + side_dir * sgn * (width * 0.5 - 1.05)
					var face := dir if sgn > 0.0 else -dir
					_parked_car(p, atan2(face.x, face.y))
					stats["parked_cars"] += 1
					_bump("parked")
				d += rng.randf_range(13.0, 19.0)
		# Paso de cebra ocasional en tramos largos + señal.
		if kind in ["residential", "primary", "secondary", "tertiary"] and length > 36.0 \
				and _under_cap("crosswalks", CAP_CROSSWALKS) and rng.randf() < 0.30:
			var p := a.lerp(b, rng.randf_range(0.3, 0.7))
			_crosswalk(p, dir, width)
			stats["crosswalks"] += 1
			_bump("crosswalks")
			if _under_cap("props", CAP_PROPS):
				var sp := p + side_dir * (width * 0.5 + 1.0) - dir * 2.0
				_sign_post(sp, atan2(-dir.x, -dir.y), rng.randf() < 0.5)
				stats["props"] += 1
				_bump("props")
		# Mobiliario de acera.
		prop_acc += length
		if prop_acc > 35.0 and _under_cap("props", CAP_PROPS):
			prop_acc = 0.0
			var sgn := 1.0 if rng.randf() < 0.5 else -1.0
			var p := (a + b) * 0.5 + side_dir * sgn * (width * 0.5 + 1.25)
			var yaw := atan2(-side_dir.x * sgn, -side_dir.y * sgn)
			var roll := rng.randf()
			if roll < 0.30:
				_bench(p, yaw)
			elif roll < 0.52:
				_bin(p)
			elif roll < 0.72:
				_planter(p, rng.randf() * TAU)
			elif roll < 0.86 and kind == "residential":
				_container(p + side_dir * sgn * 0.45, yaw + PI * 0.5)
			elif kind in ["pedestrian", "living_street"] and _under_cap("terraces", CAP_TERRACES):
				_table_set(p, rng.randf() * TAU, true)
				stats["terraces"] += 1
				_bump("terraces")
			else:
				_sign_post(p, yaw, rng.randf() < 0.4)
			stats["props"] += 1
			_bump("props")
		# Arbolado de calle (plátanos de plaza/acera).
		tree_acc += length
		if kind in ["residential", "pedestrian", "living_street"] and tree_acc > 38.0 \
				and rng.randf() < 0.55:
			tree_acc = 0.0
			var sgn := 1.0 if rng.randf() < 0.5 else -1.0
			var p := (a + b) * 0.5 + side_dir * sgn * (width * 0.5 + 1.6)
			_add_tree("plaza", p, rng.randf_range(0.85, 1.15))

func _crosswalk(p: Vector2, dir: Vector2, width: float) -> void:
	var side := Vector2(-dir.y, dir.x)
	var stripes := maxi(3, int(width / 1.15))
	for i in range(stripes):
		var t := (float(i) + 0.5) / float(stripes) - 0.5
		var c := p + side * t * (width - 0.8)
		var a := c - dir * 1.35 - side * 0.30
		var b := c + dir * 1.35 - side * 0.30
		var cc := c + dir * 1.35 + side * 0.30
		var d := c - dir * 1.35 + side * 0.30
		_quad_lit("detail", [Vector3(a.x, 0.085, a.y), Vector3(b.x, 0.085, b.y),
			Vector3(cc.x, 0.085, cc.y), Vector3(d.x, 0.085, d.y)],
			[Vector2.ZERO, Vector2.ONE, Vector2.ONE, Vector2.ZERO],
			Color(0.90, 0.89, 0.84), Vector3.UP)

func _parked_car(p: Vector2, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var origin := Vector3(p.x, 0, p.y)
	var col: Color = MaterialsFactory.CAR_COLORS[rng.randi() % MaterialsFactory.CAR_COLORS.size()]
	var van := rng.randf() < 0.16
	var body_h := 0.95 if van else 0.62
	add_box_basis("detail", origin + basis * Vector3(0, 0.32 + body_h * 0.5, 0), basis,
		Vector3(1.78, body_h, 4.25), col)
	if van:
		add_box_basis("detail", origin + basis * Vector3(0, 1.52, -0.55), basis,
			Vector3(1.72, 0.55, 2.9), col.lightened(0.05))
		_quad_facing("window", origin + basis * Vector3(0, 1.45, 1.62),
			basis * Vector3.BACK, 1.45, 0.62, Color(0.75, 0.82, 0.88))
	else:
		add_box_basis("window", origin + basis * Vector3(0, 1.18, -0.18), basis,
			Vector3(1.58, 0.52, 2.05), Color(0.70, 0.78, 0.85))
		_quad_toward("detail",
			[origin + basis * Vector3(-0.81, 1.46, -1.16), origin + basis * Vector3(0.81, 1.46, -1.16),
				origin + basis * Vector3(0.81, 1.46, 0.80), origin + basis * Vector3(-0.81, 1.46, 0.80)],
			[Vector2.ZERO, Vector2.ONE, Vector2.ONE, Vector2.ZERO], col.darkened(0.06), Vector3.UP)
	for sx in [-0.92, 0.92]:
		for sz in [-1.42, 1.42]:
			_quad_facing("detail", origin + basis * Vector3(sx, 0.34, sz),
				basis * Vector3(signf(sx), 0, 0), 0.68, 0.68, Color(0.08, 0.08, 0.09))
	_quad_facing("detail", origin + basis * Vector3(0, 0.62, 2.14),
		basis * Vector3.BACK, 1.35, 0.20, Color(0.92, 0.88, 0.70))
	_quad_facing("detail", origin + basis * Vector3(0, 0.66, -2.14),
		basis * Vector3.FORWARD, 1.35, 0.18, Color(0.62, 0.16, 0.14))

func _bench(p: Vector2, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var o := Vector3(p.x, 0, p.y)
	var wood := Color(0.48, 0.34, 0.22)
	add_box_basis("detail", o + basis * Vector3(0, 0.46, 0), basis, Vector3(1.85, 0.08, 0.52), wood)
	var back_basis := basis * Basis(Vector3.RIGHT, -0.18)
	add_box_basis("detail", o + basis * Vector3(0, 0.82, -0.28), back_basis, Vector3(1.85, 0.5, 0.07), wood)
	add_box_basis("detail", o + basis * Vector3(0, 0.22, 0), basis,
		Vector3(1.55, 0.44, 0.09), Color(0.20, 0.21, 0.23))

func _bin(p: Vector2) -> void:
	_cylinder("detail", Vector3(p.x, 0.40, p.y), 0.30, 0.34, 0.80,
		Color(0.24, 0.38, 0.28), 6)
	_disc_h("detail", Vector3(p.x, 0.815, p.y), 0.30, Color(0.12, 0.13, 0.13), 6)

func _container(p: Vector2, yaw: float) -> void:
	var cols := [Color(0.25, 0.48, 0.30), Color(0.85, 0.68, 0.20),
		Color(0.25, 0.40, 0.65), Color(0.45, 0.47, 0.48)]
	var col: Color = cols[rng.randi() % cols.size()]
	var basis := Basis(Vector3.UP, yaw)
	var o := Vector3(p.x, 0, p.y)
	add_box_basis("detail", o + Vector3(0, 0.66, 0), basis, Vector3(2.25, 1.28, 1.12), col)
	add_box_basis("detail", o + basis * Vector3(0, 1.36, -0.06),
		basis * Basis(Vector3.RIGHT, 0.10), Vector3(2.3, 0.12, 1.16), col.darkened(0.18))
	_quad_facing("detail", o + basis * Vector3(0, 0.85, 0.57), basis * Vector3.BACK,
		1.7, 0.30, Color(0.92, 0.92, 0.90))

func _planter(p: Vector2, yaw: float) -> void:
	add_box("detail", Vector3(p.x, 0.26, p.y), Vector3(0.95, 0.52, 0.95), yaw,
		Color(0.62, 0.40, 0.30))
	_octa("detail", Vector3(p.x, 0.85, p.y), Vector3(0.52, 0.42, 0.52),
		Color(0.30, 0.48, 0.26).lerp(Color(0.45, 0.55, 0.28), rng.randf()))

func _sign_post(p: Vector2, yaw: float, stop: bool) -> void:
	var basis := Basis(Vector3.UP, yaw)
	_quad_facing("detail", Vector3(p.x, 1.25, p.y), basis * Vector3.BACK, 0.08, 2.5,
		Color(0.55, 0.57, 0.60))
	var o := Vector3(p.x, 0, p.y)
	if stop:
		_quad_facing("detail", o + basis * Vector3(0, 2.35, 0.05), basis * Vector3.BACK,
			0.72, 0.72, Color(0.72, 0.16, 0.13))
		_quad_facing("detail", o + basis * Vector3(0, 2.35, 0.07), basis * Vector3.BACK,
			0.50, 0.16, Color(0.95, 0.94, 0.92))
	else:
		_quad_facing("detail", o + basis * Vector3(0, 2.30, 0.05), basis * Vector3.BACK,
			0.66, 0.66, Color(0.16, 0.32, 0.62))
		_quad_facing("detail", o + basis * Vector3(0, 2.30, 0.07), basis * Vector3.BACK,
			0.34, 0.44, Color(0.94, 0.95, 0.96))

func _table_set(p: Vector2, yaw: float, umbrella: bool) -> void:
	var o := Vector3(p.x, 0, p.y)
	_cylinder("detail", o + Vector3(0, 0.74, 0), 0.58, 0.58, 0.06, Color(0.90, 0.88, 0.84), 10)
	add_box("detail", o + Vector3(0, 0.37, 0), Vector3(0.09, 0.74, 0.09), yaw,
		Color(0.35, 0.36, 0.38))
	for i in range(3):
		var a := yaw + TAU * float(i) / 3.0 + 0.4
		var cp := p + Vector2(cos(a), sin(a)) * 0.95
		add_box("detail", Vector3(cp.x, 0.24, cp.y), Vector3(0.44, 0.48, 0.42), -a,
			Color(0.48, 0.35, 0.25))
		_quad_facing("detail", Vector3(cp.x + cos(a) * 0.24, 0.72, cp.y + sin(a) * 0.24),
			Vector3(-cos(a), 0, -sin(a)), 0.44, 0.5, Color(0.55, 0.40, 0.28))
	if umbrella:
		add_box("detail", o + Vector3(0, 1.25, 0), Vector3(0.06, 2.5, 0.06), yaw,
			Color(0.60, 0.58, 0.55))
		var ucol: Color = MaterialsFactory.AWNING_COLORS[rng.randi() % MaterialsFactory.AWNING_COLORS.size()]
		_cone("awning", o + Vector3(0, 2.05, 0), 1.45, 0.55, ucol, 10)

func _fountain(p: Vector2, radius: float) -> void:
	var o := Vector3(p.x, 0, p.y)
	var stone := Color(0.78, 0.72, 0.62)
	_cylinder("stone", o + Vector3(0, 0.42, 0), radius, radius * 0.96, 0.84, stone, 14, false, true)
	_cylinder("stone", o + Vector3(0, 0.88, 0), radius * 1.02, radius * 1.02, 0.14, stone.lightened(0.08), 14, false)
	_disc_h("water", o + Vector3(0, 0.74, 0), radius * 0.92, Color.WHITE, 14)
	_cylinder("stone", o + Vector3(0, 1.15, 0), 0.34, 0.24, 1.5, stone, 10)
	_cylinder("stone", o + Vector3(0, 1.95, 0), 1.05, 0.85, 0.30, stone.lightened(0.05), 12, false)
	_disc_h("water", o + Vector3(0, 2.08, 0), 0.88, Color.WHITE, 12)
	_octa("stone", o + Vector3(0, 2.45, 0), Vector3(0.24, 0.34, 0.24), stone)
	for i in range(6):
		var a := TAU * float(i) / 6.0
		var top := o + Vector3(cos(a) * 0.85, 2.05, sin(a) * 0.85)
		var bot := o + Vector3(cos(a) * (radius * 0.72), 0.78, sin(a) * (radius * 0.72))
		var side := Vector3(-sin(a), 0, cos(a)) * 0.07
		add_quad("water", top - side, top + side, bot + side, bot - side, Color.WHITE, 0.3)
	stats["fountains"] += 1

func _plaza_furniture(center: Vector2, radius: float, seed_value: int) -> void:
	for i in range(6):
		var a := TAU * float(i) / 6.0 + _h01(seed_value, i) * 0.5
		var p := center + Vector2(cos(a), sin(a)) * radius * rng.randf_range(0.62, 0.92)
		if i % 2 == 0 and _under_cap("terraces", CAP_TERRACES):
			_table_set(p, rng.randf() * TAU, true)
			stats["terraces"] += 1
			_bump("terraces")
		else:
			_bench(p, atan2(center.x - p.x, center.y - p.y))
		if _under_cap("props", CAP_PROPS):
			_planter(center + Vector2(cos(a + 0.5), sin(a + 0.5)) * radius * 0.45, a)
			stats["props"] += 1
			_bump("props")
	for i in range(4):
		var a := TAU * float(i) / 4.0 + 0.7
		_add_tree("plaza", center + Vector2(cos(a), sin(a)) * radius * 0.85,
			rng.randf_range(0.95, 1.25))

# ------------------------------------------------------------- usos del suelo

func _landuse(tags: Dictionary, pts_in: Array, town: Dictionary) -> void:
	var pts := pts_in.duplicate()
	if pts.size() > 1 and (pts[0] as Vector2).distance_to(pts[pts.size() - 1]) < 0.2:
		pts.pop_back()
	if pts.size() < 3:
		return
	var poly := PackedVector2Array()
	for p in pts:
		poly.append(p)
	var bounds := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bounds = bounds.expand(p)
	if bounds.size.x > 2600.0 or bounds.size.y > 2600.0:
		if tags.has("name"):
			_add_poi(tags["name"], _centroid(pts), town["name"], true)
		return
	var landuse: String = tags.get("landuse", "")
	var natural: String = tags.get("natural", "")
	var leisure: String = tags.get("leisure", "")
	var amenity: String = tags.get("amenity", "")
	var col := Color(0.58, 0.60, 0.36)
	var key := "ground"
	var y := 0.015
	if natural == "water" or leisure == "swimming_pool":
		key = "water"; col = Color.WHITE; y = 0.04
	elif landuse == "orchard" or landuse == "vineyard" or landuse == "allotments":
		key = "field"; col = Color(0.42, 0.56, 0.30)
	elif landuse == "farmland":
		key = "field"; col = Color(0.76, 0.66, 0.42)
	elif landuse == "industrial" or amenity == "parking":
		key = "sidewalk"; col = Color(0.56, 0.54, 0.50)
	elif landuse == "residential" or landuse == "farmyard":
		col = Color(0.68, 0.62, 0.50)
	elif natural in ["wood", "forest"] or landuse == "forest":
		col = Color(0.32, 0.47, 0.26)
	elif natural == "scrub":
		col = Color(0.48, 0.52, 0.32)
	elif landuse == "grass" or natural == "grassland" or leisure in ["park", "garden", "village_green", "playground", "recreation_ground"]:
		col = Color(0.44, 0.62, 0.34)
	elif leisure == "pitch":
		col = Color(0.36, 0.60, 0.32)
	elif landuse == "cemetery":
		col = Color(0.55, 0.56, 0.46)
	elif amenity == "marketplace" or leisure == "square":
		key = "sidewalk"; col = Color(0.72, 0.66, 0.56); y = 0.03
	var winding := signf(_signed_area(pts))
	if winding == 0.0:
		winding = 1.0
	var tris := Geometry2D.triangulate_polygon(poly)
	for i in range(0, tris.size() - 2, 3):
		var a := poly[tris[i]]; var b := poly[tris[i + 1]]; var c := poly[tris[i + 2]]
		if winding > 0.0:
			add_tri(key, Vector3(a.x, y, a.y), Vector3(c.x, y, c.y), Vector3(b.x, y, b.y), col, 0.06)
		else:
			add_tri(key, Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(c.x, y, c.y), col, 0.06)
	var center := _centroid(pts)
	var area := absf(_signed_area(pts))
	# Vegetación según uso: olivos en huerta, pinos en monte, plátanos en parques.
	if landuse in ["orchard", "vineyard"]:
		_scatter_trees(poly, bounds, "olive", 300.0)
		_scatter_grass(poly, bounds, 900.0)
	elif landuse in ["farmland", "allotments"]:
		_scatter_grass(poly, bounds, 1400.0)
		if rng.randf() < 0.4:
			_scatter_trees(poly, bounds, "olive", 1600.0)
	elif natural in ["wood", "scrub"] or landuse == "forest":
		_scatter_trees(poly, bounds, "pine", 520.0)
	elif leisure in ["park", "garden", "village_green", "playground"] or landuse == "grass":
		_scatter_trees(poly, bounds, "plaza", 700.0)
		_scatter_grass(poly, bounds, 500.0)
	elif landuse == "cemetery":
		_scatter_trees(poly, bounds, "pine", 500.0)
	if leisure == "pitch" and area > 300.0:
		_pitch_lines(pts, area)
	if amenity == "fountain":
		_fountain(center, clampf(sqrt(area) * 0.4, 1.2, 3.0))
	var nm := String(tags.get("name", ""))
	if nm == "Plaza de España" and not _fountain_done.has(town["name"]):
		_fountain(center, 3.1)
		_fountain_done[town["name"]] = true
		_plaza_furniture(center, clampf(sqrt(area) * 0.42, 9.0, 20.0), int(center.x))
	elif nm.contains("Plaza") and area > 500.0:
		_plaza_furniture(center, clampf(sqrt(area) * 0.40, 8.0, 18.0), int(center.y))
	if tags.has("name"):
		_add_poi(tags["name"], center, town["name"], true)

func _pitch_lines(pts: Array, area: float) -> void:
	var obb := _obb(pts, area)
	var center: Vector2 = obb["center"]
	_building_obstacles.append(Vector3(center.x, center.y, maxf(float(obb["hu"]), float(obb["hv"]))))
	var u: Vector2 = obb["u"]
	var v: Vector2 = obb["v"]
	var hu: float = obb["hu"] * 0.94
	var hv: float = obb["hv"] * 0.94
	var corners := [center - u * hu - v * hv, center + u * hu - v * hv,
		center + u * hu + v * hv, center - u * hu + v * hv]
	for i in range(4):
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		_ribbon([a, b], 0.16, 0.045, "detail", Color(0.92, 0.92, 0.90), 0.5)
	_ribbon([center - v * hv, center + v * hv], 0.16, 0.045, "detail",
		Color(0.92, 0.92, 0.90), 0.5)

func _add_tree(kind: String, p: Vector2, s: float) -> void:
	if not trees_by_region.has(region):
		trees_by_region[region] = {"plaza": [], "olive": [], "pine": []}
	var arr: Array = trees_by_region[region][kind]
	if arr.size() >= int(TREE_CAPS[kind]):
		return
	var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
		Vector3(s, s * rng.randf_range(0.9, 1.25), s))
	arr.append(Transform3D(basis, Vector3(p.x, 0, p.y)))

func _scatter_trees(poly: PackedVector2Array, bounds: Rect2, kind: String, density: float) -> void:
	var count := clampi(int(bounds.size.x * bounds.size.y / density), 0, 70)
	for i in range(count):
		var p := Vector2(rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y))
		if Geometry2D.is_point_in_polygon(p, poly):
			_add_tree(kind, p, rng.randf_range(0.75, 1.25))

func _scatter_grass(poly: PackedVector2Array, bounds: Rect2, density: float) -> void:
	if not _under_cap("grass", CAP_GRASS):
		return
	if not grass_by_region.has(region):
		grass_by_region[region] = []
	var count := clampi(int(bounds.size.x * bounds.size.y / density), 0, 46)
	for i in range(count):
		if not _under_cap("grass", CAP_GRASS):
			return
		var p := Vector2(rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y))
		if Geometry2D.is_point_in_polygon(p, poly):
			var s := rng.randf_range(0.8, 1.5)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
			grass_by_region[region].append(Transform3D(basis, Vector3(p.x, 0, p.y)))
			stats["grass"] += 1
			_bump("grass")

# ---------------------------------------------------------------- edificios

func _building_height(tags: Dictionary, kind: String, id_value: int, area: float, singular: String) -> float:
	match singular:
		"esperanza": return 11.5
		"colegiata": return 13.0
		"pilar": return 8.5
		"ayuntamiento": return 10.0
		"centro": return 7.5
	var h01 := _h01(id_value, 31)
	if tags.has("height"):
		return clampf(float(tags["height"]), 2.8, 14.0)
	if tags.has("building:levels") and not (kind in ["church", "chapel", "monastery"]
			and float(tags["building:levels"]) <= 1.0):
		# Niveles OSM sí, pero con tope de pueblo: nada de bloques de 8 plantas.
		var levels := clampf(float(tags["building:levels"]), 1.0, 12.0)
		var cap := 11.6
		if kind in ["industrial", "warehouse", "barn", "farm_auxiliary"]:
			cap = 8.5
		elif kind in ["public", "office", "hotel", "apartments"]:
			cap = 12.4
		elif kind in ["church", "chapel", "monastery"]:
			cap = 13.0
		return clampf(levels * 2.95 + 0.4, 3.0, cap)
	match kind:
		"church": return lerpf(10.0, 12.5, h01)
		"chapel": return lerpf(7.0, 9.0, h01)
		"monastery": return lerpf(9.0, 11.0, h01)
		"townhall": return lerpf(9.0, 10.5, h01)
		"industrial", "warehouse": return lerpf(6.0, 8.2, h01)
		"barn", "farm_auxiliary": return lerpf(3.8, 5.4, h01)
		"garage", "garages": return lerpf(2.7, 3.4, h01)
		"greenhouse": return lerpf(3.2, 4.2, h01)
		"retail", "commercial": return lerpf(4.6, 6.8, h01)
		"public", "office", "school", "hospital", "university": return lerpf(7.0, 10.5, h01)
		"hotel": return lerpf(9.5, 11.5, h01)
		"apartments": return lerpf(8.5, 11.4, h01)
		"house", "residential", "terrace", "detached", "semidetached_house":
			return lerpf(6.2, 9.8, h01)  # 2-3 plantas de casco
		"ruins": return lerpf(2.4, 4.2, h01)
		_:
			if area < 70.0:
				return lerpf(5.6, 8.6, h01)
			if area < 220.0:
				return lerpf(6.4, 9.6, h01)
			if area < 600.0:
				return lerpf(7.2, 10.4, h01)
			return lerpf(8.0, 11.0, h01)

func _singular_kind(tags: Dictionary, kind: String) -> String:
	var nm := String(tags.get("name", ""))
	if nm.contains("Esperanza") and kind in ["church", "chapel"]:
		return "esperanza"
	if nm.contains("Santa María la Mayor"):
		return "colegiata"
	if nm.contains("Templo del Pilar") or nm.contains("Ermita de la Virgen del Pilar"):
		return "pilar"
	if nm.contains("Ayuntamiento") or nm.contains("Casa de la Villa"):
		return "ayuntamiento"
	if nm.contains("Centro Buñuel"):
		return "centro"
	if kind in ["church", "chapel", "monastery"]:
		return "iglesia"
	return ""

func _disc_facing(key: String, center: Vector3, outward: Vector3, radius: float, col: Color, seg: int = 12) -> void:
	var right := Vector3.UP.cross(outward).normalized()
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := center + right * cos(a0) * radius + Vector3.UP * sin(a0) * radius
		var p1 := center + right * cos(a1) * radius + Vector3.UP * sin(a1) * radius
		var n := (p0 - center).cross(p1 - center)
		if n.dot(outward) < 0.0:
			add_tri(key, center, p0, p1, col, 0.4)
		else:
			add_tri(key, center, p1, p0, col, 0.4)

## Fachada principal: ventanas, persianas, balcones, ropa, puerta, comercio.
## origin = centro de la fachada a ras de suelo; outward = normal exterior.
func _facade(origin: Vector3, outward: Vector3, width: float, height: float,
		id_value: int, opts: Dictionary) -> void:
	var right := Vector3.UP.cross(outward).normalized()
	var floors := clampi(int(round(height / 3.0)), 1, 4)
	var cols := clampi(int(width / 4.05), 1, 6)
	var shop: bool = opts.get("shop", false)
	var door: bool = opts.get("door", true)
	var door_x := -width * 0.27 if shop else width * (_h01(id_value, 41) - 0.5) * 0.4
	var wall_col: Color = opts.get("wall_col", Color(0.9, 0.85, 0.75))
	for f in range(floors):
		var wy := 1.85 + float(f) * 2.95
		if wy > height - 0.75:
			break
		for cidx in range(cols):
			var x := (float(cidx) + 0.5) / float(cols) * width - width * 0.5
			if f == 0 and shop and absf(x) < width * 0.34:
				continue
			if f == 0 and door and absf(x - door_x) < 1.15:
				continue
			if _h01(id_value, 100 + f * 17 + cidx * 7) < 0.10:
				continue
			var center := origin + right * x + outward * 0.07 + Vector3(0, wy, 0)
			var tint := Color(0.85, 0.88, 0.92).lerp(Color(1.05, 0.98, 0.88),
				_h01(id_value, 200 + f * 13 + cidx))
			_quad_facing("window", center, outward, 1.05, 1.5, tint)
			stats["windows"] += 1
			# Persiana: paneles laterales o medio bajada.
			if _under_cap("shutters", CAP_SHUTTERS) and _h01(id_value, 300 + f * 19 + cidx * 11) < 0.38:
				var scol := _pick(id_value, 310 + cidx + f, MaterialsFactory.SHUTTER_COLORS)
				if _h01(id_value, 320 + cidx) < 0.5:
					for sx in [-0.80, 0.80]:
						_quad_facing("shutter", center + right * sx + outward * 0.02,
							outward, 0.44, 1.5, scol)
				else:
					_quad_facing("shutter", center + Vector3(0, 0.38, 0) + outward * 0.03,
						outward, 1.12, 0.78, scol)
				stats["shutters"] += 1
				_bump("shutters")
			# Balcón con barandilla (y ropa tendida a veces).
			if f >= 1 and opts.get("balcony", true) and _under_cap("balconies", CAP_BALCONIES) \
					and _h01(id_value, 400 + f * 23 + cidx * 5) < 0.46:
				var slab_y := wy - 0.88
				var basis := Basis(right, Vector3.UP, outward)
				add_box_basis("detail", origin + right * x + outward * 0.58 + Vector3(0, slab_y, 0),
					basis, Vector3(1.75, 0.13, 1.16), wall_col.darkened(0.12))
				var rail_col := Color(0.16, 0.22, 0.19)
				_quad_facing("railing", origin + right * x + outward * 1.14 + Vector3(0, slab_y + 0.50, 0),
					outward, 1.75, 0.88, rail_col, Rect2(0, 0, 2.2, 1))
				for sx in [-0.86, 0.86]:
					_quad_facing("railing", origin + right * (x + sx) + outward * 0.58 + Vector3(0, slab_y + 0.50, 0),
						right * signf(sx), 1.12, 0.88, rail_col, Rect2(0, 0, 1.4, 1))
				stats["balconies"] += 1
				_bump("balconies")
				if _under_cap("clothes", CAP_CLOTHES) and _h01(id_value, 500 + cidx * 3 + f) < 0.24:
					var cloth_cols := [Color(0.92, 0.92, 0.90), Color(0.75, 0.30, 0.28),
						Color(0.35, 0.50, 0.72), Color(0.90, 0.75, 0.40)]
					for k in range(3):
						_quad_facing("detail",
							origin + right * (x - 0.5 + float(k) * 0.5) + outward * 1.18
								+ Vector3(0, slab_y + 0.62, 0),
							outward, 0.42, 0.62, cloth_cols[(id_value + k) % cloth_cols.size()])
					stats["clothes"] += 1
					_bump("clothes")
	if shop:
		var shop_w := minf(width * 0.64, 7.5)
		var glass_c := origin + outward * 0.08 + Vector3(0, 1.38, 0)
		_quad_facing("window", glass_c, outward, shop_w, 2.55, Color(0.92, 0.97, 1.0),
			Rect2(0, 0, shop_w / 1.4, 1))
		for k in range(-1, 2):
			_quad_facing("detail", origin + right * float(k) * shop_w * 0.25 + outward * 0.11
				+ Vector3(0, 1.38, 0), outward, 0.09, 2.55, Color(0.22, 0.20, 0.18))
		var sign_col := _pick(id_value, 610, MaterialsFactory.AWNING_COLORS)
		_quad_facing("detail", origin + outward * 0.10 + Vector3(0, 3.02, 0),
			outward, shop_w + 0.5, 0.62, sign_col)
		stats["shops"] += 1
		if opts.get("label", true) and _under_cap("sign_labels", CAP_SHOP_LABELS) \
				and _h01(id_value, 620) < 0.62:
			var text: String = SHOP_NAMES[int(_h01(id_value, 630) * SHOP_NAMES.size()) % SHOP_NAMES.size()]
			_sign_label(text, origin + outward * 0.22 + Vector3(0, 3.02, 0), outward,
				0.0036, Color(1, 0.98, 0.92))
		if opts.get("awning", true):
			_awning(origin, outward, right, shop_w, 3.38, id_value)
	if door:
		var door_col := _pick(id_value, 640, [Color(0.48, 0.33, 0.22), Color(0.30, 0.42, 0.34),
			Color(0.42, 0.28, 0.20), Color(0.35, 0.38, 0.45)])
		_quad_facing("door", origin + right * door_x + outward * 0.07 + Vector3(0, 1.14, 0),
			outward, 1.18, 2.28, door_col)
		var basis := Basis(right, Vector3.UP, outward)
		add_box_basis("stone", origin + right * door_x + outward * 0.34 + Vector3(0, 0.09, 0),
			basis, Vector3(1.5, 0.18, 0.68), Color(0.72, 0.68, 0.60))
		if not shop and _under_cap("awnings", CAP_AWNINGS) and _h01(id_value, 650) < 0.16:
			_awning(origin + right * door_x, outward, right, 1.9, 2.62, id_value + 7)
		if _under_cap("props", CAP_PROPS) and _h01(id_value, 660) < 0.30:
			var pp := origin + right * (door_x + 1.05) + outward * 0.55
			_planter(Vector2(pp.x, pp.z), _h01(id_value, 670) * TAU)
			stats["props"] += 1
			_bump("props")

func _awning(origin: Vector3, outward: Vector3, right: Vector3, w: float, top_y: float, id_value: int) -> void:
	if not _under_cap("awnings", CAP_AWNINGS):
		return
	stats["awnings"] += 1
	_bump("awnings")
	var col := _pick(id_value, 680, MaterialsFactory.AWNING_COLORS)
	var hw := right * w * 0.5
	var tl := origin - hw + outward * 0.10 + Vector3(0, top_y, 0)
	var tr := origin + hw + outward * 0.10 + Vector3(0, top_y, 0)
	var br := origin + hw + outward * 1.12 + Vector3(0, top_y - 0.48, 0)
	var bl := origin - hw + outward * 1.12 + Vector3(0, top_y - 0.48, 0)
	_quad_toward("awning", [bl, br, tr, tl],
		[Vector2(0, 1), Vector2(w / 1.3, 1), Vector2(w / 1.3, 0), Vector2(0, 0)],
		col, outward + Vector3.UP)
	_quad_facing("awning", origin + outward * 1.12 + Vector3(0, top_y - 0.62, 0),
		outward, w, 0.28, col.darkened(0.08), Rect2(0, 0, w / 1.3, 0.4))

func _edge_windows(a: Vector2, b: Vector2, outward2: Vector2, height: float,
		id_value: int, kind: String) -> void:
	var length := a.distance_to(b)
	if length < 5.5:
		return
	var outward := Vector3(outward2.x, 0, outward2.y)
	if kind in ["industrial", "warehouse"]:
		# Ventanal corrido alto de nave.
		var mid := (a + b) * 0.5
		_quad_facing("detail", Vector3(mid.x, height - 1.55, mid.y) + outward * 0.07,
			outward, length - 2.0, 1.05, Color(0.28, 0.38, 0.46))
		stats["windows"] += 1
		return
	if kind in ["church", "chapel", "monastery"]:
		var ccols := clampi(int(length / 5.4), 1, 7)
		for cidx in range(ccols):
			var t := (float(cidx) + 0.5) / float(ccols)
			var p := a.lerp(b, t)
			_quad_facing("window", Vector3(p.x, height * 0.54, p.y) + outward * 0.07,
				outward, 0.95, 2.9, Color(0.72, 0.80, 0.88))
			stats["windows"] += 1
		return
	var cols := clampi(int(length / 5.7), 1, 5)
	var floors := clampi(int(round(height / 3.0)), 1, 4)
	for f in range(floors):
		var wy := 1.85 + float(f) * 2.95
		if wy > height - 0.75:
			break
		for cidx in range(cols):
			if _h01(id_value, 700 + f * 29 + cidx * 13 + int(length)) < 0.22:
				continue
			var t := (float(cidx) + 0.5) / float(cols)
			var p := a.lerp(b, t)
			var center := Vector3(p.x, wy, p.y) + outward * 0.07
			_quad_facing("window", center, outward, 1.0, 1.45, Color(0.88, 0.90, 0.94))
			stats["windows"] += 1
			if _under_cap("shutters", CAP_SHUTTERS) and _h01(id_value, 760 + f * 7 + cidx) < 0.22:
				_quad_facing("shutter", center + Vector3(0, 0.36, 0) + outward * 0.03,
					outward, 1.08, 0.74,
					_pick(id_value, 770 + cidx, MaterialsFactory.SHUTTER_COLORS))
				stats["shutters"] += 1
				_bump("shutters")

func _building(el: Dictionary, tags: Dictionary, pts_in: Array, town: Dictionary) -> void:
	var pts := pts_in.duplicate()
	if pts.size() > 1 and (pts[0] as Vector2).distance_to(pts[pts.size() - 1]) < 0.2:
		pts.pop_back()
	if pts.size() < 3:
		return
	var area := absf(_signed_area(pts))
	if area < 6.0 or area > 60000.0:
		return
	var id_value := int(el.get("id", 0))
	var kind: String = tags.get("building", "yes")
	var singular := _singular_kind(tags, kind)
	var obb := _obb(pts, area)
	var center: Vector2 = obb["center"]
	if kind == "roof":
		# Marquesina de gasolinera: losa sobre pilares, sin bloque macizo.
		var hu: float = obb["hu"]; var hv: float = obb["hv"]
		var u: Vector2 = obb["u"]; var v: Vector2 = obb["v"]
		var yaw := atan2(u.x, u.y) - PI * 0.5
		add_box("industrial", Vector3(center.x, 4.7, center.y),
			Vector3(hu * 2.0, 0.35, hv * 2.0), yaw, Color(0.88, 0.89, 0.90))
		for su in [-0.8, 0.8]:
			for sv in [-0.8, 0.8]:
				var p: Vector2 = center + u * hu * su + v * hv * sv
				add_box("detail", Vector3(p.x, 2.3, p.y), Vector3(0.32, 4.6, 0.32), yaw,
					Color(0.55, 0.57, 0.60), true)
		stats["buildings"] += 1
		if tags.has("name"):
			_add_poi(tags["name"], _centroid(pts), town["name"], true)
		return
	var height := _building_height(tags, kind, id_value, area, singular)
	var wall_key := "wall"
	var wall_col := _pick(id_value, 11, MaterialsFactory.WALL_COLORS)
	wall_col = wall_col.lerp(Color(1, 1, 1), _h01(id_value, 12) * 0.10) \
		.darkened(_h01(id_value, 13) * 0.08)
	if kind in ["industrial", "warehouse"]:
		wall_key = "industrial"
		wall_col = _pick(id_value, 14, [Color(0.80, 0.82, 0.84), Color(0.76, 0.78, 0.80),
			Color(0.82, 0.80, 0.76), Color(0.72, 0.76, 0.80)])
	elif singular != "" or kind in ["church", "chapel", "monastery"] or tags.has("historic"):
		wall_key = "stone"
		wall_col = Color(0.82, 0.74, 0.62).darkened(_h01(id_value, 15) * 0.07)
		if singular == "centro":
			wall_key = "wall"; wall_col = Color(0.93, 0.90, 0.84)
		if singular == "ayuntamiento":
			wall_key = "wall"; wall_col = Color(0.90, 0.82, 0.68)
	elif kind == "greenhouse":
		wall_key = "window"; wall_col = Color(0.75, 0.85, 0.82)
	elif _h01(id_value, 16) < (0.22 if kind in ["residential", "house", "apartments"] else 0.15):
		wall_key = "brick"
		wall_col = _pick(id_value, 17, MaterialsFactory.BRICK_COLORS)
	var winding := signf(_signed_area(pts))
	if winding == 0.0:
		winding = 1.0
	# Fachada principal = arista más larga.
	var front_idx := 0
	var front_len := 0.0
	for i in range(pts.size()):
		var l: float = (pts[i] as Vector2).distance_to(pts[(i + 1) % pts.size()])
		if l > front_len:
			front_len = l
			front_idx = i
	var flat_kinds := ["industrial", "warehouse", "retail", "commercial", "public",
		"office", "school", "hospital", "greenhouse", "garage", "garages"]
	var want_gable := kind not in flat_kinds and singular != "centro" and kind != "ruins" \
		and float(obb["coverage"]) > 0.70 and float(obb["hv"]) * 2.0 >= 4.2 \
		and float(obb["hv"]) * 2.0 <= 23.0 and float(obb["hu"]) * 2.0 <= 44.0
	if singular in ["esperanza", "colegiata", "pilar", "iglesia"]:
		want_gable = float(obb["coverage"]) > 0.60
	if singular == "ayuntamiento":
		want_gable = float(obb["coverage"]) > 0.60
	var shop := (kind in ["retail", "commercial"] or (singular == "" and kind in ["yes", "residential"]
		and front_len > 8.0 and area > 70.0 and _h01(id_value, 21) < 0.10))
	var front_a: Vector2 = pts[front_idx]
	var front_b: Vector2 = pts[(front_idx + 1) % pts.size()]
	var front_dir := (front_b - front_a).normalized()
	var front_out2 := Vector2(front_dir.y, -front_dir.x) * winding
	var front_out := Vector3(front_out2.x, 0, front_out2.y)
	var front_mid := (front_a + front_b) * 0.5
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		var edge := b - a
		var length := edge.length()
		if length < 0.4:
			continue
		var dir := edge / length
		var outward2 := Vector2(dir.y, -dir.x) * winding
		var a3 := Vector3(a.x, 0, a.y)
		var b3 := Vector3(b.x, 0, b.y)
		var a_top := Vector3(a.x, height, a.y)
		var b_top := Vector3(b.x, height, b.y)
		var uv_s := 0.16
		match wall_key:
			"brick": uv_s = 0.30
			"stone": uv_s = 0.24
			"industrial": uv_s = 0.18
		var uvs := [Vector2(0, height * uv_s), Vector2(length * uv_s, height * uv_s),
			Vector2(length * uv_s, 0), Vector2(0, 0)]
		# AO/grime de zócalo por color de vértice: oscuro y cálido abajo,
		# leve luz arriba. Mismo quad, cero vértices extra.
		var base_col := wall_col.darkened(0.11).lerp(Color(0.42, 0.34, 0.26), 0.07)
		var top_col := wall_col.lightened(0.03)
		if winding > 0.0:
			_quad_toward_cols(wall_key, [a3, b3, b_top, a_top], uvs,
				[base_col, base_col, top_col, top_col],
				Vector3(outward2.x, 0, outward2.y))
			_collide_quad(a3, b3, b_top, a_top)
		else:
			_quad_toward_cols(wall_key, [b3, a3, a_top, b_top],
				[uvs[1], uvs[0], uvs[3], uvs[2]],
				[base_col, base_col, top_col, top_col],
				Vector3(outward2.x, 0, outward2.y))
			_collide_quad(b3, a3, a_top, b_top)
		# Zócalo de piedra y cornisa (plana: todas; a dos aguas: fachada).
		if kind not in ["industrial", "warehouse", "greenhouse", "ruins"] \
				and (i == front_idx or length > 8.0):
			var off := outward2 * 0.04
			_quad_toward("stone",
				[Vector3(a.x + off.x, 0, a.y + off.y), Vector3(b.x + off.x, 0, b.y + off.y),
					Vector3(b.x + off.x, 0.85, b.y + off.y), Vector3(a.x + off.x, 0.85, a.y + off.y)],
				[Vector2(0, 0.3), Vector2(length * 0.2, 0.3), Vector2(length * 0.2, 0), Vector2(0, 0)],
				wall_col.darkened(0.30), Vector3(outward2.x, 0, outward2.y))
		if want_gable and i == front_idx and kind != "ruins" and length > 2.5:
			var off1 := outward2 * 0.03
			var off2 := outward2 * 0.24
			_quad_toward("detail",
				[Vector3(a.x + off1.x, height - 0.30, a.y + off1.y),
					Vector3(b.x + off1.x, height - 0.30, b.y + off1.y),
					Vector3(b.x + off2.x, height + 0.02, b.y + off2.y),
					Vector3(a.x + off2.x, height + 0.02, a.y + off2.y)],
				[Vector2.ZERO, Vector2.ONE, Vector2.ONE, Vector2.ZERO],
				wall_col.lightened(0.10), Vector3(outward2.x, 0.4, outward2.y))
		if i != front_idx and kind not in ["garage", "garages", "ruins", "greenhouse"] \
				and singular in ["", "centro", "ayuntamiento", "iglesia", "esperanza", "pilar", "colegiata"]:
			_edge_windows(a, b, outward2, height, id_value + i * 101, kind)
	# Fachada principal con todo el detalle.
	if singular == "":
		if kind in ["industrial", "warehouse"]:
			_quad_facing("shutter", Vector3(front_mid.x, 1.9, front_mid.y) + front_out * 0.08,
				front_out, minf(4.6, front_len * 0.5), 3.8, Color(0.62, 0.65, 0.68))
			_edge_windows(front_a, front_b, front_out2, height, id_value, kind)
		elif kind in ["garage", "garages"]:
			_quad_facing("shutter", Vector3(front_mid.x, 1.25, front_mid.y) + front_out * 0.08,
				front_out, minf(3.2, front_len * 0.7), 2.5,
				_pick(id_value, 22, MaterialsFactory.SHUTTER_COLORS))
		elif kind in ["barn", "farm_auxiliary"]:
			_quad_facing("door", Vector3(front_mid.x, 1.5, front_mid.y) + front_out * 0.08,
				front_out, 2.2, 3.0, Color(0.45, 0.34, 0.24))
			_edge_windows(front_a, front_b, front_out2, height, id_value, kind)
		elif kind not in ["ruins", "greenhouse"]:
			_facade(Vector3(front_mid.x, 0, front_mid.y), front_out, front_len, height,
				id_value, {"shop": shop, "wall_col": wall_col,
					"balcony": kind not in ["public", "office", "school", "hotel"] or _h01(id_value, 23) < 0.4})
			# Rótulo con el nombre OSM en edificios públicos/comerciales con nombre.
			var nm := String(tags.get("name", ""))
			if nm != "" and nm.length() <= 34 and front_len > 7.0 \
					and _under_cap("sign_labels", CAP_SHOP_LABELS + 6) and not shop:
				_quad_facing("detail", Vector3(front_mid.x, 3.15, front_mid.y) + front_out * 0.10,
					front_out, minf(front_len * 0.7, 9.0), 0.66, Color(0.30, 0.34, 0.38))
				_sign_label(nm.to_upper(), Vector3(front_mid.x, 3.15, front_mid.y) + front_out * 0.22,
					front_out, 0.0038, Color(1, 0.98, 0.92))
	# Tejado.
	var roof_col := _pick(id_value, 24, MaterialsFactory.ROOF_COLORS)
	if singular == "centro":
		roof_col = Color(0.60, 0.55, 0.48)
	if kind in ["industrial", "warehouse"]:
		roof_col = Color(0.50, 0.54, 0.58)
	elif kind in ["retail", "commercial", "public", "office"]:
		roof_col = Color(0.46, 0.42, 0.40)
	var ridge_y := height
	if kind == "ruins":
		for k in range(3):
			var p := center + Vector2(_h01(id_value, 30 + k) - 0.5, _h01(id_value, 40 + k) - 0.5) * 4.0
			add_box("stone", Vector3(p.x, 0.45, p.y), Vector3(1.6, 0.9, 1.2),
				_h01(id_value, 50 + k) * TAU, wall_col.darkened(0.15))
	elif want_gable:
		var hv: float = obb["hv"]
		var ridge_h := clampf(hv * (0.52 if singular != "" else 0.42), 1.3, 3.4)
		ridge_y = height + ridge_h
		if hv > 10.0:
			# Iglesia grande: cubierta plana de naves laterales + nave central
			# a dos aguas elevada (la huella OSM incluye todo el conjunto).
			_flat_roof(pts, winding, height, roof_col, kind, wall_col)
			_gable(center, obb["u"], obb["v"], float(obb["hu"]) * 0.84,
				minf(hv * 0.55, 8.5), height + 0.05, ridge_h, roof_col, wall_col)
		else:
			_gable(center, obb["u"], obb["v"], obb["hu"], hv, height, ridge_h, roof_col, wall_col)
		stats["roofs_gable"] += 1
		_roof_extras(center, obb, height, ridge_y, id_value, true)
	else:
		_flat_roof(pts, winding, height, roof_col, kind, wall_col)
		stats["roofs_flat"] += 1
		_roof_extras(center, obb, height, height, id_value, false)
	stats["buildings"] += 1
	if singular != "":
		_singular(singular, tags, obb, height, ridge_y, front_mid, front_out, front_len, town, id_value)
	# Grafiti del ojo: un muro largo por pueblo (Calanda/Alcañiz), no en singulares.
	if singular == "" and not _graffiti_done.has(region) and front_len > 13.0 \
			and kind in ["yes", "residential", "industrial", "warehouse"] and not shop:
		_graffiti_done[region] = true
		_quad_facing("graffiti", Vector3(front_mid.x, 1.75, front_mid.y) + front_out * 0.09,
			front_out, 6.4, 3.2, Color.WHITE)
	if tags.has("name"):
		_add_poi(tags["name"], _centroid(pts), town["name"], true)

func _flat_roof(pts: Array, winding: float, height: float, roof_col: Color, kind: String, wall_col: Color) -> void:
	var poly := PackedVector2Array()
	for p in pts:
		poly.append(p)
	var tris := Geometry2D.triangulate_polygon(poly)
	var rkey := "window" if kind == "greenhouse" else "roof"
	for i in range(0, tris.size() - 2, 3):
		var a := poly[tris[i]]; var b := poly[tris[i + 1]]; var c := poly[tris[i + 2]]
		if winding > 0.0:
			add_tri(rkey, Vector3(a.x, height, a.y), Vector3(c.x, height, c.y), Vector3(b.x, height, b.y), roof_col, 0.34)
		else:
			add_tri(rkey, Vector3(a.x, height, a.y), Vector3(b.x, height, b.y), Vector3(c.x, height, c.y), roof_col, 0.34)
	if kind == "greenhouse":
		return
	# Peto: cara exterior + coronación hacia dentro.
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		if a.distance_to(b) < 0.4:
			continue
		var dir := (b - a).normalized()
		var outward2 := Vector2(dir.y, -dir.x) * winding
		var off := outward2 * 0.03
		_quad_toward("detail",
			[Vector3(a.x + off.x, height, a.y + off.y), Vector3(b.x + off.x, height, b.y + off.y),
				Vector3(b.x + off.x, height + 0.42, b.y + off.y), Vector3(a.x + off.x, height + 0.42, a.y + off.y)],
			[Vector2.ZERO, Vector2.ONE, Vector2.ONE, Vector2.ZERO],
			wall_col.darkened(0.06), Vector3(outward2.x, 0, outward2.y))
		var inn := -outward2 * 0.26
		_quad_toward("detail",
			[Vector3(a.x + off.x, height + 0.42, a.y + off.y), Vector3(b.x + off.x, height + 0.42, b.y + off.y),
				Vector3(b.x + inn.x, height + 0.42, b.y + inn.y), Vector3(a.x + inn.x, height + 0.42, a.y + inn.y)],
			[Vector2.ZERO, Vector2.ONE, Vector2.ONE, Vector2.ZERO],
			wall_col.lightened(0.06), Vector3.UP)

func _roof_extras(center: Vector2, obb: Dictionary, base_y: float, ridge_y: float,
		id_value: int, gable: bool) -> void:
	var u: Vector2 = obb["u"]
	var v: Vector2 = obb["v"]
	var hu: float = obb["hu"]
	if gable:
		if _under_cap("chimneys", CAP_CHIMNEYS) and _h01(id_value, 801) < 0.42:
			var p := center + u * hu * (_h01(id_value, 802) * 1.2 - 0.6)
			add_box("brick", Vector3(p.x, ridge_y + 0.35, p.y), Vector3(0.58, 1.25, 0.58),
				atan2(u.x, u.y), Color(0.72, 0.50, 0.40))
			_disc_h("detail", Vector3(p.x, ridge_y + 1.0, p.y), 0.52, Color(0.45, 0.40, 0.36), 4)
			stats["chimneys"] += 1
			_bump("chimneys")
		if _under_cap("antennas", CAP_ANTENNAS) and _h01(id_value, 803) < 0.30:
			var p := center + u * hu * (_h01(id_value, 804) * 1.4 - 0.7)
			var out3 := Vector3(v.x, 0, v.y)
			_quad_facing("detail", Vector3(p.x, ridge_y + 0.95, p.y), out3, 0.07, 1.9,
				Color(0.35, 0.36, 0.38))
			for k in range(2):
				_quad_facing("detail", Vector3(p.x, ridge_y + 1.45 + float(k) * 0.42, p.y)
					+ out3 * 0.03, out3, 1.15 - float(k) * 0.3, 0.06, Color(0.35, 0.36, 0.38))
			stats["antennas"] += 1
			_bump("antennas")
	else:
		if _under_cap("solar", CAP_SOLAR) and _h01(id_value, 806) < 0.20 and hu > 3.0:
			var p := center + u * hu * 0.25
			var right := Vector3(u.x, 0, u.y)
			var slope := Vector3(v.x, 0, v.y) * 0.82 + Vector3.UP * 0.57
			var c3 := Vector3(p.x, base_y + 0.75, p.y)
			_quad_toward("solar",
				[c3 - right * 1.7 - slope * 1.05, c3 + right * 1.7 - slope * 1.05,
					c3 + right * 1.7 + slope * 1.05, c3 - right * 1.7 + slope * 1.05],
				[Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)],
				Color.WHITE, Vector3.UP - Vector3(v.x, 0, v.y) * 0.5)
			stats["solar"] += 1
			_bump("solar")
		if _h01(id_value, 807) < 0.30 and hu > 4.0:
			var p := center - u * hu * 0.3 + v * float(obb["hv"]) * 0.25
			add_box("detail", Vector3(p.x, base_y + 0.45, p.y), Vector3(1.5, 0.9, 1.1),
				atan2(u.x, u.y), Color(0.72, 0.74, 0.76))
			_disc_h("detail", Vector3(p.x, base_y + 0.92, p.y), 0.42, Color(0.30, 0.31, 0.33), 10)

# ------------------------------------------------------------- emblemáticos

func _espadana(end_center: Vector2, outward2: Vector2, base_y: float, openings: int, scale_s: float) -> void:
	# Espadaña (sin torre alta): muro-campanario sobre el hastial, con huecos
	# de arco, campana y cruz. Es la silueta de la Esperanza / el Pilar.
	var outward := Vector3(outward2.x, 0, outward2.y)
	var right := Vector3.UP.cross(outward).normalized()
	var basis := Basis(right, Vector3.UP, outward)
	var w := 3.4 * scale_s
	var top_y := base_y + 4.6 * scale_s
	var o := Vector3(end_center.x, 0, end_center.y)
	add_box_basis("stone", o + Vector3(0, (base_y + top_y) * 0.5 - 0.8, 0), basis,
		Vector3(w, top_y - base_y + 1.6, 0.75), Color(0.82, 0.74, 0.62), true)
	# Remate a dos aguas pequeño + cruz.
	var yaw := atan2(right.x, right.z) - PI * 0.5
	add_box("roof", o + Vector3(0, top_y + 0.28 * scale_s, 0),
		Vector3(w + 0.5, 0.55 * scale_s, 1.15), yaw, Color(0.58, 0.34, 0.25))
	add_box("detail", o + Vector3(0, top_y + 1.05 * scale_s, 0), Vector3(0.09, 1.15 * scale_s, 0.09),
		yaw, Color(0.25, 0.22, 0.20))
	add_box_basis("detail", o + Vector3(0, top_y + 1.18 * scale_s, 0), basis,
		Vector3(0.62 * scale_s, 0.09, 0.09), Color(0.25, 0.22, 0.20))
	for i in range(openings):
		var x := (float(i) - float(openings - 1) * 0.5) * 1.45 * scale_s
		var c := o + right * x + outward * 0.42 + Vector3(0, base_y + 2.45 * scale_s, 0)
		_quad_facing("detail", c, outward, 0.92 * scale_s, 1.85 * scale_s, Color(0.14, 0.12, 0.11))
		_disc_facing("detail", c + Vector3(0, 0.92 * scale_s, 0), outward, 0.46 * scale_s,
			Color(0.14, 0.12, 0.11), 10)
		_cone("detail", c + Vector3(0, -0.55 * scale_s, 0) + outward * 0.06,
			0.34 * scale_s, 0.72 * scale_s, Color(0.55, 0.42, 0.25), 8)

func _singular(singular: String, tags: Dictionary, obb: Dictionary, height: float,
		ridge_y: float, front_mid: Vector2, front_out: Vector3, front_len: float,
		town: Dictionary, id_value: int) -> void:
	var center: Vector2 = obb["center"]
	var u: Vector2 = obb["u"]
	var hu: float = obb["hu"]
	var offset: Vector2 = town["offset"]
	# Hastial más cercano al centro del pueblo = pies de la iglesia.
	var end_a := center + u * hu
	var end_b := center - u * hu
	var end_center := end_a if end_a.distance_to(offset) < end_b.distance_to(offset) else end_b
	var end_out := (end_center - center).normalized()
	var front_origin := Vector3(front_mid.x, 0, front_mid.y)
	match singular:
		"esperanza", "pilar", "iglesia":
			var big := singular == "esperanza"
			_espadana(end_center, end_out, height - 0.4, 2 if big else 1, 1.15 if big else 0.85)
			# Puerta de arco + óculo + ventanales altos en la fachada larga.
			_quad_facing("door", front_origin + front_out * 0.09 + Vector3(0, 1.7, 0),
				front_out, 1.9, 3.4, Color(0.40, 0.29, 0.20))
			_disc_facing("window", front_origin + front_out * 0.09 + Vector3(0, height - 2.0, 0),
				front_out, 0.85, Color(0.55, 0.65, 0.75), 14)
			var cols := clampi(int(front_len / 5.2), 1, 6)
			var right := Vector3.UP.cross(front_out).normalized()
			for cidx in range(cols):
				var x := (float(cidx) + 0.5) / float(cols) * front_len - front_len * 0.5
				if absf(x) < 2.2:
					continue
				_quad_facing("window", front_origin + right * x + front_out * 0.08
					+ Vector3(0, height * 0.52, 0), front_out, 0.95, 2.9, Color(0.72, 0.80, 0.88))
				stats["windows"] += 1
		"colegiata":
			# Colegiata de Alcañiz: nave alta + torre cuadrada con chapitel.
			var tower_pos := end_center - end_out * 2.6
			var tower_h := height + 12.0
			add_box("stone", Vector3(tower_pos.x, tower_h * 0.5, tower_pos.y),
				Vector3(6.4, tower_h, 6.4), atan2(u.x, u.y), Color(0.80, 0.72, 0.60), true)
			add_box("stone", Vector3(tower_pos.x, tower_h + 0.3, tower_pos.y),
				Vector3(7.2, 0.6, 7.2), atan2(u.x, u.y), Color(0.74, 0.66, 0.54))
			_cone("roof", Vector3(tower_pos.x, tower_h + 0.6, tower_pos.y), 4.7, 4.6,
				Color(0.52, 0.34, 0.27), 4)
			add_box("detail", Vector3(tower_pos.x, tower_h + 5.7, tower_pos.y),
				Vector3(0.1, 1.3, 0.1), 0.0, Color(0.25, 0.22, 0.20))
			for k in range(4):
				var a := atan2(u.x, u.y) + TAU * float(k) / 4.0
				var out := Vector3(sin(a), 0, cos(a))
				_quad_facing("detail", Vector3(tower_pos.x, tower_h - 2.4, tower_pos.y) + out * 3.24,
					out, 1.5, 2.7, Color(0.15, 0.13, 0.12))
			_disc_facing("detail", Vector3(tower_pos.x, tower_h - 6.2, tower_pos.y)
				+ Vector3(end_out.x, 0, end_out.y) * 3.24,
				Vector3(end_out.x, 0, end_out.y), 0.95, Color(0.93, 0.91, 0.85), 14)
			_quad_facing("door", front_origin + front_out * 0.09 + Vector3(0, 1.9, 0),
				front_out, 2.2, 3.8, Color(0.40, 0.29, 0.20))
		"ayuntamiento":
			# Soportales, balcón corrido, reloj, bandera y rótulo.
			var right := Vector3.UP.cross(front_out).normalized()
			var arches := clampi(int(front_len / 3.4), 3, 7)
			for cidx in range(arches):
				var x := (float(cidx) + 0.5) / float(arches) * front_len - front_len * 0.5
				_quad_facing("detail", front_origin + right * x + front_out * 0.09 + Vector3(0, 1.55, 0),
					front_out, 1.7, 3.1, Color(0.24, 0.20, 0.17))
				_disc_facing("detail", front_origin + right * x + front_out * 0.09 + Vector3(0, 3.1, 0),
					front_out, 0.85, Color(0.24, 0.20, 0.17), 10)
			var basis := Basis(right, Vector3.UP, front_out)
			add_box_basis("detail", front_origin + front_out * 0.62 + Vector3(0, 4.05, 0), basis,
				Vector3(front_len * 0.82, 0.16, 1.24), Color(0.78, 0.70, 0.58))
			_quad_facing("railing", front_origin + front_out * 1.22 + Vector3(0, 4.62, 0),
				front_out, front_len * 0.82, 0.95, Color(0.16, 0.20, 0.18),
				Rect2(0, 0, front_len * 0.82 / 0.8, 1))
			_facade(front_origin, front_out, front_len, height, id_value,
				{"shop": false, "door": false, "balcony": false,
					"wall_col": Color(0.90, 0.82, 0.68)})
			_disc_facing("detail", front_origin + front_out * 0.12 + Vector3(0, height - 1.5, 0),
				front_out, 0.72, Color(0.94, 0.92, 0.86), 16)
			_quad_facing("detail", front_origin + front_out * 0.16 + Vector3(0, height - 1.28, 0),
				front_out, 0.08, 0.5, Color(0.15, 0.14, 0.13))
			_quad_facing("detail", front_origin + right * 0.18 + front_out * 0.16
				+ Vector3(0, height - 1.5, 0), front_out, 0.42, 0.08, Color(0.15, 0.14, 0.13))
			# Bandera de Aragón (franjas) en mástil sobre la fachada.
			var pole_base := front_origin + front_out * 0.85 + Vector3(0, height - 0.4, 0)
			add_box("detail", pole_base + Vector3(0, 1.7, 0), Vector3(0.07, 3.4, 0.07), 0.0,
				Color(0.55, 0.57, 0.60))
			for k in range(5):
				var stripe_col := Color(0.78, 0.18, 0.16) if k % 2 == 0 else Color(0.95, 0.78, 0.22)
				_quad_facing("detail", pole_base + right * 0.72 + Vector3(0, 3.05 - float(k) * 0.19, 0),
					front_out, 1.4, 0.19, stripe_col)
			_sign_label("AYUNTAMIENTO", front_origin + front_out * 0.20 + Vector3(0, 3.62, 0),
				front_out, 0.0042, Color(0.25, 0.18, 0.12))
		"centro":
			_facade(front_origin, front_out, front_len, height, id_value,
				{"shop": true, "door": true, "balcony": false, "label": false,
					"awning": false, "wall_col": Color(0.93, 0.90, 0.84)})
			_quad_facing("detail", front_origin + front_out * 0.12 + Vector3(0, 4.35, 0),
				front_out, minf(front_len * 0.8, 10.0), 0.85, Color(0.16, 0.17, 0.20))
			_sign_label("CENTRO BUÑUEL", front_origin + front_out * 0.26 + Vector3(0, 4.35, 0),
				front_out, 0.0052, Color(1, 0.97, 0.90))
			var right := Vector3.UP.cross(front_out).normalized()
			_quad_facing("graffiti", front_origin + right * front_len * 0.32 + front_out * 0.10
				+ Vector3(0, 1.8, 0), front_out, 3.4, 1.7, Color.WHITE)

func _castle(p: Vector2, ruin: bool) -> void:
	# Castillo de Alcañiz (desde su mirador OSM) / ruina del de Calanda.
	var o := Vector3(p.x, 0, p.y)
	var stone := Color(0.76, 0.68, 0.56)
	_cone("ground", o + Vector3(0, -0.4, 0), 17.0, 3.2, Color(0.62, 0.56, 0.42), 14)
	var keep_h := 8.5 if ruin else 14.0
	add_box("stone", o + Vector3(0, 2.6 + keep_h * 0.5, 0), Vector3(9.5, keep_h, 9.5), 0.35, stone, true)
	if ruin:
		add_box("stone", o + Vector3(3.5, 2.6 + keep_h + 1.1, -2.0), Vector3(4.5, 2.2, 5.0), 0.35,
			stone.darkened(0.08))
	else:
		for k in range(8):
			var a := TAU * float(k) / 8.0 + 0.35
			add_box("stone", o + Vector3(cos(a) * 4.4, 2.6 + keep_h + 0.55, sin(a) * 4.4),
				Vector3(1.1, 1.1, 0.7), -a, stone.darkened(0.05))
		_cylinder("stone", o + Vector3(8.5, 2.6 + 8.0, 5.5), 3.1, 2.8, 16.0, stone, 12, true, true)
		_cone("roof", o + Vector3(8.5, 2.6 + 16.0, 5.5), 3.6, 3.6, Color(0.55, 0.35, 0.27), 12)
		add_box("detail", o + Vector3(0, 2.6 + keep_h + 2.2, 0), Vector3(0.08, 3.2, 0.08), 0.0,
			Color(0.45, 0.40, 0.36))
		_quad_facing("detail", o + Vector3(0.75, 2.6 + keep_h + 3.3, 0), Vector3.BACK,
			1.5, 0.85, Color(0.72, 0.20, 0.18))
	add_box("stone", o + Vector3(-9.0, 2.6 + 3.0, 3.0), Vector3(13.0, 6.0, 2.2), 0.9,
		stone.darkened(0.04), true)
	_quad_facing("detail", o + Vector3(0, 4.6, 4.85), Vector3.BACK, 2.0, 3.6,
		Color(0.16, 0.13, 0.11))

# ------------------------------------------------------------------- infill

func _infill(streets: Array, offset: Vector2, cap: int) -> void:
	# OSM apenas mapea viviendas en Calanda/Andorra: relleno procedural honesto
	# a lo largo de las calles REALES. No son huellas OSM (ver README/créditos).
	# Hash espacial (celda 16 m): mismas comprobaciones y misma secuencia
	# RNG que el barrido lineal, sin el O(candidatos x colocadas/obstáculos).
	var placed_grid: Dictionary = {}    # Vector2i -> Array[Vector2]
	var obstacle_grid: Dictionary = {}  # Vector2i -> Array[Vector3]
	for ob in _building_obstacles:
		var obv: Vector3 = ob
		var reach := obv.z * 0.85 + 5.0
		var c0 := Vector2i(floori((obv.x - reach) / 16.0), floori((obv.y - reach) / 16.0))
		var c1 := Vector2i(floori((obv.x + reach) / 16.0), floori((obv.y + reach) / 16.0))
		for gx in range(c0.x, c1.x + 1):
			for gz in range(c0.y, c1.y + 1):
				var cell := Vector2i(gx, gz)
				if not obstacle_grid.has(cell):
					obstacle_grid[cell] = []
				obstacle_grid[cell].append(obv)
	var placed_count := 0
	var local_rng := RandomNumberGenerator.new()
	local_rng.seed = int(offset.x) + 777
	for pts in streets:
		if placed_count >= cap:
			break
		for i in range(pts.size() - 1):
			if placed_count >= cap:
				break
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var length := a.distance_to(b)
			if length < 16.0:
				continue
			var dir := (b - a) / length
			var side_dir := Vector2(-dir.y, dir.x)
			var d := 8.0
			while d < length - 6.0 and placed_count < cap:
				for sgn in [-1.0, 1.0]:
					if local_rng.randf() < 0.28:
						continue
					var center: Vector2 = a + dir * d + side_dir * sgn * local_rng.randf_range(10.5, 13.0)
					if center.distance_to(offset) > 780.0:
						continue
					var ok := true
					var cell := Vector2i(floori(center.x / 16.0), floori(center.y / 16.0))
					for gx in range(cell.x - 1, cell.x + 2):
						if not ok:
							break
						for gz in range(cell.y - 1, cell.y + 2):
							for other in placed_grid.get(Vector2i(gx, gz), []):
								if (other as Vector2).distance_to(center) < 12.5:
									ok = false
									break
							if not ok:
								break
					if ok:
						for ob in obstacle_grid.get(cell, []):
							var obv: Vector3 = ob
							if Vector2(obv.x, obv.y).distance_to(center) < obv.z * 0.85 + 5.0:
								ok = false
								break
					if not ok:
						continue
					if not placed_grid.has(cell):
						placed_grid[cell] = []
					placed_grid[cell].append(center)
					var id_value := int(center.x * 13.0 + center.y * 7.0) + placed_count * 131
					var w := local_rng.randf_range(7.5, 11.0)
					var dep := local_rng.randf_range(8.0, 11.5)
					var h := lerpf(6.0, 9.8, pow(local_rng.randf(), 0.8))  # 2-3 plantas
					var yaw := atan2(dir.x, dir.y) + PI * 0.5
					var basis := Basis(Vector3.UP, yaw)
					var front_local := basis * Vector3.FORWARD  # -Z local
					var to_street: Vector2 = -side_dir * sgn
					if Vector2(front_local.x, front_local.z).dot(to_street) < 0.0:
						yaw += PI
						basis = Basis(Vector3.UP, yaw)
						front_local = basis * Vector3.FORWARD
					var col: Color = MaterialsFactory.WALL_COLORS[local_rng.randi() % MaterialsFactory.WALL_COLORS.size()]
					var key := "wall"
					if local_rng.randf() < 0.20:
						key = "brick"
						col = MaterialsFactory.BRICK_COLORS[local_rng.randi() % MaterialsFactory.BRICK_COLORS.size()]
					var origin := Vector3(center.x, 0, center.y)
					add_box_basis(key, origin + Vector3(0, h * 0.5, 0), basis,
						Vector3(w, h, dep), col, true, 0.30 if key == "brick" else 0.18)
					_box_shell("stone", origin + Vector3(0, 0.43, 0), basis,
						Vector3(w + 0.09, 0.86, dep + 0.09), col.darkened(0.30))
					_box_shell("detail", origin + Vector3(0, h - 0.14, 0), basis,
						Vector3(w + 0.34, 0.28, dep + 0.34), col.lightened(0.09), true)
					var u_axis := basis * Vector3.RIGHT
					var v_axis := basis * Vector3.BACK
					var ridge_h := local_rng.randf_range(1.7, 2.7)
					_gable(center, Vector2(u_axis.x, u_axis.z), Vector2(v_axis.x, v_axis.z),
						w * 0.5, dep * 0.5, h, ridge_h,
						MaterialsFactory.ROOF_COLORS[local_rng.randi() % MaterialsFactory.ROOF_COLORS.size()], col)
					stats["roofs_gable"] += 1
					var front_origin := origin + front_local * (dep * 0.5)
					_facade(front_origin, front_local, w, h, id_value,
						{"shop": local_rng.randf() < 0.05, "wall_col": col})
					# Ventanas laterales y traseras, más sobrias.
					for side_sgn in [-1.0, 1.0]:
						var side_out := basis * Vector3(side_sgn, 0, 0)
						var side_origin := origin + side_out * (w * 0.5)
						var floors := clampi(int(round(h / 3.0)), 1, 3)
						for f in range(floors):
							var wy := 1.85 + float(f) * 2.95
							if wy > h - 0.75:
								break
							for zz in [-dep * 0.24, dep * 0.24]:
								if _h01(id_value, 900 + f * 7 + int(zz) + int(side_sgn)) < 0.38:
									continue
								_quad_facing("window", side_origin + basis * Vector3(0, 0, zz)
									+ side_out * 0.07 + Vector3(0, wy, 0), side_out, 1.0, 1.45,
									Color(0.88, 0.90, 0.94))
								stats["windows"] += 1
					var back_out := -front_local
					var back_origin := origin + back_out * (dep * 0.5)
					var back_floors := clampi(int(round(h / 3.0)), 1, 3)
					for f in range(back_floors):
						var wy2 := 1.85 + float(f) * 2.95
						if wy2 > h - 0.75:
							break
						for xx in [-w * 0.26, w * 0.26]:
							if _h01(id_value, 950 + f * 11 + int(xx)) < 0.30:
								continue
							_quad_facing("window", back_origin + basis * Vector3(xx, 0, 0)
								+ back_out * 0.07 + Vector3(0, wy2, 0), back_out, 1.0, 1.45,
								Color(0.88, 0.90, 0.94))
							stats["windows"] += 1
					if _under_cap("chimneys", CAP_CHIMNEYS) and local_rng.randf() < 0.45:
						var cp := origin + u_axis * w * local_rng.randf_range(-0.3, 0.3)
						add_box("brick", cp + Vector3(0, h + ridge_h + 0.3, 0),
							Vector3(0.56, 1.2, 0.56), yaw, Color(0.72, 0.50, 0.40))
						stats["chimneys"] += 1
						_bump("chimneys")
					stats["infill"] += 1
					placed_count += 1
				d += local_rng.randf_range(12.0, 17.0)

func _connecting_roads(towns: Array) -> void:
	if towns.size() < 3:
		return
	var calanda: Vector2 = towns[0]["offset"]
	for idx in [1, 2]:
		var target: Vector2 = towns[idx]["offset"]
		var pts: Array = []
		var start := calanda + Vector2(0, -420)
		var end := target + Vector2(0, 520)
		for i in range(25):
			var t := float(i) / 24.0
			var p := start.lerp(end, t)
			p.x += sin(t * PI) * (260.0 if idx == 1 else -260.0)
			pts.append(p)
		_ribbon(pts, 12.5, 0.03, "sidewalk", Color(0.72, 0.69, 0.62), 0.30)
		_ribbon(pts, 9.5, 0.055, "asphalt", Color(0.32, 0.32, 0.34), 0.30)
		for sgn in [-1.0, 1.0]:
			_ribbon(pts, 0.14, 0.07, "detail", Color(0.88, 0.87, 0.82), 0.5, sgn * 4.3)
		road_polylines.append({"pts": pts, "kind": "primary", "name": "Carretera de enlace"})
		for i in range(pts.size() - 1):
			road_segments.append({"a": pts[i], "b": pts[i + 1], "kind": "primary", "name": ""})
		# Olivos/pinos sueltos junto a la carretera de enlace.
		for i in range(2, pts.size() - 2, 2):
			if rng.randf() < 0.75:
				var p: Vector2 = pts[i]
				var sgn := 1.0 if rng.randf() < 0.5 else -1.0
				_add_tree("olive" if rng.randf() < 0.6 else "pine",
					p + Vector2(sgn * rng.randf_range(14.0, 30.0), rng.randf_range(-8.0, 8.0)),
					rng.randf_range(0.8, 1.2))

# ------------------------------------------------------------------- flush

func _emit_bucket(b: Dictionary, cells: Dictionary) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = b["v"]
	arrays[Mesh.ARRAY_NORMAL] = b["n"]
	arrays[Mesh.ARRAY_TEX_UV] = b["uv"]
	arrays[Mesh.ARRAY_COLOR] = b["c"]
	arrays[Mesh.ARRAY_INDEX] = b["i"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat_key: String = b["key"]
	var mi := MeshInstance3D.new()
	var cell: Vector2i = b["cell"]
	mi.name = "Mesh_" + mat_key + "_" + str(cell.x) + "_" + str(cell.y) \
		+ "_" + str(int(b["size"]))
	mi.mesh = mesh
	mi.position = b["origin"]
	mi.material_override = mats[mat_key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON \
		if mat_key in SHADOW_KEYS \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if VIS_RANGE.has(mat_key):
		mi.visibility_range_end = float(VIS_RANGE[mat_key]) \
			+ float(b.get("vis_extra", 0.0))
		mi.visibility_range_end_margin = 80.0
		_ranged_nodes.append({"node": mi, "base": mi.visibility_range_end})
	if mat_key == "water":
		mi.extra_cull_margin = 0.25  # oleaje del shader de vértices
	add_child(mi)
	stats["buckets"] += 1
	stats["mesh_nodes"] += 1
	cells[str(b["origin"]) + "/" + str(b["size"])] = true

func _flush_meshes() -> void:
	var total_v := 0
	var total_i := 0
	var cells: Dictionary = {}
	# Los chunks dispersos (<200 tris: un prop suelto en el campo) se
	# fusionan en superceldas por material; si no, serían ~900 nodos casi
	# vacíos. Detalle fusiona a 1024 m (su visibility_range se alarga en
	# la semidiagonal extra), estructura/planos a 2048 m.
	var merged: Dictionary = {}
	for full_key in buckets.keys():
		var b: Dictionary = buckets[full_key]
		var vcount: int = (b["v"] as PackedVector3Array).size()
		if vcount == 0:
			continue
		total_v += vcount
		var icount: int = (b["i"] as PackedInt32Array).size()
		total_i += icount
		var mat_key: String = b["key"]
		var super_size := 1024.0 if VIS_RANGE.has(mat_key) else 2048.0
		if icount >= 600 or super_size <= float(b["size"]):
			_emit_bucket(b, cells)
			continue
		var origin: Vector3 = b["origin"]
		var scx := floori(origin.x / super_size)
		var scz := floori(origin.z / super_size)
		var gkey := mat_key + "@" + str(scx) + "," + str(scz)
		if not merged.has(gkey):
			merged[gkey] = {"v": PackedVector3Array(), "n": PackedVector3Array(),
				"uv": PackedVector2Array(), "c": PackedColorArray(),
				"i": PackedInt32Array(), "key": mat_key,
				"cell": Vector2i(scx, scz), "size": super_size,
				"vis_extra": (super_size - float(b["size"])) * 0.71,
				"origin": Vector3((float(scx) + 0.5) * super_size, 0.0,
					(float(scz) + 0.5) * super_size)}
		var g: Dictionary = merged[gkey]
		var base: int = g["v"].size()
		var offset: Vector3 = origin - (g["origin"] as Vector3)
		# Ojo: mutar vía g["v"].append() (subscript) sí escribe en el
		# Dictionary; con cast o variable local se copia el PackedArray.
		for vert in b["v"]:
			g["v"].append(vert + offset)
		g["n"].append_array(b["n"])
		g["uv"].append_array(b["uv"])
		g["c"].append_array(b["c"])
		for idx in b["i"]:
			g["i"].append(base + int(idx))
	for gkey in merged.keys():
		_emit_bucket(merged[gkey], cells)
	stats["verts"] = total_v
	stats["tris"] = total_i / 3
	stats["chunks"] = cells.size()
	# Liberar los arrays CPU de generación (~decenas de MB en web): las
	# mallas ya copiaron los datos a la RenderingServer.
	buckets.clear()

## Material compartido para MultiMesh con color de vértice x tinte de
## instancia (antes se creaba uno por pueblo/parte).
func _instance_color_mat(rough: float = 0.95) -> StandardMaterial3D:
	var m := MaterialsFactory.solid(Color.WHITE, rough)
	m.vertex_color_use_as_albedo = true
	return m

## Fusiona primitivas desplazadas en una ArrayMesh con color de vértice:
## tronco+copa de árbol y poste+brazo+cabeza de farola pasan de 2-4 draw
## calls por chunk a 1. parts = [[PrimitiveMesh, offset, Color], ...]
func _merged_primitive_mesh(parts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for part in parts:
		var src: Array = (part[0] as PrimitiveMesh).get_mesh_arrays()
		var pv: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
		var offset: Vector3 = part[1]
		var col: Color = part[2]
		var grad := float(part[3]) if part.size() > 3 else 0.0
		var y_min := INF
		var y_max := -INF
		if grad > 0.0:
			for v in pv:
				y_min = minf(y_min, v.y)
				y_max = maxf(y_max, v.y)
		var base := verts.size()
		for i in range(pv.size()):
			verts.append(pv[i] + offset)
			normals.append(pn[i])
			var c := col
			if grad > 0.0 and y_max > y_min:
				var t := (pv[i].y - y_min) / (y_max - y_min)
				var f := 1.0 - grad + grad * 1.35 * t
				c = Color(col.r * f, col.g * f, col.b * f)
			colors.append(c)
		var pi = src[Mesh.ARRAY_INDEX]
		if pi is PackedInt32Array and not (pi as PackedInt32Array).is_empty():
			for idx in pi:
				indices.append(base + int(idx))
		else:
			for i in range(pv.size()):
				indices.append(base + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## Instancia `transforms` (mundo) agrupadas por chunk: un MultiMesh por
## celda con origen en su centro, AABB propio y visibility_range según
## tipo. El tinte por instancia se conserva (use_colors).
func _make_multimesh(mesh: Mesh, transforms: Array, mat: Material,
		kind: String, shadow: bool, parent: Node3D) -> void:
	if transforms.is_empty():
		return
	var size := 320.0 if kind == "grass" else CHUNK_SIZE
	var vis := VIS_TREE
	if kind == "grass":
		vis = VIS_GRASS
	elif kind == "lamp" or kind == "lamp_bulb":
		vis = VIS_LAMP
	var by_cell: Dictionary = {}
	for t in transforms:
		var tr: Transform3D = t
		var cell := Vector2i(floori(tr.origin.x / size), floori(tr.origin.z / size))
		if not by_cell.has(cell):
			by_cell[cell] = []
		by_cell[cell].append(tr)
	# Celdas con pocas instancias (olivos sueltos) se fusionan en
	# superceldas del doble de lado; el visibility_range crece en la
	# semidiagonal extra para no esconder instancias cercanas al jugador.
	var groups: Array = []  # {list, origin, size, vis}
	var super_groups: Dictionary = {}
	var super_size := size * 2.0
	for cell in by_cell.keys():
		var list: Array = by_cell[cell]
		var origin := Vector3((float(cell.x) + 0.5) * size, 0.0,
			(float(cell.y) + 0.5) * size)
		if list.size() >= 20:
			groups.append({"list": list, "origin": origin, "size": size, "vis": vis})
			continue
		var scell := Vector2i(floori(origin.x / super_size),
			floori(origin.z / super_size))
		if not super_groups.has(scell):
			super_groups[scell] = []
		super_groups[scell].append_array(list)
	for scell in super_groups.keys():
		groups.append({"list": super_groups[scell],
			"origin": Vector3((float(scell.x) + 0.5) * super_size, 0.0,
				(float(scell.y) + 0.5) * super_size),
			"size": super_size, "vis": vis + (super_size - size) * 0.71})
	for grp in groups:
		var list: Array = grp["list"]
		var origin: Vector3 = grp["origin"]
		var gsize: float = grp["size"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in range(list.size()):
			var t: Transform3D = list[i]
			mm.set_instance_transform(i,
				Transform3D(t.basis, t.origin - origin))
			var tint := 0.88 + 0.24 * _h01(i * 37 + list.size(), 99)
			mm.set_instance_color(i, Color(tint, tint, tint))
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + kind + "_" + str(stats["mm_nodes"])
		mmi.multimesh = mm
		mmi.position = origin
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.custom_aabb = AABB(Vector3(-gsize * 0.5 - 8.0, -1.0, -gsize * 0.5 - 8.0),
			Vector3(gsize + 16.0, 18.0, gsize + 16.0))
		mmi.visibility_range_end = float(grp["vis"])
		mmi.visibility_range_end_margin = 60.0
		_ranged_nodes.append({"node": mmi, "base": mmi.visibility_range_end})
		parent.add_child(mmi)
		if kind == "lamp_bulb":
			# Para que main pueda apagar las bombillas de día si quiere.
			mmi.add_to_group("lamp_bulbs")
		stats["mm_nodes"] += 1
		_veg_multimeshes.append({"mm": mm, "full": list.size(), "kind": kind})
		if kind == "grass":
			_grass_nodes.append(mmi)

func _flush_vegetation() -> void:
	# Árboles por tipo, tronco+copa fusionados (1 draw/chunk en vez de 2).
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.15; trunk.bottom_radius = 0.30; trunk.height = 2.7
	trunk.radial_segments = 6
	var olive_trunk := CylinderMesh.new()
	olive_trunk.top_radius = 0.30; olive_trunk.bottom_radius = 0.46; olive_trunk.height = 1.5
	olive_trunk.radial_segments = 7
	var canopy := SphereMesh.new()
	canopy.radius = 1.95; canopy.height = 3.3; canopy.radial_segments = 10; canopy.rings = 5
	var olive_canopy := SphereMesh.new()
	olive_canopy.radius = 1.95; olive_canopy.height = 2.3; olive_canopy.radial_segments = 9
	olive_canopy.rings = 4
	var pine_canopy := CylinderMesh.new()
	pine_canopy.top_radius = 0.06; pine_canopy.bottom_radius = 1.55; pine_canopy.height = 5.2
	pine_canopy.radial_segments = 8
	# El 4o elemento de cada parte es el degradado vertical (AO de copa:
	# oscuro abajo, luz arriba) horneado en el color de vértice.
	var tree_meshes := {
		"plaza": _merged_primitive_mesh([
			[trunk, Vector3(0, 1.35, 0), Color(0.38, 0.28, 0.19), 0.18],
			[canopy, Vector3(0, 3.7, 0), Color(0.34, 0.50, 0.28), 0.34]]),
		"olive": _merged_primitive_mesh([
			[olive_trunk, Vector3(0, 0.75, 0), Color(0.42, 0.34, 0.26), 0.18],
			[olive_canopy, Vector3(0, 2.35, 0), Color(0.45, 0.55, 0.38), 0.30]]),
		"pine": _merged_primitive_mesh([
			[trunk, Vector3(0, 1.35, 0), Color(0.36, 0.26, 0.18), 0.18],
			[pine_canopy, Vector3(0, 4.6, 0), Color(0.20, 0.38, 0.24), 0.30]]),
	}
	var tree_mat := _instance_color_mat(0.95)
	var total_trees := 0
	for reg in trees_by_region.keys():
		for kind in tree_meshes.keys():
			var transforms: Array = trees_by_region[reg].get(kind, [])
			if transforms.is_empty():
				continue
			total_trees += transforms.size()
			_make_multimesh(tree_meshes[kind], transforms, tree_mat,
				"tree", true, vegetation)
	stats["trees"] = total_trees
	# Hierba de huerta: quads cruzados con alfa, instanciados por chunk.
	if stats["grass"] > 0:
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var indices := PackedInt32Array()
		for k in range(2):
			var a := TAU * float(k) / 2.0 + PI * 0.25
			var dir := Vector3(cos(a), 0, sin(a)) * 0.55
			var base := verts.size()
			verts.append_array(PackedVector3Array([-dir, dir, dir + Vector3(0, 0.85, 0),
				-dir + Vector3(0, 0.85, 0)]))
			for j in range(4):
				normals.append(Vector3.UP)
			uvs.append_array(PackedVector2Array([Vector2(0, 1), Vector2(1, 1),
				Vector2(1, 0), Vector2(0, 0)]))
			indices.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		var grass_mesh := ArrayMesh.new()
		grass_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		for reg in grass_by_region.keys():
			_make_multimesh(grass_mesh, grass_by_region[reg], mats["grass"],
				"grass", false, vegetation)
	# Farolas: poste+brazo+cabeza fusionados y bombilla emisiva aparte
	# (2 draws/chunk en vez de 4 por pueblo; sin sombra: poste fino, la
	# sombra apenas se lee y costaba un pase entero por parte).
	var pole := CylinderMesh.new()
	pole.top_radius = 0.07; pole.bottom_radius = 0.10; pole.height = 5.6; pole.radial_segments = 6
	var arm := BoxMesh.new()
	arm.size = Vector3(0.09, 0.09, 1.5)
	var head := BoxMesh.new()
	head.size = Vector3(0.34, 0.14, 0.62)
	var bulb := SphereMesh.new()
	bulb.radius = 0.17; bulb.height = 0.34; bulb.radial_segments = 8; bulb.rings = 4
	var lamp_mesh := _merged_primitive_mesh([
		[pole, Vector3(0, 2.8, 0), Color(0.20, 0.21, 0.23)],
		[arm, Vector3(0, 5.55, 0.70), Color(0.20, 0.21, 0.23)],
		[head, Vector3(0, 5.52, 1.42), Color(0.24, 0.25, 0.27)]])
	var bulb_mesh := _merged_primitive_mesh([
		[bulb, Vector3(0, 5.40, 1.42), Color(1.0, 0.82, 0.48)]])
	var lamp_mat := _instance_color_mat(0.55)
	lamp_mat.metallic = 0.4
	var bulb_mat := _instance_color_mat(0.4)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color.WHITE
	bulb_mat.emission_energy_multiplier = 0.7
	# La emisión debe seguir el color de vértice de la bombilla.
	bulb_mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	for reg in lamps_by_region.keys():
		var transforms: Array = lamps_by_region[reg]
		if transforms.is_empty():
			continue
		_make_multimesh(lamp_mesh, transforms, lamp_mat, "lamp", false, self)
		_make_multimesh(bulb_mesh, transforms, bulb_mat, "lamp_bulb", false, self)

func _flush_collision() -> void:
	stats["collision_faces"] = collision_faces.size() / 3
	if not collision_faces.is_empty():
		var body := StaticBody3D.new()
		body.name = "BuildingsBody"
		var shape := CollisionShape3D.new()
		var concave := ConcavePolygonShape3D.new()
		concave.set_faces(collision_faces)
		shape.shape = concave
		body.add_child(shape)
		add_child(body)
		stats["collision_shapes"] += 1
	stats["draw_est"] = stats["mesh_nodes"] + stats["mm_nodes"] \
		+ stats["labels"] + stats["sign_labels"]
