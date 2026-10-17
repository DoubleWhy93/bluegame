class_name Mats
extends RefCounted
## Shared materials and mesh helpers for the primitive-based art style.

static var _cache := {}


static func solid(color: Color, metallic := 0.2, roughness := 0.7) -> StandardMaterial3D:
	var key := "solid:%s:%.2f:%.2f" % [color.to_html(), metallic, roughness]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.metallic = metallic
		m.roughness = roughness
		_cache[key] = m
	return _cache[key]


static func glow(color: Color, energy := 3.0) -> StandardMaterial3D:
	var key := "glow:%s:%.2f" % [color.to_html(), energy]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = energy
		_cache[key] = m
	return _cache[key]


## Shared per team color, for things that never change sides (units, turrets).
static func team(team_id: int) -> StandardMaterial3D:
	var key := "team:%d" % team_id
	if not _cache.has(key):
		_cache[key] = team_accent(Team.color(team_id).darkened(0.2))
	return _cache[key]


## Not cached: buildings recolor their own instance when captured.
static func team_accent(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	set_team_color(m, color)
	return m


static func set_team_color(m: StandardMaterial3D, color: Color) -> void:
	m.albedo_color = color
	m.metallic = 0.4
	m.roughness = 0.55
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.08


static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func cylinder(top: float, bottom: float, height: float, segments := 20) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = segments
	return m


static func sphere(radius: float, hemisphere := false) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius if hemisphere else radius * 2.0
	m.is_hemisphere = hemisphere
	m.radial_segments = 24
	m.rings = 12
	return m


static func torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 32
	m.ring_segments = 8
	return m


static func prism(size: Vector3) -> PrismMesh:
	var m := PrismMesh.new()
	m.size = size
	return m


static func add(parent: Node3D, mesh: Mesh, mat: Material, pos := Vector3.ZERO, rot_deg := Vector3.ZERO, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
