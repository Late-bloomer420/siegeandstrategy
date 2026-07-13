class_name LootContainer
extends SiegeEntity

## Physisches Objekt, das beim Tod eines Bewohners/einer Einheit an dessen
## Position zurueckbleibt und dessen Inventar uebernimmt - kann von anderen
## Einheiten geplueundert werden (siehe CommandBridge.submit_loot_command).
## Wird ausschliesslich ueber NetworkSpawner erzeugt, damit Clients einen
## EntityProxy statt der echten Szene bekommen (kein Loot-Logik-Leck an den Client).

static func spawn_from(dying_entity: SiegeEntity) -> void:
	if not NetworkManager.is_server():
		return
	var loot := NetworkSpawner.spawn_networked("loot_container", dying_entity.global_position)
	if loot:
		loot.inventory = dying_entity.inventory

func is_empty() -> bool:
	for stack in inventory.slots:
		if stack.quantity > 0:
			return false
	return true
