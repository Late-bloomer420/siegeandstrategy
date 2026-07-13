extends Node3D

@onready var _test_npc: NPC = $TestNPC
@onready var _cautious_npc: NPC = $TestNPC_Cautious
@onready var _soldier_npc: NPC = $TestSoldier
@onready var _test_wall: Structure = $TestWallSegment
@onready var _test_stockpile: ResourceStockpile = $TestStockpile
@onready var _enemy_scout: PatrolDummy = $TestEnemyScout
@onready var _siege_engine: SiegeEngine = $TestSiegeEngine

var _log_timer: float = 0.0
var _is_client_harness: bool = false
var _move_command_sent: bool = false
var _loot_command_sent: bool = false
var _time_since_start: float = 0.0

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--client" in args:
		_is_client_harness = true
		NetworkManager.join_game("127.0.0.1")
		print("=== Siege & Strategy Online - Client-Harness ===")
	else:
		NetworkManager.host_game()
		print("=== Siege & Strategy Online - Dev Sandbox (Server) ===")
		print("Registrierte Entities: %d" % GameState.get_entity_count())
		for id in GameState.get_all_entity_ids():
			var entity: SiegeEntity = GameState.get_entity(id)
			print(" - [%d] %s (Fraktion: %s)" % [id, entity.name, GameEnums.Faction.keys()[entity.faction]])

func _process(delta: float) -> void:
	_time_since_start += delta

	if _is_client_harness:
		_process_client(delta)
	else:
		_process_server(delta)

func _process_client(_delta: float) -> void:
	# Command-Test: gleich nach Verbindungsaufbau schickt der Client einen
	# Bewegungsbefehl fuer den HIGH-Risk-Soldaten (ignoriert Cautious-Checks
	# weitgehend, daher ein sauberer Beleg fuer den Command-Pfad selbst statt
	# fuer die RiskTolerance-Interaktion) - reiner Intent, keine lokale
	# Zustandsaenderung. entity_id ist auf Client und Server gleich, da
	# main.tscn auf beiden Seiten identisch instanziert wird.
	if not _move_command_sent and _time_since_start >= 0.5 and NetworkManager.is_client():
		_move_command_sent = true
		var target := _soldier_npc.global_position + Vector3(-6, 0, 2)
		print("[client] Sende Move-Command fuer Soldat #%d -> %s" % [_soldier_npc.entity_id, target])
		CommandBridge.request_move(_soldier_npc.entity_id, target)

	# Loot-Test: sobald ein EntityProxy vom Typ "loot_container" beim Client
	# ankommt (der Soldat toetet vorher autonom den Scout, siehe soldier-
	# Verhalten), fordert der Client dessen Beute fuer den Soldaten an.
	if not _loot_command_sent and NetworkManager.is_client():
		var loot_id := _find_loot_proxy_id()
		if loot_id != -1:
			_loot_command_sent = true
			print("[client] Sende Loot-Command: Container #%d -> Soldat #%d" % [loot_id, _soldier_npc.entity_id])
			CommandBridge.request_loot(loot_id, _soldier_npc.entity_id)

	_log_timer -= _delta
	if _log_timer <= 0.0:
		_log_timer = 1.0
		var sector := TacticalIntelHub.sector_of(_enemy_scout.global_position)
		print("[client] Soldat-Pos(lokal)=%s | Mauer(lokal): %.1f/%.1f Zustand=%s | Scout-Sektor Danger(norm)=%.2f Status=%s" % [
			_soldier_npc.global_position,
			_test_wall.current_integrity,
			_test_wall.max_integrity - _test_wall.permanent_wear,
			GameEnums.StructureState.keys()[_test_wall.structure_state],
			TacticalIntelHub.get_normalized_danger(sector),
			GameEnums.IntelStatus.keys()[TacticalIntelHub.get_intel_status(sector)],
		])

func _process_server(delta: float) -> void:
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
		print("[net] Verbundene Peers: %d | Soldat-Pos(Server): %s | Soldat-Steine: %d | LootContainer aktiv: %d" % [
			multiplayer.get_peers().size(),
			_soldier_npc.global_position,
			_soldier_npc.inventory.get_total_amount(GameEnums.ItemType.STONE),
			_count_active_loot(),
		])

func _count_active_loot() -> int:
	var count := 0
	for id in GameState.get_all_entity_ids():
		if GameState.get_entity(id) is LootContainer:
			count += 1
	return count

func _find_loot_proxy_id() -> int:
	for id in GameState.get_all_entity_ids():
		var entity: Variant = GameState.get_entity(id)
		if entity is EntityProxy and entity.entity_type == "loot_container":
			return id
	return -1

func _get_siege_engine_status() -> String:
	if _siege_engine.target_structure == null:
		return "KEIN ZIEL"
	return "ANGRIFF" if _siege_engine.is_attacking else "ANMARSCH"
