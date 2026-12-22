extends Control

const NEXT_SCENE := "res://main.tscn"
const GOLD := Color("e9c478")
const LOGO_PATH := "res://assets/studio_intro/studio_logo.png"
const LANDSCAPE_PATH := "res://assets/studio_intro/dawn_landscape.jpg"
const SLEEVE_PATH := "res://assets/studio_intro/journeys_dawn.jpg"
var elapsed: float = 4.15
var leaving: bool = false
var rng := RandomNumberGenerator.new()
var motes: Array[Vector2] = []
var logo: TextureRect
var landscape: TextureRect
var sleeve: TextureRect
var phrase: Label
var title_text: Label
var subtitle: Label
var skip_hint: Label
var shade: ColorRect
var effects: Control
var flash: ColorRect
var atmosphere: ColorRect
var atmosphere_material: ShaderMaterial
var logo_material: ShaderMaterial
var impact_played: bool = false
var impact_audio: AudioStreamPlayer

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for path in [LOGO_PATH, LANDSCAPE_PATH, SLEEVE_PATH]:
		if not ResourceLoader.exists(path, "Texture2D"):
			push_warning("Startup artwork unavailable; skipping cinematic.")
			set_process(false)
			finish.call_deferred()
			return
	rng.seed = 4827
	for i in range(110):
		motes.append(Vector2(rng.randf(), rng.randf()))
	landscape = make_image(load(LANDSCAPE_PATH) as Texture2D, true)
	shade = ColorRect.new()
	shade.color = Color(0.015, 0.025, 0.05, 0.48)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	logo = make_image(load(LOGO_PATH) as Texture2D, false)
	sleeve = make_image(load(SLEEVE_PATH) as Texture2D, false)
	sleeve.hide()
	setup_cinematic_shaders()
	phrase = make_label("Your past does not define your future.", 36)
	title_text = make_label("WALKING FREE CCG", 58)
	subtitle = make_label("JOURNEY’S DAWN", 32)
	effects = Control.new()
	effects.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(effects)
	effects.draw.connect(_draw_effects)
	flash = ColorRect.new()
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	skip_hint = make_label("Click or press any key to skip", 16)
	skip_hint.modulate.a = 0.65
	resized.connect(layout_intro)
	layout_intro()
	impact_played = true
	update_intro()

func setup_cinematic_shaders() -> void:
	var metallic := Shader.new()
	metallic.code = """shader_type canvas_item;
uniform float clock = 0.0;
varying vec4 tint;
void vertex(){ tint = COLOR; }
void fragment(){
 vec4 base = texture(TEXTURE, UV);
 float sweep = exp(-pow((UV.x + UV.y * 0.22 - (clock - 1.8) * 0.72) * 12.0, 2.0));
 float lum = dot(base.rgb, vec3(0.299,0.587,0.114));
 float reveal = smoothstep(0.0, 0.35, clock - 0.6 - abs(UV.x-0.5)*0.6);
 COLOR = vec4(base.rgb * reveal + vec3(1.0,0.78,0.38)*sweep*lum*0.8,base.a) * tint;
}"""
	logo_material = ShaderMaterial.new()
	logo_material.shader = metallic
	logo.material = logo_material
	atmosphere = ColorRect.new()
	atmosphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(atmosphere)
	atmosphere.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fog := Shader.new()
	fog.code = """shader_type canvas_item;
uniform float clock = 0.0;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){vec2 i=floor(p);vec2 f=fract(p);f=f*f*(3.0-2.0*f);return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);}
void fragment(){
 vec2 p=(UV-0.5)*vec2(1.78,1.0);
 float n=noise(UV*5.0+vec2(clock*0.12,0.0))*0.65+noise(UV*11.0-vec2(clock*0.07,0.0))*0.35;
 float vignette=smoothstep(0.32,0.95,length(p));
 float beam=exp(-abs(p.y)*100.0)*exp(-length(p)*3.0)*(1.0-smoothstep(1.4,2.2,clock))*smoothstep(0.1,0.8,clock);
 float burst=exp(-pow((clock-4.12)*5.0,2.0))*exp(-length(p)*3.5);
 float mist=n*0.16*smoothstep(4.3,6.0,clock);
 float light=clamp(beam*0.7+burst*0.65+mist,0.0,0.8);
 COLOR=vec4(mix(vec3(0.015,0.02,0.035),vec3(1.0,0.65,0.22),light/(light+vignette*0.35+0.001)),clamp(light+vignette*0.35,0.0,0.85));
}"""
	atmosphere_material = ShaderMaterial.new()
	atmosphere_material.shader = fog
	atmosphere.material = atmosphere_material

func make_image(tex: Texture2D, cover: bool) -> TextureRect:
	var node := TextureRect.new()
	node.texture = tex
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if cover else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(node)
	return node

func make_label(value: String, font_size: int) -> Label:
	var node := Label.new()
	node.text = value
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_font_size_override("font_size", font_size)
	node.add_theme_color_override("font_color", GOLD)
	node.add_theme_color_override("font_shadow_color", Color.BLACK)
	node.add_theme_constant_override("shadow_offset_y", 3)
	add_child(node)
	return node

func place(node: Control, x: float, y: float, w: float, h: float) -> void:
	node.position = Vector2(x * size.x, y * size.y)
	node.size = Vector2(w * size.x, h * size.y)
	node.pivot_offset = node.size * 0.5

func layout_intro() -> void:
	place(landscape, 0, 0, 1, 1)
	place(logo, 0.12, 0.10, 0.76, 0.78)
	place(sleeve, 0.06, 0.09, 0.36, 0.79)
	place(phrase, 0.04, 0.62, 0.92, 0.12)
	place(title_text, 0.05, 0.32, 0.90, 0.16)
	place(subtitle, 0.05, 0.49, 0.90, 0.12)
	place(skip_hint, 0.05, 0.92, 0.90, 0.06)
	var factor: float = minf(size.x / 1280.0, size.y / 720.0)
	phrase.add_theme_font_size_override("font_size", maxi(12, int(36 * factor)))
	title_text.add_theme_font_size_override("font_size", maxi(12, int(64 * factor)))
	subtitle.add_theme_font_size_override("font_size", maxi(12, int(32 * factor)))
	skip_hint.add_theme_font_size_override("font_size", maxi(12, int(16 * factor)))

func envelope(start: float, end: float, fade: float = 0.65) -> float:
	return clampf(minf((elapsed - start) / fade, (end - elapsed) / fade), 0.0, 1.0)

func progress(start: float, duration: float) -> float:
	return smoothstep(0.0, 1.0, clampf((elapsed - start) / duration, 0.0, 1.0))

func update_intro() -> void:
	logo.modulate.a = 0.0
	logo_material.set_shader_parameter("clock", elapsed)
	atmosphere_material.set_shader_parameter("clock", elapsed)
	var shake: float = maxf(0.0, 1.0 - absf(elapsed - 4.12) / 0.32)
	logo.position = size * Vector2(0.12, 0.10) + Vector2(sin(elapsed * 91.0), cos(elapsed * 73.0)) * shake * 7.0
	logo.scale = Vector2.ONE * (lerpf(0.94, 1.0, progress(0.35, 3.3)) + 0.10 * progress(4.0, 0.32))
	landscape.modulate.a = envelope(4.15, 14.0, 0.85)
	landscape.scale = Vector2.ONE * lerpf(1.02, 1.24, progress(3.0, 11.0))
	phrase.modulate.a = envelope(10.0, 14.0, 0.8)
	phrase.visible_ratio = 1.0
	sleeve.modulate.a = envelope(7.0, 14.0, 0.8)
	sleeve.scale = Vector2.ONE * lerpf(0.72, 1.0, progress(7.0, 1.4))
	sleeve.rotation = lerpf(-0.12, 0.0, progress(7.0, 1.4))
	title_text.modulate.a = envelope(7.5, 14.0, 0.6)
	title_text.visible_ratio = 1.0
	title_text.scale = Vector2.ONE * lerpf(1.15, 1.0, progress(7.5, 1.1))
	subtitle.modulate.a = envelope(8.5, 14.0, 0.8)
	subtitle.visible_ratio = 1.0
	shade.color.a = 0.40 * progress(4.15, 0.8)
	var burst: float = 0.20 * exp(-pow((elapsed - 7.5) / 0.32, 2.0)) + 0.32 * exp(-pow((elapsed - 4.05) / 0.16, 2.0))
	flash.color = Color(1.0, 0.81, 0.43, burst)
	if elapsed > 12.8:
		flash.color = Color(0.015, 0.025, 0.05, progress(12.8, 1.2))
	effects.queue_redraw()
	queue_redraw()

func _draw_effects() -> void:
	var unit: float = minf(size.x / 1280.0, size.y / 720.0)
	var center: Vector2 = size * Vector2(0.70, 0.43) if elapsed >= 7.0 else size * 0.5
	var opacity: float = envelope(0.0, 14.0, 0.8)
	for i in range(motes.size()):
		var p: Vector2 = motes[i]
		var y: float = fposmod(p.y - elapsed * (0.035 + float(i % 5) * 0.009), 1.0)
		var x: float = fposmod(p.x + sin(elapsed * 0.7 + float(i)) * 0.025, 1.0)
		var pos := Vector2(x * size.x, y * size.y)
		var alpha: float = (0.14 + 0.16 * (0.5 + 0.5 * sin(elapsed * 2.0 + float(i)))) * opacity
		effects.draw_line(pos, pos + Vector2(-3, 12 + i % 7) * unit, Color(1.0, 0.68, 0.26, alpha * 0.5), unit, true)
		effects.draw_circle(pos, (1.0 + float(i % 3)) * unit, Color(1.0, 0.82, 0.45, alpha))
	var impact_age: float = elapsed - 4.0
	if impact_age >= 0.0 and impact_age < 1.4:
		var origin: Vector2 = size * 0.5
		var fade: float = 1.0 - impact_age / 1.4
		for i in range(160):
			var angle: float = float(i) * 2.399963
			var direction := Vector2(cos(angle), sin(angle))
			var speed: float = (130.0 + float(i % 17) * 31.0) * unit
			var pos: Vector2 = origin + direction * (35.0 * unit + speed * impact_age)
			effects.draw_line(pos, pos - direction * (8.0 + 24.0 * fade) * unit, Color(1.0, 0.70, 0.25, fade * 0.65), maxf(1.0, unit * 1.5), true)
			effects.draw_circle(pos, maxf(1.0, 2.0 * unit * fade), Color(1.0, 0.90, 0.60, fade))
	for event_time in [4.0, 7.5]:
		var age: float = elapsed - float(event_time)
		if age >= 0.0 and age < 2.0:
			for ring in range(3):
				var radius: float = (45.0 + age * 210.0 + ring * 24.0) * unit
				var a: float = (1.0 - age / 2.0) * 0.24
				effects.draw_arc(center, radius, elapsed * 0.4 + ring, elapsed * 0.4 + ring + TAU * 0.8, 96, Color(1.0, 0.76, 0.35, a), 1.5 * unit, true)
	for event_time in [2.65, 8.8, 12.0]:
		var age: float = elapsed - float(event_time)
		if age >= 0.0 and age < 1.2:
			var x: float = lerpf(-0.2, 1.2, age / 1.2) * size.x
			var a: float = sin(PI * age / 1.2) * 0.16
			for i in range(9):
				var offset: float = float(i - 4) * 5.0 * unit
				effects.draw_line(Vector2(x + offset - size.y * 0.22, size.y), Vector2(x + offset + size.y * 0.22, 0), Color(1.0, 0.8, 0.4, a * (1.0 - absf(float(i - 4)) / 5.0)), 5.0 * unit, true)

func prepare_impact() -> void:
	# Original synthesized sound effect, not a replacement soundtrack.
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 22050
	var samples := PackedByteArray()
	var count: int = 33075
	samples.resize(count * 2)
	var noise := RandomNumberGenerator.new()
	noise.seed = 9182
	for i in range(count):
		var t: float = float(i) / 22050.0
		var attack: float = minf(t / 0.012, 1.0)
		var bass: float = sin(TAU * (44.0 * t + 2.5 * (1.0 - exp(-8.0 * t)))) * exp(-3.5 * t)
		var metal: float = sin(TAU * 183.0 * t) * exp(-7.0 * t)
		var hit: float = noise.randf_range(-1.0, 1.0) * exp(-24.0 * t)
		var sample: float = attack * (0.55 * bass + 0.13 * metal + 0.22 * hit)
		samples.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	wave.data = samples
	impact_audio = AudioStreamPlayer.new()
	impact_audio.stream = wave
	impact_audio.volume_db = -9.0
	add_child(impact_audio)

func _process(delta: float) -> void:
	if leaving:
		return
	elapsed += delta
	if elapsed >= 4.0 and not impact_played:
		impact_played = true
		impact_audio.play()
		var audio := get_node_or_null("/root/AudioManager")
		if audio != null and audio.has_method("play_home_music"):
			audio.call("play_home_music")
	update_intro()
	if elapsed >= 14.0:
		finish()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("080b13"))
	var opacity: float = envelope(0.0, 13.0)
	for i in range(motes.size()):
		var p: Vector2 = motes[i]
		var y: float = fposmod(p.y - elapsed * (0.012 + float(i % 5) * 0.003), 1.0)
		var alpha: float = (0.2 + 0.18 * sin(elapsed * 1.7 + float(i))) * opacity
		draw_circle(Vector2(p.x * size.x, y * size.y), 1.0 + float(i % 3), Color(0.95, 0.73, 0.35, alpha))

func _input(event: InputEvent) -> void:
	if leaving:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		get_viewport().set_input_as_handled()
		finish()

func finish() -> void:
	if leaving:
		return
	leaving = true
	if not impact_played:
		var audio := get_node_or_null("/root/AudioManager")
		if audio != null and audio.has_method("play_home_music"):
			audio.call("play_home_music")
	var path: String = NEXT_SCENE
	if path.begins_with("uid://"):
		path = ResourceUID.get_id_path(ResourceUID.text_to_id(path))
	var err: Error = get_tree().change_scene_to_file(path)
	if err != OK:
		leaving = false
		elapsed = 10.0
		if is_instance_valid(skip_hint):
			skip_hint.text = "Unable to open the startup scene. Restore the complete game files."
		set_process(false)
