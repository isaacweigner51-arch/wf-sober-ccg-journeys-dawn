extends RefCounted

const CLASSES = ["Hope", "Courage", "Serenity", "Purpose"]

const MILESTONES = [[250,100,0],[500,0,2],[750,200,0],[1000,0,5]]

static func add_challenge(p: Dictionary, amount: int) -> void:
	p["challenge_points"] = mini(1000, int(p.get("challenge_points", 0)) + amount)

static func period(cfg: ConfigFile) -> Dictionary:
	var p: Dictionary = cfg.get_value("progression", "state", {})
	var day := int(floor(Time.get_unix_time_from_system() / 86400.0))
	var week := int(floor(float(day + 3) / 7.0))
	if day > int(p.get("day", -1)):
		p.merge({"day":day,"daily_matches":0,"daily_wins":0,"daily_claims":[]}, true)
	if week > int(p.get("week", -1)):
		p.merge({"week":week,"weekly_matches":0,"weekly_wins":0,"weekly_claims":[],"challenge_points":0,"challenge_claims":[],"challenge_classes":[]}, true)
	return p

static func missions(p: Dictionary) -> Array:
	return [
		["daily_matches", "Play 3 matches", 3, 20, 0],
		["daily_wins", "Win 2 matches", 2, 30, 0],
		["daily_matches", "Play 5 matches", 5, 0, 1],
		["weekly_matches", "Play 20 matches", 20, 80, 0],
		["weekly_wins", "Win 10 matches", 10, 0, 3],
		["weekly_matches", "Play 35 matches", 35, 0, 2]]

static func record(cfg: ConfigFile, won: bool, faction: String) -> Dictionary:
	if not CLASSES.has(faction):
		return {}
	var p := period(cfg)
	if int(p.get("daily_matches", 0)) >= 15:
		return {}
	add_challenge(p, 50 if won else 20)
	var classes: Array = p.get("challenge_classes", [])
	if won and not classes.has(faction):
		classes.append(faction)
		add_challenge(p, 75)
	p["challenge_classes"] = classes
	var gold := 10 if won else 5
	var packs := 0
	var xp := 100 if won else 50
	var old_xp := int(p.get("xp", 0))
	p["xp"] = old_xp + xp
	for key in ["daily_matches", "weekly_matches", "matches"]:
		p[key] = int(p.get(key, 0)) + 1
	if won:
		if int(p.get("daily_wins", 0)) == 0: gold += 50
		for key in ["daily_wins", "weekly_wins", "wins"]:
			p[key] = int(p.get(key, 0)) + 1
		if int(p["wins"]) == 1: packs += 1
		if int(p["wins"]) == 100: packs += 5
	var mastery: Dictionary = p.get("mastery", {})
	var old_mastery := int(mastery.get(faction, 0))
	mastery[faction] = old_mastery + xp
	p["mastery"] = mastery
	for level in range(int(old_xp / 500) + 2, int(int(p["xp"]) / 500) + 2):
		if level % 5 == 0: packs += 2
		else: gold += 20
	for level in range(int(old_mastery / 500) + 2, int(int(mastery[faction]) / 500) + 2):
		if level % 5 == 0: packs += 1
	var first: Array = p.get("first_wins", [])
	if won and not first.has(faction):
		first.append(faction)
		gold += 100
	p["first_wins"] = first
	cfg.set_value("progression", "state", p)
	cfg.set_value("economy", "gold", int(cfg.get_value("economy", "gold", 0)) + gold)
	cfg.set_value("economy", "packs", int(cfg.get_value("economy", "packs", 0)) + packs)
	return {"gold":gold,"packs":packs,"special":"+%d Account & Class XP" % xp}
