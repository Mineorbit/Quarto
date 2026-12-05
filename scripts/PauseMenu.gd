extends Control

@onready var volume_slider: HSlider = $Buttons/VolumeSlider




func _ready() -> void:
	
	# Load saved volume (defaults to 1.0 / 100% if no save file exists yet)
	var saved_volume = Options.load_volume()
	volume_slider.value = saved_volume
	
	volume_slider.value_changed.connect(_on_volume_slider_value_changed)

func _on_volume_slider_value_changed(value: float) -> void:
	Options.save_volume(value)


func _on_back_pressed() -> void:
	visible = false
