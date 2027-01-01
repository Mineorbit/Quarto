extends Control

@export var winner_label: RichTextLabel

func display_winner(winner_player_name):
	visible = true
	winner_label.text = "%s wins the game!" % winner_player_name
