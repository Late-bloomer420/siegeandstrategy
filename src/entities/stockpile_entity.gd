class_name StockpileEntity
extends SiegeEntity

## Serverseitiges Zentrallager fuer physische Ressourcen.
## NPCs liefern hier ab und Builder entnehmen Material fuer Reparaturen.

@export var max_stockpile_slots: int = 10000
@export var starting_stone: int = 500
@export var starting_water: int = 0
@export var starting_food: int = 0
@export var starting_raw_food: int = 0
@export var starting_weapons: int = 0
@export var starting_wood: int = 0
@export var starting_iron_ore: int = 0
@export var starting_iron_ingots: int = 0
@export var starting_wheat: int = 0
@export var starting_flour: int = 0
@export var starting_bread: int = 0
@export var starting_spears: int = 0
@export var starting_light_armor: int = 0
@export var starting_earth: int = 0

func _ready() -> void:
	inventory.max_slots = max_stockpile_slots
	super._ready()
	if NetworkManager.is_server():
		inventory.add_item(GameEnums.ItemType.STONE, starting_stone)
		inventory.add_item(GameEnums.ItemType.WATER, starting_water)
		inventory.add_item(GameEnums.ItemType.FOOD, starting_food)
		inventory.add_item(GameEnums.ItemType.RAW_FOOD, starting_raw_food)
		inventory.add_item(GameEnums.ItemType.WEAPON, starting_weapons)
		inventory.add_item(GameEnums.ItemType.WOOD, starting_wood)
		inventory.add_item(GameEnums.ItemType.IRON_ORE, starting_iron_ore)
		inventory.add_item(GameEnums.ItemType.IRON_INGOT, starting_iron_ingots)
		inventory.add_item(GameEnums.ItemType.WHEAT, starting_wheat)
		inventory.add_item(GameEnums.ItemType.FLOUR, starting_flour)
		inventory.add_item(GameEnums.ItemType.BREAD, starting_bread)
		inventory.add_item(GameEnums.ItemType.WEAPON_SPEAR, starting_spears)
		inventory.add_item(GameEnums.ItemType.ARMOR_LIGHT, starting_light_armor)
		inventory.add_item(GameEnums.ItemType.EARTH, starting_earth)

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
