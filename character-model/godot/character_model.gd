class_name CharacterModel
extends Node3D

## Replaces the old procedural avatar with the character supplied in Blender.
## The imported mesh is scaled to the player capsule and lowered to the feet.
##
## Who sees what:
##   - Other players' cameras see everything (BODY_LAYER + FIRST_PERSON_BODY_LAYER).
##   - Your own first-person camera sees ONLY your two hands
##     (FIRST_PERSON_BODY_LAYER). Body, outline, head, face, hair and arms
##     stay on BODY_LAYER, which your camera does not render.
##   - The hidden body still casts its shadow, so you see your own shadow.

@export var body_color := Color(0.23, 0.47, 0.90)
## Same tan as the head of the model, so the hands match the face.
@export var skin_color := Color(0.87, 0.68, 0.42)
@export var outline_width := 0.012
@export var lean_amount := 0.16
@export var lean_smoothing := 9.0

const BODY_LAYER := 2
const FIRST_PERSON_BODY_LAYER := 3
const MODEL_SCALE := 1.45
const PLAYER_FEET_Y := -0.9
const CHARACTER_SCENE: PackedScene = preload("res://assets/models/outrun_character.glb")
const TOON_SHADER: Shader = preload("res://materials/toon_character.gdshader")
const OUTLINE_SHADER: Shader = preload("res://materials/cartoon_outline.gdshader")

var imported_character: Node3D
var left_arm: MeshInstance3D
var right_arm: MeshInstance3D
var left_hand: MeshInstance3D
var right_hand: MeshInstance3D


func _ready() -> void:
	build_character()
	build_avatar_hands()
	set_layer_recursive(self, BODY_LAYER)
	set_first_person_body_layer()

	var camera := get_node_or_null("../Head/Camera3D") as Camera3D
	if camera:
		camera.set_cull_mask_value(BODY_LAYER, false)
		camera.set_cull_mask_value(FIRST_PERSON_BODY_LAYER, true)

	var net_player := get_parent().get_node_or_null("NetSync") as NetPlayer
	if net_player:
		set_player_color(net_player.player_color)


func _process(delta: float) -> void:
	update_lean(delta)


func build_character() -> void:
	if imported_character != null:
		return

	imported_character = CHARACTER_SCENE.instantiate() as Node3D
	if imported_character == null:
		push_error("CharacterModel: imported character scene root must be Node3D.")
		return

	imported_character.name = "ImportedCharacter"
	imported_character.scale = Vector3.ONE * MODEL_SCALE
	imported_character.position.y = PLAYER_FEET_Y
	add_child(imported_character)


func build_avatar_hands() -> void:
	var hand_material := make_toon_material(skin_color)
	var arm_mesh := CylinderMesh.new()
	arm_mesh.top_radius = 0.065
	arm_mesh.bottom_radius = 0.075
	arm_mesh.height = 0.42
	arm_mesh.radial_segments = 16

	left_arm = MeshInstance3D.new()
	left_arm.name = "LeftArm"
	left_arm.mesh = arm_mesh
	left_arm.material_override = hand_material
	left_arm.position = Vector3(-0.255, -0.29, -0.07)
	left_arm.rotation.z = deg_to_rad(-25.0)
	add_child(left_arm)

	right_arm = MeshInstance3D.new()
	right_arm.name = "RightArm"
	right_arm.mesh = arm_mesh
	right_arm.material_override = hand_material
	right_arm.position = Vector3(0.255, -0.29, -0.07)
	right_arm.rotation.z = deg_to_rad(25.0)
	add_child(right_arm)

	var hand_mesh := SphereMesh.new()
	hand_mesh.radius = 0.5
	hand_mesh.height = 1.0
	hand_mesh.radial_segments = 32
	hand_mesh.rings = 16

	left_hand = MeshInstance3D.new()
	left_hand.name = "LeftHand"
	left_hand.mesh = hand_mesh
	left_hand.material_override = hand_material
	left_hand.scale = Vector3(0.14, 0.17, 0.14)
	left_hand.position = Vector3(-0.36, -0.49, -0.10)
	add_child(left_hand)

	right_hand = MeshInstance3D.new()
	right_hand.name = "RightHand"
	right_hand.mesh = hand_mesh
	right_hand.material_override = hand_material
	right_hand.scale = Vector3(0.14, 0.17, 0.14)
	right_hand.position = Vector3(0.36, -0.49, -0.10)
	add_child(right_hand)


## Finds a MeshInstance3D by name anywhere under `root`. find_child("body")
## alone finds the wrong node: when Godot imports the .glb, the node called
## "body" is an empty parent and the mesh under it is renamed "body_2".
## This accepts "body" and "body_<number>", but not "body_outline".
func find_mesh(root: Node, mesh_name: String) -> MeshInstance3D:
	if root is MeshInstance3D:
		var n := String(root.name)
		if n == mesh_name or (n.begins_with(mesh_name + "_") and n.substr(mesh_name.length() + 1).is_valid_int()):
			return root
	for child in root.get_children():
		var found := find_mesh(child, mesh_name)
		if found:
			return found
	return null


func set_player_color(color: Color) -> void:
	body_color = color
	if imported_character == null:
		return

	var body_mesh := find_mesh(imported_character, "body")
	if body_mesh == null:
		push_warning("CharacterModel: no 'body' mesh found to colour.")
		return

	var source_material := body_mesh.get_active_material(0)
	if source_material is StandardMaterial3D:
		var player_material := source_material.duplicate() as StandardMaterial3D
		player_material.albedo_color = color
		body_mesh.set_surface_override_material(0, player_material)
	elif source_material is ShaderMaterial:
		var player_material := source_material.duplicate() as ShaderMaterial
		player_material.set_shader_parameter("base_color", color)
		body_mesh.set_surface_override_material(0, player_material)


func make_toon_material(color: Color) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = TOON_SHADER
	material.set_shader_parameter("base_color", color)

	var outline := ShaderMaterial.new()
	outline.shader = OUTLINE_SHADER
	outline.set_shader_parameter("outline_width", outline_width)
	material.next_pass = outline
	return material


func set_layer_recursive(node: Node, layer: int) -> void:
	if node is VisualInstance3D:
		node.set_layer_mask_value(layer, true)
		for i in range(1, 21):
			if i != layer:
				node.set_layer_mask_value(i, false)

	for child in node.get_children():
		set_layer_recursive(child, layer)


func set_first_person_body_layer() -> void:
	# Only the hands go on the first-person layer. Everything else (tummy,
	# body outline, head, face, hair and the arm cylinders that join the hands
	# to the body) stays on BODY_LAYER: other players see it, you don't.
	# (The hand outline is a next_pass of the hand material, so it comes along.)
	for mesh in [left_hand, right_hand]:
		if is_instance_valid(mesh):
			set_layer_recursive(mesh, FIRST_PERSON_BODY_LAYER)


func update_lean(delta: float) -> void:
	var body := get_parent() as CharacterBody3D
	if body == null:
		return

	var speed := Vector2(body.velocity.x, body.velocity.z).length()
	var local_velocity: Vector3 = body.global_transform.basis.inverse() * Vector3(body.velocity.x, 0.0, body.velocity.z)
	var speed_ratio := clampf(speed / 8.5, 0.0, 1.0)
	var target_pitch := -speed_ratio * lean_amount
	var target_roll := clampf(-local_velocity.x / 8.5, -1.0, 1.0) * lean_amount * 0.65
	var blend := 1.0 - exp(-lean_smoothing * delta)

	rotation.x = lerpf(rotation.x, target_pitch, blend)
	rotation.z = lerpf(rotation.z, target_roll, blend)
