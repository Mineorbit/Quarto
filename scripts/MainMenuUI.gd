extends Control

@onready var ip_address_field = $Buttons/OnlineContainer/IP
@onready var username_field = $Buttons/UsernameContainer/Username

const LOBBY_UID = "uid://dw10bco65qepe"
const CREDITS_UID = "uid://bi4o7qt221vwf"

func gen_random_name():
	var adj = ["Advanced", "Stinky", "Large", "Big", "Tiny", "Honored", "Precious", "Devoted", "Smirkin'", "Befuddled", "Chunky", "Felonious", "Malicious", "Wonderous", "Naughty", "Heinous"]
	var name = ["Spaniard", "Peggy", "Phil", "Timmy", "John", "Samantha", "Amanda", "Max", "Henry", "Patrick", "Pascal", "Fae", "Aaron", "Hanna","Benjamin", "Nora", "Henri"]
	return "%s %s" % [adj.pick_random(), name.pick_random()]

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Method (not lambda) connection: Godot removes it automatically when the menu is freed
	NetworkLobby.player_connected.connect(_on_player_connected)
	username_field.text = gen_random_name()
	show_message(NetworkLobby.menu_message)
	NetworkLobby.menu_message = ""


func show_message(message: String) -> void:
	$Message.text = message
	$Message.visible = message != ""


func _on_player_connected(id, _player_info):
	print("Connected: "+str(id))
	if id == NetworkLobby.own_id:
		enter_lobby()


func enter_lobby():
	get_tree().change_scene_to_file(LOBBY_UID)

func on_host_lobby_pressed() -> void:
	NetworkLobby.player_info["name"] = username_field.text
	NetworkLobby.create_game()

func on_play_online_pressed() -> void:
	NetworkLobby.player_info["name"] = username_field.text
	print("Connecting as "+str(NetworkLobby.player_info["name"]))
	NetworkLobby.join_game(ip_address_field.text)


func on_open_carddeck_button_pressed() -> void:
	var path = "user://card_packs/"
	# Convert the user:// path to an absolute system path
	var absolute_path = ProjectSettings.globalize_path(path)
	# Open the folder in the OS file manager
	OS.shell_open(absolute_path)


func on_credits_pressed() -> void:
	get_tree().change_scene_to_file(CREDITS_UID)
