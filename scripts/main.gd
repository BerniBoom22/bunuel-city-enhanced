extends Node3D
## Buñuel City: Enhanced Edition — v1 en Godot 4.
## Calanda, Alcañiz y Andorra desde cartografía real de OpenStreetMap
## (© OpenStreetMap contributors, ODbL). Distritos de Alcañiz/Andorra a
## distancia comprimida; ver README para el estado honesto del proyecto.

const CALANDA_OFFSET := Vector2(0, 0)
const ALCANIZ_OFFSET := Vector2(3000, -2200)
const ANDORRA_OFFSET := Vector2(-3200, -2000)
const PLAZA_ESPANA := Vector3(42, 0, 126)
const CALANDINA_ORIGIN := Vector3(63, 0, -498)
const HOUSE_POS := Vector3(-71, 0, 8)

var world: WorldBuilder
var content: ContentBuilder
var player: Player
var sun: DirectionalLight3D
var env: WorldEnvironment
var sky_mat: ProceduralSkyMaterial
var pois: Array = []
var road_segments: Array = []
var road_polylines: Array = []
var street_points: Array = []
var stats: Dictionary = {}
var materials: Dictionary = {}
var interactables: Array = []
var npcs: Array = []
var vehicles: Array = []
var traffic: Array = []
var current_vehicle: GameVehicle = null
var police_vehicle: GameVehicle = null
var rng := RandomNumberGenerator.new()

var money := 120
var health := 100.0
var stars := 0
var time_hours := 10.2
var quality := 2  # 0 Baja, 1 Media, 2 Alta, 3 Ultra
var quality_names := ["Baja", "Media", "Alta", "Ultra"]
var permissions := {}
var permission_labels := {
	"laboratorio": "🔬 Laboratorio del Cristalero",
	"torba": "🍑 Usar la TORBA",
	"calibrado": "🦸 Calibradora con Don Juanito",
	"turno": "📦 Turno de palets",
	"carga": "🚛 Carga en el muelle",
	"vulcapalots": "🍑 Usar la VULCAPALOTS",
}
var cooldowns := {}
var mohamed_done := false
var eyes_taken := 0
var eyes_total := 33
var mission_index := 0
var objective_visible := false
var started := false
var paused_game := false
var dialog_open := false
var music_on := true
var gitano_cooldown := 0.0
var bust_timer := 0.0
var save_timer := 0.0
var lamp_lights: Array = []
var smoke_throttle := 0.0

var missions := [
	{"title": "El ojo de Buñuel", "dest_name": "Centro Buñuel Calanda", "reward": 120,
		"text": "Visita el Centro Buñuel en la Calle Mayor, donde nació el cineasta en 1900."},
	{"title": "El milagro de Pellicer", "dest_name": "Casa Museo Miguel Pellicer", "reward": 120,
		"text": "Pasa por la Casa Museo Miguel Pellicer, el cojo de Calanda del milagro de 1640."},
	{"title": "La Rompida", "dest_name": "Plaza de España", "reward": 100,
		"text": "Vuelve a la Plaza de España, corazón de la Rompida de la Hora."},
	{"title": "Melocotón tardío", "dest_pos": Vector3(63, 0, -440), "reward": 220,
		"text": "Ve a La Calandina y pide permiso a Don Manolito para el turno de melocotón."},
	{"title": "Los Arcos", "dest_name": "Acueducto de Los Arcos", "reward": 180,
		"text": "Acércate al Acueducto de Los Arcos sobre el Guadalope."},
	{"title": "Templo del Pilar", "dest_name": "Templo del Pilar", "reward": 100,
		"text": "Visita el Templo del Pilar junto a los restos del castillo."},
	{"title": "Tres kebabs", "dest_pos": Vector3(2750, 0, -2090), "reward": 200,
		"text": "Viaja a Alcañiz: dicen que tienen tres kebabs. Compruébalo."},
	{"title": "La térmica", "dest_pos": Vector3(-2680, 0, -1380), "reward": 240,
		"text": "Ve a Andorra y visita su central térmica, que aquí sigue en pie."},
	{"title": "Casa", "dest_pos": HOUSE_POS + Vector3(0, 0, 9), "reward": 80,
		"text": "Vuelve a tu casa en la calle de la Virgen del Campo y descansa."},
]

# UI
var hud_layer: CanvasLayer
var hud_label: Label
var prompt_label: Label
var toast_label: Label
var objective_label: Label
var minimap: Minimap
var dialog_panel: PanelContainer
var dialog_title: Label
var dialog_text: Label
var dialog_buttons: VBoxContainer
var pause_panel: PanelContainer
var pause_content: RichTextLabel
var map_panel: PanelContainer
var big_map: Minimap
var start_panel: PanelContainer
var death_overlay: ColorRect
var toast_timer := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	rng.seed = 44570
	_setup_environment()
	world = WorldBuilder.new()
	world.name = "World"
	add_child(world)
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	var result: Dictionary = world.build([
		{"name": "Calanda", "path": "res://data/calanda.json", "offset": CALANDA_OFFSET,
			"infill": true, "infill_cap": 850},
		{"name": "Alcañiz", "path": "res://data/alcaniz.json", "offset": ALCANIZ_OFFSET,
			"infill": false},
		{"name": "Andorra", "path": "res://data/andorra.json", "offset": ANDORRA_OFFSET,
			"infill": true, "infill_cap": 320},
	])
	pois = result["pois"]
	road_segments = result["road_segments"]
	road_polylines = result["road_polylines"]
	street_points = result["street_points"]
	stats = result["stats"]
	materials = result["materials"]
	content = ContentBuilder.new()
	content.name = "Content"
	add_child(content)
	content.process_mode = Node.PROCESS_MODE_PAUSABLE
	var content_result: Dictionary = content.build_all(CALANDINA_ORIGIN, ALCANIZ_OFFSET,
		ANDORRA_OFFSET, HOUSE_POS)
	interactables = content_result["interactables"]
	_place_eyes()
	_spawn_player()
	_spawn_named_npcs(content_result["forklifts"])
	_spawn_pedestrians()
	_spawn_vehicles()
	_spawn_traffic()
	_build_ui()
	_load_save()
	_apply_quality(quality, false)
	_update_hud()
	print("Buñuel City Enhanced v1 listo. Stats OSM: ", stats, " POIs=", pois.size())
	var shot_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			shot_path = arg.trim_prefix("--screenshot=")
	if shot_path != "":
		_take_screenshot(shot_path)
	elif OS.get_cmdline_user_args().has("--smoke-test"):
		_run_smoke_test()
	elif mohamed_done:
		_show_start(false)
	else:
		_show_start(true)

func _setup_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 420.0
	sun.light_energy = 1.25
	add_child(sun)
	env = WorldEnvironment.new()
	var environment := Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.20, 0.42, 0.72)
	sky_mat.sky_horizon_color = Color(0.78, 0.84, 0.90)
	sky_mat.ground_bottom_color = Color(0.36, 0.30, 0.22)
	sky_mat.ground_horizon_color = Color(0.78, 0.72, 0.60)
	sky_mat.sun_angle_max = 18.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.75
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.05
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.78, 0.83, 0.88)
	environment.fog_density = 0.00045
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.ssao_enabled = true
	environment.ssil_enabled = false
	environment.ssr_enabled = false
	env.environment = environment
	add_child(env)
	for i in range(6):
		var omni := OmniLight3D.new()
		omni.light_color = Color(1.0, 0.78, 0.45)
		omni.omni_range = 26.0
		omni.light_energy = 0.0
		omni.shadow_enabled = false
		add_child(omni)
		lamp_lights.append(omni)

func _poi_pos(name_value: String, fallback: Vector3) -> Vector3:
	for poi in pois:
		if poi["name"] == name_value:
			return poi["pos"]
	return fallback

func _place_eyes() -> void:
	var spots: Array = [
		PLAZA_ESPANA + Vector3(6, 0, 4), Vector3(251, 0, 118), Vector3(69, 0, 150),
		Vector3(-19, 0, 188), Vector3(-3, 0, 176), HOUSE_POS + Vector3(4, 0, 8),
		CALANDINA_ORIGIN + Vector3(0, 0, 58), CALANDINA_ORIGIN + Vector3(30, 0, 27),
		CALANDINA_ORIGIN + Vector3(-38, 0, 41), CALANDINA_ORIGIN + Vector3(48, 0, 38),
		Vector3(1283, 0, 784), Vector3(160, 0, 106), Vector3(-71, 0, 26),
		Vector3(20, 0, 124), Vector3(-120, 0, 220), Vector3(320, 0, -80),
		Vector3(-260, 0, -160), Vector3(520, 0, 300), Vector3(-420, 0, 420),
		ALCANIZ_OFFSET + Vector2(-270, 45), ALCANIZ_OFFSET + Vector2(-250, 105),
		ALCANIZ_OFFSET + Vector2(-81, 37), ALCANIZ_OFFSET + Vector2(0, 220),
		ALCANIZ_OFFSET + Vector2(-420, -60),
		ANDORRA_OFFSET + Vector2(-345, 155), ANDORRA_OFFSET + Vector2(-341, 142),
		ANDORRA_OFFSET + Vector2(520, 622), ANDORRA_OFFSET + Vector2(-360, 129),
		ANDORRA_OFFSET + Vector2(-120, 260),
		Vector3(700, 0, -500), Vector3(-650, 0, -350), Vector3(900, 0, 650),
		Vector3(42, 0, -260),
	]
	for spot in spots:
		var p: Vector3
		if spot is Vector2:
			p = Vector3(spot.x, 0, spot.y)
		else:
			p = spot
		content.add_eye(p)
	eyes_total = content.eyes.size()

func _spawn_player() -> void:
	player = Player.new()
	player.name = "Player"
	player.yaw = 0.4
	add_child(player)
	player.global_position = PLAZA_ESPANA + Vector3(0, 1.0, 6)
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.control_enabled = false

func _add_npc(npc: Npc, pos: Vector3, radius: float = 0.0) -> Npc:
	add_child(npc)
	npc.process_mode = Node.PROCESS_MODE_PAUSABLE
	npc.setup_home(pos + Vector3(0, 0.4, 0), radius)
	npcs.append(npc)
	return npc

func _spawn_named_npcs(forklifts: Array) -> void:
	var mohamed := Npc.create("Mohamed", Color(0.20, 0.45, 0.38), Color(0.25, 0.25, 0.30),
		Color(0.55, 0.36, 0.24), Color(0.08, 0.06, 0.05), {"hair_style": "curly"},
		["Amego, ¿tienes un segarro?", "Gracias, amego. Buen barrio este, ¿eh?",
			"Si vas a La Calandina, pide permiso a Don Manolito. ¡Siempre!"])
	_add_npc(mohamed, PLAZA_ESPANA + Vector3(3.2, 0, 3.0), 6.0)
	var manolito := Npc.create("Don Manolito", Color(0.16, 0.20, 0.38), Color(0.20, 0.20, 0.24),
		Color(0.88, 0.66, 0.50), Color(0.30, 0.22, 0.16),
		{"glasses": true, "teeth": true},
		["Soy Don Manolito, encargado supremo de La Calandina. Aquí no se toca nada sin mi permiso."])
	_add_npc(manolito, CALANDINA_ORIGIN + Vector3(0, 0, 58), 0.0)
	manolito.body_root.rotation.y = PI
	var cristalero := Npc.create("El Cristalero", Color(0.93, 0.95, 0.96), Color(0.35, 0.40, 0.48),
		Color(0.86, 0.64, 0.48), Color(0.45, 0.32, 0.20), {"glasses": true, "hi_vis": false},
		["Estoy cristalizando. Con paciencia, la disolución hace el resto.",
			"Cristales minerales, ¿eh? De los de vitrina y examen de química."])
	_add_npc(cristalero, CALANDINA_ORIGIN + Vector3(46, 0, 33), 3.0)
	var sindrome := Npc.create("Don Síndrome", Color(0.95, 0.78, 0.16), Color(0.30, 0.35, 0.55),
		Color(0.87, 0.65, 0.49), Color(0.20, 0.13, 0.08), {"hat": true, "cap_color": Color(0.80, 0.14, 0.14)},
		["Oye, ¿y si los melocotones son en realidad soles pequeños con pelusa?",
			"¿La TORBA es una torre o una tolva? Pregunto para un amigo. Yo soy el amigo.",
			"Si Don Manolito da permiso para pedir permiso, ¿quién da el primer permiso?",
			"¿Un kebab cuenta como ensalada si lleva lechuga? Es para la dieta."])
	var sindrome_npc := _add_npc(sindrome, CALANDINA_ORIGIN + Vector3(12, 0, 24), 26.0)
	sindrome_npc.route = [CALANDINA_ORIGIN + Vector3(12, 0.4, 24), CALANDINA_ORIGIN + Vector3(-30, 0.4, 20),
		CALANDINA_ORIGIN + Vector3(-30, 0.4, 42), CALANDINA_ORIGIN + Vector3(34, 0.4, 42)]
	var juanito := Npc.create("Don Juanito", Color(0.16, 0.32, 0.78), Color(0.78, 0.12, 0.16),
		Color(0.88, 0.66, 0.50), Color(0.12, 0.09, 0.07),
		{"cape": true, "mask": true, "emblem": true},
		["¡Ningún melocotón caerá mientras yo vigile la calibradora!",
			"La VULCAPALOTS vuelca la fruta y yo velo por cada pieza. ¡Es mi superpoder!",
			"Con permiso de Don Manolito, ¡a calibrar! Sin permiso, ni mi capa se mueve."])
	var juanito_npc := _add_npc(juanito, CALANDINA_ORIGIN + Vector3(-30, 0, 40), 2.0)
	juanito_npc.hero_pose = true
	# Conductores sentados en sus carretillas.
	for fork in forklifts:
		var driver_name: String = fork["driver"]
		var is_gitano := driver_name == "Don Gitano"
		var person := CharacterFactory.build_person(
			Color(0.55, 0.30, 0.75) if is_gitano else Color(0.30, 0.55, 0.35),
			Color(0.25, 0.25, 0.30),
			Color(0.72, 0.50, 0.34) if is_gitano else Color(0.87, 0.65, 0.49),
			Color(0.10, 0.08, 0.06),
			{"hat": true, "cap_color": Color(0.95, 0.48, 0.10) if is_gitano else Color(0.20, 0.35, 0.65),
				"hi_vis": true})
		person.position = Vector3(0, 0.72, 0.45)
		person.rotation.y = PI
		person.scale = Vector3(0.92, 0.82, 0.92)
		(fork["root"] as Node3D).add_child(person)
	# Dependientes de kebabs.
	var kebab_names := ["Yusuf", "Emre", "Karim"]
	for i in range(3):
		var pos := Vector3(ALCANIZ_OFFSET.x - 250 + float(i) * 26.0, 0, ALCANIZ_OFFSET.y + 99)
		var dep := Npc.create(kebab_names[i], Color(0.90, 0.88, 0.84), Color(0.25, 0.25, 0.28),
			Color(0.72, 0.50, 0.34), Color(0.10, 0.08, 0.06), {"hair_style": "curly"},
			["¡Tres kebabs tenemos en Alcañiz! El rollo gira, la casa invita a mirar.",
				"Con todo, ¿verdad? Salsa blanca y un poco de picante."])
		_add_npc(dep, pos, 2.5)
	var minero := Npc.create("Guía del Museo Minero", Color(0.35, 0.38, 0.42), Color(0.22, 0.22, 0.26),
		Color(0.86, 0.64, 0.48), Color(0.25, 0.18, 0.12), {"hat": true, "cap_color": Color(0.95, 0.75, 0.15)},
		["Andorra fue minera y térmica. La chimenea se veía desde medio Bajo Aragón."])
	_add_npc(minero, Vector3(ANDORRA_OFFSET.x - 330, 0, ANDORRA_OFFSET.y + 170), 8.0)

func _spawn_pedestrians() -> void:
	if street_points.is_empty():
		return
	var shirts := [Color(0.75, 0.35, 0.30), Color(0.30, 0.50, 0.75), Color(0.35, 0.65, 0.40),
		Color(0.85, 0.70, 0.30), Color(0.60, 0.40, 0.70), Color(0.85, 0.85, 0.82)]
	for i in range(36):
		var center := PLAZA_ESPANA
		var a := Vector3.ZERO
		var b := Vector3.ZERO
		for attempt in range(12):
			a = street_points[rng.randi() % street_points.size()]
			b = street_points[rng.randi() % street_points.size()]
			if a.distance_to(center) < 650.0 and b.distance_to(center) < 650.0 and a.distance_to(b) > 60.0:
				break
		var npc := Npc.create("", shirts[i % shirts.size()], Color(0.28, 0.28, 0.33),
			Color(0.80 + rng.randf() * 0.12, 0.58 + rng.randf() * 0.10, 0.42),
			Color(0.15, 0.11, 0.08), {}, ["Buenas.", "Qué cierzo hace hoy, ¿eh?",
				"Los tambores ya se oyen en la cabeza todo el año."])
		_add_npc(npc, a, 0.0)
		npc.route = [a + Vector3(0, 0.4, 0), b + Vector3(0, 0.4, 0)]
		npc.route_speed = rng.randf_range(1.3, 2.0)

func _spawn_vehicles() -> void:
	var spots := [
		[PLAZA_ESPANA + Vector3(14, 1.2, 18), 0.4, Color(0.75, 0.16, 0.14), "Seat rojo", false],
		[Vector3(180, 1.2, 112), 1.57, Color(0.20, 0.38, 0.72), "Coche azul", false],
		[CALANDINA_ORIGIN + Vector3(-14, 1.2, 58), 3.14, Color(0.90, 0.88, 0.85), "Furgoneta blanca", false],
		[Vector3(-80, 1.2, 34), 0.2, Color(0.25, 0.55, 0.35), "Coche verde", false],
		[Vector3(ALCANIZ_OFFSET.x - 260, 1.2, ALCANIZ_OFFSET.y + 70), 1.2, Color(0.95, 0.65, 0.15), "Coche de Alcañiz", false],
		[Vector3(ANDORRA_OFFSET.x - 330, 1.2, ANDORRA_OFFSET.y + 185), -0.6, Color(0.45, 0.30, 0.65), "Coche de Andorra", false],
		[Vector3(60, 1.2, 170), 2.8, Color(0.92, 0.92, 0.94), "Patrulla", true],
		[Vector3(420, 1.2, 60), 1.57, Color(0.15, 0.15, 0.17), "Coche negro", false],
	]
	for spot in spots:
		var v := GameVehicle.create(spot[2], spot[4], spot[3])
		add_child(v)
		v.global_position = spot[0]
		v.rotation.y = spot[1]
		v.process_mode = Node.PROCESS_MODE_PAUSABLE
		vehicles.append(v)
		if spot[4]:
			police_vehicle = v

func _spawn_traffic() -> void:
	var candidates: Array = []
	for line in road_polylines:
		if line["kind"] in ["residential", "primary", "secondary", "tertiary"] and (line["pts"] as Array).size() >= 3:
			var pts: Array = line["pts"]
			var length := 0.0
			for i in range(pts.size() - 1):
				length += (pts[i] as Vector2).distance_to(pts[i + 1])
			if length > 90.0 and (pts[0] as Vector2).distance_to(Vector2.ZERO) < 1400.0:
				candidates.append(line)
	if candidates.is_empty():
		return
	var colors := [Color(0.80, 0.80, 0.82), Color(0.65, 0.20, 0.18), Color(0.22, 0.40, 0.70),
		Color(0.30, 0.60, 0.38), Color(0.90, 0.70, 0.25)]
	for i in range(mini(14, candidates.size())):
		var line: Dictionary = candidates[rng.randi() % candidates.size()]
		var v := GameVehicle.create(colors[i % colors.size()], false, "Tráfico")
		v.freeze = true
		v.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		add_child(v)
		v.process_mode = Node.PROCESS_MODE_PAUSABLE
		var pts: Array = line["pts"]
		var start: Vector2 = pts[0]
		v.global_position = Vector3(start.x, 0.38, start.y)
		traffic.append({"vehicle": v, "pts": pts, "index": 1, "speed": rng.randf_range(6.0, 10.0),
			"dir": 1})
		vehicles.append(v)

func _style_panel() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.08, 0.09, 0.12, 0.92)
	s.border_color = Color(0.95, 0.72, 0.35)
	s.set_border_width_all(2)
	s.set_corner_radius_all(14)
	s.set_content_margin_all(18)
	return s

func _make_button(text: String, parent: Container) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(280, 44)
	b.add_theme_font_size_override("font_size", 20)
	parent.add_child(b)
	return b

func _build_ui() -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	hud_label = Label.new()
	hud_label.position = Vector2(18, 14)
	hud_label.add_theme_font_size_override("font_size", 24)
	hud_label.add_theme_color_override("font_color", Color.WHITE)
	hud_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	hud_label.add_theme_constant_override("shadow_offset_x", 2)
	hud_label.add_theme_constant_override("shadow_offset_y", 2)
	hud_layer.add_child(hud_label)
	objective_label = Label.new()
	objective_label.position = Vector2(18, 58)
	objective_label.add_theme_font_size_override("font_size", 19)
	objective_label.add_theme_color_override("font_color", Color(1, 0.92, 0.72))
	objective_label.visible = false
	hud_layer.add_child(objective_label)
	prompt_label = Label.new()
	prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.position = Vector2(-320, -92)
	prompt_label.size = Vector2(640, 44)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.add_theme_font_size_override("font_size", 24)
	prompt_label.add_theme_color_override("font_color", Color(1, 0.95, 0.80))
	hud_layer.add_child(prompt_label)
	toast_label = Label.new()
	toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_label.position = Vector2(-460, 84)
	toast_label.size = Vector2(920, 80)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.add_theme_font_size_override("font_size", 25)
	toast_label.add_theme_color_override("font_color", Color.WHITE)
	toast_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	hud_layer.add_child(toast_label)
	minimap = Minimap.new()
	minimap.segments = road_segments
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.position = Vector2(-212, -212)
	minimap.size = Vector2(190, 190)
	hud_layer.add_child(minimap)
	var credit := Label.new()
	credit.text = "Cartografía © OpenStreetMap contributors (ODbL)"
	credit.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	credit.position = Vector2(14, -30)
	credit.add_theme_font_size_override("font_size", 14)
	credit.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	hud_layer.add_child(credit)
	_build_dialog()
	_build_pause()
	_build_map()
	_build_start()
	_build_touch()
	death_overlay = ColorRect.new()
	death_overlay.color = Color(0.45, 0.02, 0.02, 0.88)
	death_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_overlay.visible = false
	var death_label := Label.new()
	death_label.text = "HAS MUERTO"
	death_label.set_anchors_preset(Control.PRESET_CENTER)
	death_label.position = Vector2(-260, -60)
	death_label.size = Vector2(520, 120)
	death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	death_label.add_theme_font_size_override("font_size", 84)
	death_label.add_theme_color_override("font_color", Color(0.95, 0.12, 0.10))
	death_overlay.add_child(death_label)
	hud_layer.add_child(death_overlay)

func _center_panel(width: float, height: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style_panel())
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-width * 0.5, -height * 0.5)
	panel.size = Vector2(width, height)
	panel.visible = false
	hud_layer.add_child(panel)
	return panel

func _build_dialog() -> void:
	dialog_panel = _center_panel(680, 430)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	dialog_panel.add_child(vbox)
	dialog_title = Label.new()
	dialog_title.add_theme_font_size_override("font_size", 32)
	dialog_title.add_theme_color_override("font_color", Color(1, 0.85, 0.50))
	vbox.add_child(dialog_title)
	dialog_text = Label.new()
	dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialog_text.custom_minimum_size = Vector2(620, 130)
	dialog_text.add_theme_font_size_override("font_size", 24)
	vbox.add_child(dialog_text)
	dialog_buttons = VBoxContainer.new()
	dialog_buttons.add_theme_constant_override("separation", 8)
	vbox.add_child(dialog_buttons)

func _build_pause() -> void:
	pause_panel = _center_panel(900, 640)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 18)
	pause_panel.add_child(hbox)
	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 8)
	hbox.add_child(menu)
	var title := Label.new()
	title.text = "BUÑUEL CITY\nEnhanced Edition"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.50))
	menu.add_child(title)
	for entry in [["▶ Continuar", "resume"], ["🎮 Cómo jugar", "controls"], ["🌍 Mundo", "world"],
			["📜 Misiones y ojos", "missions"], ["🎨 Calidad gráfica", "quality"],
			["🔊 Sonido", "sound"], ["© Créditos OSM", "credits"], ["↺ Reiniciar historia", "restart"]]:
		var b := _make_button(entry[0], menu)
		var section: String = entry[1]
		b.pressed.connect(func() -> void: _pause_section(section))
	pause_content = RichTextLabel.new()
	pause_content.custom_minimum_size = Vector2(520, 580)
	pause_content.bbcode_enabled = true
	pause_content.add_theme_font_size_override("normal_font_size", 20)
	hbox.add_child(pause_content)

func _build_map() -> void:
	map_panel = _center_panel(1120, 720)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	map_panel.add_child(hbox)
	big_map = Minimap.new()
	big_map.segments = road_segments
	big_map.custom_minimum_size = Vector2(680, 680)
	big_map.size = Vector2(680, 680)
	big_map.range_m = 4300.0
	big_map.view_yaw = 0.0
	hbox.add_child(big_map)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 7)
	hbox.add_child(side)
	var title := Label.new()
	title.text = "Mapa · teletransporte\npor etiquetas"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.50))
	side.add_child(title)
	var destinations := [
		["📍 Plaza de España (Calanda)", PLAZA_ESPANA + Vector3(0, 1, 6)],
		["🎬 Centro Buñuel", Vector3(251, 1, 132)],
		["🏠 Tu casa · Virgen del Campo", HOUSE_POS + Vector3(0, 1, 9)],
		["🍑 La Calandina · Don Manolito", CALANDINA_ORIGIN + Vector3(0, 1, 62)],
		["🍑 TORBA", CALANDINA_ORIGIN + Vector3(30, 1, 30)],
		["🔬 Laboratorio", CALANDINA_ORIGIN + Vector3(48, 1, 40)],
		["🌯 Alcañiz · kebabs", Vector3(ALCANIZ_OFFSET.x - 224, 1, ALCANIZ_OFFSET.y + 112)],
		["⛏️ Andorra", Vector3(ANDORRA_OFFSET.x - 330, 1, ANDORRA_OFFSET.y + 180)],
		["🏭 Central térmica", Vector3(ANDORRA_OFFSET.x + 520, 1, ANDORRA_OFFSET.y + 632)],
		["🌉 Acueducto de Los Arcos", Vector3(1283, 1, 760)],
	]
	for dest in destinations:
		var b := _make_button(dest[0], side)
		var pos: Vector3 = dest[1]
		b.pressed.connect(func() -> void: _teleport(pos))
	var close_b := _make_button("✖ Cerrar (Tab/M)", side)
	close_b.pressed.connect(func() -> void: _toggle_map(false))

func _build_start() -> void:
	start_panel = _center_panel(760, 640)
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	start_panel.add_child(vbox)
	var logo := TextureRect.new()
	var tex := load("res://assets/logo.svg") as Texture2D
	if tex:
		logo.texture = tex
	logo.custom_minimum_size = Vector2(430, 300)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vbox.add_child(logo)
	var title := Label.new()
	title.text = "BUÑUEL CITY: ENHANCED EDITION"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color(1, 0.85, 0.50))
	vbox.add_child(title)
	var sub := Label.new()
	sub.text = "Calanda real desde OpenStreetMap · Godot 4 · v1\n© OpenStreetMap contributors (ODbL)"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 19)
	vbox.add_child(sub)
	var play := _make_button("▶ Jugar", vbox)
	play.alignment = HORIZONTAL_ALIGNMENT_CENTER
	play.pressed.connect(func() -> void: _start_game())
	var hint := Label.new()
	hint.text = "WASD moverse · ratón cámara (clic para capturar) · E acción · F puñetazo · Tab mapa · Esc pausa"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(hint)

func _build_touch() -> void:
	if not DisplayServer.is_touchscreen_available():
		return
	var specs := [["◀", Vector2(24, -190), Vector2(-1, 0)], ["▶", Vector2(150, -190), Vector2(1, 0)],
		["▲", Vector2(87, -272), Vector2(0, -1)], ["▼", Vector2(87, -112), Vector2(0, 1)]]
	for spec in specs:
		var b := Button.new()
		b.text = spec[0]
		b.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		b.position = spec[1]
		b.size = Vector2(72, 72)
		b.add_theme_font_size_override("font_size", 30)
		var dir: Vector2 = spec[2]
		b.button_down.connect(func() -> void: player.touch_move += dir)
		b.button_up.connect(func() -> void: player.touch_move -= dir)
		hud_layer.add_child(b)
	var action_b := Button.new()
	action_b.text = "✋"
	action_b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	action_b.position = Vector2(-330, -150)
	action_b.size = Vector2(84, 84)
	action_b.add_theme_font_size_override("font_size", 36)
	action_b.pressed.connect(func() -> void: _do_action())
	hud_layer.add_child(action_b)

func _show_start(_first: bool) -> void:
	start_panel.visible = true
	player.control_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _start_game() -> void:
	start_panel.visible = false
	started = true
	player.control_enabled = true
	_start_music()
	if not mohamed_done:
		_mohamed_scene()
	else:
		_toast("Bienvenido a Buñuel City. Tab abre el mapa; Esc, la pausa.")

func _toast(text: String, seconds: float = 4.0) -> void:
	toast_label.text = text
	toast_timer = seconds

func _open_dialog(title: String, text: String, options: Array) -> void:
	dialog_open = true
	player.control_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	dialog_title.text = title
	dialog_text.text = text
	for child in dialog_buttons.get_children():
		child.queue_free()
	for option in options:
		var b := _make_button(option[0], dialog_buttons)
		var callback: Callable = option[1]
		b.pressed.connect(func() -> void:
			_close_dialog()
			callback.call())
	dialog_panel.visible = true

func _close_dialog() -> void:
	dialog_panel.visible = false
	dialog_open = false
	if started and not paused_game:
		player.control_enabled = current_vehicle == null

func _mohamed_scene() -> void:
	_open_dialog("Mohamed", "Un vecino de pelo rizado se te acerca en la Plaza de España.\n\n«Amego, ¿tienes un segarro?»",
		[["Sí, toma uno", func() -> void:
			mohamed_done = true
			_save_game()
			_toast("Le has dado un cigarro. Estás a salvo. 🚬", 5.0)],
		["No", func() -> void: _mohamed_death()]])

func _mohamed_death() -> void:
	death_overlay.visible = true
	player.control_enabled = false
	await get_tree().create_timer(2.2).timeout
	death_overlay.visible = false
	player.global_position = PLAZA_ESPANA + Vector3(0, 1, 6)
	health = 100.0
	_update_hud()
	_mohamed_scene()

func _manolito_dialog() -> void:
	var options: Array = []
	for key in permission_labels.keys():
		var granted: bool = permissions.get(key, false)
		var label: String = ("✅ " if granted else "🔒 ") + permission_labels[key]
		var k: String = key
		options.append([label, func() -> void:
			permissions[k] = true
			_toast("Don Manolito te da permiso: " + permission_labels[k] + " ✅")
			_manilito_reopen()])
	options.append(["Gracias, Don Manolito", func() -> void:
		_toast("«A trabajar. Y con respeto, ¿eh?» — Don Manolito")])
	_open_dialog("Don Manolito · encargado supremo",
		"«Aquí no se toca nada sin mi permiso. ¿Para qué lo pides?»\nLos permisos duran esta visita.",
		options)

func _manilito_reopen() -> void:
	# Reabre el menú para pedir más permisos seguidos.
	await get_tree().process_frame
	_manolito_dialog()

func _require_permission(key: String) -> bool:
	if permissions.get(key, false):
		return true
	_toast("✋ Primero debes pedir permiso a Don Manolito · " + permission_labels.get(key, key), 4.5)
	return false

func _reward(amount: int, text: String) -> void:
	money += amount
	_toast(text + "  (+%d €)" % amount)
	_update_hud()
	_save_game()

func _nearest_interactable() -> Dictionary:
	var pos := _actor_pos()
	var best: Dictionary = {}
	var best_dist := 4.2
	for item in interactables:
		var d: float = pos.distance_to(item["pos"])
		if d < best_dist:
			best_dist = d
			best = item
	for npc in npcs:
		if npc.display_name == "":
			continue
		var d: float = pos.distance_to(npc.global_position)
		if d < best_dist:
			best_dist = d
			best = {"id": "npc:" + npc.display_name, "label": "Acción: hablar con " + npc.display_name,
				"pos": npc.global_position, "npc": npc}
	if current_vehicle == null:
		for v in vehicles:
			if v.freeze:
				continue
			var d: float = pos.distance_to(v.global_position)
			if d < 4.6 and d < best_dist + 0.6:
				best = {"id": "vehicle", "label": "Acción: subir al " + v.display_name,
					"pos": v.global_position, "vehicle": v}
				best_dist = d
	else:
		best = {"id": "exit_vehicle", "label": "Acción: bajar del coche", "pos": pos}
	return best

func _actor_pos() -> Vector3:
	return current_vehicle.global_position if current_vehicle else player.global_position

func _do_action() -> void:
	if not started or dialog_open or paused_game:
		return
	var item := _nearest_interactable()
	if item.is_empty():
		return
	var id_value: String = item["id"]
	if id_value == "vehicle":
		_enter_vehicle(item["vehicle"])
	elif id_value == "exit_vehicle":
		_exit_vehicle()
	elif id_value.begins_with("npc:"):
		_talk_to(item["npc"])
	elif id_value == "torba":
		if _require_permission("torba") and _cooldown_ok("torba", 20.0):
			_reward(25, "La TORBA ruge y traga melocotones como una campeona 🍑")
	elif id_value == "vulcapalots":
		if _require_permission("vulcapalots") and _cooldown_ok("vulcapalots", 25.0):
			_vulca_animation()
			_reward(10, "¡La VULCAPALOTS vuelca la caja en la calibradora! 🍑")
	elif id_value == "laboratorio":
		if _require_permission("laboratorio") and _cooldown_ok("laboratorio", 30.0):
			_reward(40, "Cristal mineral creado con el Cristalero 🔬 ¡A la vitrina!")
	elif id_value == "calibrado":
		if _require_permission("calibrado") and _cooldown_ok("calibrado", 25.0):
			_reward(35, "Don Juanito aprueba el calibrado. ¡Ningún melocotón cayó! 🦸")
	elif id_value == "turno":
		if _require_permission("turno") and _cooldown_ok("turno", 45.0):
			_reward(60, "Turno de palets completado 📦")
	elif id_value == "carga":
		if _require_permission("carga") and _cooldown_ok("carga", 40.0):
			_reward(50, "Camión frigorífico cargado 🚛")
	elif id_value.begins_with("kebab"):
		if money >= 6:
			money -= 6
			health = minf(100.0, health + 45.0)
			_toast("Kebab con todo 🌯 (+45 salud)")
			_update_hud()
		else:
			_toast("No te llega para el kebab (6 €).")
	elif id_value == "casa":
		time_hours = 8.0
		health = 100.0
		_save_game()
		_toast("Duermes en tu casa de la calle Virgen del Campo. Partida guardada 🏠")
		_update_hud()
	elif id_value == "termica":
		_reward(0, "Central térmica de Andorra (1979–2020). Aquí sigue en pie 🏭")

func _cooldown_ok(key: String, seconds: float) -> bool:
	var now := Time.get_ticks_msec() * 0.001
	if cooldowns.get(key, 0.0) > now:
		_toast("Espera un poco antes de repetirlo…")
		return false
	cooldowns[key] = now + seconds
	return true

func _vulca_animation() -> void:
	for item in content.animated:
		if item["kind"] == "vulca":
			var crate: Node3D = item["node"]
			var tween := create_tween()
			tween.tween_property(crate, "rotation:z", -1.15, 0.9).set_trans(Tween.TRANS_QUAD)
			tween.tween_interval(0.5)
			tween.tween_property(crate, "rotation:z", 0.0, 0.9).set_trans(Tween.TRANS_QUAD)

func _talk_to(npc: Npc) -> void:
	if npc.display_name == "Don Manolito":
		_manolito_dialog()
		return
	var line: String = npc.lines[rng.randi() % npc.lines.size()] if not npc.lines.is_empty() else "Buenas."
	_open_dialog(npc.display_name, "«" + line + "»",
		[["Vale", func() -> void: pass]])

func _enter_vehicle(v: GameVehicle) -> void:
	current_vehicle = v
	v.occupied = true
	v.freeze = false
	player.visible = false
	player.set_collision_enabled(false)
	player.control_enabled = false
	player.set_physics_process(false)
	if v.is_police:
		v.siren_on = true
		_add_stars(2, "¡Has robado la patrulla!")
	_toast("Conduciendo: " + v.display_name + " · WASD + espacio derrape · E bajar")
	_update_hud()

func _exit_vehicle() -> void:
	if current_vehicle == null:
		return
	var side := current_vehicle.global_transform.basis.x
	player.global_position = current_vehicle.global_position + side * 2.4 + Vector3(0, 1.0, 0)
	player.yaw = current_vehicle.rotation.y + PI
	current_vehicle.stop()
	current_vehicle.occupied = false
	current_vehicle = null
	player.visible = true
	player.set_collision_enabled(true)
	player.set_physics_process(true)
	player.control_enabled = true
	_update_hud()

func _add_stars(amount: int, reason: String) -> void:
	stars = clampi(stars + amount, 0, 5)
	_toast(reason + "  " + "★".repeat(stars))
	_update_hud()

func _punch() -> void:
	if current_vehicle or dialog_open or not started:
		return
	var pos := player.global_position
	for npc in npcs:
		if pos.distance_to(npc.global_position) < 2.4:
			npc.global_position += (npc.global_position - pos).normalized() * 1.6 + Vector3(0, 0.6, 0)
			_add_stars(1, "¡Puñetazo! La Guardia Civil ha sido avisada")
			return
	_toast("Puñetazo al aire 👊")

func _teleport(pos: Vector3) -> void:
	_toggle_map(false)
	if current_vehicle:
		current_vehicle.global_position = pos + Vector3(0, 1.2, 0)
		current_vehicle.linear_velocity = Vector3.ZERO
		current_vehicle.angular_velocity = Vector3.ZERO
	else:
		player.global_position = pos
		player.velocity = Vector3.ZERO
	_toast("📍 Teletransporte por etiqueta")

func _toggle_map(open: bool) -> void:
	map_panel.visible = open
	if open:
		big_map.player_pos = _actor_pos()
		big_map.markers = [{"pos": _mission_dest(), "color": Color(1, 0.85, 0.3)}]
		big_map.refresh()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif started and not paused_game and not dialog_open:
		pass

func _mission_dest() -> Vector3:
	if mission_index >= missions.size():
		return PLAZA_ESPANA
	var m: Dictionary = missions[mission_index]
	if m.has("dest_pos"):
		return m["dest_pos"]
	return _poi_pos(m.get("dest_name", ""), PLAZA_ESPANA)

func _check_mission() -> void:
	if mission_index >= missions.size():
		return
	if _actor_pos().distance_to(_mission_dest()) < 14.0:
		var m: Dictionary = missions[mission_index]
		mission_index += 1
		_reward(int(m["reward"]), "📜 Misión completada: " + m["title"])
		if mission_index < missions.size():
			_toast("Nuevo objetivo (J para verlo): " + missions[mission_index]["title"], 5.0)
		_update_hud()

func _check_eyes() -> void:
	var pos := _actor_pos()
	for eye in content.eyes:
		if eye["taken"]:
			continue
		if pos.distance_to(eye["pos"]) < 2.6:
			eye["taken"] = true
			(eye["node"] as Node3D).visible = false
			eyes_taken += 1
			_toast("👁️ Ojo de Buñuel %d/%d" % [eyes_taken, eyes_total])
			if eyes_taken >= eyes_total:
				_reward(500, "¡Todos los ojos de Buñuel! El pueblo te mira…")
			_update_hud()
			_save_game()

func _update_hud() -> void:
	var hh := int(time_hours) % 24
	var mm := int((time_hours - floorf(time_hours)) * 60.0)
	hud_label.text = "Salud %d   %d €   %s   %02d:%02d   Ojos %d/%d" % [
		int(health), money, "★".repeat(stars) if stars > 0 else "☆", hh, mm, eyes_taken, eyes_total]
	if mission_index < missions.size():
		var m: Dictionary = missions[mission_index]
		objective_label.text = "📜 " + m["title"] + ": " + m["text"]
	else:
		objective_label.text = "📜 Todas las misiones completadas. Mundo libre."
	objective_label.visible = objective_visible and started

func _pause_section(section: String) -> void:
	match section:
		"resume":
			_toggle_pause(false)
		"controls":
			pause_content.text = "[b]Cómo jugar[/b]\n\nWASD / flechas: moverse y conducir\nRatón: cámara (clic en el juego para capturar, Esc libera)\nShift: correr · Espacio: saltar / derrapar\n[b]E[/b]: acción contextual (hablar, subir al coche, máquinas)\n[b]F[/b]: puñetazo · [b]G[/b]: sirena en la patrulla\n[b]Tab o M[/b]: mapa y teletransporte por etiquetas\n[b]J[/b]: mostrar/ocultar objetivo · [b]Música[/b]: tecla N\nEsc: pausa\n\nEl mundo es libre: las misiones son secundarias y sin prisas."
		"world":
			pause_content.text = "[b]El mundo[/b]\n\n[b]Calanda[/b] con calles, edificios, ríos y huerta reales de OpenStreetMap (%d edificios OSM, %d vías). Como OSM apenas mapea viviendas aquí, el casco se completa con casas procedurales junto a las calles reales.\n\n[b]Alcañiz[/b] (NE) y [b]Andorra[/b] (NO) son distritos OSM reales a distancia comprimida, unidos por carretera. En Alcañiz hay 3 kebabs; en Andorra, la central térmica como complejo visitable.\n\n[b]La Calandina[/b] está junto a su nodo real en OSM, con Don Manolito, la TORBA, el laboratorio, la VULCAPALOTS y su plantilla." % [int(stats.get("buildings", 0)), int(stats.get("roads", 0))]
		"missions":
			var text := "[b]Misiones y coleccionables[/b]\n\n👁️ Ojos de Buñuel: %d/%d\n\n" % [eyes_taken, eyes_total]
			for i in range(missions.size()):
				var mark := "✅" if i < mission_index else ("▶" if i == mission_index else "·")
				text += "%s %s (+%d €)\n" % [mark, missions[i]["title"], int(missions[i]["reward"])]
			pause_content.text = text
		"quality":
			pause_content.text = "[b]Calidad gráfica[/b]\n\nActual: [b]%s[/b]\n\nPulsa 1/2/3/4 o los botones de abajo en el menú…\n\nBaja: escala 0.65, sin SSAO/glow, sombras cortas\nMedia: escala 0.85, glow suave\nAlta: escala 1.0, SSAO + glow, sombras 420 m\nUltra: escala 1.15, SSAO/SSR, sombras 650 m, MSAA x4" % quality_names[quality]
			# Botones de calidad reutilizando el diálogo no; teclas 1-4 documentadas.
		"sound":
			music_on = not music_on
			pause_content.text = "[b]Sonido[/b]\n\nMúsica procedural de guitarra: [b]%s[/b]\n\nVuelve a pulsar esta sección o la tecla N para cambiarla." % ("activada" if music_on else "silenciada")
			_apply_music()
		"credits":
			pause_content.text = "[b]Créditos y licencias[/b]\n\nCartografía: © OpenStreetMap contributors, licencia ODbL 1.0 (openstreetmap.org/copyright). Datos descargados de Overpass API y de la API de OpenStreetMap el 2026-12-16 y guardados en data/.\n\nMotor: Godot 4 (MIT). Juego original sin assets de terceros: modelos, materiales, música y logo generados por código.\n\nPersonajes y lugares de ficción conviven con la cartografía real; la casa del jugador es anónima."
		"restart":
			mission_index = 0
			money = 120
			health = 100.0
			stars = 0
			eyes_taken = 0
			for eye in content.eyes:
				eye["taken"] = false
				(eye["node"] as Node3D).visible = true
			mohamed_done = false
			permissions.clear()
			_toggle_pause(false)
			player.global_position = PLAZA_ESPANA + Vector3(0, 1, 6)
			_update_hud()
			_save_game()
			_mohamed_scene()

func _toggle_pause(open: bool) -> void:
	paused_game = open
	pause_panel.visible = open
	get_tree().paused = open
	if open:
		_pause_section("controls")
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _apply_quality(level: int, announce: bool = true) -> void:
	quality = clampi(level, 0, 3)
	var scales := [0.65, 0.85, 1.0, 1.15]
	var shadow_dist := [180.0, 300.0, 420.0, 650.0]
	get_viewport().scaling_3d_scale = scales[quality]
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X][quality]
	sun.directional_shadow_max_distance = shadow_dist[quality]
	sun.shadow_enabled = quality > 0
	var environment := env.environment
	environment.ssao_enabled = quality >= 2
	environment.ssr_enabled = quality >= 3 and ProjectSettings.get_setting("rendering/renderer/rendering_method") == "forward_plus" and RenderingServer.get_current_rendering_method() == "forward_plus"
	environment.glow_enabled = quality >= 1
	environment.fog_density = [0.0009, 0.0006, 0.00045, 0.00032][quality]
	if player and player.camera:
		player.camera.far = [1400.0, 1900.0, 2600.0, 3400.0][quality]
	if world and world.vegetation:
		world.vegetation.visible = quality > 0
	if announce:
		_toast("🎨 Calidad gráfica: " + quality_names[quality])
	_save_game()

func _save_game() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "money", money)
	cfg.set_value("game", "health", health)
	cfg.set_value("game", "mission_index", mission_index)
	cfg.set_value("game", "eyes_taken", eyes_taken)
	cfg.set_value("game", "mohamed_done", mohamed_done)
	cfg.set_value("game", "quality", quality)
	cfg.set_value("game", "music_on", music_on)
	cfg.set_value("game", "player_pos", player.global_position if player else PLAZA_ESPANA)
	cfg.save("user://bunuel_city_enhanced.cfg")

func _load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://bunuel_city_enhanced.cfg") != OK:
		return
	money = int(cfg.get_value("game", "money", money))
	health = float(cfg.get_value("game", "health", health))
	mission_index = int(cfg.get_value("game", "mission_index", 0))
	mohamed_done = bool(cfg.get_value("game", "mohamed_done", false))
	quality = int(cfg.get_value("game", "quality", 2))
	music_on = bool(cfg.get_value("game", "music_on", true))
	var saved_eyes := int(cfg.get_value("game", "eyes_taken", 0))
	eyes_taken = mini(saved_eyes, content.eyes.size())
	for i in range(eyes_taken):
		content.eyes[i]["taken"] = true
		(content.eyes[i]["node"] as Node3D).visible = false
	var pos: Vector3 = cfg.get_value("game", "player_pos", PLAZA_ESPANA + Vector3(0, 1, 6))
	if pos.length() < 6000.0:
		player.global_position = pos + Vector3(0, 0.5, 0)

var music_player: AudioStreamPlayer

func _start_music() -> void:
	if music_player != null:
		_apply_music()
		return
	# Guitarra española procedural: cadencia andaluza Am–G–F–E sintetizada.
	var sample_rate := 22050
	var seconds := 11.4
	var frames := int(sample_rate * seconds)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var chords := [[220.0, 261.6, 329.6], [196.0, 246.9, 293.7], [174.6, 220.0, 261.6], [164.8, 207.7, 246.9]]
	for i in range(frames):
		var t := float(i) / sample_rate
		var chord: Array = chords[int(t / 2.85) % 4]
		var local_t := fmod(t, 2.85)
		var value := 0.0
		for n in range(3):
			var note_t := local_t - float(n) * 0.32
			if note_t > 0.0:
				var freq: float = chord[n] * 2.0
				value += sin(TAU * freq * note_t) * exp(-note_t * 2.6) * 0.16
				value += sin(TAU * freq * 2.0 * note_t) * exp(-note_t * 4.5) * 0.05
		value += sin(TAU * chord[0] * 0.5 * t) * 0.05
		var sample := clampi(int(value * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, sample)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = frames
	music_player = AudioStreamPlayer.new()
	music_player.stream = stream
	music_player.volume_db = -14.0
	add_child(music_player)
	_apply_music()

func _apply_music() -> void:
	if music_player == null:
		return
	if music_on and not music_player.playing:
		music_player.play()
	elif not music_on and music_player.playing:
		music_player.stop()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if started and not dialog_open and not paused_game and not map_panel.visible \
				and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				if map_panel.visible:
					_toggle_map(false)
				elif started and not dialog_open:
					_toggle_pause(not paused_game)
			KEY_TAB, KEY_M:
				if started and not dialog_open and not paused_game:
					_toggle_map(not map_panel.visible)
			KEY_E:
				_do_action()
			KEY_F:
				_punch()
			KEY_J:
				objective_visible = not objective_visible
				_update_hud()
			KEY_N:
				music_on = not music_on
				_apply_music()
				_toast("🔊 Música " + ("activada" if music_on else "silenciada"))
			KEY_G:
				if current_vehicle and current_vehicle.is_police:
					current_vehicle.siren_on = not current_vehicle.siren_on
			KEY_1: _apply_quality(0)
			KEY_2: _apply_quality(1)
			KEY_3: _apply_quality(2)
			KEY_4: _apply_quality(3)
			KEY_H:
				if current_vehicle:
					_toast("📯 ¡Piiip!")

func _process(delta: float) -> void:
	if paused_game:
		return
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0:
			toast_label.text = ""
	if not started:
		_update_sky(delta)
		return
	time_hours = fmod(time_hours + delta / 90.0, 24.0)
	_update_sky(delta)
	_update_traffic(delta)
	_update_police(delta)
	_check_mission()
	_check_eyes()
	gitano_cooldown = maxf(0.0, gitano_cooldown - delta)
	for fork in content.forklifts:
		if fork["driver"] == "Don Gitano" and gitano_cooldown <= 0.0:
			if _actor_pos().distance_to((fork["root"] as Node3D).global_position) < 7.0:
				_toast("🎃 Don Gitano: «¡Mañana es Halloween, mi día favorito del año!»", 4.5)
				gitano_cooldown = 25.0
	var item := _nearest_interactable()
	prompt_label.text = ("[E] " + item["label"]) if not item.is_empty() and not dialog_open else ""
	minimap.player_pos = _actor_pos()
	minimap.view_yaw = player.camera_yaw() if current_vehicle == null else current_vehicle.rotation.y + PI
	minimap.markers = [{"pos": _mission_dest(), "color": Color(1, 0.85, 0.3)}]
	minimap.refresh()
	save_timer += delta
	if save_timer > 20.0:
		save_timer = 0.0
		_save_game()
		_update_hud()

func _physics_process(delta: float) -> void:
	if current_vehicle and started and not dialog_open and not paused_game:
		var throttle := 0.0
		var steer := 0.0
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			throttle += 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			throttle -= 1.0
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			steer += 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			steer -= 1.0
		if smoke_throttle != 0.0:
			throttle = smoke_throttle
			steer = 0.12
		current_vehicle.drive(delta, throttle, steer, Input.is_physical_key_pressed(KEY_SPACE))
		# La cámara del jugador sigue al coche.
		player.global_position = current_vehicle.global_position + Vector3(0, 0.6, 0)
		player.yaw = lerp_angle(player.yaw, current_vehicle.rotation.y + PI, delta * 2.2)
		player._update_camera_rotation()

func _update_sky(_delta: float) -> void:
	var sun_angle := (time_hours - 6.0) / 12.0 * PI
	var elevation := sin(sun_angle)
	sun.rotation = Vector3(-maxf(elevation, -0.25) * 1.15, -0.65, 0)
	sun.light_energy = clampf(elevation * 1.45, 0.04, 1.3)
	sun.light_color = Color(1.0, lerpf(0.55, 0.96, clampf(elevation, 0.0, 1.0)),
		lerpf(0.32, 0.90, clampf(elevation, 0.0, 1.0)))
	var day := clampf(elevation * 1.6 + 0.25, 0.0, 1.0)
	sky_mat.sky_top_color = Color(0.03, 0.05, 0.14).lerp(Color(0.20, 0.42, 0.72), day)
	sky_mat.sky_horizon_color = Color(0.10, 0.10, 0.18).lerp(Color(0.78, 0.84, 0.90), day)
	if elevation > -0.08 and elevation < 0.30:
		sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(Color(0.98, 0.55, 0.28), 0.55)
	env.environment.ambient_light_energy = lerpf(0.22, 0.78, day)
	env.environment.fog_light_color = sky_mat.sky_horizon_color
	var win_mat := materials.get("window") as StandardMaterial3D
	if win_mat:
		win_mat.emission_energy_multiplier = lerpf(1.6, 0.0, day)
	var lamp_energy := lerpf(1.5, 0.0, day) if quality > 0 else 0.0
	var base := _actor_pos() if player else PLAZA_ESPANA
	for i in range(lamp_lights.size()):
		var omni: OmniLight3D = lamp_lights[i]
		var angle := float(i) / float(lamp_lights.size()) * TAU
		omni.global_position = base + Vector3(cos(angle) * 24.0, 6.0, sin(angle) * 24.0)
		omni.light_energy = lamp_energy

func _update_traffic(delta: float) -> void:
	for car in traffic:
		var v: GameVehicle = car["vehicle"]
		var pts: Array = car["pts"]
		var dest2: Vector2 = pts[car["index"]]
		var dest := Vector3(dest2.x, 0.38, dest2.y)
		var to := dest - v.global_position
		to.y = 0
		if to.length() < 2.5:
			car["index"] += car["dir"]
			if car["index"] >= pts.size() or car["index"] < 0:
				car["dir"] = -car["dir"]
				car["index"] = clampi(car["index"], 0, pts.size() - 1)
		else:
			var dir := to.normalized()
			var speed: float = car["speed"]
			if _actor_pos().distance_to(v.global_position) < 11.0:
				speed *= 0.25
			v.global_position += dir * speed * delta
			v.rotation.y = lerp_angle(v.rotation.y, atan2(-dir.x, -dir.z), delta * 4.0)

func _update_police(delta: float) -> void:
	if police_vehicle == null or stars <= 0 or current_vehicle == police_vehicle:
		bust_timer = 0.0
		return
	police_vehicle.siren_on = true
	police_vehicle.freeze = false
	var to := _actor_pos() - police_vehicle.global_position
	to.y = 0
	var dist := to.length()
	var forward := -police_vehicle.global_transform.basis.z
	var steer := clampf(forward.signed_angle_to(to.normalized(), Vector3.UP) * -1.6, -1.0, 1.0)
	police_vehicle.drive(delta, 1.0 if dist > 7.0 else 0.25, steer, false)
	if dist < 8.0:
		bust_timer += delta
		if bust_timer > 2.5:
			var fine := mini(money, 60 + stars * 40)
			money -= fine
			stars = 0
			bust_timer = 0.0
			police_vehicle.stop()
			police_vehicle.siren_on = false
			_toast("🚔 Detenido. Multa de %d € y botín confiscado." % fine, 5.0)
			_update_hud()
	else:
		bust_timer = maxf(0.0, bust_timer - delta)

func _run_smoke_test() -> void:
	# Prueba automática headless: mundo, permisos, actividades, teletransporte,
	# vehículo con física y coleccionable.
	started = true
	mohamed_done = true
	start_panel.visible = false
	player.control_enabled = true
	print("SMOKE stats=", stats, " pois=", pois.size(), " eyes=", eyes_total,
		" npcs=", npcs.size(), " vehicles=", vehicles.size(), " traffic=", traffic.size())
	for key in permission_labels.keys():
		permissions[key] = true
	player.global_position = CALANDINA_ORIGIN + Vector3(-38, 1, 41)
	await get_tree().physics_frame
	_do_action()  # VULCAPALOTS con permiso
	player.global_position = CALANDINA_ORIGIN + Vector3(48, 1, 38)
	await get_tree().physics_frame
	_do_action()  # laboratorio
	_teleport(Vector3(ALCANIZ_OFFSET.x - 224, 1, ALCANIZ_OFFSET.y + 112))
	await get_tree().physics_frame
	_teleport(Vector3(ANDORRA_OFFSET.x + 520, 1, ANDORRA_OFFSET.y + 632))
	await get_tree().physics_frame
	_teleport(PLAZA_ESPANA + Vector3(6, 1, 4))
	await get_tree().physics_frame
	_check_eyes()
	player.global_position = Vector3(120, 1.5, -320)
	for i in range(90):
		await get_tree().physics_frame
	print("SMOKE player settle pos=", player.global_position, " on_floor=", player.is_on_floor())
	var car: GameVehicle = vehicles[0]
	car.global_position = Vector3(120, 1.6, -320)
	car.sleeping = false
	car.rotation.y = 0.0
	car.linear_velocity = Vector3.ZERO
	player.global_position = car.global_position + Vector3(2.5, 0.5, 0)
	for i in range(50):
		await get_tree().physics_frame
	_enter_vehicle(car)
	var start_pos := car.global_position
	smoke_throttle = 1.0
	for i in range(240):
		await get_tree().physics_frame
	smoke_throttle = 0.0
	var moved := Vector2(car.global_position.x, car.global_position.z).distance_to(Vector2(start_pos.x, start_pos.z))
	print("SMOKE vehicle from=", start_pos, " to=", car.global_position, " vel=", car.linear_velocity, " moved=", moved, " speed_kmh=", car.speed_kmh(),
		" eyes_taken=", eyes_taken, " money=", money)
	_exit_vehicle()
	_apply_quality(0, false)
	_apply_quality(3, false)
	for i in range(60):
		await get_tree().physics_frame
	if moved > 3.0 and car.global_position.y > -1.0 and eyes_taken >= 1 and int(stats.get("buildings", 0)) > 2000:
		print("SMOKE_OK")
	else:
		push_error("SMOKE_FAILED moved=%f eyes=%d buildings=%d" % [moved, eyes_taken, int(stats.get("buildings", 0))])
	get_tree().quit()


func _take_screenshot(path: String) -> void:
	started = true
	mohamed_done = true
	start_panel.visible = false
	player.control_enabled = true
	player.global_position = PLAZA_ESPANA + Vector3(-22, 1.0, 0)
	player.yaw = -1.35
	player.pitch = -0.22
	player.spring.spring_length = 10.0
	player._update_camera_rotation()
	_apply_quality(0, false)
	for i in range(8):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SCREENSHOT_SAVED ", path, " size=", img.get_size())
	get_tree().quit()
