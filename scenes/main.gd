extends Node3D

@onready var _test_npc: NPC = $TestNPC
@onready var _test_wall: Structure = $TestWallSegment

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
		print("[t] NPC: %s | Steine im Inventar: %d | Mauer-Integritaet: %.1f/%.1f" % [
			GameEnums.AIState.keys()[_test_npc.ai_state],
			_test_npc.inventory.get_total_amount(GameEnums.ItemType.STONE),
			_test_wall.current_integrity,
			_test_wall.max_integrity - _test_wall.permanent_wear,
		])
