class_name MaterialsFactory
extends RefCounted
## Materiales PBR con texturas procedurales generadas por código (sin assets externos).

static func _noise_texture(base: Color, variation: float, scale_px: int, seed_value: int, stripes: bool = false) -> ImageTexture:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var cells: Array = []
	for i in range(64 * 64):
		cells.append(rng.randf())
	for y in range(size):
		for x in range(size):
			var cx := int(x / float(scale_px)) % 64
			var cy := int(y / float(scale_px)) % 64
			var n: float = cells[cy * 64 + cx]
			var fine := rng.randf() * 0.35
			var v := 1.0 - variation * 0.5 + variation * (n * 0.65 + fine)
			if stripes:
				v *= 0.92 + 0.08 * sin(float(y) * 0.55)
			img.set_pixel(x, y, Color(base.r * v, base.g * v, base.b * v))
	return ImageTexture.create_from_image(img)

static func _normal_from_noise(seed_value: int, strength: float) -> ImageTexture:
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var h: Array = []
	for i in range(size * size):
		h.append(rng.randf())
	for y in range(size):
		for x in range(size):
			var dx: float = (h[y * size + (x + 1) % size] - h[y * size + (x - 1 + size) % size]) * strength
			var dy: float = (h[((y + 1) % size) * size + x] - h[((y - 1 + size) % size) * size + x]) * strength
			var n := Vector3(-dx, -dy, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	return ImageTexture.create_from_image(img)

static func _mat(tex: Texture2D, rough: float, normal_tex: Texture2D = null, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metallic
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if normal_tex:
		m.normal_enabled = true
		m.normal_texture = normal_tex
		m.normal_scale = 0.6
	return m

static func make_all() -> Dictionary:
	var n1 := _normal_from_noise(11, 1.4)
	var n2 := _normal_from_noise(23, 2.2)
	var mats := {}
	mats["wall"] = _mat(_noise_texture(Color(1, 1, 1), 0.16, 16, 101), 0.92, n1)
	mats["brick"] = _mat(_noise_texture(Color(1, 1, 1), 0.30, 8, 102, true), 0.95, n2)
	mats["stone"] = _mat(_noise_texture(Color(1, 1, 1), 0.34, 22, 103), 0.97, n2)
	mats["roof"] = _mat(_noise_texture(Color(1, 1, 1), 0.28, 6, 104, true), 0.90, n2)
	mats["asphalt"] = _mat(_noise_texture(Color(1, 1, 1), 0.22, 4, 105), 0.96, n1)
	mats["sidewalk"] = _mat(_noise_texture(Color(1, 1, 1), 0.14, 32, 106), 0.94, n1)
	mats["ground"] = _mat(_noise_texture(Color(1, 1, 1), 0.30, 10, 107), 1.0, n1)
	mats["industrial"] = _mat(_noise_texture(Color(1, 1, 1), 0.18, 12, 108, true), 0.55, n1, 0.35)
	var win := StandardMaterial3D.new()
	win.albedo_color = Color(0.10, 0.16, 0.22)
	win.roughness = 0.15
	win.metallic = 0.6
	win.emission_enabled = true
	win.emission = Color(1.0, 0.72, 0.35)
	win.emission_energy_multiplier = 0.0
	mats["window"] = win
	var water := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec4 shallow : source_color = vec4(0.12, 0.35, 0.42, 0.88);
uniform vec4 deep : source_color = vec4(0.03, 0.16, 0.24, 0.94);
void vertex() { VERTEX.y += sin(TIME * 1.6 + VERTEX.x * 0.25 + VERTEX.z * 0.31) * 0.045; }
void fragment() {
	float w = sin(UV.x * 40.0 + TIME * 1.3) * sin(UV.y * 34.0 - TIME * 1.1);
	ALBEDO = mix(deep.rgb, shallow.rgb, 0.5 + 0.5 * w);
	ALPHA = 0.92;
	ROUGHNESS = 0.08;
	METALLIC = 0.05;
	SPECULAR = 0.9;
	NORMAL_MAP = vec3(0.5 + 0.08 * sin(UV.x * 90.0 + TIME * 2.0), 0.5 + 0.08 * cos(UV.y * 80.0 - TIME * 1.7), 1.0);
}
"""
	water.shader = sh
	mats["water"] = water
	return mats

static func solid(color: Color, rough: float = 0.8, metallic: float = 0.0, emission: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metallic
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m
