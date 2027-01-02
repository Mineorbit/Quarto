extends Node

# Autoload named Lobby

# These signals can be connected to by a UI lobby scene or the game scene.
signal player_connected(peer_id, player_info)
# Emitted BEFORE the player is removed from `players`, so listeners can still read its info.
signal player_disconnected(peer_id)
signal server_disconnected
# Emitted on the server when a peer (or the server itself) submitted its card pack hashes.
signal deck_hashes_updated
# Emitted on every peer when the host changed the lobby/game settings.
signal game_settings_changed

const PORT = 7000
const DEFAULT_SERVER_IP = "127.0.0.1" # IPv4 localhost
const MAX_CONNECTIONS = 20

const LOBBY_SCENE = "res://scenes/lobby.tscn"
const MAIN_MENU_SCENE = "res://scenes/MainMenu.tscn"
const GAME_SCENE = "res://scenes/game.tscn"
const LOCAL_SETUP_SCENE = "res://scenes/LocalSetup.tscn"

# Local play runs the exact same game code as multiplayer: this machine is the host
# (OfflineMultiplayerPeer, so multiplayer.is_server() is true and RPCs run locally)
# and AI opponents are entries in `players` with an "ai" key (their AI type id).
var is_local_game = false
# AI type ids of the last local game, so the setup screen can restore them
var last_local_opponents: Array = []

# This will contain player info for every player,
# with the keys being each player's unique IDs.
var players = {}

# This is the local player info. This should be modified locally
# before the connection is made. It will be passed to every other peer.
# For example, the value of "name" can be set to something the player
# entered in a UI scene.
var player_info = {"name": "Opfermann"}

var own_id = -1

# Server only: peer ids that finished loading the game scene.
var loaded_peers = {}

var selected_cardpack = ""

# Number of seats of the running game, fixed when the game is loaded.
# Seats of players that drop out stay reserved so positions and ids stay stable.
var game_seat_count = 0

# Message shown once in the lobby after returning from a game (e.g. why the game was aborted).
var lobby_message = ""

# Message shown once in the main menu after leaving / losing the connection.
var menu_message = ""

# Client only: reason the host gave before kicking us (shown instead of "connection lost").
var pending_kick_reason = ""

# Game settings chosen by the host in the lobby, synced to every peer.
# selection_time: seconds to pick a stat, -1 = no time limit (no timer wheel shown)
# reveal_time: seconds the cards stay on the table at each step of a round
# deal_delay: seconds between two cards while dealing
const DEFAULT_GAME_SETTINGS = {"selection_time": 10, "reveal_time": 2.0, "deal_delay": 0.2}
var game_settings: Dictionary = DEFAULT_GAME_SETTINGS.duplicate()

# Server only: card pack hashes per peer id, filled via submit_deck_hashes.
var peer_deck_hashes: Dictionary = {}


func _ready():
	multiplayer.peer_connected.connect(_on_player_connected)
	multiplayer.peer_disconnected.connect(_on_player_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_ok)
	multiplayer.connection_failed.connect(_on_connected_fail)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func join_game(address = ""):
	if address.is_empty():
		address = DEFAULT_SERVER_IP
	var peer = ENetMultiplayerPeer.new()
	var error = peer.create_client(address, PORT)
	if error:
		return error
	multiplayer.multiplayer_peer = peer


func create_game():
	var peer = ENetMultiplayerPeer.new()
	var error = peer.create_server(PORT, MAX_CONNECTIONS)
	if error:
		return error
	multiplayer.multiplayer_peer = peer
	own_id = 1
	load_host_settings()
	players[own_id] = player_info
	player_connected.emit(own_id, player_info)


func remove_multiplayer_peer():
	var old_peer = multiplayer.multiplayer_peer
	if old_peer != null and not old_peer is OfflineMultiplayerPeer:
		old_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	own_id = -1
	loaded_peers.clear()
	peer_deck_hashes.clear()
	selected_cardpack = ""
	game_seat_count = 0
	game_settings = DEFAULT_GAME_SETTINGS.duplicate()
	is_local_game = false


# The host (or local player) starts with the game settings it used last time
func load_host_settings():
	game_settings = DEFAULT_GAME_SETTINGS.duplicate()
	game_settings.merge(Options.load_lobby_settings(), true)
	game_settings_changed.emit()


const NAME_ADJECTIVES = ["Advanced", "Stinky", "Large", "Big", "Tiny", "Honored", "Precious", "Devoted", "Smirkin'", "Befuddled", "Chunky", "Felonious", "Malicious", "Wonderous", "Naughty", "Heinous"]
const NAME_NOUNS = ["Spaniard", "Peggy", "Phil", "Timmy", "John", "Samantha", "Amanda", "Max", "Henry", "Patrick", "Pascal", "Fae", "Aaron", "Hanna","Benjamin", "Nora", "Henri"]

# Random player name, used for the default name in the main menu and for AI opponents.
# Tries to avoid the names in `taken`.
func gen_random_name(taken: Array = []) -> String:
	var random_name := ""
	for attempt in range(20):
		random_name = "%s %s" % [NAME_ADJECTIVES.pick_random(), NAME_NOUNS.pick_random()]
		if not random_name in taken:
			break
	return random_name


# Start a local game against AI opponents with the given card pack.
# Each opponent is {"type": id from Game.AI_TYPES, "name": display name}.
func start_local_game(opponents: Array, cardpack_name: String):
	remove_multiplayer_peer()
	load_host_settings()
	is_local_game = true
	last_local_opponents = opponents.duplicate(true)
	own_id = multiplayer.get_unique_id()
	players[own_id] = player_info
	# Fake peer ids for the AI players
	var next_peer_id = own_id + 1
	for opponent in opponents:
		players[next_peer_id] = {"name": opponent["name"], "ai": opponent["type"]}
		next_peer_id += 1
	load_game(GAME_SCENE, cardpack_name)


# Leave the lobby / game locally and go back to the main menu.
# If the host leaves, the server shuts down and all clients are sent to the main menu too.
var _leaving = false

func leave_to_main_menu(message: String = ""):
	# Closing our own peer must not be reported as "host closed the lobby"
	_leaving = true
	remove_multiplayer_peer()
	_leaving = false
	menu_message = message
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


@rpc("call_local", "reliable")
func load_game(game_scene_path, cardpack_name):
	selected_cardpack = cardpack_name
	assign_player_ids()
	loaded_peers.clear()
	get_tree().change_scene_to_file(game_scene_path)


func assign_player_ids():
	var player_id = 0
	var player_peer_ids = players.keys()
	player_peer_ids.sort()
	for key in player_peer_ids:
		players[key]["player_id"] = player_id
		print("Player "+str(key)+" is "+str(player_id))
		player_id = player_id + 1
	game_seat_count = player_id


# Host only: change one game setting and send the new settings to everyone.
func set_game_setting(key: String, value) -> void:
	if not multiplayer.is_server():
		return
	game_settings[key] = value
	Options.save_lobby_settings(game_settings)
	_sync_game_settings.rpc(game_settings)


@rpc("authority", "call_local", "reliable")
func _sync_game_settings(settings: Dictionary) -> void:
	game_settings = DEFAULT_GAME_SETTINGS.duplicate()
	game_settings.merge(settings, true)
	game_settings_changed.emit()


# Returns the seat (player_id) of a peer in the running game, or -1.
func seat_of_peer(peer_id) -> int:
	if players.has(peer_id):
		return players[peer_id].get("player_id", -1)
	return -1


# Returns the player info of a seat, or {} if nobody sits there (anymore).
func info_of_seat(seat) -> Dictionary:
	for key in players:
		if players[key].get("player_id", -1) == seat:
			return players[key]
	return {}


# Returns the name of the player sitting on a seat, or "" if nobody (anymore).
func name_of_seat(seat) -> String:
	return info_of_seat(seat).get("name", "")


# Returns the AI type id of a seat, or "" if a human plays it.
func ai_type_of_seat(seat) -> String:
	return info_of_seat(seat).get("ai", "")


func is_in_game() -> bool:
	return get_tree().current_scene is Game


# Lives on the autoload (not the lobby scene) so it can be received even if the
# server has not finished loading the lobby scene yet.
@rpc("any_peer", "call_local", "reliable")
func submit_deck_hashes(hashes: Array):
	if not multiplayer.is_server() or is_in_game():
		return
	peer_deck_hashes[multiplayer.get_remote_sender_id()] = hashes
	deck_hashes_updated.emit()


# Host only: send every peer (including the host) back to the lobby.
func request_return_to_lobby(reason: String = ""):
	if not multiplayer.is_server():
		return
	print("Returning to lobby: "+reason)
	return_to_lobby.rpc(reason)


@rpc("authority", "call_local", "reliable")
func return_to_lobby(reason: String):
	loaded_peers.clear()
	selected_cardpack = ""
	lobby_message = reason
	peer_deck_hashes.clear()
	get_tree().change_scene_to_file(LOCAL_SETUP_SCENE if is_local_game else LOBBY_SCENE)


# Called by any peer whose game scene could not be set up (e.g. broken card pack).
@rpc("any_peer", "call_local", "reliable")
func report_game_load_failure(reason: String):
	if not multiplayer.is_server():
		return
	var sender = multiplayer.get_remote_sender_id()
	# Only players of the running game can abort it
	if not players.has(sender) or not is_in_game():
		return
	var sender_name = players[sender]["name"]
	request_return_to_lobby("Card pack error on %s: %s" % [sender_name, reason])


# Every peer will call this when they have loaded the game scene.
@rpc("any_peer", "call_local", "reliable")
func player_loaded():
	if multiplayer.is_server() and players.has(multiplayer.get_remote_sender_id()):
		loaded_peers[multiplayer.get_remote_sender_id()] = true
		_start_game_if_all_loaded()


# Tracked as a set of peers (not a counter) so a player dropping out while
# loading neither blocks the start nor lets it start too early.
func _start_game_if_all_loaded():
	if loaded_peers.is_empty() or not is_in_game():
		return
	for peer_id in players:
		# AI players have nothing to load
		if not loaded_peers.has(peer_id) and not players[peer_id].has("ai"):
			return
	loaded_peers.clear()
	get_tree().current_scene.start_game()


# When a peer connects, send them my player info.
# This allows transfer of all desired data for each player, not only the unique ID.
func _on_player_connected(id):
	if multiplayer.is_server() and is_in_game():
		# Nobody can join a running game: tell them why, then disconnect them
		_kicked.rpc_id(id, "A game is already running in this lobby")
		await get_tree().create_timer(0.5).timeout
		if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
			multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	_register_player.rpc_id(id, player_info)
	if multiplayer.is_server():
		_sync_game_settings.rpc_id(id, game_settings)


@rpc("authority", "reliable")
func _kicked(reason: String):
	pending_kick_reason = reason


@rpc("any_peer", "reliable")
func _register_player(new_player_info):
	var new_player_id = multiplayer.get_remote_sender_id()
	# Late joiners are rejected (and kicked by the server) during a game
	if is_in_game():
		return
	players[new_player_id] = new_player_info
	player_connected.emit(new_player_id, new_player_info)


func _on_player_disconnected(id):
	peer_deck_hashes.erase(id)
	loaded_peers.erase(id)
	if not players.has(id):
		return
	# Listeners (lobby, game) still see the player's info during this signal
	player_disconnected.emit(id)
	players.erase(id)
	if multiplayer.is_server():
		if is_in_game():
			_start_game_if_all_loaded()
		else:
			deck_hashes_updated.emit()


func _on_connected_ok():
	var peer_id = multiplayer.get_unique_id()
	own_id = peer_id
	players[peer_id] = player_info
	player_connected.emit(peer_id, player_info)


func _on_connected_fail():
	remove_multiplayer_peer()
	menu_message = "Could not connect to the lobby"
	# Main menu is still shown; let it refresh its message
	if get_tree().current_scene and get_tree().current_scene.has_method("show_message"):
		get_tree().current_scene.show_message(menu_message)


func _on_server_disconnected():
	if _leaving:
		return
	server_disconnected.emit()
	var reason = pending_kick_reason if pending_kick_reason != "" else "The host closed the lobby"
	pending_kick_reason = ""
	leave_to_main_menu(reason)
