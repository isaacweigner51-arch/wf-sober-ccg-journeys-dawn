extends RefCounted
const RECIPES = {
  "Hope": {
    "JD-001": 3,
    "JD-002": 3,
    "JD-003": 3,
    "JD-004": 3,
    "JD-005": 3,
    "JD-062": 3,
    "JD-063": 3,
    "JD-006": 3,
    "JD-007": 3,
    "JD-008": 1,
    "JD-067": 3,
    "JD-131": 2,
    "JD-009": 2,
    "JD-074": 2,
    "JD-121": 1,
    "JD-135": 1,
    "JD-015": 1
  },
  "Courage": {
    "JD-016": 3,
    "JD-017": 3,
    "JD-018": 3,
    "JD-019": 3,
    "JD-020": 3,
    "JD-061": 3,
    "JD-063": 3,
    "JD-021": 3,
    "JD-022": 3,
    "JD-023": 1,
    "JD-071": 3,
    "JD-024": 2,
    "JD-025": 2,
    "JD-026": 2,
    "JD-132": 1,
    "JD-133": 1,
    "JD-030": 1
  },
  "Serenity": {
    "JD-031": 3,
    "JD-032": 3,
    "JD-033": 3,
    "JD-034": 3,
    "JD-035": 3,
    "JD-061": 3,
    "JD-063": 3,
    "JD-036": 3,
    "JD-037": 3,
    "JD-038": 3,
    "JD-071": 1,
    "JD-136": 2,
    "JD-039": 2,
    "JD-040": 2,
    "JD-123": 1,
    "JD-134": 1,
    "JD-045": 1
  },
  "Purpose": {
    "JD-046": 3,
    "JD-047": 3,
    "JD-048": 3,
    "JD-049": 3,
    "JD-050": 3,
    "JD-061": 3,
    "JD-063": 3,
    "JD-051": 3,
    "JD-052": 3,
    "JD-126": 3,
    "JD-071": 1,
    "JD-054": 2,
    "JD-056": 2,
    "JD-137": 2,
    "JD-122": 1,
    "JD-129": 1,
    "JD-060": 1
  }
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
    2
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
    "Beacon of Hope",
    "Hope",
    "Platinum",
    8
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
    1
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
    5
  ],
  "JD-040": [
    "Keeper of Balance",
    "Serenity",
    "Gold",
    5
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
    "Inner Peace",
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
  ]
}
