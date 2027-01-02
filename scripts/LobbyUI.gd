extends Node

@export var player_info_scene: PackedScene
@export var player_list: Control
@export var card_decks: Control
@export var status_label: Label

@export var card_deck_template: PackedScene

# Server only: card pack hash -> local card pack directory name
var server_deck_map: Dictionary = {}

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	NetworkLobby.player_connected.connect(add_player_to_list)
	NetworkLobby.player_disconnected.connect(remove_player_from_list)
	NetworkLobby.deck_hashes_updated.connect(check_and_process_intersections)
	$LaunchGame.disabled = true
	$LeaveLobby.text = "Close Lobby" if multiplayer.is_server() else "Leave Lobby"
	$LeaveLobby.pressed.connect(func(): NetworkLobby.leave_to_main_menu())

	# Show why we came back to the lobby (if we did)
	show_status(NetworkLobby.lobby_message)
	NetworkLobby.lobby_message = ""

	if multiplayer.is_server():
		add_player_to_list(multiplayer.get_unique_id(), NetworkLobby.player_info)
	add_card_decks_to_list()


func show_status(message: String) -> void:
	if status_label:
		status_label.text = message
		status_label.visible = message != ""


func add_player_to_list(peer_id, player_info):
	if multiplayer.is_server():
		if player_list.has_node(str(peer_id)):
			return
		var new_player_ui = player_info_scene.instantiate()
		# CRITICAL: Name the node using the peer ID.
		# Godot's multiplayer relies on node paths being identical across all clients.
		new_player_ui.name = str(peer_id)
		new_player_ui.player_name = player_info["name"]
		print("Adding Player Info for peer "+str(peer_id))
		player_list.add_child(new_player_ui)


func remove_player_from_list(peer_id):
	if multiplayer.is_server():
		var player_ui = player_list.get_node_or_null(str(peer_id))
		if player_ui:
			player_ui.free()


# Rebuild the player list from NetworkLobby.players. Used once all peers are confirmed
# to be in the lobby scene (e.g. after returning from a game), so the spawned
# entries reach every client.
func rebuild_player_list():
	if not multiplayer.is_server():
		return
	for child in player_list.get_children():
		child.free()
	var peer_ids = NetworkLobby.players.keys()
	peer_ids.sort()
	for peer_id in peer_ids:
		add_player_to_list(peer_id, NetworkLobby.players[peer_id])


func add_card_decks_to_list() -> void:
	var deckPaths: PackedStringArray = DirAccess.get_directories_at("user://card_packs")
	var local_decks = {}
	var local_hashes = []

	for deck_path in deckPaths:
		var pack_hash = Game.compute_cardpack_hash(deck_path)
		local_decks[pack_hash] = deck_path
		local_hashes.append(pack_hash)

	print("Local Hashes: "+str(local_hashes))
	if multiplayer.is_server():
		server_deck_map = local_decks
	# Submitted via the autoload, so it arrives even if the server's lobby scene is not loaded yet
	NetworkLobby.submit_deck_hashes.rpc_id(1, local_hashes)


func check_and_process_intersections() -> void:
	if not multiplayer.is_server():
		return

	# Wait until every currently connected peer has reported its card packs
	var expected_peers = [multiplayer.get_unique_id()] + Array(multiplayer.get_peers())
	for peer_id in expected_peers:
		if not NetworkLobby.peer_deck_hashes.has(peer_id):
			return

	var intersection: Array = NetworkLobby.peer_deck_hashes[expected_peers[0]].duplicate()
	for peer_id in expected_peers.slice(1):
		var hashes = NetworkLobby.peer_deck_hashes[peer_id]
		intersection = intersection.filter(func(h): return h in hashes)
	print("Intersection: "+str(intersection))

	# All peers are in the lobby now, so spawned UI reaches everyone
	rebuild_player_list()

	for child in card_decks.get_children():
		child.free()
	$LaunchGame.disabled = true

	for hash_val in intersection:
		if server_deck_map.has(hash_val):
			var deck_path = server_deck_map[hash_val]
			var new_card_deck_ui = card_deck_template.instantiate()
			print(deck_path)
			new_card_deck_ui.name = deck_path
			new_card_deck_ui.load(deck_path)
			new_card_deck_ui.get_node("CheckButton").toggled.connect(func(state): $LaunchGame.disabled = !multiplayer.is_server() or !state )
			card_decks.add_child(new_card_deck_ui,true)


func get_selected_cardpack():
	for card_deck in card_decks.get_children():
		if card_deck.get_node("CheckButton").button_pressed:
			return card_deck.name
	return ""


func on_launch_game_pressed() -> void:
	if not multiplayer.is_server():
		return
	var selected_cardpack = get_selected_cardpack()
	if selected_cardpack == "":
		show_status("Select a card pack first")
		return
	print("Starting Game with Cardpack: "+str(selected_cardpack))
	NetworkLobby.load_game.rpc("res://scenes/game.tscn",selected_cardpack)
