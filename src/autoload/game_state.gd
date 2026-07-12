extends Node

## Zentrale Entity-Registry. Laeuft autoritativ auf dem Server; Clients
## erhalten spaeter nur die Teilmenge, die ihr Intel-System aufgedeckt hat.

var _entities: Dictionary = {}
var _next_id: int = 1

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
