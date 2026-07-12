class_name SiegeEngine
extends SiegeEntity

## Belagerungs-KI: priorisiert angeschlagene Mauern, bewegt sich in Reichweite
## und erzeugt beim Einschlag sofort Intel-Druck fuer die Verteidiger.

@export var unit_class: GameEnums.UnitClass = GameEnums.UnitClass.SIEGE_WEAPON
@export var siege_damage: float = 80.0
@export var target_scan_interval: float = 0.5
@export var attack_cooldown: float = 5.0
@export var wear_per_attack: float = 2.0
@export var arrival_distance: float = 0.2
@export var defender_faction: GameEnums.Faction = GameEnums.Faction.DEFENDER

var target_structure: Structure = null
var is_attacking: bool = false

var _scan_timer: float = 0.0
var _attack_timer: float = 0.0

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		_interpolate_network_position(delta)
		return
	_scan_timer -= delta
	_attack_timer -= delta
	if _scan_timer <= 0.0 or not _is_valid_target(target_structure):
		_scan_timer = target_scan_interval
		target_structure = _find_best_target()
	if target_structure == null:
		is_attacking = false
		return
	_move_or_attack(delta)

func _find_best_target() -> Structure:
	var best: Structure = null
	var best_score := -INF
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if not _is_valid_target(entity):
			continue
		var distance: float = global_position.distance_to(entity.global_position)
		var critical_bonus: float = (1.0 - entity.integrity_ratio()) * 50.0
		var score: float = critical_bonus - distance
		if score > best_score:
			best_score = score
			best = entity
	return best

func _is_valid_target(entity: Variant) -> bool:
	if not (entity is Structure):
		return false
	if entity.is_passable_for_attackers():
		return false
	return entity.faction != faction

func _move_or_attack(delta: float) -> void:
	var to_target: Vector3 = target_structure.global_position - global_position
	to_target.y = 0.0
	var attack_distance: float = stats.attack_range + arrival_distance
	if to_target.length() > attack_distance:
		is_attacking = false
		global_position += to_target.normalized() * stats.move_speed * delta
		return
	is_attacking = true
	if _attack_timer <= 0.0:
		_attack_timer = attack_cooldown
		target_structure.damage_integrity(siege_damage)
		target_structure.register_destructive_event(wear_per_attack)
		TacticalIntelHub.report_structure_under_attack(target_structure, self, defender_faction)
