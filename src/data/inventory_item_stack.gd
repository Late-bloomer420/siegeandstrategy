class_name InventoryItemStack
extends Resource

@export var item_type: GameEnums.ItemType = GameEnums.ItemType.STONE
@export var quantity: int = 0
@export var max_stack: int = 99

func is_full() -> bool:
	return quantity >= max_stack

func space_left() -> int:
	return max_stack - quantity
