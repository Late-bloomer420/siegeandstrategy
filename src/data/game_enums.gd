class_name GameEnums

enum ItemType { STONE, BOLTS, FOOD, WEAPON, TOOL }
enum Faction { NEUTRAL, DEFENDER, ATTACKER }
enum RiskTolerance { LOW, MEDIUM, HIGH }
enum AIState { IDLE, PERCEIVING, EVALUATING, ACTING, CAUTIOUS }
enum UnitClass { INFANTRY, RANGED, SIEGE_WEAPON }
enum IntelStatus { UNKNOWN, GHOST, LIVE }
enum StructureState { INTACT, DAMAGED, COLLAPSED, BREACHED }
enum Role { BUILDER, SOLDIER, SCOUT }

const RISK_THRESHOLDS := {
	RiskTolerance.LOW: 0.2,
	RiskTolerance.MEDIUM: 0.5,
	RiskTolerance.HIGH: 0.8,
}

static func is_hostile(a: Faction, b: Faction) -> bool:
	return a != Faction.NEUTRAL and b != Faction.NEUTRAL and a != b
