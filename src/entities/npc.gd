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
@export var gather_amount: int = 20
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
var _goal_stockpile: ResourceStockpile = null
var _combat_target: Variant = null
var _decision_timer: float = 0.0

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
	_combat_target = null
	_movement_target = null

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

## --- Baumeister: sammeln & reparieren -----------------------------------

func _run_builder_cycle() -> void:
	ai_state = GameEnums.AIState.ACTING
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

func _perceive_stockpiles() -> Array[ResourceStockpile]:
	var result: Array[ResourceStockpile] = []
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is ResourceStockpile and entity.inventory.get_total_amount(GameEnums.ItemType.STONE) > 0 and global_position.distance_to(entity.global_position) <= perception_radius:
			result.append(entity)
	return result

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

func _current_work_target_position():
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
