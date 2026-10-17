class_name Assets
extends RefCounted
## Loads the CC0 Poly Haven models and PBR texture sets in assets/ (see assets/CREDITS.md).

const TEX_DIR := "res://assets/textures/%s/%s_%s_1k.jpg"
const MODEL_DIR := "res://assets/models/%s/%s_1k.gltf"
const HDRI := "res://assets/hdri/kloofendal_48d_partly_cloudy_puresky_2k.hdr"

static var _scenes := {}
static var _materials := {}


static func texture(set_id: String, map: String) -> Texture2D:
	return load(TEX_DIR % [set_id, set_id, map])


## PBR material from a texture set (diffuse + GL normal + AO/rough/metal), mapped triplanar in object space
## so it works on primitive meshes without UVs and doesn't swim on moving units.
## With `painted`, the diffuse map is dropped and `tint` is used as a flat paint colour over the set's surface detail.
static func pbr(set_id: String, scale := 0.5, tint := Color.WHITE, metallic := -1.0, painted := false) -> ORMMaterial3D:
	var key := "%s:%.3f:%s:%.2f:%s" % [set_id, scale, tint.to_html(), metallic, painted]
	if _materials.has(key):
		return _materials[key]
	var m := ORMMaterial3D.new()
	if not painted:
		m.albedo_texture = texture(set_id, "diff")
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = texture(set_id, "nor")
	m.orm_texture = texture(set_id, "arm")
	if metallic >= 0.0:
		# Override the texture's metal channel: ORM materials multiply it by `metallic`.
		m.metallic = metallic
	m.uv1_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_materials[key] = m
	return m


## Worn painted armour in any colour (shaders/painted_metal.gdshader), using green_metal_rust for grime and rust.
static func painted_metal(paint: Color, scale := 1.6, rust := 1.0) -> ShaderMaterial:
	var key := "painted:%s:%.2f:%.2f" % [paint.to_html(), scale, rust]
	if _materials.has(key):
		return _materials[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/painted_metal.gdshader")
	m.set_shader_parameter("paint", paint)
	m.set_shader_parameter("diff_tex", texture("green_metal_rust", "diff"))
	m.set_shader_parameter("nor_tex", texture("green_metal_rust", "nor"))
	m.set_shader_parameter("arm_tex", texture("green_metal_rust", "arm"))
	m.set_shader_parameter("scale", scale)
	m.set_shader_parameter("rust_amount", rust)
	_materials[key] = m
	return m


static func model(id: String) -> PackedScene:
	if not _scenes.has(id):
		_scenes[id] = load(MODEL_DIR % [id, id])
	return _scenes[id]


## Instance a model under `parent`. `override` replaces every surface material when given.
static func place(parent: Node3D, id: String, pos: Vector3, scale := 1.0, yaw_deg := 0.0, override: Material = null) -> Node3D:
	var inst := model(id).instantiate() as Node3D
	inst.position = pos
	inst.scale = Vector3.ONE * scale
	inst.rotation_degrees.y = yaw_deg
	parent.add_child(inst)
	if override != null:
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = override
	return inst
