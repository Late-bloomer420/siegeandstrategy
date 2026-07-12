extends Node

## Zentrale Entity-Registry. Laeuft autoritativ auf dem Server; Clients
## erhalten spaeter nur die Teilmenge, die ihr Intel-System aufgedeckt hat.

var _entities: Dictionary = {}
var _next_id: int = 1
var _alarm_active: bool = false

func register_entity(entity: SiegeEntity) -> int:
	var id := _next_id
	_next_id += 1
	_entities[id] = entity
	return id

func unregister_entity(entity_id: int) -> void:
	_entities.erase(entity_id)

func get_entity(entity_id: int) -> SiegeEntity:
	return _entities.get(entity_id, null)

func get_entity_count() -> int:
	return _entities.size()

func get_all_entity_ids() -> Array:
	return _entities.keys()

## Burgweiter Alarm: von TacticalIntelHub gesetzt, sobald irgendwo ein
## Live-Sichtkontakt besteht. Bewohner mit einer Kampf-faehigen Rolle
## reagieren darauf, indem sie zu ihrer Verteidigerrolle wechseln.
func raise_alarm() -> void:
	_alarm_active = true

func clear_alarm() -> void:
	_alarm_active = false

func is_alarm_active() -> bool:
	return _alarm_active
