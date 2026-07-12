class_name GameEnums

enum ItemType { STONE, BOLTS, FOOD, WEAPON, TOOL }
enum Faction { NEUTRAL, DEFENDER, ATTACKER }
enum RiskTolerance { LOW, MEDIUM, HIGH }
enum AIState { IDLE, PERCEIVING, EVALUATING, ACTING }
enum UnitClass { INFANTRY, RANGED, SIEGE_WEAPON }
enum IntelStatus { UNKNOWN, GHOST, LIVE }

static func is_hostile(a: Faction, b: Faction) -> bool:
	return a != Faction.NEUTRAL and b != Faction.NEUTRAL and a != b
