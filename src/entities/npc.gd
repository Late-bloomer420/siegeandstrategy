class_name NPC
extends SiegeEntity

## Agenten-Grundgeruest: Wahrnehmung -> Bewertung -> Handlung.
## Laeuft nur auf dem Server (autoritative Simulation). Bewegung ist hier
## direkte Punkt-zu-Punkt-Bewegung; Pfadfindung mit Gefahren-Gewichtung
## kommt erst in einem spaeteren Meilenstein.

@export var risk_tolerance: GameEnums.RiskTolerance = GameEnums.RiskTolerance.MEDIUM
@export var perception_radius: float = 50.0
@export var carry_capacity: int = 20
@export var gather_amount: int = 20
@export var repair_per_tick: float = 15.0
@export var decision_interval: float = 1.0
@export var arrival_distance: float = 0.5

@export var unit_class: GameEnums.UnitClass = GameEnums.UnitClass.INFANTRY
@export var vision_range: float = 15.0

var ai_state: GameEnums.AIState = GameEnums.AIState.IDLE

var _goal_structure: Structure = null
var _goal_stockpile: ResourceStockpile = null
var _decision_timer: float = 0.0

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		return
	if ai_state != GameEnums.AIState.CAUTIOUS:
		_move_toward_current_goal(delta)
	_decision_timer -= delta
	if _decision_timer <= 0.0:
		_decision_timer = decision_interval
		_run_decision_cycle()

func _run_decision_cycle() -> void:
	ai_state = GameEnums.AIState.PERCEIVING
	_scan_for_hostiles()
	var damaged := _perceive_damaged_structures()
	var stockpiles := _perceive_stockpiles()

	ai_state = GameEnums.AIState.EVALUATING
	if _is_too_dangerous_here():
		# Auftrag bleibt erhalten (nicht abgebrochen) - wird fortgesetzt,
		# sobald der Sektor wieder unter der eigenen Risikoschwelle liegt.
		ai_state = GameEnums.AIState.CAUTIOUS
		return
	_evaluate(damaged, stockpiles)

	ai_state = GameEnums.AIState.ACTING
	_try_perform_work_at_goal()

	if _goal_structure == null and _goal_stockpile == null:
		ai_state = GameEnums.AIState.IDLE

func _is_too_dangerous_here() -> bool:
	var normalized_danger := TacticalIntelHub.get_normalized_danger_near(global_position)
	var threshold: float = GameEnums.RISK_THRESHOLDS[risk_tolerance]
	return normalized_danger > threshold

func _perceive_damaged_structures() -> Array[Structure]:
	var result: Array[Structure] = []
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is Structure and _is_damaged(entity) and global_position.distance_to(entity.global_position) <= perception_radius:
			result.append(entity)
	return result

func _perceive_stockpiles() -> Array[ResourceStockpile]:
	var result: Array[ResourceStockpile] = []
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is ResourceStockpile and entity.inventory.get_total_amount(GameEnums.ItemType.STONE) > 0 and global_position.distance_to(entity.global_position) <= perception_radius:
			result.append(entity)
	return result

func _scan_for_hostiles() -> void:
	for id in GameState.get_all_entity_ids():
		var entity: Variant = GameState.get_entity(id)
		if entity == self or entity == null:
			continue
		if not ("unit_class" in entity):
			continue
		if not GameEnums.is_hostile(entity.faction, faction):
			continue
		if global_position.distance_to(entity.global_position) <= vision_range:
			TacticalIntelHub.report_sighting(entity, faction)

func _is_damaged(structure: Structure) -> bool:
	return structure.is_intact() and structure.current_integrity < structure.max_integrity - structure.permanent_wear

func _evaluate(damaged: Array[Structure], stockpiles: Array[ResourceStockpile]) -> void:
	# Laufenden Auftrag beibehalten, solange er noch sinnvoll ausfuehrbar ist.
	if _goal_structure and _is_damaged(_goal_structure) and inventory.get_total_amount(GameEnums.ItemType.STONE) > 0:
		return
	if _goal_stockpile and _goal_stockpile.inventory.get_total_amount(GameEnums.ItemType.STONE) > 0 and inventory.get_total_amount(GameEnums.ItemType.STONE) < carry_capacity:
		return

	_goal_structure = null
	_goal_stockpile = null

	if damaged.is_empty():
		return

	if inventory.get_total_amount(GameEnums.ItemType.STONE) > 0:
		_goal_structure = _closest(damaged)
	elif not stockpiles.is_empty():
		_goal_stockpile = _closest(stockpiles)

func _closest(candidates: Array) -> Node3D:
	var closest: Node3D = null
	var closest_dist := INF
	for c in candidates:
		var d: float = global_position.distance_to(c.global_position)
		if d < closest_dist:
			closest_dist = d
			closest = c
	return closest

func _move_toward_current_goal(delta: float) -> void:
	var target = _current_target_position()
	if target == null:
		return
	var to_target: Vector3 = target - global_position
	to_target.y = 0.0
	if to_target.length() > arrival_distance:
		global_position += to_target.normalized() * stats.move_speed * delta

func _current_target_position():
	if _goal_stockpile:
		return _goal_stockpile.global_position
	if _goal_structure:
		return _goal_structure.global_position
	return null

func _try_perform_work_at_goal() -> void:
	if _goal_stockpile and global_position.distance_to(_goal_stockpile.global_position) <= arrival_distance:
		_gather_from(_goal_stockpile)
	elif _goal_structure and global_position.distance_to(_goal_structure.global_position) <= arrival_distance:
		_repair(_goal_structure)

func _gather_from(stockpile: ResourceStockpile) -> void:
	var space: int = carry_capacity - inventory.get_total_amount(GameEnums.ItemType.STONE)
	if space <= 0:
		return
	var requested: int = min(gather_amount, space)
	var taken := stockpile.inventory.remove_item(GameEnums.ItemType.STONE, requested)
	inventory.add_item(GameEnums.ItemType.STONE, taken)

func _repair(structure: Structure) -> void:
	var available: int = inventory.get_total_amount(GameEnums.ItemType.STONE)
	if available <= 0:
		return
	var effective_max: float = structure.max_integrity - structure.permanent_wear
	var missing: float = effective_max - structure.current_integrity
	var consumed: int = int(min(float(available), min(repair_per_tick, missing)))
	if consumed <= 0:
		return
	inventory.remove_item(GameEnums.ItemType.STONE, consumed)
	structure.repair(consumed)
