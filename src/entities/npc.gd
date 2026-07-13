class_name NPC
extends SiegeEntity

## Agenten-Grundgeruest: Wahrnehmung -> Bewertung -> Handlung.
## Laeuft nur auf dem Server (autoritative Simulation). Bewegung ist hier
## direkte Punkt-zu-Punkt-Bewegung; Pfadfindung mit Gefahren-Gewichtung
## kommt erst in einem spaeteren Meilenstein.
##
## Bewohner-System: role ist zur Laufzeit wechselbar (siehe set_role/
## _consider_role_switch) - ein NPC ist kein statisch typisiertes Einheiten-
## Objekt, sondern reagiert auf Alarmzustand und Umgebung. Traits/zusaetzliche
## Stats koennen spaeter einfach an CombatStats bzw. hier als weitere @export-
## Felder ergaenzt werden, ohne role-Dispatch oder Entscheidungszyklus
## anzufassen.

@export var risk_tolerance: GameEnums.RiskTolerance = GameEnums.RiskTolerance.MEDIUM
@export var perception_radius: float = 50.0
@export var carry_capacity: int = 20
@export var gather_amount: int = 5
@export var harvest_tick_seconds: float = 2.0
@export var repair_stone_cost: int = 20
@export var repair_per_tick: float = 15.0
@export var decision_interval: float = 1.0
@export var arrival_distance: float = 0.5
@export var cover_wait_seconds: float = 3.0

@export var unit_class: GameEnums.UnitClass = GameEnums.UnitClass.INFANTRY
@export var vision_range: float = 15.0
@export var scout_vision_multiplier: float = 1.5

@export var home_role: GameEnums.Role = GameEnums.Role.BUILDER
@export var player_order_hold_seconds: float = 20.0

var role: GameEnums.Role = GameEnums.Role.BUILDER
var ai_state: GameEnums.AIState = GameEnums.AIState.IDLE

var _goal_structure: Structure = null
var _goal_stockpile: StockpileEntity = null
var _goal_resource_node: ResourceNode = null
var _goal_siege_engine: SiegeEngine = null
var _goal_facility: ProductionFacility = null
var _assigned_siege_engine: SiegeEngine = null
var _combat_target: Variant = null
var _decision_timer: float = 0.0
var _harvest_timer: float = 0.0
var _cover_wait_timer: float = 0.0
var _craft_timer: float = 0.0

var _movement_target = null # Vector3 oder null
var _movement_stop_distance: float = 0.5

var _has_player_order: bool = false
var _player_order_target: Vector3 = Vector3.ZERO
var _player_order_timer: float = 0.0

func _ready() -> void:
	super._ready()
	role = home_role

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		_interpolate_network_position(delta)
		return
	if not stats.is_alive():
		_die()
		return
	if _assigned_siege_engine:
		_follow_assigned_siege_engine()
		return
	if ai_state != GameEnums.AIState.CAUTIOUS and ai_state != GameEnums.AIState.STATE_HIDING and ai_state != GameEnums.AIState.STATE_WAITING_IN_COVER and _movement_target != null:
		_move_toward(_movement_target, _movement_stop_distance, delta)
	_decision_timer -= delta
	if _decision_timer <= 0.0:
		_decision_timer = decision_interval
		_run_decision_cycle()

func set_role(new_role: GameEnums.Role) -> void:
	if role == new_role:
		return
	role = new_role
	_goal_structure = null
	_goal_stockpile = null
	_goal_resource_node = null
	_goal_siege_engine = null
	_goal_facility = null
	_release_assigned_siege_engine()
	_combat_target = null
	_movement_target = null
	_harvest_timer = 0.0
	_craft_timer = 0.0

## Dauerhafte Umwidmung (Burg-Register/Mikro-Tab): anders als set_role()
## veraendert das auch home_role, damit die Zuweisung einen Alarmzyklus
## ueberlebt - ein zur Garnison abkommandierter Bewohner bleibt Soldat, auch
## nachdem der Alarm vorbei ist, statt auf die alte Rolle zurueckzufallen.
func assign_home_role(new_role: GameEnums.Role) -> void:
	home_role = new_role
	if not GameState.is_alarm_active():
		set_role(new_role)

func _run_decision_cycle() -> void:
	ai_state = GameEnums.AIState.PERCEIVING
	_consider_role_switch()
	VisionSensor.scan_and_report(self, _effective_vision_range())

	ai_state = GameEnums.AIState.EVALUATING
	if _should_wait_in_cover():
		_cover_wait_timer = cover_wait_seconds
		_movement_target = null
		ai_state = GameEnums.AIState.STATE_WAITING_IN_COVER
		return
	if _cover_wait_timer > 0.0:
		_cover_wait_timer -= decision_interval
		_movement_target = null
		ai_state = GameEnums.AIState.STATE_HIDING
		return

	if _is_too_dangerous_here():
		# Auftrag bleibt erhalten (nicht abgebrochen) - wird fortgesetzt,
		# sobald der Sektor wieder unter der eigenen Risikoschwelle liegt.
		ai_state = GameEnums.AIState.CAUTIOUS
		return

	if _has_player_order:
		_run_player_order_cycle()
		return

	match role:
		GameEnums.Role.SOLDIER, GameEnums.Role.CAPTAIN:
			if role == GameEnums.Role.SOLDIER and _try_man_battering_ram():
				return
			_run_soldier_cycle()
		GameEnums.Role.SPEARMAN:
			_run_spearman_cycle()
		GameEnums.Role.SAPPER:
			_run_sapper_cycle()
		GameEnums.Role.SCOUT:
			_run_scout_cycle()
		GameEnums.Role.TRAINEE:
			_run_trainee_cycle()
		GameEnums.Role.LOGISTICS:
			_run_logistics_cycle()
		GameEnums.Role.CRAFTSMAN, GameEnums.Role.COOK:
			_run_production_cycle()
		GameEnums.Role.PEASANT:
			if _has_logistics_work():
				_run_logistics_cycle()
			else:
				_run_harvester_cycle()
		GameEnums.Role.GATHERER:
			_run_harvester_cycle()
		_:
			_run_builder_cycle()

## Bewohner sind keine statischen Einheiten: bei Burgalarm greifen sie zum
## Schwert (SOLDIER), im Frieden kehren sie zu ihrer eigentlichen Rolle zurueck.
func _consider_role_switch() -> void:
	if home_role == GameEnums.Role.CAPTAIN:
		if role != GameEnums.Role.CAPTAIN:
			set_role(GameEnums.Role.CAPTAIN)
		return
	if home_role == GameEnums.Role.LOGISTICS or home_role == GameEnums.Role.PEASANT:
		if role != home_role:
			set_role(home_role)
		return
	if home_role == GameEnums.Role.CRAFTSMAN or home_role == GameEnums.Role.COOK:
		if role != home_role:
			set_role(home_role)
		return
	if home_role == GameEnums.Role.SPEARMAN:
		if role != GameEnums.Role.SPEARMAN:
			set_role(GameEnums.Role.SPEARMAN)
		return
	if home_role == GameEnums.Role.SAPPER:
		if role != GameEnums.Role.SAPPER:
			set_role(GameEnums.Role.SAPPER)
		return
	if GameState.is_alarm_active():
		if role != GameEnums.Role.SOLDIER:
			set_role(GameEnums.Role.SOLDIER)
	elif role != home_role:
		set_role(home_role)

func _effective_vision_range() -> float:
	return vision_range * scout_vision_multiplier if role == GameEnums.Role.SCOUT else vision_range

func _is_too_dangerous_here() -> bool:
	var normalized_danger := TacticalIntelHub.get_normalized_danger_near(global_position)
	var threshold: float = GameEnums.RISK_THRESHOLDS[risk_tolerance]
	return normalized_danger > threshold

func _should_wait_in_cover() -> bool:
	if risk_tolerance != GameEnums.RiskTolerance.HIGH and role != GameEnums.Role.SCOUT:
		return false
	for id in GameState.get_all_entity_ids():
		var enemy: Variant = GameState.get_entity(id)
		if not _is_valid_combat_target(enemy):
			continue
		if global_position.distance_to(enemy.global_position) > _effective_vision_range():
			continue
		if not VisionSensor.can_see(get_world_3d(), global_position, enemy.global_position):
			continue
		var enemy_vision_range: float = enemy.vision_range if "vision_range" in enemy else 0.0
		if enemy_vision_range <= 0.0:
			continue
		var enemy_can_see_me := global_position.distance_to(enemy.global_position) <= enemy_vision_range and VisionSensor.can_see(get_world_3d(), enemy.global_position, global_position)
		if not enemy_can_see_me:
			return true
	return false

## --- Spielerbefehl: hat Vorrang vor autonomem Verhalten, laeuft ab --------

## Nur vom Server aufzurufen (CommandBridge validiert vorher Fraktionsrecht).
func issue_move_order(target_position: Vector3) -> void:
	_has_player_order = true
	_player_order_target = target_position
	_player_order_timer = player_order_hold_seconds
	_movement_target = target_position
	_movement_stop_distance = arrival_distance

func _run_player_order_cycle() -> void:
	ai_state = GameEnums.AIState.ACTING
	_movement_target = _player_order_target
	_movement_stop_distance = arrival_distance
	_player_order_timer -= decision_interval
	if global_position.distance_to(_player_order_target) <= arrival_distance or _player_order_timer <= 0.0:
		_has_player_order = false
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE

## --- Harvester: Rohstoffquelle -> Inventar -> Lager ----------------------

func _run_harvester_cycle() -> void:
	_validate_harvest_targets()

	if _carried_resource_total() >= carry_capacity:
		_goal_resource_node = null

	if _carried_resource_total() > 0 and _goal_stockpile == null:
		_goal_stockpile = _closest_stockpile()

	if _goal_stockpile:
		# MOVING_TO_STOCKPILE -> DEPOSITING: volle oder teilweise Ladung zentral abgeben.
		ai_state = GameEnums.AIState.MOVING_TO_STOCKPILE
		_movement_target = _goal_stockpile.global_position
		_movement_stop_distance = arrival_distance
		if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
			ai_state = GameEnums.AIState.DEPOSITING
			_deposit_inventory(_goal_stockpile)
		return

	if _goal_resource_node == null:
		# SEEK_RESOURCE: nur Quellen akzeptieren, deren Sektor zur Risikotoleranz passt.
		ai_state = GameEnums.AIState.SEEK_RESOURCE
		_goal_resource_node = _closest_safe_resource_node()

	if _goal_resource_node == null:
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return

	if _is_resource_node_too_dangerous(_goal_resource_node):
		# Gefahr am Zielsektor ist zu hoch: Auftrag abbrechen und defensiv warten.
		_goal_resource_node = null
		_movement_target = null
		ai_state = GameEnums.AIState.CAUTIOUS
		return

	ai_state = GameEnums.AIState.MOVING_TO_NODE
	_movement_target = _goal_resource_node.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_resource_node.global_position) <= arrival_distance:
		ai_state = GameEnums.AIState.GATHERING
		_harvest_from(_goal_resource_node)

func _validate_harvest_targets() -> void:
	if _goal_resource_node and (not is_instance_valid(_goal_resource_node) or not _goal_resource_node.has_resources()):
		_goal_resource_node = null
		_harvest_timer = 0.0
	if _goal_stockpile and not is_instance_valid(_goal_stockpile):
		_goal_stockpile = null

func _closest_safe_resource_node() -> ResourceNode:
	var best: ResourceNode = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is ResourceNode) or not entity.has_resources():
			continue
		if _is_resource_node_too_dangerous(entity):
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

func _is_resource_node_too_dangerous(node: ResourceNode) -> bool:
	var sector := TacticalIntelHub.sector_of(node.global_position)
	var danger := TacticalIntelHub.get_normalized_danger(sector)
	return danger > GameEnums.RISK_THRESHOLDS[risk_tolerance]

func _harvest_from(node: ResourceNode) -> void:
	_harvest_timer -= decision_interval
	if _harvest_timer > 0.0:
		return
	_harvest_timer = harvest_tick_seconds

	var space: int = carry_capacity - _carried_resource_total()
	if space <= 0:
		_goal_resource_node = null
		return
	var harvested := node.harvest(min(gather_amount, space))
	if harvested <= 0:
		_goal_resource_node = null
		return
	inventory.add_item(node.resource_type, harvested)
	if _carried_resource_total() >= carry_capacity:
		_goal_resource_node = null
		_goal_stockpile = _closest_stockpile()

func _deposit_inventory(stockpile: StockpileEntity) -> void:
	for item_type in _carriable_resource_types():
		var amount := inventory.get_total_amount(item_type)
		if amount > 0:
			stockpile.deposit_from(inventory, item_type, amount)
	if _carried_resource_total() <= 0:
		_goal_stockpile = null
		_movement_target = null

func _carried_resource_total() -> int:
	var total := 0
	for item_type in _carriable_resource_types():
		total += inventory.get_total_amount(item_type)
	return total

func _carriable_resource_types() -> Array:
	return [
		GameEnums.ItemType.STONE,
		GameEnums.ItemType.WATER,
		GameEnums.ItemType.RAW_FOOD,
		GameEnums.ItemType.FOOD,
		GameEnums.ItemType.WEAPON,
		GameEnums.ItemType.WEAPON_SWORD,
		GameEnums.ItemType.WEAPON_CROSSBOW,
		GameEnums.ItemType.WEAPON_SPEAR,
		GameEnums.ItemType.ARMOR_HEAVY,
		GameEnums.ItemType.ARMOR_LIGHT,
		GameEnums.ItemType.RATIONS,
		GameEnums.ItemType.IRON_ORE,
		GameEnums.ItemType.IRON_INGOT,
		GameEnums.ItemType.WHEAT,
		GameEnums.ItemType.FLOUR,
		GameEnums.ItemType.BREAD,
		GameEnums.ItemType.EARTH,
		GameEnums.ItemType.WOOD,
	]

func _closest_stockpile() -> StockpileEntity:
	var best: StockpileEntity = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is StockpileEntity):
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

## --- Logistik: Stein-Munition aus dem Lager zu Belagerungswaffen ----------

func _run_logistics_cycle() -> void:
	_validate_logistics_targets()
	if _goal_siege_engine == null:
		_goal_siege_engine = _closest_siege_engine_needing_ammo()

	if _goal_siege_engine == null:
		if _carried_stone() > 0:
			_return_stone_to_stockpile()
		else:
			_movement_target = null
			ai_state = GameEnums.AIState.IDLE
		return

	if _carried_stone() <= 0:
		if _goal_stockpile == null:
			_goal_stockpile = _closest_stockpile_with_stone()
		if _goal_stockpile == null:
			_movement_target = null
			ai_state = GameEnums.AIState.IDLE
			return
		ai_state = GameEnums.AIState.FETCH_RESOURCES
		_movement_target = _goal_stockpile.global_position
		_movement_stop_distance = arrival_distance
		if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
			var missing: int = max(0, _goal_siege_engine.ammo_capacity - _goal_siege_engine.current_ammo())
			var wanted: int = min(carry_capacity, missing)
			_goal_stockpile.withdraw_to(inventory, GameEnums.ItemType.STONE, wanted)
			_goal_stockpile = null
		return

	ai_state = GameEnums.AIState.SUPPLY_SIEGE_ENGINE
	_movement_target = _goal_siege_engine.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_siege_engine.global_position) <= arrival_distance:
		_goal_siege_engine.receive_ammo(inventory, _carried_stone())
		if not _goal_siege_engine.needs_ammo() or _carried_stone() <= 0:
			_goal_siege_engine = null
			_movement_target = null

func _validate_logistics_targets() -> void:
	if _goal_stockpile and (not is_instance_valid(_goal_stockpile) or _goal_stockpile.inventory.get_total_amount(GameEnums.ItemType.STONE) <= 0):
		_goal_stockpile = null
	if _goal_siege_engine and (not is_instance_valid(_goal_siege_engine) or not _goal_siege_engine.needs_ammo()):
		_goal_siege_engine = null
		if _carried_stone() > 0:
			_return_stone_to_stockpile()

func _has_logistics_work() -> bool:
	return _closest_siege_engine_needing_ammo() != null or _goal_siege_engine != null or _carried_stone() > 0

func _closest_siege_engine_needing_ammo() -> SiegeEngine:
	var best: SiegeEngine = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is SiegeEngine):
			continue
		if entity.faction != faction or not entity.needs_ammo():
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

func _closest_stockpile_with_stone() -> StockpileEntity:
	var best: StockpileEntity = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is StockpileEntity):
			continue
		if entity.inventory.get_total_amount(GameEnums.ItemType.STONE) <= 0:
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

func _return_stone_to_stockpile() -> void:
	_goal_stockpile = _closest_stockpile()
	if _goal_stockpile == null:
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return
	ai_state = GameEnums.AIState.MOVING_TO_STOCKPILE
	_movement_target = _goal_stockpile.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		var amount := _carried_stone()
		if amount > 0:
			_goal_stockpile.deposit_from(inventory, GameEnums.ItemType.STONE, amount)
		_goal_stockpile = null
		_movement_target = null

func _carried_stone() -> int:
	return inventory.get_total_amount(GameEnums.ItemType.STONE)

## --- Sapper: logisches Terrain abtragen und mit Erde aufschuetten ---------

func _run_sapper_cycle() -> void:
	if _carried_earth() > 0:
		var trench_cell = _closest_trench_near_friendly_battering_ram()
		if trench_cell != null:
			_move_to_cell_and_build_mound(trench_cell)
			return
		if _carried_resource_total() >= carry_capacity:
			_return_carried_production_items()
			return
	_dig_current_cell()

func _dig_current_cell() -> void:
	if _carried_resource_total() >= carry_capacity:
		_return_carried_production_items()
		return
	ai_state = GameEnums.AIState.STATE_DIGGING
	_movement_target = null
	var cell := TerrainManager.world_to_cell(global_position)
	TerrainManager.dig(cell, 1)
	inventory.add_item(GameEnums.ItemType.EARTH, 1)

func _build_mound_at_current_cell() -> bool:
	if _carried_earth() <= 0:
		return false
	ai_state = GameEnums.AIState.STATE_BUILDING_MOUND
	_movement_target = null
	var cell := TerrainManager.world_to_cell(global_position)
	if inventory.remove_item(GameEnums.ItemType.EARTH, 1) <= 0:
		return false
	TerrainManager.build_mound(cell, 1)
	return true

func _move_to_cell_and_build_mound(cell: Vector2i) -> void:
	ai_state = GameEnums.AIState.STATE_BUILDING_MOUND
	var target_position := TerrainManager.cell_to_world(cell)
	_movement_target = target_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(target_position) <= arrival_distance:
		_build_mound_at_current_cell()

func _closest_trench_near_friendly_battering_ram():
	var best_cell = null
	var best_dist := INF
	var cells := TerrainManager.snapshot()
	for cell in cells.keys():
		if int(cells[cell]["height"]) >= 0:
			continue
		if not _is_cell_near_friendly_battering_ram(cell):
			continue
		var d: float = global_position.distance_to(TerrainManager.cell_to_world(cell))
		if d < best_dist:
			best_dist = d
			best_cell = cell
	return best_cell

func _is_cell_near_friendly_battering_ram(cell: Vector2i) -> bool:
	var world_position := TerrainManager.cell_to_world(cell)
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is SiegeEngine and entity.faction == faction and entity.engine_type == GameEnums.SiegeEngineType.BATTERING_RAM:
			if entity.global_position.distance_to(world_position) <= perception_radius:
				return true
	return false

func _carried_earth() -> int:
	return inventory.get_total_amount(GameEnums.ItemType.EARTH)

## --- Produktion: Zutaten -> Facility -> fertige Ware -> Stockpile ---------

func _run_production_cycle() -> void:
	_validate_production_targets()
	if _goal_facility == null:
		_goal_facility = _closest_production_facility_for_role()

	if _goal_facility == null:
		_return_carried_production_items()
		return

	var product_type: GameEnums.ItemType = _goal_facility.produces_item_type
	if inventory.get_total_amount(product_type) > 0:
		_deliver_product_to_stockpile(product_type)
		return

	if _goal_facility.has_finished_product():
		_pickup_finished_product()
		return

	var missing := _goal_facility.missing_ingredients()
	if not missing.is_empty():
		_supply_facility_ingredients(missing)
		return

	_craft_at_facility()

func _validate_production_targets() -> void:
	if _goal_stockpile and not is_instance_valid(_goal_stockpile):
		_goal_stockpile = null
	if _goal_facility and (not is_instance_valid(_goal_facility) or not _goal_facility.is_operational or _goal_facility.get_recipe().is_empty()):
		_goal_facility = null

func _closest_production_facility_for_role() -> ProductionFacility:
	var best: ProductionFacility = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is ProductionFacility):
			continue
		if entity.faction != faction or not entity.is_operational or entity.get_recipe().is_empty():
			continue
		if not entity.has_finished_product() and not entity.can_accept_ingredients():
			continue
		if role == GameEnums.Role.COOK and not _is_cook_product(entity.produces_item_type):
			continue
		if role == GameEnums.Role.CRAFTSMAN and _is_cook_product(entity.produces_item_type):
			continue
		if not _stockpile_can_accept(entity.produces_item_type):
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

func _is_cook_product(item_type: GameEnums.ItemType) -> bool:
	return item_type == GameEnums.ItemType.FLOUR or item_type == GameEnums.ItemType.BREAD or item_type == GameEnums.ItemType.RATIONS

func _supply_facility_ingredients(missing: Dictionary) -> void:
	var carried_type := _first_carried_recipe_item(_goal_facility)
	if carried_type != -1:
		ai_state = GameEnums.AIState.GATHER_INGREDIENTS
		_movement_target = _goal_facility.global_position
		_movement_stop_distance = arrival_distance
		if global_position.distance_to(_goal_facility.global_position) <= arrival_distance:
			_goal_facility.deposit_ingredient(inventory, carried_type, inventory.get_total_amount(carried_type))
			_movement_target = null
		return

	if _goal_stockpile == null:
		_goal_stockpile = _closest_stockpile_with_recipe_item(missing)
	if _goal_stockpile == null:
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return
	ai_state = GameEnums.AIState.GATHER_INGREDIENTS
	_movement_target = _goal_stockpile.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		for item_type in missing.keys():
			var needed: int = missing[item_type]
			if needed <= 0:
				continue
			if inventory.available_space_for(item_type) <= 0:
				continue
			var taken := _goal_stockpile.withdraw_to(inventory, item_type, min(needed, carry_capacity - _carried_resource_total()))
			if taken > 0:
				break
		_goal_stockpile = null

func _craft_at_facility() -> void:
	if not _stockpile_can_accept(_goal_facility.produces_item_type):
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return
	ai_state = GameEnums.AIState.CRAFTING
	_movement_target = _goal_facility.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_facility.global_position) > arrival_distance:
		return
	_craft_timer -= decision_interval
	if _craft_timer > 0.0:
		return
	_craft_timer = 1.0
	_goal_facility.craft_tick(1.0)

func _pickup_finished_product() -> void:
	if not _stockpile_can_accept(_goal_facility.produces_item_type):
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return
	ai_state = GameEnums.AIState.DELIVER_PRODUCT
	_movement_target = _goal_facility.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_facility.global_position) <= arrival_distance:
		_goal_facility.take_finished_product(inventory)
		_movement_target = null

func _deliver_product_to_stockpile(product_type: GameEnums.ItemType) -> void:
	if _goal_stockpile == null:
		_goal_stockpile = _closest_stockpile()
	if _goal_stockpile == null or not _goal_stockpile.inventory.can_fit(product_type, inventory.get_total_amount(product_type)):
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return
	ai_state = GameEnums.AIState.DELIVER_PRODUCT
	_movement_target = _goal_stockpile.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		_goal_stockpile.deposit_from(inventory, product_type, inventory.get_total_amount(product_type))
		_goal_stockpile = null
		_goal_facility = null
		_movement_target = null

func _return_carried_production_items() -> void:
	if _carried_resource_total() <= 0:
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return
	_goal_stockpile = _closest_stockpile()
	if _goal_stockpile == null:
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return
	ai_state = GameEnums.AIState.MOVING_TO_STOCKPILE
	_movement_target = _goal_stockpile.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		_deposit_inventory(_goal_stockpile)
		_goal_stockpile = null

func _first_carried_recipe_item(facility: ProductionFacility) -> int:
	for item_type in facility.get_recipe().keys():
		if inventory.get_total_amount(item_type) > 0:
			return item_type
	return -1

func _closest_stockpile_with_recipe_item(missing: Dictionary) -> StockpileEntity:
	var best: StockpileEntity = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is StockpileEntity):
			continue
		var has_item := false
		for item_type in missing.keys():
			if entity.inventory.get_total_amount(item_type) > 0:
				has_item = true
				break
		if not has_item:
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

func _stockpile_can_accept(item_type: GameEnums.ItemType) -> bool:
	var stockpile := _closest_stockpile()
	return stockpile != null and stockpile.inventory.can_fit(item_type, 1)

## --- Baumeister: Ressourcen holen & reparieren ---------------------------

func _run_builder_cycle() -> void:
	if _carried_earth() > 0 and TerrainManager.get_height(TerrainManager.world_to_cell(global_position)) < 0 and _build_mound_at_current_cell():
		return
	_validate_builder_targets()
	var damaged := _perceive_damaged_structures()
	var stockpiles := _perceive_stockpiles()
	_evaluate(damaged, stockpiles)
	_movement_target = _current_work_target_position()
	_movement_stop_distance = arrival_distance
	_try_perform_work_at_goal()
	if _goal_structure == null and _goal_stockpile == null:
		ai_state = GameEnums.AIState.IDLE

func _perceive_damaged_structures() -> Array[Structure]:
	var result: Array[Structure] = []
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is Structure and _is_damaged(entity) and global_position.distance_to(entity.global_position) <= perception_radius:
			result.append(entity)
	return result

func _perceive_stockpiles() -> Array[StockpileEntity]:
	var result: Array[StockpileEntity] = []
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is StockpileEntity and _stockpile_has_builder_material(entity) and global_position.distance_to(entity.global_position) <= perception_radius:
			result.append(entity)
	return result

func _is_damaged(structure: Structure) -> bool:
	return structure.is_intact() and structure.current_integrity < structure.max_integrity - structure.permanent_wear

func _evaluate(damaged: Array[Structure], stockpiles: Array[StockpileEntity]) -> void:
	# Laufenden Auftrag beibehalten, solange er noch sinnvoll ausfuehrbar ist.
	if _goal_structure and _is_damaged(_goal_structure) and _has_repair_materials():
		ai_state = GameEnums.AIState.MOVING_TO_REPAIR
		return
	if _goal_stockpile and _stockpile_has_builder_material(_goal_stockpile) and not _has_repair_materials():
		ai_state = GameEnums.AIState.FETCH_RESOURCES
		return

	_goal_structure = null
	_goal_stockpile = null

	if damaged.is_empty():
		return

	if _has_repair_materials():
		_goal_structure = _closest(damaged)
		ai_state = GameEnums.AIState.MOVING_TO_REPAIR
	elif not stockpiles.is_empty():
		_goal_stockpile = _closest(stockpiles)
		ai_state = GameEnums.AIState.FETCH_RESOURCES

func _current_work_target_position():
	if _goal_stockpile:
		return _goal_stockpile.global_position
	if _goal_structure:
		return _goal_structure.global_position
	return null

func _try_perform_work_at_goal() -> void:
	if _goal_stockpile and global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		_fetch_repair_materials(_goal_stockpile)
	elif _goal_structure and global_position.distance_to(_goal_structure.global_position) <= arrival_distance:
		ai_state = GameEnums.AIState.REPAIRING
		_repair(_goal_structure)

func _validate_builder_targets() -> void:
	if _goal_structure and (not is_instance_valid(_goal_structure) or not _is_damaged(_goal_structure)):
		_goal_structure = null
	if _goal_stockpile and (not is_instance_valid(_goal_stockpile) or not _stockpile_has_builder_material(_goal_stockpile)):
		_goal_stockpile = null

func _stockpile_has_builder_material(stockpile: StockpileEntity) -> bool:
	return stockpile.inventory.get_total_amount(GameEnums.ItemType.STONE) > 0

func _has_repair_materials() -> bool:
	return inventory.get_total_amount(GameEnums.ItemType.STONE) >= repair_stone_cost

func _fetch_repair_materials(stockpile: StockpileEntity) -> void:
	# FETCH_RESOURCES: Builder nimmt die Kosten vorab physisch aus dem Lager.
	if stockpile.inventory.get_total_amount(GameEnums.ItemType.STONE) <= 0:
		return
	var missing: int = max(0, repair_stone_cost - inventory.get_total_amount(GameEnums.ItemType.STONE))
	if missing > 0:
		stockpile.withdraw_to(inventory, GameEnums.ItemType.STONE, missing)
	if _has_repair_materials():
		_goal_stockpile = null
		_movement_target = null

func _repair(structure: Structure) -> void:
	if not _has_repair_materials():
		_goal_stockpile = _closest_stockpile()
		_goal_structure = structure if _is_damaged(structure) else null
		ai_state = GameEnums.AIState.FETCH_RESOURCES
		return
	var effective_max: float = structure.max_integrity - structure.permanent_wear
	var missing: float = effective_max - structure.current_integrity
	var consumed: int = int(min(float(repair_stone_cost), min(repair_per_tick, missing)))
	if consumed <= 0:
		return
	inventory.remove_item(GameEnums.ItemType.STONE, consumed)
	structure.repair(consumed)

## --- Soldat: Feinde in Reichweite abwehren -------------------------------

func _run_soldier_cycle() -> void:
	if not (_combat_target and _is_valid_combat_target(_combat_target)):
		_combat_target = _find_best_combat_target()

	if _combat_target == null:
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return

	ai_state = GameEnums.AIState.ACTING
	_movement_target = _combat_target.global_position
	_movement_stop_distance = stats.attack_range
	if global_position.distance_to(_combat_target.global_position) <= stats.attack_range:
		_combat_target.stats.take_damage(stats.attack_power, stats, _combat_target.unit_class)

func _run_spearman_cycle() -> void:
	if _try_equip_spear_from_stockpile():
		return
	_run_soldier_cycle()

func _find_best_combat_target() -> Variant:
	var best: Variant = null
	var best_score := -INF
	var own_captain := _find_friendly_captain()
	for id in GameState.get_all_entity_ids():
		var entity: Variant = GameState.get_entity(id)
		if not _is_valid_combat_target(entity):
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d > perception_radius:
			continue
		var score: float = -d
		if role == GameEnums.Role.SPEARMAN and entity.unit_class == GameEnums.UnitClass.CAVALRY:
			score += 750.0
		if entity is NPC and entity.role == GameEnums.Role.CAPTAIN:
			score += 1000.0
		if own_captain and entity.global_position.distance_to(own_captain.global_position) <= perception_radius * 0.5:
			score += 500.0
		if score > best_score:
			best_score = score
			best = entity
	return best

func _find_friendly_captain() -> NPC:
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is NPC and entity != self and entity.faction == faction and entity.role == GameEnums.Role.CAPTAIN and entity.stats.is_alive():
			return entity
	return null

func _is_valid_combat_target(entity: Variant) -> bool:
	if entity == null or entity == self:
		return false
	if not ("stats" in entity and "unit_class" in entity):
		return false
	if not GameEnums.is_hostile(entity.faction, faction):
		return false
	return entity.stats.is_alive()

func _try_man_battering_ram() -> bool:
	if faction != GameEnums.Faction.ATTACKER:
		return false
	if _goal_siege_engine == null or not is_instance_valid(_goal_siege_engine) or not _goal_siege_engine.has_open_crew_slot():
		_goal_siege_engine = _closest_battering_ram_with_open_slot()
	if _goal_siege_engine == null:
		return false
	ai_state = GameEnums.AIState.STATE_MAN_SIEGE_ENGINE
	_movement_target = _goal_siege_engine.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_siege_engine.global_position) <= arrival_distance:
		if _goal_siege_engine.assign_crew_member(self):
			_assigned_siege_engine = _goal_siege_engine
			_movement_target = null
	return true

func _closest_battering_ram_with_open_slot() -> SiegeEngine:
	var best: SiegeEngine = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is SiegeEngine):
			continue
		if entity.faction != faction or entity.engine_type != GameEnums.SiegeEngineType.BATTERING_RAM or not entity.has_open_crew_slot():
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

func _follow_assigned_siege_engine() -> void:
	if _assigned_siege_engine == null or not is_instance_valid(_assigned_siege_engine) or not _assigned_siege_engine.stats.is_alive():
		_release_assigned_siege_engine()
		ai_state = GameEnums.AIState.IDLE
		return
	ai_state = GameEnums.AIState.STATE_MAN_SIEGE_ENGINE
	var slot_index: int = _assigned_siege_engine.get_crew_slot(self)
	var offset := Vector3(float(slot_index % 2) - 0.5, 0.0, 1.0 + float(slot_index / 2) * 0.8)
	global_position = _assigned_siege_engine.global_position + offset

func release_siege_engine_assignment(engine: SiegeEngine) -> void:
	if _assigned_siege_engine == engine:
		_assigned_siege_engine = null
		_goal_siege_engine = null
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE

func _release_assigned_siege_engine() -> void:
	if _assigned_siege_engine and is_instance_valid(_assigned_siege_engine):
		_assigned_siege_engine.release_crew_member(self)
	_assigned_siege_engine = null

## --- Kundschafter: keine Arbeit, nur erweiterte Wahrnehmung --------------

func _run_scout_cycle() -> void:
	if _try_equip_crossbow_from_stockpile():
		return
	_movement_target = null
	ai_state = GameEnums.AIState.IDLE

func _try_equip_crossbow_from_stockpile() -> bool:
	if stats.weapon_type == GameEnums.WeaponType.CROSSBOW:
		return false
	if inventory.get_total_amount(GameEnums.ItemType.WEAPON_CROSSBOW) > 0:
		inventory.remove_item(GameEnums.ItemType.WEAPON_CROSSBOW, 1)
		stats.weapon_type = GameEnums.WeaponType.CROSSBOW
		unit_class = GameEnums.UnitClass.RANGED
		return false
	if _goal_stockpile == null or not is_instance_valid(_goal_stockpile) or _goal_stockpile.inventory.get_total_amount(GameEnums.ItemType.WEAPON_CROSSBOW) <= 0:
		_goal_stockpile = _closest_stockpile_with_item(GameEnums.ItemType.WEAPON_CROSSBOW)
	if _goal_stockpile == null:
		return false
	ai_state = GameEnums.AIState.FETCH_RESOURCES
	_movement_target = _goal_stockpile.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		_goal_stockpile.withdraw_to(inventory, GameEnums.ItemType.WEAPON_CROSSBOW, 1)
		_goal_stockpile = null
	return true

func _try_equip_spear_from_stockpile() -> bool:
	if stats.weapon_type == GameEnums.WeaponType.SPEAR:
		return false
	if inventory.get_total_amount(GameEnums.ItemType.WEAPON_SPEAR) > 0:
		inventory.remove_item(GameEnums.ItemType.WEAPON_SPEAR, 1)
		stats.weapon_type = GameEnums.WeaponType.SPEAR
		unit_class = GameEnums.UnitClass.INFANTRY
		return false
	if _goal_stockpile == null or not is_instance_valid(_goal_stockpile) or _goal_stockpile.inventory.get_total_amount(GameEnums.ItemType.WEAPON_SPEAR) <= 0:
		_goal_stockpile = _closest_stockpile_with_item(GameEnums.ItemType.WEAPON_SPEAR)
	if _goal_stockpile == null:
		return false
	ai_state = GameEnums.AIState.FETCH_RESOURCES
	_movement_target = _goal_stockpile.global_position
	_movement_stop_distance = arrival_distance
	if global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		_goal_stockpile.withdraw_to(inventory, GameEnums.ItemType.WEAPON_SPEAR, 1)
		_goal_stockpile = null
	return true

func _closest_stockpile_with_item(item_type: GameEnums.ItemType) -> StockpileEntity:
	var best: StockpileEntity = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not (entity is StockpileEntity):
			continue
		if entity.inventory.get_total_amount(item_type) <= 0:
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

## --- Rekrut: steht am Uebungspfahl, blockiert fuer andere Aufgaben -------
## Der eigentliche Stat-Zuwachs passiert im TrainingGround-Autoload, nicht
## hier - der Entscheidungszyklus haelt den Rekruten nur von Arbeit/Kampf ab.

func _run_trainee_cycle() -> void:
	_movement_target = null
	ai_state = GameEnums.AIState.IDLE

## --- Bewegung & Tod -------------------------------------------------------

func _closest(candidates: Array) -> Node3D:
	var closest: Node3D = null
	var closest_dist := INF
	for c in candidates:
		var d: float = global_position.distance_to(c.global_position)
		if d < closest_dist:
			closest_dist = d
			closest = c
	return closest

func _move_toward(target: Vector3, stop_distance: float, delta: float) -> void:
	var to_target: Vector3 = target - global_position
	to_target.y = 0.0
	if to_target.length() > stop_distance:
		global_position += to_target.normalized() * stats.move_speed * delta

func _die() -> void:
	_release_assigned_siege_engine()
	if role == GameEnums.Role.CAPTAIN or home_role == GameEnums.Role.CAPTAIN:
		SiegeDirector.notify_captain_dead(faction)
	LootContainer.spawn_from(self)
	queue_free()
