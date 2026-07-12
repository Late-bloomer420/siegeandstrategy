class_name ResourceStockpile
extends SiegeEntity

## Ein Lager, aus dem Traeger-NPCs Material fuer Reparaturen entnehmen.

@export var starting_stone: int = 500

func _ready() -> void:
	super._ready()
	inventory.add_item(GameEnums.ItemType.STONE, starting_stone)
