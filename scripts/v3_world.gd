class_name V3World
extends Node3D
## Bloque 2 v3: agua/barca, fiestas y clima/estaciones.
##
## Integración (main.gd, no tocado aquí): crear V3World en el origen,
## add_child(), build(main), fusionar `interactables`, llamar
## update(delta, actor_pos) cada frame y apply_quality() al cambiar calidad.
## Natación: main decide el movimiento; aquí is_in_water()/water_level_at().
## Barca: set_boat_occupied(true) + drive_boat(delta, throttle, steer)
## con throttle/steer en -1..1 (W/S y A/D, p. ej.); boat_pos para cámara/HUD.
##
## Embalse: centro (650, 0, 1150), elipse de radios 230 x 150, al sureste de
## Calanda. Libre: el casco y la plaza (42,126) quedan a >900 m, La Calandina
## está al norte (63,-498), los interiores en z=3300 y los offsets de
## Alcañiz (3000,-2200) / Andorra (-3200,-2000) no se pisan. Sin datos
## personales: solo topónimos públicos y fiestas tradicionales.

const PLAZA := Vector3(42, 0, 126)
const RES_CENTER := Vector3(650, 0, 1150)
const RES_RADII := Vector2(230, 150)
const WATER_Y := 0.55
const RIVER_Y := 0.32
# Junto al extremo del embarcadero (528,1078): antes estaba a 24 m y el
# interactable (radio 4,2 en main) era inalcanzable sin nadar hasta ella.
const BOAT_HOME := Vector3(530, WATER_Y, 1081)
const DOCK_END := Vector3(528, 0.7, 1078)
# Tramos de río/vado (Guadalope estilizado) del embalse hacia el pueblo.
const RIVER_PTS := [Vector3(505, 0, 1040), Vector3(390, 0, 800),
	Vector3(300, 0, 560), Vector3(255, 0, 360), Vector3(235, 0, 230)]
const SPILL_PTS := [Vector3(650, 0, 1305), Vector3(665, 0, 1420),
	Vector3(640, 0, 1560)]

var interactables: Array = []  # {id, label, pos}
var weather: String = "auto"
var season: String = "primavera"
var swim_zone_center: Vector3 = Vector3(650, WATER_Y, 1150)
var boat: Node3D
var boat_pos: Vector3 = BOAT_HOME
var fiesta_active: String = ""

var _main_ref: WeakRef
var _built := false
var _quality := 2
var _time := 0.0
var _rng := RandomNumberGenerator.new()
var _month := 4
var _day := 10
var _last_actor := PLAZA
var _mat_cache: Dictionary = {}
var _mesh_cache: Dictionary = {}

# Barca
var _boat_visual: Node3D
var _oar_l: Node3D
var _oar_r: Node3D
var _boat_yaw := -2.17  # proa alineada con el embarcadero
var _boat_speed := 0.0
var _boat_occupied := false
var _row_phase := 0.0
var _wake_pool: Array = []  # {node, mat, life}
var _wake_timer := 0.0

# Embalse vivo
var _reservoir_root: Node3D
var _ducks: Array = []  # {root, center, radius, speed, phase}
var _fish: Array = []  # {root, ring, ring_mat, t, period, from, to}
var _fog_planes: Array = []
var _waterfall_mat: StandardMaterial3D
var _foam: CPUParticles3D

# Fiestas
var _fiesta_left: Dictionary = {}  # nombre -> segundos restantes
var _rompida_root: Node3D
var _pilar_root: Node3D
var _sananton_root: Node3D
var _navidad_root: Node3D
var _drum_arms: Array = []
var _drums: Array = []
var _rompida_label: Label3D
var _rompida_dust: CPUParticles3D
var _toro: Node3D
var _toro_wheels: Array = []
var _toro_yaw := 0.0
var _fires: Array = []  # {root, cone, cone2, light, particles, base}
var _xmas_mat: StandardMaterial3D
var _verbena_mat: StandardMaterial3D

# Clima / estaciones
var _weather_mode := "despejado"  # modo efectivo (auto resuelto)
var _auto_timer := 0.0
var _rain: CPUParticles3D
var _snow: CPUParticles3D
var _dust: CPUParticles3D
var _puddles: Node3D
var _snow_ground: Node3D
var _clouds: Node3D
var _lightning: DirectionalLight3D
var _bolt_timer := 4.0
var _bolt_flash := 0.0
var _fog_base := 0.00045
var _fog_timer := 0.0
var _peach_mat: StandardMaterial3D
var _peach_canopies: Array = []
var _label_timer := 0.0

# ------------------------------------------------------------------ utilidades

func _main() -> Node:
	if _main_ref == null:
		return null
	var m: Object = _main_ref.get_ref()
	return m as Node

func _main_get(prop: String, fallback: Variant) -> Variant:
	var m := _main()
	if m != null and prop in m:
		var v: Variant = m.get(prop)
		if v != null:
			return v
	return fallback

func _mat(color: Color, rough: float = 0.85, metallic: float = 0.0,
		emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [color.to_html(), rough, metallic, emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := MaterialsFactory.solid(color, rough, metallic, emission)
	_mat_cache[key] = m
	return m

func _box_mesh(size: Vector3) -> BoxMesh:
	var key := "b%s" % size
	if not _mesh_cache.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		_mesh_cache[key] = mesh
	return _mesh_cache[key]

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material,
		yaw: float = 0.0, collide: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _box_mesh(size)
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = yaw
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	if collide:
		_collide_box(parent, size, pos, yaw)
	return mi

func _collide_box(parent: Node3D, size: Vector3, pos: Vector3, yaw: float) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = pos
	body.rotation.y = yaw
	parent.add_child(body)

func _cylinder(parent: Node3D, top_r: float, bottom_r: float, height: float,
		pos: Vector3, mat: Material, collide: bool = false,
		segments: int = 16) -> MeshInstance3D:
	var key := "c%.3f|%.3f|%.3f|%d" % [top_r, bottom_r, height, segments]
	if not _mesh_cache.has(key):
		var mesh := CylinderMesh.new()
		mesh.top_radius = top_r
		mesh.bottom_radius = bottom_r
		mesh.height = height
		mesh.radial_segments = segments
		_mesh_cache[key] = mesh
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh_cache[key]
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

func _sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material,
		scale_v: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var key := "s%.3f" % radius
	if not _mesh_cache.has(key):
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		mesh.radial_segments = 14
		mesh.rings = 9
		_mesh_cache[key] = mesh
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh_cache[key]
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_v
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

func _sign(parent: Node3D, text: String, pos: Vector3, size_px: int = 128,
		color: Color = Color(1, 0.97, 0.88), pixel: float = 0.02) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size_px
	l.pixel_size = pixel * 0.55
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(0.10, 0.07, 0.04, 0.92)
	l.position = pos
	l.visibility_range_end = 420.0
	parent.add_child(l)
	return l

func _interact(id_value: String, label: String, pos: Vector3) -> void:
	interactables.append({"id": id_value, "label": label, "pos": pos})

func _set_interact_pos(id_value: String, pos: Vector3) -> void:
	for entry in interactables:
		if entry.get("id", "") == id_value:
			entry["pos"] = pos
			return

func _particles(parent: Node3D, amount: int, lifetime: float, color: Color,
		mesh: Mesh, direction: Vector3, spread: float, vel_min: float,
		vel_max: float, gravity: Vector3, extents: Vector3,
		scale_min: float = 0.8, scale_max: float = 1.2) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.randomness = 0.65
	p.direction = direction
	p.spread = spread
	p.initial_velocity_min = vel_min
	p.initial_velocity_max = vel_max
	p.gravity = gravity
	p.scale_amount_min = scale_min
	p.scale_amount_max = scale_max
	p.color = color
	if extents != Vector3.ZERO:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = extents
	p.mesh = mesh  # CPUParticles3D: 'mesh', no draw_pass_1 (GPU)
	p.emitting = false
	parent.add_child(p)
	return p

func _particle_mesh(size: Vector3, color: Color, emission: float = 0.0) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	var m := MaterialsFactory.solid(color, 0.9, 0.0, emission)
	if color.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = m
	return mesh

func _multimesh(parent: Node3D, mesh: Mesh, mat: Material,
		transforms: Array, colors: Array = []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		if not colors.is_empty():
			mm.set_instance_color(i, colors[i % colors.size()])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi

func _segment(parent: Node3D, a: Vector3, b: Vector3, width: float, y: float,
		thickness: float, mat: Material) -> MeshInstance3D:
	var mid := (a + b) * 0.5
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	var yaw := atan2(a.x - b.x, a.z - b.z)
	return _box(parent, Vector3(width, thickness, length + width * 0.6),
		Vector3(mid.x, y, mid.z), mat, yaw, false)

# ------------------------------------------------------------------ construcción

func build(main_ref: Node) -> void:
	if _built:
		return
	_built = true
	_rng.seed = 20261217
	if main_ref != null:
		_main_ref = weakref(main_ref)
	_quality = clampi(int(_main_get("quality", 2)), 0, 3)
	var today := Time.get_date_dict_from_system()
	_month = int(today.get("month", 4))
	_day = int(today.get("day", 10))
	_peach_mat = MaterialsFactory.solid(Color(0.45, 0.62, 0.32), 0.95)
	_build_reservoir()
	_build_boat()
	_build_orchard()
	_build_rompida()
	_build_pilar()
	_build_san_anton()
	_build_navidad()
	_build_weather()
	_interact("fiesta_info", "Acción: consultar el calendario de fiestas",
		PLAZA + Vector3(-9, 0, -7))
	set_date(_month, _day)
	if weather == "auto":
		# Sin esto el modo auto era «despejado» fijo los primeros 110 s.
		_pick_auto_weather()
	else:
		_apply_weather(weather)
	apply_quality(_quality)
	_refresh_fiesta_visibility()
	_update_boat_transform(0.0)

func _water_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec4 shallow : source_color = vec4(0.14, 0.42, 0.48, 0.90);
uniform vec4 deep : source_color = vec4(0.03, 0.18, 0.27, 0.95);
void vertex() {
	VERTEX.y += sin(TIME * 1.5 + UV.x * 22.0 + UV.y * 17.0) * 0.012;
}
void fragment() {
	float w = sin(UV.x * 90.0 + TIME * 1.4) * sin(UV.y * 76.0 - TIME * 1.1);
	float edge = smoothstep(0.86, 0.995, length(UV - vec2(0.5)) * 2.0);
	float foam = edge * (0.55 + 0.45 * sin(TIME * 2.2 + UV.x * 60.0));
	ALBEDO = mix(mix(deep.rgb, shallow.rgb, 0.5 + 0.5 * w), vec3(0.92, 0.97, 0.97), foam * 0.7);
	ALPHA = 0.93;
	ROUGHNESS = 0.07;
	METALLIC = 0.05;
	SPECULAR = 0.9;
	NORMAL_MAP = vec3(0.5 + 0.09 * sin(UV.x * 160.0 + TIME * 2.0),
		0.5 + 0.09 * cos(UV.y * 140.0 - TIME * 1.7), 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m

func _ellipse(parent: Node3D, center: Vector3, radii: Vector2, y: float,
		thickness: float, mat: Material, segments: int = 56) -> MeshInstance3D:
	var mi := _cylinder(parent, 1.0, 1.0, thickness, Vector3(center.x, y, center.z),
		mat, false, segments)
	mi.scale = Vector3(radii.x, 1.0, radii.y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

func _build_reservoir() -> void:
	_reservoir_root = Node3D.new()
	_reservoir_root.name = "Embalse"
	add_child(_reservoir_root)
	var root := _reservoir_root
	var dry_grass := _mat(Color(0.55, 0.58, 0.34), 1.0)
	var sand := _mat(Color(0.82, 0.74, 0.56), 1.0)
	var basin := _mat(Color(0.23, 0.30, 0.26), 1.0)
	_ellipse(root, RES_CENTER, RES_RADII + Vector2(58, 48), -0.02, 0.10, dry_grass)
	_ellipse(root, RES_CENTER, RES_RADII + Vector2(26, 22), 0.05, 0.14, sand)
	_ellipse(root, RES_CENTER, RES_RADII + Vector2(4, 4), 0.16, 0.16, basin)
	var water := _ellipse(root, RES_CENTER, RES_RADII, WATER_Y - 0.06, 0.12,
		_water_material(), 64)
	water.name = "AguaEmbalse"
	# Camino de tierra plaza -> embarcadero y río/vados.
	var path_mat := _mat(Color(0.72, 0.64, 0.50), 1.0)
	var path_pts := [PLAZA + Vector3(30, 0, 40), Vector3(190, 0, 430),
		Vector3(335, 0, 705), Vector3(430, 0, 915), Vector3(478, 0, 1042)]
	for i in range(path_pts.size() - 1):
		_segment(root, path_pts[i], path_pts[i + 1], 5.0, 0.04, 0.08, path_mat)
	var river_mat := _mat(Color(0.16, 0.42, 0.48, 0.92), 0.12, 0.05)
	for i in range(RIVER_PTS.size() - 1):
		_segment(root, RIVER_PTS[i], RIVER_PTS[i + 1], 18.0, 0.10, 0.12, sand)
		_segment(root, RIVER_PTS[i], RIVER_PTS[i + 1], 13.0, RIVER_Y - 0.05, 0.10, river_mat)
	for i in range(SPILL_PTS.size() - 1):
		_segment(root, SPILL_PTS[i], SPILL_PTS[i + 1], 16.0, 0.10, 0.12, sand)
		_segment(root, SPILL_PTS[i], SPILL_PTS[i + 1], 11.0, RIVER_Y - 0.05, 0.10, river_mat)
	_build_dam(root)
	_build_dock(root)
	_build_reeds_and_trees(root)
	_build_ducks_fish(root)
	# Niebla baja sobre el agua (amanecer / modo niebla).
	var fog_mat := MaterialsFactory.solid(Color(0.90, 0.94, 0.96, 0.16), 1.0)
	fog_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fog_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fog_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for i in range(5):
		var plane := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(300.0 - float(i) * 32.0, 190.0 - float(i) * 20.0)
		quad.material = fog_mat
		plane.mesh = quad
		plane.rotation.x = -PI * 0.5
		plane.position = RES_CENTER + Vector3(sin(float(i) * 2.1) * 45.0,
			1.1 + float(i) * 0.55, cos(float(i) * 1.7) * 30.0)
		plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		plane.visible = false
		root.add_child(plane)
		_fog_planes.append(plane)
	# Cartel principal junto al embarcadero.
	var post_mat := _mat(Color(0.42, 0.30, 0.18), 0.9)
	_box(root, Vector3(0.28, 3.4, 0.28), Vector3(468, 1.7, 1032), post_mat, 0, true)
	_box(root, Vector3(0.28, 3.4, 0.28), Vector3(478, 1.7, 1032), post_mat, 0, true)
	_box(root, Vector3(11.5, 2.0, 0.25), Vector3(473, 3.4, 1032),
		_mat(Color(0.16, 0.34, 0.38), 0.8), 0, false)
	_sign(root, "EMBALSE DE CALANDA", Vector3(473, 3.45, 1030.5), 150,
		Color(0.92, 0.98, 1.0), 0.030)
	_sign(root, "Barca, pesca y baño · respeta a los patos", Vector3(473, 2.35, 1030.5),
		72, Color(1, 0.95, 0.80), 0.016)
	_interact("v3:embalse_cartel", "Acción: leer el cartel del embalse",
		Vector3(473, 0, 1036))
	_interact("v3:mirador_embalse", "Acción: mirar el embalse desde la orilla",
		Vector3(500, 0, 1028))

func _build_dam(root: Node3D) -> void:
	var concrete := _mat(Color(0.66, 0.65, 0.61), 0.95)
	var concrete_dark := _mat(Color(0.50, 0.50, 0.48), 0.95)
	var rail_mat := _mat(Color(0.30, 0.34, 0.38), 0.5, 0.5)
	# Presa en arco por el borde sur: coronación transitable a y=5.6.
	var steps := 11
	for i in range(steps):
		var t0 := float(i) / float(steps)
		var ang := lerpf(0.32, PI - 0.32, t0)  # 0 = este, PI/2 = sur (+z)
		var p := RES_CENTER + Vector3(cos(ang) * (RES_RADII.x + 7.0), 0,
			sin(ang) * (RES_RADII.y + 7.0))
		var tangent_yaw := atan2(-sin(ang) * RES_RADII.x, cos(ang) * RES_RADII.y) + PI * 0.5
		var seg_len := 52.0
		if i == steps / 2:
			# Aliviadero central: muro más bajo + lámina de agua cayendo.
			_box(root, Vector3(seg_len, 3.6, 7.0), p + Vector3(0, 1.8, 0),
				concrete_dark, tangent_yaw, true)
			_waterfall_mat = MaterialsFactory.solid(
				Color(0.75, 0.92, 0.98, 0.72), 0.15, 0.0, 0.25)
			_waterfall_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_waterfall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			var fall := _box(root, Vector3(16.0, 4.6, 0.35),
				p + Vector3(0, 1.9, 5.2), _waterfall_mat, 0, false)
			fall.rotation.x = 0.28
			fall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var foam := _particles(root, 90, 0.9, Color(0.95, 0.99, 1, 0.85),
				_particle_mesh(Vector3(0.35, 0.35, 0.35), Color(0.95, 0.99, 1, 0.85)),
				Vector3(0, 1, 0.4), 32.0, 1.2, 3.2, Vector3(0, -5.5, 0),
				Vector3(7.0, 0.3, 1.2))
			foam.position = p + Vector3(0, 0.45, 8.5)
			foam.name = "EspumaAliviadero"
			foam.emitting = is_inside_tree()
			_foam = foam
			foam.set_meta("base_amount", 90)
			_sign(root, "ALIVIADERO", p + Vector3(0, 7.6, 0), 96,
				Color(0.85, 0.95, 1), 0.020)
		else:
			_box(root, Vector3(seg_len, 5.6, 8.0), p + Vector3(0, 2.8, 0),
				concrete, tangent_yaw, true)
			_box(root, Vector3(seg_len, 0.35, 9.2), p + Vector3(0, 5.75, 0),
				concrete_dark, tangent_yaw, true)
			var out := Vector3(cos(ang), 0, sin(ang))
			_box(root, Vector3(seg_len, 0.14, 0.14), p + out * 4.2 + Vector3(0, 6.85, 0),
				rail_mat, tangent_yaw, false)
			_box(root, Vector3(seg_len, 0.14, 0.14), p - out * 4.2 + Vector3(0, 6.85, 0),
				rail_mat, tangent_yaw, false)
	# Rampas de acceso en ambos extremos del arco.
	for side in [-1.0, 1.0]:
		var base := RES_CENTER + Vector3(side * (RES_RADII.x + 18.0), 0, 52.0)
		var ramp := _box(root, Vector3(7.0, 0.5, 34.0), base + Vector3(0, 2.7, 10),
			concrete_dark, side * 0.35, true)
		ramp.rotation.x = -0.16
	_sign(root, "PRESA", RES_CENTER + Vector3(-120, 10.5, 128), 120,
		Color(1, 0.95, 0.82), 0.024)
	_interact("v3:presa", "Acción: cruzar la coronación de la presa",
		RES_CENTER + Vector3(-205, 0, 58))

func _build_dock(root: Node3D) -> void:
	var wood := _mat(Color(0.55, 0.40, 0.24), 0.92)
	var wood_dark := _mat(Color(0.40, 0.29, 0.17), 0.95)
	var a := Vector3(478, 0, 1044)
	var b := DOCK_END
	_segment(root, a, b, 3.2, 0.85, 0.22, wood)
	_collide_box(root, Vector3(3.2, 0.3, 62.0), (a + b) * 0.5 + Vector3(0, 0.8, 0),
		atan2(a.x - b.x, a.z - b.z))
	for i in range(7):
		var p := a.lerp(b, float(i) / 6.0)
		var side := Vector3(0.55, 0, -0.83)
		for s in [-1.0, 1.0]:
			_cylinder(root, 0.14, 0.16, 1.7, p + side * s * 1.35 + Vector3(0, 0.1, 0),
				wood_dark, false, 8)
		_box(root, Vector3(3.4, 0.10, 0.55), p + Vector3(0, 0.99, 0), wood_dark,
			atan2(a.x - b.x, a.z - b.z), false)
	# Cajas, red y caña apoyada: rincón de pesca.
	_box(root, Vector3(1.1, 0.8, 1.1), b + Vector3(-1.2, 1.35, -1.4), wood, 0.4, true)
	_cylinder(root, 0.55, 0.42, 0.8, b + Vector3(1.1, 1.35, 0.8),
		_mat(Color(0.25, 0.45, 0.55), 0.7), false, 12)
	var rod := _cylinder(root, 0.025, 0.04, 3.4, b + Vector3(0.7, 1.9, -0.6),
		_mat(Color(0.20, 0.35, 0.30), 0.6), false, 6)
	rod.rotation.z = 0.85
	rod.rotation.x = -0.35
	_sign(root, "EMBARCADERO", Vector3(492, 3.6, 1052), 96,
		Color(1, 0.95, 0.82), 0.020)
	_interact("embarcadero_pesca", "Acción: pescar desde el embarcadero",
		b + Vector3(0, 0, 2.5))

func _build_reeds_and_trees(root: Node3D) -> void:
	# Cañaveral instanciado en la orilla (una sola draw call por malla).
	var reed_mesh := CylinderMesh.new()
	reed_mesh.top_radius = 0.025
	reed_mesh.bottom_radius = 0.055
	reed_mesh.height = 1.9
	reed_mesh.radial_segments = 5
	var head_mesh := CylinderMesh.new()
	head_mesh.top_radius = 0.09
	head_mesh.bottom_radius = 0.09
	head_mesh.height = 0.55
	head_mesh.radial_segments = 6
	var reed_t: Array = []
	var reed_c: Array = []
	var head_t: Array = []
	for i in range(170):
		var ang := _rng.randf() * TAU
		if sin(ang) > 0.55:
			continue  # deja libre la presa del sur
		var rr := _rng.randf_range(0.965, 1.03)
		var p := RES_CENTER + Vector3(cos(ang) * RES_RADII.x * rr, 0.75,
			sin(ang) * RES_RADII.y * rr)
		var basis := Basis(Vector3.RIGHT, _rng.randf_range(-0.09, 0.09)) \
			* Basis(Vector3.UP, _rng.randf() * TAU)
		basis = basis.scaled(Vector3.ONE * _rng.randf_range(0.8, 1.35))
		reed_t.append(Transform3D(basis, p))
		reed_c.append(Color(0.35, 0.52, 0.26).lerp(Color(0.62, 0.66, 0.34),
			_rng.randf()))
		if i % 3 == 0:
			head_t.append(Transform3D(Basis.IDENTITY, p + Vector3(0, 0.95, 0)))
	var reed_mat := MaterialsFactory.solid(Color.WHITE, 0.95)
	reed_mat.vertex_color_use_as_albedo = true
	_multimesh(root, reed_mesh, reed_mat, reed_t, reed_c)
	_multimesh(root, head_mesh, _mat(Color(0.42, 0.28, 0.16), 0.95), head_t)
	# Chopos de ribera.
	var trunk := _mat(Color(0.45, 0.34, 0.22), 0.95)
	var poplar := _mat(Color(0.30, 0.50, 0.27), 0.95)
	for i in range(16):
		var ang := lerpf(-2.9, 0.6, float(i) / 15.0) + _rng.randf_range(-0.06, 0.06)
		var p := RES_CENTER + Vector3(cos(ang) * (RES_RADII.x + 34.0), 0,
			sin(ang) * (RES_RADII.y + 30.0))
		_cylinder(root, 0.28, 0.42, 4.6, p + Vector3(0, 2.3, 0), trunk, true, 8)
		_sphere(root, 2.1, p + Vector3(0, 7.4, 0), poplar, Vector3(0.72, 1.9, 0.72))

func _build_ducks_fish(root: Node3D) -> void:
	var body_mats := [_mat(Color(0.62, 0.52, 0.40), 0.9),
		_mat(Color(0.92, 0.90, 0.86), 0.9), _mat(Color(0.45, 0.40, 0.34), 0.9)]
	var head_mat := _mat(Color(0.16, 0.45, 0.32), 0.8)
	var beak_mat := _mat(Color(0.95, 0.65, 0.18), 0.7)
	for i in range(6):
		var duck := Node3D.new()
		duck.name = "Pato%d" % i
		root.add_child(duck)
		_sphere(duck, 0.42, Vector3.ZERO, body_mats[i % 3], Vector3(0.85, 0.72, 1.25))
		_sphere(duck, 0.24, Vector3(0, 0.34, -0.48), head_mat if i % 2 == 0 else body_mats[i % 3])
		_box(duck, Vector3(0.26, 0.09, 0.34), Vector3(0, 0.30, -0.78), beak_mat)
		_box(duck, Vector3(0.30, 0.08, 0.42), Vector3(0, 0.20, 0.58), body_mats[i % 3])
		_ducks.append({"root": duck,
			# Centro+radio acotados: antes la órbita salía a la orilla/presa.
			"center": RES_CENTER + Vector3(_rng.randf_range(-80, 80), WATER_Y + 0.12,
				_rng.randf_range(-40, 40)),
			"radius": _rng.randf_range(12.0, 34.0),
			"speed": _rng.randf_range(0.05, 0.11) * (1.0 if i % 2 == 0 else -1.0),
			"phase": _rng.randf() * TAU})
	var fish_mat := _mat(Color(0.55, 0.72, 0.78), 0.35, 0.35)
	for i in range(4):
		var fish := Node3D.new()
		root.add_child(fish)
		var body := _sphere(fish, 0.34, Vector3.ZERO, fish_mat, Vector3(0.55, 0.8, 1.7))
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_box(fish, Vector3(0.06, 0.42, 0.34), Vector3(0, 0, 0.62), fish_mat)
		fish.visible = false
		var ring_mat := MaterialsFactory.solid(Color(0.9, 0.97, 1, 0.55), 0.4)
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.85
		torus.outer_radius = 1.0
		torus.rings = 20
		torus.ring_segments = 6
		ring.mesh = torus
		ring.material_override = ring_mat
		ring.rotation.x = PI * 0.5
		ring.visible = false
		root.add_child(ring)
		var from := RES_CENTER + Vector3(_rng.randf_range(-130, 130), WATER_Y,
			_rng.randf_range(-70, 70))
		_fish.append({"root": fish, "ring": ring, "ring_mat": ring_mat,
			"t": -_rng.randf_range(1.0, 7.0), "period": _rng.randf_range(5.0, 11.0),
			"from": from, "to": from + Vector3(_rng.randf_range(-6, 6), 0,
				_rng.randf_range(-6, 6))})

# ------------------------------------------------------------------ barca

func _build_boat() -> void:
	boat = Node3D.new()
	boat.name = "Barca"
	add_child(boat)
	_boat_visual = Node3D.new()
	boat.add_child(_boat_visual)
	var hull := _mat(Color(0.16, 0.45, 0.50), 0.65)
	var hull_dark := _mat(Color(0.11, 0.32, 0.37), 0.7)
	var trim := _mat(Color(0.94, 0.92, 0.86), 0.7)
	var wood := _mat(Color(0.62, 0.47, 0.29), 0.9)
	# Casco: fondo, costados inclinados, proa en cuña y popa plana.
	_box(_boat_visual, Vector3(1.55, 0.28, 4.4), Vector3(0, 0.05, 0.25), hull_dark)
	for s in [-1.0, 1.0]:
		var side := _box(_boat_visual, Vector3(0.16, 0.78, 4.5),
			Vector3(s * 0.86, 0.48, 0.25), hull)
		side.rotation.z = -s * 0.22
		_box(_boat_visual, Vector3(0.22, 0.12, 4.6), Vector3(s * 0.98, 0.88, 0.25), trim)
	var bow := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(1.75, 0.85, 1.5)
	prism.left_to_right = 0.5
	bow.mesh = prism
	bow.material_override = hull
	bow.position = Vector3(0, 0.45, -2.55)
	bow.rotation.y = PI
	_boat_visual.add_child(bow)
	_box(_boat_visual, Vector3(1.72, 0.82, 0.16), Vector3(0, 0.48, 2.48), hull)
	_box(_boat_visual, Vector3(1.86, 0.12, 0.24), Vector3(0, 0.90, 2.48), trim)
	for z in [-1.35, 0.15, 1.55]:
		_box(_boat_visual, Vector3(1.62, 0.12, 0.52), Vector3(0, 0.62, z), wood)
	_cylinder(_boat_visual, 0.34, 0.28, 0.55, Vector3(0.45, 0.55, 2.05),
		_mat(Color(0.78, 0.30, 0.22), 0.7), false, 12)  # cubo
	_sign(_boat_visual, "LA GUADALOPE", Vector3(0, 1.55, 2.4), 64,
		Color(1, 0.96, 0.86), 0.012)
	# Remos con pivote en la borda.
	for s in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.position = Vector3(s * 0.98, 0.92, 0.15)
		_boat_visual.add_child(pivot)
		var shaft := _cylinder(pivot, 0.045, 0.045, 2.7,
			Vector3(s * 1.05, -0.18, 0), wood, false, 7)
		shaft.rotation.z = PI * 0.5 - s * 0.16
		_box(pivot, Vector3(0.85, 0.06, 0.34), Vector3(s * 2.35, -0.42, 0), wood)
		if s < 0.0:
			_oar_l = pivot
		else:
			_oar_r = pivot
	# Estela: pool de quads que se expanden y desvanecen.
	for i in range(22):
		var m := MaterialsFactory.solid(Color(0.92, 0.97, 0.98, 0.0), 0.4)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var quad := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(1.6, 2.6)
		qm.material = m
		quad.mesh = qm
		quad.rotation.x = -PI * 0.5
		quad.visible = false
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(quad)
		_wake_pool.append({"node": quad, "mat": m, "life": 0.0})
	boat_pos = BOAT_HOME
	_interact("barca", "Acción: subir a la barca de remos", BOAT_HOME)

func set_boat_occupied(on: bool) -> void:
	_boat_occupied = on
	if not on:
		_boat_speed = move_toward(_boat_speed, 0.0, 1.5)

func drive_boat(delta: float, throttle: float, steer: float) -> void:
	if boat == null:
		return
	delta = clampf(delta, 0.0, 0.05)  # un tirón no atraviesa la orilla
	throttle = clampf(throttle, -1.0, 1.0)
	steer = clampf(steer, -1.0, 1.0)
	# Inercia: acelera despacio, frena con el agua, gira mejor con arrancada.
	_boat_speed += throttle * 2.6 * delta
	_boat_speed -= _boat_speed * 0.55 * delta
	_boat_speed = clampf(_boat_speed, -2.2, 6.5)
	var grip := clampf(absf(_boat_speed) / 2.5, 0.18, 1.0)
	_boat_yaw += steer * 0.85 * grip * delta * (1.0 if _boat_speed >= 0.0 else -1.0)
	var fwd := Vector3(-sin(_boat_yaw), 0, -cos(_boat_yaw))
	boat_pos += fwd * _boat_speed * delta
	# Límite del embalse: elipse al 93 %; al tocar orilla pierde arrancada.
	var rel := Vector2((boat_pos.x - RES_CENTER.x) / RES_RADII.x,
		(boat_pos.z - RES_CENTER.z) / RES_RADII.y)
	if rel.length() > 0.93:
		rel = rel.normalized() * 0.93
		boat_pos.x = RES_CENTER.x + rel.x * RES_RADII.x
		boat_pos.z = RES_CENTER.z + rel.y * RES_RADII.y
		_boat_speed *= 0.35
	boat_pos.y = WATER_Y
	_row_phase += delta * (2.2 + absf(_boat_speed) * 1.1) \
		* (1.0 if absf(throttle) > 0.05 or absf(_boat_speed) > 0.4 else 0.25)
	_wake_timer -= delta
	if absf(_boat_speed) > 0.8 and _wake_timer <= 0.0:
		_wake_timer = 0.16
		_spawn_wake(boat_pos - fwd * 2.6, _boat_yaw)
	_update_boat_transform(delta)

func _spawn_wake(pos: Vector3, yaw: float) -> void:
	for w in _wake_pool:
		if w["life"] <= 0.0:
			w["life"] = 1.6
			var node: MeshInstance3D = w["node"]
			node.position = Vector3(pos.x, WATER_Y + 0.06, pos.z)  # V3World en el origen
			node.rotation = Vector3(-PI * 0.5, 0, yaw)
			node.scale = Vector3.ONE
			node.visible = true
			return

func _update_boat_transform(_delta: float) -> void:
	if boat == null:
		return
	boat.position = boat_pos
	boat.rotation.y = _boat_yaw
	if _boat_visual != null:
		_boat_visual.position.y = sin(_time * 1.7) * 0.055
		_boat_visual.rotation.z = sin(_time * 1.3 + 0.6) * 0.028 \
			+ clampf(_boat_speed, -2.0, 6.0) * 0.004
		_boat_visual.rotation.x = sin(_time * 1.1) * 0.018 \
			- clampf(_boat_speed, -2.0, 6.0) * 0.008
	var row := sin(_row_phase) * (0.55 if _boat_occupied else 0.10)
	if _oar_l != null:
		_oar_l.rotation.x = row
		_oar_l.rotation.z = 0.12 + cos(_row_phase) * 0.14
	if _oar_r != null:
		_oar_r.rotation.x = row
		_oar_r.rotation.z = -0.12 - cos(_row_phase) * 0.14
	_set_interact_pos("barca", boat_pos)

# ------------------------------------------------------------------ huerta

func _build_orchard() -> void:
	var root := Node3D.new()
	root.name = "HuertaMelocotoneros"
	add_child(root)
	var trunk := _mat(Color(0.44, 0.33, 0.22), 0.95)
	_box(root, Vector3(96, 0.10, 76), Vector3(105, 0.02, 905),
		_mat(Color(0.52, 0.44, 0.30), 1.0), 0.08, false)
	for ix in range(6):
		for iz in range(4):
			var p := Vector3(66.0 + float(ix) * 15.5, 0, 876.0 + float(iz) * 19.0)
			_cylinder(root, 0.20, 0.34, 2.4, p + Vector3(0, 1.2, 0), trunk, true, 8)
			var canopy := _sphere(root, 2.35, p + Vector3(0, 3.6, 0), _peach_mat,
				Vector3(1.15, 0.82, 1.15))
			_peach_canopies.append(canopy)
			if (ix + iz) % 3 == 0:
				_sphere(root, 0.30, p + Vector3(1.3, 3.0, 0.7),
					_mat(Color(0.98, 0.62, 0.30), 0.55))
	_sign(root, "HUERTA DEL MELOCOTÓN", Vector3(105, 6.5, 858), 96,
		Color(1, 0.88, 0.72), 0.020)
	_interact("v3:huerta_melocoton", "Acción: pasear entre melocotoneros",
		Vector3(105, 0, 862))

# ------------------------------------------------------------------ fiestas

func _garland(parent: Node3D, a: Vector3, b: Vector3, sag: float,
		bulb_mat: Material, colors: Array, count: int = 16) -> void:
	var transforms: Array = []
	var cols: Array = []
	for i in range(count + 1):
		var t := float(i) / float(count)
		var p := a.lerp(b, t)
		p.y -= sin(t * PI) * sag
		transforms.append(Transform3D(Basis.IDENTITY, p))
		cols.append(colors[i % colors.size()])
	var mesh := SphereMesh.new()
	mesh.radius = 0.16
	mesh.height = 0.32
	mesh.radial_segments = 8
	mesh.rings = 6
	_multimesh(parent, mesh, bulb_mat, transforms, cols)
	# Cable: segmentos finos siguiendo la catenaria aproximada.
	var cable := _mat(Color(0.16, 0.16, 0.17), 0.8)
	var prev := a
	for i in range(1, 5):
		var t := float(i) / 4.0
		var p := a.lerp(b, t)
		p.y -= sin(t * PI) * sag
		var mid := (prev + p) * 0.5
		var seg := _box(parent, Vector3(0.045, 0.045, prev.distance_to(p)), mid, cable)
		if seg.is_inside_tree():
			seg.look_at_from_position(mid, p, Vector3.UP)
		else:
			seg.rotation.y = atan2(prev.x - p.x, prev.z - p.z)
		prev = p

func _bulb_material() -> StandardMaterial3D:
	var m := MaterialsFactory.solid(Color.WHITE, 0.4, 0.0, 1.4)
	m.vertex_color_use_as_albedo = true
	m.emission = Color(1, 0.9, 0.75)
	return m

func _build_rompida() -> void:
	_rompida_root = Node3D.new()
	_rompida_root.name = "Rompida"
	add_child(_rompida_root)
	var root := _rompida_root
	var purple := _mat(Color(0.38, 0.20, 0.52), 0.9)
	var drum_red := _mat(Color(0.62, 0.18, 0.16), 0.75)
	var drum_skin := _mat(Color(0.93, 0.89, 0.80), 0.85)
	var skin := _mat(Color(0.86, 0.64, 0.48), 0.75)
	# Pancarta entre dos mástiles.
	for s in [-1.0, 1.0]:
		_cylinder(root, 0.14, 0.18, 7.5, PLAZA + Vector3(s * 11.0, 3.75, -13),
			_mat(Color(0.35, 0.35, 0.38), 0.5, 0.5), true, 8)
	_box(root, Vector3(22.5, 2.1, 0.18), PLAZA + Vector3(0, 6.1, -13), purple)
	_sign(root, "LA ROMPIDA DE LA HORA", PLAZA + Vector3(0, 6.15, -12.6), 150,
		Color(1, 0.94, 0.80), 0.028)
	_rompida_label = _sign(root, "VIERNES SANTO · 12:00", PLAZA + Vector3(0, 4.55, -12.6),
		92, Color(1, 0.85, 0.45), 0.020)
	# Círculo de tamborileros con túnica morada mirando al bombo central.
	var center := PLAZA + Vector3(0, 0, 2)
	var bombo := _cylinder(root, 1.05, 1.05, 0.85, center + Vector3(0, 0.95, 0),
		drum_red, true, 20)
	bombo.rotation.x = PI * 0.5
	_cylinder(root, 0.95, 0.95, 0.08, center + Vector3(0, 0.95, -0.46),
		drum_skin, false, 20).rotation.x = PI * 0.5
	_box(root, Vector3(1.7, 0.55, 0.9), center + Vector3(0, 0.28, 0),
		_mat(Color(0.40, 0.30, 0.18), 0.9), 0, true)
	_drums.append(bombo)
	for i in range(10):
		var ang := float(i) / 10.0 * TAU
		var p := center + Vector3(cos(ang) * 8.5, 0, sin(ang) * 8.5)
		var person := Node3D.new()
		person.position = p
		person.rotation.y = atan2(-cos(ang), -sin(ang)) + PI
		root.add_child(person)
		_cylinder(person, 0.34, 0.55, 1.25, Vector3(0, 0.72, 0), purple, false, 12)
		_sphere(person, 0.27, Vector3(0, 1.62, 0), skin)
		_cylinder(person, 0.30, 0.34, 0.42, Vector3(0, 1.92, 0), purple, false, 12)
		var drum := _cylinder(person, 0.46, 0.46, 0.42, Vector3(0, 0.92, -0.52),
			drum_red, false, 16)
		_cylinder(person, 0.42, 0.42, 0.06, Vector3(0, 1.15, -0.52),
			drum_skin, false, 16)
		_drums.append(drum)
		for s in [-1.0, 1.0]:
			var arm := Node3D.new()
			arm.position = Vector3(s * 0.38, 1.32, -0.10)
			person.add_child(arm)
			var limb := _cylinder(arm, 0.09, 0.10, 0.62, Vector3(0, -0.22, -0.16),
				purple, false, 8)
			limb.rotation.x = 0.7
			var stick := _cylinder(arm, 0.025, 0.035, 0.55,
				Vector3(s * 0.10, -0.38, -0.48), _mat(Color(0.80, 0.66, 0.44), 0.8),
				false, 6)
			stick.rotation.x = 1.15
			_drum_arms.append(arm)
	_rompida_dust = _particles(root, 160, 2.6, Color(0.82, 0.74, 0.60, 0.42),
		_particle_mesh(Vector3(0.55, 0.35, 0.55), Color(0.82, 0.74, 0.60, 0.42)),
		Vector3(0, 1, 0), 55.0, 0.5, 1.7, Vector3(0, 0.25, 0),
		Vector3(9.0, 0.4, 9.0), 0.8, 1.8)
	_rompida_dust.position = center + Vector3(0, 0.4, 0)
	_rompida_dust.set_meta("base_amount", 160)
	_interact("rompida_tambor", "Acción: tocar el bombo de la Rompida",
		center + Vector3(0, 0, 3.2))

func _build_pilar() -> void:
	_pilar_root = Node3D.new()
	_pilar_root.name = "Pilar"
	add_child(_pilar_root)
	var root := _pilar_root
	var flag_colors := [Color(0.85, 0.25, 0.22), Color(0.95, 0.78, 0.25),
		Color(0.25, 0.55, 0.80), Color(0.35, 0.70, 0.40), Color(0.92, 0.92, 0.90)]
	# Peñas: mesas, bancos, sombrillas y banderines.
	var wood := _mat(Color(0.62, 0.47, 0.29), 0.9)
	for i in range(4):
		var p := PLAZA + Vector3(-17.0 + float(i % 2) * 7.0, 0, 9.0 + float(i / 2) * 7.0)
		_box(root, Vector3(3.2, 0.16, 1.3), p + Vector3(0, 0.82, 0), wood, 0.2, true)
		_box(root, Vector3(3.2, 0.12, 0.4), p + Vector3(0, 0.45, 1.05), wood, 0.2, false)
		_box(root, Vector3(3.2, 0.12, 0.4), p + Vector3(0, 0.45, -1.05), wood, 0.2, false)
		_cylinder(root, 0.07, 0.07, 2.7, p + Vector3(0, 1.35, 0),
			_mat(Color(0.5, 0.5, 0.52), 0.5, 0.5), false, 7)
		_cylinder(root, 0.12, 2.15, 0.75, p + Vector3(0, 2.85, 0),
			_mat(flag_colors[i % flag_colors.size()], 0.85), false, 12)
		for j in range(3):
			_cylinder(root, 0.09, 0.09, 0.34,
				p + Vector3(-1.1 + float(j) * 1.1, 1.07, 0.25),
				_mat(Color(0.30, 0.55, 0.35), 0.4), false, 8)
	var pole_mat := _mat(Color(0.35, 0.35, 0.38), 0.5, 0.5)
	var corners := [PLAZA + Vector3(-19, 0, -9), PLAZA + Vector3(19, 0, -9),
		PLAZA + Vector3(19, 0, 17), PLAZA + Vector3(-19, 0, 17)]
	for c in corners:
		_cylinder(root, 0.12, 0.15, 6.4, c + Vector3(0, 3.2, 0), pole_mat, true, 8)
	for i in range(4):
		var a: Vector3 = corners[i] + Vector3(0, 6.3, 0)
		var b: Vector3 = corners[(i + 1) % 4] + Vector3(0, 6.3, 0)
		for j in range(1, 9):
			var t := float(j) / 9.0
			var p := a.lerp(b, t)
			p.y -= sin(t * PI) * 1.1
			var flag := _box(root, Vector3(0.62, 0.85, 0.05), p + Vector3(0, -0.45, 0),
				_mat(flag_colors[(i + j) % flag_colors.size()], 0.9),
				atan2(a.x - b.x, a.z - b.z) + PI * 0.5, false)
			flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Verbena: escenario + guirnalda de luces.
	_box(root, Vector3(11, 1.0, 6), PLAZA + Vector3(14, 0.5, -14),
		_mat(Color(0.30, 0.28, 0.34), 0.85), 0, true)
	_box(root, Vector3(11, 4.6, 0.3), PLAZA + Vector3(14, 3.2, -16.8),
		_mat(Color(0.20, 0.18, 0.28), 0.9), 0, false)
	_sign(root, "VERBENA DEL PILAR", PLAZA + Vector3(14, 5.6, -16.4), 110,
		Color(1, 0.82, 0.45), 0.022)
	_verbena_mat = _bulb_material()
	_garland(root, corners[0] + Vector3(0, 6.3, 0), corners[2] + Vector3(0, 6.3, 0),
		1.6, _verbena_mat, flag_colors, 22)
	_garland(root, corners[1] + Vector3(0, 6.3, 0), corners[3] + Vector3(0, 6.3, 0),
		1.6, _verbena_mat, flag_colors, 22)
	_build_toro(root)
	_interact("pilar_toro", "Acción: acercarse al toro de cartón",
		PLAZA + Vector3(16, 0, 10))
	_interact("v3:pena_pilar", "Acción: sentarse con una peña del Pilar",
		PLAZA + Vector3(-14, 0, 12))

func _build_toro(root: Node3D) -> void:
	_toro = Node3D.new()
	_toro.name = "ToroCarton"
	_toro.position = PLAZA + Vector3(16, 0, 10)
	root.add_child(_toro)
	var cardboard := _mat(Color(0.72, 0.55, 0.36), 0.95)
	var dark := _mat(Color(0.30, 0.22, 0.16), 0.9)
	var red := _mat(Color(0.78, 0.20, 0.18), 0.85)
	_sphere(_toro, 0.95, Vector3(0, 1.45, 0.25), cardboard, Vector3(0.92, 0.95, 1.55))
	_box(_toro, Vector3(1.15, 0.28, 2.5), Vector3(0, 2.18, 0.25), red)  # manta
	_sphere(_toro, 0.58, Vector3(0, 1.55, -1.55), cardboard, Vector3(0.95, 1.0, 1.05))
	_box(_toro, Vector3(0.78, 0.55, 0.55), Vector3(0, 1.28, -2.08),
		_mat(Color(0.85, 0.68, 0.60), 0.9))
	for s in [-1.0, 1.0]:
		var horn := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.34
		torus.outer_radius = 0.46
		torus.rings = 14
		torus.ring_segments = 7
		horn.mesh = torus
		horn.material_override = _mat(Color(0.92, 0.88, 0.78), 0.8)
		horn.position = Vector3(s * 0.62, 1.95, -1.55)
		horn.rotation = Vector3(0.4, s * 0.9, s * 0.7)
		_toro.add_child(horn)
		_sphere(_toro, 0.11, Vector3(s * 0.34, 1.72, -2.02),
			_mat(Color(0.08, 0.08, 0.09), 0.4))
		_box(_toro, Vector3(0.42, 0.16, 0.28), Vector3(s * 0.72, 1.62, -1.42), cardboard)
		for z in [-0.85, 1.25]:
			_box(_toro, Vector3(0.30, 0.95, 0.34), Vector3(s * 0.55, 0.62, z), cardboard)
			var wheel := _cylinder(_toro, 0.34, 0.34, 0.16,
				Vector3(s * 0.72, 0.34, z), dark, false, 14)
			wheel.rotation.z = PI * 0.5
			_toro_wheels.append(wheel)
	var tail := _cylinder(_toro, 0.05, 0.08, 1.25, Vector3(0, 1.55, 1.85), dark, false, 7)
	tail.rotation.x = 0.55
	_sign(_toro, "TORO DE CARTÓN", Vector3(0, 3.15, 0), 72,
		Color(1, 0.90, 0.70), 0.014)

func _build_san_anton() -> void:
	_sananton_root = Node3D.new()
	_sananton_root.name = "SanAnton"
	add_child(_sananton_root)
	var root := _sananton_root
	_sign(root, "SAN ANTÓN · HOGUERAS", PLAZA + Vector3(0, 5.2, 24), 110,
		Color(1, 0.78, 0.45), 0.022)
	var spots := [PLAZA + Vector3(0, 0, 21), PLAZA + Vector3(-26, 0, 2),
		PLAZA + Vector3(27, 0, -2)]
	for idx in range(spots.size()):
		var p: Vector3 = spots[idx]
		var fire := Node3D.new()
		fire.position = p
		root.add_child(fire)
		_cylinder(fire, 2.5, 2.8, 0.22, Vector3(0, 0.11, 0),
			_mat(Color(0.24, 0.21, 0.19), 1.0), false, 18)
		for i in range(10):
			var ang := float(i) / 10.0 * TAU
			_sphere(fire, 0.34, Vector3(cos(ang) * 2.45, 0.28, sin(ang) * 2.45),
				_mat(Color(0.52, 0.50, 0.47), 1.0), Vector3(1, 0.75, 1))
		for i in range(7):
			var log := _cylinder(fire, 0.14, 0.17, 2.5, Vector3(0, 0.42, 0),
				_mat(Color(0.38, 0.26, 0.16), 0.95), false, 8)
			log.rotation = Vector3(PI * 0.5 - 0.35, float(i) / 7.0 * TAU, 0)
		var cone := _cylinder(fire, 0.08, 1.25, 3.1, Vector3(0, 1.95, 0),
			MaterialsFactory.solid(Color(0.98, 0.48, 0.10, 0.82), 0.9, 0, 1.8),
			false, 14)
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cone2 := _cylinder(fire, 0.05, 0.72, 2.2, Vector3(0, 1.65, 0),
			MaterialsFactory.solid(Color(1.0, 0.80, 0.28, 0.88), 0.9, 0, 2.2),
			false, 12)
		cone2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sparks := _particles(fire, 70, 1.7, Color(1, 0.72, 0.30, 0.95),
			_particle_mesh(Vector3(0.09, 0.09, 0.09), Color(1, 0.72, 0.30), 1.6),
			Vector3(0, 1, 0), 24.0, 1.6, 3.6, Vector3(0.35, 0.7, 0),
			Vector3(0.8, 0.3, 0.8), 0.7, 1.4)
		sparks.position = Vector3(0, 0.8, 0)
		sparks.set_meta("base_amount", 70)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.58, 0.24)
		light.omni_range = 24.0
		light.light_energy = 0.0
		light.shadow_enabled = false
		light.position = Vector3(0, 2.6, 0)
		fire.add_child(light)
		# Patatas entre las brasas + banco.
		for j in range(5):
			_sphere(fire, 0.20, Vector3(sin(float(j) * 2.4) * 1.35, 0.34,
				cos(float(j) * 2.4) * 1.35), _mat(Color(0.72, 0.58, 0.38), 0.95),
				Vector3(1.25, 0.85, 1))
		_box(fire, Vector3(3.4, 0.16, 0.55), Vector3(0, 0.52, 4.1),
			_mat(Color(0.55, 0.42, 0.27), 0.9), 0, true)
		_fires.append({"root": fire, "cone": cone, "cone2": cone2,
			"light": light, "particles": sparks, "phase": float(idx) * 2.1,
			"out_until": 0.0})
	_interact("san_anton_hoguera", "Acción: asar patatas en la hoguera de San Antón",
		spots[0] + Vector3(0, 0, 4.2))

func _build_navidad() -> void:
	_navidad_root = Node3D.new()
	_navidad_root.name = "Navidad"
	add_child(_navidad_root)
	var root := _navidad_root
	var colors := [Color(0.95, 0.25, 0.22), Color(0.30, 0.75, 0.95),
		Color(0.98, 0.82, 0.28), Color(0.42, 0.90, 0.45), Color(0.90, 0.45, 0.95)]
	_xmas_mat = _bulb_material()
	var pole_mat := _mat(Color(0.35, 0.35, 0.38), 0.5, 0.5)
	var corners := [PLAZA + Vector3(-20, 0, -11), PLAZA + Vector3(20, 0, -11),
		PLAZA + Vector3(20, 0, 19), PLAZA + Vector3(-20, 0, 19)]
	for c in corners:
		_cylinder(root, 0.11, 0.14, 7.2, c + Vector3(0, 3.6, 0), pole_mat, true, 8)
	for i in range(4):
		_garland(root, corners[i] + Vector3(0, 7.1, 0),
			corners[(i + 1) % 4] + Vector3(0, 7.1, 0), 1.35, _xmas_mat, colors, 20)
	_garland(root, corners[0] + Vector3(0, 7.1, 0), corners[2] + Vector3(0, 7.1, 0),
		1.9, _xmas_mat, colors, 24)
	# Árbol con estrella y bolas.
	var tree_pos := PLAZA + Vector3(-13, 0, -4)
	_cylinder(root, 0.34, 0.48, 1.6, tree_pos + Vector3(0, 0.8, 0),
		_mat(Color(0.42, 0.30, 0.18), 0.95), true, 10)
	var green := _mat(Color(0.16, 0.42, 0.24), 0.95)
	for i in range(4):
		var r := 3.1 - float(i) * 0.62
		_cylinder(root, 0.25, r, 2.7, tree_pos + Vector3(0, 2.5 + float(i) * 1.75, 0),
			green, false, 16)
	var bauble_t: Array = []
	var bauble_c: Array = []
	for i in range(42):
		var level := _rng.randf()
		var ang := _rng.randf() * TAU
		var r := lerpf(2.9, 0.55, level)
		bauble_t.append(Transform3D(Basis.IDENTITY, tree_pos + Vector3(
			cos(ang) * r, 1.7 + level * 6.6, sin(ang) * r)))
		bauble_c.append(colors[i % colors.size()])
	var bauble_mesh := SphereMesh.new()
	bauble_mesh.radius = 0.20
	bauble_mesh.height = 0.40
	bauble_mesh.radial_segments = 9
	bauble_mesh.rings = 7
	_multimesh(root, bauble_mesh, _xmas_mat, bauble_t, bauble_c)
	var star_mat := MaterialsFactory.solid(Color(1, 0.86, 0.30), 0.35, 0.2, 2.4)
	var star1 := _box(root, Vector3(1.25, 0.30, 0.14), tree_pos + Vector3(0, 9.55, 0), star_mat)
	var star2 := _box(root, Vector3(0.30, 1.25, 0.14), tree_pos + Vector3(0, 9.55, 0), star_mat)
	star1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	star2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sign(root, "FELIZ NAVIDAD", PLAZA + Vector3(0, 8.6, -11), 120,
		Color(1, 0.90, 0.62), 0.024)
	_interact("v3:arbol_navidad", "Acción: encender el árbol de Navidad",
		tree_pos + Vector3(0, 0, 4.2))

# ------------------------------------------------------------------ clima

func _build_weather() -> void:
	var root := Node3D.new()
	root.name = "Clima"
	add_child(root)
	_rain = _particles(root, 650, 0.85, Color(0.72, 0.84, 0.96, 0.75),
		_particle_mesh(Vector3(0.035, 0.55, 0.035), Color(0.72, 0.84, 0.96, 0.75)),
		Vector3(0.10, -1, 0), 4.0, 15.0, 19.0, Vector3(0, -4, 0),
		Vector3(30, 1.5, 30))
	_rain.local_coords = false
	_rain.set_meta("base_amount", 650)
	_snow = _particles(root, 420, 4.5, Color(0.97, 0.98, 1, 0.95),
		_particle_mesh(Vector3(0.13, 0.13, 0.13), Color(0.97, 0.98, 1, 0.95)),
		Vector3(0.25, -1, 0.1), 26.0, 1.1, 2.0, Vector3(0.25, -0.35, 0),
		Vector3(30, 2, 30), 0.7, 1.5)
	_snow.local_coords = false
	_snow.set_meta("base_amount", 420)
	# Cierzo: polvo arrastrado casi horizontal (dirección NO->SE aprox.).
	_dust = _particles(root, 260, 2.4, Color(0.82, 0.73, 0.56, 0.38),
		_particle_mesh(Vector3(0.65, 0.16, 0.30), Color(0.82, 0.73, 0.56, 0.38)),
		Vector3(1, 0.04, 0.42), 9.0, 8.0, 14.0, Vector3(0, -0.25, 0),
		Vector3(4, 3.2, 26), 0.8, 1.9)
	_dust.local_coords = false
	_dust.set_meta("base_amount", 260)
	# Charcos brillantes en plaza y calles cercanas.
	_puddles = Node3D.new()
	root.add_child(_puddles)
	var puddle_mat := MaterialsFactory.solid(Color(0.42, 0.58, 0.72, 0.78), 0.05, 0.85)
	puddle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in range(14):
		var p := PLAZA + Vector3(_rng.randf_range(-24, 24), 0, _rng.randf_range(-18, 26))
		if i >= 10:
			p = PLAZA + Vector3(_rng.randf_range(-70, 70), 0, _rng.randf_range(30, 60))
		var disc := _cylinder(_puddles, 1.0, 1.0, 0.035, p + Vector3(0, 0.05, 0),
			puddle_mat, false, 18)
		disc.scale = Vector3(_rng.randf_range(1.6, 4.2), 1, _rng.randf_range(1.0, 2.6))
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_puddles.visible = false
	# Manto blanco temporal (discos) al nevar.
	_snow_ground = Node3D.new()
	root.add_child(_snow_ground)
	var snow_mat := MaterialsFactory.solid(Color(0.96, 0.97, 1, 0.92), 0.92)
	snow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in range(16):
		var p := PLAZA + Vector3(_rng.randf_range(-30, 30), 0, _rng.randf_range(-22, 30))
		var disc2 := _cylinder(_snow_ground, 1.0, 1.0, 0.05, p + Vector3(0, 0.06, 0),
			snow_mat, false, 18)
		disc2.scale = Vector3(_rng.randf_range(3.5, 8.0), 1, _rng.randf_range(2.5, 6.0))
		disc2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shore_snow := _ellipse(_snow_ground, RES_CENTER, RES_RADII + Vector2(30, 26),
		0.14, 0.06, snow_mat)
	shore_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snow_ground.visible = false
	# Nubes oscuras de tormenta que siguen al actor.
	_clouds = Node3D.new()
	root.add_child(_clouds)
	var cloud_mat := MaterialsFactory.solid(Color(0.24, 0.26, 0.32, 0.92), 1.0)
	cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for i in range(9):
		_sphere(_clouds, _rng.randf_range(13.0, 24.0),
			Vector3(_rng.randf_range(-70, 70), _rng.randf_range(0, 9),
				_rng.randf_range(-70, 70)), cloud_mat, Vector3(1.5, 0.34, 1.1))
	_clouds.visible = false
	_lightning = DirectionalLight3D.new()
	_lightning.light_color = Color(0.82, 0.88, 1.0)
	_lightning.light_energy = 0.0
	_lightning.shadow_enabled = false
	_lightning.rotation = Vector3(-0.9, 0.6, 0)
	root.add_child(_lightning)
	# Densidad base de niebla del entorno de main, si existe.
	var env_obj: Variant = _main_get("env", null)
	if env_obj is WorldEnvironment and (env_obj as WorldEnvironment).environment != null:
		_fog_base = (env_obj as WorldEnvironment).environment.fog_density

func set_weather(mode: String) -> String:
	var valid := ["auto", "cierzo", "lluvia", "niebla", "nieve", "tormenta", "despejado"]
	if not valid.has(mode):
		return "🌦️ Clima no reconocido: " + mode
	weather = mode
	if mode == "auto":
		_auto_timer = 0.0
		_pick_auto_weather()
		return "🌦️ Clima automático: ahora " + _weather_mode + " (" + season + ")"
	_apply_weather(mode)
	var texts := {
		"cierzo": "🌬️ ¡Cierzo! El polvo cruza la plaza de noroeste a sureste.",
		"lluvia": "🌧️ Lluvia sobre Calanda: charcos en la plaza y niebla en el embalse.",
		"niebla": "🌫️ Niebla baja: el embalse amanece tapado y las calles se acortan.",
		"nieve": "❄️ Nieve en el Bajo Aragón: manto blanco temporal en la plaza.",
		"tormenta": "⛈️ Tormenta lejana: nubes oscuras y relámpagos sobre la huerta.",
		"despejado": "☀️ Despejado: cielo limpio para remar y pasear.",
	}
	return texts[mode]

func _pick_auto_weather() -> void:
	var roll := _rng.randf()
	var mode := "despejado"
	match season:
		"invierno":
			mode = "niebla" if roll < 0.30 else ("nieve" if roll < 0.42
				else ("cierzo" if roll < 0.62 else "despejado"))
		"primavera":
			mode = "lluvia" if roll < 0.28 else ("cierzo" if roll < 0.48
				else ("tormenta" if roll < 0.56 else "despejado"))
		"verano":
			mode = "tormenta" if roll < 0.14 else ("cierzo" if roll < 0.34
				else "despejado")
		"otoño":
			mode = "lluvia" if roll < 0.30 else ("niebla" if roll < 0.48
				else ("cierzo" if roll < 0.68 else "despejado"))
	_apply_weather(mode)

func _apply_weather(mode: String) -> void:
	_weather_mode = mode
	if _rain == null:
		return
	_rain.emitting = is_inside_tree() and mode in ["lluvia", "tormenta"]
	_snow.emitting = is_inside_tree() and mode == "nieve"
	_dust.emitting = is_inside_tree() and mode == "cierzo"
	_puddles.visible = mode in ["lluvia", "tormenta"]
	_snow_ground.visible = mode == "nieve"
	_clouds.visible = mode in ["tormenta", "lluvia"]
	_bolt_timer = _rng.randf_range(2.5, 6.0)
	_apply_fog()

func _apply_fog() -> void:
	var env_obj: Variant = _main_get("env", null)
	if not (env_obj is WorldEnvironment):
		return
	var env := (env_obj as WorldEnvironment).environment
	if env == null:
		return
	var q_factor: float = [1.6, 1.25, 1.0, 0.8][_quality]
	match _weather_mode:
		"niebla":
			env.fog_density = 0.0042 * q_factor
		"lluvia", "tormenta":
			env.fog_density = 0.0016 * q_factor
		"nieve":
			env.fog_density = 0.0022 * q_factor
		"cierzo":
			env.fog_density = 0.0009 * q_factor
		_:
			env.fog_density = _fog_base

# ------------------------------------------------------------------ fechas/fiestas

func set_date(month: int, day: int) -> void:
	_month = clampi(month, 1, 12)
	_day = clampi(day, 1, 31)
	var old_season := season
	if _month in [3, 4, 5]:
		season = "primavera"
	elif _month in [6, 7, 8]:
		season = "verano"
	elif _month in [9, 10, 11]:
		season = "otoño"
	else:
		season = "invierno"
	# Melocotoneros: flor rosa, verde, ocre o copa rala.
	if _peach_mat != null:
		match season:
			"primavera":
				_peach_mat.albedo_color = Color(0.96, 0.62, 0.72)
			"verano":
				_peach_mat.albedo_color = Color(0.36, 0.58, 0.30)
			"otoño":
				_peach_mat.albedo_color = Color(0.86, 0.48, 0.20)
			"invierno":
				_peach_mat.albedo_color = Color(0.48, 0.40, 0.32)
		var canopy_scale := 0.55 if season == "invierno" else 1.0
		for canopy in _peach_canopies:
			(canopy as MeshInstance3D).scale = Vector3(1.15, 0.82, 1.15) * canopy_scale
	if _built and weather == "auto" and season != old_season:
		_pick_auto_weather()  # que no siga nevando al pasar a verano
	_refresh_fiesta_visibility()

func _date_fiesta(fiesta: String) -> bool:
	match fiesta:
		"rompida":
			return _month == 4  # Semana Santa aprox. (fecha variable)
		"pilar":
			return _month == 10 and _day >= 9 and _day <= 13
		"san_anton":
			return _month == 1 and _day >= 16 and _day <= 18
		"navidad":
			return _month == 12 or (_month == 1 and _day <= 6)
	return false

func _fiesta_on(fiesta: String) -> bool:
	return float(_fiesta_left.get(fiesta, 0.0)) > 0.0 or _date_fiesta(fiesta)

func start_fiesta(fiesta_name: String) -> String:
	var valid := ["rompida", "pilar", "san_anton", "navidad"]
	if not valid.has(fiesta_name):
		return "🎉 Fiesta no reconocida: " + fiesta_name
	# Una fiesta manual cada vez: antes se acumulaban rompida+pilar+
	# san_anton+navidad a la vez (props y colisiones solapados en la plaza).
	# Las de fecha (calendario) no se tocan.
	_fiesta_left.clear()
	_fiesta_left[fiesta_name] = 240.0
	fiesta_active = fiesta_name
	if fiesta_name == "san_anton":
		for fire in _fires:
			fire["out_until"] = 0.0  # reencender las apagadas a manguera
	_refresh_fiesta_visibility()
	match fiesta_name:
		"rompida":
			return "🥁 ¡ROMPIDA DE LA HORA! Los bombos rompen en la Plaza de España."
		"pilar":
			return "🐂 ¡Fiestas del Pilar! El toro de cartón busca compañía (sin hacer daño)."
		"san_anton":
			return "🔥 San Antón: hogueras encendidas, patatas a las brasas."
		_:
			return "🎄 Navidad en la plaza: guirnaldas y árbol encendidos."

func fiesta_calendar_text() -> String:
	var lines: Array = []
	lines.append("[b]Calendario de fiestas[/b]  (hoy: %02d/%02d · %s)" % [_day, _month, season])
	lines.append("• [b]San Antón[/b] — 17 de enero: hogueras y patatas asadas.")
	lines.append("• [b]La Rompida de la Hora[/b] — Viernes Santo, 12:00 (en el juego, abril): bombos en la Plaza de España.")
	lines.append("• [b]Fiestas del Pilar[/b] — 12 de octubre: toro de cartón, peñas y verbena.")
	lines.append("• [b]Navidad[/b] — diciembre: guirnaldas de luces y árbol en la plaza.")
	lines.append("Clima actual: [b]%s[/b]%s" % [_weather_mode,
		" (automático)" if weather == "auto" else ""])
	lines.append("Embalse de Calanda: barca, embarcadero de pesca y baño al sureste del pueblo.")
	return "\n".join(lines)

## Apaga hogueras cercanas (manguera de V3Economy la busca por este nombre).
## Devuelve cuántas ha apagado; se reencienden solas a los 45 s si la fiesta
## sigue, o al relanzar San Antón. Antes el respaldo de economía ponía
## light.visible=false y nadie lo restauraba: luz muerta para siempre.
func extinguish_near(pos: Vector3, radius: float) -> int:
	var count := 0
	for fire in _fires:
		if float(fire.get("out_until", 0.0)) > _time:
			continue
		var root := fire["root"] as Node3D
		if root != null and root.global_position.distance_to(pos) <= radius \
				and (fire["cone"] as MeshInstance3D).visible:
			fire["out_until"] = _time + 45.0
			count += 1
	if count > 0:
		_refresh_fiesta_visibility()
	return count

func _refresh_fiesta_visibility() -> void:
	var near_plaza := _last_actor.distance_to(PLAZA) < 750.0
	if _rompida_root != null:
		_rompida_root.visible = near_plaza
	if _pilar_root != null:
		_pilar_root.visible = near_plaza and _fiesta_on("pilar")
	if _sananton_root != null:
		_sananton_root.visible = near_plaza
	if _navidad_root != null:
		_navidad_root.visible = near_plaza and _fiesta_on("navidad")
	if _rompida_dust != null:
		_rompida_dust.emitting = is_inside_tree() and _fiesta_on("rompida") and near_plaza
	for fire in _fires:
		var on: bool = _fiesta_on("san_anton") \
			and float(fire.get("out_until", 0.0)) <= _time
		(fire["cone"] as MeshInstance3D).visible = on
		(fire["cone2"] as MeshInstance3D).visible = on
		(fire["particles"] as CPUParticles3D).emitting = is_inside_tree() and on and near_plaza
		(fire["light"] as OmniLight3D).visible = on
		if not on:
			(fire["light"] as OmniLight3D).light_energy = 0.0

# ------------------------------------------------------------------ agua

func _ellipse_norm(pos: Vector3) -> float:
	var dx := (pos.x - RES_CENTER.x) / RES_RADII.x
	var dz := (pos.z - RES_CENTER.z) / RES_RADII.y
	return sqrt(dx * dx + dz * dz)

func _river_distance(pos: Vector3, pts: Array) -> float:
	var best := 1.0e9
	var p := Vector2(pos.x, pos.z)
	for i in range(pts.size() - 1):
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[i + 1].x, pts[i + 1].z)
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best

func is_in_water(pos: Vector3) -> bool:
	if _ellipse_norm(pos) <= 1.0 and pos.y < WATER_Y + 1.25:
		# Sobre el embarcadero (tablones a y≈0,96) no se nada: sin esta
		# exclusión, andar por el muelle activaba swim_mode en seco.
		if pos.y > 0.72 and _river_distance(pos,
				[Vector3(478, 0, 1044), DOCK_END]) < 2.4:
			return false
		return true
	if pos.y < RIVER_Y + 0.55 and (_river_distance(pos, RIVER_PTS) < 6.5
			or _river_distance(pos, SPILL_PTS) < 5.5):
		return true
	return false

func water_level_at(pos: Vector3) -> float:
	if _ellipse_norm(pos) <= 1.0:
		return WATER_Y
	if _river_distance(pos, RIVER_PTS) < 6.5 or _river_distance(pos, SPILL_PTS) < 5.5:
		return RIVER_Y
	return -10.0  # sin agua: centinela para que main no ajuste la altura

# ------------------------------------------------------------------ calidad

func apply_quality(level: int) -> void:
	_quality = clampi(level, 0, 3)
	# main acaba de fijar la niebla base según calidad: adoptarla como base
	# (antes _fog_base quedaba en el valor de arranque y pisaba la calidad).
	if _weather_mode == "despejado":
		var env_obj: Variant = _main_get("env", null)
		if env_obj is WorldEnvironment \
				and (env_obj as WorldEnvironment).environment != null:
			_fog_base = (env_obj as WorldEnvironment).environment.fog_density
	var factor: float = [0.25, 0.55, 1.0, 1.45][_quality]
	var emitters: Array = [_rain, _snow, _dust, _rompida_dust]
	for fire in _fires:
		emitters.append(fire["particles"])
	if _reservoir_root != null:
		var foam := _reservoir_root.find_child("EspumaAliviadero", true, false)
		if foam != null:
			emitters.append(foam)
	for p in emitters:
		if p is CPUParticles3D:
			var base := int((p as CPUParticles3D).get_meta("base_amount", 100))
			(p as CPUParticles3D).amount = maxi(8, int(float(base) * factor))
	for fire in _fires:
		if _quality == 0:
			(fire["light"] as OmniLight3D).light_energy = 0.0
	_apply_fog()

# ------------------------------------------------------------------ update

func update(delta: float, actor_pos: Vector3) -> void:
	if not _built:
		return
	delta = clampf(delta, 0.0, 0.05)
	_time += delta
	_last_actor = actor_pos
	var time_hours := float(_main_get("time_hours", 10.2))
	# Temporizadores de fiesta.
	var expired := false
	for fiesta in _fiesta_left.keys():
		_fiesta_left[fiesta] = float(_fiesta_left[fiesta]) - delta
		if float(_fiesta_left[fiesta]) <= 0.0:
			_fiesta_left.erase(fiesta)
			expired = true
			if fiesta_active == fiesta:
				fiesta_active = ""
	if expired:
		_refresh_fiesta_visibility()
	# Visibilidad por distancia (barato, cada frame solo flags).
	if _reservoir_root != null:
		_reservoir_root.visible = actor_pos.distance_to(RES_CENTER) < 1250.0
	var near_plaza := actor_pos.distance_to(PLAZA) < 750.0
	if _rompida_root != null and _rompida_root.visible != near_plaza:
		_refresh_fiesta_visibility()
	elif _pilar_root != null and _fiesta_on("pilar") and _pilar_root.visible != near_plaza:
		_refresh_fiesta_visibility()
	# Barca a la deriva suave si nadie rema.
	if not _boat_occupied and absf(_boat_speed) > 0.01:
		drive_boat(delta, 0.0, 0.0)
	else:
		_update_boat_transform(delta)
	for w in _wake_pool:
		if w["life"] > 0.0:
			w["life"] -= delta
			var node: MeshInstance3D = w["node"]
			var k: float = clampf(w["life"] / 1.6, 0.0, 1.0)
			(w["mat"] as StandardMaterial3D).albedo_color.a = 0.42 * k
			node.scale += Vector3(delta * 0.9, delta * 0.9, 0.0)
			if w["life"] <= 0.0:
				node.visible = false
	_update_reservoir_life(delta, time_hours)
	_update_fiestas(delta, actor_pos, time_hours)
	_update_weather(delta, actor_pos)

func _update_reservoir_life(delta: float, time_hours: float) -> void:
	if _reservoir_root == null or not _reservoir_root.visible:
		return
	for duck in _ducks:
		var root: Node3D = duck["root"]
		var ang: float = duck["phase"] + _time * duck["speed"]
		var c: Vector3 = duck["center"]
		var r: float = duck["radius"]
		var p := c + Vector3(cos(ang) * r, sin(_time * 2.1 + duck["phase"]) * 0.07,
			sin(ang) * r * 0.62)
		var tangent := Vector3(-sin(ang), 0, cos(ang) * 0.62) * signf(duck["speed"])
		root.position = p
		root.rotation.y = atan2(-tangent.x, -tangent.z)
		root.rotation.z = sin(_time * 1.8 + duck["phase"]) * 0.06
	for fish in _fish:
		fish["t"] += delta
		var root2: Node3D = fish["root"]
		var ring: MeshInstance3D = fish["ring"]
		if fish["t"] >= fish["period"]:
			fish["t"] = 0.0
			var from := RES_CENTER + Vector3(_rng.randf_range(-140, 140), WATER_Y,
				_rng.randf_range(-78, 78))
			fish["from"] = from
			fish["to"] = from + Vector3(_rng.randf_range(-7, 7), 0,
				_rng.randf_range(-7, 7))
		var t: float = fish["t"]
		if t < 0.85:
			var k := t / 0.85
			var p2: Vector3 = (fish["from"] as Vector3).lerp(fish["to"], k)
			p2.y = WATER_Y + sin(k * PI) * 1.15
			root2.position = p2
			root2.rotation.x = lerpf(-0.9, 0.9, k)
			root2.visible = true
			ring.position = Vector3(p2.x, WATER_Y + 0.07, p2.z)
			ring.scale = Vector3.ONE * (0.5 + k * 1.8)
			(fish["ring_mat"] as StandardMaterial3D).albedo_color.a = 0.55 * (1.0 - k)
			ring.visible = true
		else:
			root2.visible = false
			ring.visible = false
	# Niebla de amanecer sobre el agua (o modo niebla a cualquier hora).
	var dawn := (time_hours > 5.6 and time_hours < 8.6) or _weather_mode == "niebla"
	for i in range(_fog_planes.size()):
		var plane: MeshInstance3D = _fog_planes[i]
		plane.visible = dawn
		if dawn:
			plane.position.x = RES_CENTER.x + sin(_time * 0.05 + float(i) * 2.1) * 55.0

func _update_fiestas(delta: float, actor_pos: Vector3, time_hours: float) -> void:
	var rompida_on := _fiesta_on("rompida")
	if is_inside_tree() and _rompida_dust != null \
			and _rompida_dust.emitting != (rompida_on and actor_pos.distance_to(PLAZA) < 750.0):
		_rompida_dust.emitting = rompida_on and actor_pos.distance_to(PLAZA) < 750.0
	# Baquetas: toque sincronizado si la Rompida está activa; si no, reposo.
	var beat := sin(_time * 7.0) if rompida_on else sin(_time * 1.4) * 0.25
	for arm in _drum_arms:
		(arm as Node3D).rotation.x = -0.55 + beat * (0.62 if rompida_on else 0.35)
	if rompida_on:
		var pulse := 1.0 + maxf(0.0, sin(_time * 7.0)) * 0.045
		for drum in _drums:
			(drum as MeshInstance3D).scale = Vector3(pulse, 1.0, pulse)
	_label_timer -= delta
	if _label_timer <= 0.0 and _rompida_label != null:
		_label_timer = 0.5
		if rompida_on and float(_fiesta_left.get("rompida", 0.0)) > 0.0:
			var left := int(_fiesta_left["rompida"])
			_rompida_label.text = "¡ROMPIENDO! %d:%02d" % [left / 60, left % 60]
		elif rompida_on:
			_rompida_label.text = "¡ROMPIENDO LA HORA!"
		else:
			_rompida_label.text = "VIERNES SANTO · 12:00"
	# Toro de cartón: persigue sin daño y se para a 2.4 m; si no hay fiesta,
	# queda aparcado junto a la verbena.
	if _toro != null:
		var target := PLAZA + Vector3(16, 0, 10)
		var speed := 2.2  # sin fiesta vuelve a su sitio (antes quedaba varado)
		if _fiesta_on("pilar") and actor_pos.distance_to(_toro.position) < 130.0:
			target = actor_pos
			speed = 4.3
		var to := target - _toro.position
		to.y = 0.0
		if to.length() > 2.4 and speed > 0.0:
			var dir := to.normalized()
			_toro.position += dir * speed * delta
			_toro_yaw = lerp_angle(_toro_yaw, atan2(-dir.x, -dir.z), delta * 5.0)
			_toro.position.y = absf(sin(_time * 9.0)) * 0.14
			for wheel in _toro_wheels:
				(wheel as MeshInstance3D).rotate_object_local(Vector3.RIGHT,
					speed * delta / 0.34)
		else:
			_toro.position.y = 0.0
			_toro.rotation.z = sin(_time * 1.6) * 0.02
		_toro.rotation.y = _toro_yaw
		_set_interact_pos("pilar_toro", _toro.position)
	# Hogueras: parpadeo de llama y luz; reencendido tras la manguera.
	var san_on := _fiesta_on("san_anton")
	for fire in _fires:
		if san_on and float(fire.get("out_until", 0.0)) > 0.0 \
				and float(fire["out_until"]) <= _time \
				and not (fire["cone"] as MeshInstance3D).visible:
			fire["out_until"] = 0.0
			_refresh_fiesta_visibility()
		if not san_on or float(fire.get("out_until", 0.0)) > _time:
			continue
		var flick := 0.88 + 0.16 * sin(_time * 11.0 + fire["phase"]) \
			+ 0.08 * sin(_time * 23.0 + fire["phase"] * 2.0)
		(fire["cone"] as MeshInstance3D).scale = Vector3(flick, 0.92 + 0.18 * flick, flick)
		(fire["cone2"] as MeshInstance3D).scale = Vector3(2.0 - flick, flick, 2.0 - flick)
		var near: bool = actor_pos.distance_to((fire["root"] as Node3D).position) < 220.0
		(fire["light"] as OmniLight3D).light_energy = \
			(2.1 * flick if _quality > 0 and near else 0.0)
	# Luces de Navidad / verbena: titileo suave, más visible de noche.
	var night := time_hours < 6.8 or time_hours > 19.0
	if _xmas_mat != null:
		_xmas_mat.emission_energy_multiplier = (2.2 if night else 1.1) \
			+ sin(_time * 3.2) * 0.45
	if _verbena_mat != null:
		_verbena_mat.emission_energy_multiplier = (2.0 if night else 1.0) \
			+ sin(_time * 2.6 + 1.0) * 0.4

func _update_weather(delta: float, actor_pos: Vector3) -> void:
	# En interiores (fila z=3300) no llueve ni nieva sobre el jugador.
	var indoors := actor_pos.z > 3000.0
	if is_inside_tree():
		var want_rain := _weather_mode in ["lluvia", "tormenta"] and not indoors
		if _rain != null and _rain.emitting != want_rain:
			_rain.emitting = want_rain
		if _snow != null and _snow.emitting != (_weather_mode == "nieve" and not indoors):
			_snow.emitting = _weather_mode == "nieve" and not indoors
		if _dust != null and _dust.emitting != (_weather_mode == "cierzo" and not indoors):
			_dust.emitting = _weather_mode == "cierzo" and not indoors
		if _foam != null and not _foam.emitting:
			_foam.emitting = true
	if weather == "auto":
		_auto_timer += delta
		if _auto_timer > 110.0:
			_auto_timer = 0.0
			_pick_auto_weather()
	if _rain != null and _rain.emitting:
		_rain.position = actor_pos + Vector3(-3, 17, 0)
	if _snow != null and _snow.emitting:
		_snow.position = actor_pos + Vector3(-2, 15, 0)
	if _dust != null and _dust.emitting:
		_dust.position = actor_pos + Vector3(-26, 1.6, -11)
	if _clouds != null:
		_clouds.visible = _weather_mode in ["tormenta", "lluvia"] and not indoors
	if _clouds != null and _clouds.visible:
		_clouds.position = Vector3(actor_pos.x, 78.0, actor_pos.z)
		_clouds.rotation.y += delta * 0.008
	# Relámpagos lejanos en tormenta: doble destello breve.
	if _lightning != null:
		if _weather_mode == "tormenta":
			_bolt_timer -= delta
			if _bolt_timer <= 0.0:
				_bolt_timer = _rng.randf_range(3.5, 9.0)
				_bolt_flash = 0.34
		if _bolt_flash > 0.0:
			_bolt_flash -= delta
			var k := clampf(_bolt_flash / 0.34, 0.0, 1.0)
			_lightning.light_energy = 2.6 * k * (0.55 + 0.45 * sin(k * PI * 4.0))
		else:
			_lightning.light_energy = 0.0
	# Reafirma la niebla del clima (main puede resetearla al cambiar calidad).
	_fog_timer -= delta
	if _fog_timer <= 0.0:
		_fog_timer = 1.2
		if _weather_mode != "despejado":
			_apply_fog()

# ------------------------------------------------------------------ smoke

func smoke() -> Dictionary:
	if not _built:
		build(null)
	# Snapshot: el smoke no debe dejar fiesta/barca/clima cambiados.
	var boat_before := boat_pos
	var yaw_before := _boat_yaw
	var speed_before := _boat_speed
	var occupied_before := _boat_occupied
	var fiesta_before := _fiesta_left.duplicate()
	var active_before := fiesta_active
	var weather_before := weather
	var month_before := _month
	var day_before := _day
	var checks := {}
	checks["agua_embalse"] = is_in_water(swim_zone_center + Vector3(0, 0.4, 0))
	checks["agua_rio_vado"] = is_in_water(Vector3(300, 0.5, 560))
	checks["plaza_seca"] = not is_in_water(PLAZA + Vector3(0, 0.5, 0))
	checks["muelle_seco"] = not is_in_water(DOCK_END + Vector3(0, 0.96, 0))
	checks["barca_alcanzable"] = BOAT_HOME.distance_to(DOCK_END) < 4.2
	checks["nivel_agua"] = water_level_at(swim_zone_center) == WATER_Y \
		and water_level_at(PLAZA) < -1.0
	var before := boat_pos
	set_boat_occupied(true)
	for i in range(60):
		drive_boat(0.05, 1.0, 0.15)
	checks["barca_se_mueve"] = boat != null and before.distance_to(boat_pos) > 1.0
	checks["barca_en_embalse"] = _ellipse_norm(boat_pos) <= 0.95
	set_boat_occupied(false)
	var toast := start_fiesta("rompida")
	checks["rompida_activa"] = _fiesta_on("rompida") and toast != "" \
		and _rompida_dust != null and _rompida_dust.emitting
	start_fiesta("pilar")
	checks["fiesta_unica"] = float(_fiesta_left.get("rompida", 0.0)) <= 0.0 \
		and _fiesta_on("pilar")
	start_fiesta("san_anton")
	var fire_pos: Vector3 = (_fires[0]["root"] as Node3D).global_position
	checks["manguera_apaga"] = extinguish_near(fire_pos, 7.0) == 1 \
		and not (_fires[0]["cone"] as MeshInstance3D).visible
	checks["lluvia"] = set_weather("lluvia") != "" and _weather_mode == "lluvia" \
		and _rain.emitting and _puddles.visible
	checks["nieve"] = set_weather("nieve") != "" and _weather_mode == "nieve" \
		and _snow.emitting and _snow_ground.visible
	set_date(4, 10)
	checks["primavera_flor"] = season == "primavera" and _date_fiesta("rompida")
	checks["calendario"] = fiesta_calendar_text().contains("Rompida")
	var ids: Array = []
	for entry in interactables:
		ids.append(entry.get("id", ""))
	checks["interactables"] = ids.has("barca") and ids.has("embarcadero_pesca") \
		and ids.has("rompida_tambor") and ids.has("pilar_toro") \
		and ids.has("san_anton_hoguera") and ids.has("fiesta_info")
	update(0.016, PLAZA)
	checks["update_ok"] = true
	# Restaurar snapshot completo.
	boat_pos = boat_before
	_boat_yaw = yaw_before
	_boat_speed = speed_before
	_boat_occupied = occupied_before
	_fiesta_left = fiesta_before
	fiesta_active = active_before
	for fire in _fires:
		fire["out_until"] = 0.0
	set_date(month_before, day_before)
	set_weather(weather_before)
	_refresh_fiesta_visibility()
	_update_boat_transform(0.0)
	return checks
