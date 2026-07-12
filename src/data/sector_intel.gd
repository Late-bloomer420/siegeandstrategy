class_name SectorIntel
extends RefCounted

## Laufzeit-Lagebild eines einzelnen Sektors. Kein Resource, weil das hier
## reine Zur-Laufzeit-Buchhaltung im TacticalIntelHub ist, nichts zum Speichern.

var known_threats: Dictionary = {} # entity_id -> {unit_class, faction, position, last_seen}
var danger_level: float = 0.0
var last_contact_time: float = -INF
var danger_override: float = 0.0
var danger_override_until: float = -INF

func recompute_danger(weights: Dictionary, elapsed_time: float = INF) -> void:
	var total := 0.0
	for threat in known_threats.values():
		total += weights.get(threat.unit_class, 1.0)
	if elapsed_time <= danger_override_until:
		total = maxf(total, danger_override)
	danger_level = total

func raise_danger_override(amount: float, until_time: float) -> void:
	danger_override = maxf(danger_override, amount)
	danger_override_until = maxf(danger_override_until, until_time)

func get_composition() -> Dictionary:
	var counts := {}
	for threat in known_threats.values():
		counts[threat.unit_class] = counts.get(threat.unit_class, 0) + 1
	return counts
