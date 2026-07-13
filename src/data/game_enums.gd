class_name GameEnums

enum ItemType { STONE, BOLTS, FOOD, WEAPON, TOOL, WOOD }
enum Faction { NEUTRAL, DEFENDER, ATTACKER }
enum RiskTolerance { LOW, MEDIUM, HIGH }
enum AIState {
	IDLE,
	PERCEIVING,
	EVALUATING,
	ACTING,
	CAUTIOUS,
	SEEK_RESOURCE,
	MOVING_TO_NODE,
	GATHERING,
	MOVING_TO_STOCKPILE,
	DEPOSITING,
	FETCH_RESOURCES,
	MOVING_TO_REPAIR,
	REPAIRING,
}
enum UnitClass { INFANTRY, RANGED, SIEGE_WEAPON }
enum IntelStatus { UNKNOWN, GHOST, LIVE }
enum StructureState { INTACT, DAMAGED, COLLAPSED, BREACHED }
enum Role { BUILDER, SOLDIER, SCOUT, TRAINEE, GATHERER, PEASANT }

const RISK_THRESHOLDS := {
	RiskTolerance.LOW: 0.2,
	RiskTolerance.MEDIUM: 0.5,
	RiskTolerance.HIGH: 0.8,
}

static func is_hostile(a: Faction, b: Faction) -> bool:
	return a != Faction.NEUTRAL and b != Faction.NEUTRAL and a != b
