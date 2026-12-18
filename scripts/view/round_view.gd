extends Node3D
## World-space wake shared by rockets and ballistic rounds. Keep the last
## samples after impact so the smoke thins along the actual flight path.

var body: MeshInstance3D
var camera: Camera3D
var powered := false
var trail := ImmediateMesh.new()
var path := PackedVector3Array()
var times := PackedFloat32Array()
var elapsed := 0.0
var lifetime := 0.0
var spent := false


func setup(start: Vector3, rocket: bool) -> void:
	var river := WorldView.current.river
	# Sample the projectile after the shell advances, including its last tick.
	process_priority = 5
	river.add_child(self)
	camera = river.camera
	powered = rocket
	lifetime = 0.72 if powered else 0.32
	body = river.spawn("Rocket" if powered else "HowitzerRound",start)
	body.reparent(self,false)
	body.hide()
	var ribbon := MeshInstance3D.new()
	ribbon.mesh = trail
	ribbon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var smoke := ShaderMaterial.new()
	smoke.shader = preload("res://shaders/round_wake.gdshader")
	smoke.set_shader_parameter("powered",powered)
	ribbon.material_override = smoke
	add_child(ribbon)


func place(at: Vector3, tangent: Vector3) -> void:
	if tangent.length_squared() < 0.00001:
		return
	var axis := tangent.normalized()
	body.position = at
	body.basis = Basis(Quaternion(Vector3.UP,axis))
	body.show()
	var nozzle := at-axis*(0.36 if powered else 0.205)
	if not path.is_empty() and path[-1].distance_squared_to(nozzle)<0.0001:
		return
	path.append(nozzle)
	times.append(elapsed)


func impact() -> void:
	spent = true
	body.hide()


func _process(delta: float) -> void:
	elapsed += delta
	while not times.is_empty() and elapsed-times[0]>lifetime:
		times.remove_at(0)
		path.remove_at(0)
	trail.clear_surfaces()
	if path.size()<2:
		if spent:
			queue_free()
		return
	var eye := camera.global_basis.z
	var across := camera.global_basis.x
	trail.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in path.size():
		var tangent := path[mini(i+1,path.size()-1)]-path[maxi(0,i-1)]
		var perpendicular := eye.cross(tangent)
		if perpendicular.length_squared()>0.00001:
			across = perpendicular.normalized()
		var age := ((elapsed if spent else times[-1])-times[i])/lifetime
		var width := (0.135+age*0.42) if powered else (0.085+age*0.16)
		var centre := path[i]+Vector3(0.31,0.39,0.0)*age*age
		for side in 2:
			trail.surface_set_uv(Vector2(side,age))
			trail.surface_add_vertex(centre+across*width*(side*2-1))
	trail.surface_end()
