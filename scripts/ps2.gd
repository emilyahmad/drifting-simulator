## Helpers for building PS2-style materials and tiny procedural textures.
extends RefCounted

const SHADER := preload("res://shaders/ps2.gdshader")


static func material(tint: Color, tex: Texture2D = null, vertex_color := false, uv_scale := 1.0, affine := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("use_vertex_color", vertex_color)
	m.set_shader_parameter("uv_scale", uv_scale)
	m.set_shader_parameter("affine_strength", affine)
	if tex:
		m.set_shader_parameter("albedo_tex", tex)
		m.set_shader_parameter("use_texture", true)
	return m


## Same look without vertex snapping, for large ground surfaces (snapping makes layered ground z-fight).
static func ground_material(tint: Color, tex: Texture2D = null, vertex_color := false, uv_scale := 1.0, affine := 1.0) -> ShaderMaterial:
	var m := material(tint, tex, vertex_color, uv_scale, affine)
	m.set_shader_parameter("snap_vertices", false)
	return m


## Cut-out foliage (palm leaves): the same shader drawn double-sided, with texels under half
## alpha discarded. Built once from the PS2 shader's own code so the two never drift apart.
static var _foliage_shader: Shader

# Leaves in the wind (prepended to the vertex stage), worked out in world space so each tree's
# position, turn and size don't matter. The further a vertex is from the tree's own axis, the more
# it moves: leaf stems stay on the trunk, tips swing. A slow sway, each tree on its own phase,
# plus a quick flutter that runs along the fronds.
const WIND := """
	vec3 w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 w_root = MODEL_MATRIX[3].xyz;
	float tip = clamp(length(w_pos.xz - w_root.xz) / 4.0, 0.0, 1.0);
	float phase = w_root.x * 0.13 + w_root.z * 0.17;
	float sway = sin(TIME * 1.1 + phase) * 0.6 + sin(TIME * 2.3 + phase * 1.7) * 0.4;
	float flutter = sin(TIME * 7.0 + w_pos.x * 0.8 + w_pos.z * 0.6 + phase);
	vec3 w_off = vec3(0.85, 0.0, 0.5) * (sway * 0.22 * tip) + vec3(0.0, flutter * 0.07 * tip * tip, 0.0);
	float w_s2 = dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz);
	VERTEX += (transpose(mat3(MODEL_MATRIX)) * w_off) / w_s2;
"""

static func foliage_material(tex: Texture2D) -> ShaderMaterial:
	if _foliage_shader == null:
		var code := SHADER.code
		assert(code.contains("cull_back") and code.contains("ALBEDO = c.rgb;") and code.contains("void vertex() {\n"))
		code = code.replace("cull_back", "cull_disabled")
		code = code.replace("ALBEDO = c.rgb;", "ALBEDO = c.rgb;\n\tALPHA = c.a;\n\tALPHA_SCISSOR_THRESHOLD = 0.5;")
		code = code.replace("void vertex() {\n", "void vertex() {\n" + WIND)
		_foliage_shader = Shader.new()
		_foliage_shader.code = code
	var m := material(Color.WHITE, tex, false, 1.0, 0.0)
	m.shader = _foliage_shader
	return m


## Low-res copy of a texture (decompressed if need be), for the PS2 look and less shimmer.
static func shrink(tex: Texture2D, size: int) -> ImageTexture:
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.resize(size, size, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(img)


## Tileable 64x64 sand grain texture with faint wind ripples, posterized.
static func sand_texture(size := 64) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.09
	var src := noise.get_seamless_image(size, size)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var v := src.get_pixel(x, y).r
			var ripple := sin((float(y) / size) * TAU * 6.0 + v * 3.0) * 0.5 + 0.5
			var b := 0.80 + v * 0.14 + ripple * 0.08
			b = floor(b * 12.0) / 12.0
			img.set_pixel(x, y, Color(b, b * 0.97, b * 0.94, 1.0))
	return ImageTexture.create_from_image(img)


## One 16x16 window bay (plain wall in the top-left pixel, dark window, balcony ledge) that tiles
## into a Cairo apartment-block facade; white so vertex colours tint the wall.
static func facade_texture() -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 1))
	for y in range(4, 12):
		for x in range(5, 11):
			img.set_pixel(x, y, Color(0.16, 0.2, 0.27))
	for x in 16:
		img.set_pixel(x, 13, Color(0.62, 0.6, 0.58))
		img.set_pixel(x, 14, Color(0.78, 0.76, 0.72))
	for x in range(4, 12):
		img.set_pixel(x, 12, Color(0.7, 0.68, 0.64))
	return ImageTexture.create_from_image(img)


## Soft round blob (for smoke and the car's ground shadow), stepped for a low-fi look.
static func blob_texture(size := 16) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length() / c
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = floor(a * 4.0) / 4.0
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


## Abstract mosaic (no figures): jewel-toned tiles with a gold border, for the chapel panel.
static func mosaic_texture(w := 24, h := 32) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var pal := [Color(0.15, 0.3, 0.65), Color(0.1, 0.5, 0.6), Color(0.85, 0.65, 0.2), Color(0.75, 0.2, 0.18),
			Color(0.95, 0.9, 0.75), Color(0.25, 0.45, 0.25)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	for y in h:
		for x in w:
			var c: Color = pal[rng.randi() % pal.size()]
			# Concentric bands around a centre "sun" give it structure.
			var d := Vector2(x - w * 0.5, (y - h * 0.4) * 0.8).length()
			if int(d) % 5 == 0:
				c = pal[2]
			if d < 3.0:
				c = pal[4]
			if x == 0 or y == 0 or x == w - 1 or y == h - 1:
				c = pal[2]
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## Soft, wispy puff for drift smoke: smooth falloff broken up by noise (no hard steps).
static func smoke_texture(size := 32) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.18
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (size - 1) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length() / c
			var a := pow(clampf(1.0 - d, 0.0, 1.0), 1.6)
			a *= 0.65 + 0.35 * (noise.get_noise_2d(x, y) * 0.5 + 0.5)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)
