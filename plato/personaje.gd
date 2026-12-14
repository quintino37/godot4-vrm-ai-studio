extends CharacterBody3D
## Personaje VRM Fase 1 (Godot 4.8 + Jolt Physics + NavigationAgent3D + Acting + Emotion FX + Audio Espacial).
## Colisiones reales (cero atravesar muros/muebles), locomoción suave, gestos expresivos,
## parpadeo, mirada LookAtModifier3D, visemas y símbolos de emoción estilo Neuro-sama.

@export var archivo := "res://personajes/vega-mybestia-neural.vrm"
@export var ropa := ""
@export var es_evil := false
@export var rim := Color(0.45, 0.95, 1.0)
@export var vel_andar := 1.15

var vrm: Node3D
var sk: Skeleton3D
var nav: NavigationAgent3D
var expr := {}          # nombre → Array[[MeshInstance3D, idx, peso]]
var peso := {}          # nombre → peso actual
var objetivo := {}      # nombre → peso deseado
var mirar_a: Node3D
var _mira_cabeza: LookAtModifier3D
var _ojos: Array[LookAtModifier3D] = []
var _t := 0.0
var _parpadeo_en := 2.0
var _parpadeo_t := -1.0
var hablando := false
var energia_voz := 0.0
var _gesto_t := 0.0
var _gesto_l := Vector3.ZERO
var _gesto_r := Vector3.ZERO
var _gesto_l_obj := Vector3.ZERO
var _gesto_r_obj := Vector3.ZERO
var visema := {"aa": 0.0, "ih": 0.0, "ou": 0.0, "ee": 0.0, "oh": 0.0}

# Locomoción y rotación suave
var _moviendose := false
var _rot_obj_y := 0.0
var _usar_rot_obj := false
var _paso_t := 0.0
var _peso_andar := 0.0

# Símbolos de emoción estilo Neuro-sama junto a la cabeza
var _fx_label: Label3D
var _fx_t := 0.0
var _fx_activo := false
const FX_EMO := {
	"happy": ["✦", Color(0.83, 1.0, 0.16)],       # lima MyBestia
	"angry": ["⚡", Color(1.0, 0.28, 0.36)],
	"Surprised": ["❗", Color(1.0, 0.82, 0.22)],
	"sad": ["💧", Color(0.45, 0.82, 1.0)],
}

const VISEMAS := ["aa", "ih", "ou", "ee", "oh"]
const EMOCIONES := ["happy", "angry", "sad", "relaxed", "Surprised"]

var _base := {}
var _rest_piernas := {}

func _ready():
	# Colisión real Jolt Physics (cápsula humana) para nunca atravesar muros ni muebles
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.26
	cap.height = 1.56
	col.shape = cap
	col.position = Vector3(0, 0.78, 0)
	add_child(col)

	# Navegación autónoma para esquivar muebles
	nav = NavigationAgent3D.new()
	nav.path_desired_distance = 0.14
	nav.target_desired_distance = 0.16
	nav.radius = 0.32
	nav.avoidance_enabled = true
	add_child(nav)

	vrm = load(archivo).instantiate()
	add_child(vrm)
	sk = vrm.find_children("*", "Skeleton3D", true, false)[0]
	if ropa != "": _poner_ropa()
	_materiales()

	var ap: AnimationPlayer = vrm.find_children("*", "AnimationPlayer", true, false)[0]
	for nombre in ap.get_animation_list():
		var a := ap.get_animation(nombre)
		var lista := []
		for t in a.get_track_count():
			if a.track_get_type(t) != Animation.TYPE_BLEND_SHAPE: continue
			var ruta := a.track_get_path(t)
			var mi := vrm.get_node_or_null(NodePath(ruta.get_concatenated_names()))
			if mi == null or not (mi is MeshInstance3D): continue
			var idx: int = (mi as MeshInstance3D).find_blend_shape_by_name(ruta.get_concatenated_subnames())
			if idx < 0 or a.track_get_key_count(t) == 0: continue
			lista.append([mi, idx, float(a.track_get_key_value(t, a.track_get_key_count(t) - 1))])
		if lista.size():
			expr[nombre] = lista; peso[nombre] = 0.0; objetivo[nombre] = 0.0
	ap.stop()

	_brazos_abajo()
	for h in ["Hips", "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg"]:
		var bi := sk.find_bone(h)
		if bi >= 0: _rest_piernas[h] = sk.get_bone_rest(bi)

	# Mirada orgánica: cabeza + ojos
	_mira_cabeza = LookAtModifier3D.new(); _mira_cabeza.bone_name = "Head"; _mira_cabeza.forward_axis = SkeletonModifier3D.BONE_AXIS_MINUS_Z
	_mira_cabeza.use_angle_limitation = true; _mira_cabeza.symmetry_limitation = true
	_mira_cabeza.primary_limit_angle = deg_to_rad(45); _mira_cabeza.secondary_limit_angle = deg_to_rad(25)
	_mira_cabeza.duration = 0.35; _mira_cabeza.transition_type = Tween.TRANS_SINE; _mira_cabeza.influence = 0.58
	sk.add_child(_mira_cabeza)
	for ojo in ["LeftEye", "RightEye"]:
		if sk.find_bone(ojo) < 0: continue
		var m := LookAtModifier3D.new(); m.bone_name = ojo; m.forward_axis = SkeletonModifier3D.BONE_AXIS_MINUS_Z
		m.use_angle_limitation = true; m.symmetry_limitation = true
		m.primary_limit_angle = deg_to_rad(14); m.secondary_limit_angle = deg_to_rad(10); m.duration = 0.08
		sk.add_child(m); _ojos.append(m)

	# Símbolo 3D de emoción (estilo Neuro-sama)
	_fx_label = Label3D.new()
	_fx_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_fx_label.font_size = 64
	_fx_label.outline_size = 14
	_fx_label.outline_modulate = Color(0.08, 0.09, 0.06, 0.95)
	_fx_label.pixel_size = 0.0022
	_fx_label.visible = false
	add_child(_fx_label)
	_rot_obj_y = rotation.y

func ir_a(destino: Vector3, rot_final_deg := NAN):
	nav.target_position = Vector3(destino.x, 0.0, destino.z)
	_moviendose = true
	if not is_nan(rot_final_deg):
		_rot_obj_y = deg_to_rad(rot_final_deg)
		_usar_rot_obj = true
	else:
		_usar_rot_obj = false

func hablar_espacial(st: AudioStream) -> AudioStreamPlayer3D:
	var pl := AudioStreamPlayer3D.new()
	pl.stream = st
	pl.bus = "Voces"
	pl.unit_size = 5.5
	pl.max_db = 1.0
	pl.position = Vector3(0, 1.45, 0)
	add_child(pl)
	pl.play()
	return pl

static func _sin_superficies(mi: MeshInstance3D, quitar: Callable):
	var m: ArrayMesh = mi.mesh; var n := ArrayMesh.new(); n.blend_shape_mode = m.blend_shape_mode
	for b in m.get_blend_shape_count(): n.add_blend_shape(m.get_blend_shape_name(b))
	for i in m.get_surface_count():
		var mat := mi.get_active_material(i)
		if quitar.call(mat.resource_name if mat else ""): continue
		n.add_surface_from_arrays(m.surface_get_primitive_type(i), m.surface_get_arrays(i), m.surface_get_blend_shape_arrays(i))
		n.surface_set_material(n.get_surface_count() - 1, mat)
	for i in mi.get_surface_override_material_count(): mi.set_surface_override_material(i, null)
	mi.mesh = n

func _poner_ropa():
	var cuerpo_ropa := func(nombre: String) -> bool: return nombre.contains("Body_00_SKIN") or nombre.contains("_CLOTH")
	for mi in vrm.find_children("Body*", "MeshInstance3D", true, false): _sin_superficies(mi, cuerpo_ropa)
	var donante: Node3D = load(ropa).instantiate()
	var dsk: Skeleton3D = donante.find_children("*", "Skeleton3D", true, false)[0]
	for mi in donante.find_children("Body*", "MeshInstance3D", true, false):
		_sin_superficies(mi, func(nombre: String) -> bool: return nombre.contains("HAIR") or nombre.contains("Accessory"))
		var skin: Skin = mi.skin.duplicate()
		for b in skin.get_bind_count():
			var nombre := skin.get_bind_name(b)
			if nombre == "": nombre = dsk.get_bone_name(skin.get_bind_bone(b))
			var di := dsk.find_bone(nombre)
			while di >= 0 and sk.find_bone(dsk.get_bone_name(di)) < 0: di = dsk.get_bone_parent(di)
			if di < 0: di = dsk.find_bone("Hips")
			nombre = dsk.get_bone_name(di)
			var si := sk.find_bone(nombre)
			if si >= 0:
				skin.set_bind_pose(b, sk.get_bone_global_rest(si).affine_inverse())
			skin.set_bind_name(b, nombre)
		mi.get_parent().remove_child(mi); mi.owner = null; sk.add_child(mi)
		mi.skin = skin; mi.skeleton = mi.get_path_to(sk); mi.transform = Transform3D()
	donante.free()

func _materiales():
	var hechos := {}
	for mi in vrm.find_children("*", "MeshInstance3D", true, false) + sk.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var mt = mi.get_active_material(i)
			if not (mt is ShaderMaterial): continue
			if not hechos.has(mt): hechos[mt] = mt.duplicate()
			var copia: ShaderMaterial = hechos[mt]; mi.set_surface_override_material(i, copia)
			if copia.has_meta("hecho"): continue
			copia.set_meta("hecho", true); mt = copia
			var n: String = mt.resource_name
			# Rim suave con el color de cada personaje (evita manchas en cara)
			var rim_f := 0.14 if (n.contains("Face") or n.contains("_SKIN")) else 0.30
			mt.set_shader_parameter("_RimColor", rim * rim_f)
			mt.set_shader_parameter("_RimFresnelPower", 3.6)
			mt.set_shader_parameter("_RimLift", 0.03)
			if n.contains("_CLOTH"):
				mt.set_shader_parameter("_ShadeShift", -0.22)
				if es_evil and ropa == "":
					mt.set_shader_parameter("_Color", Color(0.14, 0.11, 0.15))
					mt.set_shader_parameter("_ShadeColor", Color(0.06, 0.04, 0.07))
			if n.contains("_SKIN") or n.contains("Face"):
				# Sombra de piel limpia y uniforme (corrige la mancha oscura/rojiza en la cara de Evil)
				mt.set_shader_parameter("_ShadeColor", Color(0.95, 0.85, 0.83))
				mt.set_shader_parameter("_ShadeShift", -0.28)
				mt.set_shader_parameter("_EmissionColor", Color(0, 0, 0))
			if n.contains("Hair_00_HAIR") or n.contains("HairBack"):
				mt.set_shader_parameter("_EmissionColor", Color(0, 0, 0))
				if es_evil:
					mt.set_shader_parameter("_Color", Color(0.56, 0.08, 0.16))
					mt.set_shader_parameter("_ShadeColor", Color(0.24, 0.03, 0.07))
			if es_evil and n.contains("EyeIris"):
				for k in ["_MainTex", "_ShadeTexture"]:
					var tx = mt.get_shader_parameter(k)
					if tx is Texture2D: mt.set_shader_parameter(k, _iris_rojo(tx))

var _iris_cache := {}
func _iris_rojo(tx: Texture2D) -> Texture2D:
	if _iris_cache.has(tx): return _iris_cache[tx]
	var im := tx.get_image(); if im.is_compressed(): im.decompress()
	im.convert(Image.FORMAT_RGBA8)
	for y in im.get_height():
		for x in im.get_width():
			var c := im.get_pixel(x, y); var mx: float = max(c.r, c.g, c.b); var mn: float = min(c.r, c.g, c.b)
			if mx - mn < 0.07: continue
			var l := (c.r + c.g + c.b) / 3.0
			im.set_pixel(x, y, Color(min(1.0, mx * 1.05), l * 0.18, l * 0.28, c.a))
	var t := ImageTexture.create_from_image(im); _iris_cache[tx] = t; return t

func _brazos_abajo():
	# Reposo natural relajado (elimina la pose A rígida)
	_girar_global("LeftUpperArm", Vector3(0, 0, 1), deg_to_rad(_signo_lado("LeftUpperArm") * 74.0))
	_girar_global("RightUpperArm", Vector3(0, 0, 1), deg_to_rad(_signo_lado("RightUpperArm") * 74.0))
	_girar_global("LeftLowerArm", Vector3(0, 1, 0), deg_to_rad(-_signo_lado("LeftLowerArm") * 18.0))
	_girar_global("RightLowerArm", Vector3(0, 1, 0), deg_to_rad(-_signo_lado("RightLowerArm") * 18.0))

func _signo_lado(hueso: String) -> float:
	var i := sk.find_bone(hueso); var h := sk.get_bone_global_rest(i).origin
	var hijo := -1
	for c in sk.get_bone_children(i): hijo = c; break
	var dir := (sk.get_bone_global_rest(hijo).origin - h) if hijo >= 0 else Vector3.RIGHT
	return 1.0 if dir.x < 0.0 else -1.0

func _girar_global(hueso: String, eje: Vector3, ang: float):
	var i := sk.find_bone(hueso)
	if i < 0: return
	var padre := sk.get_bone_parent(i)
	var pg := sk.get_bone_global_pose(padre).basis.get_rotation_quaternion() if padre >= 0 else Quaternion()
	var g := Quaternion(eje.normalized(), ang) * (pg * sk.get_bone_pose_rotation(i))
	_base[i] = pg.inverse() * g
	sk.set_bone_pose_rotation(i, _base[i])
	sk.force_update_all_bone_transforms()

func emocion(nombre: String, intensidad := 0.8):
	for e in EMOCIONES: objetivo[e] = 0.0
	if expr.has(nombre): objetivo[nombre] = intensidad
	if FX_EMO.has(nombre) and intensidad >= 0.55:
		var info: Array = FX_EMO[nombre]
		_fx_label.text = info[0]
		_fx_label.modulate = info[1]
		_fx_label.visible = true
		_fx_t = 2.6
		_fx_activo = true
	else:
		_fx_activo = false
		_fx_label.visible = false

func set_mirar(nodo: Node3D):
	mirar_a = nodo
	if nodo == null: return
	_mira_cabeza.target_node = _mira_cabeza.get_path_to(nodo)
	for m in _ojos: m.target_node = m.get_path_to(nodo)

func _physics_process(d: float):
	if _moviendose:
		if nav.is_navigation_finished():
			_moviendose = false
			velocity = Vector3.ZERO
		else:
			var sig := nav.get_next_path_position()
			var dir := Vector3(sig.x - global_position.x, 0.0, sig.z - global_position.z)
			if dir.length() > 0.04:
				dir = dir.normalized()
				velocity = dir * vel_andar
				# El VRM mira hacia -Z, giramos suavemente hacia la dirección de avance
				var ang_dir := atan2(-dir.x, -dir.z)
				rotation.y = lerp_angle(rotation.y, ang_dir, clampf(d * 7.5, 0.0, 1.0))
			else:
				velocity = Vector3.ZERO
	else:
		velocity = velocity.lerp(Vector3.ZERO, clampf(d * 8.0, 0.0, 1.0))
		if _usar_rot_obj:
			rotation.y = lerp_angle(rotation.y, _rot_obj_y, clampf(d * 4.5, 0.0, 1.0))
	move_and_slide()
	position.y = 0.0

func _process(d: float):
	_t += d
	var fase := 2.4 if es_evil else 0.0
	var vel_h := Vector2(velocity.x, velocity.z).length()
	_peso_andar = lerp(_peso_andar, clampf(vel_h / max(vel_andar, 0.1), 0.0, 1.0), clampf(d * 8.0, 0.0, 1.0))
	if _peso_andar > 0.02:
		_paso_t += d * 7.2

	var habla := clampf(energia_voz * 1.4, 0.0, 1.0) if hablando else 0.0

	# Ciclo de caminar suave en piernas y cadera (mezclado con _peso_andar)
	if _rest_piernas.has("Hips"):
		var ih := sk.find_bone("Hips")
		var r_hips: Transform3D = _rest_piernas["Hips"]
		var rebote: float = absf(sin(_paso_t)) * 0.028 * _peso_andar
		var cadera_yaw := sin(_paso_t) * 0.07 * _peso_andar + sin(_t * 0.55 + fase) * 0.018 * (1.0 - _peso_andar)
		sk.set_bone_pose_position(ih, r_hips.origin + Vector3(0, rebote, 0))
		sk.set_bone_pose_rotation(ih, r_hips.basis.get_rotation_quaternion() * Quaternion.from_euler(Vector3(0, cadera_yaw, sin(_paso_t) * 0.03 * _peso_andar)))
	for par_p in [["LeftUpperLeg", "LeftLowerLeg", 1.0], ["RightUpperLeg", "RightLowerLeg", -1.0]]:
		var hu: String = par_p[0]; var hl: String = par_p[1]; var sg: float = par_p[2]
		if _rest_piernas.has(hu):
			var iu := sk.find_bone(hu)
			var ang_u := sin(_paso_t) * 0.42 * sg * _peso_andar
			sk.set_bone_pose_rotation(iu, _rest_piernas[hu].basis.get_rotation_quaternion() * Quaternion.from_euler(Vector3(ang_u, 0, 0)))
		if _rest_piernas.has(hl):
			var il := sk.find_bone(hl)
			var ang_l: float = maxf(0.0, -sin(_paso_t) * sg) * 0.55 * _peso_andar
			sk.set_bone_pose_rotation(il, _rest_piernas[hl].basis.get_rotation_quaternion() * Quaternion.from_euler(Vector3(-ang_l, 0, 0)))

	# Respiración, peso y micro-gesto de torso/hombros al hablar
	var i := sk.find_bone("Chest")
	if i >= 0:
		var pitch := sin(_t * 1.6 + fase) * 0.018 + habla * (0.035 + sin(_t * 4.2 + fase) * 0.024)
		var yaw := sin(_t * 0.8 + fase) * (0.02 + habla * 0.05) - sin(_paso_t) * 0.06 * _peso_andar
		sk.set_bone_pose_rotation(i, sk.get_bone_rest(i).basis.get_rotation_quaternion() * Quaternion.from_euler(Vector3(pitch, yaw, sin(_t * 0.65 + fase) * 0.016)))
	i = sk.find_bone("Spine")
	if i >= 0:
		sk.set_bone_pose_rotation(i, sk.get_bone_rest(i).basis.get_rotation_quaternion() * Quaternion.from_euler(Vector3(habla * 0.028, sin(_t * 0.35 + fase) * 0.022, sin(_t * 0.27 + fase) * 0.014)))

	# Gestos expresivos de brazos/codos (mezclados con braceo al caminar)
	_gesto_t -= d
	if _gesto_t <= 0.0:
		if hablando:
			_gesto_t = randf_range(0.55, 1.25)
			var r := randf()
			if r < 0.38:
				_gesto_l_obj = Vector3(randf_range(0.22, 0.44), randf_range(0.12, 0.28), randf_range(0.28, 0.62))
				_gesto_r_obj = Vector3(randf_range(0.05, 0.14), 0.0, randf_range(0.06, 0.18))
			elif r < 0.76:
				_gesto_r_obj = Vector3(randf_range(0.22, 0.44), randf_range(0.12, 0.28), randf_range(0.28, 0.62))
				_gesto_l_obj = Vector3(randf_range(0.05, 0.14), 0.0, randf_range(0.06, 0.18))
			else:
				_gesto_l_obj = Vector3(randf_range(0.18, 0.34), 0.14, randf_range(0.25, 0.48))
				_gesto_r_obj = Vector3(randf_range(0.18, 0.34), 0.14, randf_range(0.25, 0.48))
		else:
			_gesto_t = randf_range(1.6, 3.2)
			_gesto_l_obj = Vector3(sin(_t * 0.5 + fase) * 0.04, 0.0, 0.05)
			_gesto_r_obj = Vector3(cos(_t * 0.45 + fase) * 0.04, 0.0, 0.05)
	var k_g := 1.0 - exp(-d * (5.6 if hablando else 3.0))
	_gesto_l = _gesto_l.lerp(_gesto_l_obj, k_g)
	_gesto_r = _gesto_r.lerp(_gesto_r_obj, k_g)
	var braceo := sin(_paso_t) * 0.36 * _peso_andar
	for par in [["LeftUpperArm", "LeftLowerArm", _gesto_l, 1.0, -braceo], ["RightUpperArm", "RightLowerArm", _gesto_r, -1.0, braceo]]:
		var iu := sk.find_bone(par[0]); var il := sk.find_bone(par[1]); var g: Vector3 = par[2]; var s: float = par[3]; var br: float = par[4]
		if iu >= 0 and _base.has(iu):
			sk.set_bone_pose_rotation(iu, _base[iu] * Quaternion.from_euler(Vector3(-g.x * 0.65 * (1.0 - _peso_andar) + br, g.y * 0.4 * s, -g.x * 0.22 * s)))
		if il >= 0 and _base.has(il):
			sk.set_bone_pose_rotation(il, _base[il] * Quaternion.from_euler(Vector3(0.0, -g.z * 0.75 * s * (1.0 - _peso_andar), 0.0)))

	# Parpadeo natural (2-5.5 s) con doble parpadeo ocasional
	_parpadeo_en -= d
	if _parpadeo_en <= 0.0:
		_parpadeo_t = 0.0; _parpadeo_en = randf_range(2.0, 5.5) if randf() > 0.16 else 0.24
	var parp := 0.0
	if _parpadeo_t >= 0.0:
		_parpadeo_t += d; parp = clamp(1.0 - abs(_parpadeo_t - 0.07) / 0.07, 0.0, 1.0)
		if _parpadeo_t > 0.15: _parpadeo_t = -1.0

	# Mezcla de emociones + visemas + parpadeo
	for e in EMOCIONES:
		if peso.has(e): peso[e] = lerp(peso[e], objetivo[e], 1.0 - exp(-d * 6.5))
	var w := {}
	for e in EMOCIONES:
		if peso.has(e): w[e] = peso[e]
	var feliz: float = w.get("happy", 0.0)
	for v in VISEMAS: w[v] = visema[v] * (1.0 - feliz * 0.4)
	w["blink"] = parp * (1.0 - feliz * 0.7)
	_aplicar(w)

	# Actualizar posición y flotación del símbolo de emoción
	if _fx_activo:
		_fx_t -= d
		var h_pos := to_local(cabeza())
		var lado := -0.24 if not es_evil else 0.24
		_fx_label.position = h_pos + Vector3(lado, 0.14 + sin(_t * 5.0) * 0.025, 0.06)
		if _fx_t <= 0.0:
			_fx_activo = false
			_fx_label.visible = false

func _aplicar(w: Dictionary):
	var suma := {}
	for nombre in w:
		if not expr.has(nombre): continue
		for e in expr[nombre]:
			var k = [e[0], e[1]]
			suma[k] = suma.get(k, 0.0) + e[2] * w[nombre]
	for nombre in expr:
		for e in expr[nombre]:
			var k = [e[0], e[1]]
			(e[0] as MeshInstance3D).set_blend_shape_value(e[1], clamp(suma.get(k, 0.0), 0.0, 1.0))

func cabeza() -> Vector3:
	var i := sk.find_bone("Head")
	return sk.global_transform * sk.get_bone_global_pose(i).origin + Vector3(0, 0.07, 0)
