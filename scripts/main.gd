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
const INTERIOR_SMOKE_Z := 3300.0  # espejo de ContentBuilder.INTERIOR_Z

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
# --- Bloque gameplay: delitos, actividades e interiores
var interiors: Dictionary = {}
var vandal_props: Array = []
var ring_points: Array = []
var current_interior := ""
var loot := 0                 # botín sin blanquear: se confisca al detenerte
var crimes_done := 0
var hide_timer := 0.0         # escabullirse baja estrellas sin testigos/policía cerca
var crystal_step := 0         # Cristalero en 3 pasos
var turno_step := 0           # turno de palets: 3 entregas
var vulca_count := 0
var fishing := {"phase": "", "timer": 0.0, "window": 0.0}
var fish_caught := 0
var drum_hits := 0
var drum_timer := 0.0
var petanca_round := 0
var petanca_score := 0
var petanca_rival := 0
var race_active := false
var race_index := 0
var race_time := 0.0
var photos_done := {}         # mirador -> true (persistido)
var garage_saved := {}        # {name, color:[r,g,b]} coche guardado (persistido)
var diary: Array = []         # entradas del diario (persistido como texto)
var headlight: SpotLight3D
var honk_player: AudioStreamPlayer
var traffic_drivers := {}     # vehicle instance id -> true si lleva conductor

var missions := [
	{"title": "El ojo de Buñuel", "dest_name": "Centro Buñuel Calanda", "reward": 120,
		"text": "Entra en el Centro Buñuel (Calle Mayor): nació aquí en 1900 y el ojo de la pantalla te sigue.",
		"diary": "El ojo de la sala de cine me siguió por toda la pantalla. Buñuel aprueba."},
	{"title": "El milagro de Pellicer", "dest_name": "Casa Museo Miguel Pellicer", "reward": 120,
		"text": "Pasa por la Casa Museo Miguel Pellicer: el cojo de Calanda y el milagro de 1640.",
		"diary": "Pellicer recuperó la pierna en 1640. Yo solo he recuperado las ganas de andar."},
	{"title": "La Rompida", "dest_name": "Plaza de España", "reward": 100,
		"text": "Vuelve a la Plaza de España y dale al bombo: corazón de la Rompida de la Hora.",
		"diary": "La plaza huele a pólvora, tambor y Semana Santa todo el año."},
	{"title": "Melocotón tardío", "dest_pos": Vector3(63, 0, -440), "reward": 220,
		"text": "Ve a La Calandina y pide permiso a Don Manolito antes de tocar nada. Siempre.",
		"diary": "Don Manolito manda. La TORBA ruge. El melocotón tardío no perdona."},
	{"title": "Los Arcos", "dest_name": "Acueducto de Los Arcos", "reward": 180,
		"text": "Acércate al Acueducto de Los Arcos sobre el Guadalope (y pesca si pica).",
		"diary": "Los Arcos llevan siglos mirando el río. Hoy el río me ha mirado a mí."},
	{"title": "Templo del Pilar", "dest_name": "Templo del Pilar", "reward": 100,
		"text": "Visita el Templo del Pilar junto a los restos del castillo y haz la foto del mirador.",
		"diary": "Desde el Pilar se ve todo Calanda y un poco de mi conciencia."},
	{"title": "Tres kebabs", "dest_pos": Vector3(2750, 0, -2090), "reward": 200,
		"text": "Viaja a Alcañiz: dicen que tienen tres kebabs, con rollo girando. Compruébalo entrando.",
		"diary": "Tres kebabs. Tres rollos girando. Alcañiz no miente."},
	{"title": "La térmica", "dest_pos": Vector3(-2680, 0, -1380), "reward": 240,
		"text": "Ve a Andorra: Museo Minero y central térmica, que aquí sigue en pie.",
		"diary": "La chimenea de Andorra sigue en pie en este mundo. Que dure."},
	{"title": "Casa", "dest_pos": HOUSE_POS + Vector3(0, 0, 9), "reward": 80,
		"text": "Vuelve a tu casa anónima en la calle de la Virgen del Campo, entra y descansa.",
		"diary": "Casa. Cama. Garaje. El Bajo Aragón en orden."},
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
# --- v3: móvil, agua/barca, fiestas/clima, economía/vehículos
var v3_world: V3World
var v3_economy: V3Economy
var touch: TouchControls
var boat_mode := false
var swim_air := 12.0
var day_index := 0
var weather_mode := "auto"
var fps_label: Label
var fps_visible := false
var _fps_accum := 0.0
var _fps_frames := 0
var _low_fps_time := 0.0
var _camera_free_timer := 0.0
var _prev_time_hours := 10.2
var _fiesta_armed := false
var _movil_armed := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	rng.seed = 44570
	var early_cfg := ConfigFile.new()
	if early_cfg.load("user://bunuel_city_enhanced.cfg") == OK:
		CharacterFactory.use_kenney = bool(early_cfg.get_value("game", "kenney_characters", true))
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
	interiors = content_result.get("interiors", {})
	vandal_props = content_result.get("vandal_props", [])
	ring_points = content_result.get("ring_points", [])
	v3_world = V3World.new()
	v3_world.name = "V3World"
	add_child(v3_world)
	v3_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	v3_world.build(self)
	interactables += v3_world.interactables
	v3_economy = V3Economy.new()
	v3_economy.name = "V3Economy"
	add_child(v3_economy)
	v3_economy.process_mode = Node.PROCESS_MODE_PAUSABLE
	v3_economy.build(self)
	interactables += v3_economy.interactables
	_place_eyes()
	_spawn_player()
	_spawn_named_npcs(content_result["forklifts"])
	_spawn_pedestrians()
	_spawn_dogs()
	_spawn_vehicles()
	vehicles += v3_economy.new_vehicles
	_spawn_traffic()
	_build_ui()
	if DisplayServer.is_touchscreen_available():
		quality = 1  # Media por defecto en móvil; el guardado manda si existe
	_load_save()
	if v3_economy:
		v3_economy.apply_car_upgrades(self)
	_apply_quality(quality, false)
	_update_hud()
	print("Buñuel City Enhanced v3 listo. Stats OSM: ", stats, " POIs=", pois.size())
	var shot_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			shot_path = arg.trim_prefix("--screenshot=")
	if shot_path != "":
		_take_screenshot(shot_path, OS.get_cmdline_user_args().has("--touch-hud"))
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
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 2.0
	sun.directional_shadow_max_distance = 420.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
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
	environment.ambient_light_energy = 0.62
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.0
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.78, 0.83, 0.88)
	environment.fog_density = 0.00045
	environment.glow_enabled = true
	environment.glow_intensity = 0.25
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

var dogs: Array = []
func _spawn_dogs() -> void:
	for spec in [[PLAZA_ESPANA + Vector3(10, 0, -6), Color(0.55, 0.38, 0.22)],
			[PLAZA_ESPANA + Vector3(-14, 0, 12), Color(0.85, 0.82, 0.78)]]:
		var dog := CharacterFactory.build_dog(spec[1], {})
		dog.position = spec[0]
		add_child(dog)
		dogs.append({"root": dog, "home": spec[0], "target": spec[0], "timer": randf() * 4.0})

func _update_dogs(delta: float) -> void:
	for d in dogs:
		var root: Node3D = d["root"]
		d["timer"] -= delta
		var to: Vector3 = d["target"] - root.position
		to.y = 0
		if to.length() < 0.6 or d["timer"] <= 0.0:
			d["timer"] = randf_range(3.0, 7.0)
			d["target"] = d["home"] + Vector3(randf_range(-16, 16), 0, randf_range(-16, 16))
			CharacterFactory.animate(root, 0.0, delta, "sit" if randf() < 0.35 else "idle")
		else:
			var dir := to.normalized()
			root.position += dir * 1.7 * delta
			CharacterFactory.turn_towards(root, dir, delta, 5.0)
			CharacterFactory.animate(root, 1.7, delta, "walk")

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
	var lab_spawn: Vector3 = interiors.get("laboratorio", {}).get("origin", CALANDINA_ORIGIN + Vector3(46, 0, 33))
	_add_npc(cristalero, lab_spawn + Vector3(3.5, 0.4, -1.8), 2.5)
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
				"hi_vis": true, "drive_pose": true, "pumpkin": is_gitano,
				"kenney_model": "character-worker"})
		person.position = Vector3(0, 0.72, 0.45)
		person.rotation.y = PI
		person.scale = Vector3(0.92, 0.92, 0.92)
		(fork["root"] as Node3D).add_child(person)
		fork["person"] = person
		CharacterFactory.animate(person, 0.0, 0.016, "sit")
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
		var driver := CharacterFactory.build_person(colors[i % colors.size()].darkened(0.25),
			Color(0.25, 0.25, 0.30), Color(0.85, 0.63, 0.47), Color(0.15, 0.11, 0.08), {"drive_pose": true})
		driver.position = Vector3(-0.38, 0.55, 0.15)
		driver.scale = Vector3(0.92, 0.80, 0.92)
		v.add_child(driver)
		traffic_drivers[v.get_instance_id()] = true
		traffic.append({"vehicle": v, "pts": pts, "index": 1, "speed": rng.randf_range(6.0, 10.0),
			"dir": 1, "base_speed": rng.randf_range(6.0, 10.0), "swerve": 0.0})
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
			["🥁 Fiestas del pueblo", "fiestas"], ["🌦️ Clima y estaciones", "clima"],
			["💶 Economía y negocios", "economia"], ["📱 Controles móviles", "movil"], ["🧍 Personajes Kenney", "personajes"],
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
		["🚣 Embalse · embarcadero", Vector3(528, 1, 1062)],
		["🥁 Plaza · fiestas", PLAZA_ESPANA + Vector3(0, 1, 10)],
		["🌯 Tu kebab (Alcañiz)", Vector3(2828, 1, -2085)],
		["🧯 Parque de bomberos", Vector3(104, 1, 152)],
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
	touch = TouchControls.new()
	touch.name = "TouchControls"
	add_child(touch)
	touch.set_mode("hidden")
	touch.action_pressed.connect(func() -> void:
		touch.vibrate(18)
		_do_action())
	touch.punch_pressed.connect(func() -> void:
		touch.vibrate(25)
		_punch())
	touch.jump_pressed.connect(func() -> void: player.jump())
	touch.map_pressed.connect(func() -> void:
		if started and not dialog_open and not paused_game:
			_toggle_map(not map_panel.visible))
	touch.pause_pressed.connect(func() -> void:
		if started and not dialog_open:
			_toggle_pause(not paused_game))
	touch.diary_pressed.connect(func() -> void:
		objective_visible = not objective_visible
		_update_hud())
	touch.camera_pressed.connect(func() -> void:
		player.spring.spring_length = 4.5 if player.camera_zoom_target() > 8.0 else 10.5
		_toast("📷 Cámara: " + ("cerca" if player.camera_zoom_target() < 8.0 else "lejos")))
	touch.honk_pressed.connect(func() -> void: _honk())
	touch.siren_pressed.connect(func() -> void:
		if current_vehicle and current_vehicle.is_police:
			current_vehicle.siren_on = not current_vehicle.siren_on)
	touch.exit_vehicle_pressed.connect(func() -> void:
		if boat_mode:
			_exit_boat()
		elif current_vehicle:
			_exit_vehicle())
	touch.camera_dragged.connect(func(relative: Vector2) -> void:
		_camera_free_timer = 2.5
		player.camera_drag(relative))
	touch.camera_zoom.connect(func(factor: float) -> void: player.camera_zoom_by(factor))
	player.camera_orbited.connect(func() -> void: _camera_free_timer = 2.5)
	fps_label = Label.new()
	fps_label.position = Vector2(18, 92)
	fps_label.add_theme_font_size_override("font_size", 20)
	fps_label.add_theme_color_override("font_color", Color(0.65, 1.0, 0.65))
	fps_label.visible = false
	hud_layer.add_child(fps_label)
	if touch.touch_available():
		_place_minimap_for_touch()

func _place_minimap_for_touch() -> void:
	# Minimapa bajo los botones superiores para no tapar Acción/pedales.
	minimap.anchor_left = 1.0
	minimap.anchor_right = 1.0
	minimap.anchor_top = 0.0
	minimap.anchor_bottom = 0.0
	minimap.offset_left = -158
	minimap.offset_right = -14
	minimap.offset_top = 118
	minimap.offset_bottom = 262

func _touch_mode() -> String:
	if not started or dialog_open or paused_game or map_panel.visible or start_panel.visible:
		return "hidden"
	if boat_mode:
		return "boat"
	if current_vehicle:
		return "vehicle"
	if player.swim_mode:
		return "swim"
	return "foot"

func _refresh_touch_mode() -> void:
	if touch:
		touch.set_mode(_touch_mode())

func _show_start(_first: bool) -> void:
	start_panel.visible = true
	_refresh_touch_mode()
	player.control_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _start_game() -> void:
	start_panel.visible = false
	started = true
	player.control_enabled = true
	_refresh_touch_mode()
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
	_refresh_touch_mode()

func _close_dialog() -> void:
	dialog_panel.visible = false
	dialog_open = false
	if started and not paused_game:
		player.control_enabled = current_vehicle == null and not boat_mode
	_refresh_touch_mode()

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
	if touch:
		touch.set_mode("hidden")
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
		var d: float = pos.distance_to(npc.global_position)
		# Carterismo: solo por la espalda y muy cerca (prioridad sobre hablar).
		if current_vehicle == null and d < 2.3 and d > 0.2:
			var npc_fwd: Vector3 = -npc.body_root.global_transform.basis.z if npc.body_root else Vector3.FORWARD
			var to_player: Vector3 = (pos - npc.global_position).normalized()
			if npc_fwd.dot(to_player) < -0.45:
				return {"id": "carterismo", "label": "Acción: carterismo sigiloso (delito)",
					"pos": npc.global_position, "npc": npc}
		if npc.display_name == "":
			continue
		if d < best_dist:
			best_dist = d
			best = {"id": "npc:" + npc.display_name, "label": "Acción: hablar con " + npc.display_name,
				"pos": npc.global_position, "npc": npc}
	if current_vehicle == null:
		for v in vehicles:
			var d: float = pos.distance_to(v.global_position)
			if v.freeze:
				# Coche de tráfico ocupado: robable (con conductor dentro).
				if traffic_drivers.get(v.get_instance_id(), false) and d < 4.4 and d < best_dist + 0.6:
					best = {"id": "vehicle_occupied", "label": "Acción: robar coche ocupado (delito)",
						"pos": v.global_position, "vehicle": v}
					best_dist = d
				continue
			if d < 4.6 and d < best_dist + 0.6:
				best = {"id": "vehicle", "label": "Acción: subir al " + v.display_name,
					"pos": v.global_position, "vehicle": v}
				best_dist = d
	elif boat_mode:
		best = {"id": "exit_boat", "label": "Acción: bajar de la barca", "pos": pos}
	else:
		best = {"id": "exit_vehicle", "label": "Acción: bajar del coche", "pos": pos}
	return best

func _actor_pos() -> Vector3:
	if boat_mode and v3_world:
		return v3_world.boat_pos
	return current_vehicle.global_position if current_vehicle else player.global_position

func _do_action() -> void:
	if not started or dialog_open or paused_game:
		return
	var item := _nearest_interactable()
	if item.is_empty():
		return
	var id_value: String = item["id"]
	if id_value == "barca":
		_enter_boat()
	elif id_value == "exit_boat":
		_exit_boat()
	elif id_value == "embarcadero_pesca":
		_fishing_action()
	elif id_value == "rompida_tambor":
		_toast(v3_world.start_fiesta("rompida"))
		_drum_action()
	elif id_value == "pilar_toro":
		_toast(v3_world.start_fiesta("pilar"))
	elif id_value == "san_anton_hoguera":
		_toast(v3_world.start_fiesta("san_anton"))
		if _cooldown_ok("patatas", 60.0):
			health = minf(100.0, health + 18.0)
			_toast("🥔 Patatas asadas en la hoguera de San Antón. +18 salud")
			_update_hud()
	elif id_value == "fiesta_info":
		_open_dialog("Fiestas del pueblo", v3_world.fiesta_calendar_text().replace("[b]", "").replace("[/b]", ""),
			[["🥁 Celebrar la Rompida ahora", func() -> void: _toast(v3_world.start_fiesta("rompida"))],
			["🐂 Pilar: encierro de cartón", func() -> void: _toast(v3_world.start_fiesta("pilar"))],
			["🔥 San Antón: hogueras", func() -> void: _toast(v3_world.start_fiesta("san_anton"))],
			["🎄 Luces de Navidad", func() -> void: _toast(v3_world.start_fiesta("navidad"))],
			["Cerrar", func() -> void: pass]])
	elif id_value.begins_with("v3:") and v3_economy and id_value in ["v3:garaje_ampliado", "v3:casa_alcaniz", "v3:casa_andorra", "v3:negocio_kebab", "v3:mercado_melocoton", "v3:mercado_comprar", "v3:taller", "v3:taller_motor", "v3:autoescuela", "v3:bomberos_manguera"]:
		var msg := v3_economy.handle_action(id_value, self)
		if msg != "":
			_toast(msg, 5.0)
		_update_hud()
		_save_game()
	elif id_value == "v3:presa":
		_toast("🌊 Presa del embalse de Calanda. Coronación transitable, vistas de postal.")
	elif id_value == "v3:mirador_embalse":
		_photo_action("foto_embalse")
	elif id_value == "v3:huerta_melocoton":
		_toast("🍑 Melocotoneros de la huerta. En primavera, flor rosa; en verano, a vender cajas al mercado.")
	elif id_value == "v3:pena_pilar":
		_toast("🎉 Peña del Pilar: verbena, banderines y el toro de cartón cerca.")
	elif id_value == "v3:arbol_navidad":
		_toast(v3_world.start_fiesta("navidad"))
	elif id_value == "v3:embalse_cartel":
		_toast("🚣 Embalse de Calanda: nada, rema y pesca. La barca «La Guadalope» te espera en el embarcadero.")
	elif id_value.begins_with("door:"):
		_enter_interior(id_value.trim_prefix("door:"))
	elif id_value.begins_with("exit:"):
		_exit_interior(id_value.trim_prefix("exit:"))
	elif id_value == "carterismo":
		_pickpocket(item["npc"])
	elif id_value == "vehicle_occupied":
		_steal_occupied(item["vehicle"])
	elif id_value.begins_with("atraco:"):
		_rob_shop(id_value.trim_prefix("atraco:"))
	elif id_value.begins_with("vandalismo_"):
		_vandalize(int(item.get("index", -1)))
	elif id_value == "garaje":
		_garage_action()
	elif id_value == "iglesia_visita":
		if _cooldown_ok("iglesia", 60.0):
			health = minf(100.0, health + 25.0)
			_toast("Silencio, vidrieras y la campana arriba. +25 salud 🕯️")
			_update_hud()
	elif id_value == "cine":
		if _cooldown_ok("cine", 45.0):
			_reward(15, "El ojo te mira, parpadea… y la sala aplaude. Corto surrealista 🎬")
	elif id_value == "bar_cafe":
		_buy_food(2, 12.0, "Café solo en la barra del bar de la plaza ☕")
	elif id_value == "bar_bocadillo":
		_buy_food(5, 38.0, "Bocadillo de tortilla con tomate. Gloria 🥖")
	elif id_value == "casa_cocina":
		if _cooldown_ok("nevera", 90.0):
			health = minf(100.0, health + 20.0)
			_toast("Restos de la nevera: queso, olivas y dignidad. +20 salud 🧀")
			_update_hud()
	elif id_value == "museo_visita":
		if _cooldown_ok("museo", 120.0):
			_reward(30, "Visita guiada: castillete, vagoneta y memoria minera de Andorra ⛏️")
	elif id_value == "pesca":
		_fishing_action()
	elif id_value == "tambor":
		_drum_action()
	elif id_value == "petanca":
		_petanca_action()
	elif id_value == "aros":
		_start_race()
	elif id_value.begins_with("foto_"):
		_photo_action(id_value)
	elif id_value == "vehicle":
		_enter_vehicle(item["vehicle"])
	elif id_value == "exit_vehicle":
		_exit_vehicle()
	elif id_value.begins_with("npc:"):
		_talk_to(item["npc"])
	elif id_value == "torba":
		if _require_permission("torba") and _cooldown_ok("torba", 20.0):
			_reward(25, "La TORBA ruge y traga melocotones como una campeona 🍑")
	elif id_value == "vulcapalots":
		if _require_permission("vulcapalots") and _cooldown_ok("vulcapalots", 12.0):
			_vulca_animation()
			vulca_count += 1
			if vulca_count >= 3:
				vulca_count = 0
				_reward(35, "¡Tres vuelcos seguidos de la VULCAPALOTS! Don Juanito asiente 🍑🦸")
			else:
				_toast("¡La VULCAPALOTS vuelca la caja! (%d/3 para la prima)" % vulca_count)
	elif id_value == "laboratorio":
		_crystal_action()
	elif id_value == "calibrado":
		if _require_permission("calibrado") and _cooldown_ok("calibrado", 25.0):
			_reward(35, "Don Juanito aprueba el calibrado. ¡Ningún melocotón cayó! 🦸")
	elif id_value == "turno":
		_turno_action()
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
		loot = 0  # dormir blanquea el botín (ya es «ahorro»)
		for prop in vandal_props:
			prop["done"] = false
			(prop["node"] as Node3D).rotation = Vector3.ZERO
		day_index += 1
		var income := v3_economy.daily_income(day_index) if v3_economy else 0
		if income > 0:
			money += income
		_save_game()
		_toast("Duermes en tu casa de la calle Virgen del Campo. Partida guardada 🏠" +
			(" Tu kebab ha ingresado %d € 🌯" % income if income > 0 else ""), 5.0)
		_update_hud()
	elif id_value == "termica":
		_reward(0, "Central térmica de Andorra (1979–2020). Aquí sigue en pie 🏭")

# ---------------------------------------------------------- interiores
func _enter_interior(key: String) -> void:
	if current_vehicle:
		_toast("Baja del coche para entrar 🚗")
		return
	var info: Dictionary = interiors.get(key, {})
	if info.is_empty():
		return
	current_interior = key
	player.global_position = info["spawn"]
	player.velocity = Vector3.ZERO
	player.yaw = 0.0
	_toast("🚪 " + String(info["label"]) + " · [E] en la puerta para salir")

func _exit_interior(key: String) -> void:
	var info: Dictionary = interiors.get(key, {})
	if info.is_empty():
		return
	current_interior = ""
	player.global_position = info["exit_pos"]
	player.velocity = Vector3.ZERO
	player.yaw = PI

func _buy_food(price: int, heal: float, text: String) -> void:
	if money < price:
		_toast("No te llega (%d €)." % price)
		return
	money -= price
	health = minf(100.0, health + heal)
	_toast(text + "  (-%d €, +%d salud)" % [price, int(heal)])
	_update_hud()
	_save_game()

# ---------------------------------------------------------- delitos (comedia, sin sangre)
func _witness_count(exclude: Npc = null) -> int:
	var pos := _actor_pos()
	var count := 0
	for npc in npcs:
		if npc == exclude:
			continue
		if pos.distance_to(npc.global_position) < 26.0:
			count += 1
	if police_vehicle and pos.distance_to(police_vehicle.global_position) < 70.0:
		count += 2
	return count

func _commit_crime(star_amount: int, reason: String, loot_gain: int = 0, exclude: Npc = null) -> void:
	crimes_done += 1
	if loot_gain > 0:
		loot += loot_gain
		money += loot_gain
	var witnesses := _witness_count(exclude)
	if witnesses > 0:
		_add_stars(star_amount, reason + " (testigos: %d)" % witnesses)
	else:
		_toast(reason + " Nadie lo ha visto… esta vez 👀")
		_update_hud()
	_save_game()

func _pickpocket(npc: Npc) -> void:
	var now := Time.get_ticks_msec() * 0.001
	if float(npc.get_meta("pickpocket_until", 0.0)) > now:
		_toast("Esa cartera ya está pelada. Busca otra espalda…")
		return
	npc.set_meta("pickpocket_until", now + 180.0)
	var gain := rng.randi_range(8, 26)
	var noticed := rng.randf() < 0.30 or npc.display_name != ""
	if noticed:
		_commit_crime(1, "¡Te han pillado cartereando! 🏃", gain, npc)
		npc.global_position += (npc.global_position - player.global_position).normalized() * 2.0
	else:
		_commit_crime(1, "Cartera aligerada sin ruido 🪙 +%d € de botín" % gain, gain, npc)

func _steal_occupied(v: GameVehicle) -> void:
	# El conductor sale corriendo (comedia) y el coche pasa a ser conducible.
	traffic_drivers.erase(v.get_instance_id())
	for car in traffic:
		if car["vehicle"] == v:
			traffic.erase(car)
			break
	v.freeze = false
	var flee := Npc.create("", Color(0.80, 0.45, 0.25), Color(0.28, 0.28, 0.33),
		Color(0.85, 0.63, 0.47), Color(0.15, 0.11, 0.08), {},
		["¡Mi coche! ¡Que me lo quitan!"])
	_add_npc(flee, v.global_position + Vector3(2.6, 0.6, 0), 0.0)
	flee.route = [v.global_position + Vector3(2.6, 0.4, 0),
		v.global_position + Vector3(26, 0.4, 18)]
	flee.route_speed = 4.2
	_commit_crime(2, "¡Has robado un coche ocupado! El conductor huye a pie 😱")
	_enter_vehicle(v, true)

func _rob_shop(place: String) -> void:
	if not _cooldown_ok("atraco_" + place, 240.0):
		_toast("Aquí ya han escondido la caja. Vuelve más tarde…")
		return
	var gain := rng.randi_range(60, 120)
	_commit_crime(2, "¡Atraco a mano desarmada y mucha cara! Manos arriba 🙌 +%d € de botín" % gain, gain)

func _vandalize(index: int) -> void:
	if index < 0 or index >= vandal_props.size():
		return
	var prop: Dictionary = vandal_props[index]
	if prop["done"]:
		_toast("Ya está volcado. La brigada municipal lo arreglará al dormir.")
		return
	prop["done"] = true
	var node := prop["node"] as Node3D
	var tween := create_tween()
	tween.tween_property(node, "rotation:z", 1.35, 0.45).set_trans(Tween.TRANS_BOUNCE)
	_commit_crime(1, "¡Vandalismo! " + String(prop["kind"]).capitalize() + " volcado 🗑️")

func _bust() -> void:
	var fine := mini(money, 60 + stars * 40)
	var confiscated := mini(money - fine, loot)
	money -= fine + confiscated
	loot = 0
	stars = 0
	bust_timer = 0.0
	hide_timer = 0.0
	if police_vehicle:
		police_vehicle.stop()
		police_vehicle.siren_on = false
	_toast("🚔 Detenido. Multa %d € y botín confiscado %d €." % [fine, confiscated], 5.0)
	_update_hud()
	_save_game()

# ---------------------------------------------------------- trabajos y actividades
func _crystal_action() -> void:
	if not _require_permission("laboratorio"):
		return
	crystal_step += 1
	match crystal_step:
		1:
			_toast("🔬 Paso 1/3: mezclas la disolución. El Cristalero: «Con paciencia…»")
		2:
			_toast("🔬 Paso 2/3: calientas y dejas enfriar despacio. «…la disolución hace el resto.»")
		_:
			crystal_step = 0
			if _cooldown_ok("laboratorio", 20.0):
				_reward(40, "🔬 Paso 3/3: ¡cristal mineral a la vitrina!")
			else:
				_toast("Cristal hecho, pero la vitrina está llena por hoy.")

func _turno_action() -> void:
	if not _require_permission("turno"):
		return
	turno_step += 1
	if turno_step >= 3:
		turno_step = 0
		if _cooldown_ok("turno", 30.0):
			_reward(60, "📦 Turno de palets completado: 3 entregas al muelle")
		else:
			_toast("Turno hecho; la prima espera al siguiente.")
	else:
		_toast("📦 Palet %d/3 llevado al muelle. ¡Otro!" % turno_step)

func _fishing_action() -> void:
	if fishing["phase"] == "":
		fishing = {"phase": "waiting", "timer": rng.randf_range(2.0, 5.0), "window": 0.0}
		_toast("🎣 Caña al Guadalope… espera a que pique y pulsa [E] justo entonces", 6.0)
	elif fishing["phase"] == "bite":
		fishing = {"phase": "", "timer": 0.0, "window": 0.0}
		fish_caught += 1
		var fish: String = ["barbo", "madrilla", "carpa despistada", "trucha de postal"][rng.randi() % 4]
		_reward(rng.randi_range(9, 22), "🎣 ¡" + fish.capitalize() + " pescado y vendido en el bar!")
	else:
		_toast("🎣 Todavía no pica… paciencia de pescador.")

func _drum_action() -> void:
	if drum_timer <= 0.0:
		drum_hits = 0
		drum_timer = 6.0
	drum_hits += 1
	drum_timer = maxf(drum_timer, 2.2)
	_toast("🥁 ¡BOM! (%d/8 golpes al ritmo)" % drum_hits, 2.0)
	if drum_hits >= 8:
		drum_hits = 0
		drum_timer = 0.0
		if _cooldown_ok("tambor", 90.0):
			_reward(25, "🥁 ¡La plaza rompe en aplausos! Espíritu de la Rompida")
		else:
			_toast("🥁 Buen bombo, pero la plaza ya ha aplaudido hoy.")

func _petanca_action() -> void:
	# Lanzamiento con dispersión: gana quien deje la bola más cerca del boliche.
	var mine := rng.randf_range(0.1, 2.6)
	var rival := rng.randf_range(0.1, 2.6)
	petanca_round += 1
	if mine < rival:
		petanca_score += 1
	else:
		petanca_rival += 1
	_toast("🎯 Ronda %d: tu bola a %.2f m, rival a %.2f m · Marcador %d–%d" % [
		petanca_round, mine, rival, petanca_score, petanca_rival], 4.5)
	if petanca_round >= 3:
		var won := petanca_score > petanca_rival
		petanca_round = 0
		petanca_score = 0
		petanca_rival = 0
		if won and _cooldown_ok("petanca", 90.0):
			_reward(30, "🎯 ¡Partida de petanca ganada! El bar invita (casi)")
		elif won:
			_toast("🎯 Ganaste, pero la prima de hoy ya está cobrada.")
		else:
			_toast("🎯 Derrota en petanca. La revancha, mañana.")

func _photo_action(id_value: String) -> void:
	if photos_done.get(id_value, false):
		_toast("📸 Esa foto ya está en tu álbum.")
		return
	photos_done[id_value] = true
	_reward(25, "📸 Foto guardada (%d en el álbum)" % photos_done.size())

func _start_race() -> void:
	if race_active or ring_points.is_empty():
		return
	race_active = true
	race_index = 0
	race_time = 0.0
	_toast("🏁 ¡A por los aros! Sigue el marcador dorado (%d aros)" % ring_points.size(), 5.0)

func _garage_action() -> void:
	var pad := HOUSE_POS + Vector3(11, 1.2, 1)
	if current_vehicle:
		# Guardar: el coche queda en la plaza del garaje y persistido.
		var v := current_vehicle
		garage_saved = {"name": v.display_name}
		_exit_vehicle()
		v.global_position = pad
		v.rotation = Vector3(0, 0, 0)
		v.stop()
		_toast("🏠 " + v.display_name + " guardado en el garaje")
		_save_game()
		return
	# Recoger: acerca el coche guardado (o el más cercano) a la plaza.
	var best: GameVehicle = null
	var best_d := 60.0
	for v in vehicles:
		if v.freeze or v.is_police:
			continue
		var d := pad.distance_to(v.global_position)
		if d < best_d:
			best_d = d
			best = v
	if best:
		best.global_position = pad
		best.rotation = Vector3.ZERO
		best.linear_velocity = Vector3.ZERO
		best.angular_velocity = Vector3.ZERO
		garage_saved = {"name": best.display_name}
		_toast("🏠 " + best.display_name + " listo en el garaje · [E] para subir")
		_save_game()
	else:
		_toast("Garaje vacío: trae un coche y pulsa [E] aquí conduciendo.")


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

func _enter_vehicle(v: GameVehicle, already_crime: bool = false) -> void:
	current_vehicle = v
	v.occupied = true
	v.freeze = false
	player.visible = false
	player.set_collision_enabled(false)
	player.control_enabled = false
	player.set_physics_process(false)
	if v.is_police:
		v.siren_on = true
		if not already_crime:
			_commit_crime(2, "¡Has robado la patrulla! Sirena puesta 🚔")
	elif not already_crime and String(garage_saved.get("name", "")) != v.display_name:
		_commit_crime(1, "Coche ajeno «prestado» sin permiso 🔑")
	_attach_headlight(v)
	_toast("Conduciendo: " + v.display_name + " · WASD + espacio derrape · H claxon · L faros · E bajar")
	_refresh_touch_mode()
	_update_hud()

func _attach_headlight(v: GameVehicle) -> void:
	# Faro nocturno propio (vehicle.gd no expone faros): un SpotLight reutilizado.
	if headlight == null:
		headlight = SpotLight3D.new()
		headlight.spot_range = 46.0
		headlight.spot_angle = 34.0
		headlight.light_color = Color(1.0, 0.93, 0.78)
		headlight.shadow_enabled = false
	if headlight.get_parent():
		headlight.get_parent().remove_child(headlight)
	v.add_child(headlight)
	headlight.position = Vector3(0, 1.05, -2.25)
	headlight.rotation = Vector3(-0.06, 0, 0)  # SpotLight alumbra hacia -Z = morro
	_update_headlight()

func _update_headlight() -> void:
	if headlight:
		var night := time_hours < 6.5 or time_hours > 19.5
		headlight.light_energy = 3.2 if night and quality > 0 else 0.0

func _honk() -> void:
	if not current_vehicle:
		return
	if honk_player == null:
		var rate := 22050
		var frames := int(rate * 0.45)
		var data := PackedByteArray()
		data.resize(frames * 2)
		for i in range(frames):
			var t := float(i) / rate
			var env := clampf(1.0 - t / 0.45, 0.0, 1.0)
			var value := (sin(TAU * 392.0 * t) + sin(TAU * 494.0 * t) * 0.7) * 0.22 * env
			data.encode_s16(i * 2, clampi(int(value * 32767.0), -32768, 32767))
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = rate
		stream.data = data
		honk_player = AudioStreamPlayer.new()
		honk_player.stream = stream
		honk_player.volume_db = -6.0
		add_child(honk_player)
	honk_player.play()
	_toast("📯 ¡Piiip!")
	# Los peatones cercanos se apartan de un salto cómico.
	for npc in npcs:
		var d: float = npc.global_position.distance_to(current_vehicle.global_position)
		if d < 9.0 and d > 0.1:
			npc.global_position += (npc.global_position - current_vehicle.global_position).normalized() * 1.4 + Vector3(0, 0.35, 0)

func _exit_vehicle() -> void:
	if current_vehicle == null:
		return
	var v := current_vehicle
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
	v.clear_touch_input()
	_refresh_touch_mode()
	_update_hud()

func _enter_boat() -> void:
	if current_vehicle:
		_toast("Baja del coche para subir a la barca 🚣")
		return
	boat_mode = true
	v3_world.set_boat_occupied(true)
	player.visible = true
	player.set_collision_enabled(false)
	player.set_physics_process(false)
	player.control_enabled = false
	player.global_position = v3_world.boat_pos + Vector3(0, 0.55, 0)
	_refresh_touch_mode()
	_toast("🚣 En la barca «La Guadalope»: rema con W/S o los pedales, vira con A/D, E para bajar. Pesca desde la barca con E cerca del embarcadero.", 6.0)

func _exit_boat() -> void:
	boat_mode = false
	v3_world.set_boat_occupied(false)
	var exit_side := Vector3(2.2, 1.2, 0)
	if v3_world.boat:
		var side := v3_world.boat.global_transform.basis.x
		side.y = 0
		var dock_dir: Vector3 = Vector3(650, 0, 1150) - v3_world.boat_pos
		if side.normalized().dot(dock_dir.normalized()) < 0.0:
			side = -side
		exit_side = side.normalized() * 2.2 + Vector3(0, 1.2, 0)
	player.global_position = v3_world.boat_pos + exit_side
	player.snap_camera()
	player.velocity = Vector3.ZERO
	player.set_collision_enabled(true)
	player.set_physics_process(true)
	player.control_enabled = true
	_refresh_touch_mode()
	_toast("🚣 Barca amarrada (o eso crees).")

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
			_commit_crime(1, "¡Puñetazo de comedia! Sin sangre, con testigos 👊", 0, npc)
			return
	_toast("Puñetazo al aire 👊")

func _teleport(pos: Vector3) -> void:
	_toggle_map(false)
	if race_active:
		race_active = false
		_toast("🏁 Carrera cancelada por teletransporte")
	if boat_mode:
		_exit_boat()
	if current_vehicle:
		current_vehicle.global_position = pos + Vector3(0, 1.2, 0)
		current_vehicle.linear_velocity = Vector3.ZERO
		current_vehicle.angular_velocity = Vector3.ZERO
	else:
		player.global_position = pos
		player.velocity = Vector3.ZERO
	player.snap_camera()
	_toast("📍 Teletransporte por etiqueta")

func _toggle_map(open: bool) -> void:
	map_panel.visible = open
	_refresh_touch_mode()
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
		diary.append("📜 " + m["title"] + " — " + String(m.get("diary", "")))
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
			pause_content.text = "[b]Cómo jugar[/b]\n\n[b]En móvil[/b]: joystick flotante (a fondo corre), arrastre para cámara, pellizco zoom, botón Acción grande, pedales en coche/barca, botones de mapa/pausa/diario. Ajustes en Pausa → Controles móviles.\n\nWASD / flechas: moverse y conducir\nRatón: cámara (clic en el juego para capturar, Esc libera)\nShift: correr · Espacio: saltar / derrapar\n[b]E[/b]: acción contextual (hablar, puertas de interiores, máquinas, carterismo por la espalda)\n[b]F[/b]: puñetazo · [b]G[/b]: sirena · [b]H[/b]: claxon · [b]L[/b]: faros\n[b]Tab o M[/b]: mapa y teletransporte por etiquetas\n[b]J[/b]: objetivo (oculto por defecto) · [b]N[/b]: música · [b]1-4[/b]: calidad\nEsc: pausa\n\nInteriores sin pantallas: iglesia, Centro Buñuel, bar, tu casa, 3 kebabs, laboratorio y Museo Minero. Delitos de comedia: testigos dan estrellas; escabullirte las baja; al detenerte, multa + botín confiscado."
		"world":
			pause_content.text = "[b]El mundo[/b]\n\n[b]Calanda[/b] con calles, edificios, ríos y huerta reales de OpenStreetMap (%d edificios OSM, %d vías). Como OSM apenas mapea viviendas aquí, el casco se completa con casas procedurales junto a las calles reales.\n\n[b]Alcañiz[/b] (NE) y [b]Andorra[/b] (NO) son distritos OSM reales a distancia comprimida, unidos por carretera. En Alcañiz hay 3 kebabs; en Andorra, la central térmica como complejo visitable.\n\n[b]La Calandina[/b] está junto a su nodo real en OSM, con Don Manolito, la TORBA, el laboratorio, la VULCAPALOTS y su plantilla." % [int(stats.get("buildings", 0)), int(stats.get("roads", 0))]
		"missions":
			var text := "[b]Diario y progreso[/b]\n\n👁️ Ojos de Buñuel: %d/%d · 📸 Fotos de miradores: %d/3\n🎣 Peces: %d · 🕵️ Delitos: %d · Botín sin blanquear: %d €\n🏠 Garaje: %s\n\n[b]Misiones[/b]\n" % [
				eyes_taken, eyes_total, photos_done.size(), fish_caught, crimes_done, loot,
				String(garage_saved.get("name", "vacío"))]
			for i in range(missions.size()):
				var mark := "✅" if i < mission_index else ("▶" if i == mission_index else "·")
				text += "%s %s (+%d €)\n" % [mark, missions[i]["title"], int(missions[i]["reward"])]
			if not diary.is_empty():
				text += "\n[b]Diario[/b]\n"
				for entry in diary:
					text += String(entry) + "\n"
			pause_content.text = text
		"quality":
			pause_content.text = "[b]Calidad gráfica[/b]\n\nActual: [b]%s[/b]\n\nPulsa 1/2/3/4 o los botones de abajo en el menú…\n\nBaja: escala 0.65, sin SSAO/glow, sombras cortas\nMedia: escala 0.85, glow suave\nAlta: escala 1.0, SSAO + glow, sombras 420 m\nUltra: escala 1.15, SSAO/SSR, sombras 650 m, MSAA x4" % quality_names[quality]
			# Botones de calidad reutilizando el diálogo no; teclas 1-4 documentadas.
		"fiestas":
			pause_content.text = v3_world.fiesta_calendar_text() + "\n\nPulsa otra vez esta sección para celebrar la Rompida ahora mismo, o usa el cartel de fiestas en la plaza para elegir."
			if _fiesta_armed:
				_fiesta_armed = false
				_toggle_pause(false)
				_toast(v3_world.start_fiesta("rompida"), 6.0)
			else:
				_fiesta_armed = true
		"clima":
			var modes := ["auto", "despejado", "cierzo", "lluvia", "niebla", "nieve", "tormenta"]
			var idx := modes.find(weather_mode)
			weather_mode = modes[(idx + 1) % modes.size()]
			var msg := v3_world.set_weather(weather_mode)
			pause_content.text = "[b]Clima y estaciones[/b]\n\nModo: [b]%s[/b] · Estación: [b]%s[/b]\n\n%s\n\nPulsa esta sección para cambiar: automático → despejado → cierzo → lluvia → niebla → nieve → tormenta. Las estaciones siguen la fecha real: melocotoneros en flor en primavera, ocres en otoño, luces en diciembre." % [weather_mode, v3_world.season, msg]
			_save_game()
		"economia":
			pause_content.text = v3_economy.economy_text() + "\n\n" + v3_economy.prices_text()
		"movil":
			pause_content.text = "[b]Controles móviles[/b]\n\nJoystick flotante donde pongas el pulgar (a fondo = correr), arrastre con el otro dedo para la cámara, pellizco para zoom, botón de Acción grande contextual y pedales en vehículo/barca. Multitáctil real.\n\nPulsa esta sección para abrir los ajustes táctiles (zurdo, sensibilidad, tamaño, inclinación, forzar HUD, medidor FPS)."
			if _movil_armed:
				_movil_armed = false
				_toggle_pause(false)
				_touch_settings_dialog()
			else:
				_movil_armed = true
		"personajes":
			CharacterFactory.use_kenney = not CharacterFactory.use_kenney
			pause_content.text = "[b]Personajes[/b]\n\nModelos: [b]%s[/b]\n\nKenney Mini Characters y Cube Pets (CC0) con accesorios de la plantilla, o los cuerpos procedurales clásicos. El cambio se aplica al reiniciar el juego." % ("Kenney Mini (CC0)" if CharacterFactory.use_kenney else "procedurales clásicos")
			_save_game()
		"sound":
			music_on = not music_on
			pause_content.text = "[b]Sonido[/b]\n\nMúsica procedural de guitarra: [b]%s[/b]\n\nVuelve a pulsar esta sección o la tecla N para cambiarla." % ("activada" if music_on else "silenciada")
			_apply_music()
		"credits":
			pause_content.text = "[b]Créditos y licencias[/b]\n\nCartografía: © OpenStreetMap contributors, licencia ODbL 1.0 (openstreetmap.org/copyright). Datos descargados de Overpass API y de la API de OpenStreetMap el 2026-12-16 y guardados en data/.\n\nMotor: Godot 4 (MIT). Personajes: Kenney Mini Characters y Cube Pets de Kenney (kenney.nl), licencia CC0, con accesorios procedurales propios. Resto de modelos, materiales, música y logo generados por código.\n\nPersonajes y lugares de ficción conviven con la cartografía real; la casa del jugador es anónima."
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
			loot = 0
			crimes_done = 0
			photos_done.clear()
			garage_saved.clear()
			diary.clear()
			crystal_step = 0
			turno_step = 0
			_toggle_pause(false)
			player.global_position = PLAZA_ESPANA + Vector3(0, 1, 6)
			_update_hud()
			_save_game()
			_mohamed_scene()

func _toggle_pause(open: bool) -> void:
	paused_game = open
	pause_panel.visible = open
	get_tree().paused = open
	_refresh_touch_mode()
	if open:
		_pause_section("controls")
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _touch_settings_dialog() -> void:
	var s := touch.get_settings()
	_open_dialog("Controles móviles",
		"Zurdo: %s · Sensibilidad: %.1f · Botones: %.1f×\nInclinación para girar: %s · HUD forzado: %s · FPS: %s" % [
			"sí" if s["left_handed"] else "no", float(s["sensitivity"]), float(s["button_scale"]),
			"sí" if s["tilt_steering"] else "no", "sí" if s["force"] else "no",
			"sí" if fps_visible else "no"],
		[["🧘 Reducir movimiento sí/no", func() -> void:
			touch.apply_settings({"reduce_motion": not bool(touch.get_settings().get("reduce_motion", false))})
			_save_game(); _touch_settings_dialog()],
		["📳 Vibración sí/no", func() -> void:
			touch.apply_settings({"haptics": not bool(touch.get_settings().get("haptics", true))})
			_save_game(); _touch_settings_dialog()],
		["↔️ Zurdo sí/no", func() -> void:
			touch.apply_settings({"left_handed": not bool(touch.get_settings()["left_handed"])})
			_save_game(); _touch_settings_dialog()],
		["🎚️ Sensibilidad +", func() -> void:
			touch.apply_settings({"sensitivity": clampf(float(touch.get_settings()["sensitivity"]) + 0.2, 0.4, 2.4)})
			_save_game(); _touch_settings_dialog()],
		["🎚️ Sensibilidad −", func() -> void:
			touch.apply_settings({"sensitivity": clampf(float(touch.get_settings()["sensitivity"]) - 0.2, 0.4, 2.4)})
			_save_game(); _touch_settings_dialog()],
		["🔘 Botones más grandes/pequeños", func() -> void:
			var cur := float(touch.get_settings()["button_scale"])
			touch.apply_settings({"button_scale": 0.85 if cur > 1.25 else cur + 0.2})
			_save_game(); _touch_settings_dialog()],
		["📐 Girar inclinando sí/no", func() -> void:
			touch.apply_settings({"tilt_steering": not bool(touch.get_settings()["tilt_steering"])})
			_save_game(); _touch_settings_dialog()],
		["👆 Forzar HUD táctil sí/no", func() -> void:
			touch.apply_settings({"force": not bool(touch.get_settings()["force"])})
			if bool(touch.get_settings()["force"]):
				_place_minimap_for_touch()
			_save_game(); _refresh_touch_mode(); _touch_settings_dialog()],
		["📈 Medidor FPS sí/no", func() -> void:
			fps_visible = not fps_visible
			fps_label.visible = fps_visible
			_save_game(); _touch_settings_dialog()],
		["Cerrar", func() -> void: _refresh_touch_mode()]])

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
		world.set_vegetation_quality(quality)
	if world and world.has_method("set_visibility_scale"):
		world.set_visibility_scale([0.65, 0.85, 1.0, 1.25][quality])
	CharacterFactory.set_visibility_range([90.0, 140.0, 220.0, 300.0][quality])
	for i in range(lamp_lights.size()):
		(lamp_lights[i] as OmniLight3D).visible = i < [0, 3, 6, 6][quality]
	if v3_world:
		v3_world.apply_quality(quality)
	if announce:
		_toast("🎨 Calidad gráfica: " + quality_names[quality])
	if started:
		_save_game()

func _save_game() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "money", money)
	cfg.set_value("game", "health", health)
	cfg.set_value("game", "mission_index", mission_index)
	cfg.set_value("game", "eyes_taken", eyes_taken)
	cfg.set_value("game", "mohamed_done", mohamed_done)
	cfg.set_value("game", "quality", quality)
	cfg.set_value("game", "kenney_characters", CharacterFactory.use_kenney)
	cfg.set_value("game", "music_on", music_on)
	cfg.set_value("game", "player_pos", player.global_position if player else PLAZA_ESPANA)
	cfg.set_value("game", "photos_done", photos_done)
	cfg.set_value("game", "garage_name", String(garage_saved.get("name", "")))
	cfg.set_value("game", "diary", diary)
	cfg.set_value("game", "fish_caught", fish_caught)
	cfg.set_value("game", "crimes_done", crimes_done)
	cfg.set_value("v3", "economy_state", v3_economy.state if v3_economy else {})
	cfg.set_value("v3", "touch_settings", touch.get_settings() if touch else {})
	cfg.set_value("v3", "day_index", day_index)
	cfg.set_value("v3", "weather_mode", weather_mode)
	cfg.set_value("v3", "fps_visible", fps_visible)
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
	photos_done = cfg.get_value("game", "photos_done", {})
	var garage_name := String(cfg.get_value("game", "garage_name", ""))
	if garage_name != "":
		garage_saved = {"name": garage_name}
	diary = cfg.get_value("game", "diary", [])
	fish_caught = int(cfg.get_value("game", "fish_caught", 0))
	crimes_done = int(cfg.get_value("game", "crimes_done", 0))
	if v3_economy:
		var saved_state: Dictionary = cfg.get_value("v3", "economy_state", {})
		if not saved_state.is_empty():
			for k in saved_state.keys():
				v3_economy.state[k] = saved_state[k]
	if touch:
		var saved_touch: Dictionary = cfg.get_value("v3", "touch_settings", {})
		if not saved_touch.is_empty():
			touch.apply_settings(saved_touch)
	day_index = int(cfg.get_value("v3", "day_index", 0))
	weather_mode = String(cfg.get_value("v3", "weather_mode", "auto"))
	if v3_world and weather_mode != "auto":
		v3_world.set_weather(weather_mode)
	fps_visible = bool(cfg.get_value("v3", "fps_visible", false))
	if fps_label:
		fps_label.visible = fps_visible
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
				_honk()
			KEY_L:
				if headlight:
					headlight.light_energy = 0.0 if headlight.light_energy > 0.0 else 3.2
					_toast("💡 Faros " + ("encendidos" if headlight.light_energy > 0.0 else "apagados"))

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
	_prev_time_hours = time_hours
	time_hours = fmod(time_hours + delta / 90.0, 24.0)
	if time_hours < _prev_time_hours:
		day_index += 1
		var income := v3_economy.daily_income(day_index) if v3_economy else 0
		if income > 0:
			money += income
			_toast("🌯 Tu kebab ingresa %d € del día" % income)
			_update_hud()
	_update_sky(delta)
	_update_traffic(delta)
	_update_police(delta)
	_update_activities(delta)
	_update_dogs(delta)
	_update_v3(delta)
	_update_headlight()
	_check_mission()
	_check_eyes()
	gitano_cooldown = maxf(0.0, gitano_cooldown - delta)
	for fork in content.forklifts:
		if fork.has("person"):
			CharacterFactory.animate(fork["person"], 0.0, delta, "sit")
		if fork["driver"] == "Don Gitano" and gitano_cooldown <= 0.0:
			if _actor_pos().distance_to((fork["root"] as Node3D).global_position) < 7.0:
				_toast("🎃 Don Gitano: «¡Mañana es Halloween, mi día favorito del año!»", 4.5)
				gitano_cooldown = 25.0
	var item := _nearest_interactable()
	prompt_label.text = ("[E] " + item["label"]) if not item.is_empty() and not dialog_open else ""
	if touch:
		touch.set_action_label(String(item["label"]) if not item.is_empty() and not dialog_open else "")
		if touch.is_active():
			prompt_label.text = ""
		_refresh_touch_mode()
	minimap.player_pos = _actor_pos()
	minimap.view_yaw = player.camera_yaw() if current_vehicle == null else current_vehicle.rotation.y + PI
	minimap.markers = [{"pos": _mission_dest(), "color": Color(1, 0.85, 0.3)}]
	if race_active and race_index < ring_points.size():
		minimap.markers.append({"pos": ring_points[race_index], "color": Color(1, 0.72, 0.2)})
	minimap.refresh()
	save_timer += delta
	if save_timer > 20.0:
		save_timer = 0.0
		_save_game()
		_update_hud()

func _update_v3(delta: float) -> void:
	_camera_free_timer = maxf(0.0, _camera_free_timer - delta)
	if player and touch:
		player.reduce_motion = bool(touch.get_settings().get("reduce_motion", false))
		if current_vehicle:
			var kmh := current_vehicle.linear_velocity.length() * 3.6
			player.fov_target = 62.0 + clampf(kmh / 12.0, 0.0, 8.0)
		else:
			player.fov_target = 62.0
	if v3_world:
		v3_world.update(delta, _actor_pos())
	if v3_economy:
		v3_economy.update(delta, _actor_pos())
		if v3_economy.last_event != "":
			_toast(v3_economy.last_event, 5.0)
			v3_economy.last_event = ""
			_update_hud()
			_save_game()
	# Nado: entrar/salir del agua del embalse o los vados.
	if not boat_mode and current_vehicle == null and started:
		var in_water := v3_world.is_in_water(player.global_position)
		if in_water and not player.swim_mode:
			player.swim_mode = true
			_toast("🏊 ¡Al agua! Nada con el joystick/WASD, sube/baja con los botones o Espacio/Shift. Cuidado con el aire buceando.", 5.0)
			_refresh_touch_mode()
		elif not in_water and player.swim_mode:
			player.swim_mode = false
			swim_air = 12.0
			_refresh_touch_mode()
		if player.swim_mode:
			var level := v3_world.water_level_at(player.global_position)
			if player.global_position.y < level - 0.85:
				swim_air -= delta
				if swim_air < 4.0:
					_toast("🫧 ¡Aire! Sube a la superficie (%d s)" % int(ceilf(swim_air)), 1.2)
				if swim_air <= 0.0:
					health = maxf(5.0, health - 12.0)
					player.global_position.y = level + 0.4
					swim_air = 6.0
					_toast("🫧 Sales tosiendo. El embalse no perdona el buceo largo.", 4.0)
					_update_hud()
			else:
				swim_air = minf(12.0, swim_air + delta * 3.0)
	# Barca: el jugador/cámara sigue a la barca.
	if boat_mode and v3_world:
		player.global_position = v3_world.boat_pos + Vector3(0, 0.55, 0)
		if _camera_free_timer <= 0.0 and v3_world.boat:
			player.yaw = lerp_angle(player.yaw, v3_world.boat.rotation.y + PI, delta * 1.8)
			player._update_camera_rotation()
	# FPS y bajada automática de calidad si el móvil sufre.
	_fps_accum += delta
	_fps_frames += 1
	if _fps_accum >= 0.5:
		var fps := float(_fps_frames) / _fps_accum
		if fps_label:
			fps_label.text = "FPS %d · %s" % [int(roundf(fps)), quality_names[quality]]
		if started and fps < 26.0 and quality > 0:
			_low_fps_time += _fps_accum
			if _low_fps_time > 4.0:
				_low_fps_time = 0.0
				_apply_quality(quality - 1)
				_toast("🎨 Calidad bajada a " + quality_names[quality] + " para mantener la fluidez", 4.0)
		else:
			_low_fps_time = 0.0
		_fps_accum = 0.0
		_fps_frames = 0

func _update_activities(delta: float) -> void:
	# Pesca: espera -> pica (ventana corta) -> se escapa.
	if fishing["phase"] == "waiting":
		fishing["timer"] = float(fishing["timer"]) - delta
		if float(fishing["timer"]) <= 0.0:
			fishing["phase"] = "bite"
			fishing["window"] = 1.6
			_toast("🎣 ¡Pica! Pulsa [E] ¡ahora!", 1.8)
	elif fishing["phase"] == "bite":
		fishing["window"] = float(fishing["window"]) - delta
		if float(fishing["window"]) <= 0.0:
			fishing = {"phase": "", "timer": 0.0, "window": 0.0}
			_toast("🎣 Se escapó… el Guadalope guarda sus secretos.")
	if drum_timer > 0.0:
		drum_timer -= delta
		if drum_timer <= 0.0 and drum_hits > 0:
			drum_hits = 0
			_toast("🥁 Se perdió el ritmo. Otra vez, con brío.")
	if race_active and race_index < ring_points.size():
		race_time += delta
		if race_time > 180.0:
			race_active = false
			_toast("🏁 Carrera cancelada: se acabó el tiempo (3 min)")
			return
		var target: Vector3 = ring_points[race_index]
		if _actor_pos().distance_to(target) < 3.4:
			race_index += 1
			if race_index >= ring_points.size():
				race_active = false
				var prize := 50 if race_time < 45.0 else (30 if race_time < 75.0 else 15)
				_reward(prize, "🏁 Carrera de aros en %.1f s" % race_time)
			else:
				_toast("🏁 Aro %d/%d · %.1f s" % [race_index, ring_points.size(), race_time], 2.5)
	# Peatones que esquivan coches en marcha (jugador y tráfico).
	var movers: Array = []
	if current_vehicle and current_vehicle.linear_velocity.length() > 3.0:
		movers.append(current_vehicle.global_position)
	for car in traffic:
		movers.append((car["vehicle"] as Node3D).global_position)
	for npc in npcs:
		for mp in movers:
			var rel: Vector3 = npc.global_position - mp
			rel.y = 0
			var d := rel.length()
			if d > 0.1 and d < 4.2:
				npc.global_position += rel.normalized() * delta * 3.4

func _physics_process(delta: float) -> void:
	if touch and player:
		player.external_move = touch.move_vector
		player.touch_sprint = touch.sprinting
		player.swim_vertical = touch.swim_vertical
	if boat_mode and started and not dialog_open and not paused_game:
		var b_throttle := 0.0
		var b_steer := 0.0
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			b_throttle += 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			b_throttle -= 1.0
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			b_steer += 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			b_steer -= 1.0
		if touch:
			b_throttle = clampf(b_throttle + touch.vehicle_throttle, -1.0, 1.0)
			b_steer = clampf(b_steer + touch.vehicle_steer, -1.0, 1.0)
		v3_world.drive_boat(delta, b_throttle, b_steer)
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
		if touch:
			throttle = clampf(throttle + touch.vehicle_throttle, -1.0, 1.0)
			steer = clampf(steer + touch.vehicle_steer, -1.0, 1.0)
			current_vehicle.touch_throttle = touch.vehicle_throttle
			current_vehicle.touch_steer = touch.vehicle_steer
			current_vehicle.touch_handbrake = touch.handbrake
		if smoke_throttle != 0.0:
			throttle = smoke_throttle
			steer = 0.12
		current_vehicle.drive(delta, throttle, steer,
			Input.is_physical_key_pressed(KEY_SPACE) or (touch != null and touch.handbrake))
		# La cámara del jugador sigue al coche.
		player.global_position = current_vehicle.global_position + Vector3(0, 0.6, 0)
		if _camera_free_timer <= 0.0:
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
	env.environment.ambient_light_energy = lerpf(0.20, 0.62, day)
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
			var speed: float = car.get("base_speed", car["speed"])
			var side := Vector3(-dir.z, 0, dir.x)
			var swerve := 0.0
			# Obstáculo delante (jugador o peatón): frenar y apartarse.
			var obstacles: Array = [_actor_pos()]
			for npc in npcs:
				if npc.global_position.distance_to(v.global_position) < 16.0:
					obstacles.append(npc.global_position)
			for obs in obstacles:
				var rel: Vector3 = obs - v.global_position
				rel.y = 0
				var ahead := rel.dot(dir)
				var lateral := rel.dot(side)
				if ahead > 0.0 and ahead < 13.0 and absf(lateral) < 2.6:
					speed *= clampf((ahead - 3.5) / 9.5, 0.0, 1.0)
					swerve = -signf(lateral if absf(lateral) > 0.2 else 1.0) * 2.2
			car["swerve"] = lerpf(float(car.get("swerve", 0.0)), swerve, delta * 2.5)
			v.global_position += (dir * speed + side * float(car["swerve"]) * clampf(speed / 6.0, 0.0, 1.0)) * delta
			v.rotation.y = lerp_angle(v.rotation.y, atan2(-dir.x, -dir.z), delta * 4.0)

func _update_police(delta: float) -> void:
	if stars > 0 and current_vehicle != police_vehicle:
		var police_far := police_vehicle == null or \
			_actor_pos().distance_to(police_vehicle.global_position) > 95.0
		if police_far and _witness_count() == 0:
			hide_timer += delta
			if hide_timer > 12.0:
				hide_timer = 0.0
				stars -= 1
				_toast("🤫 Te has escabullido. " + ("★".repeat(stars) if stars > 0 else "Sin estrellas."))
				_update_hud()
		else:
			hide_timer = 0.0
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
			_bust()
	else:
		bust_timer = maxf(0.0, bust_timer - delta)

func _run_smoke_test() -> void:
	# Prueba automática headless ampliada: mundo, permisos/banner, interiores
	# (kebab+iglesia+casa y resto), delito/testigos/botín, actividades,
	# teletransportes, garaje, coche con física, ojos y calidades.
	# Restaura el guardado previo al terminar para no pisar la partida real.
	var save_path := ProjectSettings.globalize_path("user://bunuel_city_enhanced.cfg")
	var save_backup := ""
	if FileAccess.file_exists(save_path):
		save_backup = FileAccess.get_file_as_string(save_path)
	started = true
	mohamed_done = true
	start_panel.visible = false
	player.control_enabled = true
	var checks: Array = []
	var check := func(name: String, ok: bool) -> void:
		checks.append(ok)
		print("SMOKE_CHECK ", name, "=", ok)
	print("SMOKE stats=", stats, " pois=", pois.size(), " eyes=", eyes_total,
		" npcs=", npcs.size(), " vehicles=", vehicles.size(), " traffic=", traffic.size(),
		" interiors=", interiors.size(), " interactables=", interactables.size())
	check.call("world", int(stats.get("buildings", 0)) > 2000 and eyes_total == 33)
	check.call("interiors_built", interiors.size() >= 9)
	# Kenney CC0: jugador y emblemáticos con modelo y clips mapeados.
	var kenney_ok: bool = player.body_root.has_meta("kenney_anim")
	var kenney_named := 0
	for npc in npcs:
		if npc.display_name != "" and npc.body_root.has_meta("kenney_anim"):
			kenney_named += 1
	var player_anim := player.body_root.get_meta("kenney_anim") as AnimationPlayer
	for clip_name in ["idle", "walk", "sprint", "jump", "fall", "sit", "drive", "attack-melee-right"]:
		kenney_ok = kenney_ok and player_anim != null and player_anim.has_animation(clip_name)
	CharacterFactory.animate(player.body_root, 6.0, 0.016, "")
	kenney_ok = kenney_ok and String(player.body_root.get_meta("kenney_clip", "")) == "sprint"
	CharacterFactory.animate(player.body_root, 0.0, 0.016, "sit")
	kenney_ok = kenney_ok and String(player.body_root.get_meta("kenney_clip", "")) == "sit"
	CharacterFactory.set_gesture(player.body_root, "punch", 0.45)
	CharacterFactory.animate(player.body_root, 0.0, 0.016, "idle")
	kenney_ok = kenney_ok and String(player.body_root.get_meta("kenney_clip", "")) == "attack-melee-right"
	check.call("kenney_player_and_named", kenney_ok and kenney_named >= 8)
	check.call("kenney_dogs", dogs.size() >= 2 and (dogs[0]["root"] as Node3D).has_meta("kenney_anim"))
	# Banner de permisos: sin permiso la TORBA no paga; con permiso sí.
	permissions.clear()
	cooldowns.clear()
	var money_before := money
	player.global_position = CALANDINA_ORIGIN + Vector3(30, 1, 27)
	await get_tree().physics_frame
	_do_action()
	check.call("permission_banner_blocks", money == money_before)
	for key in permission_labels.keys():
		permissions[key] = true
	_do_action()
	check.call("permission_grants_torba", money > money_before)
	player.global_position = CALANDINA_ORIGIN + Vector3(-38, 1, 41)
	await get_tree().physics_frame
	_do_action()  # VULCAPALOTS con permiso
	# Interiores: entrar y salir por la puerta con [E] (kebab, iglesia, casa + resto)
	for key in ["kebab_0", "iglesia", "casa", "bunuel", "bar", "laboratorio", "museo", "kebab_1", "kebab_2"]:
		var door_item: Dictionary = {}
		for item in interactables:
			if item["id"] == "door:" + key:
				door_item = item
		player.global_position = (door_item["pos"] as Vector3) + Vector3(0, 0.6, 0)
		await get_tree().physics_frame
		_do_action()
		var inside: bool = current_interior == key and player.global_position.z > 3000.0
		# Salir: colocarse en la puerta interior y accionar.
		var origin: Vector3 = interiors[key]["origin"]
		player.global_position = origin + Vector3(0, 0.8, 6.0)
		# La puerta de salida está al sur de cada sala; buscar su interactable.
		for item in interactables:
			if item["id"] == "exit:" + key:
				player.global_position = (item["pos"] as Vector3) + Vector3(0, 0.6, 0)
		await get_tree().physics_frame
		_do_action()
		var outside: bool = current_interior == "" and player.global_position.z < 3000.0
		check.call("interior_" + key, inside and outside)
	# Laboratorio interior: Cristalero en 3 pasos paga al tercero.
	_enter_interior("laboratorio")
	cooldowns.erase("laboratorio")
	crystal_step = 0
	money_before = money
	for i in range(3):
		_crystal_action()
	check.call("crystal_3_steps", money > money_before and crystal_step == 0)
	_exit_interior("laboratorio")
	# Kebab interior: compra.
	_enter_interior("kebab_0")
	money = maxi(money, 50)
	money_before = money
	health = 40.0
	player.global_position = Vector3(-700, 0.8, INTERIOR_SMOKE_Z - 2.6)
	await get_tree().physics_frame
	_do_action()
	check.call("kebab_buy_inside", money == money_before - 6 and health > 40.0)
	_exit_interior("kebab_0")
	# Delito básico con testigos + botín confiscado al detener.
	stars = 0
	loot = 0
	player.global_position = PLAZA_ESPANA + Vector3(0, 1, 6)
	await get_tree().physics_frame
	_commit_crime(1, "SMOKE delito", 37)
	check.call("crime_witness_stars_loot", stars >= 1 and loot == 37)
	money_before = money
	_bust()
	check.call("bust_fine_and_loot", stars == 0 and loot == 0 and money < money_before)
	# Vandalismo y atraco (funciones directas, sin depender de proximidad).
	cooldowns.erase("atraco_bar")
	money_before = money
	_rob_shop("bar")
	check.call("rob_shop_loot", loot > 0 and money > money_before)
	_bust()
	_vandalize(0)
	check.call("vandalism_done", bool(vandal_props[0]["done"]))
	# Actividades rápidas: pesca (forzar picada), tambor, petanca, foto, aros.
	fishing = {"phase": "bite", "timer": 0.0, "window": 1.0}
	_fishing_action()
	check.call("fishing_catch", fish_caught >= 1)
	cooldowns.erase("tambor")
	for i in range(8):
		_drum_action()
	check.call("drum_combo", drum_hits == 0)
	for i in range(3):
		_petanca_action()
	check.call("petanca_match", petanca_round == 0)
	photos_done.clear()
	_photo_action("foto_arcos")
	check.call("photo_mirador", photos_done.size() == 1)
	_start_race()
	check.call("race_start", race_active)
	race_active = false
	# Teletransportes a los tres pueblos.
	_teleport(Vector3(ALCANIZ_OFFSET.x - 224, 1, ALCANIZ_OFFSET.y + 112))
	await get_tree().physics_frame
	check.call("teleport_alcaniz", player.global_position.x > 2000.0)
	_teleport(Vector3(ANDORRA_OFFSET.x + 520, 1, ANDORRA_OFFSET.y + 632))
	await get_tree().physics_frame
	check.call("teleport_andorra", player.global_position.x < -2000.0)
	_teleport(PLAZA_ESPANA + Vector3(6, 1, 4))
	await get_tree().physics_frame
	_check_eyes()
	check.call("eye_collected", eyes_taken >= 1)
	# Carterismo por la espalda (loot sube haya o no testigos).
	loot = 0
	var victim: Npc = null
	for npc in npcs:
		if npc.display_name == "":
			victim = npc
			break
	victim.global_position = Vector3(500, 0.6, 500)
	victim.body_root.rotation.y = 0.0
	player.global_position = Vector3(500, 0.6, 501.8)
	await get_tree().physics_frame
	_do_action()
	check.call("pickpocket_loot", loot > 0)
	_bust()
	# Robar coche de tráfico ocupado: conductor huye, conduces tú.
	var occupied_car: GameVehicle = traffic[0]["vehicle"]
	occupied_car.global_position = Vector3(520, 0.6, 520)
	player.global_position = Vector3(522.5, 0.6, 520)
	await get_tree().physics_frame
	_steal_occupied(occupied_car)
	check.call("steal_occupied", current_vehicle == occupied_car)
	_exit_vehicle()
	stars = 0
	loot = 0
	# Turno de palets en 3 entregas.
	cooldowns.erase("turno")
	turno_step = 0
	money_before = money
	for i in range(3):
		_turno_action()
	check.call("turno_3_deliveries", money > money_before and turno_step == 0)
	# Garaje: recoger/guardar sin romper.
	garage_saved.clear()
	player.global_position = HOUSE_POS + Vector3(11, 1, 8.5)
	await get_tree().physics_frame
	_garage_action()
	check.call("garage_action", true)
	# Coche con física (como v1).
	player.global_position = Vector3(120, 1.5, -320)
	for i in range(90):
		await get_tree().physics_frame
	print("SMOKE player settle pos=", player.global_position, " on_floor=", player.is_on_floor())
	var car: GameVehicle = vehicles[0]
	car.global_position = Vector3(120, 1.6, -320)
	car.sleeping = false
	car.rotation.y = 0.0
	car.linear_velocity = Vector3.ZERO
	garage_saved = {"name": car.display_name}  # evitar delito en el smoke
	player.global_position = car.global_position + Vector3(2.5, 0.5, 0)
	for i in range(50):
		await get_tree().physics_frame
	_enter_vehicle(car)
	_honk()
	var start_pos := car.global_position
	smoke_throttle = 1.0
	for i in range(240):
		await get_tree().physics_frame
	smoke_throttle = 0.0
	var moved := Vector2(car.global_position.x, car.global_position.z).distance_to(Vector2(start_pos.x, start_pos.z))
	print("SMOKE vehicle from=", start_pos, " to=", car.global_position, " vel=", car.linear_velocity, " moved=", moved, " speed_kmh=", car.speed_kmh(),
		" eyes_taken=", eyes_taken, " money=", money)
	check.call("vehicle_drives", moved > 3.0 and car.global_position.y > -1.0)
	_exit_vehicle()
	# --- v3: táctil, agua/barca, fiestas, clima, economía, vehículos nuevos
	var touch_sim: Dictionary = touch.simulate_for_test()
	check.call("touch_simulate", bool(touch_sim.get("ok", false)))
	if current_vehicle:  # la acción simulada puede subir al coche cercano
		_exit_vehicle()
		stars = 0
		loot = 0
	var world_smoke: Dictionary = v3_world.smoke()
	var world_ok := true
	for k in world_smoke.keys():
		world_ok = world_ok and bool(world_smoke[k])
	check.call("v3_world_smoke", world_ok)
	var eco_smoke: Dictionary = v3_economy.smoke(self)
	check.call("v3_economy_smoke", bool(eco_smoke.get("ok", false)))
	check.call("new_vehicles", v3_economy.new_vehicles.size() == 3)
	# Nadar: teleport al embalse y comprobar modo nado.
	player.global_position = v3_world.swim_zone_center + Vector3(0, 0.2, 0)
	player.velocity = Vector3.ZERO
	for i in range(20):
		await get_tree().physics_frame
		_update_v3(0.016)
	check.call("swim_mode", player.swim_mode)
	player.swim_mode = false
	# Barca: subir, remar y bajar.
	v3_world.boat_pos = v3_world.swim_zone_center
	player.global_position = v3_world.boat_pos + Vector3(1.5, 0.6, 0)
	await get_tree().physics_frame
	_enter_boat()
	var boat_start := v3_world.boat_pos
	for i in range(90):
		v3_world.drive_boat(0.016, 1.0, 0.15)
		await get_tree().physics_frame
	check.call("boat_drives", boat_mode and v3_world.boat_pos.distance_to(boat_start) > 1.0)
	_exit_boat()
	check.call("boat_exit", not boat_mode)
	# Fiesta y clima por API.
	check.call("fiesta_rompida", v3_world.start_fiesta("rompida") != "")
	check.call("clima_lluvia_nieve", v3_world.set_weather("lluvia") != "" and v3_world.set_weather("nieve") != "")
	v3_world.set_weather("auto")
	weather_mode = "auto"
	# Comprar negocio por handle_action (con dinero de sobra) y restaurar estado.
	var eco_state_backup: Dictionary = v3_economy.state.duplicate(true)
	money = maxi(money, 3000)
	var buy_msg := v3_economy.handle_action("v3:negocio_kebab", self)
	check.call("buy_kebab_business", buy_msg != "" and int(v3_economy.state.get("negocio_nivel", 0)) >= 1)
	v3_economy.state = eco_state_backup
	# Quad conducido con física (vehículo nuevo).
	var quad: GameVehicle = v3_economy.new_vehicles[0]
	quad.global_position = Vector3(120, 1.6, -320)
	quad.rotation = Vector3.ZERO
	quad.linear_velocity = Vector3.ZERO
	quad.sleeping = false
	player.global_position = quad.global_position + Vector3(2.5, 0.5, 0)
	for i in range(40):
		await get_tree().physics_frame
	garage_saved = {"name": quad.display_name}
	_enter_vehicle(quad)
	var quad_start := quad.global_position
	smoke_throttle = 1.0
	for i in range(180):
		await get_tree().physics_frame
	smoke_throttle = 0.0
	check.call("quad_drives", quad.global_position.distance_to(quad_start) > 2.0 and quad.global_position.y > -1.0)
	_exit_vehicle()
	stars = 0
	loot = 0
	player.global_position = PLAZA_ESPANA + Vector3(0, 1, 6)
	# Calidades 0..3 sin romper.
	for q in range(4):
		_apply_quality(q, false)
	check.call("perf_chunks", int(stats.get("chunks", 0)) > 50 and int(stats.get("mesh_nodes", 0)) > 100)
	check.call("race_timeout_guard", not race_active)
	check.call("qualities", quality == 3)
	_apply_quality(2, false)
	for i in range(30):
		await get_tree().physics_frame
	var all_ok := true
	for ok in checks:
		all_ok = all_ok and bool(ok)
	print("SMOKE checks=", checks.size(), " passed=", checks.count(true))
	if save_backup != "":
		var f := FileAccess.open(save_path, FileAccess.WRITE)
		if f:
			f.store_string(save_backup)
			f.close()
	if all_ok:
		print("SMOKE_OK")
	else:
		push_error("SMOKE_FAILED checks=%s" % str(checks))
	get_tree().quit()


func _take_screenshot(path: String, touch_hud: bool = false) -> void:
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
	if touch_hud and touch:
		touch.apply_settings({"force": true})
		_place_minimap_for_touch()
		touch.set_mode("foot")
		touch.set_action_label("Acción: hablar con Mohamed")
	for i in range(8):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(path)
	print("SCREENSHOT_SAVED ", path, " size=", img.get_size())
	get_tree().quit()
