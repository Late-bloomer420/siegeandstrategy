class_name StockpileEntity
extends SiegeEntity

## Serverseitiges Zentrallager fuer physische Ressourcen.
## NPCs liefern hier ab und Builder entnehmen Material fuer Reparaturen.

@export var max_stockpile_slots: int = 10000
@export var starting_stone: int = 500
@export var starting_wood: int = 0

func _ready() -> void:
	inventory.max_slots = max_stockpile_slots
	super._ready()
	if NetworkManager.is_server():
		inventory.add_item(GameEnums.ItemType.STONE, starting_stone)
		inventory.add_item(GameEnums.ItemType.WOOD, starting_wood)

func deposit_from(source_inventory: Inventory, item_type: GameEnums.ItemType, amount: int) -> int:
	var removed := source_inventory.remove_item(item_type, amount)
	if removed <= 0:
		return 0
	var accepted := inventory.add_item(item_type, removed)
	if accepted < removed:
		source_inventory.add_item(item_type, removed - accepted)
	return accepted

func withdraw_to(target_inventory: Inventory, item_type: GameEnums.ItemType, amount: int) -> int:
	var removed := inventory.remove_item(item_type, amount)
	if removed <= 0:
		return 0
	var accepted := target_inventory.add_item(item_type, removed)
	if accepted < removed:
		inventory.add_item(item_type, removed - accepted)
	return accepted
