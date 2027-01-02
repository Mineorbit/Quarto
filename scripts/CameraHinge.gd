extends Node3D

# Drives the "View" camera (child 0).
# - Player view: every frame the camera moves close to the top card of the own player's
#   stack (behind it, seen from outside the table) and looks at that card.
# - Topdown view: the original hinge-based overview of the table surface.

enum ViewMode {PLAYER, TOPDOWN}

## Horizontal distance of the camera from the top card, away from the table center.
@export var card_view_distance: float = 0.9
## Height of the camera above the top card.
@export var card_view_height: float = 0.9
## Higher = faster camera movement (frame-rate independent).
@export var follow_speed: float = 4.0

@onready var view: Camera3D = get_child(0)
# Local camera orientation as authored in the scene, used for the topdown view.
@onready var view_local_basis: Basis = view.transform.basis

var mode: ViewMode = ViewMode.PLAYER

const TOPDOWN_ROTATION_EULER = Vector3(deg_to_rad(-60), deg_to_rad(-180), 0)
const TOPDOWN_VIEW_POSITION = Vector3(0, 1.6, 2.5)

@rpc("any_peer", "call_local", "reliable")
func set_topdown_view():
	mode = ViewMode.TOPDOWN

@rpc("any_peer", "call_local", "reliable")
func set_player_view(immediate: bool = false):
	mode = ViewMode.PLAYER
	if immediate:
		view.global_transform = _target_transform()

func _process(delta: float) -> void:
	var target := _target_transform()
	var w := 1.0 - exp(-follow_speed * delta)
	var current := view.global_transform
	var new_basis := current.basis.orthonormalized().slerp(target.basis.orthonormalized(), w)
	view.global_transform = Transform3D(new_basis, current.origin.lerp(target.origin, w))

func _target_transform() -> Transform3D:
	if mode == ViewMode.TOPDOWN:
		return _topdown_transform()
	return _player_transform()

func _topdown_transform() -> Transform3D:
	var hinge := Transform3D(Basis.from_euler(TOPDOWN_ROTATION_EULER), global_position)
	return hinge * Transform3D(view_local_basis, TOPDOWN_VIEW_POSITION)

func _player_transform() -> Transform3D:
	var focus := _own_focus_point()
	var table_center := global_position
	var outward := focus - table_center
	outward.y = 0
	if outward.length_squared() < 0.0001:
		outward = _fallback_outward()
	outward = outward.normalized()
	var cam_pos := focus + outward * card_view_distance + Vector3.UP * card_view_height
	return Transform3D(Basis(), cam_pos).looking_at(focus, Vector3.UP)

# World position the camera should look at: own top card, else own hand, else the seat position.
func _own_focus_point() -> Vector3:
	if Game.current_game != null and NetworkLobby.players.has(NetworkLobby.own_id):
		var hand = Game.get_player_hand(Game.get_own_player_id())
		if hand != null:
			var top_card = hand.get_top_card()
			if top_card != null:
				return top_card.global_position
			return hand.global_position
	return global_position + _fallback_outward() * 2.5

# Direction of the own seat, matching PlayerHand.position_of_player_hand (x = cos, z = sin).
func _fallback_outward() -> Vector3:
	var n = max(NetworkLobby.game_seat_count, 1)
	var own = 0
	if NetworkLobby.players.has(NetworkLobby.own_id):
		own = Game.get_own_player_id()
	var angle := float(own) / float(n) * TAU
	return Vector3(cos(angle), 0, sin(angle))
