class_name GameVehicle
extends VehicleBody3D
## Coche con física VehicleBody3D de Godot (suspensión, tracción, derrape).
## Carrocería low-poly cuidada con variantes (sedan|hatch|pickup|van), faros
## emisivos + SpotLight solo cuando está ocupado/patrulla, sirena con luces
## parpadeantes y claxon procedural.
##
## API: create(color, police, name, opts={"variant": "van"}) · drive() · stop()
##      speed_kmh() · set_headlights(on) · set_siren(on) · honk()
##      occupied / siren_on / is_police / display_name (compatibilidad con main)
## Teclas con ocupante: H claxon, L faros. Grupo: "vehicles".

var display_name := "Coche"
var is_police := false
var occupied := false
var siren_on := false
var headlights_on := false
var variant := "sedan"
var max_engine := 460.0
var wheel_fl: VehicleWheel3D
var wheel_fr: VehicleWheel3D
var beacon_r: MeshInstance3D
var beacon_b: MeshInstance3D
var brake_lights: Array = []
var time_acc := 0.0

var _headlight_mat: StandardMaterial3D
var _reverse_mat: StandardMaterial3D
var _spots: Array = []
var _omni_r: OmniLight3D
var _omni_b: OmniLight3D
var _horn: AudioStreamPlayer3D
var _h_was := false
var _l_was := false

static var _mat_cache: Dictionary = {}
static var _mesh_cache: Dictionary = {}
static var _horn_stream: AudioStreamWAV = null

static func _mat(color: Color, rough: float = 0.8, metallic: float = 0.0,
		emission: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [color.to_html(), rough, metallic, emission]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := MaterialsFactory.solid(color, rough, metallic, emission)
	_mat_cache[key] = m
	return m

static func _box_mesh(size: Vector3) -> Mesh:
	var key := "b%s" % size
	if not _mesh_cache.has(key):
		var m := BoxMesh.new(); m.size = size; _mesh_cache[key] = m
	return _mesh_cache[key]

static func _cyl_mesh(r: float, h: float, segs: int = 16) -> Mesh:
	var key := "c%.3f/%.3f/%d" % [r, h, segs]
	if not _mesh_cache.has(key):
		var m := CylinderMesh.new()
		m.top_radius = r; m.bottom_radius = r; m.height = h; m.radial_segments = segs
		_mesh_cache[key] = m
	return _mesh_cache[key]

static func _torus_mesh(inner: float, outer: float) -> Mesh:
	var key := "t%.3f/%.3f" % [inner, outer]
	if not _mesh_cache.has(key):
		var m := TorusMesh.new()
		m.inner_radius = inner; m.outer_radius = outer; m.rings = 20; m.ring_segments = 8
		_mesh_cache[key] = m
	return _mesh_cache[key]

func _part(mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO,
		scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)
	return mi

func _box(size: Vector3, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return _part(_box_mesh(size), mat, pos, rot)

static func create(color: Color, police: bool = false, vehicle_name: String = "Coche",
		opts: Dictionary = {}) -> GameVehicle:
	var v := GameVehicle.new()
	v.display_name = vehicle_name
	v.is_police = police
	v.mass = 140.0
	v.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	v.center_of_mass = Vector3(0, -0.25, 0)
	v.add_to_group("vehicles")
	var lower_name := vehicle_name.to_lower()
	v.variant = String(opts.get("variant", ""))
	if v.variant == "":
		if lower_name.contains("furgoneta") or lower_name.contains("van"):
			v.variant = "van"
		elif lower_name.contains("pickup"):
			v.variant = "pickup"
		elif lower_name == "tráfico":
			v.variant = ["sedan", "sedan", "hatch", "pickup"][randi() % 4]
		else:
			v.variant = "sedan"
	v._build(color, police)
	return v

func _build(color: Color, police: bool) -> void:
	var paint := _mat(color, 0.32, 0.65)
	paint.metallic_specular = 0.9
	var glass := _mat(Color(0.10, 0.18, 0.26), 0.08, 0.8)
	var trim := _mat(Color(0.10, 0.10, 0.11), 0.7)
	var chrome := _mat(Color(0.78, 0.80, 0.84), 0.25, 0.9)
	var interior := _mat(Color(0.16, 0.16, 0.18), 0.95)
	# Materiales únicos (se muta su emisión): faros, freno, marcha atrás, sirena.
	_headlight_mat = MaterialsFactory.solid(Color(1, 0.95, 0.78), 0.25, 0.2, 0.6)
	_reverse_mat = MaterialsFactory.solid(Color(0.92, 0.95, 0.98), 0.3, 0.2, 0.15)
	var brake_mat := MaterialsFactory.solid(Color(0.65, 0.06, 0.08), 0.3, 0.2, 0.7)

	var body_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.85, 0.85, 4.35)
	body_shape.shape = box
	body_shape.position.y = 0.82
	add_child(body_shape)

	# ---- Parte baja: carrocería con cantos redondeados y paragolpes.
	_box(Vector3(1.85, 0.62, 4.35), paint, Vector3(0, 0.80, 0))
	for sx in [-1.0, 1.0]:
		_part(_cyl_mesh(0.17, 4.15), paint, Vector3(sx * 0.86, 0.60, 0),
			Vector3(PI * 0.5, 0, 0))
		_box(Vector3(0.06, 0.16, 3.60), trim, Vector3(sx * 0.94, 0.52, 0))  # faldón
		_box(Vector3(0.04, 0.10, 4.30), trim, Vector3(sx * 0.935, 0.98, 0))  # moldura
		for wz in [-1.42, 1.42]:  # pasos de rueda
			_part(_torus_mesh(0.37, 0.46), trim, Vector3(sx * 0.93, 0.58, wz),
				Vector3(0, 0, PI * 0.5))
	_box(Vector3(1.88, 0.30, 0.22), trim, Vector3(0, 0.55, -2.22))
	_box(Vector3(1.88, 0.30, 0.22), trim, Vector3(0, 0.55, 2.22))
	_box(Vector3(1.70, 0.28, 1.05), paint, Vector3(0, 1.04, -1.62), Vector3(0.10, 0, 0))  # capó
	_box(Vector3(1.10, 0.20, 0.06), trim, Vector3(0, 0.88, -2.20))  # calandra
	_box(Vector3(1.14, 0.05, 0.07), chrome, Vector3(0, 0.97, -2.20))

	# ---- Faros, pilotos, intermitentes, matrícula, escape.
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.50, 0.20, 0.07), trim, Vector3(sx * 0.60, 0.94, -2.19))
		for dx in [-0.12, 0.12]:
			_part(_cyl_mesh(0.085, 0.05), _headlight_mat,
				Vector3(sx * 0.60 + dx, 0.94, -2.23), Vector3(PI * 0.5, 0, 0))
		_box(Vector3(0.16, 0.10, 0.06), _mat(Color(0.98, 0.60, 0.12), 0.35, 0.1, 0.5),
			Vector3(sx * 0.90, 0.90, -2.18))
		var tail := _box(Vector3(0.46, 0.16, 0.06), brake_mat, Vector3(sx * 0.60, 0.96, 2.19))
		brake_lights.append(tail)
		_box(Vector3(0.18, 0.09, 0.06), _reverse_mat, Vector3(sx * 0.28, 0.96, 2.19))
		var spot := SpotLight3D.new()
		spot.position = Vector3(sx * 0.60, 0.95, -2.25)
		spot.rotation.x = -0.07
		spot.spot_range = 34.0
		spot.spot_angle = 33.0
		spot.light_energy = 0.0
		spot.light_color = Color(1.0, 0.94, 0.80)
		spot.shadow_enabled = false
		add_child(spot)
		_spots.append(spot)
	_box(Vector3(0.52, 0.14, 0.03), _mat(Color(0.95, 0.95, 0.93), 0.5), Vector3(0, 0.62, -2.34))
	_box(Vector3(0.52, 0.14, 0.03), _mat(Color(0.95, 0.95, 0.93), 0.5), Vector3(0, 0.70, 2.34))
	_part(_cyl_mesh(0.045, 0.22, 10), chrome, Vector3(0.62, 0.42, 2.28), Vector3(PI * 0.5, 0, 0))

	# ---- Habitáculo según variante.
	match variant:
		"van":
			_box(Vector3(1.82, 1.28, 3.05), paint, Vector3(0, 1.50, 0.60))
			_box(Vector3(1.66, 0.72, 0.06), glass, Vector3(0, 1.62, -1.06), Vector3(-0.42, 0, 0))
			_box(Vector3(1.84, 0.08, 3.10), paint, Vector3(0, 2.16, 0.60))
			for sx in [-1.0, 1.0]:
				_box(Vector3(0.04, 0.55, 0.95), glass, Vector3(sx * 0.92, 1.68, -0.55))
				_box(Vector3(0.03, 0.90, 0.04), trim, Vector3(sx * 0.925, 1.35, 0.85))
			_box(Vector3(0.04, 1.20, 0.04), trim, Vector3(0, 1.50, 2.14))  # portón trasero
			for sx in [-1.0, 1.0]:
				_box(Vector3(0.62, 0.50, 0.04), glass, Vector3(sx * 0.45, 1.78, 2.14))
		"pickup":
			_cabin(paint, glass, interior, -0.55, 1.55)
			_box(Vector3(1.80, 0.08, 1.95), interior, Vector3(0, 0.98, 1.15))  # suelo caja
			for sx in [-1.0, 1.0]:
				_box(Vector3(0.08, 0.52, 1.95), paint, Vector3(sx * 0.88, 1.22, 1.15))
			_box(Vector3(1.80, 0.52, 0.08), paint, Vector3(0, 1.22, 2.12))
			_box(Vector3(1.80, 0.52, 0.08), paint, Vector3(0, 1.22, 0.20))
		"hatch":
			_cabin(paint, glass, interior, 0.28, 2.45)
			_box(Vector3(1.60, 0.06, 0.35), paint, Vector3(0, 1.80, 1.55), Vector3(0.25, 0, 0))
		_:
			_cabin(paint, glass, interior, 0.12, 2.05)
			_part(_cyl_mesh(0.012, 0.42, 6), trim, Vector3(0.72, 1.55, 1.95),
				Vector3(0.15, 0, 0))  # antena

	# Puertas: juntas, tiradores y espejos.
	for sx in [-1.0, 1.0]:
		for dz in [-0.55, 0.45]:
			if variant == "van" and dz > 0.0:
				continue
			_box(Vector3(0.025, 0.58, 0.03), trim, Vector3(sx * 0.935, 0.82, dz + 0.48))
			_box(Vector3(0.04, 0.045, 0.22), chrome, Vector3(sx * 0.95, 1.02, dz + 0.30))
		_box(Vector3(0.10, 0.17, 0.26), trim, Vector3(sx * 1.02, 1.42, -0.82))
		_box(Vector3(0.03, 0.14, 0.22), glass, Vector3(sx * 1.08, 1.42, -0.82))

	if police:
		_box(Vector3(1.87, 0.30, 4.37), _mat(Color(0.08, 0.16, 0.42), 0.45, 0.3),
			Vector3(0, 0.84, 0))
		for sx in [-1.0, 1.0]:
			var label := Label3D.new()
			label.text = "GUARDIA CIVIL"
			label.font_size = 64
			label.pixel_size = 0.004
			label.modulate = Color.WHITE
			label.position = Vector3(sx * 0.95, 1.02, 0)
			label.rotation.y = sx * PI * 0.5
			add_child(label)
		_box(Vector3(0.95, 0.07, 0.42), trim, Vector3(0, 1.82, 0.12))  # puente de luces
		for i in range(2):
			var beacon := _box(Vector3(0.38, 0.17, 0.36),
				MaterialsFactory.solid(Color(0.9, 0.1, 0.1) if i == 0
					else Color(0.1, 0.25, 0.95), 0.3, 0.2, 0.5),
				Vector3(-0.24 if i == 0 else 0.24, 1.94, 0.12))
			var omni := OmniLight3D.new()
			omni.position = Vector3(-0.24 if i == 0 else 0.24, 2.05, 0.12)
			omni.omni_range = 10.0
			omni.light_energy = 0.0
			omni.light_color = Color(1.0, 0.25, 0.2) if i == 0 else Color(0.3, 0.45, 1.0)
			omni.shadow_enabled = false
			add_child(omni)
			if i == 0:
				beacon_r = beacon
				_omni_r = omni
			else:
				beacon_b = beacon
				_omni_b = omni

	# ---- Ruedas con llanta y radios.
	var wheel_positions := [Vector3(-0.82, 0.58, -1.42), Vector3(0.82, 0.58, -1.42),
		Vector3(-0.82, 0.58, 1.42), Vector3(0.82, 0.58, 1.42)]
	for i in range(4):
		var wheel := VehicleWheel3D.new()
		wheel.position = wheel_positions[i]
		wheel.wheel_radius = 0.36
		wheel.wheel_rest_length = 0.30
		wheel.suspension_travel = 0.28
		wheel.suspension_stiffness = 14.0
		wheel.suspension_max_force = 8000.0
		wheel.damping_compression = 1.4
		wheel.damping_relaxation = 1.8
		wheel.wheel_friction_slip = 2.4
		wheel.use_as_steering = i < 2
		wheel.use_as_traction = i >= 2
		add_child(wheel)
		var sx := -1.0 if i % 2 == 0 else 1.0
		var tire := MeshInstance3D.new()
		tire.mesh = _cyl_mesh(0.36, 0.26, 20)
		tire.material_override = trim
		tire.rotation.z = PI * 0.5
		tire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		wheel.add_child(tire)
		var hub := MeshInstance3D.new()
		hub.mesh = _cyl_mesh(0.20, 0.28, 12)
		hub.material_override = chrome
		hub.rotation.z = PI * 0.5
		wheel.add_child(hub)
		for a in [0.0, PI * 0.5]:
			var spoke := MeshInstance3D.new()
			spoke.mesh = _box_mesh(Vector3(0.03, 0.36, 0.09))
			spoke.material_override = trim
			spoke.position.x = sx * 0.145
			spoke.rotation.x = a
			wheel.add_child(spoke)
		if i == 0:
			wheel_fl = wheel
		elif i == 1:
			wheel_fr = wheel

	_horn = AudioStreamPlayer3D.new()
	_horn.stream = _make_horn_stream()
	_horn.unit_size = 6.0
	_horn.max_distance = 90.0
	add_child(_horn)

func _cabin(paint: Material, glass: Material, interior: Material,
		center_z: float, length: float) -> void:
	_box(Vector3(1.58, 0.60, length - 0.15), interior, Vector3(0, 1.38, center_z))
	# Parabrisas y luneta inclinados, cristales laterales y pilares.
	_box(Vector3(1.56, 0.78, 0.05), glass, Vector3(0, 1.44, center_z - length * 0.5 + 0.08),
		Vector3(-0.48, 0, 0))
	_box(Vector3(1.56, 0.72, 0.05), glass, Vector3(0, 1.44, center_z + length * 0.5 - 0.08),
		Vector3(0.52, 0, 0))
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.04, 0.52, length - 0.55), glass, Vector3(sx * 0.81, 1.46, center_z))
		_box(Vector3(0.07, 0.68, 0.09), paint,
			Vector3(sx * 0.81, 1.44, center_z - length * 0.5 + 0.22), Vector3(-0.48, 0, 0))
		_box(Vector3(0.07, 0.68, 0.09), paint,
			Vector3(sx * 0.81, 1.44, center_z + length * 0.5 - 0.22), Vector3(0.52, 0, 0))
		_box(Vector3(0.06, 0.56, 0.08), paint, Vector3(sx * 0.82, 1.44, center_z + 0.05))
	_box(Vector3(1.66, 0.09, length - 0.35), paint, Vector3(0, 1.76, center_z))
	# Limpiaparabrisas.
	for sx in [-1.0, 1.0]:
		_box(Vector3(0.035, 0.55, 0.02), _mat(Color(0.08, 0.08, 0.09), 0.7),
			Vector3(sx * 0.38, 1.30, center_z - length * 0.5 - 0.06), Vector3(-0.48, 0, sx * 0.5))

static func _make_horn_stream() -> AudioStreamWAV:
	if _horn_stream != null:
		return _horn_stream
	var rate := 22050
	var frames := int(rate * 0.55)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in range(frames):
		var t := float(i) / rate
		var env := clampf(minf(t / 0.03, (0.55 - t) / 0.08), 0.0, 1.0)
		var s := (sin(TAU * 370.0 * t) + sin(TAU * 466.0 * t)) * 0.32 * env
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	_horn_stream = AudioStreamWAV.new()
	_horn_stream.format = AudioStreamWAV.FORMAT_16_BITS
	_horn_stream.mix_rate = rate
	_horn_stream.data = data
	return _horn_stream

func honk() -> void:
	if _horn and not _horn.playing:
		_horn.play()

func set_headlights(on: bool) -> void:
	headlights_on = on

func set_siren(on: bool) -> void:
	siren_on = on

func speed_kmh() -> float:
	return linear_velocity.length() * 3.6

func drive(delta: float, throttle: float, steer_input: float, handbrake: bool) -> void:
	var forward_speed := -global_transform.basis.z.dot(linear_velocity)
	steering = move_toward(steering, steer_input * 0.52, delta * 3.2)
	var reversing := false
	if throttle > 0.05:
		engine_force = -max_engine * throttle
		brake = 0.0
	elif throttle < -0.05:
		if forward_speed > 1.0:
			engine_force = 0.0
			brake = 14.0
		else:
			engine_force = max_engine * 0.55 * -throttle
			brake = 0.0
			reversing = true
	else:
		engine_force = 0.0
		brake = 2.0
	if handbrake:
		brake = 18.0
		if wheel_fl:
			wheel_fl.wheel_friction_slip = 1.1
		if wheel_fr:
			wheel_fr.wheel_friction_slip = 1.1
	else:
		if wheel_fl:
			wheel_fl.wheel_friction_slip = 2.4
		if wheel_fr:
			wheel_fr.wheel_friction_slip = 2.4
	for tail in brake_lights:
		var m := (tail as MeshInstance3D).material_override as StandardMaterial3D
		if m:
			m.emission_energy_multiplier = 2.4 if throttle < -0.05 or handbrake else 0.7
	if _reverse_mat:
		_reverse_mat.emission_energy_multiplier = 2.0 if reversing else 0.15

func stop() -> void:
	engine_force = 0.0
	brake = 16.0

func _process(delta: float) -> void:
	# Claxon y faros del ocupante (main ya muestra el toast de la H).
	if occupied:
		var h := Input.is_physical_key_pressed(KEY_H)
		if h and not _h_was:
			honk()
		_h_was = h
		var l := Input.is_physical_key_pressed(KEY_L)
		if l and not _l_was:
			headlights_on = not headlights_on
		_l_was = l
	# Faros con luz real solo en el coche usado / patrulla en persecución.
	var lights_on := headlights_on or occupied or (is_police and siren_on)
	var target_energy := 2.6 if lights_on else 0.0
	for spot in _spots:
		(spot as SpotLight3D).light_energy = lerpf(
			(spot as SpotLight3D).light_energy, target_energy, clampf(delta * 8.0, 0.0, 1.0))
	if _headlight_mat:
		_headlight_mat.emission_energy_multiplier = lerpf(
			_headlight_mat.emission_energy_multiplier, 2.2 if lights_on else 0.6,
			clampf(delta * 8.0, 0.0, 1.0))
	if is_police:
		if siren_on:
			time_acc += delta * 10.0
			var phase := sin(time_acc) > 0.0
			if beacon_r:
				(beacon_r.material_override as StandardMaterial3D) \
					.emission_energy_multiplier = 5.0 if phase else 0.25
			if beacon_b:
				(beacon_b.material_override as StandardMaterial3D) \
					.emission_energy_multiplier = 0.25 if phase else 5.0
			if _omni_r:
				_omni_r.light_energy = 2.2 if phase else 0.0
			if _omni_b:
				_omni_b.light_energy = 0.0 if phase else 2.2
		else:
			if beacon_r:
				(beacon_r.material_override as StandardMaterial3D) \
					.emission_energy_multiplier = 0.5
			if beacon_b:
				(beacon_b.material_override as StandardMaterial3D) \
					.emission_energy_multiplier = 0.5
			if _omni_r:
				_omni_r.light_energy = 0.0
			if _omni_b:
				_omni_b.light_energy = 0.0
