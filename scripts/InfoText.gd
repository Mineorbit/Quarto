extends Label

# All of these are only sent by the host ("authority"), so clients can't fake messages.

@rpc("authority", "call_local", "reliable")
func declare_winner(player_id, player_name := ""):
	var player_text = ""
	if player_id == Game.get_own_player_id():
		player_text = "You win!"
	else:
		player_text = _display_name(player_id, player_name)+" wins!"

	set_info(player_text)

@rpc("authority", "call_local", "reliable")
func set_turn_text(player_id, player_name := ""):
	var player_text = ""
	if player_id == Game.get_own_player_id():
		player_text = "It's your turn!"
	else:
		player_text = "It's "+_display_name(player_id, player_name)+"'s turn!"

	set_info(player_text)

@rpc("authority", "call_local", "reliable")
func set_info(new_text):
	text = new_text
	print("New Info: "+new_text)

func _display_name(player_id, player_name: String) -> String:
	return player_name if player_name != "" else "Player "+str(player_id + 1)
