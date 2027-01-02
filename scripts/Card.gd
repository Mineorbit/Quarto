extends Node3D

@export var card_field_label: PackedScene
@export var card_field_value: PackedScene
@onready var card_name_label = $SubViewport/CardInformation/Name
@onready var card_stats = $SubViewport/CardInformation/Stats/GridContainer
@onready var card_move_sound: AudioStreamPlayer3D = $CardMove
@onready var card_put_sound: AudioStreamPlayer3D = $CardPut

var card_values = {}

var stat_labels = {}
var value_labels = {}

var plain_card_name

var target_position: Vector3
var target_rotation: Quaternion
## Size multiplier relative to the card's authored scale (shrunk to fit many cards on the table)
var target_scale: float = 1.0
var base_scale: Vector3

## Name tag shown over the card while it lies on the table
var name_tag: Label3D
const NAME_TAG_OFFSET = Vector3(0, 1.15, -0.1)




func initialize_card(card_name,card_value_array):
	card_name_label.text = card_name
	plain_card_name = card_name
	card_values = card_value_array
	for item in card_values:
		var card_stat_label = card_field_label.instantiate()
		card_stat_label.text = str(item)
		card_stats.add_child(card_stat_label)
		stat_labels[item] = card_stat_label
		var card_stat_value = card_field_value.instantiate()
		card_stat_value.text = str(card_values[item])
		value_labels[item] = card_stat_value
		card_stats.add_child(card_stat_value)


func set_image(card_image_path):
	var new_mat = StandardMaterial3D.new()
	if FileAccess.file_exists(card_image_path):
		var image = Image.load_from_file(card_image_path)
		var card_texture = ImageTexture.create_from_image(image)
		new_mat.albedo_texture = card_texture
		$CardImage.set_surface_override_material(0, new_mat)
	else:
		# TODO default image
		print("No Image loaded for card")

# Call this on the server/authority
func request_reparent(new_parent: Node, front: bool = true) -> void:
	if not multiplayer.is_server():
		return
	rpc("_execute_reparent", new_parent.get_path(), front)


@rpc("call_local", "reliable")
func _execute_reparent(new_parent_path: NodePath, front: bool) -> void:
	var target = get_node_or_null(new_parent_path)
	if target:
		if get_parent() != target:
			reparent(target, true)
		
		# Move to end if front is true, or position 0 if false
		var target_index = -1 if front else 0
		target.move_child(self, target_index)

@export var highlight_color: Color

# Host only over the network; the local player may also call it directly for instant feedback
@rpc("authority", "call_local", "reliable")
func highlight_stat(stat_name):
	for item in card_values:
		if stat_labels[item].has_theme_color_override("font_color") and item != stat_name:
			stat_labels[item].remove_theme_color_override("font_color")
			value_labels[item].remove_theme_color_override("font_color")
		else:
			if item == stat_name:
				stat_labels[item].add_theme_color_override("font_color",highlight_color)
				value_labels[item].add_theme_color_override("font_color",highlight_color)

@rpc("authority", "call_local", "reliable")
func clear_stat_selection():
	highlight_stat("")


var eps = 0.0001

var morph_strength = 0.8

func _process(delta: float) -> void:
	if multiplayer.is_server():
		if (position - target_position).length_squared() > eps:
			position = morph_strength*position + (1-morph_strength)*target_position
		else:
			position = target_position
		quaternion = quaternion.slerp(target_rotation,0.2)
		scale = scale.lerp(base_scale * target_scale, 0.2)

var _last_position: Vector3
var _was_moving_fast: bool = false


@export var speed_threshold: float = 2.0 # Meters per second

func _ready() -> void:
	_last_position = global_position
	base_scale = scale

# Shows who played this card; an empty text hides the tag.
@rpc("authority", "call_local", "reliable")
func set_name_tag(text: String, highlighted: bool = false):
	if text == "":
		if name_tag:
			name_tag.visible = false
		return
	if name_tag == null:
		name_tag = Label3D.new()
		name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_tag.no_depth_test = true
		name_tag.render_priority = 10
		name_tag.outline_render_priority = 9
		name_tag.pixel_size = 0.004
		name_tag.font_size = 48
		name_tag.outline_size = 14
		name_tag.outline_modulate = Color.BLACK
		name_tag.position = NAME_TAG_OFFSET
		add_child(name_tag)
	name_tag.text = text
	name_tag.modulate = highlight_color if highlighted else Color.WHITE
	name_tag.visible = true

func _physics_process(delta: float) -> void:
	var distance_moved := global_position.distance_to(_last_position)
	var current_speed := distance_moved / delta
	
	if current_speed > speed_threshold and not _was_moving_fast:
		if not card_move_sound.playing:
			card_move_sound.play()
			
	_was_moving_fast = current_speed > speed_threshold
	_last_position = global_position
