extends Node

## Command-Pattern ueber RPC: Clients senden Intents, nie Zustandsaenderungen
## direkt. Der Server validiert (Fraktionsrecht, Zielexistenz) und fuehrt erst
## dann aus - "Server is Truth".

const LOOT_PICKUP_RANGE: float = 2.0

const MACRO_RECRUIT_MAX_COUNT: int = 20

signal command_rejected(peer_id: int, reason: String)
signal command_accepted(peer_id: int, network_id: int)
signal entity_details_received(network_id: int, details: Dictionary)
signal guild_roster_received(roster: Array)

## Vom Client aufzurufen, um einen Bewegungsbefehl fuer einen NPC anzufordern.
func request_move(network_id: int, target_position: Vector3) -> void:
	submit_move_command.rpc_id(1, network_id, target_position)

@rpc("any_peer", "call_remote", "reliable")
func submit_move_command(network_id: int, target_position: Vector3) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var entity := GameState.get_entity(network_id)
	if entity == null or not (entity is NPC):
		_reject(peer_id, "Ziel-Entity %d existiert nicht oder ist kein NPC." % network_id)
		return
	if not PlayerManager.can_control(peer_id, entity.faction):
		_reject(peer_id, "Peer %d hat kein Kommandorecht ueber Fraktion %s." % [peer_id, entity.faction])
		return
	entity.issue_move_order(target_position)
	command_accepted.emit(peer_id, network_id)

## Vom Client aufzurufen: collector_network_id (einer der eigenen NPCs) soll
## container_network_id (ein LootContainer) pluendern.
func request_loot(container_network_id: int, collector_network_id: int) -> void:
	submit_loot_command.rpc_id(1, container_network_id, collector_network_id)

@rpc("any_peer", "call_remote", "reliable")
func submit_loot_command(container_network_id: int, collector_network_id: int) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var container := GameState.get_entity(container_network_id)
	if container == null or not (container is LootContainer):
		_reject(peer_id, "Loot-Container %d existiert nicht." % container_network_id)
		return
	if container.is_empty():
		_reject(peer_id, "Loot-Container %d ist bereits leer." % container_network_id)
		return
	var collector := GameState.get_entity(collector_network_id)
	if collector == null or not (collector is NPC):
		_reject(peer_id, "Sammel-NPC %d existiert nicht." % collector_network_id)
		return
	if not PlayerManager.can_control(peer_id, collector.faction):
		_reject(peer_id, "Peer %d hat kein Kommandorecht ueber Fraktion %s." % [peer_id, collector.faction])
		return
	if collector.global_position.distance_to(container.global_position) > LOOT_PICKUP_RANGE:
		_reject(peer_id, "Sammel-NPC %d ist zu weit vom Loot-Container entfernt." % collector_network_id)
		return
	for stack in container.inventory.slots.duplicate():
		var moved: int = container.inventory.remove_item(stack.item_type, stack.quantity)
		if moved > 0:
			var accepted := collector.inventory.add_item(stack.item_type, moved)
			if accepted < moved:
				container.inventory.add_item(stack.item_type, moved - accepted)
	if container.is_empty():
		NetworkSpawner.despawn_networked(container)
	command_accepted.emit(peer_id, container_network_id)

## Vom Client aufzurufen (typischerweise nach einem WorldPicker-Treffer), um
## Detaildaten (Inventar/Status) einer Entity anzufordern. Event-basiert statt
## laufendem Sync - der Server antwortet einmalig, nicht im Sync-Takt.
func request_entity_details(network_id: int) -> void:
	submit_entity_details_request.rpc_id(1, network_id)

@rpc("any_peer", "call_remote", "reliable")
func submit_entity_details_request(network_id: int) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var entity := GameState.get_entity(network_id)
	if entity == null:
		_reject(peer_id, "Entity %d existiert nicht." % network_id)
		return
	if not _can_view_details(peer_id, entity):
		_reject(peer_id, "Peer %d hat keine Sicht auf Entity %d." % [peer_id, network_id])
		return
	_receive_entity_details.rpc_id(peer_id, network_id, _build_entity_details(entity))

## Fog-of-War gilt auch fuer Detailansichten: eigene und neutrale Entities
## (Lager, Loot) sind frei einsehbar, feindliche nur solange sie aktiv (LIVE)
## gesichtet sind - blosses Ghost-Wissen ueber die letzte Position reicht
## nicht fuer eine Inventareinsicht.
func _can_view_details(peer_id: int, entity: SiegeEntity) -> bool:
	if entity.faction == GameEnums.Faction.NEUTRAL:
		return true
	var peer_faction := PlayerManager.get_faction_for_peer(peer_id)
	if entity.faction == peer_faction:
		return true
	var sector := TacticalIntelHub.sector_of(entity.global_position)
	return TacticalIntelHub.get_intel_status(sector) == GameEnums.IntelStatus.LIVE

func _build_entity_details(entity: SiegeEntity) -> Dictionary:
	var details := {
		"name": entity.name,
		"faction": entity.faction,
		"current_health": entity.stats.current_health,
		"max_health": entity.stats.max_health,
		"inventory": entity.inventory.to_snapshot(),
	}
	if entity is Structure:
		details["current_integrity"] = entity.current_integrity
		details["max_integrity"] = entity.max_integrity - entity.permanent_wear
		details["structure_state"] = entity.structure_state
	if entity is ProductionFacility:
		details["current_progress"] = entity.current_progress
		details["produces_item_type"] = entity.produces_item_type
	if entity is SiegeEngine:
		details["engine_type"] = entity.engine_type
		details["current_crew"] = entity.current_crew
		details["max_crew"] = entity.max_crew
		details["current_ammo"] = entity.current_ammo()
		details["ammo_capacity"] = entity.ammo_capacity
	if entity is NPC:
		details["role"] = entity.role
		details["risk_tolerance"] = entity.risk_tolerance
		details["ai_state"] = entity.ai_state
	return details

@rpc("authority", "call_remote", "reliable")
func _receive_entity_details(network_id: int, details: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	entity_details_received.emit(network_id, details)

## --- Burg-Register: Gilden-/Personalverwaltung fuer den Taktik-Tisch ------

## Tab B (Mikro): Personalliste der eigenen Fraktion fuer den Client.
func request_guild_roster() -> void:
	submit_guild_roster_request.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func submit_guild_roster_request() -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var peer_faction := PlayerManager.get_faction_for_peer(peer_id)
	var roster: Array = []
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is NPC and entity.faction == peer_faction:
			roster.append(_build_roster_entry(entity))
	_receive_guild_roster.rpc_id(peer_id, roster)

func _build_roster_entry(npc: NPC) -> Dictionary:
	return {
		"entity_id": npc.entity_id,
		"name": npc.name,
		"current_health": npc.stats.current_health,
		"max_health": npc.stats.max_health,
		"strength": npc.stats.strength,
		"repair_per_tick": npc.repair_per_tick,
		"risk_tolerance": npc.risk_tolerance,
		"role": npc.role,
		"home_role": npc.home_role,
		"ai_state": npc.ai_state,
	}

@rpc("authority", "call_remote", "reliable")
func _receive_guild_roster(roster: Array) -> void:
	if NetworkManager.is_server():
		return
	guild_roster_received.emit(roster)

## Tab B/C: dauerhafte Umwidmung eines einzelnen Bewohners (z.B. "Ins
## Lazarett", "Zum Uebungspfahl") - im Unterschied zu cmd_macro_recruit
## bleibt diese Zuweisung auch nach einem Alarmzyklus bestehen.
func request_assign_role(npc_network_id: int, new_role: GameEnums.Role) -> void:
	submit_assign_role_command.rpc_id(1, npc_network_id, new_role)

@rpc("any_peer", "call_remote", "reliable")
func submit_assign_role_command(npc_network_id: int, new_role: GameEnums.Role) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var npc := GameState.get_entity(npc_network_id)
	if npc == null or not (npc is NPC):
		_reject(peer_id, "NPC %d existiert nicht." % npc_network_id)
		return
	if not PlayerManager.can_control(peer_id, npc.faction):
		_reject(peer_id, "Peer %d hat kein Kommandorecht ueber Fraktion %s." % [peer_id, npc.faction])
		return
	npc.assign_home_role(new_role)
	command_accepted.emit(peer_id, npc_network_id)

## Tab A (Makro): Notfall-Rekrutierung. Der Server waehlt autonom bis zu
## `count` untaetige eigene Bewohner aus und weist ihnen `target_role` zu -
## TRANSIENT (wie der automatische Alarm-Rollenwechsel), home_role bleibt
## unveraendert, damit sie nach der Krise zu ihrer eigentlichen Aufgabe
## zurueckkehren, statt dauerhaft umgewidmet zu sein.
func request_macro_recruit(target_role: GameEnums.Role, count: int) -> void:
	submit_macro_recruit_command.rpc_id(1, target_role, count)

@rpc("any_peer", "call_remote", "reliable")
func submit_macro_recruit_command(target_role: GameEnums.Role, count: int) -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var peer_faction := PlayerManager.get_faction_for_peer(peer_id)
	if peer_faction == GameEnums.Faction.NEUTRAL:
		_reject(peer_id, "Peer %d hat keine Fraktion." % peer_id)
		return
	var clamped_count: int = clampi(count, 0, MACRO_RECRUIT_MAX_COUNT)
	var candidates: Array = []
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is NPC and entity.faction == peer_faction and entity.role != target_role:
			candidates.append(entity)
	# Untaetige (IDLE) Bewohner zuerst - "die besten untaetigen NPCs".
	candidates.sort_custom(func(a, b): return _idle_priority(a) < _idle_priority(b))
	var recruited: Array = []
	for i in range(min(clamped_count, candidates.size())):
		var npc: NPC = candidates[i]
		npc.set_role(target_role)
		recruited.append(npc.entity_id)
	command_accepted.emit(peer_id, recruited.size())

func _idle_priority(npc: NPC) -> int:
	return 0 if npc.ai_state == GameEnums.AIState.IDLE else 1

## Tab A (Makro): Rueckzug zum Bergfried - alle eigenen Bewohner erhalten
## einen Bewegungsbefehl zum Zentrum der eigenen Mauern (Naeherung fuer
## "die Burg", da es noch keine dedizierte Bergfried-Entity gibt).
func request_retreat_to_keep() -> void:
	submit_retreat_command.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func submit_retreat_command() -> void:
	if not NetworkManager.is_server():
		return
	var peer_id := multiplayer.get_remote_sender_id()
	var peer_faction := PlayerManager.get_faction_for_peer(peer_id)
	if peer_faction == GameEnums.Faction.NEUTRAL:
		_reject(peer_id, "Peer %d hat keine Fraktion." % peer_id)
		return
	var keep_position := _compute_keep_position(peer_faction)
	var ordered := 0
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is NPC and entity.faction == peer_faction:
			entity.issue_move_order(keep_position)
			ordered += 1
	command_accepted.emit(peer_id, ordered)

func _compute_keep_position(faction: GameEnums.Faction) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity is Structure and entity.faction == faction:
			sum += entity.global_position
			count += 1
	return sum / count if count > 0 else Vector3.ZERO

func _reject(peer_id: int, reason: String) -> void:
	push_warning("Command abgelehnt: %s" % reason)
	command_rejected.emit(peer_id, reason)
