extends Node

signal phase_changed(new_phase: int, time_remaining: float)
signal game_over(winning_team: GameEnums.Faction)

enum SiegePhase {
	PHASE_PREPARATION,
	PHASE_ASSAULT,
	PHASE_RETREAT,
}

const DEFAULT_SPAWN_POINTS: Array[Vector3] = [
	Vector3(-28.0, 0.0, -18.0),
	Vector3(0.0, 0.0, -30.0),
	Vector3(28.0, 0.0, -18.0),
	Vector3(-30.0, 0.0, 18.0),
	Vector3(30.0, 0.0, 18.0),
]

@export var preparation_seconds: float = 180.0
@export var assault_seconds: float = 240.0
@export var retreat_seconds: float = 30.0
@export var wave_spawn_interval: float = 20.0
@export var base_wave_size: int = 3
@export var wave_size_growth: int = 1
@export var retreat_despawn_delay: float = 5.0

var current_phase: SiegePhase = SiegePhase.PHASE_PREPARATION
var wave_number: int = 0
var is_game_over: bool = false

var _phase_time_remaining: float = 0.0
var _spawn_timer: float = 0.0
var _retreat_timer: float = 0.0
var _spawn_points: Array[Vector3] = DEFAULT_SPAWN_POINTS.duplicate()

func _ready() -> void:
	if not NetworkManager.is_server():
		set_process(false)
		return
	_enter_phase(SiegePhase.PHASE_PREPARATION)

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		return
	if is_game_over:
		return

	_phase_time_remaining -= delta
	match current_phase:
		SiegePhase.PHASE_PREPARATION:
			_run_preparation()
		SiegePhase.PHASE_ASSAULT:
			_run_assault(delta)
		SiegePhase.PHASE_RETREAT:
			_run_retreat(delta)

	if _phase_time_remaining <= 0.0:
		_advance_phase()

func get_time_remaining() -> float:
	return maxf(_phase_time_remaining, 0.0)

func get_phase_name() -> String:
	return SiegePhase.keys()[current_phase]

func spawn_wave(new_wave_number: int) -> void:
	if not NetworkManager.is_server() or is_game_over:
		return
	var spawn_count: int = base_wave_size + maxi(0, new_wave_number - 1) * wave_size_growth
	var health_bonus: float = float(new_wave_number - 1) * 10.0
	var strength_bonus: float = float(new_wave_number - 1) * 1.5
	for i in range(spawn_count):
		var spawn_position := _spawn_points[i % _spawn_points.size()]
		spawn_position += Vector3(float(i / _spawn_points.size()) * 1.5, 0.0, float(i % 3) * 1.5)
		var stats := CombatStats.new()
		stats.max_health = 100.0 + health_bonus
		stats.current_health = stats.max_health
		stats.attack_power = 10.0 + strength_bonus
		stats.strength = 10.0 + strength_bonus
		var attacker := NetworkSpawner.spawn_entity("npc", spawn_position, {
			"faction": GameEnums.Faction.ATTACKER,
			"home_role": GameEnums.Role.SOLDIER,
			"role": GameEnums.Role.SOLDIER,
			"stats": stats,
			"risk_tolerance": GameEnums.RiskTolerance.HIGH,
		})
		if attacker:
			attacker.name = "Wave%d_Attacker%d" % [new_wave_number, i + 1]

func _enter_phase(next_phase: SiegePhase) -> void:
	if is_game_over:
		return
	current_phase = next_phase
	match current_phase:
		SiegePhase.PHASE_PREPARATION:
			_phase_time_remaining = preparation_seconds
			TacticalIntelHub.clear_all_intel()
			_run_preparation()
		SiegePhase.PHASE_ASSAULT:
			_phase_time_remaining = assault_seconds
			wave_number += 1
			_spawn_timer = wave_spawn_interval
			spawn_wave(wave_number)
		SiegePhase.PHASE_RETREAT:
			_phase_time_remaining = retreat_seconds
			_retreat_timer = retreat_despawn_delay
	phase_changed.emit(current_phase, get_time_remaining())

func _advance_phase() -> void:
	if is_game_over:
		return
	match current_phase:
		SiegePhase.PHASE_PREPARATION:
			_enter_phase(SiegePhase.PHASE_ASSAULT)
		SiegePhase.PHASE_ASSAULT:
			_enter_phase(SiegePhase.PHASE_RETREAT)
		SiegePhase.PHASE_RETREAT:
			_enter_phase(SiegePhase.PHASE_PREPARATION)

func _run_preparation() -> void:
	if is_game_over:
		return
	_despawn_attackers()
	_restore_defender_home_roles()

func _run_assault(delta: float) -> void:
	if is_game_over:
		return
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = wave_spawn_interval
		spawn_wave(wave_number)

func _run_retreat(delta: float) -> void:
	if is_game_over:
		return
	_retreat_timer -= delta
	if _retreat_timer <= 0.0:
		_despawn_attackers()
		TacticalIntelHub.clear_all_intel()
		_retreat_timer = INF

func _despawn_attackers() -> void:
	for entity_id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(entity_id)
		if entity and entity.faction == GameEnums.Faction.ATTACKER:
			NetworkSpawner.despawn_networked(entity)

func _restore_defender_home_roles() -> void:
	GameState.clear_alarm()
	for entity_id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(entity_id)
		if entity is NPC and entity.faction == GameEnums.Faction.DEFENDER:
			entity.set_role(entity.home_role)

func notify_captain_dead(losing_team: GameEnums.Faction) -> void:
	if not NetworkManager.is_server() or is_game_over:
		return
	is_game_over = true
	var winning_team := GameEnums.Faction.DEFENDER
	if losing_team == GameEnums.Faction.DEFENDER:
		winning_team = GameEnums.Faction.ATTACKER
	elif losing_team == GameEnums.Faction.ATTACKER:
		winning_team = GameEnums.Faction.DEFENDER
	else:
		winning_team = GameEnums.Faction.NEUTRAL
	game_over.emit(winning_team)
