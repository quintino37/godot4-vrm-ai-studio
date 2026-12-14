extends Node3D
## Plató Fase 1 MyBestia (Godot 4.8 + Jolt Physics + NavigationRegion3D + Oficina 3D Marca MyBestia
## + Audio Espacial 3D + Subtítulos limpios estilo Diary of a CEO + UDP Director).

const P := preload("res://personaje.gd")
var vega: CharacterBody3D
var evil: CharacterBody3D
var cam: Camera3D
var attr: CameraAttributesPhysical
var foco_en: Node3D
var plano_actual := ""
var _cam_desde := Transform3D(); var _cam_hasta := Transform3D(); var _mm_desde := 50.0; var _mm_hasta := 50.0
var _mov_t := 0.0; var _mov_dur := 1.0; var _t := 0.0
var _sub_label: RichTextLabel
var _sub_t := 0.0
var _pantalla_mat: StandardMaterial3D

func _ready():
	_entorno()
	_plato_oficina_mybestia()
	_navegacion()
	_luces()
	_subtitulos_ui()

	vega = CharacterBody3D.new(); vega.set_script(P)
	vega.archivo = "res://personajes/vega-mybestia-neural.vrm"; vega.ropa = ""
	vega.rim = Color(0.45, 0.95, 1.0)
	add_child(vega)

	evil = CharacterBody3D.new(); evil.set_script(P)
	evil.archivo = "res://personajes/vega-mybestia-neural.vrm"; evil.es_evil = true; evil.ropa = ""
	evil.rim = Color(1.0, 0.42, 0.78)
	add_child(evil)

	vega.position = Vector3(-0.56, 0, 0.15); evil.position = Vector3(0.56, 0, 0.15)
	vega.rotation_degrees.y = -132; evil.rotation_degrees.y = 132

	cam = Camera3D.new(); add_child(cam); cam.current = true
	attr = CameraAttributesPhysical.new(); attr.exposure_aperture = 2.8; attr.exposure_shutter_speed = 50.0
	attr.exposure_multiplier = 0.90; attr.frustum_near = 0.05; attr.frustum_far = 60.0
	cam.attributes = attr

	await get_tree().process_frame
	vega.set_mirar(_marcador_cabeza(evil)); evil.set_mirar(_marcador_cabeza(vega))
	_marcador_cam = Node3D.new(); add_child(_marcador_cam)
	plano("general", null, true)
	_audio()
	if OS.get_environment("SHOTS") != "": _sesion_fotos(); return
	_udp.bind(9050, "127.0.0.1")
	if OS.get_environment("GUION") != "": _cargar_guion(OS.get_environment("GUION"))

var _marcadores := {}
func _marcador_cabeza(p: Node3D) -> Node3D:
	var m := Node3D.new(); add_child(m); _marcadores[m] = p; return m

# ---------- ENTORNO Y LOOK (Paleta MyBestia: tinta #1b1d16, oliva #22251b, crema #efede6, lima #d4ff2a) ----------
func _entorno():
	var we := WorldEnvironment.new(); var e := Environment.new()
	e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.07, 0.08, 0.06)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.36, 0.38, 0.34); e.ambient_light_energy = 0.48
	e.tonemap_mode = Environment.TONE_MAPPER_ACES; e.tonemap_white = 6.0; e.tonemap_exposure = 0.98
	e.glow_enabled = true; e.glow_intensity = 0.38; e.glow_bloom = 0.04; e.glow_hdr_threshold = 1.12; e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	e.ssao_enabled = true; e.ssao_radius = 0.55; e.ssao_intensity = 1.5
	e.volumetric_fog_enabled = true; e.volumetric_fog_density = 0.004; e.volumetric_fog_albedo = Color(0.95, 0.92, 0.84)
	e.volumetric_fog_anisotropy = 0.55; e.volumetric_fog_length = 14.0
	e.adjustment_enabled = true; e.adjustment_saturation = 1.06; e.adjustment_contrast = 1.04
	if OS.get_environment("SINLUT") == "": e.adjustment_color_correction = _lut()
	we.environment = e; add_child(we)

func _lut() -> ImageTexture3D:
	var n := 32; var capas: Array[Image] = []
	for b in n:
		var img := Image.create_empty(n, n, false, Image.FORMAT_RGB8)
		for g in n:
			for r in n:
				var c := Color(r / float(n - 1), g / float(n - 1), b / float(n - 1))
				var l := c.get_luminance()
				var sombra: float = clamp(1.0 - l * 2.2, 0.0, 1.0); var luz: float = clamp((l - 0.55) * 2.2, 0.0, 1.0)
				c = c.lerp(Color(c.r * 0.90, c.g * 0.98, c.b * 1.06), sombra * 0.45)
				c = c.lerp(Color(c.r * 1.05, c.g * 1.02, c.b * 0.93), luz * 0.50)
				img.set_pixel(r, g, Color(clamp(c.r, 0, 1), clamp(c.g, 0, 1), clamp(c.b, 0, 1)))
		capas.append(img)
	var t := ImageTexture3D.new(); t.create(Image.FORMAT_RGB8, n, n, n, false, capas); return t

func _mat(col: Color, rough := 0.85, emis := Color.BLACK, e := 0.0, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = col; m.roughness = rough; m.metallic = metal
	if e > 0.0: m.emission_enabled = true; m.emission = emis; m.emission_energy_multiplier = e
	return m

func _caja(tam: Vector3, pos: Vector3, m: Material, colision := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = tam; mi.mesh = b; mi.material_override = m
	if colision:
		var sb := StaticBody3D.new(); sb.position = pos
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = tam; cs.shape = sh
		sb.add_child(cs); sb.add_child(mi); add_child(sb)
	else:
		mi.position = pos; add_child(mi)
	return mi

func _plato_oficina_mybestia():
	# Materiales de marca MyBestia (Oliva oscuro #22251b, Tinta #1b1d16, Crema #efede6, Lima #d4ff2a)
	var oliva := _mat(Color(0.13, 0.145, 0.105), 0.88)
	var tinta := _mat(Color(0.09, 0.10, 0.075), 0.78)
	var crema := _mat(Color(0.92, 0.90, 0.86), 0.86)
	var madera := _mat(Color(0.28, 0.19, 0.12), 0.52)
	var madera_osc := _mat(Color(0.15, 0.10, 0.07), 0.60)
	var metal_osc := _mat(Color(0.12, 0.13, 0.12), 0.35, Color.BLACK, 0.0, 0.65)
	var lima_led := _mat(Color(0.83, 1.0, 0.16), 0.3, Color(0.83, 1.0, 0.16), 3.4)

	# Suelo de madera cálida + alfombra estudio oliva-tinta con ribete lima
	_caja(Vector3(10.0, 0.12, 8.0), Vector3(0, -0.06, 0.6), madera, true)
	_caja(Vector3(3.9, 0.015, 2.5), Vector3(0, 0.008, -0.15), _mat(Color(0.16, 0.175, 0.14), 0.96), false)
	_caja(Vector3(3.96, 0.012, 2.56), Vector3(0, 0.006, -0.15), _mat(Color(0.45, 0.55, 0.10), 0.85), false)
	_caja(Vector3(10.0, 0.12, 0.06), Vector3(0, 0.06, -2.38), madera_osc, false)

	# Paredes sólidas con colisión Jolt (cero muros atravesados)
	_caja(Vector3(10.0, 0.82, 0.22), Vector3(0, 0.41, -2.5), oliva, true)
	_caja(Vector3(10.0, 1.0, 0.22), Vector3(0, 3.05, -2.5), oliva, true)
	_caja(Vector3(2.8, 1.75, 0.22), Vector3(-3.6, 1.68, -2.5), oliva, true)
	_caja(Vector3(2.8, 1.75, 0.22), Vector3(3.6, 1.68, -2.5), oliva, true)
	_caja(Vector3(0.22, 3.6, 8.0), Vector3(-4.0, 1.8, 0.6), oliva, true)
	_caja(Vector3(0.22, 3.6, 8.0), Vector3(4.0, 1.8, 0.6), oliva, true)
	_caja(Vector3(10.0, 0.2, 8.0), Vector3(0, 3.55, 0.6), tinta, false)
	# Pared invisible delantera (z = 2.6) para mantener avatares en cuadro
	var wall_f := StaticBody3D.new(); wall_f.position = Vector3(0, 1.5, 2.6)
	var wf_cs := CollisionShape3D.new(); var wf_sh := BoxShape3D.new(); wf_sh.size = Vector3(10, 3, 0.2); wf_cs.shape = wf_sh
	wall_f.add_child(wf_cs); add_child(wall_f)

	# Paneles acústicos de listones crema y madera en laterales del fondo
	for i in 7:
		_caja(Vector3(0.06, 2.5, 0.05), Vector3(-3.65 + i * 0.19, 1.35, -2.36), madera, false)
		_caja(Vector3(0.06, 2.5, 0.05), Vector3(2.50 + i * 0.19, 1.35, -2.36), madera, false)

	# Ventanal panorámico moderno con marco metálico
	for x in [-2.2, -0.75, 0.75, 2.2]: _caja(Vector3(0.06, 1.75, 0.14), Vector3(x, 1.68, -2.44), metal_osc, false)
	_caja(Vector3(4.46, 0.06, 0.14), Vector3(0, 1.68, -2.44), metal_osc, false)
	_caja(Vector3(4.56, 0.07, 0.28), Vector3(0, 0.80, -2.38), madera_osc, false)

	# Tiras LED firma MyBestia (lima #d4ff2a) en cornisas y laterales
	_caja(Vector3(7.6, 0.025, 0.025), Vector3(0, 3.38, -2.36), lima_led, false)
	_caja(Vector3(0.03, 0.03, 3.0), Vector3(-3.86, 2.55, -0.4), lima_led, false)
	_caja(Vector3(0.03, 0.03, 3.0), Vector3(3.86, 2.55, -0.4), _mat(Color(0.3, 0.95, 1.0), 0.3, Color(0.25, 0.92, 1.0), 3.2), false)

	# PANTALLA GIGANTE 3D MYBESTIA (pared derecha en ángulo, visible en general y planos medios)
	var tv_pivot := StaticBody3D.new(); tv_pivot.position = Vector3(2.25, 1.62, -1.65); tv_pivot.rotation_degrees.y = -24
	var tv_cs := CollisionShape3D.new(); var tv_sh := BoxShape3D.new(); tv_sh.size = Vector3(1.85, 1.08, 0.12); tv_cs.shape = tv_sh
	tv_pivot.add_child(tv_cs)
	var tv_marco := MeshInstance3D.new(); var mb := BoxMesh.new(); mb.size = Vector3(1.86, 1.08, 0.07); tv_marco.mesh = mb; tv_marco.material_override = metal_osc
	tv_pivot.add_child(tv_marco)
	var tv_borde := MeshInstance3D.new(); var bb := BoxMesh.new(); bb.size = Vector3(1.88, 0.025, 0.08); tv_borde.mesh = bb; tv_borde.position = Vector3(0, -0.54, 0.01); tv_borde.material_override = lima_led
	tv_pivot.add_child(tv_borde)
	var tv_scr := MeshInstance3D.new(); var sq := QuadMesh.new(); sq.size = Vector2(1.76, 0.99); tv_scr.mesh = sq; tv_scr.position = Vector3(0, 0, 0.042)
	_pantalla_mat = StandardMaterial3D.new(); _pantalla_mat.roughness = 0.25
	if ResourceLoader.exists("res://marca/pantalla_mybestia.png"):
		var tex: Texture2D = load("res://marca/pantalla_mybestia.png")
		_pantalla_mat.albedo_texture = tex
		_pantalla_mat.emission_enabled = true; _pantalla_mat.emission_texture = tex; _pantalla_mat.emission_energy_multiplier = 0.24
	else:
		_pantalla_mat.albedo_color = Color(0.11, 0.12, 0.09)
	tv_scr.material_override = _pantalla_mat
	tv_pivot.add_child(tv_scr)
	add_child(tv_pivot)

	# Cielo atardecer estilizado + luces de ciudad bokeh fuera del ventanal
	var cielo := MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(42, 18); cielo.mesh = q; cielo.position = Vector3(0, 4, -16)
	var sm := ShaderMaterial.new(); var sh := Shader.new()
	sh.code = "shader_type spatial; render_mode unshaded; void fragment(){ float y = UV.y; vec3 a = vec3(0.95,0.52,0.26); vec3 b = vec3(0.55,0.28,0.46); vec3 c = vec3(0.10,0.14,0.24); vec3 col = mix(c, b, smoothstep(0.0,0.52,y)); col = mix(col, a, smoothstep(0.45,0.92,y)); float nube = sin(UV.x * 16.0 + y * 5.0) * sin(UV.x * 6.0 - y * 3.5); col += vec3(0.10,0.08,0.06) * smoothstep(0.15, 0.7, nube) * smoothstep(0.2, 0.8, y); ALBEDO = col * 0.90; }"
	sm.shader = sh; cielo.material_override = sm; add_child(cielo)
	var rng := RandomNumberGenerator.new(); rng.seed = 14
	for i in 55:
		var s := MeshInstance3D.new(); var sp := SphereMesh.new(); sp.radius = 0.05; sp.height = 0.1; s.mesh = sp
		s.position = Vector3(rng.randf_range(-6.5, 6.5), rng.randf_range(-0.2, 2.3), rng.randf_range(-12, -6.5))
		var col: Color = [Color(0.83, 1.0, 0.20), Color(0.42, 0.88, 1.0), Color(1.0, 0.72, 0.35)][i % 3]
		s.material_override = _mat(col, 1.0, col, 3.0); add_child(s)
	for i in 10:
		_caja(Vector3(rng.randf_range(0.8, 1.5), rng.randf_range(2.2, 4.8), 0.5), Vector3(-5.5 + i * 1.25, 0, -13), _mat(Color(0.06, 0.07, 0.08)), false)

	# Sofá moderno crema-oliva bajo el ventanal (CON colisión sólida)
	var tela_sofa := _mat(Color(0.21, 0.23, 0.19), 0.92)
	_caja(Vector3(2.2, 0.36, 0.82), Vector3(-0.15, 0.18, -1.68), tela_sofa, true)
	_caja(Vector3(2.2, 0.52, 0.18), Vector3(-0.15, 0.56, -2.00), tela_sofa, true)
	for sx in [-1.18, 0.88]: _caja(Vector3(0.16, 0.48, 0.82), Vector3(sx, 0.36, -1.68), tela_sofa, false)
	var c1 := _caja(Vector3(0.32, 0.28, 0.12), Vector3(-0.78, 0.48, -1.82), _mat(Color(0.83, 1.0, 0.16), 0.85), false); c1.rotation_degrees = Vector3(-12, 16, 8)
	var c2 := _caja(Vector3(0.32, 0.28, 0.12), Vector3(0.48, 0.48, -1.82), crema, false); c2.rotation_degrees = Vector3(-12, -16, -6)

	# Estantería de estudio izquierda con libros + planta (CON colisión)
	_caja(Vector3(1.18, 1.95, 0.40), Vector3(-2.65, 0.975, -1.98), madera_osc, true)
	for by in [0.22, 0.74, 1.28, 1.80]:
		_caja(Vector3(1.16, 0.04, 0.36), Vector3(-2.65, by, -1.78), madera, false)
		for bi in 5:
			var bh := rng.randf_range(0.18, 0.28); var bw := rng.randf_range(0.06, 0.09)
			var bcol: Color = [Color(0.83, 1.0, 0.16), Color(0.92, 0.90, 0.86), Color(0.24, 0.65, 0.88), Color(0.85, 0.32, 0.45), Color(0.35, 0.44, 0.22)][(bi + int(by * 10)) % 5]
			_caja(Vector3(bw, bh, 0.20), Vector3(-3.02 + bi * 0.18, by + 0.02 + bh * 0.5, -1.76), _mat(bcol, 0.72), false)
	# Planta estilizada
	_caja(Vector3(0.28, 0.30, 0.28), Vector3(-1.82, 0.15, -1.85), crema, true)
	for li in 6:
		var hoja := _caja(Vector3(0.11, 0.38, 0.03), Vector3(-1.82 + cos(li * 1.05) * 0.11, 0.46, -1.85 + sin(li * 1.05) * 0.11), _mat(Color(0.18, 0.48, 0.22), 0.7), false)
		hoja.rotation = Vector3(sin(li) * 0.35, li * 1.1, cos(li) * 0.35)

	# Consola/mesa auxiliar delantera baja (CON colisión, no tapa a los personajes)
	_caja(Vector3(1.20, 0.05, 0.46), Vector3(0, 0.44, -0.78), madera, true)
	for lx in [-0.52, 0.52]: _caja(Vector3(0.05, 0.44, 0.40), Vector3(lx, 0.22, -0.78), metal_osc, false)
	# Taza MyBestia + mini portátil sobre la mesita
	_caja(Vector3(0.28, 0.015, 0.19), Vector3(-0.22, 0.475, -0.78), metal_osc, false)
	var tapa := _caja(Vector3(0.28, 0.18, 0.012), Vector3(-0.22, 0.555, -0.87), metal_osc, false); tapa.rotation_degrees.x = -14
	_caja(Vector3(0.07, 0.09, 0.07), Vector3(0.26, 0.51, -0.75), crema, false)

func _navegacion():
	# NavigationRegion3D sobre el suelo transitable del estudio (esquivando sofá, mesita y paredes)
	var reg := NavigationRegion3D.new()
	var nm := NavigationMesh.new()
	nm.agent_radius = 0.32
	nm.agent_height = 1.6
	# Polígono de suelo transitable delantero y laterales
	var verts := PackedVector3Array([
		Vector3(-3.3, 0, 2.0), Vector3(3.3, 0, 2.0),
		Vector3(3.3, 0, -0.35), Vector3(-3.3, 0, -0.35),
	])
	nm.vertices = verts
	nm.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	reg.navigation_mesh = nm
	add_child(reg)

func _luces():
	var clave := DirectionalLight3D.new(); clave.light_color = Color(1.0, 0.97, 0.92); clave.light_energy = 0.88
	clave.position = Vector3(-1.6, 2.8, 2.5); clave.look_at_from_position(clave.position, Vector3(0, 1.2, 0))
	clave.shadow_enabled = true; clave.shadow_opacity = 0.38; clave.shadow_blur = 2.0
	clave.light_volumetric_fog_energy = 0.0; add_child(clave)

	var sol := SpotLight3D.new(); sol.light_color = Color(1.0, 0.72, 0.44); sol.light_energy = 4.2; sol.spot_range = 10; sol.spot_angle = 36
	sol.position = Vector3(0.2, 2.7, -4.2); sol.look_at_from_position(sol.position, Vector3(0, 1.2, 0.3))
	sol.shadow_enabled = true; sol.light_volumetric_fog_energy = 1.2; add_child(sol)

	var relleno := OmniLight3D.new(); relleno.light_color = Color(0.68, 0.78, 0.96); relleno.light_energy = 0.52; relleno.omni_range = 6.5
	relleno.position = Vector3(2.2, 1.35, 2.2); add_child(relleno)

	var acento_lima := OmniLight3D.new(); acento_lima.light_color = Color(0.83, 1.0, 0.25); acento_lima.light_energy = 0.42; acento_lima.omni_range = 4.2
	acento_lima.position = Vector3(-2.4, 2.4, -1.2); add_child(acento_lima)

	for d in [[Vector3(-1.3, 2.3, -1.2), Vector3(-0.56, 1.3, 0.15), Color(0.45, 0.95, 1.0)], [Vector3(1.3, 2.3, -1.2), Vector3(0.56, 1.3, 0.15), Color(1.0, 0.42, 0.78)]]:
		var r := SpotLight3D.new(); r.light_color = d[2]; r.light_energy = 2.8; r.spot_range = 5.5; r.spot_angle = 30
		r.position = d[0]; r.look_at_from_position(d[0], d[1]); add_child(r)

# ---------- SUBTÍTULOS LIMPIOS ESTILO DIARY OF A CEO (Sin caja oscura, blanco + dorado #F5C451) ----------
func _subtitulos_ui():
	var cl := CanvasLayer.new(); cl.layer = 10; add_child(cl)
	_sub_label = RichTextLabel.new()
	_sub_label.bbcode_enabled = true
	_sub_label.fit_content = true
	_sub_label.scroll_active = false
	_sub_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_sub_label.offset_left = 180; _sub_label.offset_right = -180
	_sub_label.offset_top = -150; _sub_label.offset_bottom = -38
	if ResourceLoader.exists("res://marca/Archivo.ttf"):
		var f: Font = load("res://marca/Archivo.ttf")
		_sub_label.add_theme_font_override("normal_font", f)
		_sub_label.add_theme_font_override("bold_font", f)
	_sub_label.add_theme_font_size_override("normal_font_size", 46)
	_sub_label.add_theme_font_size_override("bold_font_size", 46)
	_sub_label.add_theme_color_override("default_color", Color(1, 1, 1))
	_sub_label.add_theme_color_override("font_outline_color", Color(0.06, 0.07, 0.05, 0.96))
	_sub_label.add_theme_constant_override("outline_size", 11)
	_sub_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	_sub_label.add_theme_constant_override("shadow_offset_y", 4)
	_sub_label.visible = false
	cl.add_child(_sub_label)

func mostrar_subtitulo(texto: String, dur := 4.5):
	var t := texto.strip_edges()
	if t == "":
		_sub_label.visible = false; return
	# Resalta palabras clave (mayúsculas o las 2 últimas palabras) en dorado #F5C451
	var palabras := t.split(" ")
	var out: Array[String] = []
	var n := palabras.size()
	for idx in n:
		var p: String = palabras[idx]
		var destacar := (p.length() >= 4 and p == p.to_upper()) or (n >= 5 and idx >= n - 2)
		if destacar:
			out.append("[color=#F5C451][b]%s[/b][/color]" % p)
		else:
			out.append("[b]%s[/b]" % p)
	_sub_label.text = "[center]" + " ".join(out) + "[/center]"
	_sub_label.visible = true
	_sub_t = dur

# ---------- CÁMARA FÍSICA ----------
func plano(tipo: String, quien: Node3D, corte := true, dur := 0.0):
	var otra: Node3D = null
	if quien != null: otra = evil if quien == vega else vega
	var tr := Transform3D(); var mm := 35.0
	match tipo:
		"general":
			mm = 32.0; tr = Transform3D(Basis(), Vector3(0, 1.35, 3.05)).looking_at(Vector3(0.15, 1.18, -0.35))
			foco_en = vega
		"medio":
			mm = 50.0; var h: Vector3 = quien.cabeza(); var ho: Vector3 = otra.cabeza()
			var fuera := Vector3(ho.x - h.x, 0, 0).normalized()
			var p := ho + fuera * 0.34 + Vector3(0, 0.08, 0.96)
			tr = Transform3D(Basis(), p).looking_at(h - Vector3(0, 0.10, 0)); foco_en = quien
		"primer":
			mm = 82.0; var h2: Vector3 = quien.cabeza(); var ho2: Vector3 = otra.cabeza()
			var hacia := Vector3(ho2.x - h2.x, 0, 0).normalized()
			var p2 := h2 + hacia * 0.95 + Vector3(0, -0.02, 1.75)
			tr = Transform3D(Basis(), p2).looking_at(h2 - Vector3(0, 0.10, 0)); foco_en = quien
	plano_actual = tipo + ("" if quien == null else (" " + ("VEGA" if quien == vega else "EVIL")))
	if corte:
		_cam_desde = tr; _mm_desde = mm; _mov_dur = 0.0
	else:
		_cam_desde = cam.global_transform; _mm_desde = attr.frustum_focal_length; _mov_dur = max(dur, 0.01)
	_cam_hasta = tr; _mm_hasta = mm; _mov_t = 0.0

func _process(d: float):
	_t += d
	for m in _marcadores: m.global_position = _marcadores[m].cabeza()
	_recibir(); _actualizar_replicas(d)
	if _marcador_cam: _marcador_cam.global_position = cam.global_position
	if _sub_t > 0.0:
		_sub_t -= d
		if _sub_t <= 0.0: _sub_label.visible = false
	_mov_t += d
	var k := 1.0 if _mov_dur <= 0.0 else smoothstep(0.0, 1.0, clamp(_mov_t / _mov_dur, 0.0, 1.0))
	var tr := _cam_desde.interpolate_with(_cam_hasta, k)
	var org := Vector3(sin(_t * 0.7) * 0.005 + sin(_t * 1.9) * 0.002, sin(_t * 0.9) * 0.004, sin(_t * 0.5) * 0.007)
	tr.origin += org
	cam.global_transform = tr
	attr.frustum_focal_length = lerp(_mm_desde, _mm_hasta, k)
	if foco_en: attr.frustum_focus_distance = cam.global_position.distance_to(foco_en.cabeza())

# ---------- FOTOS DE VERIFICACIÓN FASE 1 ----------
func _sesion_fotos():
	var dir := OS.get_environment("SHOTS")
	# Prueba 1: Plano general con oficina 3D MyBestia + pantalla + subtítulo limpio Diary of a CEO
	vega.emocion("happy", 0.75); evil.emocion("relaxed", 0.55)
	mostrar_subtitulo("Bienvenidos al nuevo estudio 3D de MYBESTIA en GODOT", 8.0)
	plano("general", null, true)
	await get_tree().create_timer(1.8).timeout
	get_viewport().get_texture().get_image().save_png("%s/fase1_0_general.png" % dir)
	print("foto 0 general fps=", Engine.get_frames_per_second())

	# Prueba 2: Primer plano Evil (verificar cara limpia sin mancha + símbolo de emoción)
	evil.emocion("angry", 0.78); evil.hablando = true; evil.energia_voz = 0.7
	mostrar_subtitulo("Cero muros atravesados y colisiones REALES con Jolt", 6.0)
	plano("primer", evil, true)
	await get_tree().create_timer(1.4).timeout
	get_viewport().get_texture().get_image().save_png("%s/fase1_1_primer_evil.png" % dir)
	print("foto 1 primer_evil fps=", Engine.get_frames_per_second())
	evil.hablando = false; evil.energia_voz = 0.0

	# Prueba 3: Primer plano VEGA + símbolo de emoción
	vega.emocion("Surprised", 0.80); vega.hablando = true; vega.energia_voz = 0.8
	mostrar_subtitulo("Audio espacial y animaciones fluidas en TU RTX 4060", 6.0)
	plano("primer", vega, true)
	await get_tree().create_timer(1.4).timeout
	get_viewport().get_texture().get_image().save_png("%s/fase1_2_primer_vega.png" % dir)
	print("foto 2 primer_vega fps=", Engine.get_frames_per_second())
	vega.hablando = false; vega.energia_voz = 0.0

	# Prueba 4: Locomoción + colisiones reales (VEGA camina hacia la derecha evitando atravesar la mesita/pared)
	plano("general", null, true)
	vega.ir_a(Vector3(-1.35, 0, 0.75), -145.0)
	evil.ir_a(Vector3(1.15, 0, 0.55), 145.0)
	mostrar_subtitulo("Navegación autónoma libre por toda la OFICINA 3D", 6.0)
	await get_tree().create_timer(1.6).timeout
	get_viewport().get_texture().get_image().save_png("%s/fase1_3_movimiento.png" % dir)
	print("foto 3 movimiento vega_pos=", vega.global_position, " evil_pos=", evil.global_position, " fps=", Engine.get_frames_per_second())
	get_tree().quit()

# ---------- AUDIO ESPACIAL + SIDECHAIN DUCKING ----------
var musica: AudioStreamPlayer
var _musicas := {"calma": "res://musica/vega_nocturno.ogg", "comedia": "res://musica/km_fluffing_a_duck.ogg", "tension": "res://musica/km_scheming_weasel_faster.ogg"}
var _mood := ""
func _bus(nombre: String) -> int:
	AudioServer.add_bus(); var i := AudioServer.bus_count - 1; AudioServer.set_bus_name(i, nombre); AudioServer.set_bus_send(i, "Master"); return i
func _audio():
	var lim := AudioEffectHardLimiter.new(); lim.ceiling_db = -1.0; AudioServer.add_bus_effect(0, lim)
	_bus("Voces"); var im := _bus("Musica"); _bus("SFX")
	var duck := AudioEffectCompressor.new(); duck.sidechain = "Voces"; duck.threshold = -32.0; duck.ratio = 8.0; duck.attack_us = 8000.0; duck.release_ms = 450.0
	AudioServer.add_bus_effect(im, duck); AudioServer.set_bus_volume_db(im, -13.0)
	musica = AudioStreamPlayer.new(); musica.bus = "Musica"; add_child(musica)
	poner_mood("calma")
func poner_mood(m: String):
	if m == _mood or not _musicas.has(m) or not ResourceLoader.exists(_musicas[m]): return
	_mood = m; var st: AudioStream = load(_musicas[m])
	if st is AudioStreamOggVorbis: st.loop = true
	var tw := create_tween(); tw.tween_property(musica, "volume_db", -40.0, 1.5)
	tw.tween_callback(func(): musica.stream = st; musica.play()); tw.tween_property(musica, "volume_db", 0.0, 2.0)
func sfx(nombre: String):
	var ruta := "res://sfx/%s.wav" % nombre
	if not ResourceLoader.exists(ruta): return
	var p := AudioStreamPlayer.new(); p.stream = load(ruta); p.bus = "SFX"; p.volume_db = -6.0; add_child(p); p.play(); p.finished.connect(p.queue_free)

# ---------- RÉPLICAS UDP + CONTROL DE AGENTES ----------
var _udp := PacketPeerUDP.new()
var _cola: Array = []
var _sonando: Array = []
var _guion: Array = []; var _guion_t0 := -1.0
const EMO := {"alegre": ["happy", 0.78], "burla": ["happy", 0.55], "sorpresa": ["Surprised", 0.85], "enfado": ["angry", 0.75], "pena": ["sad", 0.72], "calma": ["relaxed", 0.4]}
const MOOD := {"alegre": "comedia", "burla": "comedia", "sorpresa": "tension", "enfado": "tension", "pena": "calma", "calma": "calma"}

func _cargar_guion(ruta: String):
	var f := FileAccess.open(ruta, FileAccess.READ); var t0 := -1.0
	while not f.eof_reached():
		var l := f.get_line().strip_edges(); if l == "": continue
		var ev = JSON.parse_string(l); if ev == null: continue
		if t0 < 0: t0 = ev["ts"]
		ev["rel"] = ev["ts"] - t0 + 2.0; _guion.append(ev)
	_guion_t0 = 0.0

func _recibir():
	while _udp.get_available_packet_count() > 0:
		var ev = JSON.parse_string(_udp.get_packet().get_string_from_utf8())
		if ev == null: continue
		match ev.get("tipo", ""):
			"vaciar":
				_cola.clear()
				for s in _sonando:
					create_tween().tween_property(s["pl"], "volume_db", -40.0, 0.12)
					s["ev"]["dur"] = min(float(s["ev"]["dur"]), s["t"] + 0.05)
			"linea":
				_cola.append(ev)
			"mover":
				var p := _p(ev.get("q", "vega"))
				p.ir_a(Vector3(float(ev.get("x", 0.0)), 0.0, float(ev.get("z", 0.2))), float(ev.get("rot", NAN)))
			"emocion":
				_p(ev.get("q", "vega")).emocion(str(ev.get("emo", "relaxed")), float(ev.get("intensidad", 0.8)))
			"camara":
				var pq = ev.get("q", "")
				plano(str(ev.get("plano", "general")), _p(pq) if pq != "" else null, bool(ev.get("corte", true)), float(ev.get("dur", 1.0)))
			"pantalla":
				var ruta := str(ev.get("ruta", ""))
				if ruta != "" and FileAccess.file_exists(ruta):
					var im := Image.load_from_file(ruta)
					if im != null:
						var tx := ImageTexture.create_from_image(im)
						_pantalla_mat.albedo_texture = tx
						_pantalla_mat.emission_enabled = true; _pantalla_mat.emission_texture = tx; _pantalla_mat.emission_energy_multiplier = 0.26
	if _guion_t0 >= 0.0:
		_guion_t0 += get_process_delta_time()
		while _guion.size() and _guion[0]["rel"] <= _guion_t0: _cola.append(_guion.pop_front())

func _avisar(d: Dictionary):
	_udp.set_dest_address("127.0.0.1", 9051); _udp.put_packet(JSON.stringify(d).to_utf8_buffer())

func _p(q: String) -> CharacterBody3D: return vega if q == "vega" else evil

func _empezar(ev: Dictionary):
	var st := AudioStreamWAV.load_from_file(ev["wav"])
	var yo := _p(ev["q"]); var otra := evil if yo == vega else vega
	var pl: AudioStreamPlayer3D = yo.hablar_espacial(st)
	var e: Array = EMO.get(ev["emo"], ["relaxed", 0.4]); yo.emocion(e[0], e[1])
	if ev["emo"] in ["sorpresa", "enfado"]: otra.emocion("Surprised", 0.55)
	if ev["emo"] == "sorpresa": sfx("whoosh")
	poner_mood(MOOD.get(ev["emo"], "calma"))
	yo.set_mirar(_marcador_cam if ev["mira"] == "camara" else _marcador_de(otra))
	otra.set_mirar(_marcador_de(yo))
	mostrar_subtitulo(str(ev.get("t", "")), float(ev.get("dur", 4.0)) + 0.4)
	_sonando.append({"ev": ev, "pl": pl, "yo": yo, "t": 0.0})
	_dirigir(ev, yo)
	_avisar({"tipo": "suena", "id": ev["id"]})

var _marcador_cam: Node3D
func _marcador_de(p: Node3D) -> Node3D:
	for m in _marcadores: if _marcadores[m] == p: return m
	return null

func _actualizar_replicas(d: float):
	if _cola.size():
		var libre := _sonando.is_empty()
		if not libre:
			var s0 = _sonando[-1]; var dur: float = s0["ev"]["dur"]
			var c: float = s0["ev"].get("corta", 0.0)
			if c > 0.0 and s0["t"] >= dur * c and _cola[0]["q"] != s0["ev"]["q"]:
				var pl0: AudioStreamPlayer3D = s0["pl"]; create_tween().tween_property(pl0, "volume_db", -40.0, 0.2)
				s0["yo"].emocion("Surprised", 0.7); libre = true
			elif s0["t"] >= dur - 0.08 + 0.15: libre = true
		if libre: _empezar(_cola.pop_front())
	for s in _sonando.duplicate():
		s["t"] += d
		var pl: AudioStreamPlayer3D = s["pl"]; var yo = s["yo"]
		var pos := pl.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
		var vis: Array = s["ev"]["vis"]; var i := int(pos * 50.0)
		if pl.playing and i >= 0 and i < vis.size():
			var v: Array = vis[i]; var n := ["aa", "ih", "ou", "ee", "oh"]; var sum := 0.0
			for k in 5:
				yo.visema[n[k]] = lerp(float(yo.visema[n[k]]), float(v[k]), 0.65)
				sum += float(v[k])
			yo.hablando = true; yo.energia_voz = lerp(float(yo.energia_voz), clampf(sum, 0.0, 1.0), 0.35)
		if not pl.playing or s["t"] > float(s["ev"]["dur"]) + 0.3:
			for k in yo.visema: yo.visema[k] = 0.0
			yo.hablando = false; yo.energia_voz = 0.0
			_sonando.erase(s); pl.queue_free()
			if _sonando.is_empty() and _cola.is_empty(): _avisar({"tipo": "callada"})

var _ult_corte := -10.0; var _ult_quien: Node3D = null; var _n_replicas := 0
func _dirigir(ev: Dictionary, yo: Node3D):
	_n_replicas += 1
	var desde := _t - _ult_corte
	var fuerte: bool = ev["emo"] in ["sorpresa", "enfado", "pena"]
	var corto := str(ev["t"]).split(" ").size() <= 4
	if desde < 2.5 and not fuerte: return
	var tipo := "medio"
	if fuerte: tipo = "primer"
	elif _n_replicas % 5 == 0 or desde > 9.0 and _ult_quien == yo: tipo = "general"
	elif corto and _ult_quien != null and _ult_quien != yo and desde < 4.0: return
	if ev["emo"] == "pena" and plano_actual.begins_with("medio"):
		plano("primer", yo, false, 3.0)
	else:
		plano(tipo, yo if tipo != "general" else null, true)
	if tipo == "general": foco_en = yo
	_ult_corte = _t; _ult_quien = yo
