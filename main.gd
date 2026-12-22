extends Control

const _LeaderView := preload("res://leader_view.gd")

const STARTING_HEALTH := 30
const BATTLE_BARK_HEALTH_THRESHOLD := 7
const BATTLE_BARK_COOLDOWN := 8.0
const BATTLE_BARK_PLAY_CHANCE := 0.4
const MAX_BOARD := 5

func follower_count(board: Array) -> int:
	var count: int = 0
	for entry in board:
		if entry is Dictionary and not bool(entry.get("is_amulet", false)):
			count += 1
	return count

# Followers use the five-slot limit; amulets have a separate field row and
# spells never occupy a follower slot. Use the same rule for both sides.
func _card_fits_board(unit: Dictionary, board: Array) -> bool:
	return bool(unit.get("is_spell", false)) or bool(unit.get("is_amulet", false)) or follower_count(board) < MAX_BOARD

const MAX_MANA := 12
const MAX_HAND := 8
const TURN_TIME_SECONDS := 75.0
const SLACKING_WARNING_SECONDS := 30.0
const URGENT_WARNING_SECONDS := 10.0
# Practice mode: a much longer per-turn clock so nobody feels rushed while
# reading cards, but still bounded so a match can't sit open forever.
const PRACTICE_TURN_TIME_SECONDS := 200.0

var player_health := STARTING_HEALTH
var enemy_health := STARTING_HEALTH
var player_mana := 0
var player_max_mana := 0
var enemy_mana := 0
var enemy_max_mana := 0
var turn_number := 0
var game_over := false
var busy := false
var _active_amulet_tooltip: Control = null   # tap-to-reveal tooltip on field amulets
var _near_win_barked := false                # fire near_win bark only once per match
var _tactical_journal: Array[Dictionary] = []
var _chronicle_layer: CanvasLayer
var _chronicle_filter := "ALL"
var _chronicle_rows: VBoxContainer
var _chronicle_filters: HBoxContainer
var _tactical_panel: Panel
var _tactical_scroll: ScrollContainer
var selected_attacker := -1
var selected_evolution_cost: int = 0
var attack_drag_line: Line2D = null
var _drag_attack_pending := false  # true only while a drag-initiated attack is resolving
var attack_drag_attacker_idx: int = -1
var player_evolutions_used: Array[bool] = [false, false, false, false]
var enemy_evolutions_used: Array[bool] = [false, false, false, false]

var player_deck: Array = []
var enemy_deck: Array = []
var player_hand: Array = []
var enemy_hand: Array = []
var player_board: Array = []
var enemy_board: Array = []
var player_relapse: Array = []
var enemy_relapse: Array = []
var phoenix_pending_player := false
var phoenix_pending_enemy := false
var phoenix_journey_player: Dictionary = {}
var phoenix_journey_enemy: Dictionary = {}
var phoenix_tier_player := 1
var phoenix_tier_enemy := 1

var player_sleeve_id: String = ""
var _player_deck_count_label: Label
var _manual_draw_button: Button
var _manual_draw_pending := false
var _manual_draw_animating := false
var player_hand_area: Control
var player_board_area: Control
var enemy_board_area: Control
var player_amulet_area: Control
var enemy_amulet_area: Control
var enemy_hand_area: Control
var player_health_label: Label
var enemy_health_label: Label
var mana_label: Label
var turn_label: Label
var class_progress_labels: Array[Label] = []
var class_progress_status: Array[Label] = []
var class_progress_previous: Array = []
var class_progress_notice: Label
var class_progress_notice_id := 0
var hand_count_label: Label
var evolution_count_label: Label
var status_label: Label
var end_turn_button: Button
var overlay: ColorRect
var game_over_layer: ColorRect
var card_detail_panel: Panel
var player_leader: Button
var enemy_leader: Button
var selected_class := "Serenity"
var enemy_class := "Courage"
var story_mode_battle := false
var story_stage_id := 0
# The Trials: a repeatable PvE gauntlet (menu.gd's show_trials/launch_trial_battle).
# trial_tier is 1-3 for a class leader's escalating gauntlet, or 4 for the
# bonus boss encounter, The Sponsor, whose deck deliberately breaks normal
# deck-building rules (see build_sponsor_trial_deck).
var trial_mode_battle := false
var trial_tier := 0
# Practice: your own saved deck vs. a legal AI deck, generous turn clock,
# no rewards/challenge progress -- purely for trying decks and reading cards.
var practice_mode := false
# Victory/defeat banner+sparkles layer built by _play_victory_sequence(); kept
# as a field (not a local) so show_game_over() can force-free it early if the
# result screen fires while the sequence is still mid-animation.
var finish_layer: Control = null
# _play_victory_sequence's is_instance_valid(finish_layer) checks looked like a
# cutoff, but queue_free() only marks a node for deletion at the END of the
# current frame -- the node stays "valid" for the rest of that frame. If
# show_game_over ran mid-sequence, the coroutine could pass its very next
# is_instance_valid check (still true for one more frame) and add one more
# banner/sparkle/backdrop node to a layer that's about to be destroyed anyway,
# which is exactly the kind of one-frame-late add that reads as the victory
# cinematic (its own "VICTORY" banner) briefly bleeding into/behind the
# result screen's own title and amulet row on a slower device or frame hitch.
# An explicit token invalidates immediately, with no dependency on Godot's
# node-deletion timing.
var victory_sequence_token: int = 0
# Reward lines (e.g. "+75 Gold", "+1 Pack") earned by the win that's about to
# be shown on the result screen. Populated by check_winner() -- which is
# where award_pending_challenge/record_recovery_challenge_win/
# award_pending_trial actually run -- and consumed by _finish_match() when it
# builds the game-over screen further down the coroutine chain.
var pending_match_rewards: Array = []
# Beginner-friendly practice AI: it still plays a legal deck, but it doesn't
# optimize its mana curve, doesn't attack with everything, and evolves less
# often, so new players have real room to experiment without getting run over.
const PRACTICE_MISPLAY_CHANCE := 0.35
const PRACTICE_SKIP_ATTACK_CHANCE := 0.4
const PRACTICE_SKIP_EVOLVE_CHANCE := 0.6
var class_overlay: ColorRect
var evolution_buttons: Array[Button] = []
var evolution_drag_cost: int = 0
var evolution_drag_start := Vector2.ZERO
var evolution_dragging := false
var evolution_drag_orb: Button = null
const EVOLUTION_DRAG_THRESHOLD := 10.0
var pp_pips: Array = []  # Array of Panel nodes, round gem style
var music_player: AudioStreamPlayer
var music_player_alt: AudioStreamPlayer
var music_using_alt := false
var sfx_player: AudioStreamPlayer
var sfx_pool: Array[AudioStreamPlayer] = []
var ambience_player: AudioStreamPlayer
var voice_player: AudioStreamPlayer
var signature_voice_played: Dictionary = {}
# Battle barks: short in-character lines each leader speaks during a live
# match (not story mode) so the table feels like two people in a room
# together, not two silent decks. last_bark_at is a single shared cooldown
# across both leaders so they never talk over each other; the low-health
# flags are one-shot per match so a leader only reacts to falling below the
# threshold once, not on every subsequent hit while already low.
var last_bark_at: float = -999.0
var _awakening_bark_times: Dictionary = {}
var _awakening_voice_queue: Array[String] = []
var _awakening_voice_busy := false
var _voice_last_variant: Dictionary = {}
var _voice_last_path := ""
var _awakening_signature_busy := false
var _awakening_board: ColorRect
var player_low_health_barked := false
var enemy_low_health_barked := false
var current_music := ""
var turn_time_left: float = TURN_TIME_SECONDS
var player_turn_active := false
var slacking_warning_shown := false
var urgent_warning_shown := false
var turn_timer_bar: ProgressBar
var turn_timer_label: Label
var slacking_popup: Panel
var second_chance_overlay: ColorRect
var second_chance_selected: Array[int] = []
var player_momentum := 0
var enemy_momentum := 0
var momentum_used_this_turn := false
var player_p_step_count := 0
var enemy_p_step_count := 0
var player_p_next_discount := 0
var enemy_p_next_discount := 0
var player_bonus_pp := 0
var enemy_bonus_pp := 0
var player_architect_active := false
var enemy_architect_active := false
var player_rally_active := false
var enemy_rally_active := false
var player_followers_entered := 0
var enemy_followers_entered := 0
var player_unbreakable_called := false
var enemy_unbreakable_called := false
var player_max_defense := STARTING_HEALTH
var enemy_max_defense := STARTING_HEALTH
var player_courage_destroyed := 0
var enemy_courage_destroyed := 0
var player_courage_entered := 0
var enemy_courage_entered := 0
var player_progress_counters := 0
var enemy_progress_counters := 0
var player_daily_progress_three_triggered := false
var enemy_daily_progress_three_triggered := false
var player_life_rebuilt := false
var enemy_life_rebuilt := false
var player_purpose_evolves := 0
var enemy_purpose_evolves := 0
var player_pending_temp_pp := 0
var enemy_pending_temp_pp := 0
var player_walking_free_active := false
var enemy_walking_free_active := false
var player_courage_recovery_milestone := false
var enemy_courage_recovery_milestone := false
var player_courage_recovery_evolved := false
var enemy_courage_recovery_evolved := false
var player_hope_recovery_milestone := false
var enemy_hope_recovery_milestone := false
var player_hope_recovery_evolved := false
var enemy_hope_recovery_evolved := false
var player_attacked_this_turn := false
var enemy_attacked_this_turn := false
var player_signature_attack_spoken: Dictionary = {}
var enemy_signature_attack_spoken: Dictionary = {}
var player_goes_first := true
var momentum_button: Button
var momentum_label: Label
var hotseat_mode := false
var active_player_number := 1
var hotseat_second_chance_stage := 0
var hotseat_p1_class := "Hope"
var hotseat_p2_class := "Courage"
var online_mode := false
var online_role := ""
var online_seed := 1
var developer_meta_deck := false
var player_deck_mode := "custom"
var enemy_deck_mode := "custom"
var player_custom_deck_ids: Array = []  # set from battle_setup.cfg when mode=="custom"
var enemy_custom_deck_ids: Array = []
var _shake_tween: Tween = null          # screen-shake tween; killed before starting a new one
var online_waiting_for_initial := false
var online_match_started := false
var online_applying_state := false
var online_mulligan_complete := false
## ── Online sync watchdog ──────────────────────────────────────────────────
var _online_status_label: Label = null     # lightweight HUD label (top-centre)
var _sync_wait_elapsed: float = 0.0        # seconds spent waiting for battle_begin
var _sync_failure_shown: bool = false       # prevent duplicate failure overlays
var _online_last_applied_seq: int = 0      # stale-snapshot guard (incoming _sync_seq)
var _online_send_seq: int = 0              # outgoing snapshot counter
const _SYNC_TIMEOUT_SECS: float = 30.0     # seconds before showing the recovery panel
var training_mode := false
var training_class := "Hope"
var card_test_mode := false
var test_card_id := ""
var training_panel: Panel
var training_objective_label: Label
var training_prompt_label: Label
var training_resource_label: Label
var training_objective_index := 0
var training_resource_value := 0
var training_attacked_this_turn := false
var training_played_follower := false
var training_healed := false
var training_recovered := false
var training_played_skill := false
var training_spent_resource := false
var training_destroyed_enemy := false
var training_survived_combat := false
var training_progress_trigger_count := 0
# ── TUTORIAL MODE ─────────────────────────────────────────────────────────────
# Separate from training_mode (class-specific post-tutorial).
# tutorial_lesson  1-6 map to the six battle-based Academy lessons.
# tutorial_step    tracks progress within the current lesson.
var tutorial_mode := false
var tutorial_lesson := 0
var tutorial_step := 0
var _tutorial_complete_called := false
var tutorial_overlay: Panel
var tutorial_instruction_label: Label
var tutorial_heading_label: Label
# ──────────────────────────────────────────────────────────────────────────────
var battle_setup_loaded := false
var battlefield_background: TextureRect
var _battle_class_shade: ColorRect
var _battle_atmosphere: TextureRect
var _immersion_clock: float = 0.0
var _immersion_started: int = 0
var _immersion_banner: Control
var _immersion_last_turn: String = ""

func safe_set_text(node: Object, value: String) -> void:
	if node != null and is_instance_valid(node) and "text" in node:
		node.set("text", value)


func is_mobile_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")

func ui_font(value: int) -> int:
	return int(round(float(value) * (1.18 if is_mobile_device() else 1.0)))

func safe_set_disabled(node: Object, value: bool) -> void:
	if node != null and is_instance_valid(node) and "disabled" in node:
		node.set("disabled", value)

# Guards every add_child call that happens after an await, where the parent
# (often `self`, the whole match scene) can have been freed in the meantime
# by the player backing out to the main menu or starting a new match while a
# damage popup / speech bubble / victory-banner coroutine was still mid-flight.
# Without this guard those calls crash with "Cannot call method 'add_child'
# on a previously freed instance"; with it, the leftover cosmetic effect is
# just silently dropped instead. Returns true if the child was actually added.
func safe_add_child(parent: Object, child: Node) -> bool:
	if parent == null or not is_instance_valid(parent) or child == null:
		if child != null and is_instance_valid(child):
			child.queue_free()
		return false
	parent.add_child(child)
	return true

var spell_choice_result: int = -1

var display_layout = preload("res://display_layout.gd").new()

func _ready() -> void:
	display_layout.attach(self)
	AudioManager.stop_music(0.35)
	load_battle_setup()
	build_ui()
	setup_audio()
	set_battle_music("battle_early_v2")
	call_deferred("play_class_battle_ambience")
	call_deferred("play_leader_voice")
	if not NetworkManager.game_message.is_connected(_on_online_game_message):
		NetworkManager.game_message.connect(_on_online_game_message)
	if not NetworkManager.disconnected_from_service.is_connected(_on_online_disconnected):
		NetworkManager.disconnected_from_service.connect(_on_online_disconnected)
	if online_mode:
		_build_online_status_hud()
		if online_role == "host":
			start_online_host_match()
		else:
			online_waiting_for_initial = true
			safe_set_text(status_label,"Connected — waiting for the host to deal the match...")
			_update_online_status("Waiting for host…")
			refresh_ui()
		NetworkManager.complete_battle_handoff()
	elif hotseat_mode:
		selected_class = hotseat_p1_class
		enemy_class = hotseat_p2_class
		start_game()
	elif training_mode:
		start_game()
		call_deferred("show_class_training_panel")
	elif tutorial_mode:
		start_game()
		call_deferred("_build_tutorial_overlay")
	else:
		if battle_setup_loaded:
			start_game()
		else:
			show_class_selection()
	set_process(true)

func load_battle_setup() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(NetworkManager.scoped_state_path("battle_setup")) == OK:
		battle_setup_loaded = true
		var mode := str(cfg.get_value("battle", "mode", "ai"))
		var player_ids: Variant = cfg.get_value("battle","player_card_ids",[])
		var enemy_ids: Variant = cfg.get_value("battle","enemy_card_ids",[])
		player_custom_deck_ids = player_ids if player_ids is Array else []
		enemy_custom_deck_ids = enemy_ids if enemy_ids is Array else []
		if mode == "card_test" and not AccessManager.role_at_least(AccessManager.ROLE_TESTER):
			mode = "practice"
		hotseat_mode = mode == "hotseat"
		online_mode = mode == "online"
		training_mode = mode == "training"
		card_test_mode = mode == "card_test"
		hotseat_p1_class = str(cfg.get_value("battle", "p1_class", "Hope"))
		hotseat_p2_class = str(cfg.get_value("battle", "p2_class", "Courage"))
		developer_meta_deck = bool(cfg.get_value("battle", "developer_meta", false))
		if online_mode:
			story_mode_battle = false
			trial_mode_battle = false
			practice_mode = false
			online_role = str(cfg.get_value("battle","role","join"))
			selected_class = str(cfg.get_value("battle","your_class","Hope"))
			enemy_class = str(cfg.get_value("battle","opponent_class","Courage"))
			online_seed = int(cfg.get_value("battle","seed",1))
			player_deck_mode = str(cfg.get_value("battle","your_deck_mode","custom"))
			enemy_deck_mode = str(cfg.get_value("battle","opponent_deck_mode","custom"))
		elif mode == "training":
			story_mode_battle = false
			trial_mode_battle = false
			practice_mode = false
			training_class = str(cfg.get_value("training", "class", "Hope"))
			selected_class = training_class
			enemy_class = str(cfg.get_value("battle", "opponent_class", "Courage"))
			player_deck_mode = "prebuilt"
			enemy_deck_mode = "prebuilt"
		elif mode == "tutorial":
			tutorial_mode = true
			tutorial_lesson = int(cfg.get_value("tutorial", "lesson", 1))
			selected_class = str(cfg.get_value("tutorial", "player_class", "Hope"))
			enemy_class = "Courage"
			player_deck_mode = "prebuilt"
			enemy_deck_mode = "prebuilt"
			story_mode_battle = false
			trial_mode_battle = false
			practice_mode = false
		elif mode == "story":
			story_mode_battle = true
			trial_mode_battle = false
			practice_mode = false
			story_stage_id = int(cfg.get_value("battle","story_stage_id",0))
			selected_class = str(cfg.get_value("battle","your_class","Hope"))
			enemy_class = str(cfg.get_value("battle","opponent_class","Courage"))
			player_deck_mode = str(cfg.get_value("battle","your_deck_mode","custom"))
			enemy_deck_mode = str(cfg.get_value("battle","opponent_deck_mode","prebuilt"))
		elif mode == "trial":
			story_mode_battle = false
			trial_mode_battle = true
			practice_mode = false
			trial_tier = int(cfg.get_value("battle","trial_tier",1))
			selected_class = str(cfg.get_value("battle","your_class","Hope"))
			enemy_class = str(cfg.get_value("battle","opponent_class","Courage"))
			player_deck_mode = str(cfg.get_value("battle","your_deck_mode","custom"))
			enemy_deck_mode = str(cfg.get_value("battle","opponent_deck_mode","prebuilt"))
			player_custom_deck_ids = Array(cfg.get_value("battle","player_card_ids",[]))
		elif mode == "practice":
			story_mode_battle = false
			trial_mode_battle = false
			practice_mode = true
			selected_class = str(cfg.get_value("battle","your_class","Hope"))
			enemy_class = str(cfg.get_value("battle","opponent_class","Courage"))
			player_deck_mode = str(cfg.get_value("battle","your_deck_mode","custom"))
			enemy_deck_mode = str(cfg.get_value("battle","opponent_deck_mode","prebuilt"))
		elif mode == "card_test":
			story_mode_battle = false
			trial_mode_battle = false
			practice_mode = true
			test_card_id = str(cfg.get_value("battle", "test_card_id", "")).strip_edges().to_lower()
			_lab_deck_size = clampi(int(cfg.get_value("battle", "lab_deck_size", 6)),1,36)
			selected_class = str(cfg.get_value("battle", "your_class", "Hope"))
			enemy_class = str(cfg.get_value("battle", "opponent_class", "Courage"))
			player_deck_mode = "prebuilt"
			enemy_deck_mode = "prebuilt"
			
			
		else:
				story_mode_battle = false
				trial_mode_battle = false
				practice_mode = false
				selected_class = str(cfg.get_value("battle","your_class",selected_class))
				enemy_class = str(cfg.get_value("battle","opponent_class",enemy_class))
				player_deck_mode = str(cfg.get_value("battle","your_deck_mode","custom"))
				enemy_deck_mode = str(cfg.get_value("battle","opponent_deck_mode","custom"))
			
	else:
		battle_setup_loaded = false
		hotseat_mode = false
		online_mode = false
	# Read the player's equipped sleeve from the save profile.
	var _scfg := ConfigFile.new()
	if _scfg.load(NetworkManager.profile_path()) == OK:
		player_sleeve_id = str(_scfg.get_value("cosmetics", "equipped_sleeve", ""))
		if player_sleeve_id == "sponsor" and not bool(_scfg.get_value("trials", "sponsor_sleeve_unlocked", false)):
			player_sleeve_id = ""

func _process(delta: float) -> void:
	_immersion_atmosphere_tick(delta)
	# ── Online sync watchdog (runs regardless of player_turn_active) ────────
	# After both players confirm mulligan we wait for the host to emit
	# battle_begin.  If it never arrives (e.g. because battle_begin_sent was
	# stale from a previous match, or the insert failed), we show a recovery
	# panel instead of freezing silently forever.
	if online_mode and online_mulligan_complete and not online_match_started and not _sync_failure_shown:
		_sync_wait_elapsed += delta
		if _sync_wait_elapsed >= _SYNC_TIMEOUT_SECS:
			_sync_failure_shown = true
			_show_sync_failure_panel("The match could not start.\n\nBoth players confirmed their opening hands, but the turn-start signal was not received within %d seconds.\n\nThis is usually caused by a brief network hiccup — return to the lobby and try again.\nYour progress and cards are safe." % int(_SYNC_TIMEOUT_SECS))
	if not player_turn_active or game_over or is_instance_valid(class_overlay) or overlay.visible:
		return
	if _manual_draw_animating:
		return
	if busy and not _manual_draw_pending:
		return
	if card_test_mode or tutorial_mode: return
	turn_time_left = maxf(0.0, turn_time_left - delta)
	if _manual_draw_pending and turn_time_left <= 10.0:
		_claim_turn_draw()
		return
	update_turn_timer_ui()
	if not practice_mode and turn_time_left <= SLACKING_WARNING_SECONDS and not slacking_warning_shown:
		slacking_warning_shown = true
		show_slacking_animation("SITTING ON YOUR STEPS?", "Time to take the next one.", false)
	if not practice_mode and turn_time_left <= URGENT_WARNING_SECONDS and not urgent_warning_shown:
		urgent_warning_shown = true
		show_slacking_animation("DON'T STALL YOUR RECOVERY!", "10 seconds left", true)
	if turn_time_left <= 0.0:
		player_turn_active = false
		safe_set_text(status_label, "Time expired — your turn ended automatically.")
		end_player_turn()

func card(name: String, cost: int, attack: int, health: int, faction: String, rarity: String = "Bronze", ability: String = "", amount: int = 0, display_text: String = "", icon: String = "star", id: String = "") -> Dictionary:
	var is_amulet := ability.begins_with("s_amulet_") or ability in ["daily_progress", "life_rebuilt", "sanctuary_serenity", "standing_ground", "second_chances", "hope_trail"]
	var is_spell := ability.begins_with("s_spell_") or ability in ["second_chance", "strategic_collapse", "calm_after_storm", "p_sacrifice", "p_invest", "p_step", "p_day", "absolute_surrender"]
	var result := {"name": name, "cost": cost, "attack": attack, "health": health, "max_health": health, "faction": faction, "rarity": rarity, "ability": ability, "amount": amount, "display_text": display_text, "icon": icon, "set_name": "Journey's Dawn", "set_code": "JD", "can_attack": false, "is_amulet": is_amulet, "is_spell": is_spell}
	# A handful of battle-only cards (finishers, tokens, and tutorial cards) are
	# not part of the collectible catalog in data/cards.json, so the name-based
	# art hydration in card_view.gd can't find them and they fell back to the
	# recycled 16-image placeholder pool. Giving them an explicit id here lets
	# them resolve their own unique artwork in assets/cards/full/ directly.
	if not id.is_empty():
		result["id"] = id
	return result

func build_class_cards(faction_name: String) -> Array:
	# Journey's Dawn Reforged: each class now has a real curve, engines,
	# interaction, recovery tools, and a class-defining payoff.
	if faction_name == "Serenity":
		return [
			card("Quiet Observer",1,1,2,faction_name,"Bronze","s_exhaust",0,"On Play: Exhaust the strongest enemy follower.","star","JD-031"),
			card("Stillwater Acolyte",2,2,2,faction_name,"Bronze","s_spellgrow",0,"Whenever you play a spell, gain +1 Attack.","star","JD-032"),
			card("Deep Breath",2,0,0,faction_name,"Bronze","s_spell_bounce_small",0,"Return the strongest enemy follower costing 2 PP or less to hand.","star","JD-033"),
			card("Patient Listener",2,1,3,faction_name,"Bronze","draw",1,"On Play: Draw a card.","star","JD-034"),
			card("Peacekeeper",3,2,4,faction_name,"Bronze","guard",0,"Protector.","star","JD-035"),
			card("Moment of Peace",3,0,0,faction_name,"Silver","s_spell_exhaust2",0,"Exhaust the two strongest enemy followers.","star","JD-036"),
			card("Reflective Pool",3,0,0,faction_name,"Silver","s_amulet_pool",0,"At the end of your turn, reduce the strongest enemy follower’s Attack by 1.","star","JD-037"),
			card("Tranquil Shieldbearer",4,3,5,faction_name,"Silver","guard",0,"Protector.","star","JD-038"),
			card("Measured Response",4,0,0,faction_name,"Gold","s_spell_transform",0,"Transform the strongest enemy follower into a 1/1 Newcomer.","star","JD-039"),
			card("Keeper of Balance",4,3,5,faction_name,"Gold","s_discount",0,"On Play: Reduce the cost of spells and amulets in your hand by 1.","star","JD-040"),
			card("Tide of Acceptance",5,0,0,faction_name,"Gold","s_spell_reduceall",0,"Reduce all enemy followers’ Attack by 2. Exhaust the strongest enemy follower.","star","JD-041"),
			card("Voice of Reassurance",4,0,0,faction_name,"Epic","s_spell_draw",0,"Draw 2 cards. Reduce the cost of spells and amulets in your hand by 1.","star","JD-042"),
			card("Sanctuary Elder",6,4,7,faction_name,"Epic","s_elder",0,"On Play: Exhaust all enemy followers. If you have fewer than 15 Discipline, take 3 leader damage.","star","JD-043"),
			card("The Arbiter",7,6,8,faction_name,"Legendary","s_arbiter",0,"On Play: Transform all enemy followers into 1/1 Newcomers. Discipline (15): Exhaust all enemy followers. Discipline (25): Banish all enemy amulets. Discipline (40): For the rest of the match, enemy followers lose their abilities when they enter play.","star","JD-044"),
			card("Sovereign of Silence",8,8,8,faction_name,"Platinum","s_sovereign",0,"Evolve for free. On Play: Exhaust all enemy followers and reduce the cost of spells and amulets in hand by 2. If played before 15 Discipline, for the rest of the match whenever you play a follower, take 3 leader damage and your opponent draws a card. Discipline (15): For the rest of the match, whenever your opponent plays a follower, deal 2 damage to their leader. Discipline (25): Your first spell and first amulet each turn cost 0 PP. Discipline (50): At the end of your turn, banish all enemy followers and amulets.","star","JD-045"),
			card("Pause and Breathe",1,0,0,faction_name,"Bronze","s_spell_reduce",0,"Reduce the strongest enemy follower’s Attack by 1.","star","JD-097"),
			card("Quiet Boundary",2,0,0,faction_name,"Silver","s_amulet_boundary",0,"Countdown (2): At the end of your turn, Exhaust the strongest eligible enemy follower. Only one Quiet Boundary activates per turn. Destroy this amulet when Countdown reaches 0.","star","JD-098"),
			card("Let Go",4,0,0,faction_name,"Gold","s_spell_bounce",0,"Return the strongest enemy follower to hand.","star","JD-099"),
			card("Respond, Don’t React",3,0,0,faction_name,"Gold","s_spell_tax",0,"Enemy followers cost 1 additional PP during your opponent’s next turn.","star","JD-100"),
			card("Still Waters",5,0,0,faction_name,"Epic","s_spell_exhaustall",0,"Exhaust all enemy followers. Draw a card.","star","JD-101"),
			card("Acceptance",5,0,0,faction_name,"Epic","s_spell_silenceall",0,"Silence all enemy followers.","star","JD-102"),
			card("Peace in the Storm",5,0,0,faction_name,"Epic","s_amulet_storm",0,"At the end of your turn, reduce all enemy followers’ Attack by 1.","star","JD-103"),
			card("Release Control",7,0,0,faction_name,"Epic","s_spell_banish",0,"Banish the two strongest enemy followers. If you have fewer than 15 Discipline, take 4 leader damage.","star","JD-104"),
			card("The Stillness",8,8,10,faction_name,"Legendary","s_stillness",0,"On Play: Exhaust all enemy followers. Cannot be attacked. Discipline (15): Enemy followers enter play with -2 Attack. Discipline (25): Enemy followers cannot attack your leader. Discipline (40): At the end of your turn, banish all exhausted enemy followers.","star","JD-124"),
			card("Silent Horizon",6,0,0,faction_name,"Epic","s_spell_transform2",0,"Transform the two strongest enemy followers into 1/1 Newcomers.","star","JD-134"),
			card("Sanctuary of Serenity",2,0,0,faction_name,"Gold","s_amulet_sanctuary",0,"Whenever Discipline activates, reduce a random enemy follower’s Attack by 1. Discipline (15): Give a random allied follower +0/+1. Discipline (25): At the end of your turn, Exhaust the strongest enemy follower. Discipline (40): Enemy followers enter play with -2 Attack.","star","JD-136"),
			card("Gentle Breath",2,0,0,faction_name,"Silver","s_spell_silence",0,"Silence the strongest enemy follower.","star","JD-143"),
			card("Peaceful Harbor",4,0,0,faction_name,"Gold","s_amulet_harbor",0,"At the end of your turn, give a random allied follower +0/+1 and draw a card if you have 15 Discipline.","star","JD-147"),
			card("The Ascendant",5,4,6,faction_name,"Legendary","s_ascendant",0,"On Play: Draw 2 spells from your deck. Whenever you play a spell, gain +1/+1. Discipline (15): On Play, reduce the cost of spells and amulets in hand by 2. Discipline (25): Repeat the first spell you play each turn. Discipline (40): For the rest of the match, whenever you play a spell or amulet, restore 1 PP.","star","JD-149"),
			card("Quiet Resolve",2,1,3,faction_name,"Bronze","guard",0,"Protector.","star","JD-174"),
			card("Soft Breath",1,0,0,faction_name,"Bronze","s_spell_exhaust",0,"Exhaust the strongest enemy follower.","star","JD-175"),
			card("Grounded Presence",3,2,3,faction_name,"Bronze","s_silence_small",0,"On Play: Silence the strongest enemy follower with 2 or less Attack.","star","JD-176"),
			card("Open Hands",3,2,3,faction_name,"Silver","s_discount",0,"On Play: Reduce the cost of spells and amulets in hand by 1.","star","JD-177"),
			card("Grounded Stance",4,3,4,faction_name,"Silver","s_exhaust",0,"On Play: Exhaust the strongest enemy follower.","star","JD-178"),
			card("Pause and Listen",1,0,0,faction_name,"Bronze","s_spell_silence_small",0,"Silence the strongest enemy follower with 1 or less Attack.","star","JD-203"),
			card("Breath of Calm",2,0,0,faction_name,"Bronze","s_spell_reduce2",0,"Reduce the strongest enemy follower’s Attack by 2.","star","JD-204"),
			card("Centered",3,2,4,faction_name,"Bronze","guard",0,"Protector.","star","JD-205"),
			card("Tranquil Step",2,2,2,faction_name,"Bronze","s_exhaust",0,"On Play: Exhaust the strongest enemy follower.","star","JD-206"),
			card("At Peace",3,0,0,faction_name,"Silver","s_spell_drawone",0,"Draw a card. Exhaust the strongest enemy follower.","star","JD-207"),
			card("Let It Go",3,0,0,faction_name,"Silver","s_spell_silence",0,"Silence the strongest enemy follower.","star","JD-208"),
			card("Serenity Now",4,0,0,faction_name,"Silver","s_amulet_pool",0,"At the end of your turn, reduce the strongest enemy follower’s Attack by 1.","star","JD-209"),
			card("Absolute Surrender",8,0,0,faction_name,"Epic","absolute_surrender",4,"Destroy all enemy followers. Restore 4 defense and draw 2 cards.","star","JD-ABSOLUTE"),
			card("Calm After the Storm",8,0,0,faction_name,"Epic","calm_after_storm",0,"Destroy all followers. Restore 6 defense. If 5 or more followers were destroyed, draw 2 cards.","star","JD-123")]
	if faction_name == "Courage":
		return [
			card("Spark Runner",1,2,1,faction_name,"Bronze","charge",0,"Charge.","flame"),
			card("Defiant Voice",1,1,2,faction_name,"Bronze","damage_enemy",1,"On Play: Deal 1 to the enemy leader.","flame"),
			card("Fearbreaker",2,3,1,faction_name,"Bronze","rush",0,"Rush.","flame"),
			card("Stand Tall",2,2,3,faction_name,"Bronze","self_damage_draw",1,"On Play: Take 1 damage, then draw a card.","hands"),
			card("Forward Vanguard",3,4,2,faction_name,"Bronze","charge",0,"Charge.","road"),
			card("Fight Through It",3,3,3,faction_name,"Silver","buff_all_attack",1,"On Play: Give your other followers +1 Attack this turn.","flame"),
			card("Chainbreaker",4,5,3,faction_name,"Silver","rush",0,"Rush.","flame"),
			card("Never Quit",4,4,4,faction_name,"Silver","survive_buff",1,"After surviving combat, gain +1/+1.","shield"),
			card("Courage Unbroken",2,0,0,faction_name,"Gold","standing_ground",1,"Amulet — stays on the board and has no Attack or Defense. It cannot be attacked or damaged, and can only be removed by effects that specifically target an Amulet. Whenever you attack the enemy leader directly, gain Progress. At 3 Progress, allies gain permanent +1 Attack; at 6 transform into Unbreakable Resolve.","flame","JD-211"),
			card("Face Your Fear",5,5,4,faction_name,"Gold","damage_unit",5,"On Play: Deal 5 to the strongest enemy follower.","flame"),
			card("Rallying Flame",5,4,5,faction_name,"Gold","buff_all",1,"On Play: Give all other allies +1/+1.","flame"),
			card("Heart of the Charge",6,6,5,faction_name,"Gold","charge",0,"Charge.","flame"),
			card("Last Stand",4,3,5,faction_name,"Legendary","low_health_power",0,"On Play: If your leader has 10 or less defense, gain +3/+3 and Charge.","star"),
			card("Controlled Burn",7,6,6,faction_name,"Legendary","damage_all",5,"On Play: Deal 5 to every other follower.","flame"),
			card("Rise Together",7,5,6,faction_name,"Legendary","rise_together",0,"Protector. Arrival: If 3 Courage followers have entered play this match, evolve this for free. When this evolves, give every Courage follower remaining in your deck +1/+1.","star"),
			card("Relentless Drive",6,6,4,faction_name,"Epic","charge_storm",0,"Charge. Storm. Cuts through every follower on the field.","flame","jd-132"),
			card("Battle Hardened",5,5,5,faction_name,"Epic","buff_all",1,"On Play: Give all allied followers +1/+1.","flame","jd-133"),
			card("Rally the Free",8,5,7,faction_name,"Platinum","rally_the_free",0,"Signature Platinum: Evolve for free. On Play: Summon three 2/2 Courage Volunteers with Rush. If 10 allied followers have entered play this match, give your leader the following effect for the rest of the match: At the end of each of your turns, give all allied followers +1/+1. At 25, give all allied followers Protector until your next turn. At 40, give all allied followers +2/+2 and Storm.","star"),
			card("The Unbreakable",8,7,7,faction_name,"Legendary","unbreakable",0,"On Play: If fewer than 10 allied followers have entered play this match, reduce your leader maximum defense to 15. Summon two 1/1 Courage Newcomers. After 10 allied followers enter play: Cannot be damaged or destroyed by attacks. After 25: Summon from your deck for free, once per game. After 40: Cannot be affected by spells or other followers’ effects. End of Turn: Give all other allied followers +1/+1.","shield","JD-212"),
			card("Phoenix Rising",1,1,1,faction_name,"Legendary","phoenix_rising",0,"Last Words: rises immediately at +1/+1. Evolves on the 3rd, 6th, and 9th rise (+2/+2). 9th rise: 3 damage to all. Falls forever after 9 lives.","star","jd-125")]
	if faction_name == "Purpose":
		return [
			card("First Step",1,1,2,faction_name,"Bronze","draw",0,"On Play: Draw a card.","road","jd-046"),
			card("Daily Reflection",1,0,3,faction_name,"Bronze","p_legacy_ramp",0,"Legacy: Gain 1 Ramp.","road","jd-047"),
			card("Purpose Apprentice",2,2,2,faction_name,"Bronze","p_apprentice",0,"On Play: Gain +1/+1 if you have gained bonus maximum PP this match.","road","jd-048"),
			card("Milestone Seeker",2,2,3,faction_name,"Bronze","",0,"","road","jd-049"),
			card("Recovery Journal",3,2,4,faction_name,"Bronze","draw",0,"On Play: Draw a card.","road","jd-050"),
			card("Sponsor's Guidance",2,2,3,faction_name,"Silver","p_guidance",0,"On Play: Give another allied follower +1/+1. Legacy: Restore 1 PP.","road","jd-051"),
			card("Small Steps",2,2,2,faction_name,"Silver","p_small",0,"On Play: Draw a card. Restore 1 PP.","road","jd-052"),
			card("Masterwork Design",4,4,4,faction_name,"Silver","buff_all",1,"On Play: Give all other allied followers +1/+1.","road","jd-053"),
			card("Bridge Builder",5,5,6,faction_name,"Gold","p_bridge",0,"On Play: Gain 1 maximum PP. Legacy: Restore 2 PP.","road","jd-055"),
			card("Grand Design",6,5,7,faction_name,"Gold","buff_all",2,"On Play: Give all other allied followers +2/+2.","road","jd-056"),
			card("Finding Purpose",6,4,6,faction_name,"Epic","p_finding",0,"On Play: Gain 1 maximum PP and draw a card. Legacy: Reduce all Purpose followers in your hand by 1.","road","jd-057"),
			card("Architect of Tomorrow",7,6,9,faction_name,"Epic","p_tomorrow",0,"On Play: Gain 1 maximum PP and activate another allied follower’s Legacy without destroying it. Legacy: Draw 2 cards.","road","jd-058"),
			card("Sacrifice for Progress",2,0,0,faction_name,"Bronze","p_sacrifice",0,"Discard the lowest-cost card in your hand, or deck if your hand is empty. Gain 1 maximum PP if a card was discarded.","road","jd-105"),
			card("Written Intention",2,2,3,faction_name,"Silver","p_written",0,"On Play: Draw a card and reduce the highest-cost follower in your hand by 1.","road","jd-106"),
			card("Follow Through",3,3,4,faction_name,"Gold","p_follow",0,"At the start of your next turn, gain +2/+2 and draw a card. Once only.","road","jd-107"),
			card("Clear Direction",4,3,5,faction_name,"Gold","p_clear",0,"On Play: Draw 2 cards. Reduce the highest-cost follower in your hand by 2.","road","jd-108"),
			card("Step Forward",3,0,0,faction_name,"Epic","p_step",0,"Gain 1 maximum PP (twice per match), draw a card. Restore 2 PP if you previously gained bonus maximum PP.","road","jd-109"),
			card("Sponsor's Lesson",3,3,4,faction_name,"Epic","p_lesson",0,"Whenever you gain bonus maximum PP, restore 2 leader defense and draw a card. Legacy: Restore 2 PP.","road","jd-110"),
			card("Purpose Discovered",5,3,5,faction_name,"Epic","p_discovered",0,"Whenever another allied Legacy activates, gain +1/+1. Legacy: Reduce all Purpose followers in your hand by 1.","road","jd-111"),
			card("One More Day",5,0,0,faction_name,"Epic","p_day",0,"Return up to two followers from your Relapse Zone to your deck. Draw two cards. Reduce the next follower you play by 2.","road","jd-112"),
			card("Steady Architect",4,3,6,faction_name,"Silver","guard",0,"Protector. Legacy: Draw a card.","road","jd-126"),
			card("Visionary Planner",5,4,6,faction_name,"Gold","p_planner",0,"On Play: Gain 1 maximum PP and draw 2 cards.","road","jd-127"),
			card("Purpose Eternal",9,9,10,faction_name,"Epic","charge_storm",0,"Storm. Breakthrough. Costs 1 less for each bonus maximum PP gained this match, up to 4.","road","jd-129"),
			card("Structured Plan",4,3,5,faction_name,"Gold","p_structured",0,"On Play: Reduce all Purpose followers in your hand by 1. Legacy: Draw a card.","road","jd-137"),
			card("Blueprint Carrier",2,2,2,faction_name,"Bronze","p_legacy_ramp",0,"Legacy: Gain 1 Ramp.","road","jd-166"),
			card("Step Taker",1,1,2,faction_name,"Bronze","p_legacy_draw",0,"Legacy: Draw a card.","road","jd-167"),
			card("Goal Setter",3,3,3,faction_name,"Bronze","p_reduce1",0,"On Play: Reduce the highest-cost follower in your hand by 1.","road","jd-168"),
			card("Intentional Move",3,3,2,faction_name,"Silver","p_reduce2",0,"On Play: Reduce the highest-cost follower in your hand by 2.","road","jd-169"),
			card("Map the Path",4,2,4,faction_name,"Silver","p_draw2",0,"On Play: Draw 2 cards.","road","jd-170"),
			card("Small Investment",1,0,0,faction_name,"Bronze","p_invest",0,"Draw a card and reduce its cost by 1.","road","jd-196"),
			card("Action Plan",2,2,3,faction_name,"Bronze","",0,"","road","jd-197"),
			card("Accountability Partner",2,1,3,faction_name,"Bronze","guard",0,"Protector.","road","jd-198"),
			card("Work the Steps",3,3,4,faction_name,"Bronze","",0,"","road","jd-199"),
			card("Vision Keeper",3,2,3,faction_name,"Silver","p_vision",0,"Whenever you gain bonus maximum PP, gain +1/+1.","road","jd-200"),
			card("Steady Progress",4,3,3,faction_name,"Silver","p_legacy_ramp",0,"Legacy: Gain 1 maximum PP.","road","jd-201"),
			card("Built to Last",3,3,2,faction_name,"Silver","p_built",0,"Legacy: Give another allied follower +2/+2.","road","jd-202"),
			card("Daily Progress",2,0,0,faction_name,"Gold","daily_progress",1,"Amulet — stays on the board and has no Attack or Defense. It cannot be attacked or damaged, and can only be removed by effects that specifically target an Amulet. End a turn with 0 PP to gain Progress. At 3 Progress gain +1 maximum PP; at 6 transform into A Life Rebuilt.","road"),
			card("The Architect",9,7,9,faction_name,"Legendary","architect",0,"On Play: Activate the Legacy abilities of all other allied followers without destroying them. While in hand: Whenever you gain maximum PP, reduce this card’s cost by 1. Legacy: Give your leader a non-stackable effect for the rest of the match: Whenever an allied follower’s Legacy activates, restore 1 PP.","hands","jd-128"),
			card("Worldshaper",7,8,8,faction_name,"Legendary","progress_power",0,"On Play: Gain 1 maximum PP and gain +1/+1 for each bonus maximum PP earned this match. Whenever you gain maximum PP while in play, gain +2/+2. Legacy: Restore 3 PP and draw 2 cards.","hands"),
			card("Turning Point",3,2,4,faction_name,"Legendary","turning_point",0,"On Play: Draw 2 cards and gain 1 maximum PP. If your leader has less defense than the enemy leader, restore 2 PP. Legacy: Reduce the cost of the highest-cost Purpose follower in your hand by 2.","road","jd-138"),
			card("Strategic Collapse",8,0,0,faction_name,"Epic","strategic_collapse",0,"Spell — Choose One: Deal 5 damage to all enemy followers, or return all enemy followers with 5 or less Attack to their owner's hand. Draw a card.","star"),
			card("Walking Free",6,6,8,faction_name,"Platinum","walking_free",0,"SIGNATURE PLATINUM — Evolve for free. Give Purpose followers remaining in your deck +2/+2, recover 3 PP, draw 2, and grant a sequencing leader effect.","star")
		]
	return [
		card("Dawnwing Messenger",1,1,2,"Hope","Bronze","draw",1,"On Play: Draw a card.","road"),
		card("Kindled Promise",1,1,2,"Hope","Bronze","heal_leader_draw",1,"On Play: Restore 1 defense and draw a card.","star","JD-002"),
		card("Helping Hand",2,2,2,"Hope","Bronze","heal_buff",1,"On Play: Restore 1 defense and give another ally +0/+1.","star","JD-003"),
		card("Open Horizon",2,2,2,"Hope","Bronze","final_draw",1,"Final Breath: Draw a card.","road"),
		card("Beacon Keeper",3,1,3,"Hope","Bronze","renew_growth",1,"On Play: Restore 1 defense. Whenever Renewal activates, gain +1/+1.","star","JD-005"),
		card("Encouraging Words",3,2,3,"Hope","Silver","heal_draw",2,"On Play: Restore 2 defense and draw a card.","star","JD-006"),
		card("Dreamward Keeper",4,2,4,"Hope","Silver","guard_heal_buff",0,"Guard. Whenever Renewal activates, gain +1/+1.","star","JD-007"),
		card("Returned Wanderer",4,4,4,"Hope","Silver","final_draw",2,"Final Breath: Draw 2 cards.","road"),
		card("Promise of Tomorrow",5,4,6,"Hope","Gold","revive_discount",0,"On Play: Recover the most recent allied follower from the Relapse Zone to your hand. It costs 2 less this turn.","star"),
		card("The Comeback Trail",3,0,0,"Hope","Gold","hope_trail",0,"Whenever Renewal activates, give all allied followers +0/+1. Renewal (5): Also give them +1 Attack. Renewal (10): Restore 1 PP on your first healing activation each turn. Renewal (20): Give your weakest allied follower an additional +1/+1.","star","JD-131"),
		card("Light Beyond Night",5,5,5,"Hope","Gold","heal_all",2,"On Play: Restore 2 defense to your leader and all allies.","star"),
		card("Guardian Angel",6,4,8,"Hope","Gold","guard_protect",0,"Guard. The first allied follower destroyed is saved at 1 defense.","shield"),
		card("Renewed Faith",4,3,5,"Hope","Legendary","revive_buff",2,"On Play: Recover a follower; it gains +2/+2.","star"),
		card("Never Forgotten",7,6,9,"Hope","Legendary","revive",0,"On Play: Recover your most recent allied follower.","hands"),
		card("New Beginning",6,4,6,"Hope","Legendary","hope_rebirth",0,"Cannot be banished. On Play: Restore 3 defense. Legacy: Rise immediately when destroyed. First rise: 5/7 and restore 2 defense. Second rise: 6/8 and restore 3 defense. Third rise: Win the match.","star","JD-014"),
		card("Clean Slate",7,0,0,"Hope","Epic","second_chance",0,"Spell: Transform the 3 enemy followers with the highest Attack into Newcomers (1/1). Restore 3 defense.","hands"),
		card("Healing Grace",5,4,6,"Hope","Epic","heal_draw",4,"On Play: Restore 4 defense and draw a card.","star","jd-135"),
		card("The Eternal Light",9,9,9,"Hope","Legendary","hope_eternal",0,"On Play: Restore 3 defense. Whenever Renewal activates, gain +1/+1. Renewal (10): Immune to combat damage. Renewal (20): Immune to all damage. Renewal (30): Unaffected by enemy card effects except stat modifications.","star","JD-015"),
		card("The Believer",6,5,7,"Hope","Legendary","hope_believer",0,"On Play: Restore 2 defense three times. Whenever Renewal activates, deal 2 damage to a random enemy follower. Renewal (10): On Play, reduce all Hope cards in hand by 2 PP. Renewal (20): Deal 3 damage to all enemies instead. Renewal (30): Grant your leader this damage effect for the rest of the match. Does not stack.","star","JD-148"),
		card("Lyra, Voice of Dawn",4,4,5,"Hope","Platinum","dawn_sequence",0,"On Play: Grant your leader the Dawn Sequence for the rest of the match. Does not stack. First heal: All allied followers gain +2/+2. Second heal: Deal 2 damage to all enemy followers. Third heal: Summon a 3/3 Newcomer with Protector. Repeat. If played on your sixth turn or later, evolve for free.","star","JD-210")]

func build_universal_cards() -> Array:
	return [_sl_card("road"),
		card("Newcomer",1,1,2,"Universal","Bronze","sponsor_ready",0,"If you control a Sponsor, gain Guard.","road"),
		card("One Day at a Time",1,1,1,"Universal","Bronze","revive_to_hand",0,"On Play: Return a low-cost follower from your Relapse Zone to your hand.","hands"),
		card("Recovery Journal",2,1,3,"Universal","Bronze","draw",1,"On Play: Draw a card.","hands"),
		card("Home Group",2,2,3,"Universal","Silver","heal_draw",1,"On Play: Restore 1 defense and draw a card.","flame"),
		card("Step Study",3,2,4,"Universal","Silver","draw_reduce",1,"On Play: Draw, then reduce the highest-cost card in hand by 1.","road"),
		card("Back on Track",3,3,3,"Universal","Silver","revive_to_hand",0,"On Play: Return a follower from your Relapse Zone to your hand.","road"),
		card("Service Work",4,3,5,"Universal","Gold","buff_all",1,"On Play: Give all other allies +1/+1.","hands"),
		card("Recovery Meeting",4,3,6,"Universal","Gold","heal_draw",2,"On Play: Restore 2 defense and draw a card.","hands"),
		card("Fresh Perspective",5,4,6,"Universal","Gold","bounce",0,"On Play: Return the strongest enemy follower to its owner's hand.","star"),
		card("Renewed Resolve",6,5,6,"Universal","Legendary","revive_buff",2,"On Play: Recover a follower; it gains +2/+2.","star","JD-076"),
		card("Rock Bottom",7,4,7,"Universal","Legendary","board_clear_draw",0,"On Play: Send every other follower to the Relapse Zone. Both players draw 2.","flame"),
		card("The Sponsor",10,10,10,"Universal","Platinum","sponsor",0,"On Play: Choose a permanent transcendent path. Free Evolution: Draw 3 cards and restore 5 PP. Protector. Legacy: Summon two 4/4 Sponsees with Protector.","star","jd-080")]

func build_class_deck(faction_name: String) -> Array:
	if faction_name == "Serenity":
		return _wf_balanced_starter(faction_name)
	return _base_class_deck(faction_name)

# Never routes back to the recipe builder: missing recipe cards cannot cause
# an infinite recursion. This also keeps expanded class pools at exactly 40.
func _base_class_deck(faction_name: String) -> Array:
	var pool: Array = build_class_cards(faction_name)
	for neutral_card in build_universal_cards():
		if not neutral_card.is_empty() and str(neutral_card.get("ability", "")) != "sponsor":
			pool.append(neutral_card)
	var result: Array = []
	var counts: Dictionary = {}
	_fill_legal_deck(result, counts, pool)
	if result.size() != 40:
		push_error("Not enough legal cards to assemble a 40-card deck for " + faction_name)
	return result

func build_story_opponent_deck(faction_name: String, stage_id: int) -> Array:
	# Every AI class deck elsewhere in the game is built by build_class_deck,
	# which is fully deterministic -- the same 40 cards, in the same counts,
	# every single time. That's fine for a generic "prebuilt" practice match,
	# but it means every Story Mode opponent of a given class (even distinct
	# named characters across different stages) fielded the exact same list,
	# which read as "it's a set deck they use" instead of a cast of distinct
	# opponents. Seeding a shuffle on the stage id keeps each stage's
	# opponent legal (same rarity copy limits) while giving it its own card
	# mix, so stages don't feel interchangeable even when they share a class.
	var pool: Array = build_class_cards(faction_name)
	for neutral_card in build_universal_cards():
		if str(neutral_card.get("ability", "")) != "sponsor":
			pool.append(neutral_card)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("story_deck_%s_%d" % [faction_name, stage_id])
	var shuffled: Array = pool.duplicate(true)
	for i in range(shuffled.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = shuffled[i]
		shuffled[i] = shuffled[j]
		shuffled[j] = tmp
	var deck: Array = []
	var counts: Dictionary = {}
	_fill_legal_deck(deck, counts, shuffled)
	return deck

func build_trial_deck(faction_name: String, tier: int) -> Array:
	# The Trials: three escalating, fully legal gauntlet decks per leader.
	# Trial 3 is that leader's actual curated best deck (build_class_deck) --
	# deliberately unchanged so it stays "the hardest legal deck you can
	# face." Trials 1-2 draw from the same real card pool but are banded by
	# rarity so they read as genuinely weaker, legal decks rather than
	# reskins of the same 40 cards.
	if tier >= 3:
		return build_class_deck(faction_name)
	var pool: Array = build_class_cards(faction_name)
	for neutral_card in build_universal_cards():
		if str(neutral_card.get("ability", "")) != "sponsor":
			pool.append(neutral_card)
	var rarity_rank := {"Bronze": 0, "Silver": 1, "Gold": 2, "Epic": 3, "Legendary": 4, "Platinum": 5}
	var max_rank := 2 if tier <= 1 else 4
	var banded: Array = []
	for card_data in pool:
		if int(rarity_rank.get(str(card_data.get("rarity", "Bronze")), 0)) <= max_rank:
			banded.append(card_data)
	if banded.is_empty():
		banded = pool.duplicate(true)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("trial_deck_%s_%d" % [faction_name, tier])
	var shuffled: Array = banded.duplicate(true)
	for i in range(shuffled.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = shuffled[i]
		shuffled[i] = shuffled[j]
		shuffled[j] = tmp
	var deck: Array = []
	var counts := {}
	_fill_legal_deck(deck, counts, shuffled)
	if deck.size() < 40:
		_fill_legal_deck(deck, counts, pool)
	return deck

func _fill_legal_deck(deck: Array, counts: Dictionary, source: Array) -> void:
	if source.is_empty():
		return
	var idx := 0
	var guard := 0
	while deck.size() < 40 and guard < source.size() * 10:
		var card_data: Dictionary = source[idx % source.size()]
		idx += 1
		guard += 1
		if card_data.is_empty() or str(card_data.get("name", "")).is_empty():
			continue
		var card_name := str(card_data["name"])
		var rarity := str(card_data.get("rarity", "Bronze"))
		var limit := 1 if rarity in ["Platinum", "Signature Platinum"] else (2 if rarity == "Legendary" else 3)
		var printed_limit: Variant = card_data.get("max_copies", null)
		if printed_limit != null and int(printed_limit) > 0:
			limit = mini(limit, int(printed_limit))
		if int(counts.get(card_name, 0)) < limit:
			deck.append(card_data.duplicate(true))
			counts[card_name] = int(counts.get(card_name, 0)) + 1

func build_sponsor_trial_deck() -> Array:
	# The Sponsor: the bonus boss beyond the three Trials. His deck is the
	# one deliberately illegal exception in the game -- it mixes the best
	# cards from every class (no player deck can do this) and runs 3 copies
	# of The Sponsor himself (normally capped at 1). Every other card still
	# respects its own normal copy limit, so the deck reads as "the best of
	# everything," not one card copy-pasted.
	var sponsor_card := {}
	for neutral_card in build_universal_cards():
		if str(neutral_card.get("ability", "")) == "sponsor":
			sponsor_card = neutral_card
			break
	var deck: Array = []
	var counts := {}
	if not sponsor_card.is_empty():
		for i in range(3):
			deck.append(sponsor_card.duplicate(true))
		counts[str(sponsor_card.get("name", "The Sponsor"))] = 3
	var rarity_rank := {"Bronze": 0, "Silver": 1, "Gold": 2, "Epic": 3, "Legendary": 4, "Platinum": 5}
	var pool: Array = []
	for faction_name in ["Hope", "Courage", "Serenity", "Purpose"]:
		pool.append_array(build_class_cards(faction_name))
	for neutral_card in build_universal_cards():
		if str(neutral_card.get("ability", "")) != "sponsor":
			pool.append(neutral_card)
	pool.sort_custom(func(a, b):
		return int(rarity_rank.get(str(a.get("rarity", "Bronze")), 0)) > int(rarity_rank.get(str(b.get("rarity", "Bronze")), 0))
	)
	_fill_legal_deck(deck, counts, pool)
	return deck

func build_deck_for_mode(faction_name: String, deck_mode: String, player_side := true) -> Array:
	if not player_side and story_mode_battle and deck_mode == "prebuilt":
		return build_story_opponent_deck(faction_name, story_stage_id)
	if not player_side and trial_mode_battle:
		if trial_tier >= 4:
			return build_sponsor_trial_deck()
		return build_trial_deck(faction_name, trial_tier)
	if deck_mode in ["meta", "final_boss"] and not AccessManager.role_at_least(AccessManager.ROLE_OWNER):
		return build_class_deck(faction_name)
	match deck_mode:
		"prebuilt":
			return _wf_balanced_starter(faction_name)
		"meta":
			return build_developer_meta_deck(faction_name)
		"final_boss":
			return build_developer_final_boss_deck()
		"custom":
			var ids := player_custom_deck_ids if player_side else enemy_custom_deck_ids
			if not ids.is_empty():
				var custom := _build_deck_from_id_list(ids)
				if custom.size() == 40:
					return custom
				push_warning("Selected deck could not be resolved to 40 cards.")
				return []
			return build_class_deck(faction_name)
		_:
			return build_class_deck(faction_name)

## Build a full card-dict Array from a list of card IDs (as stored in deck slots).
## Unknown IDs are skipped with a warning; the deck may be shorter than 40 as a result.
func _build_deck_from_id_list(ids: Array) -> Array:
	# Resolve IDs against runtime cards first. Older collectible entries have
	# matching names/classes but no runtime ID; bind only unique exact matches.
	var result: Array = []
	var catalog := {}
	var file := FileAccess.open("res://data/cards.json",FileAccess.READ)
	if file != null:
		var rows: Variant = JSON.parse_string(file.get_as_text())
		if rows is Array:
			for row in rows:
				if row is Dictionary: catalog[str(row.get("id","")).to_upper()] = row
	var pool: Array = []
	for cls in ["Hope","Courage","Serenity","Purpose"]:
		pool.append_array(build_class_cards(cls))
	pool.append_array(build_universal_cards())
	for raw_id in ids:
		var id := str(raw_id)
		var starter_card := _wf_starter_card(id)
		if not starter_card.is_empty():
			result.append(starter_card)
			continue
		var matches: Array = []
		for cd in pool:
			if str(cd.get("id","")).to_upper() == id.to_upper() or str(cd.get("name","")) == id or (id == "Legacy Mason" and str(cd.get("ability","")) == "architect"):
				matches.append(cd)
		if matches.is_empty() and catalog.has(id.to_upper()):
			var entry: Dictionary = catalog[id.to_upper()]
			var cls := str(entry.get("class",""))
			if cls == "Neutral": cls = "Universal"
			for cd in pool:
				if str(cd.get("id","")).is_empty() and str(cd.get("name","")) == str(entry.get("name","")) and str(cd.get("faction","")) == cls:
					matches.append(cd)
		if matches.size() == 1:
			var resolved: Dictionary = matches[0].duplicate(true)
			if catalog.has(id.to_upper()) and str(resolved.get("id","")).is_empty():
				resolved["id"] = id.to_upper()
			result.append(resolved)
		else:
			push_warning("_build_deck_from_id_list: unresolved/ambiguous id %s — skipped" % id)
	return result

func _developer_curve_deck(pool: Array, low_target: int = 14, mid_target: int = 14, high_target: int = 12) -> Array:
	var buckets := {"low": [], "mid": [], "high": []}
	var rarity_score := {"Platinum":100,"Legendary":82,"Epic":66,"Gold":50,"Silver":30,"Bronze":16}
	for card_data in pool:
		var c: Dictionary = card_data.duplicate(true)
		var cost := int(c.get("cost", 0))
		var bucket := "low" if cost <= 3 else ("mid" if cost <= 6 else "high")
		buckets[bucket].append(c)
	for key in buckets.keys():
		buckets[key].sort_custom(func(a: Dictionary, b: Dictionary):
			var sa := int(rarity_score.get(str(a.get("rarity", "Bronze")), 16)) + int(a.get("attack", 0)) + int(a.get("health", 0))
			var sb := int(rarity_score.get(str(b.get("rarity", "Bronze")), 16)) + int(b.get("attack", 0)) + int(b.get("health", 0))
			return sa > sb
		)
	var result: Array = []
	var counts := {}
	var targets := {"low": low_target, "mid": mid_target, "high": high_target}
	for key in ["low", "mid", "high"]:
		var added := 0
		var pass_index := 0
		while added < int(targets[key]) and not buckets[key].is_empty():
			var card_data: Dictionary = buckets[key][pass_index % buckets[key].size()]
			var name := str(card_data.get("name", "Card"))
			var rarity := str(card_data.get("rarity", "Bronze"))
			var limit := 2 if rarity in ["Platinum", "Signature Platinum"] else 3
			if int(counts.get(name, 0)) < limit:
				result.append(card_data.duplicate(true))
				counts[name] = int(counts.get(name, 0)) + 1
				added += 1
			pass_index += 1
			if pass_index > buckets[key].size() * 5:
				break
	var fallback_pool: Array = buckets["low"] + buckets["mid"] + buckets["high"]
	var fallback_index := 0
	while result.size() < 40 and not fallback_pool.is_empty():
		var c: Dictionary = fallback_pool[fallback_index % fallback_pool.size()]
		var n := str(c.get("name", "Card"))
		var r := str(c.get("rarity", "Bronze"))
		var lim := 1 if r == "Platinum" else (2 if r == "Legendary" else 3)
		if int(counts.get(n, 0)) < lim:
			result.append(c.duplicate(true))
			counts[n] = int(counts.get(n, 0)) + 1
		fallback_index += 1
		if fallback_index > fallback_pool.size() * 8:
			break
	return result

func _find_card_by_name(pool: Array, card_name: String) -> Dictionary:
	for card_data in pool:
		if str(card_data.get("name", "")) == card_name:
			return Dictionary(card_data).duplicate(true)
	return {}

func _append_named_cards(deck: Array, pool: Array, names: Array) -> void:
	for name_value in names:
		var found := _find_card_by_name(pool, str(name_value))
		if not found.is_empty() and deck.size() < 40:
			deck.append(found)

func _wf_recipe_deck(recipe: Dictionary) -> Array:
	var deck: Array = []
	for id in recipe:
		var cd := _wf_starter_card(str(id))
		if cd.is_empty():
			push_error("Missing recipe card: " + str(id))
			return []
		for i in range(int(recipe[id])):
			deck.append(cd.duplicate(true))
	return deck

func build_developer_final_boss_deck() -> Array:
	return _wf_recipe_deck(preload("res://wf_starter_recipes.gd").FINAL_BOSS)

func build_developer_meta_deck(faction_name: String) -> Array:
	return _wf_recipe_deck(preload("res://wf_starter_recipes.gd").DEV_RECIPES.get(faction_name, {}))


func prepare_balanced_draw_order(source_deck: Array) -> Array:
	# v0.2.8: Curve-smoothing prevents repeated opening bricks while preserving
	# randomness within low-, mid-, and high-cost groups. The same rule applies
	# to both players and the AI. draw_card() draws from the end of the Array.
	var low: Array = []
	var mid: Array = []
	var high: Array = []
	for card_data in source_deck:
		var cost := int(card_data.get("cost", 0))
		if cost <= 3:
			low.append(card_data.duplicate(true))
		elif cost <= 6:
			mid.append(card_data.duplicate(true))
		else:
			high.append(card_data.duplicate(true))
	low.shuffle()
	mid.shuffle()
	high.shuffle()
	var early: Array = []
	for i in range(mini(4, low.size())):
		early.append(low.pop_back())
	for i in range(mini(3, mid.size())):
		early.append(mid.pop_back())
	for i in range(mini(1, high.size())):
		early.append(high.pop_back())
	var leftovers: Array = []
	leftovers.append_array(low)
	leftovers.append_array(mid)
	leftovers.append_array(high)
	leftovers.shuffle()
	while early.size() < mini(8, source_deck.size()) and not leftovers.is_empty():
		early.append(leftovers.pop_back())
	early.shuffle()
	leftovers.shuffle()
	leftovers.append_array(early)
	return leftovers

func show_class_selection() -> void:
	if is_instance_valid(class_overlay):
		class_overlay.queue_free()

	class_overlay = ColorRect.new()
	class_overlay.color = Color(0.008, 0.014, 0.03, 1.0)
	class_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	class_overlay.z_index = 2000
	add_child(class_overlay)

	var backdrop := TextureRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.texture = load("res://assets/ui/home_bg.png") as Texture2D
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.modulate = Color(0.42, 0.52, 0.68, 0.42)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	class_overlay.add_child(backdrop)

	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.006, 0.012, 0.028, 0.72)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	class_overlay.add_child(shade)

	var header := Panel.new()
	header.position = Vector2(44, 26)
	header.size = Vector2(1192, 104)
	var header_style := StyleBoxFlat.new()
	header_style.bg_color = Color(0.018, 0.033, 0.065, 0.96)
	header_style.border_color = Color(0.95, 0.76, 0.28, 0.9)
	header_style.set_border_width_all(2)
	header_style.set_corner_radius_all(16)
	header_style.shadow_color = Color(0,0,0,0.65)
	header_style.shadow_size = 10
	header.add_theme_stylebox_override("panel", header_style)
	class_overlay.add_child(header)

	var title := Label.new()
	title.text = "CHOOSE YOUR PATH"
	title.position = Vector2(28, 12)
	title.size = Vector2(760, 44)
	title.add_theme_font_size_override("font_size", ui_font(34))
	title.add_theme_color_override("font_color", Color(1.0, 0.84, 0.42))
	header.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Choose a class and receive a complete 40-card starter deck"
	subtitle.position = Vector2(30, 58)
	subtitle.size = Vector2(780, 28)
	subtitle.add_theme_font_size_override("font_size", ui_font(16))
	subtitle.add_theme_color_override("font_color", Color(0.82, 0.90, 1.0))
	header.add_child(subtitle)

	var home := Button.new()
	home.text = "HOME"
	home.position = Vector2(1010, 25)
	home.size = Vector2(150, 54)
	home.focus_mode = Control.FOCUS_NONE
	header.add_child(home)
	home.pressed.connect(func(): class_overlay.queue_free())

	var classes := ["Hope", "Courage", "Serenity", "Purpose"]
	var descriptions := [
		"Healing • Recovery • Card Draw",
		"Fast Attacks • Rush • Pressure",
		"Defense • Control • Protection",
        "Growth • Planning • Finishers"
	]
	var platinum_names := ["Lyra, Voice of Dawn", "Rally the Free", "Inner Peace", "Walking Free"]

	for i in range(4):
		var button := make_class_choice(classes[i], descriptions[i], platinum_names[i])
		button.position = Vector2(48 + i * 298, 154)
		class_overlay.add_child(button)
		var chosen_class: String = classes[i]
		button.pressed.connect(func(): choose_class(chosen_class))

	var footer := Label.new()
	footer.text = "Each deck uses one class plus Neutral cards • 40 cards total • Copy limits enforced"
	footer.position = Vector2(110, 660)
	footer.size = Vector2(1060, 34)
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_theme_font_size_override("font_size", ui_font(15))
	footer.add_theme_color_override("font_color", Color(0.78, 0.86, 0.98))
	class_overlay.add_child(footer)

func make_class_choice(class_name_value: String, description: String, platinum_name: String) -> Button:
	var accent := class_accent_color(class_name_value)
	var button := Button.new()
	button.size = Vector2(274, 480)
	button.text = ""
	button.focus_mode = Control.FOCUS_NONE
	button.pivot_offset = button.size / 2.0
	button.clip_contents = true

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.018, 0.032, 0.062, 0.98)
	normal.border_color = accent.darkened(0.12)
	normal.set_border_width_all(3)
	normal.set_corner_radius_all(18)
	normal.shadow_color = Color(0,0,0,0.75)
	normal.shadow_size = 12
	button.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.03, 0.052, 0.095, 1.0)
	hover.border_color = accent.lightened(0.18)
	hover.shadow_color = Color(accent.r, accent.g, accent.b, 0.45)
	hover.shadow_size = 18
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)

	var art := TextureRect.new()
	art.position = Vector2(27, 14)
	art.size = Vector2(220, 220)
	art.texture = load(leader_art_for(class_name_value)) as Texture2D
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(art)

	var gradient := GradientTexture2D.new()
	gradient.width = 256
	gradient.height = 112
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0,0,0,0), Color(0.01,0.02,0.05,0.96)])
	g.offsets = PackedFloat32Array([0.0, 1.0])
	gradient.gradient = g
	gradient.fill_from = Vector2(0.5, 0.0)
	gradient.fill_to = Vector2(0.5, 1.0)
	var fade := TextureRect.new()
	fade.position = Vector2(27, 164)
	fade.size = Vector2(220, 70)
	fade.texture = gradient
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(fade)

	var class_label := Label.new()
	class_label.text = class_name_value.to_upper()
	class_label.position = Vector2(14, 240)
	class_label.size = Vector2(246, 42)
	class_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_label.add_theme_font_size_override("font_size", ui_font(27))
	class_label.add_theme_color_override("font_color", accent.lightened(0.22))
	class_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	class_label.add_theme_constant_override("shadow_offset_x", 2)
	class_label.add_theme_constant_override("shadow_offset_y", 2)
	class_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(class_label)

	var leader_label := Label.new()
	leader_label.text = leader_name_for(class_name_value)
	leader_label.position = Vector2(14, 282)
	leader_label.size = Vector2(246, 26)
	leader_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	leader_label.add_theme_font_size_override("font_size", ui_font(15))
	leader_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.64))
	leader_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(leader_label)

	var description_label := Label.new()
	description_label.text = description
	description_label.position = Vector2(22, 316)
	description_label.size = Vector2(230, 50)
	description_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	description_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	description_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description_label.add_theme_font_size_override("font_size", ui_font(14))
	description_label.add_theme_color_override("font_color", Color(0.86, 0.91, 1.0))
	description_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(description_label)

	var divider := ColorRect.new()
	divider.position = Vector2(32, 372)
	divider.size = Vector2(210, 2)
	divider.color = Color(accent.r, accent.g, accent.b, 0.55)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(divider)

	var platinum_label := Label.new()
	platinum_label.text = "SIGNATURE PLATINUM\n" + platinum_name
	platinum_label.position = Vector2(16, 384)
	platinum_label.size = Vector2(242, 54)
	platinum_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	platinum_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	platinum_label.add_theme_font_size_override("font_size", ui_font(11))
	platinum_label.add_theme_color_override("font_color", Color(0.92, 0.76, 1.0))
	platinum_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(platinum_label)

	var select_label := Label.new()
	select_label.text = "BEGIN JOURNEY"
	select_label.position = Vector2(48, 442)
	select_label.size = Vector2(178, 30)
	select_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	select_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	select_label.add_theme_font_size_override("font_size", ui_font(15))
	select_label.add_theme_color_override("font_color", Color(1,1,1))
	select_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(select_label)

	button.mouse_entered.connect(func():
		var tween := button.create_tween()
		tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(button, "scale", Vector2(1.025, 1.025), 0.12)
	)
	button.mouse_exited.connect(func():
		var tween := button.create_tween()
		tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(button, "scale", Vector2.ONE, 0.12)
	)
	return button

func class_accent_color(class_name_value: String) -> Color:
	match class_name_value:
		"Serenity": return Color(0.26, 0.78, 0.94)
		"Courage": return Color(1.0, 0.34, 0.20)
		"Purpose": return Color(0.95, 0.68, 0.22)
		"Hope": return Color(0.72, 0.45, 1.0)
		_: return Color(0.55, 0.82, 0.58)

func choose_class(faction_name: String) -> void:
	selected_class = faction_name
	var classes := ["Serenity", "Courage", "Purpose", "Hope"]
	var idx: int = classes.find(faction_name)
	enemy_class = classes[(idx + 1) % classes.size()]
	if is_instance_valid(class_overlay): class_overlay.queue_free()
	start_game()


func setup_audio() -> void:
	var master_index: int = AudioServer.get_bus_index("Master")
	if master_index >= 0:
		AudioServer.set_bus_mute(master_index, false)
		AudioServer.set_bus_volume_db(master_index, 0.0)
	music_player = AudioStreamPlayer.new()
	music_player.volume_db = -1.0
	add_child(music_player)
	music_player_alt = AudioStreamPlayer.new()
	music_player_alt.volume_db = -40.0
	add_child(music_player_alt)
	sfx_player = AudioStreamPlayer.new()
	sfx_player.volume_db = 1.0
	add_child(sfx_player)
	sfx_pool.clear()
	for _i in range(5):
		var pooled := AudioStreamPlayer.new()
		pooled.volume_db = 1.0
		add_child(pooled)
		sfx_pool.append(pooled)
	ambience_player = AudioStreamPlayer.new()
	ambience_player.volume_db = -8.0
	add_child(ambience_player)
	voice_player = AudioStreamPlayer.new()
	voice_player.volume_db = 1.0
	add_child(voice_player)

func play_sfx(sound_name: String) -> void:
	var path := "res://assets/audio/%s.wav" % sound_name
	if not ResourceLoader.exists(path):
		return
	var target: AudioStreamPlayer = sfx_player
	for candidate in sfx_pool:
		if is_instance_valid(candidate) and not candidate.playing:
			target = candidate
			break
	if not is_instance_valid(target):
		return
	target.stream = load(path)
	target.play()

const LARGE_FOLLOWER_ATTACK_THRESHOLD := 5
const LARGE_FOLLOWER_HEALTH_THRESHOLD := 6

func attack_impact_sound(attacker_index: int, target_index: int, player_side: bool) -> String:
	# Leader hits always use the deeper impact layer regardless of attacker size.
	if target_index < 0:
		return "impact_leader_deep"
	var attack_board: Array = player_board if player_side else enemy_board
	var defend_board: Array = enemy_board if player_side else player_board
	var attacker: Dictionary = attack_board[attacker_index] if attacker_index >= 0 and attacker_index < attack_board.size() else {}
	var defender: Dictionary = defend_board[target_index] if target_index >= 0 and target_index < defend_board.size() else {}
	var is_large := int(attacker.get("attack", 0)) >= LARGE_FOLLOWER_ATTACK_THRESHOLD \
		or int(attacker.get("max_health", attacker.get("health", 0))) >= LARGE_FOLLOWER_HEALTH_THRESHOLD \
		or int(defender.get("attack", 0)) >= LARGE_FOLLOWER_ATTACK_THRESHOLD \
		or int(defender.get("max_health", defender.get("health", 0))) >= LARGE_FOLLOWER_HEALTH_THRESHOLD
	return "impact_large_follower" if is_large else "impact_follower_clean"

# Short in-character lines each leader can speak mid-battle. Kept purely
# text+audio (no gameplay effect) so the table feels populated by two people
# instead of two silent decks -- the recovery theme comes through in what
# each leader actually says at each moment (playing a card, landing a hit,
# running low on health, winning, or losing), not just in a rulebook.
const BATTLE_BARKS := {
	"Hope": {
		"play": ["For a brighter tomorrow!", "Rise into the light!"],
		"attack": ["Let the light shine!", "Darkness, be gone!"],
		"low_health": ["There is still hope.", "Even the smallest light can guide us home."],
		"victory": ["The dawn belongs to us all.", "Never stop believing in tomorrow.", "Today, hope prevailed."],
		"defeat": ["The sun will rise again.", "This is not where our story ends.", "Even in defeat, I will carry the light."],
		"damage": ["My light remains.", "Hope cannot be extinguished.", "I must keep going."],
		"near_win": ["Nobody is beyond redemption.", "Tomorrow is another chance to walk free."],
		"emote_hello": ["Welcome, dear traveler.", "May hope follow you."],
		"emote_thanks": ["You have my gratitude."],
		"emote_nice": ["Beautifully played."],
		"emote_taunt": ["I believe in you."],
		"emote_thinking": ["What a wonderful surprise!"],
		"evolution": ["Behold the returning dawn!", "Let every broken soul rise renewed!", "From darkness, we are reborn!"],
		"special": ["Let the healing begin.", "Your story is not over.", "Together, we shall rise again."],
	},
	"Courage": {
		"play":          ["Stepping up. Watch this.", "Fear doesn't get a vote here."],
		"attack":        ["Stand my ground? Not today.", "That's what courage looks like."],
		"low_health":    ["I've faced worse than this.", "Hurt, not broken."],
		"victory":       ["Courage carried the day.", "Told you I wouldn't back down."],
		"defeat":        ["I'll take the hit. I won't take the excuse.", "Down, not out."],
		# ── New ──
		"damage":        ["Gah! You'll pay for that.", "Hit me again. See what happens."],
		"near_win":      ["I can smell the finish line.", "Almost done. Don't blink."],
		"emote_hello":   ["Let's go. I don't back down.", "Ready? Because I am."],
		"emote_thanks":  ["Appreciated. Now let's fight.", "Ha. Thanks."],
		"emote_nice":    ["Now that's a move.", "Respect. Solid play."],
		"emote_taunt":   ["That's your strategy? Really?", "Push harder. You're holding back."],
		"emote_thinking":["Hmm. Give me a second.", "Running it through my head."],
	},
	"Serenity": {
		"intro": ["Serenity brings clarity to even the greatest challenges.", "The world may tremble, but I shall remain still.", "Come. Let us discover what lies beneath the chaos."],
		"turn_start": ["The path becomes clear.", "There is wisdom in patience.", "Everything unfolds in its own time."],
		"attack": ["Be still.", "Let the silence speak.", "Your resistance ends here."],
		"spell": ["From stillness, strength emerges.", "Let the chaos fade.", "Return to balance.", "What you cannot control, release."],
		"evolution": ["I am no longer bound by fear.", "Within the silence lies immeasurable power.", "Witness the strength of true serenity!"],
		"damage": ["I remain grounded.", "Pain is temporary.", "You cannot disturb my peace."],
		"low_health": ["Even now, I will not surrender my peace.", "Breathe. There is still a way.", "The storm will pass."],
		"victory": ["Peace has prevailed.", "True strength requires no anger.", "May you find the serenity you seek."],
		"defeat": ["There is wisdom even in defeat.", "I accept what I cannot change.", "My journey is not yet complete."],
		"emote_hello": ["May peace accompany you."],
		"emote_thanks": ["You have my gratitude."],
		"emote_nice": ["A beautifully considered move."],
		"emote_apology": ["Forgive my misjudgment."],
		"emote_thinking": ["How unexpected."],
		"emote_taunt": ["Show me the strength within you."],
	},
	"Purpose": {
		"play":          ["Every move has a reason behind it.", "Building toward something. Watch."],
		"attack":        ["This is what I'm fighting for.", "Purpose doesn't flinch."],
		"low_health":    ["I know why I'm still standing.", "Too much left to build to quit now."],
		"victory":       ["That's what purpose gets you.", "Built this win, one step at a time."],
		"defeat":        ["This sets back the plan. Not the purpose.", "I'll rebuild from here."],
		# ── New ──
		"damage":        ["An unexpected variable.", "Noted. Adjusting."],
		"near_win":      ["Objective nearly complete.", "The outcome is decided. Almost."],
		"emote_hello":   ["Every move has a reason. Let's begin.", "I won't waste a single turn."],
		"emote_thanks":  ["Noted. Thank you.", "I'll remember that."],
		"emote_nice":    ["Efficient. Well executed.", "Precision. I respect that."],
		"emote_taunt":   ["Your plan has flaws. I see them.", "I'm already three moves ahead."],
		"emote_thinking":["Processing.", "Running the numbers."],
	},
}

const LYRA_BARK_FILES := {
	"play": ["Lyra_08_combat_03.wav", "Lyra_09_combat_04.wav"],
	"attack": ["Lyra_06_combat_01.wav", "Lyra_07_combat_02.wav"],
	"low_health": ["Lyra_19_low_defense_01.wav", "Lyra_20_low_defense_02.wav"],
	"victory": ["Lyra_21_victory_01.wav", "Lyra_22_victory_02.wav", "Lyra_23_victory_03.wav"],
	"defeat": ["Lyra_24_defeat_01.wav", "Lyra_25_defeat_02.wav", "Lyra_26_defeat_03.wav"],
	"damage": ["Lyra_10_damage_01.wav", "Lyra_11_damage_02.wav", "Lyra_12_damage_03.wav"],
	"near_win": ["Lyra_37_special_dialogue_05.wav", "Lyra_38_special_dialogue_06.wav"],
	"emote_hello": ["Lyra_27_emotes_01.wav", "Lyra_32_emotes_06.wav"],
	"emote_thanks": ["Lyra_31_emotes_05.wav"],
	"emote_nice": ["Lyra_28_emotes_02.wav"],
	"emote_taunt": ["Lyra_29_emotes_03.wav"],
	"emote_thinking": ["Lyra_30_emotes_04.wav"],
	"evolution": ["Lyra_13_evolution_01.wav", "Lyra_14_evolution_02.wav", "Lyra_15_evolution_03.wav"],
	"special": ["Lyra_16_special_abilities_01.wav", "Lyra_17_special_abilities_02.wav", "Lyra_18_special_abilities_03.wav"],
}
const LYRA_VOICE_DIR := "res://assets/audio/voices/lyra/"
const AURELIA_VOICE_DIR := "res://assets/audio/voices/aurelia/"
var _aurelia_voice_rng := RandomNumberGenerator.new()

func battle_bark_voice_folder(faction: String) -> String:
	return faction.to_lower()

# Fires a leader's line for the given moment (play/attack/low_health/victory/
# defeat): shows a speech bubble over their portrait and, if a matching
# pre-recorded clip exists, plays it through the shared voice_player. Never
# awaited by callers -- it runs alongside the battle instead of pausing it,
# the same way a quip should never block the game waiting for it to finish.
func play_battle_bark(leader: Control, faction: String, category: String, player_side: bool, force: bool = false) -> bool:
	if not is_instance_valid(leader) or not BATTLE_BARKS.has(faction):
		return false
	var lines: Array = BATTLE_BARKS[faction].get(category, [])
	if lines.is_empty():
		return false
	var result_line := category in ["victory", "defeat"]
	if game_over and not result_line: return false
	if not is_instance_valid(voice_player): return false
	if not result_line and (voice_player.playing or _awakening_signature_busy or not _awakening_voice_queue.is_empty()): return false
	var now := Time.get_ticks_msec() / 1000.0
	if not force and now - float(_awakening_bark_times.get(player_side, -999.0)) < BATTLE_BARK_COOLDOWN: return false
	if faction == "Serenity" and not force and now - last_bark_at < 3.0: return false
	if category == "play" and randf() > BATTLE_BARK_PLAY_CHANCE: return false
	# Manual Serenity emotes bypass the ordinary eight-second cadence, but
	# not the audio busy gate or a short anti-spam interval.
	if faction == "Serenity" and category.begins_with("emote_") and now - last_bark_at < 2.5: return false
	var key := faction + ":" + category
	var candidates: Array[int] = []
	var paths: Dictionary = {}
	for i in range(lines.size()):
		var path := "res://assets/audio/voices/battle/%s/%s_%d.wav" % [battle_bark_voice_folder(faction), category, i + 1]
		if faction == "Hope" and LYRA_BARK_FILES.has(category):
			var files: Array = LYRA_BARK_FILES[category]
			if i >= files.size(): continue
			path = LYRA_VOICE_DIR + str(files[i])
		if faction == "Serenity":
			path = AURELIA_VOICE_DIR + "%s_%02d.wav" % [category, i + 1]
		if ResourceLoader.exists(path) and (faction == "Serenity" or path != _voice_last_path):
			candidates.append(i)
			paths[i] = path
	if candidates.is_empty(): return false
	var previous := int(_voice_last_variant.get(key, -1))
	if candidates.size() > 1: candidates.erase(previous)
	var variant: int = candidates[_aurelia_voice_rng.randi_range(0, candidates.size() - 1)] if faction == "Serenity" else candidates.pick_random()
	var selected_path: String = paths[variant]
	_voice_last_variant[key] = variant
	last_bark_at = now
	_awakening_bark_times[player_side] = now
	if result_line:
		_awakening_voice_queue.clear()
		voice_player.stop()
	else:
		leader_speech_bubble(leader, str(lines[variant]), class_accent_color(faction))
	_awakening_queue_voice(selected_path, result_line)
	return true

func _awakening_queue_voice(path: String, important: bool = false) -> void:
	if not ResourceLoader.exists(path): return
	if important:
		_awakening_voice_queue.push_front(path)
	elif _awakening_voice_queue.size() < 3:
		_awakening_voice_queue.append(path)
	if not _awakening_voice_busy:
		_awakening_drain_voice()

func _awakening_drain_voice() -> void:
	_awakening_voice_busy = true
	while not _awakening_voice_queue.is_empty() and is_instance_valid(voice_player):
		if voice_player.playing or _awakening_signature_busy:
			await get_tree().process_frame
			continue
		var path: String = _awakening_voice_queue.pop_front()
		voice_player.stream = load(path)
		_voice_last_path = path
		voice_player.play()
	_awakening_voice_busy = false

# A wider, word-wrapped cousin of leader_emote() for actual spoken lines
# instead of single glyphs -- same pop-in/drift-up/fade choreography so it
# reads as part of the same visual language, just sized for a sentence.
func leader_speech_bubble(leader: Control, text: String, accent: Color) -> void:
	if not is_instance_valid(leader):
		return
	var bubble_width := 220.0
	var bubble_height := 64.0
	var bubble := Panel.new()
	bubble.size = Vector2(bubble_width, bubble_height)
	var bubble_style := StyleBoxFlat.new()
	bubble_style.bg_color = Color(0.03, 0.045, 0.08, 0.94)
	bubble_style.border_color = accent
	bubble_style.set_border_width_all(2)
	bubble_style.set_corner_radius_all(12)
	bubble_style.shadow_color = Color(0, 0, 0, 0.5)
	bubble_style.shadow_size = 6
	bubble.add_theme_stylebox_override("panel", bubble_style)
	bubble.z_index = 400
	bubble.pivot_offset = Vector2(bubble_width * 0.5, bubble_height * 0.5)
	bubble.scale = Vector2(0.3, 0.3)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.position = Vector2(leader.position.x - bubble_width - 12 if leader.position.x > 640 else leader.position.x + leader.size.x + 12, 65)
	if not safe_add_child(self, bubble): return
	var line := Label.new()
	line.text = text
	line.position = Vector2(10, 6)
	line.size = Vector2(bubble_width - 20, bubble_height - 12)
	line.add_theme_font_size_override("font_size", ui_font(13))
	line.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bubble.add_child(line)
	var pop := create_tween()
	pop.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(bubble, "scale", Vector2(1.05, 1.05), 0.16)
	pop.tween_property(bubble, "scale", Vector2(1.0, 1.0), 0.10)
	await get_tree().create_timer(2.6).timeout
	if not is_instance_valid(bubble):
		return
	var fade := create_tween()
	fade.tween_property(bubble, "modulate:a", 0.0, 0.35)
	await fade.finished
	if is_instance_valid(bubble):
		bubble.queue_free()

func signature_voice_key(card_name: String, attack_line: bool = false) -> String:
	var base := card_name.to_lower().replace(" ", "_")
	return base + ("_attack" if attack_line else "")

# Signature Platinum voice clips are organized by class under
# assets/audio/voices/cards/<folder>/ so they sit next to their leader's
# other assets instead of one flat folder.
func signature_voice_folder(card_name: String) -> String:
	match card_name:
		"Beacon of Hope", "The Eternal Light": return "hope"
		"Rally the Free": return "courage"
		"Inner Peace": return "serenity"
		"Walking Free": return "purpose"
		"The Sponsor": return "neutral"
		_: return "neutral"

func play_signature_voice(card_name: String, player_side: bool, attack_line: bool = false) -> void:
	var side_prefix := "player" if player_side else "enemy"
	var key := side_prefix + ":" + signature_voice_key(card_name, attack_line)
	if signature_voice_played.has(key):
		return
	var path := "res://assets/audio/voices/cards/%s/%s.wav" % [signature_voice_folder(card_name), signature_voice_key(card_name, attack_line)]
	if game_over or not ResourceLoader.exists(path) or not is_instance_valid(voice_player) or _awakening_signature_busy:
		return
	_awakening_voice_queue.clear()
	voice_player.stop()
	signature_voice_played[key] = true
	_awakening_signature_busy = true
	var old_music_db: float = music_player.volume_db if is_instance_valid(music_player) else -5.0
	if is_instance_valid(music_player):
		music_player.volume_db = old_music_db - 10.0
	voice_player.stream = load(path)
	voice_player.play()
	# Never let a malformed or interrupted voice asset lock the battle coroutine.
	var elapsed: float = 0.0
	var max_wait: float = 3.5
	while is_instance_valid(voice_player) and voice_player.playing and elapsed < max_wait:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	if is_instance_valid(voice_player) and voice_player.playing and not game_over:
		voice_player.stop()
	if is_instance_valid(music_player):
		music_player.volume_db = old_music_db
	_awakening_signature_busy = false

func find_board_unit_index(unit: Dictionary, player_side: bool) -> int:
	var board: Array = player_board if player_side else enemy_board
	var direct_index: int = board.find(unit)
	if direct_index >= 0:
		return direct_index
	# Fallback for Dictionaries that were copied or normalized after entering play.
	var wanted_name: String = str(unit.get("name", ""))
	var wanted_turn: int = int(unit.get("summoned_turn", -999))
	for i in range(board.size() - 1, -1, -1):
		var candidate: Dictionary = board[i]
		if str(candidate.get("name", "")) == wanted_name and int(candidate.get("summoned_turn", -998)) == wanted_turn:
			return i
	return -1

func free_evolve_signature(unit: Dictionary, player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	var index: int = find_board_unit_index(unit, player_side)
	if index < 0:
		await show_vfx("EVOLUTION RECOVERED", area_center(player_side), Color(1.0, 0.72, 0.22))
		return
	var live_unit: Dictionary = board[index]
	if bool(live_unit.get("evolved", false)):
		return
	# Apply the gameplay state first so a visual/audio interruption can never freeze or cancel the evolution.
	live_unit["attack"] = int(live_unit.get("attack", 0)) + 2
	live_unit["health"] = int(live_unit.get("health", 0)) + 2
	live_unit["max_health"] = int(live_unit.get("max_health", live_unit.get("health", 0))) + 2
	live_unit["evolved"] = true
	live_unit["can_attack"] = true
	live_unit["evolved_this_turn"] = true
	board[index] = live_unit
	# Dictionaries are reference types. Clearing `unit` here also cleared the
	# live board entry and produced the blank 0/0 card. Keep the existing
	# battlefield dictionary intact and animate it in place.
	await play_evolution_animation(index, 3, player_side, true)
	await show_vfx("SIGNATURE EVOLUTION +2/+2", area_center(player_side), class_accent_color(str(live_unit.get("faction", "Purpose"))))


func play_sponsor_evolution_animation(unit: Dictionary, player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	var index: int = find_board_unit_index(unit, player_side)
	if index < 0 or bool(board[index].get("evolved", false)):
		return
	unit = board[index]
	var was_busy: bool = busy
	busy = true
	unit["attack"] = int(unit.get("attack", 0)) + 2
	unit["health"] = int(unit.get("health", 0)) + 2
	unit["max_health"] = int(unit.get("max_health", unit.get("health", 0))) + 2
	unit["evolved"] = true
	unit["can_attack"] = true
	unit["evolved_this_turn"] = true
	board[index] = unit
	var old_music_db: float = music_player.volume_db if is_instance_valid(music_player) else -5.0
	if is_instance_valid(music_player):
		music_player.volume_db = old_music_db - 12.0
	var layer := Control.new()
	layer.size = Vector2(1280, 720)
	layer.z_index = 1500
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)
	var shade := ColorRect.new()
	shade.size = layer.size
	shade.color = Color(0.015, 0.012, 0.025, 0.98)
	layer.add_child(shade)
	var scene := TextureRect.new()
	var path := "res://assets/cards/full/jd-080-cinematic.jpg"
	scene.texture = load(path) as Texture2D if ResourceLoader.exists(path) else CardArt.resolve(unit)
	scene.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scene.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	scene.size = layer.size
	scene.modulate.a = 0.0
	layer.add_child(scene)
	var gold := Color(1.0, 0.78, 0.28)
	var halo := TextureRect.new()
	halo.texture = _make_radial_glow_tex(gold, 512, 512)
	halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	halo.size = Vector2(650, 650)
	halo.position = Vector2(315, 30)
	halo.modulate.a = 0.0
	layer.add_child(halo)
	var portrait := TextureRect.new()
	portrait.texture = CardArt.resolve(unit)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size = Vector2(420, 430)
	portrait.position = Vector2(430, 105)
	portrait.pivot_offset = portrait.size * 0.5
	portrait.scale = Vector2(0.8, 0.8)
	portrait.modulate.a = 0.0
	layer.add_child(portrait)
	var title := _cinematic_evo_label(layer, "THE SPONSOR", 48, 36, gold)
	var quote := _cinematic_evo_label(layer, "YOU ARE NEVER ALONE.", 32, 555, Color.WHITE)
	var subtitle := _cinematic_evo_label(layer, "GUIDANCE BECOMES FREEDOM  •  +2 / +2", 22, 610, gold)
	title.modulate.a = 0.0
	quote.modulate.a = 0.0
	subtitle.modulate.a = 0.0
	var rise := layer.create_tween().set_parallel(true)
	rise.tween_property(scene, "modulate:a", 0.48, 1.0)
	rise.tween_property(halo, "modulate:a", 0.85, 1.0)
	rise.tween_property(portrait, "modulate:a", 1.0, 0.8)
	rise.tween_property(portrait, "scale", Vector2.ONE, 1.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(title, "modulate:a", 1.0, 0.8)
	await rise.finished
	play_sfx("sponsor_evolve")
	_cinematic_evo_burst(layer, Vector2(640, 350), gold, 5, 72)
	var reveal := layer.create_tween().set_parallel(true)
	reveal.tween_property(quote, "modulate:a", 1.0, 0.65)
	reveal.tween_property(subtitle, "modulate:a", 1.0, 0.7).set_delay(0.5)
	await reveal.finished
	await play_signature_voice("The Sponsor", player_side, false)
	await get_tree().create_timer(0.8).timeout
	var fade := layer.create_tween()
	fade.tween_property(layer, "modulate:a", 0.0, 0.5)
	await fade.finished
	layer.queue_free()
	if is_instance_valid(music_player):
		music_player.volume_db = old_music_db
	_s_draw(player_side, 3)
	_p_restore(player_side, 5)
	busy = was_busy
	await show_vfx("THE SPONSOR — YOU NEVER WALK ALONE", area_center(player_side), gold)

func _cinematic_evo_label(layer: Control, value: String, font_size: int, y: float, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.position = Vector2(80, y)
	label.size = Vector2(1120, 64)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 8)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(label)
	return label

func _cinematic_evo_burst(layer: Control, center: Vector2, tint: Color, rings: int, count: int) -> void:
	for i in range(rings):
		var ring := Panel.new()
		ring.size = Vector2(240, 240)
		ring.position = center - ring.size * 0.5
		ring.pivot_offset = ring.size * 0.5
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = Color.TRANSPARENT
		style.border_color = tint
		style.set_border_width_all(4)
		style.set_corner_radius_all(120)
		ring.add_theme_stylebox_override("panel", style)
		layer.add_child(ring)
		ring.scale = Vector2(0.4, 0.4)
		ring.modulate.a = 0.0
		var t := ring.create_tween()
		t.tween_interval(i * 0.12)
		t.tween_property(ring, "modulate:a", 0.8, 0.08)
		t.tween_property(ring, "scale", Vector2(4.5, 4.5), 0.85).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		t.parallel().tween_property(ring, "modulate:a", 0.0, 0.85)
	for i in range(count):
		var spark := ColorRect.new()
		spark.size = Vector2(3, 12)
		spark.color = tint.lightened(float(i % 3) * 0.2)
		spark.position = center
		var angle: float = TAU * float(i) / float(count)
		spark.rotation = angle - PI * 0.5
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(spark)
		var t := spark.create_tween().set_parallel(true)
		t.tween_property(spark, "position", center + Vector2.from_angle(angle) * (250.0 + float(i % 7) * 65.0), 1.1).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		t.tween_property(spark, "modulate:a", 0.0, 1.1)

func buff_deck_followers(player_side: bool, faction: String, amount: int) -> void:
	var deck: Array = player_deck if player_side else enemy_deck
	for deck_card in deck:
		if str(deck_card.get("faction", "")) != faction:
			continue
		if bool(deck_card.get("is_amulet", false)) or bool(deck_card.get("is_spell", false)):
			continue
		var old_health := int(deck_card.get("health", 0))
		deck_card["attack"] = int(deck_card.get("attack", 0)) + amount
		deck_card["health"] = int(deck_card.get("health", 0)) + amount
		deck_card["max_health"] = int(deck_card.get("max_health", old_health)) + amount

func create_inspired_volunteer(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	if follower_count(board) >= MAX_BOARD:
		return
	var volunteer := card("Inspired Volunteer", 2, 2, 3, "Hope", "Token", "heal_grows", 0, "Whenever your leader is healed, gain +1/+1.", "hands", "jd-211")
	volunteer["can_attack"] = false
	volunteer["summoned_turn"] = turn_number
	_wf_enter(board, volunteer, player_side)

func play_class_battle_ambience() -> void:
	if not is_instance_valid(ambience_player):
		return
	var cue := "battle_ambience_%s" % selected_class.to_lower()
	var path := "res://assets/audio/%s.wav" % cue
	if ResourceLoader.exists(path):
		ambience_player.stream = load(path)
		ambience_player.play()

func set_battle_music(track_name: String) -> void:
	var active_player: AudioStreamPlayer = music_player_alt if music_using_alt else music_player
	if current_music == track_name and is_instance_valid(active_player) and active_player.playing:
		return
	var fixed_name: String = track_name.replace("_v2", "_fixed")
	var path := "res://assets/audio/%s.ogg" % fixed_name
	var loaded_stream: AudioStream = load(path) as AudioStream
	if loaded_stream == null:
		path = "res://assets/audio/%s.wav" % track_name
		loaded_stream = load(path) as AudioStream
	if loaded_stream == null:
		push_warning("Battle music missing: %s" % path)
		return
	var incoming: AudioStreamPlayer = music_player if music_using_alt else music_player_alt
	var outgoing: AudioStreamPlayer = music_player_alt if music_using_alt else music_player
	if loaded_stream is AudioStreamWAV:
		var looped_stream: AudioStreamWAV = loaded_stream.duplicate(true) as AudioStreamWAV
		looped_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		incoming.stream = looped_stream
	else:
		incoming.stream = loaded_stream
	incoming.volume_db = -32.0
	incoming.play()
	current_music = track_name
	music_using_alt = not music_using_alt
	var fade := create_tween().set_parallel(true)
	fade.tween_property(incoming, "volume_db", -0.5, 0.65)
	if is_instance_valid(outgoing) and outgoing.playing:
		fade.tween_property(outgoing, "volume_db", -32.0, 0.65)
		fade.chain().tween_callback(outgoing.stop)

func update_dynamic_music() -> void:
	var desired := "battle_early_v2"
	if player_health <= 7 or enemy_health <= 7:
		desired = "battle_critical_v2"
	elif turn_number >= 8:
		desired = "battle_late_v2"
	elif turn_number >= 4:
		desired = "battle_mid_v2"
	set_battle_music(desired)

func leader_feedback(leader: Control, damage: int, healing: bool = false) -> void:
	_tactical_record(leader == player_leader, "%s %d defense" % ["Restored" if healing else "Took", damage])
	# Auto-react bark: player leader takes a hit
	if not healing and damage >= 4 and is_instance_valid(leader):
		var side := leader == player_leader
		var faction := selected_class if side else enemy_class
		var defense := player_health if side else enemy_health
		var low_barked := player_low_health_barked if side else enemy_low_health_barked
		if faction == "Serenity" and defense > 0 and defense <= BATTLE_BARK_HEALTH_THRESHOLD and not low_barked:
			if play_battle_bark(leader, faction, "low_health", side, true):
				if side: player_low_health_barked = true
				else: enemy_low_health_barked = true
		elif faction != "Serenity" or defense > 0:
			play_battle_bark(leader, faction, "damage", side)
	play_sfx("heal" if healing else ("hit_heavy" if damage >= 4 else "hit_light"))

	# Drive the portrait's internal reaction — LeaderView handles the
	# character-level flinch/flash/spring, independent of the container shake.
	var _lv := leader.get_node_or_null("LeaderPortrait")
	if _lv != null:
		_lv.set_state(_LeaderView.State.HEALED if healing else _LeaderView.State.DAMAGED)

	var start := leader.position
	var tween := create_tween()
	if healing:
		tween.tween_property(leader, "modulate", Color(0.55, 1.35, 0.70), 0.10)
		tween.tween_property(leader, "modulate", Color.WHITE, 0.22)
		leader_emote(leader, "♥", Color(0.55, 1.0, 0.70))
		_spawn_heal_particles(leader.global_position + leader.size * 0.5)
		_impact_status(leader.global_position + leader.size * 0.5, "RESTORE +%d" % damage, Color(0.65, 1.0, 0.78))
	else:
		tween.tween_property(leader, "modulate", Color(1.65, 0.35, 0.35), 0.06)
		tween.tween_property(leader, "position", start + Vector2(14, 0), 0.04)
		tween.tween_property(leader, "position", start - Vector2(14, 0), 0.04)
		tween.tween_property(leader, "position", start + Vector2(7, 0), 0.03)
		tween.tween_property(leader, "position", start, 0.05)
		tween.tween_property(leader, "modulate", Color.WHITE, 0.15)
		leader_emote(leader, "!" if damage < 4 else "✦", Color(1.0, 0.42, 0.32))
		# Impact burst — sparks, shockwave ring, and camera shake
		var lc := leader.global_position + leader.size * 0.5
		_spawn_impact_sparks(lc, Color(1.0, 0.36, 0.16), 5 + mini(damage, 7))
		_spawn_impact_ring(lc, Color(1.05, 0.44, 0.20), mini(damage / 2, 4))
		_screen_shake(minf(damage * 1.8, 10.0), 0.24, Vector2.ZERO)
		# Sober recovery quote on heavy hits
		if damage >= 4:
			show_vfx(_hit_recovery_quote(), lc + Vector2(0, -55), Color(0.95, 0.82, 0.32))

# Small floating reaction bubble ("emote") above a leader portrait — pops in,
# drifts up, and fades. Kept to the handful of glyphs already proven to
# render cleanly in this project's default font (♥ ✦ ★ • and plain ASCII),
# since the game ships no custom/emoji font and untested glyphs render as
# missing-character boxes.
func leader_emote(leader: Control, symbol: String, color: Color) -> void:
	if not is_instance_valid(leader):
		return
	var bubble := Label.new()
	bubble.text = symbol
	bubble.z_index = 400
	bubble.add_theme_font_size_override("font_size", ui_font(26))
	bubble.add_theme_color_override("font_color", color)
	bubble.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	bubble.add_theme_constant_override("shadow_offset_x", 2)
	bubble.add_theme_constant_override("shadow_offset_y", 2)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.pivot_offset = Vector2(11, 14)
	bubble.scale = Vector2(0.3, 0.3)
	bubble.position = leader.global_position + Vector2(leader.size.x * 0.5 - 11, -14)
	add_child(bubble)
	var pop := create_tween()
	pop.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(bubble, "scale", Vector2(1.25, 1.25), 0.16)
	pop.tween_property(bubble, "scale", Vector2(1.0, 1.0), 0.10)
	var drift := create_tween().set_parallel(true)
	drift.tween_property(bubble, "position:y", bubble.position.y - 36, 0.75)
	drift.tween_property(bubble, "modulate:a", 0.0, 0.4).set_delay(0.4)
	await drift.finished
	if is_instance_valid(bubble):
		bubble.queue_free()

# Subtle looping "breathing" animation so leader portraits feel alive on the
# battlefield instead of sitting as a static image. Runs on the portrait
# child (not the leader Button itself), which stays free for the separate
# hit-flinch and victory/defeat scale tweens on the Button to run without
# fighting over the same "scale" property.
func start_leader_idle(portrait: TextureRect) -> void:
	portrait.pivot_offset = portrait.size * 0.5
	# Breathing — slow scale pulse so the portrait feels alive.
	var idle := create_tween().set_loops().bind_node(portrait)
	idle.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	idle.tween_property(portrait, "scale", Vector2(1.040, 1.040), 1.8)
	idle.tween_property(portrait, "scale", Vector2(1.000, 1.000), 1.8)
	# Subtle lateral drift — character sways very slightly inside the frame.
	var drift := create_tween().set_loops().bind_node(portrait)
	drift.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	drift.tween_property(portrait, "position:x",  2.5, 2.6)
	drift.tween_property(portrait, "position:x", -2.0, 2.6)
	drift.tween_property(portrait, "position:x",  0.0, 2.6)

## Applies class-specific atmospheric glow BEHIND the leader portrait.
## No square border — each class gets a unique organic halo shape.
## Must be called AFTER update_leader_visual() so faction is known.
func _start_leader_class_aura(leader: Button, faction_name: String) -> void:
	# Remove any old glow and border.
	for old_name in ["ClassAuraBorder", "ClassAuraGlow"]:
		var old := leader.get_node_or_null(old_name)
		if is_instance_valid(old): old.queue_free()

	var ac := class_accent_color(faction_name)

	# Per-class organic aura — a tall oval glow rendered from SVG, placed BEHIND
	# and larger than the portrait so the character appears to radiate energy
	# from the field rather than sitting in a glowing box.
	var glow_svg := _leader_aura_svg(faction_name)
	var glow_img := Image.new()
	if glow_img.load_svg_from_buffer(glow_svg.to_utf8_buffer(), 1.0) != OK:
		return
	var glow := TextureRect.new()
	glow.name = "ClassAuraGlow"
	glow.texture = ImageTexture.create_from_image(glow_img)
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	# Extend 50 px beyond each edge of the 180×260 portrait.
	glow.position = Vector2(-50, -50)
	glow.size = Vector2(280, 360)
	glow.z_index = -10
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	leader.add_child(glow)
	leader.move_child(glow, 0)   # put it behind all other children

	# Pulse — each class at a distinct rhythm that matches its personality.
	var speed: float = 1.9
	match faction_name:
		"Courage":  speed = 0.8   # urgent, rapid flicker like flame
		"Hope":     speed = 1.6   # warm, steady pulse
		"Serenity": speed = 2.8   # slow, meditative breath
		"Purpose":  speed = 1.4   # measured, deliberate
	var pulse := glow.create_tween().set_loops()
	pulse.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.tween_property(glow, "modulate:a", 0.35, speed)
	pulse.tween_property(glow, "modulate:a", 1.00, speed)

func _leader_aura_svg(faction_name: String) -> String:
	match faction_name:
		"Hope":
			# Soft oval purple-gold sunrise halo — dawn breaking behind Lyra.
			return """<svg xmlns='http://www.w3.org/2000/svg' width='280' height='280'>
<defs>
<radialGradient id='a' cx='50%' cy='48%' r='50%'>
  <stop offset='0%' stop-color='#e8b4ff' stop-opacity='0.72'/>
  <stop offset='45%' stop-color='#8b3fc8' stop-opacity='0.40'/>
  <stop offset='100%' stop-color='#2a0050' stop-opacity='0'/>
</radialGradient>
<radialGradient id='b' cx='50%' cy='30%' r='38%'>
  <stop offset='0%' stop-color='#ffe8a0' stop-opacity='0.55'/>
  <stop offset='100%' stop-color='#ffe8a0' stop-opacity='0'/>
</radialGradient>
</defs>
<ellipse cx='140' cy='134' rx='118' ry='128' fill='url(#a)'/>
<ellipse cx='140' cy='88' rx='62' ry='55' fill='url(#b)'/>
</svg>"""
		"Courage":
			# Jagged flame corona — heat and fire radiating from Kael.
			return """<svg xmlns='http://www.w3.org/2000/svg' width='280' height='280'>
<defs>
<radialGradient id='a' cx='50%' cy='52%' r='50%'>
  <stop offset='0%' stop-color='#ff9040' stop-opacity='0.80'/>
  <stop offset='40%' stop-color='#cc2200' stop-opacity='0.45'/>
  <stop offset='100%' stop-color='#400000' stop-opacity='0'/>
</radialGradient>
</defs>
<ellipse cx='140' cy='140' rx='120' ry='124' fill='url(#a)'/>
<polygon points='140,12 148,44 162,18 158,50 178,28 166,58 192,44 172,70 200,64 174,84 204,86 174,100 200,110 168,112 188,130 156,124 168,148 140,136 112,148 124,124 92,130 112,112 80,110 106,100 76,86 106,84 80,64 108,70 88,44 114,58 102,28 122,50 118,18 132,44 140,12'
	  fill='#ff6020' opacity='0.28'/>
</svg>"""
		"Serenity":
			# Concentric teal ripple rings — water expanding from Aurelia.
			return """<svg xmlns='http://www.w3.org/2000/svg' width='280' height='280'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='50%'>
  <stop offset='0%' stop-color='#80f0e8' stop-opacity='0.65'/>
  <stop offset='55%' stop-color='#0088aa' stop-opacity='0.30'/>
  <stop offset='100%' stop-color='#001828' stop-opacity='0'/>
</radialGradient>
</defs>
<ellipse cx='140' cy='140' rx='122' ry='126' fill='url(#a)'/>
<ellipse cx='140' cy='140' rx='100' ry='104' fill='none' stroke='#40d8d0' stroke-width='1.5' opacity='0.45'/>
<ellipse cx='140' cy='140' rx='78' ry='82' fill='none' stroke='#40d8d0' stroke-width='1.2' opacity='0.35'/>
<ellipse cx='140' cy='140' rx='56' ry='60' fill='none' stroke='#80f0e8' stroke-width='1' opacity='0.30'/>
</svg>"""
		"Purpose":
			# Amber compass-star rays — geometric precision of Orin's will.
			return """<svg xmlns='http://www.w3.org/2000/svg' width='280' height='280'>
<defs>
<radialGradient id='a' cx='50%' cy='50%' r='50%'>
  <stop offset='0%' stop-color='#ffe090' stop-opacity='0.70'/>
  <stop offset='50%' stop-color='#c07010' stop-opacity='0.35'/>
  <stop offset='100%' stop-color='#200800' stop-opacity='0'/>
</radialGradient>
</defs>
<ellipse cx='140' cy='140' rx='120' ry='120' fill='url(#a)'/>
<g opacity='0.30' fill='#f0c040'>
  <polygon points='140,20 146,134 140,248 134,134'/>
  <polygon points='20,140 134,146 248,140 134,134'/>
  <polygon points='58,58 138,136 222,222 142,144'/>
  <polygon points='222,58 144,136 58,222 138,144'/>
</g>
<circle cx='140' cy='140' r='18' fill='none' stroke='#ffe090' stroke-width='2' opacity='0.55'/>
</svg>"""
		_:
			return """<svg xmlns='http://www.w3.org/2000/svg' width='280' height='280'>
<defs><radialGradient id='a' cx='50%' cy='50%' r='50%'>
  <stop offset='0%' stop-color='#ffffff' stop-opacity='0.40'/>
  <stop offset='100%' stop-color='#ffffff' stop-opacity='0'/>
</radialGradient></defs>
<ellipse cx='140' cy='140' rx='120' ry='120' fill='url(#a)'/>
</svg>"""

# Leader portraits are square, full-scene paintings with the character in the
# top ~60% of the canvas (see menu.gd: class_leader_texture, same fix applied
# here so battle portraits match the framing used everywhere else in the app).
func leader_portrait_texture(path: String) -> Texture2D:
	var base := load(path) as Texture2D
	if base == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = base
	atlas.region = Rect2(0, 0, base.get_width(), base.get_height() * 0.6)
	return atlas

func build_ui() -> void:
	# Neutral arena background: no embedded menus or duplicate UI artwork.
	battlefield_background = TextureRect.new()
	battlefield_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	battlefield_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	battlefield_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	battlefield_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	battlefield_background.texture = _battlefield_texture_for_class(selected_class)
	add_child(battlefield_background)
	display_layout.cover(battlefield_background)

	# Class-tinted shade — updated by refresh_battlefield_theme() each match
	_battle_class_shade = ColorRect.new()
	_battle_class_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_battle_class_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_battle_class_shade)
	display_layout.cover(_battle_class_shade)

	# Per-class SVG atmosphere overlay (vignette + coloured glow from below)
	_battle_atmosphere = TextureRect.new()
	_battle_atmosphere.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_battle_atmosphere.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_battle_atmosphere.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_battle_atmosphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_battle_atmosphere)
	display_layout.cover(_battle_atmosphere)

	# Apply initial tint (overwritten once selected_class is known)
	var _init_ac := class_accent_color(selected_class if selected_class != "" else "Hope")
	_battle_class_shade.color = Color(_init_ac.r * 0.16, _init_ac.g * 0.16, _init_ac.b * 0.22, 0.38)

	_awakening_build_board()
	_cinematic_arena_trim()

	# A slim header bar grounds the title and HOME/RESTART controls instead of
	# leaving them floating loose over the battlefield artwork.
	var header_bar := Panel.new()
	header_bar.position = Vector2(0, 0)
	header_bar.size = Vector2(1280, 54)
	header_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var header_style := StyleBoxFlat.new()
	header_style.bg_color = Color(0.035, 0.027, 0.019, 0.76)
	header_style.set_border_width(SIDE_BOTTOM, 2)
	header_style.border_color = Color(0.96, 0.83, 0.45, 0.45)
	header_style.shadow_color = Color(0, 0, 0, 0.5)
	header_style.shadow_size = 12
	header_bar.add_theme_stylebox_override("panel", header_style)
	add_child(header_bar)

	var title := Label.new()
	title.text = "JOURNEYS DAWN"
	title.position = Vector2(430, 8)
	title.size = Vector2(420, 38)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(27))
	title.add_theme_color_override("font_color", Color(0.96, 0.83, 0.45))
	title.add_theme_color_override("font_shadow_color", Color(0.05, 0.03, 0.02, 0.85))
	title.add_theme_constant_override("shadow_offset_x", 2)
	title.add_theme_constant_override("shadow_offset_y", 2)
	add_child(title)

	var title_underline := ColorRect.new()
	title_underline.position = Vector2(560, 40)
	title_underline.size = Vector2(160, 2)
	title_underline.color = Color(0.96, 0.83, 0.45, 0.55)
	title_underline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title_underline)

	enemy_hand_area = Control.new(); enemy_hand_area.position = Vector2(355, 48); enemy_hand_area.size = Vector2(570, 66); add_child(enemy_hand_area)
	enemy_board_area = Control.new(); enemy_board_area.position = Vector2(245, 166); enemy_board_area.size = Vector2(790, 146 if is_mobile_device() else 140); enemy_board_area.z_index = 60; enemy_board_area.clip_contents = false; add_child(enemy_board_area)
	# Amulet rows sit flush against the inside edge of each board so they
	# never occupy the open battlefield center.  Empty slots are hidden so
	# "RECOVERY SKILL" placeholders never clutter the screen.
	player_board_area = Control.new(); player_board_area.position = Vector2(245, 344); player_board_area.size = Vector2(790, 146 if is_mobile_device() else 140); player_board_area.z_index = 60; player_board_area.clip_contents = false; add_child(player_board_area)
	# IMPORTANT: amulet areas must be added AFTER the board areas.  Godot gives
	# input to later siblings first (they draw on top); when the amulet row was
	# added before player_board_area (which fully overlaps it at y=365), the
	# board area swallowed every tap and the amulet tooltip never fired.
	# The area containers are IGNORE so they never block taps meant for cards
	# underneath — only the visible amulet holder panels inside them (STOP)
	# catch input.
	# MOUSE_FILTER_PASS (not IGNORE) is required here.  MOUSE_FILTER_IGNORE on a
	# parent silently prevents ALL children from receiving gui_input in Godot 4,
	# so the amulet holder panels (MOUSE_FILTER_STOP) inside never saw taps.
	# PASS lets events fall through to the board behind when no child catches them.
	enemy_amulet_area = Control.new(); enemy_amulet_area.position = Vector2(245, 116); enemy_amulet_area.size = Vector2(790, 38); enemy_amulet_area.z_index = 65; enemy_amulet_area.clip_contents = false; enemy_amulet_area.mouse_filter = Control.MOUSE_FILTER_PASS; add_child(enemy_amulet_area)
	player_amulet_area = Control.new(); player_amulet_area.position = Vector2(245, 492); player_amulet_area.size = Vector2(790, 38); player_amulet_area.z_index = 65; player_amulet_area.clip_contents = false; player_amulet_area.mouse_filter = Control.MOUSE_FILTER_PASS; add_child(player_amulet_area)
	# Keep the hand in a dedicated bottom tray so it never covers the battlefield.
	player_hand_area = Control.new(); player_hand_area.position = Vector2(190, 538); player_hand_area.size = Vector2(840, 170); player_hand_area.clip_contents = false; player_hand_area.z_index = 120; add_child(player_hand_area)

	# ── Player deck pile ──────────────────────────────────────────────────────
	# A small stack of face-down cards showing the player's equipped sleeve.
	# Positioned left of the hand tray so it's always visible during play.
	var deck_pile_node := Control.new()
	deck_pile_node.name = "PlayerDeckPile"
	deck_pile_node.position = Vector2(70, 565)
	const deck_card_scale := 0.64
	const deck_card_size := Vector2(142, 186) * deck_card_scale
	deck_pile_node.size = deck_card_size + Vector2(4,4)
	deck_pile_node.z_index = 115
	add_child(deck_pile_node)
	# Three stacked cards with slight offsets for the "pile" illusion.
	var sleeve_key := player_sleeve_id if player_sleeve_id != "" else selected_class
	for si in range(3):
		var dc := CardView.new()
		dc.display_mode = CardView.DisplayMode.PREVIEW
		dc.setup({}, si, false, true, sleeve_key)
		dc.pivot_offset = Vector2.ZERO
		dc.scale = Vector2.ONE * deck_card_scale
		dc.base_scale = dc.scale
		dc.position = Vector2(float(2 - si) * 2.0, float(2 - si) * 2.0)
		dc.base_position = dc.position
		dc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		deck_pile_node.add_child(dc)
	# Deck count label beneath the pile.
	_player_deck_count_label = Label.new()
	_player_deck_count_label.position = deck_pile_node.position + Vector2(0, deck_pile_node.size.y + 2)
	_player_deck_count_label.size = Vector2(deck_pile_node.size.x, 20)
	_player_deck_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_player_deck_count_label.add_theme_font_size_override("font_size", ui_font(12))
	_player_deck_count_label.add_theme_color_override("font_color", Color(0.78, 0.88, 1.0, 0.85))
	_player_deck_count_label.z_index = 115
	add_child(_player_deck_count_label)
	_manual_draw_button = Button.new()
	_manual_draw_button.position = deck_pile_node.position
	_manual_draw_button.z_index = 140
	_manual_draw_button.text = "DRAW CARD"
	_manual_draw_button.add_theme_font_size_override("font_size", ui_font(12))
	_manual_draw_button.add_theme_color_override("font_outline_color", Color(0.02,0.04,0.08))
	_manual_draw_button.add_theme_constant_override("outline_size",3)
	_manual_draw_button.focus_mode = Control.FOCUS_NONE
	_manual_draw_button.size = deck_card_size
	var draw_style := StyleBoxFlat.new()
	draw_style.bg_color = Color(0.04, 0.07, 0.12, 0.35)
	draw_style.set_border_width_all(0)
	draw_style.set_corner_radius_all(6)
	var draw_hover := draw_style.duplicate() as StyleBoxFlat
	draw_hover.bg_color.a = 0.52
	_manual_draw_button.add_theme_stylebox_override("normal", draw_style)
	_manual_draw_button.add_theme_stylebox_override("hover", draw_hover)
	_manual_draw_button.add_theme_stylebox_override("pressed", draw_hover)
	_manual_draw_button.pressed.connect(_claim_turn_draw)
	_manual_draw_button.hide()
	add_child(_manual_draw_button)

	enemy_leader = make_leader("OPPONENT", Vector2(27, 62), false)
	enemy_leader.pressed.connect(func(): leader_clicked(false))
	add_child(enemy_leader)
	player_leader = make_leader("YOU", Vector2(1064, 62), true)
	player_leader.pressed.connect(func(): leader_clicked(true))
	add_child(player_leader)

	# Dedicated defense rail, below the portrait and above progression.
	enemy_health_label = make_hp_label(Vector2(27, 244), class_accent_color(enemy_class))
	enemy_health_label.z_index = 130
	add_child(enemy_health_label)
	player_health_label = make_hp_label(Vector2(1064, 244), class_accent_color(selected_class))
	player_health_label.z_index = 130
	add_child(player_health_label)

	build_play_point_counter()
	# The old turn_label was a plain unstyled Label wedged against the bottom
	# edge of the momentum button and doubled as the hand-size counter too —
	# easy to miss and easy to misread. Give the turn number its own bold
	# badge up near the header where players are already looking, and keep
	# the hand count as a separate, smaller label near the hand tray.
	var turn_panel := Panel.new()
	turn_panel.position = Vector2(245, 306)
	turn_panel.size = Vector2(790, 38)
	turn_panel.z_index = 140
	var turn_panel_style := StyleBoxFlat.new()
	turn_panel_style.bg_color = Color(0.03, 0.045, 0.08, 0.94)
	turn_panel_style.border_color = Color(0.96, 0.83, 0.45, 0.9)
	turn_panel_style.set_border_width_all(2)
	turn_panel_style.set_corner_radius_all(20)
	turn_panel_style.shadow_color = Color(0, 0, 0, 0.5)
	turn_panel_style.shadow_size = 8
	turn_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(turn_panel)
	turn_label = Label.new()
	turn_label.position = Vector2(296, 0)
	turn_label.size = Vector2(198, 18)
	turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	turn_label.add_theme_font_size_override("font_size", ui_font(12))
	turn_label.add_theme_color_override("font_color", Color(0.99, 0.93, 0.72))
	turn_label.add_theme_color_override("font_outline_color", Color.BLACK)
	turn_label.add_theme_constant_override("outline_size", 5)
	turn_panel.add_child(turn_label)
	turn_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	class_progress_labels.clear()
	class_progress_status.clear()
	class_progress_previous.clear()
	var names := ["RALLY", "RENEWAL", "RAMP", "DISCIPLINE"]
	for row in range(2):
		var base_x: float = 1064.0 if row == 0 else 27.0
		var base_y: float = 284.0
		var counter_panel := Panel.new()
		counter_panel.position = Vector2(base_x, base_y)
		counter_panel.size = Vector2(180, 65)
		counter_panel.z_index = 124
		counter_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		counter_panel.add_theme_stylebox_override("panel", _prestige_style(Color("14171c"), Color("776344")))
		add_child(counter_panel)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.position = Vector2(6, 4)
		grid.size = Vector2(168, 56)
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		counter_panel.add_child(grid)
		for i in range(4):
			var tile := HBoxContainer.new()
			tile.custom_minimum_size = Vector2(82, 24)
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.alignment = BoxContainer.ALIGNMENT_CENTER
			tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
			grid.add_child(tile)
			var tag := Label.new()
			tag.text = names[i]
			tag.add_theme_font_size_override("font_size", 9)
			tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_child(tag)
			var value := Label.new()
			value.add_theme_font_size_override("font_size", 14)
			value.add_theme_color_override("font_color", Color("fff0b5"))
			value.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_child(value)
			class_progress_labels.append(value)
		var path_label := Label.new()
		path_label.position = Vector2(base_x, 352)
		path_label.size = Vector2(180, 38)
		path_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		path_label.clip_text = true
		path_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		path_label.add_theme_font_size_override("font_size", 9)
		path_label.add_theme_color_override("font_outline_color", Color.BLACK)
		path_label.add_theme_constant_override("outline_size", 4)
		path_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		path_label.z_index = 125
		add_child(path_label)
		class_progress_status.append(path_label)
	class_progress_notice = Label.new()
	class_progress_notice.position = Vector2(358, 324)
	class_progress_notice.size = Vector2(564, 18)
	class_progress_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_progress_notice.add_theme_font_size_override("font_size", 11)
	class_progress_notice.add_theme_color_override("font_color", Color("fff0b5"))
	class_progress_notice.add_theme_color_override("font_outline_color", Color.BLACK)
	class_progress_notice.add_theme_constant_override("outline_size", 5)
	class_progress_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	class_progress_notice.z_index = 145
	add_child(class_progress_notice)

	hand_count_label = Label.new()
	hand_count_label.position = Vector2(246, 523)
	hand_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hand_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand_count_label.add_theme_font_size_override("font_size", ui_font(10))
	hand_count_label.size = Vector2(150, 23)
	hand_count_label.add_theme_color_override("font_color", Color(0.82, 0.88, 0.96))
	add_child(hand_count_label)

	status_label = Label.new(); status_label.position = Vector2(12, 386); status_label.size = Vector2(204, 40); status_label.clip_text = true; status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; status_label.add_theme_font_size_override("font_size", 10); status_label.add_theme_color_override("font_color", Color(0.96, 0.91, 0.72)); add_child(status_label)
	if card_test_mode and AccessManager.role_at_least(AccessManager.ROLE_TESTER):
		var lab_button := _make_header_pill_button("CARD LAB", Vector2(165, 10))
		lab_button.size = Vector2(145,34)
		lab_button.z_index = 150
		lab_button.pressed.connect(_lab_open)
		add_child(lab_button)
	var journal_button := _make_header_pill_button("CHRONICLE", Vector2(8, 10))
	journal_button.size = Vector2(145, 34)
	journal_button.z_index = 150
	journal_button.pressed.connect(_tactical_toggle_journal)
	add_child(journal_button)

	end_turn_button = Button.new(); end_turn_button.text = "END TURN"; end_turn_button.position = Vector2(1050, 590); end_turn_button.size = Vector2(205, 44); end_turn_button.add_theme_font_size_override("font_size", ui_font(19)); end_turn_button.pressed.connect(end_player_turn); add_child(end_turn_button)

	build_turn_timer()
	build_momentum_control()
	build_evolution_panel()

	var restart := _make_header_pill_button("RESTART", Vector2(1165, 10)); restart.tooltip_text = "Restart this battle"; restart.pressed.connect(func(): get_tree().reload_current_scene()); add_child(restart)
	if online_mode:
		restart.disabled = true
		restart.tooltip_text = "Online matches cannot be restarted on one device."
	var home := _make_header_pill_button("ACADEMY" if tutorial_mode else ("LEAVE" if online_mode else "HOME"), Vector2(1062, 10)); home.pressed.connect(func():
		if tutorial_mode:
			_tutorial_leave(false)
			return
		if online_mode: NetworkManager.abandon_room()
		var _nav := ConfigFile.new(); _nav.set_value("nav","return_from_battle",true); _nav.save(NetworkManager.scoped_state_path("nav"))
		get_tree().change_scene_to_file("res://main.tscn")); add_child(home)

	# Keep modal choices above every battlefield CanvasItem, including card previews.
	var modal_layer := CanvasLayer.new()
	modal_layer.layer = 20
	add_child(modal_layer)
	overlay = ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.68)
	overlay.visible = false
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	modal_layer.add_child(overlay)
	display_layout.set_modal(modal_layer, overlay)
	apply_mobile_touch_targets()
	build_emote_buttons()
	_cinematic_button_style(end_turn_button)
	for state in ["normal", "hover", "pressed"]:
		var finish_style := StyleBoxFlat.new()
		finish_style.bg_color = Color("594323") if state == "normal" else Color("806039")
		finish_style.border_color = Color("e8c77c")
		finish_style.set_border_width_all(3)
		finish_style.set_corner_radius_all(5)
		finish_style.shadow_color = Color(0.72, 0.49, 0.16, 0.35)
		finish_style.shadow_size = 4
		end_turn_button.add_theme_stylebox_override(state, _prestige_style(finish_style.bg_color, finish_style.border_color))
	_cinematic_button_style(momentum_button)
	for state in ["normal", "hover", "pressed"]:
		var ms := StyleBoxFlat.new()
		ms.bg_color = Color("44351e") if state == "normal" else Color("66502b")
		ms.border_color = Color("e5bd69")
		ms.set_border_width_all(1)
		ms.set_corner_radius_all(7)
		momentum_button.add_theme_stylebox_override(state, _prestige_style(ms.bg_color, ms.border_color))


func apply_mobile_touch_targets() -> void:
	if not is_mobile_device():
		return
	if is_instance_valid(end_turn_button):
		end_turn_button.size = Vector2(205, 48)
		end_turn_button.position = Vector2(1050, 590)
	if is_instance_valid(player_leader):
		player_leader.scale = Vector2.ONE
	if is_instance_valid(enemy_leader):
		enemy_leader.scale = Vector2.ONE

func build_play_point_counter() -> void:
	# No container box — floating gem pips directly on the scene.
	# Two rows of 5 (PP 1–5 top, 6–10 bottom), each pip a glowing round Panel.
	pp_pips.clear()

	# Small "PP" label
	var pp_tag := Label.new()
	pp_tag.text = "PLAY POINTS"
	pp_tag.position = Vector2(1054, 402)
	pp_tag.size = Vector2(120, 20)
	pp_tag.add_theme_font_size_override("font_size", ui_font(11))
	pp_tag.add_theme_color_override("font_color", Color(0.45, 0.78, 1.0, 0.90))
	pp_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pp_tag)

	# "X / Y" counter — tiny, right of PP tag
	mana_label = Label.new()
	mana_label.position = Vector2(1180, 397)
	mana_label.size = Vector2(74, 28)
	mana_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	mana_label.add_theme_font_size_override("font_size", ui_font(20))
	mana_label.add_theme_color_override("font_color", Color(0.78, 0.94, 1.0, 0.80))
	mana_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mana_label)

	# Gem pips — 2 rows × 5, round panels
	var pip_size := Vector2(19, 19)
	var pip_gap := 33          # center-to-center distance
	var row_w   := 6 * pip_gap - (pip_gap - int(pip_size.x))  # 106 px
	var pip_ox  := int(1040 + (228 - row_w) * 0.5)            # center in PP zone
	var row_ys  := [426, 447]  # top row, middle row, bottom row
	for i in range(MAX_MANA):
		var pip := Panel.new()
		var row: int = floori(float(i) / 6.0)
		var col := i % 6
		pip.position = Vector2(pip_ox + col * pip_gap, row_ys[row])
		pip.size = pip_size
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.03, 0.06, 0.09)
		st.set_corner_radius_all(9)
		pip.add_theme_stylebox_override("panel", st)
		add_child(pip)
		var gem := Polygon2D.new()
		gem.name = "Crystal"
		gem.polygon = PackedVector2Array([Vector2(9, 0), Vector2(18, 6), Vector2(15, 15), Vector2(9, 19), Vector2(3, 15), Vector2(0, 6)])
		pip.add_child(gem)
		var facet := Polygon2D.new()
		facet.name = "Facet"
		facet.polygon = PackedVector2Array([Vector2(9, 1), Vector2(9, 18), Vector2(1, 6)])
		gem.add_child(facet)
		pp_pips.append(pip)

func leader_name_for(faction_name: String) -> String:
	match faction_name:
		"Serenity": return "Aurelia, Voice of Calm"
		"Courage": return "Kael, Flame Unbound"
		"Purpose": return "Orin, Grand Architect"
		"Hope": return "Lyra, Dawn Returned"
		"Sponsor": return "The Sponsor"
		_: return "The First Traveler"

func leader_art_for(faction_name: String) -> String:
	match faction_name:
		"Serenity": return "res://assets/leaders/serenity.png"
		"Courage": return "res://assets/leaders/courage.png"
		"Purpose": return "res://assets/leaders/purpose.png"
		"Hope": return "res://assets/leaders/hope.png"
		# The Sponsor has no full-scene leader painting -- he uses his own
		# card's art directly (see build_sponsor_trial_deck / JD-080).
		"Sponsor": return "res://assets/cards/full/jd-080.jpg"
		_: return "res://assets/leaders/player.png"

func update_leader_visual(leader: Button, faction_name: String, player_side: bool) -> void:
	# Drive the single authoritative LeaderView — same layered art, same registry,
	# same focal offsets as Battle Prep and every other screen.
	var lv := leader.get_node_or_null("LeaderPortrait")
	if lv != null:
		if leader.get_meta("wf_portrait_class", "") == faction_name and leader.has_meta("wf_portrait_class"):
			return
		lv.setup(faction_name, Vector2(180, 152))
		leader.set_meta("wf_portrait_class", faction_name)
	var name_label := leader.get_node_or_null("NameLabel") as Label
	if name_label != null:
		name_label.text = leader_name_for(faction_name)
		name_label.add_theme_color_override("font_color", Color("f4e7ca"))
	_start_leader_class_aura(leader, faction_name)
	leader.tooltip_text = ("Your Leader: " if player_side else "Enemy Leader: ") + leader_name_for(faction_name)

func update_leaders() -> void:
	update_leader_visual(player_leader, selected_class, true)
	update_leader_visual(enemy_leader, enemy_class, false)

# Each leader has a short battle-start voice line, organized under
# assets/audio/voices/leaders/. Only your own leader speaks so lines never
# overlap or talk over each other.
func leader_voice_key(faction_name: String) -> String:
	match faction_name:
		"Hope": return "hope_lyra"
		"Courage": return "courage_kael"
		"Serenity": return "serenity_aurelia"
		"Purpose": return "purpose_orin"
		_: return ""

var leader_voice_played := false

func play_leader_voice() -> void:
	if leader_voice_played or not is_instance_valid(voice_player): return
	if online_mode and online_role == "join" and online_waiting_for_initial: return
	leader_voice_played = true
	for faction in [selected_class]:
		var key := leader_voice_key(str(faction))
		if key.is_empty(): continue
		var path := "res://assets/audio/voices/leaders/%s.wav" % key
		if faction == "Hope":
			var intro_files: Array = ["Lyra_03_battle_intro_01.wav", "Lyra_04_battle_intro_02.wav", "Lyra_05_battle_intro_03.wav"]
			path = LYRA_VOICE_DIR + str(intro_files.pick_random())
		elif faction == "Serenity":
			var lines: Array = BATTLE_BARKS["Serenity"]["intro"]
			var variant := _aurelia_voice_rng.randi_range(0, lines.size() - 1)
			path = AURELIA_VOICE_DIR + "intro_%02d.wav" % (variant + 1)
			if ResourceLoader.exists(path):
				last_bark_at = Time.get_ticks_msec() / 1000.0
				_awakening_bark_times[true] = last_bark_at
				if is_instance_valid(player_leader):
					leader_speech_bubble(player_leader, str(lines[variant]), class_accent_color("Serenity"))
		_awakening_queue_voice(path)

func build_turn_timer() -> void:
	var timer_panel := Panel.new()
	timer_panel.position = Vector2(1045, 470)
	timer_panel.size = Vector2(218, 54)
	var timer_style := StyleBoxFlat.new()
	timer_style.bg_color = Color.TRANSPARENT
	timer_style.border_color = Color(0.90, 0.72, 0.38)
	timer_style.set_border_width_all(0)
	timer_style.set_corner_radius_all(12)
	timer_panel.add_theme_stylebox_override("panel", timer_style)
	add_child(timer_panel)

	turn_timer_label = Label.new()
	turn_timer_label.position = Vector2(8, 0)
	turn_timer_label.size = Vector2(202, 30)
	turn_timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	turn_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_timer_label.add_theme_font_size_override("font_size", ui_font(16))
	turn_timer_label.text = "TURN TIME  75"
	timer_panel.add_child(turn_timer_label)

	if practice_mode:
		var practice_badge := Label.new()
		practice_badge.position = Vector2(160, 12)
		practice_badge.size = Vector2(240, 28)
		practice_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		practice_badge.add_theme_font_size_override("font_size", ui_font(13))
		practice_badge.add_theme_color_override("font_color", Color(0.55, 0.9, 0.6))
		practice_badge.text = "PRACTICE — NO REWARDS"
		add_child(practice_badge)

	turn_timer_bar = ProgressBar.new()
	turn_timer_bar.position = Vector2(10, 34)
	turn_timer_bar.size = Vector2(198, 6)
	turn_timer_bar.min_value = 0
	turn_timer_bar.max_value = PRACTICE_TURN_TIME_SECONDS if practice_mode else TURN_TIME_SECONDS
	turn_timer_bar.value = TURN_TIME_SECONDS
	turn_timer_bar.show_percentage = false
	turn_timer_bar.add_theme_font_size_override("font_size", 1)
	var track := StyleBoxFlat.new()
	track.bg_color = Color("28384a")
	track.set_corner_radius_all(2)
	track.content_margin_top = 0
	track.content_margin_bottom = 0
	turn_timer_bar.add_theme_stylebox_override("background", track)
	var initial_fill := StyleBoxFlat.new()
	initial_fill.bg_color = Color("d9b66c")
	initial_fill.set_corner_radius_all(2)
	initial_fill.content_margin_top = 0
	initial_fill.content_margin_bottom = 0
	turn_timer_bar.add_theme_stylebox_override("fill", initial_fill)
	timer_panel.add_child(turn_timer_bar)
	turn_timer_bar.set_deferred("size", Vector2(198, 7))

func reset_turn_timer() -> void:
	turn_time_left = PRACTICE_TURN_TIME_SECONDS if practice_mode else TURN_TIME_SECONDS
	if is_instance_valid(turn_timer_bar):
		turn_timer_bar.max_value = turn_time_left
	slacking_warning_shown = false
	urgent_warning_shown = false
	player_turn_active = true
	if is_instance_valid(slacking_popup):
		slacking_popup.queue_free()
	update_turn_timer_ui()

func update_turn_timer_ui() -> void:
	if not is_instance_valid(turn_timer_bar) or not is_instance_valid(turn_timer_label):
		return
	if tutorial_mode:
		turn_timer_bar.value = turn_timer_bar.max_value
		safe_set_text(turn_timer_label, "TRAINING · NO TIMER")
		return
	turn_timer_bar.value = turn_time_left
	var seconds_left: int = maxi(0, int(ceil(turn_time_left)))
	safe_set_text(turn_timer_label, "TIME  %02d:%02d" % [floori(float(seconds_left) / 60.0), seconds_left % 60] if player_turn_active else "OPPONENT’S TURN")
	var timer_band := 2 if turn_time_left <= URGENT_WARNING_SECONDS else (1 if turn_time_left <= SLACKING_WARNING_SECONDS else 0)
	if turn_timer_bar.get_meta("wf_timer_band", -1) == timer_band:
		return
	turn_timer_bar.set_meta("wf_timer_band", timer_band)
	var fill := StyleBoxFlat.new()
	if turn_time_left <= URGENT_WARNING_SECONDS:
		fill.bg_color = Color(1.0, 0.18, 0.12)
		turn_timer_label.add_theme_color_override("font_color", Color(1.0, 0.46, 0.36))
	elif turn_time_left <= SLACKING_WARNING_SECONDS:
		fill.bg_color = Color(1.0, 0.72, 0.16)
		turn_timer_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.38))
	else:
		fill.bg_color = Color("d9b66c")
		turn_timer_label.add_theme_color_override("font_color", Color("fff0c5"))
	fill.set_corner_radius_all(2)
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	turn_timer_bar.add_theme_stylebox_override("fill", fill)
	turn_timer_bar.size = Vector2(198, 7)

func show_slacking_animation(headline: String, subline: String, urgent: bool) -> void:
	if is_instance_valid(slacking_popup):
		slacking_popup.queue_free()
	slacking_popup = Panel.new()
	slacking_popup.position = Vector2(865, 390)
	slacking_popup.size = Vector2(205, 92)
	slacking_popup.z_index = 1500
	slacking_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.035, 0.035, 0.97) if urgent else Color(0.05, 0.09, 0.12, 0.97)
	style.border_color = Color(1.0, 0.33, 0.22) if urgent else Color(1.0, 0.78, 0.28)
	style.set_border_width_all(3)
	style.set_corner_radius_all(15)
	style.shadow_color = Color(0, 0, 0, 0.75)
	style.shadow_size = 10
	slacking_popup.add_theme_stylebox_override("panel", style)
	add_child(slacking_popup)

	var icon := Label.new()
	icon.text = "Zzz" if not urgent else "!"
	icon.position = Vector2(8, 7)
	icon.size = Vector2(42, 72)
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon.add_theme_font_size_override("font_size", ui_font(27 if not urgent else 38))
	icon.add_theme_color_override("font_color", Color(0.78, 0.92, 1.0) if not urgent else Color(1.0, 0.35, 0.24))
	slacking_popup.add_child(icon)

	var headline_label := Label.new()
	headline_label.text = headline
	headline_label.position = Vector2(50, 12)
	headline_label.size = Vector2(146, 34)
	headline_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	headline_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	headline_label.add_theme_font_size_override("font_size", ui_font(13))
	headline_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
	slacking_popup.add_child(headline_label)

	var sub_label := Label.new()
	sub_label.text = subline
	sub_label.position = Vector2(50, 51)
	sub_label.size = Vector2(146, 25)
	sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_label.add_theme_font_size_override("font_size", ui_font(12))
	sub_label.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0))
	slacking_popup.add_child(sub_label)

	slacking_popup.scale = Vector2(0.55, 0.55)
	slacking_popup.modulate.a = 0.0
	var appear := create_tween().set_parallel(true)
	appear.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	appear.tween_property(slacking_popup, "scale", Vector2.ONE, 0.24)
	appear.tween_property(slacking_popup, "modulate:a", 1.0, 0.18)
	appear.tween_property(slacking_popup, "position:y", slacking_popup.position.y - 12.0, 0.24)
	await appear.finished
	var bob := create_tween().set_loops(3)
	bob.tween_property(slacking_popup, "position:y", slacking_popup.position.y - 5.0, 0.16)
	bob.tween_property(slacking_popup, "position:y", slacking_popup.position.y + 5.0, 0.16)
	await bob.finished
	await get_tree().create_timer(1.2 if urgent else 1.7).timeout
	if is_instance_valid(slacking_popup):
		var fade := create_tween()
		fade.tween_property(slacking_popup, "modulate:a", 0.0, 0.22)
		await fade.finished
		if is_instance_valid(slacking_popup):
			slacking_popup.queue_free()

func build_momentum_control() -> void:
	momentum_button = Button.new()
	momentum_button.position = Vector2(1050, 537)
	momentum_button.size = Vector2(205, 36)
	momentum_button.text = "MOMENTUM\n0 CHARGES"
	momentum_button.add_theme_font_size_override("font_size", ui_font(11))
	momentum_button.pressed.connect(activate_player_momentum)
	add_child(momentum_button)

	momentum_label = Label.new()
	momentum_label.position = Vector2(12, 426)
	momentum_label.size = Vector2(204, 14)
	momentum_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	momentum_label.add_theme_font_size_override("font_size", 10)
	momentum_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.30))
	add_child(momentum_label)

# The Evolution Path — a rising staircase of four evolution "runes" instead
# of a flat row of identical buttons in a plain box. Each rune grows larger
# and shifts to a hotter color the higher its tier, so the escalating power
# curve (Ascend -> Ascend -> Awaken -> Transcend) is visible at a glance
# instead of only living in a tooltip. Available runes breathe with a slow
# glow pulse; spent ones go cold and grey.
const EVOLUTION_TIER_NAMES: Array[String] = ["AWAKEN", "TRANSCEND", "ASCEND", "LEGACY"]
const EVOLUTION_TIER_COLORS: Array[Color] = [
	Color(0.22, 0.5, 0.85),   # cool blue spark
	Color(0.16, 0.66, 0.62),  # teal surge
	Color(0.88, 0.64, 0.15),  # amber blaze
	Color(0.66, 0.2, 0.78),   # radiant transcendence
]
const EVOLUTION_TIER_GLOWS: Array[Color] = [
	Color(0.62, 0.85, 1.0),
	Color(0.55, 1.0, 0.92),
	Color(1.0, 0.88, 0.45),
	Color(1.0, 0.62, 1.0),
]
const EVOLUTION_TIER_SIZES: Array[int] = [42, 42, 42, 42]
const EVOLUTION_TIER_POS: Array[Vector2] = [
	Vector2(8, 59), Vector2(58, 59),
	Vector2(108, 59), Vector2(158, 59)
]

func build_evolution_panel() -> void:
	var panel := Panel.new()
	panel.position = Vector2(12, 446)
	panel.size = Vector2(204, 104)
	panel.z_index = 120
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("14171c")
	panel_style.border_color = Color(1.0, 0.83, 0.4, 0.9)
	panel_style.set_border_width_all(1)
	# Asymmetric corners (sharp on one diagonal, rounded on the other) so the
	# backdrop reads as a banner/shard shape rather than a plain rectangle.
	panel_style.corner_radius_top_left = 6
	panel_style.corner_radius_top_right = 9
	panel_style.corner_radius_bottom_right = 6
	panel_style.corner_radius_bottom_left = 9
	panel_style.shadow_color = Color(0, 0, 0, 0.55)
	panel_style.shadow_size = 10
	panel.add_theme_stylebox_override("panel", panel_style)
	add_child(panel)

	# A slim amber ribbon across the top carries the title, breaking up the
	# box silhouette instead of just floating text on the same flat panel.
	var ribbon := Panel.new()
	ribbon.position = Vector2(6, 4)
	ribbon.size = Vector2(192, 16)
	var ribbon_style := StyleBoxFlat.new()
	ribbon_style.bg_color = Color("30291e")
	ribbon_style.set_corner_radius_all(8)
	ribbon.add_theme_stylebox_override("panel", ribbon_style)
	panel.add_child(ribbon)

	var label := Label.new()
	label.text = "JOURNEY PATH"
	label.position = Vector2(0, 0)
	label.size = Vector2(192, 16)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", ui_font(9))
	label.add_theme_color_override("font_color", Color("f4e7ca"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.add_child(label)

	var hint := Label.new()
	hint.text = "Drag a rune onto a follower"
	hint.position = Vector2(6, 21)
	hint.size = Vector2(192, 12)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", ui_font(7))
	hint.add_theme_color_override("font_color", Color(0.55, 0.65, 0.78))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(hint)

	# A direct "abilities used" readout — the four runes below already show a
	# checkmark once spent, but that only reads clearly one at a time. This
	# gives a single at-a-glance count of how many evolutions are left.
	evolution_count_label = Label.new()
	evolution_count_label.position = Vector2(6, 33)
	evolution_count_label.size = Vector2(192, 12)
	evolution_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	evolution_count_label.add_theme_font_size_override("font_size", ui_font(10))
	evolution_count_label.add_theme_color_override("font_color", Color(1.0, 0.83, 0.35))
	evolution_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(evolution_count_label)

	evolution_buttons.clear()
	var star_counts: Array[int] = [1, 2, 3]
	var tooltips: Array[String] = [
		"Awaken: +1/+1; one choice per follower",
		"Transcend: +2/+2; one choice per follower",
		"Ascend: +2/+2; one choice per follower"
	]
	for i in range(3):
		var tier_size: int = EVOLUTION_TIER_SIZES[i]
		var orb := Button.new()
		orb.position = Vector2(18 + i * 62, 47)
		orb.size = Vector2(tier_size, tier_size)
		orb.pivot_offset = Vector2(tier_size, tier_size) * 0.5
		orb.focus_mode = Control.FOCUS_NONE
		orb.text = "%s\n%d" % ["★".repeat(star_counts[i]), i + 1]
		orb.tooltip_text = "%d PP • %s: %s" % [i + 1, EVOLUTION_TIER_NAMES[i], tooltips[i]]
		orb.add_theme_font_size_override("font_size", ui_font(12 if tier_size >= 50 else 9))
		orb.add_theme_color_override("font_color", Color.WHITE)
		orb.add_theme_color_override("font_hover_color", Color.WHITE)
		var tier_color: Color = EVOLUTION_TIER_COLORS[i]
		var glow_color: Color = EVOLUTION_TIER_GLOWS[i]
		var normal := StyleBoxFlat.new()
		normal.bg_color = tier_color.darkened(0.45)
		normal.border_color = glow_color
		normal.set_border_width_all(1)
		normal.set_corner_radius_all(tier_size)
		# A colored shadow doubles as a soft glow halo around the rune,
		# instead of every tier sharing one flat blue square.
		normal.shadow_color = Color(glow_color.r, glow_color.g, glow_color.b, 0.55)
		normal.shadow_size = 4 + i
		orb.add_theme_stylebox_override("normal", normal)
		var unavailable := normal.duplicate() as StyleBoxFlat
		unavailable.bg_color = tier_color.darkened(0.72)
		unavailable.border_color = glow_color.darkened(0.4)
		unavailable.shadow_size = 0
		orb.add_theme_stylebox_override("disabled", unavailable)
		orb.add_theme_color_override("font_disabled_color", Color("c4cbd5"))
		var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
		hover.bg_color = tier_color.lightened(0.22)
		hover.border_color = Color(1.0, 0.95, 0.6)
		hover.shadow_size = normal.shadow_size + 4
		orb.add_theme_stylebox_override("hover", hover)
		orb.add_theme_stylebox_override("pressed", hover)
		var evolution_cost: int = i + 1
		orb.gui_input.connect(func(event: InputEvent): _on_evolution_orb_input(event, evolution_cost, orb))
		orb.pressed.connect(func():
			if not orb.disabled:
				status_label.text = "Drag this %s rune (%d PP) onto an eligible follower." % [EVOLUTION_TIER_NAMES[evolution_cost - 1], evolution_cost]
		)
		panel.add_child(orb)
		evolution_buttons.append(orb)

		# Tiny tier caption under each rune's own footprint (offset below the
		# button) so the staircase reads as named power tiers, not just
		# unlabeled colored circles.
		var tier_caption := Label.new()
		tier_caption.text = EVOLUTION_TIER_NAMES[i]
		tier_caption.position = Vector2(orb.position.x - 3, orb.position.y + tier_size + 1)
		tier_caption.size = Vector2(tier_size + 6, 12)
		tier_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tier_caption.add_theme_font_size_override("font_size", ui_font(6))
		tier_caption.add_theme_color_override("font_color", glow_color)
		tier_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(tier_caption)

		_start_evolution_orb_pulse(orb)

# Available runes slowly breathe (scale) so the panel feels like a live
# power source rather than a static row of buttons. Disabled/used runes are
# also dimmed per-frame in refresh_ui via modulate, so the pulse checks
# `disabled` on every step and snaps back to rest scale instead of animating.
func _start_evolution_orb_pulse(orb: Button) -> void:
	var pulse := create_tween().set_loops().bind_node(orb)
	pulse.tween_method(_apply_evolution_pulse.bind(orb), 0.0, 1.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.tween_method(_apply_evolution_pulse.bind(orb), 1.0, 0.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _apply_evolution_pulse(t: float, orb: Button) -> void:
	if not is_instance_valid(orb):
		return
	if orb.disabled:
		orb.scale = Vector2.ONE
		return
	var s := 1.0 + 0.08 * t
	orb.scale = Vector2(s, s)

func _on_evolution_orb_input(event: InputEvent, cost: int, orb: Button) -> void:
	if orb.disabled or game_over or busy or not player_turn_active:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		evolution_drag_cost = cost
		evolution_drag_start = get_global_mouse_position()
		evolution_dragging = false
		evolution_drag_orb = orb
		orb.accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		evolution_drag_cost = cost
		evolution_drag_start = get_viewport().canvas_transform.affine_inverse() * (orb.get_global_transform_with_canvas() * event.position)
		evolution_dragging = false
		evolution_drag_orb = orb
		orb.accept_event()

func _input(event: InputEvent) -> void:
	if evolution_drag_cost <= 0 or not is_instance_valid(evolution_drag_orb):
		return

	var current_position := Vector2.ZERO
	var released := false

	if event is InputEventScreenDrag:
		current_position = get_viewport().canvas_transform.affine_inverse() * event.position
	elif event is InputEventScreenTouch:
		current_position = get_viewport().canvas_transform.affine_inverse() * event.position
		released = not event.pressed
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		current_position = get_global_mouse_position()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		current_position = get_global_mouse_position()
		released = not event.pressed
	else:
		return

	if not released and current_position.distance_to(evolution_drag_start) >= EVOLUTION_DRAG_THRESHOLD:
		evolution_dragging = true
		evolution_drag_orb.pivot_offset = evolution_drag_orb.size * 0.5
		evolution_drag_orb.scale = Vector2(1.12, 1.12)
		evolution_drag_orb.modulate = Color(1.25, 1.15, 0.62)
		status_label.text = "Drop the evolution orb onto the follower you want to evolve."
		get_viewport().set_input_as_handled()
		return

	if released:
		var orb := evolution_drag_orb
		var cost := evolution_drag_cost
		var was_dragging := evolution_dragging
		evolution_drag_cost = 0
		evolution_dragging = false
		evolution_drag_orb = null
		if is_instance_valid(orb):
			orb.modulate = Color.WHITE
			orb.scale = Vector2.ONE
			orb.pivot_offset = orb.size * 0.5
		if was_dragging:
			suppress_orb_click(orb)
			_finish_evolution_drag(cost, current_position)
			get_viewport().set_input_as_handled()

func suppress_orb_click(orb: Button) -> void:
	orb.set_meta("drag_release", true)
	get_tree().create_timer(0.12).timeout.connect(func():
		if is_instance_valid(orb):
			orb.set_meta("drag_release", false)
	)

func _finish_evolution_drag(cost: int, release_global: Vector2) -> void:
	if game_over or busy or not player_turn_active:
		return
	if turn_number < 4:
		status_label.text = "Evolution is not available until Turn 4."
		return
	if cost < 1 or cost > 3 or player_evolutions_used[cost - 1]:
		return
	if player_mana < cost:
		status_label.text = "You need %d Play Points for that evolution." % cost
		return
	for child in player_board_area.get_children():
		if child is CardView and child.get_global_rect().grow(28.0).has_point(release_global):
			var index: int = child.card_index
			if index < 0 or index >= player_board.size():
				continue
			if bool(player_board[index].get("is_amulet", false)):
				status_label.text = "Recovery Skills cannot evolve."
				return
			if not _journey_eligible(player_board[index], cost):
				status_label.text = "This follower is not eligible for that stage."
				return
			busy = true
			await evolve_follower(index, cost, true)
			busy = false
			refresh_ui()
			send_online_snapshot()
			return
	status_label.text = "Drop the evolution orb directly onto an eligible follower."

func choose_evolution(cost: int) -> void:
	if game_over or busy:
		return
	if not _tutorial_allow("evolve", cost): return
	if turn_number < 4:
		status_label.text = "Evolution is not available until Turn 4."
		return
	var used_index: int = cost - 1
	if used_index < 0 or used_index >= player_evolutions_used.size() or player_evolutions_used[used_index]:
		return
	if player_mana < cost:
		status_label.text = "You need %d play points to use this Evolution card." % cost
		return
	if player_board.is_empty():
		status_label.text = "You need a follower on the field to evolve."
		return
	selected_attacker = -1
	selected_evolution_cost = cost
	status_label.text = "Choose a follower eligible for this stage."
	refresh_ui()

func _journey_eligible(unit: Dictionary, stage: int) -> bool:
	if stage < 1 or stage > 3 or bool(unit.get("is_amulet", false)) or bool(unit.get("is_spell", false)):
		return false
	# Automatic evolution is independent of paid Journey stages.
	return int(unit.get("journey_stage", 0)) == 0

func evolve_follower(index: int, cost: int, player_side: bool) -> void:
	if player_side and not _tutorial_allow("evolve", cost): return
	var board: Array = player_board if player_side else enemy_board
	if index < 0 or index >= board.size() or turn_number < 4:
		return
	var follower: Dictionary = board[index]
	if not _journey_eligible(follower, cost):
		return
	var used: Array[bool] = player_evolutions_used if player_side else enemy_evolutions_used
	if used[cost - 1]:
		return
	if str(follower.get("ability", "")) == "dawn_sequence" and _wf_lyra_own_turn(player_side) < 4:
		return

	if player_side:
		if player_mana < cost:
			return
		player_mana -= cost
		player_evolutions_used[cost - 1] = true
	else:
		if enemy_mana < cost:
			return
		enemy_mana -= cost
		enemy_evolutions_used[cost - 1] = true

	var attack_gain: int = 1 if cost == 1 else 2
	var defense_gain: int = attack_gain
	if str(follower.get("ability", "")) == "sl_significance":
		attack_gain = 2
		defense_gain = 2
	follower["journey_stage"] = cost
	follower["journey_turn"] = turn_number
	if cost == 3 and _journey_bonus_allowed(follower, cost) and bool(follower.get("ascend_unbreakable", false)):
		follower["unbreakable"] = true
		follower["display_text"] = str(follower.get("display_text", "")) + "\nUnbreakable: Cannot be attacked or take combat damage."
	# Commit gameplay state before the cinematic. A missing/timed-out visual can
	# never prevent the evolved follower from attacking enemy followers.
	follower["attack"] = int(follower.get("attack", 0)) + attack_gain
	follower["max_health"] = int(follower.get("max_health", follower.get("health", 0))) + defense_gain
	follower["health"] = int(follower.get("health", 0)) + defense_gain
	follower["evolved"] = true
	# Only newly summoned followers gain attack readiness. Established followers
	# retain their existing readiness (including having already attacked).
	if int(follower.get("summoned_turn", -1)) == turn_number and not bool(follower.get("attacked_this_turn", false)):
		follower["can_attack"] = true
	follower["evolved_this_turn"] = true
	if str(follower.get("ability", "")) == "phoenix_rising":
		follower["phoenix_paid_bonus"] = int(follower.get("phoenix_paid_bonus", 0)) + attack_gain
	board[index] = follower
	_tactical_record(player_side, "%s evolved (stage %d)" % [follower.get("name", "Follower"), cost], follower)

	var evolving_faction := selected_class if player_side else enemy_class
	if evolving_faction in ["Hope", "Serenity"]:
		play_battle_bark(player_leader if player_side else enemy_leader, evolving_faction, "evolution", player_side)
	await play_evolution_animation(index, cost, player_side)
	if str(follower.get("faction", "")) == "Purpose":
		if player_side:
			player_purpose_evolves += 1
			if player_purpose_evolves == 3:
				await trigger_finding_purpose_milestone(true)
		else:
			enemy_purpose_evolves += 1
			if enemy_purpose_evolves == 3:
				await trigger_finding_purpose_milestone(false)

	var area: Control = player_board_area if player_side else enemy_board_area
	await show_vfx("%s +%d/+%d" % [EVOLUTION_TIER_NAMES[cost - 1], attack_gain, defense_gain], area.global_position + Vector2(270 + index * 55, 55), Color(0.72, 0.92, 1.0))
	if str(follower.get("ability", "")) == "rise_together" and cost == 1:
		if not bool(follower.get("rise_together_rewarded", false)):
			follower["rise_together_rewarded"] = true
			await resolve_rise_together_evolution(player_side)
	else:
		await _journey_resolve_stage(follower, cost, player_side)
	if player_side: _tutorial_on_evolved(follower, cost)
	selected_evolution_cost = 0
	refresh_ui()


func free_evolve_rise_together(index: int, player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	if index < 0 or index >= board.size():
		return
	var follower: Dictionary = board[index]
	if bool(follower.get("evolved", false)):
		return
	follower["attack"] = int(follower.get("attack", 0)) + 2
	follower["health"] = int(follower.get("health", 0)) + 2
	follower["max_health"] = int(follower.get("max_health", follower.get("health", 0))) + 2
	follower["evolved"] = true
	follower["can_attack"] = true
	follower["evolved_this_turn"] = true
	board[index] = follower
	await play_evolution_animation(index, 3, player_side, true)
	await show_vfx("FREE EVOLVE +2/+2", area_center(player_side), Color(1.0, 0.72, 0.22))
	follower["rise_together_rewarded"] = true
	await resolve_rise_together_evolution(player_side)

func resolve_rise_together_evolution(player_side: bool) -> void:
	var deck: Array = player_deck if player_side else enemy_deck
	var buffed := 0
	for deck_card in deck:
		if str(deck_card.get("faction", "")) != "Courage":
			continue
		deck_card["attack"] = int(deck_card.get("attack", 0)) + 1
		deck_card["health"] = int(deck_card.get("health", 0)) + 1
		deck_card["max_health"] = int(deck_card.get("max_health", deck_card.get("health", 0))) + 1
		deck_card["rise_together_buffed"] = true
		buffed += 1
	await show_vfx("RISE TOGETHER: %d CARDS +1/+1" % buffed, area_center(player_side), Color(1.0, 0.84, 0.28))
	safe_set_text(status_label, "Rise Together empowered every Courage follower remaining in the deck.")

func has_evolved_rise_together(board: Array) -> bool:
	for ally in board:
		if str(ally.get("ability", "")) == "rise_together" and bool(ally.get("evolved", false)):
			return true
	return false

func find_card_view_for_board_index(area: Control, board_index: int) -> CardView:
	if not is_instance_valid(area):
		return null
	for child in area.get_children():
		if child is CardView and child.card_index == board_index:
			return child as CardView
	return null

# Shared cinematic: detached previews never move or mutate live battlefield cards.
func play_evolution_animation(index: int, cost: int, player_side: bool, automatic: bool = false) -> void:
	var board: Array = player_board if player_side else enemy_board
	if index < 0 or index >= board.size():
		return
	var card: Dictionary = board[index].duplicate(true)
	card.erase("_ui_context")
	var faction := str(card.get("faction", card.get("class", "Neutral")))
	var rarity := str(card.get("rarity", "Bronze")).strip_edges().to_lower()
	var rank: int = int({"bronze": 0, "silver": 1, "gold": 2, "epic": 3, "legendary": 4, "platinum": 5, "signature platinum": 5}.get(rarity, 0))
	var accent := class_accent_color(faction)
	var theme_name: String = str({"Courage": "UNBREAKABLE RESOLVE", "Hope": "DAWN ASCENSION", "Purpose": "ASCENDING LEGACY", "Serenity": "INNER AWAKENING"}.get(faction, "A NEW BEGINNING"))
	if faction == "Hope": accent = Color(1.0, 0.83, 0.42)
	if faction == "Purpose": accent = Color(0.35, 0.91, 0.65)
	var phoenix := str(card.get("ability", "")) == "phoenix_rising"
	if str(card.get("ability", "")) == "walking_free":
		theme_name = "WALKING FREE — ASCENDING LEGACY"
	if phoenix:
		accent = Color(1.0, 0.42, 0.12)
		theme_name = "PHOENIX RISING"
		if automatic:
			var return_number := int(card.get("phoenix_tier", 1)) - 1
			theme_name = str({3: "THIRD RISE — REBIRTH", 6: "SIXTH RISE — INFERNO", 9: "NINTH RISE — FINAL ASCENSION"}.get(return_number, "REBIRTH ASCENSION"))
			if return_number == 6: accent = Color(1.0, 0.72, 0.18)
			if return_number == 9: accent = Color(1.0, 0.92, 0.65)
	var was_busy := busy
	busy = true
	var speed: float = 0.72 if automatic else 1.0
	if phoenix and automatic:
		speed = float({4: 0.85, 7: 1.0, 10: 1.18}.get(int(card.get("phoenix_tier", 1)), speed))
	if CardView.graphics_quality == 0: speed *= 0.7
	var layer := Control.new()
	layer.size = Vector2(1280, 720)
	layer.z_index = 1500
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)
	var shade := ColorRect.new()
	shade.size = layer.size
	shade.color = Color(0.015, 0.025, 0.06, 0.0)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(shade)
	var backdrop := TextureRect.new()
	backdrop.texture = CardArt.resolve(card)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.size = Vector2(610, 540)
	backdrop.position = Vector2(55, 95)
	backdrop.clip_contents = true
	backdrop.modulate.a = 0.0
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(backdrop)
	var center := Vector2(885, 350)
	var halo := TextureRect.new()
	halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	halo.texture = _make_radial_glow_tex(accent, 512, 512)
	halo.size = Vector2(580, 580)
	halo.position = center - halo.size * 0.5
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	halo.modulate.a = 0.0
	layer.add_child(halo)
	var area: Control = player_board_area if player_side else enemy_board_area
	var live_view := find_card_view_for_board_index(area, index)
	var origin := center
	if is_instance_valid(live_view):
		origin = layer.get_global_transform().affine_inverse() * (live_view.get_global_transform() * (live_view.size * 0.5))
	var preview := CardView.new()
	preview.display_mode = CardView.DisplayMode.PREVIEW
	var before: Dictionary = card.duplicate(true)
	var gain: int = 1 if cost == 1 else 2
	before["attack"] = maxi(0, int(card.get("attack", 0)) - gain)
	before["health"] = maxi(0, int(card.get("health", 0)) - gain)
	before["evolved"] = false
	before["journey_stage"] = 0
	if phoenix and automatic:
		before["phoenix_tier"] = maxi(1, int(card.get("phoenix_tier", 1)) - 1)
	backdrop.texture = CardArt.resolve(before)
	preview.setup(before, index, false, false)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.pivot_offset = preview.size * 0.5
	preview.position = origin - preview.size * 0.5
	preview.scale = Vector2(0.75, 0.75)
	layer.add_child(preview)
	var heading := _cinematic_evo_label(layer, theme_name, 25, 65, accent)
	var reveal := _cinematic_evo_label(layer, "EVOLVED", 42, 8, accent.lightened(0.35))
	var stats := _cinematic_evo_label(layer, "%s   •   %s ATK / %s DEF" % [str(card.get("name", "Follower")), CardView.fmt_int(card.get("attack", 0)), CardView.fmt_int(card.get("health", 0))], 24, 630, Color.WHITE)
	heading.modulate.a = 0.0
	reveal.modulate.a = 0.0
	stats.modulate.a = 0.0
	var rise := layer.create_tween().set_parallel(true)
	rise.tween_property(shade, "color:a", 0.90, 0.35 * speed)
	rise.tween_property(backdrop, "modulate:a", 0.94, 0.45 * speed)
	rise.tween_property(halo, "modulate:a", 0.85, 0.45 * speed)
	rise.tween_property(heading, "modulate:a", 1.0, 0.35 * speed)
	rise.tween_property(preview, "position", center - preview.size * 0.5, 0.48 * speed).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(preview, "scale", Vector2(2.25, 2.25), 0.48 * speed).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await get_tree().create_timer(0.50 * speed, true, false, true).timeout
	if not is_instance_valid(layer): return
	var evolved_preview := CardView.new()
	evolved_preview.display_mode = CardView.DisplayMode.PREVIEW
	evolved_preview.setup(card, index, false, false)
	evolved_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	evolved_preview.position = preview.position
	evolved_preview.scale = preview.scale
	evolved_preview.pivot_offset = preview.pivot_offset
	evolved_preview.modulate.a = 0.0
	layer.add_child(evolved_preview)
	var next_art := TextureRect.new()
	next_art.texture = CardArt.resolve(card)
	next_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	next_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	next_art.position = backdrop.position
	next_art.size = backdrop.size
	next_art.clip_contents = true
	next_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	next_art.modulate.a = 0.0
	layer.add_child(next_art)
	layer.move_child(next_art, backdrop.get_index() + 1)
	var morph := layer.create_tween().set_parallel(true)
	morph.tween_property(preview, "modulate:a", 0.0, 0.32 * speed)
	morph.tween_property(evolved_preview, "modulate:a", 1.0, 0.32 * speed)
	morph.tween_property(next_art, "modulate:a", 0.94, 0.32 * speed)
	await morph.finished
	if not is_instance_valid(layer): return
	preview.queue_free()
	preview = evolved_preview
	play_sfx("ascension_phoenix" if phoenix else "ascension_evolve")
	_evo_class_particles(layer, center, accent, faction, rank, phoenix)
	_cinematic_evo_burst(layer, center, accent, 1 + rank if CardView.graphics_quality > 0 else 1, 8 + rank * 5 if CardView.graphics_quality > 0 else 6)
	# Keep the card above the particle burst and avoid full-screen white flashes.
	preview.z_index = 5
	heading.z_index = 6
	var stat_tween := layer.create_tween()
	stat_tween.tween_method(func(v: float): stats.text = "%s   •   %d ATK / %d DEF" % [str(card.get("name", "Follower")), int(before["attack"]) + roundi(v), int(before["health"]) + roundi(v)], 0.0, float(gain), 0.48 * speed)
	reveal.z_index = 6
	stats.z_index = 6
	var impact := layer.create_tween()
	impact.tween_property(preview, "scale", Vector2(2.42, 2.42), 0.14 * speed).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	impact.parallel().tween_property(reveal, "modulate:a", 1.0, 0.20 * speed)
	impact.tween_property(preview, "scale", Vector2(2.25, 2.25), 0.22 * speed)
	impact.parallel().tween_property(stats, "modulate:a", 1.0, 0.22 * speed)
	impact.tween_interval((0.65 + rank * 0.18) * speed)
	await get_tree().create_timer((1.10 + rank * 0.18) * speed, true, false, true).timeout
	var ret := layer.create_tween().set_parallel(true)
	ret.tween_property(preview, "position", origin - preview.size * 0.5, 0.38 * speed).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	ret.tween_property(preview, "scale", Vector2(0.75, 0.75), 0.38 * speed)
	ret.tween_property(layer, "modulate:a", 0.0, 0.38 * speed)
	await get_tree().create_timer(0.40 * speed, true, false, true).timeout
	layer.queue_free()
	busy = was_busy

func _evo_class_particles(layer: Control, center: Vector2, accent: Color, faction: String, rank: int, phoenix: bool) -> void:
	var count: int = 12 + rank * 6 if CardView.graphics_quality > 0 else 8
	for i in range(count):
		var spark := ColorRect.new()
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spark.color = accent.lightened(float(i % 3) * 0.18)
		var angle: float = TAU * float(i) / float(count)
		var radial := Vector2.from_angle(angle)
		var start := center + radial * 90.0
		var finish := center + radial * 320.0
		spark.size = Vector2(5, 18)
		match faction:
			"Courage":
				spark.size = Vector2(12, 5)
				spark.rotation = angle
			"Hope":
				start = center + Vector2(radial.x * 230.0, 200.0 + radial.y * 50.0)
				finish = start + Vector2(radial.x * 45.0, -470.0)
				spark.size = Vector2(5, 11)
			"Purpose":
				start = center + Vector2((float(i % 9) - 4.0) * 65.0, 230.0)
				finish = start + Vector2(0, -460.0 - float(i % 4) * 20.0)
				spark.size = Vector2(7, 65 + i % 4 * 14)
			"Serenity":
				start = center + radial * 200.0
				finish = center + Vector2.from_angle(angle + PI * 0.65) * 300.0
				spark.size = Vector2(7, 7)
		if phoenix:
			start = center + Vector2(radial.x * 90.0, 90.0)
			finish = center + Vector2(radial.x * 430.0, -absf(radial.y) * 270.0)
			spark.size = Vector2(5, 28)
		spark.position = start
		layer.add_child(spark)
		var motion := spark.create_tween().set_parallel(true)
		motion.tween_property(spark, "position", finish, 0.85).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		motion.tween_property(spark, "modulate:a", 0.0, 0.85)

## Renders a soft radial glow circle as a Texture2D — real luminous light,
## not a colored rectangle. Uses 0-1 offset fractions in SVG so no % signs
## are needed, keeping GDScript string formatting simple.
func _make_radial_glow_tex(color: Color, w: int = 400, h: int = 400) -> Texture2D:
	var hex := color.to_html(false)
	var svg := "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d'><defs><radialGradient id='g' cx='0.5' cy='0.5' r='0.5' gradientUnits='objectBoundingBox'><stop offset='0' stop-color='#%s' stop-opacity='1'/><stop offset='0.38' stop-color='#%s' stop-opacity='.55'/><stop offset='0.72' stop-color='#%s' stop-opacity='.18'/><stop offset='1' stop-color='#%s' stop-opacity='0'/></radialGradient></defs><ellipse cx='%d' cy='%d' rx='%d' ry='%d' fill='url(#g)'/></svg>" % [w, h, hex, hex, hex, hex, w/2, h/2, w/2, h/2]
	var img := Image.new()
	if img.load_svg_from_buffer(svg.to_utf8_buffer()) != OK:
		return null
	return ImageTexture.create_from_image(img)

## Spawn a true circular expanding ring (Panel + 50% corner_radius = perfect circle).
## Fire-and-forget — do NOT await.
func _spawn_evo_ring(center: Vector2, color: Color, base_sz: float, end_scale: float,
					 duration: float, delay: float = 0.0, z: int = 1150,
					 border: int = 3) -> void:
	var ring := Panel.new()
	ring.size = Vector2(base_sz, base_sz)
	ring.position = center - Vector2(base_sz * 0.5, base_sz * 0.5)
	ring.z_index = z
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.pivot_offset = ring.size * 0.5
	var st := StyleBoxFlat.new()
	st.bg_color     = Color(0, 0, 0, 0)
	st.border_color = color
	st.set_border_width_all(border)
	st.set_corner_radius_all(int(base_sz * 0.5))   # perfect circle
	ring.add_theme_stylebox_override("panel", st)
	add_child(ring)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ring, "scale",      Vector2(end_scale, end_scale), duration).set_delay(delay)
	tw.tween_property(ring, "modulate:a", 0.0,                           duration * 0.78).set_delay(delay)
	tw.finished.connect(ring.queue_free)

func play_standard_evolution_animation(index: int, cost: int, player_side: bool) -> void:
	var area: Control = player_board_area if player_side else enemy_board_area
	if index < 0: return
	var card_view: CardView = find_card_view_for_board_index(area, index)
	if card_view == null: return
	var board_std: Array = player_board if player_side else enemy_board
	var follower_std: Dictionary = board_std[index]

	busy = true
	play_sfx("evolve_cinematic")
	card_view.z_index = 1200
	var original_position := card_view.position
	var original_scale    := card_view.scale
	var sc  := Vector2(640.0, 360.0)
	var ctr := sc - card_view.size * 0.5 - area.global_position
	var evo_col := Color(0.28, 0.82, 1.0) if cost < 3 else \
				   (Color(0.95, 0.72, 0.20) if cost == 3 else Color(0.85, 0.42, 1.0))

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.01, 0.02, 0.05, 0.0)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer.z_index = 1090; add_child(dimmer)

	var backdrop := TextureRect.new()
	backdrop.texture = CardArt.resolve(follower_std)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.modulate = Color(1, 1, 1, 0.0); backdrop.z_index = 1082; add_child(backdrop)

	# Real radial glow blob — light emanating from the card, not a colored box
	var glow_tex := _make_radial_glow_tex(evo_col, 340, 340)
	var glow := TextureRect.new()
	if glow_tex != null: glow.texture = glow_tex
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	glow.size = Vector2(340, 340); glow.position = sc - Vector2(170, 170)
	glow.z_index = 1100; glow.modulate.a = 0.0; glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

	var title := Label.new()
	title.text = "ASCEND" if cost < 3 else ("AWAKEN" if cost == 3 else "TRANSCEND")
	title.position = Vector2(390, 88); title.size = Vector2(500, 66)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(48 if cost < 3 else 54))
	title.add_theme_color_override("font_color", evo_col)
	title.add_theme_color_override("font_shadow_color", Color.BLACK)
	title.add_theme_constant_override("shadow_offset_x", 4)
	title.add_theme_constant_override("shadow_offset_y", 4)
	title.pivot_offset = Vector2(250, 33); title.scale = Vector2(2.6, 2.6)
	title.modulate.a = 0.0; title.z_index = 1300; add_child(title)

	var rise := create_tween().set_parallel(true)
	rise.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	rise.tween_property(dimmer,    "color:a",    0.78,             0.20)
	rise.tween_property(backdrop,  "modulate:a", 0.22,             0.28)
	rise.tween_property(glow,      "modulate:a", 0.85,             0.30)
	rise.tween_property(card_view, "position",   ctr,              0.28)
	rise.tween_property(card_view, "scale",  Vector2(1.80, 1.80), 0.28)
	await rise.finished

	# White flash — instant at full opacity, slow fade (feels like a real pop)
	var flash := ColorRect.new()
	flash.color = Color(1.0, 1.0, 1.0, 0.88)
	flash.z_index = 1450; flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(flash)
	var ft := create_tween()
	ft.tween_property(flash, "color:a", 0.0, 0.28); ft.finished.connect(flash.queue_free)

	_jd_energy_burst(sc, evo_col, 3, 0.0, Vector2.ZERO, 1400)
	# True circular expanding rings — not squares
	for ri in range(3):
		_spawn_evo_ring(sc, evo_col.lightened(0.30), 120.0 + ri * 60.0, 3.8, 0.52, ri * 0.055)

	var tt := create_tween().set_parallel(true)
	tt.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tt.tween_property(title, "scale",      Vector2(1.0, 1.0), 0.22)
	tt.tween_property(title, "modulate:a", 1.0,               0.16)
	await tt.finished

	var pulse := create_tween().set_loops(3)
	pulse.tween_property(card_view, "scale", Vector2(1.95, 1.95), 0.08)
	pulse.tween_property(card_view, "scale", Vector2(1.80, 1.80), 0.07)
	await pulse.finished

	spawn_sparkle_burst(sc, 14 if CardView.graphics_quality >= 1 else 5,
		[evo_col, Color.WHITE, evo_col.lightened(0.45)], self, 92.0)

	var stat_text := Label.new()
	stat_text.text = "+1 ATK" if cost == 1 else \
		("+1 ATK  +2 DEF" if cost == 2 else \
		("+3 ATK  +3 DEF\nSPECIAL ABILITY" if cost == 3 else \
		"+4 ATK  +4 DEF\nSPECIAL ABILITY"))
	stat_text.position = Vector2(390, 560); stat_text.size = Vector2(500, 80)
	stat_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stat_text.add_theme_font_size_override("font_size", ui_font(28 if cost < 3 else 32))
	stat_text.add_theme_color_override("font_color", evo_col.lightened(0.30))
	stat_text.add_theme_color_override("font_shadow_color", Color.BLACK)
	stat_text.add_theme_constant_override("shadow_offset_x", 3)
	stat_text.add_theme_constant_override("shadow_offset_y", 3)
	stat_text.modulate.a = 0.0; stat_text.z_index = 1300; add_child(stat_text)

	var reveal := create_tween()
	reveal.tween_property(stat_text, "modulate:a", 1.0, 0.18)
	await reveal.finished
	await get_tree().create_timer(0.22).timeout

	var ret := create_tween().set_parallel(true)
	ret.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	ret.tween_property(card_view, "position",   original_position, 0.22)
	ret.tween_property(card_view, "scale",      original_scale,    0.22)
	ret.tween_property(dimmer,    "color:a",    0.0,               0.20)
	ret.tween_property(backdrop,  "modulate:a", 0.0,               0.18)
	ret.tween_property(glow,      "modulate:a", 0.0,               0.18)
	ret.tween_property(title,     "modulate:a", 0.0,               0.16)
	ret.tween_property(stat_text, "modulate:a", 0.0,               0.16)
	await ret.finished

	card_view.z_index = 0
	for n in [dimmer, backdrop, glow, title, stat_text]:
		if is_instance_valid(n): n.queue_free()
	busy = false

func play_epic_evolution_animation(index: int, cost: int, player_side: bool) -> void:
	var area: Control = player_board_area if player_side else enemy_board_area
	if index < 0: return
	var card_view: CardView = find_card_view_for_board_index(area, index)
	if card_view == null: return
	var board: Array = player_board if player_side else enemy_board
	var follower: Dictionary = board[index]

	busy = true
	play_sfx("evolve_cinematic")
	card_view.z_index = 1200
	var original_position := card_view.position
	var original_scale    := card_view.scale
	var sc  := Vector2(640.0, 360.0)
	var ctr := sc - card_view.size * 0.5 - area.global_position

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.02, 0.01, 0.06, 0.0)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer.z_index = 1088; add_child(dimmer)

	var backdrop := TextureRect.new()
	backdrop.texture = CardArt.resolve(follower)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.modulate = Color(0.72, 0.45, 1.0, 0.0); backdrop.z_index = 1080; add_child(backdrop)

	# Purple radial glow behind the card
	var glow_tex := _make_radial_glow_tex(Color(0.72, 0.28, 1.0), 440, 440)
	var glow := TextureRect.new()
	if glow_tex != null: glow.texture = glow_tex
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	glow.size = Vector2(440, 440); glow.position = sc - Vector2(220, 220)
	glow.z_index = 1098; glow.modulate.a = 0.0; glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

	var beam_root := Control.new()
	beam_root.position = sc; beam_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	beam_root.z_index = 1112; beam_root.modulate.a = 0.0; add_child(beam_root)
	for i in range(12):
		var beam := ColorRect.new()
		beam.color = Color(0.80, 0.42, 1.0, 0.50)
		beam.size = Vector2(3, 240); beam.position = Vector2(-1.5, -120)
		beam.pivot_offset = Vector2(1.5, 120)
		beam.rotation = TAU * float(i) / 12.0; beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
		beam_root.add_child(beam)
	var spin := create_tween().set_loops().bind_node(beam_root)
	spin.tween_property(beam_root, "rotation", TAU, 4.5).set_trans(Tween.TRANS_LINEAR)

	var medallion := build_art_medallion(CardArt.resolve(follower),
		sc + Vector2(340, -60), Vector2(200, 280), Color(0.82, 0.48, 1.0), 18)
	medallion.modulate.a = 0.0; medallion.scale = Vector2(0.5, 0.5); add_child(medallion)

	var title := Label.new()
	title.text = "EPIC EVOLUTION"
	title.position = Vector2(290, 80); title.size = Vector2(700, 68)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(52))
	title.add_theme_color_override("font_color", Color(0.90, 0.65, 1.0))
	title.add_theme_color_override("font_shadow_color", Color(0.3, 0.0, 0.6, 0.9))
	title.add_theme_constant_override("shadow_offset_x", 5)
	title.add_theme_constant_override("shadow_offset_y", 5)
	title.pivot_offset = Vector2(350, 34); title.scale = Vector2(2.4, 2.4)
	title.modulate.a = 0.0; title.z_index = 1300; add_child(title)

	var rise := create_tween().set_parallel(true)
	rise.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	rise.tween_property(dimmer,    "color:a",    0.88,             0.22)
	rise.tween_property(backdrop,  "modulate:a", 0.28,             0.32)
	rise.tween_property(glow,      "modulate:a", 0.90,             0.38)
	rise.tween_property(beam_root, "modulate:a", 0.80,             0.40)
	rise.tween_property(card_view, "position",   ctr,              0.34)
	rise.tween_property(card_view, "scale",  Vector2(1.85, 1.85), 0.34)
	rise.tween_property(medallion, "position",   sc + Vector2(148, -60), 0.40).set_delay(0.10)
	rise.tween_property(medallion, "modulate:a", 1.0,              0.32).set_delay(0.10)
	rise.tween_property(medallion, "scale",  Vector2(1.0, 1.0),   0.32).set_delay(0.10)
	await rise.finished

	var flash := ColorRect.new()
	flash.color = Color(0.85, 0.55, 1.0, 0.82)
	flash.z_index = 1450; flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(flash)
	var ft := create_tween()
	ft.tween_property(flash, "color:a", 0.0, 0.26); ft.finished.connect(flash.queue_free)

	# Circular rings — not squares
	_jd_energy_burst(sc, Color(0.78, 0.38, 1.0), 4, 0.0, Vector2.ZERO, 1400)
	for ri in range(4):
		_spawn_evo_ring(sc, Color(0.78, 0.38, 1.0).lightened(0.20), 130.0 + ri * 65.0,
						3.6, 0.55, ri * 0.06, 1148, 3)

	var tt := create_tween().set_parallel(true)
	tt.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tt.tween_property(title, "scale",      Vector2(1.0, 1.0), 0.24)
	tt.tween_property(title, "modulate:a", 1.0,               0.18)
	await tt.finished

	var pulse := create_tween().set_loops(3)
	pulse.tween_property(card_view, "scale", Vector2(2.02, 2.02), 0.09)
	pulse.tween_property(card_view, "scale", Vector2(1.85, 1.85), 0.08)
	await pulse.finished

	spawn_sparkle_burst(sc, 22 if CardView.graphics_quality >= 1 else 8,
		[Color(0.90, 0.65, 1.0), Color.WHITE, Color(0.62, 0.82, 1.0)], self, 108.0)
	_spawn_impact_ring(sc, Color(0.82, 0.48, 1.0), 5)

	var attack_gain: int = 1 if cost < 3 else (3 if cost == 3 else 4)
	var defense_gain: int = 0 if cost == 1 else (2 if cost == 2 else (3 if cost == 3 else 4))
	var stat_text := Label.new()
	stat_text.text = "+%d ATK  +%d DEF" % [attack_gain, defense_gain]
	stat_text.position = Vector2(290, 568); stat_text.size = Vector2(700, 68)
	stat_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stat_text.add_theme_font_size_override("font_size", ui_font(34))
	stat_text.add_theme_color_override("font_color", Color(0.92, 0.75, 1.0))
	stat_text.add_theme_color_override("font_shadow_color", Color(0.3, 0.0, 0.6, 0.9))
	stat_text.add_theme_constant_override("shadow_offset_x", 3)
	stat_text.add_theme_constant_override("shadow_offset_y", 3)
	stat_text.modulate.a = 0.0; stat_text.z_index = 1300; add_child(stat_text)

	var reveal := create_tween()
	reveal.tween_property(stat_text, "modulate:a", 1.0, 0.18)
	await reveal.finished
	await get_tree().create_timer(0.26).timeout

	spin.kill()
	var ret := create_tween().set_parallel(true)
	ret.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	ret.tween_property(card_view, "position",   original_position, 0.26)
	ret.tween_property(card_view, "scale",      original_scale,    0.26)
	ret.tween_property(dimmer,    "color:a",    0.0,               0.22)
	ret.tween_property(backdrop,  "modulate:a", 0.0,               0.20)
	ret.tween_property(glow,      "modulate:a", 0.0,               0.20)
	ret.tween_property(beam_root, "modulate:a", 0.0,               0.22)
	ret.tween_property(medallion, "modulate:a", 0.0,               0.20)
	ret.tween_property(title,     "modulate:a", 0.0,               0.18)
	ret.tween_property(stat_text, "modulate:a", 0.0,               0.18)
	await ret.finished

	card_view.z_index = 0
	for n in [dimmer, backdrop, glow, beam_root, medallion, title, stat_text]:
		if is_instance_valid(n): n.queue_free()
	busy = false

func play_legendary_evolution_animation(index: int, cost: int, player_side: bool) -> void:
	var area: Control = player_board_area if player_side else enemy_board_area
	if index < 0: return
	var card_view: CardView = find_card_view_for_board_index(area, index)
	if card_view == null: return
	var board: Array = player_board if player_side else enemy_board
	var follower: Dictionary = board[index]

	busy = true
	play_sfx("evolve_cinematic")
	card_view.z_index = 1200
	var original_position := card_view.position
	var original_scale    := card_view.scale
	var sc  := Vector2(640.0, 360.0)
	var ctr := sc - card_view.size * 0.5 - area.global_position + Vector2(70, 0)

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.01, 0.01, 0.02, 0.0)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer.z_index = 1092; add_child(dimmer)

	# Card art at high opacity with gold tint — the legend is MANIFESTING
	var backdrop := TextureRect.new()
	backdrop.texture = CardArt.resolve(follower)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.modulate = Color(1.0, 0.85, 0.50, 0.0); backdrop.z_index = 1082; add_child(backdrop)

	# Massive gold glow — signature of a Legendary
	var glow_tex := _make_radial_glow_tex(Color(1.0, 0.78, 0.22), 580, 580)
	var glow := TextureRect.new()
	if glow_tex != null: glow.texture = glow_tex
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	glow.size = Vector2(580, 580); glow.position = sc - Vector2(290, 290)
	glow.z_index = 1100; glow.modulate.a = 0.0; glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

	var beam_root := Control.new()
	beam_root.position = sc; beam_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	beam_root.z_index = 1115; beam_root.modulate.a = 0.0; add_child(beam_root)
	for i in range(8):
		var beam := ColorRect.new()
		beam.color = Color(1.0, 0.84, 0.28, 0.48)
		beam.size = Vector2(5, 290); beam.position = Vector2(-2.5, -145)
		beam.pivot_offset = Vector2(2.5, 145)
		beam.rotation = TAU * float(i) / 8.0; beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
		beam_root.add_child(beam)
	var spin := create_tween().set_loops().bind_node(beam_root)
	spin.tween_property(beam_root, "rotation", TAU, 7.0).set_trans(Tween.TRANS_LINEAR)

	var hero_portrait := build_art_medallion(CardArt.resolve(follower),
		sc - Vector2(150, 230), Vector2(300, 380), Color(1.0, 0.84, 0.30), 22)
	hero_portrait.scale = Vector2(0.5, 0.5); hero_portrait.z_index = 1125; add_child(hero_portrait)

	var title := Label.new()
	title.text = "LEGENDARY AWAKENING"
	title.position = Vector2(240, 76); title.size = Vector2(800, 72)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(52))
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.34))
	title.add_theme_color_override("font_shadow_color", Color.BLACK)
	title.add_theme_constant_override("shadow_offset_x", 5)
	title.add_theme_constant_override("shadow_offset_y", 5)
	title.pivot_offset = Vector2(400, 36); title.scale = Vector2(2.4, 2.4)
	title.modulate.a = 0.0; title.z_index = 1300; add_child(title)

	var rise := create_tween().set_parallel(true)
	rise.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	rise.tween_property(dimmer,        "color:a",    0.90,             0.24)
	rise.tween_property(backdrop,      "modulate:a", 0.52,             0.60)
	rise.tween_property(glow,          "modulate:a", 0.92,             0.55)
	rise.tween_property(beam_root,     "modulate:a", 0.88,             0.50)
	rise.tween_property(card_view,     "position",   ctr,              0.40)
	rise.tween_property(card_view,     "scale",  Vector2(1.9, 1.9),   0.40)
	rise.tween_property(hero_portrait, "modulate:a", 1.0,              0.40)
	rise.tween_property(hero_portrait, "scale",  Vector2(1.0, 1.0),   0.40)
	rise.tween_property(title,         "scale",  Vector2(1.0, 1.0),   0.32)
	rise.tween_property(title,         "modulate:a", 1.0,              0.26)
	await rise.finished

	# Gold flash
	var flash := ColorRect.new()
	flash.color = Color(1.0, 0.90, 0.42, 0.92)
	flash.z_index = 1450; flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(flash)
	var ft := create_tween()
	ft.tween_property(flash, "color:a", 0.0, 0.30); ft.finished.connect(flash.queue_free)

	# 5 circular rings fanning outward
	_jd_energy_burst(sc, Color(1.0, 0.80, 0.25), 4, 0.0, Vector2.ZERO, 1400)
	for ri in range(5):
		_spawn_evo_ring(sc, Color(1.0, 0.80, 0.25).lightened(0.15), 100.0 + ri * 70.0,
						4.2, 0.60, ri * 0.065, 1148, 4)

	await get_tree().create_timer(0.15).timeout
	var pulse := create_tween().set_loops(3)
	pulse.tween_property(card_view, "scale", Vector2(2.06, 2.06), 0.11)
	pulse.tween_property(card_view, "scale", Vector2(1.90, 1.90), 0.10)
	await pulse.finished

	spawn_sparkle_burst(sc, 26, [Color(1.0, 0.86, 0.34), Color.WHITE, Color(1.0, 0.66, 0.22)], self, 118.0)
	_spawn_impact_ring(sc, Color(1.0, 0.72, 0.18), 5)

	var attack_gain: int = 1 if cost < 3 else (3 if cost == 3 else 4)
	var defense_gain: int = 0 if cost == 1 else (2 if cost == 2 else (3 if cost == 3 else 4))
	var stat_text := Label.new()
	stat_text.text = "+%d ATK  +%d DEF\nSPECIAL ABILITY" % [attack_gain, defense_gain]
	stat_text.position = Vector2(240, 575); stat_text.size = Vector2(800, 84)
	stat_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stat_text.add_theme_font_size_override("font_size", ui_font(36))
	stat_text.add_theme_color_override("font_color", Color(1.0, 0.90, 0.42))
	stat_text.add_theme_color_override("font_shadow_color", Color.BLACK)
	stat_text.add_theme_constant_override("shadow_offset_x", 3)
	stat_text.add_theme_constant_override("shadow_offset_y", 3)
	stat_text.modulate.a = 0.0; stat_text.z_index = 1300; add_child(stat_text)

	var reveal := create_tween()
	reveal.tween_property(stat_text, "modulate:a", 1.0, 0.20)
	await reveal.finished
	await get_tree().create_timer(0.30).timeout

	spin.kill()
	var ret := create_tween().set_parallel(true)
	ret.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	ret.tween_property(card_view,     "position",   original_position, 0.28)
	ret.tween_property(card_view,     "scale",      original_scale,    0.28)
	ret.tween_property(dimmer,        "color:a",    0.0,               0.24)
	ret.tween_property(backdrop,      "modulate:a", 0.0,               0.22)
	ret.tween_property(glow,          "modulate:a", 0.0,               0.22)
	ret.tween_property(beam_root,     "modulate:a", 0.0,               0.22)
	ret.tween_property(hero_portrait, "modulate:a", 0.0,               0.22)
	ret.tween_property(title,         "modulate:a", 0.0,               0.20)
	ret.tween_property(stat_text,     "modulate:a", 0.0,               0.20)
	await ret.finished

	card_view.z_index = 0
	for n in [dimmer, backdrop, glow, beam_root, hero_portrait, title, stat_text]:
		if is_instance_valid(n): n.queue_free()
	busy = false

func play_platinum_evolution_animation(index: int, cost: int, player_side: bool) -> void:
	var area: Control = player_board_area if player_side else enemy_board_area
	if index < 0: return
	var card_view: CardView = find_card_view_for_board_index(area, index)
	if card_view == null: return
	var board: Array = player_board if player_side else enemy_board
	var follower: Dictionary = board[index]

	busy = true
	var old_music_db := music_player.volume_db if is_instance_valid(music_player) else -5.0
	if is_instance_valid(music_player):
		var duck := create_tween()
		duck.tween_property(music_player, "volume_db", old_music_db - 12.0, 0.28)
	play_sfx("evolve_cinematic")
	card_view.z_index = 1200
	var original_position := card_view.position
	var original_scale    := card_view.scale
	var sc  := Vector2(640.0, 360.0)
	var ctr := sc - card_view.size * 0.5 - area.global_position

	# Stage goes almost completely dark first — makes the incoming light hit harder
	var dimmer := ColorRect.new()
	dimmer.color = Color(0.0, 0.0, 0.0, 0.0)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer.z_index = 1092; add_child(dimmer)

	# Backdrop art starts invisible; surges to high opacity on impact
	var backdrop_art := TextureRect.new()
	backdrop_art.texture = CardArt.resolve(follower)
	backdrop_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backdrop_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop_art.modulate = Color(1.0, 1.0, 1.0, 0.0); backdrop_art.z_index = 1080; add_child(backdrop_art)

	# PRIMARY GLOW — tight, blinding white/silver source behind the card
	var glow_tex := _make_radial_glow_tex(Color(0.94, 0.96, 1.0), 680, 680)
	var glow := TextureRect.new()
	if glow_tex != null: glow.texture = glow_tex
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	glow.size = Vector2(680, 680); glow.position = sc - Vector2(340, 340)
	glow.z_index = 1098; glow.modulate.a = 0.0; glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

	# OUTER GLOW — wider, softer, gives depth and makes the whole screen feel lit
	var outer_tex := _make_radial_glow_tex(Color(0.78, 0.88, 1.0), 960, 960)
	var outer_glow := TextureRect.new()
	if outer_tex != null: outer_glow.texture = outer_tex
	outer_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	outer_glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	outer_glow.size = Vector2(960, 960); outer_glow.position = sc - Vector2(480, 480)
	outer_glow.z_index = 1095; outer_glow.modulate.a = 0.0
	outer_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(outer_glow)

	# 10 platinum/silver rotating beams — slower and more majestic
	var beam_root := Control.new()
	beam_root.position = sc; beam_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	beam_root.z_index = 1112; beam_root.modulate.a = 0.0; add_child(beam_root)
	for i in range(10):
		var beam := ColorRect.new()
		beam.color = Color(0.88, 0.94, 1.0, 0.42)
		beam.size = Vector2(4, 380); beam.position = Vector2(-2, -190)
		beam.pivot_offset = Vector2(2, 190)
		beam.rotation = TAU * float(i) / 10.0; beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
		beam_root.add_child(beam)
	var spin := create_tween().set_loops().bind_node(beam_root)
	spin.tween_property(beam_root, "rotation", TAU, 14.0).set_trans(Tween.TRANS_LINEAR)

	# Chromatic double title
	var title_sheen := Label.new()
	title_sheen.text = "PLATINUM ASCENSION"
	title_sheen.position = Vector2(158, 68); title_sheen.size = Vector2(970, 82)
	title_sheen.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_sheen.add_theme_font_size_override("font_size", ui_font(58))
	title_sheen.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0, 0.0))
	title_sheen.z_index = 1295; title_sheen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title_sheen)

	var title := Label.new()
	title.text = "PLATINUM ASCENSION"
	title.position = Vector2(160, 66); title.size = Vector2(970, 82)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(58))
	title.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.0))
	title.add_theme_color_override("font_shadow_color", Color(0.20, 0.40, 0.60, 0.95))
	title.add_theme_constant_override("shadow_offset_x", 4)
	title.add_theme_constant_override("shadow_offset_y", 4)
	title.z_index = 1300; title.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(title)

	# ── Phase 1: Rise — stage darkens, glow builds, card glides in ────────────
	var rise := create_tween().set_parallel(true)
	rise.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	rise.tween_property(dimmer,     "color:a",    0.92,            0.36)
	rise.tween_property(glow,       "modulate:a", 0.68,            0.55)
	rise.tween_property(outer_glow, "modulate:a", 0.36,            0.55)
	rise.tween_property(beam_root,  "modulate:a", 0.82,            0.60)
	rise.tween_property(card_view,  "position",   ctr,             0.45)
	rise.tween_property(card_view,  "scale",  Vector2(2.0, 2.0),  0.45)
	await rise.finished

	# ── Phase 2: IMPACT — the real platinum glow ──────────────────────────────
	# Art surges into view
	var art_surge := create_tween()
	art_surge.tween_property(backdrop_art, "modulate:a", 0.62, 0.18)

	# BLINDING white flash — full opacity, instant on, slow fade
	# This is the moment it "becomes" platinum — not a box, actual blinding light
	var flash := ColorRect.new()
	flash.color = Color(1.0, 1.0, 1.0, 1.0)
	flash.z_index = 1460; flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(flash)
	var ft := create_tween()
	ft.tween_property(flash, "color:a", 0.0, 0.44); ft.finished.connect(flash.queue_free)

	# Glow blooms at peak then settles
	var bloom := create_tween().set_parallel(true)
	bloom.tween_property(glow,       "scale",      Vector2(1.50, 1.50), 0.24)
	bloom.tween_property(glow,       "scale",      Vector2(1.00, 1.00), 0.24).set_delay(0.24)
	bloom.tween_property(outer_glow, "modulate:a", 0.80,                0.22)
	bloom.tween_property(outer_glow, "modulate:a", 0.40,                0.26).set_delay(0.22)

	# 7 true circular shockwave rings — platinum shockwave
	_jd_energy_burst(sc, Color(0.88, 0.94, 1.0), 4, 0.0, Vector2.ZERO, 1400)
	for ri in range(7):
		_spawn_evo_ring(sc, Color(0.88, 0.94, 1.0), 70.0 + ri * 58.0,
						6.0, 0.72, ri * 0.048, 1146, 4)

	# Title burns in
	var tt := create_tween().set_parallel(true)
	tt.tween_property(title,       "theme_override_colors/font_color:a", 1.0,  0.28)
	tt.tween_property(title_sheen, "theme_override_colors/font_color:a", 0.50, 0.28)
	await tt.finished

	# Card jolts — 4 loops, widest amplitude for Platinum
	var pulse := create_tween().set_loops(4)
	pulse.tween_property(card_view, "scale", Vector2(2.22, 2.22), 0.11)
	pulse.tween_property(card_view, "scale", Vector2(2.00, 2.00), 0.10)
	await pulse.finished

	# Title sheen drift
	var sheen := create_tween()
	sheen.tween_property(title_sheen, "position:x", title_sheen.position.x - 4, 0.55)
	sheen.tween_property(title_sheen, "position:x", title_sheen.position.x + 4, 0.55)

	# Second smaller glow pulse for lingering radiance
	var glow2 := create_tween().set_parallel(true)
	glow2.tween_property(glow, "scale", Vector2(1.22, 1.22), 0.18)
	glow2.tween_property(glow, "scale", Vector2(1.00, 1.00), 0.22).set_delay(0.18)

	# 40 white/silver sparkles — way more than other tiers
	spawn_sparkle_burst(sc, 40 if CardView.graphics_quality >= 1 else 14,
		[Color(1.0, 1.0, 1.0), Color(0.82, 0.92, 1.0), Color(1.0, 0.90, 0.55)], self, 145.0)
	_spawn_impact_ring(sc, Color(0.75, 0.90, 1.0), 5)

	var attack_gain: int = 1 if cost < 3 else (3 if cost == 3 else 4)
	var defense_gain: int = 0 if cost == 1 else (2 if cost == 2 else (3 if cost == 3 else 4))
	var stat_text := Label.new()
	stat_text.text = "+%d ATK  +%d DEF\nSPECIAL ABILITY" % [attack_gain, defense_gain]
	stat_text.position = Vector2(190, 586); stat_text.size = Vector2(900, 84)
	stat_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stat_text.add_theme_font_size_override("font_size", ui_font(38))
	stat_text.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	stat_text.add_theme_color_override("font_shadow_color", Color(0.15, 0.35, 0.55, 0.95))
	stat_text.add_theme_constant_override("shadow_offset_x", 3)
	stat_text.add_theme_constant_override("shadow_offset_y", 3)
	stat_text.modulate.a = 0.0; stat_text.z_index = 1300; add_child(stat_text)

	var reveal := create_tween()
	reveal.tween_property(stat_text, "modulate:a", 1.0, 0.22)
	await reveal.finished
	await get_tree().create_timer(0.38).timeout

	# ── Phase 3: Return ───────────────────────────────────────────────────────
	spin.kill()
	var ret := create_tween().set_parallel(true)
	ret.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	ret.tween_property(card_view,   "position",   original_position, 0.30)
	ret.tween_property(card_view,   "scale",      original_scale,    0.30)
	ret.tween_property(dimmer,      "color:a",    0.0,               0.26)
	ret.tween_property(backdrop_art,"modulate:a", 0.0,               0.24)
	ret.tween_property(glow,        "modulate:a", 0.0,               0.24)
	ret.tween_property(outer_glow,  "modulate:a", 0.0,               0.24)
	ret.tween_property(beam_root,   "modulate:a", 0.0,               0.22)
	ret.tween_property(title,       "theme_override_colors/font_color:a", 0.0, 0.20)
	ret.tween_property(title_sheen, "theme_override_colors/font_color:a", 0.0, 0.20)
	ret.tween_property(stat_text,   "modulate:a", 0.0,               0.20)
	await ret.finished

	card_view.z_index = 0
	for n in [dimmer, backdrop_art, glow, outer_glow, beam_root, title, title_sheen, stat_text]:
		if is_instance_valid(n): n.queue_free()
	if is_instance_valid(music_player):
		var restore := create_tween()
		restore.tween_property(music_player, "volume_db", old_music_db, 0.3)
	busy = false

# Stage effects are shared by human and AI progression. Special free evolutions
# keep their existing paths; the Phoenix never enters this system.
func _journey_bonus_allowed(unit: Dictionary, stage: int) -> bool:
	var rarity := str(unit.get("rarity", "Bronze")).strip_edges().to_lower()
	var cap := int({"gold": 1, "epic": 2, "legendary": 3, "platinum": 3, "signature platinum": 3}.get(rarity, 0))
	return stage >= 1 and stage <= cap

func _journey_stage_effect(unit: Dictionary, stage: int) -> String:
	if bool(unit.get("sponsor_finisher", false)): return ""
	if not _journey_bonus_allowed(unit, stage) or str(unit.get("name", "")) == "Phoenix Rising": return ""
	var faction := str(unit.get("faction", unit.get("class", "Neutral")))
	var unit_name := str(unit.get("name", ""))
	if stage == 1 and str(unit.get("rarity", "")).strip_edges().to_lower() == "gold":
		var gold_effects := {
			"Promise of Tomorrow": "draw",
			"Light Beyond Night": "heal_two",
			"Guardian Angel": "fortify",
			"Face Your Fear": "attack",
			"Rallying Flame": "recruit",
			"Heart of the Charge": "attack",
			"Measured Response": "fortify",
			"Keeper of Balance": "heal_two",
			"Tide of Acceptance": "heal_allies",
			"Bridge Builder": "progress",
			"Grand Design": "rally_attack",
			"Recovery Meeting": "heal_two",
			"Service Work": "rally_health",
			"Fresh Perspective": "draw",
			"Serenity Prayer": "heal_two",
			"Circle of Support": "rally_health",
			"Carry the Message": "draw",
			"No More Running": "rally_attack",
			"Stand Back Up": "fortify",
			"Let Go": "draw",
			"Respond, Don’t React": "fortify",
			"Follow Through": "progress",
			"Clear Direction": "progress",
			"Living in the Solution": "heal_two",
			"Visionary Planner": "draw",
			"Structured Plan": "refund",
			"Sunrise Session": "heal_two",
			"Battle Tested": "rally_attack",
			"Never Quit": "fortify",
			"Peaceful Harbor": "heal_two",
		}
		if gold_effects.has(unit_name): return str(gold_effects[unit_name])
	if str(unit.get("rarity", "")).strip_edges().to_lower() == "epic":
		var epic_effects := {
			"Renewed Faith": ["heal_two", "draw_two"],
			"Never Forgotten": ["draw", "rally"],
			"Last Stand": ["attack", "recruit_two"],
			"Controlled Burn": ["fortify", "strike"],
			"Voice of Reassurance": ["draw", "refund"],
			"Sanctuary Elder": ["heal_two", "heal_three"],
			"Finding Purpose": ["progress", "refund"],
			"Architect of Tomorrow": ["draw", "progress_two"],
			"Unbroken Fellowship": ["heal_two", "rally"],
			"Light After Loss": ["draw", "heal_three"],
			"Keep Coming Back": ["fortify", "rally_health"],
			"We Do Recover": ["heal_two", "draw_two"],
			"Pain Into Purpose": ["attack", "strike"],
			"Nothing Changes If Nothing Changes": ["rally_attack", "recruit_two"],
			"Against All Odds": ["fortify", "attack_two"],
			"Still Standing": ["fortify", "rally"],
			"Still Waters": ["heal_two", "heal_allies"],
			"Acceptance": ["draw", "heal_three"],
			"Peace in the Storm": ["fortify", "heal_three"],
			"Release Control": ["draw", "rally_health"],
			"Sponsor's Lesson": ["progress", "draw_two"],
			"Purpose Eternal": ["progress", "rally"],
			"Relentless Drive": ["attack", "strike"],
			"Battle Hardened": ["recruit", "rally"],
			"Healing Grace": ["heal_two", "draw_two"],
			"Sponsorship Chain": ["rally_health", "draw"],
			"Ninety Meetings": ["draw", "heal_three"],
			"Service Keeps Us Sober": ["rally_health", "rally"],
			"Together We Rise": ["rally_attack", "rally_health"],
		}
		if epic_effects.has(unit_name): return str(epic_effects[unit_name][stage - 1])
	if str(unit.get("rarity", "")).strip_edges().to_lower() == "legendary":
		var legendary_effects := {
			"New Beginning": ["heal_two", "draw_two", "rally"],
			"The Eternal Light": ["heal_two", "rally_health", "heal_four"],
			"Rise Together": ["recruit", "rally", "recruit_two"],
			"Moment of Clarity": ["fortify", "heal_allies", "unbreakable"],
			"Worldshaper": ["progress", "progress_two", "refund_two"],
			"World Shaper": ["progress", "progress_two", "refund_two"],
			"Rock Bottom": ["fortify", "draw_two", "heal_four"],
			"Never Alone": ["draw", "rally_health", "rally"],
			"Peace Beyond Fear": ["heal_two", "heal_allies", "unbreakable"],
			"The Architect": ["progress", "refund", "refund_two"],
			"Turning Point": ["draw", "progress_two", "refund_two"],
			"The Undaunted": ["recruit", "rally", "unbreakable"],
			"The Believer": ["heal_two", "draw_two", "heal_four"],
			"Finding Peace": ["heal_two", "heal_allies", "unbreakable"],
			"Renewed Resolve": ["fortify", "rally_health", "rally"],
			"The Unbreakable": ["recruit", "rally", "rally_two"],
		}
		if legendary_effects.has(unit_name): return str(legendary_effects[unit_name][stage - 1])
	if str(unit.get("rarity", "")).strip_edges().to_lower() in ["platinum", "signature platinum"]:
		var signature_effects := {
			"Rally the Free": ["recruit_two", "rally_two", "unbreakable"],
			"Inner Peace": ["heal_four", "heal_allies", "unbreakable"],
			"The Sponsor": ["sponsee_one", "draw_two", "rally_two"],
			"Lyra, Voice of Dawn": ["heal_two", "draw", "rally"],
		}
		if signature_effects.has(unit_name): return str(signature_effects[unit_name][stage - 1])
	match faction:
		"Courage": return ["attack", "recruit", "strike"][stage - 1]
		"Hope": return ["heal", "draw", "draw_two"][stage - 1]
		"Serenity": return ["heal", "fortify", "heal_three"][stage - 1]
		"Purpose": return ["progress", "fortify", "rally"][stage - 1]
		_: return ["fortify", "draw", "refund"][stage - 1]

func _journey_effect_text(effect: String) -> String:
	return str({"sponsee_one":"Summon a class-path Sponsee if space permits.", "unbreakable":"Gain Unbreakable: cannot be attacked or take combat damage.", "heal_four":"Restore 4 leader defense.", "refund_two":"Restore up to 2 PP.", "rally_two":"Give other allied followers +2/+2.", "attack_two":"Gain +2 Attack.", "progress_two":"Gain 2 Progress.", "recruit_two":"Summon two 1/1 Courage Newcomers if space permits.", "attack":"Gain +1 Attack.", "recruit":"Summon a 1/1 Courage Newcomer if space permits.", "strike":"Deal 2 damage to the enemy leader.", "heal":"Restore 1 leader defense.", "heal_three":"Restore 3 leader defense.", "heal_two":"Restore 2 leader defense.", "heal_allies":"Restore 2 Health to other allied followers.", "rally_attack":"Give other allied followers +1 Attack.", "rally_health":"Give other allied followers +1 Health.", "draw":"Draw a card.", "draw_two":"Draw two cards.", "fortify":"Gain +1 Health.", "progress":"Gain 1 Progress.", "rally":"Give other allied followers +1/+1.", "refund":"Restore up to 1 PP."}.get(effect, ""))

func _journey_resolve_stage(unit: Dictionary, stage: int, player_side: bool) -> void:
	if str(unit.get("ability","")) == "sl_darkness":
		if not bool(unit.get("sl_evolve_bonus",false)):
			unit["sl_evolve_bonus"] = true
			for ally in _sl_allies(player_side): _hope_buff(ally,2,2)
		return
	if str(unit.get("ability","")) == "sl_significance":
		if not bool(unit.get("sl_evolve_bonus",false)):
			unit["sl_evolve_bonus"] = true
			unit["unbreakable"] = true
			_sl_fx_notice(player_side, "UNBREAKABLE")
		return
	var effect := _journey_stage_effect(unit, stage)
	if effect.is_empty(): return
	var board: Array = player_board if player_side else enemy_board
	match effect:
		"attack", "attack_two": unit["attack"] = int(unit.get("attack", 0)) + (2 if effect == "attack_two" else 1)
		"fortify":
			unit["max_health"] = int(unit.get("max_health", unit.get("health", 0))) + 1
			unit["health"] = int(unit.get("health", 0)) + 1
		"recruit", "recruit_two":
			for i in range(2 if effect == "recruit_two" else 1):
				if follower_count(board) >= MAX_BOARD: break
				var recruit := card("Courage Newcomer",1,1,1,"Courage","Bronze","",0,"","road")
				recruit["summoned_turn"] = turn_number
				_wf_enter(board, recruit, player_side)
				if player_side: player_courage_entered += 1
				else: enemy_courage_entered += 1
		"strike":
			if player_side: enemy_health -= 2
			else: player_health -= 2
		"sponsee_one": await create_sponsee(player_side)
		"unbreakable": unit["unbreakable"] = true
		"heal", "heal_two", "heal_three", "heal_four":
			var amount := int({"heal": 1, "heal_two": 2, "heal_three": 3, "heal_four": 4}[effect])
			var before := player_health if player_side else enemy_health
			if player_side: player_health = mini(player_max_defense, player_health + amount)
			else: enemy_health = mini(enemy_max_defense, enemy_health + amount)
			await _trigger_on_leader_healed(player_side)
		"draw", "draw_two":
			for i in range(2 if effect == "draw_two" else 1):
				draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		"progress", "progress_two": add_progress(player_side, 2 if effect == "progress_two" else 1)
		"rally", "rally_two":
			var bonus := 2 if effect == "rally_two" else 1
			for ally in board:
				if is_same(ally, unit) or _wf_effect_immune(ally) or bool(ally.get("is_amulet", false)) or int(ally.get("health", 0)) <= 0: continue
				ally["attack"] = int(ally.get("attack", 0)) + bonus
				ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + bonus
				ally["health"] = int(ally.get("health", 0)) + bonus
		"heal_allies", "rally_attack", "rally_health":
			for ally in board:
				if is_same(ally, unit) or _wf_effect_immune(ally) or bool(ally.get("is_amulet", false)) or int(ally.get("health", 0)) <= 0: continue
				if effect == "rally_attack":
					ally["attack"] = int(ally.get("attack", 0)) + 1
				elif effect == "rally_health":
					ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
					ally["health"] = int(ally.get("health", 0)) + 1
				else:
					ally["health"] = mini(int(ally.get("max_health", ally.get("health", 0))), int(ally.get("health", 0)) + 2)
		"refund", "refund_two":
			var refund_amount := 2 if effect == "refund_two" else 1
			if player_side: player_mana = mini(player_max_mana, player_mana + refund_amount)
			else: enemy_mana = mini(enemy_max_mana, enemy_mana + refund_amount)
	await show_vfx(_journey_effect_text(effect), area_center(player_side), class_accent_color(str(unit.get("faction", "Neutral"))))
	check_winner()

func resolve_awakened_ability(follower: Dictionary, player_side: bool) -> void:
	var faction: String = str(follower.get("faction", "Universal"))
	if faction == "Serenity":
		if player_side:
			player_health = mini(player_max_defense, player_health + 3)
		else:
			enemy_health = mini(enemy_max_defense, enemy_health + 3)
		await show_vfx("AWAKENED: HEAL 3", player_leader.global_position if player_side else enemy_leader.global_position, Color(0.42, 1.0, 0.62))
	elif faction == "Courage":
		if player_side:
			enemy_health -= 2
		else:
			player_health -= 2
		await show_vfx("AWAKENED: DEAL 2", enemy_leader.global_position if player_side else player_leader.global_position, Color(1.0, 0.35, 0.22))
	elif faction == "Purpose":
		var board: Array = player_board if player_side else enemy_board
		for ally in board:
			ally["attack"] = int(ally.get("attack", 0)) + 1
			ally["health"] = int(ally.get("health", 0)) + 1
			ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
		await show_vfx("AWAKENED: ALL ALLIES +1/+1", area_center(player_side), Color(1.0, 0.85, 0.30))
	elif faction == "Hope":
		for i in range(2):
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		await show_vfx("AWAKENED: DRAW 2", Vector2(520, 475 if player_side else 70), Color(0.70, 0.58, 1.0))
	else:
		if player_side:
			_architect_gain_max_pp(true, 1)
			player_mana = mini(player_max_mana, player_mana + 1)
		else:
			_architect_gain_max_pp(false, 1)
			enemy_mana = mini(enemy_max_mana, enemy_mana + 1)
		await show_vfx("AWAKENED: +1 MAX PP", player_leader.global_position if player_side else enemy_leader.global_position, Color(0.55, 0.85, 1.0))
	check_winner()

func area_center(player_side: bool) -> Vector2:
	var area: Control = player_board_area if player_side else enemy_board_area
	return area.global_position + area.size * 0.5

func _prestige_style(bg: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	return style

func make_leader(label_text: String, pos: Vector2, player_side: bool) -> Button:
	# Portrait-shaped leader — taller than wide, no boxy frame, no scrim.
	# The organic aura glow (added by _start_leader_class_aura) extends beyond
	# the portrait edges so the character feels like they're standing on the
	# field rather than sitting in a box.
	const LW := 180.0; const LH := 180.0
	var leader := Button.new()
	leader.position = pos
	leader.size = Vector2(LW, LH)
	leader.text = ""
	leader.clip_contents = true
	leader.focus_mode = Control.FOCUS_NONE

	var style_empty := StyleBoxEmpty.new()
	leader.add_theme_stylebox_override("normal", _prestige_style(Color("171410"), Color("9d8051")))
	leader.add_theme_stylebox_override("hover", _prestige_style(Color("252017"), Color("e5bd69")))
	leader.add_theme_stylebox_override("pressed", _prestige_style(Color("252017"), Color("e5bd69")))
	leader.add_theme_stylebox_override("focus",   style_empty)

	var lv := _LeaderView.new()
	lv.name = "LeaderPortrait"
	lv.position = Vector2.ZERO
	lv.size = Vector2(LW, 152)
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	leader.add_child(lv)

	# Name floats at the bottom with a strong drop shadow — no backing panel,
	# no scrim box, no accent line.  It reads against any background because
	# of the shadow, and doesn't create a rectangular "frame" feel.
	var name_label := Label.new()
	name_label.name = "NameLabel"
	name_label.text = label_text
	name_label.position = Vector2(0, LH - 28)
	name_label.size = Vector2(LW, 28)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.add_theme_stylebox_override("normal", _prestige_style(Color("101318"), Color("776344")))
	name_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.70))
	name_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.96))
	name_label.add_theme_constant_override("shadow_offset_x", 2)
	name_label.add_theme_constant_override("shadow_offset_y", 2)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	leader.add_child(name_label)
	return leader

func _make_header_pill_button(label_text: String, pos: Vector2) -> Button:
	var button := Button.new()
	button.text = label_text
	button.position = pos
	button.size = Vector2(92, 34)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", ui_font(13))
	button.add_theme_color_override("font_color", Color(0.88, 0.94, 0.98))
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.91, 0.62))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("17191e")
	normal.border_color = Color("776344")
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(5)
	button.add_theme_stylebox_override("normal", normal)
	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("30291f")
	hover.border_color = Color(0.96, 0.83, 0.45, 0.85)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	return button

func make_hp_label(pos: Vector2, accent: Color = Color(1.0, 0.66, 0.56)) -> Label:
	# A compact badge meant to hang off the corner of a leader frame, so HP
	# reads as part of the portrait rather than a loose floating number.
	var label := Label.new(); label.position = pos; label.size = Vector2(180, 28); label.mouse_filter = Control.MOUSE_FILTER_IGNORE; label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; label.add_theme_font_size_override("font_size", ui_font(16))
	label.add_theme_color_override("font_color", Color(1.0, 0.93, 0.90))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	var style := StyleBoxFlat.new(); style.bg_color = Color(0.42, 0.05, 0.08, 0.96); style.border_color = Color("e5bd69"); style.set_border_width_all(2); style.set_corner_radius_all(6); style.shadow_color = Color(0, 0, 0, 0.6); style.shadow_size = 3; label.add_theme_stylebox_override("normal", _prestige_style(Color("241c20"), accent))
	return label


func start_online_host_match() -> void:
	_immersion_reset()
	print("ONLINE start_online_host_match: role=%s class=%s enemy=%s seed=%d" % [online_role, selected_class, enemy_class, online_seed])
	seed(online_seed)
	game_over=false; busy=false; selected_attacker=-1; selected_evolution_cost=0
	player_evolutions_used=[false,false,false,false]; enemy_evolutions_used=[false,false,false,false]
	player_health=STARTING_HEALTH; enemy_health=STARTING_HEALTH
	player_mana=0; player_max_mana=0; enemy_mana=0; enemy_max_mana=0; turn_number=0
	player_momentum=0; enemy_momentum=0; momentum_used_this_turn=false
	player_followers_entered = 0; enemy_followers_entered = 0
	player_p_step_count = 0; enemy_p_step_count = 0
	player_p_next_discount = 0; enemy_p_next_discount = 0
	player_renewal = 0; enemy_renewal = 0
	_s_player = {}; _s_enemy = {}
	player_believer_active = false; enemy_believer_active = false
	player_trail_turn = -1; enemy_trail_turn = -1
	_dawn_seq_player_stage = 0; _dawn_seq_enemy_stage = 0
	player_bonus_pp = 0; enemy_bonus_pp = 0
	player_architect_active = false; enemy_architect_active = false
	player_rally_active = false; enemy_rally_active = false
	player_unbreakable_called = false; enemy_unbreakable_called = false
	player_max_defense = STARTING_HEALTH; enemy_max_defense = STARTING_HEALTH
	player_courage_destroyed = 0; enemy_courage_destroyed = 0
	player_hand.clear(); enemy_hand.clear(); player_board.clear(); enemy_board.clear(); player_relapse.clear(); enemy_relapse.clear()
	phoenix_pending_player = false; phoenix_pending_enemy = false; phoenix_tier_player = 1; phoenix_tier_enemy = 1
	phoenix_journey_player.clear(); phoenix_journey_enemy.clear()
	# Reset per-match seq counters so stale-state guards start from zero
	_online_send_seq = 0; _online_last_applied_seq = 0
	player_deck = prepare_balanced_draw_order(build_deck_for_mode(selected_class, player_deck_mode))
	enemy_deck = prepare_balanced_draw_order(build_deck_for_mode(enemy_class, enemy_deck_mode, false))
	if player_deck.is_empty() or enemy_deck.is_empty():
		safe_set_text(status_label,"Could not load a selected deck. Return home and start a new match.")
		_update_online_status("Deck load failed")
		await NetworkManager.send_game({"event":"deck_load_failed"})
		return
	for i in range(4):
		draw_card(player_deck,player_hand); draw_card(enemy_deck,enemy_hand)
	player_goes_first=true
	update_leaders(); refresh_ui(); set_battle_music("battle_early_v2")
	_update_online_status("Dealing opening hands…")
	await get_tree().create_timer(1.0).timeout
	print("ONLINE start_online_host_match: sending initial_state (hand=%d enemy_hand=%d)" % [player_hand.size(), enemy_hand.size()])
	await NetworkManager.send_game({"event":"initial_state","state":serialize_online_state()})
	safe_set_text(status_label,"Opening hand — both players choose a Second Chance.")
	_update_online_status("Mulligan phase")
	show_second_chance()

func serialize_online_state() -> Dictionary:
	return {
		"player_health":player_health,"enemy_health":enemy_health,
		"player_mana":player_mana,"enemy_mana":enemy_mana,
		"player_max_mana":player_max_mana,"enemy_max_mana":enemy_max_mana,
		"turn_number":turn_number,"player_deck":player_deck,"enemy_deck":enemy_deck,
		"player_hand":player_hand,"enemy_hand":enemy_hand,
		"player_board":player_board,"enemy_board":enemy_board,
		"player_relapse":player_relapse,"enemy_relapse":enemy_relapse,
		"player_p_step_count":player_p_step_count,"enemy_p_step_count":enemy_p_step_count,
		"player_p_next_discount":player_p_next_discount,"enemy_p_next_discount":enemy_p_next_discount,
		"s_player":_s_player,"s_enemy":_s_enemy,
		"player_renewal":player_renewal,"enemy_renewal":enemy_renewal,
		"player_believer_active":player_believer_active,"enemy_believer_active":enemy_believer_active,
		"player_trail_turn":player_trail_turn,"enemy_trail_turn":enemy_trail_turn,
		"dawn_player":_dawn_seq_player_stage,"dawn_enemy":_dawn_seq_enemy_stage,
		"player_bonus_pp":player_bonus_pp,"enemy_bonus_pp":enemy_bonus_pp,
		"player_architect_active":player_architect_active,"enemy_architect_active":enemy_architect_active,
		"player_rally_active":player_rally_active,"enemy_rally_active":enemy_rally_active,
		"player_followers_entered":player_followers_entered,"enemy_followers_entered":enemy_followers_entered,
		"player_unbreakable_called":player_unbreakable_called,"enemy_unbreakable_called":enemy_unbreakable_called,
		"player_max_defense":player_max_defense,"enemy_max_defense":enemy_max_defense,
		"player_courage_destroyed":player_courage_destroyed,"enemy_courage_destroyed":enemy_courage_destroyed,
		"player_momentum":player_momentum,"enemy_momentum":enemy_momentum,
		"player_evolutions_used":player_evolutions_used,"enemy_evolutions_used":enemy_evolutions_used,
		"player_courage_entered":player_courage_entered,
		"enemy_courage_entered":enemy_courage_entered,
		"player_progress_counters":player_progress_counters,
		"enemy_progress_counters":enemy_progress_counters,
		"player_daily_progress_three_triggered":player_daily_progress_three_triggered,
		"enemy_daily_progress_three_triggered":enemy_daily_progress_three_triggered,
		"player_life_rebuilt":player_life_rebuilt,
		"enemy_life_rebuilt":enemy_life_rebuilt,
		"player_purpose_evolves":player_purpose_evolves,
		"enemy_purpose_evolves":enemy_purpose_evolves,
		"player_pending_temp_pp":player_pending_temp_pp,
		"enemy_pending_temp_pp":enemy_pending_temp_pp,
		"player_walking_free_active":player_walking_free_active,
		"enemy_walking_free_active":enemy_walking_free_active,
		"player_courage_recovery_milestone":player_courage_recovery_milestone,
		"enemy_courage_recovery_milestone":enemy_courage_recovery_milestone,
		"player_courage_recovery_evolved":player_courage_recovery_evolved,
		"enemy_courage_recovery_evolved":enemy_courage_recovery_evolved,
		"player_hope_recovery_milestone":player_hope_recovery_milestone,
		"enemy_hope_recovery_milestone":enemy_hope_recovery_milestone,
		"player_hope_recovery_evolved":player_hope_recovery_evolved,
		"enemy_hope_recovery_evolved":enemy_hope_recovery_evolved,
		"player_attacked_this_turn":player_attacked_this_turn,
		"enemy_attacked_this_turn":enemy_attacked_this_turn,
		"phoenix_pending_player":phoenix_pending_player,
		"phoenix_pending_enemy":phoenix_pending_enemy,
		"phoenix_tier_player":phoenix_tier_player,
		"phoenix_tier_enemy":phoenix_tier_enemy,
		"phoenix_journey_player":phoenix_journey_player,
		"phoenix_journey_enemy":phoenix_journey_enemy,
		"selected_class":selected_class,"enemy_class":enemy_class,"game_over":game_over,"turn_owner":online_role if player_turn_active else ("join" if online_role=="host" else "host")
	}

func apply_online_state(remote: Dictionary, defer_turn_refresh: bool = false) -> bool:
	if remote.is_empty() or game_over:
		return false
	# Stale-snapshot guard: if this snapshot carries a _sync_seq lower than the
	# last one we applied, it arrived out-of-order (e.g. a late-delivered "state"
	# from two turns ago) and must be dropped to avoid rolling back game state.
	var incoming_seq := int(remote.get("_sync_seq", 0))
	if incoming_seq > 0 and incoming_seq <= _online_last_applied_seq:
		print("ONLINE apply_online_state: SKIP stale seq=%d (last_applied=%d)" % [incoming_seq, _online_last_applied_seq])
		return false
	if incoming_seq > 0:
		_online_last_applied_seq = incoming_seq
	print("ONLINE apply_online_state: seq=%d turn_owner=%s player_turn_active=%s" % [incoming_seq, str(remote.get("turn_owner","")), str(player_turn_active)])
	online_applying_state=true
	var previous_class := selected_class
	var previous_enemy_class := enemy_class
	player_health=int(remote.get("enemy_health",STARTING_HEALTH)); enemy_health=int(remote.get("player_health",STARTING_HEALTH))
	player_mana=int(remote.get("enemy_mana",0)); enemy_mana=int(remote.get("player_mana",0))
	player_max_mana=int(remote.get("enemy_max_mana",0)); enemy_max_mana=int(remote.get("player_max_mana",0))
	turn_number=int(remote.get("turn_number",0))
	player_deck=remote.get("enemy_deck",[]).duplicate(true); enemy_deck=remote.get("player_deck",[]).duplicate(true)
	player_hand=remote.get("enemy_hand",[]).duplicate(true); enemy_hand=remote.get("player_hand",[]).duplicate(true)
	player_board=remote.get("enemy_board",[]).duplicate(true); enemy_board=remote.get("player_board",[]).duplicate(true)
	player_p_step_count = int(remote.get("enemy_p_step_count", 0)); enemy_p_step_count = int(remote.get("player_p_step_count", 0))
	player_p_next_discount = int(remote.get("enemy_p_next_discount", 0)); enemy_p_next_discount = int(remote.get("player_p_next_discount", 0))
	_s_player = remote.get("s_enemy", {}).duplicate(true); _s_enemy = remote.get("s_player", {}).duplicate(true)
	player_renewal = int(remote.get("enemy_renewal", 0)); enemy_renewal = int(remote.get("player_renewal", 0))
	player_believer_active = bool(remote.get("enemy_believer_active", false)); enemy_believer_active = bool(remote.get("player_believer_active", false))
	player_trail_turn = int(remote.get("enemy_trail_turn", -1)); enemy_trail_turn = int(remote.get("player_trail_turn", -1))
	_dawn_seq_player_stage = int(remote.get("dawn_enemy", 0)); _dawn_seq_enemy_stage = int(remote.get("dawn_player", 0))
	player_bonus_pp = int(remote.get("enemy_bonus_pp", 0)); enemy_bonus_pp = int(remote.get("player_bonus_pp", 0))
	player_architect_active = bool(remote.get("enemy_architect_active", false)); enemy_architect_active = bool(remote.get("player_architect_active", false))
	player_rally_active = bool(remote.get("enemy_rally_active", false)); enemy_rally_active = bool(remote.get("player_rally_active", false))
	player_followers_entered = int(remote.get("enemy_followers_entered", 0)); enemy_followers_entered = int(remote.get("player_followers_entered", 0))
	player_unbreakable_called = bool(remote.get("enemy_unbreakable_called", false)); enemy_unbreakable_called = bool(remote.get("player_unbreakable_called", false))
	player_max_defense = int(remote.get("enemy_max_defense", STARTING_HEALTH)); enemy_max_defense = int(remote.get("player_max_defense", STARTING_HEALTH))
	player_courage_destroyed = int(remote.get("enemy_courage_destroyed", 0)); enemy_courage_destroyed = int(remote.get("player_courage_destroyed", 0))
	player_relapse=remote.get("enemy_relapse",[]).duplicate(true); enemy_relapse=remote.get("player_relapse",[]).duplicate(true)
	player_momentum=int(remote.get("enemy_momentum",0)); enemy_momentum=int(remote.get("player_momentum",0))
	var remote_player_evos: Array = remote.get("enemy_evolutions_used", [false, false, false, false])
	var remote_enemy_evos: Array = remote.get("player_evolutions_used", [false, false, false, false])

	player_evolutions_used = []
	enemy_evolutions_used = []

	for value in remote_player_evos:
		player_evolutions_used.append(bool(value))

	for value in remote_enemy_evos:
		enemy_evolutions_used.append(bool(value))
	player_courage_entered = int(remote.get("enemy_courage_entered", player_courage_entered))
	enemy_courage_entered = int(remote.get("player_courage_entered", enemy_courage_entered))
	player_progress_counters = int(remote.get("enemy_progress_counters", player_progress_counters))
	enemy_progress_counters = int(remote.get("player_progress_counters", enemy_progress_counters))
	player_daily_progress_three_triggered = bool(remote.get("enemy_daily_progress_three_triggered", player_daily_progress_three_triggered))
	enemy_daily_progress_three_triggered = bool(remote.get("player_daily_progress_three_triggered", enemy_daily_progress_three_triggered))
	player_life_rebuilt = bool(remote.get("enemy_life_rebuilt", player_life_rebuilt))
	enemy_life_rebuilt = bool(remote.get("player_life_rebuilt", enemy_life_rebuilt))
	player_purpose_evolves = int(remote.get("enemy_purpose_evolves", player_purpose_evolves))
	enemy_purpose_evolves = int(remote.get("player_purpose_evolves", enemy_purpose_evolves))
	player_pending_temp_pp = int(remote.get("enemy_pending_temp_pp", player_pending_temp_pp))
	enemy_pending_temp_pp = int(remote.get("player_pending_temp_pp", enemy_pending_temp_pp))
	player_walking_free_active = bool(remote.get("enemy_walking_free_active", player_walking_free_active))
	enemy_walking_free_active = bool(remote.get("player_walking_free_active", enemy_walking_free_active))
	player_courage_recovery_milestone = bool(remote.get("enemy_courage_recovery_milestone", player_courage_recovery_milestone))
	enemy_courage_recovery_milestone = bool(remote.get("player_courage_recovery_milestone", enemy_courage_recovery_milestone))
	player_courage_recovery_evolved = bool(remote.get("enemy_courage_recovery_evolved", player_courage_recovery_evolved))
	enemy_courage_recovery_evolved = bool(remote.get("player_courage_recovery_evolved", enemy_courage_recovery_evolved))
	player_hope_recovery_milestone = bool(remote.get("enemy_hope_recovery_milestone", player_hope_recovery_milestone))
	enemy_hope_recovery_milestone = bool(remote.get("player_hope_recovery_milestone", enemy_hope_recovery_milestone))
	player_hope_recovery_evolved = bool(remote.get("enemy_hope_recovery_evolved", player_hope_recovery_evolved))
	enemy_hope_recovery_evolved = bool(remote.get("player_hope_recovery_evolved", enemy_hope_recovery_evolved))
	player_attacked_this_turn = bool(remote.get("enemy_attacked_this_turn", player_attacked_this_turn))
	enemy_attacked_this_turn = bool(remote.get("player_attacked_this_turn", enemy_attacked_this_turn))
	phoenix_pending_player = bool(remote.get("phoenix_pending_enemy", phoenix_pending_player))
	phoenix_pending_enemy = bool(remote.get("phoenix_pending_player", phoenix_pending_enemy))
	phoenix_tier_player = int(remote.get("phoenix_tier_enemy", phoenix_tier_player))
	phoenix_tier_enemy = int(remote.get("phoenix_tier_player", phoenix_tier_enemy))
	phoenix_journey_player = remote.get("phoenix_journey_enemy", {}).duplicate(true)
	phoenix_journey_enemy = remote.get("phoenix_journey_player", {}).duplicate(true)
	selected_class=str(remote.get("enemy_class",selected_class)); enemy_class=str(remote.get("selected_class",enemy_class))
	game_over=bool(remote.get("game_over",false))
	var owner_role := str(remote.get("turn_owner", ""))
	if not owner_role.is_empty():
		player_turn_active = owner_role == online_role
		busy = not player_turn_active
	print("ONLINE state copied: turn=%d" % turn_number)
	# Do not recreate portrait textures, shaders and looping tweens on every packet.
	if previous_class != selected_class or previous_enemy_class != enemy_class or not player_leader.has_meta("wf_portrait_class") or not enemy_leader.has_meta("wf_portrait_class"):
		update_leaders()
	if not defer_turn_refresh or not player_turn_active:
		print("ONLINE state: refreshing UI")
		refresh_ui()
	online_applying_state = false
	print("ONLINE state applied")
	return true

func send_online_snapshot(event_name: String="state") -> void:
	if online_mode and not online_applying_state and not game_over:
		_online_send_seq += 1
		var state := serialize_online_state().duplicate(true)
		state["_sync_seq"] = _online_send_seq
		print("ONLINE send_online_snapshot: event=%s seq=%d turn_owner=%s" % [event_name, _online_send_seq, str(state.get("turn_owner","?"))])
		await NetworkManager.send_game({"event":event_name,"state":state})

func _on_online_game_message(payload: Dictionary) -> void:
	if not online_mode: return
	var event_name:=str(payload.get("event",""))
	print("ONLINE _on_online_game_message: event=%s role=%s match_started=%s" % [event_name, online_role, str(online_match_started)])
	match event_name:
		"deck_load_failed":
			online_waiting_for_initial = false
			safe_set_text(status_label,"Opponent could not load the match decks. Return home and create a new room.")
			_update_online_status("Deck load failed")
		"initial_state":
			if online_role=="join" and online_waiting_for_initial:
				print("ONLINE initial_state: applying — hand_size=%d" % (payload.get("state",{}) as Dictionary).get("enemy_hand",[]).size())
				# Reset seq counters for the new match before applying
				_online_send_seq = 0; _online_last_applied_seq = 0
				_immersion_reset()
				apply_online_state(payload.get("state",{})); online_waiting_for_initial=false
				play_leader_voice()
				refresh_battlefield_theme()
				_update_online_status("Mulligan phase")
				safe_set_text(status_label,"Opening hand — choose your Second Chance."); show_second_chance()
		"mulligan_sync":
			# Targeted post-mulligan sync: update ONLY the zones the opponent
			# owns (their hand and deck after their Second Chance swaps).
			# apply_online_state must NOT be used here — it would overwrite
			# our own player_hand / player_deck with the sender's stale copy.
			var new_eh: Array = payload.get("enemy_hand", []) if payload.get("enemy_hand", []) is Array else []
			var new_ed: Array = payload.get("enemy_deck", []) if payload.get("enemy_deck", []) is Array else []
			if not new_eh.is_empty():
				enemy_hand = new_eh.duplicate(true)
				enemy_deck = new_ed.duplicate(true)
				print("ONLINE mulligan_sync: enemy_hand=%d enemy_deck=%d — opponent's Second Chance applied" % [enemy_hand.size(), enemy_deck.size()])
				refresh_ui()
			else:
				print("ONLINE mulligan_sync: empty payload — skipping")
		"snapshot":
			print("ONLINE snapshot: applying state update")
			apply_online_state(payload.get("state",{}))
		"battle_begin":
			if online_match_started:
				return
			print("ONLINE battle_begin: first_role=%s our_role=%s" % [str(payload.get("first_role","host")), online_role])
			online_match_started=true
			_sync_wait_elapsed = 0.0  # disarm the watchdog
			var first_role:=str(payload.get("first_role","host"))
			player_goes_first = online_role == first_role
			if online_role==first_role:
				_update_online_status("Your turn")
				safe_set_text(status_label,"You take the first turn."); start_player_turn()
			else:
				player_turn_active=false; busy=true
				_update_online_status("Opponent's turn")
				_immersion_turn_banner(false)
				safe_set_text(status_label,"Opponent takes the first turn."); refresh_ui()
		"state":
			if not player_turn_active:
				print("ONLINE state: applying mid-turn opponent snapshot")
				apply_online_state(payload.get("state",{}))
		"end_turn":
			print("ONLINE end_turn: applying — will start_player_turn=%s" % str(not player_turn_active))
			if player_turn_active or not apply_online_state(payload.get("state",{}), true):
				return
			if player_turn_active:
				busy=true
				_update_online_status("Your turn")
				print("ONLINE handoff: starting local turn")
				await start_player_turn()
				print("ONLINE handoff: local turn initialized")
			else:
				_update_online_status("Opponent's turn")
				_immersion_turn_banner(false)
				safe_set_text(status_label,"Opponent's turn...")
				refresh_ui()
		"game_over":
			print("ONLINE game_over: applying final state")
			if apply_online_state(payload.get("state",{})):
				_finish_match(not bool(payload.get("winner_is_sender", true)), true)
		"opponent_left":
			print("ONLINE opponent_left")
			player_turn_active=false; busy=true
			_update_online_status("Disconnected")
			safe_set_text(status_label,"Your opponent disconnected.")

func _on_online_disconnected(reason: String) -> void:
	if online_mode:
		print("ONLINE disconnected: %s" % reason)
		player_turn_active=false; busy=true
		_update_online_status("Disconnected")
		safe_set_text(status_label,"Online match disconnected: %s" % reason)

## ── Online sync HUD & recovery helpers ───────────────────────────────────

func _build_online_status_hud() -> void:
	## Thin status strip along the very top of the screen showing live sync
	## state.  Non-interactive — mouse clicks pass through it.
	if is_instance_valid(_online_status_label):
		return
	_online_status_label = Label.new()
	_online_status_label.position = Vector2(850, 10)
	_online_status_label.size = Vector2(200, 34)
	_online_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_online_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_online_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_online_status_label.z_index = 500
	var font_size := 11
	_online_status_label.add_theme_font_size_override("font_size", font_size)
	_online_status_label.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0, 0.80))
	_online_status_label.add_theme_color_override("font_shadow_color", Color(0,0,0,0.9))
	_online_status_label.add_theme_constant_override("shadow_offset_x", 1)
	_online_status_label.add_theme_constant_override("shadow_offset_y", 1)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.06, 0.12, 0.72)
	sb.set_border_width_all(0)
	_online_status_label.add_theme_stylebox_override("normal", sb)
	safe_add_child(self, _online_status_label)
	_update_online_status("Connecting…")
func _find_card_for_test(card_id: String) -> Dictionary:
	var sl := _sl_card(card_id)
	if not sl.is_empty(): return sl
	var normalized_id := card_id.strip_edges().to_lower()

	# First try cards that already carry their JD id in battle data.
	var matches := _build_deck_from_id_list([normalized_id])
	if not matches.is_empty():
		return Dictionary(matches[0]).duplicate(true)

	# Older battle cards do not all carry their JD id.
	# Use cards.json to translate JD id -> card name, then find it by name.
	var file := FileAccess.open("res://data/cards.json", FileAccess.READ)

	if file != null:
		var parsed: Variant = JSON.parse_string(file.get_as_text())

		if parsed is Array:
			for entry in parsed:
				if entry is Dictionary:
					var catalog_id := str(entry.get("id", "")).strip_edges().to_lower()

					if catalog_id == normalized_id:
						var catalog_name := str(entry.get("name", "")).strip_edges()
						var by_name := _build_deck_from_id_list([catalog_name])

						if not by_name.is_empty():
							return Dictionary(by_name[0]).duplicate(true)

						break

	# Battle-only token.
	if normalized_id == "jd-211":
		return card(
			"Inspired Volunteer",
			2,
			2,
			3,
			"Hope",
			"Token",
			"heal_grows",
			0,
			"Whenever your leader is healed, gain +1/+1.",
			"hands",
			"jd-211"
		)

	return {}
func _update_online_status(msg: String) -> void:
	if is_instance_valid(_online_status_label):
		_online_status_label.text = "  ◈  %s" % msg

func _show_sync_failure_panel(reason: String) -> void:
	## Full-screen blocker shown when battle_begin never arrives within the
	## watchdog timeout.  Lets the player return to the lobby cleanly.
	if not is_inside_tree(): return
	var layer := ColorRect.new()
	layer.color = Color(0.0, 0.0, 0.0, 0.88)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.z_index = 4096
	if not safe_add_child(self, layer): return

	var title := Label.new()
	title.text = "CONNECTION ISSUE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.position = Vector2(0, 160); title.size = Vector2(720, 56)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(1.0, 0.40, 0.40))
	layer.add_child(title)

	var body := Label.new()
	body.text = reason
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.position = Vector2(80, 230); body.size = Vector2(560, 200)
	body.add_theme_font_size_override("font_size", 15)
	body.add_theme_color_override("font_color", Color(0.85, 0.88, 0.95))
	layer.add_child(body)

	var btn := Button.new()
	btn.text = "Return to Lobby"
	btn.position = Vector2(235, 450); btn.size = Vector2(250, 56)
	btn.add_theme_font_size_override("font_size", 18)
	btn.pressed.connect(func(): _return_to_lobby_from_online())
	layer.add_child(btn)
	print("ONLINE _show_sync_failure_panel: displayed to user")

func _return_to_lobby_from_online() -> void:
	NetworkManager.abandon_room()
	var nav := ConfigFile.new()
	nav.set_value("nav","return_from_battle",true)
	nav.save(NetworkManager.scoped_state_path("nav"))
	get_tree().change_scene_to_file("res://main.tscn")

func training_resource_name(class_name_value: String) -> String:
	match class_name_value:
		"Courage": return "RESOLVE"
		"Hope": return "HOPE"
		"Serenity": return "PEACE"
		_: return "PROGRESS"

func training_objectives(class_name_value: String) -> Array[String]:
	match class_name_value:
		"Courage":
			return [
				"Play a Courage follower",
				"Attack an enemy follower",
				"Survive combat to gain Resolve",
				"Destroy an enemy follower",
				"Spend 2 Resolve",
                "Win the training battle"
			]
		"Hope":
			return [
				"Play a Hope follower",
				"Restore Defense to your Leader",
				"Send a follower to the Relapse Zone",
				"Recover a follower from the Relapse Zone",
				"Spend 2 Hope",
                "Win the training battle"
			]
		"Serenity":
			return [
				"Play a Recovery Skill",
				"Restore Defense to your Leader",
				"End a turn without attacking",
				"Trigger Sanctuary to permanently buff an ally",
				"Spend 2 Peace",
                "Win the training battle"
			]
		_:
			return [
				"Play Daily Progress",
				"Spend all of your Play Points",
				"Trigger Daily Progress twice",
				"Reach 3 Progress and gain maximum PP",
				"Play Walking Free",
                "Win the training battle"
			]

func training_prompt_for_current_objective() -> String:
	var resource := training_resource_name(training_class)
	var objectives := training_objectives(training_class)
	if training_objective_index >= objectives.size():
		return "Lesson complete. Finish the battle to graduate."
	match training_class:
		"Courage":
			var prompts := [
				"Play a follower so you can begin fighting for the board.",
				"Select your follower, then select an enemy follower.",
				"A follower that survives combat earns Resolve.",
				"Finish an enemy follower to earn more Resolve.",
				"Tap the %s tracker when it reaches 2 to spend it for +1/+1." % resource,
                "Use what you learned and win."
			]
			return prompts[training_objective_index]
		"Hope":
			var prompts := [
				"Play a follower that can support your recovery plan.",
				"Use a healing card after your Leader has taken damage.",
				"Let one of your followers be defeated so it enters the Relapse Zone.",
				"Use a recovery effect to bring that follower back.",
				"Tap the %s tracker at 2 to restore 2 Defense." % resource,
                "Outlast the opponent and win."
			]
			return prompts[training_objective_index]
		"Serenity":
			var prompts := [
				"Play Sanctuary of Serenity or another Recovery Skill into the Skill row.",
				"Heal your Leader to build Peace and activate your engine.",
				"End a turn without attacking. Patience builds Peace.",
				"Heal while Sanctuary is active to permanently strengthen an ally.",
				"Tap the %s tracker at 2 to protect your board." % resource,
                "Control the pace and win."
			]
			return prompts[training_objective_index]
		_:
			var prompts := [
				"Play Daily Progress into the Recovery Skill row.",
				"Use every Play Point before ending your turn.",
				"Empty your Play Points twice to trigger Daily Progress twice.",
				"Reach 3 Progress to gain an extra maximum Play Point.",
				"Build to 6 Progress, then play Walking Free.",
                "Complete the journey and win."
			]
			return prompts[training_objective_index]

func show_class_training_panel() -> void:
	if not training_mode:
		return
	if is_instance_valid(training_panel):
		training_panel.queue_free()
	training_panel = Panel.new()
	training_panel.position = Vector2(250, 18)
	training_panel.size = Vector2(780, 132)
	training_panel.z_index = 3500
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.015, 0.025, 0.055, 0.97)
	panel_style.border_color = class_accent_color(training_class)
	panel_style.set_border_width_all(3)
	panel_style.set_corner_radius_all(16)
	training_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(training_panel)

	var title := Label.new()
	title.text = "%s TRAINING" % training_class.to_upper()
	title.position = Vector2(18, 8)
	title.size = Vector2(250, 28)
	title.add_theme_font_size_override("font_size", ui_font(20))
	title.add_theme_color_override("font_color", class_accent_color(training_class).lightened(0.25))
	training_panel.add_child(title)

	training_resource_label = Label.new()
	training_resource_label.position = Vector2(540, 8)
	training_resource_label.size = Vector2(220, 30)
	training_resource_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	training_resource_label.add_theme_font_size_override("font_size", ui_font(19))
	training_resource_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.34))
	training_resource_label.mouse_filter = Control.MOUSE_FILTER_STOP
	training_resource_label.gui_input.connect(_on_training_resource_input)
	training_panel.add_child(training_resource_label)

	training_objective_label = Label.new()
	training_objective_label.position = Vector2(20, 40)
	training_objective_label.size = Vector2(740, 34)
	training_objective_label.add_theme_font_size_override("font_size", ui_font(17))
	training_objective_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	training_panel.add_child(training_objective_label)

	training_prompt_label = Label.new()
	training_prompt_label.position = Vector2(20, 76)
	training_prompt_label.size = Vector2(740, 46)
	training_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	training_prompt_label.add_theme_font_size_override("font_size", ui_font(14))
	training_prompt_label.add_theme_color_override("font_color", Color(0.76, 0.86, 1.0))
	training_panel.add_child(training_prompt_label)
	update_training_panel()

func update_training_panel() -> void:
	if not training_mode or not is_instance_valid(training_panel):
		return
	var objectives := training_objectives(training_class)
	var objective_text := "Training complete"
	if training_objective_index < objectives.size():
		objective_text = "OBJECTIVE %d/%d  •  %s" % [training_objective_index + 1, objectives.size(), objectives[training_objective_index]]
	safe_set_text(training_objective_label, objective_text)
	safe_set_text(training_prompt_label, training_prompt_for_current_objective())
	safe_set_text(training_resource_label, "%s: %d  •  TAP TO SPEND" % [training_resource_name(training_class), training_resource_value])

func training_advance(expected_index: int, message: String, resource_gain: int = 0) -> void:
	if not training_mode or training_objective_index != expected_index:
		return
	training_resource_value += resource_gain
	training_objective_index += 1
	safe_set_text(status_label, message)
	show_vfx("OBJECTIVE COMPLETE", Vector2(510, 165), class_accent_color(training_class))
	update_training_panel()

func training_gain_resource(amount: int, reason: String) -> void:
	if not training_mode or amount <= 0:
		return
	training_resource_value += amount
	safe_set_text(status_label, "+%d %s — %s" % [amount, training_resource_name(training_class), reason])
	show_vfx("+%d %s" % [amount, training_resource_name(training_class)], Vector2(880, 165), class_accent_color(training_class))
	update_training_panel()

func _on_training_resource_input(event: InputEvent) -> void:
	if not training_mode or not (event is InputEventMouseButton) or not event.pressed:
		return
	if training_resource_value < 2:
		safe_set_text(status_label, "You need 2 %s to use the training effect." % training_resource_name(training_class))
		return
	var spend_index := 4
	if training_objective_index != spend_index:
		safe_set_text(status_label, "Save your %s until the lesson asks you to spend it." % training_resource_name(training_class))
		return
	training_resource_value -= 2
	training_spent_resource = true
	match training_class:
		"Courage":
			if not player_board.is_empty():
				player_board[0]["attack"] = int(player_board[0].get("attack", 0)) + 1
				player_board[0]["health"] = int(player_board[0].get("health", 0)) + 1
				player_board[0]["max_health"] = int(player_board[0].get("max_health", player_board[0].get("health", 0))) + 1
		"Hope":
			player_health = mini(player_max_defense, player_health + 2)
		"Serenity":
			for ally in player_board:
				if not bool(ally.get("is_amulet", false)) and not _wf_effect_immune(ally):
					ally["health"] = int(ally.get("health", 0)) + 1
					ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
		_:
			player_mana = mini(MAX_MANA + 1, player_mana + 1)
	training_advance(4, "%s spent successfully." % training_resource_name(training_class), 0)
	refresh_ui()

func training_on_card_played(card_data: Dictionary) -> void:
	_tutorial_on_card_played(card_data)
	if not training_mode:
		return
	var faction := str(card_data.get("faction", ""))
	var ability := str(card_data.get("ability", ""))
	var card_name := str(card_data.get("name", ""))
	if training_class == "Courage" and training_objective_index == 0 and faction == "Courage":
		training_played_follower = true
		training_advance(0, "Follower played. Now attack an enemy follower.")
	elif training_class == "Hope" and training_objective_index == 0 and faction == "Hope":
		training_played_follower = true
		training_advance(0, "Hope follower played. Now restore your Leader's Defense.")
	elif training_class == "Serenity" and training_objective_index == 0 and bool(card_data.get("is_amulet", false)):
		training_played_skill = true
		training_gain_resource(1, "Recovery Skill played")
		training_advance(0, "Recovery Skill active. Now heal your Leader.")
	elif training_class == "Purpose" and training_objective_index == 0 and (card_name == "Daily Progress" or ability == "daily_progress"):
		training_played_skill = true
		training_advance(0, "Daily Progress is active. Spend every Play Point.")
	elif training_class == "Purpose" and training_objective_index == 4 and card_name == "Walking Free":
		training_advance(4, "Walking Free reached. Finish the battle.")

func training_on_heal(amount: int) -> void:
	if not training_mode or amount <= 0:
		return
	training_healed = true
	if training_class == "Hope":
		training_gain_resource(1, "Leader healed")
		training_advance(1, "Healing builds Hope. Now let a follower enter the Relapse Zone.")
	elif training_class == "Serenity":
		training_gain_resource(1, "Leader healed")
		if training_objective_index == 1:
			training_advance(1, "Healing builds Peace. End your next turn without attacking.")
		elif training_objective_index == 3 and training_played_skill:
			for ally in player_board:
				if not bool(ally.get("is_amulet", false)) and not _wf_effect_immune(ally):
					ally["attack"] = int(ally.get("attack", 0)) + 1
					ally["health"] = int(ally.get("health", 0)) + 1
					ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
					break
			training_advance(3, "Sanctuary permanently strengthened an ally.", 1)

func training_on_attack(target_index: int, attacker_survived: bool, enemy_destroyed: bool) -> void:
	_tutorial_on_attack(target_index, attacker_survived, enemy_destroyed)
	if not training_mode:
		return
	training_attacked_this_turn = true
	if training_class == "Courage":
		if training_objective_index == 1 and target_index >= 0:
			training_advance(1, "Combat started. Keep your follower alive to build Resolve.")
		if attacker_survived:
			training_survived_combat = true
			training_gain_resource(1, "Follower survived combat")
			training_advance(2, "Your follower survived and earned Resolve.")
		if enemy_destroyed:
			training_destroyed_enemy = true
			training_gain_resource(1, "Enemy follower defeated")
			training_advance(3, "Defeating an enemy earned more Resolve. Spend 2 Resolve.")

func training_on_follower_lost(player_side: bool) -> void:
	_tutorial_on_follower_lost(player_side)
	if not training_mode or not player_side:
		return
	if training_class == "Hope" and training_objective_index == 2:
		training_advance(2, "The follower entered the Relapse Zone. Recover it now.")

func training_on_recovered(player_side: bool) -> void:
	_tutorial_on_recovered(player_side)
	if not training_mode or not player_side:
		return
	training_recovered = true
	if training_class == "Hope":
		training_gain_resource(1, "Follower recovered")
		training_advance(3, "Recovery builds Hope. Spend 2 Hope.")

func training_on_end_turn() -> void:
	if not training_mode:
		return
	if training_class == "Serenity" and training_objective_index == 2 and not training_attacked_this_turn:
		training_gain_resource(1, "Turn ended without attacking")
		training_advance(2, "Patience builds Peace. Heal again to trigger Sanctuary's buff.")
	if training_class == "Purpose" and player_mana == 0:
		training_progress_trigger_count += 1
		training_gain_resource(1, "All Play Points spent")
		if training_objective_index == 1:
			training_advance(1, "Efficient play builds Progress. Trigger it one more time.")
		elif training_objective_index == 2 and training_progress_trigger_count >= 2:
			training_advance(2, "Daily Progress triggered twice. Reach 3 Progress.")
		elif training_objective_index == 3 and training_resource_value >= 3:
			_architect_gain_max_pp(true, 1)
			training_advance(3, "3 Progress earned an extra maximum Play Point. Build toward Walking Free.")
	training_attacked_this_turn = false
	update_training_panel()

# ══════════════════════════════════════════════════════════════════════════════
#  TUTORIAL MODE — followers-on-the-field Academy lessons
#  Each of the six battle lessons is driven by tutorial_lesson (1-6) and a
#  tutorial_step counter incremented by the validation hooks below.
# ══════════════════════════════════════════════════════════════════════════════

func _tut_card(name_v:String,cost_v:int,atk_v:int,hp_v:int,faction_v:String,ability_v:String,text_v:String,icon_v:String,art_v:String="") -> Dictionary:
	var unit := card(name_v,cost_v,atk_v,hp_v,faction_v,"Training",ability_v,0,text_v,icon_v)
	# Training-only cards borrow existing original art, not collectible IDs.
	# Keep their synthetic stats and abilities independent from the catalog.
	var art_ids := {"Academy Newcomer":"jd-061", "Academy Opponent":"jd-064", "Patient Listener":"jd-034", "Academy Vanguard":"jd-090", "Academy Runner":"jd-066", "Academy Protector":"jd-083", "Academy Rookie":"jd-067", "Academy Recovery Call":"jd-062", "Academy Trainer":"jd-073", "Academy Scout":"jd-065", "Academy Target":"jd-069", "Late-game Guardian":"jd-077", "Late-game Vanguard":"jd-075", "Opening Newcomer":"jd-061", "Opening Partner":"jd-071"}
	unit["training_portrait"] = art_v.to_lower() if not art_v.is_empty() else str(art_ids.get(name_v, "jd-061"))
	return unit

func _setup_tutorial_lesson() -> void:
	player_board.clear()
	enemy_board.clear()
	player_hand.clear()
	enemy_hand.clear()
	player_relapse.clear()
	enemy_relapse.clear()
	player_deck.clear()
	enemy_deck.clear()
	# A known draw order, independent of the player's collection and recipe changes.
	for i in range(12):
		player_deck.append(_tut_card("Academy Newcomer",1,1,2,"Universal","none","Training follower.","road"))
		enemy_deck.append(_tut_card("Academy Opponent",1,1,2,"Universal","none","Training follower.","road"))
	var budget := 3
	match tutorial_lesson:
		0:
			player_hand.append(_tut_card("Academy Newcomer",1,1,2,"Universal","none","Training follower.","road"))
		1:
			player_hand.append(_tut_card("Academy Newcomer",1,1,2,"Universal","none","A follower costs PP and normally rests until next turn.","road"))
			player_hand.append(_tut_card("Patient Listener",2,2,3,"Universal","none","Training follower.","hands"))
		2:
			# Two ready allies: one clears the Protector; the other strikes the leader.
			player_board.append(_tut_card("Academy Vanguard",2,4,5,"Courage","none","Ready to attack the Protector.","flame"))
			player_board.append(_tut_card("Academy Runner",2,3,3,"Courage","none","Save this ready follower for the leader.","road"))
			enemy_board.append(_tut_card("Academy Protector",2,2,4,"Courage","guard","Protector: must be attacked first.","shield"))
		3:
			player_hand.append(_tut_card("Academy Newcomer",1,1,2,"Universal","none","Play this follower, then finish your turn.","road"))
		4:
			budget = 4
			player_hand.append(_find_card_by_name(build_class_cards("Serenity"), "Pause and Breathe"))
			player_hand.append(_find_card_by_name(build_class_cards("Serenity"), "Reflective Pool"))
			enemy_board.append(_tut_card("Academy Opponent",3,5,6,"Courage","none","Watch its Attack fall as your effects resolve.","flame"))
		5:
			budget = 3
			player_board.append(_tut_card("Academy Rookie",2,2,3,"Hope","none","The trainer will defeat this follower.","hands"))
			player_hand.append(_tut_card("Academy Recovery Call",3,2,3,"Hope","revive","Arrival: recover the most recent follower from the Relapse Zone.","star"))
			enemy_board.append(_tut_card("Academy Trainer",3,4,5,"Courage","none","Scripted opponent: attacks your rookie.","flame"))
		6:
			# Sponsor sandbox uses the actual path picker and paid Journey stage.
			budget = 11
			turn_number = 3
			player_hand.append(_find_card_by_name(build_universal_cards(), "The Sponsor"))
		7:
			budget = 4
			turn_number = 3
			player_hand.append(_tut_card("Academy Scout",2,3,4,"Courage","rush","Rush: may attack enemy followers on arrival, but not the leader.","flame"))
			enemy_board.append(_tut_card("Academy Target",1,1,3,"Universal","none","A target for your Rush follower.","shield"))
		8:
			budget = 1
			player_hand.append(_tut_card("Late-game Guardian",8,8,8,"Universal","none","Expensive: unavailable on the opening turn.","shield"))
			player_hand.append(_tut_card("Late-game Vanguard",7,7,7,"Universal","none","Expensive: unavailable on the opening turn.","flame"))
			player_hand.append(_tut_card("Opening Newcomer",1,1,2,"Universal","none","Playable with 1 PP.","road"))
			player_hand.append(_tut_card("Opening Partner",2,2,3,"Universal","none","Playable with 2 PP.","hands"))
			player_momentum = 1 # Demonstration: a charge has already been earned.
	# start_player_turn increases maximum PP by one; set the pre-turn budget.
	player_max_mana = budget - 1
	player_mana = player_max_mana
	for unit in player_board:
		unit["summoned_turn"] = -1
	for unit in enemy_board:
		unit["summoned_turn"] = -1
		unit["can_attack"] = true

func _build_tutorial_overlay() -> void:
	if is_instance_valid(tutorial_overlay):
		tutorial_overlay.queue_free()
	tutorial_overlay = Panel.new()
	tutorial_overlay.name = "AcademyCoach"
	tutorial_overlay.position = Vector2(163, 4)
	tutorial_overlay.size = Vector2(886, 106)
	tutorial_overlay.z_index = 3500
	tutorial_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.025, 0.041, 0.073, 0.98)
	st.border_color = Color(0.95, 0.78, 0.34)
	st.set_border_width_all(2)
	st.set_corner_radius_all(10)
	tutorial_overlay.add_theme_stylebox_override("panel", st)
	safe_add_child(self, tutorial_overlay)

	tutorial_heading_label = Label.new()
	tutorial_heading_label.position = Vector2(14, 5)
	tutorial_heading_label.size = Vector2(850, 25)
	tutorial_heading_label.add_theme_font_size_override("font_size", ui_font(13))
	tutorial_heading_label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.34))
	tutorial_heading_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tutorial_overlay.add_child(tutorial_heading_label)
	tutorial_instruction_label = Label.new()
	tutorial_instruction_label.position = Vector2(14, 32)
	tutorial_instruction_label.size = Vector2(858, 66)
	tutorial_instruction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tutorial_instruction_label.clip_text = true
	tutorial_instruction_label.add_theme_font_size_override("font_size", ui_font(16))
	tutorial_instruction_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	tutorial_instruction_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tutorial_overlay.add_child(tutorial_instruction_label)
	var next := Button.new()
	next.name = "AcademyContinue"
	next.text = "CONTINUE"
	next.position = Vector2(690, 44)
	next.size = Vector2(180, 50)
	next.add_theme_font_size_override("font_size", ui_font(15))
	next.pressed.connect(func(): _tutorial_leave(true))
	next.hide()
	tutorial_overlay.add_child(next)
	_tutorial_update_coach()
	if tutorial_lesson == 0:
		_build_zone_highlights()

func _tutorial_meta() -> Array:
	# Internal battle lesson IDs remain stable for older save receipts.
	return [
		[1,"Battlefield",6], [2,"Play a follower",1], [3,"Combat & Protector",2],
		[4,"The turn cycle",3], [5,"Spells & amulets",3], [7,"Relapse & Recovery",3],
		[10,"Sponsor & Sponsee",2], [6,"Rush & Evolution",3], [8,"Second Chance & Momentum",3]
	][clampi(tutorial_lesson, 0, 8)]

func _tutorial_opening_text() -> String:
	return _tutorial_goal()

func _tutorial_goal() -> String:
	match tutorial_lesson:
		0:
			var zones := [
				"Tap YOUR LEADER. Defense is your life total.",
				"Tap your HAND. These are the cards you can play.",
				"Tap PLAY POINTS (PP). These are your spending points for this turn.",
				"Tap your BATTLEFIELD. Followers fight here; amulets occupy their own row.",
				"Tap the OPPONENT. Bring that leader's Defense to 0 to win.",
				"Tap your DECK. You draw from it; defeated followers go to the Relapse Zone."
			]
			return zones[mini(tutorial_step, zones.size()-1)]
		1:
			return "Drag the 1 PP Academy Newcomer from hand onto your battlefield. Hold to inspect a card; tap or drag to play."
		2:
			return "Drag your Vanguard onto the opposing Protector. Both followers deal their Attack as damage." if tutorial_step == 0 else "The Protector is defeated. Your first follower has attacked. Drag the OTHER ready follower onto the opponent's leader."
		3:
			match tutorial_step:
				0: return "Play Academy Newcomer. Notice your PP decreases and the new follower rests."
				1: return "Tap END TURN. The opponent takes a turn, then your maximum PP grows by 1 and refills."
				_: return "Your turn again. Tap DRAW CARD on the deck pile to draw your next card. Your follower is now ready."
		4:
			match tutorial_step:
				0: return "Play Pause and Breathe (1 PP). A spell resolves immediately and reduces enemy Attack."
				1: return "Now play Reflective Pool (3 PP). An amulet stays in its own row to produce an ongoing effect."
				_: return "Tap END TURN. Watch Reflective Pool reduce the enemy follower's Attack again."
		5:
			match tutorial_step:
				0: return "Tap END TURN. The training opponent will defeat your Rookie and send it to Relapse."
				1: return "Tap DRAW CARD. The defeated follower is now in the Relapse Zone."
				_: return "Play Academy Recovery Call. Its Arrival effect brings the defeated Rookie back."
		6:
			return "Academy sandbox: play The Sponsor and select a permanent leader path in the real path picker." if tutorial_step == 0 else "You chose a path. Drag the 1 PP Evolution orb onto The Sponsor to summon a protected Sponsee."
		7:
			match tutorial_step:
				0: return "It's Turn 4 in this drill. Play Academy Scout. Rush lets it attack opposing followers immediately."
				1: return "Drag Scout onto the opposing follower. Rush cannot attack the enemy leader on the turn it arrives."
				_: return "Drag the 1 PP Evolution orb onto Scout (or tap the orb, then Scout). Evolving improves stats; followers may use only one paid stage."
		8:
			match tutorial_step:
				0: return "Use Second Chance to replace the two expensive cards, keeping your early plays."
				1: return "Here you have one demonstration Momentum charge. Tap MOMENTUM to gain +1 temporary PP."
				_: return "Play Opening Partner (2 PP). Momentum lets you afford this card a turn earlier."
	return "Follow the highlighted action."

func _tutorial_set_instruction(value: String) -> void:
	if is_instance_valid(tutorial_instruction_label):
		tutorial_instruction_label.text = value

func _tutorial_update_coach(message: String = "") -> void:
	if not tutorial_mode or not is_instance_valid(tutorial_overlay):
		return
	var meta := _tutorial_meta()
	tutorial_heading_label.text = "ACADEMY  •  LESSON %02d  /  11  •  %s  •  %s" % [int(meta[0]), str(meta[1]).to_upper(), "COMPLETE" if _tutorial_complete_called else "STEP %d/%d" % [mini(tutorial_step + 1, int(meta[2])), int(meta[2])]]
	_tutorial_set_instruction(message if not message.is_empty() else _tutorial_goal())
	_tutorial_update_highlights()

func _tutorial_advance(next_text: String = "") -> void:
	tutorial_step += 1
	_tutorial_update_coach(next_text)

func _tutorial_message(value: String) -> bool:
	safe_set_text(status_label, value)
	_tutorial_update_coach("Try the highlighted action. " + _tutorial_goal())
	return false

func _tutorial_allow(action: String, value: Variant = null) -> bool:
	if not tutorial_mode:
		return true
	if _tutorial_complete_called:
		return false
	var allowed := false
	match tutorial_lesson:
		0: allowed = false
		1: allowed = action == "play" and value == "Academy Newcomer"
		2: allowed = action == "attack" and ((tutorial_step == 0 and int(value) >= 0) or (tutorial_step == 1 and int(value) < 0))
		3: allowed = (tutorial_step == 0 and action == "play" and value == "Academy Newcomer") or (tutorial_step == 1 and action == "end")
		4: allowed = (action == "play" and ((tutorial_step == 0 and value == "Pause and Breathe") or (tutorial_step == 1 and value == "Reflective Pool"))) or (tutorial_step == 2 and action == "end")
		5: allowed = (tutorial_step == 0 and action == "end") or (tutorial_step == 2 and action == "play" and value == "Academy Recovery Call")
		6: allowed = (tutorial_step == 0 and action == "play" and value == "The Sponsor") or (tutorial_step == 1 and action == "evolve" and int(value) == 1)
		7: allowed = (tutorial_step == 0 and action == "play" and value == "Academy Scout") or (tutorial_step == 1 and action == "attack" and int(value) >= 0) or (tutorial_step == 2 and action == "evolve" and int(value) == 1)
		8: allowed = (tutorial_step == 1 and action == "momentum") or (tutorial_step == 2 and action == "play" and value == "Opening Partner")
	if not allowed:
		return _tutorial_message("Not the current objective. Try the highlighted action.")
	return true

func _tutorial_ring(rect: Rect2) -> void:
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var ring := Panel.new()
	ring.add_to_group("academy_highlight")
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.z_index = 1300
	ring.position = rect.position
	ring.size = rect.size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color.TRANSPARENT
	sb.border_color = Color(1.0, 0.84, 0.39, 0.96)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(8)
	ring.add_theme_stylebox_override("panel", sb)
	add_child(ring)

func _tutorial_update_highlights() -> void:
	if not tutorial_mode:
		return
	for old in get_tree().get_nodes_in_group("academy_highlight"):
		old.queue_free()
	if _tutorial_complete_called or tutorial_lesson == 0 or busy and not _manual_draw_pending or not player_turn_active or not is_instance_valid(tutorial_overlay):
		return
	if _manual_draw_pending:
		_tutorial_ring(_manual_draw_button.get_rect().grow(4))
		return
	var goal := ""
	match tutorial_lesson:
		1: goal = "Academy Newcomer"
		3:
			if tutorial_step == 0: goal = "Academy Newcomer"
		4:
			if tutorial_step == 0: goal = "Pause and Breathe"
			elif tutorial_step == 1: goal = "Reflective Pool"
		5:
			if tutorial_step == 2: goal = "Academy Recovery Call"
		6:
			if tutorial_step == 0: goal = "The Sponsor"
		7:
			if tutorial_step == 0: goal = "Academy Scout"
		8:
			if tutorial_step == 2: goal = "Opening Partner"
	if not goal.is_empty():
		for view in player_hand_area.get_children():
			if view is CardView and str(view.data.get("name", "")) == goal:
				_tutorial_ring(view.get_global_rect().grow(4))
		_tutorial_ring(player_board_area.get_rect().grow(3))
	elif (tutorial_lesson == 3 and tutorial_step == 1) or (tutorial_lesson == 4 and tutorial_step == 2) or (tutorial_lesson == 5 and tutorial_step == 0):
		_tutorial_ring(end_turn_button.get_rect().grow(4))
	elif tutorial_lesson == 2 or (tutorial_lesson == 7 and tutorial_step == 1):
		for view in player_board_area.get_children():
			if view is CardView and view.card_index < player_board.size() and bool(player_board[view.card_index].get("can_attack", false)):
				_tutorial_ring(view.get_global_rect().grow(3))
		if tutorial_lesson == 2 and tutorial_step == 1:
			_tutorial_ring(enemy_leader.get_rect().grow(4))
		else:
			_tutorial_ring(enemy_board_area.get_rect().grow(3))
	elif (tutorial_lesson == 6 and tutorial_step == 1) or (tutorial_lesson == 7 and tutorial_step == 2):
		if not evolution_buttons.is_empty():
			_tutorial_ring(evolution_buttons[0].get_global_rect().grow(3))
		_tutorial_ring(player_board_area.get_rect().grow(3))
	elif tutorial_lesson == 8 and tutorial_step == 1:
		_tutorial_ring(momentum_button.get_rect().grow(4))

func _build_zone_highlights() -> void:
	# One touch target at a time: it cannot overlap the next target or block navigation.
	if tutorial_step >= 6 or _tutorial_complete_called:
		return
	var zones := [
		["YOUR LEADER", player_leader.get_rect()],
		["YOUR HAND", player_hand_area.get_rect()],
		["PLAY POINTS", Rect2(1048, 393, 210, 83)],
		["BATTLEFIELD", player_board_area.get_rect()],
		["OPPONENT", enemy_leader.get_rect()],
		["YOUR DECK", Rect2(65, 558, 116, 147)]
	]
	var zone: Array = zones[tutorial_step]
	var rect: Rect2 = zone[1]
	var hit := Button.new()
	hit.position = rect.position
	hit.size = rect.size
	hit.text = str(zone[0]) + "\nTAP TO EXPLORE"
	hit.z_index = 3400
	hit.add_theme_font_size_override("font_size", ui_font(14))
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.02, 0.035, 0.065, 0.84)
	st.border_color = Color(1.0, 0.84, 0.39)
	st.set_border_width_all(3)
	st.set_corner_radius_all(10)
	hit.add_theme_stylebox_override("normal", st)
	hit.add_theme_stylebox_override("hover", st)
	hit.add_theme_stylebox_override("pressed", st)
	add_child(hit)
	hit.pressed.connect(func():
		hit.disabled = true
		hit.queue_free()
		tutorial_step += 1
		if tutorial_step >= 6:
			_tutorial_complete("You identified the six core zones. Your goal is to reduce the opposing leader's Defense to zero.")
		else:
			_tutorial_update_coach()
			_build_zone_highlights()
	)

func _tutorial_complete(message: String = "Objective complete. You can continue when ready.") -> void:
	if not tutorial_mode or _tutorial_complete_called:
		return
	_tutorial_complete_called = true
	_tutorial_update_coach(message)
	if is_instance_valid(tutorial_instruction_label):
		tutorial_instruction_label.size.x = 652
	if is_instance_valid(tutorial_overlay):
		tutorial_overlay.get_node("AcademyContinue").show()
	_tutorial_update_highlights()
	# Do not auto-exit. Allow players to read the result and inspect the board.

func _tutorial_leave(completed: bool) -> void:
	var cfg := ConfigFile.new()
	var path := NetworkManager.scoped_state_path("battle_setup")
	if cfg.load(path) != OK:
		_tutorial_set_instruction("Couldn't read lesson progress. Restart the lesson and try again.")
		return
	cfg.set_value("tutorial", "lesson_complete", completed or _tutorial_complete_called)
	cfg.set_value("tutorial", "return_pending", true)
	if cfg.save(path) != OK:
		_tutorial_set_instruction("Couldn't save the lesson. Please try Continue again.")
		return
	get_tree().change_scene_to_file("res://main.tscn")

func _tutorial_on_card_played(card_data: Dictionary) -> void:
	if not tutorial_mode or _tutorial_complete_called: return
	match tutorial_lesson:
		1: _tutorial_complete("Your follower cost 1 PP and entered the battlefield. It normally cannot attack until your next turn.")
		3: _tutorial_advance()
		4: _tutorial_advance()
		5:
			if tutorial_step == 2:
				for unit in player_board:
					if str(unit.get("name", "")) == "Academy Rookie":
						_tutorial_complete("Recovery worked! The Rookie returned from Relapse with restored Defense.")
						return
				_tutorial_message("Recovery did not resolve. Use Restart to retry the drill.")
		6:
			if not _s_state(true).get("sponsor_paths", []).is_empty():
				_tutorial_advance()
		7: _tutorial_advance()
		8:
			if tutorial_step == 2: _tutorial_complete("Your extra PP let you play a 2 PP follower. The extra PP expires at turn end; Momentum can be used once per turn.")

func _tutorial_on_end_turn() -> void:
	if not tutorial_mode or _tutorial_complete_called: return
	if tutorial_lesson == 3 and tutorial_step == 1:
		_tutorial_advance("Opponent's turn — watch your PP and follower readiness.")
	elif tutorial_lesson == 4 and tutorial_step == 2:
		# The result is checked after the real end-turn effects resolve.
		_tutorial_set_instruction("Reflective Pool is resolving. Watch the opposing follower's Attack.")

func _tutorial_after_end_effects() -> void:
	if tutorial_mode and tutorial_lesson == 4 and tutorial_step == 2:
		if not enemy_board.is_empty() and int(enemy_board[0].get("attack", 5)) == 3:
			_tutorial_complete("The spell reduced Attack from 5 to 4; the amulet reduced it to 3 at turn end. Both effects resolved.")
		else:
			_tutorial_message("The expected amulet effect did not resolve. Restart to retry the drill.")

func _tutorial_on_attack(target_index: int, _survived: bool, enemy_destroyed: bool) -> void:
	if not tutorial_mode or _tutorial_complete_called: return
	if tutorial_lesson == 2:
		if tutorial_step == 0 and target_index >= 0 and enemy_destroyed:
			_tutorial_advance()
		elif tutorial_step == 1 and target_index < 0:
			_tutorial_complete("Direct hit! The opposing leader lost Defense. Each follower normally attacks once per turn.")
	elif tutorial_lesson == 7 and tutorial_step == 1 and target_index >= 0 and enemy_destroyed:
		_tutorial_advance()

func _tutorial_on_follower_lost(player_side: bool) -> void:
	if tutorial_mode and player_side and tutorial_lesson == 5 and tutorial_step == 0:
		_tutorial_advance("Your Rookie was defeated. Wait for your next turn, then draw a card.")

func _tutorial_on_recovered(_player_side: bool) -> void:
	pass # The card-play hook checks that the recovered follower actually returned.

func _tutorial_on_draw() -> void:
	if not tutorial_mode or _tutorial_complete_called: return
	if tutorial_lesson == 3 and tutorial_step == 2:
		_tutorial_complete("Your next turn started: maximum PP increased, points refilled, a card was drawn and your follower is ready.")
	elif tutorial_lesson == 5 and tutorial_step == 1:
		_tutorial_advance()

func _tutorial_on_evolved(unit: Dictionary, cost: int) -> void:
	if not tutorial_mode or _tutorial_complete_called or cost != 1: return
	if tutorial_lesson == 7 and tutorial_step == 2:
		_tutorial_complete("Evolution strengthened Scout. From Turn 4, stages 1/2/3 cost 1/2/3 PP; each stage is usable once per match. It does not reset a spent attack.")
	elif tutorial_lesson == 6 and tutorial_step == 1:
		for ally in player_board:
			if bool(ally.get("is_sponsee", false)):
				_tutorial_complete("The Sponsor's Stage 1 created a Sponsee with protection from its first destruction. Your chosen path stays active.")
				return
		_tutorial_message("A Sponsee wasn't summoned. Restart the lesson to retry.")

func _run_tutorial_enemy_turn() -> void:
	await get_tree().create_timer(0.45).timeout
	if game_over or _tutorial_complete_called:
		return
	if tutorial_lesson == 5 and tutorial_step == 0 and not enemy_board.is_empty() and not player_board.is_empty():
		safe_set_text(status_label, "The training opponent attacks your Rookie.")
		await animate_enemy_attack(0, 0)
	else:
		safe_set_text(status_label, "The opponent passes in this drill.")
	await get_tree().create_timer(0.25).timeout

# main.gd and menu.gd share the active account profile file.
# Several functions here only set a handful of keys before saving it straight
# back (match rewards, class-training completion). ConfigFile.save() writes
# out only what's currently loaded in memory, so if load() fails on a file
# that actually exists -- corrupted or partially written, most often from the
# app being killed mid-save on mobile -- saving anyway would silently erase
# every other saved field, including academy.complete, and send the player
# back into the tutorial on every future match with no way out. Use this
# instead of "ConfigFile.new(); cfg.load(...)" at any such partial-write site.
# Returns null when it's unsafe to save; a genuinely missing file (first run,
# before any profile has ever been saved) is still fine to proceed with
# defaults.
func _load_shared_profile_cfg_for_partial_write() -> ConfigFile:
	var cfg := ConfigFile.new()
	var err := cfg.load(NetworkManager.profile_path())
	if err != OK and FileAccess.file_exists(NetworkManager.profile_path()):
		return null
	return cfg

func complete_class_training() -> void:
	if not training_mode:
		return
	var cfg := _load_shared_profile_cfg_for_partial_write()
	if cfg == null:
		return
	var already_complete := bool(cfg.get_value("academy", "class_%s_complete" % training_class.to_lower(), false))
	cfg.set_value("academy", "class_%s_complete" % training_class.to_lower(), true)
	cfg.set_value("profile", "class", training_class)
	cfg.set_value("deck", "class", training_class)
	if not already_complete:
		var gold := int(cfg.get_value("economy", "gold", 600))
		cfg.set_value("economy", "gold", gold + 500)
	cfg.save(NetworkManager.profile_path())

func refresh_leader_hp_badge_colors() -> void:
	if is_instance_valid(enemy_health_label):
		var enemy_style: StyleBoxFlat = enemy_health_label.get_theme_stylebox("normal") as StyleBoxFlat
		if enemy_style: enemy_style.border_color = class_accent_color(enemy_class)
	if is_instance_valid(player_health_label):
		var player_style: StyleBoxFlat = player_health_label.get_theme_stylebox("normal") as StyleBoxFlat
		if player_style: player_style.border_color = class_accent_color(selected_class)

func start_game() -> void:
	_immersion_reset()
	refresh_battlefield_theme()
	refresh_leader_hp_badge_colors()
	signature_voice_played.clear()
	_dawn_seq_player_stage = 0
	_dawn_seq_enemy_stage  = 0
	last_bark_at = -999.0
	_awakening_bark_times.clear()
	_near_win_barked = false
	player_low_health_barked = false
	enemy_low_health_barked = false
	player_walking_free_active = false
	enemy_walking_free_active = false
	jd_progress_recorded = false
	game_over = false; busy = false; selected_attacker = -1; selected_evolution_cost = 0
	if training_mode:
		training_objective_index = 0
		training_resource_value = 0
		training_attacked_this_turn = false
		training_played_follower = false
		training_healed = false
		training_recovered = false
		training_played_skill = false
		training_spent_resource = false
		training_destroyed_enemy = false
		training_survived_combat = false
		training_progress_trigger_count = 0
	if tutorial_mode:
		tutorial_step = 0
	player_evolutions_used = [false, false, false, false]; enemy_evolutions_used = [false, false, false, false]
	player_health = STARTING_HEALTH; enemy_health = STARTING_HEALTH
	player_mana = 0; player_max_mana = 0; enemy_mana = 0; enemy_max_mana = 0; turn_number = 0
	player_momentum = 0; enemy_momentum = 0; momentum_used_this_turn = false
	player_courage_entered = 0; enemy_courage_entered = 0
	player_followers_entered = 0; enemy_followers_entered = 0
	player_p_step_count = 0; enemy_p_step_count = 0
	player_p_next_discount = 0; enemy_p_next_discount = 0
	player_renewal = 0; enemy_renewal = 0
	_s_player = {}; _s_enemy = {}
	player_believer_active = false; enemy_believer_active = false
	player_trail_turn = -1; enemy_trail_turn = -1
	_dawn_seq_player_stage = 0; _dawn_seq_enemy_stage = 0
	player_bonus_pp = 0; enemy_bonus_pp = 0
	player_architect_active = false; enemy_architect_active = false
	player_rally_active = false; enemy_rally_active = false
	player_unbreakable_called = false; enemy_unbreakable_called = false
	player_max_defense = STARTING_HEALTH; enemy_max_defense = STARTING_HEALTH
	player_courage_destroyed = 0; enemy_courage_destroyed = 0
	player_hand.clear(); enemy_hand.clear(); player_board.clear(); enemy_board.clear(); player_relapse.clear(); enemy_relapse.clear()
	phoenix_pending_player = false; phoenix_pending_enemy = false; phoenix_tier_player = 1; phoenix_tier_enemy = 1
	phoenix_journey_player.clear(); phoenix_journey_enemy.clear()
	if not tutorial_mode:
		player_deck = prepare_balanced_draw_order(build_deck_for_mode(selected_class, player_deck_mode))
		enemy_deck = prepare_balanced_draw_order(build_deck_for_mode(enemy_class, enemy_deck_mode, false))
		if player_deck.is_empty() or enemy_deck.is_empty():
			safe_set_text(status_label,"Could not load a selected deck. Return home and select a valid deck.")
			return
		for i in range(4):
			draw_card(player_deck, player_hand)
			draw_card(enemy_deck, enemy_hand)
	prepare_training_hand()

	if card_test_mode:
		var test_card := _find_card_for_test(test_card_id)
		if not test_card.is_empty():
			player_hand.clear()
			player_hand.append(test_card)
			if AccessManager.role_at_least(AccessManager.ROLE_TESTER):
				while player_deck.size() > _lab_deck_size: player_deck.pop_front()
				player_health = maxi(1,player_max_defense - 5)
			
	player_goes_first = true if (training_mode or tutorial_mode or card_test_mode) else randi() % 2 == 0
	# The second player receives the same opening Momentum in every non-tutorial mode.
	if not tutorial_mode:
		if player_goes_first:
			enemy_momentum = 1
		else:
			player_momentum = 1
	if hotseat_mode:
		active_player_number = 1
		hotseat_second_chance_stage = 1
	update_leaders()
	safe_set_text(status_label, "Opening hand — use your Second Chance wisely.")
	set_battle_music("battle_early_v2")
	play_class_battle_ambience()
	refresh_ui()
	show_second_chance()

func add_training_card_to_hand(card_data: Dictionary) -> void:
	if player_hand.size() >= MAX_HAND:
		player_hand.pop_back()
	player_hand.append(card_data)

func prepare_training_hand() -> void:
	if tutorial_mode:
		player_hand.clear()
		enemy_hand.clear()
		_setup_tutorial_lesson()
		return
	if not training_mode:
		return
	match training_class:
		"Courage":
			add_training_card_to_hand(_find_card_by_name(build_class_cards("Courage"), "Courage Unbroken"))
			add_training_card_to_hand(card("Training Rookie", 1, 2, 3, "Courage", "Training", "none", 0, "A sturdy follower for learning Resolve.", "flame", "jd-132"))
			add_training_card_to_hand(card("Stand Your Ground", 2, 2, 4, "Courage", "Training", "guard", 0, "Protector. Survive combat to build Resolve.", "shield", "jd-133"))
		"Hope":
			add_training_card_to_hand(_find_card_by_name(build_class_cards("Hope"), "The Comeback Trail"))
			add_training_card_to_hand(card("Guiding Light", 1, 1, 2, "Hope", "Training", "heal_leader", 3, "Arrival: Restore 3 Defense.", "hands", "jd-134"))
			add_training_card_to_hand(card("Recovery Call", 3, 2, 3, "Hope", "Training", "revive", 0, "Arrival: Recover the most recent follower from your Relapse Zone.", "star", "jd-135"))
		"Serenity":
			add_training_card_to_hand(_find_card_by_name(build_class_cards("Serenity"), "Sanctuary of Serenity"))
			add_training_card_to_hand(card("Quiet Renewal", 2, 2, 3, "Serenity", "Training", "heal_leader", 3, "Arrival: Restore 3 Defense.", "hands", "jd-137"))
		_:
			add_training_card_to_hand(_find_card_by_name(build_class_cards("Purpose"), "Daily Progress"))
			add_training_card_to_hand(card("Walking Free", 6, 6, 8, "Purpose", "Platinum", "walking_free", 0, "Purpose Platinum. Reward for a completed Progress journey.", "star"))

func second_chance_momentum(card_count: int) -> int:
	if card_count <= 1:
		return 0
	if card_count <= 3:
		return 1
	return 2

# CardArt.resolve() and second_chance_card_art() removed.
# All art resolution goes through CardArt.resolve(cd) — the shared autoload.

# A framed portrait panel built from real card art, used by every evolution
# cinematic as the "hero art" instead of procedural ASCII/text shapes. Starts
# invisible/tiny — callers tween modulate:a and scale in themselves so each
# tier can time the reveal differently.
func build_art_medallion(texture: Texture2D, pos: Vector2, size: Vector2, border_color: Color, corner_radius: int = 16) -> Panel:
	var frame := Panel.new()
	frame.position = pos
	frame.size = size
	frame.pivot_offset = size * 0.5
	frame.modulate = Color(1, 1, 1, 0)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.02, 0.03, 0.05, 0.98)
	frame_style.border_color = border_color
	frame_style.set_border_width_all(4)
	frame_style.set_corner_radius_all(corner_radius)
	frame_style.shadow_color = Color(0, 0, 0, 0.7)
	frame_style.shadow_size = 18
	frame.add_theme_stylebox_override("panel", frame_style)

	var art := TextureRect.new()
	art.texture = texture
	art.position = Vector2(6, 6)
	art.size = size - Vector2(12, 12)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(art)
	return frame

# A radial burst of small glyph particles (reused/generalized from the
# existing victory-sequence sparkle burst) so Epic/Legendary/Platinum
# evolutions and the Sponsor cinematic all share one particle system instead
# of each hand-rolling its own.
func spawn_sparkle_burst(origin: Vector2, count: int, colors: Array, layer: Node, base_distance: float = 95.0) -> void:
	var glyphs := ["✦", "★", "•"]
	for i in range(count):
		var sparkle := Label.new()
		sparkle.text = glyphs[i % glyphs.size()]
		sparkle.add_theme_font_size_override("font_size", ui_font(16 + (i % 3) * 5))
		sparkle.add_theme_color_override("font_color", colors[i % colors.size()])
		sparkle.z_index = 1500
		sparkle.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sparkle.position = origin
		layer.add_child(sparkle)
		var angle := TAU * float(i) / float(count) + randf_range(-0.12, 0.12)
		var distance := base_distance + float(i % 4) * 16.0
		var destination := sparkle.position + Vector2(cos(angle), sin(angle)) * distance
		var sparkle_tween := create_tween().set_parallel(true)
		sparkle_tween.tween_property(sparkle, "position", destination, 0.65)
		sparkle_tween.tween_property(sparkle, "modulate:a", 0.0, 0.65)
		sparkle_tween.tween_property(sparkle, "rotation", angle, 0.65)
		sparkle_tween.finished.connect(sparkle.queue_free)

func show_second_chance() -> void:
	if (tutorial_mode and tutorial_lesson != 8) or card_test_mode:
		call_deferred("start_player_turn")
		return
	if is_instance_valid(second_chance_overlay):
		second_chance_overlay.queue_free()
	second_chance_selected.clear()
	second_chance_overlay = ColorRect.new()
	second_chance_overlay.color = Color(0.01, 0.02, 0.05, 0.96)
	second_chance_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	second_chance_overlay.z_index = 4000
	add_child(second_chance_overlay)

	var title := Label.new()
	title.text = "SECOND CHANCE"
	title.position = Vector2(315, 38)
	title.size = Vector2(650, 58)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(38))
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.34))
	second_chance_overlay.add_child(title)

	var explanation := Label.new()
	explanation.text = "Replace the two expensive cards (7 and 8 PP). Keep the 1 and 2 PP cards." if tutorial_mode else "Tap cards to replace. A deeper Second Chance gives your opponent Momentum."
	explanation.position = Vector2(180, 100)
	explanation.size = Vector2(920, 44)
	explanation.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	explanation.add_theme_font_size_override("font_size", ui_font(19))
	second_chance_overlay.add_child(explanation)

	for i in range(player_hand.size()):
		var index := i
		var cd: Dictionary = player_hand[i]
		var b := Button.new()
		b.position = Vector2(185 + i * 230, 170)
		b.size = Vector2(205, 300)
		b.text = ""
		b.focus_mode = Control.FOCUS_NONE
		b.clip_contents = true
		b.custom_minimum_size = Vector2.ZERO
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color.TRANSPARENT
		normal.border_color = class_accent_color(selected_class)
		normal.set_border_width_all(0)
		normal.set_corner_radius_all(15)
		b.add_theme_stylebox_override("normal", normal)
		var hover := normal.duplicate() as StyleBoxFlat
		hover.border_color = Color(1.0,0.84,0.35)
		hover.set_border_width_all(5)
		b.add_theme_stylebox_override("hover", normal)
		b.add_theme_stylebox_override("pressed", normal)
		b.add_theme_stylebox_override("hover_pressed", normal)

		# Render the same complete card used in battle so the mulligan shows
		# its artwork, name, rarity, stats, keywords, and full effect together.
		var rendered_data: Dictionary = cd.duplicate(true)
		if str(rendered_data.get("display_text", "")).is_empty():
			rendered_data["display_text"] = str(rendered_data.get("effect", rendered_data.get("text", "")))
		# PREVIEW mode: disables breathing scale, orbs, hover lift, and attack
		# transforms so every card renders at a stable, identical size.
		# Must be set BEFORE setup() so _build()/_init_rarity_vfx() reads it.
		var full_card := CardView.new()
		full_card.display_mode = CardView.DisplayMode.PREVIEW
		full_card.setup(rendered_data, index, false, false)
		full_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Scale 1.58× fills the 205×300 slot exactly (142×1.58=224 clipped to
		# 205 wide; 186×1.58=294 clipped to 300 tall by clip_contents on slot).
		full_card.scale = Vector2(1.40, 1.40)
		full_card.pivot_offset = Vector2.ZERO
		full_card.position = Vector2((205.0 - 142.0 * 1.40) * 0.5, (300.0 - 186.0 * 1.40) * 0.5)
		b.add_child(full_card)

		b.pressed.connect(func():
			if not is_instance_valid(b):
				return
			if second_chance_selected.has(index):
				second_chance_selected.erase(index)
				b.add_theme_stylebox_override("normal", normal)
				b.add_theme_stylebox_override("hover", normal)
			else:
				second_chance_selected.append(index)
				b.add_theme_stylebox_override("normal", hover)
				b.add_theme_stylebox_override("hover", hover)
			update_second_chance_summary()
		)
		second_chance_overlay.add_child(b)

	var confirm := Button.new()
	confirm.name = "ConfirmSecondChance"
	confirm.position = Vector2(455, 555)
	confirm.size = Vector2(370, 72)
	confirm.text = "KEEP THIS HAND"
	confirm.add_theme_font_size_override("font_size", ui_font(22))
	confirm.pressed.connect(confirm_second_chance)
	second_chance_overlay.add_child(confirm)

	var summary := Label.new()
	summary.name = "SecondChanceSummary"
	summary.position = Vector2(260, 490)
	summary.size = Vector2(760, 50)
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.add_theme_font_size_override("font_size", ui_font(18))
	second_chance_overlay.add_child(summary)
	if tutorial_mode:
		var leave := Button.new()
		leave.text = "ACADEMY"
		leave.position = Vector2(25, 24)
		leave.size = Vector2(150, 46)
		leave.pressed.connect(func(): _tutorial_leave(false))
		second_chance_overlay.add_child(leave)
	update_second_chance_summary()

func update_second_chance_summary() -> void:
	if not is_instance_valid(second_chance_overlay):
		return
	var summary := second_chance_overlay.get_node_or_null("SecondChanceSummary") as Label
	var confirm := second_chance_overlay.get_node_or_null("ConfirmSecondChance") as Button
	var count := second_chance_selected.size()
	var granted := second_chance_momentum(count)
	safe_set_text(summary, "%d selected • Opponent gains %d Momentum" % [count, granted])
	safe_set_text(confirm, "KEEP THIS HAND" if count == 0 else "USE SECOND CHANCE")
	if tutorial_mode and tutorial_lesson == 8 and is_instance_valid(confirm):
		confirm.disabled = not (count == 2 and second_chance_selected.has(0) and second_chance_selected.has(1))
		if confirm.disabled: confirm.text = "CHOOSE BOTH HIGH-COST CARDS"

func confirm_second_chance() -> void:
	if not is_instance_valid(second_chance_overlay) or second_chance_overlay.is_queued_for_deletion():
		return
	if tutorial_mode and tutorial_lesson == 8:
		if tutorial_step != 0 or second_chance_selected.size() != 2 or not second_chance_selected.has(0) or not second_chance_selected.has(1): return
		tutorial_step = 1
	second_chance_selected.sort()
	second_chance_selected.reverse()
	var returned: Array = []
	for index in second_chance_selected:
		if index >= 0 and index < player_hand.size():
			returned.append(player_hand.pop_at(index))
	enemy_momentum += second_chance_momentum(returned.size())
	for i in range(returned.size()):
		draw_card(player_deck, player_hand)
	for cd in returned:
		player_deck.push_front(cd)
	player_deck = prepare_balanced_draw_order(player_deck)
	play_sfx("revive")
	second_chance_overlay.hide()
	second_chance_overlay.queue_free()
	second_chance_overlay = null
	second_chance_selected.clear()
	refresh_ui()
	if online_mode:
		online_mulligan_complete=true
		_sync_wait_elapsed = 0.0      # start the battle_begin watchdog now
		_sync_failure_shown = false
		print("ONLINE confirm_second_chance: sending mulligan_done — watchdog started (%ds timeout)" % int(_SYNC_TIMEOUT_SECS))
		_update_online_status("Waiting for opponent…")
		await NetworkManager.send_mulligan_done(serialize_online_state())
		busy=true; player_turn_active=false
		safe_set_text(status_label,"Second Chance locked in. Waiting for your opponent...")
		return
	if hotseat_mode and hotseat_second_chance_stage == 1:
		hotseat_second_chance_stage = 2
		swap_perspective()
		active_player_number = 2
		show_pass_device_overlay("PLAYER 2", "Your opening hand is ready. Take your Second Chance privately.", func(): show_second_chance())
		return
	if hotseat_mode:
		# Both players completed Second Chance. Return Player 1 to the lower side,
		# then begin with the randomly selected player.
		if active_player_number == 2:
			swap_perspective()
		active_player_number = 1
		if not player_goes_first:
			swap_perspective()
			active_player_number = 2
		show_pass_device_overlay("PLAYER %d" % active_player_number, "You take the first turn.", func(): start_player_turn())
		return
	safe_set_text(status_label, "Second Chance complete. %s takes the first turn." % ("You" if player_goes_first else "Opponent"))
	await get_tree().create_timer(0.35).timeout
	if player_goes_first:
		start_player_turn()
	else:
		busy = true
		await enemy_turn()

func activate_player_momentum() -> void:
	if not player_turn_active or game_over or busy or momentum_used_this_turn or player_momentum <= 0:
		return
	if not _tutorial_allow("momentum"): return
	player_momentum -= 1
	momentum_used_this_turn = true
	player_mana = min(MAX_MANA + 1, player_mana + 1)
	play_sfx("evolve_cinematic")
	show_vfx("MOMENTUM +1 PP", Vector2(520, 545), Color(1.0, 0.78, 0.25))
	safe_set_text(status_label, "Momentum activated — +1 temporary Play Point this turn.")
	if tutorial_mode and tutorial_lesson == 8: _tutorial_advance()
	refresh_ui()
	send_online_snapshot()

func enemy_activate_momentum_if_helpful() -> void:
	if enemy_momentum <= 0:
		return
	for cd in enemy_hand:
		if int(cd.get("cost", 0)) == enemy_mana + 1:
			enemy_momentum -= 1
			enemy_mana += 1
			show_vfx("ENEMY MOMENTUM", Vector2(520, 105), Color(1.0, 0.56, 0.20))
			return

func draw_card(deck: Array, hand: Array) -> void:
	if is_same(deck, player_deck): _sl_check(true)
	elif is_same(deck, enemy_deck): _sl_check(false)
	if deck.is_empty():
		return
	var drawn: Dictionary = deck.pop_back()
	if hand.size() >= MAX_HAND:
		deck.push_front(drawn)
		play_sfx("overdraw_revive")
		if is_instance_valid(status_label):
			status_label.text = "%s was Revived to the bottom of the deck — hand limit %d." % [str(drawn.get("name", "Card")), MAX_HAND]
		if is_inside_tree():
			show_vfx("REVIVED", Vector2(550, 475 if is_same(hand, player_hand) else 70), Color(0.55, 0.95, 1.0))
		return
	hand.append(drawn)
	_p_eternal(drawn, player_bonus_pp if is_same(hand, player_hand) else enemy_bonus_pp)
	play_sfx("draw")
	var draw_is_player: bool = is_same(hand, player_hand)
	show_vfx("DRAW", Vector2(520, 490 if draw_is_player else 55), Color(0.72, 0.58, 1.0))
	if is_same(deck, player_deck): _sl_check(true)
	elif is_same(deck, enemy_deck): _sl_check(false)

# The pending draw is consumed before the first await, preventing duplicate clicks.
func _claim_turn_draw() -> void:
	if not _manual_draw_pending or _manual_draw_animating or game_over or not player_turn_active:
		return
	_manual_draw_pending = false
	_manual_draw_animating = true
	_manual_draw_button.hide()
	# Road Beyond can replace the draw pile. Resolve that before revealing its top card.
	_sl_check(true)
	if not player_deck.is_empty() and player_hand.size() < MAX_HAND:
		var drawn: Dictionary = player_deck.back()
		var flight := Control.new()
		flight.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flight.z_index = 900
		add_child(flight)
		var back := CardView.new()
		back.display_mode = CardView.DisplayMode.PREVIEW
		back.setup({}, -1, false, true, player_sleeve_id if not player_sleeve_id.is_empty() else selected_class)
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.pivot_offset = back.size * 0.5
		back.scale = _manual_draw_button.size / back.size
		back.base_scale = back.scale
		back.position = _manual_draw_button.position - back.pivot_offset * (Vector2.ONE - back.scale)
		flight.add_child(back)
		var lift := back.create_tween().set_parallel(true)
		lift.tween_property(back, "position", Vector2(565, 240), 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		lift.tween_property(back, "scale", Vector2.ONE, 0.28)
		await lift.finished
		if game_over or not player_turn_active:
			flight.queue_free()
			_manual_draw_animating = false
			return
		var flip := back.create_tween()
		flip.tween_property(back, "scale:x", 0.02, 0.12)
		await flip.finished
		back.hide()
		var face := CardView.new()
		face.display_mode = CardView.DisplayMode.PREVIEW
		face.setup(drawn.duplicate(true), -1, false, false)
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face.pivot_offset = back.pivot_offset
		face.position = back.position
		face.scale = Vector2(0.02, 1.0)
		flight.add_child(face)
		var reveal := face.create_tween()
		reveal.tween_property(face, "scale:x", 1.0, 0.12)
		reveal.tween_interval(0.22)
		await reveal.finished
		var count := player_hand.size() + 1
		var landing_scale: float = 0.90 if is_mobile_device() else 0.86
		var width := 142.0 * landing_scale
		var spacing := minf(width + 10.0, (player_hand_area.size.x - width - 24.0) / float(maxi(1, count - 1)))
		var total := width + spacing * float(count - 1)
		var target := player_hand_area.position + Vector2((player_hand_area.size.x - total) * 0.5 + spacing * float(count - 1), 8)
		var land := face.create_tween().set_parallel(true)
		land.tween_property(face, "position", target - face.pivot_offset * (1.0 - landing_scale), 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		land.tween_property(face, "scale", Vector2(landing_scale, landing_scale), 0.28)
		await land.finished
		flight.queue_free()
	_manual_draw_animating = false
	if game_over or not player_turn_active:
		return
	draw_card(player_deck, player_hand)
	busy = false
	_tutorial_on_draw()
	safe_set_text(status_label, "Your turn — play cards, attack, or spend Momentum.")
	refresh_ui()
	send_online_snapshot()

func start_player_turn() -> void:
	if game_over: return
	_s_start(true)
	clear_daily_progress_temporary_buffs(true)
	for ally in player_board: ally.erase("rally_protector")
	_p_start(true)
	busy = false; selected_attacker = -1; turn_number += 1; momentum_used_this_turn = false
	_architect_gain_max_pp(true, 1, false); player_mana = player_max_mana
	if card_test_mode:
		player_max_mana = MAX_MANA
		player_mana = MAX_MANA
	for unit in player_board:
		if bool(unit.get("skip_next_attack", false)):
			unit["can_attack"] = false
			unit["skip_next_attack"] = false
		else:
			unit["can_attack"] = true
		unit["evolved_this_turn"] = false
		unit["attacked_this_turn"] = false
	if phoenix_pending_player and not game_over:
		phoenix_pending_player = false
		var t := phoenix_tier_player
		await get_tree().create_timer(0.35).timeout
		if follower_count(player_board) < MAX_BOARD:
			var phoenix := _make_phoenix_card(t, phoenix_journey_player)
			phoenix_journey_player.clear()
			_wf_enter(player_board, phoenix, true)
			var ph_idx_p := player_board.size() - 1
			refresh_ui(true, ph_idx_p, true)
			_phoenix_revive_fx(true, ph_idx_p, t)
			await show_vfx("LAST WORDS RESOLVED: RISES %d/%d" % [t, t], area_center(true), Color(1.0, 0.72, 0.30))
			# Milestone evolutions also apply on board-full delayed returns
			if t in [4, 7, 10]:
				phoenix["attack"]     = int(phoenix.get("attack",     0)) + 2
				phoenix["health"]     = int(phoenix.get("health",     0)) + 2
				phoenix["max_health"] = int(phoenix.get("max_health", 0)) + 2
				phoenix["evolved"]          = true
				phoenix["can_attack"]        = true
				phoenix["evolved_this_turn"] = true
				player_board[ph_idx_p] = phoenix
				await play_evolution_animation(ph_idx_p, 3, true, true)
				await show_vfx("REBIRTH ASCENSION +2/+2", area_center(true), Color(1.0, 0.65, 0.20))
			if t == 10:
				await show_vfx("PYROCLASM — 3 DAMAGE TO ALL!", area_center(true), Color(1.0, 0.28, 0.08))
				await _phoenix_board_aoe(3)
		else:
			await show_vfx("PHOENIX CANNOT RETURN — BOARD FULL", area_center(true), Color(1.0, 0.25, 0.18))
	# The first local hotseat turn always belongs to the chosen starting player.
	_manual_draw_pending = not (turn_number == 1 and (player_goes_first or hotseat_mode)) and not player_deck.is_empty()
	if tutorial_mode:
		_manual_draw_pending = (tutorial_lesson == 3 and tutorial_step == 2) or (tutorial_lesson == 5 and tutorial_step == 1)
	busy = _manual_draw_pending
	if is_instance_valid(_manual_draw_button):
		_manual_draw_button.visible = _manual_draw_pending
	safe_set_text(status_label, "Draw your card to begin." if _manual_draw_pending else "Your turn — play cards, attack, or spend Momentum.")
	reset_turn_timer()
	_immersion_turn_banner(true)
	update_dynamic_music()
	refresh_ui()
	if tutorial_mode and not _tutorial_complete_called: _tutorial_update_coach()

func sponsor_in_play(board: Array) -> bool:
	for unit in board:
		if str(unit.get("ability", "")) == "sponsor" or bool(unit.get("is_sponsor", false)):
			return true
	return false

# Visual-only resurrection burst; no gameplay state or random draws are changed.
func _phoenix_revive_fx(player_side: bool, index: int, tier: int) -> void:
	var area: Control = player_board_area if player_side else enemy_board_area
	var view := find_card_view_for_board_index(area, index)
	var center := area_center(player_side)
	if is_instance_valid(view):
		center = view.get_global_rect().get_center()
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.z_index = 850
	add_child(layer)
	center = layer.get_global_transform().affine_inverse() * center
	var milestone := tier in [4, 7, 10]
	var tint := Color(1.0, 0.48, 0.12) if tier == 10 else Color(1.0, 0.76, 0.30)
	_cinematic_evo_burst(layer, center, tint, 3 if milestone and CardView.graphics_quality > 0 else 1, 8 if CardView.graphics_quality == 0 else (48 if milestone else 24))
	for side in [-1, 1]:
		for i in range(4 if CardView.graphics_quality == 0 else (12 if milestone else 6)):
			var feather := Polygon2D.new()
			feather.polygon = PackedVector2Array([Vector2(0, 0), Vector2(5, -12), Vector2(0, -34), Vector2(-5, -12)])
			feather.color = tint.lightened(float(i % 3) * 0.18)
			feather.position = center
			feather.rotation = float(side) * (0.35 + float(i) * 0.11)
			layer.add_child(feather)
			var t := feather.create_tween().set_parallel(true)
			var spread := float({4: 1.2, 7: 1.65, 10: 2.1}.get(tier, 0.8))
			t.tween_property(feather, "position", center + Vector2(float(side) * (25.0 + i * 13.0), -110.0 + i * 5.0) * spread, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			t.tween_property(feather, "modulate:a", 0.0, 0.9)
	var cleanup := layer.create_tween()
	cleanup.tween_interval(1.45)
	cleanup.tween_callback(layer.queue_free)

func _make_phoenix_card(tier: int, previous: Dictionary = {}) -> Dictionary:
	var phoenix := card("Phoenix Rising", 1, tier, tier, "Courage", "Legendary", "phoenix_rising", 0,
		"Last Words: rises immediately at +1/+1. Evolves on the 3rd, 6th, and 9th rise (+2/+2). 9th rise: 3 damage to all. Falls forever after 9 lives.",
		"star", "jd-125")
	phoenix["phoenix_tier"] = tier
	phoenix["max_health"]   = tier
	phoenix["can_attack"]   = false
	phoenix["summoned_turn"] = turn_number
	# A new life resets paid progression eligibility and attack history, but
	# retains the cumulative purchased stat bonuses from earlier lives.
	var bonus := int(previous.get("phoenix_paid_bonus", 0))
	phoenix["phoenix_paid_bonus"] = bonus
	if bonus > 0:
		phoenix["attack"] += bonus
		phoenix["health"] += bonus
		phoenix["max_health"] += bonus
	return phoenix

## Deals flat AOE damage to every non-amulet follower on both boards, then
## cascades deaths. Called by the Phoenix Rising 9th-return Last Words.
func _phoenix_board_aoe(damage: int) -> void:
	for unit in player_board:
		if not bool(unit.get("is_amulet", false)) and not _wf_effect_immune(unit) and not _hope_damage_immune(unit):
			unit["health"] = int(unit.get("health", 0)) - damage
	for unit in enemy_board:
		if not bool(unit.get("is_amulet", false)) and not _wf_effect_immune(unit) and not _hope_damage_immune(unit):
			unit["health"] = int(unit.get("health", 0)) - damage
	refresh_ui()
	await get_tree().create_timer(0.30).timeout
	# High → low index so removals don't shift earlier positions
	for i in range(player_board.size() - 1, -1, -1):
		if not bool(player_board[i].get("is_amulet", false)) and not _wf_effect_immune(player_board[i]) and int(player_board[i].get("health", 1)) <= 0:
			await destroy_unit(player_board, i, true)
	for i in range(enemy_board.size() - 1, -1, -1):
		if not bool(enemy_board[i].get("is_amulet", false)) and not _wf_effect_immune(enemy_board[i]) and int(enemy_board[i].get("health", 1)) <= 0:
			await destroy_unit(enemy_board, i, false)
	check_winner()
	refresh_ui()

func create_sponsee(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	if follower_count(board) >= MAX_BOARD or not sponsor_in_play(board):
		return
	var path := selected_class if player_side else enemy_class
	var token := card("Sponsee", 2, 3, 3, "Universal", "Token", "sponsee", 0, "Guided by %s." % path, "hands")
	token["is_sponsee"] = true
	token["sponsor_protection"] = true
	match path:
		"Courage":
			token["attack"] = 4
			token["can_attack"] = true
			token["display_text"] = "Courage Path: Charge. Legacy restores 2 Defense."
		"Hope":
			token["health"] = 5
			token["max_health"] = 5
			token["display_text"] = "Hope Path: Legacy restores 5 Defense."
		"Serenity":
			token["health"] = 5
			token["max_health"] = 5
			token["ability"] = "guard"
			token["display_text"] = "Serenity Path: Protector. Legacy restores 3 Defense."
		"Purpose":
			token["display_text"] = "Purpose Path: Gain 2 Progress when this enters play."
			add_progress(player_side, 2)
	_wf_enter(board, token, player_side)
	await show_vfx("%s SPONSEE" % path.to_upper(), area_center(player_side), Color(1.0,0.82,0.34))

func clear_daily_progress_temporary_buffs(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	for ally in board:
		var temp_bonus := int(ally.get("daily_progress_temp_attack", 0))
		if temp_bonus > 0:
			ally["attack"] = maxi(0, int(ally.get("attack", 0)) - temp_bonus)
			ally["daily_progress_temp_attack"] = 0

func trigger_daily_progress_end_turn(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	var active: Dictionary = {}
	for unit in board:
		if str(unit.get("ability", "")) == "daily_progress":
			active = unit
			break
	if active.is_empty():
		return
	var remaining_pp := player_mana if player_side else enemy_mana
	if remaining_pp != 0:
		return
	var rebuilt := player_life_rebuilt if player_side else enemy_life_rebuilt
	if rebuilt:
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		for ally in board:
			if bool(ally.get("is_amulet", false)):
				continue
			ally["attack"] = int(ally.get("attack", 0)) + 1
			ally["daily_progress_temp_attack"] = int(ally.get("daily_progress_temp_attack", 0)) + 1
		await show_vfx("A LIFE REBUILT — DRAW + BOARD POWER", area_center(player_side), Color(1.0, 0.84, 0.34))
		return
	add_progress(player_side, 1)
	for ally in board:
		if bool(ally.get("is_amulet", false)):
			continue
		ally["attack"] = int(ally.get("attack", 0)) + 1
		ally["daily_progress_temp_attack"] = int(ally.get("daily_progress_temp_attack", 0)) + 1
	var counters := player_progress_counters if player_side else enemy_progress_counters
	var three_done := player_daily_progress_three_triggered if player_side else enemy_daily_progress_three_triggered
	if counters >= 3 and not three_done:
		if player_side:
			player_daily_progress_three_triggered = true
			_architect_gain_max_pp(true, 1)
		else:
			enemy_daily_progress_three_triggered = true
			_architect_gain_max_pp(false, 1)
		for ally in board:
			if bool(ally.get("is_amulet", false)):
				continue
			ally["attack"] = int(ally.get("attack", 0)) + 1
			ally["health"] = int(ally.get("health", 0)) + 1
			ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
		await show_vfx("3 PROGRESS — +1 MAX PP, ALLIES +1/+1", area_center(player_side), Color(0.55, 0.88, 1.0))
	if counters >= 6:
		if player_side:
			player_life_rebuilt = true
		else:
			enemy_life_rebuilt = true
		active["name"] = "A Life Rebuilt"
		active["id"] = "JD-196"
		active["display_text"] = "End a turn with 0 PP: Draw a card and give allied followers +1 Attack until your next turn."
		await show_vfx("A LIFE REBUILT", area_center(player_side), Color(1.0, 0.84, 0.34))

func apply_sanctuary_serenity_buff(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	var has_sanctuary := false
	for unit in board:
		if str(unit.get("ability", "")) == "sanctuary_serenity":
			has_sanctuary = true
			break
	if not has_sanctuary:
		return
	var area_sct: Control = player_board_area if player_side else enemy_board_area
	for i in range(board.size()):
		var ally: Dictionary = board[i]
		if bool(ally.get("is_amulet", false)):
			continue
		ally["attack"] = int(ally.get("attack", 0)) + 1
		ally["health"] = int(ally.get("health", 0)) + 1
		ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
		show_buff_flash(find_card_view_for_board_index(area_sct, i), "+1/+1", Color(0.55, 0.9, 1.0))
		await show_vfx("SANCTUARY — ALLY +1/+1", area_center(player_side), Color(0.55, 0.9, 1.0))
		return

func trigger_leader_recovery_progress(player_side: bool, ability: String) -> void:
	var board: Array = player_board if player_side else enemy_board
	var active: Dictionary = {}
	for unit in board:
		if str(unit.get("ability", "")) == ability:
			active = unit
			break
	if active.is_empty():
		return
	var evolved: bool = (player_courage_recovery_evolved if player_side else enemy_courage_recovery_evolved) if ability == "standing_ground" else (player_hope_recovery_evolved if player_side else enemy_hope_recovery_evolved)
	var milestone_done: bool = (player_courage_recovery_milestone if player_side else enemy_courage_recovery_milestone) if ability == "standing_ground" else (player_hope_recovery_milestone if player_side else enemy_hope_recovery_milestone)
	if evolved:
		if ability == "standing_ground":
			for ally in board:
				if bool(ally.get("is_amulet", false)): continue
				ally["attack"] = int(ally.get("attack", 0)) + 1
				ally["daily_progress_temp_attack"] = int(ally.get("daily_progress_temp_attack", 0)) + 1
			await show_vfx("UNBREAKABLE RESOLVE — ALLIES +1 ATTACK", area_center(player_side), Color(1.0, 0.42, 0.2))
		else:
			if player_side: player_health = mini(player_max_defense, player_health + 2)
			else: enemy_health = mini(enemy_max_defense, enemy_health + 2)
			await show_vfx("RENEWED HOPE — RESTORE 2", area_center(player_side), Color(1.0, 0.85, 0.5))
		return
	add_progress(player_side, 1)
	var counters := player_progress_counters if player_side else enemy_progress_counters
	if counters >= 3 and not milestone_done:
		if ability == "standing_ground":
			if player_side: player_courage_recovery_milestone = true
			else: enemy_courage_recovery_milestone = true
			for ally in board:
				if bool(ally.get("is_amulet", false)): continue
				ally["attack"] = int(ally.get("attack", 0)) + 1
			await show_vfx("3 PROGRESS — ALLIES +1 ATTACK", area_center(player_side), Color(1.0, 0.55, 0.25))
		else:
			if player_side: player_hope_recovery_milestone = true
			else: enemy_hope_recovery_milestone = true
			if player_side: player_health = mini(player_max_defense, player_health + 3)
			else: enemy_health = mini(enemy_max_defense, enemy_health + 3)
			for ally in board:
				if bool(ally.get("is_amulet", false)): continue
				ally["health"] = int(ally.get("health", 0)) + 1
				ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
				break
			await show_vfx("3 PROGRESS — RESTORE 3 + ALLY +1/+1", area_center(player_side), Color(1.0, 0.85, 0.62))
	if counters >= 6:
		if ability == "standing_ground":
			if player_side: player_courage_recovery_evolved = true
			else: enemy_courage_recovery_evolved = true
			active["name"] = "Unbreakable Resolve"
			active["display_text"] = "Amulet — Whenever you attack the enemy leader directly, give all allies +1 Attack until your next turn."
			await show_vfx("UNBREAKABLE RESOLVE", area_center(player_side), Color(1.0, 0.42, 0.2))
		else:
			if player_side: player_hope_recovery_evolved = true
			else: enemy_hope_recovery_evolved = true
			active["name"] = "Renewed Hope"
			active["display_text"] = "Amulet — Whenever you recover a card from the Relapse Zone, restore 2 Defense."
			await show_vfx("RENEWED HOPE", area_center(player_side), Color(1.0, 0.85, 0.5))

func trigger_calm_heal(player_side: bool) -> void:
	var attacked := player_attacked_this_turn if player_side else enemy_attacked_this_turn
	if attacked:
		return
	var board: Array = player_board if player_side else enemy_board
	var active: Dictionary = {}
	for unit in board:
		if str(unit.get("ability", "")) == "calm_heal":
			active = unit
			break
	if active.is_empty():
		return
	var amount := maxi(1, int(active.get("amount", 1)))
	if player_side: player_health = mini(player_max_defense, player_health + amount)
	else: enemy_health = mini(enemy_max_defense, enemy_health + amount)
	await apply_sanctuary_serenity_buff(player_side)
	await _trigger_on_leader_healed(player_side)
	await show_vfx("CALM — RESTORE %d" % amount, area_center(player_side), Color(0.4, 1.0, 0.7))

func sponsor_end_turn(_player_side: bool) -> void:
	await _sl_end(_player_side)

func end_player_turn() -> void:
	if game_over or busy: return
	if not _tutorial_allow("end"): return
	busy = true
	training_on_end_turn()
	_tutorial_on_end_turn()
	await _s_end(true)
	if game_over: return
	await trigger_calm_heal(true)
	player_attacked_this_turn = false
	await trigger_daily_progress_end_turn(true)
	await sponsor_end_turn(true)
	_tutorial_after_end_effects()
	if tutorial_mode and _tutorial_complete_called:
		busy = false
		refresh_ui()
		return
	_wf_unbreakable_end_turn(true)
	_wf_rally_end_turn(true)
	_s_expire_temporary(true)
	player_turn_active = false
	if is_instance_valid(slacking_popup):
		slacking_popup.queue_free()
	busy = true
	selected_attacker = -1
	selected_evolution_cost = 0
	if is_instance_valid(end_turn_button):
		safe_set_disabled(end_turn_button, true)
	_wf_try_deck_summon(true)
	_wf_try_deck_summon(false)
	if online_mode:
		await send_online_snapshot("end_turn")
		if player_turn_active or game_over:
			return
		safe_set_text(status_label,"Opponent's turn...")
		refresh_ui()
		return
	if hotseat_mode:
		swap_perspective()
		active_player_number = 2 if active_player_number == 1 else 1
		show_pass_device_overlay("PLAYER %d" % active_player_number, "Pass the device. Your hand stays hidden until you continue.", func(): start_player_turn())
		return
	safe_set_text(status_label, "Opponent's turn...")
	refresh_ui()
	await get_tree().create_timer(0.45).timeout
	await enemy_turn()

func swap_perspective() -> void:
	var tmp_s := _s_player; _s_player = _s_enemy; _s_enemy = tmp_s
	var tmp_array: Array
	tmp_array = player_deck; player_deck = enemy_deck; enemy_deck = tmp_array
	tmp_array = player_hand; player_hand = enemy_hand; enemy_hand = tmp_array
	tmp_array = player_board; player_board = enemy_board; enemy_board = tmp_array
	tmp_array = player_relapse; player_relapse = enemy_relapse; enemy_relapse = tmp_array
	var tmp_p_step_count := player_p_step_count; player_p_step_count = enemy_p_step_count; enemy_p_step_count = tmp_p_step_count
	var tmp_p_next_discount := player_p_next_discount; player_p_next_discount = enemy_p_next_discount; enemy_p_next_discount = tmp_p_next_discount
	var tmp_bonus_pp := player_bonus_pp; player_bonus_pp = enemy_bonus_pp; enemy_bonus_pp = tmp_bonus_pp
	var tmp_architect := player_architect_active; player_architect_active = enemy_architect_active; enemy_architect_active = tmp_architect
	var tmp_rally := player_rally_active; player_rally_active = enemy_rally_active; enemy_rally_active = tmp_rally
	var tmp_followers_entered := player_followers_entered; player_followers_entered = enemy_followers_entered; enemy_followers_entered = tmp_followers_entered
	var tmp_unbreakable_called := player_unbreakable_called; player_unbreakable_called = enemy_unbreakable_called; enemy_unbreakable_called = tmp_unbreakable_called
	var tmp_max_defense := player_max_defense; player_max_defense = enemy_max_defense; enemy_max_defense = tmp_max_defense
	var tmp_int := player_courage_destroyed; player_courage_destroyed = enemy_courage_destroyed; enemy_courage_destroyed = tmp_int
	tmp_int = player_health; player_health = enemy_health; enemy_health = tmp_int
	tmp_int = player_mana; player_mana = enemy_mana; enemy_mana = tmp_int
	tmp_int = player_max_mana; player_max_mana = enemy_max_mana; enemy_max_mana = tmp_int
	tmp_int = player_momentum; player_momentum = enemy_momentum; enemy_momentum = tmp_int
	var tmp_bool_array: Array[bool] = player_evolutions_used; player_evolutions_used = enemy_evolutions_used; enemy_evolutions_used = tmp_bool_array
	var tmp_class := selected_class; selected_class = enemy_class; enemy_class = tmp_class
	# These mechanics belong to a player, not to the top/bottom display position.
	var jd_swap_0 := player_courage_entered; player_courage_entered = enemy_courage_entered; enemy_courage_entered = jd_swap_0
	var jd_swap_1 := player_progress_counters; player_progress_counters = enemy_progress_counters; enemy_progress_counters = jd_swap_1
	var jd_swap_2 := player_purpose_evolves; player_purpose_evolves = enemy_purpose_evolves; enemy_purpose_evolves = jd_swap_2
	var jd_swap_3 := player_pending_temp_pp; player_pending_temp_pp = enemy_pending_temp_pp; enemy_pending_temp_pp = jd_swap_3
	var jd_swap_4 := player_renewal; player_renewal = enemy_renewal; enemy_renewal = jd_swap_4
	var jd_swap_5 := player_trail_turn; player_trail_turn = enemy_trail_turn; enemy_trail_turn = jd_swap_5
	var jd_swap_6 := _dawn_seq_player_stage; _dawn_seq_player_stage = _dawn_seq_enemy_stage; _dawn_seq_enemy_stage = jd_swap_6
	var jd_swap_7 := phoenix_tier_player; phoenix_tier_player = phoenix_tier_enemy; phoenix_tier_enemy = jd_swap_7
	var jd_swap_8 := phoenix_pending_player; phoenix_pending_player = phoenix_pending_enemy; phoenix_pending_enemy = jd_swap_8
	var jd_swap_9 := phoenix_journey_player; phoenix_journey_player = phoenix_journey_enemy; phoenix_journey_enemy = jd_swap_9
	var jd_swap_10 := player_daily_progress_three_triggered; player_daily_progress_three_triggered = enemy_daily_progress_three_triggered; enemy_daily_progress_three_triggered = jd_swap_10
	var jd_swap_11 := player_life_rebuilt; player_life_rebuilt = enemy_life_rebuilt; enemy_life_rebuilt = jd_swap_11
	var jd_swap_12 := player_walking_free_active; player_walking_free_active = enemy_walking_free_active; enemy_walking_free_active = jd_swap_12
	var jd_swap_13 := player_courage_recovery_milestone; player_courage_recovery_milestone = enemy_courage_recovery_milestone; enemy_courage_recovery_milestone = jd_swap_13
	var jd_swap_14 := player_courage_recovery_evolved; player_courage_recovery_evolved = enemy_courage_recovery_evolved; enemy_courage_recovery_evolved = jd_swap_14
	var jd_swap_15 := player_hope_recovery_milestone; player_hope_recovery_milestone = enemy_hope_recovery_milestone; enemy_hope_recovery_milestone = jd_swap_15
	var jd_swap_16 := player_hope_recovery_evolved; player_hope_recovery_evolved = enemy_hope_recovery_evolved; enemy_hope_recovery_evolved = jd_swap_16
	var jd_swap_17 := player_attacked_this_turn; player_attacked_this_turn = enemy_attacked_this_turn; enemy_attacked_this_turn = jd_swap_17
	var jd_swap_18 := player_believer_active; player_believer_active = enemy_believer_active; enemy_believer_active = jd_swap_18
	var jd_swap_19 := player_low_health_barked; player_low_health_barked = enemy_low_health_barked; enemy_low_health_barked = jd_swap_19
	var jd_swap_20 := player_signature_attack_spoken; player_signature_attack_spoken = enemy_signature_attack_spoken; enemy_signature_attack_spoken = jd_swap_20
	var jd_swap_21 := player_deck_mode; player_deck_mode = enemy_deck_mode; enemy_deck_mode = jd_swap_21
	var jd_swap_22 := player_custom_deck_ids; player_custom_deck_ids = enemy_custom_deck_ids; enemy_custom_deck_ids = jd_swap_22
	update_leaders()
	refresh_ui()

func show_pass_device_overlay(title_text: String, message: String, callback: Callable) -> void:
	busy = true
	player_turn_active = false
	if is_instance_valid(player_hand_area): player_hand_area.hide()
	overlay.visible = true
	for child in overlay.get_children():
		overlay.remove_child(child)
		child.queue_free()
	var panel := Panel.new(); panel.position=Vector2(325,150); panel.size=Vector2(630,420)
	var st := StyleBoxFlat.new(); st.bg_color=Color(0.015,0.03,0.065,0.985); st.border_color=Color(0.96,0.78,0.30); st.set_border_width_all(4); st.set_corner_radius_all(24); st.shadow_color=Color(0,0,0,0.8); st.shadow_size=18
	panel.add_theme_stylebox_override("panel",st); overlay.add_child(panel)
	var title := Label.new(); title.text=title_text; title.position=Vector2(45,55); title.size=Vector2(540,70); title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; title.add_theme_font_size_override("font_size",ui_font(42)); title.add_theme_color_override("font_color",Color(1.0,0.82,0.34)); panel.add_child(title)
	var msg := Label.new(); msg.text=message; msg.position=Vector2(75,150); msg.size=Vector2(480,95); msg.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; msg.vertical_alignment=VERTICAL_ALIGNMENT_CENTER; msg.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; msg.add_theme_font_size_override("font_size",ui_font(22)); panel.add_child(msg)
	var ready := Button.new(); ready.text="I'M READY"; ready.position=Vector2(175,290); ready.size=Vector2(280,72); ready.add_theme_font_size_override("font_size",ui_font(24)); ready.pressed.connect(func():
		if not overlay.visible: return
		overlay.visible = false
		ready.disabled = true
		if is_instance_valid(player_hand_area): player_hand_area.show()
		busy = false
		callback.call())
	panel.add_child(ready)

func enemy_turn() -> void:
	if tutorial_mode:
		await _run_tutorial_enemy_turn()
		if not game_over:
			start_player_turn()
		return
	_s_start(false)
	clear_daily_progress_temporary_buffs(false)
	for ally in enemy_board: ally.erase("rally_protector")
	_p_start(false)
	if phoenix_pending_enemy and not game_over:
		phoenix_pending_enemy = false
		var t := phoenix_tier_enemy
		await get_tree().create_timer(0.35).timeout
		if follower_count(enemy_board) < MAX_BOARD:
			var phoenix := _make_phoenix_card(t, phoenix_journey_enemy)
			phoenix_journey_enemy.clear()
			phoenix["can_attack"] = false
			_wf_enter(enemy_board, phoenix, false)
			var ph_idx_e := enemy_board.size() - 1
			refresh_ui(true, -1, false)
			_phoenix_revive_fx(false, ph_idx_e, t)
			await show_vfx("LAST WORDS RESOLVED: RISES %d/%d" % [t, t], area_center(false), Color(1.0, 0.72, 0.30))
			if t in [4, 7, 10]:
				phoenix["attack"]     = int(phoenix.get("attack",     0)) + 2
				phoenix["health"]     = int(phoenix.get("health",     0)) + 2
				phoenix["max_health"] = int(phoenix.get("max_health", 0)) + 2
				phoenix["evolved"]          = true
				phoenix["can_attack"]        = false
				phoenix["evolved_this_turn"] = true
				enemy_board[ph_idx_e] = phoenix
				await play_evolution_animation(ph_idx_e, 3, false, true)
				await show_vfx("REBIRTH ASCENSION +2/+2", area_center(false), Color(1.0, 0.65, 0.20))
			if t == 10:
				await show_vfx("PYROCLASM — 3 DAMAGE TO ALL!", area_center(false), Color(1.0, 0.28, 0.08))
				await _phoenix_board_aoe(3)
		else:
			await show_vfx("PHOENIX CANNOT RETURN — BOARD FULL", area_center(false), Color(1.0, 0.25, 0.18))
	_architect_gain_max_pp(false, 1, false); enemy_mana = enemy_max_mana
	_immersion_turn_banner(false)
	if not (turn_number == 0 and not player_goes_first):
		draw_card(enemy_deck, enemy_hand)
	enemy_activate_momentum_if_helpful()
	for unit in enemy_board:
		if bool(unit.get("skip_next_attack", false)):
			unit["can_attack"] = false
			unit["skip_next_attack"] = false
		else:
			unit["can_attack"] = true
		unit["evolved_this_turn"] = false
		unit["attacked_this_turn"] = false
	while true:
		var best := -1
		var affordable: Array = []
		for i in range(enemy_hand.size()):
			var candidate: Dictionary = enemy_hand[i]
			var can_fit := _card_fits_board(candidate, enemy_board)
			if can_fit and _p_play_cost(candidate, false) <= enemy_mana and _wf_summon_allowed(candidate, false):
				affordable.append(i)
				if best == -1 or int(candidate["cost"]) > int(enemy_hand[best]["cost"]): best = i
		if best == -1: break
		if practice_mode:
			# A beginner opponent doesn't optimize its curve: sometimes it
			# leaves mana on the table for the rest of the turn, and when it
			# does play, it isn't always the best/most expensive option.
			if randf() < PRACTICE_MISPLAY_CHANCE:
				break
			best = affordable[randi() % affordable.size()]
		var unit: Dictionary = enemy_hand.pop_at(best)
		enemy_mana -= _p_play_cost(unit, false); _p_consume_discount(unit, false)
		_tactical_record(false, "Played " + str(unit.get("name", "card")), unit)
		await _sl_played(unit, false)
		if game_over: return
		_s_played(unit, false)
		if game_over: return
		if bool(unit.get("is_spell", false)):
			await resolve_spell(unit, false)
			_sl_check(false)
			enemy_relapse.append(unit)
			refresh_ui()
			await get_tree().create_timer(0.28).timeout
			continue
		unit["can_attack"] = unit["ability"] in ["charge", "charge_storm", "rush"]
		unit["summoned_turn"] = turn_number
		if str(unit.get("faction", "")) == "Courage" and _p_follower(unit):
			enemy_courage_entered += 1
			if has_evolved_rise_together(enemy_board):
				unit["can_attack"] = true
				unit["determination_from_rise"] = true
		_wf_enter(enemy_board, unit, false, true)
		refresh_ui(true, enemy_board.size() - 1, false)
		play_battle_bark(enemy_leader, enemy_class, "play", false)
		await get_tree().create_timer(0.38).timeout
		await resolve_on_play(unit, false)
		_wf_try_deck_summon(false)
	await enemy_use_evolution()
	var attackers := enemy_board.duplicate()
	for attacker in attackers:
		if game_over: return
		if not enemy_board.has(attacker) or bool(attacker.get("is_amulet", false)) or not bool(attacker.get("can_attack", false)): continue
		var target_index := first_guard_index(player_board)
		if target_index < 0:
			for candidate_index in range(player_board.size()):
				if not bool(player_board[candidate_index].get("is_amulet", false)):
					var candidate_text := (str(player_board[candidate_index].get("text", "")) + " " + str(player_board[candidate_index].get("display_text", ""))).to_lower()
					if not _attack_target_protected(player_board[candidate_index]):
						target_index = candidate_index
						break
		var attacker_text := (str(attacker.get("text", "")) + " " + str(attacker.get("display_text", "")) + " " + str(attacker.get("ability", ""))).to_lower()
		if target_index < 0 and not _journey_can_target_leader(attacker):
			continue
		if practice_mode and randf() < PRACTICE_SKIP_ATTACK_CHANCE:
			continue
		await animate_enemy_attack(enemy_board.find(attacker), target_index)
		if game_over: return
		if enemy_board.has(attacker) and str(attacker.get("ability","")) == "sl_victory" and bool(attacker.get("can_attack",false)):
			var next_guard := first_guard_index(player_board)
			await animate_enemy_attack(enemy_board.find(attacker), next_guard)
			if game_over: return
		await get_tree().create_timer(0.22).timeout
	await _s_end(false)
	if game_over: return
	await trigger_calm_heal(false)
	enemy_attacked_this_turn = false
	await trigger_daily_progress_end_turn(false)
	await sponsor_end_turn(false)
	_wf_unbreakable_end_turn(false)
	_wf_rally_end_turn(false)
	_s_expire_temporary(false)
	start_player_turn()

func enemy_use_evolution() -> void:
	if enemy_board.is_empty():
		return
	if turn_number < 4:
		return
	if practice_mode and randf() < PRACTICE_SKIP_EVOLVE_CHANCE:
		return
	var chosen_cost: int = 0
	var target_index: int = -1
	var best_attack: int = -1
	for cost in [3, 2, 1]:
		if enemy_mana < cost or enemy_evolutions_used[cost - 1]:
			continue
		for i in range(enemy_board.size()):
			if not _journey_eligible(enemy_board[i], cost):
				continue
			var current_attack: int = int(enemy_board[i].get("attack", 0))
			if current_attack > best_attack:
				best_attack = current_attack
				target_index = i
				chosen_cost = cost
		if target_index >= 0:
			break
	if target_index >= 0:
		await evolve_follower(target_index, chosen_cost, false)
		await get_tree().create_timer(0.25).timeout

func play_card(index: int) -> void:
	if game_over or busy or not player_turn_active or index < 0 or index >= player_hand.size(): return
	var chosen: Dictionary = player_hand[index]
	if not _tutorial_allow("play", str(chosen.get("name", ""))): return
	if not _card_fits_board(chosen, player_board):
		status_label.text = "Your board is full."
		return
	var effective_cost := _p_play_cost(chosen, true)
	if effective_cost > player_mana:
		safe_set_text(status_label, "You need %d PP for %s." % [effective_cost, chosen["name"]])
		return
	busy = true; player_mana -= effective_cost; _p_consume_discount(chosen, true); chosen = player_hand.pop_at(index)
	_tactical_record(true, "Played " + str(chosen.get("name", "card")), chosen)
	await _sl_played(chosen, true)
	if game_over: return
	_s_played(chosen, true)
	if game_over: return
	if bool(chosen.get("is_spell", false)):
		play_sfx("play")
		await resolve_spell(chosen, true)
		_sl_check(true)
		player_relapse.append(chosen)
		training_on_card_played(chosen)
		busy = false
		refresh_ui()
		send_online_snapshot()
		return
	chosen["can_attack"] = chosen["ability"] in ["charge", "charge_storm", "rush"]
	chosen["summoned_turn"] = turn_number
	if str(chosen.get("faction", "")) == "Courage" and _p_follower(chosen):
		player_courage_entered += 1
		if has_evolved_rise_together(player_board):
			chosen["can_attack"] = true
			chosen["determination_from_rise"] = true

	elif str(chosen.get("faction", "")) == "Purpose" and player_walking_free_active:
		chosen["can_attack"] = true
		chosen["rush_from_walking_free"] = true
	_wf_enter(player_board, chosen, true, true); status_label.text = "%s enters the field!" % chosen["name"]
	play_sfx("platinum" if str(chosen.get("rarity", "")) == "Platinum" else "play")
	refresh_ui(true, player_board.size() - 1, true)
	# Class-colored summon burst at player board
	if is_instance_valid(player_board_area):
		var sp := player_board_area.global_position + player_board_area.size * 0.5
		var summon_view: CardView = find_card_view_for_board_index(player_board_area, player_board.size() - 1)
		if is_instance_valid(summon_view):
				sp = summon_view.global_position + summon_view.size * 0.5
				summon_view.scale = Vector2(0.05, 0.05)
				var summon_tween := create_tween()
				summon_tween.tween_property(summon_view, "scale", Vector2(1.15, 1.15), 0.28)
				summon_tween.tween_property(summon_view, "scale", Vector2.ONE, 0.16)
		var sc := class_accent_color(str(chosen.get("faction", selected_class)))
		var summon_color: Color = sc
		var summon_rarity: String = str(chosen.get("rarity", "Bronze"))
		var summon_rings: int = 2
		var summon_sparks: int = 12
		if summon_rarity == "Bronze":
			summon_color = Color(0.80, 0.45, 0.20, 1.0)
		if summon_rarity == "Silver":
			summon_color = Color(0.82, 0.88, 0.95, 1.0)
			summon_rings = 3
			summon_sparks = 18
		elif summon_rarity == "Gold":
			summon_color = Color(1.0, 0.72, 0.12, 1.0)
			summon_rings = 4
			summon_sparks = 24
		elif summon_rarity == "Epic":
			summon_color = Color(0.65, 0.30, 1.0, 1.0)
			summon_rings = 6
			summon_sparks = 36
		elif summon_rarity == "Legendary":
			summon_color = Color(1.0, 0.28, 0.08, 1.0)
			summon_rings = 7
			summon_sparks = 44
		elif summon_rarity == "Signature Platinum":
			summon_color = Color(.35, 0.90, 1.0, 1.0)
			summon_rings = 8
			summon_sparks = 54
		_spawn_impact_ring(sp, summon_color,  1)
		_spawn_impact_sparks(sp, summon_color, summon_sparks)
	await get_tree().create_timer(0.65).timeout
	play_battle_bark(player_leader, selected_class, "play", true)
	await get_tree().create_timer(0.34).timeout; await resolve_on_play(chosen, true)
	training_on_card_played(chosen)
	busy = false; refresh_ui(); send_online_snapshot()

func resolve_spell(spell: Dictionary, player_side: bool, repeated: bool = false) -> void:
	var caster_faction := selected_class if player_side else enemy_class
	if not repeated and caster_faction == "Serenity":
		play_battle_bark(player_leader if player_side else enemy_leader, caster_faction, "spell", player_side)
	if str(spell.get("ability", "")).begins_with("sl_"):
		await _sl_spell(spell, player_side)
		return
	var repeat_spell := not repeated and _s_has(player_side, "s_ascendant", 25) and not bool(_s_state(player_side).get("repeated", false))
	if repeat_spell: _s_state(player_side)["repeated"] = true
	var ability := str(spell.get("ability", ""))
	if ability.begins_with("s_spell_"):
		await _s_resolve(ability, player_side)
	elif ability.begins_with("p_"):
		_p_spell(ability, player_side)
	elif ability == "absolute_surrender":
		await destroy_all_followers_on_side(enemy_board if player_side else player_board, not player_side)
		await _hope_heal(player_side, 4)
		for i in range(2): draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
	elif ability == "second_chance":
		var foes: Array = enemy_board if player_side else player_board
		var ranked: Array = []
		for i in range(foes.size()):
			if not bool(foes[i].get("is_amulet", false)) and not _wf_effect_immune(foes[i]):
				ranked.append({"index": i, "attack": int(foes[i].get("attack", 0))})
		ranked.sort_custom(func(a, b): return int(a["attack"]) > int(b["attack"]))
		var targets: Array = []
		for entry in ranked.slice(0, mini(3, ranked.size())):
			targets.append(int(entry["index"]))
		for target_index in targets:
			var newcomer := card("Newcomer", 1, 1, 1, "Universal", "Bronze", "", 0, "A transformed 1/1 Newcomer.", "road")
			newcomer["can_attack"] = false
			newcomer["summoned_turn"] = turn_number
			foes[target_index] = newcomer
		if player_side:
			player_health = min(player_max_defense, player_health + 3)
		else:
			enemy_health = min(enemy_max_defense, enemy_health + 3)
		await _trigger_on_leader_healed(player_side)
		await show_vfx("SECOND CHANCE — 3 THREATS REDEEMED", area_center(not player_side), Color(1.0, 0.86, 0.35))
	elif ability == "strategic_collapse":
		var choice := 0
		if player_side:
			choice = await request_strategic_collapse_choice()
		else:
			choice = choose_strategic_collapse_ai()
		var foes: Array = enemy_board if player_side else player_board
		if choice == 0:
			for i in range(foes.size() - 1, -1, -1):
				if (bool(foes[i].get("is_amulet", false)) or _wf_effect_immune(foes[i])):
					continue
				foes[i]["health"] = int(foes[i].get("health", 0)) - 5
				if int(foes[i].get("health", 0)) <= 0:
					await destroy_unit(foes, i, not player_side)
			await show_vfx("STRATEGIC COLLAPSE — 5 DAMAGE", area_center(not player_side), Color(0.38, 0.7, 1.0))
		else:
			for i in range(foes.size() - 1, -1, -1):
				if (bool(foes[i].get("is_amulet", false)) or _wf_effect_immune(foes[i])):
					continue
				if int(foes[i].get("attack", 0)) <= 5:
					return_unit_to_hand(foes, i, not player_side)
			await show_vfx("STRATEGIC COLLAPSE — BOARD RETURNED", area_center(not player_side), Color(0.45, 0.82, 1.0))
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
	elif ability == "calm_after_storm":
		var destroyed := 0
		destroyed += await destroy_all_followers_on_side(player_board, true)
		destroyed += await destroy_all_followers_on_side(enemy_board, false)
		if player_side:
			player_health = min(player_max_defense, player_health + 6)
		else:
			enemy_health = min(enemy_max_defense, enemy_health + 6)
		if destroyed >= 5:
			for _i in range(2):
				draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		await _trigger_on_leader_healed(player_side)
		await show_vfx("CALM AFTER THE STORM — %d FOLLOWERS CLEARED" % destroyed, Vector2(640, 350), Color(0.58, 0.9, 1.0))
	if repeat_spell and not game_over: await resolve_spell(spell, player_side, true)
	refresh_ui()

func destroy_all_followers_on_side(board: Array, owner_player_side: bool) -> int:
	var count := 0
	for i in range(board.size() - 1, -1, -1):
		if (bool(board[i].get("is_amulet", false)) or _wf_effect_immune(board[i])):
			continue
		count += 1
		await destroy_unit(board, i, owner_player_side)
	return count

func choose_strategic_collapse_ai() -> int:
	var damage_score := 0
	var bounce_score := 0
	for unit in player_board:
		if bool(unit.get("is_amulet", false)):
			continue
		if int(unit.get("health", 0)) <= 5:
			damage_score += 1
		if int(unit.get("attack", 0)) <= 5:
			bounce_score += 1
	return 1 if bounce_score > damage_score else 0

func request_strategic_collapse_choice() -> int:
	spell_choice_result = -1
	overlay.visible = true
	for child in overlay.get_children():
		overlay.remove_child(child)
		child.queue_free()
	var panel := Panel.new()
	panel.position = Vector2(310, 175)
	panel.size = Vector2(660, 360)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.02, 0.04, 0.09, 0.98)
	style.border_color = Color(0.35, 0.72, 1.0)
	style.set_border_width_all(4)
	style.set_corner_radius_all(22)
	panel.add_theme_stylebox_override("panel", style)
	overlay.add_child(panel)
	var title := Label.new()
	title.text = "STRATEGIC COLLAPSE — CHOOSE ONE"
	title.position = Vector2(40, 35)
	title.size = Vector2(580, 50)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(28))
	panel.add_child(title)
	var damage := Button.new()
	damage.text = "DEAL 5 TO ALL ENEMY FOLLOWERS"
	damage.position = Vector2(70, 115)
	damage.size = Vector2(520, 70)
	damage.pressed.connect(func():
		if spell_choice_result < 0:
			spell_choice_result = 0)
	panel.add_child(damage)
	var bounce := Button.new()
	bounce.text = "RETURN ENEMIES WITH 5 OR LESS ATTACK"
	bounce.position = Vector2(70, 215)
	bounce.size = Vector2(520, 70)
	bounce.pressed.connect(func():
		if spell_choice_result < 0:
			spell_choice_result = 1)
	panel.add_child(bounce)
	damage.grab_focus()
	while spell_choice_result < 0:
		await get_tree().process_frame
	overlay.visible = false
	return spell_choice_result

# In solo play the counter advances on the human turn; in shared play it advances each half-turn.
func _wf_lyra_own_turn(player_side: bool) -> int:
	if online_mode or hotseat_mode:
		return ceili(float(turn_number) / 2.0)
	return turn_number + (1 if not player_side and not player_goes_first else 0)

func _wf_summon_allowed(_unit: Dictionary, _player_side: bool) -> bool:
	return true

func _wf_is_bomb(unit: Dictionary) -> bool:
	return str(unit.get("id", "")).to_upper() == "JD-212"

func _wf_effect_immune(unit: Dictionary) -> bool:
	return (_wf_is_bomb(unit) and bool(unit.get("wf_absolute", false))) or (str(unit.get("ability", "")) == "hope_eternal" and int(unit.get("hope_renewal", 0)) >= 30)

func _wf_enter(board: Array, unit: Dictionary, player_side: bool, from_hand: bool = false) -> void:
	var count := player_followers_entered if player_side else enemy_followers_entered
	if from_hand and _wf_is_bomb(unit) and count < 10:
		if player_side:
			player_max_defense = mini(player_max_defense, 15)
			player_health = mini(player_health, player_max_defense)
		else:
			enemy_max_defense = mini(enemy_max_defense, 15)
			enemy_health = mini(enemy_health, enemy_max_defense)
	board.append(unit)
	_s_enter(unit, player_side)
	if str(unit.get("ability", "")) == "hope_eternal": unit["hope_renewal"] = _hope_count(player_side)
	if not bool(unit.get("is_amulet", false)):
		if player_side: player_followers_entered += 2 if _sponsor_has(true, "Courage") else 1
		else: enemy_followers_entered += 2 if _sponsor_has(false, "Courage") else 1
	_wf_update_immunity(board, player_side)

func _wf_update_immunity(board: Array, player_side: bool) -> void:
	var count := player_followers_entered if player_side else enemy_followers_entered
	for unit in board:
		if _wf_is_bomb(unit) and not bool(unit.get("s_silenced", false)):
			unit["wf_combat"] = count >= 10
			unit["wf_absolute"] = count >= 40

func _wf_try_deck_summon(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	var deck: Array = player_deck if player_side else enemy_deck
	if (player_unbreakable_called if player_side else enemy_unbreakable_called) or (player_followers_entered if player_side else enemy_followers_entered) < 25 or follower_count(board) >= MAX_BOARD:
		return
	for i in range(deck.size()):
		if not _wf_is_bomb(deck[i]): continue
		if player_side: player_unbreakable_called = true
		else: enemy_unbreakable_called = true
		var unit: Dictionary = deck.pop_at(i)
		unit["can_attack"] = false
		unit["summoned_turn"] = turn_number
		_wf_enter(board, unit, player_side)
		break

func _wf_rally_end_turn(player_side: bool) -> void:
	if not (player_rally_active if player_side else enemy_rally_active): return
	var board: Array = player_board if player_side else enemy_board
	for ally in board:
		if bool(ally.get("is_amulet", false)) or _wf_effect_immune(ally): continue
		ally["attack"] = int(ally["attack"]) + 1
		ally["health"] = int(ally["health"]) + 1
		ally["max_health"] = int(ally["max_health"]) + 1

func _wf_unbreakable_end_turn(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	for source in board:
		if str(source.get("ability", "")) != "unbreakable": continue
		for ally in board:
			if is_same(source, ally) or _wf_effect_immune(ally) or bool(ally.get("is_amulet", false)): continue
			ally["attack"] = int(ally.get("attack", 0)) + 1
			ally["health"] = int(ally.get("health", 0)) + 1
			ally["max_health"] = int(ally.get("max_health", 0)) + 1

func _architect_gain_max_pp(player_side: bool, amount: int, bonus_gain: bool = true) -> void:
	var old_max := player_max_mana if player_side else enemy_max_mana
	if bonus_gain and _sponsor_has(player_side, "Purpose"): amount *= 2
	var new_max := mini(15 if _sponsor_has(player_side, "Purpose") else MAX_MANA, old_max + amount)
	if player_side: player_max_mana = new_max
	else: enemy_max_mana = new_max
	var gained := maxi(0, amount) if bonus_gain else 0
	if bonus_gain:
		if player_side: player_bonus_pp += gained
		else: enemy_bonus_pp += gained
	var board: Array = player_board if player_side else enemy_board
	for ally in board:
		if str(ally.get("ability", "")) == "progress_power" and gained > 0:
			ally["attack"] = int(ally["attack"]) + 2 * gained
			ally["health"] = int(ally["health"]) + 2 * gained
			ally["max_health"] = int(ally["max_health"]) + 2 * gained
	if gained > 0:
		for ally in board:
			if str(ally.get("ability", "")) == "p_vision": _p_buff(ally, gained)
			if str(ally.get("ability", "")) == "p_lesson":
				if player_side: player_health = mini(player_max_defense, player_health + 2 * gained)
				else: enemy_health = mini(enemy_max_defense, enemy_health + 2 * gained)
				for i in range(gained): draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
	if gained > 0 and _sponsor_has(player_side, "Purpose"):
		_s_draw(player_side)
		_p_restore(player_side, 1)
	var hand: Array = player_hand if player_side else enemy_hand
	for held in hand:
		_p_eternal(held, player_bonus_pp if player_side else enemy_bonus_pp)
		if str(held.get("ability", "")) == "architect":
			held["cost"] = maxi(0, int(held.get("cost", 9)) - gained)

func _architect_legacy_refund(player_side: bool, source: Dictionary = {}) -> void:
	for ally in (player_board if player_side else enemy_board):
		if str(ally.get("ability", "")) == "p_discovered" and not is_same(ally, source): _p_buff(ally, 1)
	if player_architect_active if player_side else enemy_architect_active:
		if player_side: player_mana = mini(player_max_mana, player_mana + 1)
		else: enemy_mana = mini(enemy_max_mana, enemy_mana + 1)

func _architect_activate_legacy(source: Dictionary, player_side: bool, without_death: bool) -> void:
	var ability := str(source.get("ability", ""))
	if _p_has_legacy(source):
		var hand: Array = player_hand if player_side else enemy_hand
		var deck: Array = player_deck if player_side else enemy_deck
		match ability:
			"p_refund1", "p_guidance": _p_restore(player_side, 1)
			"p_bridge", "p_lesson": _p_restore(player_side, 2)
			"p_legacy_draw", "guard", "p_structured": draw_card(deck, hand)
			"p_tomorrow":
				for i in range(2): draw_card(deck, hand)
			"p_legacy_ramp": _architect_gain_max_pp(player_side, 1)
			"p_built": _p_buff_other(source, player_side, 2)
			"p_finding", "p_discovered": _p_reduce(hand, 1, true)
		_architect_legacy_refund(player_side, source)
	elif ability == "sponsor":
		var board: Array = player_board if player_side else enemy_board
		for i in range(2):
			if follower_count(board) >= MAX_BOARD: break
			var token := card("Sponsee", 2, 4, 4, "Universal", "Token", "guard", 0, "Protector.", "hands")
			_wf_enter(board, token, player_side)
	elif bool(source.get("is_sponsee", false)):
		var path := selected_class if player_side else enemy_class
		var heal_amount := 5 if path == "Hope" else (3 if path == "Serenity" else (2 if path == "Courage" else 1))
		if player_side: player_health = mini(player_max_defense, player_health + heal_amount)
		else: enemy_health = mini(enemy_max_defense, enemy_health + heal_amount)
		await _trigger_on_leader_healed(player_side)
		_architect_legacy_refund(player_side, source)
		await show_vfx("SPONSEE LEGACY +%d" % heal_amount, area_center(player_side), Color(0.45, 1.0, 0.62))
	elif ability == "final_draw":
		for i in range(int(source.get("amount", 1))):
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		_architect_legacy_refund(player_side, source)
		await show_vfx("LEGACY: DRAW", area_center(player_side), Color(0.78, 0.55, 1.0))
	elif ability == "progress_power":
		if player_side: player_mana = mini(player_max_mana, player_mana + 3)
		else: enemy_mana = mini(enemy_max_mana, enemy_mana + 3)
		for i in range(2):
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		_architect_legacy_refund(player_side, source)
	elif ability == "turning_point":
		var hand: Array = player_hand if player_side else enemy_hand
		var target: Dictionary = {}
		for held in hand:
			if str(held.get("faction", "")) != "Purpose" or bool(held.get("is_spell", false)) or bool(held.get("is_amulet", false)): continue
			if target.is_empty() or int(held.get("cost", 0)) > int(target.get("cost", 0)): target = held
		if not target.is_empty(): target["cost"] = maxi(0, int(target["cost"]) - 2)
		_architect_legacy_refund(player_side, source)
	elif ability == "architect":
		_architect_legacy_refund(player_side, source)
		if player_side: player_architect_active = true
		else: enemy_architect_active = true
		await show_vfx("ARCHITECT LEGACY", area_center(player_side), Color(0.55, 0.85, 1.0))
	elif ability == "phoenix_rising" and without_death:
		var tier := int(source.get("phoenix_tier", 1))
		if tier >= 10: return
		var next_tier := tier + 1
		source["phoenix_tier"] = next_tier
		var gain := 3 if next_tier in [4, 7, 10] else 1
		source["attack"] = int(source.get("attack", 0)) + gain
		source["health"] = int(source.get("health", 0)) + gain
		source["max_health"] = int(source.get("max_health", 0)) + gain
		if next_tier in [4, 7, 10]:
			source["evolved"] = true
			source["can_attack"] = true
			source["evolved_this_turn"] = true
		_architect_legacy_refund(player_side, source)
		await show_vfx("PHOENIX LEGACY", area_center(player_side), Color(1.0, 0.72, 0.30))
		if next_tier == 10: await _phoenix_board_aoe(3)

func resolve_on_play(unit: Dictionary, player_side: bool) -> void:
	if str(unit.get("ability", "")).begins_with("sl_"):
		if bool(unit.get("sponsor_finisher", false)): await _ascension_reveal(unit, "SPONSOR’S LEGACY", "", class_accent_color(str(unit.get("faction", "Neutral"))))
		await _sl_arrival(unit, player_side)
		_sl_check(player_side)
		return
	var ability := str(unit.get("ability", "")); var amount := int(unit.get("amount", 0))
	if not bool(unit.get("is_amulet", false)) and str(unit.get("rarity", "")) == "Legendary":
		await _ascension_reveal(unit, "LEGENDARY ARRIVAL", "", class_accent_color(str(unit.get("faction", "Neutral"))))
	if ability == "unbreakable":
		var allies: Array = player_board if player_side else enemy_board
		for i in range(2):
			if follower_count(allies) >= MAX_BOARD: break
			var recruit := card("Courage Newcomer",1,1,1,"Courage","Bronze","",0,"","road")
			recruit["summoned_turn"] = turn_number
			_wf_enter(allies, recruit, player_side)
			if player_side: player_courage_entered += 1
			else: enemy_courage_entered += 1
		refresh_ui()
	if ability in ["walking_free", "rally_the_free", "hope_platinum", "serenity_platinum"]:
		await play_signature_voice(str(unit.get("name", "")), player_side, false)
		if ability != "hope_platinum":
			await free_evolve_signature(unit, player_side)
	if ability == "dawn_sequence" and _wf_lyra_own_turn(player_side) >= 6:
		await free_evolve_signature(unit, player_side)
	if ability.begins_with("s_"):
		await _s_arrival(unit, player_side)
	elif ability.begins_with("p_"):
		await _p_arrival(unit, player_side)
	elif ability == "heal_leader":
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		leader_feedback(player_leader if player_side else enemy_leader, amount, true)
		await show_vfx("+%d" % amount, player_leader.global_position if player_side else enemy_leader.global_position, Color(0.4, 1.0, 0.55))
	elif ability == "heal_leader_draw":
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		leader_feedback(player_leader if player_side else enemy_leader, amount, true)
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		await show_vfx("+%d + DRAW" % amount, player_leader.global_position if player_side else enemy_leader.global_position, Color(0.4, 1.0, 0.55))
	elif ability == "draw":
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand); await show_vfx("DRAW", Vector2(550, 475 if player_side else 70), Color(0.55, 0.85, 1.0))
	elif ability == "hopeful_heart":
		var own_hp := player_health if player_side else enemy_health
		if own_hp >= 15:
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
			await show_vfx("HOPEFUL HEART: DRAW", Vector2(550, 475 if player_side else 70), Color(0.55, 0.9, 1.0))
		else:
			await show_vfx("HOPEFUL HEART: NO DRAW", Vector2(550, 475 if player_side else 70), Color(0.6, 0.6, 0.7))
	elif ability == "faithful_return":
		var rz: Array = player_relapse if player_side else enemy_relapse
		var hand: Array = player_hand if player_side else enemy_hand
		if not rz.is_empty():
			var returned: Dictionary = rz.pop_back()
			hand.append(returned)
			await show_vfx("FAITHFUL RETURN: %s" % str(returned.get("name", "")), Vector2(550, 475 if player_side else 70), Color(0.75, 0.9, 1.0))
	elif ability == "damage_enemy":
		if player_side: enemy_health -= amount
		else: player_health -= amount
		leader_feedback(enemy_leader if player_side else player_leader, amount, false)
		await show_vfx("-%d" % amount, enemy_leader.global_position if player_side else player_leader.global_position, Color(1.0, 0.28, 0.2)); check_winner()
	elif ability == "buff_random":
		var board: Array = player_board if player_side else enemy_board
		for ally in board:
			if ally != unit and not bool(ally.get("is_amulet", false)) and (not _wf_effect_immune(ally) or str(ally.get("ability", "")) == "hope_eternal"):
				ally["attack"] += amount; ally["health"] += amount; ally["max_health"] += amount
				await show_vfx("+%d/+%d" % [amount, amount], Vector2(590, 360 if player_side else 175), Color(1.0, 0.85, 0.3)); break
	elif ability == "sponsor":
		var board: Array = player_board if player_side else enemy_board
		var sponsor_index: int = board.find(unit)
		if sponsor_index >= 0:
			unit["is_sponsor"] = true
			board[sponsor_index] = unit
		await _sponsor_arrival(player_side)
		await play_sponsor_evolution_animation(unit, player_side)
	elif ability == "rise_together":
		var courage_count := player_courage_entered if player_side else enemy_courage_entered
		var board: Array = player_board if player_side else enemy_board
		var unit_index := board.find(unit)
		if courage_count >= 3 and unit_index >= 0 and not bool(unit.get("evolved", false)):
			await show_vfx("THE COURAGE OF MANY", area_center(player_side), Color(1.0, 0.72, 0.20))
			await free_evolve_rise_together(unit_index, player_side)
		else:
			await show_vfx("%d / 3 COURAGE" % courage_count, area_center(player_side), Color(0.95, 0.68, 0.28))
	elif ability == "first_step":
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		var own_max := player_max_mana if player_side else enemy_max_mana
		var foe_max := enemy_max_mana if player_side else player_max_mana
		if own_max < foe_max:
			if player_side: player_mana += 1
			else: enemy_mana += 1
			await show_vfx("FIRST STEP +1 PP", area_center(player_side), Color(0.55, 0.85, 1.0))
	elif ability == "daily_reflection":
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		var remaining := player_mana if player_side else enemy_mana
		if remaining == 0:
			if player_side: player_pending_temp_pp += 1
			else: enemy_pending_temp_pp += 1
			await show_vfx("REFLECTION: +1 PP NEXT TURN", area_center(player_side), Color(0.75, 0.70, 1.0))
	elif ability == "progress_counter":
		add_progress(player_side, amount)
		if (player_progress_counters if player_side else enemy_progress_counters) >= 3:
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
			if player_side: player_progress_counters -= 3
			else: enemy_progress_counters -= 3
			await show_vfx("MILESTONE: DRAW", area_center(player_side), Color(0.95, 0.82, 0.35))
	elif ability == "sponsors_guidance":
		var gained := (player_max_mana if player_side else enemy_max_mana) > turn_number
		if gained:
			var allies: Array = player_board if player_side else enemy_board
			var area_sg: Control = player_board_area if player_side else enemy_board_area
			for i in range(allies.size()):
				var ally: Dictionary = allies[i]
				if ally == unit or _wf_effect_immune(ally): continue
				ally["attack"] = int(ally.get("attack", 0)) + 1
				ally["health"] = int(ally.get("health", 0)) + 1
				ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
				show_buff_flash(find_card_view_for_board_index(area_sg, i), "+1/+1", Color(0.85, 0.72, 1.0))
				break
			await show_vfx("GUIDANCE +1/+1", area_center(player_side), Color(0.85, 0.72, 1.0))
	elif ability == "small_steps":
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		if (player_mana if player_side else enemy_mana) == 0:
			if player_side: player_health = min(player_max_defense, player_health + amount)
			else: enemy_health = min(enemy_max_defense, enemy_health + amount)
			await show_vfx("SMALL STEPS: RESTORE %d" % amount, area_center(player_side), Color(0.45, 1.0, 0.65))
	elif ability == "daily_progress":
		unit["is_amulet"] = true
		unit["can_attack"] = false
		unit["attack"] = 0
		unit["health"] = 0
		unit["max_health"] = 0
		unit["display_text"] = "Amulet — remains in play. Cannot be attacked or damaged; only Amulet-targeting effects can remove it. End with 0 PP to gain Progress."
		add_progress(player_side, amount)
		await show_vfx("DAILY PROGRESS", area_center(player_side), Color(0.70, 0.88, 1.0))
	elif ability == "finding_purpose":
		if player_side:
			_architect_gain_max_pp(true, amount)
			player_mana = mini(player_max_mana, player_mana + amount)
		else:
			_architect_gain_max_pp(false, amount)
			enemy_mana = mini(enemy_max_mana, enemy_mana + amount)
		await trigger_progress_growth(player_side)
		await show_vfx("FINDING PURPOSE: +1 MAX PP", area_center(player_side), Color(0.65, 0.82, 1.0))
	elif ability == "architect":
		var allies: Array = player_board if player_side else enemy_board
		for ally in allies.duplicate():
			if is_same(ally, unit) or not allies.has(ally) or bool(ally.get("is_amulet", false)): continue
			await _architect_activate_legacy(ally, player_side, true)
	elif ability == "ramp" or ability == "ramp_draw":
		if player_side:
			_architect_gain_max_pp(true, amount)
			player_mana = mini(player_max_mana, player_mana + amount)
		else:
			_architect_gain_max_pp(false, amount)
			enemy_mana = mini(enemy_max_mana, enemy_mana + amount)
		await trigger_progress_growth(player_side)
		await show_vfx("+%d MAX PP" % amount, player_leader.global_position if player_side else enemy_leader.global_position, Color(0.55, 0.85, 1.0))
		if ability == "ramp_draw":
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
			await show_vfx("DRAW", Vector2(550, 475 if player_side else 70), Color(0.55, 0.85, 1.0))
	elif ability in ["heal_draw", "guard_heal"]:
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		await show_vfx("HEAL + DRAW", area_center(player_side), Color(0.4, 1.0, 0.65))
	elif ability == "restore_one":
		# Hope Unending and every 2-cost Silver with a small heal:
		# restore exactly 1 Defense to your leader on play.
		if player_side: player_health = min(player_max_defense, player_health + 1)
		else: enemy_health = min(enemy_max_defense, enemy_health + 1)
		leader_feedback(player_leader if player_side else enemy_leader, 1, true)
		await _trigger_on_leader_healed(player_side)
		await show_vfx("RESTORE +1", area_center(player_side), Color(0.65, 1.0, 0.78))
	elif ability == "heal_buff":
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		var allies: Array = player_board if player_side else enemy_board
		for ally in allies:
			if ally != unit and not bool(ally.get("is_amulet", false)) and (not _wf_effect_immune(ally) or str(ally.get("ability", "")) == "hope_eternal"):
				ally["health"] = int(ally["health"]) + amount; ally["max_health"] = int(ally["max_health"]) + amount; break
		await show_vfx("HELPING HAND", area_center(player_side), Color(0.55, 1.0, 0.75))
	elif ability in ["hope_eternal", "hope_rebirth"]:
		await _hope_heal(player_side, 3)
	elif ability == "hope_believer":
		for i in range(3): await _hope_heal(player_side, 2)
		if _hope_count(player_side) >= 10:
			for cd in (player_hand if player_side else enemy_hand):
				if str(cd.get("faction", "")) == "Hope": cd["cost"] = maxi(0, int(cd["cost"]) - 2)
	elif ability == "dawn_sequence":
		# Lyra, Voice of Dawn: registers the 3-stage Dawn Sequence on the leader.
		# Non-stackable — only activates if not already running this match.
		if player_side:
			if _dawn_seq_player_stage == 0:
				_dawn_seq_player_stage = 1
		else:
			if _dawn_seq_enemy_stage == 0:
				_dawn_seq_enemy_stage = 1
		await show_vfx("DAWN SEQUENCE ACTIVE", area_center(player_side), Color(1.0, 0.88, 0.45))
	elif ability == "heal_buff_comeback":
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		leader_feedback(player_leader if player_side else enemy_leader, amount, true)
		var hb_allies: Array = player_board if player_side else enemy_board
		var hb_foes: Array = enemy_board if player_side else player_board
		for ally in hb_allies:
			if ally != unit and not bool(ally.get("is_amulet", false)) and (not _wf_effect_immune(ally) or str(ally.get("ability", "")) == "hope_eternal"):
				ally["health"] = int(ally["health"]) + amount
				ally["max_health"] = int(ally["max_health"]) + amount
				break
		var foe_count: int = follower_count(hb_foes)
		var own_count: int = follower_count(hb_allies)
		if foe_count > own_count:
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
			await show_vfx("HELPING HAND + DRAW", area_center(player_side), Color(0.55, 1.0, 0.75))
		else:
			await show_vfx("HELPING HAND", area_center(player_side), Color(0.55, 1.0, 0.75))
	elif ability == "renew_growth":
		# Arrival: Restore 1 defense (self-triggers the Renew passive this turn).
		if player_side: player_health = min(player_max_defense, player_health + 1)
		else: enemy_health = min(enemy_max_defense, enemy_health + 1)
		leader_feedback(player_leader if player_side else enemy_leader, 1, true)
		await show_vfx("+1 BEACON KEEPER", player_leader.global_position if player_side else enemy_leader.global_position, Color(0.4, 1.0, 0.55))
	elif ability == "morning_promise":
		var cur_hp: int = player_health if player_side else enemy_health
		if cur_hp >= 15:
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
			var mp_board: Array = player_board if player_side else enemy_board
			var mp_idx: int = mp_board.find(unit)
			if mp_idx >= 0:
				mp_board[mp_idx]["attack"] = int(unit["attack"]) + 1
				mp_board[mp_idx]["health"] = int(unit["health"]) + 1
				mp_board[mp_idx]["max_health"] = int(unit.get("max_health", unit["health"])) + 1
			await show_vfx("MORNING PROMISE: DRAW + +1/+1", area_center(player_side), Color(1.0, 0.88, 0.45))
		else:
			await show_vfx("MORNING PROMISE: NEED 15+ DEF", area_center(player_side), Color(0.6, 0.6, 0.7))
	elif ability == "circle_support":
		var cs_allies: Array = player_board if player_side else enemy_board
		var cs_foes: Array = enemy_board if player_side else player_board
		if follower_count(cs_foes) > follower_count(cs_allies):
			for ally in cs_allies:
				if not bool(ally.get("is_amulet", false)) and not _wf_effect_immune(ally):
					ally["health"] = int(ally["health"]) + 1
					ally["max_health"] = int(ally["max_health"]) + 1
			await show_vfx("CIRCLE OF SUPPORT: ALL ALLIES +0/+1", area_center(player_side), Color(0.45, 0.9, 0.65))
	elif ability in ["buff_all", "buff_all_attack"]:
		var allies: Array = player_board if player_side else enemy_board
		var area_ba: Control = player_board_area if player_side else enemy_board_area
		for i in range(allies.size()):
			var ally: Dictionary = allies[i]
			if ally == unit or _wf_effect_immune(ally) or (str(unit.get("faction", "")) == "Purpose" and bool(ally.get("is_amulet", false))): continue
			ally["attack"] = int(ally["attack"]) + amount
			if ability == "buff_all":
				ally["health"] = int(ally["health"]) + amount; ally["max_health"] = int(ally["max_health"]) + amount
			var buff_str_ba := "+%d/+%d" % [amount, amount] if ability == "buff_all" else "+%d ATK" % amount
			show_buff_flash(find_card_view_for_board_index(area_ba, i), buff_str_ba, Color(1.0, 0.76, 0.25))
		await show_vfx("RALLY", area_center(player_side), Color(1.0, 0.76, 0.25))
	elif ability == "damage_unit":
		var foes: Array = enemy_board if player_side else player_board
		var target := strongest_index(foes)
		if target >= 0:
			if not _hope_damage_immune(foes[target]): foes[target]["health"] = int(foes[target]["health"]) - amount
			await show_vfx("-%d" % amount, area_center(not player_side), Color(1.0, 0.25, 0.18))
			if int(foes[target]["health"]) <= 0: await destroy_unit(foes, target, not player_side)
	elif ability == "damage_all":
		await damage_all_other_followers(unit, amount, player_side)
	elif ability in ["freeze", "bounce", "bounce_small"]:
		var foes: Array = enemy_board if player_side else player_board
		var target := strongest_index(foes)
		if ability == "bounce_small":
			target = first_cost_at_most(foes, amount)
		if target >= 0 and not _wf_effect_immune(foes[target]):
			if ability == "freeze":
				foes[target]["skip_next_attack"] = true; foes[target]["can_attack"] = false
				await show_vfx("CALM", area_center(not player_side), Color(0.5, 0.9, 1.0))
			else:
				return_unit_to_hand(foes, target, not player_side)
				await show_vfx("RETURNED", area_center(not player_side), Color(0.65, 0.8, 1.0))
	elif ability in ["cost_reduce", "draw_reduce", "cost_reduce_all"]:
		if ability == "draw_reduce":
			for i in range(maxi(1, amount)): draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		reduce_hand_cost(player_hand if player_side else enemy_hand, amount, ability == "cost_reduce_all")
		await show_vfx("PLAN AHEAD", area_center(player_side), Color(0.85, 0.72, 1.0))
	elif ability == "self_damage_draw":
		if player_side: player_health -= amount
		else: enemy_health -= amount
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		await show_vfx("PUSH FORWARD", area_center(player_side), Color(1.0, 0.35, 0.2))
	elif ability == "low_health_power":
		var hp := player_health if player_side else enemy_health
		if hp <= 10:
			unit["attack"] = int(unit["attack"]) + 3; unit["health"] = int(unit["health"]) + 3; unit["max_health"] = int(unit["max_health"]) + 3; unit["can_attack"] = true
			await show_vfx("LAST STAND +3/+3", area_center(player_side), Color(1.0, 0.25, 0.18))
	elif ability == "turning_point":
		var own_hp := player_health if player_side else enemy_health
		var foe_hp := enemy_health if player_side else player_health
		for i in range(2):
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		_architect_gain_max_pp(player_side, 1)
		if own_hp < foe_hp:
			if player_side: player_mana = mini(player_max_mana, player_mana + 2)
			else: enemy_mana = mini(enemy_max_mana, enemy_mana + 2)
		await trigger_progress_growth(player_side)
		await show_vfx("TURNING POINT!", area_center(player_side), Color(0.60, 0.85, 1.0))
	elif ability == "draw_reduce_two":
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		var hand_dr2 := player_hand if player_side else enemy_hand
		var sorted_idx: Array = range(hand_dr2.size())
		sorted_idx.sort_custom(func(a, b): return int(hand_dr2[a].get("cost", 0)) > int(hand_dr2[b].get("cost", 0)))
		var reduced := 0
		for idx in sorted_idx:
			if reduced >= 2: break
			if int(hand_dr2[idx].get("cost", 0)) > 0:
				hand_dr2[idx]["cost"] = int(hand_dr2[idx]["cost"]) - 1
				reduced += 1
		await show_vfx("REASSURANCE — PLAN AHEAD", area_center(player_side), Color(0.75, 0.92, 1.0))
	elif ability == "heal_draw_exhaust":
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		var foes_exhaust: Array = enemy_board if player_side else player_board
		for foe in foes_exhaust:
			if not bool(foe.get("is_amulet", false)) and not _wf_effect_immune(foe):
				foe["skip_next_attack"] = true
				foe["can_attack"] = false
		await show_vfx("PEACE BEYOND FEAR", area_center(player_side), Color(0.55, 0.85, 1.0))
	elif ability in ["revive", "revive_buff", "revive_charge", "revive_to_hand"]:
		await recover_from_relapse(player_side, ability, amount)
	elif ability == "revive_discount":
		var rd_relapse: Array = player_relapse if player_side else enemy_relapse
		if rd_relapse.is_empty():
			await show_vfx("RELAPSE ZONE EMPTY", area_center(player_side), Color(0.72, 0.72, 0.85))
		else:
			var rd_card: Dictionary = rd_relapse.pop_back()
			if bool(rd_card.get("evolved", false)) and not bool(rd_card.get("is_amulet", false)):
				rd_card = _strip_evolution_for_revival(rd_card)
			rd_card["health"] = int(rd_card.get("max_health", rd_card.get("health", 1)))
			rd_card["can_attack"] = false
			rd_card["cost"] = maxi(0, int(rd_card.get("cost", 0)) - 2)
			var rd_hand: Array = player_hand if player_side else enemy_hand
			var rd_deck: Array = player_deck if player_side else enemy_deck
			if rd_hand.size() < MAX_HAND: rd_hand.append(rd_card)
			else: rd_deck.push_front(rd_card)
			training_on_recovered(player_side)
			await trigger_leader_recovery_progress(player_side, "second_chances")
			await show_vfx("RECOVERY — -2 COST", area_center(player_side), Color(1.0, 0.78, 0.35))
	elif ability in ["board_clear", "board_clear_heal", "board_clear_draw"]:
		await clear_battlefield_except(unit, player_side)
		if ability == "board_clear_heal":
			if player_side: player_health = min(player_max_defense, player_health + amount)
			else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		elif ability == "board_clear_draw":
			for i in range(2):
				draw_card(player_deck, player_hand); draw_card(enemy_deck, enemy_hand)
	elif ability == "board_clear_enemy_heal_draw":
		var bce_foes: Array = enemy_board if player_side else player_board
		for i in range(bce_foes.size() - 1, -1, -1):
			if not bool(bce_foes[i].get("is_amulet", false)):
				await destroy_unit(bce_foes, i, not player_side)
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		for _i in range(2):
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		await show_vfx("NEW BEGINNING", area_center(player_side), Color(1.0, 0.85, 0.62))
	elif ability == "heal_all":
		if player_side: player_health = min(player_max_defense, player_health + amount)
		else: enemy_health = min(enemy_max_defense, enemy_health + amount)
		for ally in (player_board if player_side else enemy_board):
			if not _wf_effect_immune(ally): ally["health"] = mini(int(ally["max_health"]), int(ally["health"]) + amount)
		await show_vfx("RENEW", area_center(player_side), Color(0.45, 1.0, 0.6))
	elif ability == "progress_power":
		_architect_gain_max_pp(player_side, 1)
		var bonus := player_bonus_pp if player_side else enemy_bonus_pp
		unit["attack"] = int(unit["attack"]) + bonus; unit["health"] = int(unit["health"]) + bonus; unit["max_health"] = int(unit["max_health"]) + bonus
	elif ability == "walking_free":
		buff_deck_followers(player_side, "Purpose", 2)
		if player_side:
			player_mana = mini(player_max_mana, player_mana + 3)
			player_walking_free_active = true
		else:
			enemy_mana = mini(enemy_max_mana, enemy_mana + 3)
			enemy_walking_free_active = true
		for _i in range(2):
			draw_card(player_deck if player_side else enemy_deck, player_hand if player_side else enemy_hand)
		await _ascension_reveal(unit, "WALKING FREE", "PURPOSE DECK +2/+2  •  RECOVER 3 PP  •  DRAW 2", Color(0.42, 0.94, 0.68))
	elif ability == "rally_the_free":
		var rally_board: Array = player_board if player_side else enemy_board
		for i in range(3):
			if follower_count(rally_board) >= MAX_BOARD: break
			var volunteer := card("Courage Volunteer", 2, 2, 2, "Courage", "Bronze", "rush", 0, "Rush.", "hands")
			volunteer["can_attack"] = true
			volunteer["summoned_turn"] = turn_number
			_wf_enter(rally_board, volunteer, player_side)
			if player_side: player_courage_entered += 1
			else: enemy_courage_entered += 1
		var rally_count := player_followers_entered if player_side else enemy_followers_entered
		if rally_count >= 10:
			if player_side: player_rally_active = true
			else: enemy_rally_active = true
		for ally in rally_board:
			if bool(ally.get("is_amulet", false)) or _wf_effect_immune(ally): continue
			var bonus := 2 if rally_count >= 40 else 0
			ally["attack"] = int(ally["attack"]) + bonus
			ally["health"] = int(ally["health"]) + bonus
			ally["max_health"] = int(ally["max_health"]) + bonus
			if rally_count >= 25: ally["rally_protector"] = true
			if rally_count >= 40:
				ally["rally_storm"] = true
				if int(ally.get("summoned_turn", -1)) == turn_number and not bool(ally.get("attacked_this_turn", false)):
					ally["can_attack"] = true
		await show_vfx("RALLY THE FREE — %d FOLLOWERS" % rally_count, area_center(player_side), Color(1.0, 0.34, 0.20))
	elif ability == "hope_platinum":
		await create_inspired_volunteer(player_side)
		await create_inspired_volunteer(player_side)
		await show_vfx("BEACON OF HOPE — INSPIRE THE ROOM", area_center(player_side), Color(1.0, 0.82, 0.35))
	elif ability == "serenity_platinum":
		if player_side:
			player_health = min(player_max_defense, player_health + 5)
		else:
			enemy_health = min(enemy_max_defense, enemy_health + 5)
		unit["serenity_save_active"] = true
		await show_vfx("INNER PEACE — RESTORE 5", area_center(player_side), Color(0.55, 0.9, 1.0))
	var _is_heal_ability := ability in ["heal_leader", "heal_leader_draw", "heal_draw", "guard_heal", "heal_buff", "heal_buff_comeback", "heal_all", "serenity_platinum", "board_clear_heal", "board_clear_enemy_heal_draw", "renew_growth", "heal_draw_exhaust"]
	if _is_heal_ability:
		await apply_sanctuary_serenity_buff(player_side)
		await _trigger_on_leader_healed(player_side)
	if player_side and _is_heal_ability:
		training_on_heal(maxi(1, amount))
	refresh_ui()


## Called after any heal event so passive "whenever leader healed" abilities fire.
## Abilities handled: renew_growth, guard_heal_buff (Dreamward Keeper), heal_grows (Inspired Volunteer),
## and the dawn_buff_active flag set by Lyra, Voice of Dawn (heal_buff_dawn).
var _dawn_seq_player_stage := 0
var _dawn_seq_enemy_stage := 0
var player_renewal := 0
var enemy_renewal := 0
var player_believer_active := false
var enemy_believer_active := false
var player_trail_turn := -1
var enemy_trail_turn := -1

func _hope_count(side: bool) -> int:
	return player_renewal if side else enemy_renewal

func _hope_heal(side: bool, amount: int) -> void:
	if game_over: return
	var before := player_health if side else enemy_health
	if side: player_health = mini(player_max_defense, player_health + amount)
	else: enemy_health = mini(enemy_max_defense, enemy_health + amount)
	var restored := (player_health if side else enemy_health) - before
	var leader: Control = player_leader if side else enemy_leader
	if is_instance_valid(leader):
		if restored > 0: leader_feedback(leader, restored, true)
		else: _impact_status(leader.global_position + leader.size * 0.5, "RESTORE / FULL", Color(0.65, 1.0, 0.78))
	await _trigger_on_leader_healed(side)

func _hope_buff(unit: Dictionary, a: int, h: int) -> void:
	unit["attack"] = int(unit.get("attack", 0)) + a
	unit["health"] = int(unit.get("health", 0)) + h
	unit["max_health"] = int(unit.get("max_health", 0)) + h

func _hope_damage_immune(unit: Dictionary) -> bool:
	return str(unit.get("ability", "")) == "hope_eternal" and int(unit.get("hope_renewal", 0)) >= 20

func _hope_damage(side: bool, amount: int, all_targets: bool, leader: bool) -> void:
	var foes: Array = enemy_board if side else player_board
	var targets: Array = []
	for u in foes:
		if not bool(u.get("is_amulet", false)) and not _wf_effect_immune(u) and not _hope_damage_immune(u): targets.append(u)
	if not all_targets and not targets.is_empty(): targets = [targets.pick_random()]
	for u in targets:
		u["health"] = int(u["health"]) - amount
	for u in targets:
		var idx: int = foes.find(u)
		if idx >= 0 and int(u["health"]) <= 0: await destroy_unit(foes, idx, not side)
		if game_over: return
	if leader:
		if side: enemy_health -= amount
		else: player_health -= amount
		check_winner()

func _trigger_on_leader_healed(player_side: bool) -> void:
	if game_over: return
	if (selected_class if player_side else enemy_class) == "Hope":
		play_battle_bark(player_leader if player_side else enemy_leader, "Hope", "special", player_side)
	if player_side: player_renewal += 2 if _sponsor_has(true, "Hope") else 1
	else: enemy_renewal += 2 if _sponsor_has(false, "Hope") else 1
	var count := _hope_count(player_side)
	var board: Array = player_board if player_side else enemy_board
	var believers := 0
	for u in board:
		var ab := str(u.get("ability", ""))
		if ab == "sl_witness" and not bool(u.get("sl_witness_used",false)):
			u["sl_witness_used"] = true
			_hope_buff(u,1,1)
		if ab == "hope_eternal": u["hope_renewal"] = count
		if ab in ["renew_growth", "guard_heal_buff", "heal_grows", "hope_eternal"]: _hope_buff(u, 1, 1)
		if ab == "hope_believer": believers += 1
		if ab == "hope_trail":
			var weakest: Dictionary = {}
			for ally in board:
				if bool(ally.get("is_amulet", false)): continue
				_hope_buff(ally, 1 if count >= 5 else 0, 1)
				if weakest.is_empty() or int(ally["attack"]) < int(weakest["attack"]): weakest = ally
			if count >= 20 and not weakest.is_empty(): _hope_buff(weakest, 1, 1)
			if count >= 10 and (player_trail_turn if player_side else enemy_trail_turn) != turn_number:
				if player_side:
					player_trail_turn = turn_number
					player_mana = mini(player_max_mana, player_mana + 1)
				else:
					enemy_trail_turn = turn_number
					enemy_mana = mini(enemy_max_mana, enemy_mana + 1)
	if believers > 0 and count >= 30:
		if player_side: player_believer_active = true
		else: enemy_believer_active = true
	if (player_believer_active if player_side else enemy_believer_active): believers = 1
	for i in range(believers):
		await _hope_damage(player_side, 3 if count >= 20 else 2, count >= 20, count >= 20)
		if game_over: return
	if _sponsor_has(player_side, "Hope") and not bool(_s_state(player_side).get("sponsor_healing", false)):
		_s_state(player_side)["sponsor_healing"] = true
		for ally in board: _p_buff(ally, 1)
		await _hope_damage(player_side, 3, true, true)
		_s_state(player_side)["sponsor_healing"] = false
	await _trigger_dawn_sequence(player_side)
	refresh_ui()

func _trigger_dawn_sequence(player_side: bool) -> void:
	var stage := _dawn_seq_player_stage if player_side else _dawn_seq_enemy_stage
	if stage == 0: return
	if player_side: _dawn_seq_player_stage = stage % 3 + 1
	else: _dawn_seq_enemy_stage = stage % 3 + 1
	var board: Array = player_board if player_side else enemy_board
	match stage:
		1:
			for unit in board:
				if not bool(unit.get("is_amulet", false)): _hope_buff(unit, 2, 2)
		2:
			await _hope_damage(player_side, 2, true, false)
		3:
			if follower_count(board) < MAX_BOARD:
				var nc := card("Newcomer", 0, 3, 3, "Hope", "Bronze", "guard", 0, "Protector.", "hands")
				nc["ward"] = true
				nc["summoned_turn"] = turn_number
				_wf_enter(board, nc, player_side)

func add_progress(player_side: bool, amount: int = 1) -> void:
	if player_side:
		player_progress_counters += amount
	else:
		enemy_progress_counters += amount

func trigger_progress_growth(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	for ally in board:
		if str(ally.get("ability", "")) == "progress_growth":
			ally["attack"] = int(ally.get("attack", 0)) + 1
			ally["health"] = int(ally.get("health", 0)) + 1
			ally["max_health"] = int(ally.get("max_health", ally.get("health", 0))) + 1
	add_progress(player_side, 1)

func trigger_finding_purpose_milestone(player_side: bool) -> void:
	var board: Array = player_board if player_side else enemy_board
	var active := false
	for ally in board:
		if str(ally.get("ability", "")) == "finding_purpose":
			active = true
			break
	if not active:
		return
	if player_side:
		_architect_gain_max_pp(true, 1)
		player_mana = mini(player_max_mana, player_mana + 1)
		draw_card(player_deck, player_hand)
	else:
		_architect_gain_max_pp(false, 1)
		enemy_mana = mini(enemy_max_mana, enemy_mana + 1)
		draw_card(enemy_deck, enemy_hand)
	await trigger_progress_growth(player_side)
	await show_vfx("PURPOSE DISCOVERED: +1 MAX PP + DRAW", area_center(player_side), Color(0.72, 0.82, 1.0))

func strongest_index(board: Array) -> int:
	var result := -1
	var score := -999
	for i in range(board.size()):
		if (bool(board[i].get("is_amulet", false)) or _wf_effect_immune(board[i])):
			continue
		var current := int(board[i].get("attack", 0)) + int(board[i].get("health", 0))
		if current > score: score = current; result = i
	return result

func first_cost_at_most(board: Array, limit: int) -> int:
	for i in range(board.size()):
		if (bool(board[i].get("is_amulet", false)) or _wf_effect_immune(board[i])):
			continue
		if int(board[i].get("cost", 0)) <= limit: return i
	return -1

func return_unit_to_hand(board: Array, index: int, owner_player_side: bool) -> void:
	if index < 0 or index >= board.size(): return
	if _wf_effect_immune(board[index]): return
	var unit: Dictionary = board.pop_at(index)
	_s_restore_temporary(unit)
	if str(unit.get("ability", "")) == "hope_rebirth":
		unit["hope_rises"] = 0
		unit["attack"] = 4
		unit["max_health"] = 6
	var hand: Array = player_hand if owner_player_side else enemy_hand
	var deck: Array = player_deck if owner_player_side else enemy_deck
	unit["health"] = int(unit.get("max_health", unit.get("health", 1)))
	unit["can_attack"] = false
	if hand.size() < MAX_HAND: hand.append(unit)
	else: deck.push_front(unit)

func reduce_hand_cost(hand: Array, amount: int, all_cards: bool) -> void:
	if hand.is_empty(): return
	if all_cards:
		for item in hand: item["cost"] = maxi(0, int(item.get("cost", 0)) - amount)
		return
	var idx := 0
	for i in range(1, hand.size()):
		if int(hand[i].get("cost", 0)) > int(hand[idx].get("cost", 0)): idx = i
	hand[idx]["cost"] = maxi(0, int(hand[idx].get("cost", 0)) - amount)

func _fresh_base_card(name: String, faction_hint: String) -> Dictionary:
	var sl := _sl_card(name)
	if not sl.is_empty(): return sl
	# Looks up a card's original, pre-evolution definition by name so a
	# revived follower can be reverted to its base stats instead of keeping
	# whatever evolution bonus it had when it died.
	if name == "":
		return {}
	var found := _find_card_by_name(build_universal_cards(), name)
	if not found.is_empty():
		return found
	var faction_classes := ["Hope", "Courage", "Serenity", "Purpose"]
	if faction_hint in faction_classes:
		found = _find_card_by_name(build_class_cards(faction_hint), name)
		if not found.is_empty():
			return found
	for faction_class in faction_classes:
		found = _find_card_by_name(build_class_cards(faction_class), name)
		if not found.is_empty():
			return found
	return {}

func _strip_evolution_for_revival(follower: Dictionary) -> Dictionary:
	# Evolution is a one-time battlefield power spike, not a permanent
	# upgrade to the card -- a follower coming back from the Relapse Zone
	# returns as its base, non-evolved self, the same as a fresh copy of
	# that card would be.
	follower.erase("journey_stage")
	follower.erase("journey_turn")
	follower.erase("journey_attack_granted")
	follower.erase("rise_together_rewarded")
	var base := _fresh_base_card(str(follower.get("name", "")), str(follower.get("faction", "")))
	if base.is_empty():
		# No definition found (e.g. a one-off Training/story card) -- there's
		# nothing to revert numbers to, so just clear the evolved flag/badge
		# rather than losing the card or guessing at its base stats.
		follower["evolved"] = false
		follower["evolved_this_turn"] = false
		return follower
	follower["attack"] = int(base.get("attack", follower.get("attack", 0)))
	follower["health"] = int(base.get("health", follower.get("health", 0)))
	follower["max_health"] = int(base.get("health", follower.get("max_health", follower.get("health", 0))))
	follower["evolved"] = false
	follower["evolved_this_turn"] = false
	return follower

func recover_from_relapse(player_side: bool, mode: String, amount: int) -> void:
	var relapse: Array = player_relapse if player_side else enemy_relapse
	if relapse.is_empty():
		await show_vfx("RELAPSE ZONE EMPTY", area_center(player_side), Color(0.72, 0.72, 0.85)); return
	var recovered: Dictionary = relapse.pop_back()
	if bool(recovered.get("evolved", false)) and not bool(recovered.get("is_amulet", false)) and not bool(recovered.get("is_spell", false)):
		recovered = _strip_evolution_for_revival(recovered)
	recovered["health"] = int(recovered.get("max_health", recovered.get("health", 1)))
	recovered["can_attack"] = mode == "revive_charge"
	training_on_recovered(player_side)
	if mode == "revive_to_hand":
		var hand: Array = player_hand if player_side else enemy_hand
		var deck: Array = player_deck if player_side else enemy_deck
		if hand.size() < MAX_HAND: hand.append(recovered)
		else: deck.push_front(recovered)
	else:
		var board: Array = player_board if player_side else enemy_board
		if follower_count(board) >= MAX_BOARD:
			relapse.append(recovered); return
		if mode == "revive_buff":
			recovered["attack"] = int(recovered["attack"]) + amount; recovered["health"] = int(recovered["health"]) + amount; recovered["max_health"] = int(recovered["max_health"]) + amount
		_wf_enter(board, recovered, player_side)
	await trigger_leader_recovery_progress(player_side, "second_chances")
	spawn_sparkle_burst(area_center(player_side),
		6 if CardView.graphics_quality >= 1 else 3,
		[Color(1.0, 0.82, 0.35), Color(0.55, 0.95, 1.0)], self, 55.0)
	await show_vfx("RECOVERY ✦", area_center(player_side), Color(1.0, 0.78, 0.35))

func clear_battlefield_except(source: Dictionary, source_player_side: bool) -> void:
	for i in range(enemy_board.size() - 1, -1, -1):
		if (source_player_side or enemy_board[i] != source) and not bool(enemy_board[i].get("is_amulet", false)):
			await destroy_unit(enemy_board, i, false)
	for i in range(player_board.size() - 1, -1, -1):
		if (not source_player_side or player_board[i] != source) and not bool(player_board[i].get("is_amulet", false)): await destroy_unit(player_board, i, true)
	await show_vfx("ROCK BOTTOM", Vector2(520, 260), Color(1.0, 0.45, 0.18))

func damage_all_other_followers(source: Dictionary, amount: int, source_player_side: bool) -> void:
	for i in range(enemy_board.size() - 1, -1, -1):
		if (bool(enemy_board[i].get("is_amulet", false)) or _wf_effect_immune(enemy_board[i])):
			continue
		if not _hope_damage_immune(enemy_board[i]): enemy_board[i]["health"] = int(enemy_board[i]["health"]) - amount
		if int(enemy_board[i]["health"]) <= 0: await destroy_unit(enemy_board, i, false)
	for i in range(player_board.size() - 1, -1, -1):
		if player_board[i] == source or (bool(player_board[i].get("is_amulet", false)) or _wf_effect_immune(player_board[i])): continue
		if not _hope_damage_immune(player_board[i]): player_board[i]["health"] = int(player_board[i]["health"]) - amount
		if int(player_board[i]["health"]) <= 0: await destroy_unit(player_board, i, true)
	await show_vfx("BOARD IMPACT", Vector2(520, 260), Color(1.0, 0.35, 0.2))

func card_clicked(index: int, player_side: bool) -> void:
	if game_over or busy or not player_turn_active: return
	if player_side:
		if index < 0 or index >= player_board.size(): return
		if selected_evolution_cost > 0:
			busy = true
			await evolve_follower(index, selected_evolution_cost, true)
			busy = false
			refresh_ui()
			send_online_snapshot()
			return
		if bool(player_board[index].get("is_amulet", false)):
			status_label.text = "Amulets cannot attack."
			return
		if not bool(player_board[index].get("can_attack", false)):
			safe_set_text(status_label, "%s is resting." % str(player_board[index].get("name", "That follower")))
			return
		safe_set_text(status_label, "Drag %s to attack." % str(player_board[index].get("name", "follower")))
	else:
		if selected_attacker < 0: return
		if not _drag_attack_pending: return  # attacks must originate from a drag, never from a tap
		if index >= 0 and index < enemy_board.size() and bool(enemy_board[index].get("is_amulet", false)):
			status_label.text = "That Recovery Skill cannot be attacked. Use an effect that targets Recovery Skills."
			return
		if index >= 0 and index < enemy_board.size():
			var target_text := (str(enemy_board[index].get("text", "")) + " " + str(enemy_board[index].get("display_text", ""))).to_lower()
			if _attack_target_protected(enemy_board[index]):
				status_label.text = "%s cannot be attacked." % str(enemy_board[index].get("name", "That follower"))
				return
		var guard := first_guard_index(enemy_board)
		if guard >= 0 and index != guard: status_label.text = "A Protector must be attacked first."; return
		await perform_player_attack(index)

func _journey_can_target_leader(unit: Dictionary) -> bool:
	if int(unit.get("summoned_turn", -1)) != turn_number:
		return true
	var ability := str(unit.get("ability", "")).to_lower()
	var text := (str(unit.get("text", "")) + " " + str(unit.get("display_text", "")) + " " + ability).to_lower()
	if ability in ["sl_strength", "sl_defiance"] and not bool(unit.get("rally_storm",false)): return false
	if bool(unit.get("rally_storm", false)) or ability in ["charge", "charge_storm"] or "breakthrough" in text or "storm" in text:
		return true
	return not (bool(unit.get("evolved_this_turn", false)) or ability == "rush")

func leader_clicked(player_side: bool) -> void:
	if player_side or selected_attacker < 0 or busy or not player_turn_active: return
	if not _drag_attack_pending: return  # leader attacks must originate from a drag, never from a tap
	if first_guard_index(enemy_board) >= 0: status_label.text = "A Protector must be attacked first."; return
	if selected_attacker >= player_board.size(): return
	var attacker: Dictionary = player_board[selected_attacker]
	if not _journey_can_target_leader(attacker):
		status_label.text = "This follower can only attack enemy followers this turn."
		return
	await perform_player_attack(-1)

func perform_player_attack(target_index: int) -> void:
	if selected_attacker < 0 or selected_attacker >= player_board.size(): return
	if tutorial_mode and not bool(player_board[selected_attacker].get("can_attack", false)):
		selected_attacker = -1
		_tutorial_message("That follower has already attacked.")
		return
	if not _tutorial_allow("attack", target_index):
		selected_attacker = -1
		return
	busy = true
	var attacker_index := selected_attacker; selected_attacker = -1
	var attacker_data: Dictionary = player_board[attacker_index]
	var ability := str(attacker_data.get("ability", ""))
	# Rush only restricts attacking the leader on the turn the follower was
	# summoned (it trades summoning sickness for "can attack followers right
	# away"). "ability" is a permanent tag on the card, so without checking
	# summoned_turn this blocked Rush followers from ever attacking the
	# leader again, on every later turn as well.
	var summoned_this_turn := int(attacker_data.get("summoned_turn", -1)) == turn_number
	if target_index < 0 and _s_has(false, "s_stillness", 25):
		busy = false; refresh_ui(); return
	if target_index < 0 and not _journey_can_target_leader(attacker_data): status_label.text = "Rush can only attack enemy allies this turn."; busy = false; refresh_ui(); return
	await animate_attack(attacker_index, target_index, true)
	busy = false; refresh_ui()
	send_online_snapshot()

func animate_attack(attacker_index: int, target_index: int, player_side: bool) -> void:
	var targets: Array = enemy_board if player_side else player_board
	if target_index >= 0 and (target_index >= targets.size() or _attack_target_protected(targets[target_index])):
		return
	if attacker_index < 0: return
	var area: Control = player_board_area if player_side else enemy_board_area
	var view: CardView = find_card_view_for_board_index(area, attacker_index)
	if view == null: return

	var attacker_card: Dictionary = (player_board if player_side else enemy_board)[attacker_index]

	# Global center of the attacker.
	var from_center: Vector2 = view.global_position + view.size * 0.5

	# Global center of the target (leader or follower).
	var to_center: Vector2
	if target_index < 0:
		var tl: Control = enemy_leader if player_side else player_leader
		to_center = tl.global_position + tl.size * 0.5
	else:
		var t_area: Control = enemy_board_area if player_side else player_board_area
		var tv: CardView = find_card_view_for_board_index(t_area, target_index)
		if tv == null: return
		to_center = tv.global_position + tv.size * 0.5

	var attack_dir: Vector2 = (to_center - from_center).normalized()

	# Signature voice for platinum / flagship abilities.
	if str(attacker_card.get("ability", "")) in ["walking_free", "rally_the_free", "hope_platinum", "serenity_platinum"]:
		await play_signature_voice(str(attacker_card.get("name", "")), player_side, true)

	play_sfx("attack_swing_clean")
	view.z_index = 300

	# 1. Wind-up: card squashes and leans away from target.
	view.play_attack_wind_up(-attack_dir)
	await get_tree().create_timer(0.13, true, false, true).timeout

	# 2. Lunge: card stretches toward target at the moment of release.
	view.play_attack_lunge(attack_dir)
	await get_tree().create_timer(0.16, true, false, true).timeout

	# 3. Projectile launches from the card toward the target.
	var proj_type: String  = _projectile_type_for_card(attacker_card)
	var rarity: String     = str(attacker_card.get("rarity", "Bronze"))
	var release_center := view.get_global_transform() * (view.size * 0.5) if is_instance_valid(view) else from_center
	var travel_time: float = _launch_projectile(release_center, to_center, proj_type, rarity)

	# 4. Await projectile arrival, then apply impact.
	await get_tree().create_timer(travel_time, true, false, true).timeout
	play_sfx(attack_impact_sound(attacker_index, target_index, player_side))

	var rtier: int        = _rarity_tier_int(rarity)
	var impact_col: Color = _projectile_impact_color(proj_type, rarity)
	var impact_dir: Vector2 = (to_center - from_center).normalized()

	# Rarity-calibrated directional shake: Bronze = barely perceptible, Platinum = satisfying
	const SHAKE_INTENSITY := [1.5, 2.8, 4.5, 6.5, 9.0, 13.0]
	const SHAKE_DURATION := [0.16, 0.20, 0.24, 0.27, 0.30, 0.34]

	var force := clampf(float(attacker_card.get("attack", 0)) / 5.0, 0.65, 1.5)
	_screen_shake(SHAKE_INTENSITY[rtier] * force, SHAKE_DURATION[rtier], impact_dir)

	# Layered impact burst
	_spawn_impact_flash(to_center, impact_col, rtier)
	_spawn_impact_sparks(to_center, impact_col, 12 + rtier * 4)
	_spawn_impact_ring(to_center, impact_col, rtier)
	_jd_energy_burst(to_center, impact_col, rtier, 0.0, impact_dir)

	# Second flash gives the strike a harder "contact" feeling.
	await get_tree().create_timer(0.025, true, false, true).timeout
	_spawn_impact_flash(to_center, Color.WHITE, rtier)

	# Hit stop — briefly freezes the action so the impact has weight.
	await get_tree().create_timer(0.065 + rtier * 0.006, true, false, true).timeout

	# Target physically reacts to the hit.
	if target_index >= 0:
		var target_area: Control = enemy_board_area if player_side else player_board_area
		var target_view: CardView = find_card_view_for_board_index(target_area, target_index)
		if is_instance_valid(target_view):
			var recoil_tween := create_tween()
			var recoil_start := target_view.position
			recoil_tween.tween_property(target_view, "position", recoil_start + impact_dir * 18.0, 0.055)
			recoil_tween.tween_property(target_view, "position", recoil_start - impact_dir * 6.0, 0.045)
			recoil_tween.tween_property(target_view, "position", recoil_start, 0.065)

	# 5. Combat resolves on impact.
	await resolve_combat(attacker_index, target_index, player_side)

	# 6. Card settles back to idle pose.
	if is_instance_valid(view):
		view.play_attack_settle()
		view.z_index = 0

func animate_enemy_attack(attacker_index: int, target_index: int) -> void:
	if attacker_index < 0 or attacker_index >= enemy_board.size(): return
	await animate_attack(attacker_index, target_index, false)

func resolve_combat(attacker_index: int, target_index: int, player_side: bool) -> void:
	var attack_board := player_board if player_side else enemy_board
	var defend_board := enemy_board if player_side else player_board
	if attacker_index < 0 or attacker_index >= attack_board.size(): return
	if target_index >= 0 and (target_index >= defend_board.size() or _attack_target_protected(defend_board[target_index])):
		return
	var attacker: Dictionary = attack_board[attacker_index]; attacker["can_attack"] = false
	if _sponsor_has(player_side, "Courage"): _p_buff(attacker, 2)
	attacker["attacked_this_turn"] = true
	var target_name := "leader" if target_index < 0 else str(defend_board[target_index].get("name", "follower"))
	_tactical_record(player_side, "%s attacked %s (%s ATK)" % [attacker.get("name", "Follower"), target_name, attacker.get("attack", 0)], attacker)
	if player_side: player_attacked_this_turn = true
	else: enemy_attacked_this_turn = true
	if target_index < 0:
		if _s_has(not player_side, "s_stillness", 25): return
		if player_side: enemy_health -= int(attacker["attack"])
		else: player_health -= int(attacker["attack"])
		leader_feedback(enemy_leader if player_side else player_leader, int(attacker["attack"]), false)
		play_battle_bark(player_leader if player_side else enemy_leader, selected_class if player_side else enemy_class, "attack", player_side)
		await trigger_leader_recovery_progress(player_side, "standing_ground")
		show_damage_number(int(attacker["attack"]), (enemy_leader if player_side else player_leader).global_position + Vector2(45, 18), str(attacker.get("rarity", "Bronze")))
				# Heavy leader hit feedback.
		var hit_leader: Control = enemy_leader if player_side else player_leader
		var leader_start := hit_leader.position
		var leader_hit_center := hit_leader.global_position + hit_leader.size * 0.5
		var leader_hit_dir := Vector2.UP if player_side else Vector2.DOWN

		_spawn_impact_flash(leader_hit_center, Color.WHITE, 4)
		_spawn_impact_sparks(leader_hit_center, Color(1.0, 0.75, 0.25), 24)
		_spawn_impact_ring(leader_hit_center, Color(1.0, 0.75, 0.25), 4)
		_screen_shake(10.0, 0.28, leader_hit_dir)

		var leader_recoil := create_tween()
		leader_recoil.tween_property(hit_leader, "position", leader_start + leader_hit_dir * 24.0, 0.06)
		leader_recoil.tween_property(hit_leader, "position", leader_start - leader_hit_dir * 8.0, 0.05)
		leader_recoil.tween_property(hit_leader, "position", leader_start, 0.08)
		if player_side and training_mode:
			training_attacked_this_turn = true
		if player_side and tutorial_mode:
			_tutorial_on_attack(-1, true, false)
	else:
		if target_index >= defend_board.size(): return
		if bool(defend_board[target_index].get("is_amulet", false)):
			return
		var defender: Dictionary = defend_board[target_index]
		var attacking_faction := selected_class if player_side else enemy_class
		if attacking_faction == "Serenity":
			play_battle_bark(player_leader if player_side else enemy_leader, attacking_faction, "attack", player_side)
		# Combat damage is simultaneous. Snapshot both attack values first,
		# then calculate and store each unit's remaining defense explicitly.
		var attacker_damage: int = 0 if _is_unbreakable(defender) else int(attacker.get("attack", 0))
		var defender_damage: int = 0 if _is_unbreakable(attacker) else int(defender.get("attack", 0))
		var defender_remaining: int = int(defender.get("health", 0)) - attacker_damage
		var attacker_remaining: int = int(attacker.get("health", 0)) - defender_damage
		# Confrontation: any follower this unit damages is destroyed outright.
		if str(attacker.get("ability", "")) == "confrontation" and attacker_damage > 0:
			defender_remaining = mini(defender_remaining, 0)
		# Confrontation also works defensively (unit being attacked).
		if str(defender.get("ability", "")) == "confrontation" and defender_damage > 0:
			attacker_remaining = mini(attacker_remaining, 0)

		defender["health"] = defender_remaining
		attacker["health"] = attacker_remaining
		defend_board[target_index] = defender
		attack_board[attacker_index] = attacker


		# Flash the defender card on impact.
		var def_area: Control = enemy_board_area if player_side else player_board_area
		var def_view: CardView = find_card_view_for_board_index(def_area, target_index)
		if is_instance_valid(def_view):
			var center := def_view.global_position + def_view.size * 0.5
			if attacker_damage > 0:
				def_view.damage_flash()
				show_damage_number(attacker_damage, center, str(attacker.get("rarity", "Bronze")))
			elif _is_unbreakable(defender):
				_impact_status(center, "UNBREAKABLE", Color(0.55, 0.85, 1.0))
		# Flash the attacker card if it took counter-damage.
		var atk_area: Control = player_board_area if player_side else enemy_board_area
		var view: CardView = find_card_view_for_board_index(atk_area, attacker_index)
		if defender_damage > 0 and is_instance_valid(view):
			view.damage_flash()
			show_damage_number(defender_damage, view.global_position + view.size * 0.5, str(defender.get("rarity", "Bronze")))
		elif is_instance_valid(view) and _is_unbreakable(attacker):
			_impact_status(view.global_position + view.size * 0.5, "UNBREAKABLE", Color(0.55, 0.85, 1.0))

		# A unit survives whenever it has at least 1 defense remaining.
		var defender_died: bool = defender_remaining <= 0
		var attacker_died: bool = attacker_remaining <= 0
		if player_side:
			training_on_attack(target_index, not attacker_died, defender_died)
		if defender_died:
			await destroy_unit(defend_board, target_index, not player_side)
		if attacker_died and attacker_index < attack_board.size():
			await destroy_unit(attack_board, attacker_index, player_side)
		# Survive-buff abilities fire after both destroy_unit calls so a unit
		# that died does not erroneously receive its own buff.
		if not attacker_died and attacker_index < attack_board.size():
			await _check_survive_buff(attack_board, attacker_index, player_side, defender_damage, true)
		if not defender_died and target_index < defend_board.size():
			await _check_survive_buff(defend_board, target_index, not player_side, attacker_damage, false)
	if attack_board.has(attacker) and bool(attacker.get("sl_extra_attack",false)):
		attacker.erase("sl_extra_attack")
		attacker["can_attack"] = true
	check_winner(); refresh_ui()

func destroy_unit(board: Array, index: int, player_side: bool, specifically_targets_amulet: bool = false) -> void:
	if game_over: return
	if index < 0 or index >= board.size(): return
	var dead: Dictionary = board[index]
	if _wf_effect_immune(dead): return
	if bool(dead.get("is_amulet", false)) and not specifically_targets_amulet:
		return
	# Ward-break VFX — show before the follower is removed.
	if str(dead.get("ability", "")) in ["guard", "guard_heal", "guard_heal_buff", "guard_protect", "rise_together"]:
		var ward_area: Control = player_board_area if player_side else enemy_board_area
		show_vfx("WARD BROKEN", ward_area.global_position + Vector2(90 + index * 145, 20), Color(0.45, 0.75, 1.0))
	if bool(dead.get("sponsor_protection", false)):
		dead["sponsor_protection"] = false
		dead["health"] = 1
		board[index] = dead
		var protected_area: Control = player_board_area if player_side else enemy_board_area
		await show_vfx("SPONSOR SAVES SPONSEE", protected_area.global_position + Vector2(210 + index * 85, 45), Color(1.0, 0.86, 0.38))
		return
	# Guardian Angel (guard_protect) — the first OTHER allied follower destroyed
	# each game is saved at 1 defense. The Guardian cannot save itself.
	if not bool(dead.get("is_amulet", false)):
		for gi in range(board.size()):
			if gi == index:
				continue  # Guardian Angel cannot save itself
			var guardian: Dictionary = board[gi]
			if str(guardian.get("ability", "")) == "guard_protect" and not bool(guardian.get("guardian_used", false)):
				board[gi]["guardian_used"] = true
				dead["health"] = 1
				dead["max_health"] = maxi(int(dead.get("max_health", 1)), 1)
				board[index] = dead
				var ga_area: Control = player_board_area if player_side else enemy_board_area
				show_vfx("GUARDIAN ANGEL SAVES ALLY!", ga_area.global_position + Vector2(90 + index * 145, 20), Color(0.55, 0.90, 1.0))
				await get_tree().create_timer(0.45).timeout
				refresh_ui()
				return
	if str(dead.get("faction", "")) == "Courage" and not bool(dead.get("is_amulet", false)):
		if player_side: player_courage_destroyed += 1
		else: enemy_courage_destroyed += 1
	if str(dead.get("ability", "")) == "hope_rebirth":
		if bool(dead.get("was_banished", false)):
			dead["was_banished"] = false
			dead["health"] = maxi(1, int(dead["health"]))
			return
		var rises := int(dead.get("hope_rises", 0)) + 1
		_tactical_record(player_side, str(dead.get("name", "Follower")) + " left play (defeated)", dead)
		board.remove_at(index)
		if rises >= 3:
			if player_side: enemy_health = 0
			else: player_health = 0
			check_winner()
			return
		var reborn := card("New Beginning", 6, 4 + rises, 6 + rises, "Hope", "Legendary", "hope_rebirth", 0, str(dead.get("display_text", "")), "star", "JD-014")
		reborn["hope_rises"] = rises
		reborn["summoned_turn"] = turn_number
		_wf_enter(board, reborn, player_side)
		refresh_ui(true, board.size() - 1, player_side)
		_tactical_record(player_side, "New Beginning: rise %d/3" % rises, reborn)
		await show_vfx("NEW BEGINNING — RISE %d/3" % rises, area_center(player_side), Color(1.0, 0.85, 0.55))
		await _hope_heal(player_side, rises + 1)
		return
	if str(dead.get("ability", "")) == "phoenix_rising" and not bool(dead.get("was_banished", false)) and not bool(dead.get("was_transformed", false)):
		var tier := int(dead.get("phoenix_tier", 1))
		var area_ph: Control = player_board_area if player_side else enemy_board_area
		var dead_view_ph: CardView = find_card_view_for_board_index(area_ph, index)
		if dead_view_ph != null:
			dead_view_ph.phoenix_death_animation()
			await get_tree().create_timer(0.45).timeout
		training_on_follower_lost(player_side)
		_tactical_record(player_side, str(dead.get("name", "Follower")) + " left play (defeated)", dead)
		board.remove_at(index)
		if tier < 10: _architect_legacy_refund(player_side, dead)
		if tier >= 10:
			# After the 9th return the phoenix falls forever on next death.
			var rz: Array = player_relapse if player_side else enemy_relapse
			rz.append(dead.duplicate(true))
			await show_vfx("PHOENIX FALLS — NINE LIVES SPENT", area_center(player_side), Color(1.0, 0.82, 0.34))
		else:
			# ── LAST WORDS: immediate return ─────────────────────────────────
			var new_tier := tier + 1
			# 3rd return=tier 4, 6th=tier 7, 9th=tier 10 (ascension milestones)
			var is_milestone := new_tier in [4, 7, 10]
			if follower_count(board) < MAX_BOARD:
				var phoenix := _make_phoenix_card(new_tier, dead)
				_wf_enter(board, phoenix, player_side)
				var ph_idx := board.size() - 1
				var rise_col := Color(1.0, 0.40, 0.12) if new_tier == 10 else \
								(Color(1.0, 0.62, 0.18) if is_milestone else Color(1.0, 0.72, 0.30))
				var rise_msg := "LAST WORDS: FINAL ASCENSION  %d/%d" % [new_tier, new_tier] if new_tier == 10 else \
								("LAST WORDS: ASCENDS  %d/%d" % [new_tier, new_tier] if is_milestone else \
								 "LAST WORDS: RISES  %d/%d" % [new_tier, new_tier])
				refresh_ui(true, ph_idx, player_side)
				_phoenix_revive_fx(player_side, ph_idx, new_tier)
				await show_vfx(rise_msg, area_center(player_side), rise_col)
				# Auto-evolve on 3rd / 6th / 9th return (+2/+2)
				if is_milestone:
					phoenix["attack"]     = int(phoenix.get("attack",     0)) + 2
					phoenix["health"]     = int(phoenix.get("health",     0)) + 2
					phoenix["max_health"] = int(phoenix.get("max_health", 0)) + 2
					phoenix["evolved"]          = true
					phoenix["can_attack"]        = true
					phoenix["evolved_this_turn"] = true
					board[ph_idx] = phoenix
					await play_evolution_animation(ph_idx, 3, player_side, true)
					await show_vfx("REBIRTH ASCENSION +2/+2", area_center(player_side), Color(1.0, 0.65, 0.20))
				# 9th return: 3 damage AOE to every follower on the board
				if new_tier == 10:
					await show_vfx("PYROCLASM — 3 DAMAGE TO ALL!", area_center(player_side), Color(1.0, 0.28, 0.08))
					await _phoenix_board_aoe(3)
			else:
				# Board full — defer to start of next turn as a fallback
				if player_side:
					phoenix_pending_player = true; phoenix_tier_player = new_tier
					phoenix_journey_player = dead.duplicate(true)
				else:
					phoenix_pending_enemy = true; phoenix_tier_enemy = new_tier
					phoenix_journey_enemy = dead.duplicate(true)
				await show_vfx("LAST WORDS: RISES NEXT TURN  %d/%d" % [new_tier, new_tier],
							   area_center(player_side), Color(1.0, 0.65, 0.25))
		refresh_ui()
		return
	var area := player_board_area if player_side else enemy_board_area
	var dead_view: CardView = find_card_view_for_board_index(area, index)
	if dead_view != null:
		# Death impact burst — rarity-scaled spark shower before the card collapses.
		var death_center := dead_view.global_position + dead_view.size * 0.5
		var dead_rarity  := str(dead.get("rarity", "Bronze"))
		_spawn_impact_sparks(death_center, _projectile_impact_color("punch", dead_rarity),
			8 + _rarity_tier_int(dead_rarity) * 3)
		play_sfx("impact_dissolve")
		_jd_energy_burst(death_center, class_accent_color(str(dead.get("faction", ""))), _rarity_tier_int(dead_rarity), 0.0)
		dead_view.death_animation()
		_spawn_impact_flash(death_center, Color.WHITE, _rarity_tier_int(dead_rarity))
		_spawn_impact_ring(death_center, _projectile_impact_color("punch", dead_rarity), _rarity_tier_int(dead_rarity))
		await get_tree().create_timer(0.30, true, false, true).timeout
		_spawn_relapse_entry_vfx(death_center, player_side)
	training_on_follower_lost(player_side)
	_tactical_record(player_side, str(dead.get("name", "Follower")) + " destroyed", dead)
	board.remove_at(index)
	var relapse_zone: Array = player_relapse if player_side else enemy_relapse
	var relapse_copy: Dictionary = dead.duplicate(true)
	_s_restore_temporary(relapse_copy)
	relapse_zone.append(relapse_copy)
	await _architect_activate_legacy(dead, player_side, false)

# Explicit runtime keyword; legacy untargetable followers retain their protection.
func _is_unbreakable(unit: Dictionary) -> bool:
	if str(unit.get("ability", "")) == "hope_eternal": return int(unit.get("hope_renewal", 0)) >= 10
	if _wf_is_bomb(unit): return bool(unit.get("wf_combat", false))
	return bool(unit.get("unbreakable", false)) or str(unit.get("ability", "")) == "unbreakable"

func _attack_target_protected(unit: Dictionary) -> bool:
	var rules := (str(unit.get("text", "")) + " " + str(unit.get("display_text", ""))).to_lower()
	if _wf_is_bomb(unit) or str(unit.get("ability", "")) == "hope_eternal": return false
	return bool(unit.get("is_amulet", false)) or _is_unbreakable(unit) or "cannot be attacked" in rules

func first_guard_index(board: Array) -> int:
	for i in range(board.size()):
		if _attack_target_protected(board[i]):
			continue
		if _sl_guard(board[i]): return i
		if str(board[i].get("ability", "")) in ["guard", "guard_heal", "guard_heal_buff", "guard_protect", "rise_together"]: return i
	return -1

func check_winner() -> void:
	if game_over:
		return
	for side in [true, false]:
		if (player_health if side else enemy_health) <= 0 and _sponsor_has(side, "Hope") and not bool(_s_state(side).get("sponsor_saved", false)):
			_s_state(side)["sponsor_saved"] = true
			if side: player_health = player_max_defense
			else: enemy_health = enemy_max_defense
	# Near-win bark fires once when the opponent drops to 5 HP or below
	if enemy_health > 0 and enemy_health <= 5 and not _near_win_barked:
		_near_win_barked = true
		play_battle_bark(player_leader, selected_class, "near_win", true, true)
	if enemy_health <= 0:
		enemy_health = 0
		game_over = true
		player_turn_active = false
		busy = true
		pending_match_rewards = []
		if not (practice_mode or online_mode or hotseat_mode or training_mode or tutorial_mode or card_test_mode):
			var challenge_reward := award_pending_challenge()
			var recovery_reward := {} # Replaced by progression milestone rewards
			var trial_reward := award_pending_trial()
			pending_match_rewards = _combine_reward_lines([challenge_reward, recovery_reward, trial_reward])
		call_deferred("_finish_match", true)
	elif player_health <= 0:
		player_health = 0
		game_over = true
		player_turn_active = false
		busy = true
		call_deferred("_finish_match", false)

const JDProgression = preload("res://progression.gd")
var jd_progress_recorded := false

func _jd_match_progress(won: bool) -> Array:
	if jd_progress_recorded or online_mode or hotseat_mode or practice_mode or training_mode or card_test_mode or tutorial_mode or turn_number < 3:
		return []
	jd_progress_recorded = true
	var cfg := _load_shared_profile_cfg_for_partial_write()
	if cfg == null:
		return []
	var reward := JDProgression.record(cfg, won, selected_class)
	if reward.is_empty() or cfg.save(NetworkManager.profile_path()) != OK:
		return []
	return _combine_reward_lines([reward])

func _finish_match(player_won: bool, remote_result: bool = false) -> void:
	# End the match immediately and clear every interaction state before any
	# result animation begins. This prevents targeting prompts, dragging, turn
	# timers, and AI actions from remaining active behind the results screen.
	game_over = true
	_manual_draw_pending = false
	if is_instance_valid(_manual_draw_button):
		_manual_draw_button.hide()
	player_turn_active = false
	busy = true
	selected_attacker = -1
	selected_evolution_cost = 0
	turn_time_left = 0.0
	slacking_warning_shown = true
	urgent_warning_shown = true
	if is_instance_valid(slacking_popup):
		slacking_popup.queue_free()
	safe_set_text(status_label, "Match complete.")
	refresh_ui()
	if online_mode and not remote_result:
		_online_send_seq += 1
		var final_state := serialize_online_state().duplicate(true)
		final_state["_sync_seq"] = _online_send_seq
		await NetworkManager.send_game({"event":"game_over", "state":final_state, "winner_is_sender":player_won})
	# A card-inspect panel left open (long-press on a card or leader) sits at
	# z_index 5000 and blocks END TURN/the timer underneath it. If it's still
	# open when the match ends it can make the result screen look broken or
	# unreachable, so always clear it before the result sequence starts.
	close_card_details()
	if is_instance_valid(overlay): overlay.hide()
	# class_overlay (z 2000) and second_chance_overlay (z 4000) both capture
	# every click while visible. Either one left alive across a match end sits
	# above the victory/defeat screen and silently eats input on PLAY AGAIN /
	# RETURN TO MAIN MENU, which is exactly what "stuck on the result screen"
	# looks like from the player's side. Force them closed unconditionally.
	if is_instance_valid(class_overlay):
		class_overlay.queue_free()
	if is_instance_valid(second_chance_overlay):
		second_chance_overlay.queue_free()

	if player_won and training_mode:
		var objectives := training_objectives(training_class)
		if training_objective_index >= objectives.size() - 1:
			training_objective_index = objectives.size()
			update_training_panel()
			complete_class_training()
		else:
			safe_set_text(status_label, "Battle won, but complete every class objective to graduate.")

	# This used to fire the cinematic without awaiting it, then cut it off
	# after a guessed 1.55s delay -- but the cinematic's own steps (loser
	# vfx, winner bounce, sparkles, banner in/hold/out) add up to roughly
	# 2.2s+ on their own, so that guess was *always* shorter than the real
	# sequence and would tear finish_layer down mid-banner every single time,
	# which is exactly the "victory screen overlapping/undimmed" bug reported
	# repeatedly. Every step inside _play_victory_sequence now awaits a fixed
	# timer (not an open-ended tween.finished), so it always completes in
	# bounded time -- await it directly instead of racing it with a guess.
	if player_won:
		play_sfx("victory")
		await _play_victory_sequence(player_leader, enemy_leader)
	else:
		play_sfx("defeat")
		await _play_victory_sequence(enemy_leader, player_leader)

	if is_instance_valid(game_over_layer): return
	var jd_rewards := _jd_match_progress(player_won)
	if is_instance_valid(training_panel):
		training_panel.queue_free()
	if player_won:
		var victory_messages := [
			"Progress is built one choice at a time.",
			"You showed up. You pushed through. Keep going.",
			"Another step forward on the journey.",
			"Strength grows every time you choose to continue.",
			"Today's victory becomes tomorrow's foundation.",
			"Keep moving forward. You're building something stronger."
	]
		show_game_over("VICTORY", victory_messages.pick_random(), true, pending_match_rewards + jd_rewards)
	else:
		var defeat_messages := [
			"Every setback is a chance to begin again.",
			"This isn't the end. Every match teaches you something.",
			"A setback becomes a lesson when you keep moving.",
			"You don't lose the lesson. Learn, adjust, and try again.",
			"Progress isn't perfect. Keep showing up.",
			"Fall down. Learn something. Get back up.",
            "The next decision matters more than the last result."
	]
		show_game_over("YOU LOSE", defeat_messages.pick_random(), false, jd_rewards)
		pending_match_rewards = []
		busy = false

func _play_victory_sequence(winner: Control, loser: Control) -> void:
	victory_sequence_token += 1
	var my_token := victory_sequence_token
	var won := winner == player_leader
	_awakening_voice_queue.clear()
	if is_instance_valid(voice_player): voice_player.stop()
	play_battle_bark(player_leader, selected_class, "victory" if won else "defeat", true, true)
	var faction := selected_class if won else enemy_class
	var tint := class_accent_color(faction)
	var low := CardView.graphics_quality == 0
	var duration := 2.4 if online_mode or low else 6.0
	if is_instance_valid(music_player):
		create_tween().tween_property(music_player, "volume_db", -16.0, 0.45)
	finish_layer = Control.new()
	finish_layer.size = Vector2(1280, 720)
	finish_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	finish_layer.z_index = 4000
	add_child(finish_layer)
	var layer := finish_layer
	var shade := ColorRect.new()
	shade.size = layer.size
	shade.color = Color(0.01, 0.016, 0.028, 0.0)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(shade)
	layer.create_tween().tween_property(shade, "color:a", 0.96, 0.55)
	if is_instance_valid(loser):
		loser.create_tween().tween_property(loser, "modulate:a", 0.12, 0.45)
	var halo := Control.new()
	halo.position = Vector2(640, 310)
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(halo)
	for radius in [185.0, 225.0, 275.0]:
		var ring := Line2D.new()
		var points := PackedVector2Array()
		for i in range(97):
			points.append(Vector2.from_angle(TAU * float(i) / 96.0) * float(radius))
		ring.points = points
		ring.width = 2.0
		ring.default_color = Color(tint.r, tint.g, tint.b, 0.45)
		halo.add_child(ring)
	halo.scale = Vector2(0.25, 0.25)
	var halo_tween := halo.create_tween()
	halo_tween.tween_property(halo, "scale", Vector2.ONE, 1.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in range(4 if low else 12):
		var ray := Polygon2D.new()
		ray.polygon = PackedVector2Array([Vector2(0, 0), Vector2(-22, -550), Vector2(22, -550)])
		ray.color = Color(tint.r, tint.g, tint.b, 0.07)
		ray.rotation = TAU * float(i) / float(4 if low else 12)
		halo.add_child(ray)
	var spin := halo.create_tween()
	spin.tween_property(halo, "rotation", 0.65, duration)
	_cinematic_evo_burst(layer, Vector2(640, 340), tint, 1 if low else 3, 8 if low else 36)
	var art := _triumph_portrait(layer, leader_art_for(faction), Rect2(320, 65, 640, 460))
	art.pivot_offset = art.size * 0.5
	art.scale = Vector2(1.16, 1.16)
	art.modulate.a = 0.0
	art.position.y += 45.0
	var rise := art.create_tween().set_parallel(true)
	rise.tween_property(art, "modulate:a", 1.0, 0.8).set_delay(0.25)
	rise.tween_property(art, "scale", Vector2.ONE, 1.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(art, "position:y", 65.0, 1.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for side in [-1, 1]:
		var line := ColorRect.new()
		line.color = Color(tint.r, tint.g, tint.b, 0.85)
		line.position = Vector2(640, 588)
		line.size = Vector2(0, 2)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(line)
		var sweep := line.create_tween().set_parallel(true)
		sweep.tween_property(line, "size:x", 430.0, 0.7).set_delay(0.9)
		if side == -1:
			sweep.tween_property(line, "position:x", 210.0, 0.7).set_delay(0.9)
	var title := _triumph_label(layer, "VICTORY" if won else "DEFEAT", Rect2(0, 500, 1280, 92), 76, Color("f3d79b") if won else Color("d2d8e4"))
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_constant_override("outline_size", 6)
	var nameplate := _triumph_label(layer, leader_name_for(faction), Rect2(0, 595, 1280, 42), 26, Color.WHITE)
	for item in [title, nameplate]:
		item.modulate.a = 0.0
		item.pivot_offset = item.size * 0.5
		item.scale = Vector2(1.24, 1.24)
		var reveal: Tween = item.create_tween().set_parallel(true)
		reveal.tween_property(item, "modulate:a", 1.0, 0.45).set_delay(0.8)
		reveal.tween_property(item, "scale", Vector2.ONE, 0.65).set_delay(0.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var subtitle := _triumph_label(layer, "THE JOURNEY CONTINUES" if won else "RISE AGAIN", Rect2(0, 640, 1280, 32), 17, tint.lightened(0.4))
	subtitle.modulate.a = 0.0
	subtitle.create_tween().tween_property(subtitle, "modulate:a", 1.0, 0.5).set_delay(1.4)
	var skip := Button.new()
	skip.text = "SKIP"
	skip.position = Vector2(1110, 650)
	skip.size = Vector2(130, 42)
	layer.add_child(skip)
	var skipped := [false]
	skip.pressed.connect(func(): skipped[0] = true)
	var deadline := Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < deadline and not bool(skipped[0]):
		await get_tree().process_frame
		if my_token != victory_sequence_token or not is_instance_valid(layer): return
	if my_token != victory_sequence_token or not is_instance_valid(layer): return
	layer.hide()
	layer.queue_free()
	finish_layer = null

func record_recovery_challenge_win(winning_class: String) -> Dictionary:
	# Tracks the home screen's "Win 3 matches with <class>" Recovery
	# Challenge. Progress is stored directly in the shared profile file
	# (main.gd and menu.gd are separate scenes) and read back by the menu
	# the next time it loads or rebuilds the home screen.
	if winning_class == "":
		return {}
	var cfg := _load_shared_profile_cfg_for_partial_write()
	if cfg == null:
		return {}

	# Reset progress if we've rolled into a new week.
	var current_week := str(int(Time.get_unix_time_from_system() / 604800.0))
	var saved_week := str(cfg.get_value("challenge", "week_key", ""))
	var progress: Dictionary = cfg.get_value("challenge", "recovery_progress", {})
	if saved_week != current_week:
		progress = {}
		cfg.set_value("challenge", "week_key", current_week)

	var count := int(progress.get(winning_class, 0)) + 1
	var result := {}
	if count >= 3:
		var gold := int(cfg.get_value("economy", "gold", 0))
		var packs := int(cfg.get_value("economy", "packs", 0))
		cfg.set_value("economy", "gold", gold + 75)
		cfg.set_value("economy", "packs", packs + 1)
		progress[winning_class] = 0
		result = {"gold": 75, "packs": 1}
	else:
		progress[winning_class] = count
	cfg.set_value("challenge", "recovery_progress", progress)
	cfg.save(NetworkManager.profile_path())
	return result

func award_pending_challenge() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(NetworkManager.profile_path()) != OK:
		return {}
	var pending_story := int(cfg.get_value("challenge", "story_stage", 0))
	if pending_story > 0 and (not story_mode_battle or pending_story != story_stage_id or str(cfg.get_value("challenge", "story_stage_leader", selected_class)) != selected_class):
		return {}
	if trial_mode_battle:
		return {}
	var reward := int(cfg.get_value("challenge", "pending_reward", 0))
	var pack_reward := int(cfg.get_value("challenge", "pending_packs", 0))
	if reward <= 0 and pack_reward <= 0:
		return {}
	var challenge_name := str(cfg.get_value("challenge", "name", "Recovery Road"))
	var gold := int(cfg.get_value("economy", "gold", 600))
	var packs := int(cfg.get_value("economy", "packs", 0))
	var first_key := "cleared_" + challenge_name.to_lower().replace(" ", "_")
	var first_clear := not bool(cfg.get_value("road", first_key, false))
	var bonus_special := ""
	if challenge_name == "Recovery Master" and first_clear:
		reward += 500
		bonus_special = "Recovery Master Cleared: +500 Bonus Gold"
	cfg.set_value("economy", "gold", gold + reward)
	cfg.set_value("economy", "packs", packs + pack_reward)
	cfg.set_value("road", first_key, true)
	var story_stage := int(cfg.get_value("challenge", "story_stage", 0))
	if story_stage > 0:
		# Each leader (Hope/Courage/Serenity/Purpose) now has its own 24-stage
		# story arc with its own cast, so progress must be keyed per leader --
		# otherwise clearing stage 3 as one leader would also mark stage 3
		# cleared for every other leader's unrelated story. story_stage_leader
		# is stamped by begin_story_stage in menu.gd right before battle.
		var story_leader := str(cfg.get_value("challenge", "story_stage_leader", selected_class))
		if story_stage % 6 == 0 and not bool(cfg.get_value("story", "cleared_%s_%d" % [story_leader, story_stage], false)) and not (online_mode or hotseat_mode or practice_mode or training_mode or card_test_mode or tutorial_mode) and turn_number >= 3:
			var progress := JDProgression.period(cfg)
			JDProgression.add_challenge(progress, 100)
			cfg.set_value("progression", "state", progress)
		cfg.set_value("story", "cleared_%d" % story_stage, true)
		cfg.set_value("story", "cleared_%s_%d" % [story_leader, story_stage], true)
		# 24 total story stages across 4 chapters (6 stages each) per leader —
		# keep in sync with STORY_STAGES_BY_LEADER in menu.gd. Capped so
		# unlocked_stage never points past the final stage once the whole arc
		# is cleared.
		cfg.set_value("story", "unlocked_stage", min(24, story_stage + 1))
		cfg.set_value("story", "unlocked_stage_%s" % story_leader, min(24, story_stage + 1))
	cfg.set_value("challenge", "pending_reward", 0)
	cfg.set_value("challenge", "pending_packs", 0)
	cfg.set_value("challenge", "story_stage", 0)
	cfg.save(NetworkManager.profile_path())
	var out := {"gold": reward, "packs": pack_reward}
	if bonus_special != "":
		out["special"] = bonus_special
	return out

const TRIAL_GOLD_REWARDS := {1: 50, 2: 90, 3: 150, 4: 400}

func award_pending_trial() -> Dictionary:
	if not trial_mode_battle:
		return {}
	# Mirrors award_pending_challenge's pattern: menu.gd stamps a pending
	# trial into the shared profile cfg before launching the battle scene,
	# and this reads/clears it on victory. Trials are repeatable -- gold is
	# paid out on every win -- but The Sponsor's cosmetic + collection
	# reward only unlocks the first time he's beaten.
	var cfg := ConfigFile.new()
	if cfg.load(NetworkManager.profile_path()) != OK:
		return {}
	var opponent := str(cfg.get_value("trials", "pending_opponent", ""))
	var tier := int(cfg.get_value("trials", "pending_tier", 0))
	if opponent.is_empty() or tier <= 0 or tier != trial_tier or opponent != enemy_class:
		return {}
	var gold := int(cfg.get_value("economy", "gold", 0))
	var gold_awarded := int(TRIAL_GOLD_REWARDS.get(tier, 0))
	gold += gold_awarded
	cfg.set_value("economy", "gold", gold)
	var cleared = cfg.get_value("trials", "cleared", {})
	var clear_key := "%s_%d" % [opponent, tier]
	var first_clear := not bool(cleared.get(clear_key, false))
	cleared[clear_key] = true
	cfg.set_value("trials", "cleared", cleared)
	var special := ""
	if tier >= 4:
		if first_clear:
			var shiny_owned = cfg.get_value("collection", "shiny_owned", {})
			shiny_owned["JD-080"] = int(shiny_owned.get("JD-080", 0)) + 1
			cfg.set_value("collection", "shiny_owned", shiny_owned)
			cfg.set_value("trials", "sponsor_leader_unlocked", true)
			cfg.set_value("trials", "sponsor_sleeve_unlocked", true)
			special = "✦ Shiny The Sponsor Unlocked!"
		cfg.set_value("trials", "sponsor_defeated", true)
	cfg.set_value("trials", "pending_opponent", "")
	cfg.set_value("trials", "pending_tier", 0)
	cfg.save(NetworkManager.profile_path())
	var out := {"gold": gold_awarded}
	if special != "":
		out["special"] = special
	return out

# Merges the {"gold":int, "packs":int, "special":String} dictionaries returned
# by the reward-granting functions above into the ordered list of lines the
# game-over screen displays -- gold and packs totalled into single lines,
# any one-off unlocks/bonuses listed individually beneath them.
func _combine_reward_lines(rewards: Array) -> Array:
	var total_gold := 0
	var total_packs := 0
	var specials: Array = []
	for reward in rewards:
		if not (reward is Dictionary):
			continue
		total_gold += int(reward.get("gold", 0))
		total_packs += int(reward.get("packs", 0))
		if reward.has("special"):
			specials.append(str(reward["special"]))
	var lines: Array = []
	if total_gold > 0:
		lines.append("+%d Gold" % total_gold)
	if total_packs > 0:
		lines.append("+%d Pack%s" % [total_packs, "" if total_packs == 1 else "s"])
	lines.append_array(specials)
	return lines

func show_game_over(title_text: String, subtitle: String, player_won: bool, rewards: Array = []) -> void:
	player_turn_active = false
	# Cut off any in-flight victory cinematic immediately (token wins over
	# is_instance_valid since that stays true for one frame after queue_free).
	victory_sequence_token += 1
	if is_instance_valid(finish_layer):  finish_layer.queue_free()
	if is_instance_valid(game_over_layer): game_over_layer.queue_free()

	# Dedicated disposable layer — nothing else in the game can touch it.
	# z_index 4096 is Godot's actual CanvasItem maximum; anything higher
	# silently fails and leaves it at 0 (behind the board UI).
	game_over_layer = ColorRect.new()
	game_over_layer.color = Color(0.015, 0.025, 0.045, 1.0)
	game_over_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	game_over_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	game_over_layer.z_index = 4096
	game_over_layer.modulate = Color(1, 1, 1, 0)
	if not safe_add_child(self, game_over_layer): return

	var gold   := Color(1.0, 0.86, 0.32)
	var accent := class_accent_color(selected_class) if player_won else Color(0.60, 0.74, 1.0)
	var has_rewards := not rewards.is_empty()

	# ── LEFT SECTION: animated leader portrait ─────────────────────────────────
	var result_bg := TextureRect.new()
	result_bg.texture = _battlefield_texture_for_class(selected_class)
	result_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	result_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	result_bg.size = Vector2(1280, 720)
	result_bg.modulate = Color(0.40, 0.40, 0.48)
	result_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(result_bg)
	result_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	display_layout.cover(result_bg)
	var port_w := 490.0; var port_h := 720.0

	# Soft left-side bg so the portrait has its own "stage"
	var left_bg := ColorRect.new()
	left_bg.color = Color(0, 0, 0, 0)
	left_bg.position = Vector2.ZERO; left_bg.size = Vector2(port_w, port_h)
	left_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(left_bg)

	# Radial glow behind the portrait — class colour for victory, muted blue for defeat
	var glow_tex := _make_radial_glow_tex(accent if player_won else Color(0.35, 0.48, 0.72), 520, 620)
	if glow_tex:
		var glow := TextureRect.new()
		glow.texture = glow_tex
		glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		glow.size = Vector2(520, 620); glow.position = Vector2(-45, 50)
		glow.modulate.a = 0.60; glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.z_index = 1
		game_over_layer.add_child(glow)

	# Slow rotating light rays behind the portrait (victory only)
	if player_won:
		var ray_root := Control.new()
		ray_root.position = Vector2(215, 360)
		ray_root.mouse_filter = Control.MOUSE_FILTER_IGNORE; ray_root.z_index = 2
		game_over_layer.add_child(ray_root)
		for ri in range(10):
			var ray := ColorRect.new()
			ray.color = Color(accent.r, accent.g, accent.b, 0.055)
			ray.size = Vector2(3, 560); ray.position = Vector2(-1.5, -280)
			ray.pivot_offset = Vector2(1.5, 280)
			ray.rotation = TAU * float(ri) / 10.0
			ray.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ray_root.add_child(ray)
		var rspin := create_tween().set_loops().bind_node(ray_root)
		rspin.tween_property(ray_root, "rotation", TAU, 24.0).set_trans(Tween.TRANS_LINEAR)

	# LeaderView — full animated portrait
	var lv := _LeaderView.new()
	lv.position = Vector2(5, 20); lv.size = Vector2(480, 620)
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE; lv.z_index = 3
	game_over_layer.add_child(lv)
	lv.setup(selected_class, Vector2(480, 620))
	lv.set_state(_LeaderView.State.VICTORY if player_won else _LeaderView.State.DEFEAT)

	# Leader name under the portrait
	var lname := Label.new()
	lname.text = leader_name_for(selected_class)
	lname.position = Vector2(15, 620); lname.size = Vector2(460, 42)
	lname.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lname.add_theme_font_size_override("font_size", ui_font(20))
	lname.add_theme_color_override("font_color", accent.lightened(0.30) if player_won else Color(0.70, 0.80, 1.0))
	lname.add_theme_color_override("font_shadow_color", Color.BLACK)
	lname.add_theme_constant_override("shadow_offset_x", 2)
	lname.add_theme_constant_override("shadow_offset_y", 2)
	lname.mouse_filter = Control.MOUSE_FILTER_IGNORE; lname.z_index = 3
	game_over_layer.add_child(lname)

	# ── RIGHT SECTION: result panel ────────────────────────────────────────────
	var panel_x := port_w + 4.0; var panel_w := 1280.0 - panel_x

	# Thin vertical accent stripe at the seam
	var stripe := ColorRect.new()
	stripe.color = Color.TRANSPARENT
	stripe.position = Vector2(port_w, 0); stripe.size = Vector2(4, 720)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(stripe)

	# Dark panel behind the text
	var right_bg := Panel.new()
	right_bg.position = Vector2(panel_x + 20, 36); right_bg.size = Vector2(panel_w - 40, 648)
	var rbst := StyleBoxFlat.new(); rbst.bg_color = Color(0.022, 0.032, 0.055, 0.94)
	rbst.border_color = Color("c5a15b")
	rbst.set_border_width_all(2)
	rbst.set_corner_radius_all(22)
	right_bg.add_theme_stylebox_override("panel", rbst)
	right_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(right_bg)

	var cx := panel_x + 60.0; var cw := panel_w - 120.0  # content bounds

	# Badge — large icon above the title
	var badge := Label.new()
	badge.text = "❖" if player_won else "◇"
	badge.position = Vector2(cx, 48); badge.size = Vector2(cw, 100)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", ui_font(96))
	badge.add_theme_color_override("font_color", gold if player_won else Color(0.60, 0.76, 1.0))
	badge.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	badge.add_theme_constant_override("shadow_offset_x", 4)
	badge.add_theme_constant_override("shadow_offset_y", 4)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(badge)

	# Title ("VICTORY" / "YOU LOSE")
	var title_lbl := Label.new()
	title_lbl.text = title_text
	title_lbl.position = Vector2(cx, 145)
	title_lbl.size = Vector2(cw, 105)
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.pivot_offset = title_lbl.size * 0.5

	title_lbl.add_theme_font_size_override("font_size", ui_font(72))
	title_lbl.add_theme_color_override(
		"font_color",
		gold if player_won else Color(0.78, 0.88, 1.0)
)
	title_lbl.add_theme_color_override(
	"font_outline_color",
	accent.darkened(0.55) if player_won else Color(0.12, 0.20, 0.42)
)
	title_lbl.add_theme_constant_override("outline_size", 5)
	title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.90))
	title_lbl.add_theme_constant_override("shadow_offset_x", 6)
	title_lbl.add_theme_constant_override("shadow_offset_y", 7)

	title_lbl.scale = Vector2(0.55, 0.55)
	title_lbl.modulate.a = 0.0
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(title_lbl)

	var title_tween := create_tween().bind_node(title_lbl).set_parallel(true)
	title_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	title_tween.tween_property(title_lbl, "scale", Vector2.ONE, 0.55)
	title_tween.tween_property(title_lbl, "modulate:a", 1.0, 0.28)
		

		# Subtitle / recovery quote
	var sub_lbl := Label.new()
	sub_lbl.text = subtitle
	sub_lbl.position = Vector2(cx, 250); sub_lbl.size = Vector2(cw, 56)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.add_theme_font_size_override("font_size", ui_font(22))
	sub_lbl.add_theme_color_override("font_color", Color(0.86, 0.86, 0.94))
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(sub_lbl)

	# Separator line
	var sep := ColorRect.new()
	sep.color = Color(accent.r, accent.g, accent.b, 0.35) if player_won else Color(0.45, 0.58, 0.88, 0.35)
	sep.position = Vector2(cx, 316); sep.size = Vector2(cw, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game_over_layer.add_child(sep)

	# Rewards section (only when rewards were actually granted)
	var btn_y := 350.0
	_immersion_result_summary(game_over_layer, 25.0, 440.0)
	if has_rewards:
		var rp := PanelContainer.new()
		rp.position = Vector2(cx, btn_y); rp.size = Vector2(cw, 0)  # size set by content
		var rpst := StyleBoxFlat.new()
		rpst.bg_color = Color(gold.r, gold.g, gold.b, 0.08) if player_won else Color(0.60, 0.74, 1.0, 0.08)
		rpst.border_color = Color(gold.r, gold.g, gold.b, 0.40) if player_won else Color(0.60, 0.74, 1.0, 0.40)
		rpst.set_border_width_all(1); rpst.set_corner_radius_all(10)
		rpst.content_margin_left = 18; rpst.content_margin_right = 18
		rpst.content_margin_top = 10; rpst.content_margin_bottom = 10
		rp.add_theme_stylebox_override("panel", rpst)
		game_over_layer.add_child(rp)
		var rbox := VBoxContainer.new()
		rbox.alignment = BoxContainer.ALIGNMENT_CENTER
		rbox.add_theme_constant_override("separation", 4)
		rp.add_child(rbox)
		var rh := Label.new(); rh.text = "REWARDS EARNED"
		rh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rh.add_theme_font_size_override("font_size", ui_font(14))
		rh.add_theme_color_override("font_color", Color(0.68, 0.74, 0.86))
		rbox.add_child(rh)
		for rl in rewards:
			var rlbl := Label.new(); rlbl.text = str(rl)
			rlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rlbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			rlbl.add_theme_font_size_override("font_size", ui_font(18))
			rlbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.55) if player_won else Color(0.84, 0.90, 1.0))
			rbox.add_child(rlbl)
		btn_y = 510.0

	# ── Buttons ────────────────────────────────────────────────────────────────
	var btn_w := cw - 80.0; var btn_h := 56.0; var btn_x := cx + 40.0

	var play_btn := Button.new()
	play_btn.text = "PLAY AGAIN"
	play_btn.position = Vector2(btn_x, btn_y); play_btn.size = Vector2(btn_w, btn_h)
	play_btn.focus_mode = Control.FOCUS_NONE
	play_btn.add_theme_font_size_override("font_size", ui_font(22))
	var pbst := StyleBoxFlat.new()
	pbst.bg_color = gold if player_won else Color(0.22, 0.38, 0.72)
	pbst.set_corner_radius_all(14)
	pbst.shadow_color = Color(gold.r, gold.g, gold.b, 0.38) if player_won else Color(0.22, 0.38, 0.72, 0.38)
	pbst.shadow_size = 14
	play_btn.add_theme_stylebox_override("normal",  pbst)
	play_btn.add_theme_stylebox_override("hover",   pbst)
	play_btn.add_theme_stylebox_override("pressed", pbst)
	play_btn.add_theme_color_override("font_color",         Color(0.04, 0.06, 0.10) if player_won else Color.WHITE)
	play_btn.add_theme_color_override("font_hover_color",   Color(0.04, 0.06, 0.10) if player_won else Color.WHITE)
	play_btn.add_theme_color_override("font_pressed_color", Color(0.04, 0.06, 0.10) if player_won else Color.WHITE)
	play_btn.pressed.connect(_restart_after_match)
	game_over_layer.add_child(play_btn)

	var menu_btn := Button.new()
	menu_btn.text = "RETURN TO MAIN MENU"
	menu_btn.position = Vector2(btn_x, btn_y + btn_h + 16.0); menu_btn.size = Vector2(btn_w, btn_h)
	menu_btn.focus_mode = Control.FOCUS_NONE
	menu_btn.add_theme_font_size_override("font_size", ui_font(20))
	var mbst := StyleBoxFlat.new()
	mbst.bg_color = Color(0.07, 0.10, 0.18, 0.95)
	mbst.border_color = accent if player_won else Color(0.45, 0.58, 0.88)
	mbst.set_border_width_all(2); mbst.set_corner_radius_all(14)
	menu_btn.add_theme_stylebox_override("normal",  mbst)
	menu_btn.add_theme_stylebox_override("hover",   mbst)
	menu_btn.add_theme_stylebox_override("pressed", mbst)
	menu_btn.add_theme_color_override("font_color", accent.lightened(0.20) if player_won else Color(0.75, 0.85, 1.0))
	menu_btn.pressed.connect(_return_to_main_menu)
	game_over_layer.add_child(menu_btn)
	_cinematic_button_style(play_btn)
	_cinematic_button_style(menu_btn)
	for result_button in [play_btn, menu_btn]:
		result_button.add_theme_color_override("font_hover_color", Color("fff0c5"))
		result_button.add_theme_color_override("font_pressed_color", Color("fff0c5"))

	# Sparkle burst on victory — parented to game_over_layer so it lives above the board
	if player_won:
		spawn_sparkle_burst(Vector2(215, 360), 28 if CardView.graphics_quality >= 1 else 10,
			[gold, Color.WHITE, accent.lightened(0.35)], game_over_layer, 135.0)

	# Premium result reveal: bounded, cosmetic only; buttons remain usable.
	if player_won:
		lv.position += Vector2(-32, 0)
		lv.modulate.a = 0.0
		var portrait_reveal := create_tween().bind_node(lv).set_parallel(true)
		portrait_reveal.tween_property(lv, "position", Vector2(5, 20), 0.85).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		portrait_reveal.tween_property(lv, "modulate:a", 1.0, 0.65)
		for item in [badge, lname, sub_lbl, sep, play_btn, menu_btn]:
			var element := item as Control
			element.modulate.a = 0.0
			var reveal := create_tween().bind_node(element)
			reveal.tween_property(element, "modulate:a", 1.0, 0.45).set_delay(0.18 if element == badge else 0.48)
		# Expanding golden halo, drawn with native geometry (no new assets).
		var halo := Line2D.new()
		halo.position = Vector2(cx + cw * 0.5, 197)
		halo.width = 3.0
		halo.default_color = gold
		halo.closed = true
		for i in range(64):
			var angle := TAU * float(i) / 64.0
			halo.add_point(Vector2(cos(angle) * 155.0, sin(angle) * 52.0))
		halo.scale = Vector2(0.35, 0.35)
		game_over_layer.add_child(halo)
		var pulse := create_tween().bind_node(halo).set_parallel(true)
		pulse.tween_property(halo, "scale", Vector2(1.8, 1.8), 0.85).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		pulse.tween_property(halo, "modulate:a", 0.0, 0.85)
		pulse.chain().tween_callback(halo.queue_free)
		# A brief sweep of gold across the title, clipped to its own bounds.
		var sheen := Shader.new()
		sheen.code = """shader_type canvas_item;
render_mode unshaded;
uniform float sweep = -0.4;
void fragment() {
    vec4 base = COLOR;
    float band = 1.0 - smoothstep(0.0, 0.16, abs(UV.x + UV.y * 0.22 - sweep));
    COLOR = vec4(mix(base.rgb, vec3(1.0, 0.98, 0.83), band * 0.85), base.a);
}"""
		# Apply to a separate decorative rule rather than the font atlas.
		var rule := ColorRect.new()
		rule.position = Vector2(cx, 309)
		rule.size = Vector2(cw, 2)
		rule.color = Color(0.55, 0.34, 0.09, 0.85)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var material := ShaderMaterial.new()
		material.shader = sheen
		rule.material = material
		game_over_layer.add_child(rule)
		var shine := create_tween().bind_node(rule)
		# Shader uniforms are animated through their setter, not a property path.
		shine.tween_interval(0.25)
		shine.tween_method(func(value: float): material.set_shader_parameter("sweep", value), -0.4, 1.4, 0.95)

	# Cinematic fade-in
	var fade := create_tween().bind_node(game_over_layer)
	fade.tween_property(game_over_layer, "modulate:a", 1.0, 0.32)

func _restart_after_match() -> void:
	if is_instance_valid(game_over_layer):
		game_over_layer.queue_free()
	game_over = false
	busy = false
	start_game()

func _return_to_main_menu() -> void:
	if is_instance_valid(game_over_layer):
		game_over_layer.queue_free()
	game_over = false
	busy = false
	if online_mode: NetworkManager.abandon_room()
	# Signal menu.gd to skip the login screen and go straight to Home.
	var _nav := ConfigFile.new()
	_nav.set_value("nav", "return_from_battle", true)
	_nav.save(NetworkManager.scoped_state_path("nav"))
	var err := get_tree().change_scene_to_file("res://main.tscn")
	if err != OK:
		push_error("Could not return to main menu: %s" % err)

## ── Combat VFX helpers ────────────────────────────────────────────────────────

func _rarity_tier_int(rarity: String) -> int:
	match rarity:
		"Silver":    return 1
		"Gold":      return 2
		"Epic":      return 3
		"Legendary": return 4
		"Platinum":  return 5
	return 0

func _projectile_type_for_card(card: Dictionary) -> String:
	if bool(card.get("is_spell", false)):
		return "spell"
	var ability := str(card.get("ability", ""))
	if ability.contains("burn") or ability.contains("fire"):
		return "fire"
	if ability.contains("lightning") or ability.contains("storm"):
		return "lightning"
	match str(card.get("faction", card.get("class", ""))):
		"Courage": return "slash"
		"Hope":    return "energy"
		"Serenity":return "wave"
		"Purpose": return "punch"
	return "punch"

func _projectile_symbol(proj_type: String) -> String:
	match proj_type:
		"slash":     return "✕"
		"energy":    return "✦"
		"wave":      return "≋"
		"spell":     return "◆"
		"fire":      return "★"
		"lightning": return "✦"
		"punch":     return "●"
	return "●"

func _projectile_impact_color(proj_type: String, rarity: String) -> Color:
	var base: Color
	match proj_type:
		"slash":     base = Color(1.0, 0.36, 0.14)
		"energy":    base = Color(0.38, 0.76, 1.0)
		"wave":      base = Color(0.22, 0.90, 0.80)
		"spell":     base = Color(0.72, 0.32, 1.0)
		"fire":      base = Color(1.0, 0.52, 0.08)
		"lightning": base = Color(0.95, 0.98, 0.28)
		"punch":     base = Color(1.0, 0.68, 0.22)
		_:           base = Color(1.0, 0.85, 0.35)
	return base.lightened(_rarity_tier_int(rarity) * 0.06)

## Spawns a projectile that travels from `from_global` to `to_global`.
## Returns the travel duration so the caller can await it.
## Does NOT await internally — fire-and-forget.
func _launch_projectile(from_global: Vector2, to_global: Vector2, proj_type: String, rarity: String) -> float:
	var dist: float      = from_global.distance_to(to_global)
	var travel: float    = clampf(dist / 900.0, 0.14, 0.32)
	var rtier: int       = _rarity_tier_int(rarity)
	var base_col: Color  = _projectile_impact_color(proj_type, rarity)
	var proj_sz: float   = 11.0 + rtier * 3.5

	# ── Directional beam slash (thin rect oriented along attack vector) ──────
	var angle := from_global.angle_to_point(to_global)
	var beam_w := maxf(3.0, proj_sz * 0.42)
	var beam_len := clampf(dist * 0.24, 30.0, 105.0)
	var beam := ColorRect.new()
	beam.size = Vector2(beam_len, beam_w)
	beam.pivot_offset = Vector2(beam_len * 0.5, beam_w * 0.5)
	beam.rotation = angle
	beam.color = Color(base_col.r, base_col.g, base_col.b, 0.90)
	beam.position = from_global - Vector2(beam_len * 0.5, beam_w * 0.5)
	beam.z_index = 848
	beam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if safe_add_child(self, beam):
		var btw := create_tween()
		btw.tween_property(beam, "modulate:a", 0.0, travel * 0.58)
		get_tree().create_timer(travel * 0.62, true, false, true).timeout.connect(
			func(): if is_instance_valid(beam): beam.queue_free())

	# ── Main projectile node ───────────────────────────────────────────────
	var proj := Panel.new()
	proj.size    = Vector2(proj_sz, proj_sz)
	proj.position = from_global - proj.size * 0.5
	proj.z_index = 850
	proj.mouse_filter = Control.MOUSE_FILTER_IGNORE
	proj.pivot_offset = proj.size * 0.5
	var pst := StyleBoxFlat.new()
	pst.bg_color   = base_col
	pst.set_corner_radius_all(int(proj_sz * 0.5))
	pst.shadow_color = base_col.lightened(0.35)
	pst.shadow_size  = 4 + rtier * 2
	proj.add_theme_stylebox_override("panel", pst)
	var sym := Label.new()
	sym.text = _projectile_symbol(proj_type)
	sym.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sym.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sym.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	sym.add_theme_font_size_override("font_size", int(proj_sz * 0.85))
	sym.add_theme_color_override("font_color", Color.WHITE)
	sym.mouse_filter = Control.MOUSE_FILTER_IGNORE
	proj.add_child(sym)
	if not safe_add_child(self, proj):
		return travel

	# ── Ghost trail — count scales with graphics quality ──────────────────
	var trail_max := mini(2 + rtier, 6)
	var trail_count := maxi(0, int(float(trail_max) * ([0.25, 0.6, 1.0] as Array)[CardView.graphics_quality]))
	for _ti in range(trail_count):
		var t_frac := float(_ti + 1) / float(trail_count + 1)
		var g_pos: Vector2 = from_global.lerp(to_global, t_frac * 0.28)
		var g_sz: float    = proj_sz * (1.0 - t_frac * 0.5)
		var ghost := ColorRect.new()
		ghost.size  = Vector2(g_sz, g_sz)
		ghost.color = Color(base_col.r, base_col.g, base_col.b, 0.55 * (1.0 - t_frac * 0.45))
		ghost.position = g_pos - ghost.size * 0.5
		ghost.z_index  = 840
		ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if safe_add_child(self, ghost):
			var delay := travel * t_frac * 0.32
			var gtw := create_tween()
			gtw.tween_interval(delay)
			gtw.tween_property(ghost, "modulate:a", 0.0, travel * 0.55)
			get_tree().create_timer(delay + travel * 0.65, true, false, true).timeout.connect(
				func(): if is_instance_valid(ghost): ghost.queue_free())

	# ── Travel tween ───────────────────────────────────────────────────────
	var ptw := create_tween()
	# Cubic acceleration: projectile starts slow then rockets — feels more forceful.
	ptw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	ptw.tween_property(proj, "position", to_global - proj.size * 0.5, travel)

	# Pre-impact brighten at 72% of travel — telegraphs the hit before it lands.
	get_tree().create_timer(travel * 0.72, true, false, true).timeout.connect(func():
		if not is_instance_valid(proj): return
		var brig := create_tween()
		brig.tween_property(proj, "modulate", Color(2.4, 2.4, 2.4), 0.06)
		brig.tween_property(proj, "modulate", Color.WHITE, 0.04))

	# Arrival burst: bigger pop, snappier fade
	get_tree().create_timer(travel - 0.04, true, false, true).timeout.connect(func():
		if not is_instance_valid(proj): return
		var burst := create_tween().set_parallel(true)
		burst.tween_property(proj, "scale",       Vector2(4.2 + rtier * 0.7, 4.2 + rtier * 0.7), 0.08)
		burst.tween_property(proj, "modulate:a",  0.0,                                             0.07))

	get_tree().create_timer(travel + 0.18, true, false, true).timeout.connect(
		func(): if is_instance_valid(proj): proj.queue_free())

	return travel

## Returns a short recovery-themed line shown when a leader takes a heavy hit.
func _hit_recovery_quote() -> String:
	var q := ["ONE DAY AT A TIME", "STAY THE COURSE", "KEEP GOING", "HOLD STRONG", "RISE AGAIN", "NOT TODAY"]
	return q[randi() % q.size()]

## Spawns `count` spark fragments flying outward from `at_global`.
func _spawn_impact_sparks(at_global: Vector2, color: Color, count: int) -> void:
	var q_scale: float = ([0.35, 0.65, 1.0] as Array)[CardView.graphics_quality]
	var actual := maxi(1, int(float(count) * q_scale))
	for _si in range(actual):
		var spark := ColorRect.new()
		var sz := randf_range(3.5, 7.5)
		spark.size     = Vector2(sz, sz)
		spark.color    = color.lightened(randf_range(-0.1, 0.35))
		spark.position = at_global - spark.size * 0.5
		spark.z_index  = 870
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not safe_add_child(self, spark): continue
		var angle := float(_si) * TAU / float(count) + randf_range(-0.45, 0.45)
		var speed := randf_range(52.0, 140.0)
		var vel   := Vector2(cos(angle), sin(angle)) * speed
		var life  := randf_range(0.28, 0.55)
		var stw := create_tween().set_parallel(true)
		stw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		stw.tween_property(spark, "position",    at_global + vel * life - spark.size * 0.5, life)
		stw.tween_property(spark, "modulate:a",  0.0,                                       life)
		get_tree().create_timer(life + 0.06, true, false, true).timeout.connect(
			func(): if is_instance_valid(spark): spark.queue_free())

## Directional screen shake: first impulse toward `impact_dir`, then decaying random.
## Pass a non-zero impact_dir for the characteristic directional hit feel.
func _screen_shake(intensity: float, duration: float, impact_dir: Vector2 = Vector2.ZERO) -> void:
	if is_instance_valid(_shake_tween): _shake_tween.kill()
	position = Vector2.ZERO
	if CardView.graphics_quality == 0: return
	var origin := Vector2.ZERO
	_shake_tween = create_tween()
	var steps := 8
	var step_t := duration / float(steps)
	var dir := impact_dir.normalized() if impact_dir.length() > 0.01 \
		else Vector2(randf_range(-1.0, 1.0), randf_range(-0.5, 0.5)).normalized()
	for i in range(steps):
		var decay := pow(1.0 - float(i) / float(steps), 1.4)
		var off: Vector2
		if i == 0:
			off = dir * intensity * decay           # first hit — toward impact
		elif i == 1:
			off = -dir * intensity * decay * 0.55  # rebound
		else:
			off = Vector2(randf_range(-1.0, 1.0), randf_range(-0.55, 0.55)).normalized() * intensity * decay
		_shake_tween.tween_property(self, "position", origin + off, step_t)
	_shake_tween.tween_property(self, "position", origin, step_t * 0.5)

## Expanding ring at impact point — shockwave feel on every hit.
func _spawn_impact_ring(at_global: Vector2, color: Color, rtier: int) -> void:
	if CardView.graphics_quality == 0: return
	var ring := Panel.new()
	var ring_sz := 28.0 + rtier * 9.0
	ring.size = Vector2(ring_sz, ring_sz)
	ring.position = at_global - ring.size * 0.5
	ring.z_index = 876
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.pivot_offset = ring.size * 0.5
	var rst := StyleBoxFlat.new()
	rst.bg_color = Color(0, 0, 0, 0)
	rst.border_color = color.lightened(0.30)
	rst.set_border_width_all(maxi(2, rtier + 1))
	rst.set_corner_radius_all(int(ring_sz * 0.5))
	ring.add_theme_stylebox_override("panel", rst)
	if not safe_add_child(self, ring): return
	var target_scale := 3.4 + rtier * 0.55
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector2(target_scale, target_scale), 0.34)
	tw.tween_property(ring, "modulate:a", 0.0, 0.30)
	tw.finished.connect(ring.queue_free)

## Bright central flash at the impact point — the pop of energy on contact.
func _spawn_impact_flash(at_global: Vector2, color: Color, rtier: int) -> void:
	var flash := Panel.new()
	var fsz := 30.0 + rtier * 11.0
	flash.size = Vector2(fsz, fsz)
	flash.position = at_global - flash.size * 0.5
	flash.z_index = 894
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.pivot_offset = flash.size * 0.5
	var fst := StyleBoxFlat.new()
	fst.bg_color = Color(minf(color.r * 2.2, 1.0), minf(color.g * 2.0, 1.0), minf(color.b * 2.0, 1.0), 0.94)
	fst.set_corner_radius_all(int(fsz * 0.5))
	flash.add_theme_stylebox_override("panel", fst)
	if not safe_add_child(self, flash): return
	var tw := create_tween().set_parallel(true)
	tw.tween_property(flash, "scale", Vector2(2.2 + rtier * 0.45, 2.2 + rtier * 0.45), 0.11)
	tw.tween_property(flash, "modulate:a", 0.0, 0.11)
	tw.finished.connect(flash.queue_free)

## Weighted damage number: pops large, springs to size, drifts up, fades.
## Fire-and-forget — do NOT await this. Combat continues while it animates.
func show_damage_number(dmg: int, world_pos: Vector2, attacker_rarity: String = "Bronze") -> void:
	var rtier := _rarity_tier_int(attacker_rarity)
	var is_heavy := dmg >= 5 or rtier >= 4
	var lbl := Label.new()
	lbl.text = "-%d" % dmg
	lbl.z_index = 1412
	lbl.add_theme_font_size_override("font_size", ui_font(50 if is_heavy else 38))
	lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.18) if is_heavy else Color(1.0, 0.26, 0.22))
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.92))
	lbl.add_theme_constant_override("shadow_offset_x", 3)
	lbl.add_theme_constant_override("shadow_offset_y", 3)
	lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.02, 0.03))
	lbl.add_theme_constant_override("outline_size", 7 if is_heavy else 4)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.pivot_offset = Vector2(30, 22)
	lbl.position = world_pos
	if not safe_add_child(self, lbl): return
	lbl.scale = Vector2(2.0, 2.0)  # starts large
	var tw := create_tween()
	# Spring bounce to natural size
	tw.tween_property(lbl, "scale", Vector2(1.0, 1.0), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "position:y", world_pos.y - 10, 0.14)
	# Drift upward
	tw.tween_property(lbl, "position:y", world_pos.y - 68, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# Fade after short hold
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.58).set_delay(0.16)
	get_tree().create_timer(0.90, true, false, true).timeout.connect(
		func(): if is_instance_valid(lbl): lbl.queue_free())

## Floating "+N/+N" text rising off a card + brief scale-pop on the card itself.
## Call anywhere a live board follower gets a permanent stat increase.
func show_buff_flash(card_view: CardView, stat_text: String, color: Color) -> void:
	if not is_instance_valid(card_view):
		return
	card_view.play_buff_vfx(stat_text, color)
	# Floating label drifts up from the card centre so it clears any board UI.
	var lbl := Label.new()
	lbl.text = stat_text
	lbl.z_index = 1600
	lbl.add_theme_font_size_override("font_size", ui_font(22))
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_shadow_color", Color.BLACK)
	lbl.add_theme_constant_override("shadow_offset_x", 2)
	lbl.add_theme_constant_override("shadow_offset_y", 2)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var start_pos := card_view.global_position + Vector2(card_view.size.x * 0.5 - 24, -8)
	lbl.position = start_pos
	if not safe_add_child(self, lbl): return
	var tw := create_tween().set_parallel(true)
	tw.tween_property(lbl, "position:y", start_pos.y - 42, 0.80)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.65).set_delay(0.22)
	tw.finished.connect(lbl.queue_free)

## Upward-drifting heart particles for leader healing VFX.
func _spawn_heal_particles(origin: Vector2) -> void:
	var count := 5 if CardView.graphics_quality >= 2 else 3
	for i in range(count):
		var p := Label.new()
		p.text = "♥"
		p.add_theme_font_size_override("font_size", ui_font(13 + (i % 3) * 4))
		p.add_theme_color_override("font_color", Color(0.42, 1.0, 0.62, 0.90))
		p.z_index = 650
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.position = origin + Vector2(randf_range(-24, 24), randf_range(-10, 10))
		if not safe_add_child(self, p): continue
		var dest := Vector2(p.position.x + randf_range(-16, 16), p.position.y - randf_range(42, 72))
		var tw := create_tween().set_parallel(true)
		tw.tween_property(p, "position", dest, 0.72)
		tw.tween_property(p, "modulate:a", 0.0, 0.68).set_delay(0.10)
		tw.finished.connect(p.queue_free)

## Dark wisp that drifts toward the relapse zone when a follower is destroyed.
func _spawn_relapse_entry_vfx(origin: Vector2, player_side: bool) -> void:
	if CardView.graphics_quality == 0:
		return
	var ghost := Label.new()
	ghost.text = "↓"
	ghost.add_theme_font_size_override("font_size", ui_font(20))
	ghost.add_theme_color_override("font_color", Color(0.55, 0.42, 0.72, 0.80))
	ghost.z_index = 520
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.position = origin
	if not safe_add_child(self, ghost): return
	var drift_y := origin.y + (58.0 if player_side else -58.0)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ghost, "position:y", drift_y, 0.60)
	tw.tween_property(ghost, "modulate:a", 0.0, 0.55).set_delay(0.08)
	tw.finished.connect(ghost.queue_free)

func show_vfx(text_value: String, world_pos: Vector2, color: Color) -> void:
	var label := Label.new(); label.text = text_value; label.position = world_pos; label.z_index = 900; label.add_theme_font_size_override("font_size", ui_font(31)); label.add_theme_color_override("font_color", color); label.add_theme_color_override("font_shadow_color", Color.BLACK); label.add_theme_constant_override("shadow_offset_x", 3); label.add_theme_constant_override("shadow_offset_y", 3)
	if not safe_add_child(self, label): return
	var tween := create_tween().set_parallel(true); tween.tween_property(label, "position:y", world_pos.y - 55, 0.55); tween.tween_property(label, "modulate:a", 0.0, 0.55)
	# Was `await tween.finished` -- if this tween is ever interrupted (its
	# target label freed, or fighting another tween on the same property)
	# that signal never fires, and every caller that awaits show_vfx hangs
	# forever. _play_victory_sequence awaits this for the DEFEATED popup
	# *before* it ever builds the scrim/backdrop/banner, so a single stuck
	# frame here silently skipped the entire victory screen dimming and left
	# only whatever got drawn earlier floating over a fully-lit board. Await
	# a fixed timer matching the tween's own duration instead, same fix as
	# every other tween.finished hang in this file.
	await get_tree().create_timer(0.55, true, false, true).timeout
	if is_instance_valid(label): label.queue_free()

func _class_progress_values(side: bool) -> Array:
	return [player_followers_entered if side else enemy_followers_entered, _hope_count(side), player_bonus_pp if side else enemy_bonus_pp, _s_count(side)]

func _class_progress_paths(side: bool) -> String:
	var paths: Array = _s_state(side).get("sponsor_paths", [])
	if paths.is_empty(): return ""
	var names := PackedStringArray()
	for path in paths:
		if path == "Hope":
			names.append("H:%s" % ("USED" if bool(_s_state(side).get("sponsor_saved", false)) else "SAVE"))
		else:
			names.append(str(path).substr(0, 1))
	return "Sponsor " + "/".join(names)

func _refresh_class_progress() -> void:
	if class_progress_labels.size() != 8 or class_progress_status.size() != 2: return
	var names := ["Rally", "Renewal", "Ramp", "Discipline"]
	var milestones := [[10, 25, 40], [5, 10, 20, 30], [], [15, 25, 40, 50]]
	var current := [_class_progress_values(true), _class_progress_values(false)]
	var notices := PackedStringArray()
	for row in range(2):
		var values: Array = current[row]
		var side := row == 0
		class_progress_status[row].text = _class_progress_paths(side)
		if bool(_s_state(side).get("curse_self", false)):
			class_progress_status[row].text += ("\n" if not class_progress_status[row].text.is_empty() else "") + "SOVEREIGN CURSE ACTIVE"
		for i in range(4):
			var label := class_progress_labels[row * 4 + i]
			label.text = str(values[i])
			var faction: String = selected_class if side else enemy_class
			var primary: int = ["Courage", "Hope", "Purpose", "Serenity"].find(faction)
			var tile := label.get_parent() as Control
			tile.visible = primary == -1 or i == primary or int(values[i]) != 0
			if class_progress_previous.size() == 2 and values[i] != class_progress_previous[row][i]:
				label.modulate = Color(1.0, 0.83, 0.45)
				create_tween().tween_property(label, "modulate", Color.WHITE, 0.55)
		if class_progress_previous.size() != 2: continue
		var old: Array = class_progress_previous[row]
		if side:
			for i in range(4):
				if values[i] <= old[i]: continue
				var message := "%s +%d" % [names[i], values[i] - old[i]]
				for threshold in milestones[i]:
					if old[i] < threshold and values[i] >= threshold:
						message = "%s %d reached" % [names[i], threshold]
				notices.append(message)
	class_progress_previous = current
	if is_instance_valid(_tactical_panel): _tactical_refresh_journal()
	if not notices.is_empty(): _class_progress_announce("  •  ".join(notices))

func _class_progress_announce(message: String) -> void:
	if not is_instance_valid(class_progress_notice): return
	class_progress_notice_id += 1
	var notice_id := class_progress_notice_id
	class_progress_notice.text = message
	await get_tree().create_timer(2.2).timeout
	if is_instance_valid(class_progress_notice) and notice_id == class_progress_notice_id:
		class_progress_notice.text = ""

func refresh_ui(animate_new: bool = false, new_index: int = -1, new_player_side: bool = true) -> void:
	if card_test_mode: _lab_update()
	_sl_fx_refresh(true)
	_sl_fx_refresh(false)
	_sl_finisher_status(true)
	_sl_finisher_status(false)
	if not online_applying_state and not busy and not game_over and (not online_mode or player_turn_active):
		_wf_try_deck_summon(true)
		_wf_try_deck_summon(false)
	if not game_over:
		if not player_low_health_barked and player_health > 0 and player_health <= BATTLE_BARK_HEALTH_THRESHOLD:
			var played := play_battle_bark(player_leader, selected_class, "low_health", true, true)
			player_low_health_barked = played or selected_class != "Serenity"
		if not enemy_low_health_barked and enemy_health > 0 and enemy_health <= BATTLE_BARK_HEALTH_THRESHOLD:
			var played := play_battle_bark(enemy_leader, enemy_class, "low_health", false, true)
			enemy_low_health_barked = played or enemy_class != "Serenity"
	safe_set_text(player_health_label, "DEFENSE  %d" % player_health); safe_set_text(enemy_health_label, "DEFENSE  %d" % enemy_health)
	safe_set_text(mana_label, "%d / %d" % [player_mana, player_max_mana])
	for i in range(pp_pips.size()):
		var pip: Panel = pp_pips[i]
		pip.visible = i < MAX_MANA
		pip.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		var gem := pip.get_node("Crystal") as Polygon2D
		var facet := gem.get_node("Facet") as Polygon2D
		gem.color = Color("36cfff") if i < player_mana else (Color("52768a") if i < player_max_mana else Color("202c39"))
		facet.color = Color("e3faff") if i < player_mana else (Color("9bb0bd") if i < player_max_mana else Color("354354"))
	safe_set_text(turn_label, "TURN %d  •  %s" % [turn_number, "YOUR TURN" if player_turn_active else "OPPONENT’S TURN"])
	_refresh_class_progress()
	if is_instance_valid(turn_label):
		turn_label.add_theme_color_override("font_color", Color("fff0b5") if player_turn_active else Color("dce9ff"))
	safe_set_text(hand_count_label, "HAND  %d/%d" % [player_hand.size(), MAX_HAND])
	safe_set_text(_player_deck_count_label, "DECK  %d" % player_deck.size())
	var evolutions_left := 0
	for i in range(3):
		if not player_evolutions_used[i]:
			evolutions_left += 1
	safe_set_text(evolution_count_label, "%d/3 STAGES LEFT" % evolutions_left)
	safe_set_text(momentum_button, "⚡ MOMENTUM  ·  %d CHARGE%s" % [player_momentum, "" if player_momentum == 1 else "S"])
	safe_set_disabled(momentum_button, not player_turn_active or momentum_used_this_turn or player_momentum <= 0 or busy or game_over)
	safe_set_text(momentum_label, "Opponent Momentum: %d" % enemy_momentum)
	if is_instance_valid(momentum_button):
		momentum_button.visible = player_momentum > 0
	if is_instance_valid(momentum_label):
		momentum_label.visible = enemy_momentum > 0

	if is_instance_valid(end_turn_button):
		end_turn_button.disabled = game_over or busy or not player_turn_active or (tutorial_mode and _tutorial_complete_called)
	update_dynamic_music()
	var active_music: AudioStreamPlayer = music_player_alt if music_using_alt else music_player
	if is_instance_valid(active_music) and not active_music.playing and current_music != "":
		var restart_track := current_music
		current_music = ""
		set_battle_music(restart_track)
	for i in range(evolution_buttons.size()):
		var evolution_button: Button = evolution_buttons[i]
		if not is_instance_valid(evolution_button):
			continue
		var eligible := false
		for unit in player_board:
			if _journey_eligible(unit, i + 1):
				eligible = true
				break
		evolution_button.disabled = not eligible or game_over or busy or player_evolutions_used[i] or player_mana < (i + 1) or player_board.is_empty() or not player_turn_active or turn_number < 4
		if player_evolutions_used[i]:
			# Spent rune: gone cold — checkmark stays, glow and scale drop out.
			evolution_button.text = "✓\n%d" % (i + 1)
			evolution_button.modulate = Color(0.42, 0.45, 0.5, 0.75)
			evolution_button.scale = Vector2.ONE
		else:
			evolution_button.text = "%s\n%d" % ["★".repeat(i + 1), i + 1]
			evolution_button.modulate = Color.WHITE if not evolution_button.disabled else Color(0.85, 0.85, 0.85, 1.0)
	rebuild_hand(); rebuild_enemy_hand()
	rebuild_board(player_board_area, player_board, true, animate_new and new_player_side, new_index)
	rebuild_board(enemy_board_area, enemy_board, false, animate_new and not new_player_side, new_index)
	rebuild_amulet_row(enemy_amulet_area, enemy_board, false)
	rebuild_amulet_row(player_amulet_area, player_board, true)
	if tutorial_mode: _tutorial_update_highlights()

func rebuild_hand() -> void:
	clear_children(player_hand_area)
	var count: int = player_hand.size()
	var hand_scale: float = 0.90 if is_mobile_device() else 0.86
	var width: float = 142.0 * hand_scale
	var spacing: float = minf(width + 10.0, (player_hand_area.size.x - width - 24.0) / float(maxi(1, count - 1)))
	var total: float = width + spacing * float(maxi(0, count - 1))
	var start_x: float = (player_hand_area.size.x - total) * 0.5
	for i in range(count):
		var view := CardView.new()
		var inspect_card: Dictionary = player_hand[i].duplicate(true)
		inspect_card["cost"] = _p_play_cost(player_hand[i], true)
		inspect_card["_ui_context"] = "hand"
		inspect_card["_ui_index"] = i
		view.setup(inspect_card, i, false, false)
		view.pivot_offset = Vector2.ZERO
		view.position = Vector2(start_x + i * spacing, 8)
		view.scale = Vector2(hand_scale, hand_scale)
		view.base_scale = view.scale
		view.base_position = view.position
		view.base_z_index = i
		view.z_index = i
		view.card_chosen.connect(play_card)
		view.drag_action_requested.connect(_on_card_drag_action)
		view.inspect_requested.connect(show_card_details)
		player_hand_area.add_child(view)
		view.enable_card_interactions(true, true)

func reorder_hand_card(from_index: int, to_index: int) -> void:
	if busy or game_over:
		return
	if from_index < 0 or from_index >= player_hand.size() or to_index < 0 or to_index >= player_hand.size():
		return
	if from_index == to_index:
		return
	var moved_card: Dictionary = player_hand.pop_at(from_index)
	var insert_index: int = to_index
	if from_index < to_index:
		insert_index -= 1
	player_hand.insert(clampi(insert_index, 0, player_hand.size()), moved_card)
	safe_set_text(status_label, "Hand rearranged. Drag any card onto another card to reorder it.")
	rebuild_hand()

func set_battle_card_controls_visible(value: bool) -> void:
	for area in [player_hand_area, player_board_area, enemy_board_area]:
		if not is_instance_valid(area): continue
		for child in area.get_children():
			if child is CardView:
				child.set_inspect_controls_visible(value)

func show_card_details(card_data: Dictionary) -> void:
	# Long-press inspection uses a compact solid side panel. It never changes
	# gameplay state and never provides Play/Attack buttons.
	close_card_details()
	card_detail_panel = Panel.new()
	card_detail_panel.position = Vector2(1280.0 - 390.0, 92.0)
	card_detail_panel.size = Vector2(360.0, 610.0)
	# Was 5000 -- over Godot's CanvasItem z_index cap of 4096, which silently
	# fails to apply (see the game_over_layer fix for the full explanation).
	card_detail_panel.z_index = 4090
	card_detail_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.018, 0.032, 0.060, 0.985)
	panel_style.border_color = Color(0.92, 0.75, 0.30, 0.95)
	panel_style.set_border_width_all(3)
	panel_style.set_corner_radius_all(18)
	card_detail_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(card_detail_panel)

	var preview := CardView.new()
	var preview_data := card_data.duplicate(true)
	preview_data.erase("_ui_context")
	preview.display_mode = CardView.DisplayMode.PREVIEW
	preview.setup(preview_data, -1, false, false)
	preview.position = Vector2(109, 24)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_detail_panel.add_child(preview)

	var title := Label.new()
	title.text = str(card_data.get("name", "Card"))
	title.position = Vector2(24, 222)
	title.size = Vector2(312, 42)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", ui_font(23))
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	card_detail_panel.add_child(title)

	var type_line := Label.new()
	var type_text := "AMULET" if bool(card_data.get("is_amulet", false)) else ("SPELL" if bool(card_data.get("is_spell", false)) else "%s • %s/%s" % [str(card_data.get("faction", card_data.get("class", "Neutral"))), CardView.fmt_int(card_data.get("attack", 0)), CardView.fmt_int(card_data.get("health", 0))])
	type_line.text = "%d PP • %s • %s" % [int(card_data.get("cost", 0)), ("Sponsor’s Legacy" if bool(card_data.get("sponsor_finisher", false)) else str(card_data.get("rarity", "Bronze"))), type_text]
	type_line.position = Vector2(24, 265)
	type_line.size = Vector2(312, 30)
	type_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	type_line.add_theme_font_size_override("font_size", ui_font(15))
	card_detail_panel.add_child(type_line)

	var full_effect := str(card_data.get("display_text", "")).strip_edges()
	if str(card_data.get("ability", "")) == "daily_progress" and str(card_data.get("name", "")) == "Daily Progress":
		full_effect = "Amulet — stays on the board and has no Attack or Defense. It cannot be attacked or damaged, and can only be removed by effects that specifically target an Amulet. End a turn with 0 PP to gain Progress. At 3 Progress gain +1 maximum PP; at 6 transform into A Life Rebuilt."
	else:
		for field in ["effect", "text"]:
			var extra := str(preview.data.get(field, "")).strip_edges()
			if not extra.is_empty() and not full_effect.contains(extra):
				if extra.contains(full_effect):
					full_effect = extra
				else:
					full_effect += "\n\n" + extra
	if not bool(card_data.get("is_amulet", false)) and not bool(card_data.get("is_spell", false)) and int(card_data.get("health", 0)) > 0 and str(card_data.get("ability", "")) != "phoenix_rising" and str(card_data.get("name", "")) != "Phoenix Rising":
		for stage in range(1, 4):
			var stage_text := _journey_effect_text(_journey_stage_effect(card_data, stage))
			if stage == 1 and str(card_data.get("ability", "")) == "rise_together": stage_text = "Trigger Rise Together."
			if not stage_text.is_empty():
				full_effect += "\n\n%s: %s" % [EVOLUTION_TIER_NAMES[stage - 1], stage_text]
	if str(card_data.get("_ui_context", "")) in ["player_board", "enemy_board"]:
		var base := _fresh_base_card(str(card_data.get("name", "")), str(card_data.get("faction", "")))
		var live := "CURRENT: %s ATK / %s DEF (max %s)" % [card_data.get("attack", 0), card_data.get("health", 0), card_data.get("max_health", card_data.get("health", 0))]
		if not base.is_empty():
			live += "\nBASE: %s ATK / %s DEF" % [base.get("attack", 0), base.get("health", 0)]
		var flags := _tactical_flags(card_data)
		if not flags.is_empty(): live += "\nSTATUS: " + " / ".join(flags)
		if str(card_data.get("ability", "")) == "hope_rebirth":
			live += "\nRebirth journey: %d / 3 rises (third rise wins)" % int(card_data.get("hope_rises", 0))
		live += "\nEvolution stage: %d" % int(card_data.get("journey_stage", 0))
		if bool(card_data.get("s_silenced", false)):
			full_effect = "Permanently silenced." if bool(card_data.get("s_silence_permanent", false)) else "Silenced until the end of this follower owner’s next turn. Original abilities will return."
		full_effect = live + "\n\n" + full_effect
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(28, 307)
	scroll.size = Vector2(304, 190)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	card_detail_panel.add_child(scroll)
	var rules := Label.new()
	rules.text = full_effect if not full_effect.is_empty() else "No additional effect."
	rules.custom_minimum_size.x = 278
	rules.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rules.add_theme_font_size_override("font_size", ui_font(16))
	scroll.add_child(rules)
	for direction in [-1, 1]:
		var step := Button.new()
		step.text = "UP" if direction < 0 else "DOWN"
		step.position = Vector2(28 if direction < 0 else 188, 507)
		step.size = Vector2(144, 30)
		var delta: int = int(direction) * 90
		step.pressed.connect(func(): scroll.scroll_vertical += delta)
		card_detail_panel.add_child(step)

	var close := Button.new()
	close.text = "CLOSE"
	close.position = Vector2(100, 545)
	close.size = Vector2(160, 36)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(close_card_details)
	card_detail_panel.add_child(close)

func close_card_details() -> void:
	if is_instance_valid(card_detail_panel):
		card_detail_panel.queue_free()
	card_detail_panel = null

## ── Survive-buff ability trigger ─────────────────────────────────────────────
## Called after both destroy_unit passes in resolve_combat so that a unit
## that died in that exchange never receives its own buff.
## was_attacker: true = this unit initiated the attack, false = it was the target.
func _check_survive_buff(board: Array, index: int, unit_player_side: bool, damage_taken: int, was_attacker: bool) -> void:
	if index < 0 or index >= board.size():
		return
	var unit: Dictionary = board[index]
	var ab := str(unit.get("ability", ""))
	var uid := str(unit.get("id", ""))
	var uname := str(unit.get("name", "?"))
	var atk_gain := 0
	var hp_gain := 0

	# Silver Never Quit (hardcoded ability) or pack-pulled JD-023
	if ab == "survive_buff" or uid == "JD-023":
		atk_gain = 1; hp_gain = 1
	# First Brave Step JD-089: +1 Health after surviving combat
	elif uid == "JD-089":
		atk_gain = 0; hp_gain = 1
	# Gold Never Quit JD-146: +1/+0 only when it takes damage as the defender
	elif uid == "JD-146" and not was_attacker:
		atk_gain = 1; hp_gain = 0

	if atk_gain == 0 and hp_gain == 0:
		return

	unit["attack"] = int(unit.get("attack", 0)) + atk_gain
	unit["health"] = int(unit.get("health", 0)) + hp_gain
	if hp_gain > 0:
		unit["max_health"] = int(unit.get("max_health", unit["health"])) + hp_gain
	board[index] = unit

	print("SURVIVE BUFF ── %s (%s) took %d dmg, survived — +%d/+%d applied → atk=%d hp=%d" % [
		uname, uid if uid != "" else ab, damage_taken, atk_gain, hp_gain,
		int(unit["attack"]), int(unit["health"])])

	var buff_str := "+%d/+%d" % [atk_gain, hp_gain] if (atk_gain > 0 and hp_gain > 0) \
		else ("+%d ATK" % atk_gain if hp_gain == 0 else "+%d HP" % hp_gain)
	var area: Control = player_board_area if unit_player_side else enemy_board_area
	show_buff_flash(find_card_view_for_board_index(area, index), buff_str, Color(1.0, 0.85, 0.25))
	await show_vfx(buff_str, area.global_position + Vector2(90 + index * 145, -20), Color(1.0, 0.85, 0.25))

## ── Attack drag-line overlay ──────────────────────────────────────────────────
func _ensure_attack_drag_line() -> void:
	if is_instance_valid(attack_drag_line):
		return
	attack_drag_line = Line2D.new()
	attack_drag_line.width = 3.5
	attack_drag_line.default_color = Color.WHITE
	attack_drag_line.z_index = 1000
	attack_drag_line.visible = false
	safe_add_child(self, attack_drag_line)

func _on_attack_drag_update(card_index: int, _context: String, global_pos: Vector2) -> void:
	if game_over or busy or not player_turn_active:
		_clear_attack_drag()
		return
	if card_index < 0 or card_index >= player_board.size():
		_clear_attack_drag()
		return
	if not bool(player_board[card_index].get("can_attack", false)):
		_clear_attack_drag()
		return
	attack_drag_attacker_idx = card_index
	_ensure_attack_drag_line()
	var attack_rarity: String = str(player_board[card_index].get("rarity", "Bronze"))
	attack_drag_line.default_color = Color.WHITE
	match attack_rarity:
		"Bronze": attack_drag_line.default_color = Color(0.80, 0.45, 0.20, 0.90)
		"Silver": attack_drag_line.default_color = Color(0.82, 0.88, 0.95, 0.95)
		"Gold": attack_drag_line.default_color = Color(1.0, 0.78, 0.12, 1.0)
		"Epic": attack_drag_line.default_color = Color(0.55, 0.30, 1.0, 1.0)
		"Legendary": attack_drag_line.default_color = Color(1.0, 0.28, 0.85, 1.0)
		"Platinum": attack_drag_line.default_color = Color(0.35, 0.90, 1.0, 1.0)
		_: attack_drag_line.default_color = Color.WHITE



	# Start point: centre of attacker card in scene coordinates.
	var attacker_view: CardView = find_card_view_for_board_index(player_board_area, card_index)
	var start: Vector2 = global_pos  # fallback
	if is_instance_valid(attacker_view):
		start = attacker_view.global_position + attacker_view.size * attacker_view.scale * 0.5
	attack_drag_line.clear_points()
	attack_drag_line.add_point(start)
	attack_drag_line.add_point(global_pos)
	attack_drag_line.visible = true
	attack_drag_line.width = 4.0 + 1.2 * sin(float(Time.get_ticks_msec()) * 0.012)

	# Highlight the exact target under the pointer; dim invalid targets.
	var guard_idx: int = first_guard_index(enemy_board)
	for child in enemy_board_area.get_children():
		if not (child is CardView):
			continue
		var is_valid: bool = (guard_idx < 0 or child.card_index == guard_idx) \
			and child.card_index >= 0 and child.card_index < enemy_board.size() \
			and not _attack_target_protected(enemy_board[child.card_index])
		if not is_valid:
			child.modulate = Color(0.50, 0.50, 0.50)
		else:
			var hovered: bool = Rect2(child.global_position, child.size * child.scale).grow(8.0).has_point(global_pos)
			child.modulate = Color(1.55, 1.25, 0.55) if hovered else Color(1.12, 1.12, 1.12)
	if is_instance_valid(enemy_leader):
		if guard_idx >= 0 or not _journey_can_target_leader(player_board[card_index]) or _s_has(false, "s_stillness", 25):
			enemy_leader.modulate = Color(0.50, 0.50, 0.50)
		else:
			var lhov: bool = Rect2(enemy_leader.global_position, enemy_leader.size).has_point(global_pos)
			enemy_leader.modulate = Color(1.55, 0.65, 0.65) if lhov else Color(1.0, 1.0, 1.0)

func _clear_attack_drag() -> void:
	attack_drag_attacker_idx = -1
	if is_instance_valid(attack_drag_line):
		attack_drag_line.visible = false
		attack_drag_line.clear_points()
	# Restore all enemy card and leader modulates.
	for child in enemy_board_area.get_children():
		if child is CardView:
			child.modulate = Color.WHITE
	if is_instance_valid(enemy_leader):
		enemy_leader.modulate = Color.WHITE

func _on_card_drag_action(card_index: int, context: String, release_global: Vector2) -> void:
	close_card_details()
	_clear_attack_drag()
	if busy or game_over or not player_turn_active:
		return
	if context == "hand":
		if is_instance_valid(player_board_area) and player_board_area.get_global_rect().has_point(release_global):
			play_card(card_index)
			return
		# Dropped back onto another card still in hand: reorder instead of
		# playing it (mirrors the old "drag onto another card" convention).
		if is_instance_valid(player_hand_area):
			for child in player_hand_area.get_children():
				if child is CardView and child.card_index != card_index and child.get_global_rect().has_point(release_global):
					reorder_hand_card(card_index, child.card_index)
					return
		return
	elif context == "player_board":
		if card_index < 0 or card_index >= player_board.size():
			return
		if bool(player_board[card_index].get("is_amulet", false)):
			safe_set_text(status_label, "Recovery Skills cannot attack.")
			return
		if not bool(player_board[card_index].get("can_attack", false)):
			safe_set_text(status_label, "%s is resting." % str(player_board[card_index].get("name", "That follower")))
			return
		# ── Target resolution ────────────────────────────────────────────────────
		# release_global is in canvas coordinates. card_view.gd touch path now
		# uses get_global_mouse_position() (canvas coords) so mouse and touch are
		# consistent with Control.get_global_rect() / global_position.
		# Step 1: enemy follower directly under the release point.
		# Use visual rect (size * scale) so the hit zone matches what's drawn.
		for child in enemy_board_area.get_children():
			if not (child is CardView):
				continue
			var vis: Rect2 = Rect2(child.global_position, child.size * child.scale).grow(12.0)
			if vis.has_point(release_global):
				print("[ATTACK RELEASE] pointer=%s type=follower id=%s node=%s" % [
					release_global, child.data.get("id", "?"), child.get_path()])
				_drag_attack_pending = true
				selected_attacker = card_index
				card_clicked(child.card_index, false)
				_drag_attack_pending = false
				return
		# Step 2: enemy leader — exact rect, no grow, so it never bleeds into
		# the follower zone above it.
		if is_instance_valid(enemy_leader):
			var lr: Rect2 = Rect2(enemy_leader.global_position, enemy_leader.size)
			if lr.has_point(release_global):
				print("[ATTACK RELEASE] pointer=%s type=leader" % release_global)
				_drag_attack_pending = true
				selected_attacker = card_index
				leader_clicked(false)
				_drag_attack_pending = false
				return
		# Step 3: no valid target — cancel without attacking anything.
		print("[ATTACK RELEASE] pointer=%s cancelled=true" % release_global)
		safe_set_text(status_label, "Drag onto an enemy follower or the enemy leader to attack.")

func rebuild_enemy_hand() -> void:
	clear_children(enemy_hand_area)
	var count: int = enemy_hand.size()
	var card_scale: float = 0.34
	var width: float = 142.0 * card_scale
	var spacing: float = minf(46.0, (enemy_hand_area.size.x - width) / float(maxi(1, count - 1)))
	var total: float = width + spacing * float(maxi(0, count - 1))
	var start_x: float = (enemy_hand_area.size.x - total) * 0.5
	for i in range(count):
		var view := CardView.new()
		view.setup({}, i, true, true, enemy_class)
		view.pivot_offset = Vector2.ZERO
		view.scale = Vector2(card_scale, card_scale)
		view.base_scale = view.scale
		view.position = Vector2(start_x + i * spacing, 0)
		view.base_position = view.position
		view.rotation = 0.0
		enemy_hand_area.add_child(view)


func rebuild_board(area: Control, board: Array, player_side: bool, animate_new: bool, new_index: int) -> void:
	if not is_instance_valid(area):
		return
	clear_children(area)
	var gap: float = 18.0
	var available_width: float = maxf(1.0, area.size.x - 12.0)
	var slots: int = maxi(5, follower_count(board))
	var width_scale: float = (available_width - float(slots - 1) * gap) / (float(slots) * 142.0)
	var scale_limit: float = 0.75 if is_mobile_device() else 0.72
	var visual_scale: float = minf(scale_limit, minf(width_scale, (area.size.y - 6.0) / 186.0))
	var card_w: float = 142.0 * visual_scale
	var start_x: float = (area.size.x - (float(slots) * card_w + float(slots - 1) * gap)) * 0.5
	for j in range(follower_count(board), slots):
		var empty := _phase3_panel(area, Vector2(start_x + j * (card_w + gap), 0), Vector2(card_w, 186 * visual_scale), Color(0.025, 0.022, 0.018, 0.10), class_accent_color(selected_class if player_side else enemy_class))
		var marker := StyleBoxFlat.new()
		marker.bg_color = Color(0.02, 0.02, 0.02, 0.10)
		marker.border_color = Color(class_accent_color(selected_class if player_side else enemy_class), 0.42)
		marker.set_border_width_all(1)
		marker.set_corner_radius_all(12)
		empty.add_theme_stylebox_override("panel", marker)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var visual_index: int = 0
	for i in range(board.size()):
		var entry: Dictionary = board[i]
		if bool(entry.get("is_amulet", false)):
			continue
		var slot_x: float = start_x + visual_index * (card_w + gap)
		visual_index += 1
		if not bool(entry.get("is_amulet", false)):
			var view := CardView.new()
			var inspect_card: Dictionary = entry.duplicate(true)
			inspect_card["_ui_context"] = "player_board" if player_side else "enemy_board"
			inspect_card["_ui_index"] = i
			view.setup(inspect_card, i, false, false)
			view.pivot_offset = Vector2.ZERO
			var follower_scale: float = visual_scale
			view.scale = Vector2(follower_scale, follower_scale)
			view.base_scale = view.scale
			view.position = Vector2(slot_x, 0)
			view.base_position = view.position
			view.base_z_index = 10 + i
			view.visible = true
			view.modulate = Color.WHITE
			view.z_index = 10 + i
			view.mouse_filter = Control.MOUSE_FILTER_STOP
			view.card_chosen.connect(func(idx: int): card_clicked(idx, player_side))
			if player_side:
				view.drag_action_requested.connect(_on_card_drag_action)
				view.drag_position_updated.connect(_on_attack_drag_update)
			view.inspect_requested.connect(show_card_details)
			area.add_child(view)
			view.enable_card_interactions(false, true)
			_tactical_decorate(view, entry, player_side)
			if player_side and i == selected_attacker:
				view.set_selected(true)
			if animate_new and i == new_index:
				view.summon_animation()
				var summon_center := view.get_global_transform() * (view.size * 0.5)
				var summon_tier := _rarity_tier_int(str(entry.get("rarity", "Bronze")))
				var summon_color := class_accent_color(str(entry.get("faction", "")))
				_jd_energy_burst(summon_center + Vector2(0, 38), summon_color, summon_tier, 0.18)

## Builds a card-slot–sized Panel for an amulet on the board.
## Sized to 142×186 (same as CardView) so it takes a full board slot.
func _make_board_amulet_slot(am: Dictionary, board_index: int, player_side: bool) -> Control:
	var accent := class_accent_color(str(am.get("faction", am.get("class", ""))))
	var slot := Panel.new()
	slot.custom_minimum_size = Vector2(142, 186)
	slot.size = Vector2(142, 186)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.11, 0.97)
	st.border_color = accent
	st.set_border_width_all(3)
	st.set_corner_radius_all(11)
	st.shadow_color = Color(accent.r * 0.6, accent.g * 0.6, accent.b * 0.6, 0.65)
	st.shadow_size = 10
	slot.add_theme_stylebox_override("panel", st)

	# Soft radial glow behind the art
	var glow_tex := _make_radial_glow_tex(accent, 142, 110)
	if glow_tex:
		var glow := TextureRect.new()
		glow.texture = glow_tex
		glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glow.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		glow.size = Vector2(142, 110); glow.position = Vector2(0, 0)
		glow.modulate.a = 0.38; glow.z_index = 0
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(glow)

	# Art — clipped to the top three-quarters of the slot
	var art_clip := Panel.new()
	art_clip.position = Vector2(8, 8); art_clip.size = Vector2(126, 104)
	art_clip.clip_contents = true; art_clip.z_index = 1
	art_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ac_st := StyleBoxFlat.new()
	ac_st.bg_color = Color(0.02, 0.03, 0.06)
	ac_st.set_corner_radius_all(7)
	art_clip.add_theme_stylebox_override("panel", ac_st)
	slot.add_child(art_clip)

	var art := TextureRect.new()
	art.texture = CardArt.resolve(am)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.size = Vector2(126, 104); art.position = Vector2.ZERO
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_clip.add_child(art)

	# Left accent stripe
	var stripe := ColorRect.new()
	stripe.color = accent; stripe.position = Vector2(0, 0); stripe.size = Vector2(3, 186)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(stripe)

	# Name
	var name_lbl := Label.new()
	name_lbl.text = str(am.get("name", "Amulet"))
	name_lbl.position = Vector2(6, 113); name_lbl.size = Vector2(130, 30)
	name_lbl.clip_text = true
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.max_lines_visible = 2
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.add_theme_font_size_override("font_size", 10 if name_lbl.text.length() > 22 else 11)
	name_lbl.add_theme_color_override("font_color", Color(0.96, 0.96, 1.0))
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(name_lbl)

	# AMULET tag in accent colour
	var tag := Label.new()
	tag.text = "COUNTDOWN: %d" % int(am.get("quiet_countdown", 2)) if str(am.get("ability", "")) == "s_amulet_boundary" else "✦  AMULET  ✦"
	tag.position = Vector2(6, 143); tag.size = Vector2(130, 12)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_size_override("font_size", ui_font(8))
	tag.add_theme_color_override("font_color", accent.lightened(0.25))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(tag)

	# Progress dots (progress-tracking amulets) or brief effect text
	var ability := str(am.get("ability", ""))
	var is_progress := ability in ["daily_progress", "standing_ground", "second_chances"]
	if is_progress:
		var prog_now: int = player_progress_counters if player_side else enemy_progress_counters
		var prog_phase2 := (player_life_rebuilt if player_side else enemy_life_rebuilt) or \
						   (player_courage_recovery_evolved if player_side else enemy_courage_recovery_evolved) or \
						   (player_hope_recovery_evolved if player_side else enemy_hope_recovery_evolved)
		var dot_row := HBoxContainer.new()
		dot_row.position = Vector2(6, 160); dot_row.size = Vector2(130, 16)
		dot_row.alignment = BoxContainer.ALIGNMENT_CENTER
		dot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(dot_row)
		for d in range(6):
			var dot := Label.new()
			dot.text = "●" if d < prog_now else "○"
			dot.add_theme_font_size_override("font_size", ui_font(10))
			var dc: Color
			if d < prog_now:
				dc = Color(0.50, 0.95, 1.0) if d >= 3 else Color(1.0, 0.84, 0.28)
			else:
				dc = Color(0.42, 0.46, 0.52)
			dot.add_theme_color_override("font_color", dc)
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if d == 2:
				var msep := Label.new(); msep.text = " ★ "
				msep.add_theme_font_size_override("font_size", ui_font(9))
				msep.add_theme_color_override("font_color", Color(0.78, 0.62, 0.28))
				msep.mouse_filter = Control.MOUSE_FILTER_IGNORE
				dot_row.add_child(dot); dot_row.add_child(msep); continue
			dot_row.add_child(dot)
	else:
		var eff := str(am.get("display_text", am.get("text", "")))
		if eff.begins_with("Amulet —"): eff = eff.substr(9).strip_edges()
		var eff_lbl := Label.new()
		eff_lbl.text = "Inspect ability"; eff_lbl.position = Vector2(6, 158); eff_lbl.size = Vector2(130, 20)
		eff_lbl.add_theme_font_size_override("font_size", ui_font(8))
		eff_lbl.add_theme_color_override("font_color", Color(0.70, 0.75, 0.85))
		eff_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		eff_lbl.max_lines_visible = 2
		eff_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(eff_lbl)

	var inspect := Button.new()
	inspect.text = "i"
	inspect.tooltip_text = "Inspect full amulet ability"
	inspect.position = Vector2(111, 42)
	inspect.size = Vector2(22, 22)
	inspect.z_index = 3
	inspect.focus_mode = Control.FOCUS_NONE
	inspect.pressed.connect(func(): show_card_details(am.duplicate(true)))
	slot.add_child(inspect)
	# Tap to reveal full tooltip
	slot.gui_input.connect(func(ev: InputEvent):
		var pressed := false
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			pressed = (ev as InputEventMouseButton).pressed
		elif ev is InputEventScreenTouch:
			pressed = (ev as InputEventScreenTouch).pressed
		if pressed:
			show_card_details(am.duplicate(true))
	)
	return slot

func rebuild_amulet_row(area: Control, board: Array, player_side: bool) -> void:
	if not is_instance_valid(area):
		return
	clear_children(area)
	_phase3_label(area, "YOUR AMULETS" if player_side else "ENEMY AMULETS", Vector2(5, 0), Vector2(136, 38), 11, Color("e9d6a3"))
	var indices: Array[int] = []
	for i in range(board.size()):
		if bool(board[i].get("is_amulet", false)):
			indices.append(i)
	var count: int = maxi(5, indices.size())
	var width: float = minf(120.0, 630.0 / float(count) - 4.0)
	for j in range(count):
		var pos := Vector2(148 + j * (width + 4), 2)
		if j >= indices.size():
			_phase3_label(area, "◇", pos, Vector2(width, 34), 18, Color(0.90, 0.78, 0.53, 0.52))
			continue
		var tile := _phase3_panel(area, pos, Vector2(width, 34), Color(0.07, 0.055, 0.035, 0.78), Color("b69a62"))
		var am: Dictionary = board[indices[j]]
		tile.mouse_filter = Control.MOUSE_FILTER_PASS
		var button := Button.new()
		button.position = Vector2.ZERO
		button.size = tile.size
		button.tooltip_text = str(am.get("name", "Amulet"))
		button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		button.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
		button.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
		tile.add_child(button)
		var art := TextureRect.new()
		art.texture = CardArt.resolve(am)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.position = Vector2(3, 3)
		art.size = Vector2(minf(40, width * 0.35), 28)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(art)
		tile.clip_contents = true
		button.clip_contents = true
		var label := Label.new()
		label.clip_text = true
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.max_lines_visible = 2
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 10)
		label.add_theme_color_override("font_color", Color.WHITE)
		label.text = str(am.get("name", "Amulet"))
		button.add_child(label)
		label.position = Vector2(art.size.x + 6, 3)
		label.size = Vector2(maxf(1, width - art.size.x - 12), 28)
		button.pressed.connect(func(): show_card_details(am.duplicate(true)))

func build_emote_buttons() -> void:
	var emotes := [
		{"label": "HI",  "cat": "emote_hello"},
		{"label": "THX", "cat": "emote_thanks"},
		{"label": "GG",  "cat": "emote_nice"},
		{"label": "!!",  "cat": "emote_taunt"},
		{"label": "...", "cat": "emote_thinking"},
	]
	var tooltips := ["Say hello", "Say thanks", "Good game", "Challenge", "Thinking"]
	if selected_class == "Serenity":
		emotes[4]["label"] = "?!"
		tooltips[4] = "Surprise"
		emotes.append({"label": "SRY", "cat": "emote_apology"})
		tooltips.append("Apologize")
	var strip := Panel.new()
	strip.position = Vector2(1028, 670)
	strip.size     = Vector2(242, 36)
	strip.z_index  = 250
	var ss := StyleBoxFlat.new()
	ss.bg_color = Color("14171c")
	ss.border_color = Color("776344")
	ss.set_border_width_all(1)
	ss.set_corner_radius_all(10)
	strip.add_theme_stylebox_override("panel", ss)
	add_child(strip)

	var btn_w := (strip.size.x - 10.0 - 4.0 * (emotes.size() - 1)) / float(emotes.size())
	var btn_h := 26.0
	var pad_x := 5.0
	var pad_y := 5.0
	for i in range(emotes.size()):
		var edata: Dictionary = emotes[i]
		var btn := Button.new()
		btn.text = str(edata["label"])
		btn.tooltip_text = str(tooltips[i])
		btn.position = Vector2(pad_x + i * (btn_w + 4.0), pad_y)
		btn.size = Vector2(btn_w, btn_h)
		btn.z_index = 251
		btn.add_theme_font_size_override("font_size", ui_font(11))
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color("222329")
		bs.border_color = Color("776344")
		bs.set_border_width_all(1)
		bs.set_corner_radius_all(7)
		var bs_hover := bs.duplicate() as StyleBoxFlat
		bs_hover.bg_color = Color("393025")
		var bs_pressed := bs.duplicate() as StyleBoxFlat
		bs_pressed.bg_color = Color("594323")
		btn.add_theme_stylebox_override("normal",  bs)
		btn.add_theme_stylebox_override("hover",   bs_hover)
		btn.add_theme_stylebox_override("pressed", bs_pressed)
		btn.add_theme_color_override("font_color", Color(0.82, 0.92, 1.0))
		var cat: String = str(edata["cat"])
		btn.pressed.connect(func():
			play_battle_bark(player_leader, selected_class, cat, true, true))
		strip.add_child(btn)

func _show_amulet_tooltip(anchor: Control, amulet_name: String, effect: String, accent: Color) -> void:
	# Dismiss any previous tooltip immediately; second tap on same amulet dismisses.
	if is_instance_valid(_active_amulet_tooltip):
		_active_amulet_tooltip.queue_free()
		_active_amulet_tooltip = null
		return
	var tip := Panel.new()
	tip.z_index = 2200
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ts := StyleBoxFlat.new()
	ts.bg_color     = Color(0.03, 0.06, 0.12, 0.97)
	ts.border_color = accent
	ts.set_border_width_all(2)
	ts.set_corner_radius_all(12)
	ts.shadow_color = Color(0, 0, 0, 0.70)
	ts.shadow_size  = 10
	tip.add_theme_stylebox_override("panel", ts)
	var gp := anchor.global_position
	var tip_w := 260.0
	var tip_h := 88.0
	tip.size = Vector2(tip_w, tip_h)
	# Appear above the amulet; clamp so it doesn't go off-screen top
	var tip_x := clampf(gp.x - 46.0, 4.0, 1280.0 - tip_w - 4.0)
	var tip_y := clampf(gp.y - tip_h - 8.0, 4.0, 720.0 - tip_h - 4.0)
	tip.position = Vector2(tip_x, tip_y)
	add_child(tip)
	var n_lbl := Label.new()
	n_lbl.text = amulet_name
	n_lbl.position = Vector2(12, 8)
	n_lbl.size = Vector2(tip_w - 24, 22)
	n_lbl.add_theme_font_size_override("font_size", ui_font(14))
	n_lbl.add_theme_color_override("font_color", accent.lightened(0.3))
	n_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.add_child(n_lbl)
	var e_lbl := Label.new()
	e_lbl.text = effect
	e_lbl.position = Vector2(12, 32)
	e_lbl.size = Vector2(tip_w - 24, tip_h - 36)
	e_lbl.add_theme_font_size_override("font_size", ui_font(12))
	e_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.98))
	e_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	e_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip.add_child(e_lbl)
	_active_amulet_tooltip = tip
	# Fade in
	tip.modulate.a = 0.0
	var fade := create_tween()
	fade.tween_property(tip, "modulate:a", 1.0, 0.18)
	# Auto-dismiss after 4 s
	await get_tree().create_timer(4.0).timeout
	if is_instance_valid(tip):
		tip.queue_free()
	if _active_amulet_tooltip == tip:
		_active_amulet_tooltip = null

func clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()

func svg_texture(svg: String) -> Texture2D:
	var image := Image.new(); image.load_svg_from_string(svg, 1.0); return ImageTexture.create_from_image(image)

func _battlefield_texture_for_class(cls: String) -> Texture2D:
	var path := "res://assets/ui/battlefield_%s.png" % cls.to_lower()
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return load("res://assets/ui/battlefield.png") as Texture2D

func refresh_battlefield_theme() -> void:
	# Swap the battlefield background to match the player's class.
	if is_instance_valid(battlefield_background):
		battlefield_background.texture = _battlefield_texture_for_class(selected_class)
	# Strengthen the class shade and apply the per-class atmosphere overlay.
	var ac := class_accent_color(selected_class)
	if is_instance_valid(_battle_class_shade):
		_battle_class_shade.color = Color(ac.r * 0.16, ac.g * 0.16, ac.b * 0.22, 0.38)
	if is_instance_valid(_battle_atmosphere):
		var svg  := _class_atmosphere_svg(selected_class)
		var img  := Image.new()
		if img.load_svg_from_buffer(svg.to_utf8_buffer()) == OK:
			_battle_atmosphere.texture = ImageTexture.create_from_image(img)

## Per-class full-screen atmosphere overlay — sits between battlefield.png and
## the game UI. Vignette + class-coloured glow from below. Keeps the original
## background fully visible while giving each leader a distinct mood.
func _class_atmosphere_svg(cls: String) -> String:
	match cls:
		"Hope":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'>
<defs>
<radialGradient id='v' cx='50%' cy='50%' r='72%'><stop stop-color='#000' stop-opacity='0'/><stop offset='1' stop-color='#0a0010' stop-opacity='.55'/></radialGradient>
<radialGradient id='g' cx='50%' cy='100%' r='65%'><stop stop-color='#7b36d4' stop-opacity='.24'/><stop offset='1' stop-color='#2a0f4e' stop-opacity='0'/></radialGradient>
</defs>
<rect width='1280' height='720' fill='url(#v)'/><rect width='1280' height='720' fill='url(#g)'/>
<ellipse cx='640' cy='720' rx='500' ry='190' fill='#6b28c4' opacity='.16'/>
</svg>"""
		"Courage":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'>
<defs>
<radialGradient id='v' cx='50%' cy='50%' r='72%'><stop stop-color='#000' stop-opacity='0'/><stop offset='1' stop-color='#0f0000' stop-opacity='.60'/></radialGradient>
<radialGradient id='g' cx='50%' cy='100%' r='58%'><stop stop-color='#c42a12' stop-opacity='.22'/><stop offset='1' stop-color='#3d0a08' stop-opacity='0'/></radialGradient>
</defs>
<rect width='1280' height='720' fill='url(#v)'/><rect width='1280' height='720' fill='url(#g)'/>
<ellipse cx='640' cy='720' rx='420' ry='150' fill='#e03010' opacity='.14'/>
</svg>"""
		"Serenity":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'>
<defs>
<radialGradient id='v' cx='50%' cy='50%' r='72%'><stop stop-color='#000' stop-opacity='0'/><stop offset='1' stop-color='#000d12' stop-opacity='.52'/></radialGradient>
<radialGradient id='g' cx='50%' cy='58%' r='62%'><stop stop-color='#1ab5cc' stop-opacity='.14'/><stop offset='1' stop-color='#073040' stop-opacity='0'/></radialGradient>
</defs>
<rect width='1280' height='720' fill='url(#v)'/><rect width='1280' height='720' fill='url(#g)'/>
<ellipse cx='640' cy='500' rx='540' ry='210' fill='#0a4558' opacity='.20'/>
</svg>"""
		"Purpose":
			return """<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'>
<defs>
<radialGradient id='v' cx='50%' cy='50%' r='72%'><stop stop-color='#000' stop-opacity='0'/><stop offset='1' stop-color='#080400' stop-opacity='.56'/></radialGradient>
<radialGradient id='g' cx='50%' cy='62%' r='58%'><stop stop-color='#c47a12' stop-opacity='.17'/><stop offset='1' stop-color='#2e1c04' stop-opacity='0'/></radialGradient>
</defs>
<rect width='1280' height='720' fill='url(#v)'/><rect width='1280' height='720' fill='url(#g)'/>
<rect x='0' y='0' width='1280' height='720' fill='none' stroke='#f0c44a' stroke-width='8' opacity='.07'/>
</svg>"""
		_:
			return """<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'>
<defs><radialGradient id='v' cx='50%' cy='50%' r='72%'><stop stop-color='#000' stop-opacity='0'/><stop offset='1' stop-color='#000' stop-opacity='.45'/></radialGradient></defs>
<rect width='1280' height='720' fill='url(#v)'/>
</svg>"""

func battlefield_svg() -> String:
	# Strongly differentiated host arenas. The active player's selected deck class
	# controls the visual identity, and refresh_battlefield_theme() reapplies it
	# after battle setup is loaded.
	var sky_top := "#17354e"
	var sky_mid := "#0b2031"
	var floor_a := "#102d37"
	var floor_b := "#061720"
	var accent := "#75d1d5"
	var glow := "#f7e7a6"
	var scenery := ""
	var class_title := selected_class.to_upper()
	match selected_class:
		"Hope":
			sky_top = "#523566"; sky_mid = "#d67a4d"; floor_a = "#45243e"; floor_b = "#160d1c"; accent = "#ffd36f"; glow = "#fff1ad"
			scenery = "<circle cx='1040' cy='135' r='82' fill='#ffe49a' opacity='.55'/><path d='M0 320 Q170 245 330 315 T650 310 T980 315 T1280 295 V430 H0 Z' fill='#40203d' opacity='.82'/><rect x='525' y='185' width='230' height='125' rx='12' fill='#f6d49a' opacity='.18'/><text x='640' y='260' text-anchor='middle' fill='#ffe7a4' opacity='.72' font-size='46' font-family='sans-serif' font-weight='bold'>HOPE</text><path d='M570 310 V210 M710 310 V210' stroke='#ffd77b' stroke-width='9' opacity='.30'/>"
		"Purpose":
			sky_top = "#0d3459"; sky_mid = "#147c96"; floor_a = "#123b4b"; floor_b = "#06191e"; accent = "#f0ba45"; glow = "#d8f4ff"
			scenery = "<path d='M0 315 L155 225 L300 315 L460 190 L620 315 L790 210 L950 315 L1120 225 L1280 315 V430 H0 Z' fill='#0a2938' opacity='.86'/><path d='M115 295 V155 H130 V295 M130 165 H305 M285 165 V295' stroke='#f0c25c' stroke-width='10' opacity='.34'/><path d='M985 295 V150 H1000 V295 M1000 160 H1180 M1160 160 V295' stroke='#f0c25c' stroke-width='10' opacity='.34'/><circle cx='640' cy='155' r='58' fill='#d8f4ff' opacity='.13'/><path d='M610 155 H670 M640 125 V185' stroke='#f0ba45' stroke-width='8' opacity='.42'/>"
		"Serenity":
			sky_top = "#0e445d"; sky_mid = "#24a4a1"; floor_a = "#123e49"; floor_b = "#061a21"; accent = "#72eee6"; glow = "#e6ffff"
			scenery = "<circle cx='965' cy='128' r='72' fill='#eaffff' opacity='.40'/><path d='M0 280 L150 145 L300 280 L470 120 L650 285 L830 140 L1010 280 L1160 165 L1280 280 V360 H0 Z' fill='#123a4a' opacity='.78'/><path d='M0 315 Q180 275 360 315 T720 315 T1080 315 T1440 315 V430 H0 Z' fill='#75e7eb' opacity='.18'/><path d='M0 345 Q210 320 420 345 T840 345 T1260 345' fill='none' stroke='#b8ffff' stroke-width='5' opacity='.28'/><circle cx='640' cy='245' r='46' fill='none' stroke='#8bf3ed' stroke-width='6' opacity='.30'/><path d='M595 245 Q640 190 685 245 Q640 300 595 245' fill='#8bf3ed' opacity='.13'/>"
		"Courage":
			sky_top = "#4d1725"; sky_mid = "#ce4d32"; floor_a = "#49212a"; floor_b = "#180b10"; accent = "#ff633d"; glow = "#ffd4a1"
			scenery = "<path d='M0 300 L175 120 L315 300 L485 80 L650 300 L805 105 L975 300 L1130 135 L1280 300 V430 H0 Z' fill='#251018' opacity='.92'/><path d='M905 55 L835 175 L920 145 L855 275' fill='none' stroke='#fff0c4' stroke-width='13' opacity='.72'/><path d='M235 275 L640 170 L1045 275' fill='none' stroke='#ff754e' stroke-width='10' opacity='.22'/><path d='M575 305 L640 195 L705 305' fill='#ff6d42' opacity='.18'/><circle cx='640' cy='180' r='65' fill='#ff9a56' opacity='.16'/>"
	return """<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'>
    <defs>
      <linearGradient id='sky' x2='0' y2='1'><stop stop-color='%s'/><stop offset='.58' stop-color='%s'/><stop offset='1' stop-color='#040911'/></linearGradient>
      <radialGradient id='sun'><stop stop-color='%s' stop-opacity='.72'/><stop offset='1' stop-color='%s' stop-opacity='0'/></radialGradient>
      <radialGradient id='arena'><stop stop-color='%s'/><stop offset='.70' stop-color='%s'/><stop offset='1' stop-color='%s'/></radialGradient>
      <filter id='glow'><feGaussianBlur stdDeviation='11'/></filter>
    </defs>
    <rect width='1280' height='720' fill='url(#sky)'/>
    <circle cx='640' cy='125' r='190' fill='url(#sun)'/>
    %s
    <ellipse cx='640' cy='400' rx='520' ry='222' fill='%s' opacity='.16' filter='url(#glow)'/>
    <ellipse cx='640' cy='400' rx='490' ry='198' fill='url(#arena)' stroke='%s' stroke-opacity='.92' stroke-width='6'/>
    <ellipse cx='640' cy='400' rx='430' ry='151' fill='none' stroke='%s' stroke-opacity='.38' stroke-width='3'/>
    <path d='M225 315 H1055 M225 490 H1055' stroke='%s' stroke-opacity='.48' stroke-width='4'/>
    <circle cx='640' cy='403' r='82' fill='none' stroke='%s' stroke-opacity='.34' stroke-width='12'/>
    <circle cx='640' cy='403' r='48' fill='none' stroke='%s' stroke-opacity='.32' stroke-width='4'/>
    <path d='M640 366 L672 422 L608 422 Z' fill='none' stroke='%s' stroke-opacity='.30' stroke-width='3' stroke-linejoin='round'/>
    <text x='640' y='690' text-anchor='middle' fill='%s' opacity='.34' font-size='16' font-family='sans-serif' font-weight='bold' letter-spacing='4'>ONE DAY AT A TIME</text>
    <text x='640' y='710' text-anchor='middle' fill='%s' opacity='.22' font-size='16' font-family='sans-serif' font-weight='bold'>%s ARENA</text>
	</svg>""" % [sky_top, sky_mid, glow, glow, floor_a, floor_a, floor_b, scenery, accent, accent, glow, accent, glow, accent, glow, accent, accent, class_title]

# Cinematic decorative underlay: no input interception or game state.
func _cinematic_arena_trim() -> void:
	# Soft edge scrims, not opaque portrait and hand boxes.
	var trim := TextureRect.new()
	trim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	trim.stretch_mode = TextureRect.STRETCH_SCALE
	trim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var svg := """<svg xmlns='http://www.w3.org/2000/svg' width='1280' height='720'><defs><linearGradient id='l'><stop stop-color='#080604' stop-opacity='.78'/><stop offset='1' stop-color='#080604' stop-opacity='0'/></linearGradient><linearGradient id='r'><stop stop-color='#080604' stop-opacity='0'/><stop offset='1' stop-color='#080604' stop-opacity='.82'/></linearGradient><linearGradient id='b' x2='0' y2='1'><stop stop-color='#080604' stop-opacity='0'/><stop offset='1' stop-color='#080604' stop-opacity='.75'/></linearGradient></defs><rect width='250' height='720' fill='url(#l)'/><rect x='1030' width='250' height='720' fill='url(#r)'/><rect y='530' width='1280' height='190' fill='url(#b)'/></svg>"""
	var img := Image.new()
	if img.load_svg_from_string(svg) == OK:
		trim.texture = ImageTexture.create_from_image(img)
		add_child(trim)
		display_layout.cover(trim)
	else:
		trim.free()

func _cinematic_button_style(button: Button) -> void:
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("102b4a") if state == "normal" else Color("21496c")
		if state == "disabled":
			style.bg_color = Color("202731")
		style.border_color = Color("d9b66c") if state != "disabled" else Color("71664f")
		style.set_border_width_all(2)
		style.set_corner_radius_all(8)
		style.shadow_color = Color(0.0, 0.0, 0.0, 0.7)
		style.shadow_size = 5
		button.add_theme_stylebox_override(state, _dawn_action_style(style.bg_color, style.border_color))
	button.add_theme_color_override("font_color", Color("fff0c5"))

func _phase3_panel(parent: Control, pos: Vector2, dimensions: Vector2, bg: Color, edge: Color) -> Panel:
	var panel := Panel.new()
	panel.position = pos
	panel.size = dimensions
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = edge
	style.set_border_width_all(2)
	style.set_corner_radius_all(9)
	panel.add_theme_stylebox_override("panel", _v08_metal_style(bg, edge))
	parent.add_child(panel)
	return panel

func _phase3_label(parent: Control, value: String, pos: Vector2, dimensions: Vector2, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.position = pos
	label.size = dimensions
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", ui_font(font_size))
	label.add_theme_color_override("font_color", tint)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

# V08: cached, scalable engraved metal texture; no external assets required.
var _v08_frame_cache: Dictionary = {}
func _v08_metal_style(bg: Color, edge: Color) -> StyleBoxTexture:
	var key := bg.to_html() + edge.to_html()
	if not _v08_frame_cache.has(key):
		var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">
		<defs><linearGradient id="gold" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#795023"/><stop offset=".23" stop-color="#f3cf80"/><stop offset=".48" stop-color="#a87936"/><stop offset=".72" stop-color="#e4b969"/><stop offset="1" stop-color="#61401e"/></linearGradient><linearGradient id="navy" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#%s"/><stop offset=".48" stop-color="#%s"/><stop offset="1" stop-color="#080604"/></linearGradient></defs>
		<rect x="1" y="1" width="94" height="94" rx="6" fill="url(#navy)" fill-opacity="%s" stroke="#392919" stroke-width="1.5"/>
		<rect x="2.5" y="2.5" width="91" height="91" rx="5" fill="none" stroke="url(#gold)" stroke-width="1.6"/>
		<rect x="5.5" y="5.5" width="85" height="85" rx="3" fill="none" stroke="#%s" stroke-opacity=".48" stroke-width=".7"/>
		<g fill="none" stroke="#e3b86c" stroke-width=".65" opacity=".9"><path d="M5 13Q5 5 13 5M7 12Q12 12 12 7M83 5Q91 5 91 13M84 7Q84 12 89 12M5 83Q5 91 13 91M7 84Q12 84 12 89M83 91Q91 91 91 83M84 89Q84 84 89 84"/></g>
		</svg>""" % [bg.lightened(0.10).to_html(false), bg.to_html(false), str(bg.a), edge.to_html(false)]
		var image := Image.new()
		image.load_svg_from_string(svg)
		_v08_frame_cache[key] = ImageTexture.create_from_image(image)
	var style := StyleBoxTexture.new()
	style.texture = _v08_frame_cache[key] as Texture2D
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, 14.0)
		style.set_content_margin(side, 0.0)
	return style

func _dawn_action_style(bg: Color, edge: Color) -> StyleBoxTexture:
	var key := "action" + bg.to_html() + edge.to_html()
	if not _v08_frame_cache.has(key):
		var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="120" height="48"><defs><linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#%s"/><stop offset=".52" stop-color="#%s"/><stop offset="1" stop-color="#080f1d"/></linearGradient><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#f4d58e"/><stop offset=".5" stop-color="#%s"/><stop offset="1" stop-color="#795023"/></linearGradient></defs><rect x="1" y="1" width="118" height="46" rx="7" fill="url(#b)" stroke="url(#g)" stroke-width="2"/><rect x="5" y="5" width="110" height="38" rx="4" fill="none" stroke="#%s" stroke-opacity=".55"/><path d="M8 24l4 -4 4 4 -4 4zM104 24l4 -4 4 4 -4 4z" fill="#%s"/></svg>""" % [bg.lightened(0.16).to_html(false), bg.to_html(false), edge.to_html(false), edge.to_html(false), edge.to_html(false)]
		var image := Image.new()
		image.load_svg_from_string(svg)
		_v08_frame_cache[key] = ImageTexture.create_from_image(image)
	var style := StyleBoxTexture.new()
	style.texture = _v08_frame_cache[key] as Texture2D
	for side in [SIDE_LEFT, SIDE_RIGHT]:
		style.set_texture_margin(side, 18.0)
	for side in [SIDE_TOP, SIDE_BOTTOM]:
		style.set_texture_margin(side, 8.0)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 0.0)
	return style


func _wf_starter_card(id: String) -> Dictionary:
	var spec: Array = preload("res://wf_starter_recipes.gd").META.get(id.to_upper(), [])
	if spec.is_empty():
		return {}
	var pool: Array = build_universal_cards() if spec[1] == "Universal" else build_class_cards(str(spec[1]))
	for cd in pool:
		if str(cd.get("id", "")).to_upper() == id.to_upper():
			return cd.duplicate(true)
	for cd in pool:
		if str(cd.get("name", "")) == spec[0] and not cd.has("id"):
			var result: Dictionary = cd.duplicate(true)
			result["id"] = id.to_upper()
			return result
	return {}

func _wf_balanced_starter(faction_name: String) -> Array:
	var recipe: Dictionary = preload("res://wf_starter_recipes.gd").RECIPES.get(faction_name, {}).duplicate()

	var deck: Array = []
	for id in recipe:
		var cd := _wf_starter_card(str(id))
		if cd.is_empty():
			push_warning("Starter card missing: " + str(id) + " — using emergency legal deck.")
			return _base_class_deck(faction_name)
		for i in range(int(recipe[id])):
			deck.append(cd.duplicate(true))
	if deck.size() != 40:
		push_warning("Starter recipe does not contain 40 cards; using emergency legal deck for " + faction_name)
		return _base_class_deck(faction_name)
	return deck


func _p_buff(unit: Dictionary, amount: int) -> void:
	if bool(unit.get("is_amulet", false)) or _wf_effect_immune(unit): return
	unit["attack"] = int(unit["attack"]) + amount
	unit["health"] = int(unit["health"]) + amount
	unit["max_health"] = int(unit["max_health"]) + amount

func _p_buff_other(unit: Dictionary, side: bool, amount: int) -> void:
	for ally in (player_board if side else enemy_board):
		if not is_same(ally, unit) and not bool(ally.get("is_amulet", false)) and not _wf_effect_immune(ally):
			_p_buff(ally, amount)
			break

func _p_follower(unit: Dictionary) -> bool:
	return not bool(unit.get("is_spell", false)) and not bool(unit.get("is_amulet", false))

func _p_reduce(hand: Array, amount: int, all_purpose: bool = false) -> void:
	var target: Dictionary = {}
	for held in hand:
		if not _p_follower(held): continue
		if all_purpose:
			if str(held.get("faction", "")) == "Purpose": held["cost"] = maxi(0, int(held["cost"]) - amount)
		elif target.is_empty() or int(held["cost"]) > int(target["cost"]): target = held
	if not target.is_empty(): target["cost"] = maxi(0, int(target["cost"]) - amount)

func _p_restore(side: bool, amount: int) -> void:
	if side: player_mana = mini(player_max_mana, player_mana + amount)
	else: enemy_mana = mini(enemy_max_mana, enemy_mana + amount)

func _p_has_legacy(unit: Dictionary) -> bool:
	return str(unit.get("ability", "")) in ["p_refund1", "p_guidance", "p_bridge", "p_lesson", "p_legacy_draw", "p_structured", "p_tomorrow", "p_legacy_ramp", "p_built", "p_finding", "p_discovered"] or str(unit.get("id", "")).to_upper() == "JD-126"

func _p_eternal(unit: Dictionary, progress: int) -> void:
	if str(unit.get("id", "")).to_upper() != "JD-129": return
	var discount := mini(4, progress)
	unit["cost"] = maxi(0, int(unit["cost"]) - maxi(0, discount - int(unit.get("p_discount", 0))))
	unit["p_discount"] = discount

func _p_play_cost(unit: Dictionary, side: bool) -> int:
	return _s_cost(unit, side, maxi(0, int(unit["cost"]) - ((player_p_next_discount if side else enemy_p_next_discount) if _p_follower(unit) else 0)))

func _p_consume_discount(unit: Dictionary, side: bool) -> void:
	if not _p_follower(unit): return
	if side: player_p_next_discount = 0
	else: enemy_p_next_discount = 0

func _p_start(side: bool) -> void:
	for unit in (player_board if side else enemy_board):
		if str(unit.get("ability", "")) == "p_follow" and not bool(unit.get("p_follow_done", false)):
			unit["p_follow_done"] = true
			_p_buff(unit, 2)
			draw_card(player_deck if side else enemy_deck, player_hand if side else enemy_hand)

func _p_arrival(unit: Dictionary, side: bool) -> void:
	var hand: Array = player_hand if side else enemy_hand
	var deck: Array = player_deck if side else enemy_deck
	var ability := str(unit.get("ability", ""))
	match ability:
		"p_apprentice":
			if (player_bonus_pp if side else enemy_bonus_pp) > 0: _p_buff(unit, 1)
		"p_guidance": _p_buff_other(unit, side, 1)
		"p_small":
			draw_card(deck, hand)
			_p_restore(side, 1)
		"p_written":
			draw_card(deck, hand)
			_p_reduce(hand, 1)
		"p_reduce1": _p_reduce(hand, 1)
		"p_reduce2": _p_reduce(hand, 2)
		"p_draw2", "p_clear", "p_planner":
			if ability == "p_planner": _architect_gain_max_pp(side, 1)
			for i in range(2): draw_card(deck, hand)
			if ability == "p_clear": _p_reduce(hand, 2)
		"p_structured": _p_reduce(hand, 1, true)
		"p_bridge", "p_finding", "p_tomorrow":
			_architect_gain_max_pp(side, 1)
			if ability == "p_finding": draw_card(deck, hand)
			if ability == "p_tomorrow":
				for ally in (player_board if side else enemy_board):
					if not is_same(ally, unit) and (_p_has_legacy(ally) or str(ally.get("ability", "")) in ["final_draw", "progress_power", "turning_point", "architect", "phoenix_rising"] or bool(ally.get("is_sponsee", false))):
						await _architect_activate_legacy(ally, side, true)
						break

func _p_spell(ability: String, side: bool) -> void:
	var hand: Array = player_hand if side else enemy_hand
	var deck: Array = player_deck if side else enemy_deck
	var relapse: Array = player_relapse if side else enemy_relapse
	match ability:
		"p_sacrifice":
			var pool: Array = deck if hand.is_empty() else hand
			if pool.is_empty(): return
			var lowest := 0
			for i in range(1, pool.size()):
				if int(pool[i]["cost"]) < int(pool[lowest]["cost"]): lowest = i
			var tied: Array = []
			for i in range(pool.size()):
				if int(pool[i]["cost"]) == int(pool[lowest]["cost"]): tied.append(i)
			lowest = int(tied.pick_random())
			relapse.append(pool.pop_at(lowest))
			_architect_gain_max_pp(side, 1)
		"p_invest":
			var before := hand.size()
			draw_card(deck, hand)
			if hand.size() > before: hand.back()["cost"] = maxi(0, int(hand.back()["cost"]) - 1)
		"p_step":
			var previous := (player_bonus_pp if side else enemy_bonus_pp) > 0
			if (player_p_step_count if side else enemy_p_step_count) < 2:
				if side: player_p_step_count += 1
				else: enemy_p_step_count += 1
				_architect_gain_max_pp(side, 1)
			draw_card(deck, hand)
			if previous: _p_restore(side, 2)
		"p_day":
			var returned := 0
			for i in range(relapse.size() - 1, -1, -1):
				if _p_follower(relapse[i]):
					var old: Dictionary = relapse.pop_at(i)
					var fresh := _wf_starter_card(str(old.get("id", "")))
					if fresh.is_empty(): fresh = _fresh_base_card(str(old.get("name", "")), str(old.get("faction", "")))
					deck.push_front(fresh if not fresh.is_empty() else old)
					returned += 1
					if returned >= 2: break
			for i in range(2): draw_card(deck, hand)
			if side: player_p_next_discount = 2
			else: enemy_p_next_discount = 2

# Serenity: cumulative successful control effects and leader modifiers.
var _s_player: Dictionary = {}
var _s_enemy: Dictionary = {}

func _s_state(side: bool) -> Dictionary:
	return _s_player if side else _s_enemy

func _s_count(side: bool) -> int:
	return int(_s_state(side).get("count", 0))

func _s_has(side: bool, ability: String, threshold: int = 0) -> bool:
	if _s_count(side) < threshold: return false
	for u in (player_board if side else enemy_board):
		if str(u.get("ability", "")) == ability: return true
	return false

func _s_targets(side: bool, limit: int = 99) -> Array:
	var result: Array = []
	for u in (enemy_board if side else player_board):
		if not bool(u.get("is_amulet", false)) and not _wf_effect_immune(u): result.append(u)
	result.sort_custom(func(a, b): return int(a["attack"]) > int(b["attack"]))
	return result.slice(0, mini(limit, result.size()))

func _s_unlock(side: bool) -> void:
	var st := _s_state(side)
	if _s_has(side, "s_sovereign", 15): st["curse_enemy"] = true
	if _s_has(side, "s_arbiter", 40): st["silence_enemy"] = true
	if _s_has(side, "s_ascendant", 40): st["refund"] = true

func _s_gain(side: bool) -> void:
	var st := _s_state(side)
	st["count"] = _s_count(side) + (2 if _sponsor_has(side, "Serenity") else 1)
	_s_unlock(side)
	for am in (player_board if side else enemy_board):
		if str(am.get("ability", "")) != "s_amulet_sanctuary": continue
		var foes := _s_targets(side)
		if not foes.is_empty():
			var target: Dictionary = foes.pick_random()
			target["attack"] = maxi(0, int(target["attack"]) - 1)
		if _s_count(side) >= 15: _s_defend(side)

func _s_defend(side: bool) -> void:
	var allies: Array = []
	for u in (player_board if side else enemy_board):
		if not bool(u.get("is_amulet", false)): allies.append(u)
	if allies.is_empty(): return
	var target: Dictionary = allies.pick_random()
	target["health"] = int(target["health"]) + 1
	target["max_health"] = int(target["max_health"]) + 1

# Temporary silence stores only suppressed ability fields, never live stats.
func _s_silence(u: Dictionary, permanent: bool = false) -> void:
	if permanent:
		u.erase("s_silence_saved")
		u["s_silence_permanent"] = true
	elif not bool(u.get("s_silenced", false)):
		var saved: Dictionary = {}
		for key in ["ability", "display_text", "text", "guard", "rally_protector", "rally_storm", "unbreakable", "wf_absolute", "wf_combat", "determination_from_rise", "rush_from_walking_free"]:
			if u.has(key): saved[key] = u[key]
		u["s_silence_saved"] = saved
	u["ability"] = ""
	u["display_text"] = "Silenced."
	u["text"] = "Silenced."
	u["s_silenced"] = true
	for k in ["guard", "rally_protector", "rally_storm", "unbreakable", "wf_absolute", "wf_combat", "determination_from_rise", "rush_from_walking_free"]: u.erase(k)

func _s_restore_temporary(u: Dictionary) -> void:
	if bool(u.get("s_silence_permanent", false)) or not u.has("s_silence_saved"): return
	var saved: Dictionary = u["s_silence_saved"]
	for key in ["ability", "display_text", "text", "guard", "rally_protector", "rally_storm", "unbreakable", "wf_absolute", "wf_combat", "determination_from_rise", "rush_from_walking_free"]:
		if saved.has(key): u[key] = saved[key]
		else: u.erase(key)
	u.erase("s_silence_saved")
	u.erase("s_silenced")

func _s_expire_temporary(side: bool) -> void:
	var board: Array = player_board if side else enemy_board
	for u in board:
		_s_restore_temporary(u)
	_wf_update_immunity(board, side)

func _s_control(side: bool, mode: String, limit: int = 99, amount: int = 1, cap: int = 999, discipline_budget: int = 2) -> void:
	var foes: Array = enemy_board if side else player_board
	var done := 0
	var gained := 0
	for u in _s_targets(side):
		if done >= limit: break
		if not foes.has(u): continue
		if mode == "bounce" and int(u["cost"]) > cap: continue
		if mode == "silence" and int(u["attack"]) > cap: continue
		var success := false
		var effect_index := foes.find(u)
		match mode:
			"exhaust":
				if not bool(u.get("skip_next_attack", false)):
					u["skip_next_attack"] = true; u["can_attack"] = false; success = true
			"reduce":
				if int(u["attack"]) > 0:
					u["attack"] = maxi(0, int(u["attack"]) - amount); success = true
			"silence":
				# Card text says Silence, with no end-of-turn duration. Explicit
				# legacy temporary flags can still expire through their own path.
				if not bool(u.get("s_silence_permanent", false)):
					_s_silence(u, true); success = true
			"bounce":
				return_unit_to_hand(foes, foes.find(u), not side); success = true
			"transform":
				var token := card("Newcomer",1,1,1,"Universal","Bronze","",0,"A transformed 1/1 Newcomer.","road")
				token["summoned_turn"] = turn_number
				foes[foes.find(u)] = token; success = true
			"banish":
				if str(u.get("ability", "")) != "hope_rebirth":
					_impact_control(not side, effect_index, "BANISHED")
					foes.erase(u)
		if success and mode in ["exhaust", "transform", "silence"]:
			_impact_control(not side, effect_index, {"exhaust": "EXHAUSTED", "transform": "TRANSFORMED", "silence": "SILENCED"}[mode])
		done += 1
		if success and gained < discipline_budget:
			_s_gain(side)
			gained += 1

func _s_banish(side: bool, amulets_only: bool = false, exhausted_only: bool = false) -> void:
	var foes: Array = enemy_board if side else player_board
	for u in foes.duplicate():
		if _wf_effect_immune(u) or str(u.get("ability", "")) == "hope_rebirth": continue
		if amulets_only and not bool(u.get("is_amulet", false)): continue
		if exhausted_only and not bool(u.get("skip_next_attack", false)): continue
		_impact_control(not side, foes.find(u), "BANISHED")
		foes.erase(u)

func _s_discount(side: bool, amount: int) -> void:
	for u in (player_hand if side else enemy_hand):
		if not _p_follower(u): u["cost"] = maxi(0, int(u["cost"]) - amount)

func _s_draw(side: bool, amount: int = 1) -> void:
	for i in range(amount): draw_card(player_deck if side else enemy_deck, player_hand if side else enemy_hand)

func _s_hurt(side: bool, amount: int) -> void:
	if side: player_health -= amount
	else: enemy_health -= amount
	check_winner()

func _s_resolve(ab: String, side: bool) -> void:
	match ab:
		"s_spell_exhaust": _s_control(side,"exhaust",1)
		"s_spell_exhaust2": _s_control(side,"exhaust",2)
		"s_spell_exhaustall": _s_control(side,"exhaust"); _s_draw(side)
		"s_spell_reduce": _s_control(side,"reduce",1)
		"s_spell_reduce2": _s_control(side,"reduce",1,2)
		"s_spell_reduceall": _s_control(side,"reduce",99,2); _s_control(side,"exhaust",1,1,999,0)
		"s_spell_bounce_small": _s_control(side,"bounce",1,1,2)
		"s_spell_bounce": _s_control(side,"bounce",1)
		"s_spell_transform": _s_control(side,"transform",1)
		"s_spell_transform2": _s_control(side,"transform",2)
		"s_spell_silence": _s_control(side,"silence",1)
		"s_spell_silence_small": _s_control(side,"silence",1,1,1)
		"s_spell_silenceall": _s_control(side,"silence")
		"s_spell_draw": _s_draw(side,2); _s_discount(side,1)
		"s_spell_drawone": _s_draw(side); _s_control(side,"exhaust",1)
		"s_spell_tax": _s_state(not side)["tax"] = true
		"s_spell_banish":
			var early := _s_count(side) < 15
			_s_control(side,"banish",2)
			if early: _s_hurt(side,4)

func _s_arrival(u: Dictionary, side: bool) -> void:
	var count := _s_count(side)
	match str(u.get("ability", "")):
		"s_exhaust": _s_control(side,"exhaust",1)
		"s_silence_small": _s_control(side,"silence",1,1,2)
		"s_discount": _s_discount(side,1)
		"s_elder":
			_s_control(side,"exhaust")
			if count < 15: _s_hurt(side,3)
		"s_arbiter":
			_s_control(side,"transform")
			if _s_count(side) >= 15: _s_control(side,"exhaust",99,1,999,0)
			if _s_count(side) >= 25: _s_banish(side,true)
		"s_stillness": _s_control(side,"exhaust")
		"s_ascendant":
			var deck: Array = player_deck if side else enemy_deck
			var hand: Array = player_hand if side else enemy_hand
			var drawn := 0
			for item in deck.duplicate():
				if drawn >= 2 or hand.size() >= MAX_HAND: break
				if bool(item.get("is_spell", false)):
					deck.erase(item); hand.append(item); drawn += 1
			if count >= 15: _s_discount(side,2)
		"s_sovereign":
			_s_control(side,"exhaust"); _s_discount(side,2)
			await free_evolve_signature(u,side)
	_s_unlock(side)

func _s_enter(u: Dictionary, side: bool) -> void:
	if not _p_follower(u): return
	if _wf_effect_immune(u) or (str(u.get("ability", "")) == "hope_eternal" and _hope_count(side) >= 30): return
	if _sponsor_has(not side, "Serenity"):
		u["attack"] = int(u["attack"]) / 2
		_s_silence(u, true)
	if bool(_s_state(not side).get("silence_enemy", false)): _s_silence(u, true)
	var reduction := 0
	if _s_has(not side,"s_stillness",15): reduction += 2
	if _s_has(not side,"s_amulet_sanctuary",40): reduction += 2
	u["attack"] = maxi(0,int(u["attack"]) - reduction)

func _s_cost(u: Dictionary, side: bool, base: int) -> int:
	var st := _s_state(side)
	if bool(u.get("is_spell",false)) and not bool(st.get("spell_used",false)):
		for am in (player_board if side else enemy_board):
			if str(am.get("ability","")) == "sl_sanctuary":
				base = maxi(0,base-1)
				break
	if _sponsor_has(side, "Purpose") and not bool(st.get("sponsor_card_used", false)): base = maxi(0, base - 5)
	if _p_follower(u): return base + (1 if bool(st.get("tax",false)) else 0)
	var key := "spell_used" if bool(u.get("is_spell",false)) else "amulet_used"
	if (_s_has(side,"s_sovereign",25) or _sponsor_has(side,"Serenity")) and not bool(st.get(key,false)): return 0
	return base

func _s_played(u: Dictionary, side: bool) -> void:
	var st := _s_state(side)
	st["sponsor_card_used"] = true
	if _p_follower(u):
		if bool(st.get("curse_self", false)):
			_s_draw(not side)
			_tactical_record(side, "Sovereign curse: 3 defense lost; opponent draws")
			var cursed_leader: Control = player_leader if side else enemy_leader
			if is_instance_valid(cursed_leader): leader_feedback(cursed_leader, 3)
			_s_hurt(side, 3)
		if not game_over and bool(_s_state(not side).get("curse_enemy",false)): _s_hurt(side,2)
		# Latch at play time, before arrival effects can increase Discipline.
		# The initial Sovereign does not trigger its own newly granted curse.
		if not game_over and str(u.get("ability", "")) == "s_sovereign" and _s_count(side) < 15:
			st["curse_self"] = true
			_tactical_record(side, "Sovereign curse activated for the rest of the match", u)
		return
	var spell := bool(u.get("is_spell",false))
	st["spell_used" if spell else "amulet_used"] = true
	if bool(st.get("refund",false)):
		if side: player_mana = mini(player_max_mana,player_mana+1)
		else: enemy_mana = mini(enemy_max_mana,enemy_mana+1)
	if spell:
		for ally in (player_board if side else enemy_board):
			match str(ally.get("ability","")):
				"s_spellgrow": ally["attack"] = int(ally["attack"])+1
				"s_ascendant": _p_buff(ally,1)

func _s_start(side: bool) -> void:
	var st := _s_state(side)
	st["sl_turmoil_active"] = int(st.get("sl_turmoil_turns",0)) > 0
	st["sl_turmoil_hits"] = 0
	for u in _sl_allies(side):
		u.erase("sl_clarity_used")
		u.erase("sl_witness_used")
	_sl_check(side)
	st["spell_used"] = false; st["amulet_used"] = false; st["repeated"] = false
	st["sponsor_card_used"] = false

func _s_end(side: bool) -> void:
	var quiet_boundary_used := false
	var boundary_board: Array = player_board if side else enemy_board
	for u in (player_board if side else enemy_board).duplicate():
		match str(u.get("ability","")):
			"s_amulet_pool": _s_control(side,"reduce",1,1,999,0)
			"s_amulet_boundary":
				if not quiet_boundary_used:
					quiet_boundary_used = true
					for target in _s_targets(side):
						if not bool(target.get("skip_next_attack", false)):
							target["skip_next_attack"] = true
							target["can_attack"] = false
							var foes: Array = enemy_board if side else player_board
							_impact_control(not side, foes.find(target), "EXHAUSTED")
							break
				u["quiet_countdown"] = int(u.get("quiet_countdown", 2)) - 1
				if int(u["quiet_countdown"]) <= 0:
					boundary_board.erase(u)
			"s_amulet_storm": _s_control(side,"reduce",99,1,999,0)
			"s_amulet_harbor":
				_s_defend(side)
				if _s_count(side)>=15: _s_draw(side)
			"s_amulet_sanctuary":
				if _s_count(side)>=25: _s_control(side,"exhaust",1,1,999,0)
			"s_stillness":
				if _s_count(side)>=40: _s_banish(side,false,true)
			"s_sovereign":
				if _s_count(side)>=50: _s_banish(side)
	_s_state(side)["tax"] = false

func _sponsor_has(side: bool, path: String) -> bool:
	return path in _s_state(side).get("sponsor_paths", [])

func _triumph_label(parent: Control, value: String, rect: Rect2, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _triumph_portrait(parent: Control, path: String, rect: Rect2) -> TextureRect:
	var art := TextureRect.new()
	if ResourceLoader.exists(path):
		art.texture = load(path) as Texture2D
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.position = rect.position
	art.size = rect.size
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	return art

func _sponsor_text(parent: VBoxContainer, value: String, font_size: int, tint: Color, min_height: float) -> void:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(0, min_height)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = value
	parent.add_child(label)

func _build_sponsor_path_picker(side: bool, names: Array) -> void:
	var root := Control.new()
	root.size = Vector2(1280, 720)
	overlay.add_child(root)
	var shade := ColorRect.new()
	shade.size = root.size
	shade.color = Color(0.015, 0.022, 0.035, 0.96)
	root.add_child(shade)
	_triumph_portrait(root, "res://assets/cards/full/jd-080-cinematic.jpg", Rect2(535, 8, 210, 120))
	_triumph_label(root, "THE SPONSOR", Rect2(0, 125, 1280, 40), 32, Color("f1d49a"))
	_triumph_label(root, "CHOOSE YOUR PERMANENT PATH", Rect2(0, 168, 1280, 30), 19, Color.WHITE)
	var immediate := ["+15 Rally; allies +3/+3 and ready if not already attacked.", "+5 Ramp; additional maximum PP up to 15.", "+15 Renewal; fully restore leader defense.", "+15 Discipline; exhaust and silence enemy followers."]
	var permanent := ["Future entries count twice; attackers gain +2/+2.", "Future ramp doubled; draw and restore PP; first card costs 5 less.", "Future Renewal doubled; allies +1/+1; deal 3 to all enemies. One lethal save.", "Future Discipline doubled; enemy entrants weakened and silenced; first spell and amulet free."]
	var group := ButtonGroup.new()
	var confirm := Button.new()
	confirm.text = "SELECT A PATH"
	confirm.position = Vector2(460, 650)
	confirm.size = Vector2(360, 48)
	confirm.disabled = true
	confirm.add_theme_font_size_override("font_size", 20)
	var chosen := [-1]
	for i in range(names.size()):
		var faction := str(names[i])
		var tint := class_accent_color(faction)
		var tile := Button.new()
		tile.position = Vector2(60 + i * 292, 210)
		tile.size = Vector2(276, 420)
		tile.toggle_mode = true
		tile.button_group = group
		tile.disabled = _sponsor_has(side, faction)
		for state in ["normal", "hover", "pressed", "disabled"]:
			var bg := Color("252a32") if state in ["hover", "pressed"] else Color("10141c")
			var style := _chronicle_style(bg, tint if state == "pressed" else tint.darkened(0.35), 12)
			style.set_border_width_all(3 if state == "pressed" else 1)
			tile.add_theme_stylebox_override(state, style)
		root.add_child(tile)
		tile.clip_contents = true
		var content := VBoxContainer.new()
		content.position = Vector2(12, 10)
		content.size = Vector2(252, 394)
		content.add_theme_constant_override("separation", 5)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(content)
		var portrait := TextureRect.new()
		var art_path := leader_art_for(faction)
		if ResourceLoader.exists(art_path): portrait.texture = load(art_path) as Texture2D
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.custom_minimum_size = Vector2(0, 112)
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(portrait)
		_sponsor_text(content, faction.to_upper(), 22, tint.lightened(0.4), 28)
		_sponsor_text(content, "IMMEDIATE EFFECT", 14, Color("e9cc91"), 22)
		_sponsor_text(content, immediate[i], 16, Color.WHITE, 70)
		_sponsor_text(content, "PERMANENT EFFECT", 14, Color("e9cc91"), 22)
		_sponsor_text(content, permanent[i], 16, Color.WHITE, 100)

		if tile.disabled:
			tile.modulate.a = 0.48
		else:
			tile.pressed.connect(func():
				chosen[0] = i
				confirm.text = "CONFIRM " + faction.to_upper()
				confirm.disabled = false)
		tile.modulate.a = 0.0
		var reveal := tile.create_tween()
		reveal.tween_interval(i * 0.09)
		reveal.tween_property(tile, "modulate:a", 0.48 if tile.disabled else 1.0, 0.22)
	root.add_child(confirm)
	confirm.pressed.connect(func(): spell_choice_result = int(chosen[0]))

func _sponsor_arrival(side: bool) -> void:
	var paths: Array = [selected_class if side else enemy_class]
	if not side and trial_tier >= 4:
		paths = ["Courage", "Purpose", "Hope", "Serenity"]
	elif side:
		if _s_state(side).get("sponsor_paths", []).size() >= 4: return
		spell_choice_result = -1
		for child in overlay.get_children():
			overlay.remove_child(child)
			child.queue_free()
		overlay.visible = true
		var names := ["Courage", "Purpose", "Hope", "Serenity"]
		_build_sponsor_path_picker(side, names)
		while spell_choice_result < 0 and not game_over:
			await get_tree().process_frame
		overlay.visible = false
		if game_over: return
		paths = [names[spell_choice_result]]
	var st := _s_state(side)
	var active: Array = st.get("sponsor_paths", [])
	for path in paths:
		if path in active: continue
		match path:
			"Courage":
				if side: player_followers_entered += 15
				else: enemy_followers_entered += 15
				for ally in (player_board if side else enemy_board):
					if not _p_follower(ally): continue
					_p_buff(ally, 3)
					if not bool(ally.get("attacked_this_turn", false)): ally["can_attack"] = true
				_wf_update_immunity(player_board if side else enemy_board, side)
			"Purpose":
				_architect_gain_max_pp(side, 5)
			"Hope":
				if side: player_renewal += 15; player_health = player_max_defense
				else: enemy_renewal += 15; enemy_health = enemy_max_defense
			"Serenity":
				st["count"] = _s_count(side) + 15
				_s_control(side, "exhaust")
				_s_control(side, "silence")
		active.append(path)
		st["sponsor_paths"] = active
		_tactical_record(side, "Sponsor / " + str(path) + " path activated", {"name": "The Sponsor", "id": "jd-080"})
		if path == "Purpose":
			if side: player_max_mana = mini(15, player_max_mana + 3)
			else: enemy_max_mana = mini(15, enemy_max_mana + 3)
	refresh_ui()
	if side: _class_progress_announce("SPONSOR: %s PATH ACTIVE" % str(paths[0]).to_upper())
	if not paths.is_empty():
		var path_name := str(paths[0]) if paths.size() == 1 else "ALL PATHS"
		var details := str({"Courage": "+15 RALLY  •  ALLIES +3/+3", "Hope": "+15 RENEWAL  •  FULL DEFENSE  •  LETHAL SAVE", "Purpose": "+5 RAMP  •  TRANSCENDENT PP CAP", "Serenity": "+15 DISCIPLINE  •  EXHAUST & SILENCE", "ALL PATHS": "FOUR TRANSCENDENT PATHS"}.get(path_name, "PERMANENT PATH"))
		for follower in (player_board if side else enemy_board):
			if str(follower.get("ability", "")) == "sponsor":
				await _ascension_reveal(follower, "SPONSOR — " + path_name.to_upper(), details, class_accent_color(path_name))
				break


# Presentation only: never writes to a card or changes match state.
func _ascension_reveal(unit: Dictionary, headline: String, detail: String, tint: Color) -> void:
	var layer := Control.new()
	layer.size = Vector2(1280, 720)
	layer.z_index = 1490
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	var shade := ColorRect.new()
	shade.size = layer.size
	shade.color = Color(0.015, 0.025, 0.045, 0.88)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(shade)
	var portrait := TextureRect.new()
	portrait.texture = CardArt.resolve(unit)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size = Vector2(660, 470)
	portrait.position = Vector2(310, 105)
	portrait.pivot_offset = portrait.size * 0.5
	portrait.scale = Vector2(0.84, 0.84)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(portrait)
	var title := _cinematic_evo_label(layer, headline, 36, 24, tint.lightened(0.35))
	var name_label := _cinematic_evo_label(layer, str(unit.get("name", "")), 30, 560, Color.WHITE)
	var sub := _cinematic_evo_label(layer, detail, 22, 620, tint.lightened(0.4))
	for label in [title, name_label, sub]:
		label.z_index = 3
	portrait.z_index = 2
	layer.modulate.a = 0.0
	var low := CardView.graphics_quality == 0
	var rise := layer.create_tween().set_parallel(true)
	rise.tween_property(layer, "modulate:a", 1.0, 0.22)
	rise.tween_property(portrait, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	play_sfx("ascension_arrival")
	_cinematic_evo_burst(layer, Vector2(640, 350), tint, 1 if low else 3, 6 if low else 28)
	await get_tree().create_timer(0.75 if low else 1.35, true, false, true).timeout
	if not is_instance_valid(layer): return
	var fade := layer.create_tween()
	fade.tween_property(layer, "modulate:a", 0.0, 0.22)
	await get_tree().create_timer(0.24, true, false, true).timeout
	if is_instance_valid(layer): layer.queue_free()


# Impact presentation only; never waits or changes battle state.
func _impact_control(player_side: bool, index: int, message: String) -> void:
	var board: Array = player_board if player_side else enemy_board
	if index >= 0 and index < board.size():
		_tactical_record(player_side, "%s: %s" % [board[index].get("name", "Follower"), message], board[index])
	var area: Control = player_board_area if player_side else enemy_board_area
	if not is_instance_valid(area) or index < 0: return
	var view: CardView = find_card_view_for_board_index(area, index)
	if not is_instance_valid(view): return
	_impact_status(view.global_position + view.size * 0.5, message, Color(0.78, 0.78, 1.0))
	if message == "BANISHED": play_sfx("impact_dissolve")

func _impact_status(center: Vector2, message: String, tint: Color) -> void:
	_spawn_impact_ring(center, tint, 2)
	_spawn_impact_sparks(center, tint, 12)
	var lbl := Label.new()
	lbl.text = message
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.z_index = 1413
	lbl.add_theme_font_size_override("font_size", ui_font(24))
	lbl.add_theme_color_override("font_color", tint)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", 6)
	if not safe_add_child(self, lbl): return
	lbl.size = lbl.get_combined_minimum_size()
	lbl.position = center - lbl.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 48.0, 0.85)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.35).set_delay(0.50)
	get_tree().create_timer(0.95, true, false, true).timeout.connect(
		func(): if is_instance_valid(lbl): lbl.queue_free())


# Tactical presentation only. No changes to combat eligibility or network state.
func _tactical_flags(unit: Dictionary) -> PackedStringArray:
	var flags := PackedStringArray()
	if _is_unbreakable(unit): flags.append("UNBREAKABLE")
	if bool(unit.get("rally_protector", false)) or str(unit.get("ability", "")) in ["guard", "guard_heal", "guard_heal_buff", "guard_protect", "rise_together", "sponsor"]:
		flags.append("WARD")
	if bool(unit.get("skip_next_attack", false)): flags.append("EXHAUSTED")
	if bool(unit.get("s_silenced", false)): flags.append("SILENCED" if bool(unit.get("s_silence_permanent", false)) else "SILENCE (TURN)")
	return flags

func _tactical_decorate(view: CardView, unit: Dictionary, side: bool) -> void:
	var flags := _tactical_flags(unit)
	if str(unit.get("ability", "")) == "hope_rebirth" or str(unit.get("id", "")).to_lower() == "jd-014":
		flags.append("RISES %d/3" % int(unit.get("hope_rises", 0)))
	var ready := side and player_turn_active and not game_over and bool(unit.get("can_attack", false))
	var evolve := false
	if side and player_turn_active and not game_over and turn_number >= 4:
		for stage in range(1, 4):
			if selected_evolution_cost > 0 and stage != selected_evolution_cost: continue
			if not player_evolutions_used[stage - 1] and player_mana >= stage and _journey_eligible(unit, stage):
				if str(unit.get("ability", "")) != "dawn_sequence" or _wf_lyra_own_turn(true) >= 4:
					evolve = true
	if ready: flags.append("ATTACK" if _journey_can_target_leader(unit) else "RUSH")
	if evolve: flags.append("EVOLVE")
	if bool(unit.get("evolved", false)): flags.append("EVOLVED")
	if flags.is_empty(): return
	# Compact status text in the clearance beside the card, not over its artwork.
	var ribbon := Label.new()
	var short_flags := PackedStringArray()
	for flag in flags:
		match flag:
			"UNBREAKABLE": short_flags.append("UNBRK")
			"EXHAUSTED": short_flags.append("EXH")
			"SILENCED": short_flags.append("SIL∞")
			"SILENCE (TURN)": short_flags.append("SIL 1T")
			"EVOLVED": short_flags.append("EVO")
			_: short_flags.append(flag)
	var lines := PackedStringArray()
	for i in range(0, short_flags.size(), 3):
		var line := short_flags[i]
		for j in range(i + 1, mini(i + 3, short_flags.size())):
			line += " · " + short_flags[j]
		lines.append(line)
	ribbon.text = "\n".join(lines)
	ribbon.position = Vector2(view.position.x, view.position.y + 186.0 * view.base_scale.y + 1.0)
	ribbon.size = Vector2(142.0 * view.base_scale.x, 10.0)
	ribbon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ribbon.z_index = 35
	ribbon.add_theme_font_size_override("font_size", 8)
	ribbon.add_theme_constant_override("line_spacing", -2)
	ribbon.add_theme_color_override("font_color", Color("fff0c9"))
	ribbon.add_theme_color_override("font_outline_color", Color("101018"))
	ribbon.add_theme_constant_override("outline_size", 3)
	view.get_parent().add_child(ribbon)

func _tactical_record(side: bool, message: String, unit: Dictionary = {}) -> void:
	var category := "ABILITIES"
	if message.begins_with("Played "): category = "CARDS"
	elif message.begins_with("Restored"): category = "HEALING"
	elif " attacked " in message or "destroyed" in message or "defeated" in message or message.begins_with("Took"): category = "COMBAT"
	_tactical_journal.append({"turn": turn_number, "side": side, "message": message, "category": category, "unit": unit.duplicate(true)})
	if _tactical_journal.size() > 120: _tactical_journal.pop_front()
	if is_instance_valid(_tactical_panel): _tactical_refresh_journal()

func _chronicle_style(bg: Color, edge: Color, radius: int = 8) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = edge
	st.set_border_width_all(1)
	st.set_corner_radius_all(radius)
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 8
	st.content_margin_bottom = 8
	return st

func _chronicle_label(value: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _tactical_toggle_journal() -> void:
	if is_instance_valid(_chronicle_layer):
		_chronicle_layer.queue_free()
		_chronicle_layer = null
		_tactical_panel = null
		return
	close_card_details()
	_chronicle_layer = CanvasLayer.new()
	_chronicle_layer.layer = 19
	add_child(_chronicle_layer)
	var root := Control.new()
	_chronicle_layer.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	root.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.01, 0.02, 0.04, 0.68)
	shade.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT: _tactical_toggle_journal())
	_tactical_panel = Panel.new()
	root.add_child(_tactical_panel)
	_tactical_panel.anchor_left = 0.43
	_tactical_panel.anchor_right = 1.0
	_tactical_panel.anchor_top = 0.0
	_tactical_panel.anchor_bottom = 1.0
	_tactical_panel.offset_left = 8
	_tactical_panel.offset_right = -12
	_tactical_panel.offset_top = 12
	_tactical_panel.offset_bottom = -12
	_tactical_panel.add_theme_stylebox_override("panel", _chronicle_style(Color("101a29"), Color("d6b66e"), 12))
	var margin := MarginContainer.new()
	_tactical_panel.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right", "top", "bottom"]: margin.add_theme_constant_override("margin_" + edge, 16)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	margin.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(_chronicle_label("BATTLE CHRONICLE", 27, Color("f2d395")))
	var close := Button.new()
	close.text = "CLOSE  ×"
	close.custom_minimum_size = Vector2(100, 42)
	close.pressed.connect(_tactical_toggle_journal)
	header.add_child(close)
	body.add_child(_chronicle_label("JOURNEYS DAWN  /  MATCH RECORD", 13, Color("aab9cc")))
	body.add_child(HSeparator.new())
	_chronicle_filters = HBoxContainer.new()
	body.add_child(_chronicle_filters)
	for category in ["ALL", "COMBAT", "ABILITIES", "HEALING", "CARDS", "LEADERS"]:
		var tab := Button.new()
		tab.text = category
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.custom_minimum_size.y = 40
		tab.add_theme_font_size_override("font_size", 12)
		tab.pressed.connect(_chronicle_select.bind(category))
		_chronicle_filters.add_child(tab)
	_tactical_scroll = ScrollContainer.new()
	_tactical_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tactical_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_tactical_scroll)
	_chronicle_rows = VBoxContainer.new()
	_chronicle_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chronicle_rows.add_theme_constant_override("separation", 8)
	_tactical_scroll.add_child(_chronicle_rows)
	body.add_child(_chronicle_label("LOCAL MATCH RECORD  •  NEWEST FIRST", 12, Color("aab9cc")))
	_chronicle_select("ALL")

func _chronicle_select(category: String) -> void:
	_chronicle_filter = category
	for tab in _chronicle_filters.get_children():
		if tab is Button: tab.set_pressed_no_signal(tab.text == category)
	_tactical_refresh_journal()
	_tactical_scroll.scroll_vertical = 0

func _tactical_refresh_journal() -> void:
	if not is_instance_valid(_chronicle_rows): return
	for child in _chronicle_rows.get_children():
		_chronicle_rows.remove_child(child)
		child.queue_free()
	if _chronicle_filter == "LEADERS":
		var lines := PackedStringArray()
		for side in [true, false]:
			var values := _class_progress_values(side)
			lines.append("%s  |  Rally %d  •  Renewal %d  •  Ramp %d  •  Discipline %d" % ["YOU" if side else "FOE", values[0], values[1], values[2], values[3]])
			var paths: Array = _s_state(side).get("sponsor_paths", [])
			for path in paths:
				var detail := str({"Courage": "Double Rally; attackers gain +2/+2.", "Hope": "Double Renewal; restoration buffs allies and damages enemies.", "Purpose": "Double Ramp; enhanced PP and discounts.", "Serenity": "Double Discipline; control and discounts."}.get(path, ""))
				if path == "Hope": detail += " Lethal save: " + ("USED" if bool(_s_state(side).get("sponsor_saved", false)) else "AVAILABLE")
				lines.append("  Sponsor / %s — %s" % [path, detail])
			if (player_rally_active if side else enemy_rally_active): lines.append("  Rally leader effect active")
			if (player_architect_active if side else enemy_architect_active): lines.append("  Architect leader effect active")
			if (player_walking_free_active if side else enemy_walking_free_active): lines.append("  Walking Free leader effect active")
			for key in ["curse_self", "curse_enemy", "silence_enemy", "refund"]:
				if bool(_s_state(side).get(key, false)): lines.append("  Serenity: " + str({"curse_self": "Sovereign curse: -3 defense per follower played; opponent draws", "curse_enemy": "Enemy curse", "silence_enemy": "Enemy entry silence", "refund": "Refund"}[key]))
		_chronicle_rows.add_child(_chronicle_label("\n\n".join(lines), 18, Color("e6d7b5")))
		return
	var last_turn := -1
	var shown := 0
	for i in range(_tactical_journal.size() - 1, -1, -1):
		var entry: Dictionary = _tactical_journal[i]
		if _chronicle_filter != "ALL" and entry.category != _chronicle_filter: continue
		if last_turn != int(entry.turn):
			last_turn = int(entry.turn)
			_chronicle_rows.add_child(_chronicle_label("TURN %02d" % last_turn, 16, Color("e5bd69")))
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", _chronicle_style(Color("19283a"), Color("536779")))
		_chronicle_rows.add_child(frame)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		frame.add_child(row)
		var unit: Dictionary = entry.unit
		if not unit.is_empty():
			var art := TextureRect.new()
			art.texture = CardArt.resolve(unit)
			art.custom_minimum_size = Vector2(56, 72)
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			row.add_child(art)
		var details := VBoxContainer.new()
		details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(details)
		details.add_child(_chronicle_label(("YOU" if entry.side else "OPPONENT") + "  /  " + str(entry.category), 13, Color("e5bd69")))
		details.add_child(_chronicle_label(str(entry.message), 19, Color("f0f3fa")))
		shown += 1
	if shown == 0:
		_chronicle_rows.add_child(_chronicle_label("No matching events yet.", 19, Color("aab9cc")))


# Immersion: visual-only effects; no timers, RNG or match state are changed.
func _immersion_reset() -> void:
	_immersion_started = Time.get_ticks_msec()
	_immersion_clock = 0.0
	_immersion_last_turn = ""
	if is_instance_valid(_immersion_banner):
		_immersion_banner.queue_free()
		_immersion_banner = null

func _immersion_atmosphere_tick(delta: float) -> void:
	if is_instance_valid(_awakening_board):
		_awakening_board.visible = CardView.graphics_quality != 0 and not (online_mode and OS.has_feature("mobile"))
		if not _awakening_board.visible:
			return
		var mat := _awakening_board.material as ShaderMaterial
		mat.set_shader_parameter("faction", ["Courage", "Hope", "Purpose", "Serenity"].find(selected_class))
		mat.set_shader_parameter("pressure", clampf(1.0 - float(mini(player_health, enemy_health)) / 20.0, 0.0, 1.0))
	if not is_instance_valid(_battle_atmosphere): return
	if CardView.graphics_quality == 0 or game_over:
		_battle_atmosphere.modulate.a = 0.55
		return
	_immersion_clock += delta
	var rate := 0.8
	match selected_class:
		"Courage": rate = 1.8
		"Hope": rate = 0.65
		"Purpose": rate = 1.15
		"Serenity": rate = 0.42
	var pressure := 0.12 if mini(player_health, enemy_health) <= BATTLE_BARK_HEALTH_THRESHOLD else 0.0
	_battle_atmosphere.modulate.a = clampf(0.48 + sin(_immersion_clock * rate) * (0.06 + pressure * 0.5), 0.30, 0.65)

func _immersion_turn_banner(player_side: bool) -> void:
	if game_over or tutorial_mode or card_test_mode: return
	var key := "%d:%s" % [turn_number, str(player_side)]
	if key == _immersion_last_turn: return
	_immersion_last_turn = key
	if is_instance_valid(_immersion_banner): _immersion_banner.queue_free()
	var faction := selected_class if player_side else enemy_class
	if player_side and faction == "Serenity":
		play_battle_bark(player_leader, faction, "turn_start", true)
	var accent := class_accent_color(faction).lightened(0.35)
	var panel := Panel.new()
	_immersion_banner = panel
	panel.position = Vector2(400, 62)
	panel.size = Vector2(480, 70)
	panel.z_index = 900
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.04, 0.075, 0.96)
	style.border_color = accent
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var heading := Label.new()
	heading.text = "YOUR TURN" if player_side else "OPPONENT'S TURN"
	heading.position = Vector2(0, 3)
	heading.size = Vector2(480, 36)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", ui_font(26))
	heading.add_theme_color_override("font_color", accent)
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(heading)
	var detail := Label.new()
	detail.text = "%s  |  %d / %d PP" % [faction.to_upper(), player_mana if player_side else enemy_mana, player_max_mana if player_side else enemy_max_mana] if player_side or not online_mode else faction.to_upper()
	detail.position = Vector2(0, 39)
	detail.size = Vector2(480, 26)
	detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail.add_theme_font_size_override("font_size", ui_font(16))
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(detail)
	panel.modulate.a = 0.0
	var tween := create_tween().bind_node(panel)
	tween.tween_property(panel, "modulate:a", 1.0, 0.15)
	tween.tween_interval(0.45 if CardView.graphics_quality == 0 else 0.85)
	tween.tween_property(panel, "modulate:a", 0.0, 0.25)
	tween.tween_callback(panel.queue_free)

func _immersion_result_summary(parent: Control, x: float, w: float) -> void:
	if _immersion_started <= 0 or hotseat_mode: return
	var elapsed := maxi(0, int((Time.get_ticks_msec() - _immersion_started) / 1000.0))
	var summary := Label.new()
	summary.text = "%02d:%02d  |  ROUND %d  |  %d DEF REMAINING" % [int(elapsed / 60.0), elapsed % 60, turn_number, maxi(0, player_health)]
	summary.position = Vector2(x, 668)
	summary.size = Vector2(w, 32)
	summary.z_index = 5
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.add_theme_font_size_override("font_size", ui_font(15))
	summary.add_theme_color_override("font_color", Color("f4dfad"))
	summary.add_theme_color_override("font_outline_color", Color.BLACK)
	summary.add_theme_constant_override("outline_size", 5)
	summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(summary)

func _awakening_build_board() -> void:
	_awakening_board = ColorRect.new()
	_awakening_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = """shader_type canvas_item;
render_mode unshaded;
uniform int faction = 0;
uniform float pressure = 0.0;
float hash(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
void fragment() {
 vec2 p = UV;
 float edge = smoothstep(0.20,0.49,abs(p.x-0.5));
 float t = TIME;
 vec3 tint = vec3(1.0,0.35,0.08);
 float fx = 0.0;
 if (faction == 0 || faction == 1) {
  vec2 q = p*vec2(32.0,18.0)+vec2(0.0,t*(faction==0?1.6:0.45));
  vec2 cell = floor(q);
  vec2 offset = vec2(hash(cell),hash(cell+7.0))*0.7+0.15;
  fx = (1.0-smoothstep(0.025,0.16,length(fract(q)-offset)))*hash(cell+2.0);
  if (faction == 1) { tint=vec3(1.0,0.86,0.48); fx+=pow(max(0.0,sin(p.x*35.0+p.y*9.0+t*0.35)),12.0)*0.13; }
 } else if (faction == 2) {
  tint=vec3(0.35,0.85,1.0);
  fx=pow(max(0.0,cos(p.x*65.0)),24.0)*pow(max(0.0,sin(p.y*15.0-t*2.0)),5.0)*0.55;
 } else {
  tint=vec3(0.35,0.85,0.85);
  fx=pow(max(0.0,sin(length((p-vec2(0.5,0.8))*vec2(1.7,1.0))*48.0-t*1.5)),14.0)*0.22;
  fx+=max(0.0,sin(p.y*18.0+sin(p.x*9.0+t*0.3)))*0.10;
 }
 float border = smoothstep(0.18,0.48,abs(p.x-0.5));
 float sweep = pow(max(0.0,sin(p.y*12.0+p.x*5.0-t*0.8)),6.0);
 float a = clamp((fx*(0.75+edge*0.65)+border*(0.12+0.22*sweep))*(0.9+pressure*0.55),0.0,0.78);
 COLOR=vec4(tint,a*0.35);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_awakening_board.material = mat
	add_child(_awakening_board)
	display_layout.cover(_awakening_board)

# Sponsor's Legacy expansion (SL-1)
func _sl_card(key: String) -> Dictionary:
	var file := FileAccess.open("res://data/sponsors_legacy.json", FileAccess.READ)
	if file == null: return {}
	var entries: Variant = JSON.parse_string(file.get_as_text())
	if entries is Array:
		for item in entries:
			if str(item.get("ability", "")) == "sl_" + key or str(item.get("id", "")).to_lower() == key.to_lower() or str(item.get("name", "")) == key:
				var result: Dictionary = item.duplicate(true)
				for field in ["cost", "attack", "health", "max_health", "amount", "max_copies"]: result[field] = int(result.get(field, 0))
				return result
	return {}

func _sl_keys(side: bool) -> Array:
	var faction := selected_class if side else enemy_class
	match faction:
		"Hope": return ["compassion", "witness", "remains", "keeper", "darkness"]
		"Courage": return ["retreat", "strength", "march", "defiance", "victory"]
		"Serenity": return ["freedom", "sanctuary", "surrender", "clarity", "turmoil"]
		"Purpose": return ["investment", "vision", "foundations", "architect", "significance"]
	return []

func _sl_check(side: bool) -> void:
	var st := _s_state(side)
	var deck: Array = player_deck if side else enemy_deck
	var hand: Array = player_hand if side else enemy_hand
	if not bool(st.get("sl_road", false)) or bool(st.get("sl_used", false)) or deck.size() > 5 or game_over: return
	var keys := _sl_keys(side)
	if keys.size() != 5: return
	var replacement: Array = []
	for key in ["experience", "wisdom", "meeting", "support", "example"]: replacement.append(_sl_card(key))
	for i in range(4):
		for j in range(3 if i == 0 else 2): replacement.append(_sl_card(str(keys[i])))
	replacement.append(_sl_card(str(keys[4])))
	for entry in replacement:
		if entry.is_empty(): return
	st["sl_used"] = true
	_sl_fx_notice(side, "SPONSOR DECK ARRIVES • 15 CARDS")
	replacement.shuffle()
	deck.clear()
	deck.append_array(replacement)
	_tactical_record(side, "The Road Beyond: Sponsor's Legacy activated")
	for i in range(2): draw_card(deck, hand)

func _sl_allies(side: bool) -> Array:
	var result: Array = []
	for u in (player_board if side else enemy_board):
		if _p_follower(u): result.append(u)
	return result

func _sl_buff_random(side: bool, attack: int, hp: int) -> void:
	var allies := _sl_allies(side)
	if not allies.is_empty(): _hope_buff(allies.pick_random(), attack, hp)

func _sl_recruit(side: bool) -> void:
	var board: Array = player_board if side else enemy_board
	if follower_count(board) >= MAX_BOARD: return
	var unit := card("Courage Newcomer",1,1,1,"Courage","Token","rush",0,"Rush.","road")
	unit["summoned_turn"] = turn_number
	unit["can_attack"] = true
	_wf_enter(board, unit, side)

func _sl_revive(side: bool, cap: int, hope_only: bool, strongest: bool, bonus: int) -> bool:
	var board: Array = player_board if side else enemy_board
	var relapse: Array = player_relapse if side else enemy_relapse
	if follower_count(board) >= MAX_BOARD: return false
	var eligible: Array = []
	for entry in relapse:
		if _p_follower(entry) and int(entry.get("cost", 99)) <= cap and (not hope_only or str(entry.get("faction", "")) == "Hope") and not bool(entry.get("sponsor_finisher", false)): eligible.append(entry)
	if eligible.is_empty(): return false
	if strongest: eligible.sort_custom(func(a,b): return int(a.get("attack",0)) + int(a.get("max_health",0)) > int(b.get("attack",0)) + int(b.get("max_health",0)))
	var old: Dictionary = eligible[0] if strongest else eligible.pick_random()
	relapse.erase(old)
	var unit: Dictionary = _strip_evolution_for_revival(old.duplicate(true))
	unit["health"] = maxi(1, int(unit.get("max_health", 1)))
	unit["can_attack"] = false
	unit["summoned_turn"] = turn_number
	if hope_only: unit["guard"] = true
	_hope_buff(unit, bonus, bonus)
	_wf_enter(board, unit, side)
	return true

func _sl_spell(unit: Dictionary, side: bool) -> void:
	var st := _s_state(side)
	var foes: Array = enemy_board if side else player_board
	var hand: Array = player_hand if side else enemy_hand
	var count := player_followers_entered if side else enemy_followers_entered
	match str(unit.get("ability", "")):
		"sl_road":
			var already_active := bool(st.get("sl_road", false))
			await _ascension_reveal(unit, "THE ROAD BEYOND", "SPONSOR SUPPORT" if already_active else "PERMANENT LEADER EFFECT", Color("e9bd65"))
			st["sl_fx_plays"] = int(st.get("sl_fx_plays", 0)) + 1
			_sl_fx_notice(side, "SPONSOR SUPPORT" if already_active else "LEADER EFFECT ACTIVE")
			_tactical_record(side, "The Road Beyond: " + ("Sponsor support" if already_active else "Permanent leader effect granted"), unit)
			if already_active:
				var keys := _sl_keys(side)
				if keys.size() == 5:
					for i in range(3):
						if hand.size() < MAX_HAND: hand.append(_sl_card(str(keys[randi_range(0,3)])))
				_p_restore(side,4)
			else:
				st["sl_road"] = true
				_sl_check(side)
		"sl_experience":
			await _hope_heal(side,2)
			_p_restore(side,1)
		"sl_wisdom": _sl_buff_random(side,2,2)
		"sl_support":
			for u in _s_targets(side):
				if int(u.get("cost",99)) <= 5:
					await destroy_unit(foes,foes.find(u),not side)
					break
		"sl_compassion":
			await _hope_heal(side,3)
			_sl_buff_random(side,0,2)
		"sl_remains": _sl_revive(side,4,false,false,1)
		"sl_retreat":
			for i in range(2): _sl_recruit(side)
		"sl_march":
			for u in _sl_allies(side): _p_buff(u,2 if count >= 25 else 1)
		"sl_freedom":
			_s_control(side,"exhaust",1)
			await _hope_heal(side,2)
		"sl_surrender":
			var targets := _s_targets(side,1)
			if not targets.is_empty():
				var target: Dictionary = targets[0]
				_s_silence(target,true)
				target["health"] = int(target["health"]) - 3
				if int(target["health"]) <= 0: await destroy_unit(foes,foes.find(target),not side)
		"sl_turmoil":
			await _ascension_reveal(unit, "SPONSOR’S LEGACY", "BEYOND ALL TURMOIL", class_accent_color("Serenity"))
			for u in foes.duplicate():
				_s_silence(u,true)
				foes.erase(u)
			st["sl_turmoil_turns"] = 3
			st["sl_turmoil_active"] = false
			_sl_fx_notice(side, "3-TURN LEADER EFFECT GRANTED")
		"sl_investment":
			_architect_gain_max_pp(side,1,true)
			_p_restore(side,1)

func _sl_arrival(unit: Dictionary, side: bool) -> void:
	var foes: Array = enemy_board if side else player_board
	var count := player_followers_entered if side else enemy_followers_entered
	var ramp := player_bonus_pp if side else enemy_bonus_pp
	match str(unit.get("ability", "")):
		"sl_meeting": await _hope_heal(side,2)
		"sl_example":
			for u in _sl_allies(side):
				if not is_same(u,unit): _p_buff(u,1)
		"sl_keeper": await _hope_heal(side,5)
		"sl_darkness":
			unit["unbreakable"] = true
			await _hope_heal(side,player_max_defense if side else enemy_max_defense)
			while _sl_revive(side,99,true,true,3): pass
		"sl_strength":
			unit["can_attack"] = true
			if count >= 10: _hope_buff(unit,2,1)
		"sl_defiance":
			unit["can_attack"] = true
			if count >= 25: unit["rally_storm"] = true
		"sl_victory":
			unit["can_attack"] = true
			if count >= 10: _p_buff(unit,2)
			if count >= 25:
				for u in foes.duplicate():
					if _sl_guard(u) and foes.has(u): await destroy_unit(foes,foes.find(u),not side)
			if count >= 40:
				_p_buff(unit,4)
				unit["sl_extra_attack"] = true
		"sl_sanctuary", "sl_foundations": unit["sl_countdown"] = 3
		"sl_vision":
			for u in (player_deck if side else enemy_deck):
				if _p_follower(u) and str(u.get("faction","")) == "Purpose": _p_buff(u,1)
		"sl_architect":
			_p_restore(side,3)
			_p_buff(unit,mini(5,int(ramp / 2.0)))
		"sl_significance":
			unit["can_attack"] = true
			_p_buff(unit,mini(10,ramp))
			for u in _sl_allies(side):
				if not is_same(u,unit) and str(u.get("faction","")) == "Purpose": _p_buff(u,3)
			if side: player_mana = player_max_mana
			else: enemy_mana = enemy_max_mana
			_sl_fx_notice(side, "ALL PP RESTORED")

func _sl_guard(u: Dictionary) -> bool:
	return bool(u.get("guard",false)) or bool(u.get("rally_protector",false)) or str(u.get("ability","")) in ["guard","guard_heal","guard_heal_buff","guard_protect","rise_together","sponsor","sl_meeting","sl_keeper","sl_darkness","sl_clarity"]

func _sl_end(side: bool) -> void:
	var st := _s_state(side)
	var board: Array = player_board if side else enemy_board
	if bool(st.get("sl_road",false)) and (player_health if side else enemy_health) < (player_max_defense if side else enemy_max_defense): await _hope_heal(side,1)
	for u in board.duplicate():
		u.erase("sl_extra_attack")
		if str(u.get("ability","")) in ["sl_sanctuary","sl_foundations"]:
			if str(u.get("ability","")) == "sl_foundations" and (player_mana if side else enemy_mana) == 0: _sl_buff_random(side,2,2)
			u["sl_countdown"] = int(u.get("sl_countdown",3))-1
			if int(u["sl_countdown"]) <= 0: board.erase(u)
	if bool(st.get("sl_turmoil_active",false)):
		st["sl_turmoil_turns"] = maxi(0,int(st.get("sl_turmoil_turns",0))-1)
		st["sl_turmoil_active"] = false
	_sl_check(side)

func _sl_played(u: Dictionary, side: bool) -> void:
	if _p_follower(u): return
	var st := _s_state(side)
	if bool(st.get("sl_turmoil_active",false)) and int(st.get("sl_turmoil_hits",0)) < 3:
		st["sl_turmoil_hits"] = int(st.get("sl_turmoil_hits",0))+1
		_s_hurt(not side,3)
		if not game_over: await _hope_heal(side,2)
	for ally in _sl_allies(side):
		if str(ally.get("ability","")) == "sl_clarity" and not bool(ally.get("sl_clarity_used",false)):
			ally["sl_clarity_used"] = true
			await _hope_damage(side,2,false,false)
			if game_over: return


# Road Beyond presentation; no combat rules changed.
func _sl_fx_notice(side: bool, message: String) -> void:
	var leader: Button = player_leader if side else enemy_leader
	if not is_instance_valid(leader): return
	_impact_status(leader.global_position + leader.size * 0.5, message, Color("ffe2a0"))

func _sl_fx_refresh(side: bool) -> void:
	var leader: Button = player_leader if side else enemy_leader
	if not is_instance_valid(leader): return
	var st := _s_state(side)
	var active := bool(st.get("sl_road", false))
	var used := bool(st.get("sl_used", false))
	var plays := int(st.get("sl_fx_plays", 0))
	var old_plays := int(leader.get_meta("sl_fx_plays", 0))
	var old_used := bool(leader.get_meta("sl_fx_used", false))
	leader.set_meta("sl_fx_plays", plays)
	leader.set_meta("sl_fx_used", used)
	var emblem := leader.get_node_or_null("RoadBeyondEmblem") as Button
	if not active:
		if is_instance_valid(emblem): emblem.hide()
		return
	if not is_instance_valid(emblem):
		emblem = Button.new()
		emblem.name = "RoadBeyondEmblem"
		emblem.position = Vector2(8, 8)
		emblem.size = Vector2(164, 30)
		emblem.z_index = 20
		emblem.focus_mode = Control.FOCUS_NONE
		emblem.add_theme_font_size_override("font_size", 12)
		emblem.add_theme_color_override("font_color", Color("ffe2a0"))
		emblem.add_theme_stylebox_override("normal", _prestige_style(Color("211a10"), Color("e9bd65")))
		emblem.add_theme_stylebox_override("hover", _prestige_style(Color("382a16"), Color("ffe2a0")))
		emblem.pressed.connect(func(): _sl_fx_notice(side, "+1 DEFENSE EACH END TURN"))
		leader.add_child(emblem)
	emblem.show()
	emblem.text = "ROAD BEYOND • " + ("USED" if used else "ACTIVE")
	var remaining: int = player_deck.size() if side else enemy_deck.size()
	emblem.tooltip_text = "The Road Beyond: restore 1 defense at the end of your turn. " + ("Sponsor deck already activated." if used else "At 5 or fewer cards, receive a class-specific Sponsor deck. Cards remaining: %d" % remaining)
	if online_applying_state and plays > old_plays:
		_sl_fx_notice(side, "SPONSOR SUPPORT" if old_plays > 0 else "LEADER EFFECT ACTIVE")
	if online_applying_state and used and not old_used:
		_sl_fx_notice(side, "SPONSOR DECK ARRIVES • 15 CARDS")


# Private test tools; use the actual draw and card-resolution paths.
var _lab_deck_size := 6
var _lab_panel: Panel
var _lab_status: Label

func _lab_open() -> void:
	if not card_test_mode or online_mode or not AccessManager.role_at_least(AccessManager.ROLE_TESTER): return
	if is_instance_valid(_lab_panel):
		_lab_panel.queue_free()
		_lab_panel = null
		return
	_lab_panel = Panel.new()
	_lab_panel.position = Vector2(330,80)
	_lab_panel.size = Vector2(620,480)
	_lab_panel.z_index = 1000
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("151c2b")
	frame.border_color = Color("e9bd65")
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(12)
	_lab_panel.add_theme_stylebox_override("panel",frame)
	add_child(_lab_panel)
	_lab_status = Label.new()
	_lab_status.position = Vector2(18,12); _lab_status.size = Vector2(584,105)
	_lab_status.add_theme_font_size_override("font_size",17)
	_lab_panel.add_child(_lab_status)
	_lab_button("DRAW ONE (REAL DRAW)",Vector2(18,120),func():
		if not _lab_can_edit() or player_deck.is_empty() or player_hand.size() >= MAX_HAND: return
		draw_card(player_deck,player_hand)
		refresh_ui()
		_lab_update()
	)
	_lab_button("ADD TEST CARD",Vector2(318,120),func():
		if not _lab_can_edit() or player_hand.size() >= MAX_HAND: return
		var chosen := _find_card_for_test(test_card_id)
		if not chosen.is_empty(): player_hand.append(chosen)
		refresh_ui()
		_lab_update()
	)
	_lab_button("REFILL PP / LOSE 5 DEF",Vector2(18,170),func():
		if not _lab_can_edit(): return
		player_mana = player_max_mana
		player_health = maxi(1,player_health - 5)
		refresh_ui()
		_lab_update()
	)
	_lab_button("CLOSE",Vector2(318,170),_lab_open)
	_lab_counter_row("Rally", 0, 225)
	_lab_counter_row("Accumulated Ramp", 1, 270)
	_lab_counter_row("Renewal", 2, 315)
	_lab_counter_row("Discipline", 3, 360)
	_lab_button("LATE GAME: 40 / 10 / 30 / 40", Vector2(18,415), func():
		if not _lab_can_edit(): return
		player_followers_entered = 40
		player_bonus_pp = 10
		player_renewal = 30
		_s_state(true)["count"] = 40
		refresh_ui()
	)
	_lab_button("REDUCE DECK TO 5", Vector2(318,415), func():
		if not _lab_can_edit() or player_deck.size() < 5: return
		while player_deck.size() > 5: player_deck.pop_front()
		_sl_check(true)
		refresh_ui()
	)
	_lab_update()

func _lab_counter_row(caption: String, index: int, y: int) -> void:
	var label := Label.new()
	label.text = caption
	label.position = Vector2(18,y)
	label.size = Vector2(180,40)
	_lab_panel.add_child(label)
	var presets: Array = [0, 5, 10, 15, 20] if index == 1 else [0, 10, 25, 40, 50]
	for i in range(presets.size()):
		var value: int = presets[i]
		var b := Button.new()
		b.text = str(value)
		b.position = Vector2(205 + i * 78,y)
		b.size = Vector2(72,40)
		b.pressed.connect(_lab_set_counter.bind(index,value))
		_lab_panel.add_child(b)

func _lab_set_counter(index: int, value: int) -> void:
	if not _lab_can_edit(): return
	match index:
		0: player_followers_entered = value
		1: player_bonus_pp = value
		2: player_renewal = value
		3: _s_state(true)["count"] = value
	refresh_ui()

func _lab_button(caption: String, pos: Vector2, action: Callable) -> void:
	var b := Button.new()
	b.text = caption; b.position = pos; b.size = Vector2(284,44)
	b.pressed.connect(action)
	_lab_panel.add_child(b)

func _lab_can_edit() -> bool:
	return card_test_mode and not online_mode and AccessManager.role_at_least(AccessManager.ROLE_TESTER) and player_turn_active and not busy and not game_over and not overlay.visible

func _lab_update() -> void:
	if not is_instance_valid(_lab_status): return
	var st := _s_state(true)
	var sponsor_count := 0
	for entry in player_deck:
		if str(entry.get("ability", "")).begins_with("sl_"): sponsor_count += 1
	_lab_status.text = "CARD LAB • %s\nDeck: %d | Sponsor cards in deck: %d | Hand: %d\nRoad Beyond: %s | Defense: %d/%d" % [selected_class,player_deck.size(),sponsor_count,player_hand.size(),"CONSUMED" if bool(st.get("sl_used",false)) else ("ACTIVE" if bool(st.get("sl_road",false)) else "NOT PLAYED"),player_health,player_max_defense]
	_lab_status.text += "\nRally: %d | Ramp: %d | Renewal: %d | Discipline: %d" % [player_followers_entered, player_bonus_pp, player_renewal, _s_count(true)]

# SPONSOR_FINISHERS_RESTORE_V1
func _sl_finisher_status(side: bool) -> void:
	var leader: Button = player_leader if side else enemy_leader
	if not is_instance_valid(leader): return
	var st := _s_state(side)
	var turns := int(st.get("sl_turmoil_turns", 0))
	var badge := leader.get_node_or_null("SponsorTurmoilStatus") as Label
	if turns <= 0:
		if is_instance_valid(badge): badge.hide()
		return
	if not is_instance_valid(badge):
		badge = Label.new()
		badge.name = "SponsorTurmoilStatus"
		badge.position = Vector2(8, 40)
		badge.z_index = 21
		badge.add_theme_font_size_override("font_size", 12)
		badge.add_theme_color_override("font_color", Color("ffe2a0"))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		leader.add_child(badge)
	badge.show()
	badge.text = "TURMOIL • %d TURNS • %d/3" % [turns, int(st.get("sl_turmoil_hits", 0)) if bool(st.get("sl_turmoil_active", false)) else 0]

# Additive, bounded visual-only streaks. No gameplay callbacks or input capture.
func _jd_energy_burst(center: Vector2, tint: Color, tier: int, delay: float = 0.0, direction: Vector2 = Vector2.ZERO, layer: int = 875) -> void:
	if not is_inside_tree(): return
	var quality := clampi(CardView.graphics_quality, 0, 2)
	var count := 4 + quality * 3 + clampi(tier, 0, 5)
	for i in range(count):
		var angle := float(i) * TAU / float(count)
		if direction.length_squared() > 0.01:
			angle = direction.angle() + lerpf(-1.25, 1.25, float(i) / float(maxi(1, count - 1)))
		var ray := Vector2.from_angle(angle)
		var streak := ColorRect.new()
		streak.size = Vector2(14.0 + tier * 2.0, 2.0 + quality)
		streak.color = tint.lightened(0.30)
		streak.mouse_filter = Control.MOUSE_FILTER_IGNORE
		streak.z_index = layer
		streak.rotation = angle
		streak.modulate.a = 0.0
		add_child(streak)
		streak.global_position = center + ray * 8.0
		var tw := streak.create_tween()
		if delay > 0.0: tw.tween_interval(delay)
		tw.tween_property(streak, "modulate:a", 0.9, 0.035)
		tw.tween_property(streak, "global_position", center + ray * (52.0 + tier * 9.0), 0.23).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(streak, "modulate:a", 0.0, 0.23)
		tw.finished.connect(streak.queue_free)
