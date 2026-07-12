class_name SectorIntel
extends RefCounted

## Laufzeit-Lagebild eines einzelnen Sektors. Kein Resource, weil das hier
## reine Zur-Laufzeit-Buchhaltung im TacticalIntelHub ist, nichts zum Speichern.

var known_threats: Dictionary = {} # entity_id -> {unit_class, faction, position, last_seen}
var danger_level: float = 0.0
var last_contact_time: float = -INF

func recompute_danger(weights: Dictionary) -> void:
	var total := 0.0
	for threat in known_threats.values():
		total += weights.get(threat.unit_class, 1.0)
	danger_level = total

func get_composition() -> Dictionary:
	var counts := {}
	for threat in known_threats.values():
		counts[threat.unit_class] = counts.get(threat.unit_class, 0) + 1
	return counts
