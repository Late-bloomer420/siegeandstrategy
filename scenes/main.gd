extends Node3D

const GAME_UI_SCENE: PackedScene = preload("res://scenes/ui/game_ui.tscn")

@onready var _test_npc: NPC = $TestNPC
@onready var _cautious_npc: NPC = $TestNPC_Cautious
@onready var _soldier_npc: NPC = $TestSoldier
@onready var _test_wall: Structure = $TestWallSegment
@onready var _test_stockpile: ResourceStockpile = $TestStockpile
@onready var _enemy_scout: PatrolDummy = $TestEnemyScout
@onready var _siege_engine: SiegeEngine = $TestSiegeEngine
@onready var _far_enemy: PatrolDummy = $TestFarEnemy
@onready var _camera: Camera3D = $Camera3D

var _log_timer: float = 0.0
var _is_client_harness: bool = false
var _move_command_sent: bool = false
var _loot_command_sent: bool = false
var _pick_own_sent: bool = false
var _pick_loot_sent: bool = false
var _pick_enemy_early_sent: bool = false
var _pick_enemy_late_sent: bool = false
var _time_since_start: float = 0.0
var _scout_death_logged: bool = false
var _roster_requested: bool = false
var _trainee_assigned: bool = false
var _macro_recruit_sent: bool = false
var _retreat_sent: bool = false
var _late_roster_requested: bool = false
var _god_view_test_sent: bool = false
var _building_click_test_sent: bool = false
var _building_click_result_logged: bool = false
var _game_ui: CanvasLayer = null

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if "--client" in args:
		_is_client_harness = true
		NetworkManager.join_game("127.0.0.1")
		CommandBridge.entity_details_received.connect(_on_entity_details_received)
		CommandBridge.command_rejected.connect(_on_command_rejected)
		CommandBridge.guild_roster_received.connect(_on_guild_roster_received)
		print("=== Siege & Strategy Online - Client-Harness ===")
	else:
		NetworkManager.host_game()
		print("=== Siege & Strategy Online - Dev Sandbox (Server) ===")
		print("Registrierte Entities: %d" % GameState.get_entity_count())
		for id in GameState.get_all_entity_ids():
			var entity: SiegeEntity = GameState.get_entity(id)
			print(" - [%d] %s (Fraktion: %s)" % [id, entity.name, GameEnums.Faction.keys()[entity.faction]])

	# GameUI (Taktik-Tisch, Taste T) gehoert zu JEDER lokal laufenden Instanz
	# mit einer Kamera davor - ob ein normaler Editor-Playtest (Host) oder ein
	# automatisierter --client-Testlauf. Vorher stand das nur im --client-
	# Zweig, wodurch ein normaler Editor-Play (ohne dieses CLI-Flag) nie ein
	# GameUI bekam und Taste T dort wirkungslos war - das war der eigentliche
	# Bug, nicht Input-Map oder mouse_filter.
	_game_ui = GAME_UI_SCENE.instantiate()
	add_child(_game_ui)
	_game_ui.setup(_camera)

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

	# Burg-Register-Tests: Roster abfragen, einen Bewohner dauerhaft zum
	# Uebungspfahl abkommandieren, eine Panik-Rekrutierung ausloesen und
	# einen Rueckzugsbefehl senden - alle vier gehen ueber CommandBridge,
	# keine lokale Zustandsaenderung.
	if not _roster_requested and _time_since_start >= 0.6:
		_roster_requested = true
		print("[client] Fordere Gilden-Roster an.")
		CommandBridge.request_guild_roster()

	if not _trainee_assigned and _time_since_start >= 1.0:
		_trainee_assigned = true
		print("[client] Weise NPC #%d dauerhaft der Rolle TRAINEE zu." % _cautious_npc.entity_id)
		CommandBridge.request_assign_role(_cautious_npc.entity_id, GameEnums.Role.TRAINEE)

	if not _macro_recruit_sent and _time_since_start >= 1.5:
		_macro_recruit_sent = true
		print("[client] Panik-Rekrutierung: 1x BUILDER -> SOLDIER (transient).")
		CommandBridge.request_macro_recruit(GameEnums.Role.SOLDIER, 1)

	if not _god_view_test_sent and _time_since_start >= 2.3:
		_god_view_test_sent = true
		print("[client] Simuliere Taste T (God-View-Toggle) via Input.parse_input_event.")
		var key_event := InputEventKey.new()
		key_event.keycode = KEY_T
		key_event.pressed = true
		Input.parse_input_event(key_event)
		# Register darf NICHT automatisch mitkommen - nur die Kamera wechselt.
		print("[client] Register nach T-Druck offen? %s (erwartet: false)" % _game_ui.get("_is_register_open"))

	# Gebaeude-Klick-Test: erst NACH dem T-Druck (God-View muss aktiv sein,
	# da _try_pick_building nur dann reagiert), simuliert ein Linksklick auf
	# die eigene Mauer und erwartet, dass sich das Register genau dadurch
	# oeffnet - nicht durch T selbst.
	if not _building_click_test_sent and _time_since_start >= 2.6:
		_building_click_test_sent = true
		var screen_pos := _camera.unproject_position(_test_wall.global_position)
		print("[client] Simuliere Linksklick auf eigene Mauer bei Screen-Pos %s." % screen_pos)
		var click_event := InputEventMouseButton.new()
		click_event.button_index = MOUSE_BUTTON_LEFT
		click_event.pressed = true
		click_event.position = screen_pos
		Input.parse_input_event(click_event)

	if _building_click_test_sent and not _building_click_result_logged and _time_since_start >= 2.8:
		_building_click_result_logged = true
		print("[client] Register nach Mauer-Klick offen? %s (erwartet: true)" % _game_ui.get("_is_register_open"))

	if not _retreat_sent and _time_since_start >= 2.0:
		_retreat_sent = true
		print("[client] Sende Rueckzugsbefehl zum Bergfried.")
		CommandBridge.request_retreat_to_keep()

	if not _late_roster_requested and _time_since_start >= 65.0:
		_late_roster_requested = true
		print("[client] Fordere Roster erneut an (erwartet TRAINEE-Staerkezuwachs).")
		CommandBridge.request_guild_roster()

	# Loot-Test: sobald ein EntityProxy vom Typ "loot_container" beim Client
	# ankommt (der Soldat toetet vorher autonom den Scout, siehe soldier-
	# Verhalten), fordert der Client dessen Beute fuer den Soldaten an.
	if not _loot_command_sent and NetworkManager.is_client():
		var loot_id := _find_loot_proxy_id()
		if loot_id != -1:
			_loot_command_sent = true
			print("[client] Sende Loot-Command: Container #%d -> Soldat #%d" % [loot_id, _soldier_npc.entity_id])
			CommandBridge.request_loot(loot_id, _soldier_npc.entity_id)

	# WorldPicker-Test 1: eigene Einheit anklicken - Fraktionsrecht sollte
	# das sofort erlauben, unabhaengig vom Intel-Status.
	if not _pick_own_sent and _time_since_start >= 0.3:
		_pick_own_sent = true
		_pick_and_request("eigener Soldat", _soldier_npc.global_position)

	# WorldPicker-Test 2: neutralen Loot-Container anklicken, sobald er als
	# Proxy existiert - neutrale Objekte sind immer einsehbar.
	if not _pick_loot_sent:
		var loot_id := _find_loot_proxy_id()
		if loot_id != -1:
			_pick_loot_sent = true
			var loot_entity: Variant = GameState.get_entity(loot_id)
			_pick_and_request("Loot-Container", loot_entity.global_position)

	# Fog-of-War-Test: TestFarEnemy steht weit ausserhalb jeder Sicht-/
	# Wahrnehmungsreichweite und wird nie gesichtet - direkter entity_id-
	# Request (kein Picker-Umweg, da es hier um die Server-Sichtbarkeits-
	# pruefung geht, nicht um die Bildschirm-Projektionsmathematik). Erwartet
	# Ablehnung ueber das gesamte Testfenster.
	if not _pick_enemy_early_sent and _time_since_start >= 0.3:
		_pick_enemy_early_sent = true
		print("[client] Fordere Details fuer nie gesichteten Feind #%d an (erwartet Ablehnung)" % _far_enemy.entity_id)
		CommandBridge.request_entity_details(_far_enemy.entity_id)

	# WorldPicker-Test 3: feindliche SiegeEngine anklicken, sobald sie durch
	# normale NPC-Wahrnehmung laengst aktiv gesichtet wurde - erwartet Erfolg.
	if not _pick_enemy_late_sent and _time_since_start >= 3.0:
		_pick_enemy_late_sent = true
		_pick_and_request("SiegeEngine (gesichtet, erwartet Erfolg)", _siege_engine.global_position)

	_log_timer -= _delta
	if _log_timer <= 0.0:
		_log_timer = 1.0
		# Der Scout kann inzwischen server-seitig gestorben und per Despawn-Sync
		# (SiegeEntity._exit_tree -> NetworkSpawner.broadcast_despawn) auch hier
		# entfernt worden sein - jede gecachte Referenz auf eine vorab
		# platzierte Entity muss das jetzt grundsaetzlich abfangen.
		if not is_instance_valid(_enemy_scout):
			_log_scout_dead_once()
			return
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

## Projiziert world_position auf den Bildschirm, pickt an genau dieser Stelle
## per WorldPicker zurueck (echter Raycast, kein Abkuerzen ueber entity_id)
## und fordert bei Erfolg Detaildaten an - so wird die tatsaechliche
## Picking-Mathematik getestet, nicht nur die Command-Bridge.
func _pick_and_request(label: String, world_position: Vector3) -> void:
	var screen_pos := _camera.unproject_position(world_position)
	var picked_id := WorldPicker.pick_network_id(_camera, screen_pos)
	if picked_id == -1:
		print("[picker] %s: kein Treffer bei Screen-Pos %s" % [label, screen_pos])
		return
	print("[picker] %s: getroffen -> Entity #%d, fordere Details an" % [label, picked_id])
	CommandBridge.request_entity_details(picked_id)

func _log_scout_dead_once() -> void:
	if _scout_death_logged:
		return
	_scout_death_logged = true
	print("[client] Scout wurde despawnt (server-seitig gestorben) - Despawn-Sync bestaetigt.")

func _on_entity_details_received(network_id: int, details: Dictionary) -> void:
	print("[details] Entity #%d: %s" % [network_id, details])

func _on_command_rejected(peer_id: int, reason: String) -> void:
	print("[rejected] Peer %d: %s" % [peer_id, reason])

func _on_guild_roster_received(roster: Array) -> void:
	print("[roster] %d Bewohner:" % roster.size())
	for entry in roster:
		print("  #%d %s | HP=%.0f Staerke=%.1f Rolle=%s(home=%s) Risk=%s Status=%s" % [
			entry["entity_id"], entry["name"],
			entry["current_health"], entry["strength"],
			GameEnums.Role.keys()[entry["role"]], GameEnums.Role.keys()[entry["home_role"]],
			GameEnums.RiskTolerance.keys()[entry["risk_tolerance"]],
			GameEnums.AIState.keys()[entry["ai_state"]],
		])

func _find_loot_proxy_id() -> int:
	for id in GameState.get_all_entity_ids():
		var entity: Variant = GameState.get_entity(id)
		if entity is EntityProxy and entity.entity_type == "loot_container":
			return id
	return -1

func _get_siege_engine_status() -> String:
	if not is_instance_valid(_siege_engine):
		return "ENTFERNT"
	if _siege_engine.target_structure == null:
		return "KEIN ZIEL"
	return "ANGRIFF" if _siege_engine.is_attacking else "ANMARSCH"
