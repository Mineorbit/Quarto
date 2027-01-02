extends HBoxContainer
# "Return to Lobby" (host only) + "Leave" (anyone) buttons, used in the pause menu and win screen.

@export var return_reason: String = "The host ended the game"

@onready var return_button: Button = $ReturnToLobby
@onready var leave_button: Button = $Leave

func _ready() -> void:
	return_button.pressed.connect(func(): NetworkLobby.request_return_to_lobby(return_reason))
	leave_button.pressed.connect(func(): NetworkLobby.leave_to_main_menu())
	# Only the lobby owner (host) may send everyone back to the lobby
	if not multiplayer.is_server():
		return_button.disabled = true
		return_button.tooltip_text = "Only the host can return everyone to the lobby"
	leave_button.text = "Close Lobby" if multiplayer.is_server() else "Leave to Main Menu"
	leave_button.tooltip_text = "Disconnects everyone" if multiplayer.is_server() else "Disconnect from the lobby"
