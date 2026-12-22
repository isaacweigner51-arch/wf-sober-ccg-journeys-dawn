extends RefCounted
const RECIPES = {
  "Courage": {
    "JD-016": 3,
    "JD-017": 3,
    "JD-018": 3,
    "JD-019": 3,
    "JD-020": 3,
    "JD-021": 3,
    "JD-022": 3,
    "JD-023": 3,
    "JD-211": 3,
    "JD-024": 2,
    "JD-025": 2,
    "JD-026": 2,
    "JD-132": 2,
    "JD-133": 2,
    "JD-125": 1,
    "JD-029": 1,
    "JD-301": 1
  },
  "Purpose": {
    "JD-046": 3,
    "JD-047": 3,
    "JD-166": 3,
    "JD-048": 3,
    "JD-052": 3,
    "JD-105": 3,
    "JD-106": 3,
    "JD-109": 3,
    "JD-110": 2,
    "JD-126": 2,
    "JD-127": 2,
    "JD-137": 2,
    "JD-055": 2,
    "JD-054": 2,
    "JD-122": 1,
    "JD-138": 1,
    "JD-059": 1,
    "JD-301": 1
  },
  "Hope": {
    "JD-001": 3,
    "JD-002": 3,
    "JD-003": 3,
    "JD-004": 3,
    "JD-005": 3,
    "JD-006": 3,
    "JD-007": 3,
    "JD-008": 3,
    "JD-131": 3,
    "JD-009": 3,
    "JD-010": 2,
    "JD-011": 2,
    "JD-135": 2,
    "JD-121": 1,
    "JD-014": 1,
    "JD-148": 1,
    "JD-301": 1
  },
  "Serenity": {
    "JD-031": 3,
    "JD-032": 3,
    "JD-033": 3,
    "JD-034": 3,
    "JD-035": 2,
    "JD-036": 3,
    "JD-098": 3,
    "JD-136": 3,
    "JD-143": 3,
    "JD-039": 2,
    "JD-040": 2,
    "JD-042": 2,
    "JD-101": 2,
    "JD-102": 1,
    "JD-175": 2,
    "JD-149": 1,
    "JD-044": 1,
    "JD-301": 1
  }
}
const DEV_RECIPES = {
  "Courage": {
    "JD-016": 3,
    "JD-017": 3,
    "JD-018": 3,
    "JD-019": 1,
    "JD-020": 3,
    "JD-021": 3,
    "JD-022": 2,
    "JD-023": 1,
    "JD-211": 3,
    "JD-024": 1,
    "JD-025": 2,
    "JD-026": 1,
    "JD-132": 1,
    "JD-133": 3,
    "JD-125": 3,
    "JD-029": 2,
    "JD-030": 1,
    "JD-080": 1,
    "JD-212": 1,
    "JD-301": 2
  },
  "Purpose": {
    "JD-046": 3,
    "JD-047": 3,
    "JD-166": 3,
    "JD-048": 2,
    "JD-052": 2,
    "JD-105": 2,
    "JD-106": 3,
    "JD-109": 3,
    "JD-110": 2,
    "JD-126": 1,
    "JD-127": 2,
    "JD-137": 2,
    "JD-055": 1,
    "JD-054": 1,
    "JD-122": 1,
    "JD-138": 2,
    "JD-059": 2,
    "JD-060": 1,
    "JD-080": 1,
    "JD-128": 1,
    "JD-301": 2
  },
  "Hope": {
    "JD-001": 3,
    "JD-002": 3,
    "JD-003": 3,
    "JD-004": 3,
    "JD-005": 3,
    "JD-006": 3,
    "JD-007": 3,
    "JD-131": 3,
    "JD-009": 2,
    "JD-010": 1,
    "JD-011": 1,
    "JD-135": 2,
    "JD-121": 1,
    "JD-014": 2,
    "JD-148": 1,
    "JD-210": 1,
    "JD-080": 1,
    "JD-015": 1,
    "JD-012": 1,
    "JD-301": 2
  },
  "Serenity": {
    "JD-031": 3,
    "JD-032": 2,
    "JD-033": 3,
    "JD-034": 2,
    "JD-036": 3,
    "JD-098": 3,
    "JD-136": 3,
    "JD-143": 3,
    "JD-039": 1,
    "JD-040": 1,
    "JD-042": 2,
    "JD-101": 2,
    "JD-102": 1,
    "JD-175": 2,
    "JD-149": 2,
    "JD-044": 2,
    "JD-045": 1,
    "JD-080": 1,
    "JD-124": 1,
    "JD-301": 2
  }
}
const FINAL_BOSS = {
  "JD-125": 2,
  "JD-016": 2,
  "JD-211": 2,
  "JD-030": 1,
  "JD-212": 1,
  "JD-047": 3,
  "JD-166": 3,
  "JD-109": 3,
  "JD-110": 2,
  "JD-138": 2,
  "JD-128": 1,
  "JD-060": 1,
  "JD-002": 3,
  "JD-131": 2,
  "JD-148": 1,
  "JD-210": 1,
  "JD-014": 1,
  "JD-136": 2,
  "JD-098": 1,
  "JD-149": 1,
  "JD-045": 1,
  "JD-080": 1,
  "JD-071": 1,
  "JD-301": 2
}
const META = {
  "JD-001": [
    "Dawnwing Messenger",
    "Hope",
    "Bronze",
    1
  ],
  "JD-002": [
    "Kindled Promise",
    "Hope",
    "Bronze",
    1
  ],
  "JD-003": [
    "Helping Hand",
    "Hope",
    "Bronze",
    2
  ],
  "JD-004": [
    "Open Horizon",
    "Hope",
    "Bronze",
    2
  ],
  "JD-005": [
    "Beacon Keeper",
    "Hope",
    "Bronze",
    3
  ],
  "JD-062": [
    "One Day at a Time",
    "Universal",
    "Bronze",
    1
  ],
  "JD-063": [
    "Recovery Journal",
    "Universal",
    "Bronze",
    2
  ],
  "JD-006": [
    "Encouraging Words",
    "Hope",
    "Silver",
    3
  ],
  "JD-007": [
    "Dreamward Keeper",
    "Hope",
    "Silver",
    4
  ],
  "JD-008": [
    "Returned Wanderer",
    "Hope",
    "Silver",
    4
  ],
  "JD-067": [
    "Back on Track",
    "Universal",
    "Silver",
    3
  ],
  "JD-131": [
    "The Comeback Trail",
    "Hope",
    "Gold",
    3
  ],
  "JD-009": [
    "Promise of Tomorrow",
    "Hope",
    "Gold",
    5
  ],
  "JD-074": [
    "Fresh Perspective",
    "Universal",
    "Gold",
    5
  ],
  "JD-121": [
    "Clean Slate",
    "Hope",
    "Epic",
    7
  ],
  "JD-135": [
    "Healing Grace",
    "Hope",
    "Epic",
    5
  ],
  "JD-015": [
    "The Eternal Light",
    "Hope",
    "Legendary",
    9
  ],
  "JD-016": [
    "Spark Runner",
    "Courage",
    "Bronze",
    1
  ],
  "JD-017": [
    "Defiant Voice",
    "Courage",
    "Bronze",
    1
  ],
  "JD-018": [
    "Fearbreaker",
    "Courage",
    "Bronze",
    2
  ],
  "JD-019": [
    "Stand Tall",
    "Courage",
    "Bronze",
    2
  ],
  "JD-020": [
    "Forward Vanguard",
    "Courage",
    "Bronze",
    3
  ],
  "JD-061": [
    "Newcomer",
    "Universal",
    "Bronze",
    1
  ],
  "JD-021": [
    "Fight Through It",
    "Courage",
    "Silver",
    3
  ],
  "JD-022": [
    "Chainbreaker",
    "Courage",
    "Silver",
    4
  ],
  "JD-023": [
    "Never Quit",
    "Courage",
    "Silver",
    4
  ],
  "JD-071": [
    "Home Group",
    "Universal",
    "Silver",
    2
  ],
  "JD-024": [
    "Face Your Fear",
    "Courage",
    "Gold",
    5
  ],
  "JD-025": [
    "Rallying Flame",
    "Courage",
    "Gold",
    5
  ],
  "JD-026": [
    "Heart of the Charge",
    "Courage",
    "Gold",
    6
  ],
  "JD-132": [
    "Relentless Drive",
    "Courage",
    "Epic",
    6
  ],
  "JD-133": [
    "Battle Hardened",
    "Courage",
    "Epic",
    5
  ],
  "JD-030": [
    "Rally the Free",
    "Courage",
    "Platinum",
    8
  ],
  "JD-031": [
    "Quiet Observer",
    "Serenity",
    "Bronze",
    1
  ],
  "JD-032": [
    "Stillwater Acolyte",
    "Serenity",
    "Bronze",
    2
  ],
  "JD-033": [
    "Deep Breath",
    "Serenity",
    "Bronze",
    2
  ],
  "JD-034": [
    "Patient Listener",
    "Serenity",
    "Bronze",
    2
  ],
  "JD-035": [
    "Peacekeeper",
    "Serenity",
    "Bronze",
    3
  ],
  "JD-036": [
    "Moment of Peace",
    "Serenity",
    "Silver",
    3
  ],
  "JD-037": [
    "Reflective Pool",
    "Serenity",
    "Silver",
    4
  ],
  "JD-038": [
    "Tranquil Shieldbearer",
    "Serenity",
    "Silver",
    4
  ],
  "JD-136": [
    "Sanctuary of Serenity",
    "Serenity",
    "Gold",
    2
  ],
  "JD-039": [
    "Measured Response",
    "Serenity",
    "Gold",
    4
  ],
  "JD-040": [
    "Keeper of Balance",
    "Serenity",
    "Gold",
    4
  ],
  "JD-123": [
    "Calm After the Storm",
    "Serenity",
    "Epic",
    8
  ],
  "JD-134": [
    "Still Waters",
    "Serenity",
    "Epic",
    6
  ],
  "JD-045": [
    "Sovereign of Silence",
    "Serenity",
    "Platinum",
    8
  ],
  "JD-046": [
    "First Step",
    "Purpose",
    "Bronze",
    1
  ],
  "JD-047": [
    "Daily Reflection",
    "Purpose",
    "Bronze",
    1
  ],
  "JD-048": [
    "Purpose Apprentice",
    "Purpose",
    "Bronze",
    2
  ],
  "JD-049": [
    "Milestone Seeker",
    "Purpose",
    "Bronze",
    2
  ],
  "JD-050": [
    "Recovery Journal",
    "Purpose",
    "Bronze",
    3
  ],
  "JD-051": [
    "Sponsor's Guidance",
    "Purpose",
    "Silver",
    2
  ],
  "JD-052": [
    "Small Steps",
    "Purpose",
    "Silver",
    2
  ],
  "JD-126": [
    "Steady Architect",
    "Purpose",
    "Silver",
    4
  ],
  "JD-054": [
    "Daily Progress",
    "Purpose",
    "Gold",
    2
  ],
  "JD-056": [
    "Grand Design",
    "Purpose",
    "Gold",
    6
  ],
  "JD-137": [
    "Structured Plan",
    "Purpose",
    "Gold",
    4
  ],
  "JD-122": [
    "Strategic Collapse",
    "Purpose",
    "Epic",
    8
  ],
  "JD-129": [
    "Purpose Eternal",
    "Purpose",
    "Epic",
    9
  ],
  "JD-060": [
    "Walking Free",
    "Purpose",
    "Platinum",
    6
  ],
  "JD-011": [
    "Guardian Angel",
    "Hope",
    "Gold",
    6
  ],
  "JD-109": [
    "Step Forward",
    "Purpose",
    "Epic",
    3
  ],
  "JD-098": [
    "Quiet Boundary",
    "Serenity",
    "Silver",
    2
  ],
  "JD-125": [
    "Phoenix Rising",
    "Courage",
    "Legendary",
    1
  ],
  "JD-143": [
    "Gentle Breath",
    "Serenity",
    "Silver",
    2
  ],
  "JD-175": [
    "Soft Breath",
    "Serenity",
    "Bronze",
    1
  ],
  "JD-055": [
    "Bridge Builder",
    "Purpose",
    "Gold",
    5
  ],
  "JD-013": [
    "Never Forgotten",
    "Hope",
    "Legendary",
    7
  ],
  "JD-101": [
    "Still Waters",
    "Serenity",
    "Epic",
    5
  ],
  "JD-212": [
    "The Unbreakable",
    "Courage",
    "Legendary",
    8
  ],
  "JD-166": [
    "Blueprint Carrier",
    "Purpose",
    "Bronze",
    2
  ],
  "JD-210": [
    "Lyra, Voice of Dawn",
    "Hope",
    "Platinum",
    4
  ],
  "JD-110": [
    "Sponsor's Lesson",
    "Purpose",
    "Epic",
    3
  ],
  "JD-029": [
    "Rise Together",
    "Courage",
    "Legendary",
    7
  ],
  "JD-058": [
    "Architect of Tomorrow",
    "Purpose",
    "Epic",
    7
  ],
  "JD-128": [
    "The Architect",
    "Purpose",
    "Legendary",
    9
  ],
  "JD-044": [
    "The Arbiter",
    "Serenity",
    "Legendary",
    7
  ],
  "JD-149": [
    "The Ascendant",
    "Serenity",
    "Legendary",
    5
  ],
  "JD-ABSOLUTE": [
    "Absolute Surrender",
    "Serenity",
    "Epic",
    8
  ],
  "JD-148": [
    "The Believer",
    "Hope",
    "Legendary",
    6
  ],
  "JD-014": [
    "New Beginning",
    "Hope",
    "Legendary",
    6
  ],
  "JD-211": [
    "Courage Unbroken",
    "Courage",
    "Gold",
    2
  ],
  "JD-124": [
    "The Stillness",
    "Serenity",
    "Legendary",
    8
  ],
  "JD-059": [
    "Worldshaper",
    "Purpose",
    "Legendary",
    7
  ],
  "JD-012": [
    "Renewed Faith",
    "Hope",
    "Legendary",
    4
  ],
  "JD-010": [
    "Light Beyond Night",
    "Hope",
    "Gold",
    5
  ],
  "JD-102": [
    "Acceptance",
    "Serenity",
    "Epic",
    5
  ],
  "JD-105": [
    "Sacrifice for Progress",
    "Purpose",
    "Bronze",
    2
  ],
  "JD-127": [
    "Visionary Planner",
    "Purpose",
    "Gold",
    5
  ],
  "JD-106": [
    "Written Intention",
    "Purpose",
    "Silver",
    2
  ],
  "JD-042": [
    "Voice of Reassurance",
    "Serenity",
    "Epic",
    4
  ],
  "JD-080": [
    "The Sponsor",
    "Universal",
    "Platinum",
    10
  ],
  "JD-138": [
    "Turning Point",
    "Purpose",
    "Legendary",
    3
  ],
  "JD-301": [
    "The Road Beyond",
    "Universal",
    "Legendary",
    8
  ]
}
