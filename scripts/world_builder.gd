class_name WorldBuilder
extends Node3D
## Genera el mundo 3D desde datos reales de OpenStreetMap (data/*.json).
## © OpenStreetMap contributors, ODbL 1.0. Coordenadas ya convertidas a metros
## locales (x = este, z = sur) por tools/osm_to_world.py.

var mats: Dictionary = {}
var buckets: Dictionary = {}        # material -> {verts, normals, uvs, colors, indices}
var collision_faces: PackedVector3Array = PackedVector3Array()
var pois: Array = []                # {name, pos:Vector3, town}
var road_segments: Array = []       # {a:Vector2, b:Vector2, kind, name} para minimapa/tráfico
var road_polylines: Array = []      # {pts:Array[Vector2], kind, name}
var street_points: Array = []       # Vector3 sobre calles residenciales (peatones/coches)
var stats := {"buildings": 0, "infill": 0, "roads": 0, "trees": 0, "windows": 0, "labels": 0}
var rng := RandomNumberGenerator.new()
var tree_transforms: Array = []
var lamp_transforms: Array = []
var vegetation: Node3D
var label_root: Node3D

const WALL_COLORS := [
	Color(0.92, 0.87, 0.76), Color(0.88, 0.78, 0.64), Color(0.95, 0.90, 0.82),
	Color(0.82, 0.70, 0.56), Color(0.90, 0.80, 0.70), Color(0.78, 0.66, 0.58),
	Color(0.94, 0.84, 0.68), Color(0.85, 0.74, 0.62),
]
const ROOF_COLORS := [
	Color(0.62, 0.32, 0.22), Color(0.55, 0.28, 0.20), Color(0.68, 0.38, 0.26),
	Color(0.50, 0.30, 0.24),
]
const ROAD_WIDTH := {
	"trunk": 11.0, "primary": 9.0, "secondary": 8.0, "tertiary": 7.0,
	"residential": 6.0, "unclassified": 5.5, "living_street": 5.0,
	"service": 4.0, "pedestrian": 4.5, "footway": 2.0, "path": 1.8, "track": 3.2,
}

func _bucket(key: String) -> Dictionary:
	if not buckets.has(key):
		buckets[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(),
			"uv": PackedVector2Array(), "c": PackedColorArray(), "i": PackedInt32Array()}
	return buckets[key]

func _vert(b: Dictionary, p: Vector3, n: Vector3, col: Color, uv_scale: float) -> void:
	b["v"].append(p)
	b["n"].append(n)
	b["c"].append(col)
	b["uv"].append(Vector2(p.x, p.z) * uv_scale if absf(n.y) > 0.5 else Vector2(p.x + p.z, p.y) * uv_scale)

func add_tri(key: String, a: Vector3, b: Vector3, c: Vector3, col: Color, uv_scale: float = 0.12) -> void:
	var n := (b - a).cross(c - a)
	if n.length() < 0.0001:
		return
	n = n.normalized()
	var bk := _bucket(key)
	var base: int = bk["v"].size()
	_vert(bk, a, n, col, uv_scale)
	_vert(bk, b, n, col, uv_scale)
	_vert(bk, c, n, col, uv_scale)
	bk["i"].append_array(PackedInt32Array([base, base + 1, base + 2]))

func add_quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, uv_scale: float = 0.12) -> void:
	add_tri(key, a, b, c, col, uv_scale)
	add_tri(key, a, c, d, col, uv_scale)

func add_box(key: String, center: Vector3, size: Vector3, yaw: float, col: Color, collide: bool = false) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var h := size * 0.5
	var corners: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(center + basis * Vector3(sx * h.x, sy * h.y, sz * h.z))
	# índices: x-major, luego y, luego z
	var faces := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for f in faces:
		var a: Vector3 = corners[f[0]]; var b: Vector3 = corners[f[1]]
		var c: Vector3 = corners[f[2]]; var d: Vector3 = corners[f[3]]
		add_quad(key, a, b, c, d, col)
		if collide:
			collision_faces.append_array(PackedVector3Array([a, b, c, a, c, d]))

func add_gable_roof(center: Vector3, size: Vector2, base_y: float, height: float, yaw: float, col: Color) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var hx := size.x * 0.54
	var hz := size.y * 0.54
	var p := func(x: float, y: float, z: float) -> Vector3:
		return center + basis * Vector3(x, y, z)
	var r1: Vector3 = p.call(-hx, base_y + height, 0.0)
	var r2: Vector3 = p.call(hx, base_y + height, 0.0)
	add_quad("roof", p.call(-hx, base_y, -hz), p.call(hx, base_y, -hz), r2, r1, col, 0.35)
	add_quad("roof", p.call(hx, base_y, hz), p.call(-hx, base_y, hz), r1, r2, col, 0.35)
	add_tri("roof", p.call(-hx, base_y, hz), p.call(-hx, base_y, -hz), r1, col.darkened(0.15), 0.35)
	add_tri("roof", p.call(hx, base_y, -hz), p.call(hx, base_y, hz), r2, col.darkened(0.15), 0.35)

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

func _hash_color(id_value: int, palette: Array) -> Color:
	return palette[abs(id_value * 2654435761) % palette.size()]

func build(towns: Array) -> Dictionary:
	rng.seed = 20261216
	mats = MaterialsFactory.make_all()
	vegetation = Node3D.new()
	vegetation.name = "Vegetation"
	add_child(vegetation)
	label_root = Node3D.new()
	label_root.name = "Labels"
	add_child(label_root)
	_ground()
	for town in towns:
		_build_town(town)
	_connecting_roads(towns)
	_flush_meshes()
	_flush_vegetation()
	_flush_collision()
	return {"pois": pois, "road_segments": road_segments, "road_polylines": road_polylines,
		"street_points": street_points, "stats": stats, "materials": mats}

func _ground() -> void:
	# Suelo general seco del Bajo Aragón + plataformas por pueblo.
	add_quad("ground", Vector3(-5200, -0.08, -4200), Vector3(5200, -0.08, -4200),
		Vector3(5200, -0.08, 4200), Vector3(-5200, -0.08, 4200), Color(0.62, 0.55, 0.40), 0.02)
	# Colisión del suelo en baldosas: una caja gigante falla en Jolt.
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	add_child(body)
	var tile := 400.0
	var box := BoxShape3D.new()
	box.size = Vector3(tile, 1.0, tile)
	for gx in range(-13, 13):
		for gz in range(-11, 11):
			var shape := CollisionShape3D.new()
			shape.shape = box
			shape.position = Vector3((float(gx) + 0.5) * tile, -0.55, (float(gz) + 0.5) * tile)
			body.add_child(shape)

func _load_town(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("No se pudo abrir " + path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	return parsed if parsed is Dictionary else {}

func _build_town(town: Dictionary) -> void:
	var offset: Vector2 = town["offset"]
	var data := _load_town(town["path"])
	if data.is_empty():
		return
	var elements: Array = data.get("elements", [])
	# Plataforma urbana
	add_quad("ground", Vector3(offset.x - 1500, -0.04, offset.y - 1300), Vector3(offset.x + 1500, -0.04, offset.y - 1300),
		Vector3(offset.x + 1500, -0.04, offset.y + 1300), Vector3(offset.x - 1500, -0.04, offset.y + 1300),
		Color(0.66, 0.60, 0.46), 0.03)
	var infill_candidates: Array = []
	for el in elements:
		var tags: Dictionary = el.get("tags", {})
		var raw: Array = el.get("pts", [])
		var pts: Array = []
		for p in raw:
			pts.append(Vector2(float(p[0]), float(p[1])) + offset)
		if pts.is_empty():
			continue
		if tags.has("building") and pts.size() >= 4:
			_building(el, tags, pts, town["name"])
		elif tags.has("highway") and pts.size() >= 2:
			_road(tags, pts, town["name"])
			if town.get("infill", false) and tags["highway"] == "residential":
				infill_candidates.append(pts)
		elif tags.has("waterway") and pts.size() >= 2:
			var w := 16.0 if tags["waterway"] == "river" else 6.0
			_ribbon(pts, w, 0.05, "water", Color.WHITE, 0.08)
			if tags.has("name"):
				_add_poi(tags["name"], pts[pts.size() / 2], town["name"], false)
		elif (tags.has("landuse") or tags.has("natural") or tags.has("leisure")) and pts.size() >= 4:
			_landuse(tags, pts, town["name"])
		if tags.has("name") and pts.size() == 1:
			_add_poi(tags["name"], pts[0], town["name"], true)
	if town.get("infill", false):
		_infill(infill_candidates, offset, int(town.get("infill_cap", 700)))

func _add_poi(name_value: String, p: Vector2, town_name: String, label: bool) -> void:
	for existing in pois:
		if existing["name"] == name_value and existing["town"] == town_name:
			return
	pois.append({"name": name_value, "pos": Vector3(p.x, 0, p.y), "town": town_name})
	if label and stats["labels"] < 90:
		stats["labels"] += 1
		var l := Label3D.new()
		l.text = name_value
		l.font_size = 96
		l.pixel_size = 0.012
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = false
		l.modulate = Color(1, 0.98, 0.9)
		l.outline_size = 12
		l.outline_modulate = Color(0.12, 0.08, 0.05, 0.85)
		l.position = Vector3(p.x, 13.0, p.y)
		l.visibility_range_end = 650.0
		label_root.add_child(l)

func _ribbon(pts: Array, width: float, y: float, key: String, col: Color, uv_scale: float = 0.12) -> void:
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var dir := b - a
		if dir.length() < 0.5:
			continue
		dir = dir.normalized()
		var side := Vector2(-dir.y, dir.x) * width * 0.5
		# Extiende un poco los extremos para tapar juntas en cruces.
		var a2 := a - dir * width * 0.28
		var b2 := b + dir * width * 0.28
		add_quad(key, Vector3(a2.x - side.x, y, a2.y - side.y), Vector3(b2.x - side.x, y, b2.y - side.y),
			Vector3(b2.x + side.x, y, b2.y + side.y), Vector3(a2.x + side.x, y, a2.y + side.y), col, uv_scale)

func _road(tags: Dictionary, pts: Array, town_name: String) -> void:
	var kind: String = tags.get("highway", "residential")
	if tags.has("tunnel"):
		return
	var width: float = ROAD_WIDTH.get(kind, 5.0)
	var y := 0.06
	var col := Color(0.16, 0.16, 0.17)
	match kind:
		"pedestrian", "living_street":
			col = Color(0.55, 0.48, 0.40); y = 0.07
		"footway", "path":
			col = Color(0.62, 0.55, 0.42); y = 0.05
		"track":
			col = Color(0.58, 0.48, 0.34); y = 0.04
		"service":
			col = Color(0.24, 0.24, 0.25)
	if tags.get("surface", "") in ["unpaved", "dirt", "earth", "compacted"]:
		col = Color(0.60, 0.50, 0.36)
	if kind in ["residential", "primary", "secondary", "tertiary", "trunk", "unclassified", "living_street"]:
		_ribbon(pts, width + 3.2, y - 0.025, "sidewalk", Color(0.72, 0.69, 0.64), 0.18)
	_ribbon(pts, width, y, "asphalt" if col.r < 0.3 else "ground", col, 0.22)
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
	# Línea central discontinua en carreteras principales.
	if kind in ["primary", "secondary", "trunk", "tertiary"]:
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var length := a.distance_to(b)
			var dir := (b - a).normalized()
			var side := Vector2(-dir.y, dir.x) * 0.14
			var d := 2.0
			while d < length - 2.0:
				var p1 := a + dir * d
				var p2 := a + dir * minf(d + 3.0, length)
				add_quad("sidewalk", Vector3(p1.x - side.x, y + 0.015, p1.y - side.y),
					Vector3(p2.x - side.x, y + 0.015, p2.y - side.y),
					Vector3(p2.x + side.x, y + 0.015, p2.y + side.y),
					Vector3(p1.x + side.x, y + 0.015, p1.y + side.y), Color(0.95, 0.93, 0.85), 0.5)
				d += 7.0
	# Farolas en calles urbanas.
	if kind in ["residential", "primary", "secondary", "living_street"] and lamp_transforms.size() < 650:
		var acc := rng.randf() * 40.0
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var length := a.distance_to(b)
			acc += length
			if acc > 46.0 and length > 4.0:
				acc = 0.0
				var dir := (b - a).normalized()
				var side := Vector2(-dir.y, dir.x) * (width * 0.5 + 1.1)
				var p := (a + b) * 0.5 + side
				lamp_transforms.append(Transform3D(Basis.IDENTITY, Vector3(p.x, 0, p.y)))
	if tags.has("name") and kind in ["residential", "pedestrian", "living_street"]:
		_add_poi(tags["name"], pts[pts.size() / 2], town_name, false)

func _landuse(tags: Dictionary, pts: Array, town_name: String) -> void:
	var poly := PackedVector2Array()
	for p in pts:
		poly.append(p)
	if poly.size() > 1 and poly[0].distance_to(poly[poly.size() - 1]) < 0.2:
		poly.remove_at(poly.size() - 1)
	if poly.size() < 3:
		return
	var bounds := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bounds = bounds.expand(p)
	if bounds.size.x > 2600.0 or bounds.size.y > 2600.0:
		if tags.has("name"):
			_add_poi(tags["name"], _centroid(pts), town_name, true)
		return
	var col := Color(0.55, 0.58, 0.34)
	var key := "ground"
	var y := 0.015
	if tags.get("natural", "") == "water":
		key = "water"; col = Color.WHITE; y = 0.04
	elif tags.get("landuse", "") == "orchard":
		col = Color(0.38, 0.52, 0.26)
	elif tags.get("landuse", "") == "farmland":
		col = Color(0.72, 0.62, 0.38)
	elif tags.get("landuse", "") == "industrial":
		col = Color(0.52, 0.50, 0.46); key = "sidewalk"
	elif tags.get("landuse", "") == "residential":
		col = Color(0.68, 0.62, 0.50)
	elif tags.get("natural", "") in ["wood", "scrub"]:
		col = Color(0.30, 0.45, 0.24)
	elif tags.has("leisure"):
		col = Color(0.42, 0.60, 0.32)
	var tris := Geometry2D.triangulate_polygon(poly)
	for i in range(0, tris.size() - 2, 3):
		var a := poly[tris[i]]; var b := poly[tris[i + 1]]; var c := poly[tris[i + 2]]
		# Orden para normal hacia arriba en Godot (x este, z sur).
		add_tri(key, Vector3(a.x, y, a.y), Vector3(c.x, y, c.y), Vector3(b.x, y, b.y), col, 0.05)
	if tags.get("landuse", "") in ["orchard", "farmland"] or tags.get("natural", "") in ["wood", "scrub"]:
		_scatter_trees(poly, bounds, tags.get("landuse", "") == "orchard")
	if tags.has("name"):
		_add_poi(tags["name"], _centroid(pts), town_name, true)

func _scatter_trees(poly: PackedVector2Array, bounds: Rect2, orchard: bool) -> void:
	var area := bounds.size.x * bounds.size.y
	var count := clampi(int(area / (260.0 if orchard else 420.0)), 0, 90)
	for i in range(count):
		if tree_transforms.size() >= 3200:
			return
		var p := Vector2(rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y))
		if Geometry2D.is_point_in_polygon(p, poly):
			var s := rng.randf_range(0.75, 1.25)
			tree_transforms.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.3), s)),
				Vector3(p.x, 0, p.y)))

func _building(el: Dictionary, tags: Dictionary, pts_in: Array, town_name: String) -> void:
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
	var height := 7.5
	if tags.has("height"):
		height = clampf(float(tags["height"]), 3.0, 60.0)
	elif tags.has("building:levels"):
		height = clampf(float(tags["building:levels"]) * 3.1, 3.0, 45.0)
	else:
		match kind:
			"church", "chapel", "monastery": height = 15.0
			"industrial", "warehouse": height = 9.0
			"farm_auxiliary", "garage", "roof": height = 4.0
			"house", "residential", "terrace": height = 7.0 + float(abs(id_value) % 4)
			_: height = 6.5 + float(abs(id_value) % 6)
	var wall_key := "wall"
	var wall_col := _hash_color(id_value, WALL_COLORS)
	if kind in ["industrial", "warehouse"]:
		wall_key = "industrial"; wall_col = Color(0.78, 0.80, 0.82)
	elif kind in ["church", "chapel", "monastery"] or tags.has("historic"):
		wall_key = "stone"; wall_col = Color(0.80, 0.72, 0.60)
	elif abs(id_value) % 5 == 0:
		wall_key = "brick"; wall_col = Color(0.72, 0.48, 0.38)
	var winding := signf(_signed_area(pts))
	if winding == 0.0:
		winding = 1.0
	var floors := maxi(1, int(height / 3.1))
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		var edge := b - a
		var length := edge.length()
		if length < 0.4:
			continue
		var a3 := Vector3(a.x, 0, a.y)
		var b3 := Vector3(b.x, 0, b.y)
		var a_top := Vector3(a.x, height, a.y)
		var b_top := Vector3(b.x, height, b.y)
		if winding > 0.0:
			add_quad(wall_key, a3, b3, b_top, a_top, wall_col, 0.16)
			collision_faces.append_array(PackedVector3Array([a3, b3, b_top, a3, b_top, a_top]))
		else:
			add_quad(wall_key, b3, a3, a_top, b_top, wall_col, 0.16)
			collision_faces.append_array(PackedVector3Array([b3, a3, a_top, b3, a_top, b_top]))
		# Ventanas en fachadas suficientemente largas.
		if length > 5.0 and kind not in ["garage", "roof", "farm_auxiliary"]:
			var dir := edge / length
			var outward := Vector2(dir.y, -dir.x) * winding
			var cols := clampi(int(length / 3.4), 1, 8)
			for f in range(floors):
				for cidx in range(cols):
					if (id_value + f * 7 + cidx * 13) % 5 == 0:
						continue
					var t := (float(cidx) + 0.5) / float(cols)
					var center2 := a.lerp(b, t) + outward * 0.07
					var wy := 1.7 + float(f) * 3.1
					if wy > height - 0.8:
						continue
					var side := Vector2(dir.x, dir.y) * 0.55
					var p1 := center2 - side
					var p2 := center2 + side
					if winding > 0.0:
						add_quad("window", Vector3(p1.x, wy - 0.7, p1.y), Vector3(p2.x, wy - 0.7, p2.y),
							Vector3(p2.x, wy + 0.7, p2.y), Vector3(p1.x, wy + 0.7, p1.y), Color.WHITE, 1.0)
					else:
						add_quad("window", Vector3(p2.x, wy - 0.7, p2.y), Vector3(p1.x, wy - 0.7, p1.y),
							Vector3(p1.x, wy + 0.7, p1.y), Vector3(p2.x, wy + 0.7, p2.y), Color.WHITE, 1.0)
					stats["windows"] += 1
	# Tejado plano con color de teja (huella real) + parapeto visual.
	var poly := PackedVector2Array()
	for p in pts:
		poly.append(p)
	var tris := Geometry2D.triangulate_polygon(poly)
	var roof_col := _hash_color(id_value + 7, ROOF_COLORS)
	if kind in ["industrial", "warehouse"]:
		roof_col = Color(0.45, 0.48, 0.52)
	for i in range(0, tris.size() - 2, 3):
		var a := poly[tris[i]]; var b := poly[tris[i + 1]]; var c := poly[tris[i + 2]]
		add_tri("roof", Vector3(a.x, height, a.y), Vector3(c.x, height, c.y), Vector3(b.x, height, b.y), roof_col, 0.30)
	stats["buildings"] += 1
	if tags.has("name"):
		_add_poi(tags["name"], _centroid(pts), town_name, true)
		if kind in ["church", "chapel"]:
			var cen := _centroid(pts)
			_spire(Vector3(cen.x, height, cen.y))

func _spire(base: Vector3) -> void:
	# Espadaña/torre estilizada sobre iglesias reales de OSM.
	add_box("stone", base + Vector3(0, 3.2, 0), Vector3(3.4, 6.4, 3.4), 0.0, Color(0.80, 0.72, 0.60), true)
	var apex := base + Vector3(0, 11.5, 0)
	var corners := [Vector3(-2, 6.4, -2), Vector3(2, 6.4, -2), Vector3(2, 6.4, 2), Vector3(-2, 6.4, 2)]
	for i in range(4):
		add_tri("roof", base + corners[i], base + corners[(i + 1) % 4], apex, Color(0.45, 0.30, 0.24), 0.3)

func _infill(streets: Array, offset: Vector2, cap: int) -> void:
	# OSM apenas mapea viviendas en Calanda/Andorra: relleno procedural honesto
	# a lo largo de las calles REALES para que el casco se lea como pueblo.
	# No son huellas OSM (se indica en README y créditos).
	var placed: Array = []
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
					for other in placed:
						if (other as Vector2).distance_to(center) < 12.5:
							ok = false
							break
					if not ok:
						continue
					placed.append(center)
					var w := local_rng.randf_range(7.5, 11.0)
					var dep := local_rng.randf_range(8.0, 11.5)
					var h := local_rng.randf_range(6.0, 11.5)
					var yaw := atan2(dir.x, dir.y) + PI * 0.5
					var col: Color = WALL_COLORS[local_rng.randi() % WALL_COLORS.size()]
					var key := "brick" if local_rng.randf() < 0.18 else "wall"
					if key == "brick":
						col = Color(0.72, 0.48, 0.38)
					add_box(key, Vector3(center.x, h * 0.5, center.y), Vector3(w, h, dep), yaw, col, true)
					add_gable_roof(Vector3(center.x, 0, center.y), Vector2(w, dep), h,
						local_rng.randf_range(1.8, 2.8), yaw, ROOF_COLORS[local_rng.randi() % ROOF_COLORS.size()])
					# Ventanas frontales hacia la calle.
					var basis := Basis(Vector3.UP, yaw)
					var floors := maxi(1, int(h / 3.1))
					for f in range(floors):
						for cx in [-w * 0.28, 0.0, w * 0.28]:
							var local := Vector3(cx, 1.8 + float(f) * 3.1, -dep * 0.5 - 0.07)
							var wp := Vector3(center.x, 0, center.y) + basis * local
							var right := basis * Vector3(0.55, 0, 0)
							add_quad("window", wp - right + Vector3(0, -0.7, 0), wp + right + Vector3(0, -0.7, 0),
								wp + right + Vector3(0, 0.7, 0), wp - right + Vector3(0, 0.7, 0), Color.WHITE, 1.0)
							stats["windows"] += 1
					stats["infill"] += 1
					placed_count += 1
				d += local_rng.randf_range(12.0, 17.0)

func _connecting_roads(towns: Array) -> void:
	# Carreteras de enlace entre distritos (distancias comprimidas, ver README).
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
		_ribbon(pts, 12.5, 0.03, "sidewalk", Color(0.70, 0.67, 0.60), 0.18)
		_ribbon(pts, 9.5, 0.055, "asphalt", Color(0.16, 0.16, 0.17), 0.22)
		road_polylines.append({"pts": pts, "kind": "primary", "name": "Carretera de enlace"})
		for i in range(pts.size() - 1):
			road_segments.append({"a": pts[i], "b": pts[i + 1], "kind": "primary", "name": ""})

func _flush_meshes() -> void:
	for key in buckets.keys():
		var b: Dictionary = buckets[key]
		if (b["v"] as PackedVector3Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = b["v"]
		arrays[Mesh.ARRAY_NORMAL] = b["n"]
		arrays[Mesh.ARRAY_TEX_UV] = b["uv"]
		arrays[Mesh.ARRAY_COLOR] = b["c"]
		arrays[Mesh.ARRAY_INDEX] = b["i"]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = "Mesh_" + key
		mi.mesh = mesh
		mi.material_override = mats[key]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key in ["wall", "brick", "stone", "roof", "industrial"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

func _flush_vegetation() -> void:
	if not tree_transforms.is_empty():
		var trunk_mesh := CylinderMesh.new()
		trunk_mesh.top_radius = 0.16
		trunk_mesh.bottom_radius = 0.28
		trunk_mesh.height = 2.6
		trunk_mesh.radial_segments = 6
		var canopy_mesh := SphereMesh.new()
		canopy_mesh.radius = 2.1
		canopy_mesh.height = 3.4
		canopy_mesh.radial_segments = 10
		canopy_mesh.rings = 6
		for pair in [[trunk_mesh, Color(0.36, 0.26, 0.18), 1.3], [canopy_mesh, Color(0.30, 0.46, 0.24), 3.6]]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = pair[0]
			mm.instance_count = tree_transforms.size()
			for i in range(tree_transforms.size()):
				var t: Transform3D = tree_transforms[i]
				t.origin.y = float(pair[2]) * t.basis.get_scale().y
				mm.set_instance_transform(i, t)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = MaterialsFactory.solid(pair[1], 0.95)
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			vegetation.add_child(mmi)
		stats["trees"] = tree_transforms.size()
	if not lamp_transforms.is_empty():
		var pole := CylinderMesh.new()
		pole.top_radius = 0.07
		pole.bottom_radius = 0.09
		pole.height = 5.6
		pole.radial_segments = 6
		var bulb := SphereMesh.new()
		bulb.radius = 0.28
		bulb.height = 0.56
		bulb.radial_segments = 8
		bulb.rings = 4
		for pair in [[pole, MaterialsFactory.solid(Color(0.20, 0.21, 0.23), 0.6, 0.5), 2.8],
				[bulb, MaterialsFactory.solid(Color(1.0, 0.80, 0.45), 0.4, 0.0, 0.6), 5.7]]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = pair[0]
			mm.instance_count = lamp_transforms.size()
			for i in range(lamp_transforms.size()):
				var t: Transform3D = lamp_transforms[i]
				t.origin.y = float(pair[2])
				mm.set_instance_transform(i, t)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = pair[1]
			add_child(mmi)

func _flush_collision() -> void:
	if collision_faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.name = "BuildingsBody"
	var shape := CollisionShape3D.new()
	var concave := ConcavePolygonShape3D.new()
	concave.set_faces(collision_faces)
	shape.shape = concave
	body.add_child(shape)
	add_child(body)
	print("WorldBuilder: ", stats, " collision_faces=", collision_faces.size() / 3)
