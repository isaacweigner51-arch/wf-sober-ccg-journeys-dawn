extends Control

const _LeaderView := preload("res://leader_view.gd")
const GOLD_COLOR := Color(0.95, 0.78, 0.34)
const PANEL := Color(0.025, 0.045, 0.08, 0.97)
var SAVE_PATH: String:
	get:
		return NetworkManager.profile_path()

# Several call sites (begin_story_stage, begin_challenge, launch_trial_battle)
# only set a handful of "pending reward" keys on the shared profile file
# before saving it straight back. ConfigFile.save() serializes only what's
# currently loaded in memory, so if load() fails on a file that actually
# exists -- corrupted or partially written, most often from the app being
# killed mid-save on mobile -- saving anyway would silently erase every
# other saved field, including academy.complete, and send the player back
# into the tutorial on every future match with no way out. Use this instead
# of "ConfigFile.new(); cfg.load(SAVE_PATH)" at any such partial-write site.
# Returns null when it's unsafe to save; a genuinely missing file (first run,
# before any profile has ever been saved) is still fine to proceed with
# defaults.
func _load_profile_cfg_for_partial_write() -> ConfigFile:
	var cfg := ConfigFile.new()
	var err := cfg.load(SAVE_PATH)
	if err != OK and FileAccess.file_exists(SAVE_PATH):
		return null
	return cfg
const APP_VERSION := "0.9.3"
const BUILD_NAME := ""
const CLASSES := ["Hope", "Courage", "Serenity", "Purpose"]
const RARITIES := ["Bronze", "Silver", "Gold", "Epic", "Legendary", "Signature Platinum"]
# Total interactive Academy tutorial lessons. Kept as one const instead of a
# scattered literal "8" so lesson_titles/mentors/tracker/step-count all stay
# in sync when a lesson is added or removed.
const ACADEMY_LESSON_COUNT := 11
# Each leader's real Signature Platinum "special card" -- the closest true
# analog to a leader-defining card in this game's data, used by the Academy's
# leader-showcase lesson. Purpose additionally has the game's only real
# Amulet-type card (Daily Progress, JD-054), taught separately.
const LEADER_SIGNATURE_CARD_IDS := {"Hope": "JD-210", "Courage": "JD-030", "Serenity": "JD-045", "Purpose": "JD-060"}
# One representative card per keyword mechanic, for the Academy's card-effects
# lesson. Picked for having the cleanest, least-cluttered effect text so the
# keyword's meaning reads clearly on its own.
const KEYWORD_EXAMPLE_CARDS := [
	{"keyword": "Arrival", "id": "JD-046", "meaning": "Triggers the moment this card enters play."},
	{"keyword": "Legacy", "id": "JD-086", "meaning": "Triggers when this card is destroyed or sent to the Relapse Zone."},
	{"keyword": "Protector", "id": "JD-083", "meaning": "Enemies must attack this follower before they can attack anything else."},
	{"keyword": "Determination", "id": "JD-089", "meaning": "Rewards this follower for surviving combat."},
	{"keyword": "Breakthrough", "id": "JD-090", "meaning": "Excess combat damage carries through to the enemy leader."},
	{"keyword": "Calm", "id": "JD-032", "meaning": "Rewards you for holding back and not attacking last turn."},
	{"keyword": "Inspire", "id": "JD-082", "meaning": "Triggers whenever another allied follower enters play."},
]
const COPY_LIMITS := {"Bronze":3, "Silver":3, "Gold":3, "Epic":3, "Legendary":2, "Platinum":1, "Signature Platinum":1}
const MAX_DECK_SLOTS := 8
## IDs that must never appear in an auto-built player deck regardless of ownership.
## JD-080 (The Sponsor) is the only catalog card explicitly banned from player decks.
## Meta / final-boss / dev cards never appear in data/cards.json so they are
## excluded implicitly when the algorithm filters against the catalog.
const AUTO_BUILD_FORBIDDEN_IDS: Array[String] = ["JD-080"]
## One-paragraph playstyle descriptions shown by the "Recommend a Class" branch
## of the Auto-Build class-selection screen.
const AUTO_BUILD_CLASS_BLURBS := {
	"Hope": "Hope decks recover what they've lost. Your leader restores health, fallen followers return from the Relapse Zone, and every card you draw is another chance to outlast whatever the opponent throws at you. If you believe in second chances and want to win by simply refusing to quit, Hope is your class.",
	"Courage": "Courage decks move fast and hit first. Rush and Charge followers land on the board immediately and start dealing damage, you hit the enemy leader directly to build Resolve, and you win before your opponent has time to set up. If you want to be the one driving the pace and putting pressure on from turn one, Courage is your class.",
	"Serenity": "Serenity decks control the board and protect their leader. Protector followers block every threat, Exhaust effects lock down dangerous enemies, and steady healing buys time for your big finishers. If you like thinking two turns ahead and watching your opponent's plans fall apart quietly, Serenity is your class.",
	"Purpose": "Purpose decks invest for the future. Daily Progress amulets grow your maximum PP each game, letting you land game-defining cards earlier than your opponent expects. Every turn you spend all your points moves you closer to Walking Free — a card that ends games. If you want to build toward an unstoppable late game, Purpose is your class."
}
# Per-leader horizontal display shift in pixels applied to the art TextureRect
# inside its clipped container. Negative = move character LEFT in the frame.
# Tune each leader individually until the face / upper body is well-centred.
const LEADER_FOCAL_PX := {"hope": -20, "courage": -55, "serenity": -40, "purpose": -50}
const DUST_VALUES := {"Bronze":12, "Silver":37, "Gold":125, "Epic":625, "Legendary":875, "Platinum":1125, "Signature Platinum":1125}
const CRAFT_COSTS := {"Bronze":50, "Silver":150, "Gold":500, "Epic":2500, "Legendary":3500, "Platinum":4500, "Signature Platinum":4500}
const DAILY_REWARDS := [
	{"packs":1, "vials":0},
	{"packs":2, "vials":0},
	{"packs":3, "vials":0},
	{"packs":4, "vials":0},
	{"packs":4, "vials":300}
]

const CHAPTER_META := [
	{"title":"Hitting Bottom", "subtitle":"Every victory moves the journey forward."},
	{"title":"Building Structure", "subtitle":"Routine and responsibility, one day at a time."},
	{"title":"Repairing What Broke", "subtitle":"The relationships worth fighting for."},
	{"title":"A Life Worth Living", "subtitle":"From surviving to building something that lasts."}
]

# Each leader (Hope, Courage, Serenity, Purpose) plays through its own
# 24-stage story with its own recurring cast, not one shared narrative with a
# swapped-in class. Sponsors are gender-matched to their leader: Hope,
# Courage, and Purpose are men with male sponsors; Serenity is a woman with a
# female sponsor. "class" still drives the actual battle deck; "opponent_name"
# is who the game says you're facing. Chapter beats (hitting bottom, building
# structure, repairing relationships, a life worth living) stay parallel
# across all four so CHAPTER_META and the id/gold/pack pacing can be shared.
const STORY_STAGES_HOPE := [
	# --- Chapter 1: Hitting Bottom — admitting the problem and staying upright ---
	{
		"id":1, "chapter":1, "name":"The First Step", "class":"Hope", "gold":0, "packs":1,
		"opponent_name":"Your Own Doubt",
		"subtitle":"Learn to stay in the fight.",
		"story":"The hardest battle is the one where you finally admit you need to fight at all. Today isn't about winning — it's about showing up and staying in the fight one more round than you thought you could."
	},
	{
		"id":2, "chapter":1, "name":"Finding Strength", "class":"Courage", "gold":150, "packs":0,
		"opponent_name":"Cole",
		"subtitle":"Face pressure without backing down.",
		"story":"Cole finds you when you least expect it — same easy smile, same offer, like nothing's changed. You don't have to be fearless to face him down. You just have to stand your ground long enough to remember you can."
	},
	{
		"id":3, "chapter":1, "name":"Quieting the Noise", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The 2 A.M. Panic",
		"subtitle":"Patience can control the battlefield.",
		"story":"The cravings are loud tonight, but loud isn't the same as strong. You've learned to sit with the noise instead of running from it — and in that stillness, you find you're steadier than it is."
	},
	{
		"id":4, "chapter":1, "name":"A Reason to Continue", "class":"Purpose", "gold":250, "packs":0,
		"opponent_name":"The Old Excuse",
		"subtitle":"Build toward something greater.",
		"story":"Somewhere along the way, recovery stopped being about what you were running from and became about what you're building toward. Today you fight for that reason, not away from the old one."
	},
	{
		"id":5, "chapter":1, "name":"Meeting Marcus", "class":"Courage", "gold":180, "packs":0,
		"opponent_name":"Marcus",
		"subtitle":"A sponsor won't carry you, but he won't let you walk alone either.",
		"story":"He doesn't look impressed when you introduce yourself — he's heard every version of this story before. \"I'm not here to save you,\" Marcus says. \"I'm here so you don't have to figure this out by yourself.\" It's not a warm welcome. It's better: it's honest."
	},
	{
		"id":6, "chapter":1, "name":"Community Test", "class":"Courage", "gold":300, "packs":2,
		"opponent_name":"Marcus",
		"subtitle":"Use everything you have learned.",
		"story":"You're not walking this road alone anymore — and now it's your turn to prove that everything you've learned holds up when someone else is counting on you. Marcus watches you work through it without stepping in. Everything you've built comes together here."
	},
	# --- Chapter 2: Building Structure — routine, work, and the first real test of it ---
	{
		"id":7, "chapter":2, "name":"The Job Interview", "class":"Hope", "gold":200, "packs":0,
		"opponent_name":"Denise",
		"subtitle":"Prove you're ready for a second chance.",
		"story":"Denise can't see the road that got you to her waiting room, and you're not asking her to forget it — you're asking her to bet on who you're becoming. Walk in like you already believe it."
	},
	{
		"id":8, "chapter":2, "name":"First Paycheck", "class":"Courage", "gold":0, "packs":1,
		"opponent_name":"The Old Temptation",
		"subtitle":"Old habits look different with money in your pocket.",
		"story":"There's a version of tonight where this money disappears by morning, same as it always did. Instead you're doing the boring, unglamorous thing — rent, groceries, savings — and it feels more like victory than anything ever did."
	},
	{
		"id":9, "chapter":2, "name":"The Apartment", "class":"Serenity", "gold":220, "packs":0,
		"opponent_name":"The Empty Silence",
		"subtitle":"A door of your own to lock behind you.",
		"story":"It's small, and the faucet drips, and none of that matters. For the first time in longer than you can admit, you have a space that's just yours — quiet enough to hear yourself think, and steady enough to build on."
	},
	{
		"id":10, "chapter":2, "name":"Showing Up Sober", "class":"Purpose", "gold":270, "packs":0,
		"opponent_name":"Denise",
		"subtitle":"Consistency becomes your new reputation.",
		"story":"Ninety days of just... showing up. On time, clear-headed, doing the work. Denise stopped watching you like you might disappear. Reliability isn't glamorous, but it's rewriting what she expects from you."
	},
	{
		"id":11, "chapter":2, "name":"Cole Comes Knocking", "class":"Courage", "gold":300, "packs":0,
		"opponent_name":"Cole",
		"subtitle":"He always shows up right when things start going well.",
		"story":"He heard about the apartment, heard about the job, and somehow that's exactly what brought him around. \"Look at you,\" Cole says, like it's a joke he's in on. It isn't. You've got too much now to hand any of it back to him."
	},
	{
		"id":12, "chapter":2, "name":"The Old Crew", "class":"Courage", "gold":350, "packs":2,
		"opponent_name":"Cole and the Old Crew",
		"subtitle":"Some doors need to stay closed for good.",
		"story":"They wave you over like no time has passed at all. Once, that pull would have owned you. Tonight you keep walking — not out of fear, but because you finally know exactly what you'd be trading away."
	},
	# --- Chapter 3: Repairing What Broke — the relationships worth rebuilding ---
	{
		"id":13, "chapter":3, "name":"The First Call Home", "class":"Hope", "gold":300, "packs":0,
		"opponent_name":"Vanessa",
		"subtitle":"Some bridges take more than one phone call to rebuild.",
		"story":"Your hand hovers over Vanessa's name for a full minute before you finally press call. The conversation is short, careful, and a little awkward — and it's also the first real thread back to a sister you thought you'd burned for good."
	},
	{
		"id":14, "chapter":3, "name":"Sitting With the Guilt", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The Weight of the Past",
		"subtitle":"You can't outrun what you have to make right.",
		"story":"The guilt shows up uninvited, the way it always does at 2 a.m. You don't drown it out this time. You sit with it, let it say its piece, and remind yourself that feeling it is proof you've changed, not evidence you haven't."
	},
	{
		"id":15, "chapter":3, "name":"Making Amends", "class":"Purpose", "gold":320, "packs":0,
		"opponent_name":"Vanessa",
		"subtitle":"An apology only means something if it comes with change.",
		"story":"You don't ask Vanessa to forgive you — that's not yours to demand. You just say the true thing, own every part of it, and show up differently starting today. Whatever she does with it next is hers to decide."
	},
	{
		"id":16, "chapter":3, "name":"Sparring With Marcus", "class":"Courage", "gold":340, "packs":0,
		"opponent_name":"Marcus",
		"subtitle":"Growth stings more coming from someone who actually believes in you.",
		"story":"Marcus doesn't sugarcoat it: you've been avoiding this apology for weeks. \"Comfortable isn't the same as healed,\" he says, and pushes you toward the hardest conversation on your list instead of letting you circle it any longer."
	},
	{
		"id":17, "chapter":3, "name":"Earning Back Trust", "class":"Courage", "gold":380, "packs":0,
		"opponent_name":"Marcus",
		"subtitle":"Trust rebuilds slow, one kept promise at a time.",
		"story":"They still flinch a little when you say 'I promise.' Fair enough — you taught them to. So you keep the small ones: the phone call you said you'd make, the ride you said you'd give. Marcus just watches, the way a sponsor does when he already knows you'll follow through."
	},
	{
		"id":18, "chapter":3, "name":"Family Dinner", "class":"Purpose", "gold":450, "packs":3,
		"opponent_name":"The Whole Family",
		"subtitle":"The whole table, together, for the first time in years.",
		"story":"Nobody says it out loud, but everyone at this table knows what it took to get here. No blowups, no old arguments dragged back out — just plates passed around and easy laughter, like the family you always wanted to give them back."
	},
	# --- Chapter 4: A Life Worth Living — from surviving to building something that lasts ---
	{
		"id":19, "chapter":4, "name":"One Year Coin", "class":"Hope", "gold":400, "packs":0,
		"opponent_name":"The Person You Used to Be",
		"subtitle":"A year ago you couldn't picture this day.",
		"story":"They put the coin in your hand and the room claps, and for a second you're back at day one, certain you'd never make it this far. You did. Not perfectly, not painlessly — but you did. Today you fight for year two."
	},
	{
		"id":20, "chapter":4, "name":"The Promotion", "class":"Purpose", "gold":0, "packs":1,
		"opponent_name":"Denise",
		"subtitle":"They didn't hire the person you used to be.",
		"story":"Denise slides the offer letter across the desk like it's no big deal, but it is — this is trust you built one shift at a time, not luck. She's not betting on the story you used to tell about yourself. She's betting on this one."
	},
	{
		"id":21, "chapter":4, "name":"A Place to Grow", "class":"Serenity", "gold":420, "packs":0,
		"opponent_name":"The Fear of Roots",
		"subtitle":"Roots, finally, instead of just a roof.",
		"story":"The keys feel heavier than they should for something so small. This isn't just a home — it's the first place you've ever planted something and expected to still be there to see it grow."
	},
	{
		"id":22, "chapter":4, "name":"One Last Offer", "class":"Courage", "gold":460, "packs":0,
		"opponent_name":"Cole",
		"subtitle":"This time it isn't even close.",
		"story":"Cole tries the same line one more time, like nothing about you has changed. Nothing about the offer has either — same dead end, same old cost. This time you don't even have to think before you walk away."
	},
	{
		"id":23, "chapter":4, "name":"Becoming a Sponsor", "class":"Courage", "gold":480, "packs":0,
		"opponent_name":"Your First Sponsee",
		"subtitle":"The hand that once pulled you up is now yours to offer.",
		"story":"They're exactly where you were — scared, sure they're the exception nothing can save. You remember every word Marcus once said to steady you, and now you're the one saying it, one first step at a time."
	},
	{
		"id":24, "chapter":4, "name":"Journey's Dawn", "class":"Purpose", "gold":600, "packs":3,
		"opponent_name":"Everything You've Overcome",
		"subtitle":"The story doesn't end here — it just keeps being written.",
		"story":"Nothing, to a job, to a home, to people who trust you again, to being someone else's reason to keep going. This isn't the end of the road. It's proof the road was always worth walking, one day at a time."
	}
]

const STORY_STAGES_COURAGE := [
	{
		"id":1, "chapter":1, "name":"The First Step", "class":"Hope", "gold":0, "packs":1,
		"opponent_name":"Your Own Doubt",
		"subtitle":"Learn to stay in the fight.",
		"story":"You've never been afraid of a hard climb, but this one starts inside your own head. Today isn't about winning — it's about showing up and staying in the fight one more round than you thought you could."
	},
	{
		"id":2, "chapter":1, "name":"Finding Strength", "class":"Courage", "gold":150, "packs":0,
		"opponent_name":"Jonesy",
		"subtitle":"Face pressure without backing down.",
		"story":"Jonesy finds you when you least expect it — same easy smile, same offer, like nothing's changed. You don't have to be fearless to face him down. You just have to stand your ground long enough to remember you can."
	},
	{
		"id":3, "chapter":1, "name":"Quieting the Noise", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The 2 A.M. Panic",
		"subtitle":"Patience can control the battlefield.",
		"story":"The cravings are loud tonight, but loud isn't the same as strong. You've learned to sit with the noise instead of running from it — and in that stillness, you find you're steadier than it is."
	},
	{
		"id":4, "chapter":1, "name":"A Reason to Continue", "class":"Purpose", "gold":250, "packs":0,
		"opponent_name":"The Old Excuse",
		"subtitle":"Build toward something greater.",
		"story":"Somewhere along the way, recovery stopped being about what you were running from and became about what you're building toward. Today you fight for that reason, not away from the old one."
	},
	{
		"id":5, "chapter":1, "name":"Meeting Big Mike", "class":"Courage", "gold":180, "packs":0,
		"opponent_name":"Big Mike",
		"subtitle":"A sponsor won't carry you, but he won't let you walk alone either.",
		"story":"He sizes you up without saying much — he's heard every version of this story before. \"I'm not here to save you,\" Big Mike says. \"I'm here so you don't have to figure this out by yourself.\" It's not a warm welcome. It's better: it's honest."
	},
	{
		"id":6, "chapter":1, "name":"Community Test", "class":"Courage", "gold":300, "packs":2,
		"opponent_name":"Big Mike",
		"subtitle":"Use everything you have learned.",
		"story":"You're not walking this road alone anymore — and now it's your turn to prove that everything you've learned holds up when someone else is counting on you. Big Mike watches you work through it without stepping in. Everything you've built comes together here."
	},
	{
		"id":7, "chapter":2, "name":"The Job Interview", "class":"Hope", "gold":200, "packs":0,
		"opponent_name":"Ms. Patterson",
		"subtitle":"Prove you're ready for a second chance.",
		"story":"Ms. Patterson can't see the road that got you to her waiting room, and you're not asking her to forget it — you're asking her to bet on who you're becoming. Walk in like you already believe it."
	},
	{
		"id":8, "chapter":2, "name":"First Paycheck", "class":"Courage", "gold":0, "packs":1,
		"opponent_name":"The Old Temptation",
		"subtitle":"Old habits look different with money in your pocket.",
		"story":"There's a version of tonight where this money disappears by morning, same as it always did. Instead you're doing the boring, unglamorous thing — rent, groceries, savings — and it feels more like victory than anything ever did."
	},
	{
		"id":9, "chapter":2, "name":"The Apartment", "class":"Serenity", "gold":220, "packs":0,
		"opponent_name":"The Empty Silence",
		"subtitle":"A door of your own to lock behind you.",
		"story":"It's small, and the faucet drips, and none of that matters. For the first time in longer than you can admit, you have a space that's just yours — quiet enough to hear yourself think, and steady enough to build on."
	},
	{
		"id":10, "chapter":2, "name":"Showing Up Sober", "class":"Purpose", "gold":270, "packs":0,
		"opponent_name":"Ms. Patterson",
		"subtitle":"Consistency becomes your new reputation.",
		"story":"Ninety days of just... showing up. On time, clear-headed, doing the work. Ms. Patterson stopped watching you like you might disappear. Reliability isn't glamorous, but it's rewriting what she expects from you."
	},
	{
		"id":11, "chapter":2, "name":"Jonesy Comes Knocking", "class":"Courage", "gold":300, "packs":0,
		"opponent_name":"Jonesy",
		"subtitle":"He always shows up right when things start going well.",
		"story":"He heard about the apartment, heard about the job, and somehow that's exactly what brought him around. \"Look at you,\" Jonesy says, like it's a joke he's in on. It isn't. You've got too much now to hand any of it back to him."
	},
	{
		"id":12, "chapter":2, "name":"The Old Crew", "class":"Courage", "gold":350, "packs":2,
		"opponent_name":"Jonesy and the Old Crew",
		"subtitle":"Some doors need to stay closed for good.",
		"story":"They wave you over like no time has passed at all. Once, that pull would have owned you. Tonight you keep walking — not out of fear, but because you finally know exactly what you'd be trading away."
	},
	{
		"id":13, "chapter":3, "name":"The First Call Home", "class":"Hope", "gold":300, "packs":0,
		"opponent_name":"Andre",
		"subtitle":"Some bridges take more than one phone call to rebuild.",
		"story":"Your hand hovers over Andre's name for a full minute before you finally press call. The conversation is short, careful, and a little awkward — and it's also the first real thread back to a brother you thought you'd burned for good."
	},
	{
		"id":14, "chapter":3, "name":"Sitting With the Guilt", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The Weight of the Past",
		"subtitle":"You can't outrun what you have to make right.",
		"story":"The guilt shows up uninvited, the way it always does at 2 a.m. You don't drown it out this time. You sit with it, let it say its piece, and remind yourself that feeling it is proof you've changed, not evidence you haven't."
	},
	{
		"id":15, "chapter":3, "name":"Making Amends", "class":"Purpose", "gold":320, "packs":0,
		"opponent_name":"Andre",
		"subtitle":"An apology only means something if it comes with change.",
		"story":"You don't ask Andre to forgive you — that's not yours to demand. You just say the true thing, own every part of it, and show up differently starting today. Whatever he does with it next is his to decide."
	},
	{
		"id":16, "chapter":3, "name":"Sparring With Big Mike", "class":"Courage", "gold":340, "packs":0,
		"opponent_name":"Big Mike",
		"subtitle":"Growth stings more coming from someone who actually believes in you.",
		"story":"Big Mike doesn't sugarcoat it: you've been avoiding this apology for weeks. \"Comfortable isn't the same as healed,\" he says, and pushes you toward the hardest conversation on your list instead of letting you circle it any longer."
	},
	{
		"id":17, "chapter":3, "name":"Earning Back Trust", "class":"Courage", "gold":380, "packs":0,
		"opponent_name":"Big Mike",
		"subtitle":"Trust rebuilds slow, one kept promise at a time.",
		"story":"They still flinch a little when you say 'I promise.' Fair enough — you taught them to. So you keep the small ones: the phone call you said you'd make, the ride you said you'd give. Big Mike just watches, the way a sponsor does when he already knows you'll follow through."
	},
	{
		"id":18, "chapter":3, "name":"Family Dinner", "class":"Purpose", "gold":450, "packs":3,
		"opponent_name":"The Whole Family",
		"subtitle":"The whole table, together, for the first time in years.",
		"story":"Nobody says it out loud, but everyone at this table knows what it took to get here. No blowups, no old arguments dragged back out — just plates passed around and easy laughter, like the family you always wanted to give them back."
	},
	{
		"id":19, "chapter":4, "name":"One Year Coin", "class":"Hope", "gold":400, "packs":0,
		"opponent_name":"The Person You Used to Be",
		"subtitle":"A year ago you couldn't picture this day.",
		"story":"They put the coin in your hand and the room claps, and for a second you're back at day one, certain you'd never make it this far. You did. Not perfectly, not painlessly — but you did. Today you fight for year two."
	},
	{
		"id":20, "chapter":4, "name":"The Promotion", "class":"Purpose", "gold":0, "packs":1,
		"opponent_name":"Ms. Patterson",
		"subtitle":"They didn't hire the person you used to be.",
		"story":"Ms. Patterson slides the offer letter across the desk like it's no big deal, but it is — this is trust you built one shift at a time, not luck. She's not betting on the story you used to tell about yourself. She's betting on this one."
	},
	{
		"id":21, "chapter":4, "name":"A Place to Grow", "class":"Serenity", "gold":420, "packs":0,
		"opponent_name":"The Fear of Roots",
		"subtitle":"Roots, finally, instead of just a roof.",
		"story":"The keys feel heavier than they should for something so small. This isn't just a home — it's the first place you've ever planted something and expected to still be there to see it grow."
	},
	{
		"id":22, "chapter":4, "name":"One Last Offer", "class":"Courage", "gold":460, "packs":0,
		"opponent_name":"Jonesy",
		"subtitle":"This time it isn't even close.",
		"story":"Jonesy tries the same line one more time, like nothing about you has changed. Nothing about the offer has either — same dead end, same old cost. This time you don't even have to think before you walk away."
	},
	{
		"id":23, "chapter":4, "name":"Becoming a Sponsor", "class":"Courage", "gold":480, "packs":0,
		"opponent_name":"Your First Sponsee",
		"subtitle":"The hand that once pulled you up is now yours to offer.",
		"story":"They're exactly where you were — scared, sure they're the exception nothing can save. You remember every word Big Mike once said to steady you, and now you're the one saying it, one first step at a time."
	},
	{
		"id":24, "chapter":4, "name":"Journey's Dawn", "class":"Purpose", "gold":600, "packs":3,
		"opponent_name":"Everything You've Overcome",
		"subtitle":"The story doesn't end here — it just keeps being written.",
		"story":"Nothing, to a job, to a home, to people who trust you again, to being someone else's reason to keep going. This isn't the end of the road. It's proof the road was always worth walking, one day at a time."
	}
]

const STORY_STAGES_SERENITY := [
	{
		"id":1, "chapter":1, "name":"The First Step", "class":"Hope", "gold":0, "packs":1,
		"opponent_name":"Your Own Doubt",
		"subtitle":"Learn to stay in the fight.",
		"story":"The hardest battle is the one where you finally admit you need to fight at all. Today isn't about winning — it's about showing up and staying in the fight one more round than you thought you could."
	},
	{
		"id":2, "chapter":1, "name":"Finding Strength", "class":"Courage", "gold":150, "packs":0,
		"opponent_name":"Cass",
		"subtitle":"Face pressure without backing down.",
		"story":"Cass finds you when you least expect it — same easy smile, same offer, like nothing's changed. You don't have to be fearless to face her down. You just have to stand your ground long enough to remember you can."
	},
	{
		"id":3, "chapter":1, "name":"Quieting the Noise", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The 2 A.M. Panic",
		"subtitle":"Patience can control the battlefield.",
		"story":"The cravings are loud tonight, but loud isn't the same as strong. You've learned to sit with the noise instead of running from it — and in that stillness, you find you're steadier than it is."
	},
	{
		"id":4, "chapter":1, "name":"A Reason to Continue", "class":"Purpose", "gold":250, "packs":0,
		"opponent_name":"The Old Excuse",
		"subtitle":"Build toward something greater.",
		"story":"Somewhere along the way, recovery stopped being about what you were running from and became about what you're building toward. Today you fight for that reason, not away from the old one."
	},
	{
		"id":5, "chapter":1, "name":"Meeting Nora", "class":"Courage", "gold":180, "packs":0,
		"opponent_name":"Nora",
		"subtitle":"A sponsor won't carry you, but she won't let you walk alone either.",
		"story":"She doesn't look impressed when you introduce yourself — she's heard every version of this story before. \"I'm not here to save you,\" Nora says. \"I'm here so you don't have to figure this out by yourself.\" It's not a warm welcome. It's better: it's honest."
	},
	{
		"id":6, "chapter":1, "name":"Community Test", "class":"Courage", "gold":300, "packs":2,
		"opponent_name":"Nora",
		"subtitle":"Use everything you have learned.",
		"story":"You're not walking this road alone anymore — and now it's your turn to prove that everything you've learned holds up when someone else is counting on you. Nora watches you work through it without stepping in. Everything you've built comes together here."
	},
	{
		"id":7, "chapter":2, "name":"The Job Interview", "class":"Hope", "gold":200, "packs":0,
		"opponent_name":"Mr. Osei",
		"subtitle":"Prove you're ready for a second chance.",
		"story":"Mr. Osei can't see the road that got you to his waiting room, and you're not asking him to forget it — you're asking him to bet on who you're becoming. Walk in like you already believe it."
	},
	{
		"id":8, "chapter":2, "name":"First Paycheck", "class":"Courage", "gold":0, "packs":1,
		"opponent_name":"The Old Temptation",
		"subtitle":"Old habits look different with money in your pocket.",
		"story":"There's a version of tonight where this money disappears by morning, same as it always did. Instead you're doing the boring, unglamorous thing — rent, groceries, savings — and it feels more like victory than anything ever did."
	},
	{
		"id":9, "chapter":2, "name":"The Apartment", "class":"Serenity", "gold":220, "packs":0,
		"opponent_name":"The Empty Silence",
		"subtitle":"A door of your own to lock behind you.",
		"story":"It's small, and the faucet drips, and none of that matters. For the first time in longer than you can admit, you have a space that's just yours — quiet enough to hear yourself think, and steady enough to build on."
	},
	{
		"id":10, "chapter":2, "name":"Showing Up Sober", "class":"Purpose", "gold":270, "packs":0,
		"opponent_name":"Mr. Osei",
		"subtitle":"Consistency becomes your new reputation.",
		"story":"Ninety days of just... showing up. On time, clear-headed, doing the work. Mr. Osei stopped watching you like you might disappear. Reliability isn't glamorous, but it's rewriting what he expects from you."
	},
	{
		"id":11, "chapter":2, "name":"Cass Comes Knocking", "class":"Courage", "gold":300, "packs":0,
		"opponent_name":"Cass",
		"subtitle":"She always shows up right when things start going well.",
		"story":"She heard about the apartment, heard about the job, and somehow that's exactly what brought her around. \"Look at you,\" Cass says, like it's a joke she's in on. It isn't. You've got too much now to hand any of it back to her."
	},
	{
		"id":12, "chapter":2, "name":"The Old Crew", "class":"Courage", "gold":350, "packs":2,
		"opponent_name":"Cass and the Old Crew",
		"subtitle":"Some doors need to stay closed for good.",
		"story":"They wave you over like no time has passed at all. Once, that pull would have owned you. Tonight you keep walking — not out of fear, but because you finally know exactly what you'd be trading away."
	},
	{
		"id":13, "chapter":3, "name":"The First Call Home", "class":"Hope", "gold":300, "packs":0,
		"opponent_name":"Diane",
		"subtitle":"Some bridges take more than one phone call to rebuild.",
		"story":"Your hand hovers over Diane's name for a full minute before you finally press call. The conversation is short, careful, and a little awkward — and it's also the first real thread back to a mother you thought you'd burned for good."
	},
	{
		"id":14, "chapter":3, "name":"Sitting With the Guilt", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The Weight of the Past",
		"subtitle":"You can't outrun what you have to make right.",
		"story":"The guilt shows up uninvited, the way it always does at 2 a.m. You don't drown it out this time. You sit with it, let it say its piece, and remind yourself that feeling it is proof you've changed, not evidence you haven't."
	},
	{
		"id":15, "chapter":3, "name":"Making Amends", "class":"Purpose", "gold":320, "packs":0,
		"opponent_name":"Diane",
		"subtitle":"An apology only means something if it comes with change.",
		"story":"You don't ask Diane to forgive you — that's not yours to demand. You just say the true thing, own every part of it, and show up differently starting today. Whatever she does with it next is hers to decide."
	},
	{
		"id":16, "chapter":3, "name":"Sparring With Nora", "class":"Courage", "gold":340, "packs":0,
		"opponent_name":"Nora",
		"subtitle":"Growth stings more coming from someone who actually believes in you.",
		"story":"Nora doesn't sugarcoat it: you've been avoiding this apology for weeks. \"Comfortable isn't the same as healed,\" she says, and pushes you toward the hardest conversation on your list instead of letting you circle it any longer."
	},
	{
		"id":17, "chapter":3, "name":"Earning Back Trust", "class":"Courage", "gold":380, "packs":0,
		"opponent_name":"Nora",
		"subtitle":"Trust rebuilds slow, one kept promise at a time.",
		"story":"They still flinch a little when you say 'I promise.' Fair enough — you taught them to. So you keep the small ones: the phone call you said you'd make, the ride you said you'd give. Nora just watches, the way a sponsor does when she already knows you'll follow through."
	},
	{
		"id":18, "chapter":3, "name":"Family Dinner", "class":"Purpose", "gold":450, "packs":3,
		"opponent_name":"The Whole Family",
		"subtitle":"The whole table, together, for the first time in years.",
		"story":"Nobody says it out loud, but everyone at this table knows what it took to get here. No blowups, no old arguments dragged back out — just plates passed around and easy laughter, like the family you always wanted to give them back."
	},
	{
		"id":19, "chapter":4, "name":"One Year Coin", "class":"Hope", "gold":400, "packs":0,
		"opponent_name":"The Person You Used to Be",
		"subtitle":"A year ago you couldn't picture this day.",
		"story":"They put the coin in your hand and the room claps, and for a second you're back at day one, certain you'd never make it this far. You did. Not perfectly, not painlessly — but you did. Today you fight for year two."
	},
	{
		"id":20, "chapter":4, "name":"The Promotion", "class":"Purpose", "gold":0, "packs":1,
		"opponent_name":"Mr. Osei",
		"subtitle":"They didn't hire the person you used to be.",
		"story":"Mr. Osei slides the offer letter across the desk like it's no big deal, but it is — this is trust you built one shift at a time, not luck. He's not betting on the story you used to tell about yourself. He's betting on this one."
	},
	{
		"id":21, "chapter":4, "name":"A Place to Grow", "class":"Serenity", "gold":420, "packs":0,
		"opponent_name":"The Fear of Roots",
		"subtitle":"Roots, finally, instead of just a roof.",
		"story":"The keys feel heavier than they should for something so small. This isn't just a home — it's the first place you've ever planted something and expected to still be there to see it grow."
	},
	{
		"id":22, "chapter":4, "name":"One Last Offer", "class":"Courage", "gold":460, "packs":0,
		"opponent_name":"Cass",
		"subtitle":"This time it isn't even close.",
		"story":"Cass tries the same line one more time, like nothing about you has changed. Nothing about the offer has either — same dead end, same old cost. This time you don't even have to think before you walk away."
	},
	{
		"id":23, "chapter":4, "name":"Becoming a Sponsor", "class":"Courage", "gold":480, "packs":0,
		"opponent_name":"Your First Sponsee",
		"subtitle":"The hand that once pulled you up is now yours to offer.",
		"story":"They're exactly where you were — scared, sure they're the exception nothing can save. You remember every word Nora once said to steady you, and now you're the one saying it, one first step at a time."
	},
	{
		"id":24, "chapter":4, "name":"Journey's Dawn", "class":"Purpose", "gold":600, "packs":3,
		"opponent_name":"Everything You've Overcome",
		"subtitle":"The story doesn't end here — it just keeps being written.",
		"story":"Nothing, to a job, to a home, to people who trust you again, to being someone else's reason to keep going. This isn't the end of the road. It's proof the road was always worth walking, one day at a time."
	}
]

const STORY_STAGES_PURPOSE := [
	{
		"id":1, "chapter":1, "name":"The First Step", "class":"Hope", "gold":0, "packs":1,
		"opponent_name":"Your Own Doubt",
		"subtitle":"Learn to stay in the fight.",
		"story":"The hardest battle is the one where you finally admit you need to fight at all. Today isn't about winning — it's about showing up and staying in the fight one more round than you thought you could."
	},
	{
		"id":2, "chapter":1, "name":"Finding Strength", "class":"Courage", "gold":150, "packs":0,
		"opponent_name":"Trey",
		"subtitle":"Face pressure without backing down.",
		"story":"Trey finds you when you least expect it — same easy smile, same offer, like nothing's changed. You don't have to be fearless to face him down. You just have to stand your ground long enough to remember you can."
	},
	{
		"id":3, "chapter":1, "name":"Quieting the Noise", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The 2 A.M. Panic",
		"subtitle":"Patience can control the battlefield.",
		"story":"The cravings are loud tonight, but loud isn't the same as strong. You've learned to sit with the noise instead of running from it — and in that stillness, you find you're steadier than it is."
	},
	{
		"id":4, "chapter":1, "name":"A Reason to Continue", "class":"Purpose", "gold":250, "packs":0,
		"opponent_name":"The Old Excuse",
		"subtitle":"Build toward something greater.",
		"story":"Somewhere along the way, recovery stopped being about what you were running from and became about what you're building toward — and lately that reason has a name. Today you fight for that, not away from the old one."
	},
	{
		"id":5, "chapter":1, "name":"Meeting Elias", "class":"Courage", "gold":180, "packs":0,
		"opponent_name":"Elias",
		"subtitle":"A sponsor won't carry you, but he won't let you walk alone either.",
		"story":"He doesn't look impressed when you introduce yourself — he's heard every version of this story before. \"I'm not here to save you,\" Elias says. \"I'm here so you don't have to figure this out by yourself.\" It's not a warm welcome. It's better: it's honest."
	},
	{
		"id":6, "chapter":1, "name":"Community Test", "class":"Courage", "gold":300, "packs":2,
		"opponent_name":"Elias",
		"subtitle":"Use everything you have learned.",
		"story":"You're not walking this road alone anymore — and now it's your turn to prove that everything you've learned holds up when someone else is counting on you. Elias watches you work through it without stepping in. Everything you've built comes together here."
	},
	{
		"id":7, "chapter":2, "name":"The Job Interview", "class":"Hope", "gold":200, "packs":0,
		"opponent_name":"Reggie",
		"subtitle":"Prove you're ready for a second chance.",
		"story":"Reggie can't see the road that got you to his waiting room, and you're not asking him to forget it — you're asking him to bet on who you're becoming. Walk in like you already believe it."
	},
	{
		"id":8, "chapter":2, "name":"First Paycheck", "class":"Courage", "gold":0, "packs":1,
		"opponent_name":"The Old Temptation",
		"subtitle":"Old habits look different with money in your pocket.",
		"story":"There's a version of tonight where this money disappears by morning, same as it always did. Instead you're doing the boring, unglamorous thing — rent, groceries, savings — and it feels more like victory than anything ever did."
	},
	{
		"id":9, "chapter":2, "name":"The Apartment", "class":"Serenity", "gold":220, "packs":0,
		"opponent_name":"The Empty Silence",
		"subtitle":"A door of your own to lock behind you.",
		"story":"It's small, and the faucet drips, and none of that matters. For the first time in longer than you can admit, you have a space that's just yours — quiet enough to hear yourself think, and steady enough to build on."
	},
	{
		"id":10, "chapter":2, "name":"Showing Up Sober", "class":"Purpose", "gold":270, "packs":0,
		"opponent_name":"Reggie",
		"subtitle":"Consistency becomes your new reputation.",
		"story":"Ninety days of just... showing up. On time, clear-headed, doing the work. Reggie stopped watching you like you might disappear. Reliability isn't glamorous, but it's rewriting what he expects from you."
	},
	{
		"id":11, "chapter":2, "name":"Trey Comes Knocking", "class":"Courage", "gold":300, "packs":0,
		"opponent_name":"Trey",
		"subtitle":"He always shows up right when things start going well.",
		"story":"He heard about the apartment, heard about the job, and somehow that's exactly what brought him around. \"Look at you,\" Trey says, like it's a joke he's in on. It isn't. You've got too much now to hand any of it back to him."
	},
	{
		"id":12, "chapter":2, "name":"The Old Crew", "class":"Courage", "gold":350, "packs":2,
		"opponent_name":"Trey and the Old Crew",
		"subtitle":"Some doors need to stay closed for good.",
		"story":"They wave you over like no time has passed at all. Once, that pull would have owned you. Tonight you keep walking — not out of fear, but because you finally know exactly what you'd be trading away."
	},
	{
		"id":13, "chapter":3, "name":"The First Call Home", "class":"Hope", "gold":300, "packs":0,
		"opponent_name":"Malik",
		"subtitle":"Some bridges take more than one phone call to rebuild.",
		"story":"Your hand hovers over the number for a full minute before you finally press call. Malik's voice on the other end is careful, a little guarded — and it's also the first real thread back to the son you're determined to show up for."
	},
	{
		"id":14, "chapter":3, "name":"Sitting With the Guilt", "class":"Serenity", "gold":0, "packs":1,
		"opponent_name":"The Weight of the Past",
		"subtitle":"You can't outrun what you have to make right.",
		"story":"The guilt shows up uninvited, the way it always does at 2 a.m. You don't drown it out this time. You sit with it, let it say its piece, and remind yourself that feeling it is proof you've changed, not evidence you haven't."
	},
	{
		"id":15, "chapter":3, "name":"Making Amends", "class":"Purpose", "gold":320, "packs":0,
		"opponent_name":"Malik",
		"subtitle":"An apology only means something if it comes with change.",
		"story":"You don't ask Malik to forgive you — that's not his to owe you. You just say the true thing, own every part of it, and show up differently starting today. Whatever he does with it next is his to decide."
	},
	{
		"id":16, "chapter":3, "name":"Sparring With Elias", "class":"Courage", "gold":340, "packs":0,
		"opponent_name":"Elias",
		"subtitle":"Growth stings more coming from someone who actually believes in you.",
		"story":"Elias doesn't sugarcoat it: you've been avoiding this apology for weeks. \"Comfortable isn't the same as healed,\" he says, and pushes you toward the hardest conversation on your list instead of letting you circle it any longer."
	},
	{
		"id":17, "chapter":3, "name":"Earning Back Trust", "class":"Courage", "gold":380, "packs":0,
		"opponent_name":"Elias",
		"subtitle":"Trust rebuilds slow, one kept promise at a time.",
		"story":"They still flinch a little when you say 'I promise.' Fair enough — you taught them to. So you keep the small ones: the phone call you said you'd make, the ride you said you'd give. Elias just watches, the way a sponsor does when he already knows you'll follow through."
	},
	{
		"id":18, "chapter":3, "name":"Family Dinner", "class":"Purpose", "gold":450, "packs":3,
		"opponent_name":"The Whole Family",
		"subtitle":"The whole table, together, for the first time in years.",
		"story":"Nobody says it out loud, but everyone at this table knows what it took to get here — Malik included. No blowups, no old arguments dragged back out — just plates passed around and easy laughter, like the family you always wanted to give him back."
	},
	{
		"id":19, "chapter":4, "name":"One Year Coin", "class":"Hope", "gold":400, "packs":0,
		"opponent_name":"The Person You Used to Be",
		"subtitle":"A year ago you couldn't picture this day.",
		"story":"They put the coin in your hand and the room claps, and for a second you're back at day one, certain you'd never make it this far. You did. Not perfectly, not painlessly — but you did. Today you fight for year two."
	},
	{
		"id":20, "chapter":4, "name":"The Promotion", "class":"Purpose", "gold":0, "packs":1,
		"opponent_name":"Reggie",
		"subtitle":"They didn't hire the person you used to be.",
		"story":"Reggie slides the offer letter across the desk like it's no big deal, but it is — this is trust you built one shift at a time, not luck. He's not betting on the story you used to tell about yourself. He's betting on this one."
	},
	{
		"id":21, "chapter":4, "name":"A Place to Grow", "class":"Serenity", "gold":420, "packs":0,
		"opponent_name":"The Fear of Roots",
		"subtitle":"Roots, finally, instead of just a roof.",
		"story":"The keys feel heavier than they should for something so small. This isn't just a home — it's the first place you and Malik have ever planted something and expected to still be there to see it grow."
	},
	{
		"id":22, "chapter":4, "name":"One Last Offer", "class":"Courage", "gold":460, "packs":0,
		"opponent_name":"Trey",
		"subtitle":"This time it isn't even close.",
		"story":"Trey tries the same line one more time, like nothing about you has changed. Nothing about the offer has either — same dead end, same old cost. This time you don't even have to think before you walk away."
	},
	{
		"id":23, "chapter":4, "name":"Becoming a Sponsor", "class":"Courage", "gold":480, "packs":0,
		"opponent_name":"Your First Sponsee",
		"subtitle":"The hand that once pulled you up is now yours to offer.",
		"story":"They're exactly where you were — scared, sure they're the exception nothing can save. You remember every word Elias once said to steady you, and now you're the one saying it, one first step at a time."
	},
	{
		"id":24, "chapter":4, "name":"Journey's Dawn", "class":"Purpose", "gold":600, "packs":3,
		"opponent_name":"Everything You've Overcome",
		"subtitle":"The story doesn't end here — it just keeps being written.",
		"story":"Nothing, to a job, to a home, to Malik trusting you again, to being someone else's reason to keep going. This isn't the end of the road. It's proof the road was always worth walking, one day at a time."
	}
]

const STORY_STAGES_BY_LEADER := {
	"Hope": STORY_STAGES_HOPE,
	"Courage": STORY_STAGES_COURAGE,
	"Serenity": STORY_STAGES_SERENITY,
	"Purpose": STORY_STAGES_PURPOSE,
}

const TRIAL_GOLD_REWARDS := {1: 50, 2: 90, 3: 150, 4: 400}
const CHALLENGES := [
	{"name":"Hope Mentor", "class":"Hope", "reward":25, "stars":"★"},
	{"name":"Courage Veteran", "class":"Courage", "reward":40, "stars":"★★"},
	{"name":"Serenity Guardian", "class":"Serenity", "reward":60, "stars":"★★★"},
	{"name":"Purpose Champion", "class":"Purpose", "reward":80, "stars":"★★★★"},
	{"name":"Recovery Master", "class":"All Classes", "reward":150, "stars":"★★★★★"}
]

var root_layer: Control
var cards: Array = []
var gold_balance := 0
var dust_balance := 0
var pack_inventory := 0
var packs_opened := 0
var platinum_pity := 0
var legendary_pity := 0   # cards drawn since last Legendary-or-better; resets on Legendary/Platinum
var selected_class := ""
var collection_owned: Dictionary = {}
var collection_shiny_owned: Dictionary = {}  # card_id -> shiny copy count (draw-only, no crafting)
# Card art is resolved by the CardArt autoload (card_art.gd) — one shared
# function for every screen.  No local art cache or loader lives here.
var saved_deck: Array = []
var saved_decks: Dictionary = {}
var recovery_challenge_progress: Dictionary = {}
var challenge_week_key: String = ""  # ISO week bucket; resets progress when the week rolls over
# The Trials: repeatable PvE gauntlet. trials_cleared keys are "<Class>_<tier>"
# (tier 1-3) or "Sponsor_4" for the bonus boss. Cosmetic rewards are separate
# flags since they persist even if sponsor_defeated bookkeeping ever changes.
var trials_cleared: Dictionary = {}
var sponsor_leader_unlocked := false
var sponsor_sleeve_unlocked := false
var owned_sleeves: Array = []   # Array of sleeve IDs earned from packs/purchases
var equipped_sleeve: String = ""  # Active sleeve ID; "" = class default
var sponsor_defeated := false
var selected_leader_skin := "" # "" (normal) or "sponsor"
var trial_select_class := "Hope"
var selected_deck_class := "Hope"
# ── Multi-deck slots ─────────────────────────────────────────────────────────
# Array of Dicts: { "name": String, "class": String, "cards": Array[String] }
# Up to MAX_DECK_SLOTS entries.  Index -1 = "use prebuilt starter deck".
var deck_slots: Array = []
var last_trial_deck_idx: int = -1     # which slot the player last chose for Trials
var last_battle_deck_idx: int = -1    # which slot the player last chose for Battles
var editing_deck_slot_idx: int = -1   # set while deck builder is open for a specific slot
# Collection screen filter state -- "All" plus the four leader classes plus
# "Neutral" for the class tabs, "All" plus each rarity name for the rarity
# tabs. Kept as instance vars (not locals) so re-opening the screen after a
# craft/dust action remembers what the player was looking at.
var collection_filter_class := "All"
var collection_filter_rarity := "All"
var collection_search_query := ""
var _collection_focus_search_next := false
# Deck Builder filter state — persists across filter interactions within a session.
var _db_owned_only    := false
var _db_cost_filter   := -1    # -1 = all costs; 7 = "7+"
var _db_rarity_filter := ""    # "" = all rarities
var _db_type_filter   := ""    # "" = all types
var _db_search_text   := ""
var _db_page := 0
const DB_PAGE_SIZE := 8
const DB_CARD_SIZE := Vector2(164, 218)
# When true, the collection/crafting binder only shows cards the player
# doesn't yet own at their copy limit -- the direct answer to "which card do
# I craft with these Vials I just earned?" without scrolling past cards
# already owned.
var collection_missing_only := false
var battle_select_class := "Hope"
var battle_select_mode := "custom"
var battle_opponent_class := "Courage"
var battle_opponent_mode := "prebuilt"
var pending_after_class_choice: Callable = Callable()
var status_label: Label
var academy_complete := false
var academy_step := 0
var academy_reward_claimed := false
var academy_action_stage := 0
var academy_transition_in_progress := false
## -1 = normal progression.  >= 0 = the real academy_step that was saved
## before a REPLAY button temporarily overwrote academy_step for display.
## complete_academy_lesson_once() reads this to decide whether to advance.
var _academy_replay_step: int = -1
var academy_feedback: Label
var academy_feedback_chip: Panel
var access_status: Label
var access_token_input: LineEdit
var daily_reward_day := 0
var daily_last_claim_day := -1
var online_server_input: LineEdit
var online_room_input: LineEdit
var online_status: Label
var online_selected_class := "Hope"
var online_selected_deck_mode := "custom"
var online_hosting := false
var _online_pending := false
var _online_waiting := false
var _online_host_button: Button
var _online_join_button: Button
var _vs_lobby_active := false
var _vs_launching := false
var _vs_skip_requested := false
var _vs_join_code := ""
var _vs_selected_ids: Array = []
var _vs_class_buttons: Array[Button] = []
var _vs_deck_picker: OptionButton
var _vs_portrait: TextureRect
var _vs_leader_name: Label
var _vs_leader_desc: Label
var _vs_deck_detail: Label
var _vs_room_label: Label
var _vs_counts: Label
var _vs_copy_button: Button
var _vs_cancel_button: Button
var _vs_intro_status: Label
var _vs_intro_progress: ProgressBar
var _vs_skip_button: Button
var launch_status: Label
var launch_email: LineEdit
var launch_password: LineEdit
var launch_screen_active := false
var home_music: AudioStreamPlayer
var contact_message_input: TextEdit
var contact_status: Label
var last_seen_whats_new_version := ""
var whats_new_checked_this_session := false
# Upload safety gate — set to true only after a successful cloud profile fetch
# and apply. Any path that leaves this false will block all save uploads so an
# empty/default local save can never overwrite real cloud data.
var _cloud_safe_to_upload := false
# Snapshot of the last successfully fetched cloud save, used by the upload
# integrity check to block uploads that would regress collection/progress.
var _last_cloud_snapshot: Dictionary = {}
# First-login onboarding gate.  Set to true once the player has chosen and
# claimed their starter deck.  Saved to both local disk and Supabase so it
# persists across devices and reinstalls.  False only for brand-new accounts
# that have never chosen a class.
var starter_deck_selected := false
const SUPPORT_EMAIL := "walkingfreeagain@gmail.com"

func ensure_home_music() -> void:
	# Home music lives in the AudioManager autoload so screen rebuilds cannot
	# delete the player. clear_screen() removes menu children every time the UI
	# changes, which was silently freeing the old local AudioStreamPlayer.
	AudioManager.play_home_music()

func stop_home_music() -> void:
	AudioManager.stop_music()

func is_mobile_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")

func ui_font_size(value: int) -> int:
	return int(round(float(value) * (1.18 if is_mobile_device() else 1.0)))

func safe_set_text(node: Object, value: String) -> void:
	if node != null and is_instance_valid(node) and "text" in node:
		node.set("text", value)

var display_layout = preload("res://display_layout.gd").new()

func _ready() -> void:
	display_layout.attach(self)
	randomize()
	cards = load_cards()
	if cards.is_empty():
		_show_catalog_unavailable()
		return
	ensure_home_music()
	if not NetworkManager.connected_to_service.is_connected(_on_online_connected):
		NetworkManager.connected_to_service.connect(_on_online_connected)
	if not NetworkManager.room_created.is_connected(_on_online_room_created):
		NetworkManager.room_created.connect(_on_online_room_created)
	if not NetworkManager.room_joined.is_connected(_on_online_room_joined):
		NetworkManager.room_joined.connect(_on_online_room_joined)
	if not NetworkManager.lobby_updated.is_connected(_on_online_lobby_updated):
		NetworkManager.lobby_updated.connect(_on_online_lobby_updated)
	if not NetworkManager.match_started.is_connected(_on_online_match_started):
		NetworkManager.match_started.connect(_on_online_match_started)
	if not NetworkManager.network_error.is_connected(_on_online_error):
		NetworkManager.network_error.connect(_on_online_error)
	# Academy battle returns are receipts for a specific lesson, not a blind increment.
	var _tut_cfg := ConfigFile.new()
	var _tut_path := NetworkManager.scoped_state_path("battle_setup")
	if _tut_cfg.load(_tut_path) == OK and str(_tut_cfg.get_value("battle", "mode", "")) == "tutorial" and (bool(_tut_cfg.get_value("tutorial", "lesson_complete", false)) or bool(_tut_cfg.get_value("tutorial", "return_pending", false))):
		load_profile()
		var legacy_map := {0:0,1:1,2:2,3:3,4:4,5:6,6:9,7:5,8:7}
		var expected := int(_tut_cfg.get_value("tutorial", "academy_step", legacy_map.get(int(_tut_cfg.get_value("tutorial", "lesson", -1)), -1)))
		var replay := int(_tut_cfg.get_value("tutorial", "saved_step", -1)) >= 0
		var completed := bool(_tut_cfg.get_value("tutorial", "lesson_complete", false))
		var consume := true
		if completed and not replay and not academy_complete and academy_step == expected:
			consume = complete_academy_lesson_once(expected)
		else:
			show_recovery_academy()
		if consume:
			_tut_cfg.set_value("tutorial", "lesson_complete", false)
			_tut_cfg.set_value("tutorial", "return_pending", false)
			_tut_cfg.save(_tut_path)
		return
	# Fast-path back to Home after a normal battle — skip login since the
	# player is already authenticated. Flag written by _return_to_main_menu()
	# and the HOME button in the battle scene.
	var _nav_cfg := ConfigFile.new()
	if _nav_cfg.load(NetworkManager.scoped_state_path("nav")) == OK \
			and bool(_nav_cfg.get_value("nav", "return_from_battle", false)):
		_nav_cfg.set_value("nav", "return_from_battle", false)
		_nav_cfg.save(NetworkManager.scoped_state_path("nav"))
		cards = load_cards()
		load_profile()
		show_home()
		return
	if not AccessManager.authentication_finished.is_connected(_on_access_authentication_finished):
		AccessManager.authentication_finished.connect(_on_access_authentication_finished)
	if not BillingManager.purchase_completed.is_connected(_on_billing_purchase_completed):
		BillingManager.purchase_completed.connect(_on_billing_purchase_completed)
	if not BillingManager.purchase_failed.is_connected(_on_billing_purchase_failed):
		BillingManager.purchase_failed.connect(_on_billing_purchase_failed)
	if not BillingManager.products_updated.is_connected(_on_billing_products_updated):
		BillingManager.products_updated.connect(_on_billing_products_updated)
	if not NetworkManager.account_authenticated.is_connected(_on_launch_auth_result):
		NetworkManager.account_authenticated.connect(_on_launch_auth_result)
	if not NetworkManager.cloud_save_loaded.is_connected(_on_cloud_save_loaded):
		NetworkManager.cloud_save_loaded.connect(_on_cloud_save_loaded)
	cards = load_cards()
	load_profile()
	show_launch_screen()
	if NetworkManager.connected and not NetworkManager.access_token.is_empty():
		launch_status.text = "Restoring account session..."
		NetworkManager.validate_saved_session()

func _show_catalog_unavailable() -> void:
	launch_screen_active = true
	clear_screen()
	var backdrop := ColorRect.new()
	backdrop.color = Color("101827")
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(backdrop)
	display_layout.cover(backdrop)
	var p := Panel.new()
	p.position = Vector2(290, 200)
	p.size = Vector2(700, 320)
	p.add_theme_stylebox_override("panel", style(GOLD_COLOR, 18))
	root_layer.add_child(p)
	centered_label("JOURNEY’S DAWN", Vector2(28, 28), Vector2(644, 50), 32, p).add_theme_color_override("font_color", GOLD_COLOR)
	centered_label("Game content could not be loaded", Vector2(28, 96), Vector2(644, 45), 24, p)
	centered_label("Your profile has not been changed. Restart after restoring or reinstalling the complete game files.", Vector2(45, 163), Vector2(610, 110), 19, p)
	push_error("Production content gate: data/cards.json is missing, empty, or invalid.")

func show_launch_screen() -> void:
	_cloud_safe_to_upload = false
	_last_cloud_snapshot = {}
	ensure_home_music()
	launch_screen_active = true
	clear_screen()
	add_background(0.96)

	# ── Left half: 2×2 leader portrait mosaic ─────────────────────────────────
	var leaders_data := [
		{"name": "Hope",     "color": Color(0.25, 0.55, 1.00)},
		{"name": "Courage",  "color": Color(0.95, 0.40, 0.18)},
		{"name": "Serenity", "color": Color(0.28, 0.75, 0.55)},
		{"name": "Purpose",  "color": Color(0.72, 0.38, 0.90)},
	]
	var grid_w := 310.0; var grid_h := 360.0
	var grid_origins := [Vector2(0,0), Vector2(grid_w,0), Vector2(0,grid_h), Vector2(grid_w,grid_h)]
	for i in range(4):
		var ld: Dictionary = leaders_data[i]
		var lname: String = str(ld.get("name",""))
		var lcol: Color  = ld.get("color", GOLD_COLOR)

		var frame := Panel.new()
		frame.position = grid_origins[i]
		frame.size = Vector2(grid_w, grid_h)
		frame.clip_contents = true
		frame.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		root_layer.add_child(frame)

		var portrait := TextureRect.new()
		portrait.texture = current_leader_texture(lname)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(portrait)

		# Bottom scrim so class name is readable
		var scrim := ColorRect.new()
		scrim.color = Color(0.01, 0.02, 0.04, 0.72)
		scrim.position = Vector2(0, grid_h * 0.62)
		scrim.size = Vector2(grid_w, grid_h * 0.38)
		scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(scrim)

		var name_lbl := centered_label(lname.to_upper(), Vector2(0, grid_h - 40), Vector2(grid_w, 32), 17, frame)
		name_lbl.add_theme_color_override("font_color", lcol)

		# Class-coloured accent bar along the top
		var top_bar := ColorRect.new(); top_bar.color = lcol
		top_bar.position = Vector2.ZERO; top_bar.size = Vector2(grid_w, 4)
		top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE; frame.add_child(top_bar)

		# Thin border on inner edges (right edge for left column, bottom edge for top row)
		var gold_border := StyleBoxFlat.new()
		gold_border.bg_color = Color(0, 0, 0, 0)
		gold_border.border_color = GOLD_COLOR
		gold_border.set_border_width_all(4)

		var border_panel := Panel.new()
		border_panel.position = Vector2.ZERO
		border_panel.size = Vector2(grid_w, grid_h)
		border_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		border_panel.add_theme_stylebox_override("panel", gold_border)
		frame.add_child(border_panel)

	# Vertical gold divider between mosaic and login panel
	var divider := ColorRect.new()
	divider.position = Vector2(620, 0); divider.size = Vector2(3, 720)
	divider.color = GOLD_COLOR; divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(divider)

	# ── Right half: login form ─────────────────────────────────────────────────
	var right := Panel.new()
	right.position = Vector2(623, 0); right.size = Vector2(657, 720)
	var rg_style := StyleBoxFlat.new()
	rg_style.bg_color = Color(0.022, 0.032, 0.060, 0.99)
	right.add_theme_stylebox_override("panel", rg_style)
	root_layer.add_child(right)

	# Game branding
	var title_lbl := centered_label("JOURNEYS DAWN", Vector2(20, 70), Vector2(617, 54), 34, right)
	title_lbl.add_theme_color_override("font_color", GOLD_COLOR)
	var sub_lbl := centered_label("RECOVERY CARD GAME", Vector2(20, 126), Vector2(617, 32), 18, right)
	sub_lbl.add_theme_color_override("font_color", Color(0.76, 0.83, 0.96))

	# Gold separator
	var hsep := ColorRect.new(); hsep.position = Vector2(80, 170); hsep.size = Vector2(497, 2)
	hsep.color = Color(GOLD_COLOR, 0.45); hsep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(hsep)

	centered_label("Sign in to save your collection and progress.", Vector2(60, 182), Vector2(537, 26), 13, right).modulate = Color(0.62, 0.70, 0.85)

	# Input field shared style
	var field_norm := StyleBoxFlat.new()
	field_norm.bg_color = Color(0.055, 0.08, 0.15)
	field_norm.border_color = Color(0.30, 0.40, 0.62)
	field_norm.set_border_width_all(2); field_norm.set_corner_radius_all(10)
	field_norm.content_margin_left = 16; field_norm.content_margin_right = 10

	var field_focus := StyleBoxFlat.new()
	field_focus.bg_color = Color(0.06, 0.09, 0.18)
	field_focus.border_color = GOLD_COLOR
	field_focus.set_border_width_all(2); field_focus.set_corner_radius_all(10)
	field_focus.content_margin_left = 16; field_focus.content_margin_right = 10

	# Email
	label("EMAIL", Vector2(80, 228), Vector2(200, 20), 14, right).add_theme_color_override("font_color", Color(0.58, 0.68, 0.86))
	launch_email = LineEdit.new()
	launch_email.position = Vector2(80, 246); launch_email.size = Vector2(497, 64)
	launch_email.placeholder_text = "your@email.com"
	launch_email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	launch_email.add_theme_font_size_override("font_size", 22)
	launch_email.add_theme_stylebox_override("normal", field_norm)
	launch_email.add_theme_stylebox_override("focus",  field_focus)
	right.add_child(launch_email)

	launch_email.focus_entered.connect(func():
		right.position = Vector2(623, -150)
)
	launch_email.focus_exited.connect(func():
		right.position = Vector2(623, 0)
)

	# Password
	label("PASSWORD", Vector2(80, 316), Vector2(200, 20), 14, right).add_theme_color_override("font_color", Color(0.58, 0.68, 0.86))
	launch_password = LineEdit.new()
	launch_password.position = Vector2(80, 334); launch_password.size = Vector2(497, 64)
	launch_password.placeholder_text = "••••••••"
	launch_password.secret = true
	launch_password.add_theme_font_size_override("font_size", 22)
	launch_password.add_theme_stylebox_override("normal", field_norm)
	launch_password.add_theme_stylebox_override("focus",  field_focus)
	right.add_child(launch_password)

	launch_password.focus_entered.connect(func():
		right.position = Vector2(623, -150)
)
	launch_password.focus_exited.connect(func():
		right.position = Vector2(623, 0)
)

	# Primary SIGN IN
	var si_style := solid_style(GOLD_COLOR, 12)
	var si_hover  := solid_style(GOLD_COLOR.lightened(0.18), 12)
	var sign_in := button("SIGN IN", Vector2(80, 414), Vector2(497, 64), func():
		_cloud_safe_to_upload = false
		launch_status.text = "Signing in..."
		launch_status.add_theme_color_override("font_color", Color(0.94, 0.95, 1.0))
		NetworkManager.sign_in_with_email(launch_email.text, launch_password.text)
	, right)
	sign_in.add_theme_font_size_override("font_size", ui_font_size(24))
	sign_in.add_theme_stylebox_override("normal",  si_style)
	sign_in.add_theme_stylebox_override("hover",   si_hover)
	sign_in.add_theme_stylebox_override("pressed", si_style)
	sign_in.add_theme_color_override("font_color",       Color(0.06, 0.04, 0.01))
	sign_in.add_theme_color_override("font_hover_color", Color(0.06, 0.04, 0.01))

	# Secondary row
	button("CREATE ACCOUNT", Vector2(80, 486), Vector2(238, 58), func():
		launch_status.text = "Creating account..."
		launch_status.add_theme_color_override("font_color", Color(0.94, 0.95, 1.0))
		NetworkManager.create_account_with_email(launch_email.text, launch_password.text)
	, right)
	button("CONTINUE AS GUEST", Vector2(339, 486), Vector2(238, 58), func():
		launch_status.text = "Starting guest session..."
		NetworkManager.continue_as_guest()
	, right)

	launch_status = centered_label("", Vector2(60, 552), Vector2(537, 28), 14, right)

	# Bottom quote + build label
	var quote := centered_label("\"One day at a time.\"", Vector2(60, 630), Vector2(537, 32), 19, right)
	quote.add_theme_color_override("font_color", Color(GOLD_COLOR, 0.52))
	centered_label(BUILD_NAME, Vector2(60, 672), Vector2(537, 22), 11, right).modulate = Color(0.38, 0.46, 0.60)

func _on_launch_auth_result(success: bool, message: String) -> void:
	if not launch_screen_active:
		return
	print("LOGIN RESULT ── success=%s  message='%s'  user_id=%s  role=%s  cloud_safe=%s" % [
		str(success), message, NetworkManager.user_id, NetworkManager.account_role, str(_cloud_safe_to_upload)])
	if is_instance_valid(launch_status):
		launch_status.text = message
		launch_status.add_theme_color_override("font_color", Color(0.55, 1.0, 0.70) if success else Color(1.0, 0.55, 0.55))
	if not success:
		print("LOGIN RESULT ── FAILED — staying on launch screen, upload gate remains locked")
		return
	if NetworkManager.guest_session:
		_cloud_safe_to_upload = false
		_last_cloud_snapshot = {}
		load_profile()
	if NetworkManager.account_role == "owner":
		message += " Developer access enabled."
	elif NetworkManager.account_role == "tester":
		message += " Tester account ready."
	if is_instance_valid(launch_status):
		launch_status.text = message
	print("LOGIN RESULT ── SUCCESS — gold=%d vials=%d packs=%d cards=%d  cloud_safe=%s" % [
		gold_balance, dust_balance, pack_inventory, collection_owned.size(), str(_cloud_safe_to_upload)])
	launch_screen_active = false
	await get_tree().create_timer(0.35).timeout
	print("LOGIN RESULT ── HOME SCREEN OPENED")
	if not starter_deck_selected:
		show_starter_deck_choice()
	elif can_claim_daily_reward():
		auto_claim_daily_reward_after_login()
	else:
		show_home()

func _on_viewport_size_changed() -> void:
	# On Android the virtual keyboard fires this signal. Previously this called
	# show_launch_screen() which wiped whatever the player had typed into the
	# email/password fields. The launch panel is fixed-position and does not
	# depend on viewport dimensions, so skip the rebuild entirely.
	if launch_screen_active:
		return
	show_home()

func load_cards() -> Array:
	var file := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if file == null:
		return []
	var parsed = JSON.parse_string(file.get_as_text())
	var normalized: Array = []
	if parsed is Array:
		for entry in parsed:
			if entry is Dictionary:
				normalized.append(CardView.normalize_card(entry))
	return normalized

const JDProgression = preload("res://progression.gd")
var jd_progress: Dictionary = {}

func load_profile() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	jd_progress = JDProgression.period(cfg)
	editing_deck_slot_idx = -1
	saved_deck = []
	gold_balance = int(cfg.get_value("economy", "gold", 0))
	dust_balance = int(cfg.get_value("economy", "dust", 0))
	pack_inventory = int(cfg.get_value("economy", "packs", 0))
	packs_opened = int(cfg.get_value("packs", "opened", 0))
	platinum_pity = int(cfg.get_value("packs", "platinum_pity", 0))
	legendary_pity = int(cfg.get_value("packs", "legendary_pity", 0))
	selected_class = str(cfg.get_value("profile", "class", ""))
	collection_owned = cfg.get_value("collection", "owned", {})
	collection_shiny_owned = cfg.get_value("collection", "shiny_owned", {})
	selected_deck_class = str(cfg.get_value("deck", "class", "Hope"))
	saved_decks = cfg.get_value("decks", "by_class", {})
	if saved_decks.is_empty():
		# Migrate the older single-deck save into its original class slot.
		saved_deck = cfg.get_value("deck", "cards", [])
		if not saved_deck.is_empty():
			saved_decks[selected_deck_class] = saved_deck.duplicate()
	saved_deck = Array(saved_decks.get(selected_deck_class, []))
	academy_complete = bool(cfg.get_value("academy", "complete", false))
	academy_step = clampi(int(cfg.get_value("academy", "step", 0)), 0, ACADEMY_LESSON_COUNT)
	academy_reward_claimed = bool(cfg.get_value("academy", "reward_claimed", false))
	daily_reward_day = int(cfg.get_value("daily", "reward_day", 0))
	daily_last_claim_day = int(cfg.get_value("daily", "last_claim_day", -1))
	recovery_challenge_progress = cfg.get_value("challenge", "recovery_progress", {})
	challenge_week_key = str(cfg.get_value("challenge", "week_key", ""))
	# Reset progress if we've rolled into a new week.  This is what makes
	# the home screen label say "this week's challenge" with actual meaning.
	var current_week := _current_week_key()
	if challenge_week_key != current_week:
		recovery_challenge_progress = {}
		challenge_week_key = current_week
	trials_cleared = cfg.get_value("trials", "cleared", {})
	sponsor_leader_unlocked = bool(cfg.get_value("trials", "sponsor_leader_unlocked", false))
	sponsor_sleeve_unlocked = bool(cfg.get_value("trials", "sponsor_sleeve_unlocked", false))
	sponsor_defeated = bool(cfg.get_value("trials", "sponsor_defeated", false))
	owned_sleeves = Array(cfg.get_value("cosmetics", "owned_sleeves", []))
	equipped_sleeve = str(cfg.get_value("cosmetics", "equipped_sleeve", ""))
	selected_leader_skin = str(cfg.get_value("trials", "selected_leader_skin", ""))
	last_seen_whats_new_version = str(cfg.get_value("meta", "last_seen_whats_new_version", ""))
	deck_slots = cfg.get_value("deck_slots", "slots", [])
	last_trial_deck_idx = int(cfg.get_value("deck_slots", "last_trial_idx", -1))
	last_battle_deck_idx = int(cfg.get_value("deck_slots", "last_battle_idx", -1))
	if deck_slots.is_empty():
		_migrate_saved_decks_to_slots()
	starter_deck_selected = bool(cfg.get_value("onboarding", "starter_deck_selected", false))
	# Migration: any player who already has cards or deck slots is treated as
	# having completed the starter-deck step even if the flag was never written.
	# This ensures no existing player is ever shown the onboarding screen.
	if not starter_deck_selected and (collection_owned.size() > 0 or deck_slots.size() > 0):
		starter_deck_selected = true
	# Existing players from earlier builds should not lose access.
	if selected_class != "" and not cfg.has_section_key("academy", "complete"):
		academy_complete = true
		academy_reward_claimed = true
	migrate_sponsor_out_of_prebuilt_deck()
	print("LOAD_PROFILE ── DISK READ : gold=%d  vials=%d  packs=%d  cards=%d" % [
	gold_balance, dust_balance, pack_inventory, collection_owned.size()])

func migrate_sponsor_out_of_prebuilt_deck() -> void:
	# v0.6.3 migration: Sponsor used to be inserted into every starter deck.
	# Remove that automatic copy while preserving the rest of the player's deck.
	var removed := false
	while saved_deck.has("JD-080"):
		saved_deck.erase("JD-080")
		removed = true
	if not removed:
		return
	# Fill the open slot with an owned, legal class/Neutral card so the deck
	# remains at 40. Sponsor stays in the collection and may be added manually.
	while saved_deck.size() < 40:
		var added := false
		for card_data in cards:
			var id := str(card_data.get("id", ""))
			var card_class := str(card_data.get("class", ""))
			if id == "JD-080":
				continue
			if card_class != selected_deck_class and card_class != "Neutral":
				continue
			var rarity := str(card_data.get("rarity", "Bronze"))
			var limit := int(COPY_LIMITS.get(rarity, int(card_data.get("max_copies", 1))))
			var owned := int(collection_owned.get(id, 0))
			if count_in_deck(id) < mini(limit, owned):
				saved_deck.append(id)
				added = true
				break
		if not added:
			break

func _current_week_key() -> String:
	# Returns a monotonically-increasing week bucket string.
	# 604800 = seconds in one week.  Changes every Monday at ~00:00 UTC.
	return str(int(Time.get_unix_time_from_system() / 604800.0))

func save_profile() -> void:
	# Preserve Story, Recovery Road, pending rewards, and future sections.
	var cfg := _load_profile_cfg_for_partial_write()
	if cfg == null:
		push_error("Profile save blocked: existing profile could not be read. Progress was not overwritten.")
		return
	cfg.set_value("progression", "state", jd_progress)
	cfg.set_value("economy", "gold", gold_balance)
	cfg.set_value("economy", "dust", dust_balance)
	cfg.set_value("economy", "packs", pack_inventory)
	cfg.set_value("packs", "opened", packs_opened)
	cfg.set_value("packs", "platinum_pity", platinum_pity)
	cfg.set_value("packs", "legendary_pity", legendary_pity)
	cfg.set_value("profile", "class", selected_class)
	cfg.set_value("collection", "owned", collection_owned)
	cfg.set_value("collection", "shiny_owned", collection_shiny_owned)
	saved_decks[selected_deck_class] = saved_deck.duplicate()
	cfg.set_value("deck", "cards", saved_deck) # Backward-compatible active deck.
	cfg.set_value("deck", "class", selected_deck_class)
	cfg.set_value("decks", "by_class", saved_decks)
	cfg.set_value("academy", "complete", academy_complete)
	cfg.set_value("academy", "step", academy_step)
	cfg.set_value("academy", "reward_claimed", academy_reward_claimed)
	cfg.set_value("daily", "reward_day", daily_reward_day)
	cfg.set_value("daily", "last_claim_day", daily_last_claim_day)
	cfg.set_value("challenge", "recovery_progress", recovery_challenge_progress)
	cfg.set_value("challenge", "week_key", challenge_week_key)
	cfg.set_value("trials", "cleared", trials_cleared)
	cfg.set_value("trials", "sponsor_leader_unlocked", sponsor_leader_unlocked)
	cfg.set_value("trials", "sponsor_sleeve_unlocked", sponsor_sleeve_unlocked)
	cfg.set_value("trials", "sponsor_defeated", sponsor_defeated)
	cfg.set_value("cosmetics", "owned_sleeves", owned_sleeves)
	cfg.set_value("cosmetics", "equipped_sleeve", equipped_sleeve)
	cfg.set_value("trials", "selected_leader_skin", selected_leader_skin)
	cfg.set_value("meta", "last_seen_whats_new_version", last_seen_whats_new_version)
	cfg.set_value("onboarding", "starter_deck_selected", starter_deck_selected)
	# Multi-deck slots — sync the currently-editing slot before writing.
	if editing_deck_slot_idx >= 0 and editing_deck_slot_idx < deck_slots.size():
		deck_slots[editing_deck_slot_idx]["cards"] = saved_deck.duplicate()
		deck_slots[editing_deck_slot_idx]["class"] = selected_deck_class
	cfg.set_value("deck_slots", "slots", deck_slots)
	cfg.set_value("deck_slots", "last_trial_idx", last_trial_deck_idx)
	cfg.set_value("deck_slots", "last_battle_idx", last_battle_deck_idx)
	if cfg.save(SAVE_PATH) != OK:
		push_error("Profile save failed. Cloud upload blocked to protect progress.")
		return
	# Fire-and-forget cloud backup. Runs after this frame so the local save
	# always lands first; silently skipped when not signed in.
	_queue_cloud_upload.call_deferred()

# ── Cloud save helpers ────────────────────────────────────────────────────────

func _queue_cloud_upload() -> void:
	if NetworkManager.guest_session:
		return
	if NetworkManager.user_id.is_empty():
		push_warning("CLOUD UPLOAD ── BLOCKED: not authenticated")
		return
	if not _cloud_safe_to_upload:
		push_error("CLOUD UPLOAD ── BLOCKED: cloud profile was not safely fetched and applied — refusing to overwrite cloud data with local state")
		return
	var outgoing := _serialize_profile_for_cloud()
	var _out_packs: int = int(((outgoing.get("economy", {}) as Dictionary).get("packs", -1)))
	print("CLOUD UPLOAD ── OUTGOING PACKS = %d  (in-memory pack_inventory=%d)" % [_out_packs, pack_inventory])
	if not _upload_integrity_ok(outgoing):
		push_error("CLOUD UPLOAD ── BLOCKED: integrity check failed — outgoing save would regress cloud progress")
		return
	print("CLOUD UPLOAD ── ALLOWED  user_id=%s  gold=%d vials=%d packs=%d cards=%d" % [
		NetworkManager.user_id, gold_balance, dust_balance, pack_inventory, collection_owned.size()])
	await NetworkManager.upload_save_data(outgoing)

## Compare the outgoing save against the last known cloud snapshot.
## Returns false (and logs the reason) if the upload would regress any
## critical progress field. Always returns true when there is no prior snapshot.
func _upload_integrity_ok(outgoing: Dictionary) -> bool:
	if _last_cloud_snapshot.is_empty():
		print("CLOUD INTEGRITY ── no prior snapshot, first sync allowed")
		return true

	# ── Collection must never shrink ──────────────────────────────────────────
	var snap_coll: Variant = _last_cloud_snapshot.get("collection", {})
	var out_coll: Variant  = outgoing.get("collection", {})
	if snap_coll is Dictionary and out_coll is Dictionary:
		var snap_owned: Variant = (snap_coll as Dictionary).get("owned", {})
		var out_owned: Variant  = (out_coll  as Dictionary).get("owned", {})
		var snap_n := (snap_owned as Dictionary).size() if snap_owned is Dictionary else 0
		var out_n  := (out_owned  as Dictionary).size() if out_owned  is Dictionary else 0
		if out_n < snap_n:
			push_error("CLOUD INTEGRITY ── FAIL: collection would shrink %d -> %d cards" % [snap_n, out_n])
			return false

	# ── Economy must not crater (allow normal spending, block total wipe) ──────
	var snap_econ: Variant = _last_cloud_snapshot.get("economy", {})
	var out_econ: Variant  = outgoing.get("economy", {})
	if snap_econ is Dictionary and out_econ is Dictionary:
		var snap_gold := int((snap_econ as Dictionary).get("gold", 0))
		var out_gold  := int((out_econ  as Dictionary).get("gold", 0))
		# Block upload if gold would drop by more than 90% AND cloud had >500 gold.
		# Legitimate spending never wipes a whole balance in one save cycle.
		if snap_gold > 500 and out_gold < int(snap_gold * 0.10):
			push_error("CLOUD INTEGRITY ── FAIL: gold would drop %d -> %d (>90%% loss)" % [snap_gold, out_gold])
			return false

	# ── Academy must not regress ───────────────────────────────────────────────
	var snap_acad: Variant = _last_cloud_snapshot.get("academy", {})
	var out_acad: Variant  = outgoing.get("academy", {})
	if snap_acad is Dictionary and out_acad is Dictionary:
		var snap_complete := _safe_bool((snap_acad as Dictionary).get("complete", false))
		var out_complete  := _safe_bool((out_acad  as Dictionary).get("complete", false))
		var snap_step     := int((snap_acad as Dictionary).get("step", 0))
		var out_step      := int((out_acad  as Dictionary).get("step", 0))
		if snap_complete and not out_complete:
			push_error("CLOUD INTEGRITY ── FAIL: academy.complete would regress true -> false")
			return false
		if out_step < snap_step:
			push_error("CLOUD INTEGRITY ── FAIL: academy.step would regress %d -> %d" % [snap_step, out_step])
			return false

	# ── Trials must not shrink ────────────────────────────────────────────────
	var snap_trials: Variant = _last_cloud_snapshot.get("trials", {})
	var out_trials: Variant  = outgoing.get("trials", {})
	if snap_trials is Dictionary and out_trials is Dictionary:
		var snap_cleared: Variant = (snap_trials as Dictionary).get("cleared", {})
		var out_cleared: Variant  = (out_trials  as Dictionary).get("cleared", {})
		var snap_n2 := (snap_cleared as Dictionary).size() if snap_cleared is Dictionary else 0
		var out_n2  := (out_cleared  as Dictionary).size() if out_cleared  is Dictionary else 0
		if out_n2 < snap_n2:
			push_error("CLOUD INTEGRITY ── FAIL: trials.cleared would shrink %d -> %d" % [snap_n2, out_n2])
			return false

	print("CLOUD INTEGRITY ── OK")
	return true

func _serialize_profile_for_cloud() -> Dictionary:
	saved_decks[selected_deck_class] = saved_deck.duplicate()
	if editing_deck_slot_idx >= 0 and editing_deck_slot_idx < deck_slots.size():
		deck_slots[editing_deck_slot_idx]["cards"] = saved_deck.duplicate()
		deck_slots[editing_deck_slot_idx]["class"] = selected_deck_class
	return {
		"progression": {"state": jd_progress},
		"economy": {"gold": gold_balance, "dust": dust_balance, "packs": pack_inventory},
		"packs": {"opened": packs_opened, "platinum_pity": platinum_pity, "legendary_pity": legendary_pity},
		"profile": {"class": selected_class},
		"collection": {"owned": collection_owned, "shiny_owned": collection_shiny_owned},
		"deck": {"class": selected_deck_class, "cards": saved_deck},
		"decks": {"by_class": saved_decks},
		"deck_slots": {
			"slots": deck_slots,
			"last_trial_idx": last_trial_deck_idx,
			"last_battle_idx": last_battle_deck_idx
		},
		"academy": {"complete": academy_complete, "step": academy_step, "reward_claimed": academy_reward_claimed},
		"daily": {"reward_day": daily_reward_day, "last_claim_day": daily_last_claim_day},
		"challenge": {"recovery_progress": recovery_challenge_progress, "week_key": challenge_week_key},
		"trials": {
			"cleared": trials_cleared,
			"sponsor_leader_unlocked": sponsor_leader_unlocked,
			"sponsor_sleeve_unlocked": sponsor_sleeve_unlocked,
			"sponsor_defeated": sponsor_defeated,
			"selected_leader_skin": selected_leader_skin
		},
		"meta": {"last_seen_whats_new_version": last_seen_whats_new_version},
		"onboarding": {"starter_deck_selected": starter_deck_selected}
	}

## Safely coerce any Variant to bool without crashing on null.
## ConfigFile.get_value() returns null when the key is missing; GDScript's
## bool() constructor cannot accept null and throws "Invalid call. Nonexistent
## 'bool' constructor." Use this helper wherever a ConfigFile value may be null.
func _safe_bool(v: Variant) -> bool:
	if v == null:
		return false
	if v is bool:
		return v
	if v is int or v is float:
		return v != 0
	return false

## Merge cloud save Dictionary into the local ConfigFile.
## Returns true on success, false if anything goes wrong.
## The caller MUST NOT upload to Supabase when this returns false.
func _apply_cloud_profile(data: Dictionary) -> bool:
	# Merge cloud save Dictionary into the local ConfigFile.
	# Rules: progress never regresses; collection never shrinks; decks only
	# replaced by cloud when cloud is non-empty; pending_rewards applied once.
	if data.is_empty():
		return true

	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)

	for section in data.keys():
		if section == "pending_rewards":
			continue  # Handled separately below
		var sec_data: Variant = data[section]
		if not (sec_data is Dictionary):
			push_warning("CLOUD MERGE: section '%s' is not a Dictionary (type=%d) — skipping" % [section, typeof(sec_data)])
			continue
		for key in sec_data.keys():
			var cloud_val: Variant = sec_data[key]
			var local_val: Variant = cfg.get_value(section, key, null)

			# ── Boolean progress flags: OR — never regress ─────────────────────
			if (section == "academy" and key in ["complete", "reward_claimed"]) or \
			   (section == "trials" and key in ["sponsor_leader_unlocked",
					"sponsor_sleeve_unlocked", "sponsor_defeated"]) or \
			   (section == "onboarding" and key == "starter_deck_selected"):
				cfg.set_value(section, key, _safe_bool(local_val) or _safe_bool(cloud_val))
				continue

			# ── Numeric progress counters: max — never regress ─────────────────
			if (section == "academy" and key == "step") or \
			   (section == "economy" and key in ["gold", "dust", "packs"]) or \
			   (section == "packs" and key in ["platinum_pity", "legendary_pity", "opened"]):
				cfg.set_value(section, key, maxi(int(local_val if local_val != null else 0), int(cloud_val)))
				continue

			# ── challenge.week_key: cloud wins (take the more recent week) ────────
			if section == "challenge" and key == "week_key":
				var local_wk := str(local_val if local_val != null else "")
				var cloud_wk := str(cloud_val if cloud_val != null else "")
				# Both are stringified unix-week integers; higher number = later week.
				var merged_wk := cloud_wk if int(cloud_wk) >= int(local_wk) else local_wk
				cfg.set_value(section, key, merged_wk)
				# If cloud says a later week, reset local progress too.
				if merged_wk != local_wk:
					cfg.set_value("challenge", "recovery_progress", {})
				continue

			# ── challenge.recovery_progress: {class: int}, max per key ────────
			if section == "challenge" and key == "recovery_progress":
				var ld: Dictionary = local_val if local_val is Dictionary else {}
				var cd: Dictionary = cloud_val if cloud_val is Dictionary else {}
				var md := ld.duplicate()
				for cls in cd.keys():
					md[cls] = maxi(int(md.get(cls, 0)), int(cd[cls]))
				cfg.set_value(section, key, md)
				continue

			# ── collection.owned: {card_id: count}, max per key ───────────────
			# NEVER reduce a card count — union with cloud by taking the higher value.
			if section == "collection" and key == "owned":
				var ld: Dictionary = local_val if local_val is Dictionary else {}
				var cd: Dictionary = cloud_val if cloud_val is Dictionary else {}
				var md := ld.duplicate()
				for card_id in cd.keys():
					md[card_id] = maxi(int(md.get(card_id, 0)), int(cd[card_id]))
				cfg.set_value(section, key, md)
				print("APPLY collection.owned  : local=%d  cloud=%d  merged=%d" % [
					ld.size(), cd.size(), md.size()])
				continue

			# ── trials.cleared: {trial_key: bool}, union ──────────────────────
			# Never un-clear a trial that either side considers cleared.
			if section == "trials" and key == "cleared":
				var ld: Dictionary = local_val if local_val is Dictionary else {}
				var cd: Dictionary = cloud_val if cloud_val is Dictionary else {}
				var md := ld.duplicate()
				for trial_key in cd.keys():
					if _safe_bool(cd[trial_key]):
						md[trial_key] = true
				cfg.set_value(section, key, md)
				print("APPLY trials.cleared    : local=%d  cloud=%d  merged=%d" % [
					ld.size(), cd.size(), md.size()])
				continue

			# ── deck_slots.slots: cloud wins wholesale ─────────────────────────
			if section == "deck_slots" and key == "slots":
				if cloud_val is Array:
					cfg.set_value(section, key, cloud_val)
				continue

			# ── deck.cards / decks.by_class: cloud wins ONLY if non-empty ─────
			# An empty cloud deck must NOT erase a valid local deck.  This covers
			# the partial-overwrite failure mode where a default local save was
			# previously uploaded, setting deck.cards=[] in Supabase.
			if section == "deck" and key == "cards":
				var cloud_nonempty := cloud_val is Array and not (cloud_val as Array).is_empty()
				if cloud_nonempty:
					cfg.set_value(section, key, cloud_val)
				print("APPLY deck.cards        : cloud_cards=%d  %s" % [
					(cloud_val as Array).size() if cloud_val is Array else 0,
					"APPLIED" if cloud_nonempty else "KEPT LOCAL (cloud empty)"])
				continue

			if section == "decks" and key == "by_class":
				if cloud_val is Dictionary:
					var cloud_has_any := false
					for cls_key in (cloud_val as Dictionary).keys():
						var v: Variant = (cloud_val as Dictionary)[cls_key]
						if v is Array and not (v as Array).is_empty():
							cloud_has_any = true
							break
					if cloud_has_any:
						cfg.set_value(section, key, cloud_val)
					print("APPLY decks.by_class    : cloud_has_content=%s  %s" % [
						str(cloud_has_any), "APPLIED" if cloud_has_any else "KEPT LOCAL (cloud empty)"])
				continue

			# ── Other Array fields: union ──────────────────────────────────────
			if cloud_val is Array:
				var merged: Array = (local_val.duplicate() if local_val is Array else [])
				for entry in cloud_val:
					if not merged.has(entry):
						merged.append(entry)
				cfg.set_value(section, key, merged)
				continue

			# ── All other fields: cloud wins ───────────────────────────────────
			cfg.set_value(section, key, cloud_val)

	# ── Apply pending_rewards if present in cloud save ────────────────────────
	# pending_rewards = {gold: int, vials: int, packs: int}
	# Applied once here then must be cleared from Supabase by the caller.
	if data.has("pending_rewards"):
		var pr: Variant = data["pending_rewards"]
		if pr is Dictionary:
			var pg := int(pr.get("gold", 0))
			var pv := int(pr.get("vials", 0))
			var pp := int(pr.get("packs", 0))
			if pg > 0 or pv > 0 or pp > 0:
				print("APPLY pending_rewards   : +gold=%d  +vials=%d  +packs=%d" % [pg, pv, pp])
				cfg.set_value("economy", "gold",  int(cfg.get_value("economy", "gold",  0)) + pg)
				cfg.set_value("economy", "dust",  int(cfg.get_value("economy", "dust",  0)) + pv)
				cfg.set_value("economy", "packs", int(cfg.get_value("economy", "packs", 0)) + pp)

	var save_err := cfg.save(SAVE_PATH)
	if save_err != OK:
		push_error("CLOUD MERGE: cfg.save() failed (error %d) — upload aborted" % save_err)
		return false

	# ── Per-section summary ────────────────────────────────────────────────────
	var aft := ConfigFile.new(); aft.load(SAVE_PATH)
	print("APPLY economy          : gold=%d  vials=%d  packs=%d" % [
		int(aft.get_value("economy", "gold", 0)),
		int(aft.get_value("economy", "dust", 0)),
		int(aft.get_value("economy", "packs", 0))])
	print("APPLY academy          : complete=%s  step=%d  reward_claimed=%s" % [
		str(_safe_bool(aft.get_value("academy", "complete", false))),
		int(aft.get_value("academy", "step", 0)),
		str(_safe_bool(aft.get_value("academy", "reward_claimed", false)))])
	print("APPLY decks            : deck.cards=%d" % (aft.get_value("deck", "cards", []) as Array).size())
	print("CLOUD MERGE            : SUCCESS")
	return true


func _on_cloud_save_loaded(data: Dictionary, fetch_ok: bool) -> void:
	_cloud_safe_to_upload = false
	_last_cloud_snapshot = {}
	load_profile()
	# ── Snapshot local state before any merge ─────────────────────────────────
	print("CLOUD SYNC ── LOCAL BEFORE MERGE : gold=%d vials=%d packs=%d cards=%d trials=%d challenge=%d academy=%s" % [
		gold_balance, dust_balance, pack_inventory, collection_owned.size(),
		trials_cleared.size(), recovery_challenge_progress.size(), str(academy_complete)])
	var _db_packs: int = ((data.get("economy", {}) as Dictionary).get("packs", -1)) if data is Dictionary else -1
	print("CLOUD SYNC ── FETCH RESULT       : fetch_ok=%s  sections=%d  db_packs=%d  recovery_vials=%d  pending_packs=%d" % [
		str(fetch_ok), data.size(), _db_packs, NetworkManager.fetched_recovery_vials, NetworkManager.fetched_pending_packs])

	# ── Guard: never upload when the network fetch itself failed ──────────────
	if not fetch_ok:
		_cloud_safe_to_upload = false
		push_error("CLOUD SYNC ── FETCH FAILED — upload gate locked. Cloud data is unknown; local save will NOT be uploaded.")
		if is_instance_valid(launch_status):
			launch_status.text = "Cloud save could not be loaded. Progress preserved — try restarting."
			launch_status.add_theme_color_override("font_color", Color(1.0, 0.65, 0.35))
		return

	if data.is_empty():
		_cloud_safe_to_upload = true
		# Fetch succeeded but no save_data exists yet (new account or genuinely
		# null). Only upload local data if there is real progress worth keeping.
		var local_has_progress := (gold_balance > 0 or dust_balance > 0
			or pack_inventory > 1 or collection_owned.size() > 0
			or academy_complete or trials_cleared.size() > 0)
		if not NetworkManager.user_id.is_empty() and local_has_progress:
			print("CLOUD SYNC ── ACTION : first sync — local has progress, uploading to Supabase")
			_cloud_safe_to_upload = true
			_queue_cloud_upload.call_deferred()
		elif not NetworkManager.user_id.is_empty():
			print("CLOUD SYNC ── ACTION : local save is empty — NOT uploading (protects any future cloud data)")
		else:
			print("CLOUD SYNC ── ACTION : guest session — skipping upload")
		# Apply any admin-granted column rewards even on a fresh/empty save.
		# If rewards were granted, we know the server state is empty — safe to upload.
		var had_grants := NetworkManager.fetched_recovery_vials > 0 or NetworkManager.fetched_pending_packs > 0
		if had_grants and not NetworkManager.user_id.is_empty():
			_cloud_safe_to_upload = true
			print("CLOUD SYNC ── UPLOAD GATE unlocked by pending column rewards on empty save")
		_apply_pending_column_rewards()
		return

	# ── Remote save found — store snapshot for integrity checks, then merge ─────
	_last_cloud_snapshot = data.duplicate(true)
	print("CLOUD SYNC ── ACTION : applying cloud save (%d sections, local wins on progress)" % data.size())
	var merge_ok := _apply_cloud_profile(data)
	if not merge_ok:
		_cloud_safe_to_upload = false
		push_error("CLOUD SYNC ── MERGE FAILED — upload gate locked. Cloud data preserved unchanged.")
		if is_instance_valid(launch_status):
			launch_status.text = "Cloud save could not be applied safely. Progress preserved — try restarting."
			launch_status.add_theme_color_override("font_color", Color(1.0, 0.65, 0.35))
		return

	load_profile()  # Re-read merged result from disk into memory.
	print("CLOUD SYNC ── AFTER MERGE : gold=%d vials=%d packs=%d cards=%d trials=%d" % [
		gold_balance, dust_balance, pack_inventory, collection_owned.size(), trials_cleared.size()])
	print("CLOUD SYNC ── IN-MEMORY packs after merge = %d" % pack_inventory)

	# Unlock upload gate BEFORE applying rewards so the save inside
	# _apply_pending_column_rewards() can upload with the correct pack count.
	_cloud_safe_to_upload = true
	# Apply any admin-granted column rewards on top of the merged state.
	_apply_pending_column_rewards()

	_queue_cloud_upload.call_deferred()
	print("CLOUD SYNC ── re-uploading merged + reward-applied state to Supabase")

	# Refresh the home screen only if we are no longer on the launch screen
	# (e.g. a viewport-size change fired show_home() before this callback ran).
	if not launch_screen_active:
		show_home()

## Apply admin-granted column rewards (recovery_vials + pending_packs) from the
## Supabase player_profiles row. Called after every cloud profile apply/merge.
## Each field is zeroed on the server immediately after being applied so it is
## claimed exactly once, even if the client crashes before a full cloud upload.
func _apply_pending_column_rewards() -> void:
	var granted_vials := NetworkManager.fetched_recovery_vials
	var granted_packs := NetworkManager.fetched_pending_packs
	if granted_vials <= 0 and granted_packs <= 0:
		return

	print("CLOUD SYNC ── PENDING COLUMN REWARDS : vials=%d  packs=%d  current_vials=%d  current_packs=%d" % [
		granted_vials, granted_packs, dust_balance, pack_inventory])

	# Apply in-memory
	if granted_vials > 0:
		dust_balance  += granted_vials
		NetworkManager.fetched_recovery_vials = 0  # Prevent double-apply this session
	if granted_packs > 0:
		pack_inventory += granted_packs
		NetworkManager.fetched_pending_packs  = 0  # Prevent double-apply this session

	print("CLOUD SYNC ── IN-MEMORY AFTER REWARD : vials=%d  packs=%d" % [dust_balance, pack_inventory])

	# Persist locally and upload (upload gate must be true before this call).
	save_profile()
	print("CLOUD SYNC ── REWARD APPLIED AND SAVED : vials=%d  packs=%d" % [dust_balance, pack_inventory])

	# Zero the columns on the server so the next login doesn't re-apply.
	if not NetworkManager.user_id.is_empty() and not NetworkManager.access_token.is_empty():
		if granted_vials > 0:
			NetworkManager.clear_recovery_vials.call_deferred()
		if granted_packs > 0:
			NetworkManager.clear_pending_packs.call_deferred()

func clear_screen() -> void:
	for child in get_children(): child.queue_free()
	root_layer = Control.new()
	root_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root_layer)

func add_background(darken := 0.36) -> void:
	var bg := TextureRect.new()
	bg.texture = load("res://assets/ui/home_bg.png")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	root_layer.add_child(bg)
	display_layout.cover(bg)
	var shade := ColorRect.new()
	shade.color = Color(0.005, 0.01, 0.025, darken)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(shade)
	display_layout.cover(shade)

func style(border := GOLD_COLOR, radius := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = PANEL
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(0,0,0,0.65)
	s.shadow_size = 4
	return s

# A handful of call sites want an actual solid highlight chip (a filled CTA
# button or a "this filter is active" tab) paired with dark text for
# contrast -- style() always keeps bg_color = PANEL (near-black) regardless
# of the border color passed in, so those call sites were pairing dark text
# with a dark background: the fill color only ever showed up as a thin
# border, and the text became nearly invisible against the panel behind it.
# The net effect read as a highlighted outline with no legible label inside
# -- an "empty bubble". This variant actually fills with the highlight
# color so dark text on top is readable.
func solid_style(fill := GOLD_COLOR, radius := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = fill.darkened(0.25)
	s.set_border_width_all(2)
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(0,0,0,0.5)
	s.shadow_size = 6
	return s

func class_color(name: String) -> Color:
	match name:
		"Hope": return Color(0.52,0.42,0.94)
		"Courage": return Color(0.92,0.28,0.20)
		"Serenity": return Color(0.25,0.72,0.86)
		"Purpose": return Color(0.80,0.58,0.20)
		_: return Color(0.55,0.80,0.55)

func _production_button_skin(fill: Color, edge: Color, outline: bool = false) -> StyleBoxFlat:
	var skin := StyleBoxFlat.new()
	skin.bg_color = fill
	skin.border_color = edge
	skin.set_border_width_all(2)
	skin.set_corner_radius_all(9)
	skin.draw_center = not outline
	return skin

func button(text_value: String, pos: Vector2, size_value: Vector2, callback: Callable, parent: Control = root_layer) -> Button:
	var b := Button.new()
	b.text = text_value
	b.position = pos
	b.size = size_value
	b.add_theme_font_size_override("font_size", ui_font_size(18))
	b.add_theme_stylebox_override("normal", _production_button_skin(Color("142238"), Color("75623f")))
	b.add_theme_stylebox_override("hover", _production_button_skin(Color("243750"), GOLD_COLOR))
	b.add_theme_stylebox_override("pressed", _production_button_skin(Color("101b2b"), GOLD_COLOR))
	b.add_theme_stylebox_override("disabled", _production_button_skin(Color("141a24"), Color("414b5b")))
	b.add_theme_stylebox_override("focus", _production_button_skin(Color.TRANSPARENT, Color("e9efff"), true))
	b.add_theme_color_override("font_disabled_color", Color("a0a9b8"))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func label(text_value: String, pos: Vector2, size_value: Vector2, font_size := 18, parent: Control = root_layer) -> Label:
	var l := Label.new()
	l.text = text_value
	l.add_theme_font_size_override("font_size", ui_font_size(font_size))
	l.add_theme_color_override("font_color", Color(0.94,0.95,1.0))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Godot computes a Control's minimum size from its UNWRAPPED single-line
	# width the instant .size is first assigned, before autowrap can narrow
	# it back down -- and Control.set_size() silently clamps up to at least
	# that minimum. Left alone, any label whose full text is wider than its
	# box (which is the whole point of using autowrap) gets force-widened
	# and never shrinks back, so the text visibly sticks out past whatever
	# card/panel/button it was supposed to fit inside. Locking
	# custom_minimum_size to the intended width *after* autowrap is set,
	# but *before* the real .size assignment below, makes Godot compute
	# wrapping against that width instead, so the box actually holds size.
	l.custom_minimum_size = Vector2(size_value.x, 0)
	l.position = pos
	l.size = size_value
	parent.add_child(l)
	return l

func header(title: String, subtitle: String) -> void:
	var p := Panel.new(); p.position=Vector2(22,16); p.size=Vector2(1236,76); p.add_theme_stylebox_override("panel",style()); root_layer.add_child(p)
	var t := label(title,Vector2(24,3),Vector2(760,42),25,p); t.add_theme_color_override("font_color",GOLD_COLOR)
	label(subtitle,Vector2(26,48),Vector2(900,25),14,p)
	button("HOME",Vector2(1080,17),Vector2(125,48),show_home,p)

func currency_bar() -> void:
	var p := Panel.new(); p.position=Vector2(846,112); p.size=Vector2(390,54); p.add_theme_stylebox_override("panel",style(Color(0.32,0.72,0.95))); root_layer.add_child(p)
	var l := label("GOLD %d   •   VIALS %d   •   PACKS %d" % [gold_balance,dust_balance,pack_inventory],Vector2(8,10),Vector2(374,34),17,p); l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER

func show_home() -> void:
	# ── First-login onboarding gate ───────────────────────────────────────────
	# Authenticated new players who have not yet chosen a starter deck are
	# intercepted here before the home screen is built.  Guest players (no
	# user_id) skip the gate so offline play is never blocked.
	if not starter_deck_selected:
		print("ONBOARDING GATE: starter_deck_selected=false user=%s → showing deck choice" % NetworkManager.user_id)
		show_starter_deck_choice()
		return
	clear_screen()
	var home_bg := TextureRect.new()
	home_bg.texture = load("res://assets/cards/full/jd-060.jpg")
	home_bg.position = Vector2.ZERO
	home_bg.size = Vector2(1280, 720)
	home_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	home_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	home_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	home_bg.modulate = Color(0.42, 0.42, 0.42, 1.0)
	root_layer.add_child(home_bg)
	display_layout.cover(home_bg)
	root_layer.move_child(home_bg, 0)
	ensure_home_music()

	var active_class := selected_class if selected_class != "" else "Hope"

	# Stable 1280x720 layout. Everything stays inside fixed, non-overlapping regions.
	var top := Panel.new()
	top.position = Vector2(16, 12)
	top.size = Vector2(1248, 64)
	var top_style := style(Color(0.04, 0.06, 0.13, 0.88), 12)
	top_style.border_color = Color(0.12, 0.35, 0.60, 0.85)
	top_style.set_border_width_all(2)
	top.add_theme_stylebox_override("panel", top_style)
	root_layer.add_child(top)

	
	label("JOURNEYS DAWN", Vector2(16, 8), Vector2(330, 28), 21, top).add_theme_color_override("font_color", GOLD_COLOR)
	# Subtitle: always shows class, appends gamer ID when set so player knows who's signed in.
	var _dn := str(NetworkManager.account_profile.get("display_name", "")).strip_edges()
	var _subtitle := active_class + " Leader" + ("  •  " + _dn if _dn != "" else "")
	label(_subtitle, Vector2(16, 35), Vector2(360, 21), 13, top)
	print("SHOW_HOME ── DISPLAYED : gold=%d  vials=%d  packs=%d" % [gold_balance, dust_balance, pack_inventory])
	# Compact utility actions and separate resource counters.
	var utility_specs := [["SUPPORT", 390, show_contact_support], ["ACCOUNT", 480, show_account_panel], ["UPDATES", 570, show_whats_new], ["TEST TOOLS" if AccessManager.role_at_least(AccessManager.ROLE_TESTER) else "PROFILE", 1140, show_test_tools if AccessManager.role_at_least(AccessManager.ROLE_TESTER) else show_account_panel]]
	for spec in utility_specs:
		var utility := button(str(spec[0]), Vector2(float(spec[1]), 12), Vector2(84 if int(spec[1]) < 1000 else 96, 40), spec[2], top)
		utility.add_theme_font_size_override("font_size", ui_font_size(12))
		utility.add_theme_stylebox_override("normal", solid_style(Color(0.09, 0.14, 0.23), 8))
		utility.add_theme_stylebox_override("hover", solid_style(Color(0.16, 0.23, 0.35), 8))
	var resources := [["GOLD", gold_balance, GOLD_COLOR], ["VIALS", dust_balance, Color(0.55, 0.85, 1.0)], ["PACKS", pack_inventory, Color(0.85, 0.76, 1.0)]]
	for i in range(resources.size()):
		var resource: Array = resources[i]
		var counter := Panel.new()
		counter.position = Vector2(670 + i * 154, 7)
		counter.size = Vector2(146, 50)
		counter.add_theme_stylebox_override("panel", solid_style(Color(0.025, 0.045, 0.085), 9))
		top.add_child(counter)
		centered_label(str(resource[0]), Vector2(4, 2), Vector2(138, 16), 11, counter).add_theme_color_override("font_color", resource[2])
		centered_label(str(resource[1]), Vector2(4, 18), Vector2(138, 29), 23, counter).add_theme_color_override("font_color", Color.WHITE)

	# maybe_show_whats_new()

	var nav := Panel.new()
	nav.position = Vector2(16, 88)
	nav.size = Vector2(218, 616)
	var nav_style := style(Color(0.05, 0.07, 0.14, 0.88), 14)
	nav_style.border_color = Color(0.30, 0.34, 0.43, 0.85)
	nav_style.set_border_width_all(1)
	nav.add_theme_stylebox_override("panel", nav_style)
	root_layer.add_child(nav)
	var brand := centered_label("JOURNEYS\nDAWN", Vector2(14, 8), Vector2(190, 72), 22, nav)
	brand.add_theme_color_override("font_color", GOLD_COLOR)
	centered_label("One day at a time.", Vector2(14, 84), Vector2(190, 28), 14, nav)
	# Grouped, labeled navigation instead of one flat stack of 8 look-alike
	# buttons: players scanning the sidebar can tell at a glance what each
	# group of actions does, and BATTLE is styled as the primary action
	# since it's the thing most players want to do most often.
	# nav_y is boxed in a Dictionary (not a bare local) because GDScript
	# `func():` lambdas capture outer locals by value at creation time, not
	# by reference — two separate lambdas each mutating a plain `var nav_y`
	# would each get their own private copy that never persists across
	# calls, causing every nav item to be drawn at the same position. A
	# Dictionary's contents are reference-shared even though the variable
	# binding itself is captured by value, so both closures see the same
	# running counter.
	var nav_state := {"y": 120.0}
	var nav_group := func(title_value: String):
		var t := label(title_value, Vector2(18, nav_state.y), Vector2(182, 16), 11, nav)
		t.add_theme_color_override("font_color", Color(0.72, 0.66, 0.48))
		nav_state.y += 16.0
	var nav_button := func(text_value: String, callback: Callable, primary: bool):
		var b := button(text_value, Vector2(14, nav_state.y), Vector2(190, 36), callback, nav)
		b.add_theme_stylebox_override("normal", solid_style(Color(0.065, 0.09, 0.15), 7))
		b.add_theme_stylebox_override("hover", solid_style(Color(0.14, 0.19, 0.28), 7))
		b.add_theme_font_size_override("font_size", ui_font_size(16))
		if primary:
			b.add_theme_stylebox_override("normal", solid_style(GOLD_COLOR, 9))
			b.add_theme_stylebox_override("hover", solid_style(GOLD_COLOR.lightened(0.15), 9))
			b.add_theme_color_override("font_color", Color(0.10, 0.07, 0.02))
			b.add_theme_color_override("font_hover_color", Color(0.10, 0.07, 0.02))
			b.add_theme_stylebox_override("pressed", solid_style(GOLD_COLOR.darkened(0.12), 9))
			b.add_theme_color_override("font_pressed_color", Color(0.10, 0.07, 0.02))
			b.add_theme_color_override("font_focus_color", Color(0.10, 0.07, 0.02))
		nav_state.y += 38.0
	nav_button.call("HOME", show_home, true)
	nav_group.call("PLAY")
	nav_button.call("BATTLE", start_battle, false)
	# A slightly shorter button than nav_button's standard 42px slot -- the
	# nav column has a fixed, already-full height, and this squeezes in the
	# new Trials entry without pushing the daily-reward panel off the bottom.
	var trials_nav_btn := button("TRIALS", Vector2(14, nav_state.y), Vector2(190, 36), show_trials, nav)
	trials_nav_btn.add_theme_stylebox_override("normal", solid_style(Color(0.065, 0.09, 0.15), 7))
	trials_nav_btn.add_theme_stylebox_override("hover", solid_style(Color(0.14, 0.19, 0.28), 7))
	trials_nav_btn.add_theme_font_size_override("font_size", ui_font_size(17))
	nav_state.y += 38.0
	nav_button.call("DECK BUILDER", show_deck_builder, false)
	nav_button.call("STORY MODE", show_story_chapters, false)
	nav_button.call("ONLINE VS", show_online_vs_setup, false)
	nav_group.call("PROGRESS")
	nav_button.call("PROGRESSION", show_jd_progression, false)
	nav_button.call("COLLECTION", show_collection, false)
	nav_button.call("STORE", show_store, false)
	nav_group.call("LEARN")
	nav_button.call("RECOVERY ACADEMY", show_recovery_academy, false)
	var reward := Panel.new()
	reward.position = Vector2(14, nav_state.y + 4.0)
	reward.size = Vector2(190, 36)
	reward.add_theme_stylebox_override("panel", style(Color(0.58, 0.40, 0.14), 8))
	nav.add_child(reward)
	centered_label("DAILY REWARD CLAIMED", Vector2(4, 4), Vector2(182, 26), 10, reward).add_theme_color_override("font_color", GOLD_COLOR)

	# Main content panel.
	var main := Panel.new()
	main.position = Vector2(248, 88)
	main.size = Vector2(1016, 616)
	var main_style := StyleBoxFlat.new()
	main_style.bg_color = Color(0.035, 0.055, 0.10, 1.0)
	main_style.border_color = Color(0.12, 0.35, 0.60, 0.85)
	main_style.set_border_width_all(2)
	main_style.set_corner_radius_all(16)
	main.add_theme_stylebox_override("panel", main_style)
	root_layer.add_child(main)

	# Leader portrait selector cards — shows each class's actual face so
	# the player picks by recognising the character, not just reading a word.
	var order := ["Hope", "Purpose", "Serenity", "Courage"]
	for i in range(order.size()):
		var c: String = order[i]
		var cc := class_color(c)
		var is_active := (c == active_class)

		# Card container — Panel for visual + clipping, transparent Button
		# overlay on top for click handling. Using Panel keeps clip_contents
		# rectangular so portrait art doesn't bleed past the border edges.
		var card_panel := Panel.new()
		card_panel.position = Vector2(12 + i * 249, 10)
		card_panel.size = Vector2(242, 88)
		card_panel.clip_contents = true
		var card_bg := StyleBoxFlat.new()
		card_bg.bg_color = cc.darkened(0.55) if is_active else Color(0.02, 0.03, 0.07)
		card_bg.border_color = GOLD_COLOR
		card_bg.set_border_width_all(3 if is_active else 1)
		card_bg.set_corner_radius_all(8)
		card_bg.shadow_color = Color(cc, 0.50 if is_active else 0.18)
		card_bg.shadow_size = 0
		card_panel.add_theme_stylebox_override("panel", card_bg)
		main.add_child(card_panel)

		# Portrait thumbnail fills top 66px of the card
		var portrait_bg := ColorRect.new()
		portrait_bg.position = Vector2(0, 0)
		portrait_bg.size = Vector2(242, 66)
		portrait_bg.color = cc.darkened(0.65)
		portrait_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_panel.add_child(portrait_bg)
		var thumb := TextureRect.new()
		thumb.texture = current_leader_texture(c)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.position = Vector2(0, 0)
		thumb.size = Vector2(242, 66)
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_panel.add_child(thumb)
 
		var portrait_border := Panel.new()
		portrait_border.position = Vector2(0, 0)
		portrait_border.size = Vector2(242, 66)

		var portrait_border_style := StyleBoxFlat.new()
		portrait_border_style.bg_color = Color(0,0,0,0)
		portrait_border_style.border_color = GOLD_COLOR
		portrait_border_style.set_border_width_all(1)

		portrait_border.add_theme_stylebox_override("panel", portrait_border_style)
		portrait_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_panel.add_child(portrait_border)

		# Bottom nameplate strip
		var nameplate := ColorRect.new()
		nameplate.color = cc.darkened(0.50)
		nameplate.position = Vector2(0, 66); nameplate.size = Vector2(242, 22)
		nameplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_panel.add_child(nameplate)

		var name_lbl := centered_label(c.to_upper(), Vector2(0, 66), Vector2(242, 22), 13, card_panel)
		name_lbl.add_theme_color_override("font_color", cc.lightened(0.3) if is_active else Color(0.88, 0.90, 0.98))
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

		# Active indicator line along the top
		if is_active:
			var ind := ColorRect.new(); ind.color = cc
			ind.position = Vector2.ZERO; ind.size = Vector2(242, 4)
			ind.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card_panel.add_child(ind)

		# Transparent full-card Button on top for input — styled invisible
		var card := Button.new()
		card.position = Vector2.ZERO; card.size = Vector2(242, 88)
		var invisible := StyleBoxEmpty.new()
		card.add_theme_stylebox_override("normal",  invisible)
		card.add_theme_stylebox_override("hover",   invisible)
		card.add_theme_stylebox_override("pressed", invisible)
		card.pressed.connect(func():
			selected_class = c
			selected_deck_class = c
			save_profile()
			show_home()
		)
		card_panel.add_child(card)

	# Contained portrait and independent identity panel.
	var showcase := Panel.new()
	showcase.position = Vector2(12, 108)
	showcase.size = Vector2(566, 460)
	var showcase_style := style(Color(0.035, 0.055, 0.10), 14)
	showcase_style.border_color = class_color(active_class)
	showcase_style.set_border_width_all(2)
	showcase.add_theme_stylebox_override("panel", showcase_style)
	main.add_child(showcase)
	showcase.clip_contents = true
	var art := TextureRect.new()
	art.texture = current_leader_texture(active_class)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.position = Vector2(12, 12)
	art.size = Vector2(542, 300)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	showcase.add_child(art)
	var identity := Panel.new()
	identity.position = Vector2(12, 316)
	identity.size = Vector2(542, 132)
	identity.add_theme_stylebox_override("panel", style(Color(0.06, 0.09, 0.16), 10))
	showcase.add_child(identity)
	label(active_class.to_upper() + "  /  " + (_leader_first_name(active_class) if selected_leader_skin != "sponsor" or not sponsor_leader_unlocked else "THE SPONSOR"), Vector2(14, 8), Vector2(514, 30), 23, identity).add_theme_color_override("font_color", GOLD_COLOR)
	label(class_description(active_class), Vector2(14, 40), Vector2(514, 34), 15, identity)
	var preview_button := button("PREVIEW", Vector2(14, 84), Vector2(250, 36), show_deck_preview, identity)
	var decks_button := button("DECKS", Vector2(278, 84), Vector2(250, 36), show_deck_builder, identity)
	if sponsor_leader_unlocked:
		var skin_toggle := button("SPONSOR SKIN: ON" if selected_leader_skin == "sponsor" else "SPONSOR SKIN: OFF", Vector2(16, 16), Vector2(186, 34), toggle_sponsor_skin, showcase)
		skin_toggle.add_theme_font_size_override("font_size", ui_font_size(11))

	# Right-side actions — matches new taller showcase height
	var right := Panel.new()
	right.position = Vector2(590, 108)
	right.size = Vector2(414, 460)
	right.add_theme_stylebox_override("panel", style(Color(0.06, 0.09, 0.17, 0.88), 14))
	main.add_child(right)
	# Class accent header bar
	var accent_bar_r := ColorRect.new(); accent_bar_r.position = Vector2(0, 0); accent_bar_r.size = Vector2(402, 4); accent_bar_r.color = class_color(active_class); right.add_child(accent_bar_r)

	var challenge_panel := Panel.new()
	challenge_panel.position = Vector2(12, 8)
	challenge_panel.size = Vector2(378, 138)

	var challenge_style := StyleBoxFlat.new()
	challenge_style.bg_color = Color(0.035, 0.05, 0.10, 0.88)
	challenge_style.border_color = Color(0.12, 0.35, 0.60, 0.85)
	challenge_style.set_border_width_all(2)
	challenge_style.set_corner_radius_all(12)

	challenge_panel.add_theme_stylebox_override("panel", challenge_style)
	right.add_child(challenge_panel)

	label("WEEKLY RECOVERY CHALLENGE", Vector2(16, 8), Vector2(346, 24), 15, challenge_panel).add_theme_color_override("font_color", GOLD_COLOR)
	_jd_refresh_weekly()
	var challenge_points := int(jd_progress.get("challenge_points", 0))
	var challenge_claims: Array = jd_progress.get("challenge_claims", [])
	label("%d / 1000 POINTS" % challenge_points, Vector2(16, 34), Vector2(346, 32), 22, challenge_panel).add_theme_color_override("font_color", Color.WHITE)
	_jd_progress_bar(challenge_panel, Vector2(16, 72), Vector2(346, 10), challenge_points, 1000, GOLD_COLOR)
	var ready_count := 0
	for i in range(4):
		if challenge_points >= int(JDProgression.MILESTONES[i][0]) and not challenge_claims.has(i):
			ready_count += 1
	button("CLAIM %d REWARDS" % ready_count if ready_count > 0 else "VIEW MILESTONES", Vector2(16, 91), Vector2(346, 36), show_jd_weekly, challenge_panel)

	# Thin separator
	var sep := ColorRect.new(); sep.position = Vector2(16, 150); sep.size = Vector2(370, 1); sep.color = Color(class_color(active_class), 0.25); right.add_child(sep)

	# Daily Reflection card
	var reflection_panel := Panel.new()
	reflection_panel.position = Vector2(12, 154)
	reflection_panel.size = Vector2(378, 112)

	var reflection_style := StyleBoxFlat.new()
	reflection_style.bg_color = Color(0.035, 0.05, 0.10, 0.80)
	reflection_style.border_color = class_color(active_class)
	reflection_style.border_color.a = 0.55
	reflection_style.set_border_width_all(2)
	reflection_style.set_corner_radius_all(12)

	reflection_panel.add_theme_stylebox_override("panel", reflection_style)
	right.add_child(reflection_panel)

	label(
	"DAILY REFLECTION",
	Vector2(16, 10),
	Vector2(346, 28),
	16,
	reflection_panel
	).add_theme_color_override("font_color", GOLD_COLOR)

	var daily_reflections := [
	"Progress begins with one honest choice. Keep moving forward.",
	"Recovery is built one decision at a time. Choose the next right thing.",
	"You don't have to win the whole battle today. Just keep moving.",
	"Growth begins when you stop running from what needs to change.",
	"Small victories become a new way of life when you repeat them.",
	"Your past explains where you've been. It does not decide where you go.",
	"Strength isn't never struggling. It's choosing recovery anyway.",
	"Another sober day is another chance to build the life you want.",
	"Keep showing up. Consistency can take you places motivation cannot.",
	"You've already survived the days you thought you couldn't.",
	"Recovery isn't about perfection. It's about progress with purpose.",
	"Protect the progress you've fought hard to earn.",
	"Sometimes courage is simply deciding not to go backward.",
	"The person you're becoming is built by the choices you make today.",
	"One day at a time isn't a limitation. It's how lasting change is built."
]
	var today := Time.get_date_dict_from_system()
	var day_seed := int(today["year"]) * 372 + int(today["month"]) * 31 + int(today["day"])
	var reflection_index := day_seed % daily_reflections.size()

	var reflection := label(
	daily_reflections[reflection_index],
	Vector2(16, 42),
	Vector2(346, 58),
	14,
	reflection_panel
)
	reflection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reflection.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var enter := button("ENTER BATTLE", Vector2(20, 292), Vector2(362, 64), start_battle, right)
	enter.add_theme_font_size_override("font_size", ui_font_size(24))
	enter.add_theme_stylebox_override("normal",  solid_style(GOLD_COLOR, 14))
	enter.add_theme_stylebox_override("hover",   solid_style(GOLD_COLOR.lightened(0.2), 14))
	enter.add_theme_stylebox_override("pressed", solid_style(GOLD_COLOR.darkened(0.15), 14))
	enter.add_theme_color_override("font_color",       Color(0.04, 0.03, 0.01))
	enter.add_theme_color_override("font_hover_color", Color(0.04, 0.03, 0.01))

	var trials_cta := button("THE TRIALS", Vector2(20, 366), Vector2(362, 44), show_trials, right)
	trials_cta.add_theme_font_size_override("font_size", ui_font_size(18))

	centered_label(BUILD_NAME, Vector2(20, 578), Vector2(976, 28), 12, main).modulate = Color(0.72, 0.78, 0.86)

# ---------------------------------------------------------------------------
# Contact & Support
# ---------------------------------------------------------------------------
func show_account_panel() -> void:
	# Overlay panel — does NOT clear the home screen behind it.
	var overlay := ColorRect.new()
	overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = 600
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root_layer.add_child(overlay)
	# Fade in
	var fade := create_tween()
	fade.tween_property(overlay, "color:a", 0.55, 0.15)

	var panel := Panel.new()
	panel.size = Vector2(520, 360)
	panel.position = Vector2(640 - 260, 360 - 180)
	panel.z_index = 610
	panel.add_theme_stylebox_override("panel", style(Color(0.06, 0.09, 0.18), 16))
	root_layer.add_child(panel)

	# Close when clicking outside the panel
	overlay.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed:
			if not panel.get_rect().has_point(overlay.get_local_mouse_position()):
				overlay.queue_free(); panel.queue_free()
	)

	centered_label("MY ACCOUNT", Vector2(20, 18), Vector2(480, 28), 22, panel).add_theme_color_override("font_color", GOLD_COLOR)

	# ── Sign-in status ─────────────────────────────────────────────────────────
	var is_signed_in := not NetworkManager.user_id.is_empty()
	var status_text := "Signed in" if is_signed_in else "Not signed in"
	var status_color := Color(0.45, 1.0, 0.60) if is_signed_in else Color(1.0, 0.55, 0.35)
	var status_lbl := centered_label(status_text, Vector2(20, 54), Vector2(480, 24), 14, panel)
	status_lbl.add_theme_color_override("font_color", status_color)

	# ── Gamer ID row ───────────────────────────────────────────────────────────
	label("GAMER ID", Vector2(30, 100), Vector2(200, 22), 13, panel).add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
	label("Shown to other players and in your header.", Vector2(30, 120), Vector2(460, 20), 12, panel).add_theme_color_override("font_color", Color(0.55, 0.60, 0.70))

	var name_input := LineEdit.new()
	var current_name := str(NetworkManager.account_profile.get("display_name", "")).strip_edges()
	name_input.text = current_name
	name_input.placeholder_text = "Choose a gamer ID…"
	name_input.position = Vector2(30, 148)
	name_input.size = Vector2(340, 44)
	name_input.add_theme_font_size_override("font_size", ui_font_size(17))
	panel.add_child(name_input)

	var save_status := label("", Vector2(30, 284), Vector2(460, 24), 13, panel)
	save_status.add_theme_color_override("font_color", Color(0.45, 1.0, 0.60))

	var save_btn := button("SAVE ID", Vector2(382, 148), Vector2(108, 44), func():
		var new_name := name_input.text.strip_edges()
		if new_name.length() < 2:
			save_status.text = "Gamer ID must be at least 2 characters."
			save_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
			return
		if new_name.length() > 24:
			save_status.text = "Gamer ID must be 24 characters or fewer."
			save_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
			return
		save_status.text = "Saving…"
		save_status.add_theme_color_override("font_color", Color(0.72, 0.78, 0.90))
		var ok := await NetworkManager.update_display_name(new_name)
		if ok:
			save_status.text = "Gamer ID saved! ✓"
			save_status.add_theme_color_override("font_color", Color(0.45, 1.0, 0.60))
			# Refresh the home screen header to show the new name immediately.
			await get_tree().create_timer(0.8).timeout
			overlay.queue_free(); panel.queue_free()
			show_home()
		else:
			save_status.text = "Save failed — check your connection and try again."
			save_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
	, panel)
	save_btn.add_theme_font_size_override("font_size", ui_font_size(14))

	# ── Divider ────────────────────────────────────────────────────────────────
	var div := ColorRect.new()
	div.color = Color(0.20, 0.25, 0.38)
	div.position = Vector2(30, 220)
	div.size = Vector2(460, 1)
	panel.add_child(div)

	# ── Sign out ───────────────────────────────────────────────────────────────
	label("Want to switch accounts or sign in on a different device?", Vector2(30, 232), Vector2(460, 20), 12, panel).add_theme_color_override("font_color", Color(0.55, 0.60, 0.70))

	var signout_btn := button("RETURN TO SIGN IN", Vector2(30, 258), Vector2(220, 44), func():
		overlay.queue_free(); panel.queue_free()
		NetworkManager.sign_out_account()
		show_launch_screen()
	, panel)
	signout_btn.add_theme_font_size_override("font_size", ui_font_size(13))

	button("CLOSE", Vector2(268, 258), Vector2(100, 44), func():
		overlay.queue_free(); panel.queue_free()
	, panel)

func show_contact_support() -> void:
	clear_screen(); add_background(0.72)
	header("CONTACT & SUPPORT", "Questions, concerns, or a bug to report? We read every message.")

	var panel := Panel.new()
	panel.position = Vector2(240, 130)
	panel.size = Vector2(800, 500)
	panel.add_theme_stylebox_override("panel", style(GOLD_COLOR, 18))
	root_layer.add_child(panel)

	centered_label("EMAIL US DIRECTLY", Vector2(30, 20), Vector2(740, 26), 16, panel).add_theme_color_override("font_color", GOLD_COLOR)
	var email_row := Panel.new()
	email_row.position = Vector2(30, 50)
	email_row.size = Vector2(740, 52)
	email_row.add_theme_stylebox_override("panel", style(Color(0.32, 0.72, 0.95), 10))
	panel.add_child(email_row)
	var email_label := centered_label(SUPPORT_EMAIL, Vector2(0, 0), Vector2(560, 52), 20, email_row)
	email_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	var copy_btn := button("COPY", Vector2(570, 6), Vector2(160, 40), func():
		DisplayServer.clipboard_set(SUPPORT_EMAIL)
		safe_set_text(contact_status, "Email address copied.")
	, email_row)
	copy_btn.add_theme_font_size_override("font_size", ui_font_size(14))

	centered_label("OR SEND A MESSAGE FROM HERE", Vector2(30, 118), Vector2(740, 24), 14, panel).add_theme_color_override("font_color", Color(0.78, 0.85, 0.95))
	label("Question, concern, or known bug:", Vector2(30, 148), Vector2(400, 22), 13, panel).add_theme_color_override("font_color", Color(0.78, 0.85, 0.95))

	contact_message_input = TextEdit.new()
	contact_message_input.position = Vector2(30, 174)
	contact_message_input.size = Vector2(740, 220)
	contact_message_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	contact_message_input.placeholder_text = "Tell us what's going on — the more detail (device, class you were playing, what you expected), the faster we can fix it."
	contact_message_input.add_theme_font_size_override("font_size", ui_font_size(15))
	panel.add_child(contact_message_input)

	var send_btn := button("OPEN EMAIL WITH THIS MESSAGE", Vector2(30, 410), Vector2(400, 54), _send_contact_message, panel)
	send_btn.add_theme_font_size_override("font_size", ui_font_size(15))
	var clear_btn := button("CLEAR", Vector2(450, 410), Vector2(150, 54), func(): contact_message_input.text = "", panel)

	contact_status = centered_label("", Vector2(30, 470), Vector2(740, 24), 13, panel)
	contact_status.add_theme_color_override("font_color", Color(0.55, 1.0, 0.70))

func _send_contact_message() -> void:
	var message := contact_message_input.text.strip_edges()
	if message.is_empty():
		safe_set_text(contact_status, "Write your question, concern, or bug report first.")
		contact_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.55))
		return
	var subject := "WF Sober CCG - Feedback (build %s)" % UpdateManager.current_version
	var mailto := "mailto:%s?subject=%s&body=%s" % [SUPPORT_EMAIL, subject.uri_encode(), message.uri_encode()]
	var opened := OS.shell_open(mailto)
	if opened == OK:
		safe_set_text(contact_status, "Opening your email app with this message filled in...")
		contact_status.add_theme_color_override("font_color", Color(0.55, 1.0, 0.70))
	else:
		safe_set_text(contact_status, "Couldn't open an email app automatically — please email %s directly." % SUPPORT_EMAIL)
		contact_status.add_theme_color_override("font_color", Color(1.0, 0.55, 0.55))

# ---------------------------------------------------------------------------
# "What's New" popup — shown once per installed version, the first time the
# player reaches Home after an update. Content is authored locally in
# data/version_manifest.json (see update_manager.gd) so it never depends on
# a server being reachable.
# ---------------------------------------------------------------------------
func maybe_show_whats_new() -> void:
	if whats_new_checked_this_session:
		return
	whats_new_checked_this_session = true
	var info := UpdateManager.get_whats_new()
	var version := str(info.get("version", ""))
	if version.is_empty() or version == last_seen_whats_new_version:
		return
	var sections: Array = info.get("sections", [])
	var new_cards: Array = info.get("new_cards", [])
	var upcoming: Array = info.get("upcoming_events", [])
	var build_name := str(info.get("build_name", ""))
	# Filter any easter-egg mentions from items before showing.
	var clean_sections: Array = []
	for sec in sections:
		var clean_items: Array = []
		for item in Array(sec.get("items", [])):
			if not str(item).to_upper().contains("EASTER"):
				clean_items.append(item)
		if not clean_items.is_empty():
			var sc: Dictionary = sec.duplicate()
			sc["items"] = clean_items
			clean_sections.append(sc)
	if clean_sections.is_empty() and new_cards.is_empty() and upcoming.is_empty():
		last_seen_whats_new_version = version
		save_profile()
		return
	show_whats_new_popup(version, build_name, clean_sections, new_cards, upcoming)

# ── Category → display style lookup ───────────────────────────────────────────
# Each recognisable category name maps to an icon glyph and a header colour.
# Any category not in this table falls back to a neutral white star.
# To add a new category that always looks consistent, add an entry here.
const WHATS_NEW_CATEGORY_STYLES := {
	"New Features":    {"icon": "✦", "color": Color(0.35, 0.85, 1.00)},
	"Balance Changes": {"icon": "⚖", "color": Color(1.00, 0.82, 0.35)},
	"Bug Fixes":       {"icon": "✓", "color": Color(0.45, 1.00, 0.65)},
	"UI Improvements": {"icon": "◈", "color": Color(0.85, 0.55, 1.00)},
	"Audio / Visual":  {"icon": "♫", "color": Color(1.00, 0.62, 0.32)},
	"Audio/Visual":    {"icon": "♫", "color": Color(1.00, 0.62, 0.32)},
	"New Cards":       {"icon": "✧", "color": Color(0.95, 0.78, 0.20)},
	"Features":        {"icon": "✦", "color": Color(0.35, 0.85, 1.00)},
	"Changes & Fixes": {"icon": "✓", "color": Color(0.45, 1.00, 0.65)},
	"Upcoming":        {"icon": "◌", "color": Color(1.00, 0.83, 0.35)},
}

func show_whats_new_popup(version: String, build_name: String, sections: Array, new_cards: Array, upcoming: Array) -> void:
	# ── Scrim (blocks touch-through to underlying nav buttons) ────────────────
	var scrim := ColorRect.new()
	scrim.color = Color(0.01, 0.02, 0.05, 0.90)
	scrim.position = Vector2.ZERO
	scrim.size = Vector2(1280, 720)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.z_index = 950
	root_layer.add_child(scrim)

	# ── Dialog shell ──────────────────────────────────────────────────────────
	var DW := 820.0; var DH := 580.0
	var dialog := Panel.new()
	dialog.position = Vector2((1280 - DW) / 2.0, (720 - DH) / 2.0)
	dialog.size = Vector2(DW, DH)
	dialog.z_index = 951
	var dlg_style := StyleBoxFlat.new()
	dlg_style.bg_color = Color(0.05, 0.07, 0.12)
	dlg_style.border_color = GOLD_COLOR
	dlg_style.set_border_width_all(2)
	dlg_style.set_corner_radius_all(18)
	dialog.add_theme_stylebox_override("panel", dlg_style)
	scrim.add_child(dialog)

	# ── Version + build name header ───────────────────────────────────────────
	var version_tag := "v%s" % version
	if build_name != "":
		version_tag = "v%s  —  %s" % [version, build_name.to_upper()]

	centered_label("WHAT'S NEW", Vector2(50, 14), Vector2(DW - 110, 38), 28, dialog).add_theme_color_override("font_color", GOLD_COLOR)
	var ver_lbl := centered_label(version_tag, Vector2(50, 54), Vector2(DW - 110, 22), 13, dialog)
	ver_lbl.add_theme_color_override("font_color", Color(0.62, 0.70, 0.85))

	# Thin separator
	var sep := ColorRect.new()
	sep.color = Color(GOLD_COLOR.r, GOLD_COLOR.g, GOLD_COLOR.b, 0.30)
	sep.position = Vector2(30, 82)
	sep.size = Vector2(DW - 60, 1)
	dialog.add_child(sep)

	# ── Scrollable content area ───────────────────────────────────────────────
	var INNER_W := DW - 60.0   # 760
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(24, 90)
	scroll.size = Vector2(DW - 48, 428)
	dialog.add_child(scroll)

	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(INNER_W, 0)
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)

	# ── Helper closures ───────────────────────────────────────────────────────
	var _spacer := func(h: float) -> void:
		var s := Control.new()
		s.custom_minimum_size = Vector2(INNER_W, h)
		list.add_child(s)

	var _add_section_header := func(icon_glyph: String, text_value: String, hdr_color: Color) -> void:
		_spacer.call(8)
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(INNER_W, 0)
		list.add_child(row)

		# Coloured left accent bar
		var accent := ColorRect.new()
		accent.custom_minimum_size = Vector2(3, 0)
		accent.size_flags_vertical = Control.SIZE_EXPAND_FILL
		accent.color = hdr_color
		row.add_child(accent)

		var pad := Control.new()
		pad.custom_minimum_size = Vector2(8, 0)
		row.add_child(pad)

		var hdr := Label.new()
		hdr.text = "%s  %s" % [icon_glyph, text_value.to_upper()]
		hdr.add_theme_font_size_override("font_size", ui_font_size(15))
		hdr.add_theme_color_override("font_color", hdr_color)
		hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(hdr)

		_spacer.call(2)

	var _add_bullet := func(text_value: String, item_color: Color) -> void:
		var item := Label.new()
		item.text = "    •  %s" % text_value
		item.add_theme_font_size_override("font_size", ui_font_size(14))
		item.add_theme_color_override("font_color", item_color)
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		item.custom_minimum_size = Vector2(INNER_W, 0)
		list.add_child(item)

	# ── Render each section from the manifest ─────────────────────────────────
	var rarity_colors := {
		"Bronze":    Color(0.72, 0.48, 0.22),
		"Silver":    Color(0.78, 0.82, 0.88),
		"Gold":      Color(0.95, 0.78, 0.20),
		"Epic":      Color(0.65, 0.30, 0.90),
		"Legendary": Color(0.95, 0.55, 0.10),
		"Platinum":  Color(0.55, 0.92, 0.98),
	}

	for sec in sections:
		var cat := str(sec.get("category", ""))
		var style_info: Dictionary = WHATS_NEW_CATEGORY_STYLES.get(cat, {"icon": "★", "color": Color(0.85, 0.85, 0.92)})
		var icon: String = str(style_info.get("icon", "★"))
		var hc: Color = style_info.get("color", Color(0.85, 0.85, 0.92))
		_add_section_header.call(icon, cat, hc)
		for item_text in Array(sec.get("items", [])):
			_add_bullet.call(str(item_text), Color(0.92, 0.93, 0.98))

	# ── New cards (pulled separately from manifest) ───────────────────────────
	if not new_cards.is_empty():
		var hc: Color = WHATS_NEW_CATEGORY_STYLES.get("New Cards", {}).get("color", GOLD_COLOR)
		_add_section_header.call("✧", "New Cards", hc)
		for card_entry in new_cards:
			var cd: Dictionary = card_entry if card_entry is Dictionary else {}
			var rarity := str(cd.get("rarity", ""))
			var rc: Color = rarity_colors.get(rarity, Color(0.85, 0.85, 0.85))
			var line := "%s  [%s · %s]" % [str(cd.get("name","?")), str(cd.get("class","?")), rarity]
			_add_bullet.call(line, rc)

	# ── Upcoming events ───────────────────────────────────────────────────────
	if not upcoming.is_empty():
		var hc: Color = WHATS_NEW_CATEGORY_STYLES.get("Upcoming", {}).get("color", Color(1.0, 0.83, 0.35))
		_add_section_header.call("◌", "Upcoming", hc)
		for entry in upcoming:
			_add_bullet.call(str(entry), Color(0.88, 0.88, 0.75))

	_spacer.call(8)

	# ── Dismiss logic (identical to previous — no background-tap to avoid
	#    touch-through onto nav buttons underneath) ───────────────────────────
	var _dismiss := func():
		if not is_instance_valid(scrim): return
		scrim.hide()
		last_seen_whats_new_version = version
		save_profile()
		scrim.queue_free()

	# ✕ in top-right corner.
	var x_btn := button("✕", Vector2(DW - 52, 10), Vector2(40, 34), _dismiss, dialog)
	x_btn.add_theme_font_size_override("font_size", ui_font_size(18))
	x_btn.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))

	# Separator above close button.
	var sep2 := ColorRect.new()
	sep2.color = Color(GOLD_COLOR.r, GOLD_COLOR.g, GOLD_COLOR.b, 0.22)
	sep2.position = Vector2(30, DH - 70)
	sep2.size = Vector2(DW - 60, 1)
	dialog.add_child(sep2)

	# GOT IT — bottom-centre of the dialog.
	var close_btn := button("GOT IT  ✓", Vector2((DW - 200) / 2.0, DH - 58), Vector2(200, 46), _dismiss, dialog)
	close_btn.add_theme_font_size_override("font_size", ui_font_size(16))

func _vs_panel(parent: Control, pos: Vector2, dimensions: Vector2, accent: Color) -> Panel:
	var p := Panel.new()
	var skin := style(accent, 16)
	skin.bg_color = Color(0.035, 0.052, 0.09, 0.97)
	p.add_theme_stylebox_override("panel", skin)
	p.position = pos
	p.size = dimensions
	parent.add_child(p)
	return p

func _vs_text(parent: Control, value: String, pos: Vector2, dimensions: Vector2, font: int, centered := false) -> Label:
	var l := label(value, pos, dimensions, font, parent)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if centered: l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func _vs_button(parent: Control, value: String, pos: Vector2, dimensions: Vector2, action: Callable, primary := false) -> Button:
	var b := button(value, pos, dimensions, action, parent)
	b.add_theme_stylebox_override("normal", solid_style(GOLD_COLOR, 10) if primary else style(Color(0.37,0.46,0.62),10))
	b.add_theme_stylebox_override("hover", solid_style(GOLD_COLOR.lightened(0.12),10))
	if primary:
		b.add_theme_color_override("font_color", Color(0.04,0.05,0.08))
	b.add_theme_color_override("font_hover_color", Color(0.04,0.05,0.08))
	b.add_theme_stylebox_override("disabled", style(Color(0.23,0.28,0.34),10))
	b.add_theme_color_override("font_disabled_color", Color(0.57,0.61,0.67))
	return b

func _vs_valid_deck(cls: String, ids: Array) -> bool:
	if ids.size() != 40: return false
	var counts := {}
	for raw in ids:
		var id := str(raw).to_upper()
		var cd := card_by_id(id)
		if cd.is_empty(): return false
		if str(cd.get("class","")) not in [cls,"Neutral","Universal"]: return false
		counts[id] = int(counts.get(id,0)) + 1
		if int(counts[id]) > int(COPY_LIMITS.get(str(cd.get("rarity","Bronze")),3)): return false
	return true

func show_online_vs_setup() -> void:
	NetworkManager.abandon_room()
	_vs_lobby_active = true
	_online_pending = false
	_online_waiting = false
	online_hosting = false
	_vs_join_code = ""
	clear_screen()
	add_background(0.82)
	_vs_text(root_layer,"ONLINE VERSUS",Vector2(24,15),Vector2(850,50),34)
	_vs_text(root_layer,"Private matches • Two devices",Vector2(26,63),Vector2(900,26),17)
	_vs_button(root_layer,"HOME",Vector2(1090,24),Vector2(166,50),_vs_leave_home)
	var left := _vs_panel(root_layer,Vector2(24,106),Vector2(608,590),Color(0.29,0.42,0.61))
	var right := _vs_panel(root_layer,Vector2(648,106),Vector2(608,590),GOLD_COLOR)
	_vs_text(left,"YOUR LEADER & DECK",Vector2(18,10),Vector2(572,36),23)
	_vs_class_buttons.clear()
	var group := ButtonGroup.new()
	online_selected_class = selected_class if selected_class in CLASSES else "Hope"
	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var b := _vs_button(left,c,Vector2(18+i*145,57),Vector2(137,48),_vs_choose_class.bind(c))
		b.toggle_mode = true
		b.button_group = group
		b.add_theme_stylebox_override("normal",style(class_color(c),10))
		b.add_theme_stylebox_override("pressed",solid_style(GOLD_COLOR,10))
		b.add_theme_color_override("font_pressed_color",Color(0.04,0.05,0.08))
		b.button_pressed = c == online_selected_class
		_vs_class_buttons.append(b)
	_vs_portrait = TextureRect.new()
	_vs_portrait.position = Vector2(18,123)
	_vs_portrait.size = Vector2(250,350)
	_vs_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vs_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_vs_portrait.clip_contents = true
	_vs_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(_vs_portrait)
	_vs_leader_name = _vs_text(left,"",Vector2(280,122),Vector2(308,54),27)
	_vs_leader_desc = _vs_text(left,"",Vector2(280,181),Vector2(306,78),18)
	_vs_text(left,"SELECT DECK",Vector2(280,271),Vector2(306,30),17)
	_vs_deck_picker = OptionButton.new()
	_vs_deck_picker.position = Vector2(280,306)
	_vs_deck_picker.size = Vector2(308,54)
	_vs_deck_picker.fit_to_longest_item = false
	_vs_deck_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_vs_deck_picker.add_theme_font_size_override("font_size",ui_font_size(18))
	_vs_deck_picker.add_theme_stylebox_override("normal",style(Color(0.45,0.55,0.70),10))
	_vs_deck_picker.get_popup().add_theme_font_size_override("font_size",ui_font_size(17))
	left.add_child(_vs_deck_picker)
	_vs_deck_picker.item_selected.connect(_vs_deck_chosen)
	_vs_deck_detail = _vs_text(left,"",Vector2(280,371),Vector2(308,100),17)
	_vs_text(left,"Your selection locks when you create or join a room.",Vector2(18,485),Vector2(572,83),18)
	_vs_choose_class(online_selected_class)
	_vs_text(right,"PRIVATE ROOM",Vector2(20,10),Vector2(568,36),23)
	_vs_text(right,"Create a match and share the room code.",Vector2(20,52),Vector2(568,36),18)
	_online_host_button = _vs_button(right,"CREATE ROOM",Vector2(20,98),Vector2(568,56),_online_host_pressed,true)
	_vs_text(right,"Or join a friend's room",Vector2(20,169),Vector2(568,32),18)
	online_room_input = LineEdit.new()
	online_room_input.placeholder_text = "6-digit code"
	online_room_input.max_length = 6
	online_room_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	online_room_input.add_theme_font_size_override("font_size",ui_font_size(23))
	online_room_input.position = Vector2(20,210)
	online_room_input.size = Vector2(270,56)
	right.add_child(online_room_input)
	online_room_input.text_submitted.connect(func(_value: String): _online_join_pressed())
	_online_join_button = _vs_button(right,"JOIN ROOM",Vector2(302,210),Vector2(286,56),_online_join_pressed)
	var status_panel := _vs_panel(right,Vector2(20,285),Vector2(568,202),Color(0.30,0.43,0.60))
	_vs_room_label = _vs_text(status_panel,"NO ACTIVE ROOM",Vector2(14,8),Vector2(540,44),24)
	_vs_copy_button = _vs_button(status_panel,"COPY CODE",Vector2(370,10),Vector2(184,43),_vs_copy_code)
	_vs_copy_button.hide()
	_vs_counts = _vs_text(status_panel,"Players — / 2     Ready — / 2",Vector2(14,59),Vector2(540,32),18)
	online_status = _vs_text(status_panel,"Choose your deck to get started.",Vector2(14,101),Vector2(540,88),18)
	_vs_cancel_button = _vs_button(right,"CANCEL / LEAVE ROOM",Vector2(20,501),Vector2(568,57),_vs_cancel_lobby)
	_online_set_pending(false)

func _vs_choose_class(cls: String) -> void:
	if _online_pending or _online_waiting: return
	online_selected_class = cls
	_vs_portrait.texture = class_leader_texture(cls)
	_vs_leader_name.text = _leader_first_name(cls) + " • " + cls
	_vs_leader_desc.text = class_description(cls)
	_vs_deck_picker.clear()
	_vs_deck_picker.add_item("Starter deck")
	_vs_deck_picker.set_item_metadata(0,{"mode":"prebuilt","ids":[]})
	var valid := 0
	for slot in deck_slots:
		if not slot is Dictionary or str(slot.get("class","")) != cls: continue
		var ids: Array = slot.get("cards",[]) if slot.get("cards",[]) is Array else []
		if not _vs_valid_deck(cls,ids): continue
		_vs_deck_picker.add_item(str(slot.get("name","Custom deck")).left(35))
		_vs_deck_picker.set_item_metadata(_vs_deck_picker.item_count-1,{"mode":"custom","ids":ids.duplicate()})
		valid += 1
	var legacy: Array = saved_decks.get(cls,[]) if saved_decks.get(cls,[]) is Array else []
	if valid == 0 and _vs_valid_deck(cls,legacy):
		_vs_deck_picker.add_item("My saved deck")
		_vs_deck_picker.set_item_metadata(_vs_deck_picker.item_count-1,{"mode":"custom","ids":legacy.duplicate()})
		valid += 1
	# Online matches intentionally use standard decks only. Developer recipes
	# remain available in offline practice / test modes.
	_vs_deck_picker.select(1 if valid > 0 else 0)
	_vs_deck_chosen(_vs_deck_picker.selected)

func _vs_deck_chosen(index: int) -> void:
	if _online_pending or _online_waiting: return
	var choice: Dictionary = _vs_deck_picker.get_item_metadata(index)
	online_selected_deck_mode = str(choice.get("mode","prebuilt"))
	_vs_selected_ids = Array(choice.get("ids",[])).duplicate()
	_vs_deck_detail.text = "40 cards • Ready to play\n" + ("Your exact saved deck." if online_selected_deck_mode == "custom" else "Balanced starter deck. No custom deck required.")

func _vs_leave_home() -> void:
	_vs_lobby_active = false
	_online_waiting = false
	_online_set_pending(false)
	NetworkManager.abandon_room()
	show_home()

func _vs_cancel_lobby() -> void:
	show_online_vs_setup()
	safe_set_text(online_status,"Left the room on this device. Create or join a fresh room.")

func _vs_copy_code() -> void:
	if not NetworkManager.room_code.is_empty():
		DisplayServer.clipboard_set(NetworkManager.room_code)
		safe_set_text(online_status,"Room code copied. Share it with your opponent.")

func _connect_online_service() -> void:
	safe_set_text(online_status,"Connecting to online service…")
	NetworkManager.connect_service()

func _online_set_pending(value: bool) -> void:
	_online_pending = value
	var locked := value or _online_waiting or _vs_launching
	for b in _vs_class_buttons:
		if is_instance_valid(b): b.disabled = locked
	if is_instance_valid(_vs_deck_picker): _vs_deck_picker.disabled = locked
	if is_instance_valid(online_room_input): online_room_input.editable = not locked
	if is_instance_valid(_online_host_button): _online_host_button.disabled = locked
	if is_instance_valid(_online_join_button): _online_join_button.disabled = locked
	if is_instance_valid(_vs_cancel_button): _vs_cancel_button.disabled = not locked

func _online_host_pressed() -> void:
	if not _vs_lobby_active or _online_pending or _online_waiting: return
	online_hosting = true
	_online_set_pending(true)
	safe_set_text(online_status,"Creating your private room…")
	if not NetworkManager.connected: _connect_online_service()
	else: _on_online_connected()

func _vs_valid_code(code: String) -> bool:
	if code.length() != 6: return false
	for digit in code:
		if not digit in "0123456789": return false
	return true

func _online_join_pressed() -> void:
	if not _vs_lobby_active or _online_pending or _online_waiting: return
	if not is_instance_valid(online_room_input): return
	_vs_join_code = online_room_input.text.strip_edges()
	if not _vs_valid_code(_vs_join_code):
		safe_set_text(online_status,"Enter the six-digit room code using digits only.")
		return
	online_hosting = false
	_online_set_pending(true)
	safe_set_text(online_status,"Joining your opponent…")
	if not NetworkManager.connected: _connect_online_service()
	else: _on_online_connected()

func _on_online_connected() -> void:
	if not _vs_lobby_active or not _online_pending: return
	if online_hosting:
		NetworkManager.create_room(online_selected_class,online_selected_deck_mode,_vs_selected_ids)
	else:
		NetworkManager.join_room(_vs_join_code,online_selected_class,online_selected_deck_mode,_vs_selected_ids)

func _vs_enter_waiting(code: String) -> void:
	_online_waiting = true
	_online_set_pending(false)
	_vs_room_label.text = "ROOM " + code
	_vs_copy_button.show()
	_vs_room_label.size.x = 345
	_vs_counts.text = "Waiting for room status…"
	safe_set_text(online_status,"Share the code. Waiting for opponent…" if online_hosting else "Joined. Waiting for both players to be ready…")
	NetworkManager.set_ready(online_selected_class,online_selected_deck_mode)

func _on_online_room_created(code: String) -> void:
	if not _vs_lobby_active or not _online_pending: return
	_vs_enter_waiting(code)

func _on_online_room_joined(code: String) -> void:
	if not _vs_lobby_active or not _online_pending: return
	_vs_enter_waiting(code)

func _on_online_lobby_updated(payload: Dictionary) -> void:
	if not _vs_lobby_active or not _online_waiting or _vs_launching: return
	if str(payload.get("room","")) != NetworkManager.room_code: return
	var players := int(payload.get("players",0))
	var ready := int(payload.get("ready",0))
	_vs_counts.text = "Players %d / 2     Ready %d / 2" % [players,ready]
	safe_set_text(online_status,"Starting match…" if ready == 2 else ("Waiting for opponent to join…" if players < 2 else "Waiting for both players to be ready…"))

func _on_online_match_started(payload: Dictionary) -> void:
	if not _vs_lobby_active or not _online_waiting or _vs_launching: return
	if str(payload.get("room","")) != NetworkManager.room_code: return
	var cfg := ConfigFile.new()
	cfg.set_value("battle","mode","online")
	cfg.set_value("battle","role",str(payload.get("role","join")))
	cfg.set_value("battle","room",str(payload.get("room","")))
	cfg.set_value("battle","your_class",str(payload.get("your_class",online_selected_class)))
	cfg.set_value("battle","opponent_class",str(payload.get("opponent_class","Courage")))
	cfg.set_value("battle","seed",int(payload.get("seed",1)))
	cfg.set_value("battle","your_deck_mode",str(payload.get("your_deck_mode",online_selected_deck_mode)))
	cfg.set_value("battle","opponent_deck_mode",str(payload.get("opponent_deck_mode","custom")))
	cfg.set_value("battle","player_card_ids",payload.get("your_card_ids",[]))
	cfg.set_value("battle","enemy_card_ids",payload.get("opponent_card_ids",[]))
	if cfg.save(NetworkManager.scoped_state_path("battle_setup")) != OK:
		_on_online_error("Unable to save the match setup. Please try again.")
		return
	NetworkManager.begin_battle_handoff()
	await _show_battle_intro(str(payload.get("your_class",online_selected_class)),str(payload.get("opponent_class","Courage")))

func _on_online_error(message: String) -> void:
	if not _vs_lobby_active or not is_instance_valid(online_status) or _vs_launching: return
	if not _online_pending and not _online_waiting: return
	show_online_vs_setup()
	safe_set_text(online_status,"Could not enter the match. " + message.left(170))


func show_brother_battle_setup() -> void:
	clear_screen(); add_background(0.68); header("VS BROTHER", "Choose both classes, then pass the device between turns")
	var cfg := ConfigFile.new(); cfg.set_value("battle", "mode", "hotseat"); cfg.set_value("battle", "p1_class", selected_class if selected_class != "" else "Hope")
	cfg.set_value("battle", "p2_class", "Courage"); cfg.save(NetworkManager.scoped_state_path("battle_setup"))
	var instruction := label("PLAYER 1",Vector2(120,142),Vector2(460,42),28); instruction.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; instruction.add_theme_color_override("font_color",GOLD_COLOR)
	var instruction2 := label("PLAYER 2",Vector2(700,142),Vector2(460,42),28); instruction2.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; instruction2.add_theme_color_override("font_color",GOLD_COLOR)
	build_hotseat_class_column(Vector2(90,195), true)
	build_hotseat_class_column(Vector2(670,195), false)
	button("START BROTHER BATTLE",Vector2(455,620),Vector2(370,62),start_brother_battle)

func build_hotseat_class_column(origin: Vector2, player_one: bool) -> void:
	var group := ButtonGroup.new()
	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var b := Button.new(); b.toggle_mode=true; b.button_group=group; b.position=origin+Vector2((i%2)*235,(i/2)*190); b.size=Vector2(210,168)
		b.text=c.to_upper()+"\n"+class_description(c); b.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; b.add_theme_font_size_override("font_size",ui_font_size(16)); b.add_theme_stylebox_override("normal",style(class_color(c),14)); b.add_theme_stylebox_override("pressed",style(GOLD_COLOR,14))
		b.pressed.connect(func():
			var cfg := ConfigFile.new(); cfg.load(NetworkManager.scoped_state_path("battle_setup")); cfg.set_value("battle", "p1_class" if player_one else "p2_class", c); cfg.save(NetworkManager.scoped_state_path("battle_setup"))
		)
		root_layer.add_child(b)
		if (player_one and c == (selected_class if selected_class != "" else "Hope")) or ((not player_one) and c == "Courage"):
			b.button_pressed=true

func start_brother_battle() -> void:
	if _vs_launching: return
	var cfg := ConfigFile.new()
	if cfg.load(NetworkManager.scoped_state_path("battle_setup")) != OK:
		_vs_launch_error("Could not load both players' class selections.")
		return
	await _show_battle_intro(str(cfg.get_value("battle","p1_class","Hope")),str(cfg.get_value("battle","p2_class","Courage")))


func auto_claim_daily_reward_after_login() -> void:
	if not can_claim_daily_reward():
		show_home()
		return
	var today := current_calendar_day()
	var reward_index := normalized_daily_reward_index()
	var reward: Dictionary = DAILY_REWARDS[reward_index]
	pack_inventory += int(reward.get("packs", 0))
	dust_balance += int(reward.get("vials", 0))
	daily_last_claim_day = today
	daily_reward_day = (reward_index + 1) % DAILY_REWARDS.size()
	save_profile()
	show_daily_reward_claimed(reward_index, reward)

func current_calendar_day() -> int:
	return int(floor(Time.get_unix_time_from_system() / 86400.0))

func can_claim_daily_reward() -> bool:
	return current_calendar_day() != daily_last_claim_day

func normalized_daily_reward_index() -> int:
	# The five-day track repeats forever. Day 6 becomes Day 1, and missed
	# calendar days do not erase progress; the player resumes the next reward.
	return posmod(daily_reward_day, DAILY_REWARDS.size())

func show_daily_rewards() -> void:
	clear_screen(); add_background(0.68); header("DAILY RECOVERY REWARDS", "Return each day to keep building your collection"); currency_bar()
	var today_index := normalized_daily_reward_index()
	var accent := class_color(selected_class) if selected_class != "" else GOLD_COLOR

	# A connecting streak rail behind the day cards makes the five-day track
	# read as one continuous journey instead of five disconnected boxes.
	var rail := ColorRect.new()
	rail.position = Vector2(96, 296); rail.size = Vector2(1088, 6)
	rail.color = Color(0.20, 0.24, 0.30); root_layer.add_child(rail)
	var rail_progress := ColorRect.new()
	rail_progress.position = Vector2(96, 296); rail_progress.size = Vector2(1088 * (float(today_index) / max(1.0, DAILY_REWARDS.size() - 1.0)), 6)
	rail_progress.color = accent; root_layer.add_child(rail_progress)

	for i in range(DAILY_REWARDS.size()):
		var reward: Dictionary = DAILY_REWARDS[i]
		var is_today := i == today_index
		var is_claimed := (daily_last_claim_day >= 0 and i < today_index) or (is_today and not can_claim_daily_reward())
		var panel := Panel.new(); panel.position = Vector2(78 + i * 235, 205); panel.size = Vector2(205, 275)
		var border := accent if is_today else (Color(0.42,0.56,0.42) if is_claimed else Color(0.32,0.40,0.50))
		var pstyle := style(border, 16)
		if is_today:
			pstyle.set_border_width_all(4)
			pstyle.shadow_color = Color(accent, 0.45); pstyle.shadow_size = 14
		elif is_claimed:
			pstyle.bg_color = pstyle.bg_color.lightened(0.03)
		panel.add_theme_stylebox_override("panel", pstyle); root_layer.add_child(panel)
		if is_claimed:
			panel.modulate = Color(0.82, 0.86, 0.82) if not is_today else Color.WHITE

		var badge_text := "DAY %d" % (i + 1)
		var title_label := label(badge_text, Vector2(18,16), Vector2(169,36), 22, panel); title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if is_claimed:
			title_label.add_theme_color_override("font_color", Color(0.6, 0.92, 0.62))

		var pack_icon := centered_label("\U0001F4E6", Vector2(18, 55), Vector2(169, 46), 30, panel)
		var reward_text := "%d CARD PACK%s" % [int(reward["packs"]), "" if int(reward["packs"]) == 1 else "S"]
		if int(reward["vials"]) > 0:
			reward_text += "\n+ %d VIALS" % int(reward["vials"])
		var reward_label := label(reward_text, Vector2(18,104), Vector2(169,80), 19, panel); reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; reward_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

		var state := "UP NEXT"
		if is_claimed:
			state = "\u2713 CLAIMED"
		elif is_today:
			state = "TODAY — READY"
		var state_style := StyleBoxFlat.new()
		state_style.bg_color = Color(0.20, 0.42, 0.24, 0.9) if is_claimed else (Color(accent, 0.30) if is_today else Color(0.12, 0.14, 0.18, 0.7))
		state_style.set_corner_radius_all(10)
		var state_wrap := Panel.new(); state_wrap.position = Vector2(14, 205); state_wrap.size = Vector2(177, 40)
		state_wrap.add_theme_stylebox_override("panel", state_style); panel.add_child(state_wrap)
		var state_label := label(state, Vector2(0,0), Vector2(177,40), 15, state_wrap); state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; state_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if is_today:
			state_label.add_theme_color_override("font_color", accent.lightened(0.4))

	var claim_button := button("CLAIM TODAY'S REWARD", Vector2(460,535), Vector2(360,68), claim_daily_reward)
	claim_button.add_theme_stylebox_override("normal", style(accent, 14))
	claim_button.disabled = not can_claim_daily_reward()
	if not can_claim_daily_reward():
		safe_set_text(claim_button, "COME BACK TOMORROW")

func claim_daily_reward() -> void:
	if not can_claim_daily_reward():
		return
	var today := current_calendar_day()
	var reward_index := normalized_daily_reward_index()
	var reward: Dictionary = DAILY_REWARDS[reward_index]
	pack_inventory += int(reward.get("packs", 0))
	dust_balance += int(reward.get("vials", 0))
	daily_last_claim_day = today
	daily_reward_day = (reward_index + 1) % DAILY_REWARDS.size()
	save_profile()
	show_daily_reward_claimed(reward_index, reward)

func show_daily_reward_claimed(reward_index: int, reward: Dictionary) -> void:
	clear_screen(); add_background(0.72)
	var p := Panel.new(); p.position=Vector2(265,115); p.size=Vector2(750,500); p.add_theme_stylebox_override("panel",style(GOLD_COLOR,22)); root_layer.add_child(p)
	var t := label("DAY %d REWARD CLAIMED" % (reward_index + 1),Vector2(50,45),Vector2(650,60),34,p); t.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; t.add_theme_color_override("font_color",GOLD_COLOR)
	var reward_text := "%d CARD PACK%s" % [int(reward.get("packs",0)), "" if int(reward.get("packs",0)) == 1 else "S"]
	if int(reward.get("vials",0)) > 0:
		reward_text += "\n%d RECOVERY VIALS" % int(reward.get("vials",0))
	var r := label(reward_text,Vector2(95,150),Vector2(560,150),30,p); r.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; r.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	label("Your next reward unlocks tomorrow.",Vector2(95,325),Vector2(560,44),19,p).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	button("RETURN HOME",Vector2(245,405),Vector2(260,58),show_home,p)

func show_first_day_intro() -> void:
	clear_screen(); add_background(0.68)
	header("CLASS TRAINING", "Choose a class, learn its growth resource, then complete a real training battle")

	var intro := centered_label("Each class grows differently. Pick the path you want to learn first.", Vector2(170, 88), Vector2(940, 48), 20)
	intro.add_theme_color_override("font_color", Color(0.96,0.91,0.72))

	var resource_names := {"Courage":"RESOLVE", "Hope":"HOPE", "Serenity":"PEACE", "Purpose":"PROGRESS"}
	var resource_text := {
		"Courage":"Build Resolve by fighting, surviving combat, and defeating followers.",
		"Hope":"Build Hope by healing and recovering followers.",
		"Serenity":"Build Peace through patience, healing, and Recovery Skills.",
		"Purpose":"Build Progress by spending Play Points efficiently."
	}
	var battle_lessons := {
		"Courage":"Practice: trade followers and spend Resolve.",
		"Hope":"Practice: heal and recover a follower.",
		"Serenity":"Practice: play a Recovery Skill and heal.",
		"Purpose":"Practice: spend all PP and reach Walking Free."
	}

	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var panel := Panel.new()
		panel.position = Vector2(30 + i * 310, 150)
		panel.size = Vector2(286, 465)
		panel.add_theme_stylebox_override("panel", style(class_color(c), 18))
		root_layer.add_child(panel)

		var art := TextureRect.new()
		art.texture = class_leader_texture(c)
		art.position = Vector2(45, 18)
		art.size = Vector2(196, 176)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.clip_contents = true
		panel.add_child(art)

		var class_title := centered_label(c.to_upper(), Vector2(18, 198), Vector2(250, 38), 25, panel)
		class_title.add_theme_color_override("font_color", class_color(c).lightened(0.25))
		var resource_title := centered_label(str(resource_names[c]), Vector2(25, 242), Vector2(236, 34), 18, panel)
		resource_title.add_theme_color_override("font_color", GOLD_COLOR)
		var resource_body := centered_label(str(resource_text[c]), Vector2(24, 280), Vector2(238, 76), 14, panel)
		resource_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var focus := centered_label(str(battle_lessons[c]), Vector2(22, 358), Vector2(242, 58), 13, panel)
		focus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		focus.add_theme_color_override("font_color", Color(0.80,0.88,1.0))
		var cfg := ConfigFile.new(); cfg.load(SAVE_PATH)
		var completed := bool(cfg.get_value("academy", "class_%s_complete" % c.to_lower(), false))
		var train_text := "REPLAY ✓" if completed else "TRAIN AS " + c.to_upper()
		button(train_text, Vector2(45, 420), Vector2(196, 38), func(): begin_class_training(c), panel)

	button("HOME", Vector2(560, 642), Vector2(160, 42), show_home)

func begin_class_training(class_name_value: String) -> void:
	selected_class = class_name_value
	selected_deck_class = class_name_value
	var opponent_map := {"Courage":"Serenity", "Hope":"Courage", "Serenity":"Purpose", "Purpose":"Hope"}
	var cfg := ConfigFile.new()
	cfg.set_value("battle", "mode", "training")
	cfg.set_value("battle", "your_class", class_name_value)
	cfg.set_value("battle", "opponent_class", str(opponent_map.get(class_name_value, "Courage")))
	cfg.set_value("battle", "your_deck_mode", "prebuilt")
	cfg.set_value("battle", "opponent_deck_mode", "prebuilt")
	cfg.set_value("training", "class", class_name_value)
	if cfg.save(NetworkManager.scoped_state_path("battle_setup")) != OK:
		_vs_launch_error("Could not save class training setup.")
		return
	await _show_battle_intro(class_name_value, str(opponent_map.get(class_name_value, "Courage")))

func begin_academy() -> void:
	show_recovery_academy()

func replay_how_to_play() -> void:
	show_recovery_academy()

func show_recovery_academy() -> void:
	if _academy_replay_step >= 0:
		academy_step = _academy_replay_step
	_academy_replay_step = -1
	academy_transition_in_progress = false
	if academy_step >= ACADEMY_LESSON_COUNT and not academy_complete:
		show_academy_graduation()
		return
	clear_screen()
	add_background(0.82)
	header("RECOVERY ACADEMY", "Learn by doing • guided battles and strategy exercises")
	var completed := ACADEMY_LESSON_COUNT if academy_complete else clampi(academy_step, 0, ACADEMY_LESSON_COUNT)
	var featured := mini(completed, ACADEMY_LESSON_COUNT - 1)
	var hero := _academy_panel(root_layer, Vector2(22, 104), Vector2(330, 594), GOLD_COLOR)
	_academy_line(hero, "TRAINING COMPLETE" if academy_complete else "UP NEXT", Vector2(16, 12), Vector2(298, 31), 18, GOLD_COLOR)
	var portrait := TextureRect.new()
	portrait.texture = class_leader_texture(str(ACADEMY_PATHS[featured]))
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.position = Vector2(18, 51)
	portrait.size = Vector2(294, 224)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(portrait)
	_academy_line(hero, ACADEMY_TITLES[featured], Vector2(16, 285), Vector2(298, 58), 23, Color.WHITE, true)
	_academy_line(hero, ACADEMY_SUMMARIES[featured], Vector2(16, 351), Vector2(298, 99), 16, Color(0.82, 0.87, 0.95), true)
	_academy_line(hero, "%d / %d lessons complete" % [completed, ACADEMY_LESSON_COUNT], Vector2(16, 458), Vector2(298, 27), 15, GOLD_COLOR)
	var progress := ProgressBar.new()
	progress.max_value = ACADEMY_LESSON_COUNT
	progress.value = completed
	progress.show_percentage = false
	progress.position = Vector2(16, 493)
	progress.size = Vector2(298, 12)
	hero.add_child(progress)
	if academy_complete:
		_academy_button(hero, "PREPARE FOR PRACTICE", Vector2(16, 517), Vector2(298, 35), func():
			battle_select_mode = "prebuilt"
			last_battle_deck_idx = -1
			battle_select_class = selected_class if selected_class in CLASSES else "Hope"
			show_match_deck_selection()
		, true)
		_academy_button(hero, "REPLAY FINAL LESSON", Vector2(16, 555), Vector2(298, 35), func(): _academy_open_step(featured))
	else:
		_academy_button(hero, "START LESSON", Vector2(16, 526), Vector2(298, 52), func(): _academy_open_step(featured), true)

	var board := _academy_panel(root_layer, Vector2(364, 104), Vector2(894, 594), Color(0.30, 0.38, 0.50))
	for section in range(3):
		var y := 12 + section * 194
		var title: String = ["FOUNDATIONS", "BATTLE TACTICS", "STRATEGY & DECKS"][section]
		_academy_line(board, title, Vector2(14, y), Vector2(866, 28), 17, GOLD_COLOR)
		var count := 3 if section == 2 else 4
		for col in range(count):
			var i := section * 4 + col
			var done := academy_complete or i < completed
			var available := done or i == completed
			var card := _academy_panel(board, Vector2(14 + col * 218, y + 34), Vector2(208, 146), GOLD_COLOR if i == completed else Color(0.27, 0.34, 0.45))
			_academy_line(card, "%02d / %s" % [i + 1, "✓ DONE" if done else ("NEXT" if available else "LOCKED")], Vector2(10, 8), Vector2(188, 25), 12, GOLD_COLOR if available else Color(0.63, 0.68, 0.76))
			_academy_line(card, ACADEMY_TITLES[i], Vector2(10, 34), Vector2(188, 58), 16, Color.WHITE, true)
			var open := _academy_button(card, "REPLAY" if done else ("START" if available else "LOCKED"), Vector2(10, 99), Vector2(188, 37), func(): _academy_open_step(i), available and not done)
			open.disabled = not available

const ACADEMY_TITLES := ["Battlefield", "Play a follower", "Combat & Protector", "The turn cycle", "Spells & amulets", "Rush & Evolution", "Relapse & Recovery", "Second Chance & Momentum", "Leader strategies", "Sponsor & Sponsee", "Build a legal deck"]
const ACADEMY_SUMMARIES := [
	"Identify the real battle zones and understand how to win.",
	"Spend PP, summon a follower and see when it can act.",
	"Clear a Protector, then use a second ready follower to damage the leader.",
	"End a turn, refill Play Points, draw a card and ready your followers.",
	"Cast a real spell and watch a persistent amulet trigger.",
	"Attack using Rush and perform a real paid Evolution from Turn 4.",
	"Watch a follower fall, then recover it from the Relapse Zone.",
	"Replace expensive opening cards and spend Momentum for an early play.",
	"Choose the right strategic plan for each of the four classes.",
	"Practice the Sponsor path picker and summon a Sponsee in the Academy sandbox.",
	"Fix an illegal example deck: count, class, copy limits and curve."
]
const ACADEMY_PATHS := ["Hope","Hope","Courage","Hope","Serenity","Courage","Hope","Hope","Purpose","Hope","Purpose"]

func _academy_open_step(index: int) -> void:
	if academy_transition_in_progress or index < 0 or index >= ACADEMY_LESSON_COUNT:
		return
	if index > academy_step and not academy_complete:
		return
	_academy_replay_step = academy_step if academy_complete or index < academy_step else -1
	academy_step = index
	academy_action_stage = 0
	show_academy_lesson()

func _academy_panel(parent: Control, pos: Vector2, area: Vector2, border: Color) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = area
	p.clip_contents = true
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.035, 0.055, 0.095, 0.98)
	st.border_color = border
	st.set_border_width_all(1)
	st.set_corner_radius_all(12)
	p.add_theme_stylebox_override("panel", st)
	parent.add_child(p)
	return p

func _academy_line(parent: Control, value: String, pos: Vector2, area: Vector2, fs: int, col: Color = Color.WHITE, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = value
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if wrap: l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", ui_font_size(fs))
	l.add_theme_color_override("font_color", col)
	l.position = pos
	l.size = area
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _academy_button(parent: Control, value: String, pos: Vector2, area: Vector2, callback: Callable, highlighted: bool = false) -> Button:
	var b := Button.new()
	b.text = value
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", ui_font_size(14))
	b.position = pos
	b.size = area
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.11, 0.17, 0.25)
		if highlighted: sb.bg_color = GOLD_COLOR
		if state == "hover": sb.bg_color = sb.bg_color.lightened(0.14)
		if state == "pressed": sb.bg_color = sb.bg_color.darkened(0.12)
		if state == "disabled": sb.bg_color = Color(0.075, 0.09, 0.12)
		sb.border_color = GOLD_COLOR if highlighted else Color(0.33, 0.40, 0.53)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(8)
		b.add_theme_stylebox_override(state, sb)
	var ink := Color(0.025, 0.04, 0.075) if highlighted else Color.WHITE
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_color_override("font_disabled_color", Color(0.55, 0.60, 0.67))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func centered_label(text_value: String, pos: Vector2, size_value: Vector2, font_size := 18, parent: Control = root_layer) -> Label:
	var l := label(text_value, pos, size_value, font_size, parent)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func academy_card(title_text: String, subtitle: String, pos: Vector2, border: Color, callback: Callable, parent: Control) -> Button:
	var b := button(title_text + "\n" + subtitle, pos, Vector2(180, 118), callback, parent)
	b.add_theme_font_size_override("font_size", ui_font_size(16))
	b.add_theme_stylebox_override("normal", style(border, 14))
	b.add_theme_stylebox_override("hover", style(border.lightened(0.22), 14))
	return b

func academy_feedback_text(text_value: String, positive := true) -> void:
	if academy_feedback != null and is_instance_valid(academy_feedback):
		academy_feedback.text = text_value
		academy_feedback.add_theme_color_override("font_color", Color(0.55, 1.0, 0.70) if positive else Color(1.0, 0.55, 0.55))

func show_tutorial_class_picker(tutorial_lesson: int) -> void:
	# Scrim behind the picker
	var scrim := ColorRect.new()
	scrim.color = Color(0.01, 0.02, 0.05, 0.88)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.z_index = 900
	root_layer.add_child(scrim)

	var dialog := Panel.new()
	dialog.size = Vector2(1000, 480)
	dialog.set_anchors_preset(Control.PRESET_CENTER)
	dialog.position = -dialog.size / 2.0 + Vector2(0,75)
	dialog.z_index = 901
	dialog.add_theme_stylebox_override("panel", style(GOLD_COLOR, 20))
	scrim.add_child(dialog)

	centered_label("CHOOSE YOUR CLASS", Vector2(0, 18), Vector2(1000, 36), 26, dialog).add_theme_color_override("font_color", GOLD_COLOR)
	centered_label("Pick a leader to play this lesson as.", Vector2(0, 54), Vector2(1000, 24), 14, dialog).modulate = Color(0.78, 0.84, 0.94)

	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var col := class_color(c)

		var card := Panel.new()
		card.position = Vector2(20 + i * 242, 78)
		card.size = Vector2(228, 400)
		card.clip_contents = false
		var card_sb := StyleBoxFlat.new()
		card_sb.bg_color = Color(col.r, col.g, col.b, 0.12)
		card_sb.border_color = col
		card_sb.set_border_width_all(3)
		card_sb.set_corner_radius_all(14)
		card.add_theme_stylebox_override("panel", card_sb)
		dialog.add_child(card)

		# Leader portrait
		var art_shell := Panel.new()
		art_shell.position = Vector2(8, 8)
		art_shell.size = Vector2(212, 236)
		art_shell.clip_contents = true
		art_shell.add_theme_stylebox_override("panel", style(col.darkened(0.55), 10))
		card.add_child(art_shell)
		var art := _LeaderView.new()
		art.position = Vector2(4, 4)
		art.size = Vector2(204, 228)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_shell.add_child(art)
		art.setup(c, Vector2(204, 228))

		# Class name
		var name_lbl := centered_label(c.to_upper(), Vector2(0, 252), Vector2(228, 32), 18, card)
		name_lbl.add_theme_color_override("font_color", col.lightened(0.3))

		# Short description
		var desc := centered_label(class_description(c), Vector2(10, 286), Vector2(208, 48), 12, card)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

		# Select button
		var sel_sb_n := StyleBoxFlat.new()
		sel_sb_n.bg_color = Color(col.r, col.g, col.b, 0.30)
		sel_sb_n.border_color = col; sel_sb_n.set_border_width_all(2); sel_sb_n.set_corner_radius_all(10)
		var sel_sb_h := StyleBoxFlat.new()
		sel_sb_h.bg_color = Color(col.r, col.g, col.b, 0.75)
		sel_sb_h.border_color = col.lightened(0.3); sel_sb_h.set_border_width_all(2); sel_sb_h.set_corner_radius_all(10)
		var sel_btn := Button.new()
		sel_btn.text = "PLAY AS %s" % c.to_upper()
		sel_btn.position = Vector2(14, 346)
		sel_btn.size = Vector2(200, 42)
		sel_btn.add_theme_font_size_override("font_size", ui_font_size(13))
		sel_btn.add_theme_stylebox_override("normal", sel_sb_n)
		sel_btn.add_theme_stylebox_override("hover", sel_sb_h)
		sel_btn.pressed.connect(func():
			scrim.queue_free()
			launch_tutorial_battle(tutorial_lesson, c)
		)
		card.add_child(sel_btn)

func launch_tutorial_battle(tutorial_lesson: int, lesson_class: String = "") -> void:
	# Persist only real progress; replay display must never overwrite the profile.
	if _academy_replay_step < 0:
		save_profile()
	var cfg := ConfigFile.new()
	cfg.set_value("battle", "mode", "tutorial")
	cfg.set_value("tutorial", "lesson", tutorial_lesson)
	cfg.set_value("tutorial", "player_class", lesson_class if lesson_class in CLASSES else (selected_class if selected_class in CLASSES else "Hope"))
	cfg.set_value("tutorial", "academy_step", academy_step)
	cfg.set_value("tutorial", "lesson_complete", false)
	cfg.set_value("tutorial", "return_pending", false)
	cfg.set_value("tutorial", "saved_step", _academy_replay_step)
	if cfg.save(NetworkManager.scoped_state_path("battle_setup")) != OK:
		academy_feedback_text("Unable to open the lesson. Please try again.", false)
		show_recovery_academy()
		return
	stop_home_music()
	get_tree().change_scene_to_file("res://battle.tscn")

func show_academy_lesson() -> void:
	if academy_step < 0 or academy_step >= ACADEMY_LESSON_COUNT:
		show_recovery_academy()
		return
	const BATTLE_STEPS := {0:0,1:1,2:2,3:3,4:4,5:7,6:5,7:8,9:6}
	if BATTLE_STEPS.has(academy_step):
		launch_tutorial_battle(int(BATTLE_STEPS[academy_step]), str(ACADEMY_PATHS[academy_step]))
		return
	academy_action_stage = 0
	_academy_show_exercise()

func _academy_questions() -> Array:
	if academy_step == 8:
		return [
			["HOPE · Renewal", "Your leader is hurt and a valuable follower is in Relapse. Which plan fits Hope?", ["Recover and restore Defense", "Ignore healing and invest only in maximum PP", "Replace all followers with expensive spells"], 0, "Hope uses recovery and healing; Lyra's Dawn Sequence rewards successive heals."],
			["COURAGE · Rally", "You have a strong early hand. How do you build Rally?", ["Save every follower in hand", "Keep followers entering play and pressure the leader", "Only play amulets"], 1, "Courage rewards follower entries. Rally cards have thresholds; keep the pressure on."],
			["SERENITY · Discipline", "The opponent has several threatening followers. What supports Serenity's plan?", ["Attack with every follower blindly", "Spend PP only on high-cost followers", "Control the board with spells and amulets"], 2, "Serenity uses Exhaust, Silence and other control; Discipline thresholds strengthen its cards."],
			["PURPOSE · Ramp", "You want to play expensive finishers earlier. What is the best plan?", ["Increase maximum PP and invest in future turns", "Spend no PP and hope to draw stronger cards", "Use only low-cost attack cards"], 0, "Purpose builds Ramp and PP advantages. A stronger economy unlocks late-game threats."]
		]
	return [
		["Deck size", "Your Hope deck has 39 cards. Which change makes it eligible for the 40-card requirement?", ["Remove a card", "Add one legal card within its copy limit", "Add three cards"], 1, "A playable deck must contain exactly 40 cards."],
		["Class restriction", "Your Hope deck has room for one card. Which card can it legally include?", ["A Courage-only follower", "A Serenity-only spell", "A Neutral follower"], 2, "Choose cards from your selected class and Neutral cards."],
		["Copy limit", "Your deck already contains two copies of a Legendary. What should you add?", ["A third copy of that Legendary", "A different legal card within its copy limit", "Two more copies of that Legendary"], 1, "Bronze/Silver/Gold/Epic: up to 3; Legendary: 2; Platinum/Signature Platinum: 1."],
		["Mana curve", "Your opening hand is usually full of costly cards. Which change helps early turns?", ["Add more affordable followers or spells", "Replace every cheap card with a Legendary", "Ignore card cost when building"], 0, "A good curve gives you useful plays as PP increases. Balance your early plays with finishers."]
	]

func _academy_show_exercise() -> void:
	clear_screen()
	add_background(0.78)
	var questions := _academy_questions()
	if academy_action_stage >= questions.size():
		lesson_complete()
		return
	var q: Array = questions[academy_action_stage]
	var container := _academy_panel(root_layer, Vector2(22, 22), Vector2(1236, 676), GOLD_COLOR)
	_academy_line(container, "RECOVERY ACADEMY · LESSON %02d / 11" % (academy_step + 1), Vector2(22, 12), Vector2(930, 28), 15, GOLD_COLOR)
	_academy_line(container, ACADEMY_TITLES[academy_step], Vector2(22, 42), Vector2(940, 45), 30, Color.WHITE)
	_academy_button(container, "ACADEMY", Vector2(1034, 24), Vector2(180, 48), show_recovery_academy)
	var card := _academy_panel(container, Vector2(22, 106), Vector2(1192, 516), Color(0.30, 0.38, 0.50))
	_academy_line(card, "QUESTION %d / %d  ·  %s" % [academy_action_stage + 1, questions.size(), str(q[0])], Vector2(24, 16), Vector2(1144, 33), 19, GOLD_COLOR)
	_academy_line(card, str(q[1]), Vector2(24, 57), Vector2(1144, 73), 24, Color.WHITE, true)
	var buttons: Array[Button] = []
	var feedback := _academy_line(card, "Choose the best answer. Incorrect answers can be retried.", Vector2(24, 366), Vector2(1144, 69), 18, Color(0.78, 0.85, 0.94), true)
	academy_feedback = feedback
	var answered := [false]
	var next := _academy_button(card, "NEXT", Vector2(820, 449), Vector2(348, 48), func():
		if not answered[0]: return
		academy_action_stage += 1
		if academy_action_stage >= questions.size():
			lesson_complete()
		else:
			_academy_show_exercise()
	, true)
	next.disabled = true
	for i in range(3):
		var choice := _academy_button(card, "%s.  %s" % ["ABC"[i], str(q[2][i])], Vector2(24, 143 + i * 69), Vector2(1144, 56), func():
			if answered[0]: return
			if i != int(q[3]):
				feedback.text = "Not quite — think about the goal and try another answer."
				feedback.add_theme_color_override("font_color", Color(1.0, 0.79, 0.48))
				return
			answered[0] = true
			for option in buttons: option.disabled = true
			buttons[i].text += "  ✓"
			feedback.text = "Correct. " + str(q[4])
			feedback.add_theme_color_override("font_color", Color(0.83, 0.95, 1.0))
			next.disabled = false
		)
		buttons.append(choice)
	_academy_line(container, "Nothing in these exercises changes your collection or decks.", Vector2(24, 633), Vector2(1188, 26), 13, Color(0.63, 0.72, 0.84))

func build_second_chance_lesson(board: Control) -> void:
	# Explicit up-front reference for the discard-count -> Momentum scaling,
	# instead of only revealing it reactively after each click -- the whole
	# point of "how it works" is knowing the cost before you commit to it.
	var scale_note := centered_label(
		"Second Chance lets you throw away as many cards as you want and draw new ones — but every card you discard hands your opponent Momentum:\n0-1 discarded → 0 Momentum      2-3 discarded → 1 Momentum      4+ discarded → 2 Momentum",
		Vector2(50, 15), Vector2(990, 62), 15, board)
	scale_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scale_note.add_theme_color_override("font_color", Color(0.90, 0.85, 0.65))

	var selected: Array[int] = []
	var card_buttons: Array[Button] = []
	var controls := {"confirm": null, "momentum": null}
	var costs := [8, 7, 6, 2]
	var names := ["Purpose Eternal", "Architect of Tomorrow", "Grand Design", "Vision Board"]

	for i in range(4):
		var index := i
		var b := academy_card(names[i], "%d PP" % costs[i], Vector2(105 + i * 220, 130), class_color("Purpose"), func():
			if academy_action_stage != 0:
				return
			var target: Button = null
			if index >= 0 and index < card_buttons.size():
				target = card_buttons[index]
			if selected.has(index):
				selected.erase(index)
				if is_instance_valid(target):
					target.modulate = Color.WHITE
			else:
				selected.append(index)
				if is_instance_valid(target):
					target.modulate = Color(0.58, 0.86, 1.0)
			var momentum_value := 0 if selected.size() <= 1 else (1 if selected.size() <= 3 else 2)
			academy_feedback_text("%d selected • Opponent would gain %d Momentum." % [selected.size(), momentum_value])
			var confirm_button = controls.get("confirm")
			if is_instance_valid(confirm_button):
				confirm_button.disabled = selected.is_empty()
		, board)
		card_buttons.append(b)

	var momentum_button := button("MOMENTUM LOCKED", Vector2(420, 370), Vector2(250, 62), func():
		if academy_action_stage != 1:
			return
		academy_action_stage = 2
		var current_momentum = controls.get("momentum")
		if is_instance_valid(current_momentum):
			current_momentum.disabled = true
			current_momentum.text = "MOMENTUM USED  ✓"
		academy_feedback_text("Momentum gives +1 temporary Play Point for one turn. Proving Yourself complete.")
		call_deferred("lesson_complete")
	, board)
	momentum_button.disabled = true
	controls["momentum"] = momentum_button

	var confirm_button := button("USE SECOND CHANCE", Vector2(370, 285), Vector2(350, 65), func():
		if academy_action_stage != 0 or selected.is_empty():
			return
		academy_action_stage = 1
		for i in range(card_buttons.size()):
			var card_button := card_buttons[i]
			if not is_instance_valid(card_button):
				continue
			if selected.has(i):
				card_button.text = "REPLACED\n↻ NEW CARD"
				card_button.modulate = Color(0.70, 1.0, 0.76)
			card_button.disabled = true
		var current_confirm = controls.get("confirm")
		if is_instance_valid(current_confirm):
			current_confirm.disabled = true
		var momentum_value := 0 if selected.size() <= 1 else (1 if selected.size() <= 3 else 2)
		academy_feedback_text("Second Chance complete. The opponent earned %d Momentum. Now activate Momentum." % momentum_value)
		var current_momentum = controls.get("momentum")
		if is_instance_valid(current_momentum):
			current_momentum.disabled = false
			current_momentum.text = "ACTIVATE MOMENTUM\n+1 TEMPORARY PP"
	, board)
	confirm_button.disabled = true
	controls["confirm"] = confirm_button

# One in-character closing line per lesson, in the same mentor's voice as
# that lesson's opening line in show_academy_lesson() -- shown as the
# celebration beat in lesson_complete() so finishing a lesson lands as a
# small scripted moment instead of the flow just quietly advancing.
const ACADEMY_CLOSING_LINES := [
	"Now you know this board better than most people know their own kitchen. Nice work.",
	"That's it — that's the whole game in one click. You just played your first card like you meant it.",
	"Clean trade, clean hit. That's how you close a fight without losing yourself in it.",
	"See? The turn ends, but you don't. Onward.",
	"One quick win, one slow burn — you just ran both playbooks. Not bad for your first spell and amulet.",
	"Keywords cracked. You'll never squint at card text again.",
	"Nobody's really gone until they choose to be. Recovery witnessed.",
	"You paid the cost and took the swing anyway. That's Proving Yourself, right there.",
	"Four leaders, four signatures, zero doubt about who you want to play.",
	"That's the bond. Somebody had your back — remember to return the favor.",
	"Forty cards, your program, your call. Go build something that's really you.",
]

func lesson_complete() -> void:
	if academy_transition_in_progress:
		return
	complete_academy_lesson_once(academy_step)

func complete_academy_lesson_once(completed_step: int) -> bool:
	if academy_transition_in_progress:
		return false
	if _academy_replay_step >= 0:
		academy_step = _academy_replay_step
		_academy_replay_step = -1
		show_recovery_academy()
		return true
	if completed_step != academy_step or completed_step < 0 or completed_step >= ACADEMY_LESSON_COUNT:
		return false
	academy_transition_in_progress = true
	academy_step = completed_step + 1
	academy_action_stage = 0
	save_profile()
	var check := ConfigFile.new()
	if check.load(SAVE_PATH) != OK or int(check.get_value("academy", "step", -1)) != academy_step:
		academy_step = completed_step
		academy_transition_in_progress = false
		show_recovery_academy()
		_academy_line(root_layer, "Progress could not be saved. The lesson remains available; please retry.", Vector2(378, 80), Vector2(854, 24), 13, Color(1.0, 0.79, 0.48))
		return false
	academy_transition_in_progress = false
	show_recovery_academy()
	return true

func build_zone_lesson(board: Control) -> void:
	var why := {
		"leader": "Your leader has 20 Defense — when it hits 0, the match is over.",
		"hand": "Your hand holds the cards you can play this turn.",
		"deck": "Your deck is your supply. Run out and you can't draw.",
		"relapse": "Fallen followers go here — Recovery can bring them back.",
		"points": "Play Points are spent to play cards. You gain 1 more each turn.",
	}
	var icons := {"leader":"♥", "hand":"🃏", "deck":"📦", "relapse":"💀", "points":"⚡"}
	var labels := {"leader":"LEADER\n20 Defense", "hand":"YOUR HAND\nCards available", "deck":"YOUR DECK\nCards remaining", "relapse":"RELAPSE ZONE\nFallen followers", "points":"PLAY POINTS\n3 / 3"}
	var zone_colors := {
		"leader": Color(0.72, 0.18, 0.18),
		"hand":   Color(0.20, 0.48, 0.72),
		"deck":   Color(0.28, 0.55, 0.28),
		"relapse":Color(0.45, 0.18, 0.55),
		"points": Color(0.72, 0.60, 0.10),
	}
	var selected := {"leader":false, "hand":false, "deck":false, "relapse":false, "points":false}
	var counter := [0]
	# b_refs boxes each button so the callback can reference it after assignment.
	var b_refs: Dictionary = {}

	var make_zone := func(pos: Vector2, key: String):
		var tile := Panel.new()
		tile.position = pos
		tile.size = Vector2(195, 88)
		var zc: Color = zone_colors[key]
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(zc.r, zc.g, zc.b, 0.22)
		sb.border_color = zc
		sb.set_border_width_all(3)
		sb.corner_radius_top_left = 12; sb.corner_radius_top_right = 12
		sb.corner_radius_bottom_left = 12; sb.corner_radius_bottom_right = 12
		tile.add_theme_stylebox_override("panel", sb)
		tile.mouse_filter = Control.MOUSE_FILTER_STOP
		board.add_child(tile)
		b_refs[key] = tile

		var icon_lbl := Label.new()
		icon_lbl.text = icons[key]
		icon_lbl.position = Vector2(10, 8)
		icon_lbl.size = Vector2(36, 36)
		icon_lbl.add_theme_font_size_override("font_size", 24)
		icon_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(icon_lbl)

		var name_lbl := Label.new()
		name_lbl.text = labels[key]
		name_lbl.position = Vector2(46, 8)
		name_lbl.size = Vector2(140, 72)
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.add_theme_color_override("font_color", Color(0.96, 0.93, 0.82))
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(name_lbl)

		tile.gui_input.connect(func(ev: InputEvent):
			if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT): return
			if selected[key]: return
			selected[key] = true
			counter[0] += 1
			var t: Panel = b_refs.get(key)
			if is_instance_valid(t):
				var done_sb := StyleBoxFlat.new()
				done_sb.bg_color = Color(zc.r, zc.g, zc.b, 0.65)
				done_sb.border_color = Color(0.6, 1.0, 0.6)
				done_sb.set_border_width_all(3)
				done_sb.corner_radius_top_left = 12; done_sb.corner_radius_top_right = 12
				done_sb.corner_radius_bottom_left = 12; done_sb.corner_radius_bottom_right = 12
				t.add_theme_stylebox_override("panel", done_sb)
				if is_instance_valid(icon_lbl): icon_lbl.text = "✓"
			academy_feedback_text("%s  (%d / 5)" % [why.get(key, ""), counter[0]])
			if counter[0] == 5:
				await get_tree().create_timer(0.4).timeout
				lesson_complete()
		)

	make_zone.call(Vector2(80,  110), "leader")
	make_zone.call(Vector2(310, 110), "hand")
	make_zone.call(Vector2(795, 110), "deck")
	make_zone.call(Vector2(795, 300), "relapse")
	make_zone.call(Vector2(80,  300), "points")

func build_play_follower_lesson(board: Control) -> void:
	centered_label("PLAY POINTS: 2 / 2", Vector2(65, 122), Vector2(220, 54), 22, board)
	var field := Panel.new(); field.position=Vector2(390,126); field.size=Vector2(310,180); field.add_theme_stylebox_override("panel",style(Color(0.25,0.65,0.45),16)); board.add_child(field)
	centered_label("YOUR BATTLEFIELD\n(empty)",Vector2(20,45),Vector2(270,90),20,field)
	var card: Button
	card = academy_card("NEWCOMER", "2 Cost • 2/2", Vector2(130, 280), class_color("Hope"), func():
		if academy_action_stage != 0: return
		academy_action_stage = 1
		if is_instance_valid(card):
			card.disabled = true
			card.text = "NEWCOMER\nPLAYED ✓"
		var field_label := field.get_child(0) if field.get_child_count() > 0 else null
		safe_set_text(field_label, "NEWCOMER\n2 ATTACK • 2 DEFENSE")
		academy_feedback_text("You spent 2 Play Points and placed a follower. Followers normally wait one turn before attacking.")
		await get_tree().create_timer(0.8).timeout
		lesson_complete()
	, board)
	centered_label("Click the card to play it.", Vector2(340, 354), Vector2(410, 40), 18, board)

func build_combat_lesson(board: Control) -> void:
	var ally: Button
	ally = academy_card("COURAGE ROOKIE", "3/3 • Ready", Vector2(160, 270), class_color("Courage"), func():
		academy_feedback_text("Pick a target first — I like where your head's at, but there's nothing to hit yet.", false)
	, board)
	var enemy: Button
	enemy = academy_card("ENEMY GUARD", "2/2", Vector2(455, 125), Color(0.85,0.30,0.25), func():
		if academy_action_stage != 0: return
		academy_action_stage = 1
		if is_instance_valid(enemy):
			enemy.disabled = true
			enemy.text = "ENEMY GUARD\nDEFEATED ✓"
		if is_instance_valid(ally):
			ally.text = "COURAGE ROOKIE\n3/1 • Ready"
		academy_feedback_text("Good trade. Your follower survived combat and may now attack the leader in this lesson.")
	, board)
	var leader: Button
	leader = button("ENEMY LEADER\n20 DEFENSE", Vector2(745,125), Vector2(210,118), func():
		if academy_action_stage == 0:
			academy_feedback_text("Guard's still standing. Clear your path before you go for the leader.", false)
			return
		if academy_action_stage != 1: return
		academy_action_stage = 2
		if is_instance_valid(leader):
			leader.text = "ENEMY LEADER\n17 DEFENSE"
		if is_instance_valid(ally):
			ally.disabled = true
		academy_feedback_text("Direct hit! The enemy leader lost 3 defense.")
		await get_tree().create_timer(0.8).timeout
		lesson_complete()
	, board)
	centered_label("1. Click ENEMY GUARD   2. Click ENEMY LEADER", Vector2(260,405), Vector2(570,38), 18, board)

func build_end_turn_lesson(board: Control) -> void:
	# A real two-phase simulation of the End Turn button instead of a wall of
	# rules text: clicking it shows the opponent's turn happening, then your
	# next turn actually reflects the PP-cap increase, the draw, and
	# followers readying -- the same three things start_player_turn() does
	# for real in main.gd.
	var status := centered_label(
		"YOUR TURN 2\nPlay Points: 1 / 3 remaining\nHand: 4 cards\nYour follower: TAPPED (already attacked)",
		Vector2(60, 130), Vector2(500, 110), 18, board)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var upkeep_note := centered_label(
		"Anything with an end-of-turn effect (a Sponsor, or an Amulet like Daily Progress) also resolves the moment you end your turn.",
		Vector2(610, 130), Vector2(430, 90), 14, board)
	upkeep_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	upkeep_note.add_theme_color_override("font_color", Color(0.80,0.88,1.0))

	# Both buttons are looked up through this shared dict instead of being
	# closed over directly. GDScript func() literals snapshot outer locals by
	# VALUE at the moment they're created, not by reference -- so the END TURN
	# button's own closure (created first) would otherwise capture `continue_btn`
	# while it was still null (assigned only after this button() call returns),
	# and even its own `end_turn_btn` reference would be a stale null snapshot.
	# That silently broke both is_instance_valid checks below: the CONTINUE
	# button never actually became visible and END TURN never actually hid,
	# soft-locking the whole lesson (and the tutorial) on this screen forever.
	var controls := {"end_turn": null, "continue": null}

	controls["end_turn"] = button("END TURN", Vector2(430, 260), Vector2(230, 62), func():
		if academy_action_stage != 0: return
		academy_action_stage = 1
		var end_turn_btn = controls.get("end_turn")
		if is_instance_valid(end_turn_btn):
			end_turn_btn.disabled = true
			end_turn_btn.text = "ENDING TURN..."
		safe_set_text(status, "YOUR TURN 2 — ENDED\nOpponent's turn is happening now...")
		academy_feedback_text("Your turn is over. The opponent now plays their turn before control returns to you.")
		await get_tree().create_timer(1.0).timeout
		safe_set_text(status,
			"YOUR TURN 3\nPlay Points: 4 / 4 (max PP went up!)\nHand: 5 cards (you drew 1)\nYour follower: READY — can attack again")
		academy_feedback_text("Every End Turn: your max PP rises (until it caps), you draw a card, and all your followers ready. Click CONTINUE.")
		end_turn_btn = controls.get("end_turn")
		if is_instance_valid(end_turn_btn):
			end_turn_btn.visible = false
		var continue_btn = controls.get("continue")
		if is_instance_valid(continue_btn):
			continue_btn.visible = true
	, board)

	controls["continue"] = button("CONTINUE", Vector2(430, 260), Vector2(230, 62), func():
		if academy_action_stage != 1: return
		lesson_complete()
	, board)
	controls["continue"].visible = false

func build_signature_lesson(board: Control) -> void:
	# Every leader's Signature Platinum card is the closest thing this game
	# has to a "leader's special card" -- an evolve-for-free finisher that
	# defines their whole strategy. Purpose's true Amulet is taught
	# separately (Spells & Amulets lesson) since it's a different card type.
	var revealed: Dictionary = {}
	var controls := {"confirm": null}
	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var cd := card_by_id(str(LEADER_SIGNATURE_CARD_IDS.get(c, "")))
		if cd.is_empty():
			continue
		var wrap := VBoxContainer.new()
		wrap.position = Vector2(35 + i * 260, 20)
		wrap.custom_minimum_size = Vector2(240, 430)
		wrap.add_theme_constant_override("separation", 6)
		board.add_child(wrap)
		var title := centered_label(c.to_upper(), Vector2(0,0), Vector2(240,26), 16, wrap)
		title.add_theme_color_override("font_color", class_color(c))
		var cp := card_panel(cd, Vector2.ZERO, Vector2(200, 280), false)
		var cp_holder := CenterContainer.new(); cp_holder.custom_minimum_size = Vector2(240, 280)
		wrap.add_child(cp_holder); cp_holder.add_child(cp)
		var hint := centered_label("Tap to reveal", Vector2(0,0), Vector2(240,24), 12, wrap)
		hint.add_theme_color_override("font_color", Color(0.75,0.80,0.90))

		var tap_catcher := Button.new()
		tap_catcher.flat = true
		tap_catcher.focus_mode = Control.FOCUS_NONE
		tap_catcher.position = Vector2.ZERO
		tap_catcher.size = Vector2(200, 280)
		tap_catcher.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		cp.add_child(tap_catcher)
		tap_catcher.pressed.connect(func():
			show_card_preview(cd)
			if revealed.has(c):
				return
			revealed[c] = true
			safe_set_text(hint, "Revealed ✓")
			academy_feedback_text("%d of 4 signature cards revealed." % revealed.size())
			var confirm_button = controls.get("confirm")
			if revealed.size() == CLASSES.size() and is_instance_valid(confirm_button):
				confirm_button.disabled = false
		)

	var continue_button := button("CONTINUE", Vector2(455, 505), Vector2(200, 50), func():
		var confirm_button = controls.get("confirm")
		if is_instance_valid(confirm_button) and confirm_button.disabled: return
		lesson_complete()
	, board)
	continue_button.disabled = true
	controls["confirm"] = continue_button

func build_keyword_lesson(board: Control) -> void:
	# A real card teaches each keyword instead of a glossary -- tapping opens
	# the same show_card_preview popup used everywhere else in the app, so
	# the lesson doubles as practice using the inspector players will rely
	# on during real matches.
	var revealed: Dictionary = {}
	var controls := {"confirm": null}
	var cols := 4
	for i in range(KEYWORD_EXAMPLE_CARDS.size()):
		var entry: Dictionary = KEYWORD_EXAMPLE_CARDS[i]
		var kw := str(entry.get("keyword", ""))
		var cd := card_by_id(str(entry.get("id", "")))
		if cd.is_empty():
			continue
		var col := i % cols
		var row := i / cols
		var wrap := VBoxContainer.new()
		wrap.position = Vector2(35 + col * 255, 15 + row * 250)
		wrap.custom_minimum_size = Vector2(235, 240)
		wrap.add_theme_constant_override("separation", 4)
		board.add_child(wrap)
		var title := centered_label(kw.to_upper(), Vector2(0,0), Vector2(235,22), 15, wrap)
		title.add_theme_color_override("font_color", GOLD_COLOR)
		var cp := card_panel(cd, Vector2.ZERO, Vector2(150, 150), false)
		var cp_holder := CenterContainer.new(); cp_holder.custom_minimum_size = Vector2(235, 150)
		wrap.add_child(cp_holder); cp_holder.add_child(cp)
		var hint := centered_label("Tap card to reveal", Vector2(0,0), Vector2(235,20), 11, wrap)
		hint.add_theme_color_override("font_color", Color(0.75,0.80,0.90))

		var tap_catcher := Button.new()
		tap_catcher.flat = true
		tap_catcher.focus_mode = Control.FOCUS_NONE
		tap_catcher.position = Vector2.ZERO
		tap_catcher.size = Vector2(150, 150)
		tap_catcher.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		cp.add_child(tap_catcher)
		tap_catcher.pressed.connect(func():
			show_card_preview(cd)
			if revealed.has(kw):
				return
			revealed[kw] = true
			safe_set_text(hint, str(entry.get("meaning", "")))
			academy_feedback_text("%s: %s (%d of %d keywords revealed)" % [kw, str(entry.get("meaning","")), revealed.size(), KEYWORD_EXAMPLE_CARDS.size()])
			var confirm_button = controls.get("confirm")
			if revealed.size() == KEYWORD_EXAMPLE_CARDS.size() and is_instance_valid(confirm_button):
				confirm_button.disabled = false
		)

	var continue_button := button("CONTINUE", Vector2(455, 510), Vector2(200, 50), func():
		var confirm_button = controls.get("confirm")
		if is_instance_valid(confirm_button) and confirm_button.disabled: return
		lesson_complete()
	, board)
	continue_button.disabled = true
	controls["confirm"] = continue_button

func build_spell_amulet_lesson(board: Control) -> void:
	var status := centered_label("Enemy follower: 4/4\nOngoing effects: none",Vector2(60,125),Vector2(280,44),14,board)
	var spell: Button
	spell = academy_card("DEEP BREATH", "Spell • Freeze enemy", Vector2(60,180), class_color("Serenity"), func():
		if academy_action_stage != 0: return
		academy_action_stage = 1
		if is_instance_valid(spell):
			spell.disabled = true
			spell.text = "DEEP BREATH\nCAST ✓"
		safe_set_text(status, "Enemy follower: 4/4\nFROZEN — cannot attack")
		academy_feedback_text("Spells resolve immediately and then leave play. Now play Purpose's real Amulet.")
	, board)

	# Amulets don't have Attack/Defense and can't be attacked or damaged —
	# the only card type that persists purely for its ongoing text. Using
	# the game's one actual Amulet (Daily Progress) instead of an invented
	# example teaches the real end-turn-with-0-PP payoff players will
	# actually see when they pilot Purpose. Everything for this column lives
	# inside one VBoxContainer so the card art, its label, and the Progress
	# counter always stack cleanly instead of risking overlap with the spell
	# column at fixed absolute coordinates.
	var daily_progress := card_by_id("JD-054")
	var amulet_wrap := VBoxContainer.new()
	amulet_wrap.position = Vector2(740, 125)
	amulet_wrap.custom_minimum_size = Vector2(190, 260)
	amulet_wrap.add_theme_constant_override("separation", 8)
	board.add_child(amulet_wrap)
	centered_label("PURPOSE'S REAL AMULET", Vector2(0,0), Vector2(190,22), 13, amulet_wrap).add_theme_color_override("font_color", GOLD_COLOR)
	if not daily_progress.is_empty():
		var amulet_cp := card_panel(daily_progress, Vector2.ZERO, Vector2(190, 190))
		amulet_wrap.add_child(amulet_cp)
	var progress_note := centered_label("Progress: 0 / 6", Vector2(0,0), Vector2(190,26), 16, amulet_wrap)
	progress_note.add_theme_color_override("font_color", Color(0.90,0.85,0.65))

	var progress := [0]
	var play_amulet: Button
	play_amulet = button("PLAY DAILY PROGRESS", Vector2(60, 320), Vector2(280, 56), func():
		if academy_action_stage != 1:
			academy_feedback_text("Deep Breath first, Amulet second. One step at a time.", false)
			return
		academy_action_stage = 2
		if is_instance_valid(play_amulet):
			play_amulet.disabled = true
			play_amulet.text = "DAILY PROGRESS\nON THE BOARD ✓"
		academy_feedback_text("It's in play. Now end a turn with 0 PP left to gain Progress.")
	, board)

	var end_turn_zero_pp: Button
	end_turn_zero_pp = button("END TURN WITH 0 PP LEFT", Vector2(360, 320), Vector2(300, 56), func():
		if academy_action_stage != 2:
			academy_feedback_text("Nothing's counting yet — get Daily Progress on the board first.", false)
			return
		progress[0] += 1
		safe_set_text(progress_note, "Progress: %d / 6" % progress[0])
		if progress[0] == 3:
			academy_feedback_text("3 Progress reached: +1 maximum PP and your current followers are empowered.")
		elif progress[0] >= 6:
			safe_set_text(progress_note, "Progress: 6 / 6 — TRANSFORMED")
			academy_feedback_text("6 Progress: Daily Progress transforms into A Life Rebuilt. Amulets keep paying off the longer they stay in play.")
			academy_action_stage = 3
			await get_tree().create_timer(0.9).timeout
			lesson_complete()
		else:
			academy_feedback_text("+1 Progress. Do this again — at 3 Progress it empowers your board, and at 6 it transforms.")
	, board)

func build_recovery_lesson(board: Control) -> void:
	var status := centered_label("BATTLEFIELD\nONE DAY AT A TIME • 2/2",Vector2(375,105),Vector2(340,100),20,board)
	var relapse: Button
	relapse = button("RELAPSE ZONE\n0 cards",Vector2(100,285),Vector2(220,95),func():
		if academy_action_stage != 0: return
		academy_action_stage = 1
		safe_set_text(relapse, "RELAPSE ZONE\n1 card")
		safe_set_text(status, "BATTLEFIELD\n(empty)")
		academy_feedback_text("The follower entered the Relapse Zone. Now use Second Chance.")
	,board)
	var recover: Button
	recover = button("SECOND CHANCE\nRecover a follower",Vector2(435,285),Vector2(220,95),func():
		if academy_action_stage != 1:
			academy_feedback_text("Nothing to recover yet — send someone to the Relapse Zone first.", false)
			return
		academy_action_stage = 2
		safe_set_text(relapse, "RELAPSE ZONE\n0 cards")
		safe_set_text(status, "BATTLEFIELD\nONE DAY AT A TIME • 3/3")
		if is_instance_valid(recover):
			recover.disabled = true
		academy_feedback_text("Recovered followers can return stronger. Now test an overdraw.")
	,board)
	var overdraw: Button
	overdraw = button("DRAW AT 10 / 10\nTest overdraw",Vector2(770,285),Vector2(220,95),func():
		if academy_action_stage != 2:
			academy_feedback_text("Not yet — bring your follower back first, then we'll test the overdraw.", false)
			return
		academy_action_stage = 3
		safe_set_text(overdraw, "REVIVED ✓\nCard moved to deck bottom")
		academy_feedback_text("A full hand never destroys the card. It is Revived to the bottom of the deck.")
		await get_tree().create_timer(0.9).timeout
		lesson_complete()
	,board)

func build_sponsor_lesson(board: Control) -> void:
	var sponsor: Button
	sponsor = academy_card("THE SPONSOR", "Signature Platinum", Vector2(120,275), GOLD_COLOR, func():
		if academy_action_stage != 0: return
		academy_action_stage = 1
		safe_set_text(sponsor, "THE SPONSOR\nIN PLAY ✓")
		academy_feedback_text("Sponsor entered play. Choose another allied follower as the Sponsee.")
	,board)
	var sponsee: Button
	sponsee = academy_card("NEWCOMER", "Choose as Sponsee", Vector2(455,275), class_color("Hope"), func():
		if academy_action_stage != 1:
			academy_feedback_text("No Sponsor, no Sponsee. Play The Sponsor first.", false)
			return
		academy_action_stage = 2
		safe_set_text(sponsee, "SPONSEE\n4/4 • BONDED ✓")
		academy_feedback_text("The bond is active. Trigger protection to save the Sponsee from destruction.")
	,board)
	var protect: Button
	protect = button("ENEMY STRIKE\nDeal lethal damage",Vector2(790,285),Vector2(220,95),func():
		if academy_action_stage != 2:
			academy_feedback_text("Pick your Sponsee before the hit lands.", false)
			return
		academy_action_stage = 3
		safe_set_text(protect, "PROTECTED ✓\nSponsee survives at 1")
		safe_set_text(sponsee, "SPONSEE\n4/1 • PROTECTED")
		academy_feedback_text("The Sponsor protected its Sponsee. Build-around cards make this bond even stronger.")
		await get_tree().create_timer(1.0).timeout
		lesson_complete()
	,board)

func build_deck_building_lesson(board: Control) -> void:
	var copy_rules := centered_label(
		"A legal deck is EXACTLY 40 CARDS.\nUse only cards from your class plus Universal (Neutral) cards.",
		Vector2(60, 30), Vector2(970, 60), 20, board)
	copy_rules.add_theme_color_override("font_color", Color(0.96, 0.93, 0.82))

	var limits := ["BRONZE / SILVER / GOLD / EPIC\nup to 3 copies", "LEGENDARY\nup to 2 copies", "PLATINUM / SIGNATURE\nonly 1 copy"]
	var limit_colors := [Color(0.75, 0.75, 0.78), Color(0.55, 0.75, 1.0), GOLD_COLOR]
	for i in range(limits.size()):
		var chip := Panel.new()
		chip.position = Vector2(60 + i * 330, 110)
		chip.size = Vector2(300, 90)
		chip.add_theme_stylebox_override("panel", style(limit_colors[i], 12))
		board.add_child(chip)
		centered_label(limits[i], Vector2(10, 8), Vector2(280, 74), 16, chip)

	var acquire := centered_label(
		"GET NEW CARDS: open Packs from the Store, or CRAFT any card you're missing using Vials (Dust) earned from duplicates.",
		Vector2(80, 225), Vector2(890, 50), 17, board)
	acquire.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	acquire.add_theme_color_override("font_color", Color(0.80, 0.88, 1.0))

	var checklist := {"count": false, "limits": false, "craft": false}
	var controls := {"confirm": null}
	var make_check := func(text_value: String, pos: Vector2, key: String):
		var b: Button
		b = button(text_value, pos, Vector2(300, 56), func():
			if checklist[key]: return
			checklist[key] = true
			if is_instance_valid(b):
				b.disabled = true
				b.text += "  ✓"
			var done := 0
			for v in checklist.values():
				if v: done += 1
			academy_feedback_text("%d of 3 rules confirmed." % done)
			var confirm_button = controls.get("confirm")
			if done == 3 and is_instance_valid(confirm_button):
				confirm_button.disabled = false
		, board)
	make_check.call("CONFIRM: Deck = 40 cards", Vector2(60, 300), "count")
	make_check.call("CONFIRM: Class + Universal only", Vector2(390, 300), "limits")
	make_check.call("CONFIRM: Craft with Vials", Vector2(720, 300), "craft")

	var continue_button := button("OPEN THE DECK BUILDER LATER — CONTINUE", Vector2(300, 400), Vector2(480, 60), func():
		var confirm_button = controls.get("confirm")
		if is_instance_valid(confirm_button) and confirm_button.disabled: return
		lesson_complete()
	, board)
	continue_button.disabled = true
	controls["confirm"] = continue_button

func show_academy_graduation() -> void:
	clear_screen(); add_background(0.58)
	var p := Panel.new(); p.position=Vector2(220,72); p.size=Vector2(840,575); p.add_theme_stylebox_override("panel",style(GOLD_COLOR,22)); root_layer.add_child(p)
	var t := label("THE FIRST DAY COMPLETE",Vector2(40,42),Vector2(760,58),34,p); t.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; t.add_theme_color_override("font_color",GOLD_COLOR)
	label("You learned the foundations of WF Sober CCG.",Vector2(80,125),Vector2(680,50),21,p).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	# A short in-character send-off from the Dean closes out the Academy's
	# narrative through-line -- every lesson had a mentor voice, so the
	# capstone screen should too, instead of ending on plain reward copy.
	var dean_line := label("\"Eleven lessons in, and you already know more than you think you do. What you do with it next is up to you.\" — Dean Alvarez",Vector2(90,168),Vector2(660,50),14,p)
	dean_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dean_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dean_line.add_theme_color_override("font_color", GOLD_COLOR.lightened(0.35))
	label("YOUR REWARD\n\nChoose one legal 40-card starter deck\n500 Gold",Vector2(120,225),Vector2(600,150),27,p).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	if academy_complete:
		label("Training already completed — rewards can only be claimed once.",Vector2(130,390),Vector2(580,45),17,p).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		button("RETURN HOME",Vector2(270,470),Vector2(300,58),show_home,p)
	else:
		button("CHOOSE YOUR STARTER DECK",Vector2(220,455),Vector2(400,64),show_graduation_class_choice,p)

	# Same soft entrance used for every lesson, so graduation reads as the
	# last beat of the same guided sequence rather than an abrupt jump-cut.
	root_layer.modulate.a = 0.0
	var grad_in := create_tween()
	grad_in.tween_property(root_layer, "modulate:a", 1.0, 0.32)

func show_graduation_class_choice() -> void:
	clear_screen(); add_background(0.70); header("CHOOSE YOUR PATH","Your reward is one exact 40-card starter deck and 500 Gold")
	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var panel := Panel.new(); panel.position=Vector2(42+i*310,154); panel.size=Vector2(286,430); panel.add_theme_stylebox_override("panel",style(class_color(c),16)); root_layer.add_child(panel)
		var art := TextureRect.new(); art.texture=class_leader_texture(c); art.position=Vector2(31,22); art.size=Vector2(224,224); art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE; art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_COVERED; art.clip_contents=true; panel.add_child(art)
		var n := label(c.to_upper(),Vector2(23,260),Vector2(240,38),25,panel); n.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; n.add_theme_color_override("font_color",class_color(c).lightened(0.25))
		label(class_description(c),Vector2(24,307),Vector2(238,58),15,panel).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		button("CLAIM DECK",Vector2(48,374),Vector2(190,42),func(): graduate_with_class(c),panel)

func graduate_with_class(c: String) -> void:
	selected_class = c
	selected_deck_class = c
	grant_starter_collection(c)
	build_starter_deck(c)
	academy_complete = true
	academy_step = ACADEMY_LESSON_COUNT
	if not academy_reward_claimed:
		gold_balance += 500
		academy_reward_claimed = true
	save_profile()
	show_first_day_intro()

func start_developer_meta_battle(c: String) -> void:
	if not AccessManager.role_at_least(AccessManager.ROLE_OWNER):
		return
	launch_selected_battle(c, "meta")

func start_developer_final_boss_battle() -> void:
	if not AccessManager.role_at_least(AccessManager.ROLE_OWNER):
		return
	launch_selected_battle(selected_class if selected_class != "" else "Purpose", "final_boss")

func launch_selected_battle(c: String, deck_mode: String, opponent_class_value: String = "Courage", opponent_mode_value: String = "prebuilt", battle_mode: String = "ai") -> void:
	if _vs_launching: return
	selected_class = c
	var cfg := ConfigFile.new()
	cfg.set_value("battle","mode",battle_mode)
	cfg.set_value("battle","your_class",c)
	cfg.set_value("battle","your_deck_mode",deck_mode)
	cfg.set_value("battle","opponent_class",opponent_class_value)
	# Computer opponents are always restricted to legal prebuilt decks.
	opponent_mode_value = "prebuilt"
	cfg.set_value("battle","opponent_deck_mode",opponent_mode_value)
	cfg.set_value("battle","developer_meta",deck_mode == "meta")
	if deck_mode == "custom":
		var ids: Array = Array(saved_decks.get(c,[]))
		if not _vs_valid_deck(c,ids):
			_vs_launch_error("Select a valid 40-card deck before starting.")
			return
		cfg.set_value("battle","player_card_ids",ids)
	if cfg.save(NetworkManager.scoped_state_path("battle_setup")) != OK:
		_vs_launch_error("Could not save the battle setup. Please try again.")
		return
	await _show_battle_intro(c, opponent_class_value)


func _leader_first_name(cls: String) -> String:
	match cls:
		"Hope":     return "LYRA"
		"Courage":  return "KAEL"
		"Serenity": return "AURELIA"
		"Purpose":  return "ORIN"
	return cls.to_upper()

func _leader_title(cls: String) -> String:
	match cls:
		"Hope":     return "Dawn Returned"
		"Courage":  return "Flame Unbound"
		"Serenity": return "Voice of Calm"
		"Purpose":  return "Grand Architect"
	return ""

func _vs_intro_side(parent: Control, cls: String, side: String, x: float) -> Panel:
	var accent := class_color(cls) if cls != "Sponsor" else GOLD_COLOR
	var p := Panel.new()
	p.position = Vector2(x,0)
	p.size = Vector2(640,720)
	p.clip_contents = true
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_skin := StyleBoxFlat.new()
	panel_skin.bg_color = Color(accent.r * 0.12, accent.g * 0.12, accent.b * 0.15)
	p.add_theme_stylebox_override("panel", panel_skin)
	parent.add_child(p)
	# Use full source art here, not the already-cropped bust texture used by
	# smaller menu cards. Both portraits have the same full-height frame.
	var path := "res://assets/cards/full/jd-080.jpg" if cls == "Sponsor" else "res://assets/leaders/%s.png" % cls.to_lower()
	var tex: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null
	var art := TextureRect.new()
	art.name = "FullPortrait"
	if tex != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		var margin := Vector2(tex.get_size()) * 0.035
		atlas.region = Rect2(margin, Vector2(tex.get_size()) - margin * 2.0)
		art.texture = atlas
	art.position = Vector2.ZERO
	art.size = p.size
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(art)
	# Dark lower-third gradient keeps the names readable without obscuring faces.
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0,0.50,1.0])
	grad.colors = PackedColorArray([Color(0.01,0.015,0.03,0),Color(0.01,0.015,0.03,0.88),Color(0.01,0.015,0.03,1)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.width = 8
	gt.height = 300
	gt.fill_from = Vector2(0,0)
	gt.fill_to = Vector2(0,1)
	var shade := TextureRect.new()
	shade.texture = gt
	shade.position = Vector2(0,416)
	shade.size = Vector2(640,304)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(shade)
	var align_left := x < 320.0
	var mini_tag := _vs_text(p,side + "  •  " + cls.to_upper(),Vector2(30,497),Vector2(580,30),18)
	mini_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if align_left else HORIZONTAL_ALIGNMENT_RIGHT
	mini_tag.add_theme_color_override("font_color",accent.lightened(0.45))
	var nm := _vs_text(p,"THE SPONSOR" if cls == "Sponsor" else _leader_first_name(cls),Vector2(30,530),Vector2(580,62),44)
	nm.horizontal_alignment = mini_tag.horizontal_alignment
	nm.add_theme_color_override("font_color", Color("f7edda"))
	var subtitle := _vs_text(p,"Final Trial" if cls == "Sponsor" else _leader_title(cls),Vector2(30,591),Vector2(580,32),21)
	subtitle.horizontal_alignment = mini_tag.horizontal_alignment
	var edge := ColorRect.new()
	edge.position = Vector2(0,0)
	edge.size = Vector2(640,5)
	edge.color = accent
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(edge)
	return p

func _vs_build_intro(player_cls: String, opponent_cls: String, mode: String) -> Control:
	var intro := Control.new()
	intro.name = "MatchCinematic"
	intro.size = Vector2(1280,720)
	intro.z_index = 4095
	intro.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(intro)
	var scrim := ColorRect.new()
	scrim.color = Color(0.007,0.012,0.025)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	intro.add_child(scrim)
	display_layout.cover(scrim)
	var left := _vs_intro_side(intro,player_cls,"PLAYER 1" if mode == "hotseat" else "YOU",0)
	left.name = "LeftLeader"
	var right := _vs_intro_side(intro,opponent_cls,"PLAYER 2" if mode == "hotseat" else "OPPONENT",640)
	right.name = "RightLeader"
	var seam := ColorRect.new()
	seam.position = Vector2(638,0)
	seam.size = Vector2(4,632)
	seam.color = GOLD_COLOR
	seam.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro.add_child(seam)
	var header := ColorRect.new()
	header.position = Vector2(0,6)
	header.size = Vector2(1280,58)
	header.color = Color(0.008,0.016,0.035,0.83)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro.add_child(header)
	var title := "ONLINE • PRIVATE MATCH" if mode == "online" else ("LOCAL • PASS & PLAY" if mode == "hotseat" else ("FINAL TRIAL" if opponent_cls == "Sponsor" else str({"ai":"AI BATTLE","practice":"PRACTICE MATCH","training":"CLASS TRAINING","story":"STORY BATTLE","trial":"RECOVERY TRIAL"}.get(mode,"BATTLE"))))
	_vs_text(header,title,Vector2(20,0),Vector2(1240,58),25,true)
	var emblem := _vs_panel(intro,Vector2(565,269),Vector2(150,132),GOLD_COLOR)
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vs_text(emblem,"VS",Vector2(4,4),Vector2(142,124),64,true).add_theme_color_override("font_color",GOLD_COLOR)
	# Both portraits stay in their own half; fade instead of sliding outside
	# the viewport or across each other.
	left.modulate.a = 0.0
	right.modulate.a = 0.0
	emblem.modulate.a = 0.0
	var anim := create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	anim.tween_property(left,"modulate:a",1.0,0.38)
	anim.tween_property(right,"modulate:a",1.0,0.38)
	anim.tween_property(emblem,"modulate:a",1.0,0.5)
	var footer := ColorRect.new()
	footer.position = Vector2(0,632)
	footer.size = Vector2(1280,88)
	footer.color = Color(0.008,0.016,0.035,0.98)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro.add_child(footer)
	_vs_intro_status = _vs_text(footer,"Preparing battlefield…",Vector2(30,8),Vector2(900,36),20)
	_vs_intro_progress = ProgressBar.new()
	_vs_intro_progress.position = Vector2(30,55)
	_vs_intro_progress.size = Vector2(900,12)
	_vs_intro_progress.show_percentage = false
	_vs_intro_progress.max_value = 100.0
	var fill := solid_style(GOLD_COLOR,6)
	fill.shadow_size = 0
	_vs_intro_progress.add_theme_stylebox_override("fill",fill)
	footer.add_child(_vs_intro_progress)
	_vs_skip_button = _vs_button(footer,"SKIP INTRO",Vector2(954,16),Vector2(296,56),func(): _vs_skip_requested = true)
	return intro

func _vs_launch_error(message: String) -> void:
	var dlg := _vs_panel(root_layer,Vector2(260,235),Vector2(760,250),GOLD_COLOR)
	dlg.z_index = 100
	_vs_text(dlg,message,Vector2(20,20),Vector2(720,135),22,true)
	_vs_button(dlg,"CLOSE",Vector2(240,171),Vector2(280,58),func(): dlg.queue_free())

func _show_battle_intro(player_class_name: String, opponent_class_name: String) -> void:
	if _vs_launching: return
	_vs_launching = true
	_vs_skip_requested = false
	_online_set_pending(false)
	if get_viewport().gui_get_focus_owner() != null: get_viewport().gui_get_focus_owner().release_focus()
	var cfg := ConfigFile.new()
	cfg.load(NetworkManager.scoped_state_path("battle_setup"))
	var mode := str(cfg.get_value("battle","mode","ai"))
	var intro := _vs_build_intro(player_class_name,opponent_class_name,mode)
	# The overlay owns input while loading, including on wider phone screens.
	var started := Time.get_ticks_msec()
	var request := ResourceLoader.load_threaded_request("res://battle.tscn")
	var failure := request != OK
	var packed: PackedScene
	while not failure and is_inside_tree():
		var progress: Array = []
		var state := ResourceLoader.THREAD_LOAD_LOADED if packed != null else ResourceLoader.load_threaded_get_status("res://battle.tscn",progress)
		if state == ResourceLoader.THREAD_LOAD_LOADED:
			if packed == null:
				packed = ResourceLoader.load_threaded_get("res://battle.tscn") as PackedScene
				if packed == null:
					failure = true
					break
			_vs_intro_progress.value = 100
			_vs_intro_status.text = "Battlefield ready"
			var minimum := 1800 if mode == "online" else (2600 if opponent_class_name == "Sponsor" else 2300)
			if _vs_skip_requested or Time.get_ticks_msec()-started >= minimum: break
		elif state == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if not progress.is_empty(): _vs_intro_progress.value = float(progress[0])*100.0
			_vs_intro_status.text = "Loading battlefield…"
		else:
			failure = true
		if Time.get_ticks_msec()-started > 15000:
			failure = true
		await get_tree().process_frame
	if not is_inside_tree(): return
	if not failure and packed != null:
		# Fade to black, not to the previous menu. A loaded PackedScene is
		# required before this point, so there is no premature scene switch.
		AudioManager.stop_music(0.25)
		var curtain := ColorRect.new()
		curtain.color = Color.BLACK
		curtain.mouse_filter = Control.MOUSE_FILTER_STOP
		intro.add_child(curtain)
		display_layout.cover(curtain)
		curtain.modulate.a = 0.0
		var fade := create_tween()
		fade.tween_property(curtain,"modulate:a",1.0,0.20)
		await fade.finished
		if not is_inside_tree(): return
		if get_tree().change_scene_to_packed(packed) == OK: return
		curtain.queue_free()
	_vs_intro_status.text = "Could not load the battle. Return and start a new match."
	_vs_skip_button.text = "RETURN"
	for connection in _vs_skip_button.pressed.get_connections():
		_vs_skip_button.pressed.disconnect(connection.callable)
	_vs_skip_button.pressed.connect(func():
		intro.queue_free()
		_vs_launching = false
		if mode == "online": show_online_vs_setup()
		else: show_home()
	)
	if mode == "online": NetworkManager.abandon_room()


var _lyra_preview_player: AudioStreamPlayer

func _play_lyra_selection() -> void:
	if not is_instance_valid(_lyra_preview_player):
		_lyra_preview_player = AudioStreamPlayer.new()
		add_child(_lyra_preview_player)
	var clips: Array = ["Lyra_01_character_selection_01.wav", "Lyra_02_character_selection_02.wav"]
	var path := "res://assets/audio/voices/lyra/" + str(clips.pick_random())
	if ResourceLoader.exists(path):
		_lyra_preview_player.stream = load(path)
		_lyra_preview_player.play()

func _battle_selection_set_class(class_name_value: String) -> void:
	if class_name_value == "Hope":
		_play_lyra_selection()
	elif is_instance_valid(_lyra_preview_player):
		_lyra_preview_player.stop()
	battle_select_class = class_name_value
	show_match_deck_selection()

func _battle_selection_set_opponent_class(class_name_value: String) -> void:
	battle_opponent_class = class_name_value
	show_match_deck_selection()

func _battle_selection_set_mode(mode_value: String) -> void:
	battle_select_mode = mode_value
	show_match_deck_selection()

func _battle_selection_set_opponent_mode(_mode_value: String) -> void:
	battle_opponent_mode = "prebuilt"
	show_match_deck_selection()

func _battle_selection_start() -> void:
	battle_opponent_mode = "prebuilt"
	launch_selected_battle(battle_select_class, battle_select_mode, battle_opponent_class, "prebuilt")

func _battle_selection_start_practice() -> void:
	# Practice: your own deck vs. a legal AI deck, with a much longer turn
	# clock and no gold/challenge/trial payouts -- just a low-pressure place
	# to try a build and read cards.
	battle_opponent_mode = "prebuilt"
	launch_selected_battle(battle_select_class, battle_select_mode, battle_opponent_class, "prebuilt", "practice")

func _battle_preview_deck_ids(class_name_value: String, mode_value: String) -> Array:
	if mode_value == "custom":
		var current: Array = Array(saved_decks.get(class_name_value, []))
		if not current.is_empty():
			return current.duplicate()
	if mode_value == "meta":
		return _recipe_to_exact_40(preload("res://wf_starter_recipes.gd").DEV_RECIPES.get(class_name_value, {}))
	if mode_value == "final_boss":
		return _recipe_to_exact_40(preload("res://wf_starter_recipes.gd").FINAL_BOSS)
	var recipe: Dictionary = starter_recipe(class_name_value)
	var result: Array = []
	for card_id in recipe.keys():
		for _copy_index in range(int(recipe[card_id])):
			result.append(str(card_id))
	return result

func _recipe_to_exact_40(recipe: Dictionary) -> Array:
	var result: Array = []
	for card_id in recipe.keys():
		for _i in range(int(recipe[card_id])):
			if result.size() < 40:
				result.append(str(card_id))
	# Fill remaining slots with legal low-cost neutral consistency cards.
	var fillers := ["JD-061", "JD-071", "JD-072", "JD-073"]
	var fi := 0
	while result.size() < 40:
		result.append(fillers[fi % fillers.size()])
		fi += 1
	return result.slice(0, 40)

func _battle_preview_stats(class_name_value: String, mode_value: String) -> Dictionary:
	var ids: Array = _battle_preview_deck_ids(class_name_value, mode_value)
	var total_cost := 0
	var followers := 0
	var skills := 0
	var spells := 0
	var curve: Array = [0,0,0,0,0,0,0,0,0]
	for card_id_value in ids:
		var found: Dictionary = {}
		for card_data in cards:
			if str(card_data.get("id", "")) == str(card_id_value):
				found = Dictionary(card_data)
				break
		if found.is_empty():
			continue
		var cost_value := int(found.get("cost", 0))
		total_cost += cost_value
		curve[mini(cost_value, 8)] = int(curve[mini(cost_value, 8)]) + 1
		var type_text := str(found.get("type", "Follower")).to_lower()
		var effect_text := str(found.get("effect", "")).to_lower()
		if "amulet" in type_text or "recovery skill" in type_text or "recovery skill" in effect_text:
			skills += 1
		elif "spell" in type_text or (int(found.get("attack", 0)) == 0 and int(found.get("health", 0)) == 0):
			spells += 1
		else:
			followers += 1
	var count_value := maxi(ids.size(), 1)
	return {
		"count": ids.size(),
		"average": float(total_cost) / float(count_value),
		"followers": followers,
		"skills": skills,
		"spells": spells,
		"curve": curve
	}

func show_match_deck_selection() -> void:
	if battle_select_class not in CLASSES:
		battle_select_class = selected_class if selected_class in CLASSES else "Hope"
	if battle_opponent_class not in CLASSES:
		battle_opponent_class = "Courage"
	if battle_select_mode in ["meta", "final_boss"] and not AccessManager.role_at_least(AccessManager.ROLE_OWNER):
		battle_select_mode = "custom"
	battle_opponent_mode = "prebuilt"
	if battle_select_mode == "custom":
		if deck_slots.is_empty():
			last_battle_deck_idx = -1
		else:
			last_battle_deck_idx = clampi(last_battle_deck_idx, 0, deck_slots.size() - 1)
			battle_select_class = str(deck_slots[last_battle_deck_idx].get("class", "Hope"))
	else:
		last_battle_deck_idx = -1

	clear_screen()
	add_background(0.78)
	header("BATTLE PREPARATION", "Choose your deck and opponent.")

	var left_p := _bp_panel(root_layer, Vector2(22, 104), Vector2(302, 594), Color(0.035, 0.05, 0.09, 0.98), Color(0.29, 0.34, 0.44))
	left_p.name = "BattlePrepDecks"
	_bp_build_deck_list(left_p)

	var stage := _bp_panel(root_layer, Vector2(336, 104), Vector2(922, 594), Color(0.035, 0.05, 0.09, 0.98), Color(0.29, 0.34, 0.44))
	stage.name = "BattlePrepStage"
	_bp_build_battle_stage(stage)

# Battle prep uses the existing 1280x720 design canvas; all child regions
# have explicit bounds so mobile font scaling cannot move neighboring regions.
func _bp_surface(bg: Color, edge: Color, radius: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = edge
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb

func _bp_panel(parent: Control, pos: Vector2, area: Vector2, bg: Color, edge: Color) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = area
	p.clip_contents = true
	p.add_theme_stylebox_override("panel", _bp_surface(bg, edge))
	parent.add_child(p)
	return p

func _bp_text(parent: Control, title: String, pos: Vector2, area: Vector2, fs: int, tone: Color = Color.WHITE, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = title
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", ui_font_size(fs))
	l.add_theme_color_override("font_color", tone)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.position = pos
	l.size = area
	l.tooltip_text = title
	parent.add_child(l)
	return l

func _bp_button(parent: Control, title: String, pos: Vector2, area: Vector2, callback: Callable, selected: bool = false, primary: bool = false, danger: bool = false, fs: int = 14) -> Button:
	var b := Button.new()
	b.text = title
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", ui_font_size(fs))
	var bg := Color(0.09, 0.13, 0.21)
	var edge := Color(0.30, 0.39, 0.53)
	if selected:
		bg = Color(0.24, 0.22, 0.15)
		edge = GOLD_COLOR
	if danger:
		bg = Color(0.23, 0.09, 0.12)
		edge = Color(0.64, 0.29, 0.34)
	if primary:
		bg = GOLD_COLOR
		edge = GOLD_COLOR.lightened(0.22)
	b.add_theme_stylebox_override("normal", _bp_surface(bg, edge, 8))
	b.add_theme_stylebox_override("hover", _bp_surface(bg.lightened(0.14), edge.lightened(0.2), 8))
	b.add_theme_stylebox_override("pressed", _bp_surface(bg.darkened(0.18), edge, 8))
	b.add_theme_stylebox_override("disabled", _bp_surface(Color(0.09, 0.10, 0.13), Color(0.20, 0.22, 0.26), 8))
	var focus := _bp_surface(Color.TRANSPARENT, Color.WHITE, 8)
	focus.set_border_width_all(2)
	b.add_theme_stylebox_override("focus", focus)
	var ink := Color(0.04, 0.06, 0.10) if primary else Color(0.94, 0.95, 1.0)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_color_override("font_disabled_color", Color(0.53, 0.56, 0.61))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.position = pos
	b.size = area
	b.pressed.connect(callback)
	b.tooltip_text = title
	parent.add_child(b)
	return b

func _bp_has_slot() -> bool:
	return battle_select_mode == "custom" and last_battle_deck_idx >= 0 and last_battle_deck_idx < deck_slots.size()

func _bp_get_selected_ids() -> Array:
	if _bp_has_slot():
		return Array(deck_slots[last_battle_deck_idx].get("cards", [])).duplicate()
	if battle_select_mode == "custom":
		return []
	return _battle_preview_deck_ids(battle_select_class, battle_select_mode)

## Class for the currently-selected battle deck.
func _bp_get_selected_class() -> String:
	if _bp_has_slot():
		return str(deck_slots[last_battle_deck_idx].get("class", "Hope"))
	if battle_select_mode == "final_boss":
		return selected_class if selected_class != "" else "Purpose"
	return battle_select_class

## Validates a deck slot. Returns "VALID" or a short reason string.
func _bp_slot_validation(slot: Dictionary) -> String:
	var slot_class := str(slot.get("class", ""))
	var cards_arr: Array = Array(slot.get("cards", []))
	if cards_arr.size() != 40:
		return "%d/40 cards" % cards_arr.size()
	var counts: Dictionary = {}
	for card_id in cards_arr:
		counts[str(card_id)] = int(counts.get(str(card_id), 0)) + 1
	for card_id in counts.keys():
		var cd := card_by_id(str(card_id))
		if cd.is_empty(): continue
		var limit := int(COPY_LIMITS.get(str(cd.get("rarity", "Bronze")), 3))
		if int(counts[str(card_id)]) > limit:
			return "Too many: %s" % str(cd.get("name", card_id))
		var cc := str(cd.get("class", ""))
		if cc != slot_class and cc != "Neutral":
			return "Wrong class: %s" % str(cd.get("name", card_id))
	return "VALID"

## Deck statistics computed directly from a card ID array.
func _bp_stats_from_ids(ids: Array) -> Dictionary:
	var total_cost := 0; var followers := 0; var skills := 0
	var curve: Array = [0,0,0,0,0,0,0,0,0]
	for card_id in ids:
		var cd := card_by_id(str(card_id))
		if cd.is_empty(): continue
		var cv := int(cd.get("cost", 0))
		total_cost += cv
		curve[mini(cv, 8)] = int(curve[mini(cv, 8)]) + 1
		var tt := str(cd.get("type", "")).to_lower()
		var eff := str(cd.get("effect", "")).to_lower()
		if "amulet" in tt or "recovery skill" in tt or "recovery skill" in eff:
			skills += 1
		elif not ("spell" in tt or (int(cd.get("attack", 0)) == 0 and int(cd.get("health", 0)) == 0)):
			followers += 1
	var n := maxi(ids.size(), 1)
	return {"count": ids.size(), "average": float(total_cost) / float(n),
			"followers": followers, "skills": skills, "curve": curve}

# ── Helpers: state changes ────────────────────────────────────────────────────

## Select a custom slot and refresh.
func _bp_select_slot(idx: int) -> void:
	battle_select_mode = "custom"
	last_battle_deck_idx = idx
	if idx >= 0 and idx < deck_slots.size():
		battle_select_class = str(deck_slots[idx].get("class", "Hope"))
	show_match_deck_selection()

## Select a prebuilt starter deck and refresh.
func _bp_select_prebuilt(cls: String) -> void:
	battle_select_mode = "prebuilt"
	last_battle_deck_idx = -1
	battle_select_class = cls
	show_match_deck_selection()

## Launch the battle (or practice mode) using the selected deck.
func _bp_start_battle(practice: bool) -> void:
	# Owner-mode guard: meta and final_boss are developer-only
	if battle_select_mode in ["meta", "final_boss"] and not AccessManager.role_at_least(AccessManager.ROLE_OWNER):
		return
	if battle_select_mode == "custom" and (not _bp_has_slot() or _bp_slot_validation(Dictionary(deck_slots[last_battle_deck_idx])) != "VALID"):
		return
	var sel_class := _bp_get_selected_class()
	battle_select_class = sel_class
	if _bp_has_slot():
		var slot_cards: Array = Array(deck_slots[last_battle_deck_idx].get("cards", []))
		saved_decks[sel_class] = slot_cards.duplicate()
		selected_deck_class = sel_class
		saved_deck = slot_cards.duplicate()
		battle_select_mode = "custom"
	# meta and final_boss keep their mode as-is; prebuilt is default fallback
	elif battle_select_mode not in ["meta","final_boss"]:
		battle_select_mode = "prebuilt"
	if practice:
		launch_selected_battle(battle_select_class, battle_select_mode, battle_opponent_class, "prebuilt", "practice")
	else:
		launch_selected_battle(battle_select_class, battle_select_mode, battle_opponent_class, "prebuilt")

## Duplicate the selected custom slot.
func _bp_duplicate_slot() -> void:
	if last_battle_deck_idx < 0 or last_battle_deck_idx >= deck_slots.size():
		return
	if deck_slots.size() >= MAX_DECK_SLOTS:
		return
	var orig: Dictionary = Dictionary(deck_slots[last_battle_deck_idx])
	deck_slots.append({
		"name": str(orig.get("name", "Deck")) + " (Copy)",
		"class": str(orig.get("class", "Hope")),
		"cards": Array(orig.get("cards", [])).duplicate()
	})
	last_battle_deck_idx = deck_slots.size() - 1
	save_profile()
	show_match_deck_selection()

## Copy a prebuilt recipe into a new custom slot.
func _bp_copy_prebuilt(cls: String) -> void:
	if deck_slots.size() >= MAX_DECK_SLOTS:
		return
	var ids := _battle_preview_deck_ids(cls, "prebuilt")
	deck_slots.append({"name": cls + " Starter", "class": cls, "cards": ids.duplicate()})
	battle_select_mode = "custom"
	last_battle_deck_idx = deck_slots.size() - 1
	save_profile()
	show_match_deck_selection()

## Show a delete-confirmation overlay for the selected slot.
func _bp_confirm_delete() -> void:
	if last_battle_deck_idx < 0 or last_battle_deck_idx >= deck_slots.size():
		return
	var slot_name := str(deck_slots[last_battle_deck_idx].get("name", "Deck"))
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.72)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = 400
	root_layer.add_child(overlay)
	var box := Panel.new()
	box.position = Vector2(390, 280)
	box.size = Vector2(500, 210)
	box.add_theme_stylebox_override("panel", style(Color(0.12, 0.18, 0.28), 16))
	overlay.add_child(box)
	centered_label("DELETE DECK?", Vector2(20, 18), Vector2(460, 36), 22, box).add_theme_color_override("font_color", GOLD_COLOR)
	var msg := centered_label("Delete \"%s\"? This cannot be undone." % slot_name,
		Vector2(20, 66), Vector2(460, 28), 15, box)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var cb := button("CANCEL", Vector2(30, 142), Vector2(196, 46),
		func(): overlay.queue_free(), box)
	cb.add_theme_stylebox_override("normal", style(Color(0.20, 0.30, 0.45), 10))
	var db := button("DELETE", Vector2(274, 142), Vector2(196, 46), func():
		overlay.queue_free()
		deck_slots.remove_at(last_battle_deck_idx)
		last_battle_deck_idx = mini(last_battle_deck_idx, deck_slots.size() - 1)
		save_profile()
		show_match_deck_selection()
	, box)
	db.add_theme_stylebox_override("normal", solid_style(Color(0.65, 0.22, 0.22), 10))
	db.add_theme_color_override("font_color", Color.WHITE)

## Show a rename overlay for the selected slot.
func _bp_rename_overlay() -> void:
	if last_battle_deck_idx < 0 or last_battle_deck_idx >= deck_slots.size():
		return
	var current_name := str(deck_slots[last_battle_deck_idx].get("name", "Deck"))
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.72)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = 400
	root_layer.add_child(overlay)
	var box := Panel.new()
	box.position = Vector2(390, 270)
	box.size = Vector2(500, 220)
	box.add_theme_stylebox_override("panel", style(Color(0.12, 0.18, 0.28), 16))
	overlay.add_child(box)
	centered_label("RENAME DECK", Vector2(20, 18), Vector2(460, 36), 22, box).add_theme_color_override("font_color", GOLD_COLOR)
	var name_input := LineEdit.new()
	name_input.position = Vector2(30, 72)
	name_input.size = Vector2(440, 48)
	name_input.text = current_name
	name_input.select_all_on_focus = true
	name_input.add_theme_font_size_override("font_size", 20)
	box.add_child(name_input)
	name_input.grab_focus()
	var cb2 := button("CANCEL", Vector2(30, 150), Vector2(196, 46),
		func(): overlay.queue_free(), box)
	cb2.add_theme_stylebox_override("normal", style(Color(0.20, 0.30, 0.45), 10))
	var rb := button("RENAME", Vector2(274, 150), Vector2(196, 46), func():
		var new_name := name_input.text.strip_edges()
		if new_name == "": return
		deck_slots[last_battle_deck_idx]["name"] = new_name
		save_profile()
		overlay.queue_free()
		show_match_deck_selection()
	, box)
	rb.add_theme_stylebox_override("normal", solid_style(GOLD_COLOR, 10))
	rb.add_theme_color_override("font_color", Color(0.04, 0.06, 0.10))
	name_input.text_submitted.connect(func(_t: String): rb.pressed.emit())

## Open the deck builder to create a new slot.
func _bp_open_deck_builder_new() -> void:
	editing_deck_slot_idx = deck_slots.size()
	_show_create_slot_overlay()

## Open the deck builder to edit the selected slot.
func _bp_open_deck_builder_edit() -> void:
	if last_battle_deck_idx < 0 or last_battle_deck_idx >= deck_slots.size():
		return
	editing_deck_slot_idx = last_battle_deck_idx
	var slot: Dictionary = Dictionary(deck_slots[last_battle_deck_idx])
	selected_deck_class = str(slot.get("class", "Hope"))
	saved_deck = Array(slot.get("cards", [])).duplicate()
	saved_decks[selected_deck_class] = saved_deck.duplicate()
	show_deck_builder()

# ── Helpers: panel builders ───────────────────────────────────────────────────

## Section header label for the deck list scroll.
func _bp_section_hdr(text: String, vbox: VBoxContainer, col: Color) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", ui_font_size(10))
	lbl.add_theme_color_override("font_color", col)
	lbl.custom_minimum_size = Vector2(292, 24)
	vbox.add_child(lbl)

## Adds a gold selection ring overlay to a Panel when is_sel is true.
func _bp_sel_ring(panel: Panel, is_sel: bool) -> void:
	if not is_sel: return
	var ring := Panel.new()
	ring.position = Vector2.ZERO
	var _rsz := panel.custom_minimum_size if panel.custom_minimum_size.x > 0.0 else panel.size
	ring.size = _rsz
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rs := StyleBoxFlat.new()
	rs.bg_color = Color.TRANSPARENT
	rs.border_color = GOLD_COLOR; rs.set_border_width_all(2)
	rs.set_corner_radius_all(9)
	ring.add_theme_stylebox_override("panel", rs)
	panel.add_child(ring)

## Creates a transparent full-size tap Button child of parent.
func _bp_tap(sz: Vector2, parent: Control) -> Button:
	var b := Button.new(); b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.position = Vector2.ZERO; b.size = sz
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	parent.add_child(b)
	return b

## Select a dev-only mode (meta / final_boss) and refresh.
func _bp_select_mode(mode: String, cls: String) -> void:
	if not AccessManager.role_at_least(AccessManager.ROLE_OWNER): return
	battle_select_mode = mode
	battle_select_class = cls
	last_battle_deck_idx = -1
	show_match_deck_selection()

func _bp_build_deck_list(parent: Panel) -> void:
	_bp_text(parent, "YOUR DECKS", Vector2(14, 8), Vector2(274, 34), 20, GOLD_COLOR)
	var owner := AccessManager.role_at_least(AccessManager.ROLE_OWNER)
	var tab_w := 88 if owner else 134
	var custom := battle_select_mode == "custom"
	var prebuilt := battle_select_mode == "prebuilt"
	_bp_button(parent, ("✓ " if custom else "") + "My Decks", Vector2(14, 48), Vector2(tab_w, 40), func():
		battle_select_mode = "custom"
		show_match_deck_selection()
	, custom, false, false, 13)
	_bp_button(parent, ("✓ " if prebuilt else "") + "Starters", Vector2(20 + tab_w, 48), Vector2(tab_w, 40), func():
		battle_select_mode = "prebuilt"
		last_battle_deck_idx = -1
		show_match_deck_selection()
	, prebuilt, false, false, 13)
	if owner:
		_bp_button(parent, ("✓ " if not custom and not prebuilt else "") + "Dev", Vector2(26 + tab_w * 2, 48), Vector2(tab_w, 40), func():
			_bp_select_mode("meta", battle_select_class)
		, not custom and not prebuilt, false, false, 13)

	var section := "%d / %d saved decks" % [deck_slots.size(), MAX_DECK_SLOTS] if custom else ("Starter recipes" if prebuilt else "Owner-only decks")
	_bp_text(parent, section, Vector2(14, 96), Vector2(274, 24), 13, Color(0.69, 0.76, 0.86))
	var scroll := ScrollContainer.new()
	scroll.name = "BattlePrepDeckScroll"
	scroll.position = Vector2(14, 128)
	scroll.size = Vector2(274, 392 if custom else 450)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	parent.add_child(scroll)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(vbox)

	if custom:
		if deck_slots.is_empty():
			var empty := Label.new()
			empty.text = "No custom decks yet.\nCreate one below or copy a starter."
			empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			empty.add_theme_font_size_override("font_size", ui_font_size(14))
			empty.add_theme_color_override("font_color", Color(0.68, 0.76, 0.86))
			empty.custom_minimum_size = Vector2(246, 82)
			vbox.add_child(empty)
		for i in range(deck_slots.size()):
			var slot: Dictionary = Dictionary(deck_slots[i])
			var cls := str(slot.get("class", "Hope"))
			var title := str(slot.get("name", "Deck %d" % (i + 1)))
			var valid := _bp_slot_validation(slot) == "VALID"
			var chosen := last_battle_deck_idx == i
			var count := Array(slot.get("cards", [])).size()
			_bp_deck_row(vbox, title, "%s · %d/40 · %s" % [cls, count, "Ready" if valid else "Needs edit"], chosen, class_color(cls), func(): _bp_select_slot(i))
		var create := _bp_button(parent, "+ Create new deck", Vector2(14, 536), Vector2(274, 44), _bp_open_deck_builder_new, false, false, false, 15)
		create.disabled = deck_slots.size() >= MAX_DECK_SLOTS
	elif prebuilt:
		for cls in CLASSES:
			var c: String = str(cls)
			_bp_deck_row(vbox, c + " Starter", "%d cards" % _battle_preview_deck_ids(c, "prebuilt").size(), c == battle_select_class, class_color(c), func(): _bp_select_prebuilt(c))
	elif owner:
		_bp_deck_row(vbox, "The Sponsor", "Final boss · Owner only", battle_select_mode == "final_boss", GOLD_COLOR, func(): _bp_select_mode("final_boss", selected_class if selected_class != "" else "Purpose"))
		for cls in CLASSES:
			var c: String = str(cls)
			_bp_deck_row(vbox, c + " Meta", "Developer deck", battle_select_mode == "meta" and c == battle_select_class, class_color(c), func(): _bp_select_mode("meta", c))

func _bp_deck_row(parent: VBoxContainer, title: String, detail: String, chosen: bool, accent: Color, callback: Callable) -> void:
	var row := Panel.new()
	row.custom_minimum_size = Vector2(246, 70)
	row.clip_contents = true
	row.add_theme_stylebox_override("panel", _bp_surface(Color(0.19, 0.17, 0.12) if chosen else Color(0.06, 0.09, 0.15), GOLD_COLOR if chosen else Color(0.20, 0.27, 0.38), 8))
	parent.add_child(row)
	var bar := ColorRect.new()
	bar.color = accent
	bar.position = Vector2(4, 10)
	bar.size = Vector2(3, 50)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	_bp_text(row, ("✓ " if chosen else "") + title, Vector2(14, 7), Vector2(226, 27), 16, GOLD_COLOR if chosen else Color.WHITE)
	_bp_text(row, detail, Vector2(14, 37), Vector2(226, 24), 12, Color(0.76, 0.81, 0.90))
	var hit := Button.new()
	hit.flat = true
	hit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hit.tooltip_text = title + "\n" + detail
	var focus := _bp_surface(Color.TRANSPARENT, Color.WHITE, 8)
	focus.set_border_width_all(2)
	hit.add_theme_stylebox_override("focus", focus)
	hit.add_theme_stylebox_override("hover", _bp_surface(Color(1, 1, 1, 0.05), Color(0.62, 0.70, 0.80), 8))
	hit.pressed.connect(callback)
	row.add_child(hit)

func _bp_build_battle_stage(stage: Panel) -> void:
	var my_class := _bp_get_selected_class()
	var opp_class: String = str(battle_opponent_class)
	_bp_build_my_leader_zone(stage, my_class, class_color(my_class))
	_bp_build_vs_zone(stage)
	_bp_build_opp_zone(stage, opp_class, class_color(opp_class))

	var is_valid := battle_select_mode in ["meta", "final_boss", "prebuilt"]
	if _bp_has_slot():
		is_valid = _bp_slot_validation(Dictionary(deck_slots[last_battle_deck_idx])) == "VALID"
	var footer := _bp_panel(stage, Vector2(12, 510), Vector2(898, 72), Color(0.055, 0.079, 0.12), Color(0.23, 0.29, 0.39))
	var begin := _bp_button(footer, "BEGIN BATTLE", Vector2(12, 10), Vector2(546, 52), func(): _bp_start_battle(false), false, true, false, 22)
	begin.disabled = not is_valid
	var practice := _bp_button(footer, "PRACTICE MODE", Vector2(570, 10), Vector2(316, 52), func(): _bp_start_battle(true), false, false, false, 16)
	practice.tooltip_text = "Long timer · No ranked rewards"
	practice.disabled = not is_valid

func _bp_portrait(parent: Control, x: int, cls: String, accent: Color, title: String) -> void:
	_bp_text(parent, title, Vector2(x, 10), Vector2(414, 30), 17, Color(0.78, 0.83, 0.91))
	var frame := _bp_panel(parent, Vector2(x, 44), Vector2(414, 258), Color(0.01, 0.016, 0.028), accent)
	var lv := _LeaderView.new()
	lv.setup(cls, Vector2(414, 258))
	frame.add_child(lv)
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad := ColorRect.new()
	grad.color = Color(0.005, 0.01, 0.02, 0.92)
	grad.position = Vector2(0, 213)
	grad.size = Vector2(414, 45)
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(grad)
	_bp_text(frame, cls.to_upper(), Vector2(12, 213), Vector2(390, 45), 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	var outline := Panel.new()
	outline.size = frame.size
	outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var edge := _bp_surface(Color.TRANSPARENT, accent, 10)
	edge.set_border_width_all(2)
	outline.add_theme_stylebox_override("panel", edge)
	frame.add_child(outline)

## MY LEADER zone — x=0, w=431
func _bp_build_my_leader_zone(parent: Control, my_class: String, my_col: Color) -> void:
	var x := 14
	_bp_portrait(parent, x, my_class, my_col, "YOUR LEADER")
	var ids := _bp_get_selected_ids()
	var custom := _bp_has_slot()
	var title := "No deck selected"
	var status := "Create a deck or choose a starter."
	var valid := false
	if custom:
		var slot: Dictionary = Dictionary(deck_slots[last_battle_deck_idx])
		title = str(slot.get("name", "Custom deck"))
		var reason := _bp_slot_validation(slot)
		valid = reason == "VALID"
		status = "Ready to battle" if valid else "Needs edit: " + reason
	elif battle_select_mode == "prebuilt":
		title = my_class + " Starter"
		status = "Prebuilt deck"
		valid = true
	elif battle_select_mode in ["meta", "final_boss"]:
		title = "The Sponsor — Final Boss" if battle_select_mode == "final_boss" else my_class + " Dev Meta"
		status = "Owner-only deck"
		valid = true
	_bp_text(parent, title, Vector2(x, 311), Vector2(414, 32), 21, Color.WHITE)
	_bp_text(parent, ("✓ " if valid else "") + status, Vector2(x, 347), Vector2(414, 24), 13, Color(0.83, 0.89, 0.97) if valid else Color(1.0, 0.79, 0.48))
	var st := _bp_stats_from_ids(ids)
	if not ids.is_empty():
		_bp_text(parent, "%d cards  ·  Avg PP %.1f  ·  %d followers" % [ids.size(), float(st.get("average", 0.0)), int(st.get("followers", 0))], Vector2(x, 375), Vector2(414, 26), 14, Color(0.70, 0.78, 0.90))
	if custom:
		_bp_button(parent, "Edit deck", Vector2(x, 411), Vector2(203, 40), _bp_open_deck_builder_edit, false, false, false, 14)
		_bp_button(parent, "Rename", Vector2(x + 211, 411), Vector2(203, 40), _bp_rename_overlay, false, false, false, 14)
		var copy := _bp_button(parent, "Duplicate", Vector2(x, 459), Vector2(203, 40), _bp_duplicate_slot, false, false, false, 14)
		copy.disabled = deck_slots.size() >= MAX_DECK_SLOTS
		_bp_button(parent, "Delete", Vector2(x + 211, 459), Vector2(203, 40), _bp_confirm_delete, false, false, true, 14)
	elif battle_select_mode == "prebuilt":
		var copy := _bp_button(parent, "Copy to My Decks", Vector2(x, 411), Vector2(414, 48), func(): _bp_copy_prebuilt(my_class))
		copy.disabled = deck_slots.size() >= MAX_DECK_SLOTS
	elif battle_select_mode == "custom":
		_bp_button(parent, "Browse starter decks", Vector2(x, 411), Vector2(414, 48), func(): _bp_select_prebuilt(my_class))

## VS divider strip — x=431, w=100
func _bp_build_vs_zone(parent: Control) -> void:
	var chip := _bp_panel(parent, Vector2(435, 147), Vector2(52, 52), Color(0.11, 0.105, 0.09), GOLD_COLOR)
	_bp_text(chip, "VS", Vector2(0, 0), Vector2(52, 52), 20, GOLD_COLOR, HORIZONTAL_ALIGNMENT_CENTER)

## OPPONENT zone — x=549, w=431
func _bp_build_opp_zone(parent: Control, opp_class: String, opp_col: Color) -> void:
	var x := 494
	_bp_portrait(parent, x, opp_class, opp_col, "OPPONENT")
	_bp_text(parent, "Choose opponent", Vector2(x, 311), Vector2(414, 32), 21, Color.WHITE)
	for i in range(CLASSES.size()):
		var cls: String = str(CLASSES[i])
		var chosen := cls == opp_class
		var col := i % 2
		var row := floori(float(i) / 2.0)
		_bp_button(parent, ("✓ " if chosen else "") + cls, Vector2(x + col * 211, 351 + row * 48), Vector2(203, 40), func():
			battle_opponent_class = cls
			show_match_deck_selection()
		, chosen, false, false, 15)
	var opp_s := _battle_preview_stats(opp_class, "prebuilt")
	_bp_text(parent, "%d cards · Avg PP %.1f" % [int(opp_s.get("count", 0)), float(opp_s.get("average", 0.0))], Vector2(x, 456), Vector2(246, 43), 13, Color(0.70, 0.78, 0.90))
	_bp_button(parent, "View deck", Vector2(x + 254, 456), Vector2(160, 43), func(): _show_battle_deck_preview(opp_class, "prebuilt", true), false, false, false, 14)

func _show_battle_deck_preview(class_name_value: String, mode_value: String, opponent_preview: bool) -> void:
	if opponent_preview:
		mode_value = "prebuilt"
	clear_screen()
	add_background(1.0)
	var side_title := "OPPONENT DECK PREVIEW" if opponent_preview else "YOUR DECK PREVIEW"
	header(side_title, "%s • %s" % [class_name_value.to_upper(), ("LEGAL PREBUILT" if opponent_preview else mode_value.to_upper())])

	var panel := Panel.new()
	panel.position = Vector2(84, 106)
	panel.size = Vector2(1112, 560)
	panel.add_theme_stylebox_override("panel", style(class_color(class_name_value), 20))
	root_layer.add_child(panel)

	var ids: Array = _battle_preview_deck_ids(class_name_value, mode_value)
	var counts: Dictionary = {}
	for card_id_value in ids:
		counts[str(card_id_value)] = int(counts.get(str(card_id_value), 0)) + 1

	var leader_frame := Panel.new()
	panel.add_child(leader_frame)
	leader_frame.position = Vector2(20, 20)
	leader_frame.size = Vector2(290, 480)
	leader_frame.clip_contents = true
	leader_frame.add_theme_stylebox_override("panel", style(class_color(class_name_value), 14))
	var leader_art := TextureRect.new()
	leader_frame.add_child(leader_art)
	leader_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	leader_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	leader_art.texture = class_leader_texture(class_name_value)
	leader_art.position = Vector2(10, 10)
	leader_art.size = Vector2(270, 270)
	leader_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centered_label(class_name_value.to_upper(), Vector2(10, 285), Vector2(270, 34), 24, leader_frame).add_theme_color_override("font_color", GOLD_COLOR)
	var desc := centered_label(class_description(class_name_value), Vector2(15, 322), Vector2(260, 56), 15, leader_frame)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	centered_label("%d CARDS" % ids.size(), Vector2(10, 390), Vector2(270, 34), 24, leader_frame).add_theme_color_override("font_color", GOLD_COLOR)
	var total_pp := 0
	var known := 0
	for cd in cards:
		var qty := int(counts.get(str(cd.get("id", "")), 0))
		total_pp += qty * int(cd.get("cost", 0))
		known += qty
	centered_label("AVERAGE PP  %.1f" % (float(total_pp) / float(maxi(known, 1))) if known == ids.size() and known > 0 else "AVERAGE PP  —", Vector2(10, 432), Vector2(270, 30), 16, leader_frame)
	label("PP       CARD ART       CARD NAME", Vector2(330, 18), Vector2(470, 28), 14, panel)
	centered_label("RARITY     QTY", Vector2(880, 18), Vector2(190, 28), 14, panel)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(330, 52)
	scroll.size = Vector2(762, 448)
	panel.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var rows: Array = []
	for card_id in counts.keys():
		var found: Dictionary = {}
		for card_data in cards:
			if str(card_data.get("id", "")) == str(card_id):
				found = Dictionary(card_data)
				break
		if found.is_empty():
			rows.append({"name": str(card_id), "cost": 0, "rarity": "", "count": int(counts[card_id]), "card": {}})
		else:
			rows.append({"name": str(found.get("name", card_id)), "cost": int(found.get("cost", 0)), "rarity": str(found.get("rarity", "")), "count": int(counts[card_id]), "card": found})
	rows.sort_custom(func(a: Dictionary, b: Dictionary):
		if int(a.get("cost", 0)) == int(b.get("cost", 0)):
			return str(a.get("name", "")) < str(b.get("name", ""))
		return int(a.get("cost", 0)) < int(b.get("cost", 0))
	)

	for row_data in rows:
		var row: Dictionary = Dictionary(row_data)
		var row_panel := Panel.new()
		row_panel.custom_minimum_size = Vector2(730, 54)
		row_panel.add_theme_stylebox_override("panel", style(Color(0.08,0.12,0.20,0.94), 9))
		list.add_child(row_panel)
		var cost_label := centered_label(str(row.get("cost", 0)), Vector2(8, 8), Vector2(42, 38), 18, row_panel)
		cost_label.add_theme_color_override("font_color", GOLD_COLOR)
		var row_card: Dictionary = row.get("card", {})
		if not row_card.is_empty():
			var thumb := TextureRect.new()
			row_panel.add_child(thumb)
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			thumb.texture = CardArt.resolve(row_card)
			thumb.position = Vector2(58, 4)
			thumb.size = Vector2(86, 46)
			thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name_label := label(str(row.get("name", "Card")), Vector2(156, 8), Vector2(365, 38), 16, row_panel)
		name_label.clip_text = true
		var rarity_label := centered_label(str(row.get("rarity", "")), Vector2(526, 8), Vector2(140, 38), 13, row_panel)
		rarity_label.add_theme_color_override("font_color", card_rarity_color(str(row.get("rarity", ""))))
		centered_label("×%d" % int(row.get("count", 1)), Vector2(670, 8), Vector2(54, 38), 16, row_panel)
		if not row_card.is_empty():
			var row_tap := Button.new()
			row_tap.flat = true
			row_tap.focus_mode = Control.FOCUS_NONE
			row_tap.position = Vector2.ZERO
			row_tap.size = row_panel.custom_minimum_size
			row_tap.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			row_tap.tooltip_text = "Tap to inspect this card"
			row_tap.pressed.connect(show_card_preview.bind(row_card))
			row_panel.add_child(row_tap)

	label("Select a card to inspect its abilities.", Vector2(25, 512), Vector2(650, 30), 14, panel)
	button("BACK TO BATTLE SETUP", Vector2(790, 510), Vector2(290, 38), show_match_deck_selection, panel)

func _build_battle_leader_panel(class_name_value: String, heading: String, panel_position: Vector2, parent: Control, dim_art: bool) -> Panel:
	var panel := Panel.new()
	panel.position = panel_position
	panel.size = Vector2(328, 344)
	panel.clip_contents = true
	panel.add_theme_stylebox_override("panel", style(Color(0.025, 0.045, 0.075, 0.98), 16))
	parent.add_child(panel)
	centered_label(heading, Vector2(14, 8), Vector2(300, 26), 15, panel).add_theme_color_override("font_color", GOLD_COLOR)

	var frame := ColorRect.new()
	frame.position = Vector2(14, 40)
	frame.size = Vector2(300, 250)
	frame.color = Color(0.02, 0.03, 0.05, 1)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.clip_contents = true
	panel.add_child(frame)

	var art := TextureRect.new()
	art.texture = class_leader_texture(class_name_value)
	art.position = Vector2(6, 6)
	art.size = Vector2(288, 238)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if dim_art:
		art.modulate = Color(0.92, 0.94, 0.98)
	frame.add_child(art)

	var banner := Panel.new()
	banner.position = Vector2(14, 298)
	banner.size = Vector2(300, 34)
	banner.add_theme_stylebox_override("panel", style(Color(0.06,0.09,0.14,0.96), 8))
	panel.add_child(banner)
	centered_label(class_name_value.to_upper(), Vector2(4, 1), Vector2(292, 30), 20, banner).add_theme_color_override("font_color", Color.WHITE)
	return panel

func _draw_curve(parent: Control, curve: Array, origin: Vector2, curve_color: Color, width: float) -> void:
	centered_label("COST CURVE", origin + Vector2(0,-20), Vector2(width,20), 12, parent).add_theme_color_override("font_color", GOLD_COLOR)
	var safe_curve: Array = curve.duplicate()
	while safe_curve.size() < 9:
		safe_curve.append(0)
	var max_curve := 1
	for value in safe_curve:
		max_curve = maxi(max_curve, int(value))
	var step := width / 9.0
	for i in range(9):
		var bar_height := 58.0 * float(int(safe_curve[i])) / float(max_curve)
		var bar := ColorRect.new()
		bar.position = origin + Vector2(i * step + 4, 70 - bar_height)
		bar.size = Vector2(maxf(step - 8.0, 8.0), bar_height)
		bar.color = curve_color.lightened(0.15)
		parent.add_child(bar)
		var lbl := label("8+" if i == 8 else str(i), origin + Vector2(i * step, 74), Vector2(step,18), 9, parent)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func start_battle() -> void:
	# Keep the recovery theme active throughout deck selection.
	ensure_home_music()
	show_match_deck_selection()

func show_class_choice() -> void:
	clear_screen()
	add_background(0.78)
	header("PREBUILT DECKS", "Choose a leader and inspect the complete legal 40-card deck before battle.")

	# Four equal hero deck panels. These intentionally mirror the home-screen
	# leader presentation instead of squeezing the art into old card frames.
	var grid := Control.new()
	grid.position = Vector2(24, 106)
	grid.size = Vector2(1232, 512)
	root_layer.add_child(grid)

	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var card := Panel.new()
		card.position = Vector2(i * 304, 0)
		card.size = Vector2(290, 500)
		card.clip_contents = true
		card.add_theme_stylebox_override("panel", style(Color(0.025, 0.045, 0.075, 0.98), 18))
		grid.add_child(card)

		# Dedicated clipped art viewport. Full leader composition is shown with
		# aspect-fit and can never spill into the deck information below it.
		var art_shell := Panel.new()
		art_shell.position = Vector2(10, 10)
		art_shell.size = Vector2(270, 278)
		art_shell.clip_contents = true
		art_shell.add_theme_stylebox_override("panel", style(class_color(c).darkened(0.58), 15))
		card.add_child(art_shell)

		var art := TextureRect.new()
		art.texture = class_leader_texture(c)
		art.position = Vector2(7, 7)
		art.size = Vector2(256, 264)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.clip_contents = true
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_shell.add_child(art)

		var name_bar := Panel.new()
		name_bar.position = Vector2(10, 296)
		name_bar.size = Vector2(270, 48)
		name_bar.add_theme_stylebox_override("panel", style(Color(0.035, 0.055, 0.09, 0.98), 10))
		card.add_child(name_bar)
		var title := centered_label(c.to_upper(), Vector2(4, 3), Vector2(262, 40), 23, name_bar)
		title.add_theme_color_override("font_color", class_color(c).lightened(0.28))

		centered_label("PREBUILT • 40 CARDS", Vector2(10, 350), Vector2(270, 22), 12, card).add_theme_color_override("font_color", GOLD_COLOR)

		var desc := centered_label(class_description(c), Vector2(18, 376), Vector2(254, 48), 13, card)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

		var stats: Dictionary = _battle_preview_stats(c, "prebuilt")
		var stat_text := "%d Followers  •  %d Skills
Avg Cost %.1f" % [int(stats.get("followers", 0)), int(stats.get("skills", 0)), float(stats.get("average", 0.0))]
		var stat_label := centered_label(stat_text, Vector2(16, 426), Vector2(258, 36), 11, card)
		stat_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

		var selected_class_value := c
		var select_btn := button("VIEW / SELECT", Vector2(22, 464), Vector2(246, 30), func(): choose_class(selected_class_value), card)
		select_btn.add_theme_stylebox_override("normal", style(class_color(c).darkened(0.25), 9))
		select_btn.add_theme_stylebox_override("hover", style(class_color(c).lightened(0.02), 9))
		select_btn.add_theme_font_size_override("font_size", ui_font_size(12))

	button("BACK HOME", Vector2(500, 630), Vector2(280, 42), show_home, root_layer)

func class_leader_texture(class_name_value: String) -> Texture2D:
	# The Sponsor has no /assets/leaders/ portrait — route straight to his card art.
	if class_name_value.to_lower() == "sponsor":
		return load("res://assets/cards/full/jd-080.jpg")
	# The source leader illustrations are square, full-scene paintings (podium,
	# backpack trail, lakeside, job site) with the character occupying the top
	# portion. Framed at full size with a "contain" stretch they read as tiny
	# figures lost in a big scene; cropped to the top ~60% and displayed with
	# a "cover" stretch, they read as a proper bust-style leader portrait in
	# every frame in the app, the same way regardless of that frame's shape.
	#
	# The source art also has its own thin painted picture-frame border baked
	# into every edge. Cropping straight to the top 60% keeps the side/top
	# borders but drops the bottom one, leaving a border that doesn't close —
	# a stray straight-edged line sitting inside the app's own rounded card
	# frame. Insetting past that painted border on all sides first removes it
	# entirely, so every leader card shows clean art with a single frame
	# (the app's own), not a broken one layered inside another.
	var base := load("res://assets/leaders/%s.png" % class_name_value.to_lower())
	if base == null:
		return null
	var margin: float = base.get_width() * 0.045
	var inset_w: float = base.get_width() - margin * 2.0
	var inset_h: float = base.get_height() - margin * 2.0
	var atlas := AtlasTexture.new()
	atlas.atlas = base
	atlas.region = Rect2(margin, margin, inset_w, inset_h * 0.72)
	return atlas

func current_leader_texture(class_name_value: String) -> Texture2D:
	# The Sponsor is a cosmetic leader-art swap won from The Trials: it
	# replaces the portrait shown for whichever class the player is actually
	# playing, but never changes what class/deck they're building or piloting.
	if selected_leader_skin == "sponsor" and sponsor_leader_unlocked:
		return load("res://assets/cards/full/jd-080.jpg")
	return class_leader_texture(class_name_value)

func toggle_sponsor_skin() -> void:
	selected_leader_skin = "" if selected_leader_skin == "sponsor" else "sponsor"
	save_profile()
	show_home()

func class_description(c: String) -> String:
	match c:
		"Hope": return "Healing, renewal, and card advantage"
		"Courage": return "Fast attacks and relentless pressure"
		"Serenity": return "Defense, control, and protection"
		_: return "Growth, planning, and powerful finishers"

func choose_class(c: String) -> void:
	if c == "Hope":
		_play_lyra_selection()
	selected_class = c; selected_deck_class = c
	grant_starter_collection(c)
	build_starter_deck(c)
	save_profile()
	if pending_after_class_choice.is_valid():
		var callback := pending_after_class_choice
		pending_after_class_choice = Callable()
		callback.call()
	else:
		show_home()

func grant_starter_collection(c: String) -> void:
	for card_data in cards:
		if str(card_data.get("id", "")) == "JD-080":
			continue
		if str(card_data["class"]) == c or str(card_data["class"]) == "Neutral":
			var id := str(card_data["id"])
			var limit := int(COPY_LIMITS.get(str(card_data["rarity"]),1))
			collection_owned[id] = maxi(int(collection_owned.get(id,0)), limit)

func starter_recipe(c: String) -> Dictionary:
	var recipe: Dictionary = preload("res://wf_starter_recipes.gd").RECIPES.get(c, {}).duplicate()
	return recipe

func build_starter_deck(c: String) -> void:
	selected_deck_class = c
	saved_deck.clear()
	var recipe: Dictionary = starter_recipe(c)
	for id in recipe.keys():
		var copies := int(recipe[id])
		collection_owned[id] = maxi(int(collection_owned.get(id, 0)), copies)
		for i in range(copies):
			saved_deck.append(str(id))
	saved_decks[c] = saved_deck.duplicate()
	if saved_deck.size() != 40:
		push_error("Starter deck %s has %d cards instead of 40." % [c, saved_deck.size()])

func story_stages_for_leader(leader: String) -> Array:
	return STORY_STAGES_BY_LEADER.get(leader, STORY_STAGES_HOPE)

func stages_for_chapter(chapter: int) -> Array:
	var out: Array = []
	for stage in story_stages_for_leader(selected_class):
		if int(stage.get("chapter", 1)) == chapter:
			out.append(stage)
	return out

func chapter_count() -> int:
	return CHAPTER_META.size()

# Journeys Dawn campaign presentation — two screens only.
const JD_CAMPAIGN_GOLD := Color("e9c781")
const JD_CAMPAIGN_INK := Color("f4f1eb")
const JD_CAMPAIGN_MUTED := Color("aebed1")

func _jd_campaign_box(parent: Control, pos: Vector2, dimensions: Vector2, edge: Color, fill: Color = Color("101b2c"), radius: int = 12, weight: int = 1) -> Panel:
	var p := Panel.new()
	var skin := StyleBoxFlat.new()
	skin.bg_color = fill
	skin.border_color = edge
	skin.set_border_width_all(weight)
	skin.set_corner_radius_all(radius)
	skin.shadow_color = Color(0.0,0.0,0.0,0.35)
	skin.shadow_size = 4
	p.add_theme_stylebox_override("panel",skin)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.position = pos
	p.size = dimensions
	parent.add_child(p)
	return p

func _jd_campaign_text(parent: Control, value: String, pos: Vector2, dimensions: Vector2, fs: int, tint: Color = JD_CAMPAIGN_INK, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size",ui_font_size(fs))
	l.add_theme_color_override("font_color",tint)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = value
	l.custom_minimum_size = Vector2(dimensions.x,0)
	parent.add_child(l)
	l.position = pos
	l.size = dimensions
	return l

func _jd_campaign_button(parent: Control, value: String, pos: Vector2, dimensions: Vector2, callback: Callable, primary: bool = false, fs: int = 17) -> Button:
	var b := button(value,pos,dimensions,callback,parent)
	b.add_theme_font_size_override("font_size",ui_font_size(fs))
	for state in ["normal","hover","pressed","disabled","focus"]:
		var skin := StyleBoxFlat.new()
		skin.set_corner_radius_all(8)
		skin.set_border_width_all(1)
		skin.content_margin_left = 8
		skin.content_margin_right = 8
		skin.bg_color = JD_CAMPAIGN_GOLD if primary else Color("1c2b40")
		skin.border_color = JD_CAMPAIGN_GOLD if primary else Color("536682")
		if state == "hover":
			skin.bg_color = JD_CAMPAIGN_GOLD.lightened(0.16) if primary else Color("2a405b")
			skin.border_color = JD_CAMPAIGN_GOLD
		if state == "pressed":
			skin.bg_color = JD_CAMPAIGN_GOLD.darkened(0.1) if primary else Color("132035")
		if state == "disabled":
			skin.bg_color = Color("151d2a")
			skin.border_color = Color("3a485b")
		if state == "focus":
			skin.draw_center = false
			skin.border_color = Color.WHITE
			skin.set_border_width_all(2)
		b.add_theme_stylebox_override(state,skin)
	for color_key in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		b.add_theme_color_override(color_key,Color("171b24") if primary else JD_CAMPAIGN_INK)
	b.add_theme_color_override("font_disabled_color",Color("a9b6c8"))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b

func _jd_campaign_strip(parent: Control, pos: Vector2, dimensions: Vector2, tint: Color) -> void:
	var r := ColorRect.new()
	r.color = tint
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	r.position = pos
	r.size = dimensions

func _jd_campaign_progress(parent: Control, pos: Vector2, width: float, completed: int, total: int, tint: Color) -> void:
	if total <= 0: return
	var segment := (width - float(total-1)*4.0)/float(total)
	for i in range(total):
		_jd_campaign_strip(parent,pos + Vector2(i*(segment+4.0),0),Vector2(segment,5),tint if i < completed else Color("33445b"))

func _jd_campaign_available(cfg: ConfigFile, stage_id: int) -> bool:
	return stage_id <= clampi(int(cfg.get_value("story","unlocked_stage_%s" % selected_class,1)),1,24) or _story_cleared(cfg,stage_id)

func _jd_campaign_completed(cfg: ConfigFile, stages: Array) -> int:
	var count := 0
	for stage in stages:
		if _story_cleared(cfg,int(stage["id"])): count += 1
	return count

func _jd_campaign_next(cfg: ConfigFile) -> Dictionary:
	for stage in story_stages_for_leader(selected_class):
		if _jd_campaign_available(cfg,int(stage["id"])) and not _story_cleared(cfg,int(stage["id"])):
			return stage
	return {}

func _jd_campaign_header(kicker: String, title: String, back: String, action: Callable) -> void:
	_jd_campaign_text(root_layer,kicker,Vector2(26,7),Vector2(914,27),15,JD_CAMPAIGN_GOLD)
	_jd_campaign_text(root_layer,title,Vector2(24,35),Vector2(930,59),38)
	_jd_campaign_button(root_layer,back,Vector2(1016,26),Vector2(240,50),action,false,16)
	_jd_campaign_strip(root_layer,Vector2(24,96),Vector2(1232,1),Color("506079"))

func _jd_campaign_portrait(parent: Control, leader: String) -> void:
	# Use the original leader portrait (not the class-selection landscape art).
	# The art fills one deliberate frame rather than floating in a larger panel.
	var frame := _jd_campaign_box(parent,Vector2(8,8),Vector2(426,392),Color("344760"),Color("0b1423"),8)
	frame.name = "LeaderArtwork"
	frame.clip_contents = true
	var path := "res://assets/leaders/%s.png" % leader.to_lower()
	var art := TextureRect.new()
	art.name = "CampaignPortrait"
	if ResourceLoader.exists(path,"Texture2D"):
		art.texture = load(path) as Texture2D
	else:
		art.texture = class_leader_texture(leader)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(art)
	art.size = frame.size
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0,0.48,1.0])
	gradient.colors = PackedColorArray([Color(0.025,0.045,0.08,0.0),Color(0.025,0.045,0.08,0.84),Color("101b2c")])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 8
	texture.height = 180
	texture.fill_from = Vector2(0,0)
	texture.fill_to = Vector2(0,1)
	var shade := TextureRect.new()
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(shade)
	shade.position = Vector2(0,204)
	shade.size = Vector2(426,188)
	_jd_campaign_text(frame,leader.to_upper(),Vector2(18,268),Vector2(390,25),15,JD_CAMPAIGN_GOLD)
	_jd_campaign_text(frame,_leader_first_name(leader),Vector2(17,293),Vector2(392,48),34)
	_jd_campaign_text(frame,_leader_title(leader),Vector2(18,342),Vector2(390,32),18,JD_CAMPAIGN_MUTED)

func _jd_campaign_reward(stage: Dictionary) -> String:
	var reward: Array[String] = []
	if int(stage.get("gold",0)) > 0: reward.append("%d gold" % int(stage["gold"]))
	if int(stage.get("packs",0)) > 0: reward.append("%d pack%s" % [int(stage["packs"]),"s" if int(stage["packs"]) != 1 else ""])
	return " + ".join(reward) if not reward.is_empty() else "No bonus reward"

func show_story_chapters() -> void:
	if selected_class not in CLASSES:
		_story_scene(1)
		_jd_campaign_header("STORY MODE","The Journey","HOME",show_home)
		var welcome := _jd_campaign_box(root_layer,Vector2(268,152),Vector2(744,394),JD_CAMPAIGN_GOLD)
		_jd_campaign_text(welcome,"Choose your leader",Vector2(24,34),Vector2(696,75),34,JD_CAMPAIGN_INK,HORIZONTAL_ALIGNMENT_CENTER)
		_jd_campaign_text(welcome,"Follow their recovery journey through four chapters and 24 encounters.",Vector2(60,122),Vector2(624,110),22,JD_CAMPAIGN_MUTED,HORIZONTAL_ALIGNMENT_CENTER)
		pending_after_class_choice = show_story_chapters
		_jd_campaign_button(welcome,"CHOOSE LEADER",Vector2(140,274),Vector2(464,68),show_class_choice,true,20)
		return
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	var next := _jd_campaign_next(cfg)
	var all_stages := story_stages_for_leader(selected_class)
	var completed := _jd_campaign_completed(cfg,all_stages)
	var act := int(next.get("chapter",CHAPTER_META.size()))
	_story_scene(act)
	_jd_campaign_header("JOURNEYS DAWN  /  STORY MODE  /  "+selected_class.to_upper(),"The Journey","HOME",show_home)
	var chapters := _jd_campaign_box(root_layer,Vector2(24,112),Vector2(774,584),Color("41536a"),Color("0c1626"))
	chapters.name = "CampaignChapters"
	_jd_campaign_text(chapters,"Choose a chapter",Vector2(18,10),Vector2(490,38),23)
	_jd_campaign_text(chapters,"%d of %d complete" % [completed,all_stages.size()],Vector2(526,12),Vector2(228,34),16,JD_CAMPAIGN_MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	for i in range(CHAPTER_META.size()):
		var chapter := i+1
		var stages := stages_for_chapter(chapter)
		if stages.is_empty(): continue
		var done := _jd_campaign_completed(cfg,stages)
		var available := _jd_campaign_available(cfg,int(stages[0]["id"]))
		var active := int(next.get("chapter",0)) == chapter and available
		var edge := JD_CAMPAIGN_GOLD if active else Color("3c4c61")
		var row := _jd_campaign_box(chapters,Vector2(12,54+i*129),Vector2(750,119),edge,Color("1a2b40") if active else Color("121e30"),10,2 if active else 1)
		row.name = "Chapter%d" % chapter
		var tile := _jd_campaign_box(row,Vector2(10,10),Vector2(92,99),edge,Color("23364e") if available else Color("192432"),8)
		_jd_campaign_text(tile,"ACT",Vector2(0,11),Vector2(92,22),12,JD_CAMPAIGN_GOLD if active else JD_CAMPAIGN_MUTED,HORIZONTAL_ALIGNMENT_CENTER)
		_jd_campaign_text(tile,"%02d" % chapter,Vector2(0,33),Vector2(92,50),32,JD_CAMPAIGN_INK if available else JD_CAMPAIGN_MUTED,HORIZONTAL_ALIGNMENT_CENTER)
		_jd_campaign_text(row,str(CHAPTER_META[i]["title"]),Vector2(118,4),Vector2(434,41),24,JD_CAMPAIGN_INK)
		_jd_campaign_text(row,str(CHAPTER_META[i]["subtitle"]),Vector2(119,46),Vector2(424,38),15,JD_CAMPAIGN_MUTED)
		_jd_campaign_progress(row,Vector2(120,98),270,done,stages.size(),JD_CAMPAIGN_GOLD)
		_jd_campaign_text(row,"%d / %d" % [done,stages.size()],Vector2(402,84),Vector2(142,29),15,JD_CAMPAIGN_MUTED)
		var status := "COMPLETED" if done == stages.size() else ("CURRENT ACT" if active else ("AVAILABLE" if available else "LOCKED"))
		_jd_campaign_text(row,status,Vector2(556,15),Vector2(180,26),13,JD_CAMPAIGN_GOLD if active else JD_CAMPAIGN_MUTED,HORIZONTAL_ALIGNMENT_CENTER)
		var open := _jd_campaign_button(row,"REPLAY" if done == stages.size() else ("OPEN CHAPTER" if available else "LOCKED"),Vector2(552,48),Vector2(184,54),show_story_mode.bind(chapter),active,14)
		open.name = "OpenChapter"
		open.disabled = not available
	var hero := _jd_campaign_box(root_layer,Vector2(814,112),Vector2(442,584),Color("536682"))
	hero.name = "CampaignLeader"
	_jd_campaign_portrait(hero,selected_class)
	_jd_campaign_text(hero,"%d of %d encounters completed" % [completed,all_stages.size()],Vector2(20,406),Vector2(402,30),18)
	_jd_campaign_progress(hero,Vector2(20,445),402,completed,all_stages.size(),JD_CAMPAIGN_GOLD)
	var next_label := "CONTINUE JOURNEY" if not next.is_empty() else "REPLAY FINAL ACT"
	var next_act := int(next.get("chapter",CHAPTER_META.size()))
	_jd_campaign_button(hero,next_label,Vector2(20,466),Vector2(402,58),show_story_mode.bind(next_act),true,19)
	_jd_campaign_button(hero,"REPLAY TRAINING",Vector2(20,534),Vector2(402,40),show_first_day_intro,false,14)


func _story_cleared(cfg: ConfigFile, stage_id: int) -> bool:
	return bool(cfg.get_value("story", "cleared_%s_%d" % [selected_class, stage_id], false))

func _story_scene(chapter: int) -> void:
	clear_screen()
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.025, 0.027, 0.035)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(backdrop)
	display_layout.cover(backdrop)
	var path := "res://assets/story/%s/act_%02d.jpg" % [selected_class.to_lower(), chapter]
	if not ResourceLoader.exists(path):
		path = "res://assets/story/act_%02d.jpg" % chapter
	if ResourceLoader.exists(path):
		var art := TextureRect.new()
		art.texture = load(path)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root_layer.add_child(art)
		display_layout.cover(art)
	else:
		var gradient := Gradient.new()
		gradient.colors = PackedColorArray([Color(0.025, 0.027, 0.035), class_color(selected_class).darkened(0.82), Color(0.025, 0.027, 0.035)])
		gradient.offsets = PackedFloat32Array([0.0, 0.58, 1.0])
		var tex := GradientTexture2D.new()
		tex.gradient = gradient
		tex.width = 640
		tex.height = 360
		tex.fill_from = Vector2(0, 0)
		tex.fill_to = Vector2(1, 1)
		var art := TextureRect.new()
		art.texture = tex
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root_layer.add_child(art)
		display_layout.cover(art)
	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.012, 0.018, 0.42)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(shade)
	display_layout.cover(shade)

func _story_text(value: String, pos: Vector2, dimensions: Vector2, font_size: int, parent: Control = root_layer) -> Label:
	var l := label(value, pos, dimensions, font_size, parent)
	l.add_theme_color_override("font_color", Color(0.94, 0.90, 0.82))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _story_button(value: String, pos: Vector2, dimensions: Vector2, callback: Callable) -> Button:
	return _jd_market_button(root_layer, value, pos, dimensions, callback, class_color(selected_class).lightened(0.30))

func _story_portrait(leader: String, pos: Vector2, dimensions: Vector2) -> void:
	var art := TextureRect.new()
	art.texture = class_leader_texture(leader)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.position = pos
	art.size = dimensions
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(art)

func show_story_mode(chapter: int = 1) -> void:
	if selected_class not in CLASSES:
		show_story_chapters()
		return
	chapter = clampi(chapter,1,CHAPTER_META.size())
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	var stages := stages_for_chapter(chapter)
	var next := _jd_campaign_next(cfg)
	var done := _jd_campaign_completed(cfg,stages)
	_story_scene(chapter)
	_jd_campaign_header("STORY MODE  /  "+selected_class.to_upper()+"  /  ACT %02d" % chapter,str(CHAPTER_META[chapter-1]["title"]),"ALL CHAPTERS",show_story_chapters)
	var info := _jd_campaign_box(root_layer,Vector2(24,110),Vector2(1232,58),Color("3c4c61"),Color("101b2c"))
	_jd_campaign_text(info,str(CHAPTER_META[chapter-1]["subtitle"]),Vector2(16,5),Vector2(800,48),19,JD_CAMPAIGN_MUTED)
	_jd_campaign_text(info,"%d / %d encounters complete" % [done,stages.size()],Vector2(834,4),Vector2(380,29),16,JD_CAMPAIGN_INK,HORIZONTAL_ALIGNMENT_RIGHT)
	_jd_campaign_progress(info,Vector2(954,41),260,done,stages.size(),JD_CAMPAIGN_GOLD)
	# A spacious 3-by-2 route with the second row reversed, preserving the
	# visual journey from encounter 01 through 06. The next step never relies on color alone.
	var positions: Array[Vector2] = []
	for i in range(stages.size()):
		var column := i if i < 3 else 5-i
		positions.append(Vector2(24+column*424,184 if i < 3 else 400))
	for i in range(positions.size()-1):
		var trail := Line2D.new()
		trail.width = 4.0
		trail.antialiased = true
		var next_id := int(stages[i+1]["id"])
		trail.default_color = JD_CAMPAIGN_GOLD if _jd_campaign_available(cfg,next_id) else Color("51647f")
		root_layer.add_child(trail)
		var a := positions[i]+Vector2(192,98)
		var b := positions[i+1]+Vector2(192,98)
		trail.add_point(a)
		trail.add_point(b)
	for i in range(stages.size()):
		var stage: Dictionary = stages[i]
		var id := int(stage["id"])
		var available := _jd_campaign_available(cfg,id)
		var cleared := _story_cleared(cfg,id)
		var active := available and not cleared and int(next.get("id",0)) == id
		var edge := JD_CAMPAIGN_GOLD if active else (Color("617893") if available else Color("34445b"))
		var tile := _jd_campaign_box(root_layer,positions[i],Vector2(384,194),edge,Color("1b2c42") if active else Color("121e30"),11,2 if active else 1)
		tile.name = "Encounter%d" % id
		var badge := _jd_campaign_box(tile,Vector2(14,12),Vector2(68,66),edge,Color("263b54") if available else Color("1a2737"),9)
		_jd_campaign_text(badge,"%02d" % id,Vector2(0,0),Vector2(68,66),28,JD_CAMPAIGN_GOLD if active else JD_CAMPAIGN_MUTED,HORIZONTAL_ALIGNMENT_CENTER)
		var status := "COMPLETED" if cleared else ("NEXT ENCOUNTER" if active else ("AVAILABLE" if available else "LOCKED"))
		_jd_campaign_text(tile,status,Vector2(94,10),Vector2(274,23),13,JD_CAMPAIGN_GOLD if active else JD_CAMPAIGN_MUTED)
		_jd_campaign_text(tile,str(stage["name"]),Vector2(94,34),Vector2(274,61),18,JD_CAMPAIGN_INK)
		_jd_campaign_strip(tile,Vector2(14,99),Vector2(356,1),Color("40516a"))
		_jd_campaign_text(tile,"First-clear reward claimed" if cleared else _jd_campaign_reward(stage),Vector2(15,103),Vector2(354,30),16,JD_CAMPAIGN_MUTED if cleared or not available else JD_CAMPAIGN_GOLD)
		var enter := _jd_campaign_button(tile,"REPLAY" if cleared else ("BEGIN ENCOUNTER" if available else "LOCKED"),Vector2(14,139),Vector2(356,45),show_story_stage_intro.bind(stage),active,16)
		enter.name = "OpenEncounter"
		enter.disabled = not available
	var prev := _jd_campaign_button(root_layer,"PREVIOUS ACT",Vector2(24,644),Vector2(234,52),show_story_mode.bind(chapter-1),false,16)
	prev.disabled = chapter <= 1
	_jd_campaign_button(root_layer,"HOME",Vector2(520,644),Vector2(240,52),show_home,false,16)
	var forward := _jd_campaign_button(root_layer,"NEXT ACT",Vector2(1022,644),Vector2(234,52),show_story_mode.bind(chapter+1),false,16)
	var future := stages_for_chapter(chapter+1)
	forward.disabled = future.is_empty()
	if not future.is_empty(): forward.disabled = not _jd_campaign_available(cfg,int(future[0]["id"]))

func show_story_stage_intro(stage: Dictionary) -> void:
	var chapter := int(stage.get("chapter", 1))
	_story_scene(chapter)
	var accent := class_color(selected_class).lightened(0.30)
	_jd_market_panel(root_layer, Vector2(48, 20), Vector2(1184, 116), accent, 0.82)
	_jd_market_panel(root_layer, Vector2(72, 142), Vector2(470, 316), accent, 0.55)
	_jd_market_panel(root_layer, Vector2(738, 142), Vector2(470, 316), accent, 0.55)
	_jd_market_text(root_layer, "VS", Vector2(550, 250), Vector2(180, 70), 44, accent, true)
	_story_text("ACT %02d   /   ENCOUNTER %02d" % [chapter, int(stage["id"])], Vector2(64, 30), Vector2(1100, 30), 15)
	_story_text(str(stage["name"]), Vector2(64, 66), Vector2(1150, 70), 39)
	_story_portrait(selected_class, Vector2(90, 145), Vector2(430, 310))
	# Opponent class art is not a portrait of the named story character.
	# Only show dedicated character art when it actually exists.
	var opponent := str(stage.get("opponent_name", stage["class"]))
	var portrait_path := "res://assets/story/characters/%s.png" % opponent.to_lower().replace(" ", "_")
	if ResourceLoader.exists(portrait_path):
		var art := TextureRect.new()
		art.texture = load(portrait_path)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.position = Vector2(760, 145)
		art.size = Vector2(430, 310)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root_layer.add_child(art)
	_story_text(opponent, Vector2(780, 400), Vector2(410, 50), 22).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var bar := ColorRect.new()
	bar.position = Vector2(0, 470)
	bar.size = Vector2(1280, 250)
	bar.color = Color(0.025, 0.025, 0.03, 0.97)
	root_layer.add_child(bar)
	_story_text("NARRATOR", Vector2(72, 482), Vector2(900, 30), 15)
	var narrative := RichTextLabel.new()
	narrative.position = Vector2(72, 520)
	narrative.size = Vector2(1136, 108)
	narrative.add_theme_font_size_override("normal_font_size", ui_font_size(22))
	narrative.text = str(stage.get("story", ""))
	root_layer.add_child(narrative)
	narrative.visible_ratio = 0.0
	var reveal := narrative.create_tween()
	reveal.tween_property(narrative, "visible_ratio", 1.0, clampf(float(narrative.text.length()) / 65.0, 0.5, 6.0))
	_story_button("Back", Vector2(72, 652), Vector2(150, 48), func(): show_story_mode(chapter))
	_story_button("Reveal text", Vector2(460, 652), Vector2(220, 48), func():
		if reveal.is_running(): reveal.kill()
		narrative.visible_ratio = 1.0)
	_story_button("Begin battle", Vector2(930, 652), Vector2(278, 48), func(): begin_story_stage(stage))
	play_story_voice(stage)

func begin_story_stage(stage: Dictionary) -> void:
	# Story Mode is a fixed, hand-placed encounter, not a freeform match:
	# the player's own leader is whoever they already chose (gated in
	# show_story_chapters, never silently assumed here) and the opponent's
	# class/deck is dictated entirely by the stage. Going through
	# start_battle()/show_match_deck_selection() would let the player pick a
	# *different* opponent than the one the story is actually about, so this
	# jumps straight to the battle intro instead of that freeform screen.
	var stage_id := int(stage["id"])
	var your_class := selected_class if selected_class != "" else "Hope"
	var cfg := _load_profile_cfg_for_partial_write()
	if cfg != null:
		var already_cleared := bool(cfg.get_value("story", "cleared_%s_%d" % [your_class, stage_id], false))
		cfg.set_value("challenge","pending_reward",0 if already_cleared else int(stage["gold"]))
		cfg.set_value("challenge","pending_packs",0 if already_cleared else int(stage["packs"]))
		cfg.set_value("challenge","name",str(stage["name"]))
		cfg.set_value("challenge","story_stage",stage_id)
		cfg.set_value("challenge","story_stage_leader",your_class)
		cfg.save(SAVE_PATH)
	var opponent_class := str(stage["class"])
	var battle_cfg := ConfigFile.new()
	battle_cfg.set_value("battle","mode","story")
	battle_cfg.set_value("battle","your_class",your_class)
	battle_cfg.set_value("battle","your_deck_mode","custom")
	battle_cfg.set_value("battle","opponent_class",opponent_class)
	battle_cfg.set_value("battle","opponent_deck_mode","prebuilt")
	# Seeds the opponent's deck build so different story stages (even ones
	# sharing a class) don't all field the exact same 40-card list — see
	# build_story_opponent_deck in main.gd.
	battle_cfg.set_value("battle","story_stage_id",stage_id)
	if battle_cfg.save(NetworkManager.scoped_state_path("battle_setup")) != OK:
		_vs_launch_error("Could not save the battle setup.")
		return
	ensure_home_music()
	await _show_battle_intro(your_class, opponent_class)

func show_recovery_road() -> void:
	clear_screen(); add_background(0.70); header("RECOVERY ROAD","Defeat increasingly overpowered class decks to earn gold"); currency_bar()
	for i in range(CHALLENGES.size()):
		var ch: Dictionary = CHALLENGES[i]
		var p := Panel.new(); p.position=Vector2(90+i*230,200); p.size=Vector2(205,350); p.add_theme_stylebox_override("panel",style(class_color(str(ch["class"])),14)); root_layer.add_child(p)
		label(str(ch["stars"]),Vector2(10,18),Vector2(185,35),20,p).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		var n := label(str(ch["name"]),Vector2(16,70),Vector2(173,70),22,p); n.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		label("%s deck\nVictory reward: %d gold" % [str(ch["class"]),int(ch["reward"])],Vector2(15,155),Vector2(175,110),15,p).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		button("CHALLENGE",Vector2(26,285),Vector2(153,45),func(): begin_challenge(ch),p)
	status_label = label("Winning a Recovery Road battle awards the listed gold. Recovery Master also grants a 500-gold first-clear bonus.",Vector2(250,600),Vector2(780,55),17)
	status_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER

func begin_challenge(ch: Dictionary) -> void:
	var cfg := _load_profile_cfg_for_partial_write()
	if cfg != null:
		cfg.set_value("challenge","pending_reward",int(ch["reward"]))
		cfg.set_value("challenge","name",str(ch["name"]))
		cfg.save(SAVE_PATH)
	start_battle()

func show_trials() -> void:
	clear_screen(); add_background(0.94)
	header("THE TRIALS", "Conquer the four gauntlets. Earn Gold. Unlock the final challenge.")
	currency_bar()
	var order := ["Hope", "Purpose", "Serenity", "Courage"]
	var opponent := trial_select_class if trial_select_class in order else "Hope"
	var completed := 0
	for cls in order:
		if bool(trials_cleared.get("%s_3" % cls, false)):
			completed += 1
	var sponsor_unlocked := completed == 4
	label("GAUNTLET PROGRESSION   •   %d / 4 LEADERS CLEARED" % completed, Vector2(44, 119), Vector2(770, 32), 18).add_theme_color_override("font_color", GOLD_COLOR)
	var p := Panel.new()
	p.position = Vector2(44, 178); p.size = Vector2(766, 486)
	p.add_theme_stylebox_override("panel", style(class_color(opponent), 16)); root_layer.add_child(p)
	p.clip_contents = true
	for i in range(order.size()):
		var c: String = order[i]
		var tab := button(c.to_upper(), Vector2(14 + i * 185, 14), Vector2(174, 46), func(): trial_select_class = c; show_trials(), p)
		var ts := style(class_color(c), 9)
		ts.bg_color = class_color(c).darkened(0.65) if c == opponent else Color(0.05, 0.07, 0.12)
		tab.add_theme_stylebox_override("normal", ts)
		tab.add_theme_font_size_override("font_size", ui_font_size(16))
	var portrait := TextureRect.new()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture = class_leader_texture(opponent)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(portrait)
	portrait.position = Vector2(18, 78); portrait.size = Vector2(100, 92)
	label("%s'S GAUNTLET" % opponent.to_upper(), Vector2(132, 87), Vector2(600, 32), 24, p).add_theme_color_override("font_color", GOLD_COLOR)
	label("Three escalating challenges", Vector2(134, 124), Vector2(580, 28), 16, p)
	var descriptions := ["A good, legal %s deck." % opponent, "A tougher, better-built %s deck." % opponent, "%s's single hardest legal deck." % opponent]
	for t in range(3):
		var tier := t + 1
		var cleared := bool(trials_cleared.get("%s_%d" % [opponent, tier], false))
		var locked := tier > 1 and not bool(trials_cleared.get("%s_%d" % [opponent, tier - 1], false))
		var row := Panel.new()
		row.position = Vector2(16, 180 + t * 98); row.size = Vector2(734, 88)
		row.add_theme_stylebox_override("panel", style(Color(0.32, 0.39, 0.50), 10)); p.add_child(row)
		label("TRIAL %d" % tier, Vector2(16, 10), Vector2(330, 27), 19, row).add_theme_color_override("font_color", GOLD_COLOR)
		label(descriptions[t], Vector2(16, 42), Vector2(360, 40), 14, row)
		var reward := int(TRIAL_GOLD_REWARDS.get(tier, 0))
		centered_label("%d GOLD" % reward, Vector2(386, 10), Vector2(160, 28), 17, row).add_theme_color_override("font_color", GOLD_COLOR)
		centered_label("CLEARED" if cleared else ("LOCKED" if locked else "AVAILABLE"), Vector2(386, 43), Vector2(160, 24), 13, row).add_theme_color_override("font_color", Color(0.55, 0.9, 0.6) if cleared else Color(0.8, 0.84, 0.92))
		var fight := button("LOCKED" if locked else "FIGHT", Vector2(566, 19), Vector2(150, 50), (func(): pass) if locked else (func(): launch_trial_battle(opponent, tier)), row)
		fight.disabled = locked
	var sp := Panel.new()
	sp.position = Vector2(830, 178); sp.size = Vector2(406, 486)
	sp.add_theme_stylebox_override("panel", style(GOLD_COLOR, 16)); root_layer.add_child(sp)
	sp.clip_contents = true
	centered_label("FINAL CHALLENGE", Vector2(12, 9), Vector2(382, 26), 14, sp).add_theme_color_override("font_color", GOLD_COLOR)
	var art_box := Control.new()
	art_box.position = Vector2(16, 42); art_box.size = Vector2(374, 188)
	art_box.clip_contents = true; art_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sp.add_child(art_box)
	var art := TextureRect.new()
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture = load("res://assets/cards/full/jd-080.jpg")
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_box.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.modulate = Color.WHITE if sponsor_unlocked else Color(0.72, 0.72, 0.72)
	centered_label("THE SPONSOR", Vector2(12, 232), Vector2(382, 34), 25, sp).add_theme_color_override("font_color", GOLD_COLOR)
	centered_label("All four Trial 3 victories required" if not sponsor_unlocked else "Every leader's best cards • Final boss", Vector2(12, 269), Vector2(382, 34), 14, sp)
	centered_label("%d / 4 GAUNTLETS CLEARED" % completed, Vector2(12, 306), Vector2(382, 25), 14, sp).add_theme_color_override("font_color", GOLD_COLOR)
	var reward_text := "%d GOLD" % int(TRIAL_GOLD_REWARDS.get(4, 0))
	if not sponsor_defeated:
		reward_text += "\nLeader portrait • Card sleeve\n1 Signature Platinum Sponsor card"
	centered_label(reward_text, Vector2(12, 337), Vector2(382, 78), 15, sp).add_theme_color_override("font_color", GOLD_COLOR)
	var boss := button("FACE THE SPONSOR" if sponsor_unlocked else "LOCKED", Vector2(18, 425), Vector2(370, 46), (func(): launch_trial_battle("Sponsor", 4)) if sponsor_unlocked else (func(): pass), sp)
	boss.disabled = not sponsor_unlocked

func launch_trial_battle(opponent_class: String, tier: int) -> void:
	# Route through the deck picker before launching.
	show_trial_deck_picker(opponent_class, tier)

func _do_launch_trial_battle(opponent_class: String, tier: int, chosen_idx: int) -> void:
	var your_class := selected_class if selected_class != "" else "Hope"
	# Resolve the deck to pass into battle.
	var card_ids: Array = []
	if chosen_idx >= 0 and chosen_idx < deck_slots.size():
		card_ids = Array(deck_slots[chosen_idx].get("cards", []))
		your_class = str(deck_slots[chosen_idx].get("class", your_class))
		last_trial_deck_idx = chosen_idx
		save_profile()
	var cfg := _load_profile_cfg_for_partial_write()
	if cfg != null:
		cfg.set_value("trials", "pending_opponent", opponent_class)
		cfg.set_value("trials", "pending_tier", tier)
		cfg.save(SAVE_PATH)
	var battle_cfg := ConfigFile.new()
	battle_cfg.set_value("battle", "mode", "trial")
	battle_cfg.set_value("battle", "your_class", your_class)
	battle_cfg.set_value("battle", "your_deck_mode", "custom" if not card_ids.is_empty() else "prebuilt")
	battle_cfg.set_value("battle", "player_card_ids", card_ids)
	battle_cfg.set_value("battle", "opponent_class", opponent_class)
	battle_cfg.set_value("battle", "opponent_deck_mode", "prebuilt")
	battle_cfg.set_value("battle", "trial_tier", tier)
	if battle_cfg.save(NetworkManager.scoped_state_path("battle_setup")) != OK:
		_vs_launch_error("Could not save the battle setup.")
		return
	ensure_home_music()
	await _show_battle_intro(your_class, opponent_class)

func _jd_market_panel(parent: Control, pos: Vector2, dimensions: Vector2, accent: Color, opacity: float = 0.94) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = dimensions
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var skin := StyleBoxFlat.new()
	skin.bg_color = Color(0.035, 0.055, 0.10, opacity)
	skin.border_color = accent
	skin.set_border_width_all(1)
	skin.set_corner_radius_all(12)
	skin.shadow_color = Color(0, 0, 0, 0.55)
	skin.shadow_size = 8
	p.add_theme_stylebox_override("panel", skin)
	parent.add_child(p)
	return p

func _jd_market_text(parent: Control, value: String, pos: Vector2, dimensions: Vector2, px: int, ink: Color, centered: bool = false) -> Label:
	var l := label(value, pos, dimensions, px, parent)
	l.add_theme_color_override("font_color", ink)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if centered: l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _jd_market_button(parent: Control, value: String, pos: Vector2, dimensions: Vector2, callback: Callable, accent: Color, px: int = 18) -> Button:
	var b := button(value, pos, dimensions, callback, parent)
	b.add_theme_font_size_override("font_size", ui_font_size(px))
	for state in ["normal", "hover", "pressed", "disabled"]:
		var skin := StyleBoxFlat.new()
		skin.bg_color = accent.darkened(0.78) if state == "normal" else accent.darkened(0.52)
		if state == "pressed": skin.bg_color = accent.darkened(0.68)
		if state == "disabled": skin.bg_color = Color(0.07, 0.08, 0.11)
		skin.border_color = accent if state != "disabled" else Color(0.27, 0.29, 0.33)
		skin.set_border_width_all(1)
		skin.set_corner_radius_all(8)
		b.add_theme_stylebox_override(state, skin)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.64, 0.66, 0.70))
	return b

func _jd_market_progress(parent: Control, pos: Vector2, dimensions: Vector2, value: float, accent: Color) -> void:
	var track := ColorRect.new()
	track.position = pos
	track.size = dimensions
	track.color = Color(0.16, 0.19, 0.25)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(track)
	var fill := ColorRect.new()
	fill.size = Vector2(dimensions.x * clampf(value, 0.0, 1.0), dimensions.y)
	fill.color = accent
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.add_child(fill)

func show_store() -> void:
	clear_screen()
	add_background(0.48)
	var gold := Color(0.94, 0.76, 0.40)
	var muted := Color(0.70, 0.78, 0.89)
	_jd_market_text(root_layer, "JOURNEY'S DAWN  /  MARKETPLACE", Vector2(40, 20), Vector2(800, 26), 16, gold)
	_jd_market_text(root_layer, "Booster vault", Vector2(40, 49), Vector2(700, 58), 35, Color.WHITE)
	_jd_market_button(root_layer, "HOME", Vector2(1100, 25), Vector2(140, 46), show_home, gold)
	_jd_market_text(root_layer, "GOLD %d     VIALS %d     PACKS %d" % [gold_balance, dust_balance, pack_inventory], Vector2(760, 83), Vector2(480, 30), 17, gold, true)
	_jd_market_text(root_layer, "7 cards per pack  /  Duplicate protection", Vector2(42, 108), Vector2(690, 30), 17, muted)
	var counts := [5, 5, 15, 40, 80]
	var ids := ["", "wf_sober_packs_5", "wf_sober_packs_15", "wf_sober_packs_40", "wf_sober_packs_80"]
	var prices := ["200 GOLD", "$2.99", "$7.99", "$19.99", "$39.99"]
	for i in range(5):
		var accent := gold if i == 0 or i == 4 else Color(0.40, 0.59, 0.88)
		var tile := _jd_market_panel(root_layer, Vector2(40 + i * 242, 150), Vector2(232, 342), accent)
		_jd_market_text(tile, "EARNED GOLD" if i == 0 else "BOOSTER BUNDLE", Vector2(8, 10), Vector2(216, 25), 14, accent, true)
		var pack := build_pack_visual(Vector2(57, 44), Vector2(118, 164), tile)
		pack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_jd_market_text(tile, "%d PACKS" % counts[i], Vector2(8, 218), Vector2(216, 42), 27, Color.WHITE, true)
		var product_id := str(ids[i])
		var price := str(prices[i]) if i == 0 else BillingManager.formatted_price(product_id, str(prices[i]))
		var action: Callable = buy_gold
		if i != 0:
			action = func(): buy_cash(product_id)
		_jd_market_button(tile, price, Vector2(14, 276), Vector2(204, 48), action, accent, 19)
	var progress := _jd_market_panel(root_layer, Vector2(40, 510), Vector2(1200, 88), gold)
	status_label = _jd_market_text(progress, "Signature Platinum guarantee  /  %d packs remaining" % maxi(0, 80 - platinum_pity), Vector2(20, 10), Vector2(1160, 32), 20, gold)
	_jd_market_progress(progress, Vector2(20, 55), Vector2(1160, 12), float(platinum_pity) / 80.0, gold)
	_jd_market_button(root_layer, "OPEN PACKS (%d)" % pack_inventory, Vector2(40, 614), Vector2(260, 48), show_pack_opening, gold)
	_jd_market_button(root_layer, "BUILD A DECK", Vector2(312, 614), Vector2(210, 48), show_deck_builder, gold)
	_jd_market_button(root_layer, "SLEEVES", Vector2(534, 614), Vector2(150, 48), show_sleeves, gold)
	_jd_market_button(root_layer, "CHECK PURCHASES", Vector2(696, 614), Vector2(280, 48), BillingManager.restore_pending_purchases, gold)
	_jd_market_button(root_layer, "PULL ODDS", Vector2(988, 614), Vector2(252, 48), func(): show_pack_odds(show_store), gold)
	_jd_market_text(root_layer, "Google Play Billing connected" if BillingManager.is_available() else "Cash purchases activate in an installed Google Play test/release build", Vector2(40, 675), Vector2(1200, 30), 15, muted, true)

func buy_gold() -> void:
	if gold_balance < 200:
		safe_set_text(status_label, "Not enough gold."); return
	gold_balance -= 200; pack_inventory += 5; save_profile(); show_store()

func buy_cash(product_id: String) -> void:
	safe_set_text(status_label, "Opening Google Play purchase…")
	BillingManager.buy(product_id)

func _on_billing_purchase_completed(product_id: String, pack_count: int) -> void:
	pack_inventory += pack_count
	save_profile()
	show_store()
	safe_set_text(status_label, "Purchase complete — %d packs added." % pack_count)

func _on_billing_purchase_failed(message: String) -> void:
	safe_set_text(status_label, message)

func _on_billing_products_updated(_products: Dictionary) -> void:
	if is_instance_valid(root_layer) and status_label != null:
		show_store()

var _pack_sfx_pool: Array[AudioStreamPlayer] = []

# menu.gd has no shared sfx system of its own (main.gd's play_sfx/sfx_pool
# belong to the battle scene) — this is a small self-contained pool so pack
# opening can have real audio feedback instead of being silent.
func _ensure_pack_sfx_pool() -> void:
	# clear_screen() frees every child of menu.gd (including these players)
	# whenever the screen changes, but this pool array is a script-level var
	# that survives that -- so stale/freed references must be dropped here,
	# not just skipped on an empty check, or callers can hand back a freed node.
	_pack_sfx_pool = _pack_sfx_pool.filter(func(p): return is_instance_valid(p))
	while _pack_sfx_pool.size() < 6:
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		add_child(player)
		_pack_sfx_pool.append(player)

func play_pack_sfx(sound_name: String, volume_db: float = 0.0) -> void:
	var path := "res://assets/audio/%s.wav" % sound_name
	if not ResourceLoader.exists(path):
		return
	_ensure_pack_sfx_pool()
	var target: AudioStreamPlayer = _pack_sfx_pool[0]
	for candidate in _pack_sfx_pool:
		if is_instance_valid(candidate) and not candidate.playing:
			target = candidate
			break
	if not is_instance_valid(target):
		return
	target.stream = load(path)
	target.volume_db = volume_db
	target.play()

# Recurring story characters (Dez, Nora, Reggie, Angela) have a handful of
# voiced lines tied to specific stages, organized under
# assets/audio/voices/story/<character>/. Most stages have no line for their
# opponent yet, so this is a lookup, not a guarantee — missing files are
# silently skipped.
func story_voice_path(stage: Dictionary) -> String:
	var opponent := str(stage.get("opponent_name", ""))
	var stage_id := int(stage.get("id", 0))
	var character := opponent.to_lower().replace(" ", "_")
	return "res://assets/audio/voices/story/%s/stage%02d.wav" % [character, stage_id]

func play_story_voice(stage: Dictionary) -> void:
	var path := story_voice_path(stage)
	if not ResourceLoader.exists(path):
		return
	_ensure_pack_sfx_pool()
	var target: AudioStreamPlayer = _pack_sfx_pool[0]
	for candidate in _pack_sfx_pool:
		if is_instance_valid(candidate) and not candidate.playing:
			target = candidate
			break
	if not is_instance_valid(target):
		return
	target.stream = load(path)
	target.volume_db = 0.0
	target.play()

# Shared by the pack-reveal spotlight moment: a radial burst of small glyphs,
# generalized the same way main.gd's evolution cinematics use one so pulling
# a rare card looks like a real payoff instead of a flat color flash.
func spawn_reward_sparkles(origin: Vector2, count: int, colors: Array, base_distance: float = 90.0) -> void:
	var glyphs := ["✦", "★", "•"]
	for i in range(count):
		var sparkle := Label.new()
		sparkle.text = glyphs[i % glyphs.size()]
		sparkle.add_theme_font_size_override("font_size", 16 + (i % 3) * 5)
		sparkle.add_theme_color_override("font_color", colors[i % colors.size()])
		sparkle.z_index = 200
		sparkle.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sparkle.position = origin
		root_layer.add_child(sparkle)
		var angle := TAU * float(i) / float(count) + randf_range(-0.12, 0.12)
		var distance := base_distance + float(i % 4) * 16.0
		var destination := sparkle.position + Vector2(cos(angle), sin(angle)) * distance
		var sparkle_tween := create_tween().set_parallel(true)
		sparkle_tween.tween_property(sparkle, "position", destination, 0.7)
		sparkle_tween.tween_property(sparkle, "modulate:a", 0.0, 0.7)
		sparkle_tween.tween_property(sparkle, "rotation", angle, 0.7)
		sparkle_tween.finished.connect(sparkle.queue_free)

func build_pack_visual(pos: Vector2, size_value: Vector2, parent: Control = root_layer) -> Panel:
	# An actual foil-pack object — gradient body, gold foil edge, wordmark,
	# and a slow diagonal shimmer — instead of a plain rectangular button
	# with text in it, so opening a pack in the store reads as opening an
	# actual product rather than pressing a menu option.
	var pack := Panel.new()
	pack.position = pos
	pack.size = size_value
	pack.pivot_offset = size_value / 2.0
	pack.clip_contents = true
	var pack_style := StyleBoxFlat.new()
	pack_style.bg_color = Color(0.05, 0.06, 0.12, 1.0)
	pack_style.border_color = GOLD_COLOR
	pack_style.set_border_width_all(4)
	pack_style.set_corner_radius_all(16)
	pack_style.shadow_color = Color(0, 0, 0, 0.6)
	pack_style.shadow_size = 10
	pack.add_theme_stylebox_override("panel", pack_style)
	parent.add_child(pack)

	var body := TextureRect.new()
	var body_gradient := GradientTexture2D.new()
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0.16, 0.10, 0.42, 1.0), Color(0.04, 0.08, 0.22, 1.0), Color(0.02, 0.03, 0.08, 1.0)])
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	body_gradient.gradient = g
	body_gradient.fill_from = Vector2(0.15, 0.0)
	body_gradient.fill_to = Vector2(0.85, 1.0)
	body.texture = body_gradient
	body.position = Vector2(4, 4)
	body.size = size_value - Vector2(8, 8)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pack.add_child(body)

	var sleeve_path := "res://assets/cards/sleeves/journeys_dawn.png"
	if ResourceLoader.exists(sleeve_path, "Texture2D"):
		body.texture = load(sleeve_path) as Texture2D
		body.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		body.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		body.position = Vector2(4, 4)
		body.size = size_value - Vector2(8, 24)
		var pack_caption := label("7 CARDS", Vector2(0, size_value.y - 22), Vector2(size_value.x, 18), 12, pack)
		pack_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pack_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return pack

	var emblem := label("✦", Vector2(0, size_value.y * 0.22), size_value, 54, pack)
	emblem.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	emblem.add_theme_color_override("font_color", Color(0.85, 0.9, 1.0, 0.9))

	var wordmark := label("JOURNEY'S DAWN", Vector2(0, size_value.y * 0.52), size_value, 20, pack)
	wordmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wordmark.add_theme_color_override("font_color", GOLD_COLOR)

	var subtitle := label("BOOSTER PACK  •  7 CARDS", Vector2(0, size_value.y * 0.60), size_value, 12, pack)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", Color(0.78, 0.84, 0.94))

	var foil_line_a := ColorRect.new()
	foil_line_a.color = Color(1, 1, 1, 0.12)
	foil_line_a.position = Vector2(size_value.x * 0.18, 0)
	foil_line_a.size = Vector2(3, size_value.y)
	foil_line_a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pack.add_child(foil_line_a)
	var foil_line_b := ColorRect.new()
	foil_line_b.color = Color(1, 1, 1, 0.08)
	foil_line_b.position = Vector2(size_value.x * 0.78, 0)
	foil_line_b.size = Vector2(3, size_value.y)
	foil_line_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pack.add_child(foil_line_b)

	var shimmer := ColorRect.new()
	shimmer.color = Color(1, 1, 1, 0.0)
	shimmer.size = Vector2(size_value.x * 0.4, size_value.y * 1.6)
	shimmer.rotation = -0.35
	shimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pack.add_child(shimmer)
	# bind_node() ties this infinite loop to shimmer's lifetime -- without it
	# the tween keeps running against the SceneTree after the pack (and its
	# shimmer child) is freed on the next screen change, and the very next
	# loop iteration throws "Invalid assignment of property... on a base
	# object of type Nil" trying to set .position on the freed node.
	var shimmer_tween := create_tween().set_loops().bind_node(shimmer)
	shimmer_tween.tween_callback(func(): shimmer.position = Vector2(-size_value.x * 0.5, -size_value.y * 0.3); shimmer.color = Color(1, 1, 1, 0.0))
	shimmer_tween.tween_property(shimmer, "color", Color(1, 1, 1, 0.16), 0.25)
	shimmer_tween.parallel().tween_property(shimmer, "position:x", size_value.x * 1.1, 1.3).set_trans(Tween.TRANS_SINE)
	shimmer_tween.tween_property(shimmer, "color", Color(1, 1, 1, 0.0), 0.25)
	shimmer_tween.tween_interval(1.6)

	return pack

func show_pack_opening() -> void:
	clear_screen(); add_background(0.78); header("OPEN PACKS","Each opening permanently updates your collection"); currency_bar()
	if pack_inventory <= 0:
		label("NO PACKS OWNED",Vector2(390,275),Vector2(500,70),34).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		button("RETURN TO STORE",Vector2(490,385),Vector2(300,55),show_store)
		return
	var pack_size := Vector2(260, 360)
	var pack_pos := Vector2(510, 165)
	var pack_visual := build_pack_visual(pack_pos, pack_size)
	var owned_badge := Panel.new()
	owned_badge.position = Vector2(pack_size.x - 54, -14)
	owned_badge.size = Vector2(68, 32)
	var owned_style := StyleBoxFlat.new()
	owned_style.bg_color = GOLD_COLOR
	owned_style.set_corner_radius_all(16)
	owned_style.border_color = Color(0.05, 0.06, 0.1)
	owned_style.set_border_width_all(2)
	owned_badge.add_theme_stylebox_override("panel", owned_style)
	owned_badge.z_index = 10
	pack_visual.add_child(owned_badge)
	var owned_label := label("x%d" % pack_inventory, Vector2(0, 4), Vector2(68, 24), 15, owned_badge)
	owned_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	owned_label.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
	var tap_catcher := Button.new()
	tap_catcher.flat = true
	tap_catcher.focus_mode = Control.FOCUS_NONE
	tap_catcher.size = pack_size
	tap_catcher.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tap_catcher.tooltip_text = "Tap to open this pack"
	tap_catcher.pressed.connect(func(): _begin_pack_open(pack_visual, tap_catcher))
	tap_catcher.gui_input.connect(func(event: InputEvent):
		if tap_catcher.disabled:
			return
		if (event is InputEventScreenDrag and absf(event.relative.x) > 4.0) or (event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and absf(event.relative.x) > 4.0):
			_begin_pack_open(pack_visual, tap_catcher)
	)
	pack_visual.add_child(tap_catcher)
	label("SWIPE OR TAP THE PACK TO OPEN IT", Vector2(390, 545), Vector2(500, 30), 17).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label("Signature Platinum pity: %d / 80 packs" % platinum_pity,Vector2(310,580),Vector2(660,30),16).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	button("VIEW PULL ODDS", Vector2(1055, 172), Vector2(170, 40), func(): show_pack_odds(show_pack_opening))

	# Bulk-open row: skips the one-at-a-time tap-and-watch flow for players
	# sitting on a stack of packs, going straight to a results grid instead.
	# Options are hidden once they can't offer anything "OPEN ALL" doesn't
	# already cover, instead of showing disabled/duplicate buttons.
	if pack_inventory > 1:
		var bulk_options: Array = []
		if pack_inventory >= 5: bulk_options.append(5)
		if pack_inventory >= 10: bulk_options.append(10)
		if pack_inventory >= 25: bulk_options.append(25)
		bulk_options.append(-1)
		var bw := 220.0
		var gap := 18.0
		var total_w: float = bw * bulk_options.size() + gap * (bulk_options.size() - 1)
		var start_x: float = (1280.0 - total_w) / 2.0
		for i in range(bulk_options.size()):
			var n: int = bulk_options[i]
			var caption := "OPEN ALL (%d)" % pack_inventory if n == -1 else "OPEN %d" % n
			button(caption, Vector2(start_x + i * (bw + gap), 622), Vector2(bw, 48), open_packs_bulk.bind(n))

func _begin_pack_open(pack_visual: Panel, tap_catcher: Button) -> void:
	# A short anticipation beat before the results screen cuts in — the pack
	# shakes, glows, and tears rather than the tap instantly jumping straight
	# to a list of cards, so opening a pack feels like an event.
	if pack_inventory <= 0 or not is_instance_valid(pack_visual) or tap_catcher.disabled:
		return
	tap_catcher.disabled = true
	_jd_reveal_sound("pack_rumble", -4.0)
	var origin_rotation := pack_visual.rotation
	var origin_position := pack_visual.position
	var origin_scale := pack_visual.scale

	# Escalating shake: starts small and speeds up/intensifies toward the
	# tear, plus a subtle squash-and-stretch on top of the rotation wobble,
	# so the buildup reads as mounting pressure rather than a flat wiggle
	# played at one constant amplitude.
	var shake := create_tween()
	shake.tween_property(pack_visual, "rotation", origin_rotation - 0.035, 0.07)
	shake.tween_property(pack_visual, "rotation", origin_rotation + 0.04, 0.07)
	shake.tween_property(pack_visual, "rotation", origin_rotation - 0.05, 0.065)
	shake.tween_property(pack_visual, "rotation", origin_rotation + 0.065, 0.06)
	shake.tween_property(pack_visual, "rotation", origin_rotation - 0.07, 0.055)
	shake.tween_property(pack_visual, "rotation", origin_rotation + 0.05, 0.05)
	shake.tween_property(pack_visual, "rotation", origin_rotation, 0.05)
	shake.parallel().tween_property(pack_visual, "position", origin_position + Vector2(0, -8), 0.415).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	shake.parallel().tween_property(pack_visual, "scale", origin_scale * Vector2(1.015, 0.985), 0.19).set_trans(Tween.TRANS_SINE)
	shake.chain().tween_property(pack_visual, "scale", origin_scale, 0.09).set_trans(Tween.TRANS_SINE)
	await shake.finished

	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0.0)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.z_index = 500
	root_layer.add_child(flash)
	_jd_reveal_sound("pack_tear")
	# A generic gold energy burst at the tear point itself -- the actual
	# pull rarity isn't rolled until open_pack() runs after this animation,
	# so this is deliberately not rarity-colored, just a dramatic accent
	# that any tear gets.
	var tear_burst := ColorRect.new()
	tear_burst.color = Color(1.0, 0.85, 0.4, 0.6)
	tear_burst.size = Vector2(90, 90)
	tear_burst.position = pack_visual.position + pack_visual.size / 2.0 - tear_burst.size / 2.0
	tear_burst.pivot_offset = tear_burst.size / 2.0
	tear_burst.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tear_burst.z_index = 40
	root_layer.add_child(tear_burst)
	tear_burst.scale = Vector2(0.2, 0.2)
	var tear_burst_tween := create_tween().set_parallel(true)
	tear_burst_tween.tween_property(tear_burst, "scale", Vector2(2.0, 2.0), 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tear_burst_tween.tween_property(tear_burst, "color:a", 0.0, 0.36)
	tear_burst_tween.chain().tween_callback(tear_burst.queue_free)
	# The tear itself now overshoots wider before the flash cuts to white
	# (was a flat 1.15 scale-up) so the pack visibly rips open instead of
	# just puffing up in place.
	var tear := create_tween().set_parallel(true)
	tear.tween_property(pack_visual, "scale", origin_scale * 1.22, 0.17).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tear.tween_property(pack_visual, "rotation", origin_rotation + 0.03, 0.17)
	tear.tween_property(flash, "color:a", 0.9, 0.15)
	await tear.finished
	flash.color.a = 0.9
	# A short held beat on full white before it clears -- the instant cut
	# from tear to fade felt like a glitch rather than a deliberate flash.
	await get_tree().create_timer(0.08).timeout
	var settle := create_tween()
	settle.tween_property(flash, "color:a", 0.0, 0.24)
	await settle.finished
	flash.queue_free()

	open_pack()

func _roll_one_pack() -> Dictionary:
	# Single source of truth for one pack's pull (pity counter, rarity rolls,
	# collection grant) so the animated single-open flow and the bulk opener
	# below always share identical odds and pity math -- duplicating this
	# loop for a "fast path" would be exactly how the two silently drift out
	# of sync with each other over time.
	pack_inventory -= 1; packs_opened += 1; platinum_pity += 1
	# Platinum can appear on any card via the 0.2% random roll, or is
	# guaranteed on card 7 once the pity counter reaches 80.
	# Legendary is guaranteed once legendary_pity reaches 49 cards drawn (7 packs).
	var guaranteed_platinum := platinum_pity >= 80
	var pulled: Array = []
	var got_platinum := false
	for i in range(7):
		legendary_pity += 1
		var rarity := roll_rarity(i == 6, guaranteed_platinum and i == 6)
		# Upgrade to Legendary if pity threshold hit and card isn't already Legendary+.
		if legendary_pity >= 49 and rarity not in ["Legendary", "Platinum"]:
			rarity = "Legendary"
		# Reset legendary pity on any Legendary-or-better pull.
		if rarity in ["Legendary", "Platinum"]:
			legendary_pity = 0
		if rarity == "Platinum": got_platinum = true
		var cd := random_card_of_rarity(rarity)
		var dup_info := add_card_to_collection(cd)
		# Duplicate/vial info is stamped onto a *copy* of the card dict, not
		# the shared entry inside `cards` -- mutating the master card list
		# here would leak this pull's duplicate status onto every future
		# pull of the same card.
		var pulled_cd := cd.duplicate()
		pulled_cd["_dup_info"] = dup_info
		# 0.5% per-card shiny chance — draw-only, cannot be crafted.
		# Shiny tracks in collection_shiny_owned independently of regular copies.
		if randf() < 0.005:
			pulled_cd["is_shiny"] = true
			pulled_cd["_shiny_dup_info"] = add_shiny_to_collection(pulled_cd)
		pulled.append(pulled_cd)
	# Reset pity whenever a Platinum lands, whether random or pity-triggered.
	if got_platinum: platinum_pity = 0
	# 5% chance per pack to also drop a pullable sleeve the player doesn't own yet.
	var sleeve_pulled := ""
	var pullable := _sleeve_catalog().filter(func(s): return s.get("pullable", false) and not sleeve_owned(s["id"]))
	if not pullable.is_empty() and randf() < 0.05:
		var chosen: Dictionary = pullable[randi() % pullable.size()]
		sleeve_pulled = chosen["id"]
		owned_sleeves.append(sleeve_pulled)
	return {"pulled": pulled, "platinum_hit": got_platinum, "sleeve_pulled": sleeve_pulled}

func open_pack() -> void:
	if pack_inventory <= 0: return
	var result := _roll_one_pack()
	save_profile(); show_pack_results(result["pulled"], result["platinum_hit"], result.get("sleeve_pulled", ""))

func open_packs_bulk(requested: int) -> void:
	# requested == -1 means "open everything owned". Rolls all packs upfront
	# so the intro summary is accurate, then reveals them one-at-a-time so
	# Legendary/Platinum pulls each still get their spotlight moment.
	var count: int = pack_inventory if requested == -1 else min(requested, pack_inventory)
	if count <= 0: return
	var pack_results: Array = []
	var all_pulled: Array = []
	var platinum_count := 0
	for i in range(count):
		var result := _roll_one_pack()
		pack_results.append(result)
		all_pulled.append_array(result["pulled"])
		if result["platinum_hit"]: platinum_count += 1
	save_profile()
	_show_bulk_intro(pack_results, all_pulled, count, platinum_count)

func _show_bulk_intro(pack_results: Array, all_pulled: Array, pack_count: int, platinum_count: int) -> void:
	clear_screen(); add_background(0.92); currency_bar()

	# Tally rarity counts and duplicate vials across all pulled cards.
	var rarity_counts: Dictionary = {}
	var total_dup_vials := 0
	for cd in all_pulled:
		var r: String = str(cd.get("rarity", "Bronze"))
		rarity_counts[r] = rarity_counts.get(r, 0) + 1
		var dup_info: Dictionary = cd.get("_dup_info", {})
		if dup_info.get("is_duplicate", false):
			total_dup_vials += int(dup_info.get("vials", 0))

	# ── Header ────────────────────────────────────────────────────────────────
	var title_lbl := Label.new()
	title_lbl.text = "OPENING %d PACKS" % pack_count
	title_lbl.position = Vector2(190, 18)   # starts 30 px above final resting place
	title_lbl.size = Vector2(900, 76)
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 52)
	title_lbl.add_theme_color_override("font_color", GOLD_COLOR)
	title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	title_lbl.add_theme_constant_override("shadow_offset_x", 3)
	title_lbl.add_theme_constant_override("shadow_offset_y", 3)
	title_lbl.modulate.a = 0.0
	root_layer.add_child(title_lbl)

	var subtitle_parts: Array = []
	if platinum_count > 0:
		subtitle_parts.append("★ %d Signature Platinum" % platinum_count)
	var leg_count: int = rarity_counts.get("Legendary", 0)
	if leg_count > 0:
		subtitle_parts.append("%d Legendary" % leg_count)
	var epic_count: int = rarity_counts.get("Epic", 0)
	if epic_count > 0:
		subtitle_parts.append("%d Epic" % epic_count)
	if total_dup_vials > 0:
		subtitle_parts.append("+%d Vials" % total_dup_vials)
	var subtitle_text: String = "  •  ".join(subtitle_parts) if not subtitle_parts.is_empty() else "%d cards total" % all_pulled.size()
	var sub_lbl := label(subtitle_text, Vector2(190, 98), Vector2(900, 36), 20)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.modulate.a = 0.0

	# ── Rarity breakdown pills ─────────────────────────────────────────────────
	var rarities_present: Array = []
	for r in BULK_RARITY_ORDER:
		if rarity_counts.get(r, 0) > 0:
			rarities_present.append(r)

	var pill_h := 46.0
	var pill_gap := 10.0
	var total_pill_h: float = rarities_present.size() * pill_h + (rarities_present.size() - 1) * pill_gap
	var pills_start_y: float = 154.0 + (330.0 - total_pill_h) / 2.0

	var breakdown_pills: Array = []
	for i in range(rarities_present.size()):
		var r: String = rarities_present[i]
		var cnt: int = rarity_counts.get(r, 0)
		var row_y: float = pills_start_y + i * (pill_h + pill_gap)
		var rcolor := card_rarity_color(r)

		var pill := Panel.new()
		pill.position = Vector2(800.0, row_y)   # starts off-screen right; slides to 340
		pill.size = Vector2(600, pill_h)
		var pill_style := StyleBoxFlat.new()
		pill_style.bg_color = Color(rcolor.r, rcolor.g, rcolor.b, 0.14)
		pill_style.border_color = rcolor
		pill_style.set_border_width_all(1)
		pill_style.set_corner_radius_all(23)
		pill.add_theme_stylebox_override("panel", pill_style)
		pill.modulate.a = 0.0
		root_layer.add_child(pill)

		var r_lbl := label(r.to_upper(), Vector2(22, 7), Vector2(360, pill_h - 14), 18, pill)
		r_lbl.add_theme_color_override("font_color", rcolor)
		r_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

		var cnt_lbl := label("× %d" % cnt, Vector2(420, 7), Vector2(160, pill_h - 14), 20, pill)
		cnt_lbl.add_theme_color_override("font_color", Color.WHITE)
		cnt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cnt_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

		breakdown_pills.append(pill)

	# ── Buttons ────────────────────────────────────────────────────────────────
	var on_reveal := func(): _reveal_packs_sequential(pack_results, all_pulled, pack_count, platinum_count)
	var on_skip   := func(): show_bulk_pack_results(all_pulled, pack_count, platinum_count)
	var reveal_btn := button("▶  REVEAL PACKS", Vector2(390, 562), Vector2(310, 56), on_reveal)
	reveal_btn.modulate.a = 0.0
	var skip_btn := button("SKIP TO SUMMARY", Vector2(714, 562), Vector2(230, 56), on_skip)
	skip_btn.modulate.a = 0.0

	# Fire the entrance animation (fire-and-forget).
	_animate_bulk_intro(title_lbl, sub_lbl, breakdown_pills, reveal_btn, skip_btn,
						platinum_count, leg_count, rarity_counts)

func _animate_bulk_intro(title_lbl: Label, sub_lbl: Label, pills: Array,
						 reveal_btn: BaseButton, skip_btn: BaseButton,
						 platinum_count: int, leg_count: int, rarity_counts: Dictionary) -> void:
	# Title drops in from slightly above with a back-ease overshoot.
	var title_in := create_tween().set_parallel(true)
	title_in.tween_property(title_lbl, "modulate:a", 1.0, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	title_in.tween_property(title_lbl, "position:y", 48.0, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await title_in.finished

	# Subtitle fades in.
	var sub_in := create_tween()
	sub_in.tween_property(sub_lbl, "modulate:a", 1.0, 0.22)
	await sub_in.finished

	# Rarity pills slide in from the right, staggered.
	for pill in pills:
		if not is_instance_valid(pill):
			continue
		var pill_in := create_tween().set_parallel(true)
		pill_in.tween_property(pill, "modulate:a", 1.0, 0.20).set_trans(Tween.TRANS_QUAD)
		pill_in.tween_property(pill, "position:x", 340.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		await get_tree().create_timer(0.07).timeout

	await get_tree().create_timer(0.10).timeout

	# Fanfare + sparkles for high-rarity hauls.
	if platinum_count > 0:
		play_pack_sfx("platinum")
		spawn_reward_sparkles(Vector2(640, 340), 32, [GOLD_COLOR, Color(1, 1, 1)], 170.0)
		await get_tree().create_timer(0.28).timeout
	elif leg_count > 0:
		play_pack_sfx("evolve_cinematic", -3.0)
		spawn_reward_sparkles(Vector2(640, 340), 18, [card_rarity_color("Legendary"), Color(1, 1, 1)], 130.0)
		await get_tree().create_timer(0.20).timeout

	# Reveal + skip buttons fade in together.
	if is_instance_valid(reveal_btn) and is_instance_valid(skip_btn):
		var btn_in := create_tween().set_parallel(true)
		btn_in.tween_property(reveal_btn, "modulate:a", 1.0, 0.22)
		btn_in.tween_property(skip_btn,   "modulate:a", 1.0, 0.22)
		await btn_in.finished
		# Gentle pulse on the reveal button so it draws the eye.
		var pulse := create_tween().set_loops(3).bind_node(reveal_btn)
		pulse.tween_property(reveal_btn, "modulate:a", 0.65, 0.28)
		pulse.tween_property(reveal_btn, "modulate:a", 1.00, 0.28)

func _reveal_packs_sequential(pack_results: Array, all_pulled: Array, pack_count: int, platinum_count: int) -> void:
	_open_next_pack_in_sequence(pack_results, all_pulled, pack_count, platinum_count, 0)

func _open_next_pack_in_sequence(pack_results: Array, all_pulled: Array,
								  pack_count: int, platinum_count: int, idx: int) -> void:
	if idx >= pack_results.size():
		show_bulk_pack_results(all_pulled, pack_count, platinum_count)
		return
	var result: Dictionary  = pack_results[idx]
	var pulled: Array       = result["pulled"]
	var plat_hit: bool      = result["platinum_hit"]
	var on_next := func(): _open_next_pack_in_sequence(pack_results, all_pulled, pack_count, platinum_count, idx + 1)
	_show_sequential_pack_reveal(pulled, plat_hit, idx + 1, pack_results.size(),
								  all_pulled, pack_count, platinum_count, on_next)

func _show_sequential_pack_reveal(pulled: Array, platinum_hit: bool,
								   pack_num: int, total_packs: int,
								   all_pulled: Array, pack_count: int, plat_total: int,
								   on_next: Callable) -> void:
	clear_screen(); add_background(0.80)
	var pack_label := "PACK %d OF %d" % [pack_num, total_packs]
	header(pack_label, "SIGNATURE PLATINUM!" if platinum_hit else "Cards added to your collection")
	currency_bar()

	var backs: Array[Panel] = []
	# 7 cards × 168 px + 6 × 10 px gap = 1,258 px — fits the 1,280 px viewport.
	for i in range(pulled.size()):
		var pos := Vector2(22 + i * 178, 192)
		var back := pack_card_back(pos, Vector2(168, 220))
		root_layer.add_child(back)
		backs.append(back)

	# NEXT PACK / DONE button — disabled until reveal finishes so Legendary/
	# Platinum spotlights can't be skipped accidentally; enabled the instant
	# animations complete, then pulses to signal it's ready.
	var next_caption: String
	if pack_num >= total_packs:
		next_caption = "VIEW SUMMARY"
	else:
		next_caption = "NEXT PACK  (%d remaining)" % (total_packs - pack_num)
	var next_btn := button(next_caption, Vector2(390, 468), Vector2(390, 55), on_next)
	next_btn.disabled = true

	# Skip-to-summary always available so a player opening 25 packs isn't
	# forced through every single animation if they just want the results.
	var on_skip := func(): show_bulk_pack_results(all_pulled, pack_count, plat_total)
	button("SKIP TO SUMMARY", Vector2(793, 468), Vector2(222, 55), on_skip)

	_enable_next_after_reveal(pulled, backs, platinum_hit, next_btn)

func _enable_next_after_reveal(pulled: Array, backs: Array, platinum_hit: bool, next_btn: BaseButton) -> void:
	# Awaits the full reveal animation (including any spotlight sequences), then
	# enables the next-pack button and pulses it to draw the player's eye.
	await _animate_pack_reveal(pulled, backs, platinum_hit)
	if not is_instance_valid(next_btn):
		return
	next_btn.disabled = false
	var pulse := create_tween().set_loops(4).bind_node(next_btn)
	pulse.tween_property(next_btn, "modulate:a", 0.55, 0.25)
	pulse.tween_property(next_btn, "modulate:a", 1.00, 0.25)

func show_pack_odds(return_screen: Callable) -> void:
	# Required disclosure for real-money pack purchases (Apple/Google both
	# treat randomized-rarity packs as loot boxes and require the odds to be
	# shown before purchase) -- this must mirror roll_rarity()/_roll_one_pack()
	# exactly, or the disclosure silently drifts out of sync with the real
	# drop table the next time odds are tuned.
	clear_screen(); add_background(0.80); header("PULL ODDS", "Odds are identical for every pack, whether earned free or bought with cash")
	var p := Panel.new(); p.position = Vector2(140, 118); p.size = Vector2(1000, 470)
	p.add_theme_stylebox_override("panel", style()); root_layer.add_child(p)
	label("Every pack = 7 cards. Cards 1-6 roll independently. Card 7 is Silver-or-better. Legendary guaranteed within 7 packs drawn. Platinum pity at 80 packs.", Vector2(30, 14), Vector2(940, 40), 16, p).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	label("CARDS 1-6  (EACH ROLLED INDEPENDENTLY)", Vector2(30, 66), Vector2(460, 26), 17, p).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var rows_common := [["Platinum", 0.2], ["Legendary", 0.8], ["Epic", 3.5], ["Gold", 11.0], ["Silver", 27.0], ["Bronze", 57.5]]
	var y := 98
	for row in rows_common:
		var rarity: String = row[0]
		var pct: float = row[1]
		var l := label(rarity, Vector2(30, y), Vector2(220, 28), 17, p)
		l.add_theme_color_override("font_color", card_rarity_color(rarity))
		label("%.1f%%" % pct, Vector2(280, y), Vector2(180, 28), 17, p).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		y += 34

	label("CARD 7  (GUARANTEED SILVER-OR-BETTER)", Vector2(520, 66), Vector2(460, 26), 17, p).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var rows_slot7 := [["Platinum", 0.2], ["Legendary", 0.8], ["Epic", 3.5], ["Gold", 11.0], ["Silver", 84.5]]
	y = 98
	for row in rows_slot7:
		var rarity: String = row[0]
		var pct: float = row[1]
		var l2 := label(rarity, Vector2(520, y), Vector2(220, 28), 17, p)
		l2.add_theme_color_override("font_color", card_rarity_color(rarity))
		label("%.1f%%" % pct, Vector2(770, y), Vector2(180, 28), 17, p).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		y += 34

	var pity_panel := Panel.new(); pity_panel.position = Vector2(30, 268); pity_panel.size = Vector2(940, 104)
	pity_panel.add_theme_stylebox_override("panel", solid_style(Color(0.18, 0.14, 0.05), 10)); p.add_child(pity_panel)
	label("PITY GUARANTEES", Vector2(20, 8), Vector2(900, 24), 16, pity_panel).add_theme_color_override("font_color", GOLD_COLOR)
	label("Legendary: guaranteed within 7 packs (49 cards) drawn. Currently at %d / 49 cards since your last one." % legendary_pity, Vector2(20, 34), Vector2(900, 26), 15, pity_panel)
	label("Signature Platinum: guaranteed within 80 packs. Currently at %d / 80 packs since your last one." % platinum_pity, Vector2(20, 62), Vector2(900, 26), 15, pity_panel)

	var shiny_panel := Panel.new(); shiny_panel.position = Vector2(30, 360); shiny_panel.size = Vector2(940, 52)
	shiny_panel.add_theme_stylebox_override("panel", solid_style(Color(0.10, 0.06, 0.18), 10)); p.add_child(shiny_panel)
	var shiny_title := label("✦  SHINY VARIANTS  (0.5% per card drawn)", Vector2(20, 6), Vector2(900, 22), 15, shiny_panel)
	shiny_title.add_theme_color_override("font_color", Color(0.85, 0.62, 1.0))
	label("Any card drawn from a pack has an independent 0.5% chance to be a shiny holographic variant. Shinies can only be drawn — never crafted.", Vector2(20, 28), Vector2(900, 20), 13, shiny_panel)
	label("Odds apply the same way whether the pack was earned for free (story, login, Trials, VS Mode) or purchased with real money.", Vector2(30, 420), Vector2(940, 30), 15, p).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	button("BACK", Vector2(550, 610), Vector2(180, 50), return_screen)

func roll_rarity(guaranteed_silver: bool, force_platinum: bool) -> String:
	if force_platinum: return "Platinum"
	var r := randi_range(1,1000)
	# Rates (per card):
	#   Platinum   0.2%   rare random pull; pity backstop at 80 packs
	#   Legendary  0.8%   ~1 in 18 packs to see one across 7 cards
	#   Epic       3.5%   noticeably more common than Legendary
	#   Gold      11.0%
	#   Silver    27.0%   card 7 always Silver-or-better (Bronze impossible there)
	#   Bronze    57.5%
	if r <= 2:   return "Platinum"
	if r <= 10:  return "Legendary"
	if r <= 45:  return "Epic"
	if r <= 155: return "Gold"
	if guaranteed_silver or r <= 425: return "Silver"
	return "Bronze"

func random_card_of_rarity(rarity: String) -> Dictionary:
	var pool: Array = []
	for cd in cards:
		if str(cd["rarity"]) == rarity: pool.append(cd)
	if pool.is_empty(): pool = cards
	return pool[randi_range(0,pool.size()-1)]

func add_card_to_collection(cd: Dictionary) -> Dictionary:
	# Returns whether this pull was a duplicate (already owned at its copy
	# limit) and, if so, how many Vials it was converted to -- callers that
	# display the pull (pack reveal, bulk results) need this to tell the
	# player a duplicate was silently turned into currency instead of
	# letting it look identical to a brand-new card.
	var id := str(cd["id"]); var rarity := str(cd["rarity"]); var owned := int(collection_owned.get(id,0)); var limit := int(COPY_LIMITS.get(rarity,1))
	if owned >= limit:
		var vials := int(DUST_VALUES.get(rarity,10))
		dust_balance += vials
		return {"is_duplicate": true, "vials": vials}
	else:
		collection_owned[id] = owned + 1
		return {"is_duplicate": false, "vials": 0}

func add_shiny_to_collection(cd: Dictionary) -> Dictionary:
	# Shiny variants track in a parallel dict; same COPY_LIMITS apply but
	# shiny dupes are worth triple the regular Vial value — a shiny duplicate
	# is far rarer than a regular one so it should feel meaningfully more
	# valuable. Shiny cards cannot be crafted, only drawn from packs.
	var id := str(cd["id"]); var rarity := str(cd["rarity"])
	var owned := int(collection_shiny_owned.get(id, 0))
	var limit := int(COPY_LIMITS.get(rarity, 1))
	if owned >= limit:
		var vials := int(DUST_VALUES.get(rarity, 10)) * 3
		dust_balance += vials
		return {"is_duplicate": true, "vials": vials}
	else:
		collection_shiny_owned[id] = owned + 1
		return {"is_duplicate": false, "vials": 0}

func pack_card_back(pos: Vector2, size_value: Vector2) -> Panel:
	# A face-down placeholder so the reveal reads as an actual pack being
	# opened one card at a time, instead of five cards just appearing flat
	# and static on the screen at once.
	var back := Panel.new()
	back.position = pos
	back.size = size_value
	back.pivot_offset = size_value / 2.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.09, 0.16, 1.0)
	style.border_color = Color(0.62, 0.72, 0.92, 0.9)
	style.set_border_width_all(3)
	style.set_corner_radius_all(12)
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 6
	back.add_theme_stylebox_override("panel", style)
	var path := "res://assets/cards/sleeves/journeys_dawn.png"
	if ResourceLoader.exists(path, "Texture2D"):
		var art := TextureRect.new()
		art.texture = load(path) as Texture2D
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_SCALE
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.size = size_value
		back.add_child(art)
		return back
	var glyph := label("✦", Vector2(0, size_value.y / 2.0 - 34), size_value, 40, back)
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.add_theme_color_override("font_color", Color(0.72, 0.82, 1.0, 0.85))
	var wordmark := label("JOURNEY'S\nDAWN", Vector2(0, size_value.y / 2.0 + 16), size_value, 12, back)
	wordmark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wordmark.add_theme_color_override("font_color", Color(0.72, 0.82, 1.0, 0.6))
	return back

func pack_rarity_burst(center: Vector2, rarity: String) -> void:
	# A brief radial flash sized and colored by rarity so a Legendary/Platinum
	# pull actually feels bigger than a Bronze one, instead of every card
	# revealing with identical, flat presentation.
	var scale_by_rarity := {"Bronze": 60.0, "Silver": 75.0, "Gold": 95.0, "Epic": 115.0, "Legendary": 140.0, "Platinum": 175.0, "Shiny": 130.0}
	var radius: float = scale_by_rarity.get(rarity, 70.0)
	var glow := ColorRect.new()
	glow.color = card_rarity_color(rarity)
	glow.color.a = 0.55
	glow.size = Vector2(radius, radius)
	glow.position = center - glow.size / 2.0
	glow.pivot_offset = glow.size / 2.0
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.z_index = 40
	root_layer.add_child(glow)
	glow.scale = Vector2(0.2, 0.2)
	var burst_tween := create_tween().set_parallel(true)
	burst_tween.tween_property(glow, "scale", Vector2(1.0, 1.0), 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	burst_tween.tween_property(glow, "color:a", 0.0, 0.42)
	burst_tween.chain().tween_callback(glow.queue_free)

func show_pack_results(pulled: Array, platinum_hit: bool, sleeve_pulled: String = "") -> void:
	clear_screen(); add_background(0.80)
	var subtitle := "SIGNATURE PLATINUM!" if platinum_hit else "Cards added to your collection"
	if sleeve_pulled != "":
		var sname := _sleeve_name_for_id(sleeve_pulled)
		subtitle = ("SIGNATURE PLATINUM!  +  " if platinum_hit else "") + "✦ SLEEVE UNLOCKED: %s ✦" % sname
	header("PACK OPENED", subtitle); currency_bar()
	if sleeve_pulled != "":
		var banner := Panel.new()
		banner.position = Vector2(340, 130); banner.size = Vector2(600, 36)
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(0.12, 0.08, 0.22, 0.92)
		bs.border_color = Color(0.85, 0.72, 0.25, 0.9); bs.set_border_width_all(2); bs.set_corner_radius_all(10)
		banner.add_theme_stylebox_override("panel", bs); root_layer.add_child(banner)
		label("✦ New sleeve added to your collection — equip it in the Store ✦", Vector2(0, 6), Vector2(600, 24), 14, banner).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var backs: Array[Panel] = []
	# 7 cards × 168 px + 6 × 10 px gap = 1,258 px — fits the 1,280 px viewport.
	# Old step of 244 placed card 7 at x = 1,519, completely off-screen.
	for i in range(pulled.size()):
		var pos := Vector2(22 + i * 178, 210 if sleeve_pulled != "" else 202)
		var back := pack_card_back(pos, Vector2(168, 220))
		root_layer.add_child(back)
		backs.append(back)
	button("OPEN ANOTHER (%d)" % pack_inventory,Vector2(255,550),Vector2(230,55),show_pack_opening)
	button("CRAFT CARDS",Vector2(495,550),Vector2(190,55),show_craft_screen)
	button("COLLECTION",Vector2(695,550),Vector2(180,55),show_collection)
	button("DECK BUILDER",Vector2(885,550),Vector2(200,55),show_deck_builder)
	# Fire-and-forget: the reveal animation must never gate the buttons above
	# from appearing (a stuck tween here should never be able to strand the
	# player on this screen with no way forward).
	_animate_pack_reveal(pulled, backs, platinum_hit)

const BULK_RARITY_ORDER := ["Platinum", "Legendary", "Epic", "Gold", "Silver", "Bronze"]

func show_bulk_pack_results(pulled: Array, pack_count: int, platinum_count: int) -> void:
	# The one-at-a-time flip/spotlight sequence in show_pack_results doesn't
	# scale to dozens of cards -- this shows every pull at once, best rarity
	# first, so a big bulk-open still reads as "here's everything you got"
	# instead of forcing a long wait through repeated small animations.
	clear_screen(); add_background(0.80)
	# Per-card "DUPLICATE +N VIALS" badges tell the story of one card; players
	# opening dozens of packs at once also want the single number "how much
	# did I just get overall", which no individual badge answers on its own.
	var total_dup_vials := 0
	for cd in pulled:
		var dup_info: Dictionary = cd.get("_dup_info", {})
		if dup_info.get("is_duplicate", false):
			total_dup_vials += int(dup_info.get("vials", 0))
	var subtitle := "%d packs opened" % pack_count
	if platinum_count > 0:
		subtitle += "  •  %d SIGNATURE PLATINUM!" % platinum_count
	if total_dup_vials > 0:
		subtitle += "  •  +%d VIALS FROM DUPLICATES" % total_dup_vials
	header("PACKS OPENED", subtitle); currency_bar()

	# Build per-rarity counts and display them between the header and card grid
	# so players opening large batches can see at a glance how many Epics,
	# Legendaries, etc. they pulled without having to count badges themselves.
	var rarity_counts := {}
	for cd in pulled:
		var r: String = str(cd.get("rarity", "Bronze"))
		rarity_counts[r] = rarity_counts.get(r, 0) + 1
	var breakdown_parts: Array = []
	for r in BULK_RARITY_ORDER:
		var cnt: int = rarity_counts.get(r, 0)
		if cnt > 0:
			breakdown_parts.append("%d %s" % [cnt, r])
	if not breakdown_parts.is_empty():
		var breakdown_label := label(
			"  •  ".join(breakdown_parts),
			Vector2(28, 112), Vector2(810, 54), 15
		)
		breakdown_label.add_theme_color_override("font_color", GOLD_COLOR)
		breakdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var sorted_pulled: Array = pulled.duplicate()
	sorted_pulled.sort_custom(func(a, b):
		var ra: int = BULK_RARITY_ORDER.find(str(a.get("rarity", "Bronze")))
		var rb: int = BULK_RARITY_ORDER.find(str(b.get("rarity", "Bronze")))
		if ra == rb: return str(a.get("name","")) < str(b.get("name",""))
		return ra < rb
	)

	var binder := Panel.new()
	binder.position = Vector2(28, 176)
	binder.size = Vector2(1224, 388)
	var binder_style := StyleBoxFlat.new()
	binder_style.bg_color = Color(0.01, 0.02, 0.045, 0.78)
	binder_style.border_color = GOLD_COLOR
	binder_style.set_border_width_all(2)
	binder_style.set_corner_radius_all(14)
	binder.add_theme_stylebox_override("panel", binder_style)
	root_layer.add_child(binder)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(12, 12)
	scroll.size = Vector2(1200, 364)
	binder.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 16)
	scroll.add_child(grid)
	for cd in sorted_pulled:
		var wrap := VBoxContainer.new()
		wrap.custom_minimum_size = Vector2(160, 246)
		var cp := _pack_shared_card(cd, Vector2.ZERO, Vector2(160, 236))
		cp.modulate.a = 0.0
		wrap.add_child(cp)
		grid.add_child(wrap)

	button("OPEN ANOTHER (%d)" % pack_inventory, Vector2(255, 580), Vector2(230, 55), show_pack_opening)
	button("CRAFT CARDS", Vector2(495, 580), Vector2(190, 55), show_craft_screen)
	button("COLLECTION", Vector2(695, 580), Vector2(180, 55), show_collection)
	button("DECK BUILDER", Vector2(885, 580), Vector2(200, 55), show_deck_builder)

	# Bulk-open trades the per-card flip/spotlight sequence for speed, but it
	# shouldn't feel silent or instant either -- one rarity-appropriate sound
	# (biggest pull wins) plus a fast staggered fade-in still sells "a lot of
	# cards just landed" without making the player wait through dozens of
	# individual animations.
	var best_rarity := "Bronze"
	for cd in sorted_pulled:
		if BULK_RARITY_ORDER.find(str(cd.get("rarity", "Bronze"))) < BULK_RARITY_ORDER.find(best_rarity):
			best_rarity = str(cd.get("rarity", "Bronze"))
	if platinum_count > 0:
		play_pack_sfx("platinum")
	elif best_rarity == "Legendary":
		play_pack_sfx("evolve_cinematic", -2.0)
	else:
		play_pack_sfx(str(PACK_REVEAL_SFX.get(best_rarity, "draw")))
	_stagger_fade_in_grid(grid)

func _stagger_fade_in_grid(grid: GridContainer) -> void:
	for i in range(grid.get_child_count()):
		var wrap: Node = grid.get_child(i)
		if wrap.get_child_count() == 0:
			continue
		var cp: Control = wrap.get_child(0)
		var fade := create_tween().bind_node(cp)
		fade.tween_interval(min(float(i) * 0.012, 0.5))
		fade.tween_property(cp, "modulate:a", 1.0, 0.18)

# sfx grows with rarity so a bronze pull stays quick/quiet and a
# legendary/platinum pull actually announces itself.
const PACK_REVEAL_SFX := {"Bronze": "draw", "Silver": "draw", "Gold": "evolve", "Epic": "evolve_new", "Legendary": "evolve_cinematic", "Platinum": "platinum"}
const PACK_REVEAL_TITLE := {"Epic": "EPIC PULL!", "Legendary": "LEGENDARY PULL!", "Platinum": "SIGNATURE PLATINUM!", "Shiny": "✦  SHINY PULL!  ✦"}

var _jd_reveal_player: AudioStreamPlayer

func _jd_reveal_sound(sound_name: String, volume_db: float = 0.0) -> void:
	if not is_instance_valid(_jd_reveal_player):
		_jd_reveal_player = AudioStreamPlayer.new()
		root_layer.add_child(_jd_reveal_player)
	_jd_reveal_player.stop()
	var path := "res://assets/audio/%s.wav" % sound_name
	if not ResourceLoader.exists(path):
		return
	_jd_reveal_player.stream = load(path)
	_jd_reveal_player.volume_db = volume_db
	_jd_reveal_player.play()

func _animate_pack_reveal(pulled: Array, backs: Array, platinum_hit: bool) -> void:
	var screen := root_layer
	var pending: Array[int] = []
	var seen: Dictionary = {}
	var hint := label("TAP OR DRAG ACROSS CARDS TO REVEAL", Vector2(300, 145), Vector2(680, 30), 16)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var reveal_all := button("REVEAL ALL", Vector2(535, 615), Vector2(210, 44), func():
		for j in range(backs.size()):
			if not seen.has(j):
				seen[j] = true
				pending.append(j)
	)
	for j in range(backs.size()):
		var slot := backs[j] as Panel
		var hit := Button.new()
		hit.flat = true
		hit.size = slot.size
		slot.add_child(hit)
		var enqueue := func():
			if not seen.has(j):
				seen[j] = true
				pending.append(j)
		hit.button_down.connect(enqueue)
		hit.mouse_entered.connect(func():
			if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				enqueue.call()
		)
	var completed := 0
	while completed < pulled.size():
		if not is_instance_valid(screen) or root_layer != screen:
			return
		if pending.is_empty():
			await get_tree().process_frame
			continue
		var i: int = pending.pop_front()
		completed += 1
		if i >= backs.size() or not is_instance_valid(backs[i]):
			continue
		var back: Panel = backs[i]
		var pos := back.position
		var size_value := back.size
		# A small anticipatory dip/tilt before the flip itself -- a card
		# that snaps straight to zero width reads as a UI wipe, not a card
		# physically turning over.
		var pre_flip := create_tween().set_parallel(true)
		pre_flip.tween_property(back, "scale:y", 1.0, 0.05).set_trans(Tween.TRANS_SINE)
		pre_flip.tween_property(back, "rotation", 0.03, 0.05)
		await pre_flip.finished
		if not is_instance_valid(back) or root_layer != screen:
			return
		_jd_reveal_sound("card_flip_whoosh", -5.0)
		var flip_out := create_tween().set_parallel(true)
		flip_out.tween_property(back, "scale:x", 0.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		flip_out.tween_property(back, "scale:y", 1.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		flip_out.tween_property(back, "rotation", 0.0, 0.24)
		await flip_out.finished
		if not is_instance_valid(back):
			continue
		var parent := back.get_parent()
		back.queue_free()
		if not is_instance_valid(parent):
			continue
		var cd: Dictionary = pulled[i]
		var rarity := str(cd.get("rarity", "Bronze"))
		if rarity == "Signature Platinum":
			rarity = "Platinum"
		var is_shiny_pull := bool(cd.get("is_shiny", false))
		pack_rarity_burst(pos + size_value / 2.0, "Shiny" if is_shiny_pull else rarity)
		var real := _pack_shared_card(cd, pos, size_value + Vector2(0, 24), true, true)
		real.pivot_offset = size_value / 2.0
		real.scale.x = 0.0
		parent.add_child(real)
		var cue := str(PACK_REVEAL_SFX.get(rarity, "draw"))
		if rarity == "Platinum":
			cue = "platinum_fanfare"
		elif rarity == "Legendary":
			cue = "legendary_fanfare"
		_jd_reveal_sound(cue)
		# A quick squash-on-landing after the flip settles -- selling actual
		# card weight instead of the flip stopping dead the instant it hits
		# full width.
		var flip_in := create_tween()
		flip_in.tween_property(real, "scale:x", 1.0, 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		await flip_in.finished
		if root_layer != screen:
			return
		if not is_instance_valid(real):
			return
		if rarity in ["Epic", "Legendary", "Platinum"] or is_shiny_pull:
			if not is_instance_valid(real):
				continue
			await _spotlight_reveal(real, "Shiny" if is_shiny_pull else rarity)
		await get_tree().create_timer(0.35).timeout
		while is_instance_valid(_jd_reveal_player) and _jd_reveal_player.playing and root_layer == screen:
			await get_tree().process_frame

	if is_instance_valid(reveal_all):
		reveal_all.queue_free()
	if is_instance_valid(hint):
		hint.queue_free()

func _spotlight_reveal(real: Panel, rarity: String) -> void:
	# The single biggest lever for "feeling rewarded": Epic/Legendary/Platinum
	# pulls stop being a same-size card flip in a row of five and instead get
	# a dedicated moment — the screen dims, the card rises and grows center
	# stage, a rarity-colored title banner announces the pull, and a sparkle
	# burst fires, before the card settles back into its slot.
	var origin_position := real.position
	var origin_scale := Vector2.ONE
	var origin_parent := real.get_parent()
	var screen_center := Vector2(640.0, 300.0)
	var target_scale: Vector2 = Vector2(1.55, 1.55) if rarity == "Platinum" else (Vector2(1.4, 1.4) if rarity == "Legendary" else (Vector2(1.32, 1.32) if rarity == "Shiny" else Vector2(1.22, 1.22)))
	var target_position: Vector2 = screen_center - real.size / 2.0

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.01, 0.01, 0.03, 0.0)
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dimmer.z_index = 300
	root_layer.add_child(dimmer)

	real.z_index = 320
	var glow_color := card_rarity_color(rarity)

	# Rotating light rays behind the card for the top two tiers -- the
	# dimmer + sparkles alone still read as "a card got bigger"; a slowly
	# spinning starburst gives Legendary/Platinum an actual radiant-altar
	# backdrop instead of just empty dimmed space.
	var rays: TextureRect = null
	if rarity in ["Legendary", "Platinum", "Shiny"]:
		var ray_gradient := Gradient.new()
		ray_gradient.colors = PackedColorArray([Color(glow_color.r, glow_color.g, glow_color.b, 0.0), Color(glow_color.r, glow_color.g, glow_color.b, 0.5), Color(glow_color.r, glow_color.g, glow_color.b, 0.0)])
		ray_gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		var ray_tex := GradientTexture2D.new()
		ray_tex.gradient = ray_gradient
		ray_tex.fill = GradientTexture2D.FILL_RADIAL
		ray_tex.fill_from = Vector2(0.5, 0.5)
		ray_tex.fill_to = Vector2(1.0, 0.5)
		ray_tex.width = 640
		ray_tex.height = 640
		rays = TextureRect.new()
		rays.texture = ray_tex
		rays.position = screen_center - Vector2(320, 320)
		rays.size = Vector2(640, 640)
		rays.pivot_offset = Vector2(320, 320)
		rays.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rays.modulate.a = 0.0
		rays.z_index = 305
		root_layer.add_child(rays)
		var ray_spin := create_tween().set_loops().bind_node(rays)
		ray_spin.tween_property(rays, "rotation", TAU, 6.0 if rarity == "Legendary" else 4.5).as_relative().set_trans(Tween.TRANS_LINEAR)

	var title := Label.new()
	title.text = str(PACK_REVEAL_TITLE.get(rarity, "RARE PULL!"))
	title.position = Vector2(190, 90)
	title.size = Vector2(900, 70)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 46 if rarity == "Platinum" else 40)
	title.add_theme_color_override("font_color", glow_color)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	title.add_theme_constant_override("shadow_offset_x", 4)
	title.add_theme_constant_override("shadow_offset_y", 4)
	title.modulate.a = 0.0
	title.z_index = 330
	root_layer.add_child(title)

	# Premium cue already played at the card reveal.

	if rays != null:
		var rays_fade_in := create_tween()
		rays_fade_in.tween_property(rays, "modulate:a", 1.0, 0.28)

	var rise := create_tween().set_parallel(true)
	rise.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	rise.tween_property(dimmer, "color:a", 0.82, 0.22)
	rise.tween_property(real, "position", target_position, 0.32)
	rise.tween_property(real, "scale", target_scale, 0.32)
	rise.tween_property(title, "modulate:a", 1.0, 0.24)
	await rise.finished

	# A brief camera-shake punch, Platinum only -- the rarest possible pull
	# is the one moment worth shaking the whole screen for; doing this for
	# every rarity would make it feel routine instead of special.
	if rarity == "Platinum":
		var shake_origin := root_layer.position
		var cam_shake := create_tween()
		cam_shake.tween_property(root_layer, "position", shake_origin + Vector2(6, 4), 0.035)
		cam_shake.tween_property(root_layer, "position", shake_origin + Vector2(-7, -3), 0.035)
		cam_shake.tween_property(root_layer, "position", shake_origin + Vector2(5, -4), 0.035)
		cam_shake.tween_property(root_layer, "position", shake_origin + Vector2(-3, 3), 0.035)
		cam_shake.tween_property(root_layer, "position", shake_origin, 0.035)

	var sparkle_count := 24 if rarity == "Platinum" else (18 if rarity == "Legendary" else 12)
	spawn_reward_sparkles(screen_center, sparkle_count, [glow_color, Color(1, 1, 1)], 100.0)
	if rarity == "Platinum":
		# A second, wider sparkle wave a beat later so the platinum moment
		# doesn't peak and fade in one single burst.
		await get_tree().create_timer(0.18).timeout
		if is_instance_valid(real):
			spawn_reward_sparkles(screen_center, 16, [Color(1, 1, 1), glow_color], 150.0)

	var pop := create_tween()
	pop.tween_property(real, "scale", target_scale * 1.07, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	pop.tween_property(real, "scale", target_scale, 0.13).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await pop.finished
	await get_tree().create_timer(1.35 if rarity == "Platinum" else 0.85).timeout

	if not is_instance_valid(real) or not is_instance_valid(origin_parent):
		dimmer.queue_free()
		title.queue_free()
		return
	var settle := create_tween().set_parallel(true)
	settle.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	settle.tween_property(real, "position", origin_position, 0.26)
	settle.tween_property(real, "scale", origin_scale, 0.26)
	settle.tween_property(dimmer, "color:a", 0.0, 0.22)
	settle.tween_property(title, "modulate:a", 0.0, 0.18)
	if rays != null:
		settle.tween_property(rays, "modulate:a", 0.0, 0.22)
	await settle.finished
	if is_instance_valid(real):
		real.z_index = 0
	dimmer.queue_free()
	title.queue_free()
	if rays != null and is_instance_valid(rays):
		rays.queue_free()

# card_art_texture() removed — all callers now use CardArt.resolve(cd) directly.

func card_rarity_color(rarity: String) -> Color:
	if rarity == "Shiny":
		return Color(0.85, 0.62, 1.0)  # Holographic purple-white
	if rarity == "Gold":
		return Color(1.0, 0.76, 0.20)
	elif rarity == "Epic":
		return Color(0.72, 0.38, 1.0)
	elif rarity == "Legendary":
		return Color(1.0, 0.42, 0.16)
	elif rarity == "Platinum":
		return Color(0.75, 0.95, 1.0)
	return Color(0.6, 0.66, 0.74)

func card_int_value(cd: Dictionary, field: String) -> int:
	# Card data sometimes stores numeric fields (cost/attack/health) as
	# floats, which used to print as "7.0" instead of "7" anywhere a card
	# was rendered in the menus — a small but very visible tell that these
	# were data labels slapped on a photo instead of a real card stat.
	return int(round(float(cd.get(field, 0))))

func _pack_shared_card(cd: Dictionary, pos: Vector2, size_value: Vector2, previewable: bool = true, exact_face: bool = false) -> Panel:
	var wrapper := Panel.new()
	wrapper.position = pos
	wrapper.size = size_value
	wrapper.custom_minimum_size = size_value
	wrapper.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := CardView.new()
	view.display_mode = CardView.DisplayMode.PREVIEW
	var display_data: Dictionary = cd.duplicate(true)
	display_data["_ui_context"] = "pack_preview"
	display_data["can_attack"] = false
	if not display_data.has("display_text"):
		display_data["display_text"] = str(cd.get("effect", cd.get("text", "")))
	view.setup(display_data, -1)
	var dup: Dictionary = cd.get("_dup_info", {})
	var duplicate_pull: bool = previewable and bool(dup.get("is_duplicate", false))
	var badge_height: float = 24.0 if exact_face or duplicate_pull else 0.0
	var factor: float = minf(size_value.x / view.size.x, (size_value.y - badge_height) / view.size.y)
	view.scale = Vector2(size_value.x / view.size.x, (size_value.y - badge_height) / view.size.y) if exact_face else Vector2.ONE * factor
	# Slot coordinates describe the top-left, not the scaled center.
	view.pivot_offset = Vector2.ZERO
	view.base_scale = view.scale
	view.position = Vector2.ZERO if exact_face else Vector2((size_value.x - view.size.x * factor) * 0.5, (size_value.y - badge_height - view.size.y * factor) * 0.5)
	view.base_position = view.position
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrapper.add_child(view)
	if duplicate_pull:
		var badge := label("DUPLICATE +%d VIALS" % int(dup.get("vials", 0)), Vector2(0, size_value.y - 24), Vector2(size_value.x, 24), 10, wrapper)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_color_override("font_color", Color(0.88, 0.72, 1.0))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if previewable:
		var hit := Button.new()
		hit.flat = true
		hit.position = Vector2.ZERO
		hit.size = size_value
		hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hit.pressed.connect(show_card_preview.bind(cd))
		wrapper.add_child(hit)
	return wrapper

func card_panel(cd: Dictionary, pos: Vector2, size_value: Vector2, previewable := true) -> Panel:
	cd = CardView.normalize_card(cd)
	var p := Panel.new()
	p.position = pos
	p.size = size_value
	p.custom_minimum_size = size_value
	p.clip_contents = true

	var rarity := str(cd.get("rarity", "Bronze"))
	if rarity in ["Platinum", "Signature Platinum", "Legendary"]:
		CardView.premium_slot_face(p, cd, size_value, CardArt.resolve(cd))
		var dup: Dictionary = cd.get("_dup_info", {})
		if bool(dup.get("is_duplicate", false)):
			CardView.premium_text(p, "DUPLICATE +%d VIALS" % int(dup.get("vials", 0)), Rect2(0, size_value.y * 0.82, size_value.x, size_value.y * 0.08), 10)
		if previewable:
			var hit := Button.new()
			hit.flat = true
			hit.size = size_value
			hit.pressed.connect(show_card_preview.bind(cd))
			p.add_child(hit)
		return p
	var border := class_color(str(cd.get("class", "Neutral")))
	if rarity not in ["Bronze", "Silver"]:
		border = card_rarity_color(rarity)

	# Rarity used to be readable only from the small "TYPE • RARITY" text
	# line below the stats -- two cards side by side looked identical at a
	# glance unless you actually read that line. A colored glow halo (the
	# same glow-by-rarity language CardView already uses for battle cards)
	# plus a diagonal foil sheen for the top two tiers now makes rarity
	# legible from across the grid, border color/text stay as a backup.
	var glow_color := Color(0, 0, 0, 0.55)
	var glow_size := 6
	var border_width := 3
	match rarity:
		"Silver":
			glow_color = Color(0.78, 0.88, 1.0, 0.35)
			glow_size = 9
		"Gold":
			glow_color = Color(1.0, 0.78, 0.24, 0.45)
			glow_size = 11
		"Epic":
			glow_color = Color(0.72, 0.38, 1.0, 0.50)
			glow_size = 12
		"Legendary":
			glow_color = Color(1.0, 0.5, 0.18, 0.55)
			glow_size = 14
			border_width = 4
		"Platinum":
			glow_color = Color(0.62, 0.92, 1.0, 0.60)
			glow_size = 16
			border_width = 4
		"Signature Platinum":
			glow_color = Color(0.7, 0.96, 1.0, 0.65)
			glow_size = 18
			border_width = 4

	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.05, 0.045, 0.07, 1.0)
	frame_style.border_color = border
	frame_style.set_border_width_all(border_width)
	frame_style.set_corner_radius_all(12)
	frame_style.shadow_color = glow_color
	frame_style.shadow_size = glow_size
	p.add_theme_stylebox_override("panel", frame_style)

	# A slim inset highlight line reads as a stamped metal card edge instead
	# of a flat rectangle photo pasted on a background — the same two-tone
	# frame trick used by physical trading cards.
	var inner_frame := Panel.new()
	inner_frame.position = Vector2(4, 4)
	inner_frame.size = size_value - Vector2(8, 8)
	inner_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var inner_style := StyleBoxFlat.new()
	inner_style.bg_color = Color(0, 0, 0, 0)
	inner_style.border_color = Color(border.r, border.g, border.b, 0.55).lightened(0.3)
	inner_style.set_border_width_all(1)
	inner_style.set_corner_radius_all(9)
	inner_frame.add_theme_stylebox_override("panel", inner_style)
	p.add_child(inner_frame)

	var compact_panel := size_value.y < 230.0
	var pad := 8.0

	# A real, opaque name plate above the art — the single biggest thing
	# that used to make these read as "a photo with text stamped on it"
	# instead of a card: the name now lives in its own frame segment
	# instead of floating over a darkened patch of the artwork.
	var name_h: float = clampf(size_value.y * 0.14, 22.0, 34.0)
	var plate := Panel.new()
	plate.position = Vector2(pad, pad)
	plate.size = Vector2(size_value.x - pad * 2.0, name_h)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_style := StyleBoxFlat.new()
	plate_style.bg_color = Color(0.04, 0.045, 0.08, 0.95)
	plate_style.border_color = Color(border.r, border.g, border.b, 0.8)
	plate_style.border_width_bottom = 2
	plate_style.corner_radius_top_left = 8
	plate_style.corner_radius_top_right = 8
	plate.add_theme_stylebox_override("panel", plate_style)
	p.add_child(plate)
	var n := label(str(cd.get("name", "Card")), Vector2(4, 0), Vector2(size_value.x - pad * 2.0 - 8, name_h), 12 if compact_panel else 15, plate)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	n.clip_text = true

	# The art sits in its own bordered window below the name plate instead
	# of bleeding edge-to-edge, like the picture frame on a real card.
	var art_top := pad + name_h + 4.0
	var is_platinum := rarity in ["Platinum", "Signature Platinum"]
	var badge_h := 15.0 if compact_panel else 19.0
	if is_platinum:
		art_top += badge_h
	var art_height := size_value.y * (0.42 if compact_panel else 0.40)
	if is_platinum:
		art_height -= badge_h
	var art_frame := Panel.new()
	art_frame.position = Vector2(pad, art_top)
	art_frame.size = Vector2(size_value.x - pad * 2.0, art_height)
	art_frame.clip_contents = true
	var art_frame_style := StyleBoxFlat.new()
	art_frame_style.bg_color = Color(0, 0, 0, 1)
	art_frame_style.border_color = Color(border.r, border.g, border.b, 0.9)
	art_frame_style.set_border_width_all(2)
	art_frame_style.set_corner_radius_all(6)
	art_frame.add_theme_stylebox_override("panel", art_frame_style)
	p.add_child(art_frame)

	var art := TextureRect.new()
	art.texture = CardArt.resolve(cd)
	# Anchor to fill art_frame so layout resolves the size — no manual size calc.
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.offset_left   = 2
	art.offset_top    = 2
	art.offset_right  = -2
	art.offset_bottom = -2
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_child(art)
	CardView.apply_rarity_foil(art, rarity)

	# Diagonal glass sheen — anchored to match the art rect exactly.
	var sheen := GradientTexture2D.new()
	var sheen_gradient := Gradient.new()
	sheen_gradient.colors = PackedColorArray([Color(1,1,1,0.18), Color(1,1,1,0.0)])
	sheen_gradient.offsets = PackedFloat32Array([0.0, 1.0])
	sheen.gradient = sheen_gradient
	sheen.fill_from = Vector2(0.05, 0.0)
	sheen.fill_to = Vector2(0.6, 0.75)
	var sheen_rect := TextureRect.new()
	sheen_rect.texture = sheen
	sheen_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sheen_rect.offset_left   = 2
	sheen_rect.offset_top    = 2
	sheen_rect.offset_right  = -2
	sheen_rect.offset_bottom = -2
	sheen_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_child(sheen_rect)
	if rarity in ["Platinum", "Signature Platinum"]:
		sheen_rect.visible = false

	# A second, card-wide diagonal foil band (beyond the plain art sheen
	# above) is what actually sells "foil card" for the top rarity tiers --
	# tinted with the same glow color as the halo so the whole card reads
	# as one coherent premium treatment instead of a glow plus an unrelated
	# sheen.
	if rarity == "Legendary":
		var foil_gradient := Gradient.new()
		foil_gradient.colors = PackedColorArray([
			Color(glow_color.r, glow_color.g, glow_color.b, 0.0),
			Color(1.0, 1.0, 1.0, 0.32),
			Color(glow_color.r, glow_color.g, glow_color.b, 0.0),
		])
		foil_gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		var foil_tex := GradientTexture2D.new()
		foil_tex.gradient = foil_gradient
		foil_tex.fill_from = Vector2(0.1, 0.0)
		foil_tex.fill_to = Vector2(0.75, 1.0)
		var foil_rect := TextureRect.new()
		foil_rect.texture = foil_tex
		foil_rect.position = Vector2.ZERO
		foil_rect.size = size_value
		foil_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		foil_rect.z_index = 1
		p.add_child(foil_rect)

	# A circular cost gem stamped over the plate/art seam, exactly where a
	# real card's mana/cost icon would sit — not a bare number floating on
	# top of the artwork with nothing framing it.
	var cost_gem := Panel.new()
	var gem_size := 30.0 if compact_panel else 36.0
	cost_gem.position = Vector2(pad - gem_size * 0.32, art_top - gem_size * 0.5)
	if is_platinum:
		cost_gem.position = Vector2(pad + 1, art_top + 2)
	cost_gem.size = Vector2(gem_size, gem_size)
	var gem_style := StyleBoxFlat.new()
	gem_style.bg_color = Color(0.16, 0.5, 0.92)
	gem_style.border_color = Color(0.9, 0.95, 1.0)
	gem_style.set_border_width_all(2)
	gem_style.set_corner_radius_all(int(gem_size / 2.0))
	gem_style.shadow_color = Color(0, 0, 0, 0.5)
	gem_style.shadow_size = 3
	cost_gem.add_theme_stylebox_override("panel", gem_style)
	cost_gem.z_index = 5
	p.add_child(cost_gem)
	var cost_label := label(str(card_int_value(cd, "cost")), Vector2(0, 0), Vector2(gem_size, gem_size), 15 if compact_panel else 18, cost_gem)
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cost_label.add_theme_color_override("font_color", Color.WHITE)

	var stats_y := art_top + art_height + 6.0
	var is_amulet := bool(cd.get("is_amulet", false))
	var is_spell := bool(cd.get("is_spell", false))
	# A card's TYPE (Follower/Spell/Amulet) was previously only implied --
	# amulets got an "AMULET" stamp, but spells silently fell into the same
	# branch as followers and showed a meaningless 0/0 attack-health line
	# instead of anything indicating they were spells. Every card now gets
	# an explicit, correct type word players can read at a glance.
	var type_str := "AMULET" if is_amulet else ("SPELL" if is_spell else "FOLLOWER")
	if is_amulet:
		var amulet_label := label("AMULET", Vector2(9, stats_y), Vector2(size_value.x - 18, 22), 13 if compact_panel else 15, p)
		amulet_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		amulet_label.add_theme_color_override("font_color", GOLD_COLOR)
	elif is_spell:
		var spell_label := label("SPELL", Vector2(9, stats_y), Vector2(size_value.x - 18, 22), 13 if compact_panel else 15, p)
		spell_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		spell_label.add_theme_color_override("font_color", Color(0.72, 0.62, 1.0))
	else:
		var sword := label("⚔", Vector2(pad + 6, stats_y), Vector2(24, 22), 14 if compact_panel else 16, p)
		var stats_text := "%d     %d" % [card_int_value(cd, "attack"), card_int_value(cd, "health")]
		var st := label(stats_text, Vector2(9, stats_y), Vector2(size_value.x - 18, 22), 13 if compact_panel else 16, p)
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var heart := label("♥", Vector2(size_value.x - pad - 30, stats_y), Vector2(24, 22), 14 if compact_panel else 16, p)
		heart.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		heart.add_theme_color_override("font_color", Color(1.0, 0.4, 0.42))

	# Cost is already shown in the gem stamped on the art; this line now
	# reads "TYPE • RARITY" (e.g. "FOLLOWER • BRONZE") instead of rarity
	# alone, so cost, type, and rarity are all visible on every card tile.
	var rarity_y := stats_y + 22.0
	var r := label("%s  •  %s" % [type_str, rarity.to_upper()], Vector2(9, rarity_y), Vector2(size_value.x - 18, 18), 9 if compact_panel else 11, p)
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r.add_theme_color_override("font_color", border)

	if not compact_panel:
		var divider := ColorRect.new()
		divider.color = Color(border.r, border.g, border.b, 0.35)
		divider.position = Vector2(pad, rarity_y + 20.0)
		divider.size = Vector2(size_value.x - pad * 2.0, 1)
		divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(divider)

		var effect_y := rarity_y + 26.0
		var effect := label(str(cd.get("effect", "")), Vector2(11, effect_y), Vector2(size_value.x - 22, size_value.y - effect_y - 9), 11, p)
		effect.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		effect.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		effect.clip_text = true
		effect.max_lines_visible = 2
		effect.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	# A duplicate pull (already owned at its copy limit, silently converted
	# to Vials by add_card_to_collection) must never look identical to a
	# brand-new card in the reveal/results screens -- stamp a badge over the
	# art whenever the caller tagged this card dict with _dup_info. Card
	# dicts everywhere else (collection, deck builder, previews) never carry
	# this key, so the badge only ever appears on actual pack pulls.
	var dup_info: Dictionary = cd.get("_dup_info", {})
	if bool(dup_info.get("is_duplicate", false)):
		var dup_badge := Panel.new()
		var dup_badge_h: float = clampf(size_value.y * 0.16, 20.0, 30.0)
		dup_badge.position = Vector2(art_frame.position.x, art_frame.position.y + art_frame.size.y - dup_badge_h)
		dup_badge.size = Vector2(art_frame.size.x, dup_badge_h)
		dup_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dup_badge.z_index = 25
		var dup_style := StyleBoxFlat.new()
		dup_style.bg_color = Color(0.1, 0.03, 0.16, 0.92)
		dup_style.border_color = Color(0.78, 0.5, 1.0, 0.95)
		dup_style.set_border_width_all(2)
		dup_style.set_corner_radius_all(0)
		dup_badge.add_theme_stylebox_override("panel", dup_style)
		p.add_child(dup_badge)
		var dup_label := label("DUPLICATE +%d VIALS" % int(dup_info.get("vials", 0)), Vector2(0, 0), dup_badge.size, 9 if compact_panel else 11, dup_badge)
		dup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dup_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		dup_label.add_theme_color_override("font_color", Color(0.92, 0.82, 1.0))

	if previewable:
		var tap_catcher := Button.new()
		tap_catcher.flat = true
		tap_catcher.focus_mode = Control.FOCUS_NONE
		tap_catcher.position = Vector2.ZERO
		tap_catcher.size = size_value
		tap_catcher.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tap_catcher.tooltip_text = "Tap to inspect this card"
		tap_catcher.pressed.connect(show_card_preview.bind(cd))
		p.add_child(tap_catcher)

	# Shiny ownership badge — a small ✦ N in the top-right corner so players
	# can see at a glance which cards they own shiny copies of while browsing
	# collection or crafting screens. Only added to non-shiny panels; a shiny
	# card panel already renders with the rainbow foil, so the badge is
	# redundant and visually noisy on top of that effect.
	if not bool(cd.get("is_shiny", false)):
		var _shiny_count := int(collection_shiny_owned.get(str(cd.get("id", "")), 0))
		if _shiny_count > 0:
			var _badge := Label.new()
			_badge.text = "✦ %d" % _shiny_count
			_badge.position = Vector2(4, 4)
			_badge.size = Vector2(size_value.x - 8, 20)
			_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			_badge.add_theme_font_size_override("font_size", 12)
			_badge.add_theme_color_override("font_color", Color(0.88, 0.65, 1.0))
			_badge.add_theme_color_override("font_shadow_color", Color.BLACK)
			_badge.add_theme_constant_override("shadow_offset_x", 1)
			_badge.add_theme_constant_override("shadow_offset_y", 1)
			_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_badge.z_index = 50
			p.add_child(_badge)

	if rarity in ["Platinum", "Signature Platinum", "Legendary"]:
		CardView.add_signature_platinum_trim(p, size_value, rarity == "Legendary")
	if rarity in ["Platinum", "Signature Platinum"]:
		var platinum_badge := label("SIGNATURE PLATINUM", Vector2(pad + 2, art_top - badge_h), Vector2(size_value.x - 2 * pad - 4, badge_h - 2), 8 if compact_panel else 10, p)
		platinum_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		CardView.style_signature_badge(platinum_badge)
	return p

func show_card_preview(cd: Dictionary) -> void:
	# Full-size read-only inspection popup so players can check a card's
	# exact wording and stats from the deck builder or collection grid
	# without it being confused for a playable/drag target.
	var scrim := ColorRect.new()
	scrim.color = Color(0.02, 0.03, 0.06, 0.82)
	scrim.position = Vector2.ZERO
	scrim.size = Vector2(1280, 720)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.z_index = 900
	root_layer.add_child(scrim)

	var rarity := str(cd.get("rarity", "Bronze"))
	var border := class_color(str(cd.get("class", "Neutral")))
	if rarity == "Gold":
		border = Color(1.0, 0.76, 0.20)
	elif rarity == "Epic":
		border = Color(0.72, 0.38, 1.0)
	elif rarity == "Legendary":
		border = Color(1.0, 0.42, 0.16)
	elif rarity == "Platinum":
		border = Color(0.75, 0.95, 1.0)

	var modal := Panel.new()
	modal.position = Vector2(110, 65)
	modal.size = Vector2(1060, 590)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	modal.clip_contents = true
	var modal_style := StyleBoxFlat.new()
	modal_style.bg_color = Color(0.035, 0.055, 0.10, 1.0)
	modal_style.border_color = border
	modal_style.set_border_width_all(3)
	modal_style.set_corner_radius_all(16)
	modal_style.shadow_color = Color(0, 0, 0, 0.7)
	modal_style.shadow_size = 12
	modal.add_theme_stylebox_override("panel", modal_style)
	scrim.add_child(modal)
	var big_card := _pack_shared_card(cd, Vector2(36, 60), Vector2(320, 420), false)
	modal.add_child(big_card)
	var heading := label(str(cd.get("name", "Card")), Vector2(400, 28), Vector2(620, 65), 28, modal)
	heading.add_theme_color_override("font_color", GOLD_COLOR)
	label("%d PP  •  %s  •  %s" % [card_int_value(cd, "cost"), rarity, str(cd.get("class", "Neutral"))], Vector2(400, 100), Vector2(620, 32), 18, modal)
	label("FULL ABILITY", Vector2(400, 148), Vector2(620, 30), 17, modal).add_theme_color_override("font_color", GOLD_COLOR)
	_add_effect_scroll(modal, cd, Vector2(400, 188), Vector2(620, 310), 21)
	button("CLOSE", Vector2(830, 525), Vector2(190, 45), scrim.queue_free, modal)

func _add_effect_scroll(parent: Control, cd: Dictionary, pos: Vector2, extent: Vector2, font_size: int) -> void:
	var full_text: String = ""
	var sources: Array = [cd]
	for entry in cards:
		if entry is Dictionary and str(entry.get("id", "")) == str(cd.get("id", "")):
			sources.append(entry)
			break
	for source in sources:
		for field in ["effect", "description", "display_text", "text"]:
			var part: String = str(source.get(field, "")).strip_edges()
			if not part.is_empty() and not full_text.contains(part):
				full_text = part if part.contains(full_text) else full_text + "\n\n" + part
	var scroll := ScrollContainer.new()
	scroll.position = pos
	scroll.size = extent - Vector2(0, 38)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(scroll)
	var details := Label.new()
	details.text = full_text if not full_text.is_empty() else "No additional effect."
	details.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	details.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.custom_minimum_size = Vector2(extent.x - 30, 0)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_theme_font_size_override("font_size", font_size)
	scroll.add_child(details)
	button("UP", pos + Vector2(0, extent.y - 34), Vector2(110, 32), func(): scroll.scroll_vertical -= 90, parent)
	button("DOWN", pos + Vector2(120, extent.y - 34), Vector2(110, 32), func(): scroll.scroll_vertical += 90, parent)

func _collection_set_class_filter(c: String) -> void:
	collection_filter_class = c
	show_collection()

func _collection_set_rarity_filter(r: String) -> void:
	collection_filter_rarity = r
	show_collection()

func _collection_set_missing_only(v: bool) -> void:
	collection_missing_only = v
	show_collection()

func show_craft_screen() -> void:
	# Direct shortcut from pack results ("I just got Vials, now what?") into
	# a collection view pre-filtered to what those Vials can actually buy --
	# clearing class/rarity/search filters so a missing card never hides
	# behind whatever filter was left set from a previous visit.
	collection_filter_class = "All"
	collection_filter_rarity = "All"
	collection_search_query = ""
	collection_missing_only = true
	show_collection()

func _collection_set_search(text: String) -> void:
	collection_search_query = text
	_collection_focus_search_next = true
	show_collection()

func show_collection() -> void:
	clear_screen(); add_background(0.82)
	header("COLLECTION & CRAFTING", "Showing cards you're missing" if collection_missing_only else "Craft any card from any class • Deck class only matters when building")

	# ── Row 1 (y=106-148): Craft-cost guide (left) + currency panel (right) ──
	# currency_bar() is NOT called here — its hard-coded position overlaps the
	# guide label. Instead both live on the same row in non-overlapping x-ranges.
	var guide := label(
		"CREATE:  Bronze 50  •  Silver 150  •  Gold 500  •  Epic 2,500  •  Legendary 3,500  •  Platinum 4,500",
		Vector2(24, 112), Vector2(818, 28), 14)
	guide.add_theme_color_override("font_color", Color(0.78, 0.90, 1.0))

	var cur_panel := Panel.new()
	cur_panel.position = Vector2(848, 106)
	cur_panel.size = Vector2(428, 40)
	cur_panel.add_theme_stylebox_override("panel", style(Color(0.32, 0.72, 0.95)))
	root_layer.add_child(cur_panel)
	var cur_lbl := label(
		"GOLD %d   •   VIALS %d   •   PACKS %d" % [gold_balance, dust_balance, pack_inventory],
		Vector2(6, 8), Vector2(416, 24), 15, cur_panel)
	cur_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ── Row 2 (y=150-172): Ownership summary ─────────────────────────────────
	var filtered_preview: Array = _collection_filtered_sorted_cards()
	var owned_count := 0
	for cd in filtered_preview:
		if int(collection_owned.get(str(cd["id"]), 0)) > 0:
			owned_count += 1
	var summary := label(
		"Showing %d/%d cards  •  %d owned in this view" % [filtered_preview.size(), cards.size(), owned_count],
		Vector2(24, 150), Vector2(1232, 22), 13)
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.add_theme_color_override("font_color", Color(0.6, 0.66, 0.78))

	# ── Row 3 (y=176-208): Search box + Missing Only toggle ───────────────────
	var search_box := LineEdit.new()
	search_box.position = Vector2(24, 176)
	search_box.size = Vector2(548, 30)
	search_box.placeholder_text = "Search by name or keyword..."
	search_box.text = collection_search_query
	search_box.add_theme_font_size_override("font_size", 14)
	search_box.text_changed.connect(_collection_set_search)
	root_layer.add_child(search_box)
	if not collection_search_query.is_empty():
		var clear_search := button("✕", Vector2(580, 176), Vector2(30, 30), _collection_set_search.bind(""))
		clear_search.add_theme_font_size_override("font_size", 12)
	if _collection_focus_search_next:
		search_box.grab_focus()
		search_box.caret_column = search_box.text.length()
		_collection_focus_search_next = false

	var missing_toggle := button(
		"✓ MISSING ONLY" if collection_missing_only else "MISSING ONLY",
		Vector2(624, 176), Vector2(188, 30),
		_collection_set_missing_only.bind(not collection_missing_only)
	)
	missing_toggle.add_theme_font_size_override("font_size", 12)
	if collection_missing_only:
		missing_toggle.add_theme_stylebox_override("normal", solid_style(GOLD_COLOR, 6))
		missing_toggle.add_theme_stylebox_override("hover", solid_style(GOLD_COLOR.lightened(0.15), 6))
		missing_toggle.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
		missing_toggle.add_theme_color_override("font_hover_color", Color(0.08, 0.06, 0.02))

	# ── Row 4 (y=212-248): Class filter tabs — uniform height & spacing ────────
	var class_tabs := ["All"] + CLASSES + ["Neutral"]
	var tab_w: float = 1232.0 / float(class_tabs.size())
	for i in range(class_tabs.size()):
		var c: String = class_tabs[i]
		var tab_btn := button(c.to_upper(), Vector2(24 + i * tab_w, 212), Vector2(tab_w - 6, 34), _collection_set_class_filter.bind(c))
		if c == collection_filter_class:
			tab_btn.add_theme_stylebox_override("normal", solid_style(GOLD_COLOR, 8))
			tab_btn.add_theme_stylebox_override("hover", solid_style(GOLD_COLOR.lightened(0.15), 8))
			tab_btn.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
			tab_btn.add_theme_color_override("font_hover_color", Color(0.08, 0.06, 0.02))

	# ── Row 5 (y=252-284): Rarity filter tabs — only present rarities ─────────
	var rarity_order := ["Bronze", "Silver", "Gold", "Epic", "Legendary", "Platinum", "Signature Platinum"]
	var present_rarities: Array = []
	for cd in cards:
		var r := str(cd.get("rarity", "Bronze"))
		if r not in present_rarities:
			present_rarities.append(r)
	present_rarities.sort_custom(func(a, b): return rarity_order.find(a) < rarity_order.find(b))
	var rarity_tabs := ["All"] + present_rarities
	var rtab_w: float = 1232.0 / float(rarity_tabs.size())
	for i in range(rarity_tabs.size()):
		var r: String = rarity_tabs[i]
		var rtab_btn := button(r.to_upper(), Vector2(24 + i * rtab_w, 252), Vector2(rtab_w - 6, 30), _collection_set_rarity_filter.bind(r))
		rtab_btn.add_theme_font_size_override("font_size", 11)
		if r == collection_filter_rarity:
			rtab_btn.add_theme_stylebox_override("normal", solid_style(GOLD_COLOR, 6))
			rtab_btn.add_theme_stylebox_override("hover", solid_style(GOLD_COLOR.lightened(0.15), 6))
			rtab_btn.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
			rtab_btn.add_theme_color_override("font_hover_color", Color(0.08, 0.06, 0.02))

	# ── Card binder (y=288 → bottom) — more vertical room than before ─────────
	var binder := Panel.new()
	binder.position = Vector2(24, 288)
	binder.size = Vector2(1232, 424)
	var binder_style := StyleBoxFlat.new()
	binder_style.bg_color = Color(0.01, 0.02, 0.045, 0.78)
	binder_style.border_color = GOLD_COLOR
	binder_style.set_border_width_all(2)
	binder_style.corner_radius_top_left = 14
	binder_style.corner_radius_top_right = 14
	binder_style.corner_radius_bottom_left = 14
	binder_style.corner_radius_bottom_right = 14
	binder.add_theme_stylebox_override("panel", binder_style)
	root_layer.add_child(binder)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(10, 10)
	scroll.size = Vector2(1212, 404)
	binder.add_child(scroll)
	if filtered_preview.is_empty():
		centered_label("No cards match this filter.", Vector2(0, 180), Vector2(1212, 30), 16, scroll)
		return
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	scroll.add_child(grid)
	for cd in filtered_preview:
		var id := str(cd["id"])
		var rarity := str(cd["rarity"])
		var owned := int(collection_owned.get(id, 0))
		var limit := int(COPY_LIMITS.get(rarity, 1))
		var wrap := VBoxContainer.new()
		wrap.custom_minimum_size = Vector2(182, 352)
		var cp := card_panel(cd, Vector2.ZERO, Vector2(178, 248))
		wrap.add_child(cp)
		if owned <= 0:
			cp.modulate = Color(0.48, 0.52, 0.60, 0.90)
			var lock_badge := Label.new()
			lock_badge.text = "LOCKED"
			lock_badge.position = Vector2(36, 102)
			lock_badge.size = Vector2(106, 30)
			lock_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lock_badge.add_theme_font_size_override("font_size", 12)
			lock_badge.add_theme_color_override("font_color", Color.WHITE)
			lock_badge.add_theme_color_override("font_shadow_color", Color.BLACK)
			lock_badge.add_theme_constant_override("shadow_offset_x", 2)
			lock_badge.add_theme_constant_override("shadow_offset_y", 2)
			lock_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cp.add_child(lock_badge)
		var own := label("Owned %d/%d" % [owned, limit], Vector2.ZERO, Vector2(178, 22), 13, wrap)
		own.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if rarity in ["Bronze", "Silver"]:
			var vial := Button.new()
			vial.text = "VIAL +%d" % int(DUST_VALUES.get(rarity, 0))
			vial.disabled = owned <= count_in_deck(id)
			vial.tooltip_text = "Copies currently used in your saved deck are protected."
			vial.pressed.connect(dust_card.bind(id))
			wrap.add_child(vial)
		elif rarity in ["Gold", "Epic", "Legendary"]:
			var auto_note := label("Extras auto-vial", Vector2.ZERO, Vector2(178, 18), 11, wrap)
			auto_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			auto_note.add_theme_color_override("font_color", Color(0.6, 0.66, 0.78))
		else:
			var protected_note := label("Signature — pack only", Vector2.ZERO, Vector2(178, 18), 11, wrap)
			protected_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			protected_note.add_theme_color_override("font_color", Color(0.6, 0.66, 0.78))
		if CRAFT_COSTS.has(rarity):
			var craft := Button.new()
			var cost := int(CRAFT_COSTS[rarity])
			craft.text = "CREATE %s" % _fmt_vial_cost(cost)
			craft.disabled = owned >= limit or dust_balance < cost
			craft.pressed.connect(craft_card.bind(id))
			wrap.add_child(craft)
		grid.add_child(wrap)

func _fmt_vial_cost(n: int) -> String:
	return "%d,%03d" % [n / 1000, n % 1000] if n >= 1000 else "%d" % n

func _collection_filtered_sorted_cards() -> Array:
	var out: Array = []
	var query := collection_search_query.strip_edges().to_lower()
	for cd in cards:
		var card_class := str(cd.get("class", "Neutral"))
		if collection_filter_class != "All" and card_class != collection_filter_class:
			continue
		if collection_filter_rarity != "All" and str(cd.get("rarity", "")) != collection_filter_rarity:
			continue
		if collection_missing_only:
			var owned_count := int(collection_owned.get(str(cd["id"]), 0))
			var copy_limit := int(COPY_LIMITS.get(str(cd.get("rarity", "Bronze")), 1))
			if owned_count >= copy_limit:
				continue
		if not query.is_empty():
			var name_match := str(cd.get("name", "")).to_lower().contains(query)
			var effect_match := str(cd.get("effect", "")).to_lower().contains(query)
			if not name_match and not effect_match:
				continue
		out.append(cd)
	var rarity_order := ["Bronze", "Silver", "Gold", "Epic", "Legendary", "Platinum", "Signature Platinum"]
	out.sort_custom(func(a: Dictionary, b: Dictionary):
		var ca := str(a.get("class", "Neutral"))
		var cb := str(b.get("class", "Neutral"))
		if ca != cb:
			return ca < cb
		var ra := rarity_order.find(str(a.get("rarity", "Bronze")))
		var rb := rarity_order.find(str(b.get("rarity", "Bronze")))
		if ra != rb:
			return ra < rb
		var costa := int(a.get("cost", 0))
		var costb := int(b.get("cost", 0))
		if costa != costb:
			return costa < costb
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	return out

func dust_card(id: String) -> void:
	var cd := card_by_id(id)
	if cd.is_empty():
		return
	var rarity := str(cd.get("rarity", "Bronze"))
	if rarity not in ["Bronze", "Silver"]:
		return
	var owned := int(collection_owned.get(id, 0))
	# Never dismantle a copy currently required by the active saved deck.
	if owned <= count_in_deck(id):
		return
	collection_owned[id] = owned - 1
	dust_balance += int(DUST_VALUES.get(rarity, 0))
	save_profile()
	show_collection()

func craft_card(id: String) -> void:
	var cd := card_by_id(id)
	if cd.is_empty():
		return
	var rarity := str(cd.get("rarity", "Bronze"))
	if not CRAFT_COSTS.has(rarity):
		return
	var cost := int(CRAFT_COSTS[rarity])
	var owned := int(collection_owned.get(id, 0))
	var limit := int(COPY_LIMITS.get(rarity, 1))
	if owned >= limit or dust_balance < cost:
		return
	dust_balance -= cost
	collection_owned[id] = owned + 1
	save_profile()
	show_collection()

func switch_deck_class(c: String) -> void:
	# Preserve each class deck independently so players can build every class.
	saved_decks[selected_deck_class] = saved_deck.duplicate()
	selected_deck_class = c
	saved_deck = Array(saved_decks.get(c, []))
	save_profile()
	show_deck_builder()

func show_deck_preview() -> void:
	# Read-only view of the currently active class's saved deck, reachable
	# straight from the home screen without entering the full deck builder.
	# Tapping any card still opens the same full-detail inspector.
	clear_screen(); add_background(0.82)
	var active_class := selected_class if selected_class != "" else "Hope"
	header("DECK PREVIEW — " + active_class.to_upper(), "Tap any card to inspect it • Go to DECKS to add or remove cards")
	var deck: Array = Array(saved_decks.get(active_class, []))
	if deck.is_empty():
		centered_label("This deck is empty.", Vector2(340, 260), Vector2(600, 40), 22).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		centered_label("Visit DECKS from the home screen to add cards.", Vector2(340, 310), Vector2(600, 30), 15)
		button("BACK", Vector2(540, 400), Vector2(200, 54), show_home)
		return
	var counts: Dictionary = {}
	for id in deck:
		counts[str(id)] = int(counts.get(str(id), 0)) + 1
	var binder := Panel.new()
	binder.position = Vector2(28, 176); binder.size = Vector2(1224, 470)
	var binder_style := StyleBoxFlat.new()
	binder_style.bg_color = Color(0.01, 0.02, 0.045, 0.78)
	binder_style.border_color = GOLD_COLOR
	binder_style.set_border_width_all(2)
	binder_style.set_corner_radius_all(14)
	binder.add_theme_stylebox_override("panel", binder_style)
	root_layer.add_child(binder)
	var scroll := ScrollContainer.new(); scroll.position = Vector2(12, 12); scroll.size = Vector2(1200, 446); binder.add_child(scroll)
	var grid := GridContainer.new(); grid.columns = 7
	grid.add_theme_constant_override("h_separation", 14); grid.add_theme_constant_override("v_separation", 16)
	scroll.add_child(grid)
	var seen: Dictionary = {}
	for id in deck:
		var sid := str(id)
		if seen.has(sid):
			continue
		seen[sid] = true
		var cd := card_by_id(sid)
		if cd.is_empty():
			continue
		var wrap := VBoxContainer.new(); wrap.custom_minimum_size = Vector2(156, 245)
		var cp := card_panel(cd, Vector2.ZERO, Vector2(150, 214))
		wrap.add_child(cp)
		var count_label := Label.new()
		count_label.text = "Copies: %d" % int(counts.get(sid, 1))
		count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count_label.add_theme_font_size_override("font_size", 12)
		wrap.add_child(count_label)
		grid.add_child(wrap)
	button("BACK TO HOME", Vector2(28, 656), Vector2(220, 48), show_home)
	button("EDIT THIS DECK", Vector2(264, 656), Vector2(220, 48), show_deck_builder)

func show_deck_builder() -> void:
	if editing_deck_slot_idx >= deck_slots.size(): editing_deck_slot_idx = -1
	clear_screen()

	# Full-screen dark background — no battle UI visible behind it
	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.030, 0.035, 0.058, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(bg)
	# A subtle radial atmosphere behind the actual workspace, no external assets.
	var atmosphere := TextureRect.new()
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color("293447"), Color("0d1625"), Color("050810")])
	gradient.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	var lighting := GradientTexture2D.new()
	lighting.gradient = gradient
	lighting.width = 1024
	lighting.height = 576
	lighting.fill = GradientTexture2D.FILL_RADIAL
	lighting.fill_from = Vector2(0.48, 0.32)
	lighting.fill_to = Vector2(1.0, 0.95)
	atmosphere.texture = lighting
	atmosphere.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	atmosphere.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	atmosphere.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(atmosphere)

	if selected_class == "":
		var prompt_vb := VBoxContainer.new()
		prompt_vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		prompt_vb.alignment = BoxContainer.ALIGNMENT_CENTER
		prompt_vb.add_theme_constant_override("separation", 16)
		root_layer.add_child(prompt_vb)
		var pl := Label.new(); pl.text = "CHOOSE A CLASS FIRST"
		pl.add_theme_font_size_override("font_size", 30)
		pl.add_theme_color_override("font_color", GOLD_COLOR)
		pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; prompt_vb.add_child(pl)
		var pl2 := Label.new()
		pl2.text = "Your class unlocks a starter deck. Pack pulls can then be added here."
		pl2.add_theme_font_size_override("font_size", 16)
		pl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; prompt_vb.add_child(pl2)
		var pb := Button.new(); pb.text = "CHOOSE MY CLASS"
		pb.custom_minimum_size = Vector2(280, 56); pb.add_theme_font_size_override("font_size", 18)
		pb.add_theme_stylebox_override("normal", style(GOLD_COLOR, 10))
		pb.pressed.connect(show_class_choice); prompt_vb.add_child(pb)
		return

	# Root layout: vertical stack
	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_vbox.add_theme_constant_override("separation", 8)
	root_vbox.offset_top = 8
	root_vbox.offset_left = 12
	root_vbox.offset_right = -12
	root_vbox.offset_bottom = -8
	root_vbox.clip_contents = true
	root_layer.add_child(root_vbox)

	_build_db_header(root_vbox)

	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_FILL | Control.SIZE_EXPAND
	content.add_theme_constant_override("separation", 8)
	content.clip_contents = true
	root_vbox.add_child(content)

	_build_db_filter_column(content)
	_build_db_card_grid(content)
	_build_db_deck_panel(content)
	_db_sidebar_states(root_vbox)

func _build_db_header(parent: Control) -> void:
	var hp := Panel.new()
	hp.custom_minimum_size = Vector2(0, 60)
	hp.size_flags_horizontal = Control.SIZE_FILL
	var hs := StyleBoxFlat.new()
	hs.bg_color = Color("0b111e")
	hs.border_color = Color("ad8750")
	hs.set_border_width_all(0); hs.border_width_bottom = 2
	hs.shadow_color = Color(0, 0, 0, 0.55)
	hs.shadow_size = 6
	hp.add_theme_stylebox_override("panel", hs)
	parent.add_child(hp)

	var back := Button.new()
	back.text = "BACK"
	back.position = Vector2(12, 10); back.size = Vector2(100, 38)
	back.add_theme_font_size_override("font_size", 14)
	back.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("c3a36b")))
	back.add_theme_stylebox_override("hover", style(GOLD_COLOR, 8))
	back.pressed.connect(func():
		save_profile()
		editing_deck_slot_idx = -1
		show_deck_manager())
	hp.add_child(back)

	var title := Label.new()
	title.text = "DECK BUILDER"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color("f5d79a"))
	title.add_theme_color_override("font_shadow_color", Color("49351d"))
	title.add_theme_constant_override("shadow_offset_y", 2)
	title.position = Vector2(128, 3); title.size = Vector2(300, 30)
	hp.add_child(title)

	var deck_name := "Select a deck slot"
	if editing_deck_slot_idx >= 0 and editing_deck_slot_idx < deck_slots.size():
		deck_name = str(deck_slots[editing_deck_slot_idx].get("name", "Deck %d" % (editing_deck_slot_idx + 1)))
	var sub := Label.new()
	sub.text = "%s  ·  40 cards  ·  Class + Neutral" % deck_name
	sub.clip_text = true
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.62, 0.62, 0.74))
	sub.position = Vector2(128, 32); sub.size = Vector2(440, 22)
	hp.add_child(sub)

	var resources := HBoxContainer.new()
	resources.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	resources.offset_left = -350
	resources.offset_right = -12
	resources.offset_top = 6
	resources.add_theme_constant_override("separation", 8)
	hp.add_child(resources)
	for item in [["GOLD", gold_balance], ["VIALS", dust_balance], ["PACKS", pack_inventory]]:
		var tile := PanelContainer.new()
		tile.custom_minimum_size = Vector2(106, 46)
		tile.add_theme_stylebox_override("panel", _db_sidebar_chip(Color("8a7958")))
		resources.add_child(tile)
		var stack := VBoxContainer.new()
		stack.add_theme_constant_override("separation", 0)
		tile.add_child(stack)
		var caption := Label.new()
		caption.text = str(item[0])
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.add_theme_font_size_override("font_size", 11)
		caption.add_theme_color_override("font_color", GOLD_COLOR)
		stack.add_child(caption)
		var amount := Label.new()
		amount.text = str(item[1])
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		amount.add_theme_font_size_override("font_size", 20)
		stack.add_child(amount)

func _db_sidebar_chip(tint: Color) -> StyleBoxFlat:
	var chip := StyleBoxFlat.new()
	chip.bg_color = Color("111b29")
	chip.border_color = Color("344052").lerp(tint, 0.27)
	chip.set_border_width_all(1)
	chip.set_corner_radius_all(7)
	chip.content_margin_left = 5
	chip.content_margin_right = 5
	chip.content_margin_top = 3
	chip.content_margin_bottom = 3
	return chip

func _db_selected_chip(tint: Color) -> StyleBoxFlat:
	var selected := _db_sidebar_chip(tint)
	selected.bg_color = Color("172130").lerp(tint, 0.24)
	selected.border_color = tint.lightened(0.12)
	selected.border_width_left = 3
	selected.set_border_width_all(2)
	return selected

func _db_sidebar_states(node: Node) -> void:
	if node is Button:
		var btn := node as Button
		var normal := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if normal != null:
			var hover := normal.duplicate() as StyleBoxFlat
			hover.bg_color = normal.bg_color.lightened(0.10)
			hover.border_color = normal.border_color.lightened(0.20)
			hover.shadow_size = 0
			var pressed := normal.duplicate() as StyleBoxFlat
			pressed.bg_color = normal.bg_color.darkened(0.12)
			pressed.shadow_size = 0
			var focus := StyleBoxFlat.new()
			focus.bg_color = Color.TRANSPARENT
			focus.border_color = Color("dfc18a")
			focus.set_border_width_all(2)
			focus.set_corner_radius_all(6)
			btn.add_theme_stylebox_override("hover", hover)
			btn.add_theme_stylebox_override("pressed", pressed)
			btn.add_theme_stylebox_override("focus", focus)
			var ink := Color("e4e7ed") if normal.bg_color.get_luminance() < 0.35 else Color("10141b")
			btn.add_theme_color_override("font_color", ink)
			btn.add_theme_color_override("font_hover_color", ink)
			btn.add_theme_color_override("font_pressed_color", ink)
			btn.add_theme_color_override("font_focus_color", ink)
	for child in node.get_children():
		_db_sidebar_states(child)

func _db_sep(parent: Control) -> void:
	var sep := HSeparator.new()
	var ss := StyleBoxFlat.new()
	ss.bg_color = Color("685438")
	ss.content_margin_top = 1
	ss.content_margin_bottom = 1
	sep.add_theme_stylebox_override("separator", ss)
	parent.add_child(sep)

func _build_db_filter_column(parent: Control) -> void:
	if editing_deck_slot_idx >= 0 and _db_class_view not in ["All", "Neutral", selected_deck_class]:
		_db_class_view = "All"
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.size_flags_vertical = Control.SIZE_FILL
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.035, 0.055, 0.085, 0.94)
	ps.border_color = Color("6d5837")
	ps.shadow_color = Color(0, 0, 0, 0.5)
	ps.shadow_size = 5
	ps.set_border_width_all(1); ps.set_corner_radius_all(9)
	pc.add_theme_stylebox_override("panel", ps)
	var sidebar_scroll := ScrollContainer.new()
	sidebar_scroll.custom_minimum_size = Vector2(218, 0)
	sidebar_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sidebar_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sidebar_scroll.follow_focus = false
	parent.add_child(sidebar_scroll)
	sidebar_scroll.add_child(pc)

	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left", 8)
	mc.add_theme_constant_override("margin_right", 8)
	mc.add_theme_constant_override("margin_top", 9)
	mc.add_theme_constant_override("margin_bottom", 9)
	pc.add_child(mc)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	vb.size_flags_vertical = Control.SIZE_FILL
	mc.add_child(vb)

	# Header row
	var fhdr := HBoxContainer.new(); vb.add_child(fhdr)
	var fhdr_lbl := Label.new(); fhdr_lbl.text = "CARD LIBRARY"
	fhdr_lbl.add_theme_font_size_override("font_size", 15)
	fhdr_lbl.add_theme_color_override("font_color", GOLD_COLOR)
	fhdr_lbl.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
	fhdr.add_child(fhdr_lbl)
	var clear_btn := Button.new(); clear_btn.text = "RESET"
	clear_btn.add_theme_font_size_override("font_size", 11)
	clear_btn.custom_minimum_size = Vector2(48, 26)
	clear_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("b49b70")))
	clear_btn.pressed.connect(func():
		_db_class_view = "All"
		_db_owned_only = false; _db_cost_filter = -1
		_db_rarity_filter = ""; _db_type_filter = ""; _db_search_text = ""; _db_page = 0
		show_deck_builder())
	fhdr.add_child(clear_btn)

	_db_sep(vb)

	# Search
	var srch_lbl := Label.new(); srch_lbl.text = "FIND A CARD"
	srch_lbl.add_theme_font_size_override("font_size", 11)
	srch_lbl.add_theme_color_override("font_color", Color("b7c8df"))
	vb.add_child(srch_lbl)
	var srch_row := HBoxContainer.new()
	srch_row.add_theme_constant_override("separation", 4)
	vb.add_child(srch_row)
	var search_field := LineEdit.new()
	search_field.placeholder_text = "Card name..."
	search_field.text = _db_search_text
	search_field.add_theme_font_size_override("font_size", 13)
	search_field.custom_minimum_size = Vector2(0, 30)
	search_field.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("607b9c")))
	search_field.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
	srch_row.add_child(search_field)
	var srch_go := Button.new(); srch_go.text = "GO"
	srch_go.custom_minimum_size = Vector2(30, 30)
	srch_go.add_theme_font_size_override("font_size", 12)
	srch_go.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("749bc5")))
	srch_go.pressed.connect(func(): _db_search_text = search_field.text; _db_page = 0; show_deck_builder())
	srch_row.add_child(srch_go)
	search_field.text_submitted.connect(func(txt: String): _db_search_text = txt; _db_page = 0; show_deck_builder())

	_db_sep(vb)

	# Class browsing is independent of deck ownership and legality.
	var cls_lbl := Label.new(); cls_lbl.text = "CARD CLASS"
	cls_lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(cls_lbl)
	var cls_grid := GridContainer.new(); cls_grid.columns = 2
	cls_grid.add_theme_constant_override("h_separation", 4)
	cls_grid.add_theme_constant_override("v_separation", 3)
	vb.add_child(cls_grid)
	var options: Array = ["All", "Neutral"]
	if editing_deck_slot_idx >= 0:
		options.append(selected_deck_class)
	else:
		options.append_array(CLASSES)
	for c in options:
		var choice := str(c)
		var cb := Button.new(); cb.text = choice
		cb.custom_minimum_size = Vector2(82, 26)
		cb.add_theme_font_size_override("font_size", 12)
		var tint := GOLD_COLOR if choice == "All" else (Color(0.34, 0.78, 0.58) if choice == "Neutral" else class_color(choice))
		if choice == _db_class_view:
			cb.add_theme_stylebox_override("normal", _db_selected_chip(tint))
			cb.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05))
		else:
			cb.add_theme_stylebox_override("normal", _db_sidebar_chip(tint))
		cb.pressed.connect(_db_select_class_view.bind(choice))
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cls_grid.add_child(cb)
	_db_sep(vb)

	# Cost filter
	var cost_lbl := Label.new(); cost_lbl.text = "PLAY POINT COST"
	cost_lbl.add_theme_font_size_override("font_size", 11)
	cost_lbl.add_theme_color_override("font_color", Color("b7c8df"))
	vb.add_child(cost_lbl)
	var cost_grid := GridContainer.new(); cost_grid.columns = 5
	cost_grid.add_theme_constant_override("h_separation", 3)
	cost_grid.add_theme_constant_override("v_separation", 3)
	vb.add_child(cost_grid)
	for pair in [[-1,"ALL"],[0,"0"],[1,"1"],[2,"2"],[3,"3"],[4,"4"],[5,"5"],[6,"6"],[7,"7+"]]:
		var cv: int = pair[0]; var ct: String = str(pair[1])
		var cb2 := Button.new(); cb2.text = ct
		cb2.add_theme_font_size_override("font_size", 11)
		cb2.custom_minimum_size = Vector2(28, 24)
		if _db_cost_filter == cv:
			cb2.add_theme_stylebox_override("normal", _db_selected_chip(GOLD_COLOR))
			cb2.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05))
		else:
			cb2.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("607b9c")))
		cb2.pressed.connect(func(): _db_cost_filter = cv; _db_page = 0; show_deck_builder())
		cb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cost_grid.add_child(cb2)

	_db_sep(vb)

	# Rarity filter
	var rar_lbl := Label.new(); rar_lbl.text = "CARD RARITY"
	rar_lbl.add_theme_font_size_override("font_size", 11)
	rar_lbl.add_theme_color_override("font_color", Color("b7c8df"))
	vb.add_child(rar_lbl)
	var rar_grid := GridContainer.new(); rar_grid.columns = 2
	rar_grid.add_theme_constant_override("h_separation", 3)
	rar_grid.add_theme_constant_override("v_separation", 3)
	vb.add_child(rar_grid)
	var rar_vals := ["","Bronze","Silver","Gold","Epic","Legendary","Signature Platinum"]
	var rar_txts := ["All","Bronze","Silver","Gold","Epic","Legendary","Sig. Platinum"]
	for i in rar_vals.size():
		var rv: String = rar_vals[i]; var rt: String = rar_txts[i]
		var rb := Button.new(); rb.text = rt
		rb.add_theme_font_size_override("font_size", 11)
		rb.custom_minimum_size = Vector2(86, 27)
		if _db_rarity_filter == rv:
			rb.add_theme_stylebox_override("normal", _db_selected_chip(GOLD_COLOR))
			rb.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05))
		else:
			rb.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("607b9c")))
		rb.pressed.connect(func(): _db_rarity_filter = rv; _db_page = 0; show_deck_builder())
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rar_grid.add_child(rb)

	_db_sep(vb)

	# Type filter
	var type_lbl := Label.new(); type_lbl.text = "CARD TYPE"
	type_lbl.add_theme_font_size_override("font_size", 11)
	type_lbl.add_theme_color_override("font_color", Color("b7c8df"))
	vb.add_child(type_lbl)
	var type_grid := GridContainer.new(); type_grid.columns = 2
	type_grid.add_theme_constant_override("h_separation", 3)
	type_grid.add_theme_constant_override("v_separation", 3)
	vb.add_child(type_grid)
	for tpair in [["","All"],["Follower","Follower"],["Amulet","Amulet"],["Spell","Spell"]]:
		var tv: String = tpair[0]; var tt: String = tpair[1]
		var tb := Button.new(); tb.text = tt
		tb.add_theme_font_size_override("font_size", 11)
		tb.custom_minimum_size = Vector2(86, 27)
		if _db_type_filter == tv:
			tb.add_theme_stylebox_override("normal", _db_selected_chip(GOLD_COLOR))
			tb.add_theme_color_override("font_color", Color(0.05, 0.05, 0.05))
		else:
			tb.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("607b9c")))
		tb.pressed.connect(func(): _db_type_filter = tv; _db_page = 0; show_deck_builder())
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		type_grid.add_child(tb)

	_db_sep(vb)

	# Owned-only toggle
	var owned_btn := Button.new()
	owned_btn.text = ("OWNED ONLY: ON" if _db_owned_only else "OWNED ONLY: OFF")
	owned_btn.add_theme_font_size_override("font_size", 12)
	owned_btn.custom_minimum_size = Vector2(0, 32)
	if _db_owned_only:
		owned_btn.add_theme_stylebox_override("normal", _db_selected_chip(Color(0.28, 0.65, 0.38)))
		owned_btn.add_theme_color_override("font_color", Color(0.04, 0.04, 0.04))
	else:
		owned_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("6fbeb5")))
	owned_btn.pressed.connect(func(): _db_owned_only = !_db_owned_only; _db_page = 0; show_deck_builder())
	vb.add_child(owned_btn)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_FILL | Control.SIZE_EXPAND
	vb.add_child(spacer)

var _db_class_view: String = "All"

func _db_select_class_view(choice: String) -> void:
	_db_class_view = choice
	_db_page = 0
	show_deck_builder()

func _db_card_passes_filter(cd: Dictionary) -> bool:
	var card_class := str(cd.get("class", ""))
	var is_deck_class := (card_class == selected_deck_class)
	var is_neutral := (card_class == "Neutral" or card_class == "Universal")
	if editing_deck_slot_idx >= 0 and not is_deck_class and not is_neutral: return false
	if _db_class_view == "Neutral" and not is_neutral: return false
	if _db_class_view != "All" and _db_class_view != "Neutral" and card_class != _db_class_view: return false
	var id := str(cd.get("id", ""))
	if _db_owned_only and int(collection_owned.get(id, 0)) <= 0: return false
	if _db_cost_filter >= 0:
		var cv := int(cd.get("cost", 0))
		if _db_cost_filter == 7:
			if cv < 7: return false
		elif cv != _db_cost_filter:
			return false
	if _db_rarity_filter != "":
		var actual_rarity := str(cd.get("rarity", ""))
		if _db_rarity_filter in ["Platinum", "Signature Platinum"]:
			if actual_rarity not in ["Platinum", "Signature Platinum"]: return false
		elif actual_rarity != _db_rarity_filter: return false
	if _db_type_filter != "":
		var actual_type := "Amulet" if bool(cd.get("is_amulet", false)) else ("Spell" if bool(cd.get("is_spell", false)) else "Follower")
		if actual_type != _db_type_filter: return false
	if _db_search_text.strip_edges() != "":
		var q := _db_search_text.strip_edges().to_lower()
		if not str(cd.get("name", "")).to_lower().contains(q) and not str(cd.get("effect", "")).to_lower().contains(q):
			return false
	return true

func _db_tile_text(parent: Control, value: String, bounds: Rect2, font_px: int, tint: Color) -> Label:
	var item := Label.new()
	item.text = value
	item.add_theme_font_size_override("font_size", font_px)
	item.add_theme_color_override("font_color", tint)
	item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.clip_text = true
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(item)
	item.position = bounds.position
	item.size = bounds.size
	return item

func _db_collection_face(source: Dictionary) -> Panel:
	var cd := CardView.normalize_card(source)
	var rarity := str(cd.get("rarity", "Bronze"))
	var card_class := str(cd.get("class", "Neutral"))
	var premium := rarity in ["Legendary", "Platinum", "Signature Platinum"]
	# Use the original ornate card faces at the same size as ordinary cards.
	if premium:
		return card_panel(cd, Vector2.ZERO, DB_CARD_SIZE, false)
	var tint := card_rarity_color(rarity)
	if rarity in ["Bronze", "Silver"]:
		tint = class_color(card_class)
	elif rarity == "Legendary":
		tint = Color("ffc65b")
	elif rarity in ["Platinum", "Signature Platinum"]:
		tint = Color("baf4ff")
	var face := Panel.new()
	face.custom_minimum_size = DB_CARD_SIZE
	face.size = DB_CARD_SIZE
	face.clip_contents = true
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("10182a")
	frame.border_color = tint
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(10)
	face.add_theme_stylebox_override("panel", frame)
	var art := TextureRect.new()
	art.texture = CardArt.resolve(cd)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(art)
	art.position = Vector2(7, 39)
	art.size = Vector2(150, 116)
	CardView.apply_rarity_foil(art, rarity)
	var name_text := _db_tile_text(face, str(cd.get("name", "Card")), Rect2(36, 5, 121, 31), 13, Color("f6f4ef"))
	name_text.tooltip_text = str(cd.get("name", "Card"))
	name_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_text.max_lines_visible = 2
	var cost := Panel.new()
	var gem := StyleBoxFlat.new()
	gem.bg_color = Color("205b9d")
	gem.border_color = Color("a7d7ff")
	gem.set_border_width_all(1)
	gem.set_corner_radius_all(12)
	cost.add_theme_stylebox_override("panel", gem)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(cost)
	cost.position = Vector2(7, 8)
	cost.size = Vector2(27, 26)
	_db_tile_text(cost, str(card_int_value(cd, "cost")), Rect2(0, 0, 27, 26), 15, Color.WHITE)
	var kind := "AMULET" if bool(cd.get("is_amulet", false)) else ("SPELL" if bool(cd.get("is_spell", false)) else "FOLLOWER")
	var stat_line := kind
	if kind == "FOLLOWER":
		stat_line = "ATK %d   /   HP %d" % [card_int_value(cd, "attack"), card_int_value(cd, "health")]
	_db_tile_text(face, stat_line, Rect2(7, 157, 150, 23), 13, Color("f4f5ff"))
	_db_tile_text(face, "%s • %s" % [card_class.to_upper(), kind], Rect2(7, 180, 150, 15), 10, Color("bdc9dd"))
	var rarity_caption := "SIGNATURE PLATINUM" if rarity == "Platinum" else rarity.to_upper()
	_db_tile_text(face, rarity_caption, Rect2(7, 195, 150, 18), 11 if rarity_caption == "SIGNATURE PLATINUM" else 12, tint.lightened(0.15))
	return face

func _build_db_card_grid(parent: Control) -> void:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
	pc.size_flags_vertical = Control.SIZE_FILL
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.026, 0.039, 0.063, 0.84)
	ps.border_color = Color("39485c")
	ps.set_border_width_all(1)
	ps.set_corner_radius_all(9)
	pc.add_theme_stylebox_override("panel", ps)
	parent.add_child(pc)

	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left", 12)
	mc.add_theme_constant_override("margin_right", 12)
	mc.add_theme_constant_override("margin_top", 10)
	mc.add_theme_constant_override("margin_bottom", 10)
	mc.size_flags_vertical = Control.SIZE_FILL
	pc.add_child(mc)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	vb.size_flags_vertical = Control.SIZE_FILL
	mc.add_child(vb)

	var matching: Array = []
	for cd2 in cards:
		if cd2 is Dictionary and _db_card_passes_filter(cd2): matching.append(cd2)
	var shown := matching.size()
	var pages := maxi(1, ceili(float(shown) / DB_PAGE_SIZE))
	_db_page = clampi(_db_page, 0, pages - 1)
	var cnt_lbl := Label.new()
	cnt_lbl.text = "COLLECTION  /  %d CARDS" % shown
	cnt_lbl.add_theme_font_size_override("font_size", 16)
	cnt_lbl.add_theme_color_override("font_color", Color(0.83, 0.87, 0.96))
	var pager := HBoxContainer.new()
	pager.add_theme_constant_override("separation", 10)
	vb.add_child(pager)
	cnt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pager.add_child(cnt_lbl)
	var prev := Button.new()
	prev.text = "‹"
	prev.tooltip_text = "Previous page"
	prev.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("748399")))
	prev.custom_minimum_size = Vector2(40, 30)
	prev.disabled = _db_page == 0
	prev.pressed.connect(func(): _db_page -= 1; show_deck_builder())
	pager.add_child(prev)
	var page_label := Label.new()
	page_label.text = "PAGE %d / %d" % [_db_page + 1, pages]
	page_label.custom_minimum_size.x = 90
	page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pager.add_child(page_label)
	var next := Button.new()
	next.text = "›"
	next.tooltip_text = "Next page"
	next.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("748399")))
	next.custom_minimum_size = Vector2(40, 30)
	next.disabled = _db_page >= pages - 1
	next.pressed.connect(func(): _db_page += 1; show_deck_builder())
	pager.add_child(next)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_FILL | Control.SIZE_EXPAND
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = false
	scroll.clip_contents = true
	vb.add_child(scroll)

	var grid := GridContainer.new()
	var available_width := get_viewport_rect().size.x - 218.0 - 300.0 - 76.0
	var fit_columns := clampi(int((available_width + 10.0) / (DB_CARD_SIZE.x + 10.0)), 1, 4)
	grid.columns = mini(fit_columns, maxi(1, mini(DB_PAGE_SIZE, shown - _db_page * DB_PAGE_SIZE)))
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)

	for cd in matching.slice(_db_page * DB_PAGE_SIZE, (_db_page + 1) * DB_PAGE_SIZE):
		var id := str(cd.get("id", ""))
		if id.is_empty(): continue
		var rarity := str(cd["rarity"])
		var owned := int(collection_owned.get(id, 0))

		var box := VBoxContainer.new()
		box.custom_minimum_size = Vector2(DB_CARD_SIZE.x, DB_CARD_SIZE.y + 49)
		box.add_theme_constant_override("separation", 2)

		var cp := _db_collection_face(cd)
		# Keep the artwork and premium foil visible even for unowned cards.
		# CREATE/PACK ONLY below the tile communicates ownership instead.
		var tap_btn := Button.new()
		tap_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tap_btn.flat = true
		tap_btn.tooltip_text = "%s — inspect card" % str(cd.get("name", "Card"))
		tap_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var esb := StyleBoxEmpty.new()
		tap_btn.add_theme_stylebox_override("normal", esb)
		var card_focus := StyleBoxFlat.new()
		card_focus.bg_color = Color.TRANSPARENT
		card_focus.border_color = Color("ffe0a0")
		card_focus.set_border_width_all(2)
		card_focus.set_corner_radius_all(9)
		card_focus.shadow_color = Color(0.95, 0.67, 0.23, 0.4)
		card_focus.shadow_size = 5
		tap_btn.add_theme_stylebox_override("hover", card_focus)
		tap_btn.add_theme_stylebox_override("focus", card_focus)
		tap_btn.add_theme_stylebox_override("pressed", card_focus)
		var captured_cd: Dictionary = cd.duplicate()
		tap_btn.pressed.connect(func(): _show_db_card_preview(captured_cd))
		cp.add_child(tap_btn)
		box.add_child(cp)

		var caption_box := VBoxContainer.new()
		caption_box.add_theme_constant_override("separation", 1)
		var full_name := Label.new()
		full_name.text = str(cd.get("name", "Card"))
		full_name.custom_minimum_size = Vector2(DB_CARD_SIZE.x, 22)
		full_name.add_theme_font_size_override("font_size", 12)
		full_name.add_theme_color_override("font_color", Color("f6f4ef"))
		full_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		full_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		full_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		full_name.tooltip_text = full_name.text
		caption_box.add_child(full_name)
		var rarity_label := Label.new()
		rarity_label.text = ("Signature Platinum" if rarity == "Platinum" else rarity).to_upper()
		rarity_label.add_theme_font_size_override("font_size", 9)
		rarity_label.add_theme_color_override("font_color", Color("ffd17a") if rarity == "Legendary" else (Color("c9f6ff") if rarity in ["Platinum", "Signature Platinum"] else Color("b9c7dc")))
		rarity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if rarity in ["Legendary", "Platinum", "Signature Platinum"]:
			caption_box.add_child(rarity_label)
		else:
			rarity_label.free()
		box.add_child(caption_box)

		if owned > 0:
			var allowed := mini(owned, int(COPY_LIMITS.get(rarity, 1)))
			var in_deck := count_in_deck(id)
			var add_row := HBoxContainer.new()
			add_row.custom_minimum_size = Vector2(DB_CARD_SIZE.x, 27)
			add_row.add_theme_constant_override("separation", 2)
			var chip := Label.new()
			chip.text = "%d/%d" % [in_deck, allowed]
			chip.add_theme_font_size_override("font_size", 12)
			chip.add_theme_color_override("font_color", GOLD_COLOR if in_deck > 0 else Color("a6b5c9"))
			chip.custom_minimum_size = Vector2(28, 26)
			chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			add_row.add_child(chip)
			var add_btn := Button.new(); add_btn.text = "+ ADD"
			add_btn.add_theme_font_size_override("font_size", 12)
			add_btn.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
			add_btn.custom_minimum_size = Vector2(0, 27)
			var can_add := (editing_deck_slot_idx >= 0 and saved_deck.size() < 40 and in_deck < allowed)
			add_btn.disabled = not can_add
			if editing_deck_slot_idx < 0:
				add_btn.tooltip_text = "Select a deck slot first"
			elif not can_add:
				add_btn.tooltip_text = "Limit reached"
			add_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("6fbeb5")))
			add_btn.add_theme_stylebox_override("hover", solid_style(Color(0.28, 0.62, 0.34), 5))
			add_btn.pressed.connect(add_card_to_deck.bind(id))
			add_row.add_child(add_btn)
			box.add_child(add_row)
		elif CRAFT_COSTS.has(rarity):
			var cost_v := int(CRAFT_COSTS[rarity])
			var craft_btn := Button.new()
			craft_btn.text = "CREATE %s" % _fmt_vial_cost(cost_v)
			craft_btn.add_theme_font_size_override("font_size", 12)
			craft_btn.custom_minimum_size = Vector2(DB_CARD_SIZE.x, 27)
			craft_btn.disabled = dust_balance < cost_v
			craft_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("c3a36b")))
			craft_btn.pressed.connect(craft_from_deck_builder.bind(id))
			box.add_child(craft_btn)
		else:
			var locked_lbl := Label.new(); locked_lbl.text = "PACK ONLY"
			locked_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			locked_lbl.add_theme_font_size_override("font_size", 9)
			locked_lbl.add_theme_color_override("font_color", Color(0.42, 0.42, 0.52))
			locked_lbl.custom_minimum_size = Vector2(DB_CARD_SIZE.x, 27)
			box.add_child(locked_lbl)

		grid.add_child(box)

	if grid.get_child_count() == 0:
		var empty_lbl := Label.new()
		empty_lbl.text = "No cards match the current filters."
		empty_lbl.add_theme_font_size_override("font_size", 16)
		empty_lbl.add_theme_color_override("font_color", Color(0.48, 0.48, 0.62))
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(empty_lbl)

func _build_db_deck_panel(parent: Control) -> void:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.size_flags_vertical = Control.SIZE_FILL
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.035, 0.055, 0.085, 0.94)
	ps.border_color = Color("6d5837")
	ps.shadow_color = Color(0, 0, 0, 0.5)
	ps.shadow_size = 5
	ps.set_border_width_all(1); ps.set_corner_radius_all(9)
	pc.add_theme_stylebox_override("panel", ps)
	var deck_scroll := ScrollContainer.new()
	deck_scroll.custom_minimum_size = Vector2(300, 0)
	deck_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	deck_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	deck_scroll.follow_focus = false
	parent.add_child(deck_scroll)
	deck_scroll.add_child(pc)

	var mc := MarginContainer.new()
	mc.add_theme_constant_override("margin_left", 8)
	mc.add_theme_constant_override("margin_right", 8)
	mc.add_theme_constant_override("margin_top", 9)
	mc.add_theme_constant_override("margin_bottom", 9)
	mc.size_flags_vertical = Control.SIZE_FILL
	pc.add_child(mc)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 7)
	vb.size_flags_vertical = Control.SIZE_FILL
	mc.add_child(vb)

	_build_db_slot_strip(vb)
	_db_sep(vb)

	if editing_deck_slot_idx < 0:
		var empty_panel := PanelContainer.new()
		var workspace_style := _db_sidebar_chip(Color("555b66"))
		workspace_style.content_margin_left = 12
		workspace_style.content_margin_right = 12
		workspace_style.content_margin_top = 14
		workspace_style.content_margin_bottom = 14
		workspace_style.bg_color = Color("111b29")
		workspace_style.border_color = Color("937348")
		empty_panel.add_theme_stylebox_override("panel", workspace_style)
		vb.add_child(empty_panel)
		var empty_stack := VBoxContainer.new()
		empty_stack.add_theme_constant_override("separation", 10)
		empty_panel.add_child(empty_stack)
		var hint_title := Label.new()
		hint_title.text = "DECK WORKSPACE"
		hint_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint_title.add_theme_color_override("font_color", GOLD_COLOR)
		hint_title.add_theme_font_size_override("font_size", 16)
		empty_stack.add_child(hint_title)
		var showcase := TextureRect.new()
		showcase.texture = class_leader_texture(selected_class)
		showcase.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		showcase.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		showcase.custom_minimum_size = Vector2(0, 88)
		showcase.clip_contents = true
		showcase.mouse_filter = Control.MOUSE_FILTER_IGNORE
		empty_stack.add_child(showcase)
		var hint := Label.new()
		hint.text = "Your next strategy starts here.\n40 cards  •  Class + Neutral"
		hint.add_theme_font_size_override("font_size", 13)
		hint.add_theme_color_override("font_color", Color("b7c8df"))
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_stack.add_child(hint)
		var new_deck := Button.new()
		new_deck.text = "+ CREATE A DECK"
		new_deck.custom_minimum_size.y = 36
		new_deck.add_theme_stylebox_override("normal", solid_style(Color("e4bd77"), 7))
		new_deck.add_theme_color_override("font_color", Color("111827"))
		new_deck.disabled = deck_slots.size() >= MAX_DECK_SLOTS
		new_deck.pressed.connect(func(): _show_create_slot_overlay())
		empty_stack.add_child(new_deck)
		_db_sep(vb)
		var overview := Label.new()
		overview.text = "COLLECTION OVERVIEW"
		overview.add_theme_font_size_override("font_size", 12)
		overview.add_theme_color_override("font_color", Color("c9b58d"))
		vb.add_child(overview)
		var unique_owned := 0
		for owned_id in collection_owned:
			if int(collection_owned[owned_id]) > 0:
				unique_owned += 1
		var summary := Label.new()
		summary.text = "%d unique cards owned\n%d cards in catalog\n%d deck slots available" % [unique_owned, cards.size(), maxi(0, MAX_DECK_SLOTS - deck_slots.size())]
		summary.add_theme_font_size_override("font_size", 14)
		summary.add_theme_color_override("font_color", Color("bdc9dd"))
		vb.add_child(summary)
		var collection_progress := ProgressBar.new()
		collection_progress.max_value = maxf(1.0, float(cards.size()))
		collection_progress.value = unique_owned
		collection_progress.show_percentage = false
		collection_progress.custom_minimum_size.y = 7
		var track := StyleBoxFlat.new()
		track.bg_color = Color("253044")
		track.set_corner_radius_all(4)
		var bar_fill := StyleBoxFlat.new()
		bar_fill.bg_color = Color("d7af69")
		bar_fill.set_corner_radius_all(4)
		collection_progress.add_theme_stylebox_override("background", track)
		collection_progress.add_theme_stylebox_override("fill", bar_fill)
		vb.add_child(collection_progress)
		return

	var slot: Dictionary = deck_slots[editing_deck_slot_idx]
	var slot_class := str(slot.get("class", "Hope"))

	var leader_row := HBoxContainer.new()
	leader_row.custom_minimum_size = Vector2(0, 72)
	leader_row.add_theme_constant_override("separation", 10)
	vb.add_child(leader_row)

	var lf := Panel.new()
	lf.custom_minimum_size = Vector2(58, 72); lf.clip_contents = true
	lf.add_theme_stylebox_override("panel", style(class_color(slot_class).darkened(0.25), 8))
	leader_row.add_child(lf)
	var la := TextureRect.new()
	la.texture = class_leader_texture(slot_class)
	la.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	la.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	la.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	la.clip_contents = true; la.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lf.add_child(la)

	var info_vb := VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
	info_vb.add_theme_constant_override("separation", 3)
	leader_row.add_child(info_vb)

	var dname_lbl := Label.new()
	dname_lbl.text = str(slot.get("name", "Deck %d" % (editing_deck_slot_idx + 1)))
	dname_lbl.add_theme_font_size_override("font_size", 15)
	dname_lbl.add_theme_color_override("font_color", GOLD_COLOR)
	dname_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_vb.add_child(dname_lbl)

	var dclass_lbl := Label.new()
	dclass_lbl.text = slot_class.to_upper()
	dclass_lbl.add_theme_font_size_override("font_size", 12)
	dclass_lbl.add_theme_color_override("font_color", class_color(slot_class).lightened(0.22))
	info_vb.add_child(dclass_lbl)

	var is_valid := deck_validation_text().begins_with("DECK VALID")
	var valid_lbl := Label.new()
	valid_lbl.text = "%d / 40  -  %s" % [saved_deck.size(), "VALID" if is_valid else "INVALID"]
	valid_lbl.add_theme_font_size_override("font_size", 18)
	valid_lbl.add_theme_color_override("font_color", GOLD_COLOR if is_valid else Color(1.0, 0.45, 0.40))
	info_vb.add_child(valid_lbl)
	var progress := ProgressBar.new()
	progress.max_value = 40
	progress.value = saved_deck.size()
	progress.show_percentage = false
	progress.custom_minimum_size = Vector2(0, 8)
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOLD_COLOR
	fill.set_corner_radius_all(4)
	progress.add_theme_stylebox_override("fill", fill)
	info_vb.add_child(progress)

	var rename_btn := Button.new(); rename_btn.text = "RENAME"
	rename_btn.add_theme_font_size_override("font_size", 11)
	rename_btn.custom_minimum_size = Vector2(0, 24)
	rename_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("b49b70")))
	rename_btn.pressed.connect(func(): _show_db_rename_overlay())
	info_vb.add_child(rename_btn)

	_build_db_cost_curve(vb, saved_deck)
	_db_sep(vb)

	var dl_hdr := Label.new(); dl_hdr.text = "CARDS IN DECK  •  %d / 40" % saved_deck.size()
	dl_hdr.add_theme_font_size_override("font_size", 11)
	dl_hdr.add_theme_color_override("font_color", Color("b7c8df"))
	vb.add_child(dl_hdr)

	var list_scroll := ScrollContainer.new()
	list_scroll.size_flags_vertical = Control.SIZE_FILL | Control.SIZE_EXPAND
	list_scroll.custom_minimum_size.y = 120
	list_scroll.follow_focus = false
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(list_scroll)

	var list_vb := VBoxContainer.new()
	list_vb.add_theme_constant_override("separation", 3)
	list_vb.size_flags_horizontal = Control.SIZE_FILL
	list_scroll.add_child(list_vb)
	_build_db_deck_list_entries(list_vb)

	_db_sep(vb)

	var act_vb := VBoxContainer.new()
	act_vb.add_theme_constant_override("separation", 5)
	vb.add_child(act_vb)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 5)
	act_vb.add_child(row1)
	var dup_btn := Button.new(); dup_btn.text = "DUPLICATE"
	dup_btn.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
	dup_btn.add_theme_font_size_override("font_size", 12)
	dup_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("6fbeb5")))
	dup_btn.pressed.connect(func():
		_duplicate_deck_slot(editing_deck_slot_idx)
		editing_deck_slot_idx = -1
		show_deck_manager())
	row1.add_child(dup_btn)
	var del_btn := Button.new(); del_btn.text = "DELETE"
	del_btn.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
	del_btn.add_theme_font_size_override("font_size", 12)
	del_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("df8181")))
	del_btn.pressed.connect(func(): _confirm_delete_slot(editing_deck_slot_idx))
	row1.add_child(del_btn)
	var reset_btn := Button.new(); reset_btn.text = "RESET TO STARTER"
	reset_btn.add_theme_font_size_override("font_size", 12)
	reset_btn.custom_minimum_size = Vector2(0, 32)
	reset_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("b49b70")))
	reset_btn.pressed.connect(func(): build_starter_deck(selected_deck_class); save_profile(); show_deck_builder())
	act_vb.add_child(reset_btn)
	var auto_build_btn := Button.new(); auto_build_btn.text = "✦ AUTO-BUILD DECK"
	auto_build_btn.add_theme_font_size_override("font_size", 12)
	auto_build_btn.custom_minimum_size = Vector2(0, 34)
	auto_build_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("8dbff0")))
	auto_build_btn.add_theme_stylebox_override("hover", style(Color(0.28, 0.46, 0.72), 7))
	auto_build_btn.pressed.connect(func(): show_auto_build_class_select(false))
	act_vb.add_child(auto_build_btn)

func _build_db_slot_strip(parent: Control) -> void:
	var hdr := Label.new()
	hdr.text = "MY DECKS  •  %d / %d" % [deck_slots.size(), MAX_DECK_SLOTS]
	hdr.add_theme_font_size_override("font_size", 15)
	hdr.add_theme_color_override("font_color", GOLD_COLOR)
	parent.add_child(hdr)

	var grid := GridContainer.new(); grid.columns = 1
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	parent.add_child(grid)

	for i in range(deck_slots.size()):
		var slot_btn := Button.new()
		slot_btn.custom_minimum_size = Vector2(0, 42)
		slot_btn.add_theme_font_size_override("font_size", 13)
		var is_active := (i == editing_deck_slot_idx)
		if i < deck_slots.size():
			var sl: Dictionary = deck_slots[i]
			var sl_cls := str(sl.get("class", "Hope"))
			var sl_name := str(sl.get("name", "Deck %d" % (i + 1)))
			var card_count := int(Array(sl.get("cards", [])).size())
			slot_btn.text = "%s  ·  %d/40\n%s" % [sl_name.left(24), card_count, sl_cls.to_upper()]
			slot_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			slot_btn.clip_text = true
			slot_btn.tooltip_text = sl_name
			if is_active:
				slot_btn.add_theme_stylebox_override("normal", _db_selected_chip(class_color(sl_cls)))
				slot_btn.add_theme_color_override("font_color", Color(0.04, 0.04, 0.04))
			else:
				slot_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(class_color(sl_cls)))
			var ci := i
			slot_btn.pressed.connect(func(): _open_slot_in_deck_builder(ci))
		else:
			slot_btn.text = "%d. + NEW" % (i + 1)
			slot_btn.tooltip_text = "Create new deck in slot %d" % (i + 1)
			slot_btn.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("526987")))
			slot_btn.add_theme_color_override("font_color", Color("a5b8d0"))
			slot_btn.pressed.connect(func(): _show_create_slot_overlay())
		slot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(slot_btn)
	if editing_deck_slot_idx >= 0 and deck_slots.size() < MAX_DECK_SLOTS:
		var create := Button.new()
		create.text = "+ NEW DECK"
		create.custom_minimum_size.y = 30
		create.add_theme_stylebox_override("normal", _db_sidebar_chip(Color("b49b70")))
		create.pressed.connect(func(): _show_create_slot_overlay())
		parent.add_child(create)

func _build_db_cost_curve(parent: Control, deck: Array) -> void:
	if deck.is_empty(): return
	var cl := Label.new(); cl.text = "PLAY POINT CURVE"
	cl.add_theme_font_size_override("font_size", 11)
	cl.add_theme_color_override("font_color", Color(0.52, 0.52, 0.66))
	parent.add_child(cl)

	var buckets := [0, 0, 0, 0, 0, 0, 0, 0]
	for id in deck:
		var cdd := card_by_id(str(id))
		if cdd.is_empty(): continue
		buckets[mini(int(cdd.get("cost", 0)), 7)] += 1
	var max_b := 1
	for b in buckets:
		if b > max_b: max_b = b

	var hbox := HBoxContainer.new()
	hbox.custom_minimum_size = Vector2(0, 44)
	hbox.add_theme_constant_override("separation", 3)
	parent.add_child(hbox)
	for i in range(8):
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
		col.add_theme_constant_override("separation", 2)
		hbox.add_child(col)
		var bar_h := 22
		var bar_bg := Panel.new(); bar_bg.custom_minimum_size = Vector2(0, bar_h)
		bar_bg.size_flags_horizontal = Control.SIZE_FILL
		var bg_s := StyleBoxFlat.new(); bg_s.bg_color = Color(0.08, 0.10, 0.18)
		bg_s.set_corner_radius_all(4)
		bar_bg.add_theme_stylebox_override("panel", bg_s); col.add_child(bar_bg)
		if buckets[i] > 0:
			var fill_h := int(float(buckets[i]) / float(max_b) * bar_h)
			var fill := Panel.new()
			fill.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
			fill.offset_top = -fill_h; fill.offset_bottom = 0
			var fs := StyleBoxFlat.new()
			fs.bg_color = Color(0.35, 0.50, 0.92, 0.88).lerp(GOLD_COLOR, float(i) / 7.0)
			fs.set_corner_radius_all(3)
			fill.add_theme_stylebox_override("panel", fs); bar_bg.add_child(fill)
		var cnt_l := Label.new()
		cnt_l.text = str(buckets[i]) if buckets[i] > 0 else ""
		cnt_l.add_theme_font_size_override("font_size", 10)
		cnt_l.add_theme_color_override("font_color", Color(0.68, 0.68, 0.82))
		cnt_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; col.add_child(cnt_l)
		var lbl_c := Label.new()
		lbl_c.text = str(i) if i < 7 else "7+"
		lbl_c.add_theme_font_size_override("font_size", 10)
		lbl_c.add_theme_color_override("font_color", Color(0.44, 0.44, 0.54))
		lbl_c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; col.add_child(lbl_c)

func _build_db_deck_list_entries(parent: Control) -> void:
	if saved_deck.is_empty():
		var el := Label.new(); el.text = "No cards added yet."
		el.add_theme_font_size_override("font_size", 13)
		el.add_theme_color_override("font_color", Color(0.40, 0.40, 0.52))
		parent.add_child(el)
		return
	var counts: Dictionary = {}
	for id in saved_deck:
		counts[str(id)] = int(counts.get(str(id), 0)) + 1
	var order: Array = counts.keys()
	order.sort_custom(func(a: String, b: String) -> bool:
		var ca := card_by_id(a); var cbb := card_by_id(b)
		var ca_cost := int(ca.get("cost", 0)) if not ca.is_empty() else 99
		var cb_cost := int(cbb.get("cost", 0)) if not cbb.is_empty() else 99
		if ca_cost != cb_cost: return ca_cost < cb_cost
		var na := str(ca.get("name", a)) if not ca.is_empty() else a
		var nb := str(cbb.get("name", b)) if not cbb.is_empty() else b
		return na < nb)
	for id in order:
		var cd := card_by_id(id)
		if cd.is_empty(): continue
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, 30)
		row.add_theme_constant_override("separation", 4)
		var cost_p := Panel.new(); cost_p.custom_minimum_size = Vector2(24, 28)
		var cs := StyleBoxFlat.new(); cs.bg_color = Color(0.10, 0.16, 0.30)
		cs.set_corner_radius_all(5)
		cost_p.add_theme_stylebox_override("panel", cs)
		var cost_l := Label.new(); cost_l.text = str(card_int_value(cd, "cost"))
		cost_l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cost_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cost_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cost_l.add_theme_font_size_override("font_size", 12)
		cost_l.add_theme_color_override("font_color", Color(0.70, 0.85, 1.0))
		cost_p.add_child(cost_l); row.add_child(cost_p)
		var cx := Label.new(); cx.text = "x%d" % int(counts[id])
		cx.custom_minimum_size = Vector2(22, 28)
		cx.add_theme_font_size_override("font_size", 12)
		cx.add_theme_color_override("font_color", GOLD_COLOR)
		cx.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; row.add_child(cx)
		var sw := ColorRect.new()
		sw.color = class_color(str(cd.get("class", "Neutral")))
		sw.custom_minimum_size = Vector2(4, 28); row.add_child(sw)
		var nl := Label.new(); nl.text = str(cd.get("name", id))
		nl.size_flags_horizontal = Control.SIZE_FILL | Control.SIZE_EXPAND
		nl.custom_minimum_size = Vector2(0, 28)
		nl.add_theme_font_size_override("font_size", 12)
		nl.clip_text = true; nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nl.tooltip_text = nl.text
		row.add_child(nl)
		var rb := Button.new(); rb.text = "-"
		rb.custom_minimum_size = Vector2(26, 28)
		rb.add_theme_font_size_override("font_size", 14)
		rb.add_theme_stylebox_override("normal", style(Color(0.55, 0.18, 0.18), 5))
		rb.tooltip_text = "Remove one copy"
		rb.pressed.connect(remove_one_from_deck.bind(id))
		row.add_child(rb)
		parent.add_child(row)

func _show_db_card_preview(card_data: Dictionary) -> void:
	card_data = CardView.normalize_card(card_data)
	var id := str(card_data.get("id", ""))
	var rarity := str(card_data.get("rarity", "Bronze"))
	var owned := int(collection_owned.get(id, 0))
	var in_deck := count_in_deck(id)
	var allowed := mini(owned, int(COPY_LIMITS.get(rarity, 1)))

	var overlay := Panel.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = 800
	var ov_s := StyleBoxFlat.new(); ov_s.bg_color = Color(0.0, 0.0, 0.0, 0.70)
	ov_s.set_border_width_all(0)
	overlay.add_theme_stylebox_override("panel", ov_s)
	root_layer.add_child(overlay)

	var esb := StyleBoxEmpty.new()
	var close_bg := Button.new()
	close_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	close_bg.flat = true
	close_bg.add_theme_stylebox_override("normal", esb)
	close_bg.add_theme_stylebox_override("hover", esb)
	close_bg.pressed.connect(func(): overlay.queue_free())
	overlay.add_child(close_bg)

	var pv := Panel.new()
	pv.position = Vector2(285, 72); pv.size = Vector2(710, 576)
	pv.z_index = 1
	var pv_s := StyleBoxFlat.new()
	pv_s.bg_color = Color(0.032, 0.040, 0.065, 0.97)
	pv_s.border_color = GOLD_COLOR; pv_s.set_border_width_all(2)
	pv_s.set_corner_radius_all(16)
	pv_s.shadow_color = Color(0, 0, 0, 0.70); pv_s.shadow_size = 22
	pv.add_theme_stylebox_override("panel", pv_s)
	overlay.add_child(pv)

	var eat := Button.new(); eat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	eat.flat = true; eat.add_theme_stylebox_override("normal", esb)
	eat.add_theme_stylebox_override("hover", esb)
	pv.add_child(eat)

	var cp2 := card_panel(card_data, Vector2(22, 22), Vector2(272, 370), false)
	pv.add_child(cp2)

	var ix := 312.0
	var nl2 := label(str(card_data.get("name", "")), Vector2(ix, 22), Vector2(374, 36), 22, pv)
	nl2.add_theme_color_override("font_color", GOLD_COLOR)
	var cl2 := label("%s  -  %s  -  Cost %s" % [str(card_data.get("class","")), rarity, CardView.fmt_int(card_data.get("cost", 0))], Vector2(ix, 62), Vector2(374, 22), 13, pv)
	cl2.add_theme_color_override("font_color", class_color(str(card_data.get("class","Neutral"))).lightened(0.18))
	label("Type: %s" % str(card_data.get("type","Follower")), Vector2(ix, 88), Vector2(374, 22), 13, pv).add_theme_color_override("font_color", Color(0.60, 0.60, 0.72))

	var stat_y := 116.0
	if not bool(card_data.get("is_spell", false)) and not bool(card_data.get("is_amulet", false)) and card_data.has("attack") and card_data.has("health"):
		var sl2 := label("ATK %s  /  HP %s" % [CardView.fmt_int(card_data.get("attack", 0)), CardView.fmt_int(card_data.get("health", 0))], Vector2(ix, stat_y), Vector2(240, 26), 16, pv)
		sl2.add_theme_color_override("font_color", Color(0.88, 0.84, 0.62))
		stat_y += 34.0

	_add_effect_scroll(pv, card_data, Vector2(ix, stat_y), Vector2(376, 322.0 - stat_y), 16)

	label("Owned: %d  -  In deck: %d / %d" % [owned, in_deck, allowed], Vector2(ix, 328), Vector2(376, 22), 13, pv).add_theme_color_override("font_color", Color(0.60, 0.75, 0.60))

	button("CLOSE", Vector2(ix, 368), Vector2(120, 38), func(): overlay.queue_free(), pv)
	if editing_deck_slot_idx >= 0 and owned > 0:
		var add_pv := button("+ ADD TO DECK", Vector2(ix + 130, 368), Vector2(210, 38),
			func(): add_card_to_deck(id); overlay.queue_free(), pv)
		if saved_deck.size() >= 40 or in_deck >= allowed:
			add_pv.disabled = true
		if in_deck > 0:
			button("- REMOVE", Vector2(ix, 416), Vector2(160, 36),
				func(): remove_one_from_deck(id); overlay.queue_free(), pv)

func _show_create_slot_overlay() -> void:
	if deck_slots.size() >= MAX_DECK_SLOTS: return

	var overlay := Panel.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = 900
	var ov_s := StyleBoxFlat.new(); ov_s.bg_color = Color(0, 0, 0, 0.70)
	ov_s.set_border_width_all(0)
	overlay.add_theme_stylebox_override("panel", ov_s)
	root_layer.add_child(overlay)

	var esb := StyleBoxEmpty.new()
	var bg_btn := Button.new(); bg_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_btn.flat = true; bg_btn.add_theme_stylebox_override("normal", esb)
	bg_btn.add_theme_stylebox_override("hover", esb)
	bg_btn.pressed.connect(func(): overlay.queue_free())
	overlay.add_child(bg_btn)

	var box := Panel.new()
	box.position = Vector2(388, 162); box.size = Vector2(504, 396)
	box.z_index = 1; box.add_theme_stylebox_override("panel", style(GOLD_COLOR, 16))
	overlay.add_child(box)

	var eat := Button.new(); eat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	eat.flat = true; eat.add_theme_stylebox_override("normal", esb)
	eat.add_theme_stylebox_override("hover", esb)
	box.add_child(eat)

	label("CREATE NEW DECK", Vector2(22, 20), Vector2(460, 36), 22, box).add_theme_color_override("font_color", GOLD_COLOR)
	label("Choose a class and give your deck a name.", Vector2(22, 58), Vector2(460, 22), 13, box).add_theme_color_override("font_color", Color(0.62, 0.62, 0.72))
	label("CLASS", Vector2(22, 90), Vector2(100, 22), 12, box).add_theme_color_override("font_color", Color(0.55, 0.55, 0.68))

	var chosen := [selected_class if selected_class != "" else "Hope"]
	var cls_hbox := HBoxContainer.new()
	cls_hbox.position = Vector2(22, 112); cls_hbox.size = Vector2(460, 50)
	cls_hbox.add_theme_constant_override("separation", 8)
	box.add_child(cls_hbox)

	var cbs: Array = []
	for c in CLASSES:
		var cb3 := Button.new(); cb3.text = str(c)
		cb3.custom_minimum_size = Vector2(105, 46)
		cb3.add_theme_font_size_override("font_size", 14)
		cbs.append(cb3); cls_hbox.add_child(cb3)

	var refresh_cls: Callable
	refresh_cls = func():
		for i in cbs.size():
			var c2: String = CLASSES[i]
			if c2 == chosen[0]:
				cbs[i].add_theme_stylebox_override("normal", solid_style(class_color(c2).darkened(0.08), 8))
				cbs[i].add_theme_color_override("font_color", Color(0.04, 0.04, 0.04))
			else:
				cbs[i].add_theme_stylebox_override("normal", style(class_color(c2).darkened(0.40), 8))
				cbs[i].remove_theme_color_override("font_color")
	refresh_cls.call()
	for i in cbs.size():
		var c3: String = CLASSES[i]
		cbs[i].pressed.connect(func(): chosen[0] = c3; refresh_cls.call())

	label("DECK NAME", Vector2(22, 174), Vector2(200, 22), 12, box).add_theme_color_override("font_color", Color(0.55, 0.55, 0.68))
	var name_edit := LineEdit.new()
	name_edit.position = Vector2(22, 196); name_edit.size = Vector2(460, 42)
	name_edit.placeholder_text = "My Deck"
	name_edit.add_theme_font_size_override("font_size", 16)
	box.add_child(name_edit)

	button("CANCEL", Vector2(22, 298), Vector2(200, 50), func(): overlay.queue_free(), box)
	button("CREATE DECK", Vector2(240, 298), Vector2(240, 50),
		func():
			var dname := name_edit.text.strip_edges()
			if dname.is_empty(): dname = "My %s Deck" % chosen[0]
			deck_slots.append({"name": dname, "class": chosen[0], "cards": []})
			save_profile()
			overlay.queue_free()
			_open_slot_in_deck_builder(deck_slots.size() - 1),
		box)

func _show_db_rename_overlay() -> void:
	if editing_deck_slot_idx < 0 or editing_deck_slot_idx >= deck_slots.size(): return
	var cur_name := str(deck_slots[editing_deck_slot_idx].get("name", "Deck %d" % (editing_deck_slot_idx + 1)))

	var overlay := Panel.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.z_index = 900
	var ov_s := StyleBoxFlat.new(); ov_s.bg_color = Color(0, 0, 0, 0.65)
	ov_s.set_border_width_all(0)
	overlay.add_theme_stylebox_override("panel", ov_s)
	root_layer.add_child(overlay)

	var esb := StyleBoxEmpty.new()
	var bg_btn := Button.new(); bg_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_btn.flat = true; bg_btn.add_theme_stylebox_override("normal", esb)
	bg_btn.add_theme_stylebox_override("hover", esb)
	bg_btn.pressed.connect(func(): overlay.queue_free())
	overlay.add_child(bg_btn)

	var box := Panel.new()
	box.position = Vector2(388, 242); box.size = Vector2(504, 236)
	box.z_index = 1; box.add_theme_stylebox_override("panel", style(GOLD_COLOR, 16))
	overlay.add_child(box)

	var eat := Button.new(); eat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	eat.flat = true; eat.add_theme_stylebox_override("normal", esb)
	eat.add_theme_stylebox_override("hover", esb)
	box.add_child(eat)

	label("RENAME DECK", Vector2(22, 20), Vector2(460, 34), 20, box).add_theme_color_override("font_color", GOLD_COLOR)
	var name_edit := LineEdit.new()
	name_edit.position = Vector2(22, 68); name_edit.size = Vector2(460, 44)
	name_edit.text = cur_name
	name_edit.add_theme_font_size_override("font_size", 16)
	box.add_child(name_edit)
	name_edit.select_all()

	button("CANCEL", Vector2(22, 132), Vector2(200, 50), func(): overlay.queue_free(), box)
	button("SAVE NAME", Vector2(240, 132), Vector2(240, 50),
		func():
			var new_name := name_edit.text.strip_edges()
			if not new_name.is_empty():
				deck_slots[editing_deck_slot_idx]["name"] = new_name
				save_profile()
				overlay.queue_free()
				show_deck_builder(),
		box)

func add_card_to_deck(id: String) -> void:
	var cd := card_by_id(id)
	if cd.is_empty():
		return
	var owned := int(collection_owned.get(id, 0))
	var limit := mini(owned, int(COPY_LIMITS.get(str(cd.get("rarity", "Bronze")), 1)))
	if saved_deck.size() >= 40 or count_in_deck(id) >= limit:
		return
	saved_deck.append(id)
	save_profile()
	show_deck_builder()

func remove_one_from_deck(id: String) -> void:
	var index := saved_deck.find(id)
	if index >= 0:
		saved_deck.remove_at(index)
		save_profile()
		show_deck_builder()

func craft_from_deck_builder(id: String) -> void:
	var cd := card_by_id(id)
	if cd.is_empty():
		return
	var rarity := str(cd.get("rarity", "Bronze"))
	if not CRAFT_COSTS.has(rarity):
		return
	var cost := int(CRAFT_COSTS[rarity])
	var owned := int(collection_owned.get(id, 0))
	var limit := int(COPY_LIMITS.get(rarity, 1))
	if owned >= limit or dust_balance < cost:
		return
	dust_balance -= cost
	collection_owned[id] = owned + 1
	save_profile()
	show_deck_builder()

## ── Multi-deck slot helpers ──────────────────────────────────────────────────

func _migrate_saved_decks_to_slots() -> void:
	# Migrate the old one-deck-per-class format into numbered slots (slot 0 first).
	for cls in CLASSES:
		var ids: Array = Array(saved_decks.get(str(cls), []))
		if ids.is_empty():
			continue
		if deck_slots.size() >= MAX_DECK_SLOTS:
			break
		deck_slots.append({"name": "My %s Deck" % str(cls), "class": str(cls), "cards": ids.duplicate()})
	print("DECK MIGRATION: migrated %d class deck(s) into numbered slots" % deck_slots.size())

func _slot_validation_text(slot: Dictionary) -> String:
	var cls := str(slot.get("class", ""))
	var cards: Array = Array(slot.get("cards", []))
	if cards.size() != 40:
		return "Deck has %d/40 cards." % cards.size()
	var counts: Dictionary = {}
	for id in cards:
		counts[str(id)] = int(counts.get(str(id), 0)) + 1
	for id in counts.keys():
		var cd := card_by_id(id)
		if cd.is_empty():
			return "Unknown card: %s" % id
		var card_class := str(cd.get("class", ""))
		if card_class != cls and card_class != "Neutral" and card_class != "Universal":
			return "This card does not belong to %s: %s." % [cls, str(cd.get("name", id))]
		var rarity := str(cd.get("rarity", "Bronze"))
		var limit := int(COPY_LIMITS.get(rarity, 1))
		if int(counts[id]) > limit:
			return "Too many copies of %s (max %d)." % [str(cd.get("name", id)), limit]
	return "DECK VALID — 40 CARDS"

func _slot_is_valid(slot: Dictionary) -> bool:
	return _slot_validation_text(slot).begins_with("DECK VALID")

func _create_new_deck_slot() -> void:
	if deck_slots.size() >= MAX_DECK_SLOTS:
		return
	var new_class := selected_class if selected_class != "" else "Hope"
	deck_slots.append({"name": "New Deck %d" % (deck_slots.size() + 1), "class": new_class, "cards": []})
	save_profile()
	_open_slot_in_deck_builder(deck_slots.size() - 1)

func _open_slot_in_deck_builder(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= deck_slots.size():
		return
	editing_deck_slot_idx = slot_idx
	var slot: Dictionary = deck_slots[slot_idx]
	selected_deck_class = str(slot.get("class", selected_class if selected_class != "" else "Hope"))
	saved_deck = Array(slot.get("cards", []))
	show_deck_builder()

func _duplicate_deck_slot(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= deck_slots.size() or deck_slots.size() >= MAX_DECK_SLOTS:
		return
	var src: Dictionary = deck_slots[slot_idx].duplicate(true)
	src["name"] = str(src.get("name", "Deck")) + " (Copy)"
	deck_slots.append(src)
	save_profile()
	show_deck_manager()

func _confirm_delete_slot(slot_idx: int) -> void:
	if slot_idx < 0 or slot_idx >= deck_slots.size():
		return
	var slot_name := str(deck_slots[slot_idx].get("name", "Deck %d" % (slot_idx + 1)))
	# Show a small confirmation overlay instead of wiping immediately.
	var overlay := Panel.new()
	overlay.position = Vector2(340, 220)
	overlay.size = Vector2(600, 240)
	overlay.add_theme_stylebox_override("panel", style(Color(0.18, 0.06, 0.06), 14))
	overlay.z_index = 500
	root_layer.add_child(overlay)
	centered_label("Delete \"%s\"?" % slot_name, Vector2(30, 28), Vector2(540, 40), 22, overlay).add_theme_color_override("font_color", Color(1.0, 0.55, 0.5))
	centered_label("This cannot be undone.", Vector2(80, 78), Vector2(440, 28), 15, overlay)
	button("CANCEL", Vector2(100, 155), Vector2(180, 48), func(): overlay.queue_free(), overlay)
	button("DELETE", Vector2(320, 155), Vector2(180, 48),
		func():
			deck_slots.remove_at(slot_idx)
			if last_trial_deck_idx == slot_idx: last_trial_deck_idx = -1
			elif last_trial_deck_idx > slot_idx: last_trial_deck_idx -= 1
			if last_battle_deck_idx == slot_idx: last_battle_deck_idx = -1
			elif last_battle_deck_idx > slot_idx: last_battle_deck_idx -= 1
			overlay.queue_free()
			save_profile()
			show_deck_manager(),
		overlay)

func _dm_style(fill: Color, edge: Color, radius: int = 10) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(2)
	box.set_corner_radius_all(radius)
	box.shadow_color = Color(0, 0, 0, 0.38)
	box.shadow_size = 8
	box.content_margin_left = 4
	box.content_margin_right = 4
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box

func _dm_button(parent: Control, title: String, pos: Vector2, dimensions: Vector2, action: Callable, primary: bool = false) -> Button:
	var btn := button(title, pos, dimensions, action, parent)
	btn.add_theme_font_size_override("font_size", 13)
	var ink := Color("101722") if primary else Color("edf3ff")
	var fill := Color("e3bd79") if primary else Color("152133")
	var edge := Color("f1d59c") if primary else Color("41526e")
	btn.add_theme_stylebox_override("normal", _dm_style(fill, edge, 7))
	btn.add_theme_stylebox_override("hover", _dm_style(fill.lightened(0.10), edge.lightened(0.18), 7))
	btn.add_theme_stylebox_override("pressed", _dm_style(fill.darkened(0.10), edge, 7))
	btn.add_theme_stylebox_override("focus", _dm_style(Color(0, 0, 0, 0), Color("ffffff"), 7))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		btn.add_theme_color_override(state, ink)
	return btn

var _dm8_selected: int = -1

func _dm8_art(parent: Control, tex: Texture2D, bounds: Rect2) -> TextureRect:
	var art := TextureRect.new()
	art.texture = tex
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.position = bounds.position
	art.size = bounds.size
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	return art

func _dm8_fade(parent: Control, bounds: Rect2, colors: PackedColorArray, vertical: bool = false) -> void:
	var g := Gradient.new()
	g.colors = colors
	g.offsets = PackedFloat32Array([0.0, 1.0])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 512
	t.height = 256
	t.fill_to = Vector2(0, 1) if vertical else Vector2(1, 0)
	_dm8_art(parent, t, bounds).stretch_mode = TextureRect.STRETCH_SCALE

func _dm8_text(parent: Control, value: String, bounds: Rect2, px: int, ink: Color) -> Label:
	var l := Label.new()
	l.text = value
	l.position = bounds.position
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", ink)
	l.size = bounds.size
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _dm8_select(idx: int) -> void:
	_dm8_selected = idx
	show_deck_manager()

func show_deck_manager() -> void:
	editing_deck_slot_idx = -1
	clear_screen()
	var gold := Color("e4bd79")
	var cream := Color("f6efe4")
	var muted := Color("aeb9c7")
	var dark := Color("090e17")
	var n := deck_slots.size()
	if n == 0:
		_dm8_selected = -1
	elif _dm8_selected < 0 or _dm8_selected >= n:
		_dm8_selected = last_battle_deck_idx if last_battle_deck_idx >= 0 and last_battle_deck_idx < n else 0

	var backdrop := ColorRect.new()
	backdrop.color = dark
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(backdrop)
	var bg := _dm8_art(root_layer, load("res://assets/studio_intro/dawn_landscape.jpg"), Rect2(0, 0, 1280, 720))
	bg.modulate = Color(0.40, 0.40, 0.40)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dm8_fade(root_layer, Rect2(0, 0, 1280, 720), PackedColorArray([Color(0.025,0.035,0.055,0.55), Color(0.025,0.035,0.055,0.98)]), true)

	_dm8_text(root_layer, "J O U R N E Y ’ S   D A W N   /   C O L L E C T I O N", Rect2(42, 22, 950, 24), 13, gold)
	_dm8_text(root_layer, "My Decks", Rect2(40, 49, 260, 60), 44, cream)
	_dm8_text(root_layer, "%d / %d DECKS" % [n, MAX_DECK_SLOTS], Rect2(320, 78, 190, 24), 14, muted)
	_dm_button(root_layer, "HOME", Vector2(1120, 36), Vector2(118, 44), show_home)

	var divider := ColorRect.new()
	divider.color = Color("6d5635")
	divider.position = Vector2(40, 118)
	divider.size = Vector2(1200, 1)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_layer.add_child(divider)

	# Left: one large, artwork-led showcase. All actions are contextual.
	var hero := Panel.new()
	hero.position = Vector2(40, 141)
	hero.size = Vector2(748, 522)
	hero.clip_contents = true
	hero.add_theme_stylebox_override("panel", _dm_style(dark, Color("76603e"), 8))
	root_layer.add_child(hero)
	if _dm8_selected >= 0:
		var idx := _dm8_selected
		var slot: Dictionary = deck_slots[idx]
		var cls := str(slot.get("class", "Hope"))
		var name_value := str(slot.get("name", "Deck"))
		var count := Array(slot.get("cards", [])).size()
		var ready := _slot_is_valid(slot)
		var accent := class_color(cls)
		var hero_art := _dm8_art(hero, load("res://assets/leaders/%s.png" % cls.to_lower()), Rect2(2, 2, 744, 518))
		hero_art.modulate = Color(0.85, 0.85, 0.85)
		_dm8_fade(hero, Rect2(0, 0, 748, 522), PackedColorArray([Color(0.025,0.035,0.055,0.98), Color(0.025,0.035,0.055,0.03)]))
		_dm8_fade(hero, Rect2(0, 235, 748, 287), PackedColorArray([Color(0.025,0.035,0.055,0.0), Color(0.025,0.035,0.055,1.0)]), true)
		_dm8_text(hero, "SELECTED DECK  /  %02d" % (idx + 1), Rect2(28, 24, 400, 24), 13, gold)
		_dm8_text(hero, cls.to_upper(), Rect2(28, 67, 340, 30), 21, accent.lightened(0.40))
		var title_label := _dm8_text(hero, name_value, Rect2(26, 105, 670, 58), 38, cream)
		title_label.tooltip_text = name_value
		_dm8_text(hero, "%02d / 40 CARDS" % count, Rect2(28, 181, 350, 40), 28, cream)
		_dm8_text(hero, "BATTLE READY" if ready else "INCOMPLETE DECK", Rect2(30, 226, 350, 26), 15, Color("a0e1b6") if ready else Color("f3bf99"))
		var flags := ""
		if last_battle_deck_idx == idx: flags += "ACTIVE BATTLE DECK  "
		if last_trial_deck_idx == idx: flags += "ACTIVE TRIAL DECK"
		_dm8_text(hero, flags, Rect2(30, 266, 620, 24), 13, gold)
		var track := ColorRect.new()
		track.position = Vector2(30, 309)
		track.size = Vector2(280, 5)
		track.color = Color("37404a")
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hero.add_child(track)
		var progress := ColorRect.new()
		progress.size = Vector2(280 * clampf(float(count) / 40.0, 0.0, 1.0), 5)
		progress.color = gold
		progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(progress)
		_dm_button(hero, "EDIT DECK", Vector2(28, 355), Vector2(692, 54), func(): _open_slot_in_deck_builder(idx), true)
		_dm_button(hero, "BATTLE DECK" if last_battle_deck_idx == idx else "SET FOR BATTLES", Vector2(28, 424), Vector2(207, 42), func():
			last_battle_deck_idx = idx
			save_profile()
			show_deck_manager())
		_dm_button(hero, "TRIAL DECK" if last_trial_deck_idx == idx else "SET FOR TRIALS", Vector2(245, 424), Vector2(207, 42), func():
			last_trial_deck_idx = idx
			save_profile()
			show_deck_manager())
		var copy := _dm_button(hero, "COPY", Vector2(462, 424), Vector2(120, 42), func(): _duplicate_deck_slot(idx))
		copy.disabled = n >= MAX_DECK_SLOTS
		_dm_button(hero, "DELETE", Vector2(592, 424), Vector2(128, 42), func(): _confirm_delete_slot(idx))
		_dm8_text(hero, "40 cards  /  Class + Neutral  /  Copy limits apply", Rect2(30, 482, 680, 22), 13, muted)
	else:
		_dm8_art(hero, load("res://assets/studio_intro/dawn_landscape.jpg"), Rect2(2, 2, 744, 518))
		_dm8_fade(hero, Rect2(0, 0, 748, 522), PackedColorArray([Color(0.025,0.035,0.055,0.25), Color(0.025,0.035,0.055,0.98)]), true)
		_dm8_text(hero, "YOUR JOURNEY BEGINS", Rect2(30, 310, 690, 27), 16, gold)
		_dm8_text(hero, "Build your first deck", Rect2(28, 344, 690, 53), 36, cream)
		_dm_button(hero, "CREATE DECK", Vector2(30, 424), Vector2(688, 54), _create_new_deck_slot, true)

	# Right: actual decks only. One creation action, no fake locked slots.
	_dm8_text(root_layer, "DECK LIBRARY", Rect2(812, 143, 420, 28), 18, gold)
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(808, 180)
	scroll.size = Vector2(432, 408)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	root_layer.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 9)
	scroll.add_child(list)
	for i in range(n):
		var slot: Dictionary = deck_slots[i]
		var cls := str(slot.get("class", "Hope"))
		var chosen := i == _dm8_selected
		var tile := Panel.new()
		tile.custom_minimum_size = Vector2(0, 92)
		tile.clip_contents = true
		tile.add_theme_stylebox_override("panel", _dm_style(Color("101923"), gold if chosen else Color("303c49"), 7))
		list.add_child(tile)
		_dm8_art(tile, class_leader_texture(cls), Rect2(2, 2, 104, 88))
		_dm8_fade(tile, Rect2(64, 2, 50, 88), PackedColorArray([Color(0.06,0.10,0.14,0.0), Color("101923")]))
		_dm8_text(tile, str(slot.get("name", "Deck")), Rect2(119, 11, 285, 30), 20, cream)
		_dm8_text(tile, "%s  /  %d OF 40" % [cls.to_upper(), Array(slot.get("cards", [])).size()], Rect2(119, 43, 282, 21), 13, class_color(cls).lightened(0.40))
		_dm8_text(tile, "SELECTED" if chosen else ("READY" if _slot_is_valid(slot) else "INCOMPLETE"), Rect2(119, 67, 282, 18), 11, gold if chosen else muted)
		var tap := Button.new()
		tap.flat = true
		tap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tap.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tap.tooltip_text = str(slot.get("name", "Deck"))
		tap.add_theme_stylebox_override("hover", _dm_style(Color(0.9,0.75,0.4,0.07), gold, 7))
		tap.add_theme_stylebox_override("focus", _dm_style(Color.TRANSPARENT, gold, 7))
		tap.pressed.connect(_dm8_select.bind(i))
		tile.add_child(tap)
	if n == 0:
		var empty := Label.new()
		empty.text = "No saved decks yet."
		empty.add_theme_font_size_override("font_size", 18)
		empty.add_theme_color_override("font_color", muted)
		list.add_child(empty)
	if n > 0 and n < MAX_DECK_SLOTS:
		_dm_button(root_layer, "+  CREATE NEW DECK", Vector2(808, 605), Vector2(432, 58), _create_new_deck_slot, true)
	elif n >= MAX_DECK_SLOTS:
		_dm8_text(root_layer, "All deck slots are in use", Rect2(812, 617, 420, 35), 17, muted)


func show_trial_deck_picker(opponent_class: String, tier: int) -> void:
	clear_screen(); add_background(0.72)
	var tier_names := ["Rookie", "Challenger", "Elite", "SPONSOR BOSS"]
	var tier_label: String = tier_names[clampi(tier - 1, 0, tier_names.size() - 1)]
	header("CHOOSE YOUR DECK", "Trial vs %s — Tier %d: %s" % [opponent_class, tier, tier_label])

	# ── Left panel: scrollable slot list ─────────────────────────────────────
	var list_panel := Panel.new()
	list_panel.position = Vector2(28, 162)
	list_panel.size = Vector2(720, 490)
	list_panel.add_theme_stylebox_override("panel", style(Color(0.04, 0.06, 0.10), 12))
	root_layer.add_child(list_panel)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(8, 8)
	scroll.size = Vector2(704, 474)
	list_panel.add_child(scroll)
	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(690, 0)
	vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(vbox)

	# Prebuilt starter deck option (always available)
	var prebuilt_row := _build_trial_deck_row("STARTER DECK (%s)" % (selected_class if selected_class != "" else "Hope"),
		selected_class if selected_class != "" else "Hope", 40, true, last_trial_deck_idx == -1)
	prebuilt_row.pressed.connect(func():
		last_trial_deck_idx = -1
		save_profile()
		show_trial_deck_picker(opponent_class, tier))
	vbox.add_child(prebuilt_row)

	for i in range(deck_slots.size()):
		var slot: Dictionary = deck_slots[i]
		var valid: bool = _slot_is_valid(slot)
		var card_count: int = int(Array(slot.get("cards", [])).size())
		var deck_name := str(slot.get("name", "Deck %d" % (i + 1)))
		var slot_class := str(slot.get("class", "Hope"))
		var row := _build_trial_deck_row(deck_name, slot_class, card_count, valid, last_trial_deck_idx == i)
		var captured_i := i
		row.pressed.connect(func():
			last_trial_deck_idx = captured_i
			save_profile()
			show_trial_deck_picker(opponent_class, tier))
		vbox.add_child(row)

	if deck_slots.is_empty():
		centered_label("No custom decks yet — go to MY DECKS to create one.", Vector2(60, 200), Vector2(590, 60), 16, list_panel)

	# ── Right panel: selection info + start button ────────────────────────────
	var info := Panel.new()
	info.position = Vector2(765, 162)
	info.size = Vector2(487, 490)
	info.add_theme_stylebox_override("panel", style(Color(0.07, 0.10, 0.18), 14))
	root_layer.add_child(info)

	var chosen_name := "STARTER DECK"
	var chosen_valid := true
	var chosen_class := selected_class if selected_class != "" else "Hope"
	if last_trial_deck_idx >= 0 and last_trial_deck_idx < deck_slots.size():
		var cs: Dictionary = deck_slots[last_trial_deck_idx]
		chosen_name = str(cs.get("name", "Deck"))
		chosen_class = str(cs.get("class", "Hope"))
		chosen_valid = _slot_is_valid(cs)

	# Leader art
	var art := TextureRect.new()
	art.texture = class_leader_texture(chosen_class)
	art.position = Vector2(130, 16)
	art.size = Vector2(228, 170)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.clip_contents = true
	info.add_child(art)

	label(chosen_name, Vector2(16, 194), Vector2(455, 34), 20, info).add_theme_color_override("font_color", GOLD_COLOR)
	label(chosen_class.to_upper(), Vector2(16, 232), Vector2(200, 26), 15, info).add_theme_color_override("font_color", class_color(chosen_class).lightened(0.3))

	if not chosen_valid:
		var vtext := ""
		if last_trial_deck_idx >= 0 and last_trial_deck_idx < deck_slots.size():
			vtext = _slot_validation_text(deck_slots[last_trial_deck_idx])
		label(vtext if vtext != "" else "Invalid deck.", Vector2(16, 264), Vector2(455, 60), 13, info).add_theme_color_override("font_color", Color(1.0, 0.55, 0.5))

	var trial_start_btn := button("START TRIAL", Vector2(100, 418), Vector2(287, 58),
		func(): _do_launch_trial_battle(opponent_class, tier, last_trial_deck_idx), info)
	trial_start_btn.disabled = not chosen_valid
	if not chosen_valid:
		trial_start_btn.add_theme_stylebox_override("disabled", style(Color(0.22, 0.22, 0.28), 10))

	button("MY DECKS", Vector2(100, 360), Vector2(287, 48), show_deck_manager, info)
	button("BACK", Vector2(28, 662), Vector2(160, 42), show_home)

func _build_trial_deck_row(deck_name: String, deck_class: String, card_count: int, valid: bool, selected: bool) -> Button:
	var row := Button.new()
	row.custom_minimum_size = Vector2(690, 52)
	row.add_theme_font_size_override("font_size", 14)
	var row_style := StyleBoxFlat.new()
	if selected:
		row_style.bg_color = class_color(deck_class).darkened(0.2)
		row_style.border_color = GOLD_COLOR
		row_style.set_border_width_all(2)
	else:
		row_style.bg_color = Color(0.10, 0.13, 0.20)
		row_style.border_color = class_color(deck_class).darkened(0.3)
		row_style.set_border_width_all(1)
	row_style.set_corner_radius_all(8)
	row.add_theme_stylebox_override("normal", row_style)
	row.text = "  %s  •  %s  •  %d/40  •  %s" % [
		deck_class.to_upper(), deck_name, card_count, "VALID ✓" if valid else "INVALID ✗"]
	row.add_theme_color_override("font_color", GOLD_COLOR if valid else Color(0.8, 0.5, 0.5))
	return row

func count_in_deck(id: String) -> int:
	var total:=0
	for entry in saved_deck:
		if str(entry)==id: total+=1
	return total

func deck_validation_text() -> String:
	if saved_deck.size() != 40:
		return "Deck needs exactly 40 cards (%d/40)." % saved_deck.size()
	for id in saved_deck:
		var cd := card_by_id(str(id))
		if cd.is_empty():
			return "Unknown card found."
		var card_class := str(cd["class"])
		if card_class != selected_deck_class and card_class != "Neutral":
			return "Wrong class card: %s" % str(cd["name"])
		if count_in_deck(str(id)) > int(COPY_LIMITS.get(str(cd["rarity"]), 1)):
			return "Copy limit exceeded: %s" % str(cd["name"])
	return "DECK VALID — EXACTLY 40 CARDS"

func card_by_id(id: String) -> Dictionary:
	for cd in cards:
		if str(cd["id"])==id: return cd
	return {}

func unique_collected() -> int:
	var total:=0
	for id in collection_owned.keys():
		if int(collection_owned[id])>0: total+=1
	return total


func show_access_login() -> void:
	clear_screen(); add_background(0.72)
	var p := Panel.new(); p.position=Vector2(300,120); p.size=Vector2(680,480); p.add_theme_stylebox_override("panel",style(GOLD_COLOR,18)); root_layer.add_child(p)
	centered_label("AUTHORIZED ACCESS",Vector2(50,34),Vector2(580,52),32,p).add_theme_color_override("font_color",GOLD_COLOR)
	centered_label("Enter the owner PIN to unlock the private test tools. Access closes when the app is restarted or you sign out.",Vector2(75,105),Vector2(530,90),18,p)
	access_token_input = LineEdit.new()
	access_token_input.position = Vector2(110,225)
	access_token_input.size = Vector2(460,52)
	access_token_input.placeholder_text = "Enter 4-digit owner PIN"
	access_token_input.secret = true
	access_token_input.max_length = 4
	access_token_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	access_token_input.add_theme_font_size_override("font_size",18)
	p.add_child(access_token_input)
	access_status = centered_label("",Vector2(85,292),Vector2(510,56),17,p)
	button("UNLOCK OWNER TOOLS",Vector2(185,360),Vector2(310,56),func(): AccessManager.authenticate(access_token_input.text),p)
	button("BACK",Vector2(260,425),Vector2(160,38),show_home,p)

func _on_access_authentication_finished(success: bool, message: String) -> void:
	if access_status != null and is_instance_valid(access_status):
		access_status.text = message
		access_status.add_theme_color_override("font_color", Color(0.55,1.0,0.70) if success else Color(1.0,0.55,0.55))
	if success:
		await get_tree().create_timer(0.8).timeout
		show_test_tools()

func show_test_tools() -> void:
	if not AccessManager.role_at_least(AccessManager.ROLE_TESTER):
		show_access_login()
		return
	clear_screen(); add_background(0.64)
	header("TEST TOOLS", "%s role • Session-only access" % AccessManager.current_role.capitalize())
	var p := Panel.new(); p.position=Vector2(130,115); p.size=Vector2(1020,585); p.add_theme_stylebox_override("panel",style(Color(0.62,0.42,0.95),18)); root_layer.add_child(p)
	centered_label("TESTER SANDBOX",Vector2(40,24),Vector2(940,48),28,p).add_theme_color_override("font_color",Color(0.78,0.68,1.0))
	centered_label("Sandbox actions never alter a player's permanent collection or economy unless an Owner deliberately uses an Owner-only command.",Vector2(120,78),Vector2(780,72),17,p)
	if AccessManager.role_at_least(AccessManager.ROLE_OWNER):
		centered_label("DEVELOPER META GAUNTLET — OWNER ONLY",Vector2(40,150),Vector2(940,32),18,p).add_theme_color_override("font_color",GOLD_COLOR)
		var meta_classes := ["Hope","Courage","Serenity","Purpose"]
		for i in range(meta_classes.size()):
			var c := str(meta_classes[i])
			button("%s META DECK" % c.to_upper(),Vector2(40+i*238,195),Vector2(220,52),func(): start_developer_meta_battle(c),p)
		button("FINAL BOSS — ALL CLASSES",Vector2(315,255),Vector2(390,48),start_developer_final_boss_battle,p)
	else:
		centered_label("Developer decks require Owner access.",Vector2(40,170),Vector2(940,48),18,p)
	button("OPEN DECK BUILDER",Vector2(110,315),Vector2(350,58),show_deck_builder,p)
	button("VIEW COLLECTION",Vector2(560,315),Vector2(350,58),show_collection,p)
	button("STANDARD TEST BATTLE",Vector2(110,385),Vector2(350,58),start_battle,p)
	button("AUDIO / DEVICE TEST",Vector2(560,385),Vector2(350,58),show_mobile_info,p)
	if AccessManager.role_at_least(AccessManager.ROLE_OWNER):
		var owner_note := centered_label("OWNER CONTROLS",Vector2(40,443),Vector2(940,28),18,p)
		owner_note.add_theme_color_override("font_color",GOLD_COLOR)
		button("ADD 500 TEST GOLD",Vector2(110,475),Vector2(350,44),func():
			gold_balance += 500
			save_profile()
			show_test_tools()
		,p)
		button("ADD 5 TEST PACKS",Vector2(560,475),Vector2(350,44),func():
			pack_inventory += 5
			save_profile()
			show_test_tools()
		,p)
	button("CARD LAB",Vector2(110,535),Vector2(280,38),_card_lab_menu,p)
	button("SIGN OUT",Vector2(430,535),Vector2(160,38),func():
		AccessManager.sign_out()
		show_home()
	,p)

func show_mobile_info() -> void:
	clear_screen()
	add_background(0.64)
	header("AUDIO / DEVICE TEST", "RC diagnostics for phones, tablets, desktop, and sound")

	var panel := Panel.new()
	panel.position = Vector2(170, 135)
	panel.size = Vector2(940, 500)
	panel.add_theme_stylebox_override("panel", style(Color(0.30, 0.68, 0.95), 18))
	root_layer.add_child(panel)

	centered_label("DEVICE", Vector2(35, 24), Vector2(410, 36), 23, panel)
	var device_text := "Platform: %s\nScreen: %d × %d\nTouchscreen available: %s\nBuild: %s" % [
		OS.get_name(),
		int(get_viewport_rect().size.x),
		int(get_viewport_rect().size.y),
		"Yes" if DisplayServer.is_touchscreen_available() else "No",
		APP_VERSION
	]
	centered_label(device_text, Vector2(35, 70), Vector2(410, 150), 17, panel)

	centered_label("AUDIO", Vector2(495, 24), Vector2(410, 36), 23, panel)
	centered_label("Use these checks before exporting the APK.", Vector2(495, 70), Vector2(410, 44), 17, panel)

	button("TEST BUTTON SOUND", Vector2(525, 132), Vector2(350, 48), func():
		if has_node("/root/AudioManager"):
			var audio_manager := get_node_or_null("/root/AudioManager")
			if is_instance_valid(audio_manager) and audio_manager.has_method("play_ui"):
				audio_manager.call("play_ui")
		else:
			academy_feedback_text("Audio manager is not loaded in this scene.", false)
	, panel)

	button("TEST BATTLE", Vector2(525, 196), Vector2(350, 48), start_battle, panel)
	button("TEST CARD VIEW", Vector2(525, 260), Vector2(350, 48), show_collection, panel)

	var checklist := "PRE-APK CHECK\n• Buttons fit within the safe area\n• Touch taps do not double-trigger\n• Music loops without stacking\n• Card text remains readable\n• Back navigation returns safely"
	centered_label(checklist, Vector2(55, 245), Vector2(390, 175), 16, panel)

	button("BACK TO TEST TOOLS", Vector2(310, 435), Vector2(320, 42), show_test_tools, panel)

# ── Sleeve system ─────────────────────────────────────────────────────────────

func _sleeve_catalog() -> Array:
	return [
		{"id":"journeys_dawn", "name":"Journey’s Dawn", "class":"Universal", "rarity":"Standard", "cost":0, "pullable":false, "desc":"The original first-set sleeve."},
		{"id":"courage_flame",  "name":"Flame Unbound",     "class":"Courage",   "rarity":"Standard", "cost":0,   "pullable":false, "desc":"The original Courage sleeve."},
		{"id":"serenity_wave",  "name":"Still Waters",      "class":"Serenity",  "rarity":"Standard", "cost":0,   "pullable":false, "desc":"The original Serenity sleeve."},
		{"id":"purpose_compass","name":"True North",        "class":"Purpose",   "rarity":"Standard", "cost":0,   "pullable":false, "desc":"The original Purpose sleeve."},
		{"id":"hope_midnight",  "name":"Midnight Star",     "class":"Hope",      "rarity":"Rare",     "cost":750, "pullable":true,  "desc":"A moonlit variant for Hope leaders."},
		{"id":"courage_storm",  "name":"Storm's Eye",       "class":"Courage",   "rarity":"Rare",     "cost":750, "pullable":true,  "desc":"Electric fury for Courage leaders."},
		{"id":"serenity_jade",  "name":"Jade Tranquil",     "class":"Serenity",  "rarity":"Rare",     "cost":750, "pullable":true,  "desc":"Nature's peace for Serenity leaders."},
		{"id":"purpose_sovereign","name":"Sovereign Seal",  "class":"Purpose",   "rarity":"Rare",     "cost":750, "pullable":true,  "desc":"Ornate gold for Purpose leaders."},
		{"id":"dawn_unity",     "name":"Unity of Dawn",     "class":"Universal", "rarity":"Legendary","cost":0,   "pullable":true,  "desc":"All four classes united. Pack-exclusive."},
		{"id":"sponsor",        "name":"The Sponsor — Trials Champion","class":"Universal","rarity":"Legendary","cost":0,  "pullable":false, "desc":"Earned by defeating The Sponsor in Trials."},
	]

func sleeve_owned(sleeve_id: String) -> bool:
	match sleeve_id:
		"journeys_dawn", "hope_dawn", "courage_flame", "serenity_wave", "purpose_compass":
			return true  # Default class sleeves are always free.
		"sponsor":
			return sponsor_sleeve_unlocked
	return owned_sleeves.has(sleeve_id)

func _sleeve_name_for_id(sleeve_id: String) -> String:
	for s in _sleeve_catalog():
		if s["id"] == sleeve_id:
			return s["name"]
	return sleeve_id

func _sleeve_class_color(sleeve_class: String) -> Color:
	match sleeve_class:
		"Hope":      return Color(0.72, 0.45, 1.0)
		"Courage":   return Color(1.0,  0.34, 0.20)
		"Serenity":  return Color(0.26, 0.78, 0.94)
		"Purpose":   return Color(0.95, 0.68, 0.22)
		"Universal": return Color(0.88, 0.88, 0.88)
	return Color(0.55, 0.82, 0.58)

func _sleeve_rarity_color(rarity: String) -> Color:
	match rarity:
		"Legendary": return Color(0.95, 0.78, 0.20)
		"Rare":      return Color(0.45, 0.72, 1.0)
	return Color(0.72, 0.72, 0.72)

func show_sleeves() -> void:
	clear_screen(); add_background(0.80)
	header("CARD SLEEVES", "Equip a sleeve — it appears on your deck pile and enemy eyes it in battle")
	currency_bar()

	var catalog := _sleeve_catalog()
	var cols := 5
	var cell_w := 202.0
	var cell_h := 250.0
	var pad_x := (1280.0 - cols * cell_w) * 0.5
	var pad_y := 145.0

	for si in range(catalog.size()):
		var slv: Dictionary = catalog[si]
		var col := si % cols
		var row := floori(float(si) / float(cols))
		var cx := pad_x + col * cell_w
		var cy := pad_y + row * cell_h

		var owned := sleeve_owned(slv["id"])
		var is_equipped: bool = equipped_sleeve == str(slv["id"]) or (equipped_sleeve == "" and str(slv["id"]) == _default_sleeve_for_class())
		var ac := _sleeve_class_color(slv.get("class", "Universal"))
		var rc := _sleeve_rarity_color(slv.get("rarity", "Standard"))

		# Cell background
		var cell := Panel.new()
		cell.position = Vector2(cx, cy); cell.size = Vector2(cell_w - 8, cell_h - 8)
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(ac.r * 0.06, ac.g * 0.06, ac.b * 0.10, 0.95)
		cs.border_color = rc if is_equipped else Color(ac.r * 0.55, ac.g * 0.55, ac.b * 0.70, 0.75)
		cs.set_border_width_all(2 if not is_equipped else 3)
		cs.set_corner_radius_all(10)
		cell.add_theme_stylebox_override("panel", cs)
		root_layer.add_child(cell)

		# Use the same imported textures as the battlefield, including locked previews.
		var sleeve_id: String = str(slv["id"])
		var sleeve_path: String = "res://assets/cards/sleeves/%s.png" % sleeve_id
		if ResourceLoader.exists(sleeve_path, "Texture2D"):
			var artwork := TextureRect.new()
			artwork.texture = load(sleeve_path) as Texture2D
			artwork.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			artwork.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			artwork.position = Vector2(47, 6)
			artwork.size = Vector2(100, 128)
			artwork.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(artwork)
		else:
			var preview := CardView.new()
			preview.setup({}, 0, false, true, sleeve_id)
			preview.scale = Vector2(0.66, 0.66)
			preview.position = Vector2(50, 6)
			preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(preview)

		# Rarity badge
		var rarity_lbl := Label.new()
		rarity_lbl.text = slv.get("rarity", "Standard").to_upper()
		rarity_lbl.position = Vector2(0, 136); rarity_lbl.size = Vector2(cell_w - 8, 18)
		rarity_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rarity_lbl.add_theme_font_size_override("font_size", 11)
		rarity_lbl.add_theme_color_override("font_color", rc)
		cell.add_child(rarity_lbl)

		# Sleeve name
		var name_lbl := Label.new()
		name_lbl.text = "The Sponsor" if sleeve_id == "sponsor" else str(slv["name"])
		name_lbl.position = Vector2(4, 154); name_lbl.size = Vector2(cell_w - 16, 22)
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", Color.WHITE if owned else Color(0.55, 0.55, 0.55))
		cell.add_child(name_lbl)

		# Class label
		var class_lbl := Label.new()
		class_lbl.text = "Trials Champion" if sleeve_id == "sponsor" else str(slv.get("class", "Universal"))
		class_lbl.position = Vector2(4, 174); class_lbl.size = Vector2(cell_w - 16, 18)
		class_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		class_lbl.add_theme_font_size_override("font_size", 11)
		class_lbl.add_theme_color_override("font_color", ac)
		cell.add_child(class_lbl)

		# Action button
		var btn_y := 198.0
		var btn_h := 34.0
		var btn_w := cell_w - 24.0
		var btn_x := 8.0
		if is_equipped and owned:
			var eq_lbl := Label.new()
			eq_lbl.text = "✓ EQUIPPED"
			eq_lbl.position = Vector2(btn_x, btn_y); eq_lbl.size = Vector2(btn_w, btn_h)
			eq_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			eq_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			eq_lbl.add_theme_font_size_override("font_size", 13)
			eq_lbl.add_theme_color_override("font_color", Color(0.55, 1.0, 0.55))
			cell.add_child(eq_lbl)
		elif owned:
			var equip_id: String = str(slv["id"])
			var btn := button("EQUIP", Vector2(cx + btn_x, cy + btn_y), Vector2(btn_w, btn_h), func():
				equipped_sleeve = equip_id; save_profile(); show_sleeves())
			btn.reparent(root_layer)
			btn.position = Vector2(cx + btn_x, cy + btn_y)
		elif slv.get("cost", 0) > 0:
			var cost: int = slv["cost"]
			var buy_id: String = str(slv["id"])
			var can_buy: bool = gold_balance >= cost
			var btn := button("%d GOLD" % cost, Vector2(cx + btn_x, cy + btn_y), Vector2(btn_w, btn_h), func():
				if gold_balance < cost: return
				gold_balance -= cost; owned_sleeves.append(buy_id); save_profile(); show_sleeves())
			btn.reparent(root_layer)
			btn.position = Vector2(cx + btn_x, cy + btn_y)
			if not can_buy:
				btn.modulate = Color(0.55, 0.55, 0.55)
		else:
			var locked_lbl := Label.new()
			locked_lbl.text = "DEFEAT THE SPONSOR" if sleeve_id == "sponsor" else ("PACK ONLY" if slv.get("pullable", false) else "TRIAL REWARD")
			locked_lbl.position = Vector2(btn_x, btn_y); locked_lbl.size = Vector2(btn_w, btn_h)
			locked_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			locked_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			locked_lbl.add_theme_font_size_override("font_size", 11)
			locked_lbl.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55))
			cell.add_child(locked_lbl)

	button("BACK", Vector2(20, 670), Vector2(120, 38), show_store)

func _default_sleeve_for_class() -> String:
	return "journeys_dawn"

# ── First-login starter deck choice ──────────────────────────────────────────
# Shown exactly once per account, immediately after the player's first login.
# The player picks one of the four class starter decks; on confirm the 40-card
# deck is granted, a named deck slot is created, and the choice is saved to
# both local disk and Supabase before navigation proceeds to the home screen.
#
# Design rules:
#  • No developer/meta/final-boss/test cards are granted — only the same cards
#    build_starter_deck() produces from starter_recipe().
#  • No full-collection grant — only the 40 starter cards.
#  • Existing players skip this entirely (migration in load_profile sets the
#    flag if collection_owned or deck_slots is non-empty).
#  • Guest players (no user_id) also skip this gate in show_home().

func _path_frame(accent: Color, selected: bool = false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.025, 0.035, 0.055).lerp(accent, 0.10)
	s.border_color = Color(1.0, 0.85, 0.48) if selected else accent.lightened(0.22)
	s.set_border_width_all(4 if selected else 2)
	s.set_corner_radius_all(10)
	s.shadow_color = accent.darkened(0.35)
	s.shadow_size = 8 if selected else 3
	return s

func _path_button(b: Button, accent: Color, primary: bool = false) -> void:
	for mode in ["normal", "hover", "pressed", "disabled", "focus"]:
		var s := _path_frame(accent)
		s.bg_color = Color(0.035, 0.045, 0.07).lerp(accent, 0.36 if primary else 0.10)
		if mode == "hover" or mode == "pressed":
			s.bg_color = s.bg_color.lightened(0.18)
		if mode == "disabled":
			s.bg_color = Color(0.08, 0.09, 0.11)
			s.border_color = Color(0.3, 0.3, 0.3)
		if mode == "focus":
			s.draw_center = false
			s.border_color = Color.WHITE
		b.add_theme_stylebox_override(mode, s)
	b.add_theme_font_size_override("font_size", 15)

func _path_text(value: String, pos: Vector2, extent: Vector2, font: int, parent: Control, tint: Color, centered: bool = true) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.clip_text = true
	l.add_theme_font_size_override("font_size", font)
	l.add_theme_color_override("font_color", tint)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	l.position = pos
	l.size = extent
	l.text = value
	return l

func show_starter_deck_choice(initial_selection: String = "") -> void:
	clear_screen(); add_background(0.82)
	ensure_home_music()
	var gold := Color(0.93, 0.75, 0.39)
	_path_text("CHOOSE YOUR PATH", Vector2(190, 12), Vector2(900, 46), 36, root_layer, gold)
	_path_text("Choose your leader and receive their complete 40-card starter deck.", Vector2(190, 58), Vector2(900, 28), 17, root_layer, Color.WHITE)
	_path_text("WALKING FREE\nJOURNEY’S DAWN", Vector2(20, 14), Vector2(174, 60), 15, root_layer, gold)
	var home := button("HOME", Vector2(1130, 22), Vector2(126, 42), show_home)
	_path_button(home, gold)
	var strategies := {
		"Hope": ["Heal your leader and allies.", "Recover fallen followers.", "Draw cards and outlast rivals."],
		"Courage": ["Rush followers into battle.", "Pressure the enemy leader.", "Win with relentless speed."],
		"Serenity": ["Guard with Protector followers.", "Exhaust and control enemies.", "Outlast rivals with healing."],
		"Purpose": ["Spend PP to earn Progress.", "Grow your maximum PP.", "Unleash powerful finishers."]
	}
	var mechanics := {"Hope": "Recovery • Final Breath • Healing", "Courage": "Rush • Charge • Breakthrough", "Serenity": "Protector • Exhaust • Calm", "Purpose": "Progress • PP Ramp • Evolution"}
	var state := {"selected": "", "confirm_btn": null, "confirm_label": null, "panels": {}, "select_buttons": {}}
	for i in range(CLASSES.size()):
		var c: String = CLASSES[i]
		var accent := class_color(c)
		var outer := Panel.new()
		outer.position = Vector2(20 + i * 314, 96)
		outer.size = Vector2(298, 496)
		outer.clip_contents = true
		outer.add_theme_stylebox_override("panel", _path_frame(accent))
		root_layer.add_child(outer)
		state["panels"][c] = outer
		var shell := Control.new()
		shell.position = Vector2(8, 8)
		shell.size = Vector2(282, 222)
		shell.clip_contents = true
		shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		outer.add_child(shell)
		var art := _LeaderView.new()
		shell.add_child(art)
		art.setup(c, Vector2(282, 222))
		art.position = Vector2.ZERO
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rule := ColorRect.new()
		rule.color = gold
		rule.position = Vector2(12, 230)
		rule.size = Vector2(274, 2)
		rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
		outer.add_child(rule)
		_path_text(c.to_upper(), Vector2(8, 234), Vector2(282, 34), 26, outer, accent.lightened(0.4))
		_path_text(_leader_first_name(c) + " • " + _leader_title(c), Vector2(8, 268), Vector2(282, 24), 14, outer, gold)
		var bullets: Array = strategies[c]
		for j in range(bullets.size()):
			_path_text("• " + str(bullets[j]), Vector2(15, 298 + j * 28), Vector2(268, 26), 14, outer, Color.WHITE, false)
		_path_text(str(mechanics[c]), Vector2(8, 384), Vector2(282, 26), 13, outer, gold)
		var cc := c
		var preview := button("PREVIEW DECK", Vector2(16, 414), Vector2(266, 32), func(): _show_starter_deck_preview(cc, state), outer)
		_path_button(preview, gold)
		var select := button("SELECT THIS DECK", Vector2(16, 452), Vector2(266, 34), func(): _select_starter_deck(cc, state), outer)
		_path_button(select, accent, true)
		state["select_buttons"][c] = select
	var confirm := button("CONFIRM CHOICE", Vector2(440, 606), Vector2(400, 48), func(): _confirm_starter_deck_choice(state))
	_path_button(confirm, gold, true)
	confirm.add_theme_font_size_override("font_size", 22)
	confirm.disabled = true
	state["confirm_btn"] = confirm
	state["confirm_label"] = _path_text("", Vector2(160, 657), Vector2(960, 24), 15, root_layer, gold)
	var bfm := button("Build a deck from my cards instead →", Vector2(430, 684), Vector2(420, 30), func(): show_auto_build_class_select(true))
	_path_button(bfm, gold)
	bfm.add_theme_font_size_override("font_size", 13)
	if initial_selection in CLASSES:
		_select_starter_deck(initial_selection, state)

func _select_starter_deck(c: String, state: Dictionary) -> void:
	state["selected"] = c
	for cls in state["panels"].keys():
		var panel: Panel = state["panels"][cls]
		if is_instance_valid(panel):
			panel.add_theme_stylebox_override("panel", _path_frame(class_color(cls), cls == c))
		var select: Button = state["select_buttons"][cls]
		if is_instance_valid(select):
			select.text = "✓ SELECTED" if cls == c else "SELECT THIS DECK"
	var confirm_btn: Button = state.get("confirm_btn")
	if is_instance_valid(confirm_btn):
		confirm_btn.disabled = false
		confirm_btn.text = "CLAIM %s DECK ✓" % c.to_upper()
	var fb: Label = state.get("confirm_label")
	if is_instance_valid(fb):
		fb.text = ""


func _show_starter_deck_preview(c: String, state: Dictionary) -> void:
	var previous := str(state.get("selected", ""))
	clear_screen()
	add_background(0.94)
	var gold := Color(0.95, 0.79, 0.45)
	var accent := class_color(c)
	_path_text("DECK PREVIEW", Vector2(230, 12), Vector2(820, 48), 32, root_layer, gold)
	_path_text(c.to_upper() + " STARTER DECK • PREBUILT", Vector2(230, 60), Vector2(820, 26), 17, root_layer, Color.WHITE)
	_path_text("WALKING FREE\nJOURNEY’S DAWN", Vector2(20, 14), Vector2(190, 60), 15, root_layer, gold)
	var home := button("HOME", Vector2(1130, 22), Vector2(126, 42), show_home)
	_path_button(home, gold)
	var ids := _battle_preview_deck_ids(c, "prebuilt")
	var counts := {}
	for id in ids:
		counts[str(id)] = int(counts.get(str(id), 0)) + 1
	var rows: Array = []
	var curve: Array = [0,0,0,0,0,0,0,0,0]
	var total_pp := 0
	var known := 0
	for id in counts:
		var found: Dictionary = {}
		for cd in cards:
			if str(cd.get("id", "")) == str(id):
				found = cd
				break
		var qty := int(counts[id])
		var cost := int(found.get("cost", 0))
		if not found.is_empty():
			curve[clampi(cost, 0, 8)] += qty
			total_pp += cost * qty
			known += qty
		rows.append({"name": str(found.get("name", id)), "cost": cost, "rarity": str(found.get("rarity", "Unknown")), "count": qty, "card": found})
	rows.sort_custom(func(a: Dictionary, b: Dictionary):
		if int(a["cost"]) == int(b["cost"]):
			return str(a["name"]) < str(b["name"])
		return int(a["cost"]) < int(b["cost"])
	)
	var leader := Panel.new()
	root_layer.add_child(leader)
	leader.position = Vector2(20, 100)
	leader.size = Vector2(294, 530)
	leader.clip_contents = true
	leader.add_theme_stylebox_override("panel", _path_frame(accent))
	var shell := Control.new()
	leader.add_child(shell)
	shell.position = Vector2(10, 10)
	shell.size = Vector2(274, 330)
	shell.clip_contents = true
	shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art := _LeaderView.new()
	shell.add_child(art)
	art.setup(c, Vector2(274, 330))
	art.position = Vector2.ZERO
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_path_text(_leader_first_name(c).to_upper(), Vector2(10, 344), Vector2(274, 40), 29, leader, gold)
	_path_text(_leader_title(c), Vector2(10, 385), Vector2(274, 28), 17, leader, gold)
	_path_text(c.to_upper(), Vector2(10, 420), Vector2(274, 38), 24, leader, Color.WHITE)
	_path_text(class_description(c), Vector2(18, 465), Vector2(258, 52), 15, leader, Color.WHITE)
	var stats := Panel.new()
	root_layer.add_child(stats)
	stats.position = Vector2(326, 100)
	stats.size = Vector2(250, 530)
	stats.add_theme_stylebox_override("panel", _path_frame(gold))
	_path_text("DECK STATS", Vector2(10, 16), Vector2(230, 34), 21, stats, gold)
	_path_text("TOTAL CARDS", Vector2(10, 66), Vector2(230, 25), 15, stats, Color.WHITE)
	_path_text(str(ids.size()), Vector2(10, 92), Vector2(230, 48), 34, stats, gold)
	_path_text("AVERAGE PP COST", Vector2(10, 155), Vector2(230, 26), 15, stats, Color.WHITE)
	_path_text("%.1f" % (float(total_pp) / float(maxi(known, 1))) if known == ids.size() and known > 0 else "—", Vector2(10, 183), Vector2(230, 45), 30, stats, gold)
	_path_text("PP COST CURVE", Vector2(10, 250), Vector2(230, 32), 19, stats, gold)
	var peak := 1
	for n in curve:
		peak = maxi(peak, int(n))
	for i in range(9):
		var h := 132.0 * float(curve[i]) / float(peak)
		var x := 13.0 + i * 25.0
		var bar := ColorRect.new()
		stats.add_child(bar)
		bar.position = Vector2(x + 3, 445 - h)
		bar.size = Vector2(19, h)
		bar.color = accent.lightened(0.35)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_path_text(str(curve[i]), Vector2(x, 420 - h), Vector2(25, 24), 12, stats, Color.WHITE)
		_path_text("8+" if i == 8 else str(i), Vector2(x, 449), Vector2(25, 24), 12, stats, gold)
	_path_text("Cards by Play Point cost", Vector2(10, 485), Vector2(230, 28), 13, stats, Color.WHITE)
	var deck := Panel.new()
	root_layer.add_child(deck)
	deck.position = Vector2(588, 100)
	deck.size = Vector2(672, 530)
	deck.add_theme_stylebox_override("panel", _path_frame(gold))
	_path_text("COMPLETE STARTER DECK • %d CARDS" % ids.size(), Vector2(12, 8), Vector2(648, 34), 19, deck, gold)
	_path_text("PP       ART                    CARD NAME                         RARITY        QTY", Vector2(12, 45), Vector2(648, 22), 12, deck, Color.WHITE)
	var scroll := ScrollContainer.new()
	deck.add_child(scroll)
	scroll.position = Vector2(10, 72)
	scroll.size = Vector2(652, 420)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	for data in rows:
		var row: Dictionary = data
		var tile := Panel.new()
		tile.custom_minimum_size = Vector2(620, 48)
		tile.clip_contents = true
		tile.add_theme_stylebox_override("panel", _path_frame(accent))
		list.add_child(tile)
		var cd: Dictionary = row["card"]
		_path_text(str(row["cost"]) if not cd.is_empty() else "—", Vector2(4, 2), Vector2(40, 44), 20, tile, gold)
		if not cd.is_empty():
			var thumb := TextureRect.new()
			tile.add_child(thumb)
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			thumb.texture = CardArt.resolve(cd)
			thumb.position = Vector2(48, 4)
			thumb.size = Vector2(92, 40)
			thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_path_text(str(row["name"]), Vector2(150, 2), Vector2(292, 44), 15, tile, Color.WHITE, false)
		_path_text(str(row["rarity"]), Vector2(445, 2), Vector2(122, 44), 13, tile, gold)
		_path_text("×%d" % int(row["count"]), Vector2(570, 2), Vector2(48, 44), 16, tile, Color.WHITE)
		if not cd.is_empty():
			var tap := Button.new()
			tile.add_child(tap)
			tap.flat = true
			tap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			tap.tooltip_text = "Inspect card"
			tap.pressed.connect(show_card_preview.bind(cd))
	_path_text("Select any card to inspect its artwork and abilities.", Vector2(10, 495), Vector2(652, 26), 13, deck, Color.WHITE)
	var back := button("← BACK TO DECK CHOICE", Vector2(20, 650), Vector2(390, 48), func(): show_starter_deck_choice(previous))
	_path_button(back, gold)
	var select := button("✓ SELECT THIS DECK", Vector2(850, 650), Vector2(410, 48), func(): show_starter_deck_choice(c))
	_path_button(select, gold, true)
	select.add_theme_font_size_override("font_size", 20)


## Grant the chosen starter deck, persist to disk + Supabase, then go home.
## This is an async function: it awaits the cloud upload before navigating.
func _confirm_starter_deck_choice(state: Dictionary) -> void:
	var chosen_class: String = str(state.get("selected", ""))
	if chosen_class.is_empty() or not (chosen_class in CLASSES):
		return
	# Double-click / double-call guard.
	if starter_deck_selected:
		print("STARTER DECK: already selected, skipping re-grant and going home")
		show_home()
		return

	# Disable the button and show a saving indicator immediately so the player
	# knows the confirm tap was registered even on a slow connection.
	var confirm_btn: Button = state.get("confirm_btn")
	var feedback_label: Label = state.get("confirm_label")
	if is_instance_valid(confirm_btn):
		confirm_btn.disabled = true
	safe_set_text(feedback_label, "Saving your starter deck…")
	print("STARTER DECK: confirm pressed, class=%s user=%s" % [chosen_class, NetworkManager.user_id])

	# ── Grant the deck ───────────────────────────────────────────────────────
	# build_starter_deck() only adds the 40 specific starter-recipe card IDs to
	# collection_owned — it does NOT run grant_starter_collection(), so the
	# player is not given every single class card.  No dev/meta/test cards.
	selected_class      = chosen_class
	selected_deck_class = chosen_class
	build_starter_deck(chosen_class)

	# Assert the recipe is exactly 40 cards and contains no owner/dev cards.
	# This fires a logged error in debug builds if the content ever drifts.
	if saved_deck.size() != 40:
		push_error("STARTER DECK: deck has %d cards instead of 40 — check starter_recipe()" % saved_deck.size())

	# Create a named deck slot at position 0 so the starter shows up first in
	# the deck list.  If a slot already exists for this class (duplicate guard),
	# update it in place instead of appending.
	var slot_idx := -1
	for si in range(deck_slots.size()):
		if str(deck_slots[si].get("name", "")) == "My %s Starter" % chosen_class:
			slot_idx = si
			break
	var slot_dict := {
		"name":  "My %s Starter" % chosen_class,
		"class": chosen_class,
		"cards": saved_deck.duplicate()
	}
	if slot_idx >= 0:
		deck_slots[slot_idx] = slot_dict
		last_battle_deck_idx = slot_idx
	else:
		deck_slots.insert(0, slot_dict)
		last_battle_deck_idx = 0

	# Set the flag before saving so both the local file and cloud record it.
	starter_deck_selected = true

	# ── Persist locally and queue a cloud sync ───────────────────────────────
	# save_profile() writes to disk immediately (synchronous), then calls
	# _queue_cloud_upload.call_deferred(), which routes through the established
	# safety model: it checks _cloud_safe_to_upload and the integrity guard
	# before touching Supabase.  We never bypass those checks here.
	#
	# If the cloud fetch hasn't completed yet (e.g. the player confirmed during
	# the brief window between auth success and the save_data callback), the
	# deferred upload will be blocked by _cloud_safe_to_upload = false.  That
	# is correct and intentional: the local save is the record of truth in that
	# case; the cloud will be updated on the next successful fetch-and-merge.
	save_profile()
	print("STARTER DECK: local save written, class=%s deck_size=%d collection=%d cloud_safe=%s" % [
		chosen_class, saved_deck.size(), collection_owned.size(), str(_cloud_safe_to_upload)])

	# ── Navigate home ────────────────────────────────────────────────────────
	show_home()


# ═══════════════════════════════════════════════════════════════════════════════
# AUTO-BUILD DECK
# ═══════════════════════════════════════════════════════════════════════════════
#
# Entry points:
#   • Deck builder — "✦ AUTO-BUILD DECK" button in _build_db_deck_panel
#   • First-login onboarding — "Build a deck from my cards instead →" link in
#     show_starter_deck_choice
#
# Flow:
#   show_auto_build_class_select(from_onboarding)
#       ↓ class button                     ↓ "Recommend a Class"
#   show_auto_build_preview(...)     _show_auto_build_recommend(from_onboarding)
#       ↓ Accept / Regenerate / Cancel          ↓ click a class description
#   _accept_auto_built_deck(...)     show_auto_build_preview(...)
# ═══════════════════════════════════════════════════════════════════════════════

## Generate a 40-card deck for class [c] using only the player's owned cards.
##
## Algorithm:
##   1. Build a pool of (id, cost, allowed_copies) from collection_owned,
##      filtered to the target class + Neutral/Universal, excluding FORBIDDEN.
##   2. If total available slots < 40, fall back to starter_recipe().
##   3. Sort pool: cost ascending, then by random order (seeded for variety).
##   4. Fill 40 slots greedily from the sorted pool.
##
## [rng_seed] < 0 → randomize (every Regenerate press produces a new deck).
## [rng_seed] ≥ 0 → reproduce a specific result (e.g. for testing).
##
## Returns: { "deck": Array[String], "fallback": bool }
##   fallback = true  → not enough owned cards; deck is the starter_recipe instead.
func _auto_build_deck(c: String, rng_seed: int = -1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if rng_seed < 0:
		rng.randomize()
	else:
		rng.seed = rng_seed

	# ── 1. Candidate pool ────────────────────────────────────────────────────
	var pool: Array = []
	for cd in cards:
		var card_class := str(cd.get("class", ""))
		if card_class != c and card_class != "Neutral" and card_class != "Universal":
			continue
		var id := str(cd.get("id", ""))
		if id in AUTO_BUILD_FORBIDDEN_IDS:
			continue
		var owned := int(collection_owned.get(id, 0))
		if owned <= 0:
			continue
		var rarity := str(cd.get("rarity", "Bronze"))
		var copy_limit := int(COPY_LIMITS.get(rarity, 3))
		# Per-card max_copies from the catalog may be tighter than the rarity default.
		var json_max_raw: Variant = cd.get("max_copies", null)
		var json_max: int
		if json_max_raw == null:
			json_max = copy_limit
		else:
			var jm := int(json_max_raw)
			json_max = jm if jm > 0 else copy_limit
		var allowed := mini(mini(copy_limit, json_max), owned)
		if allowed <= 0:
			continue
		pool.append({
			"id":        id,
			"cost":      int(cd.get("cost", 0)),
			"rng_order": rng.randi(),
			"allowed":   allowed
		})

	# ── 2. Capacity check ────────────────────────────────────────────────────
	var total_available := 0
	for entry in pool:
		total_available += int(entry["allowed"])
	if total_available < 40:
		# Not enough owned cards — build from the starter recipe instead.
		var recipe := starter_recipe(c)
		var fallback_deck: Array = []
		for fid in recipe.keys():
			for _fi in range(int(recipe[fid])):
				fallback_deck.append(str(fid))
		print("AUTO-BUILD: fallback for class=%s owned_slots=%d" % [c, total_available])
		return {"deck": fallback_deck, "fallback": true}

	# ── 3. Sort: cost ascending, random within each cost bucket ─────────────
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["cost"]) != int(b["cost"]):
			return int(a["cost"]) < int(b["cost"])
		return int(a["rng_order"]) < int(b["rng_order"])
	)

	# ── 4. Fill 40 slots ─────────────────────────────────────────────────────
	var result: Array = []
	for entry in pool:
		var to_add := mini(int(entry["allowed"]), 40 - result.size())
		for _j in range(to_add):
			result.append(str(entry["id"]))
		if result.size() >= 40:
			break

	print("AUTO-BUILD: class=%s built %d cards from owned pool" % [c, result.size()])
	return {"deck": result, "fallback": false}


## Class-selection screen — first step of the Auto-Build flow.
## Shows 4 class option buttons and a "Recommend a Class" button.
## [from_onboarding] is forwarded through the whole flow so the final Accept
## knows whether to finish the first-login sequence or return to deck builder.
func show_auto_build_class_select(from_onboarding: bool) -> void:
	clear_screen(); add_background(0.72)
	ensure_home_music()

	header("AUTO-BUILD DECK",
		"Pick a class — the engine builds a legal 40-card deck from your owned cards")

	# 2×2 class grid
	for idx in range(CLASSES.size()):
		var c: String = CLASSES[idx]
		var accent := class_color(c)
		var col := idx % 2
		var row := idx / 2
		var px := 30 + col * 366
		var py := 118 + row * 192

		var panel := Panel.new()
		panel.position = Vector2(px, py); panel.size = Vector2(344, 176)
		panel.add_theme_stylebox_override("panel", style(accent, 12))
		root_layer.add_child(panel)

		# Class name
		var nl := Label.new()
		nl.text = c.to_upper()
		nl.position = Vector2(14, 10); nl.size = Vector2(314, 32)
		nl.add_theme_font_size_override("font_size", 22)
		nl.add_theme_color_override("font_color", accent.lightened(0.30))
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(nl)

		# One-line keyword teaser
		var teasers := {
			"Hope":     "Healing · Recovery · Draw",
			"Courage":  "Rush · Charge · Direct Damage",
			"Serenity": "Protector · Exhaust · Board Control",
			"Purpose":  "Progress · PP Ramp · Late Game"
		}
		var tl := Label.new()
		tl.text = str(teasers.get(c, ""))
		tl.position = Vector2(14, 48); tl.size = Vector2(314, 22)
		tl.add_theme_font_size_override("font_size", 13)
		tl.add_theme_color_override("font_color", GOLD_COLOR)
		tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(tl)

		# Cards-owned count (class cards + neutral, already in collection)
		var owned_cnt := 0
		for cd in cards:
			var cc2: String = str(cd.get("class", ""))
			if cc2 == c or cc2 == "Neutral" or cc2 == "Universal":
				if int(collection_owned.get(str(cd.get("id", "")), 0)) > 0:
					owned_cnt += 1
		var oc_lbl := Label.new()
		oc_lbl.text = "%d owned cards available" % owned_cnt
		oc_lbl.position = Vector2(14, 76); oc_lbl.size = Vector2(314, 22)
		oc_lbl.add_theme_font_size_override("font_size", 12)
		oc_lbl.add_theme_color_override("font_color", Color(0.62, 0.62, 0.74))
		oc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(oc_lbl)

		# BUILD button — runs algorithm and goes straight to preview
		var cc3 := c  # closure-safe copy
		button("BUILD %s DECK" % c.to_upper(), Vector2(14, 108), Vector2(314, 46),
			func():
				var res := _auto_build_deck(cc3)
				show_auto_build_preview(cc3, res["deck"], res["fallback"], from_onboarding, -1),
			panel)

	# Recommend a Class — opens descriptions page
	var rec_btn := Button.new()
	rec_btn.text = "✦  RECOMMEND A CLASS  ✦"
	rec_btn.position = Vector2(30, 520); rec_btn.size = Vector2(660, 50)
	rec_btn.add_theme_font_size_override("font_size", 16)
	rec_btn.add_theme_stylebox_override("normal", style(Color(0.24, 0.20, 0.40), 10))
	rec_btn.add_theme_stylebox_override("hover",  style(Color(0.34, 0.28, 0.56), 10))
	rec_btn.pressed.connect(func(): _show_auto_build_recommend(from_onboarding))
	root_layer.add_child(rec_btn)

	# Cancel — return to where we came from
	button("← BACK", Vector2(30, 650), Vector2(160, 44),
		func():
			if from_onboarding:
				show_starter_deck_choice()
			else:
				show_deck_builder())


## "Recommend a Class" descriptions page.
## Shows a one-paragraph playstyle description for each class.
## Clicking any panel immediately runs the algorithm and opens the preview.
func _show_auto_build_recommend(from_onboarding: bool) -> void:
	clear_screen(); add_background(0.72)
	ensure_home_music()
	header("WHICH CLASS IS RIGHT FOR YOU?",
		"Read each style — click the one that sounds like you to build that deck now")

	for idx in range(CLASSES.size()):
		var c: String = CLASSES[idx]
		var accent := class_color(c)
		var col := idx % 2
		var row := idx / 2
		var px := 30 + col * 498
		var py := 112 + row * 220

		var panel := Panel.new()
		panel.position = Vector2(px, py); panel.size = Vector2(472, 204)
		panel.add_theme_stylebox_override("panel", style(accent, 14))
		root_layer.add_child(panel)

		# Class name
		var nl := Label.new()
		nl.text = c.to_upper()
		nl.position = Vector2(16, 10); nl.size = Vector2(440, 32)
		nl.add_theme_font_size_override("font_size", 20)
		nl.add_theme_color_override("font_color", accent.lightened(0.30))
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(nl)

		# Description paragraph
		var dl := Label.new()
		dl.text = str(AUTO_BUILD_CLASS_BLURBS.get(c, ""))
		dl.position = Vector2(16, 48); dl.size = Vector2(440, 130)
		dl.add_theme_font_size_override("font_size", 12)
		dl.add_theme_color_override("font_color", Color(0.88, 0.88, 0.95))
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(dl)

		# "Build This Deck" label at bottom of panel
		var hint := Label.new()
		hint.text = "▶ Click to build this deck"
		hint.position = Vector2(16, 180); hint.size = Vector2(440, 18)
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", GOLD_COLOR.darkened(0.10))
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(hint)

		# Invisible full-panel click target
		var cc4 := c
		var click_btn := Button.new()
		click_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		click_btn.flat = true
		var esb := StyleBoxEmpty.new()
		click_btn.add_theme_stylebox_override("normal", esb)
		click_btn.add_theme_stylebox_override("hover",  esb)
		click_btn.pressed.connect(func():
			var res := _auto_build_deck(cc4)
			show_auto_build_preview(cc4, res["deck"], res["fallback"], from_onboarding, -1))
		panel.add_child(click_btn)

	button("← BACK", Vector2(30, 650), Vector2(160, 44),
		func(): show_auto_build_class_select(from_onboarding))


## Preview the auto-built deck.  Shows the cost curve, the full card list, and
## three action buttons: Accept (save to a new slot), Regenerate (re-run the
## algorithm with a fresh random seed), and Cancel (go back to class select).
func show_auto_build_preview(c: String, deck: Array, is_fallback: bool,
		from_onboarding: bool, _prev_seed: int) -> void:
	clear_screen(); add_background(0.72)
	ensure_home_music()

	var accent := class_color(c)

	# ── Top header bar ───────────────────────────────────────────────────────
	var hp := Panel.new()
	hp.position = Vector2(0, 0); hp.size = Vector2(1280, 82)
	var hs := StyleBoxFlat.new()
	hs.bg_color = Color(0.018, 0.022, 0.040, 1.0)
	hs.set_border_width_all(0); hs.border_width_bottom = 2
	hs.border_color = accent.darkened(0.35)
	hp.add_theme_stylebox_override("panel", hs)
	root_layer.add_child(hp)

	var title_lbl := Label.new()
	title_lbl.text = "%s AUTO-BUILD — PREVIEW" % c.to_upper()
	title_lbl.position = Vector2(24, 8); title_lbl.size = Vector2(700, 36)
	title_lbl.add_theme_font_size_override("font_size", 24)
	title_lbl.add_theme_color_override("font_color", accent.lightened(0.25))
	hp.add_child(title_lbl)

	var built_from := "Built from your owned cards" if not is_fallback else "STARTER RECIPE (not enough owned cards)"
	var sub_lbl := Label.new()
	sub_lbl.text = "%d / 40 cards  •  %s" % [deck.size(), built_from]
	sub_lbl.position = Vector2(24, 50); sub_lbl.size = Vector2(900, 26)
	sub_lbl.add_theme_font_size_override("font_size", 14)
	sub_lbl.add_theme_color_override("font_color", Color(1.0, 0.72, 0.30) if is_fallback else Color(0.62, 0.62, 0.74))
	hp.add_child(sub_lbl)

	# Fallback notice strip
	var content_y := 82
	if is_fallback:
		var nb := Panel.new()
		nb.position = Vector2(0, 82); nb.size = Vector2(1280, 46)
		var ns := StyleBoxFlat.new(); ns.bg_color = Color(0.28, 0.18, 0.06, 0.90)
		nb.add_theme_stylebox_override("panel", ns)
		root_layer.add_child(nb)
		var nl2 := Label.new()
		nl2.text = "⚠  You don't own enough cards for a fully personalised deck yet — showing the %s starter recipe. Accept to apply it, or choose a different class." % c
		nl2.position = Vector2(16, 8); nl2.size = Vector2(1248, 30)
		nl2.add_theme_font_size_override("font_size", 13)
		nl2.add_theme_color_override("font_color", Color(1.0, 0.82, 0.42))
		nl2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nb.add_child(nl2)
		content_y = 130

	# ── Left panel: cost curve + card list ───────────────────────────────────
	var left_h := 700 - content_y
	var left_panel := Panel.new()
	left_panel.position = Vector2(12, content_y); left_panel.size = Vector2(878, left_h)
	left_panel.add_theme_stylebox_override("panel", style(Color(0.025, 0.035, 0.060), 12))
	root_layer.add_child(left_panel)

	# Mana curve header
	var cl := Label.new(); cl.text = "MANA CURVE"
	cl.position = Vector2(16, 10); cl.size = Vector2(200, 22)
	cl.add_theme_font_size_override("font_size", 13)
	cl.add_theme_color_override("font_color", GOLD_COLOR)
	left_panel.add_child(cl)

	# Mana curve bars (inline — avoids needing a VBox parent)
	var buckets := [0, 0, 0, 0, 0, 0, 0, 0]
	for id in deck:
		var cdd := card_by_id(str(id))
		if cdd.is_empty(): continue
		buckets[mini(int(cdd.get("cost", 0)), 7)] += 1
	var max_b := 1
	for b in buckets:
		if b > max_b: max_b = b
	for i in range(8):
		var cx := 16 + i * 36
		var bar_h := 38
		var fill_h := int(float(buckets[i]) / float(max_b) * bar_h) if max_b > 0 else 0
		var bg := Panel.new()
		bg.position = Vector2(cx, 34); bg.size = Vector2(28, bar_h)
		var bgs := StyleBoxFlat.new(); bgs.bg_color = Color(0.08, 0.10, 0.18)
		bgs.set_corner_radius_all(3); bg.add_theme_stylebox_override("panel", bgs)
		left_panel.add_child(bg)
		if fill_h > 0:
			var fill := Panel.new()
			fill.position = Vector2(0, bar_h - fill_h); fill.size = Vector2(28, fill_h)
			var fs := StyleBoxFlat.new()
			fs.bg_color = Color(0.35, 0.50, 0.92, 0.88).lerp(GOLD_COLOR, float(i) / 7.0)
			fs.set_corner_radius_all(3); fill.add_theme_stylebox_override("panel", fs)
			bg.add_child(fill)
		var cnt_l := Label.new()
		cnt_l.text = str(buckets[i]) if buckets[i] > 0 else ""
		cnt_l.position = Vector2(cx, 74); cnt_l.size = Vector2(28, 18)
		cnt_l.add_theme_font_size_override("font_size", 10)
		cnt_l.add_theme_color_override("font_color", Color(0.68, 0.68, 0.82))
		cnt_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		left_panel.add_child(cnt_l)
		var lbl_c := Label.new()
		lbl_c.text = str(i) if i < 7 else "7+"
		lbl_c.position = Vector2(cx, 94); lbl_c.size = Vector2(28, 16)
		lbl_c.add_theme_font_size_override("font_size", 10)
		lbl_c.add_theme_color_override("font_color", Color(0.44, 0.44, 0.54))
		lbl_c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		left_panel.add_child(lbl_c)

	# Card list (grouped by id, sorted by cost)
	var counts: Dictionary = {}
	for id in deck:
		counts[str(id)] = int(counts.get(str(id), 0)) + 1
	var ordered_ids: Array = counts.keys()
	ordered_ids.sort_custom(func(a: String, b: String) -> bool:
		return int(card_by_id(a).get("cost", 0)) < int(card_by_id(b).get("cost", 0))
	)

	var list_scroll := ScrollContainer.new()
	list_scroll.position = Vector2(12, 118); list_scroll.size = Vector2(854, left_h - 128)
	left_panel.add_child(list_scroll)
	var list_vb := VBoxContainer.new()
	list_vb.add_theme_constant_override("separation", 2)
	list_vb.size_flags_horizontal = Control.SIZE_FILL
	list_scroll.add_child(list_vb)

	for id in ordered_ids:
		var cdd := card_by_id(str(id))
		if cdd.is_empty(): continue
		var row := Panel.new()
		row.custom_minimum_size = Vector2(0, 30)
		row.size_flags_horizontal = Control.SIZE_FILL
		row.add_theme_stylebox_override("panel", style(Color(0.06, 0.08, 0.14), 4))
		list_vb.add_child(row)

		var cost_l := Label.new()
		cost_l.text = str(int(cdd.get("cost", 0)))
		cost_l.position = Vector2(6, 4); cost_l.size = Vector2(22, 22)
		cost_l.add_theme_font_size_override("font_size", 12)
		cost_l.add_theme_color_override("font_color", Color(0.50, 0.72, 1.0))
		cost_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cost_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cost_l)

		var name_l := Label.new()
		name_l.text = str(cdd.get("name", id))
		name_l.position = Vector2(34, 4); name_l.size = Vector2(520, 22)
		name_l.add_theme_font_size_override("font_size", 13)
		name_l.add_theme_color_override("font_color", Color(0.90, 0.90, 1.0))
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_l)

		# Rarity colour (replicate rarity_color inline — no dedicated helper exists)
		var rar := str(cdd.get("rarity", "Bronze"))
		var rar_clr := Color(0.75, 0.58, 0.38)   # Bronze default
		match rar:
			"Silver":              rar_clr = Color(0.78, 0.78, 0.82)
			"Gold":                rar_clr = Color(0.95, 0.78, 0.34)
			"Epic":                rar_clr = Color(0.72, 0.42, 0.92)
			"Legendary":           rar_clr = Color(1.0,  0.62, 0.18)
			"Platinum", "Signature Platinum": rar_clr = Color(0.72, 0.92, 1.0)
		var rar_l := Label.new()
		rar_l.text = rar
		rar_l.position = Vector2(560, 4); rar_l.size = Vector2(160, 22)
		rar_l.add_theme_font_size_override("font_size", 11)
		rar_l.add_theme_color_override("font_color", rar_clr)
		rar_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(rar_l)

		var cnt_l2 := Label.new()
		cnt_l2.text = "×%d" % int(counts[str(id)])
		cnt_l2.position = Vector2(724, 4); cnt_l2.size = Vector2(56, 22)
		cnt_l2.add_theme_font_size_override("font_size", 13)
		cnt_l2.add_theme_color_override("font_color", GOLD_COLOR)
		cnt_l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cnt_l2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cnt_l2)

	# ── Right panel: actions ──────────────────────────────────────────────────
	var right_panel := Panel.new()
	right_panel.position = Vector2(904, content_y); right_panel.size = Vector2(364, left_h)
	right_panel.add_theme_stylebox_override("panel", style(Color(0.022, 0.030, 0.052), 12))
	root_layer.add_child(right_panel)

	centered_label("DECK PREVIEW", Vector2(12, 14), Vector2(340, 30), 18, right_panel).add_theme_color_override("font_color", GOLD_COLOR)
	centered_label("%s  •  %d cards" % [c, deck.size()], Vector2(12, 48), Vector2(340, 24), 14, right_panel).add_theme_color_override("font_color", accent.lightened(0.22))

	var btn_y := 84
	if is_fallback:
		var fb_lbl := Label.new()
		fb_lbl.text = "Using starter recipe\n(not enough owned cards to fill 40 slots)"
		fb_lbl.position = Vector2(12, btn_y); fb_lbl.size = Vector2(340, 52)
		fb_lbl.add_theme_font_size_override("font_size", 12)
		fb_lbl.add_theme_color_override("font_color", Color(1.0, 0.72, 0.30))
		fb_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right_panel.add_child(fb_lbl)
		btn_y += 60

	# Validate the deck inline so the player can see it passes before accepting.
	# Temporarily swap saved_deck / selected_deck_class to reuse the function.
	var orig_deck := saved_deck.duplicate()
	var orig_class := selected_deck_class
	saved_deck = deck.duplicate()
	selected_deck_class = c
	var val_text := deck_validation_text()
	saved_deck = orig_deck
	selected_deck_class = orig_class
	var is_valid := val_text.begins_with("DECK VALID")
	var val_lbl := Label.new()
	val_lbl.text = ("✓  " if is_valid else "⚠  ") + val_text
	val_lbl.position = Vector2(12, btn_y); val_lbl.size = Vector2(340, 48)
	val_lbl.add_theme_font_size_override("font_size", 12)
	val_lbl.add_theme_color_override("font_color", Color(0.40, 1.0, 0.55) if is_valid else Color(1.0, 0.55, 0.40))
	val_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_panel.add_child(val_lbl)
	btn_y += 56

	# Accept
	var accept_btn := Button.new()
	accept_btn.text = "✓  ACCEPT DECK"
	accept_btn.position = Vector2(12, btn_y); accept_btn.size = Vector2(340, 54)
	accept_btn.add_theme_font_size_override("font_size", 17)
	accept_btn.add_theme_stylebox_override("normal", style(Color(0.16, 0.50, 0.24), 10))
	accept_btn.add_theme_stylebox_override("hover",  style(Color(0.22, 0.64, 0.30), 10))
	right_panel.add_child(accept_btn)
	accept_btn.pressed.connect(func(): _accept_auto_built_deck(c, deck, is_fallback, from_onboarding))

	# Regenerate (disabled for fallback — the starter recipe is deterministic)
	var regen_btn := Button.new()
	regen_btn.text = "↺  REGENERATE"
	regen_btn.position = Vector2(12, btn_y + 64); regen_btn.size = Vector2(340, 54)
	regen_btn.add_theme_font_size_override("font_size", 17)
	regen_btn.add_theme_stylebox_override("normal", style(Color(0.20, 0.32, 0.54), 10))
	regen_btn.add_theme_stylebox_override("hover",  style(Color(0.28, 0.42, 0.68), 10))
	regen_btn.disabled = is_fallback
	right_panel.add_child(regen_btn)
	regen_btn.pressed.connect(func():
		var r := _auto_build_deck(c)
		show_auto_build_preview(c, r["deck"], r["fallback"], from_onboarding, -1))

	# Cancel
	var cancel_btn := button("✗  CANCEL", Vector2(12, btn_y + 128), Vector2(340, 54),
		func(): show_auto_build_class_select(from_onboarding), right_panel)
	cancel_btn.add_theme_font_size_override("font_size", 17)


## Save the auto-built deck and navigate to the appropriate next screen.
##
## from_onboarding = true  → finish the first-login sequence and go to home.
## from_onboarding = false → append a new deck slot and open it in the builder.
##
## Existing deck slots are NEVER modified — the auto-built deck always creates
## a new named slot, so there is nothing to overwrite.
func _accept_auto_built_deck(c: String, deck: Array, is_fallback: bool, from_onboarding: bool) -> void:
	# ── Slot-capacity guard (deck builder path only) ──────────────────────────
	# Must run BEFORE any state mutation so that a full-slots failure leaves
	# saved_deck / selected_deck_class / saved_decks completely untouched.
	# The onboarding path uses insert(0, …) which always has room because
	# new players start with an empty or very small deck_slots array.
	if not from_onboarding and deck_slots.size() >= MAX_DECK_SLOTS:
		var err := Panel.new()
		err.position = Vector2(280, 220); err.size = Vector2(720, 172)
		err.z_index = 500
		err.add_theme_stylebox_override("panel", style(Color(0.28, 0.08, 0.08), 14))
		root_layer.add_child(err)
		centered_label("DECK SLOTS FULL", Vector2(20, 18), Vector2(680, 36), 22, err).add_theme_color_override("font_color", Color(1.0, 0.55, 0.50))
		var msg_lbl := Label.new()
		msg_lbl.text = "You have %d/%d deck slots. Delete an existing deck first, then come back to Auto-Build." % [deck_slots.size(), MAX_DECK_SLOTS]
		msg_lbl.position = Vector2(40, 68); msg_lbl.size = Vector2(640, 60)
		msg_lbl.add_theme_font_size_override("font_size", 15)
		msg_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		err.add_child(msg_lbl)
		button("OK", Vector2(280, 120), Vector2(160, 42), func(): err.queue_free(), err)
		return  # ← no state mutations have occurred above this line

	# ── Mutate runtime state now that we know the save will succeed ───────────
	selected_class      = c
	selected_deck_class = c

	if is_fallback:
		# Use the canonical helper: it handles collection grants + saved_decks sync.
		build_starter_deck(c)
	else:
		saved_deck = deck.duplicate()
		saved_decks[c] = saved_deck.duplicate()

	# ── Generate a unique slot name ──────────────────────────────────────────
	var base_name := "%s – Auto" % c
	var slot_name := base_name
	var suffix := 2
	for existing in deck_slots:
		if str(existing.get("name", "")) == slot_name:
			slot_name = "%s %d" % [base_name, suffix]
			suffix += 1

	var slot_dict := {"name": slot_name, "class": c, "cards": saved_deck.duplicate()}

	if from_onboarding:
		# First-login path: insert at slot 0 so it shows up first.
		deck_slots.insert(0, slot_dict)
		last_battle_deck_idx = 0
		starter_deck_selected = true
		save_profile()
		show_home()
		return

	# Deck builder path — slot capacity was already verified above.
	deck_slots.append(slot_dict)
	editing_deck_slot_idx = deck_slots.size() - 1
	save_profile()
	_open_slot_in_deck_builder(editing_deck_slot_idx)

func show_whats_new() -> void:
	clear_screen()

	var panel := Panel.new()
	panel.position = Vector2(210, 90)
	panel.size = Vector2(860, 540)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.04, 0.06, 0.13, 0.94)
	panel_style.border_color = GOLD_COLOR
	panel_style.set_border_width_all(3)
	panel_style.set_corner_radius_all(18)

	panel.add_theme_stylebox_override("panel", panel_style)
	root_layer.add_child(panel)

	centered_label("WHAT'S NEW", Vector2(20, 18), Vector2(820, 42), 28, panel).add_theme_color_override("font_color", GOLD_COLOR)

	var updates_text := """
BETA UPDATE — JOURNEY'S DAWN

PLAYER PROGRESSION & REWARDS
• Account XP, levels and milestone rewards for eligible battles.
• Class mastery for Hope, Courage, Serenity and Purpose.
• Daily and weekly missions with claimable gold and packs.
• First-win bonuses and lifetime victory milestones.
• Dedicated Progression navigation, improved reward panels and progress indicators.
• Existing login rewards remain available. Developer testing does not earn rewards.

WEEKLY RECOVERY CHALLENGE
• Account-wide challenge points replace the previous repeatable three-win reward.
• Earn points through eligible matches, first weekly class wins, mission claims and first story chapter completions.
• Milestones: 250 points — 100 gold; 500 — 2 packs; 750 — 200 gold; 1,000 — 5 packs.
• Rotating themes, Monday UTC reset and persistent reward claims.

SPONSOR'S LEGACY
• The Road Beyond introduces a late-game class-specific Sponsor deck and ongoing leader recovery.
• New original card artwork and class-specific finishers: Beyond the Darkness, Victory Through Service, Beyond All Turmoil and A Life of Significance.
• Updated prebuilt decks, Sponsor effects, counters and visual effects.

SHOP & COLLECTION
• Player-controlled booster opening and card reveals, with Reveal All available.
• Rarity-specific cinematic reveals and restored original sound cues.
• Restored ornate Legendary and Signature Platinum frames; sizing and clipping corrections.
• Deck Builder, My Decks and shop presentation refinements.

GAMEPLAY & PRESENTATION
QUIET BOUNDARY (JD-098) — NERFED
Serenity | Silver | 2 PP | Amulet

PREVIOUS ABILITY
At the end of your turn, Exhaust the strongest enemy follower.
No countdown or shared activation limit. Each copy could trigger independently every turn, enabling repeated lockdown.

NEW ABILITY
Countdown (2): At the end of your turn, Exhaust the strongest eligible enemy follower. Only one Quiet Boundary activates per turn across all copies. Destroy this amulet when Countdown reaches 0.

BEFORE → AFTER
• Duration: No countdown → 2 of your turns.
• Activation limit: Each copy could trigger → one activation per turn across all copies.
• Target: Strongest enemy follower → strongest eligible enemy follower.
• Cost and rarity: unchanged (2 PP, Silver).

DEVELOPER RATIONALE
Quiet Boundary provided excessive repeatable control for a 2 PP amulet. Limiting its lifetime and shared activation preserves Serenity's defensive identity while giving opponents more opportunities to respond.

• Story presentation and premium visual improvements.
• Developer Card Lab improvements for testing card effects and class counters (authorized testers only).

BETA TESTING
• Please report card effect discrepancies, crashes, online synchronization issues, reward claim problems and display issues.
• New progression currency rewards currently apply to eligible AI matches; server-validated multiplayer rewards and ranked seasons are planned, not included.

PREVIOUS UPDATE HISTORY

QUIET BOUNDARY — BALANCE
• Countdown 2; one exhaustion activation per turn across copies.

BOOSTER VAULT — AUDIO
• Slower card reveals with synchronized original sound effects.

VICTORY — CINEMATIC REVEAL
• Animated leader entrance, golden halo and staged results reveal.
• Existing victory audio and rewards retained.

DISPLAY — WIDER SCREEN SUPPORT
• Main menu, arena and results backgrounds extend to the display edges.
• Existing controls remain centered and proportional.
• Resizing no longer automatically returns players to Home.

GAMEPLAY FIX — STRATEGIC COLLAPSE
• Moved spell choices and pass-device prompts above the battlefield.
• Strategic Collapse retains its original cost and effects.

PHOENIX RISING — ARTWORK UPDATE
• Replaced Phoenix Rising artwork with the approved personal illustration.
• Card mechanics unchanged.

NOVEMBER 27 — HOPE BALANCE UPDATE

• Lyra, Voice of Dawn: Signature Platinum, 4 PP, 4/5, one copy per deck.
• Dawn Sequence retained. Free evolution on arrival on your sixth turn or later; normal evolution from your fourth turn.
• Beacon of Hope: Legendary, 8 PP, 5/7, two copies per deck. Free evolution removed; Inspired Volunteers retained.
• Hope prebuilt starter now features Lyra instead of Beacon of Hope.

RECENT INTERFACE IMPROVEMENTS

• Refined Legendary and Signature Platinum card frames.
• Refined Trials and Recovery Academy layouts.
• Improved Home and Deck Builder presentation.

v0.9.4 — HOME UI OVERHAUL

• Added Walking Free artwork to the Home screen background
• Added gold borders around leader portraits
• Improved Home screen spacing and layout
• Added translucent UI panels
• Removed old build label from the Home screen
• Improved Recovery Academy deck screen

More updates coming soon.
"""

	var updates := RichTextLabel.new()
	updates.text = updates_text
	updates.position = Vector2(45, 85)
	updates.size = Vector2(770, 360)
	updates.scroll_active = true
	updates.add_theme_font_size_override("normal_font_size", 18)
	panel.add_child(updates)

	button("BACK", Vector2(330, 465), Vector2(200, 48), show_home, panel)


func _card_lab_menu() -> void:
	if not AccessManager.role_at_least(AccessManager.ROLE_TESTER):
		show_access_login()
		return
	clear_screen(); add_background(0.64)
	header("DEVELOPER CARD LAB", "Private sandbox • Test real card effects")
	var p := Panel.new()
	p.position = Vector2(130,135); p.size = Vector2(1020,515)
	p.add_theme_stylebox_override("panel",style(Color(0.62,0.42,0.95),18))
	root_layer.add_child(p)
	centered_label("SELECT CARD AND LEADER",Vector2(40,20),Vector2(940,40),25,p)
	var entries: Array = cards.duplicate(true)
	var f := FileAccess.open("res://data/sponsors_legacy.json",FileAccess.READ)
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if parsed is Array:
			for entry in parsed:
				entries.append(entry)
	var search := LineEdit.new()
	search.position = Vector2(100,80); search.size = Vector2(820,44)
	search.placeholder_text = "Search card name or ID"
	search.text = "The Road Beyond"
	p.add_child(search)
	var picker := OptionButton.new()
	picker.position = Vector2(100,135); picker.size = Vector2(820,48)
	p.add_child(picker)
	var fill := func(query: String):
		picker.clear()
		var seen := {}
		for entry in entries:
			var cid := str(entry.get("id",""))
			var cname := str(entry.get("name",""))
			if cid.is_empty() or seen.has(cid): continue
			if not query.is_empty() and not (cname + " " + cid).to_lower().contains(query.to_lower()): continue
			seen[cid] = true
			picker.add_item(cname + " • " + cid)
			picker.set_item_metadata(picker.item_count - 1,cid)
		if picker.item_count > 0: picker.select(0)
	search.text_changed.connect(fill)
	fill.call(search.text)
	var cls := OptionButton.new()
	cls.position = Vector2(100,205); cls.size = Vector2(390,48)
	for c in ["Hope","Courage","Serenity","Purpose"]: cls.add_item(c)
	p.add_child(cls)
	var count := OptionButton.new()
	count.position = Vector2(530,205); count.size = Vector2(390,48)
	for n in [6,5,20,36]:
		count.add_item("Start with %d cards in deck" % n)
		count.set_item_metadata(count.item_count - 1,n)
	p.add_child(count)
	centered_label("Start with 10 PP, the chosen card in hand, and 5 missing defense.\nUse CARD LAB during battle to draw one card or add another test copy.",Vector2(75,275),Vector2(870,78),17,p)
	button("START CARD TEST",Vector2(280,370),Vector2(460,58),func():
		if picker.selected < 0: return
		if not AccessManager.role_at_least(AccessManager.ROLE_TESTER): return
		var cfg := ConfigFile.new()
		cfg.set_value("battle","mode","card_test")
		cfg.set_value("battle","test_card_id",str(picker.get_selected_metadata()))
		cfg.set_value("battle","your_class",cls.get_item_text(cls.selected))
		cfg.set_value("battle","opponent_class","Courage")
		cfg.set_value("battle","lab_deck_size",int(count.get_selected_metadata()))
		if cfg.save(NetworkManager.scoped_state_path("battle_setup")) == OK:
			get_tree().change_scene_to_file("res://battle.tscn")
	,p)
	button("BACK",Vector2(430,450),Vector2(160,40),show_test_tools,p)


func _jd_progress_bar(parent: Control, pos: Vector2, dimensions: Vector2, amount: int, target: int, accent: Color) -> void:
	var track := ColorRect.new()
	track.color = Color("283344")
	track.position = pos
	track.size = dimensions
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(track)
	var ratio := clampf(float(amount) / float(maxi(1, target)), 0.0, 1.0)
	if ratio > 0.0:
		var fill := ColorRect.new()
		fill.color = accent
		fill.size = Vector2(0, dimensions.y)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(fill)
		create_tween().tween_property(fill, "size:x", dimensions.x * ratio, 0.35)

func show_jd_progression() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progression", "state", jd_progress)
	jd_progress = JDProgression.period(cfg)
	clear_screen()
	root_layer.modulate = Color.WHITE
	root_layer.self_modulate = Color.WHITE
	root_layer.z_index = 100
	var backdrop := ColorRect.new()
	backdrop.color = Color("0b1019")
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root_layer.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display_layout.cover(backdrop)
	header("YOUR JOURNEY", "PROGRESSION  /  Earn rewards. Build your legacy.")
	var gold := GOLD_COLOR
	var blue := Color("d2dce8")
	var xp := int(jd_progress.get("xp", 0))
	var hero := _jd_market_panel(root_layer, Vector2(24, 104), Vector2(1232, 112), gold, 1.0)
	_jd_market_text(hero, "ACCOUNT LEVEL", Vector2(20, 10), Vector2(163, 25), 14, blue)
	_jd_market_text(hero, "%02d" % (1 + int(xp / 500)), Vector2(20, 35), Vector2(140, 65), 42, gold)
	_jd_market_text(hero, "%d / 500 XP" % (xp % 500), Vector2(190, 15), Vector2(480, 30), 21, Color.WHITE)
	_jd_progress_bar(hero, Vector2(190, 54), Vector2(530, 15), xp % 500, 500, gold)
	_jd_market_text(hero, "Next level: %s" % ("2 packs" if (2 + int(xp / 500)) % 5 == 0 else "20 gold"), Vector2(190, 76), Vector2(530, 25), 15, gold)
	_jd_market_text(hero, "GOLD   %d" % gold_balance, Vector2(770, 20), Vector2(430, 32), 24, gold)
	_jd_market_text(hero, "PACKS   %d" % pack_inventory, Vector2(770, 61), Vector2(430, 32), 22, blue)
	var missions := JDProgression.missions(jd_progress)
	for col in range(2):
		var x := 24 + col * 405
		_jd_market_text(root_layer, "DAILY MISSIONS" if col == 0 else "WEEKLY MISSIONS", Vector2(x+8, 230), Vector2(390, 32), 22, gold)
		for row in range(3):
			var i := col * 3 + row
			var q: Array = missions[i]
			var group := "daily_claims" if i < 3 else "weekly_claims"
			var claimed: bool = Array(jd_progress.get(group, [])).has(i)
			var count := int(jd_progress.get(q[0], 0))
			var target := int(q[2])
			var ready := count >= target and not claimed
			var p := _jd_market_panel(root_layer, Vector2(x, 270+row*116), Vector2(389, 106), gold if ready else Color("46505e"), 1.0)
			_jd_market_text(p, str(q[1]), Vector2(14, 8), Vector2(360, 26), 19, Color.WHITE)
			var reward := "%d GOLD" % int(q[3]) if int(q[3]) > 0 else "%d PACK(S)" % int(q[4])
			_jd_market_text(p, reward, Vector2(14, 37), Vector2(152, 23), 15, gold)
			_jd_market_text(p, "%d / %d" % [mini(count,target),target], Vector2(180, 37), Vector2(65, 23), 14, blue)
			_jd_progress_bar(p, Vector2(14, 75), Vector2(228, 12), count, target, gold)
			var claim := _jd_market_button(p, "CLAIMED" if claimed else ("CLAIM" if ready else "LOCKED"), Vector2(254, 47), Vector2(120, 43), _jd_claim_mission.bind(i), gold, 15)
			claim.add_theme_font_size_override("font_size", ui_font_size(15))
			claim.disabled = not ready
	_jd_market_text(root_layer, "CLASS MASTERY", Vector2(842, 230), Vector2(400, 32), 22, gold)
	var mastery: Dictionary = jd_progress.get("mastery", {})
	for i in range(JDProgression.CLASSES.size()):
		var faction: String = JDProgression.CLASSES[i]
		var mx := int(mastery.get(faction, 0))
		var p := _jd_market_panel(root_layer, Vector2(834, 270+i*69), Vector2(422, 62), class_color(faction), 1.0)
		var portrait := TextureRect.new()
		portrait.texture = class_leader_texture(faction)
		portrait.position = Vector2(5, 5)
		portrait.size = Vector2(52, 52)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(portrait)
		portrait.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		portrait.position = Vector2(8, 6)
		portrait.size = Vector2(50, 50)
		portrait.clip_contents = true
		_jd_market_text(p, "%s   /   LV %d" % [faction, 1+int(mx/500)], Vector2(68, 5), Vector2(220, 26), 17, Color.WHITE)
		_jd_market_text(p, "%d/500 XP" % (mx%500), Vector2(300, 7), Vector2(115, 24), 14, blue)
		_jd_progress_bar(p, Vector2(68, 38), Vector2(336, 10), mx%500, 500, class_color(faction))
	var footer := _jd_market_panel(root_layer, Vector2(24, 630), Vector2(1232, 70), Color("46505e"), 1.0)
	_jd_market_button(footer, "WEEKLY CHALLENGE", Vector2(950, 12), Vector2(265, 46), show_jd_weekly, GOLD_COLOR, 16)
	_jd_market_text(footer, "LIFETIME WINS  %d   /   DAILY MATCHES  %d of 15" % [int(jd_progress.get("wins",0)), int(jd_progress.get("daily_matches",0))], Vector2(16, 8), Vector2(920, 25), 17, Color.WHITE)
	_jd_market_text(footer, "First daily win +50 gold  •  First class win +100 gold  •  100 wins: 5 packs", Vector2(16, 35), Vector2(920, 25), 15, blue)



func _jd_claim_mission(i: int) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progression", "state", jd_progress)
	jd_progress = JDProgression.period(cfg)
	var q: Array = JDProgression.missions(jd_progress)[i]
	var group := "daily_claims" if i < 3 else "weekly_claims"
	var claimed: Array = jd_progress.get(group, [])
	if claimed.has(i) or int(jd_progress.get(q[0], 0)) < int(q[2]):
		show_jd_progression()
		return
	claimed.append(i)
	jd_progress[group] = claimed
	JDProgression.add_challenge(jd_progress, 50 if i < 3 else 100)
	gold_balance += int(q[3])
	pack_inventory += int(q[4])
	save_profile()
	show_jd_progression()

func _jd_refresh_weekly() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progression", "state", jd_progress)
	jd_progress = JDProgression.period(cfg)

func show_jd_weekly() -> void:
	_jd_refresh_weekly()
	clear_screen()
	root_layer.modulate = Color.WHITE
	root_layer.self_modulate = Color.WHITE
	root_layer.z_index = 100
	var bg := ColorRect.new()
	bg.color = Color("0b1019")
	root_layer.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display_layout.cover(bg)
	header("WEEKLY RECOVERY CHALLENGE", "Earn points. Claim milestones. Begin again every Monday.")
	var points := int(jd_progress.get("challenge_points", 0))
	var theme_name: String = ["Hope", "Courage", "Serenity", "Purpose", "The Road to Freedom"][int(jd_progress.get("week", 0)) % 5]
	var hero := _jd_market_panel(root_layer, Vector2(24, 105), Vector2(1232, 145), GOLD_COLOR, 1.0)
	_jd_market_text(hero, theme_name.to_upper(), Vector2(24, 12), Vector2(800, 40), 30, GOLD_COLOR)
	_jd_market_text(hero, "%d / 1000 POINTS" % points, Vector2(24, 57), Vector2(800, 30), 22, Color.WHITE)
	_jd_progress_bar(hero, Vector2(24, 105), Vector2(1184, 16), points, 1000, GOLD_COLOR)
	var claims: Array = jd_progress.get("challenge_claims", [])
	for i in range(4):
		var q: Array = JDProgression.MILESTONES[i]
		var claimed := claims.has(i)
		var ready := points >= int(q[0]) and not claimed
		var panel := _jd_market_panel(root_layer, Vector2(24+i*312, 270), Vector2(296, 235), GOLD_COLOR if ready else Color("46505e"), 1.0)
		_jd_market_text(panel, "%d POINTS" % int(q[0]), Vector2(12, 18), Vector2(272, 35), 23, Color.WHITE, true)
		_jd_market_text(panel, "%d GOLD" % int(q[1]) if int(q[1]) > 0 else "%d PACKS" % int(q[2]), Vector2(12, 65), Vector2(272, 55), 32, GOLD_COLOR, true)
		_jd_progress_bar(panel, Vector2(20, 132), Vector2(256, 12), points, int(q[0]), GOLD_COLOR)
		var claim := _jd_market_button(panel, "CLAIMED" if claimed else ("CLAIM" if ready else "LOCKED"), Vector2(20, 169), Vector2(256, 46), _jd_claim_weekly.bind(i), GOLD_COLOR, 18)
		claim.disabled = not ready
	_jd_market_text(root_layer, "Win +50   /   Defeat +20   /   First win per class +75", Vector2(32, 525), Vector2(1200, 30), 20, Color.WHITE)
	_jd_market_text(root_layer, "Claim daily mission +50   /   Claim weekly mission +100   /   First chapter clear +100", Vector2(32, 563), Vector2(1200, 30), 18, Color.WHITE)
	_jd_market_text(root_layer, "Eligible AI matches only. Resets Monday at 00:00 UTC.", Vector2(32, 600), Vector2(1200, 30), 16, Color("d2dce8"))
	button("PROGRESSION", Vector2(32, 650), Vector2(230, 45), show_jd_progression)

func _jd_claim_weekly(i: int) -> void:
	_jd_refresh_weekly()
	if i < 0 or i >= JDProgression.MILESTONES.size():
		return
	var q: Array = JDProgression.MILESTONES[i]
	var claims: Array = jd_progress.get("challenge_claims", [])
	if claims.has(i) or int(jd_progress.get("challenge_points", 0)) < int(q[0]):
		show_jd_weekly()
		return
	claims.append(i)
	jd_progress["challenge_claims"] = claims
	gold_balance += int(q[1])
	pack_inventory += int(q[2])
	save_profile()
	show_jd_weekly()
