extends Node3D

@onready var _test_npc: NPC = $TestNPC
@onready var _cautious_npc: NPC = $TestNPC_Cautious
@onready var _soldier_npc: NPC = $TestSoldier
@onready var _test_wall: Structure = $TestWallSegment
@onready var _test_stockpile: ResourceStockpile = $TestStockpile
@onready var _enemy_scout: PatrolDummy = $TestEnemyScout
@onready var _siege_engine: SiegeEngine = $TestSiegeEngine

var _log_timer: float = 0.0

func _ready() -> void:
	NetworkManager.host_game()
	print("=== Siege & Strategy Online - Dev Sandbox ===")
	print("Registrierte Entities: %d" % GameState.get_entity_count())
	for id in GameState.get_all_entity_ids():
		var entity: SiegeEntity = GameState.get_entity(id)
		print(" - [%d] %s (Fraktion: %s)" % [id, entity.name, GameEnums.Faction.keys()[entity.faction]])

func _process(delta: float) -> void:
	_log_timer -= delta
	if _log_timer <= 0.0:
		_log_timer = 1.0
		print("[t] Alarm=%s | MEDIUM(role=%s): %s | LOW(role=%s): %s | SOLDIER(role=%s): %s | Traeger-Steine: %d | Lager: %d" % [
			GameState.is_alarm_active(),
			GameEnums.Role.keys()[_test_npc.role], GameEnums.AIState.keys()[_test_npc.ai_state],
			GameEnums.Role.keys()[_cautious_npc.role], GameEnums.AIState.keys()[_cautious_npc.ai_state],
			GameEnums.Role.keys()[_soldier_npc.role], GameEnums.AIState.keys()[_soldier_npc.ai_state],
			_test_npc.inventory.get_total_amount(GameEnums.ItemType.STONE),
			_test_stockpile.inventory.get_total_amount(GameEnums.ItemType.STONE),
		])
		print("[wall] Mauer: %.1f/%.1f | Zustand: %s | Breach: %.1f | Verschleiss: %.1f | SiegeEngine: %s" % [
			_test_wall.current_integrity,
			_test_wall.max_integrity - _test_wall.permanent_wear,
			GameEnums.StructureState.keys()[_test_wall.structure_state],
			_test_wall.breach_countdown,
			_test_wall.permanent_wear,
			_get_siege_engine_status(),
		])
		var scout_alive := is_instance_valid(_enemy_scout) and not _enemy_scout.is_queued_for_deletion()
		var target = _soldier_npc.get("_combat_target")
		var target_name: String = target.name if target else "-"
		var target_hp: float = target.stats.current_health if target else -1.0
		print("[soldier] Scout am Leben: %s | Soldat-Ziel: %s (HP %.1f)" % [scout_alive, target_name, target_hp])

func _get_siege_engine_status() -> String:
	if _siege_engine.target_structure == null:
		return "KEIN ZIEL"
	return "ANGRIFF" if _siege_engine.is_attacking else "ANMARSCH"
