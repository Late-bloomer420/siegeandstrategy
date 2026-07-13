class_name SiegeEngine
extends SiegeEntity

## Serverautoritative Belagerungswaffe mit eigener Stein-Munition.
## Katapulte sind mobile Flaechenschadens-Waffen, Trebuchets stationaere
## Praezisions-Artillerie gegen Strukturen.

@export var unit_class: GameEnums.UnitClass = GameEnums.UnitClass.SIEGE_WEAPON
@export var engine_type: GameEnums.SiegeEngineType = GameEnums.SiegeEngineType.CATAPULT
@export var can_move: bool = true
@export var max_range: float = 22.0
@export var siege_damage: float = 80.0
@export var unit_damage: float = 35.0
@export var aoe_radius: float = 3.5
@export var inaccuracy_radius: float = 2.5
@export var projectile_speed: float = 18.0
@export var ammo_capacity: int = 6
@export var starting_ammo: int = 3
@export var current_crew: int = 0
@export var max_crew: int = 4
@export var target_scan_interval: float = 0.5
@export var attack_cooldown: float = 5.0
@export var wear_per_attack: float = 2.0
@export var arrival_distance: float = 0.2
@export var defender_faction: GameEnums.Faction = GameEnums.Faction.DEFENDER

var target_structure: Structure = null
var is_attacking: bool = false

var _scan_timer: float = 0.0
var _attack_timer: float = 0.0
var _pending_impacts: Array[Dictionary] = []
var _crew_members: Array[NPC] = []

func _ready() -> void:
	_apply_engine_profile()
	inventory.max_slots = 1
	super._ready()
	if NetworkManager.is_server() and uses_ammo() and starting_ammo > 0:
		inventory.add_item(GameEnums.ItemType.STONE, min(starting_ammo, ammo_capacity))

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		_interpolate_network_position(delta)
		return
	if not stats.is_alive():
		_release_crew()
		LootContainer.spawn_from(self)
		queue_free()
		return
	_prune_crew()
	_process_pending_impacts(delta)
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
		if not can_move and distance > max_range:
			continue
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
	var attack_distance: float = max_range + arrival_distance
	if to_target.length() > attack_distance:
		is_attacking = false
		if can_move:
			global_position += to_target.normalized() * stats.move_speed * delta
		return
	is_attacking = true
	if _attack_timer <= 0.0 and _can_attack():
		_attack_timer = attack_cooldown
		if engine_type == GameEnums.SiegeEngineType.BATTERING_RAM:
			_ram_attack(target_structure)
		else:
			_fire_at(target_structure)
		TacticalIntelHub.report_structure_under_attack(target_structure, self, defender_faction)

func _apply_engine_profile() -> void:
	match engine_type:
		GameEnums.SiegeEngineType.TREBUCHET:
			can_move = false
			max_range = 42.0
			siege_damage = 150.0
			unit_damage = 45.0
			aoe_radius = 2.5
			inaccuracy_radius = 0.4
			projectile_speed = 24.0
			attack_cooldown = 8.0
			wear_per_attack = 5.0
		GameEnums.SiegeEngineType.BATTERING_RAM:
			can_move = current_crew > 0
			max_range = 1.8
			siege_damage = 140.0
			unit_damage = 0.0
			aoe_radius = 0.0
			inaccuracy_radius = 0.0
			projectile_speed = 0.0
			ammo_capacity = 0
			starting_ammo = 0
			attack_cooldown = 3.0
			wear_per_attack = 4.0
		_:
			can_move = true
			max_range = 22.0
			siege_damage = 80.0
			unit_damage = 35.0
			aoe_radius = 4.0
			inaccuracy_radius = 2.5
			projectile_speed = 18.0
			attack_cooldown = 5.0
			wear_per_attack = 2.0
	stats.attack_range = max_range

func current_ammo() -> int:
	return inventory.get_total_amount(GameEnums.ItemType.STONE)

func uses_ammo() -> bool:
	return engine_type != GameEnums.SiegeEngineType.BATTERING_RAM

func needs_ammo() -> bool:
	if not uses_ammo():
		return false
	return current_ammo() < ammo_capacity

func has_open_crew_slot() -> bool:
	return engine_type == GameEnums.SiegeEngineType.BATTERING_RAM and current_crew < max_crew

func assign_crew_member(npc: NPC) -> bool:
	if not NetworkManager.is_server() or not has_open_crew_slot() or npc == null:
		return false
	if _crew_members.has(npc):
		return true
	_crew_members.append(npc)
	current_crew = _crew_members.size()
	can_move = current_crew > 0
	return true

func release_crew_member(npc: NPC) -> void:
	var index := _crew_members.find(npc)
	if index == -1:
		return
	_crew_members.remove_at(index)
	current_crew = _crew_members.size()
	can_move = current_crew > 0

func get_crew_slot(npc: NPC) -> int:
	return max(0, _crew_members.find(npc))

func receive_ammo(source_inventory: Inventory, requested_amount: int) -> int:
	if not NetworkManager.is_server() or requested_amount <= 0:
		return 0
	var missing: int = max(0, ammo_capacity - current_ammo())
	if missing <= 0:
		return 0
	var removed := source_inventory.remove_item(GameEnums.ItemType.STONE, min(requested_amount, missing))
	if removed <= 0:
		return 0
	var accepted := inventory.add_item(GameEnums.ItemType.STONE, removed)
	if accepted < removed:
		source_inventory.add_item(GameEnums.ItemType.STONE, removed - accepted)
	return accepted

func _fire_at(target: Structure) -> void:
	if inventory.remove_item(GameEnums.ItemType.STONE, 1) <= 0:
		return
	var impact_position := target.global_position + _impact_scatter()
	var distance: float = global_position.distance_to(impact_position)
	_pending_impacts.append({
		"time": maxf(0.1, distance / maxf(1.0, projectile_speed)),
		"position": impact_position,
	})

func _can_attack() -> bool:
	if engine_type == GameEnums.SiegeEngineType.BATTERING_RAM:
		return current_crew > 0
	return current_ammo() > 0

func _ram_attack(target: Structure) -> void:
	target.damage_integrity(siege_damage)
	target.register_destructive_event(wear_per_attack)

func _impact_scatter() -> Vector3:
	if inaccuracy_radius <= 0.0:
		return Vector3.ZERO
	var angle := randf() * TAU
	var radius := sqrt(randf()) * inaccuracy_radius
	return Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)

func _process_pending_impacts(delta: float) -> void:
	for i in range(_pending_impacts.size() - 1, -1, -1):
		var impact := _pending_impacts[i]
		impact["time"] = float(impact["time"]) - delta
		_pending_impacts[i] = impact
		if impact["time"] <= 0.0:
			_apply_impact(impact["position"])
			_pending_impacts.remove_at(i)

func _apply_impact(impact_position: Vector3) -> void:
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity == null or entity == self:
			continue
		if entity.global_position.distance_to(impact_position) > aoe_radius:
			continue
		if entity is Structure:
			entity.damage_integrity(siege_damage)
			entity.register_destructive_event(wear_per_attack)
		elif "stats" in entity and "unit_class" in entity:
			entity.stats.take_damage(unit_damage, stats, entity.unit_class)

func _prune_crew() -> void:
	for i in range(_crew_members.size() - 1, -1, -1):
		var member := _crew_members[i]
		if member == null or not is_instance_valid(member) or not member.stats.is_alive():
			_crew_members.remove_at(i)
	current_crew = _crew_members.size()
	can_move = engine_type != GameEnums.SiegeEngineType.BATTERING_RAM or current_crew > 0

func _release_crew() -> void:
	for member in _crew_members:
		if member and is_instance_valid(member):
			member.release_siege_engine_assignment(self)
	_crew_members.clear()
	current_crew = 0
	can_move = false

func apply_network_snapshot(fields: Dictionary) -> void:
	super.apply_network_snapshot(fields)
	if fields.has("engine_type"):
		engine_type = fields["engine_type"]
	if fields.has("current_crew"):
		current_crew = fields["current_crew"]
	if fields.has("max_crew"):
		max_crew = fields["max_crew"]
