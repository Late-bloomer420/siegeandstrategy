extends Node3D

@onready var _test_npc: NPC = $TestNPC
@onready var _cautious_npc: NPC = $TestNPC_Cautious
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
		print("[t] MEDIUM-NPC: %s | LOW-NPC: %s | Traeger-Steine: %d | Lager-Steine: %d | Mauer: %.1f/%.1f | Zustand: %s | Breach: %.1f | Verschleiss: %.1f | SiegeEngine: %s" % [
			GameEnums.AIState.keys()[_test_npc.ai_state],
			GameEnums.AIState.keys()[_cautious_npc.ai_state],
			_test_npc.inventory.get_total_amount(GameEnums.ItemType.STONE),
			_test_stockpile.inventory.get_total_amount(GameEnums.ItemType.STONE),
			_test_wall.current_integrity,
			_test_wall.max_integrity - _test_wall.permanent_wear,
			GameEnums.StructureState.keys()[_test_wall.structure_state],
			_test_wall.breach_countdown,
			_test_wall.permanent_wear,
			_get_siege_engine_status(),
		])
		var sector := TacticalIntelHub.sector_of(_enemy_scout.global_position)
		var status: String = GameEnums.IntelStatus.keys()[TacticalIntelHub.get_intel_status(sector)]
		var danger: float = TacticalIntelHub.get_normalized_danger(sector)
		print("[intel] Scout-Sektor %s: Status=%s Danger(norm)=%.2f | LOW-NPC Danger(near)=%.2f" % [
			sector, status, danger,
			TacticalIntelHub.get_normalized_danger_near(_cautious_npc.global_position),
		])

func _get_siege_engine_status() -> String:
	if _siege_engine.target_structure == null:
		return "KEIN ZIEL"
	return "ANGRIFF" if _siege_engine.is_attacking else "ANMARSCH"
