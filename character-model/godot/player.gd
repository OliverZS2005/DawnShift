extends CharacterBody3D

signal tag_target_changed(target: Node3D)

@export var walk_speed := 5.5
@export var sprint_speed := 8.5
@export var ground_acceleration := 22.0
@export var ground_deceleration := 28.0
@export var landing_deceleration := 60.0
@export var air_acceleration := 7.5
@export var air_drag := 0.8
@export var airborne_gravity_multiplier := 1.12
@export_range(0.0, 0.3) var coyote_time := 0.12
@export_range(0.0, 0.3) var jump_buffer_time := 0.14
@export var jump_velocity := 5.0
@export var mouse_sensitivity := 0.002

# Sliding
@export var slide_speed := 11.5
@export var slide_min_speed := 6.0
@export var slide_duration := 1.2
@export var slide_cooldown := 0.5
@export var slide_friction := 2.8
@export var slide_steering := 9.0
@export var slide_camera_height := 1.0
@export var slide_tilt := 8.0
@export var camera_smoothness := 10.0
@export var camera_rotation_smoothness := 14.0
@export var sprint_fov_bonus := 7.0
@export var slide_fov_bonus := 4.0

# Wall hopping
@export var wall_hop_push := 5.5
@export var wall_hop_upward := 4.8
@export var wall_hop_input_grace := 0.18
@export var air_control := 8.0
@export var wall_hop_tilt := 8.0
@export var wall_hop_tilt_speed := 12.0
@export var wall_hop_tilt_recovery := 45.0

@export var wall_hop_camera_bounce := 0.07
@export var wall_hop_camera_speed := 12.0
@export var speed_effect_fade := 4.0

# Head bobbing
@export var walk_bob_amount := 0.025
@export var sprint_bob_amount := 0.04
@export var walk_bob_speed := 8.0
@export var sprint_bob_speed := 11.0
@export var bob_smoothness := 8.0

# Mantling
@export_group("Mantling")
@export var mantle_enabled := true
@export var mantle_forward_distance := 0.9
@export var mantle_height := 1.5
@export var mantle_duration := 0.48
@export var mantle_forward_offset := 0.45
@export var mantle_camera_dip := 0.18
@export var mantle_camera_tilt := 12.0
@export var mantle_arc_height := 0.22

# Tagging
@export_group("Tagging")
@export var is_chaser := false
@export var tag_reach := 2.2
@export var tag_cone_dot := 0.35
@export var tag_collision_mask := 1

# Crosshair
@export_group("Crosshair")
@export var normal_crosshair: Texture2D = preload("res://assets/textures/crosshair_dot.png")
@export var target_crosshair: Texture2D = preload("res://assets/textures/crosshair_hand.png")

# Chaser vignette
@export_group("Chaser Screen Effect")
@export var vignette_fade_speed := 2.5
@export_range(0.0, 1.0) var vignette_opacity := 0.42

@onready var head: Node3D = $Head
@onready var player_camera: Camera3D = $Head/Camera3D
@onready var speed_effect_layer: CanvasLayer = $SpeedEffect
@onready var speed_lines: ColorRect = $SpeedEffect/SpeedLines
@onready var crosshair: TextureRect = $SpeedEffect/Crosshair/dot
@onready var collision_shape: CollisionShape3D = $CollisionShape3D

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var normal_camera_height := 1.55
var feet_offset: float = 0.9
var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var previous_on_floor: bool = false
var camera_base_fov: float = 70.0
var is_local_player := true
var look_yaw := 0.0

var is_sliding := false
var is_sprinting := false
var is_mantling := false

var slide_timer := 0.0
var slide_cooldown_timer := 0.0
var slide_direction := Vector3.ZERO

var wall_hop_armed := false
var can_wall_hop := false
var wall_hop_input_timer: float = 0.0
var wall_hop_camera_offset := 0.0
var wall_hop_tilt_offset := 0.0

# Hand animation communication
var hand_wall_hop_id := 0
var hand_wall_hop_direction := Vector3(0.0, 0.0, 1.0)

# Mantle animation communication
var hand_mantle_id := 0
var mantle_timer := 0.0
var mantle_start_position := Vector3.ZERO
var mantle_target_position := Vector3.ZERO
var mantle_start_head_pitch := 0.0

var bob_time := 0.0
var current_bob_offset := 0.0

# Tagging variables
var tag_area: Area3D
var can_tag_target := false
var current_tag_target: Node3D = null

# Vignette variables
var vignette_material: ShaderMaterial
var vignette_strength := 0.0
var vignette_target := 0.0

const VIGNETTE_SHADER := """
shader_type canvas_item;

uniform vec4 vignette_color : source_color = vec4(0.9, 0.015, 0.025, 1.0);
uniform float strength = 0.0;
uniform float opacity = 0.42;

void fragment() {
	vec2 edge_distance = abs(UV - vec2(0.5)) * 2.0;
	float edge = max(edge_distance.x, edge_distance.y);
	float fade = smoothstep(0.48, 1.0, edge);
	float alpha = fade * strength * opacity;
	COLOR = vec4(vignette_color.rgb, alpha);
}
"""


func _ready() -> void:
	is_local_player = is_multiplayer_authority()
	look_yaw = rotation.y
	head.position.y = normal_camera_height
	feet_offset = measure_feet_offset()
	camera_base_fov = player_camera.fov
	previous_on_floor = is_on_floor()

	if speed_lines.material is ShaderMaterial:
		speed_lines.material = speed_lines.material.duplicate()

	add_to_group("players")

	if is_local_player:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player_camera.make_current()
		update_crosshair()
		create_tag_area()
		create_vignette()
		set_chaser(is_chaser)
	else:
		player_camera.current = false
		speed_effect_layer.visible = false
		set_process_input(false)
		set_process_unhandled_input(false)
		set_physics_process(false)


func _process(delta: float) -> void:
	if not is_local_player:
		return

	vignette_strength = move_toward(
		vignette_strength,
		vignette_target,
		vignette_fade_speed * delta
	)

	if vignette_material:
		vignette_material.set_shader_parameter(
			"strength",
			vignette_strength
		)


func _input(event: InputEvent) -> void:
	if not is_local_player:
		return

	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return

	if event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return

		if event.button_index == MOUSE_BUTTON_RIGHT:
			attempt_tag()
			return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if is_mantling:
			return

		_apply_mouse_look(event.relative)


func _apply_mouse_look(mouse_delta: Vector2) -> void:
	look_yaw = wrapf(look_yaw - mouse_delta.x * mouse_sensitivity, -PI, PI)
	rotation.y = look_yaw

	# Assign pitch directly instead of rotating the already-rolled camera
	# around its local X axis. This keeps fast mouse movement from tilting
	# the look axis or affecting the player's forward direction.
	head.rotation.x = clampf(
		head.rotation.x - mouse_delta.y * mouse_sensitivity,
		deg_to_rad(-89.0),
		deg_to_rad(89.0)
	)


func _physics_process(delta: float) -> void:
	if not is_local_player:
		return

	update_tag_detection()

	if is_mantling:
		update_mantle(delta)
		return

	slide_cooldown_timer = maxf(slide_cooldown_timer - delta, 0.0)
	wall_hop_input_timer = maxf(wall_hop_input_timer - delta, 0.0)
	var jump_pressed: bool = Input.is_action_just_pressed("jump")
	var grounded_before_move: bool = is_on_floor()
	var just_landed: bool = grounded_before_move and not previous_on_floor
	if grounded_before_move:
		coyote_timer = coyote_time
	else:
		coyote_timer = maxf(coyote_timer - delta, 0.0)

	if jump_pressed:
		jump_buffer_timer = jump_buffer_time
		wall_hop_input_timer = wall_hop_input_grace
	else:
		jump_buffer_timer = maxf(jump_buffer_timer - delta, 0.0)

	# FIX: mantling was set up (exports, try_start_mantle, update_mantle, the
	# hand animation id) but nothing ever started it. Pressing jump in the air
	# while against a ledge now climbs onto it, before trying a wall hop.
	if mantle_enabled and jump_buffer_timer > 0.0 and not grounded_before_move and is_on_wall():
		if try_start_mantle():
			jump_buffer_timer = 0.0
			wall_hop_input_timer = 0.0
			previous_on_floor = false
			return

	if not grounded_before_move:
		velocity.y -= gravity * airborne_gravity_multiplier * delta

	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var direction: Vector3 = (Basis(Vector3.UP, rotation.y) * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var sprinting: bool = Input.is_action_pressed("sprint")
	var slide_held: bool = Input.is_action_pressed("slide")
	is_sprinting = sprinting and input_dir.length_squared() > 0.01

	if grounded_before_move:
		wall_hop_armed = false
		can_wall_hop = false

	if Input.is_action_just_pressed("slide") and sprinting and grounded_before_move and not is_sliding and slide_cooldown_timer <= 0.0:
		start_slide(direction)

	if is_sliding:
		slide_timer = maxf(slide_timer - delta, 0.0)
		if direction.length_squared() > 0.01:
			# FIX: read the speed once. Before, velocity.z was scaled with a
			# length computed after velocity.x had already been changed, so
			# steering a slide bled speed and bent it to one side.
			var steer_speed: float = Vector2(velocity.x, velocity.z).length()
			var steered_direction: Vector3 = Vector3(velocity.x, 0.0, velocity.z).normalized().lerp(direction, clampf(slide_steering * delta, 0.0, 0.35)).normalized()
			velocity.x = steered_direction.x * steer_speed
			velocity.z = steered_direction.z * steer_speed
		var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()
		var next_speed: float = maxf(horizontal_speed - slide_friction * delta, 0.0)
		velocity.x = slide_direction.x * next_speed if direction.length_squared() <= 0.01 else velocity.x / maxf(horizontal_speed, 0.001) * next_speed
		velocity.z = slide_direction.z * next_speed if direction.length_squared() <= 0.01 else velocity.z / maxf(horizontal_speed, 0.001) * next_speed
		if not slide_held or slide_timer <= 0.0 or not grounded_before_move or next_speed <= slide_min_speed:
			is_sliding = false
			slide_timer = 0.0

	if not is_sliding:
		var speed: float = sprint_speed if sprinting else walk_speed
		var target_horizontal: Vector3 = direction * speed
		if grounded_before_move:
			var acceleration: float = ground_acceleration if direction.length_squared() > 0.01 else (landing_deceleration if just_landed else ground_deceleration)
			var current_horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
			current_horizontal = current_horizontal.move_toward(target_horizontal, acceleration * delta)
			velocity.x = current_horizontal.x
			velocity.z = current_horizontal.z
		else:
			var air_rate: float = air_acceleration if direction.length_squared() > 0.01 else air_drag
			var air_velocity: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
			if direction.length_squared() > 0.01:
				var desired_speed: float = maxf(speed, air_velocity.dot(direction))
				air_velocity = air_velocity.move_toward(direction * desired_speed, air_rate * delta)
			else:
				air_velocity = air_velocity.move_toward(Vector3.ZERO, air_rate * delta)
			velocity.x = air_velocity.x
			velocity.z = air_velocity.z

	if jump_buffer_timer > 0.0 and coyote_timer > 0.0:
		velocity.y = jump_velocity
		jump_buffer_timer = 0.0
		coyote_timer = 0.0
		is_sliding = false
		wall_hop_armed = sprinting
		can_wall_hop = true
	elif wall_hop_input_timer > 0.0 and not grounded_before_move and is_on_wall() and wall_hop_armed and can_wall_hop:
		perform_wall_hop()
		wall_hop_input_timer = 0.0

	if not is_on_wall() and not grounded_before_move and wall_hop_armed:
		can_wall_hop = true

	move_and_slide()
	update_camera_effects(delta, input_dir, sprinting)
	previous_on_floor = grounded_before_move


func start_slide(direction: Vector3) -> void:
	is_sliding = true
	slide_timer = slide_duration
	slide_cooldown_timer = slide_cooldown
	bob_time = fposmod(bob_time, TAU)

	var current_horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var current_speed: float = current_horizontal.length()
	if current_speed > 0.1:
		slide_direction = current_horizontal / current_speed
	elif direction.length_squared() > 0.01:
		slide_direction = direction.normalized()
	else:
		slide_direction = -global_transform.basis.z

	slide_direction.y = 0.0
	slide_direction = slide_direction.normalized()
	var launch_speed: float = maxf(current_speed, slide_min_speed)
	launch_speed = minf(maxf(launch_speed, slide_speed), sprint_speed + 3.0)
	velocity.x = slide_direction.x * launch_speed
	velocity.z = slide_direction.z * launch_speed


# =========================================================
# CROSSHAIR
# =========================================================

func update_crosshair() -> void:
	if not is_instance_valid(crosshair):
		return

	if is_chaser and can_tag_target:
		crosshair.texture = target_crosshair
	else:
		crosshair.texture = normal_crosshair


# =========================================================
# TAGGING SYSTEM
# =========================================================

func create_tag_area() -> void:
	tag_area = Area3D.new()
	tag_area.name = "TagReach"
	tag_area.collision_layer = 0
	tag_area.collision_mask = tag_collision_mask
	tag_area.monitoring = true
	tag_area.monitorable = false

	tag_area.position = Vector3(0.0, 1.0, -0.65)

	var collision := CollisionShape3D.new()
	collision.name = "TagReachShape"

	var sphere := SphereShape3D.new()
	sphere.radius = tag_reach

	collision.shape = sphere

	tag_area.add_child(collision)
	add_child(tag_area)


func update_tag_detection() -> void:
	var found_target: Node3D = null
	var closest_distance := tag_reach

	can_tag_target = false

	if not is_chaser or not is_instance_valid(tag_area):
		change_tag_target(null)
		update_crosshair()
		return

	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	for candidate in tag_area.get_overlapping_bodies():
		if not candidate is Node3D:
			continue

		if candidate == self:
			continue

		if not candidate.is_in_group("players"):
			continue

		var candidate_chaser: Variant = candidate.get("is_chaser")

		if candidate_chaser == null or bool(candidate_chaser):
			continue

		var offset := candidate.global_position - global_position
		offset.y = 0.0

		var distance := offset.length()

		if distance <= 0.01 or distance > tag_reach:
			continue

		var direction_to_target := offset.normalized()

		if forward.dot(direction_to_target) < tag_cone_dot:
			continue

		if distance < closest_distance:
			closest_distance = distance
			found_target = candidate

	can_tag_target = found_target != null
	change_tag_target(found_target)
	update_crosshair()


func change_tag_target(new_target: Node3D) -> void:
	if current_tag_target == new_target:
		return

	current_tag_target = new_target
	tag_target_changed.emit(new_target)


func attempt_tag() -> void:
	if not is_chaser:
		return

	update_tag_detection()

	if not can_tag_target:
		return

	if not is_instance_valid(current_tag_target):
		return

	var target := current_tag_target

	var session := get_tree().get_first_node_in_group("game_session")

	if session and session.has_method("request_tag"):
		if session.request_tag(self, target):
			change_tag_target(null)
			update_crosshair()
			return

	if target.has_method("set_chaser"):
		target.set_chaser(true)
	else:
		target.set("is_chaser", true)

	set_chaser(false)
	change_tag_target(null)
	update_crosshair()


func set_chaser(value: bool) -> void:
	is_chaser = value
	vignette_target = 1.0 if is_chaser else 0.0
	update_crosshair()


# =========================================================
# CHASER VIGNETTE
# =========================================================

func create_vignette() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "ChaserVignette"
	canvas.layer = 100
	add_child(canvas)

	var overlay := ColorRect.new()
	overlay.name = "VignetteOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var shader := Shader.new()
	shader.code = VIGNETTE_SHADER

	vignette_material = ShaderMaterial.new()
	vignette_material.shader = shader
	vignette_material.set_shader_parameter("strength", 0.0)
	vignette_material.set_shader_parameter("opacity", vignette_opacity)

	overlay.material = vignette_material
	canvas.add_child(overlay)


# =========================================================
# MANTLING
# =========================================================

func measure_feet_offset() -> float:
	var capsule: CapsuleShape3D = collision_shape.shape as CapsuleShape3D

	if capsule == null:
		return 0.9

	return capsule.height * 0.5 + collision_shape.position.y


func try_start_mantle() -> bool:
	var forward: Vector3 = -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	var wall_origin: Vector3 = global_position + Vector3.UP * 1.0
	var wall_end: Vector3 = wall_origin + forward * mantle_forward_distance

	var wall_query := PhysicsRayQueryParameters3D.create(wall_origin, wall_end)
	wall_query.exclude = [get_rid()]

	var wall_result: Dictionary = get_world_3d().direct_space_state.intersect_ray(wall_query)

	if wall_result.is_empty():
		return false

	var wall_normal: Vector3 = wall_result["normal"]

	if absf(wall_normal.y) > 0.3:
		return false

	var wall_position: Vector3 = wall_result["position"]

	var top_origin: Vector3 = wall_position + forward * 0.55 + Vector3.UP * mantle_height
	var top_end: Vector3 = top_origin - Vector3.UP * (mantle_height + 0.6)

	var top_query := PhysicsRayQueryParameters3D.create(top_origin, top_end)
	top_query.exclude = [get_rid()]

	var top_result: Dictionary = get_world_3d().direct_space_state.intersect_ray(top_query)

	if top_result.is_empty():
		return false

	var top_normal: Vector3 = top_result["normal"]

	if top_normal.y < 0.7:
		return false

	var top_position: Vector3 = top_result["position"]

	mantle_start_position = global_position
	mantle_target_position = top_position + forward * mantle_forward_offset
	mantle_target_position.y = top_position.y + feet_offset + 0.04

	mantle_start_head_pitch = head.rotation.x

	mantle_timer = 0.0
	is_mantling = true
	is_sliding = false

	velocity = Vector3.ZERO
	hand_mantle_id += 1

	return true


func update_mantle(delta: float) -> void:
	mantle_timer += delta

	var progress: float = clampf(mantle_timer / maxf(mantle_duration, 0.001), 0.0, 1.0)
	var smooth_progress: float = progress * progress * (3.0 - 2.0 * progress)
	var arc: float = sin(progress * PI) * mantle_arc_height

	global_position = mantle_start_position.lerp(mantle_target_position, smooth_progress)
	global_position.y += arc

	head.position.y = normal_camera_height - sin(progress * PI) * mantle_camera_dip

	var pitch_offset: float = sin(progress * PI) * deg_to_rad(mantle_camera_tilt)
	head.rotation.x = mantle_start_head_pitch + pitch_offset

	velocity = Vector3.ZERO

	if progress >= 1.0:
		global_position = mantle_target_position
		head.position.y = normal_camera_height
		head.rotation.x = mantle_start_head_pitch

		is_mantling = false
		mantle_timer = 0.0
		velocity = Vector3.ZERO


# =========================================================
# WALL HOP
# =========================================================

func perform_wall_hop() -> void:
	var wall_normal: Vector3 = get_wall_normal()
	wall_normal.y = 0.0
	wall_normal = wall_normal.normalized()
	var horizontal_velocity: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	horizontal_velocity += wall_normal * wall_hop_push
	var capped_speed: float = sprint_speed + wall_hop_push
	if horizontal_velocity.length() > capped_speed:
		horizontal_velocity = horizontal_velocity.normalized() * capped_speed
	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z
	velocity.y = wall_hop_upward
	can_wall_hop = false

	hand_wall_hop_direction = (
		global_transform.basis.inverse() * wall_normal
	).normalized()

	hand_wall_hop_id += 1

	wall_hop_camera_offset = wall_hop_camera_bounce

	var wall_side: float = wall_normal.dot(global_transform.basis.x)
	wall_hop_tilt_offset = deg_to_rad(wall_hop_tilt) * -sign(wall_side)


# =========================================================
# CAMERA EFFECTS
# =========================================================

func update_camera_effects(
	delta: float,
	input_dir: Vector2,
	sprinting: bool
) -> void:
	var target_height: float = slide_camera_height if is_sliding else normal_camera_height
	var moving_on_ground: bool = is_on_floor() and input_dir.length() > 0.1 and not is_sliding

	if moving_on_ground:
		var speed_ratio: float = clampf(Vector2(velocity.x, velocity.z).length() / sprint_speed, 0.0, 1.0)
		var bob_speed: float = lerpf(walk_bob_speed, sprint_bob_speed, speed_ratio)
		var bob_amount: float = lerpf(walk_bob_amount, sprint_bob_amount, speed_ratio)
		bob_time += delta * bob_speed
		current_bob_offset = sin(bob_time) * bob_amount
	else:
		current_bob_offset = lerpf(current_bob_offset, 0.0, 1.0 - exp(-bob_smoothness * delta))

	wall_hop_camera_offset = lerpf(wall_hop_camera_offset, 0.0, 1.0 - exp(-wall_hop_camera_speed * delta))
	var height_target: float = target_height + current_bob_offset + wall_hop_camera_offset
	head.position.y = lerpf(head.position.y, height_target, 1.0 - exp(-camera_smoothness * delta))

	wall_hop_tilt_offset = lerpf(wall_hop_tilt_offset, 0.0, 1.0 - exp(-deg_to_rad(wall_hop_tilt_recovery) * delta))
	var target_tilt: float = deg_to_rad(slide_tilt) if is_sliding else wall_hop_tilt_offset
	var lean_target: float = -input_dir.x * deg_to_rad(2.5) if moving_on_ground else 0.0
	var tilt_speed: float = camera_smoothness if is_sliding else camera_rotation_smoothness
	head.rotation.z = lerp_angle(head.rotation.z, target_tilt + lean_target, 1.0 - exp(-tilt_speed * delta))

	var target_intensity: float = 0.0
	if sprinting and input_dir.length() > 0.1 and is_on_floor() and not is_sliding:
		target_intensity = clampf(Vector2(velocity.x, velocity.z).length() / sprint_speed, 0.0, 1.0)

	var camera := head.get_node_or_null("Camera3D") as Camera3D
	if camera:
		var fov_bonus: float = (sprint_fov_bonus if target_intensity > 0.0 else 0.0) + (slide_fov_bonus if is_sliding else 0.0)
		camera.fov = lerpf(camera.fov, camera_base_fov + fov_bonus, 1.0 - exp(-5.0 * delta))

	var shader_material := speed_lines.material as ShaderMaterial
	if shader_material:
		# FIX: the parameter is null until something sets it, and lerpf(null, ...)
		# throws "Invalid type in function lerpf" on the first frame.
		var current_value: Variant = shader_material.get_shader_parameter("intensity")
		var current_intensity: float = float(current_value) if current_value != null else 0.0
		shader_material.set_shader_parameter("intensity", lerpf(current_intensity, target_intensity, 1.0 - exp(-speed_effect_fade * delta)))
