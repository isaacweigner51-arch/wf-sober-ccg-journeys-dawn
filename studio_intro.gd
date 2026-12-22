extends Control

var video: VideoStreamPlayer
var leaving: bool = false
var elapsed: float = 0.0

func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	video = VideoStreamPlayer.new()
	const VIDEO_PATH := "res://assets/studio_intro/studio_signature.ogv"
	if ResourceLoader.exists(VIDEO_PATH, "VideoStream"):
		video.stream = load(VIDEO_PATH) as VideoStream
	video.expand = true
	video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	video.volume_db = -80.0
	add_child(video)
	resized.connect(layout_video)
	layout_video()
	video.finished.connect(finish)
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_home_music"):
		audio.call("play_home_music")
	if video.stream == null:
		finish.call_deferred()
	else:
		video.play()

func layout_video() -> void:
	var width: float = minf(size.x, size.y * 16.0 / 9.0)
	video.size = Vector2(width, width * 9.0 / 16.0)
	video.position = (size - video.size) * 0.5

func _process(delta: float) -> void:
	elapsed += delta
	if elapsed > 12.0:
		finish()

func _input(event: InputEvent) -> void:
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		get_viewport().set_input_as_handled()
		finish()

func finish() -> void:
	if leaving:
		return
	leaving = true
	var err := get_tree().change_scene_to_file("res://journeys_dawn_intro.tscn")
	if err != OK:
		push_error("Could not open original startup scene.")
