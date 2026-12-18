class_name TankView
extends Node2D
## Draws a Tank from its pre-rendered sheets: 32-direction hull and turret layers with normal maps,
## exhaust from its stacks, damage smoke, recoil, and a burning wreck that outlives the tank.

## Sheets are named <faction>_<type>_t<tier> (tools/blender/vehicles_*.py rendered by sprites.py).
const FACTIONS := {Team.PLAYER: "player", Team.ENEMY: "enemy"}
## Used when a type/tier hasn't been rendered yet.
const FALLBACK := {Team.PLAYER: "scrapper", Team.ENEMY: "warden"}

var tank: Tank
var _name := ""
var _hull: Sprite2D
var _body: MeshInstance3D
var _crest: MeshInstance3D
var _slides: Array[MeshInstance3D] = []
var _half_track := 0.595
var _wheel_radius := 0.158
var _contact: MeshInstance3D
var _turret: Sprite2D
var _dust: CPUParticles2D
var _mud_load := Vector2.ZERO
var _clods: Array[CPUParticles3D] = [null,null]
var _last_position: Vector2
var _last_print: Vector2
var _print_heading := Vector2.ZERO
var _travel := 0.0
var _rolling := Vector2.ZERO
var _last_yaw := 0.0
var _bounce := 0.0
var _dust_time := 0.0
var _dust_speed := 0.0
var _deck_contact := 0.0
var _dust_reverse := false
var _wreck := false
var _exhaust: Array[CPUParticles2D] = []
var _smoke: CPUParticles2D
var _engine_light: OmniLight3D
var _sparks: CPUParticles2D
var _leak: CPUParticles2D
var _sputter := 0.0
var _last_wear := 0.0
var _deck_height := 0.0
var _recoil := 0.0
var _recoil_m := 0.12
var _rock := Vector3.ZERO
var _rock_impulse := Vector3.ZERO
var _ring_r := 1.05
var _scar_slot := 0
var _cooling: Array[Tween] = [null, null, null]
## Directions in the sheet (32 or 64).
var _dirs := 32


static func sheet_name(team: int, kind: String, tier: int) -> String:
	var n := "%s_%s_t%d" % [FACTIONS.get(team, "player"), kind, tier]
	# A sheet counts once it has been rendered (its json has a frame grid and the hull image exists).
	if Sheet.meta(n).has("frames") and ResourceLoader.exists(Sheet.DIR + n + "_hull.png"):
		return n
	if kind == "behemoth":
		return sheet_name(team, "elite", 1)
	if kind == "elite":
		return sheet_name(team, "battle", 3)
	return String(FALLBACK.get(team, "scrapper"))


static func data(team: int, kind: String, tier: int) -> Dictionary:
	return Sheet.meta(sheet_name(team, kind, tier))


func setup(p_tank: Tank) -> void:
	tank = p_tank
	_name = sheet_name(tank.team, tank.kind, tank.tier)
	_dirs = int(Sheet.meta(_name).get("frames", 32))
	_deck_height = float(Sheet.meta(_name).get("pivot", [0, 0, 0.65])[2])
	_hull = Sheet.sprite(_name, "", "frame", "anchor", _name + "_hull")
	_hull.material = WorldView.current.tank_finish
	add_child(_hull)
	_turret = Sheet.sprite(_name, "", "frame", "anchor", _name + "_turret")
	_turret.material = WorldView.current.tank_finish
	if tank.kind == "battle":
		_hull.set_instance_shader_parameter("body_radius", _hull.get_rect().size.x * 0.5)
		_hull.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_turret.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_turret)
	var river := WorldView.current.river
	var key := "%s_%s_t%d" % [FACTIONS.get(tank.team,"player"),tank.kind,tank.tier]
	var crest_key := "Crest_" + key
	var body_key := "Chassis_" + key
	if tank.kind == "battle":
		crest_key = ("CrestA" if tank.team == Team.PLAYER else "CrestB") + str(tank.tier)
		body_key = ("Rover" if tank.team == Team.PLAYER else "Courier")+str(tank.tier)
	if river and river.meshes.has(crest_key):
		_body = river.spawn(body_key,tank.position)
		_crest = river.spawn(crest_key,tank.position)
		if tank.kind == "battle":
			var tube := ("SlideA" if tank.team == Team.PLAYER else "SlideB")+str(tank.tier)
			for x in ([-0.166,0.166] if tank.tier >= 2 else [0.0]):
				var slide := MeshInstance3D.new()
				slide.mesh = river.meshes[tube]
				slide.material_override = river.surface
				slide.position = Vector3(x,0.205,0)
				slide.set_instance_shader_parameter("bore",Vector2(slide.get_aabb().position.z,0.0))
				slide.set_instance_shader_parameter("vehicle",true)
				_crest.add_child(slide)
				_slides.append(slide)
		# Sample a different patch of paint for each vehicle without touching
		# the simulation RNG. Keep it fixed when the scene tree changes.
		var index := _body.get_index()
		var offset := Vector2(fposmod(index * 0.754878,1.0), fposmod(index * 0.56984,1.0))
		_wheel_radius = 0.158 if tank.team == Team.PLAYER else 0.277
		if river.running_gear.has(body_key):
			var gear: Array = river.running_gear[body_key]
			_half_track = gear[0]
			_wheel_radius = gear[1]
			_body.set_instance_shader_parameter("running",Vector4(gear[2],gear[3],gear[4],gear[5]))
		_body.set_instance_shader_parameter("travel",Vector3(0,0,_wheel_radius))
		for item in [_body,_crest]:
			# Setup precedes placement. Never show a model at the map origin.
			item.hide()
			if tank.kind == "battle":
				item.scale = Vector3.ONE * [1.08,1.20,1.32][tank.tier-1]
			item.set_instance_shader_parameter("paint",Team.color(tank.team))
			item.set_instance_shader_parameter("vehicle",true)
			item.set_instance_shader_parameter("wear_offset",offset)
		_contact = MeshInstance3D.new()
		_contact.mesh = river.contact
		if tank.kind != "battle":
			_contact.scale = Vector3.ONE * [0.89,1.06,1.34][tank.tier-1]
		_contact.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_body.add_child(_contact)
		_hull.hide()
		_turret.hide()
	for i in (Sheet.meta(_name).get("exhaust", []) as Array).size():
		if _body:
			continue
		var p := Fx.exhaust()
		add_child(p)
		_exhaust.append(p)
	WorldView.current.units.add_child(self)
	visible = false


func on_fired(distance := 0.12) -> void:
	_recoil = 1.0
	_recoil_m = distance
	if _body and distance>0.0 and not _wreck:
		# Keep the impulse in world space even if the turret changes targets.
		var aim := Iso.forward(tank.turret_yaw)
		_rock_impulse += Vector3(-aim.y,0.0,aim.x)*minf(0.104,distance*0.43)


func _suspension(delta: float) -> Basis:
	if _rock.is_zero_approx() and _rock_impulse.is_zero_approx():
		return Basis.IDENTITY
	# Superimpose shots on the remaining damped spring motion.
	var phase := 19.0*delta
	var decay := exp(-8.5*delta)
	var tilt := (_rock*cos(phase)+_rock_impulse*sin(phase))*decay
	_rock_impulse = (_rock_impulse*cos(phase)-_rock*sin(phase))*decay
	_rock = tilt
	if _rock.length_squared()+_rock_impulse.length_squared()<0.00000004:
		_rock = Vector3.ZERO
		_rock_impulse = Vector3.ZERO
	var angle := _rock.limit_length(0.063)
	_body.set_instance_shader_parameter("suspension",_body.basis.orthonormalized().transposed()*angle)
	return Basis(angle.normalized(),angle.length()) if not angle.is_zero_approx() else Basis.IDENTITY


func fire_cannon(fallback: Vector3, barrel: int) -> Vector3:
	if barrel >= _slides.size() or not visible:
		return fallback
	var slide := _slides[barrel]
	var tip := slide.to_global(Vector3(0,0,slide.get_aabb().position.z))
	var kick := slide.create_tween()
	kick.tween_property(slide,"position:z",0.195,0.044).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	kick.tween_property(slide,"position:z",0.0,0.235).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var fumes := Fx.bore_smoke()
	add_child(fumes)
	var cool := slide.create_tween()
	cool.tween_method(_cool_bore.bind(slide,fumes,slide.get_aabb().position.z),1.0,0.0,0.57)
	cool.tween_interval(fumes.lifetime)
	cool.tween_callback(fumes.queue_free)
	return tip


func _cool_bore(heat: float, slide: MeshInstance3D, fumes: CPUParticles2D, end: float) -> void:
	slide.set_instance_shader_parameter("bore",Vector2(end,heat*heat))
	var tip := slide.to_global(Vector3(0,0,end))
	fumes.position = Iso.to_screen(Vector2(tip.x,tip.z),tip.y)-position
	var forward := -slide.global_basis.z
	fumes.direction = Iso.to_screen(Vector2(forward.x,forward.z)).normalized()
	fumes.emitting = heat > 0.0 and not _wreck and visible


func arc_origin(fallback: Vector3) -> Vector3:
	if _crest and visible:
		return _crest.to_global(Vector3.UP * (_crest.get_aabb().end.y - 0.045))
	return fallback


func flame_origin(fallback: Vector3) -> Vector3:
	if _crest and visible:
		var tip := _crest.to_global(Vector3(0,0,_crest.get_aabb().position.z + 0.024))
		tip.y = fallback.y
		return tip
	return fallback


## Visual anchors on the miniature roof. They rotate with the mesh after the
## burst. A glancing flash never displaces a cooling mark from an earlier hit.
func impact_anchor(fallback: Vector3, glance: bool, incoming := Vector3.ZERO) -> Vector3:
	if not _crest or not visible or _wreck:
		return fallback
	var slot := 2 if glance else _scar_slot
	var param: StringName = [&"scar_a", &"scar_b", &"glint"][slot]
	var point: Vector3 = [Vector3(-0.14,0.45,-0.10), Vector3(0.17,0.4,0.01), Vector3(0,0.38,0.04)][slot]
	var strike := Vector3(incoming.x,0,incoming.z).normalized()
	if not strike.is_zero_approx():
		# The scar belongs to the rotating turret, the shove to the world.
		var face := _crest.basis.orthonormalized().transposed()*(-strike)
		var side := Vector3(-face.z,0,face.x)
		var offset := 0.0 if glance else (-0.12 if slot==0 else 0.12)
		point = face*(0.39 if glance else 0.325)+side*offset
		point.y = 0.34 if glance else 0.375
		_rock_impulse += Vector3.UP.cross(strike)*(0.019 if glance else 0.068)
	if not glance:
		_scar_slot = 1 - _scar_slot
	if _cooling[slot]:
		_cooling[slot].kill()
	var set_heat := func(heat: float) -> void:
		_crest.set_instance_shader_parameter(param,Vector4(point.x,point.y,point.z,heat))
	set_heat.call(1.0)
	_cooling[slot] = create_tween()
	_cooling[slot].tween_method(set_heat,1.0,0.0,0.54 if glance else 1.65)
	return _crest.to_global(point)


func _process(delta: float) -> void:
	if not _wreck and is_instance_valid(tank) and tank.is_inside_tree():
		_recoil = maxf(0.0, _recoil - delta * 3.0)
		_update(delta)
		# Physics movement can skip render frames. Keep the emitter alive between ticks.
		var motion := Iso.to_ground(position-_last_position)
		if _body and motion.length_squared() > 2.25:
			_dust_time = 0.0
		elif visible and position.distance_squared_to(_last_position) > 0.001:
			_dust_time = 0.08
			_dust_reverse = motion.dot(Iso.forward(tank.hull_yaw)) < 0.0
		else:
			_dust_time = maxf(0.0, _dust_time - delta)
		var travelling := _dust_time > 0.0
		if travelling and not _dust:
			_dust = Fx.track_dust()
			if _body:
				_dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINTS
			add_child(_dust)
			move_child(_dust, 0)
		if _dust:
			_dust.position = Iso.to_screen(-Iso.forward(tank.hull_yaw) * _ring_r * 0.78)
			if _body and travelling:
				var heading := Iso.forward(tank.hull_yaw) * (-1.0 if _dust_reverse else 1.0)
				_dust.position = Iso.to_screen(-heading * _ring_r * 0.78)
				var side := Iso.to_screen(heading.orthogonal()) * (_half_track * _body.scale.x)
				_dust.emission_points = PackedVector2Array([-side,side])
				# Smooth distance per rendered frame, including frames between physics ticks.
				var speed := motion.length()/maxf(delta,0.001)
				_dust_speed = lerpf(_dust_speed,speed,1.0-exp(-delta*9.0))
				var churn := smoothstep(0.2,4.4,_dust_speed)*(1.0-0.89*_deck_contact)
				churn *= 1.0-0.84*_throw_mud(motion.length(),churn)
				_dust.direction = (-Iso.to_screen(heading).normalized()+Vector2.UP*0.36).normalized()
				_dust.initial_velocity_max = 16.0+47.0*churn
				# Scale new particles only. Existing clouds should drift clear after braking.
				_dust.scale_amount_min = 0.07+0.29*churn
				_dust.scale_amount_max = 0.21+0.80*churn
			elif _body:
				_dust_speed = 0.0
				_stop_clods()
			_dust.emitting = travelling
		_last_position = position
		visible = true
		_update_damage(delta)
	queue_redraw()


func _throw_mud(distance: float, churn: float) -> float:
	var ground := Vector2(tank.position.x,tank.position.z)
	var right := _body.global_basis.x
	var side := Vector2(right.x,right.z)*_half_track
	var wet := 0.0
	var old_load := _mud_load
	for i in 2:
		var sign_x := -1.0 if i==0 else 1.0
		var rut := WorldView.current.river.rut_depth(ground+side*sign_x)*(1.0-_deck_contact)
		wet += rut*0.5
		# Pick up soil in the groove and shed it over a longer dry run.
		var rate := 1.3 if rut>_mud_load[i] else 0.061
		_mud_load[i] = lerpf(_mud_load[i],rut,1.0-exp(-distance*rate))
		if rut*churn<0.075:
			if _clods[i]:
				_clods[i].emitting = false
			continue
		if not _clods[i]:
			_clods[i] = Fx.track_clods()
			_body.add_child(_clods[i])
		var p := _clods[i]
		var rear := -1.0 if _dust_reverse else 1.0
		p.position = Vector3(sign_x*_half_track,0.17,rear*0.86)
		p.direction = (_body.global_basis*Vector3(sign_x*0.85,1.0,rear*1.1)).normalized()
		p.initial_velocity_max = 1.6+2.85*churn*rut
		p.emitting = true
	if _mud_load != old_load:
		_body.set_instance_shader_parameter("track_soil",_mud_load)
	return wet


func _stop_clods() -> void:
	for p in _clods:
		if p:
			p.emitting = false


func _update_damage(delta: float) -> void:
	var wear := clampf(1.0 - tank.hp / tank.max_hp, 0.0, 1.0)
	if wear != _last_wear:
		_last_wear = wear
		if _body:
			_body.set_instance_shader_parameter("damage",wear*0.69)
			_crest.set_instance_shader_parameter("damage",wear*0.57)
			for slide in _slides:
				slide.set_instance_shader_parameter("damage",wear*0.57)
			if wear == 0.0:
				for cooling in _cooling:
					if cooling:
						cooling.kill()
				for param in [&"scar_a",&"scar_b",&"glint"]:
					_crest.set_instance_shader_parameter(param,Vector4.ZERO)
		_apply_wear(_hull, _deck_height, wear)
		_apply_wear(_turret, _deck_height + 0.28, wear * 0.7)
	if tank.engine_damaged():
		var source := _hull.position + Iso.to_screen(-Iso.forward(tank.hull_yaw) * 0.62, _deck_height)
		if _body:
			source = _vent_engine(delta,wear)
		if _smoke == null:
			_smoke = Fx.smoke_column(self, source, 0.88)
			_smoke.lifetime = 2.4
			_smoke.initial_velocity_min = 28
			_smoke.initial_velocity_max = 46
			_smoke.preprocess = 0.36
		_smoke.position = source
		_smoke.modulate.a = 1.0 - 0.3 * (1.0 - wear) / Defs.ENGINE_DAMAGE_HP
	elif _smoke != null:
		_stop_engine_fx()
		_smoke.emitting = false
		var clear := _smoke.create_tween()
		clear.tween_interval(_smoke.lifetime)
		clear.tween_callback(_smoke.queue_free)
		_smoke = null


func _vent_engine(delta: float, wear: float) -> Vector2:
	if not _engine_light:
		var bay := _body.get_aabb()
		_engine_light = OmniLight3D.new()
		_engine_light.light_color = Color(1.0,0.32,0.065)
		_engine_light.omni_range = 1.28
		_engine_light.position = Vector3(0.13,_deck_height/_body.scale.y+0.21,bay.end.z*0.66)
		_body.add_child(_engine_light)
		_sputter = float(_body.get_index()%11)
		_sparks = Fx.wreck_embers(self,Vector2.ZERO)
		_sparks.amount = 17
		_sparks.lifetime = 0.56
		_sparks.gravity = Vector2(18,129)
		_sparks.spread = 51
		_sparks.initial_velocity_min = 38
		_sparks.initial_velocity_max = 98
		_leak = Fx.oil_drips()
		WorldView.current.river.ground_marks.add_child(_leak)
	_sputter += delta
	var pulse := pow(maxf(0.0,sin(_sputter*10.3)+0.26*sin(_sputter*24.0)),3.0)
	var severity := clampf(1.0-(1.0-wear)/Defs.ENGINE_DAMAGE_HP,0.0,1.0)
	_engine_light.light_energy = (0.36+1.74*pulse)*(0.64+severity)
	var vent := _engine_light.global_position
	var flat := Vector2(vent.x,vent.z)
	_leak.position = Iso.to_screen(flat,tank.position.y)
	_sparks.position = Iso.to_screen(flat,vent.y-0.09)-position
	_sparks.emitting = pulse>0.41
	return _sparks.position


func _stop_engine_fx() -> void:
	if is_instance_valid(_engine_light):
		_engine_light.queue_free()
		_engine_light = null
		_sparks.queue_free()
		_sparks = null
	if is_instance_valid(_leak):
		_leak.emitting = false
		var dry := _leak.create_tween()
		dry.tween_interval(_leak.lifetime)
		dry.tween_callback(_leak.queue_free)
		_leak = null


func _apply_wear(sprite: Sprite2D, height: float, wear: float) -> void:
	var heading := Iso.forward(sprite.frame * TAU / _dirs)
	var axis := Iso.to_screen(heading)
	axis.y /= sin(Iso.ELEVATION)
	axis = axis.normalized()
	var lift := height * Iso.RENDER_PPM * cos(Iso.ELEVATION)
	sprite.set_instance_shader_parameter("damage_pose", Vector4(axis.x, axis.y, lift, wear))


func _update(delta: float) -> void:
	var ground := Vector2(tank.position.x, tank.position.z)
	position = Iso.to_screen(ground, tank.position.y)
	var heading := Iso.forward(tank.hull_yaw)
	var displacement := Iso.to_ground(position - _last_position)
	var step := displacement.length()
	# Never connect a spawn or a teleport to the previous location.
	if not visible or step > 1.5:
		_last_print = position
		_print_heading = heading
		_bounce = 0.0
	else:
		_travel += step
		if _body:
			var advance := displacement.dot(heading) / _body.scale.x
			var turn := angle_difference(_last_yaw,tank.hull_yaw)*_half_track
			_rolling += Vector2(advance-turn,advance+turn)
			if step > 0.0 or turn != 0.0:
				_body.set_instance_shader_parameter("travel",Vector3(_rolling.x,_rolling.y,_wheel_radius))
		if _body:
			# Stamp at a fixed distance even when movement spans several
			# tread lengths between rendered frames. Retain the remainder.
			var spacing := 0.165 * _body.scale.x
			var distance := Iso.to_ground(position - _last_print).length()
			if step < 0.001:
				_print_heading = heading
			while distance >= spacing:
				var fraction := spacing / distance
				var next := _last_print.lerp(position,fraction)
				var axis := _print_heading.rotated(_print_heading.angle_to(heading)*fraction)
				WorldView.current.print_tracks(_last_print,next,axis,tank.team == Team.PLAYER,_body.scale.x*_half_track/0.595,_print_heading)
				_last_print = next
				_print_heading = axis
				distance -= spacing
		elif Iso.to_ground(position - _last_print).length() >= 0.18:
			WorldView.current.print_tracks(_last_print, position, heading, tank.team == Team.PLAYER)
			_last_print = position
		var lift := sin(_travel * 5.2) + 0.42 * sin(_travel * 9.7)
		_bounce = lerpf(_bounce, lift if step > 0.001 or _dust_time > 0.0 else 0.0, 1.0 - exp(-18.0 * delta))
	_last_yaw = tank.hull_yaw
	var hull_frame := Iso.frame_of(tank.hull_yaw, _dirs)
	var turret_frame := Iso.frame_of(tank.turret_yaw, _dirs)
	if _hull.frame != hull_frame:
		_hull.frame = hull_frame
		if _last_wear > 0.0:
			_apply_wear(_hull, _deck_height, _last_wear)
	if _turret.frame != turret_frame:
		_turret.frame = turret_frame
		if _last_wear > 0.0:
			_apply_wear(_turret, _deck_height + 0.28, _last_wear * 0.7)
	var piv: Array = Sheet.meta(_name).get("pivot", [0, 0, 0])
	var pivot := Iso.forward(tank.hull_yaw) * float(piv[1])
	var kick := Iso.to_screen(-Iso.forward(tank.turret_yaw) * _recoil_m)
	_hull.position = kick * (0.26 * _recoil * cos((1.0 - _recoil) * TAU))
	_hull.position.y += _bounce
	_turret.position = _hull.position + Iso.to_screen(pivot) + kick * _recoil * _recoil
	if _body:
		_deck_contact = WorldView.current.river.deck_contact(ground)
		_body.position = tank.position + Vector3.UP * (-0.033 + 0.094*_deck_contact - _bounce / Iso.PPM)
		if not visible:
			_body.show()
			_crest.show()
		_body.rotation.y = tank.hull_yaw
		_contact.position.y = (0.127 + _bounce / Iso.PPM) / _body.scale.y
		_contact.set_instance_shader_parameter("highlighted",tank.selected)
		_crest.position = _body.position + Vector3.UP * _body.scale.y * (0.52 if tank.team == Team.PLAYER else 0.595)
		if tank.kind != "battle":
			_crest.position = _body.position + Vector3(pivot.x,_deck_height,pivot.y)
		var sprung := _suspension(delta)
		var axle := _body.position+Vector3.UP*0.22*_body.scale.y
		_crest.position = axle+sprung*(_crest.position-axle)
		_crest.basis = sprung*Basis(Vector3.UP,tank.turret_yaw)*Basis.from_scale(_body.scale)
		var transmission := 1.0 if _slides.is_empty() else 0.18
		_crest.position += _crest.basis.z * _recoil_m * _recoil * _recoil * transmission
	var stacks: Array = Sheet.meta(_name).get("exhaust", [])
	for i in _exhaust.size():
		var p: Array = stacks[i]
		var g := Iso.forward(tank.hull_yaw) * float(p[1]) + Iso.forward(tank.hull_yaw - PI / 2) * float(p[0])
		_exhaust[i].position = Iso.to_screen(g, float(p[2])) + _hull.position
		# Stacks behind the turret draw under it, stacks in front over it.
		move_child(_exhaust[i], _turret.get_index() if Iso.to_screen(g).y < 0.0 else get_child_count() - 1)


func _draw() -> void:
	if not _body:
		draw_texture_rect(WorldView.current.soft, Rect2(-66, -25, 144, 62), false, Color(0.035, 0.026, 0.018, 0.76))
	if _wreck or not is_instance_valid(tank) or not tank.is_alive():
		return
	var team_color := Team.color(tank.team)
	if not _body:
		Fx.draw_ground_ring(self, Vector2.ZERO, _ring_r, Color(team_color, 0.9), 2.1)
	if tank.selected and not _body:
		Fx.draw_ground_ring(self, Vector2.ZERO, _ring_r + 0.2, Color(0.45, 1.0, 0.6, 0.9))


func _set_heat(heat: float) -> void:
	if _body:
		_body.set_instance_shader_parameter("wreck_heat", heat)
		_crest.set_instance_shader_parameter("wreck_heat", heat)
		for slide in _slides:
			slide.set_instance_shader_parameter("wreck_heat",heat)
		return
	_hull.set_instance_shader_parameter("wreck_heat", heat)
	_turret.set_instance_shader_parameter("wreck_heat", heat)


## The tank is gone: leave a burnt-out hulk that burns, smokes, then fades away.
func on_destroyed() -> void:
	_wreck = true
	if _body:
		_body.set_instance_shader_parameter("suspension",Vector3.ZERO)
	_stop_clods()
	_stop_engine_fx()
	if _body:
		_contact.set_instance_shader_parameter("highlighted",false)
		var shadow_fade := _contact.create_tween()
		shadow_fade.tween_interval(37)
		shadow_fade.tween_property(_contact,"transparency",1.0,6.0)
		for item in [_body,_crest] + _slides:
			item.set_instance_shader_parameter("damage",1.4)
			var fade: Tween = item.create_tween()
			fade.tween_interval(37)
			fade.tween_property(item,"transparency",1.0,6.0)
	if _dust:
		_dust.emitting = false
	queue_redraw()
	set_process(false)
	_set_heat(1.0)
	var shift := Vector2(randf_range(-6, 6), randf_range(-4, 2))
	Fx.wreck_scatter(position, tank.team == Team.ENEMY)
	if _body:
		WorldView.current.river.scatter_salvage(tank.position,tank.hull_yaw,tank.team,_body.scale.x)
	var settle := create_tween().set_parallel()
	if _body:
		# Both meshes rotate about their own origin. Keep their final poses
		# independent of the simulation node, which may already be gone.
		var lean := 1.0 if shift.x >= 0 else -1.0
		var sink := 0.082 * _body.scale.y
		var slip := _crest.basis.x * shift.x * 0.034
		settle.tween_property(_body,"position:y",_body.position.y-sink,0.38).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		settle.tween_property(_body,"rotation:z",lean*0.074,0.32).set_trans(Tween.TRANS_SINE)
		settle.tween_property(_crest,"position",_crest.position+slip-Vector3.UP*sink*1.45,0.55).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		settle.tween_property(_crest,"rotation",_crest.rotation+Vector3(-0.15,shift.x*0.066,lean*0.19),0.49).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	settle.tween_property(_hull, "position:y", _hull.position.y + 3, 0.4).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	settle.tween_property(_turret, "position", _turret.position + shift + Vector2.DOWN * 8, 0.55).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	settle.tween_property(_turret, "rotation", signf(shift.x) * 0.12, 0.45)
	settle.tween_method(_set_heat, 1.0, 0.0, 18.0)
	for e in _exhaust:
		e.emitting = false
	if _smoke:
		_smoke.emitting = false
	var fire := Fx.fire_column(self, Vector2(0, -16))
	var embers := Fx.wreck_embers(self, Vector2(0, -18))
	var light := Fx.fire_light(self, Vector2(0, -20))
	var smoke := Fx.smoke_column(self, Vector2(0, -26), 1.3)
	if _body:
		smoke.amount = 43
		smoke.initial_velocity_min = 68.0
		smoke.initial_velocity_max = 105.0
		smoke.gravity = Vector2(40,-6)
		smoke.spread = 8.0
		smoke.scale_amount_curve = Fx._grow_curve(0.39,1.76)
		smoke.color_ramp = Fx._ramp([
			Color(0.45,0.19,0.08,0.0), Color(0.31,0.24,0.21,0.91),
			Color(0.42,0.38,0.35,0.66), Color(0.59,0.54,0.50,0.0)
		],[0.0,0.085,0.52,1.0])
	var tw := create_tween()
	tw.tween_interval(9.0)
	tw.tween_property(fire, "modulate:a", 0.0, 3.0)
	tw.parallel().tween_property(light, "color", Color.BLACK, 3.0)
	tw.tween_callback(func() -> void:
		fire.queue_free()
		light.queue_free())
	tw.tween_interval(6.0)
	tw.tween_callback(func() -> void: embers.emitting = false)
	tw.tween_interval(19.0)
	tw.tween_callback(func() -> void: smoke.emitting = false)
	tw.tween_property(self, "modulate:a", 0.0, 6.0)
	tw.tween_callback(queue_free)


func _exit_tree() -> void:
	_stop_engine_fx()
	if is_instance_valid(_body):
		_body.queue_free()
	if is_instance_valid(_crest):
		_crest.queue_free()
