extends Node

## Server-only: NPCs in der Rolle TRAINEE trainieren am Uebungspfahl und
## erhalten periodisch einen Stat-Zuwachs. Laeuft unabhaengig vom NPC-
## Entscheidungszyklus (der haelt den Rekruten nur von anderen Aufgaben ab),
## damit Trainingsfortschritt nicht an die 1Hz-Entscheidungstaktung gekoppelt
## ist und pro NPC individuell ab dem Zeitpunkt der Zuweisung laeuft.

const TRAINING_INTERVAL: float = 60.0
const STRENGTH_GAIN: float = 1.0

var _elapsed_training: Dictionary = {} # entity_id -> Sekunden seit letztem Gain

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		return
	var trainee_ids := {}
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is NPC and entity.role == GameEnums.Role.TRAINEE:
			trainee_ids[id] = true
			var elapsed: float = _elapsed_training.get(id, 0.0) + delta
			if elapsed >= TRAINING_INTERVAL:
				elapsed -= TRAINING_INTERVAL
				entity.stats.strength += STRENGTH_GAIN
			_elapsed_training[id] = elapsed
	# Nicht mehr trainierende NPCs (Rolle gewechselt, gestorben) faengt neu an,
	# statt ab der alten Teilzeit weiterzuzaehlen, wenn sie spaeter zurueckkehren.
	for id in _elapsed_training.keys():
		if not trainee_ids.has(id):
			_elapsed_training.erase(id)
