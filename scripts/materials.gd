class_name MaterialsFactory
extends RefCounted
## Materiales PBR con texturas procedurales generadas por código (sin assets externos).
##
## Cada patrón (enfoscado, ladrillo, piedra, teja, asfalto…) genera albedo +
## mapa de alturas; la normal se deriva de la altura, así el relieve coincide
## con el dibujo (juntas de ladrillo, filas de teja, losas de acera…).
## Todas las texturas llevan mipmaps: en Web/móvil evita shimmer y ahorra
## ancho de banda de muestreo. El color final lo aporta el vértice
## (vertex_color_use_as_albedo), así un mismo material sirve para toda la
## paleta del Bajo Aragón variando el color por edificio/prop.

# Paleta Bajo Aragón: ocres, cal, siena, ladrillo mudéjar, verdes de huerta.
const WALL_COLORS := [
	Color(0.93, 0.88, 0.78), Color(0.89, 0.79, 0.65), Color(0.95, 0.91, 0.83),
	Color(0.84, 0.71, 0.57), Color(0.90, 0.80, 0.70), Color(0.79, 0.67, 0.58),
	Color(0.94, 0.84, 0.68), Color(0.86, 0.75, 0.62), Color(0.88, 0.76, 0.66),
	Color(0.82, 0.72, 0.60), Color(0.91, 0.85, 0.74), Color(0.76, 0.64, 0.55),
]
const BRICK_COLORS := [
	Color(0.74, 0.50, 0.40), Color(0.70, 0.46, 0.36), Color(0.78, 0.55, 0.42),
	Color(0.66, 0.44, 0.36),
]
const ROOF_COLORS := [
	Color(0.66, 0.36, 0.25), Color(0.59, 0.32, 0.23), Color(0.71, 0.42, 0.29),
	Color(0.54, 0.33, 0.26), Color(0.63, 0.38, 0.27),
]
const SHUTTER_COLORS := [
	Color(0.32, 0.45, 0.36), Color(0.45, 0.34, 0.24), Color(0.62, 0.64, 0.62),
	Color(0.36, 0.42, 0.48), Color(0.55, 0.40, 0.30), Color(0.85, 0.83, 0.78),
]
const AWNING_COLORS := [
	Color(0.72, 0.30, 0.24), Color(0.28, 0.45, 0.38), Color(0.85, 0.72, 0.50),
	Color(0.30, 0.40, 0.58), Color(0.78, 0.55, 0.28),
]
const CAR_COLORS := [
	Color(0.85, 0.86, 0.87), Color(0.25, 0.27, 0.30), Color(0.55, 0.58, 0.62),
	Color(0.62, 0.20, 0.18), Color(0.20, 0.32, 0.52), Color(0.35, 0.45, 0.38),
	Color(0.75, 0.68, 0.55), Color(0.15, 0.16, 0.18), Color(0.70, 0.45, 0.25),
	Color(0.45, 0.55, 0.65),
]

# ---------------------------------------------------------------- ruido valor

static func _noise_grids(seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var grids: Array = []
	for cells in [4, 8, 16, 32, 64]:
		var g := PackedFloat32Array()
		g.resize(cells * cells)
		for i in range(cells * cells):
			g[i] = rng.randf()
		grids.append(g)
	return grids

static func _sample_grid(g: PackedFloat32Array, cells: int, u: float, v: float) -> float:
	var x := u * float(cells)
	var y := v * float(cells)
	var x0 := int(floorf(x)) % cells
	var y0 := int(floorf(y)) % cells
	var x1 := (x0 + 1) % cells
	var y1 := (y0 + 1) % cells
	var fx := x - floorf(x)
	var fy := y - floorf(y)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := lerpf(g[y0 * cells + x0], g[y0 * cells + x1], fx)
	var b := lerpf(g[y1 * cells + x0], g[y1 * cells + x1], fx)
	return lerpf(a, b, fy)

static func _fbm(grids: Array, u: float, v: float) -> float:
	return _sample_grid(grids[0], 4, u, v) * 0.42 \
		+ _sample_grid(grids[1], 8, u, v) * 0.28 \
		+ _sample_grid(grids[2], 16, u, v) * 0.17 \
		+ _sample_grid(grids[3], 32, u, v) * 0.09 \
		+ _sample_grid(grids[4], 64, u, v) * 0.04

static func _cell_hash(cx: int, cy: int, seed_value: int) -> float:
	var h := (cx * 374761393 + cy * 668265263 + seed_value * 974634211) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h % 10000) / 10000.0

# ------------------------------------------------------------------- patrones
# Devuelve [Image albedo RGBA, PackedFloat32Array alturas 0..1].
# El albedo es casi blanco (multiplica el color de vértice) salvo patrones
# con color propio (solar, ventana, puerta, grafiti).

static func _pattern(kind: String, size: int, seed_value: int) -> Array:
	var grids := _noise_grids(seed_value)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var heights := PackedFloat32Array()
	heights.resize(size * size)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7 + 13
	for y in range(size):
		var v := float(y) / float(size)
		for x in range(size):
			var u := float(x) / float(size)
			var n := _fbm(grids, u, v)
			var shade := 0.92 + 0.16 * n
			var height := n
			var col := Color(shade, shade, shade, 1.0)
			match kind:
				"plaster":
					# Manchas de humedad + churretes verticales + grano fino.
					var blotch := _sample_grid(grids[1], 8, u, v)
					var streak := _sample_grid(grids[3], 32, u * 6.0, v * 0.35)
					shade = 0.90 + 0.14 * n - 0.06 * smoothstep(0.62, 0.85, blotch) \
						- 0.04 * smoothstep(0.68, 0.9, streak) + (rng.randf() - 0.5) * 0.03
					height = 0.55 + 0.3 * n
					col = Color(shade, shade * 0.995, shade * 0.98, 1.0)
				"brick":
					var rows := 16.0
					var cols := 5.0
					var row := floorf(v * rows)
					var uu := u * cols + (0.5 if int(row) % 2 == 1 else 0.0)
					var col_i := floorf(uu)
					var fx := uu - col_i
					var fy := v * rows - row
					var mortar := fx < 0.045 or fx > 0.985 or fy < 0.10 or fy > 0.96
					var tint := 0.82 + 0.30 * _cell_hash(int(col_i) % 5, int(row), seed_value)
					if mortar:
						shade = 1.02 + 0.08 * n
						height = 0.25
						col = Color(shade, shade * 0.97, shade * 0.92, 1.0)
					else:
						shade = tint * (0.90 + 0.18 * n)
						height = 0.75 + 0.2 * n
						col = Color(shade, shade * 0.96, shade * 0.93, 1.0)
				"stone":
					var rows := 8.0
					var cols := 4.0
					var row := floorf(v * rows)
					var uu := u * cols + (0.5 if int(row) % 2 == 1 else 0.0)
					var col_i := floorf(uu)
					var fx := uu - col_i
					var fy := v * rows - row
					var joint := fx < 0.02 or fx > 0.99 or fy < 0.035 or fy > 0.985
					var tint := 0.86 + 0.22 * _cell_hash(int(col_i) % 4, int(row), seed_value)
					shade = (0.78 + 0.1 * n) if joint else tint * (0.88 + 0.22 * n)
					height = 0.3 if joint else 0.7 + 0.3 * n
					col = Color(shade, shade * 0.98, shade * 0.94, 1.0)
				"roof":
					# Teja árabe: filas con sombra + curvatura por canal.
					var rows := 8.0
					var cols := 12.0
					var row := floorf(v * rows)
					var fy := v * rows - row
					var fx := u * cols - floorf(u * cols)
					var curve := sin(fx * PI)
					var tint := 0.84 + 0.28 * _cell_hash(int(floorf(u * cols)) % 12, int(row), seed_value)
					shade = tint * (0.72 + 0.38 * curve) * (0.92 + 0.14 * n)
					if fy > 0.86:
						shade *= 0.62  # sombra bajo la fila superior
					height = curve * 0.7 + fy * 0.3
					col = Color(shade, shade * 0.97, shade * 0.95, 1.0)
				"asphalt":
					var patch := _sample_grid(grids[0], 4, u, v)
					var grain := rng.randf()
					shade = 0.86 + 0.20 * n + 0.16 * (grain - 0.5) \
						- 0.14 * smoothstep(0.66, 0.85, patch)
					height = 0.5 + 0.35 * grain
					col = Color(shade, shade, shade * 1.01, 1.0)
				"sidewalk":
					var fx := u * 2.0 - floorf(u * 2.0)
					var fy := v * 2.0 - floorf(v * 2.0)
					var joint := fx < 0.018 or fx > 0.99 or fy < 0.018 or fy > 0.99
					shade = (0.70 + 0.08 * n) if joint else 0.92 + 0.13 * n + (rng.randf() - 0.5) * 0.04
					height = 0.35 if joint else 0.65 + 0.2 * n
					col = Color(shade, shade * 0.99, shade * 0.97, 1.0)
				"ground":
					var dry := _sample_grid(grids[1], 8, u, v)
					shade = 0.82 + 0.30 * n
					col = Color(shade, shade * (0.94 + 0.08 * dry), shade * (0.86 + 0.10 * dry), 1.0)
					height = 0.4 + 0.5 * n
				"field":
					# Surcos de huerta: filas alternas tierra/cultivo.
					var row := sin(v * TAU * 7.0)
					shade = 0.80 + 0.26 * n + 0.10 * row
					col = Color(shade, shade * 1.02, shade * 0.90, 1.0)
					height = 0.5 + 0.3 * row
				"industrial":
					# Chapa grecada vertical + junta horizontal de panel.
					var grec := sin(u * TAU * 14.0)
					shade = 0.86 + 0.16 * grec + 0.08 * n
					if absf(v * 3.0 - round(v * 3.0)) < 0.012:
						shade *= 0.72
					height = 0.5 + 0.45 * grec
					col = Color(shade, shade, shade * 1.01, 1.0)
				"shutter":
					var slat := v * 18.0 - floorf(v * 18.0)
					shade = 0.78 + 0.30 * slat + 0.06 * n
					if slat > 0.92:
						shade *= 0.55
					height = slat
					col = Color(shade, shade, shade, 1.0)
				"awning":
					var stripe := int(floorf(u * 8.0)) % 2
					shade = (0.98 if stripe == 0 else 0.72) * (0.94 + 0.10 * n)
					height = 0.5
					col = Color(shade, shade, shade, 1.0)
				"solar":
					var cx := u * 6.0 - floorf(u * 6.0)
					var cy := v * 10.0 - floorf(v * 10.0)
					var frame := cx < 0.05 or cx > 0.97 or cy < 0.04 or cy > 0.98
					if frame:
						col = Color(0.75, 0.78, 0.80, 1.0)
						height = 0.8
					else:
						var sheen := 0.5 + 0.5 * sin((u + v) * 9.0)
						col = Color(0.08 + 0.05 * sheen, 0.16 + 0.08 * sheen, 0.34 + 0.14 * sheen, 1.0)
						height = 0.55
				"detail":
					shade = 0.94 + 0.10 * n
					height = 0.5 + 0.2 * n
					col = Color(shade, shade, shade, 1.0)
				"railing":
					# Barandilla con alfa: barrotes + pasamanos (alpha scissor).
					var bar := (x % 16) < 5
					var rail := y < 10 or y > size - 12 or (y > size / 2 - 4 and y < size / 2 + 4)
					if bar or rail:
						col = Color(0.92, 0.92, 0.92, 1.0)
						height = 0.7
					else:
						col = Color(0, 0, 0, 0)
						height = 0.0
				"window":
					col = _window_pixel(u, v, n)
					height = 0.5
				"door":
					col = _door_pixel(u, v, n)
					height = 0.5
			img.set_pixel(x, y, col)
			heights[y * size + x] = height
	return [img, heights]

static func _window_pixel(u: float, v: float, n: float) -> Color:
	# Marco oscuro, cristal con degradado y parteluz en cruz. UV 0..1 por ventana.
	var frame := u < 0.07 or u > 0.93 or v < 0.05 or v > 0.95 \
		or absf(u - 0.5) < 0.025 or absf(v - 0.42) < 0.02
	if frame:
		return Color(0.23, 0.19, 0.16, 1.0)
	var grad := 0.55 + 0.45 * (1.0 - v)
	var glint := smoothstep(0.75, 1.0, 1.0 - absf(u + v - 1.15)) * 0.25
	return Color(0.30 * grad + glint, 0.42 * grad + glint, 0.52 * grad + glint + 0.03 * n, 1.0)

static func _door_pixel(u: float, v: float, n: float) -> Color:
	# Puerta de madera con marco de piedra y herrajes. UV 0..1 (v=0 arriba).
	if u < 0.06 or u > 0.94 or v < 0.03:
		return Color(0.72, 0.66, 0.56, 1.0)
	var plank := int(floorf(u * 5.0))
	var seam := (u * 5.0 - floorf(u * 5.0)) < 0.05
	var shade := (0.62 if seam else 0.86 + 0.10 * _cell_hash(plank, 3, 77)) * (0.92 + 0.12 * n)
	if v > 0.42 and v < 0.48:
		shade *= 0.55  # travesaño
	var knob := Vector2(u - 0.84, (v - 0.52) * 2.0).length() < 0.045
	if knob:
		return Color(0.75, 0.62, 0.30, 1.0)
	return Color(shade, shade * 0.97, shade * 0.94, 1.0)

static func _grass_texture(size: int = 128) -> ImageTexture:
	# Matas de hierba con alfa para quads cruzados instanciados.
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var blades: Array = []
	for i in range(34):
		blades.append([rng.randf(), rng.randf_range(-0.22, 0.22),
			rng.randf_range(0.55, 1.0), rng.randf_range(0.35, 0.75)])
	for y in range(size):
		var v := 1.0 - float(y) / float(size)  # 0 abajo, 1 arriba
		for x in range(size):
			var u := float(x) / float(size)
			var col := Color(0, 0, 0, 0)
			for b in blades:
				var top: float = b[2]
				if v > top:
					continue
				var cx: float = b[0] + b[1] * (v / top) * (v / top)
				var width := 0.016 * (1.0 - v / top) + 0.002
				if absf(u - cx) < width:
					var g: float = b[3] * (0.55 + 0.65 * v / top)
					col = Color(g * 0.55, g, g * 0.38, 1.0)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _graffiti_texture() -> ImageTexture:
	# Ojo de Buñuel pintado en un muro: almendra, iris, pestañas y churretes.
	var w := 512
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1930
	for y in range(h):
		for x in range(w):
			var u := (float(x) / float(w) - 0.5) * 2.0
			var v := (float(y) / float(h) - 0.5) * 2.0
			var col := Color(0, 0, 0, 0)
			# Salpicaduras de fondo (teal / rojo apagado).
			var splash := sin(u * 7.0 + v * 3.0) * sin(v * 9.0 - u * 2.0)
			if splash > 0.86 and Vector2(u, v).length() < 1.05:
				col = Color(0.16, 0.45, 0.48, 0.55)
			# Almendra del ojo.
			var almond := pow(absf(u), 2.6) + pow(absf(v) * 2.15, 2.2)
			if almond < 1.0:
				col = Color(0.94, 0.92, 0.86, 0.96)
			if almond > 0.86 and almond < 1.12:
				col = Color(0.10, 0.09, 0.10, 0.97)  # contorno
			# Iris y pupila.
			var d := Vector2(u, v * 1.15).length()
			if d < 0.34:
				col = Color(0.25, 0.45, 0.62, 0.98)
			if d < 0.17:
				col = Color(0.05, 0.05, 0.07, 0.99)
			if Vector2(u - 0.09, v + 0.10).length() < 0.055:
				col = Color(1, 1, 1, 0.95)
			# Pestañas superiores.
			if v < -0.30 and v > -0.62:
				var lash := absf(fmod(u * 5.5 + 0.5, 1.0) - 0.5)
				var lid := -0.30 - 0.20 * (1.0 - u * u)
				if lash < 0.06 and v < lid and v > lid - 0.22 and absf(u) < 0.85:
					col = Color(0.10, 0.09, 0.10, 0.95)
			# Churretes de pintura bajo el ojo.
			if v > 0.42 and v < 0.95:
				var drip := absf(fmod(u * 9.0 + 0.3, 1.0) - 0.5)
				if drip < 0.035 and absf(u) < 0.7 and rng.randf() > 0.25:
					col = Color(0.55, 0.16, 0.14, 0.75)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _normal_from_heights(heights: PackedFloat32Array, size: int, strength: float) -> ImageTexture:
	# Reduce a 128 y deriva la normal por diferencias centrales con wrap.
	var half := size / 2
	var img := Image.create(half, half, false, Image.FORMAT_RGB8)
	var h := PackedFloat32Array()
	h.resize(half * half)
	for y in range(half):
		for x in range(half):
			var s := heights[(y * 2) * size + x * 2] + heights[(y * 2) * size + x * 2 + 1] \
				+ heights[(y * 2 + 1) * size + x * 2] + heights[(y * 2 + 1) * size + x * 2 + 1]
			h[y * half + x] = s * 0.25
	for y in range(half):
		for x in range(half):
			var dx := (h[y * half + (x + 1) % half] - h[y * half + (x - 1 + half) % half]) * strength
			var dy := (h[((y + 1) % half) * half + x] - h[((y - 1 + half) % half) * half + x]) * strength
			var n := Vector3(-dx, dy, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _mat(kind: String, rough: float, seed_value: int, normal_strength: float = 1.6,
		metallic: float = 0.0, alpha_scissor: bool = false, repeat: bool = true) -> StandardMaterial3D:
	var size := 256
	var pat := _pattern(kind, size, seed_value)
	var img: Image = pat[0]
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metallic
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.texture_repeat = 1 if repeat else 0  # TextureRepeat: enabled/disabled
	if normal_strength > 0.0:
		m.normal_enabled = true
		m.normal_texture = _normal_from_heights(pat[1], size, normal_strength)
		m.normal_scale = 0.85
	if alpha_scissor:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.45
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func make_all() -> Dictionary:
	var mats := {}
	mats["wall"] = _mat("plaster", 0.93, 101, 1.1)
	mats["brick"] = _mat("brick", 0.95, 102, 2.4)
	mats["stone"] = _mat("stone", 0.97, 103, 2.2)
	mats["roof"] = _mat("roof", 0.92, 104, 2.6)
	mats["asphalt"] = _mat("asphalt", 0.97, 105, 1.2)
	mats["sidewalk"] = _mat("sidewalk", 0.94, 106, 1.4)
	mats["ground"] = _mat("ground", 1.0, 107, 1.0)
	mats["field"] = _mat("field", 1.0, 109, 1.2)
	mats["industrial"] = _mat("industrial", 0.52, 108, 1.8, 0.35)
	mats["detail"] = _mat("detail", 0.82, 110, 0.7)
	(mats["detail"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["shutter"] = _mat("shutter", 0.75, 111, 1.6)
	mats["awning"] = _mat("awning", 0.90, 112, 0.0)
	(mats["awning"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["solar"] = _mat("solar", 0.28, 113, 0.8, 0.45)
	(mats["solar"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["railing"] = _mat("railing", 0.55, 114, 0.0, 0.45, true)
	mats["door"] = _mat("door", 0.85, 115, 1.0, 0.0, false, false)
	# Ventana: cristal con marco; de noche main sube emission_energy_multiplier
	# y la textura de emisión hace que brille el cristal, no todo el quad.
	var win := _mat("window", 0.18, 116, 0.0, 0.35, false, false)
	win.emission_enabled = true
	win.emission = Color(1.0, 0.72, 0.35)
	win.emission_texture = win.albedo_texture
	win.emission_energy_multiplier = 0.0
	mats["window"] = win
	# Grafiti ojo (alfa, sin repetir).
	var graf := StandardMaterial3D.new()
	graf.albedo_texture = _graffiti_texture()
	graf.vertex_color_use_as_albedo = true
	graf.roughness = 0.95
	graf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	graf.alpha_scissor_threshold = 0.35
	graf.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	graf.texture_repeat = 0
	mats["graffiti"] = graf
	# Hierba instanciada (quads cruzados).
	var grass := StandardMaterial3D.new()
	grass.albedo_texture = _grass_texture()
	grass.vertex_color_use_as_albedo = true
	grass.roughness = 1.0
	grass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	grass.alpha_scissor_threshold = 0.45
	grass.cull_mode = BaseMaterial3D.CULL_DISABLED
	grass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["grass"] = grass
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
	if color.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m
