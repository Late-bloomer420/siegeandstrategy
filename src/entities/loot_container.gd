class_name LootContainer
extends SiegeEntity

## Physisches Objekt, das beim Tod eines Bewohners/einer Einheit an dessen
## Position zurueckbleibt und dessen Inventar uebernimmt - kann von anderen
## Einheiten (Freund oder Feind) geplueundert werden.

static func spawn_from(dying_entity: SiegeEntity) -> LootContainer:
	var scene: PackedScene = preload("res://scenes/entities/loot_container.tscn")
	var loot: LootContainer = scene.instantiate()
	loot.inventory = dying_entity.inventory
	dying_entity.get_parent().add_child(loot)
	loot.global_position = dying_entity.global_position
	return loot
