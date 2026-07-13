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
var _combat_target: Variant = null
var _decision_timer: float = 0.0
var _harvest_timer: float = 0.0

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
	if ai_state != GameEnums.AIState.CAUTIOUS and _movement_target != null:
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
	_combat_target = null
	_movement_target = null
	_harvest_timer = 0.0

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
	if _is_too_dangerous_here():
		# Auftrag bleibt erhalten (nicht abgebrochen) - wird fortgesetzt,
		# sobald der Sektor wieder unter der eigenen Risikoschwelle liegt.
		ai_state = GameEnums.AIState.CAUTIOUS
		return

	if _has_player_order:
		_run_player_order_cycle()
		return

	match role:
		GameEnums.Role.SOLDIER:
			_run_soldier_cycle()
		GameEnums.Role.SCOUT:
			_run_scout_cycle()
		GameEnums.Role.TRAINEE:
			_run_trainee_cycle()
		GameEnums.Role.GATHERER, GameEnums.Role.PEASANT:
			_run_harvester_cycle()
		_:
			_run_builder_cycle()

## Bewohner sind keine statischen Einheiten: bei Burgalarm greifen sie zum
## Schwert (SOLDIER), im Frieden kehren sie zu ihrer eigentlichen Rolle zurueck.
func _consider_role_switch() -> void:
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
	for item_type in [GameEnums.ItemType.STONE, GameEnums.ItemType.WOOD]:
		var amount := inventory.get_total_amount(item_type)
		if amount > 0:
			stockpile.deposit_from(inventory, item_type, amount)
	if _carried_resource_total() <= 0:
		_goal_stockpile = null
		_movement_target = null

func _carried_resource_total() -> int:
	return inventory.get_total_amount(GameEnums.ItemType.STONE) + inventory.get_total_amount(GameEnums.ItemType.WOOD)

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

## --- Baumeister: Ressourcen holen & reparieren ---------------------------

func _run_builder_cycle() -> void:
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
	return stockpile.inventory.get_total_amount(GameEnums.ItemType.STONE) > 0 or stockpile.inventory.get_total_amount(GameEnums.ItemType.WOOD) > 0

func _has_repair_materials() -> bool:
	return _repair_resource_type(inventory) != -1

func _repair_resource_type(source_inventory: Inventory) -> int:
	if source_inventory.get_total_amount(GameEnums.ItemType.STONE) >= repair_stone_cost:
		return GameEnums.ItemType.STONE
	if source_inventory.get_total_amount(GameEnums.ItemType.WOOD) >= repair_stone_cost:
		return GameEnums.ItemType.WOOD
	return -1

func _fetch_repair_materials(stockpile: StockpileEntity) -> void:
	# FETCH_RESOURCES: Builder nimmt die Kosten vorab physisch aus dem Lager.
	var resource_type := _repair_resource_type(stockpile.inventory)
	if resource_type == -1:
		return
	var missing: int = max(0, repair_stone_cost - inventory.get_total_amount(resource_type))
	if missing > 0:
		stockpile.withdraw_to(inventory, resource_type, missing)
	if _has_repair_materials():
		_goal_stockpile = null
		_movement_target = null

func _repair(structure: Structure) -> void:
	var resource_type := _repair_resource_type(inventory)
	if resource_type == -1:
		_goal_stockpile = _closest_stockpile()
		_goal_structure = structure if _is_damaged(structure) else null
		ai_state = GameEnums.AIState.FETCH_RESOURCES
		return
	var effective_max: float = structure.max_integrity - structure.permanent_wear
	var missing: float = effective_max - structure.current_integrity
	var consumed: int = int(min(float(repair_stone_cost), min(repair_per_tick, missing)))
	if consumed <= 0:
		return
	inventory.remove_item(resource_type, consumed)
	structure.repair(consumed)

## --- Soldat: Feinde in Reichweite abwehren -------------------------------

func _run_soldier_cycle() -> void:
	if not (_combat_target and _is_valid_combat_target(_combat_target)):
		_combat_target = _find_nearest_hostile()

	if _combat_target == null:
		_movement_target = null
		ai_state = GameEnums.AIState.IDLE
		return

	ai_state = GameEnums.AIState.ACTING
	_movement_target = _combat_target.global_position
	_movement_stop_distance = stats.attack_range
	if global_position.distance_to(_combat_target.global_position) <= stats.attack_range:
		_combat_target.stats.take_damage(stats.attack_power)

func _find_nearest_hostile() -> Variant:
	var best: Variant = null
	var best_dist := INF
	for id in GameState.get_all_entity_ids():
		var entity: Variant = GameState.get_entity(id)
		if not _is_valid_combat_target(entity):
			continue
		var d: float = global_position.distance_to(entity.global_position)
		if d <= perception_radius and d < best_dist:
			best_dist = d
			best = entity
	return best

func _is_valid_combat_target(entity: Variant) -> bool:
	if entity == null or entity == self:
		return false
	if not ("stats" in entity and "unit_class" in entity):
		return false
	if not GameEnums.is_hostile(entity.faction, faction):
		return false
	return entity.stats.is_alive()

## --- Kundschafter: keine Arbeit, nur erweiterte Wahrnehmung --------------

func _run_scout_cycle() -> void:
	_movement_target = null
	ai_state = GameEnums.AIState.IDLE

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
	LootContainer.spawn_from(self)
	queue_free()
