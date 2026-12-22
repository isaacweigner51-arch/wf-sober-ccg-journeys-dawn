extends Node
# CardArt — single shared art resolver for every screen in the game.
#
# Uses ResourceLoader.exists() + load() so the path works identically in the
# editor, exported PCK, and Android APK (where raw FileAccess on res:// paths
# is unreliable because images are remapped to their imported .ctex forms).

var _cache: Dictionary = {}       # lowercase res:// path -> Texture2D
var _name_to_id: Dictionary = {}  # lowercase card name -> lowercase "jd-###"
var _catalog_loaded: bool = false

# ── catalog ───────────────────────────────────────────────────────────────────

func _ensure_catalog() -> void:
	if _catalog_loaded:
		return
	_catalog_loaded = true
	var file := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Array):
		return
	for entry in parsed:
		if entry is Dictionary:
			var key: String = str(entry.get("name", "")).strip_edges().to_lower()
			var val: String = str(entry.get("id",   "")).strip_edges().to_lower()
			if not key.is_empty() and not val.is_empty():
				_name_to_id[key] = val

# ── loader ────────────────────────────────────────────────────────────────────

func _load_path(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path] as Texture2D
	var exists: bool = ResourceLoader.exists(path, "Texture2D")
	if not exists:
		return null
	var t := load(path) as Texture2D
	if t != null:
		if _cache.size() >= 48:
			_cache.erase(_cache.keys()[0])
		_cache[path] = t
	return t

# Battle-generated portraits are separate from collectible IDs and stats.
func token_key(cd: Dictionary) -> String:
	var name_key := str(cd.get("name", "")).strip_edges().to_lower()
	match name_key:
		"courage volunteer": return "courage_volunteer"
		"courage newcomer": return "courage_newcomer"
		"inspired volunteer": return "inspired_volunteer"
		"sponsee":
			if str(cd.get("rarity", "")) == "Token" or bool(cd.get("is_sponsee", false)):
				return "sponsee"
		"newcomer":
			if str(cd.get("faction", "")) == "Hope": return "hope_newcomer"
			if str(cd.get("display_text", "")).begins_with("A transformed"): return "transformed_newcomer"
	return ""

func _token_portrait(key: String) -> Texture2D:
	# Dedicated portraits can be installed later without another code change.
	var dedicated := _load_path("res://assets/cards/tokens/%s.png" % key)
	if dedicated != null:
		return dedicated
	# Interim portraits from the existing illustrated catalog.
	var ids: Dictionary = {"courage_volunteer": "jd-186", "courage_newcomer": "jd-150", "inspired_volunteer": "jd-160", "sponsee": "jd-078", "hope_newcomer": "jd-192", "transformed_newcomer": "jd-061"}
	var id: String = str(ids.get(key, ""))
	for extension in ["png", "jpg", "jpeg"]:
		var texture := _load_path("res://assets/cards/full/%s.%s" % [id, extension])
		if texture != null:
			return texture
	return null

# ── public API ────────────────────────────────────────────────────────────────

# resolve(cd) is the only function callers should use.
# Pass any card Dictionary — collection, hand, pack pull, deck preview.
# Visual state is derived from synchronized card data, not a local animation flag.
func evolution_art_key(cd: Dictionary) -> String:
	var id := str(cd.get("id", "")).strip_edges().to_lower()
	if not id.begins_with("jd-"):
		_ensure_catalog()
		id = str(_name_to_id.get(str(cd.get("name", "")).strip_edges().to_lower(), ""))
	var token := token_key(cd)
	if not token.is_empty(): id = token
	if id.is_empty(): return ""
	if id == "jd-125":
		var tier := int(cd.get("phoenix_tier", 1))
		if tier >= 10: return id + "-rise9"
		if tier >= 7: return id + "-rise6"
		if tier >= 4: return id + "-rise3"
	if bool(cd.get("evolved", false)): return id + "-evolved"
	return ""

func resolve_evolution(cd: Dictionary) -> Texture2D:
	var key := evolution_art_key(cd)
	if key.is_empty(): return null
	for ext in ["png", "jpg", "jpeg"]:
		var path := "res://assets/cards/evolved/%s.%s" % [key, ext]
		if ResourceLoader.exists(path, "Texture2D"):
			var texture := _load_path(path)
			if texture != null: return texture
	return null

func resolve(cd: Dictionary) -> Texture2D:
	# Academy examples use illustration aliases, never collectible IDs.
	if cd.has("training_portrait") and str(cd.get("rarity", "")) == "Training":
		var portrait := str(cd.get("training_portrait", "")).strip_edges().to_lower()
		if portrait.begins_with("jd-"):
			for ext in ["png", "jpg", "jpeg"]:
				var training_texture := _load_path("res://assets/cards/full/%s.%s" % [portrait, ext])
				if training_texture != null:
					return training_texture
		var training_seed := absi(str(cd.get("name", "Training")).hash()) % 16
		return load("res://assets/cards/art_%02d.png" % training_seed) as Texture2D
	var evolved_art := resolve_evolution(cd)
	if evolved_art != null: return evolved_art
	var key := token_key(cd)
	if not key.is_empty():
		var portrait := _token_portrait(key)
		if portrait != null:
			return portrait
	# Step 1 — "id" field is already a JD-### catalog string.
	var card_id: String = str(cd.get("id", "")).strip_edges().to_lower()
	if card_id == "jd-196":
		var rebuilt_texture: Texture2D = _load_path("res://assets/cards/full/jd-196.png")
		if rebuilt_texture != null:
			return rebuilt_texture

	if card_id == "jd-072":
		var recovery_texture: Texture2D = _load_path("res://assets/cards/full/jd-072.jpg")
		if recovery_texture != null:
			return recovery_texture

	var png_path: String = "res://assets/cards/full/%s.png" % card_id
	var png_texture: Texture2D = _load_path(png_path)
	if png_texture != null:
		return png_texture

	# Step 2 — name → catalog id lookup (deck/hand cards sometimes carry
	# numeric story chapter ids instead of the catalog string).
	_ensure_catalog()
	var card_name: String = str(cd.get("name", "")).strip_edges().to_lower()
	if not card_name.is_empty() and _name_to_id.has(card_name):
		var catalog_id: String = _name_to_id[card_name]
		var path := "res://assets/cards/full/%s.jpg" % catalog_id
		var t := _load_path(path)
		if t != null:
			return t

	# Step 3 — genuinely missing. Log and return placeholder.
	var missing_id: String = card_id if card_id.begins_with("jd-") else \
		str(_name_to_id.get(card_name, "?") if not card_name.is_empty() else "?")
	push_error("[CardArt] MISSING  id=%s" % missing_id)
	print("[CardArt] MISSING  id=%s" % missing_id)
	var seed_value: int = absi(str(cd.get("name", "card")).hash())
	return load("res://assets/cards/art_%02d.png" % (seed_value % 16)) as Texture2D
