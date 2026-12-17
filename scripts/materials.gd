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
# Mismo número de entradas que antes (el hash de elección no se desplaza en
# bloque); solo se abre el abanico de tono: cal fría, ocre dorado, rosa
# tierra y un gris verdoso de casa de labranza.
const WALL_COLORS := [
	Color(0.94, 0.89, 0.79), Color(0.90, 0.79, 0.63), Color(0.96, 0.92, 0.85),
	Color(0.85, 0.70, 0.54), Color(0.91, 0.80, 0.68), Color(0.78, 0.65, 0.55),
	Color(0.95, 0.83, 0.64), Color(0.86, 0.74, 0.60), Color(0.89, 0.77, 0.68),
	Color(0.80, 0.71, 0.60), Color(0.92, 0.85, 0.73), Color(0.74, 0.62, 0.53),
]
const BRICK_COLORS := [
	Color(0.76, 0.50, 0.39), Color(0.70, 0.45, 0.35), Color(0.80, 0.56, 0.42),
	Color(0.64, 0.42, 0.34),
]
const ROOF_COLORS := [
	Color(0.68, 0.36, 0.24), Color(0.58, 0.31, 0.22), Color(0.73, 0.43, 0.28),
	Color(0.52, 0.32, 0.25), Color(0.64, 0.38, 0.26),
]
const SHUTTER_COLORS := [
	Color(0.27, 0.42, 0.32), Color(0.44, 0.32, 0.22), Color(0.60, 0.62, 0.60),
	Color(0.31, 0.40, 0.50), Color(0.56, 0.39, 0.28), Color(0.86, 0.83, 0.77),
]
const AWNING_COLORS := [
	Color(0.74, 0.29, 0.23), Color(0.25, 0.44, 0.36), Color(0.87, 0.72, 0.48),
	Color(0.27, 0.39, 0.60), Color(0.80, 0.54, 0.26),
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
	# Núcleo optimizado: el fbm se evalúa con tablas separables por octava
	# (índices/pesos X por columna e Y por fila precalculados), sin llamadas
	# a función por píxel. Las componentes de octava (o8/o16/o32/o64) se
	# reutilizan como manchas/suciedad en vez de remuestrear la rejilla.
	# Mismos valores que _fbm/_sample_grid: el aspecto no cambia.
	var grids := _noise_grids(seed_value)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var heights := PackedFloat32Array()
	heights.resize(size * size)
	var kind_id: int = {"plaster": 0, "brick": 1, "stone": 2, "roof": 3,
		"asphalt": 4, "sidewalk": 5, "ground": 6, "field": 7, "industrial": 8,
		"shutter": 9, "awning": 10, "solar": 11, "detail": 12, "railing": 13,
		"window": 14, "door": 15}.get(kind, 12)
	# Tablas X por octava [4, 8, 16, 32, 64].
	var g: Array = grids
	var tx0: Array = []
	var tx1: Array = []
	var tfx: Array = []
	for cells in [4, 8, 16, 32, 64]:
		var x0s := PackedInt32Array()
		var x1s := PackedInt32Array()
		var fxs := PackedFloat32Array()
		x0s.resize(size); x1s.resize(size); fxs.resize(size)
		for x in range(size):
			var xf := float(x) / float(size) * float(cells)
			var xi := int(floorf(xf))
			var f := xf - floorf(xf)
			x0s[x] = xi % cells
			x1s[x] = (xi + 1) % cells
			fxs[x] = f * f * (3.0 - 2.0 * f)
		tx0.append(x0s); tx1.append(x1s); tfx.append(fxs)
	var g0: PackedFloat32Array = g[0]
	var g1: PackedFloat32Array = g[1]
	var g2: PackedFloat32Array = g[2]
	var g3: PackedFloat32Array = g[3]
	var g4: PackedFloat32Array = g[4]
	var x00: PackedInt32Array = tx0[0]; var x01: PackedInt32Array = tx1[0]
	var xf0: PackedFloat32Array = tfx[0]
	var x10: PackedInt32Array = tx0[1]; var x11: PackedInt32Array = tx1[1]
	var xf1: PackedFloat32Array = tfx[1]
	var x20: PackedInt32Array = tx0[2]; var x21: PackedInt32Array = tx1[2]
	var xf2: PackedFloat32Array = tfx[2]
	var x30: PackedInt32Array = tx0[3]; var x31: PackedInt32Array = tx1[3]
	var xf3: PackedFloat32Array = tfx[3]
	var x40: PackedInt32Array = tx0[4]; var x41: PackedInt32Array = tx1[4]
	var xf4: PackedFloat32Array = tfx[4]
	for y in range(size):
		var v := float(y) / float(size)
		# Filas/pesos Y por octava.
		var rows: Array = []
		var fys: Array = []
		for cells in [4, 8, 16, 32, 64]:
			var yf := v * float(cells)
			var yi := int(floorf(yf))
			var f := yf - floorf(yf)
			rows.append([(yi % cells) * cells, ((yi + 1) % cells) * cells])
			fys.append(f * f * (3.0 - 2.0 * f))
		var r00: int = rows[0][0]; var r01: int = rows[0][1]; var fy0: float = fys[0]
		var r10: int = rows[1][0]; var r11: int = rows[1][1]; var fy1: float = fys[1]
		var r20: int = rows[2][0]; var r21: int = rows[2][1]; var fy2: float = fys[2]
		var r30: int = rows[3][0]; var r31: int = rows[3][1]; var fy3: float = fys[3]
		var r40: int = rows[4][0]; var r41: int = rows[4][1]; var fy4: float = fys[4]
		for x in range(size):
			var u := float(x) / float(size)
			var a0 := g0[r00 + x00[x]] + (g0[r00 + x01[x]] - g0[r00 + x00[x]]) * xf0[x]
			var b0 := g0[r01 + x00[x]] + (g0[r01 + x01[x]] - g0[r01 + x00[x]]) * xf0[x]
			var o4 := a0 + (b0 - a0) * fy0
			var a1 := g1[r10 + x10[x]] + (g1[r10 + x11[x]] - g1[r10 + x10[x]]) * xf1[x]
			var b1 := g1[r11 + x10[x]] + (g1[r11 + x11[x]] - g1[r11 + x10[x]]) * xf1[x]
			var o8 := a1 + (b1 - a1) * fy1
			var a2 := g2[r20 + x20[x]] + (g2[r20 + x21[x]] - g2[r20 + x20[x]]) * xf2[x]
			var b2 := g2[r21 + x20[x]] + (g2[r21 + x21[x]] - g2[r21 + x20[x]]) * xf2[x]
			var o16 := a2 + (b2 - a2) * fy2
			var a3 := g3[r30 + x30[x]] + (g3[r30 + x31[x]] - g3[r30 + x30[x]]) * xf3[x]
			var b3 := g3[r31 + x30[x]] + (g3[r31 + x31[x]] - g3[r31 + x30[x]]) * xf3[x]
			var o32 := a3 + (b3 - a3) * fy3
			var a4 := g4[r40 + x40[x]] + (g4[r40 + x41[x]] - g4[r40 + x40[x]]) * xf4[x]
			var b4 := g4[r41 + x40[x]] + (g4[r41 + x41[x]] - g4[r41 + x40[x]]) * xf4[x]
			var o64 := a4 + (b4 - a4) * fy4
			var n := o4 * 0.42 + o8 * 0.28 + o16 * 0.17 + o32 * 0.09 + o64 * 0.04
			var shade := 0.92 + 0.16 * n
			var height := n
			var col := Color(shade, shade, shade, 1.0)
			match kind_id:
				0:  # plaster
					# Humedad parda + churretes + eflorescencia salina
					# clara + microfisuras (cresta del ruido) + grano.
					var streak := _sample_grid(grids[3], 32, u * 6.0, v * 0.35)
					var salt := smoothstep(0.70, 0.92, o16)
					var crack := smoothstep(0.035, 0.0, absf(n - 0.52)) \
						* smoothstep(0.55, 0.8, o8)
					var damp := smoothstep(0.62, 0.88, o8)
					shade = 0.90 + 0.14 * n - 0.07 * damp \
						- 0.045 * smoothstep(0.68, 0.9, streak) \
						+ 0.05 * salt - 0.10 * crack \
						+ ((o64 * 13.73 + o32 * 7.31 - floorf(o64 * 13.73 + o32 * 7.31)) - 0.5) * 0.03
					height = 0.55 + 0.3 * n - 0.25 * crack
					col = Color(shade, shade * (0.995 - 0.03 * damp),
						shade * (0.98 - 0.07 * damp), 1.0)
				1:  # brick
					var rows_b := 16.0
					var cols_b := 5.0
					var row := floorf(v * rows_b)
					var uu := u * cols_b + (0.5 if int(row) % 2 == 1 else 0.0)
					var col_i := floorf(uu)
					var fx := uu - col_i
					var fy := v * rows_b - row
					var mortar := fx < 0.045 or fx > 0.985 or fy < 0.10 or fy > 0.96
					var bh := _cell_hash(int(col_i) % 5, int(row), seed_value)
					var tint := 0.82 + 0.30 * bh
					if bh > 0.93:
						tint *= 0.70  # ladrillo quemado ocasional
					elif bh < 0.07:
						tint *= 1.14  # ladrillo pálido ocasional
					if mortar:
						shade = 1.00 + 0.08 * n \
							+ ((o64 * 11.17 - floorf(o64 * 11.17)) - 0.5) * 0.05
						height = 0.25
						col = Color(shade, shade * 0.96, shade * 0.88, 1.0)
					else:
						var edge_ao := 0.90 + 0.10 * smoothstep(0.10, 0.30, fy)
						shade = tint * (0.90 + 0.18 * n) * edge_ao
						height = 0.75 + 0.2 * n
						col = Color(shade, shade * (0.93 + 0.05 * bh),
							shade * (0.90 + 0.04 * bh), 1.0)
				2:  # stone
					var rows_s := 8.0
					var cols_s := 4.0
					var row := floorf(v * rows_s)
					var uu := u * cols_s + (0.5 if int(row) % 2 == 1 else 0.0)
					var col_i := floorf(uu)
					var fx := uu - col_i
					var fy := v * rows_s - row
					var joint := fx < 0.02 or fx > 0.99 or fy < 0.035 or fy > 0.985
					var bh := _cell_hash(int(col_i) % 4, int(row), seed_value)
					var tint := 0.84 + 0.26 * bh
					var pit := smoothstep(0.78, 0.95, o64)
					var near_joint := minf(minf(fx, 1.0 - fx) * 4.0,
						minf(fy, 1.0 - fy) * 8.0)
					shade = (0.74 + 0.1 * n) if joint else \
						tint * (0.88 + 0.22 * n) * (0.92 + 0.08 * clampf(near_joint, 0.0, 1.0)) \
						- 0.05 * pit
					height = 0.3 if joint else 0.7 + 0.3 * n - 0.2 * pit
					col = Color(shade, shade * (0.97 + 0.02 * bh),
						shade * (0.92 + 0.05 * bh), 1.0)
				3:  # roof: teja árabe, filas con sombra + curvatura
					var rows_r := 8.0
					var cols_r := 12.0
					var row := floorf(v * rows_r)
					var fy := v * rows_r - row
					var fx := u * cols_r - floorf(u * cols_r)
					var curve := sin(fx * PI)
					var th := _cell_hash(int(floorf(u * cols_r)) % 12, int(row), seed_value)
					var tint := 0.82 + 0.32 * th
					if th > 0.94:
						tint *= 1.18  # teja repuesta, más nueva
					var moss := smoothstep(0.66, 0.9, o8) * (1.0 - curve) * 0.8
					shade = tint * (0.70 + 0.42 * curve) * (0.92 + 0.14 * n)
					if fy > 0.84:
						shade *= 0.60  # sombra bajo la fila superior
					height = curve * 0.7 + fy * 0.3
					col = Color(shade * (1.0 - 0.35 * moss),
						shade * (0.97 - 0.05 * moss), shade * (0.94 - 0.30 * moss), 1.0)
				4:  # asphalt
					var grain := (o64 * 17.31 + o32 * 9.17 - floorf(o64 * 17.31 + o32 * 9.17))
					var crack := smoothstep(0.025, 0.0, absf(n - 0.48))
					var aggregate := 0.22 if grain > 0.93 else 0.0
					shade = 0.86 + 0.20 * n + 0.16 * (grain - 0.5) \
						- 0.14 * smoothstep(0.66, 0.85, o4) \
						- 0.20 * crack + aggregate
					height = 0.5 + 0.35 * grain - 0.3 * crack
					col = Color(shade, shade, shade * 1.01, 1.0)
				5:  # sidewalk
					var fx := u * 2.0 - floorf(u * 2.0)
					var fy := v * 2.0 - floorf(v * 2.0)
					var joint := fx < 0.018 or fx > 0.99 or fy < 0.018 or fy > 0.99
					var slab := 0.92 + 0.13 * _cell_hash(int(floorf(u * 2.0)),
						int(floorf(v * 2.0)), seed_value)
					var stain := smoothstep(0.68, 0.92, o16)
					var near := clampf(minf(minf(fx, 1.0 - fx), minf(fy, 1.0 - fy)) * 14.0,
						0.0, 1.0)
					shade = (0.66 + 0.08 * n) if joint else \
						slab * (0.90 + 0.13 * n) * (0.93 + 0.07 * near) - 0.06 * stain \
						+ ((o64 * 13.73 - floorf(o64 * 13.73)) - 0.5) * 0.035
					height = 0.35 if joint else 0.65 + 0.2 * n
					col = Color(shade, shade * 0.99, shade * (0.97 - 0.03 * stain), 1.0)
				6:  # ground: secano, calvas de paja y matas oliváceas
					var scrub := smoothstep(0.62, 0.88, o16)
					var pebble := 0.16 if (o64 * 19.19 - floorf(o64 * 19.19)) > 0.94 else 0.0
					shade = 0.80 + 0.32 * n + pebble
					col = Color(shade * (1.0 - 0.16 * scrub),
						shade * (0.93 + 0.10 * o8 - 0.02 * scrub),
						shade * (0.84 + 0.12 * o8 - 0.20 * scrub), 1.0)
					height = 0.4 + 0.5 * n + pebble
				7:  # field: surcos de huerta
					var row := sin(v * TAU * 7.0)
					shade = 0.78 + 0.24 * n + 0.13 * row + 0.08 * (o16 - 0.5)
					col = Color(shade * (0.96 + 0.06 * row),
						shade * (1.00 + 0.05 * o16), shade * (0.88 + 0.04 * row), 1.0)
					height = 0.5 + 0.34 * row
				8:  # industrial: chapa grecada + óxido
					var grec := sin(u * TAU * 14.0)
					var rust := smoothstep(0.72, 0.95,
						_sample_grid(grids[3], 32, u * 5.0, v * 0.30)) \
						* smoothstep(0.0, 0.25, v * 3.0 - floorf(v * 3.0))
					shade = 0.86 + 0.16 * grec + 0.08 * n
					if absf(v * 3.0 - round(v * 3.0)) < 0.012:
						shade *= 0.70
					height = 0.5 + 0.45 * grec
					col = Color(shade * (1.0 - 0.10 * rust),
						shade * (1.0 - 0.38 * rust), shade * (1.01 - 0.52 * rust), 1.0)
				9:  # shutter
					var slat := v * 18.0 - floorf(v * 18.0)
					var grime := smoothstep(0.7, 0.95,
						_sample_grid(grids[3], 32, u * 4.0, v * 0.4))
					shade = (0.76 + 0.32 * slat + 0.06 * n) * (1.0 - 0.10 * grime)
					if slat > 0.92:
						shade *= 0.52
					height = slat
					col = Color(shade, shade * (1.0 - 0.03 * grime),
						shade * (1.0 - 0.06 * grime), 1.0)
				10:  # awning: rayas con costura y decoloración
					var stripe_f := u * 8.0
					var stripe := int(floorf(stripe_f)) % 2
					var seam := smoothstep(0.06, 0.0, absf(stripe_f - round(stripe_f)))
					shade = (0.99 if stripe == 0 else 0.71) \
						* (0.92 + 0.12 * n + 0.06 * o8) * (1.0 - 0.16 * seam)
					height = 0.5 - 0.12 * seam
					col = Color(shade, shade * 0.995, shade * 0.985, 1.0)
				11:  # solar
					var cx := u * 6.0 - floorf(u * 6.0)
					var cy := v * 10.0 - floorf(v * 10.0)
					var frame := cx < 0.05 or cx > 0.97 or cy < 0.04 or cy > 0.98
					if frame:
						col = Color(0.75, 0.78, 0.80, 1.0)
						height = 0.8
					else:
						var sheen := 0.5 + 0.5 * sin((u + v) * 9.0)
						var bus := smoothstep(0.03, 0.0, absf(cx - 0.5)) * 0.10
						var cell_var := 0.92 + 0.16 * _cell_hash(
							int(floorf(u * 6.0)), int(floorf(v * 10.0)), seed_value)
						col = Color((0.08 + 0.05 * sheen + bus) * cell_var,
							(0.16 + 0.08 * sheen + bus) * cell_var,
							(0.34 + 0.14 * sheen) * cell_var, 1.0)
						height = 0.55
				12:  # detail: superficie neutra cepillada
					var brush := _sample_grid(grids[3], 32, u * 8.0, v * 0.25)
					shade = 0.93 + 0.09 * n + 0.04 * (brush - 0.5)
					height = 0.5 + 0.18 * n
					col = Color(shade, shade, shade * 1.005, 1.0)
				13:  # railing: barrotes + pasamanos con alfa (UV, vale a 128/256)
					var bar := fmod(u * 16.0, 1.0) < 0.32
					var rail := v < 0.04 or v > 0.95 or absf(v - 0.5) < 0.016
					if bar or rail:
						var edge := 0.82 + 0.18 * sin(fmod(u * 16.0, 1.0) / 0.32 * PI) \
							if bar and not rail else 1.0
						shade = 0.92 * edge
						col = Color(shade, shade, shade, 1.0)
						height = 0.7
					else:
						col = Color(0, 0, 0, 0)
						height = 0.0
				14:  # window
					col = _window_pixel(u, v, n)
					height = 0.85 if _window_is_frame(u, v) else 0.35
				15:  # door
					col = _door_pixel(u, v, n)
					height = _door_height(u, v)
			img.set_pixel(x, y, col)
			heights[y * size + x] = height
	return [img, heights]

static func _window_is_frame(u: float, v: float) -> bool:
	return u < 0.07 or u > 0.93 or v < 0.05 or v > 0.95 \
		or absf(u - 0.5) < 0.025 or absf(v - 0.42) < 0.02

static func _window_pixel(u: float, v: float, n: float) -> Color:
	# Marco oscuro, cristal con degradado, visillos laterales cálidos y
	# parteluz en cruz. UV 0..1 por ventana. De noche la emisión usa este
	# mismo albedo: brillan cristal y visillo, no el marco.
	if _window_is_frame(u, v):
		var wood := 0.92 + 0.14 * n
		return Color(0.24 * wood, 0.20 * wood, 0.17 * wood, 1.0)
	var grad := 0.55 + 0.45 * (1.0 - v)
	var glint := smoothstep(0.72, 1.0, 1.0 - absf(u + v - 1.15)) * 0.28
	var glass := Color(0.28 * grad + glint, 0.41 * grad + glint,
		0.52 * grad + glint + 0.03 * n, 1.0)
	# Visillo: franjas laterales con pliegues, tono cálido de interior.
	var curtain := smoothstep(0.30, 0.10, minf(u, 1.0 - u))
	if curtain > 0.0:
		var fold := 0.82 + 0.18 * sin(u * 90.0)
		var cloth := Color(0.62 * fold, 0.54 * fold, 0.42 * fold, 1.0)
		glass = glass.lerp(cloth, curtain * 0.75)
	# Alféizar interior oscuro abajo: da profundidad al hueco.
	glass = glass.lerp(Color(0.10, 0.11, 0.13, 1.0), smoothstep(0.86, 1.0, v) * 0.55)
	return glass

static func _door_height(u: float, v: float) -> float:
	# Marco de piedra y travesaño en relieve, cuarterones retranqueados.
	if u < 0.06 or u > 0.94 or v < 0.03:
		return 0.85
	if v > 0.42 and v < 0.48:
		return 0.75
	var in_panel := (u > 0.16 and u < 0.84) \
		and ((v > 0.10 and v < 0.36) or (v > 0.55 and v < 0.86))
	return 0.38 if in_panel else 0.55

static func _door_pixel(u: float, v: float, n: float) -> Color:
	# Puerta de madera con marco de piedra y herrajes. UV 0..1 (v=0 arriba).
	if u < 0.06 or u > 0.94 or v < 0.03:
		var stone := 0.90 + 0.16 * n
		return Color(0.72 * stone, 0.66 * stone, 0.56 * stone, 1.0)
	var plank := int(floorf(u * 5.0))
	var seam := (u * 5.0 - floorf(u * 5.0)) < 0.05
	# Veta vertical de la madera + cuarterón con sombra interior.
	var grain := 0.94 + 0.10 * sin(u * 160.0 + n * 9.0)
	var shade := (0.60 if seam else 0.84 + 0.12 * _cell_hash(plank, 3, 77)) \
		* (0.92 + 0.12 * n) * grain
	if _door_height(u, v) < 0.45:
		shade *= 0.90
	if v > 0.42 and v < 0.48:
		shade *= 0.55  # travesaño
	if v > 0.93:
		shade *= 0.62  # zócalo de la puerta, rozado por los pies
	var knob := Vector2(u - 0.84, (v - 0.52) * 2.0).length() < 0.045
	if knob:
		return Color(0.78, 0.64, 0.30, 1.0)
	return Color(shade, shade * 0.96, shade * 0.91, 1.0)

static func _grass_texture(size: int = 128) -> ImageTexture:
	# Matas de hierba con alfa para quads cruzados instanciados.
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	# Rasterizar cada brizna solo en su caja envolvente (antes: 128x128x34
	# comprobaciones por píxel en el arranque). Puntas pajizas de secano.
	for i in range(40):
		var bx := rng.randf()
		var lean := rng.randf_range(-0.22, 0.22)
		var top := rng.randf_range(0.55, 1.0)
		var bright := rng.randf_range(0.35, 0.75)
		var dry_tip := rng.randf_range(0.0, 0.55)
		var y_top := int((1.0 - top) * float(size))
		for y in range(y_top, size):
			var v := 1.0 - float(y) / float(size)  # 0 abajo, 1 arriba
			if v > top:
				continue
			var t := v / top
			var cx := bx + lean * t * t
			var width := 0.016 * (1.0 - t) + 0.002
			var x0 := maxi(0, int((cx - width) * float(size)))
			var x1 := mini(size - 1, int((cx + width) * float(size)))
			var g := bright * (0.55 + 0.65 * t)
			var dry := dry_tip * smoothstep(0.55, 1.0, t)
			var col := Color(g * (0.55 + 0.45 * dry), g * (1.0 - 0.18 * dry),
				g * (0.38 - 0.10 * dry), 1.0)
			for x in range(x0, x1 + 1):
				img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _graffiti_texture() -> ImageTexture:
	# Ojo de Buñuel pintado en un muro: almendra, iris, pestañas y churretes.
	# Términos por columna/fila precalculados y distancias al cuadrado.
	var w := 512
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1930
	var us := PackedFloat32Array()
	var almond_u := PackedFloat32Array()
	us.resize(w); almond_u.resize(w)
	for x in range(w):
		var u := (float(x) / float(w) - 0.5) * 2.0
		us[x] = u
		almond_u[x] = pow(absf(u), 2.6)
	for y in range(h):
		var v := (float(y) / float(h) - 0.5) * 2.0
		var almond_v := pow(absf(v) * 2.15, 2.2)
		for x in range(w):
			var u := us[x]
			var col := Color(0, 0, 0, 0)
			# Salpicaduras de fondo (teal / rojo apagado).
			if sin(u * 7.0 + v * 3.0) * sin(v * 9.0 - u * 2.0) > 0.86 \
					and u * u + v * v < 1.1025:
				col = Color(0.16, 0.45, 0.48, 0.55)
			# Almendra del ojo.
			var almond := almond_u[x] + almond_v
			if almond < 1.0:
				col = Color(0.94, 0.92, 0.86, 0.96)
			if almond > 0.86 and almond < 1.12:
				col = Color(0.10, 0.09, 0.10, 0.97)  # contorno
			# Iris y pupila.
			var d2 := u * u + v * v * 1.3225
			if d2 < 0.1156:
				col = Color(0.25, 0.45, 0.62, 0.98)
			if d2 < 0.0289:
				col = Color(0.05, 0.05, 0.07, 0.99)
			var hx := u - 0.09
			var hy := v + 0.10
			if hx * hx + hy * hy < 0.003025:
				col = Color(1, 1, 1, 0.95)
			# Pestañas superiores.
			if v < -0.30 and v > -0.62 and absf(u) < 0.85:
				var lash := absf(fmod(u * 5.5 + 0.5, 1.0) - 0.5)
				var lid := -0.30 - 0.20 * (1.0 - u * u)
				if lash < 0.06 and v < lid and v > lid - 0.22:
					col = Color(0.10, 0.09, 0.10, 0.95)
			# Churretes de pintura bajo el ojo.
			if v > 0.42 and v < 0.95 and absf(u) < 0.7:
				var drip := absf(fmod(u * 9.0 + 0.3, 1.0) - 0.5)
				if drip < 0.035 and rng.randf() > 0.25:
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

## size: los patrones de ruido puro van a 128 (generación 4x más rápida y
## menos VRAM; a la distancia de uso no se distingue), los estructurados
## (ladrillo/teja/piedra/ventana/puerta) quedan a 256. specular: el 0.5 por
## defecto de Godot deja la cal y la teja con brillo de plástico al sol.
static func _mat(kind: String, rough: float, seed_value: int, normal_strength: float = 1.6,
		metallic: float = 0.0, alpha_scissor: bool = false, repeat: bool = true,
		size: int = 256, specular: float = 0.32, normal_scale: float = 0.85) -> StandardMaterial3D:
	var pat := _pattern(kind, size, seed_value)
	var img: Image = pat[0]
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	m.metallic = metallic
	m.metallic_specular = specular
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.texture_repeat = 1 if repeat else 0  # TextureRepeat: enabled/disabled
	if normal_strength > 0.0:
		m.normal_enabled = true
		m.normal_texture = _normal_from_heights(pat[1], size, normal_strength)
		m.normal_scale = normal_scale
	if alpha_scissor:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.45
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func make_all() -> Dictionary:
	var mats := {}
	mats["wall"] = _mat("plaster", 0.93, 101, 1.1, 0.0, false, true, 256, 0.26, 0.55)
	mats["brick"] = _mat("brick", 0.95, 102, 2.4, 0.0, false, true, 256, 0.28, 1.0)
	mats["stone"] = _mat("stone", 0.97, 103, 2.2, 0.0, false, true, 256, 0.26, 1.0)
	mats["roof"] = _mat("roof", 0.92, 104, 2.6, 0.0, false, true, 256, 0.30, 1.0)
	mats["asphalt"] = _mat("asphalt", 0.97, 105, 1.2, 0.0, false, true, 256, 0.24, 0.7)
	mats["sidewalk"] = _mat("sidewalk", 0.94, 106, 1.4, 0.0, false, true, 256, 0.26, 0.8)
	mats["ground"] = _mat("ground", 1.0, 107, 1.0, 0.0, false, true, 128, 0.20, 0.6)
	mats["field"] = _mat("field", 1.0, 109, 1.2, 0.0, false, true, 128, 0.20, 0.6)
	mats["industrial"] = _mat("industrial", 0.52, 108, 1.8, 0.35, false, true, 256, 0.55, 0.9)
	mats["detail"] = _mat("detail", 0.82, 110, 0.7, 0.0, false, true, 128, 0.40, 0.4)
	(mats["detail"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["shutter"] = _mat("shutter", 0.75, 111, 1.6, 0.0, false, true, 128, 0.45, 0.9)
	mats["awning"] = _mat("awning", 0.90, 112, 0.0, 0.0, false, true, 128, 0.25)
	(mats["awning"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["solar"] = _mat("solar", 0.28, 113, 0.8, 0.45, false, true, 128, 0.70, 0.5)
	(mats["solar"] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["railing"] = _mat("railing", 0.55, 114, 0.0, 0.45, true, true, 128, 0.60)
	mats["door"] = _mat("door", 0.85, 115, 1.2, 0.0, false, false, 256, 0.35, 0.7)
	# Ventana: cristal con marco; de noche main sube emission_energy_multiplier
	# y la textura de emisión hace que brille el cristal, no todo el quad.
	var win := _mat("window", 0.16, 116, 1.4, 0.35, false, false, 256, 0.80, 0.6)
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
	graf.metallic_specular = 0.25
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
	grass.metallic_specular = 0.18
	grass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	grass.alpha_scissor_threshold = 0.45
	grass.cull_mode = BaseMaterial3D.CULL_DISABLED
	grass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["grass"] = grass
	var water := ShaderMaterial.new()
	var sh := Shader.new()
	# Agua por posición de mundo (las UV de ribera/fuente/polígono no
	# coinciden): dos octavas de normal animada, fresnel para el brillo
	# rasante y corriente lenta. Sin textura de profundidad (móvil).
	sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
uniform vec4 shallow : source_color = vec4(0.14, 0.38, 0.44, 1.0);
uniform vec4 deep : source_color = vec4(0.03, 0.17, 0.25, 1.0);
uniform vec4 sky_tint : source_color = vec4(0.55, 0.68, 0.78, 1.0);
varying vec3 world_pos;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(TIME * 1.5 + world_pos.x * 0.22 + world_pos.z * 0.29) * 0.035
		+ sin(TIME * 2.3 - world_pos.x * 0.41 + world_pos.z * 0.17) * 0.018;
}
void fragment() {
	vec2 p = world_pos.xz;
	float flow = sin(p.x * 0.55 + TIME * 0.9) * sin(p.y * 0.47 - TIME * 0.7);
	float ripple = sin(p.x * 2.6 + TIME * 1.8 + sin(p.y * 1.9 - TIME * 1.2) * 1.6)
		* sin(p.y * 2.2 - TIME * 1.5);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 col = mix(deep.rgb, shallow.rgb, 0.42 + 0.30 * flow + 0.16 * ripple);
	col = mix(col, sky_tint.rgb, fresnel * 0.55);
	ALBEDO = col;
	ALPHA = 0.88 + 0.10 * fresnel;
	ROUGHNESS = 0.07 + 0.05 * (0.5 + 0.5 * ripple);
	METALLIC = 0.02;
	SPECULAR = 0.92;
	NORMAL_MAP = vec3(
		0.5 + 0.10 * sin(p.x * 3.1 + TIME * 2.0) + 0.05 * sin(p.y * 5.3 - TIME * 2.6),
		0.5 + 0.10 * cos(p.y * 2.7 - TIME * 1.7) + 0.05 * cos(p.x * 4.6 + TIME * 2.2),
		1.0);
	EMISSION = shallow.rgb * 0.05 * (0.5 + 0.5 * ripple);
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
	# Mate de verdad en dieléctricos (ropa, plástico, madera); el metal
	# conserva su brillo. Evita el aspecto "juguete" al sol de mediodía.
	m.metallic_specular = 0.32 + metallic * 0.45
	if color.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m
