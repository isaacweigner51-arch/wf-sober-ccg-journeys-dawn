class_name CardView
extends Button

signal card_chosen(card_index: int)
signal inspect_requested(card_data: Dictionary)

static var _catalog_by_name: Dictionary = {}
static var _catalog_loaded: bool = false
static var _art_cache: Dictionary = {}
static var _foil_materials: Dictionary = {}

# Shared GPU materials: no per-card timers, particles or input overlays.
static func apply_rarity_foil(target: TextureRect, rarity: String) -> void:
	if rarity not in ["Epic", "Legendary", "Platinum", "Signature Platinum"]:
		return
	if not _foil_materials.has(rarity):
		var foil := ShaderMaterial.new()
		# Foil is presentation-only: a missing shader must not prevent every
		# screen referencing CardView from compiling or loading.
		const FOIL_PATH := "res://rarity_foil.gdshader"
		if not ResourceLoader.exists(FOIL_PATH, "Shader"):
			return
		foil.shader = load(FOIL_PATH) as Shader
		if foil.shader == null:
			return
		foil.set_shader_parameter("legendary", rarity == "Legendary")
		foil.set_shader_parameter("platinum", rarity in ["Platinum", "Signature Platinum"])
		_foil_materials[rarity] = foil
	target.material = _foil_materials[rarity] as ShaderMaterial

signal drag_action_requested(card_index: int, context: String, global_release_position: Vector2)
signal drag_position_updated(card_index: int, context: String, global_pos: Vector2)

var card_index := -1
var data: Dictionary = {}
var compact := false
var hidden_card := false
var sleeve_class := ""
var base_position := Vector2.ZERO
var base_scale := Vector2.ONE
var base_z_index := 0
var selected := false

var art_rect: TextureRect
var name_label: Label
var cost_label: Label
var stats_label: Label
var ability_label: Label
var ready_glow: ColorRect
var foil_glow: ColorRect
var living_glow: Panel
var shine_strip: ColorRect
var shiny_rainbow: ColorRect
var shiny_sparks: Array = []
var _spark_timers: Array = []
var hovering := false
var shimmer_time := 0.0
var idle_phase := 0.0
var _rarity_tier_cache := -1
var _orb_nodes: Array = []
var _aura_time := 0.0
var _idle_paused := false    # true during attacks/death/evolution — stops competing scale tweens
var art_home := Vector2.ZERO
var art_clip: Panel          # clip container: keeps art drift/float inside the card window
static var graphics_quality := 2  # 0 = Low  1 = Medium  2 = High

## Shared integer formatter — converts any Variant that represents a whole-number
## game value (cost, ATK, HP, PP, momentum, charges, counts) to a clean integer
## string with no trailing decimal point.  Call as CardView.fmt_int(v) from any
## file that has access to the CardView class_name.
##
## Reason this exists: card stats can arrive as floats (1.0, 2.0 …) from the
## JSON parser or Supabase — str(1.0) produces "1.0" instead of "1".
## Wrapping via int(round(float(v))) is the single authoritative fix so every
## display site stays in sync without ad-hoc patches.
static func fmt_int(v: Variant) -> String:
	return str(int(round(float(v))))

## Normalize catalog and battle card representations at UI boundaries.
static func normalize_card(source: Dictionary) -> Dictionary:
	var result := source.duplicate(true)
	for field in ["cost", "attack", "health", "max_health", "max_copies"]:
		if result.has(field) and result[field] != null:
			result[field] = int(round(float(result[field])))
	var kind := str(result.get("type", "")).strip_edges().to_lower()
	result["is_amulet"] = bool(result.get("is_amulet", false)) or kind == "amulet"
	result["is_spell"] = not result["is_amulet"] and (bool(result.get("is_spell", false)) or kind == "spell")
	return result

## Display context — controls which animations and effects are active.
## Set BEFORE calling setup() so _build() / _init_rarity_vfx() can read it.
## BATTLEFIELD:   full idle breathing, orbs, hover lift, attack feel.
## PREVIEW:       fixed size, no breathing, no orbs, no hover, no attack transforms.
##                Used for Second Chance, Pack Opening, and any fixed-slot display.
## HAND:          breathing off, hover lift on, no combat animations.
## COLLECTION:    preview-like — fixed size, rarity VFX visible but no scale drift.
## DECK_BUILDER:  same as COLLECTION.
## DETAIL_VIEW:   static render; all interactive animations off.
enum DisplayMode { BATTLEFIELD, PREVIEW, HAND, COLLECTION, DECK_BUILDER, DETAIL_VIEW }
var display_mode := DisplayMode.BATTLEFIELD
var allow_reorder := false
var show_inspect_button := false
var inspect_button: Button
var tap_to_inspect := false
var touch_holding := false
var touch_hold_time := 0.0
var touch_hold_fired := false
var drag_press_global := Vector2.ZERO
var drag_origin_position := Vector2.ZERO
var gesture_dragging := false
var gesture_active := false
var suppress_next_press := false
const LONG_PRESS_SECONDS := 0.45
const DRAG_THRESHOLD := 16.0

func is_mobile_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")

func card_font(value: int) -> int:
	return int(round(float(value) * (1.15 if is_mobile_device() else 1.0)))

func setup(card_data: Dictionary, index: int, is_compact: bool = false, is_hidden: bool = false, sleeve_class_name: String = "") -> void:
	data = _hydrate_card_data(card_data.duplicate(true))
	card_index = index
	compact = is_compact
	hidden_card = is_hidden
	sleeve_class = sleeve_class_name
	focus_mode = Control.FOCUS_NONE
	flat = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(142, 186) if not compact else Vector2(126, 146)
	size = custom_minimum_size
	pivot_offset = custom_minimum_size * 0.5
	idle_phase = float(absi(str(data.get("name", "card")).hash()) % 628) / 100.0
	_build()
	pressed.connect(func():
		if suppress_next_press:
			suppress_next_press = false
			return
		card_chosen.emit(card_index)
	)
	mouse_entered.connect(_hover_on)
	mouse_exited.connect(_hover_off)
	set_process(true)

func enable_card_interactions(can_reorder: bool = false, can_inspect: bool = true) -> void:
	allow_reorder = can_reorder
	tap_to_inspect = can_inspect and not hidden_card
	show_inspect_button = false
	if is_instance_valid(inspect_button):
		inspect_button.queue_free()
		inspect_button = null
	if tap_to_inspect and str(data.get("_ui_context", "")) in ["player_board", "enemy_board", "hand"]:
		_add_inspect_button()

func _add_inspect_button() -> void:
	inspect_button = Button.new()
	inspect_button.text = "i"
	inspect_button.tooltip_text = "Inspect full card ability"
	inspect_button.position = Vector2(custom_minimum_size.x - 29, 42)
	inspect_button.size = Vector2(22, 22)
	inspect_button.z_index = 210
	inspect_button.focus_mode = Control.FOCUS_NONE
	inspect_button.add_theme_font_size_override("font_size", 13)
	inspect_button.pressed.connect(func(): inspect_requested.emit(data.duplicate(true)))
	add_child(inspect_button)

func set_inspect_controls_visible(_value: bool) -> void:
	return

func _gui_input(event: InputEvent) -> void:
	if hidden_card:
		return
	# On mobile, Project Settings emulates a synthetic mouse event for every
	# touch event (pointing/emulate_mouse_from_touch). Handling both streams
	# here would process one physical tap/drag twice — resetting/overwriting
	# this gesture state machine mid-gesture — which is what made a single
	# tap intermittently fail to play a card (it silently "ate" the first
	# tap and only a clean second tap got through). Touch devices are fully
	# covered by the InputEventScreenTouch/ScreenDrag branches below, so
	# ignore their emulated mouse counterparts entirely.
	if is_mobile_device() and (event is InputEventMouseButton or event is InputEventMouseMotion):
		return
	var context := str(data.get("_ui_context", ""))
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed and context in ["player_board", "enemy_board"]:
			inspect_requested.emit(data.duplicate(true))
			accept_event()
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_gesture_press(context)
		else:
			_gesture_release(context, get_global_mouse_position())
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_gesture_motion(context)
		if gesture_dragging:
			mouse_default_cursor_shape = Control.CURSOR_DRAG
	elif event is InputEventScreenTouch:
		if event.pressed:
			_gesture_press(context)
		else:
			# Use get_global_mouse_position() (canvas coords) instead of
			# event.position (screen/viewport coords). On mobile with viewport
			# scaling the two coordinate spaces differ, making release-point
			# detection against Control.get_global_rect() fail silently.
			_gesture_release(context, get_global_mouse_position())
	elif event is InputEventScreenDrag:
		_gesture_motion(context)

func _gesture_press(_context: String) -> void:
	gesture_active = true
	suppress_next_press = false
	drag_press_global = get_parent().get_global_transform().affine_inverse() * get_global_mouse_position()
	drag_origin_position = position
	gesture_dragging = false
	touch_holding = tap_to_inspect
	touch_hold_time = 0.0
	touch_hold_fired = false

func _gesture_motion(context: String) -> void:
	if not gesture_active:
		return
	if touch_hold_fired:
		return
	# Track the pointer in global/screen space rather than this control's
	# own local coordinates. Local-space comparisons break here because (a)
	# hovering already animates this node's own `position` (the hand "lift"
	# on touch-down) independently of pointer motion, and (b) this node's
	# `scale` changes during hover/drag, which rescales any local-space
	# delta relative to the true finger movement. Global position is
	# unaffected by either, so it stays accurate throughout the gesture.
	var current_global: Vector2 = get_parent().get_global_transform().affine_inverse() * get_global_mouse_position()
	var delta := current_global - drag_press_global
	if not gesture_dragging and delta.length() >= DRAG_THRESHOLD and context in ["hand", "player_board"]:
		gesture_dragging = true
		touch_holding = false
		z_index = 500
		scale = base_scale
		accept_event()
	if gesture_dragging:
		if context == "hand":
			position = drag_origin_position + delta
		if context == "player_board":
			drag_position_updated.emit(card_index, context, get_global_mouse_position())
		accept_event()

func _gesture_release(context: String, release_global: Vector2) -> void:
	if not gesture_active:
		return
	gesture_active = false
	touch_holding = false
	var was_dragging := gesture_dragging
	gesture_dragging = false
	if touch_hold_fired:
		suppress_next_press = true
		accept_event()
	elif was_dragging and context in ["hand", "player_board"]:
		suppress_next_press = true
		position = base_position
		scale = base_scale
		z_index = base_z_index
		drag_action_requested.emit(card_index, context, release_global)
		accept_event()


func _snap_back() -> void:
	if not is_instance_valid(self):
		return
	z_index = 100 if hovering else 0
	var tween := create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "position", base_position, 0.18)
	tween.tween_property(self, "scale", base_scale, 0.18)


func _keyword_definitions() -> Array:
	return [
		{"names": ["Protector", "Ward"], "icon": "🛡", "label": "PROTECTOR", "color": Color(0.38, 0.72, 1.0, 0.96)},
		{"names": ["Guidance", "Bane"], "icon": "☠", "label": "GUIDANCE", "color": Color(0.74, 0.42, 0.92, 0.96)},
		{"names": ["Determination", "Rush"], "icon": "⚡", "label": "DETERMINATION", "color": Color(1.0, 0.64, 0.20, 0.96)},
		{"names": ["Breakthrough", "Storm"], "icon": "➤", "label": "BREAKTHROUGH", "color": Color(1.0, 0.34, 0.26, 0.96)},
		{"names": ["Restore", "Drain"], "icon": "♥", "label": "RESTORE", "color": Color(0.32, 0.88, 0.56, 0.96)},
		{"names": ["Recovery"], "icon": "↺", "label": "RECOVERY", "color": Color(0.34, 0.86, 0.92, 0.96)},
		{"names": ["Legacy", "Last Words"], "icon": "✦", "label": "LEGACY", "color": Color(0.78, 0.72, 0.52, 0.96)},
		{"names": ["Arrival", "Fanfare"], "icon": "✧", "label": "ARRIVAL", "color": Color(0.98, 0.82, 0.34, 0.96)}
	]

func _card_keywords() -> Array:
	var text := str(data.get("display_text", data.get("text", "")))
	var explicit = data.get("keywords", [])
	var result: Array = []
	for definition in _keyword_definitions():
		var found := false
		for keyword_name in definition["names"]:
			if text.to_lower().contains(str(keyword_name).to_lower()):
				found = true
				break
			if typeof(explicit) == TYPE_ARRAY:
				for explicit_keyword in explicit:
					if str(explicit_keyword).to_lower() == str(keyword_name).to_lower():
						found = true
						break
			if found:
				break
		if found:
			result.append(definition)
	return result

func _add_keyword_badges(frame: Control) -> void:
	if hidden_card:
		return
	var keywords := _card_keywords()
	if keywords.is_empty():
		return
	var _kw_ctx: String = str(data.get("_ui_context", ""))
	var _bf_badge := (_kw_ctx == "player_board" or _kw_ctx == "enemy_board")
	if _bf_badge:
		return # Battlefield status is rendered in the separate HUD strip.
	var use_compact := compact or _bf_badge
	var badge_row := HBoxContainer.new()
	# BATTLEFIELD: small icon badges sit below the stat row (y≈164)
	badge_row.position = Vector2(8, 166 if _bf_badge else (88 if not compact else 67))
	badge_row.size = Vector2(custom_minimum_size.x - 16, 22 if use_compact else 24)
	badge_row.alignment = BoxContainer.ALIGNMENT_CENTER
	badge_row.add_theme_constant_override("separation", 3)
	badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_row.z_index = 90
	frame.add_child(badge_row)
	var max_badges := mini(4 if use_compact else 2, keywords.size())
	for i in range(max_badges):
		var definition: Dictionary = keywords[i]
		var badge := Label.new()
		badge.text = str(definition.get("icon", "•")) if use_compact else str(definition.get("label", "ABILITY"))
		badge.tooltip_text = str(definition.get("label", "ABILITY"))
		badge.custom_minimum_size = Vector2(24, 20) if use_compact else Vector2(92, 24)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", card_font(11 if use_compact else 13))
		badge.add_theme_color_override("font_color", Color.WHITE)
		badge.add_theme_color_override("font_shadow_color", Color.BLACK)
		badge.add_theme_constant_override("shadow_offset_x", 1)
		badge.add_theme_constant_override("shadow_offset_y", 1)
		var style := StyleBoxFlat.new()
		style.bg_color = definition.get("color", Color(0.2, 0.3, 0.4, 0.95))
		style.border_color = Color(1.0, 1.0, 1.0, 0.75)
		style.set_border_width_all(1)
		style.set_corner_radius_all(8)
		badge.add_theme_stylebox_override("normal", style)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_row.add_child(badge)

func _build() -> void:
	var frame := Panel.new()
	frame.name = "CardBody"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", _frame_style())
	add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if hidden_card:
		var key: String = sleeve_class.to_lower()
		var path: String = "res://assets/cards/sleeves/journeys_dawn.png"
		if key == "sponsor":
			path = "res://assets/cards/sleeves/sponsor.png"
		var texture: Texture2D
		if key in ["", "journeys_dawn", "hope", "courage", "serenity", "purpose", "sponsor"] and ResourceLoader.exists(path, "Texture2D"):
			texture = load(path) as Texture2D
		if texture == null:
			texture = _svg_texture(_class_card_back_svg(sleeve_class))
		var back := TextureRect.new()
		back.texture = texture
		back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		back.stretch_mode = TextureRect.STRETCH_SCALE
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.add_child(back)
		return

	if _rarity_tier_val() >= 4:
		# Premium artwork itself now has the common rounded-rectangle geometry.
		# No gold/silver backplate or duplicate outline behind its own metal edge.
		frame.name = "CardBody"
		frame.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.clip_contents = true
		var face_extent: Vector2 = custom_minimum_size
		var face_host := frame
		frame = Panel.new()
		frame.name = "PremiumFace"
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		face_host.add_child(frame)
		frame.position = Vector2.ZERO
		frame.size = face_extent
		frame.clip_contents = true
		var sync_face := func():
			if is_instance_valid(frame) and is_instance_valid(face_host):
				frame.position = Vector2.ZERO
				frame.scale = face_host.size / face_extent
		face_host.resized.connect(sync_face)
		sync_face.call()
		sync_face.call_deferred()
		premium_face(frame, data, face_extent, _art_texture())
		# Keep the live portrait reference for combat animation.
		art_clip = frame.get_child(0) as Panel
		art_rect = art_clip.get_child(0) as TextureRect
		art_home = art_rect.position
		if str(data.get("id", "")).to_lower() == "jd-125" and str(data.get("_ui_context", "")) in ["player_board", "enemy_board"]:
			premium_text(frame, "ATK " + fmt_int(data.get("attack", 0)) + "   HP " + fmt_int(data.get("health", 0)), Rect2(face_extent * Vector2(0.1, 0.88), face_extent * Vector2(0.8, 0.09)), int(face_extent.x * 0.075))
		if bool(data.get("evolved", false)) and str(data.get("_ui_context", "")) not in ["player_board", "enemy_board"]:
			premium_text(frame, "EVOLVED", Rect2(face_extent * Vector2(0.25, 0.54), face_extent * Vector2(0.50, 0.045)), 8)
		if str(data.get("_ui_context", "")) in ["player_board", "enemy_board"]:
			_add_keyword_badges(frame)
		return

	ready_glow = ColorRect.new()
	ready_glow.color = Color(0.35, 0.95, 0.75, 0.08)
	ready_glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ready_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ready_glow.visible = bool(data.get("can_attack", false)) and str(data.get("_ui_context", "")) not in ["player_board", "enemy_board"]
	frame.add_child(ready_glow)

	# Clip container — art drift/float stays strictly inside the card's art window.
	# Battlefield: art fills the entire card face (name bar only stays).
	# Other modes: original compact art window with room for ability text.
	# Only cards actually on the board get the compact portrait layout.
	# display_mode defaults to BATTLEFIELD for every CardView and is never
	# changed, so we use _ui_context (set by rebuild_board) as the real signal.
	var _ui_ctx: String = str(data.get("_ui_context", ""))
	var _bf: bool = (_ui_ctx == "player_board" or _ui_ctx == "enemy_board") and not hidden_card
	var art_top: float = 24.0 if not compact else 20.0
	# BATTLEFIELD board cards: 124×124 circle portrait centred in the card.
	# All other contexts: original compact rect with room for ability text below.
	var art_x: float = 6.0 if _bf else 8.0
	var art_w: float = 130.0 if _bf else (custom_minimum_size.x - 16.0)
	var art_h: float = 104.0 if _bf else (82.0 if not compact else 64.0)
	art_clip = Panel.new()
	art_clip.position = Vector2(art_x, 8.0 if _bf else art_top)
	art_clip.size = Vector2(art_w, art_h)
	art_clip.clip_contents = true
	art_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _bf:
		art_clip.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	else:
		art_clip.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	frame.add_child(art_clip)

	art_rect = TextureRect.new()
	art_rect.position = Vector2.ZERO
	art_rect.size = art_clip.size
	art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if hidden_card:
		if sleeve_class != "":
			art_rect.texture = _svg_texture(_class_card_back_svg(sleeve_class))
		else:
			art_rect.texture = _svg_texture(_card_back_svg())
	else:
		art_rect.texture = _art_texture()
	art_clip.add_child(art_rect)
	if not hidden_card:
		apply_rarity_foil(art_rect, str(data.get("rarity", "")))
	art_home = Vector2.ZERO

	if _bf:
		_add_keyword_badges(frame)


	living_glow = Panel.new()
	# Outline only: a transparent StyleBox shadow can still paint the face.
	living_glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var edge_style := _living_glow_style()
	living_glow.add_theme_stylebox_override("panel", edge_style)
	living_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(living_glow)
	living_glow.visible = not _bf

	# No full-face foil, shine or rainbow layers. Metallic trim remains intact.

	name_label = Label.new()
	name_label.position = Vector2(33 if not hidden_card and not _bf else 8, 5)
	name_label.size = Vector2(custom_minimum_size.x - (41 if not hidden_card and not _bf else 16), 19)
	name_label.text = (sleeve_class.to_upper() if sleeve_class != "" else "WALKING FREE") if hidden_card else str(data.get("name", "Card"))
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", card_font(11 if not compact else 10))
	name_label.add_theme_color_override("font_color", Color(0.97, 0.95, 0.86))
	name_label.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.07))
	name_label.add_theme_constant_override("outline_size", 2)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.visible = true
	if _bf:
		name_label.position = Vector2(8, 114)
		name_label.size = Vector2(custom_minimum_size.x - 16, 20)
		name_label.add_theme_font_size_override("font_size", card_font(13))
	frame.add_child(name_label)

	if not hidden_card:
		var rarity_label := Label.new()
		rarity_label.position = Vector2(custom_minimum_size.x - 92, 25 if not compact else 20)
		rarity_label.size = Vector2(84, 15)
		rarity_label.visible = not _bf
		rarity_label.text = "EVOLVED" if bool(data.get("evolved", false)) else ("TOKEN" if not CardArt.token_key(data).is_empty() else str(data.get("rarity", "Bronze")).to_upper())
		rarity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rarity_label.add_theme_font_size_override("font_size", card_font(7 if not compact else 6))
		rarity_label.add_theme_color_override("font_color", Color(0.9,0.95,1.0))
		rarity_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _rarity_tier_val() == 5 and not _bf:
			rarity_label.text = "SIGNATURE PLATINUM" if not bool(data.get("evolved", false)) else "EVOLVED · PLATINUM"
			rarity_label.add_theme_color_override("font_color", Color("fff2c2"))
		frame.add_child(rarity_label)

		var set_badge := Label.new()
		set_badge.position = Vector2(7, 27 if not compact else 22)
		set_badge.size = Vector2(34, 16)
		set_badge.text = "☀ " + str(data.get("set_code", "JD"))
		set_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		set_badge.add_theme_font_size_override("font_size", card_font(8 if not compact else 7))
		set_badge.add_theme_color_override("font_color", Color(1.0, 0.82, 0.36))
		set_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_badge.visible = not _bf
		frame.add_child(set_badge)

	if not _bf and not hidden_card:
		cost_label = _stat_orb(CardView.fmt_int(data.get("cost", 0)), Color(0.18, 0.58, 0.96))
		cost_label.position = Vector2(7, 5)
		frame.add_child(cost_label)

	if not hidden_card:
		if _bf and not bool(data.get("is_amulet", false)) and not bool(data.get("is_spell", false)):
			# ── Battlefield portrait: circle art, stat badges below ───────────
			var stat_y := 136.0

			# Attack badge — bottom left
			var atk_bg := StyleBoxFlat.new()
			atk_bg.bg_color = Color(0.42, 0.13, 0.04, 0.94)
			atk_bg.border_color = Color(1.0, 0.72, 0.30)
			atk_bg.set_border_width_all(2); atk_bg.set_corner_radius_all(8)
			var atk_pan := Panel.new()
			atk_pan.position = Vector2(2, stat_y)
			atk_pan.size = Vector2(58, 30); atk_pan.mouse_filter = Control.MOUSE_FILTER_IGNORE
			atk_pan.add_theme_stylebox_override("panel", atk_bg); frame.add_child(atk_pan)
			stats_label = Label.new()
			stats_label.text = "⚔ %d" % int(data.get("attack", 0))
			stats_label.position = Vector2(0, 3); stats_label.size = Vector2(58, 24)
			stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stats_label.add_theme_font_size_override("font_size", card_font(14))
			stats_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.60))
			stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			atk_pan.add_child(stats_label)

			# Health badge — bottom right
			var hp_bg := StyleBoxFlat.new()
			hp_bg.bg_color = Color(0.40, 0.06, 0.08, 0.94)
			hp_bg.border_color = Color(1.0, 0.42, 0.42)
			hp_bg.set_border_width_all(2); hp_bg.set_corner_radius_all(8)
			var hp_pan := Panel.new()
			hp_pan.position = Vector2(custom_minimum_size.x - 60, stat_y)
			hp_pan.size = Vector2(58, 30); hp_pan.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hp_pan.add_theme_stylebox_override("panel", hp_bg); frame.add_child(hp_pan)
			var hp_lbl := Label.new()
			hp_lbl.text = "♥ %d" % int(data.get("health", 0))
			hp_lbl.position = Vector2(0, 3); hp_lbl.size = Vector2(58, 24)
			hp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			hp_lbl.add_theme_font_size_override("font_size", card_font(14))
			hp_lbl.add_theme_color_override("font_color", Color(1.0, 0.58, 0.60))
			hp_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hp_pan.add_child(hp_lbl)

		else:
			# ── Non-battlefield / amulet: original compact layout ────────────
			stats_label = Label.new()
			stats_label.position = Vector2(7, custom_minimum_size.y - 34)
			stats_label.size = Vector2(custom_minimum_size.x - 14, 28)
			stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stats_label.add_theme_color_override("font_color", Color.WHITE)
			stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if bool(data.get("is_amulet", false)):
				stats_label.text = "AMULET"
				stats_label.add_theme_font_size_override("font_size", card_font(15 if not compact else 13))
				stats_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.34))
			elif bool(data.get("is_spell", false)):
				stats_label.text = "SPELL"
			else:
				stats_label.text = "%d     %d" % [int(data.get("attack", 0)), int(data.get("health", 0))]
				stats_label.add_theme_font_size_override("font_size", card_font(19 if not compact else 17))
			frame.add_child(stats_label)

			if not bool(data.get("is_amulet", false)) and not bool(data.get("is_spell", false)):
				stats_label.text = "⚔ " + CardView.fmt_int(data.get("attack", 0))
				stats_label.position = Vector2(9, custom_minimum_size.y - 32)
				stats_label.size = Vector2(55, 22)
				stats_label.add_theme_font_size_override("font_size", card_font(14))
				var attack_style := StyleBoxFlat.new()
				attack_style.bg_color = Color("392818")
				attack_style.border_color = Color("d9ad62")
				attack_style.set_border_width_all(1)
				attack_style.set_corner_radius_all(5)
				stats_label.add_theme_stylebox_override("normal", attack_style)
				var hp := Label.new()
				hp.text = "♥ " + CardView.fmt_int(data.get("health", 0))
				hp.position = Vector2(custom_minimum_size.x - 64, custom_minimum_size.y - 32)
				hp.size = Vector2(55, 22)
				hp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				hp.add_theme_font_size_override("font_size", card_font(14))
				var hp_style := attack_style.duplicate() as StyleBoxFlat
				hp_style.bg_color = Color("421e2a")
				hp_style.border_color = Color("e49ba6")
				hp.add_theme_stylebox_override("normal", hp_style)
				hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
				frame.add_child(hp)

			ability_label = Label.new()
			ability_label.position = Vector2(9, 112 if not compact else 88)
			ability_label.size = Vector2(custom_minimum_size.x - 18, 37 if not compact else 23)
			ability_label.text = str(data.get("display_text", data.get("text", "")))
			ability_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			ability_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			ability_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ability_label.clip_text = true
			ability_label.max_lines_visible = 3 if not compact else 2
			ability_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			ability_label.clip_contents = true
			ability_label.add_theme_font_size_override("font_size", card_font(9 if not compact else 8))
			ability_label.add_theme_color_override("font_color", Color(0.88, 0.88, 0.84))
			ability_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if not _bf:
				var ability_clip := Control.new()
				ability_clip.position = ability_label.position
				ability_clip.size = ability_label.size
				ability_clip.clip_contents = true
				ability_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
				frame.add_child(ability_clip)
				ability_label.position = Vector2.ZERO
				ability_clip.add_child(ability_label)
			else:
				ability_label.free()
				ability_label = null

		if bool(data.get("is_sponsor", false)) or bool(data.get("is_sponsee", false)):
			var bond_badge := Label.new()
			bond_badge.text = "SPONSOR" if bool(data.get("is_sponsor", false)) else "SPONSEE"
			bond_badge.position = Vector2(28, 78 if not compact else 59)
			bond_badge.size = Vector2(custom_minimum_size.x - 56, 22)
			bond_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			bond_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			bond_badge.add_theme_font_size_override("font_size", card_font(10 if not compact else 8))
			bond_badge.add_theme_color_override("font_color", Color(1.0, 0.90, 0.42))
			bond_badge.add_theme_color_override("font_shadow_color", Color.BLACK)
			bond_badge.add_theme_constant_override("shadow_offset_x", 2)
			bond_badge.add_theme_constant_override("shadow_offset_y", 2)
			bond_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			frame.add_child(bond_badge)
	if not hidden_card:
		var premium_trim := TextureRect.new()
		premium_trim.texture = _premium_frame_texture()
		premium_trim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		premium_trim.size = custom_minimum_size
		premium_trim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(premium_trim)
		if _rarity_tier_val() >= 4:
			premium_trim.visible = false
			add_signature_platinum_trim(frame, custom_minimum_size, _rarity_tier_val() == 4)
	_init_rarity_vfx(frame)

func set_selected(value: bool) -> void:
	selected = value
	if str(data.get("_ui_context", "")) == "hand":
		if not gesture_dragging:
			position = base_position
			scale = base_scale
			rotation = 0.0
		modulate = Color(1.1, 1.1, 0.8) if value else Color.WHITE
		return
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", base_scale * (1.03 if value else 1.0), 0.15)
	modulate = Color(1.1, 1.1, 0.8) if value else Color.WHITE

## ── Rarity helper ─────────────────────────────────────────────────────────────
func _rarity_tier_val() -> int:
	if _rarity_tier_cache >= 0:
		return _rarity_tier_cache
	match str(data.get("rarity", "Bronze")):
		"Silver":    _rarity_tier_cache = 1
		"Gold":      _rarity_tier_cache = 2
		"Epic":      _rarity_tier_cache = 3
		"Legendary": _rarity_tier_cache = 4
		"Platinum", "Signature Platinum":  _rarity_tier_cache = 5
		_:           _rarity_tier_cache = 0
	# Evolved cards punch up to at least Epic tier visually
	if bool(data.get("evolved", false)):
		_rarity_tier_cache = maxi(_rarity_tier_cache, 3)
	return _rarity_tier_cache

## Spawn orbiting energy orbs for Legendary / Platinum cards.
## Called at end of _build() so `frame` is available.
func _init_rarity_vfx(_frame: Control) -> void:
	# Persistent rarity effects are confined to the metallic outline.
	pass

## ── Attack feel animation ──────────────────────────────────────────────────────
## All three methods are fire-and-forget (no await).
## Caller in main.gd controls sequencing with explicit timers.

## Returns the class-specific combat accent color used for charge/flash tints.
func _class_combat_color() -> Color:
	match str(data.get("class", data.get("faction", ""))):
		"Hope":     return Color(1.35, 0.70, 2.20)   # vivid purple
		"Courage":  return Color(2.40, 0.75, 0.45)   # burning red-orange
		"Purpose":  return Color(2.00, 1.50, 0.40)   # gold
		"Serenity": return Color(0.45, 1.90, 1.90)   # cold teal
		_:          return Color(1.70, 1.60, 1.30)   # warm white

func play_attack_wind_up(lean_dir: Vector2) -> void:
	## Portrait snaps to attention then leans hard away — "coming to life" charge.
	if display_mode != DisplayMode.BATTLEFIELD:
		return
	_idle_paused = true
	var tier := _rarity_tier_val()

	# More dramatic squash-lean than before
	var sx  := 0.66 if tier >= 4 else (0.72 if tier >= 3 else 0.78)
	var sy  := 1.34 if tier >= 4 else (1.28 if tier >= 3 else 1.20)
	var lean := 6.0 + tier * 1.0

	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale",    base_scale * Vector2(sx, sy),                   0.15)
	tw.tween_property(self, "position", base_position + lean_dir * lean,   0.14)
	tw.tween_property(self, "rotation", lean_dir.x * -0.20,               0.14)

	# Art charges up — portrait zooms in as if the character is rearing back
	if art_rect != null and is_instance_valid(art_rect):
		art_rect.pivot_offset = art_rect.size * 0.5
		var atw := create_tween().set_parallel(true)
		atw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var charge_z := 1.24 + tier * 0.05
		atw.tween_property(art_rect, "scale",    Vector2(charge_z, charge_z),         0.15)
		atw.tween_property(art_rect, "position", art_home + lean_dir * -(4.0 + tier), 0.14)

	# Class-coloured charge flash — character glows their faction colour
	var ctw := create_tween()
	ctw.tween_property(self, "modulate", _class_combat_color(), 0.09)
	ctw.tween_property(self, "modulate", Color.WHITE,            0.07)

func play_attack_lunge(toward_dir: Vector2) -> void:
	## Explosive stretch toward the target — the character erupts out of the portrait.
	if display_mode != DisplayMode.BATTLEFIELD:
		return
	var tier := _rarity_tier_val()

	# More aggressive stretch and distance than before
	var sx    := 1.55 if tier >= 4 else (1.45 if tier >= 3 else 1.32)
	var sy    := 0.58 if tier >= 4 else (0.65 if tier >= 3 else 0.74)
	var lunge := 24.0 + tier * 2.0

	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale",    base_scale * Vector2(sx, sy),                      0.06)
	tw.tween_property(self, "position", base_position + toward_dir * lunge,   0.06)
	tw.tween_property(self, "rotation", toward_dir.x * 0.14,                  0.06)

	# Art slams into the strike — character is fully committed
	_art_lunge(toward_dir)


	# Explosive class-coloured flash on release
	var base_flash := _class_combat_color()
	var flash_col  := Color(
		minf(base_flash.r * 2.2, 3.5),
		minf(base_flash.g * 2.2, 3.5),
		minf(base_flash.b * 2.2, 3.5)
	)
	var ftw := create_tween()
	ftw.tween_property(self, "modulate", flash_col,   0.04)
	ftw.tween_property(self, "modulate", Color.WHITE, 0.14)

func play_attack_settle() -> void:
	## Springy bounce back — character lands satisfied after the strike.
	if display_mode != DisplayMode.BATTLEFIELD:
		return
	_art_settle_to_home()
	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_SPRING).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "scale",    base_scale,   0.34)
	tw.tween_property(self, "position", base_position, 0.32)
	tw.tween_property(self, "rotation", 0.0,           0.28)
	# Brief satisfied faction-colour after-glow on landing
	var glow := _class_combat_color()
	glow.a = 0.0
	var stw := create_tween()
	stw.tween_property(self, "modulate", Color(glow.r * 0.6 + 0.4, glow.g * 0.6 + 0.4, glow.b * 0.6 + 0.4), 0.06)
	stw.tween_property(self, "modulate", Color.WHITE, 0.18)
	tw.finished.connect(func():
		if is_instance_valid(self) and not is_queued_for_deletion() and is_inside_tree():
			_idle_paused = false
	)

## Art erupts toward the strike — character commits fully to the attack.
func _art_lunge(toward_dir: Vector2) -> void:
	if art_rect == null or not is_instance_valid(art_rect): return
	var tier := _rarity_tier_val()
	var zoom  := 1.32 + tier * 0.05   # much bigger than before
	var shift := toward_dir * (12.0 + tier * 3.0)   # big slam shift
	art_rect.pivot_offset = art_rect.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(art_rect, "scale",    Vector2(zoom, zoom), 0.06)
	tw.tween_property(art_rect, "position", art_home + shift,    0.06)

## Resets art position and scale during the settle phase.
func _art_settle_to_home() -> void:
	if art_rect == null or not is_instance_valid(art_rect): return
	art_rect.pivot_offset = art_rect.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(art_rect, "scale", Vector2.ONE, 0.26)
	tw.tween_property(art_rect, "position", art_home, 0.26)

## Brief scale-pop + colored flash for stat buffs. Fire-and-forget.
## Skips if the card is already in a combat animation.
func play_buff_vfx(stat_text: String, color: Color) -> void:
	if _idle_paused or not is_inside_tree():
		return
	pivot_offset = size * 0.5
	var flash := Color(minf(color.r * 1.55, 2.4), minf(color.g * 1.55, 2.4), minf(color.b * 1.55, 2.4))
	var tw := create_tween()
	tw.tween_property(self, "scale", base_scale * 1.06, 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "modulate", flash, 0.09)
	tw.tween_property(self, "scale", base_scale, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(self, "modulate", Color.WHITE, 0.22)

func summon_animation() -> void:
	position = base_position - Vector2(0, 22)
	scale = base_scale * 0.90
	rotation = 0.0
	modulate = Color(1.25, 1.25, 1.25, 0.0)
	_idle_paused = true
	var reveal := create_tween().set_parallel(true)
	reveal.tween_property(self, "position", base_position, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	reveal.tween_property(self, "modulate", Color.WHITE, 0.18)
	reveal.tween_property(self, "scale", base_scale, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	reveal.finished.connect(func(): _idle_paused = false)


func _faction_flash_color() -> Color:
	var faction := str(data.get("faction", str(data.get("class", ""))))
	var tier    := _rarity_tier_val()
	var i       := 1.8 + tier * 0.10
	match faction:
		"Courage":   return Color(i * 1.3, i * 0.55, i * 0.45, 1.0)
		"Hope":      return Color(i * 0.85, i * 0.72, i * 1.25, 1.0)
		"Serenity":  return Color(i * 0.55, i * 1.05, i * 1.20, 1.0)
		"Purpose":   return Color(i * 1.10, i * 0.88, i * 0.42, 1.0)
		_:           return Color(i, i, i, 1.0)

func damage_flash() -> void:
	var start := position
	var tween := create_tween()
	tween.tween_property(self, "modulate", Color(1.8, 0.35, 0.35), 0.06)
	tween.tween_property(self, "position", start + Vector2(8, 0), 0.04)
	tween.tween_property(self, "position", start - Vector2(8, 0), 0.04)
	tween.tween_property(self, "position", start, 0.04)
	tween.tween_property(self, "modulate", Color.WHITE, 0.12)

func death_animation() -> void:
	_idle_paused = true
	var tier := _rarity_tier_val()
	# Legendary / Platinum: brief scale burst + flash before the collapse.
	if tier >= 4:
		var burst := create_tween().set_parallel(true)
		burst.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		var burst_col := Color(0.6, 1.8, 2.0) if tier >= 5 else Color(2.0, 1.6, 0.4)
		burst.tween_property(self, "modulate", burst_col, 0.06)
		burst.tween_property(self, "scale", Vector2(1.36, 1.36), 0.06)
	# Collapse — delay slightly for higher rarities so burst lands first.
	var delay := 0.07 if tier >= 4 else 0.0
	var collapse := create_tween().set_parallel(true)
	collapse.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	collapse.tween_property(self, "scale",        Vector2(0.12, 0.12),            0.26).set_delay(delay)
	collapse.tween_property(self, "rotation",     randf_range(-0.55, 0.55),       0.26).set_delay(delay)
	collapse.tween_property(self, "modulate:a",   0.0,                            0.24).set_delay(delay)
	collapse.tween_property(self, "modulate",     Color.WHITE,                    0.06).set_delay(delay)

func phoenix_death_animation() -> void:
	# Phoenix Rising: dissolves upward into golden light rather than crumpling.
	modulate = Color(1.0, 0.72, 0.30, 1.0)
	var tween := create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "position:y", position.y - 40.0, 0.42)
	tween.tween_property(self, "modulate:a", 0.0, 0.42)
	tween.tween_property(self, "scale", Vector2(1.3, 1.3), 0.42)

func _hover_on() -> void:
	if str(data.get("_ui_context", "")) in ["hand", "player_board", "enemy_board"]:
		return
	if hidden_card or display_mode == DisplayMode.PREVIEW:
		return
	hovering = true
	z_index = 100
	var tween := create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var target_scale := Vector2(1.12, 1.12) if not compact else Vector2(1.07, 1.07)
	var lift := 24.0 if not compact else 10.0
	tween.tween_property(self, "scale", target_scale, 0.12)
	tween.tween_property(self, "position:y", base_position.y - lift, 0.12)

func _hover_off() -> void:
	if str(data.get("_ui_context", "")) in ["hand", "player_board", "enemy_board"]:
		return
	hovering = false
	rotation = 0.0
	if hidden_card or selected or display_mode == DisplayMode.PREVIEW:
		return
	z_index = 0
	var tween := create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", Vector2.ONE, 0.12)
	tween.tween_property(self, "position:y", base_position.y, 0.12)


func _process(delta: float) -> void:
	if touch_holding and not touch_hold_fired and not hidden_card:
		touch_hold_time += delta
		if touch_hold_time >= LONG_PRESS_SECONDS:
			touch_hold_fired = true
			touch_holding = false
			suppress_next_press = true
			inspect_requested.emit(data.duplicate(true))
	shimmer_time += delta
	_aura_time += delta
	var life_wave: float = (sin(shimmer_time * 1.8 + idle_phase) + 1.0) * 0.5
	var tier := _rarity_tier_val()
	if living_glow != null:
		var base_alpha := 0.42 + life_wave * 0.35
		# Epic+: deeper aura pulse layered on top
		if tier >= 3:
			var epic_pulse := maxf(0.0, sin(shimmer_time * 0.85 + idle_phase) * sin(shimmer_time * 2.1 + idle_phase * 0.7))
			base_alpha += epic_pulse * 0.28
			if bool(data.get("evolved", false)):
				base_alpha += epic_pulse * 0.15
		living_glow.modulate.a = base_alpha
	if art_rect != null and not hidden_card and not _idle_paused and tier < 4:
		var drift := Vector2(sin(shimmer_time * 0.72 + idle_phase) * 1.8, cos(shimmer_time * 0.58 + idle_phase) * 1.2)
		# Legendary+: character floats up and down inside the art window
		var float_y := 0.0
		if tier >= 4 and not _idle_paused:
			float_y = sin(shimmer_time * 1.05 + idle_phase) * 3.5
			if bool(data.get("evolved", false)):
				float_y *= 1.5
		if hovering:
			var mouse_ratio := get_local_mouse_position() / Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0)) - Vector2(0.5, 0.5)
			drift += mouse_ratio * 5.0
		art_rect.position = art_home + drift + Vector2(0.0, float_y)
	# Size lock applies ONLY to live, face-up battle cards. Never rewrite the
	# transform of a deck sleeve, draw animation, preview or other caller-owned
	# CardView; those have their own intentional scale/rotation.
	var field_context := str(data.get("_ui_context", ""))
	if display_mode == DisplayMode.BATTLEFIELD and not hidden_card and field_context in ["hand", "player_board", "enemy_board"] and not _idle_paused and not gesture_dragging:
		scale = base_scale
		rotation = 0.0
	# Orbiting energy orbs for Legendary / Platinum
	if _orb_nodes.size() > 0 and not hidden_card and not _idle_paused:
		var orb_count := _orb_nodes.size()
		var orbit_r: float = pivot_offset.x * 0.96
		var orb_speed := 1.5 if tier >= 5 else 1.05
		if bool(data.get("evolved", false)):
			orb_speed *= 1.35
		for _oi in range(orb_count):
			var _orb: ColorRect = _orb_nodes[_oi]
			if not is_instance_valid(_orb):
				continue
			var _angle := _aura_time * orb_speed + float(_oi) * TAU / float(orb_count)
			_orb.position = pivot_offset + Vector2(cos(_angle) * orbit_r, sin(_angle) * orbit_r * 0.42) - _orb.size * 0.5
			var _bright := 0.52 + sin(_aura_time * 2.8 + float(_oi) * 1.3) * 0.22
			if tier >= 5:  # Platinum: rainbow cycle
				_orb.color = Color.from_hsv(fmod(_aura_time * 0.28 + float(_oi) * 0.33, 1.0), 0.76, 1.0, _bright)
			else:          # Legendary: gold-orange
				_orb.color = Color(1.0, 0.72 + sin(_aura_time * 1.8 + float(_oi)) * 0.14, 0.22, _bright)

func _living_glow_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	var rarity := str(data.get("rarity", "Bronze"))
	var glow := Color(0.38, 0.65, 0.78, 0.28)
	if rarity == "Silver":    glow = Color(0.78, 0.88, 1.0, 0.36)
	elif rarity == "Gold":    glow = Color(1.0, 0.82, 0.28, 0.40)
	elif rarity == "Epic":    glow = Color(0.72, 0.44, 1.0, 0.48)
	elif rarity == "Legendary": glow = Color(1.0, 0.68, 0.13, 0.60)
	elif rarity == "Platinum":  glow = Color(0.50, 0.92, 1.0, 0.75)
	if bool(data.get("evolved", false)):
		glow = Color(0.32, 0.94, 1.0, 0.68)
	if bool(data.get("is_shiny", false)):
		glow = Color(0.88, 0.65, 1.0, 0.74)
	style.border_color = glow
	var border_w := 6 if rarity == "Platinum" else (5 if rarity == "Legendary" else (4 if rarity in ["Epic", "Gold"] else 3))
	if bool(data.get("evolved", false)): border_w = maxi(border_w, 4)
	style.set_border_width_all(mini(border_w, 2))
	style.set_corner_radius_all(9)
	style.draw_center = false
	style.shadow_color = Color.TRANSPARENT
	style.shadow_size = 0
	return style


static func add_signature_platinum_trim(parent: Control, dimensions: Vector2, legendary: bool = false) -> void:
	var trim := TextureRect.new()
	trim.texture = load("res://assets/cards/premium/legendary.png" if legendary else "res://assets/cards/premium/platinum.png") as Texture2D
	trim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	trim.stretch_mode = TextureRect.STRETCH_SCALE
	trim.size = dimensions
	trim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(trim)
	parent.move_child(trim, 0)

static func style_signature_badge(badge: Label) -> void:
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color("101e31")
	plate.border_color = Color("f3ce82")
	plate.set_border_width_all(1)
	plate.set_corner_radius_all(4)
	badge.add_theme_stylebox_override("normal", plate)
	badge.add_theme_color_override("font_color", Color("fff2c2"))
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

static var _premium_frame_cache: Dictionary = {}

func _premium_frame_texture() -> Texture2D:
	var tier: int = _rarity_tier_val()
	var is_token: bool = not CardArt.token_key(data).is_empty()
	var key: String = str(tier) + ("_compact" if compact else "_full") + ("_token" if is_token else "")
	if _premium_frame_cache.has(key):
		return _premium_frame_cache[key]
	var palettes: Array = [
		["#58321e", "#c58b59", "#f0c49a"],
		["#354252", "#aebdce", "#f4f8ff"],
		["#725017", "#e8b746", "#fff0a5"],
		["#39205e", "#a66bea", "#ead1ff"],
		["#682b13", "#f7a13a", "#fff1b4"],
		["#31546a", "#cceaf5", "#ffffff"]
	]
	var colors: Array = ["#493322", "#b58a58", "#f5d5a0"] if is_token else palettes[tier]
	var w: int = int(custom_minimum_size.x)
	var h: int = int(custom_minimum_size.y)
	var svg: String = '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % [w, h, w, h]
	svg += '<defs><linearGradient id="metal" x1="0" y1="0" x2="1" y2="1"><stop stop-color="%s"/><stop offset=".24" stop-color="%s"/><stop offset=".43" stop-color="%s"/><stop offset=".62" stop-color="%s"/><stop offset="1" stop-color="%s"/></linearGradient></defs>' % [colors[0], colors[2], colors[1], colors[0], colors[2]]
	svg += '<rect x="2.5" y="2.5" width="%d" height="%d" rx="8" fill="none" stroke="url(#metal)" stroke-width="4"/>' % [w-5,h-5]
	svg += '<rect x="6" y="6" width="%d" height="%d" rx="5" fill="none" stroke="%s" stroke-width=".7"/>' % [w-12,h-12,colors[1]]
	for corner in range(4):
		var x: int = 4 if corner % 2 == 0 else w-4
		var y: int = 4 if corner < 2 else h-4
		var sx: int = 1 if corner % 2 == 0 else -1
		var sy: int = 1 if corner < 2 else -1
		svg += '<g transform="translate(%d %d) scale(%d %d)">' % [x,y,sx,sy]
		svg += '<path d="M0 17 V5 L5 0 H17 L12 4 H6 L4 6 V12 Z" fill="url(#metal)" stroke="%s" stroke-width=".5"/>' % colors[2]
		if tier >= 3 or is_token:
			svg += '<path d="M1 22 L5 17 L5 22 L1 27 Z M22 1 L17 5 H22 L27 1 Z" fill="%s"/>' % colors[1]
		svg += '</g>'
	for i in range(tier + 1):
		var dx: float = float(w) * 0.5 + (float(i) - float(tier) * 0.5) * 6.0
		svg += '<path d="M%f %d l2 2 -2 2 -2 -2 Z" fill="%s"/>' % [dx,h-8,colors[2]]
	svg += '</svg>'
	var texture: Texture2D = _svg_texture(svg)
	_premium_frame_cache[key] = texture
	return texture

func _frame_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	var faction := str(data.get("faction", "Fellowship"))
	var base := Color(0.15, 0.18, 0.24)
	if faction == "Serenity": base = Color(0.08, 0.25, 0.34)
	elif faction == "Courage": base = Color(0.34, 0.13, 0.12)
	elif faction == "Purpose": base = Color(0.29, 0.20, 0.08)
	elif faction == "Hope": base = Color(0.20, 0.13, 0.31)
	elif faction == "Universal": base = Color(0.16, 0.20, 0.24)
	style.bg_color = base if hidden_card else Color(0.045, 0.06, 0.085)
	var rarity := str(data.get("rarity", "Bronze"))
	var rarity_color := Color(0.72, 0.42, 0.20)
	if rarity == "Silver": rarity_color = Color(0.76, 0.82, 0.88)
	elif rarity == "Gold": rarity_color = Color(0.91, 0.72, 0.27)
	elif rarity == "Epic": rarity_color = Color(0.65, 0.42, 0.92)
	elif rarity == "Legendary": rarity_color = Color(0.96, 0.70, 0.20)
	elif rarity in ["Platinum", "Signature Platinum"]: rarity_color = Color(0.72, 0.92, 1.0)
	if bool(data.get("evolved", false)):
		rarity_color = Color(0.42, 0.95, 1.0)
		style.shadow_color = Color(0.25, 0.8, 1.0, 0.65)
	style.border_color = rarity_color if not hidden_card else Color(0.34, 0.64, 0.72)
	style.set_border_width_all(3)
	style.set_corner_radius_all(9)
	if not bool(data.get("evolved", false)):
		style.shadow_color = Color(0, 0, 0, 0.65)
	style.shadow_size = 12 if bool(data.get("evolved", false)) else 8
	if str(data.get("_ui_context", "")) in ["player_board", "enemy_board"]:
		style.shadow_color = Color(0, 0, 0, 0.55)
		style.shadow_size = 3
		style.set_border_width_all(2)
	return style

func _stat_orb(value: String, color: Color) -> Label:
	var label := Label.new()
	label.custom_minimum_size = Vector2(24, 24)
	label.size = Vector2(24, 24)
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", card_font(15))
	label.add_theme_color_override("font_color", Color.WHITE)
	var style := StyleBoxFlat.new()
	style.bg_color = color.darkened(0.48)
	style.border_color = Color(0.85, 0.92, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	label.add_theme_stylebox_override("normal", style)
	return label

func _svg_texture(svg: String) -> Texture2D:
	var image := Image.new()
	image.load_svg_from_string(svg, 1.2)
	return ImageTexture.create_from_image(image)



func _ensure_catalog_loaded() -> void:
	if _catalog_loaded:
		return
	_catalog_loaded = true
	_catalog_by_name.clear()
	if not FileAccess.file_exists("res://data/cards.json"):
		return
	var file := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Array:
		for entry_variant in parsed:
			if entry_variant is Dictionary:
				var entry: Dictionary = entry_variant
				var key := str(entry.get("name", "")).strip_edges().to_lower()
				if not key.is_empty():
					_catalog_by_name[key] = entry.duplicate(true)

func _hydrate_card_data(source: Dictionary) -> Dictionary:
	_ensure_catalog_loaded()
	var result: Dictionary = source.duplicate(true)
	var key := str(result.get("name", "")).strip_edges().to_lower()
	if _catalog_by_name.has(key):
		var catalog_entry: Dictionary = _catalog_by_name[key]
		for field in ["id", "class", "rarity", "cost", "attack", "health", "max_health", "effect", "max_copies", "is_amulet", "is_spell", "type"]:
			if (not result.has(field)) or result.get(field) == null or str(result.get(field, "")).is_empty():
				if catalog_entry.has(field):
					result[field] = catalog_entry[field]
		if not result.has("display_text") and catalog_entry.has("effect"):
			result["display_text"] = catalog_entry["effect"]
		if not result.has("text") and catalog_entry.has("effect"):
			result["text"] = catalog_entry["effect"]
	return normalize_card(result)

func _load_card_art_path(path: String) -> Texture2D:
	if _art_cache.has(path):
		return _art_cache[path] as Texture2D
	# Always try reading raw file bytes first.  This bypasses Godot's import
	# cache (.godot/imported/) entirely so the game always shows the latest
	# source image — even if the local .ctex cache is stale from a previous
	# version of the art.  Works in both the editor and when running from the
	# project directory.
	if FileAccess.file_exists(path):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
		var image := Image.new()
		var error: Error = ERR_FILE_UNRECOGNIZED
		if path.to_lower().ends_with(".jpg") or path.to_lower().ends_with(".jpeg"):
			error = image.load_jpg_from_buffer(bytes)
		elif path.to_lower().ends_with(".png"):
			error = image.load_png_from_buffer(bytes)
		if error == OK and not image.is_empty():
			var texture := ImageTexture.create_from_image(image)
			_art_cache[path] = texture
			return texture
	# Exported PCK fallback: raw .jpg files are not packed into the APK/PCK —
	# only their compiled .ctex counterparts are.  load() reads from the PCK
	# and is the correct path for shipped Android/desktop exports.
	var imported: Texture2D = load(path) as Texture2D
	if imported != null:
		_art_cache[path] = imported
		return imported
	return null

func _art_texture() -> Texture2D:
	var evolved_art: Texture2D = CardArt.resolve_evolution(data)
	if evolved_art != null: return evolved_art
	# Shiny variant override: The Sponsor has dedicated premium holographic art
	# with platinum light rays and rainbow iridescence baked into the image.
	var _card_id: String = str(data.get("id", "")).strip_edges().to_lower()
	if bool(data.get("is_shiny", false)) and _card_id == "jd-080":
		var shiny_key := "jd-080-shiny"
		if _art_cache.has(shiny_key):
			return _art_cache[shiny_key] as Texture2D
		var shiny_t := _load_card_art_path("res://assets/cards/full/jd-080-shiny.jpg")
		if shiny_t != null:
			_art_cache[shiny_key] = shiny_t
			return shiny_t

	# All art resolution goes through the shared CardArt autoload so that
	# battle cards use the exact same texture as collection and pack opening.
	# The static _art_cache keeps the autoload from being hit every render frame.
	var token_key: String = CardArt.token_key(data)
	var cache_key: String = "token:" + token_key if not token_key.is_empty() else str(data.get("name", "?")).strip_edges()
	if _art_cache.has(cache_key):
		return _art_cache[cache_key] as Texture2D
	var t: Texture2D = CardArt.resolve(data)
	if t != null:
		_art_cache[cache_key] = t
		return t
	# Fallback: procedural SVG so the card is never visually blank in battle.
	return _svg_texture(_art_svg())

func _card_back_svg() -> String:
	return _class_card_back_svg("")

## Per-class sleeve designs. Each class has unique colours and a signature motif.
func _class_card_back_svg(cls: String) -> String:
	match cls:
		"Hope":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='100%' r='130%'><stop stop-color='#2a0f4e'/><stop offset='1' stop-color='#050209'/></radialGradient>
<radialGradient id='b' cx='50%' cy='55%' r='45%'><stop stop-color='#7b36d4' stop-opacity='.5'/><stop offset='1' stop-color='#2a0f4e' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<ellipse cx='71' cy='190' rx='75' ry='40' fill='#8b3cf7' opacity='.25'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#e7c96b' stroke-width='1.5' opacity='.65'/>
<rect x='9' y='9' width='124' height='168' rx='5' fill='none' stroke='#9b5de5' stroke-width='.75' opacity='.4'/>
<path d='M71 62 L75.5 74 L88 74 L78 82 L81 95 L71 87 L61 95 L64 82 L54 74 L66.5 74 Z' fill='#e7c96b' opacity='.9'/>
<line x1='71' y1='78' x2='71' y2='32' stroke='#b58af5' stroke-width='.7' opacity='.5'/>
<line x1='71' y1='78' x2='34' y2='42' stroke='#b58af5' stroke-width='.6' opacity='.35'/>
<line x1='71' y1='78' x2='108' y2='42' stroke='#b58af5' stroke-width='.6' opacity='.35'/>
<line x1='71' y1='78' x2='21' y2='78' stroke='#b58af5' stroke-width='.6' opacity='.3'/>
<line x1='71' y1='78' x2='121' y2='78' stroke='#b58af5' stroke-width='.6' opacity='.3'/>
<circle cx='22' cy='25' r='3' fill='#e7c96b' opacity='.4'/><circle cx='120' cy='25' r='3' fill='#e7c96b' opacity='.4'/>
<circle cx='22' cy='164' r='3' fill='#e7c96b' opacity='.4'/><circle cx='120' cy='164' r='3' fill='#e7c96b' opacity='.4'/>
<text x='71' y='128' text-anchor='middle' fill='#c9a0ff' font-size='8' font-family='sans-serif' font-weight='bold' letter-spacing='4'>HOPE</text>
<text x='71' y='170' text-anchor='middle' fill='#e7c96b' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		"Courage":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='100%' r='120%'><stop stop-color='#3d0a08'/><stop offset='1' stop-color='#090202'/></radialGradient>
<radialGradient id='b' cx='50%' cy='60%' r='40%'><stop stop-color='#c42a12' stop-opacity='.45'/><stop offset='1' stop-color='#3d0a08' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<ellipse cx='71' cy='186' rx='60' ry='30' fill='#e63a14' opacity='.28'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#ff8c42' stroke-width='1.5' opacity='.6'/>
<line x1='5' y1='28' x2='28' y2='5' stroke='#ff8c42' stroke-width='1' opacity='.4'/>
<line x1='5' y1='158' x2='28' y2='181' stroke='#ff8c42' stroke-width='1' opacity='.4'/>
<line x1='137' y1='28' x2='114' y2='5' stroke='#ff8c42' stroke-width='1' opacity='.4'/>
<line x1='137' y1='158' x2='114' y2='181' stroke='#ff8c42' stroke-width='1' opacity='.4'/>
<path d='M75 45 C88 62 72 70 84 83 C90 90 90 104 71 114 C54 102 56 87 64 78 C74 68 60 59 75 45 Z' fill='#ff7c3a' opacity='.88'/>
<path d='M71 80 C79 90 76 100 68 112 C60 99 62 87 71 80 Z' fill='#ffe066' opacity='.72'/>
<circle cx='40' cy='145' r='2' fill='#ff9e5a' opacity='.5'/><circle cx='54' cy='155' r='1.5' fill='#ff9e5a' opacity='.4'/>
<circle cx='100' cy='148' r='2' fill='#ff9e5a' opacity='.5'/><circle cx='88' cy='157' r='1.5' fill='#ff9e5a' opacity='.4'/>
<circle cx='70' cy='151' r='1.5' fill='#ffcc44' opacity='.35'/>
<text x='71' y='130' text-anchor='middle' fill='#ffb07a' font-size='7.5' font-family='sans-serif' font-weight='bold' letter-spacing='2'>COURAGE</text>
<text x='71' y='170' text-anchor='middle' fill='#ff8c42' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		"Serenity":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='80%'><stop stop-color='#073040'/><stop offset='1' stop-color='#030d14'/></radialGradient>
<radialGradient id='b' cx='50%' cy='55%' r='45%'><stop stop-color='#1ab5cc' stop-opacity='.35'/><stop offset='1' stop-color='#073040' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#4dd9e8' stroke-width='1.5' opacity='.55'/>
<rect x='9' y='9' width='124' height='168' rx='5' fill='none' stroke='#1ab5cc' stroke-width='.75' opacity='.35'/>
<ellipse cx='71' cy='83' rx='34' ry='30' fill='none' stroke='#4dd9e8' stroke-width='1.2' opacity='.5'/>
<ellipse cx='71' cy='83' rx='22' ry='19' fill='none' stroke='#4dd9e8' stroke-width='.8' opacity='.4'/>
<path d='M28 83 Q52 64 71 83 Q90 102 114 83' fill='none' stroke='#78eef8' stroke-width='1.5' opacity='.7'/>
<path d='M20 96 Q46 77 71 96 Q96 115 122 96' fill='none' stroke='#4dd9e8' stroke-width='.9' opacity='.45'/>
<path d='M36 70 Q56 56 71 70 Q86 56 106 70' fill='none' stroke='#4dd9e8' stroke-width='.9' opacity='.45'/>
<circle cx='71' cy='83' r='6' fill='#78eef8' opacity='.55'/>
<circle cx='22' cy='24' r='3' fill='#4dd9e8' opacity='.35'/><circle cx='120' cy='24' r='3' fill='#4dd9e8' opacity='.35'/>
<circle cx='22' cy='164' r='3' fill='#4dd9e8' opacity='.35'/><circle cx='120' cy='164' r='3' fill='#4dd9e8' opacity='.35'/>
<text x='71' y='128' text-anchor='middle' fill='#78eef8' font-size='7.5' font-family='sans-serif' font-weight='bold' letter-spacing='2'>SERENITY</text>
<text x='71' y='170' text-anchor='middle' fill='#4dd9e8' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		"Purpose":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='80%'><stop stop-color='#2e1c04'/><stop offset='1' stop-color='#080500'/></radialGradient>
<radialGradient id='b' cx='50%' cy='55%' r='45%'><stop stop-color='#c47a12' stop-opacity='.35'/><stop offset='1' stop-color='#2e1c04' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#f0c44a' stroke-width='1.5' opacity='.6'/>
<rect x='10' y='10' width='122' height='166' rx='4' fill='none' stroke='#c47a12' stroke-width='.75' opacity='.35'/>
<polygon points='71,52 85,68 85,84 71,100 57,84 57,68' fill='none' stroke='#f0c44a' stroke-width='1.4' opacity='.75'/>
<polygon points='71,44 91,66 91,86 71,108 51,86 51,66' fill='none' stroke='#c47a12' stroke-width='.75' opacity='.4'/>
<circle cx='71' cy='78' r='10' fill='#f0c44a' opacity='.6'/>
<line x1='71' y1='44' x2='71' y2='52' stroke='#f0c44a' stroke-width='1.2' opacity='.6'/>
<line x1='71' y1='104' x2='71' y2='112' stroke='#f0c44a' stroke-width='1.2' opacity='.6'/>
<line x1='44' y1='66' x2='51' y2='68' stroke='#f0c44a' stroke-width='1.2' opacity='.6'/>
<line x1='98' y1='66' x2='91' y2='68' stroke='#f0c44a' stroke-width='1.2' opacity='.6'/>
<line x1='44' y1='90' x2='51' y2='84' stroke='#f0c44a' stroke-width='1.2' opacity='.6'/>
<line x1='98' y1='90' x2='91' y2='84' stroke='#f0c44a' stroke-width='1.2' opacity='.6'/>
<rect x='15' y='15' width='8' height='8' fill='#f0c44a' opacity='.35'/><rect x='119' y='15' width='8' height='8' fill='#f0c44a' opacity='.35'/>
<rect x='15' y='163' width='8' height='8' fill='#f0c44a' opacity='.35'/><rect x='119' y='163' width='8' height='8' fill='#f0c44a' opacity='.35'/>
<text x='71' y='128' text-anchor='middle' fill='#f0c44a' font-size='7.5' font-family='sans-serif' font-weight='bold' letter-spacing='2'>PURPOSE</text>
<text x='71' y='170' text-anchor='middle' fill='#d4960e' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		# Aliases: default sleeve IDs map to their class design.
		"hope_dawn":       return _class_card_back_svg("Hope")
		"courage_flame":   return _class_card_back_svg("Courage")
		"serenity_wave":   return _class_card_back_svg("Serenity")
		"purpose_compass": return _class_card_back_svg("Purpose")
		# ── Rare sleeves ──────────────────────────────────────────────────────
		"hope_midnight":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='35%' cy='35%' r='100%'><stop stop-color='#070e24'/><stop offset='1' stop-color='#020409'/></radialGradient>
<radialGradient id='b' cx='35%' cy='35%' r='50%'><stop stop-color='#2a4fab' stop-opacity='.4'/><stop offset='1' stop-color='#070e24' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#8ab4f8' stroke-width='1.5' opacity='.55'/>
<rect x='9' y='9' width='124' height='168' rx='5' fill='none' stroke='#3a5fbd' stroke-width='.75' opacity='.35'/>
<circle cx='71' cy='78' r='26' fill='#7aaeff' opacity='.5'/><circle cx='80' cy='70' r='24' fill='#070e24'/>
<circle cx='71' cy='78' r='26' fill='none' stroke='#8ab4f8' stroke-width='1' opacity='.7'/>
<circle cx='38' cy='42' r='1.5' fill='#c8deff' opacity='.6'/><circle cx='110' cy='48' r='2' fill='#c8deff' opacity='.5'/>
<circle cx='25' cy='92' r='1' fill='#c8deff' opacity='.4'/><circle cx='118' cy='95' r='1.5' fill='#c8deff' opacity='.55'/>
<circle cx='55' cy='130' r='1' fill='#c8deff' opacity='.4'/><circle cx='95' cy='125' r='1.5' fill='#c8deff' opacity='.5'/>
<circle cx='30' cy='115' r='1' fill='#c8deff' opacity='.35'/><circle cx='112' cy='115' r='1' fill='#c8deff' opacity='.35'/>
<circle cx='20' cy='58' r='1.2' fill='#c8deff' opacity='.4'/><circle cx='122' cy='62' r='1' fill='#c8deff' opacity='.4'/>
<circle cx='22' cy='25' r='3' fill='#8ab4f8' opacity='.3'/><circle cx='120' cy='25' r='3' fill='#8ab4f8' opacity='.3'/>
<circle cx='22' cy='164' r='3' fill='#8ab4f8' opacity='.3'/><circle cx='120' cy='164' r='3' fill='#8ab4f8' opacity='.3'/>
<text x='71' y='128' text-anchor='middle' fill='#8ab4f8' font-size='7' font-family='sans-serif' font-weight='bold' letter-spacing='2'>MIDNIGHT STAR</text>
<text x='71' y='170' text-anchor='middle' fill='#5878cc' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		"courage_storm":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='80%'><stop stop-color='#0e1520'/><stop offset='1' stop-color='#040608'/></radialGradient>
<radialGradient id='b' cx='50%' cy='40%' r='45%'><stop stop-color='#1e6ed4' stop-opacity='.4'/><stop offset='1' stop-color='#0e1520' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#60b0ff' stroke-width='1.5' opacity='.6'/>
<path d='M78 28 L52 84 L71 84 L64 148 L90 80 L71 80 L82 28 Z' fill='#60b0ff' opacity='.8'/>
<path d='M78 28 L52 84 L71 84 L64 148 L90 80 L71 80 L82 28 Z' fill='none' stroke='#c0e4ff' stroke-width='1' opacity='.5'/>
<line x1='30' y1='64' x2='48' y2='72' stroke='#60b0ff' stroke-width='1' opacity='.5'/>
<line x1='18' y1='80' x2='40' y2='82' stroke='#60b0ff' stroke-width='1' opacity='.4'/>
<line x1='112' y1='64' x2='94' y2='72' stroke='#60b0ff' stroke-width='1' opacity='.5'/>
<line x1='124' y1='80' x2='102' y2='82' stroke='#60b0ff' stroke-width='1' opacity='.4'/>
<circle cx='22' cy='25' r='3' fill='#60b0ff' opacity='.35'/><circle cx='120' cy='25' r='3' fill='#60b0ff' opacity='.35'/>
<circle cx='22' cy='164' r='3' fill='#60b0ff' opacity='.35'/><circle cx='120' cy='164' r='3' fill='#60b0ff' opacity='.35'/>
<text x='71' y='128' text-anchor='middle' fill='#80c8ff' font-size='7.5' font-family='sans-serif' font-weight='bold' letter-spacing='3'>STORM</text>
<text x='71' y='170' text-anchor='middle' fill='#3880cc' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		"serenity_jade":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='80%'><stop stop-color='#04180a'/><stop offset='1' stop-color='#020905'/></radialGradient>
<radialGradient id='b' cx='50%' cy='50%' r='45%'><stop stop-color='#2a9c58' stop-opacity='.35'/><stop offset='1' stop-color='#04180a' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#5ad490' stroke-width='1.5' opacity='.55'/>
<rect x='9' y='9' width='124' height='168' rx='5' fill='none' stroke='#2a9c58' stroke-width='.75' opacity='.35'/>
<path d='M71 100 C60 85 55 70 71 58 C87 70 82 85 71 100 Z' fill='#5ad490' opacity='.6'/>
<path d='M71 100 C48 95 38 82 44 66 C60 68 65 82 71 100 Z' fill='#5ad490' opacity='.5'/>
<path d='M71 100 C94 95 104 82 98 66 C82 68 77 82 71 100 Z' fill='#5ad490' opacity='.5'/>
<path d='M71 100 C42 105 34 92 38 76 C52 76 60 90 71 100 Z' fill='#5ad490' opacity='.4'/>
<path d='M71 100 C100 105 108 92 104 76 C90 76 82 90 71 100 Z' fill='#5ad490' opacity='.4'/>
<circle cx='71' cy='96' r='6' fill='#8af0b8' opacity='.65'/>
<line x1='71' y1='100' x2='71' y2='58' stroke='#2a9c58' stroke-width='.6' opacity='.3'/>
<circle cx='22' cy='24' r='3' fill='#5ad490' opacity='.3'/><circle cx='120' cy='24' r='3' fill='#5ad490' opacity='.3'/>
<circle cx='22' cy='164' r='3' fill='#5ad490' opacity='.3'/><circle cx='120' cy='164' r='3' fill='#5ad490' opacity='.3'/>
<text x='71' y='130' text-anchor='middle' fill='#5ad490' font-size='7' font-family='sans-serif' font-weight='bold' letter-spacing='2'>JADE TRANQUIL</text>
<text x='71' y='170' text-anchor='middle' fill='#2a9c58' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		"purpose_sovereign":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='80%'><stop stop-color='#160e00'/><stop offset='1' stop-color='#060400'/></radialGradient>
<radialGradient id='b' cx='50%' cy='45%' r='50%'><stop stop-color='#c47a12' stop-opacity='.3'/><stop offset='1' stop-color='#160e00' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#f0c44a' stroke-width='1.5' opacity='.65'/>
<rect x='10' y='10' width='122' height='166' rx='4' fill='none' stroke='#8a5e10' stroke-width='.75' opacity='.35'/>
<path d='M40 96 L40 72 L55 84 L71 62 L87 84 L102 72 L102 96 Z' fill='#f0c44a' opacity='.8'/>
<path d='M36 96 L106 96 L106 102 L36 102 Z' fill='#f0c44a' opacity='.75'/>
<circle cx='71' cy='66' r='4' fill='#fff' opacity='.7'/>
<circle cx='44' cy='76' r='3' fill='#ff8888' opacity='.7'/>
<circle cx='98' cy='76' r='3' fill='#8888ff' opacity='.7'/>
<line x1='36' y1='108' x2='106' y2='108' stroke='#f0c44a' stroke-width='.8' opacity='.5'/>
<rect x='15' y='15' width='8' height='8' fill='#f0c44a' opacity='.4'/><rect x='119' y='15' width='8' height='8' fill='#f0c44a' opacity='.4'/>
<rect x='15' y='163' width='8' height='8' fill='#f0c44a' opacity='.4'/><rect x='119' y='163' width='8' height='8' fill='#f0c44a' opacity='.4'/>
<text x='71' y='128' text-anchor='middle' fill='#f0c44a' font-size='7' font-family='sans-serif' font-weight='bold' letter-spacing='2'>SOVEREIGN SEAL</text>
<text x='71' y='170' text-anchor='middle' fill='#a87a20' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		# ── Legendary sleeves ─────────────────────────────────────────────────
		"dawn_unity":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='80%'><stop stop-color='#0e0a1a'/><stop offset='1' stop-color='#020104'/></radialGradient>
<radialGradient id='b' cx='50%' cy='50%' r='45%'><stop stop-color='#fff' stop-opacity='.08'/><stop offset='1' stop-color='#0e0a1a' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#fff' stroke-width='1.2' opacity='.28'/>
<path d='M71 78 L71 46 A32 32 0 0 1 103 78 Z' fill='#b58af5' opacity='.75'/>
<path d='M71 78 L103 78 A32 32 0 0 1 71 110 Z' fill='#ff7c3a' opacity='.75'/>
<path d='M71 78 L71 110 A32 32 0 0 1 39 78 Z' fill='#f0c44a' opacity='.75'/>
<path d='M71 78 L39 78 A32 32 0 0 1 71 46 Z' fill='#4dd9e8' opacity='.75'/>
<circle cx='71' cy='78' r='12' fill='#0e0a1a'/><circle cx='71' cy='78' r='10' fill='none' stroke='#fff' stroke-width='1.2' opacity='.6'/>
<circle cx='71' cy='78' r='4' fill='#fff' opacity='.7'/>
<circle cx='71' cy='78' r='32' fill='none' stroke='#fff' stroke-width='.8' opacity='.28'/>
<circle cx='22' cy='25' r='3' fill='#b58af5' opacity='.5'/><circle cx='120' cy='25' r='3' fill='#ff7c3a' opacity='.5'/>
<circle cx='22' cy='164' r='3' fill='#4dd9e8' opacity='.5'/><circle cx='120' cy='164' r='3' fill='#f0c44a' opacity='.5'/>
<text x='71' y='128' text-anchor='middle' fill='#fff' font-size='7' font-family='sans-serif' font-weight='bold' letter-spacing='2'>UNITY OF DAWN</text>
<text x='71' y='170' text-anchor='middle' fill='#aaa' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		"sponsor":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='80%'><stop stop-color='#0a0a0a'/><stop offset='1' stop-color='#000'/></radialGradient>
<radialGradient id='b' cx='50%' cy='50%' r='45%'><stop stop-color='#888' stop-opacity='.15'/><stop offset='1' stop-color='#0a0a0a' stop-opacity='0'/></radialGradient>
</defs>
<rect width='142' height='186' rx='9' fill='url(#a)'/><rect width='142' height='186' rx='9' fill='url(#b)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#888' stroke-width='1.5' opacity='.5'/>
<rect x='9' y='9' width='124' height='168' rx='5' fill='none' stroke='#555' stroke-width='.75' opacity='.35'/>
<ellipse cx='71' cy='78' rx='28' ry='18' fill='none' stroke='#888' stroke-width='1.2' opacity='.6'/>
<ellipse cx='71' cy='78' rx='12' ry='12' fill='#333' stroke='#666' stroke-width='.8' opacity='.8'/>
<circle cx='71' cy='78' r='5' fill='#888' opacity='.6'/><circle cx='74' cy='75' r='2' fill='#ccc' opacity='.5'/>
<line x1='71' y1='56' x2='71' y2='44' stroke='#888' stroke-width='.8' opacity='.4'/>
<line x1='71' y1='100' x2='71' y2='112' stroke='#888' stroke-width='.8' opacity='.4'/>
<line x1='39' y1='78' x2='27' y2='78' stroke='#888' stroke-width='.8' opacity='.4'/>
<line x1='103' y1='78' x2='115' y2='78' stroke='#888' stroke-width='.8' opacity='.4'/>
<rect x='15' y='15' width='6' height='6' fill='#666' opacity='.4'/><rect x='121' y='15' width='6' height='6' fill='#666' opacity='.4'/>
<rect x='15' y='165' width='6' height='6' fill='#666' opacity='.4'/><rect x='121' y='165' width='6' height='6' fill='#666' opacity='.4'/>
<text x='71' y='128' text-anchor='middle' fill='#888' font-size='7' font-family='sans-serif' font-weight='bold' letter-spacing='2'>THE SPONSOR</text>
<text x='71' y='170' text-anchor='middle' fill='#555' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""
		_:  # Universal / no class — original teal star design
			return """<svg xmlns='http://www.w3.org/2000/svg' width='142' height='186'>
<defs><radialGradient id='g' cx='50%' cy='50%' r='80%'><stop stop-color='#2e8496'/><stop offset='1' stop-color='#081b2b'/></radialGradient></defs>
<rect width='142' height='186' rx='9' fill='url(#g)'/>
<rect x='5' y='5' width='132' height='176' rx='7' fill='none' stroke='#e7c96b' stroke-width='1.5' opacity='.6'/>
<circle cx='71' cy='80' r='38' fill='none' stroke='#e7c96b' stroke-width='2' opacity='.5'/>
<path d='M71 48 L77 66 L96 66 L81 78 L86 96 L71 84 L56 96 L61 78 L46 66 L65 66 Z' fill='#e7c96b' opacity='.88'/>
<text x='71' y='136' text-anchor='middle' fill='#a8dce6' font-size='7.5' font-family='sans-serif' font-weight='bold' letter-spacing='2'>UNIVERSAL</text>
<text x='71' y='170' text-anchor='middle' fill='#e7c96b' font-size='6.5' font-family='sans-serif' letter-spacing='1' opacity='.7'>WALKING FREE CCG</text>
</svg>"""

func _art_svg() -> String:
	var seed_value: int = absi(str(data.get("name", "card")).hash())
	var hue1: float = float(seed_value % 360)
	var hue2: float = fmod(hue1 + 75.0, 360.0)
	var c1: String = Color.from_hsv(hue1 / 360.0, 0.72, 0.66).to_html(false)
	var c2: String = Color.from_hsv(hue2 / 360.0, 0.68, 0.32).to_html(false)
	var icon: String = str(data.get("icon", "star"))
	var shape: String = "<path d='M120 26 L137 61 L176 67 L148 95 L155 134 L120 115 L85 134 L92 95 L64 67 L103 61 Z' fill='#f5df91'/>"
	if icon == "shield": shape = "<path d='M120 22 L171 41 V78 C171 109 150 132 120 142 C90 132 69 109 69 78 V41 Z' fill='#bde9ff' stroke='#ffffff' stroke-width='5'/>"
	elif icon == "flame": shape = "<path d='M124 18 C155 51 93 65 137 91 C152 100 154 124 120 142 C74 126 82 87 102 70 C118 56 105 39 124 18 Z' fill='#ffd56a'/><path d='M120 76 C137 94 127 107 115 126 C97 109 102 91 120 76 Z' fill='#ff6b3d'/>"
	elif icon == "hands": shape = "<path d='M46 91 C70 68 88 67 111 88 L129 104 L112 122 L89 103 C78 95 68 102 58 112 Z' fill='#f5d1b5'/><path d='M194 91 C170 68 152 67 129 88 L111 104 L128 122 L151 103 C162 95 172 102 182 112 Z' fill='#e8b992'/><circle cx='120' cy='58' r='29' fill='#ffe3a8'/><path d='M120 37 C108 20 82 37 88 58 C94 76 120 89 120 89 C120 89 146 76 152 58 C158 37 132 20 120 37 Z' fill='#ff7e88'/>"
	elif icon == "road": shape = "<path d='M93 150 L111 66 L129 66 L148 150 Z' fill='#dad6c7'/><path d='M119 138 L121 116 M119 101 L121 82' stroke='#fff7b0' stroke-width='5'/><circle cx='120' cy='48' r='24' fill='#ffe489'/><path d='M30 150 L86 66 L105 150 Z M210 150 L154 66 L135 150 Z' fill='#163b38'/></svg>"
	return """<svg xmlns='http://www.w3.org/2000/svg' width='240' height='150'>
	<defs><linearGradient id='g' x2='1' y2='1'><stop stop-color='#%s'/><stop offset='1' stop-color='#%s'/></linearGradient></defs>
	<rect width='240' height='150' rx='12' fill='url(#g)'/><circle cx='34' cy='28' r='48' fill='#ffffff' opacity='.08'/><circle cx='206' cy='125' r='62' fill='#000000' opacity='.13'/>%s
	</svg>""" % [c1, c2, shape]

static func premium_text(parent: Control, value: String, rect: Rect2, font_px: int, wrap_text: bool = false) -> Label:
	var l := Label.new()
	l.text = value
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", maxi(5, mini(font_px, int(rect.size.y * (0.85 if not wrap_text else 0.30)))))
	l.add_theme_color_override("font_color", Color("fff3dc"))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap_text:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.max_lines_visible = 3
	parent.add_child(l)
	l.position = rect.position
	l.size = rect.size
	l.position = rect.position + (rect.size - l.size) * 0.5
	return l

static func premium_face(parent: Control, cd: Dictionary, extent: Vector2, texture: Texture2D) -> void:
	var legendary: bool = str(cd.get("rarity", "")) == "Legendary"
	if parent is Panel:
		parent.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var bg := TextureRect.new()
	bg.texture = load("res://assets/cards/premium_uniform/legendary.png" if legendary else "res://assets/cards/premium_uniform/platinum.png") as Texture2D
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)
	bg.position = Vector2.ZERO
	bg.size = extent
	var portrait := TextureRect.new()
	portrait.texture = texture
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var window := Panel.new()
	window.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	window.clip_contents = true
	window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(window)
	window.position = extent * Vector2(0.075, 0.232)
	window.size = extent * Vector2(0.85, 0.366)
	parent.move_child(window, bg.get_index())
	window.add_child(portrait)
	apply_rarity_foil(portrait, "Legendary" if legendary else "Signature Platinum")
	portrait.position = Vector2.ZERO
	portrait.size = window.size
	premium_text(parent, str(cd.get("name", "Card")), Rect2(extent * Vector2(0.23, 0.163 if legendary else 0.166), extent * Vector2(0.64, 0.055)), int(extent.x * 0.061))
	premium_text(parent, fmt_int(cd.get("cost", 0)), Rect2(extent * Vector2(0.059 if legendary else 0.068, 0.177 if legendary else 0.175), extent * Vector2(0.12, 0.068)), int(extent.x * 0.095))
	var kind: String = "AMULET" if bool(cd.get("is_amulet", false)) else ("SPELL" if bool(cd.get("is_spell", false)) else "FOLLOWER")
	premium_text(parent, kind, Rect2(extent * Vector2(0.34, 0.602 if legendary else 0.599), extent * Vector2(0.32, 0.046)), int(extent.x * 0.045))
	if kind == "FOLLOWER":
		premium_text(parent, "⚔ " + fmt_int(cd.get("attack", 0)), Rect2(extent * Vector2(0.10, 0.594 if legendary else 0.591), extent * Vector2(0.23, 0.060)), int(extent.x * 0.078))
		premium_text(parent, "♥ " + fmt_int(cd.get("health", 0)), Rect2(extent * Vector2(0.68, 0.594 if legendary else 0.591), extent * Vector2(0.22, 0.060)), int(extent.x * 0.078))
	var ability: String = ""
	for field in ["effect", "description", "display_text", "text"]:
		var candidate = cd.get(field, "")
		if candidate != null and not str(candidate).strip_edges().is_empty():
			ability = str(candidate).strip_edges()
			break
	for prefix in ["Signature Platinum", "Legendary"]:
		if ability.to_lower().begins_with(prefix.to_lower()):
			ability = ability.substr(prefix.length()).lstrip(" :—–-\t")
			break
	premium_text(parent, ability, Rect2(extent * Vector2(0.12, 0.685), extent * Vector2(0.76, 0.13)), int(extent.x * 0.044), true)


# Menu slots use the same visible-body normalization as battle CardView.
static func premium_slot_face(parent: Control, cd: Dictionary, extent: Vector2, texture: Texture2D) -> void:
	var face_extent := extent
	var face := Panel.new()
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(face)
	face.position = Vector2.ZERO
	face.size = face_extent
	# A collection / pack slot uses the same one-piece frame as a live card.
	parent.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	face.clip_contents = true
	premium_face(face, cd, face_extent, texture)
