extends Control

@onready var volume_slider: HSlider = $Buttons/VolumeSlider
@onready var camera_distance_slider: HSlider = $Buttons/CameraDistanceSlider
@onready var camera_height_slider: HSlider = $Buttons/CameraHeightSlider




func _ready() -> void:
	
	# Load saved volume (defaults to 1.0 / 100% if no save file exists yet)
	var saved_volume = Options.load_volume()
	volume_slider.value = saved_volume
	
	volume_slider.value_changed.connect(_on_volume_slider_value_changed)

	camera_distance_slider.value = Options.camera_distance
	camera_height_slider.value = Options.camera_height
	camera_distance_slider.value_changed.connect(_on_camera_slider_value_changed)
	camera_height_slider.value_changed.connect(_on_camera_slider_value_changed)

	$Back.pressed.connect(_on_back_pressed)

func _on_volume_slider_value_changed(value: float) -> void:
	Options.save_volume(value)


# The camera follows the new values immediately (it reads them every frame)
func _on_camera_slider_value_changed(_value: float) -> void:
	Options.save_camera_settings(camera_distance_slider.value, camera_height_slider.value)


func _on_back_pressed() -> void:
	visible = false
