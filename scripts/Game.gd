extends Node
class_name Game

@export var CardTemplate: PackedScene
@export var PlayerHand: PackedScene
@export var InfoText: Label
@export var WinScreen: Control
@export var RoundTimer: TextureProgressBar


@export var cameraHinge: Node3D
@export var cardStack: Node3D
@export var cardSurface: Node3D
@export var players: Node3D

enum {UP,DOWN}
var card_spacing = 0.065

var game_cards = []
var card_rules = []


static var player_hands = {}

# Define the phases of your infinite high-level loop
enum GameState {
	LOADING,
	PLAYING,
	PAUSED,
	GAME_OVER
}


# Track the current loop state
var current_state: GameState = GameState.LOADING

static var current_game: Game

# TODO this should vary in local payer mode
# AI opponents that can be picked in the local game setup.
# "id" is stored in NetworkLobby.players[...]["ai"] and passed to ai_pick_stat().
const AI_TYPES = [
	{"id": "easy", "name": "Easy Bot", "description": "A beginner opponent"},
	{"id": "normal", "name": "Normal Bot", "description": "A balanced opponent"},
	{"id": "hard", "name": "Hard Bot", "description": "A strong opponent"},
]

static func get_ai_type(ai_type_id: String) -> Dictionary:
	for ai_type in AI_TYPES:
		if ai_type["id"] == ai_type_id:
			return ai_type
	return {"id": ai_type_id, "name": ai_type_id, "description": ""}

static func get_own_player_id():
	return NetworkLobby.seat_of_peer(NetworkLobby.own_id)

# Server only: seats whose player is still connected (sorted)
var active_seats: Array[int] = []
# Server only: seat -> player name, kept after a player left
var seat_names = {}

static func compute_cardpack_hash(path: String):
	var files = DirAccess.get_files_at("user://card_packs/"+path)
	
	var txt_files = Array(files).filter(func(f: String): return f.get_extension() == "txt")
	
	txt_files.sort()
	
	var combined_hasher = HashingContext.new()
	combined_hasher.start(HashingContext.HASH_SHA256)
	print("Hashing")
	for file_name in txt_files:
		print(file_name)
		var full_path = path.path_join(file_name)
		var file_hash = FileAccess.get_sha256("user://card_packs/"+full_path)
		print(full_path)
		print(file_hash)
		if file_hash != "":
			combined_hasher.update(file_hash.to_utf8_buffer())
			
	return combined_hasher.finish().hex_encode()

signal player_turn_finished(id)

static func get_player_hand(player_id):
	# Only return cached hands that are still valid; never cache a miss, because on clients
	# the hands arrive later via the MultiplayerSpawner.
	if player_hands.has(player_id) and is_instance_valid(player_hands[player_id]):
		return player_hands[player_id]
	var hand = current_game.players.find_child(str(player_id),false,false)
	if hand != null:
		player_hands[player_id] = hand
	return hand




func count_player_card_files(path: String) -> int:
	var count := 0
	for file in DirAccess.get_files_at(path):
		if file.ends_with(".txt") and file.get_basename().is_valid_int():
			count += 1
	return count

func _ready():
	current_game = self
	player_hands.clear()
	player_turn_finished.connect(func(id): play_round(next_active_seat(id)))
	NetworkLobby.player_disconnected.connect(_on_player_disconnected)
	$UI/Submit.pressed.connect(func(): confirm_stat_selection.rpc_id(1))
	var load_error = load_cardpack(NetworkLobby.selected_cardpack)
	if load_error != "":
		push_error("Card pack failed to load: "+load_error)
		InfoText.set_info("Card pack error: "+load_error)
		# The host sends everyone back to the lobby
		NetworkLobby.report_game_load_failure.rpc_id(1, load_error)
		return
	cameraHinge.set_player_view(true)
	NetworkLobby.player_loaded.rpc()

const VALID_DIRECTIONS = ["up", "down"]

# Loads and validates the card pack. Returns "" on success, otherwise a human readable error.
func load_cardpack(path) -> String:
	print("Loading Cardpack: "+path)
	if path == "":
		return "No card pack selected"
	var card_pack_path = "user://card_packs/"+path+"/"
	if not FileAccess.file_exists(card_pack_path+"meta.txt"):
		return "Card pack '%s' has no meta.txt" % path
	var meta_file = FileAccess.open(card_pack_path+"meta.txt", FileAccess.READ)
	if meta_file == null:
		return "Could not open meta.txt of '%s' (error %d)" % [path, FileAccess.get_open_error()]
	var cardset_name = meta_file.get_line()
	print("Cardset: "+cardset_name)
	var number_cards = count_player_card_files(card_pack_path)
	print("Number of Cards: "+str(number_cards))
	while not meta_file.eof_reached():
		var card_rule_line = meta_file.get_line().strip_edges()
		if card_rule_line.is_empty():
			continue
		var card_rule_data = card_rule_line.split(",")
		if card_rule_data.size() < 2:
			return "Invalid stat line '%s' in meta.txt (expected: name,direction)" % card_rule_line
		for k in range(card_rule_data.size()):
			card_rule_data[k] = card_rule_data[k].strip_edges()
		if card_rule_data[0].is_empty():
			return "Stat without a name in meta.txt: '%s'" % card_rule_line
		if not card_rule_data[1] in VALID_DIRECTIONS:
			return "Stat '%s' has unknown direction '%s' (expected up or down)" % [card_rule_data[0], card_rule_data[1]]
		card_rules.append(card_rule_data)
	print("Card Fields: "+str(card_rules))
	if card_rules.is_empty():
		return "meta.txt defines no card stats"
	if number_cards < NetworkLobby.players.size():
		return "Only %d cards for %d players" % [number_cards, NetworkLobby.players.size()]
	for card_id in range(number_cards):
		var result = load_card(path,card_id)
		if result is String:
			return result
		game_cards.append(result)
	return ""


# Returns the card node on success, otherwise an error String.
func load_card(path, card_id):
	var card_path = "user://card_packs/"+path+"/"+str(card_id)+".txt"
	var card_image_path = "user://card_packs/"+path+"/"+str(card_id)+".png"
	if not FileAccess.file_exists(card_path):
		return "Card file %d.txt is missing (cards must be numbered 0..N-1)" % card_id
	var file = FileAccess.open(card_path, FileAccess.READ)
	if file == null:
		return "Could not open %d.txt (error %d)" % [card_id, FileAccess.get_open_error()]

	# Read and validate everything before creating the card
	var card_name = file.get_line().strip_edges()
	if card_name.is_empty():
		return "Card %d.txt has no name in its first line" % card_id
	var card_fields = {}
	for card_rule in card_rules:
		if file.eof_reached():
			return "Card %d.txt ('%s') is missing a value for '%s'" % [card_id, card_name, card_rule[0]]
		var card_field_value = file.get_line().strip_edges()
		if not card_field_value.is_valid_float():
			return "Card %d.txt ('%s'): value '%s' for '%s' is not a number" % [card_id, card_name, card_field_value, card_rule[0]]
		card_fields[card_rule[0]] = card_field_value

	var card = CardTemplate.instantiate()
	card.name = str(card_id)
	cardStack.add_child(card)
	card.initialize_card(card_name,card_fields)
	card.set_image(card_image_path)
	card.target_position = Vector3(0,card_id*card_spacing,0)
	card.target_rotation = Quaternion.from_euler(Vector3(deg_to_rad(-90), 0, 0))
	print("Loaded card: "+str(card_id))
	return card



# Server only: random card order on the stack. Dealing takes cards from the top of the
# stack on the server and card positions are synced, so only the server order matters.
func shuffle_cards():
	InfoText.set_info.rpc("Shuffling Cards")
	var cards = cardStack.get_children()
	cards.shuffle()
	for i in range(cards.size()):
		cardStack.move_child(cards[i], i)
		cards[i].target_position = Vector3(0, i*card_spacing, 0)
	await get_tree().create_timer(reveal_time() / 2.0).timeout

func deal_cards():
	await shuffle_cards()
	InfoText.set_info.rpc("Dealing Cards")
	for i in range(game_cards.size()):
		if active_seats.is_empty():
			return
		var card_owner_id = active_seats[i % active_seats.size()]
		var selected_card = cardStack.get_child(-1)
		get_player_hand(card_owner_id).place_card_in_hand(selected_card)
		await get_tree().create_timer(deal_delay()).timeout
		cameraHinge.set_player_view.rpc()


func seat_name(seat) -> String:
	return seat_names.get(seat, "Player %d" % (seat + 1))


# Next seat after `seat` whose player is still in the game (may be `seat` itself).
func next_active_seat(seat) -> int:
	var seat_count = NetworkLobby.game_seat_count
	for k in range(1, seat_count + 1):
		var candidate = (seat + k) % seat_count
		if candidate in active_seats:
			return candidate
	return seat


# Hands of all seats (including seats whose player left), as [seat, hand] pairs.
func existing_hands() -> Array:
	var result = []
	for seat in range(NetworkLobby.game_seat_count):
		var hand = get_player_hand(seat)
		if hand != null:
			result.append([seat, hand])
	return result


# only called by server
func start_game():
	print("Started Game")
	# Seats come from player_id (sorted peer ids), so names, hands and ids always match.
	# Players that dropped out while loading get no hand.
	active_seats.clear()
	for peer_id in NetworkLobby.players:
		var seat = NetworkLobby.seat_of_peer(peer_id)
		if seat == -1:
			continue
		seat_names[seat] = NetworkLobby.players[peer_id]["name"]

		var playerHand = PlayerHand.instantiate()
		playerHand.name = str(seat)
		playerHand.playerName.text = seat_names[seat]

		players.add_child(playerHand)
		player_hands[seat] = playerHand

		playerHand.target_position = playerHand.position_of_player_hand(seat)
		playerHand.look_at(playerHand.position_of_player_hand(seat)*2 + Vector3.UP*2, Vector3.UP)
		active_seats.append(seat)
	active_seats.sort()

	await get_tree().create_timer(1).timeout
	await deal_cards()
	current_state = GameState.PLAYING
	if not active_seats.is_empty():
		play_round(active_seats[0])


# Server only: a player dropped out. The game continues without them.
func _on_player_disconnected(peer_id):
	if not multiplayer.is_server():
		return
	var seat = NetworkLobby.seat_of_peer(peer_id)
	if not seat in active_seats:
		return
	active_seats.erase(seat)
	var hand = get_player_hand(seat)
	if hand != null:
		hand.playerName.text = "%s (left)" % seat_name(seat)
	InfoText.set_info.rpc("%s left the game" % seat_name(seat))
	# Don't let everyone wait for the timer of a player who is gone
	if current_state == GameState.PLAYING and current_player_turn == seat:
		RoundTimer.stop_timer()


# Server only: hand out the cards of players who left to the remaining players.
func redistribute_dropped_cards():
	var k = 0
	for entry in existing_hands():
		var seat = entry[0]
		var hand = entry[1]
		if seat in active_seats:
			continue
		while hand.get_top_card() != null and not active_seats.is_empty():
			var receiver = active_seats[k % active_seats.size()]
			get_player_hand(receiver).place_card_in_hand(hand.get_top_card(), false)
			k += 1
			await get_tree().create_timer(deal_delay()).timeout


# Server only: declares the winner if only one remaining player has cards
# (or only one player is left at all). Returns true if the game is over.
func check_game_over() -> bool:
	if current_state == GameState.GAME_OVER:
		return true
	var contenders = active_seats.filter(func(seat):
		var hand = get_player_hand(seat)
		return hand != null and hand.get_top_card() != null
	)
	var game_winner = -1
	if contenders.size() == 1:
		game_winner = contenders[0]
	elif active_seats.size() == 1:
		game_winner = active_seats[0]
	if game_winner == -1:
		return false
	current_state = GameState.GAME_OVER
	current_player_turn = -1
	declare_winner.rpc(game_winner, seat_name(game_winner))
	return true


var picked_stat_index = 0

func picked_stat():
	return card_rules[picked_stat_index][0]

# Timings chosen by the host in the lobby settings
func selection_time() -> float:
	return NetworkLobby.game_settings["selection_time"]

func reveal_time() -> float:
	return NetworkLobby.game_settings["reveal_time"]

## The round's winning card stays on display a bit longer than the other reveal steps
const WINNER_DISPLAY_FACTOR = 1.5

func winner_display_time() -> float:
	return reveal_time() * WINNER_DISPLAY_FACTOR

func deal_delay() -> float:
	return NetworkLobby.game_settings["deal_delay"]

@export var current_player_turn = -1

# True if the peer sending the current RPC is the player whose turn it is
func sender_has_turn() -> bool:
	return current_player_turn != -1 and current_player_turn == NetworkLobby.seat_of_peer(multiplayer.get_remote_sender_id())

# Sent to the server only
@rpc("any_peer", "call_local", "reliable")
func confirm_stat_selection():
	if not multiplayer.is_server():
		return
	# Only allow ending the timer by the player who has the turn
	if sender_has_turn():
		RoundTimer.stop_timer()

func play_round(player_id):
	# Safe point between rounds to handle players who dropped out
	await redistribute_dropped_cards()
	if check_game_over():
		return
	if not player_id in active_seats:
		player_id = next_active_seat(player_id)
	current_player_turn = player_id
	print("Playing Round of Player "+str(player_id))
	if get_player_hand(player_id).get_top_card() == null:
		current_player_turn = -1
		await get_tree().create_timer(1).timeout
		player_turn_finished.emit(player_id)
		return
		
	InfoText.set_turn_text.rpc(player_id, seat_name(player_id))
	
	for entry in existing_hands():
		var i = entry[0]
		entry[1].target_position = entry[1].position_of_player_hand(i) + Vector3.UP * int(i == player_id)
	get_player_hand(player_id).get_top_card().highlight_stat.rpc(picked_stat())
	
	# Start the cancelable RoundTimer and await completion or early stop
	RoundTimer.start_timer(selection_time())
	if NetworkLobby.ai_type_of_seat(player_id) != "":
		play_ai_turn(player_id)
	await RoundTimer.finished
	finish_round(player_id)



## Free area of the raft in the card surface's local x/z coordinates (centre and size).
@export var table_center := Vector2(0.1, -0.075)
@export var table_size := Vector2(3.3, 1.75)
## Footprint of a card lying flat at its normal size (x = width, y = length along z),
## and how far its visual centre sits from its origin along z.
const CARD_FOOTPRINT = Vector2(0.7, 1.225)
const CARD_CENTER_OFFSET = 0.07
const TABLE_CARD_GAP = 0.1

func table_rect() -> Rect2:
	return Rect2(table_center - table_size / 2.0, table_size)

# Finds the grid that lets `count` cards fit in `area` at the largest size (never above
# normal size) and returns the card centres, row by row, each row centred.
func compute_table_layout(count: int, area: Rect2) -> Dictionary:
	var best_scale := 0.0
	var best_cols := 1
	for cols in range(1, count + 1):
		var rows := ceili(count / float(cols))
		var width := cols * CARD_FOOTPRINT.x + (cols - 1) * TABLE_CARD_GAP
		var height := rows * CARD_FOOTPRINT.y + (rows - 1) * TABLE_CARD_GAP
		var s: float = min(area.size.x / width, area.size.y / height, 1.0)
		if s > best_scale + 0.0001:
			best_scale = s
			best_cols = cols
	var cell := (CARD_FOOTPRINT + Vector2.ONE * TABLE_CARD_GAP) * best_scale
	var row_count := ceili(count / float(best_cols))
	var centers: Array[Vector2] = []
	for i in range(count):
		var row: int = i / best_cols
		var in_row: int = min(best_cols, count - row * best_cols)
		var col := i % best_cols
		var x := (col - (in_row - 1) / 2.0) * cell.x
		var z := (row - (row_count - 1) / 2.0) * cell.y
		centers.append(area.get_center() + Vector2(x, z))
	return {"centers": centers, "scale": best_scale}

# Lays the cards out on the raft in seat order and tags each with its player's name.
# `area` defaults to the whole raft.
func place_cards_on_surface(cards, card_players: Array[int], elevated_cards, offset = 0, area := Rect2()):
	if area.size == Vector2.ZERO:
		area = table_rect()
	var layout := compute_table_layout(cards.size(), area)
	var card_scale: float = layout["scale"]
	for i in range(cards.size()):
		var card = cards[i]
		var center: Vector2 = layout["centers"][i]
		var elevated: bool = card in elevated_cards
		card.request_reparent(cardSurface)
		card.highlight_stat.rpc(picked_stat())
		card.set_name_tag.rpc(seat_name(card_players[i]), elevated)
		card.target_scale = card_scale
		card.target_position = Vector3(center.x, 0.5 * (offset + int(elevated)), center.y - CARD_CENTER_OFFSET * card_scale)
		card.target_rotation = Quaternion.from_euler(Vector3(deg_to_rad(90), 0, 0))


func compare_card(card_a_value,card_b_value):
	var direction = card_rules[picked_stat_index][1]
	print("DIRECTION: "+str(direction))
	if direction == "down":
		if card_a_value > card_b_value:
			return -1
		if card_a_value == card_b_value:
			return 0
		else:
			return 1	
	elif direction == "up":
		if card_a_value > card_b_value:
			return 1
		if card_a_value == card_b_value:
			return 0
		else:
			return -1
	else:
		print("ERROR: unknown predicate")
		return 0
	

# TODO currently only supports maximum of integers, needs beats(a,b) predicate between cards and better parsing instead
func find_winner_card_set(card_players,cards):
	assert(card_players.size() == cards.size())
	var stat = picked_stat()
	var round_winners: Array[int] = []
	var winner_cards = []
	var best_card_value: float = cards[0].card_values[stat].to_float()
	for i in range(card_players.size()):
		var player_card_value: float = cards[i].card_values[stat].to_float()
		var card_comparison = compare_card(player_card_value,best_card_value)
		if card_comparison > 0:
			best_card_value = player_card_value
			winner_cards = [cards[i]]
			round_winners = [card_players[i]]
		elif card_comparison == 0:
			winner_cards.append(cards[i])
			round_winners.append(card_players[i])
	return [round_winners,winner_cards]

func finish_round(player_id):
	for entry in existing_hands():
		entry[1].target_position = entry[1].position_of_player_hand(entry[0])
	# lock player from changing input
	current_player_turn = -1
	
	
	# evaluate logic
	
	var top_cards = []
	var competing_players: Array[int] = []
	# Players who left don't compete; their cards are redistributed before the next round
	for i in active_seats:
		var top_card = get_player_hand(i).get_top_card()
		if top_card != null:
			top_cards.append(top_card)
			competing_players.append(i)
	
	
	
	# Turn over cards
	cameraHinge.set_topdown_view.rpc()
	
	
	place_cards_on_surface(top_cards,competing_players,[])
	
	
	var r = find_winner_card_set(competing_players,top_cards)
	var round_winners = r[0]
	var winner_cards = r[1]
	
	await get_tree().create_timer(reveal_time()).timeout
	
	place_cards_on_surface(top_cards,competing_players,winner_cards)
	# A tie first shows the tied cards, then starts the tie-break; otherwise the
	# winning card is shown below (same as after the last tie-break step)
	if round_winners.size() > 1:
		await get_tree().create_timer(reveal_time()).timeout
	

	# If players have same value: stechen mechanic -> players keep picking top card with same stat until one player wins
	var c = 0
	var table := table_rect()
	var pile_width := CARD_FOOTPRINT.y + TABLE_CARD_GAP
	var tie_area := Rect2(table.position + Vector2(pile_width, 0), table.size - Vector2(pile_width, 0))
	while round_winners.size() > 1:
		var tied_names = ", ".join(PackedStringArray(round_winners.map(func(seat): return seat_name(seat))))
		InfoText.set_info.rpc(tied_names+" stechen!")
		# Pile the cards played so far at the left end of the raft (turned sideways),
		# the tied players' next cards go on the rest of the raft
		var pile_center := Vector2(table.position.x + CARD_FOOTPRINT.y / 2.0, table.get_center().y)
		for j in range(cardSurface.get_child_count()):
			var card = cardSurface.get_child(j)
			card.clear_stat_selection.rpc()
			card.set_name_tag.rpc("")
			card.target_scale = 1.0
			card.target_position = Vector3(pile_center.x - CARD_CENTER_OFFSET, card_spacing * j, pile_center.y)
			card.target_rotation = Quaternion.from_euler(Vector3(deg_to_rad(90), deg_to_rad(90), 0))
		
		await get_tree().create_timer(reveal_time()).timeout
		# collect next top level cards
		var next_competing_cards = []
		var next_competing_players: Array[int] = []
		for round_winner_id in round_winners:
			var top_card = get_player_hand(round_winner_id).get_top_card()
			if top_card != null:
				top_card.highlight_stat.rpc(picked_stat())
				next_competing_cards.append(top_card)
				next_competing_players.append(round_winner_id)
		if next_competing_cards.is_empty():
			# All tied players ran out of cards: the first tied player takes the pot
			break
		place_cards_on_surface(next_competing_cards,next_competing_players,[],(c+1)*0.25,tie_area)
		await get_tree().create_timer(reveal_time()).timeout
		r = find_winner_card_set(next_competing_players,next_competing_cards)
		round_winners = r[0]
		winner_cards = r[1]
		place_cards_on_surface(next_competing_cards,next_competing_players,winner_cards,(c+1)*0.25,tie_area)
		c = c + 1
		if round_winners.size() > 1:
			# Still tied: show the tied cards before the next tie-break step
			await get_tree().create_timer(reveal_time()).timeout
	
	var round_winner = round_winners[0]
	
	InfoText.set_info.rpc(seat_name(round_winner)+" wins the round!")
	await get_tree().create_timer(winner_display_time()).timeout
	
	cameraHinge.set_player_view.rpc()
	# clear the stat selection and the name tags as soon as the camera moves back
	for card in cardSurface.get_children():
		card.clear_stat_selection.rpc()
		card.set_name_tag.rpc("")
	
	
	await get_tree().create_timer(reveal_time()).timeout
	for card in cardSurface.get_children():
		card.target_scale = 1.0
		get_player_hand(round_winner).place_card_in_hand(card,false)
		await get_tree().create_timer(reveal_time() / 4.0).timeout
	current_player_turn = -1
	# play_round checks whether the game is over (only one player with cards left)
	player_turn_finished.emit(player_id)

@rpc("authority","call_local","reliable")
func declare_winner(winner_player_id,winner_player_name):
	InfoText.declare_winner(winner_player_id, winner_player_name)
	WinScreen.display_winner(winner_player_name)
	

# Client -> server: the player with the turn wants to select a stat.
# Validated on the server, because a bad index would crash the game for everyone.
@rpc("any_peer", "call_local", "reliable")
func request_stat_selection(stat_index):
	if not multiplayer.is_server() or not sender_has_turn():
		return
	if typeof(stat_index) != TYPE_INT or stat_index < 0 or stat_index >= card_rules.size():
		return
	_apply_selected_stat.rpc(stat_index)

# Server only: an AI player takes its turn. Uses the same steps as a human player
# (select a stat, then submit), so the rest of the round works unchanged.
func play_ai_turn(seat: int):
	var top_card = get_player_hand(seat).get_top_card()
	# Short "thinking" pause so the turn can be followed
	await get_tree().create_timer(reveal_time() / 2.0).timeout
	if current_player_turn != seat or top_card == null:
		return
	var stat_index = ai_pick_stat(seat, NetworkLobby.ai_type_of_seat(seat), top_card)
	if stat_index < 0 or stat_index >= card_rules.size():
		push_warning("AI picked invalid stat index %d, keeping %d" % [stat_index, picked_stat_index])
		stat_index = picked_stat_index
	_apply_selected_stat.rpc(stat_index)
	top_card.highlight_stat.rpc(picked_stat())
	await get_tree().create_timer(reveal_time() / 2.0).timeout
	if current_player_turn == seat:
		RoundTimer.stop_timer()


## TODO: implement how an AI opponent picks the stat for its turn.
##  seat:     the AI's seat (see get_player_hand(seat), seat_name(seat))
##  ai_type:  the "id" of one of AI_TYPES, e.g. "easy" / "normal" / "hard"
##  card:     the AI's top card; card.card_values is {stat name: value as String}
## Useful: card_rules is [[stat name, "up" or "down"], ...] ("up" = higher value wins,
## "down" = lower value wins).
## Must return an index into card_rules.
func ai_pick_stat(seat: int, ai_type: String, card) -> int:
	# TODO: implement the AI's picking behaviour (currently keeps the last selected stat)
	return picked_stat_index


# Server -> everyone: the selected stat
@rpc("authority", "call_local", "reliable")
func _apply_selected_stat(stat_index):
	picked_stat_index = stat_index


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		$PauseMenu.visible = !$PauseMenu.visible
	if current_player_turn != -1 and current_player_turn == get_own_player_id():
		var own_hand = get_player_hand(get_own_player_id())
		if own_hand == null or own_hand.get_top_card() == null:
			return
		var direction = 0
		if event.is_action_pressed("card_stat_selection_down"): # or "menu_down"
			direction = 1
		elif event.is_action_pressed("card_stat_selection_up"):
			direction = -1
		if direction != 0:
			# Wraps around at both ends. Applied locally right away for instant feedback,
			# the server validates it and sends the result to everyone.
			picked_stat_index = posmod(picked_stat_index + direction, card_rules.size())
			own_hand.get_top_card().highlight_stat(picked_stat())
			request_stat_selection.rpc_id(1, picked_stat_index)
