class_name ResourceNode
extends SiegeEntity

## Physische Rohstoffquelle. Wird serverseitig abgebaut und bei Erschoepfung
## despawned; Clients sehen nur den resultierenden Entity-Despawn.

@export var resource_type: GameEnums.ItemType = GameEnums.ItemType.STONE
@export var amount: int = 500

func harvest(requested_amount: int) -> int:
	if not NetworkManager.is_server() or requested_amount <= 0 or amount <= 0:
		return 0
	var harvested: int = min(requested_amount, amount)
	amount -= harvested
	if amount <= 0:
		NetworkSpawner.despawn_networked(self)
	return harvested

func has_resources() -> bool:
	return amount > 0
