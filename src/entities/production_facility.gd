class_name ProductionFacility
extends Structure

## Serverautoritative Werkstatt/Kueche. Das geerbte Inventory ist das kleine
## interne Lager fuer Zutaten und fertige Produkte.

@export var produces_item_type: GameEnums.ItemType = GameEnums.ItemType.WEAPON_CROSSBOW
@export_range(0.0, 100.0) var current_progress: float = 0.0
@export var production_time: float = 10.0
@export var internal_inventory_slots: int = 4

var _ingredients_reserved: bool = false

func _ready() -> void:
	inventory.max_slots = internal_inventory_slots
	super._ready()

func get_recipe() -> Dictionary:
	return GameEnums.PRODUCTION_RECIPES.get(produces_item_type, {})

func can_accept_ingredients() -> bool:
	return is_operational and not get_recipe().is_empty() and not has_finished_product()

func missing_ingredients() -> Dictionary:
	var missing := {}
	for item_type in get_recipe().keys():
		var required: int = get_recipe()[item_type]
		var available: int = inventory.get_total_amount(item_type)
		if available < required:
			missing[item_type] = required - available
	return missing

func has_all_ingredients() -> bool:
	return missing_ingredients().is_empty()

func has_finished_product() -> bool:
	return inventory.get_total_amount(produces_item_type) > 0

func deposit_ingredient(source_inventory: Inventory, item_type: GameEnums.ItemType, amount: int) -> int:
	if not NetworkManager.is_server() or amount <= 0:
		return 0
	if not get_recipe().has(item_type):
		return 0
	var needed: int = max(0, int(get_recipe()[item_type]) - inventory.get_total_amount(item_type))
	if needed <= 0:
		return 0
	var removed := source_inventory.remove_item(item_type, min(amount, needed))
	if removed <= 0:
		return 0
	var accepted := inventory.add_item(item_type, removed)
	if accepted < removed:
		source_inventory.add_item(item_type, removed - accepted)
	return accepted

func craft_tick(delta: float) -> bool:
	if not NetworkManager.is_server() or not is_operational:
		return false
	if has_finished_product() or get_recipe().is_empty():
		return false
	if not _ingredients_reserved:
		if not has_all_ingredients():
			return false
		for item_type in get_recipe().keys():
			inventory.remove_item(item_type, get_recipe()[item_type])
		_ingredients_reserved = true
	current_progress = min(100.0, current_progress + (delta / maxf(0.1, production_time)) * 100.0)
	if current_progress >= 100.0:
		if inventory.add_item(produces_item_type, 1) >= 1:
			current_progress = 100.0
			_ingredients_reserved = false
			return true
	return false

func take_finished_product(target_inventory: Inventory) -> int:
	if not NetworkManager.is_server() or not has_finished_product():
		return 0
	var removed := inventory.remove_item(produces_item_type, 1)
	if removed <= 0:
		return 0
	var accepted := target_inventory.add_item(produces_item_type, removed)
	if accepted < removed:
		inventory.add_item(produces_item_type, removed - accepted)
		return 0
	current_progress = 0.0
	return accepted

func apply_network_snapshot(fields: Dictionary) -> void:
	super.apply_network_snapshot(fields)
	if fields.has("current_progress"):
		current_progress = fields["current_progress"]
	if fields.has("produces_item_type"):
		produces_item_type = fields["produces_item_type"]
