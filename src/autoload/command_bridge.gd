extends Node

## Command-Pattern ueber RPC: Clients senden Intents, nie Zustandsaenderungen
## direkt. Der Server validiert (Fraktionsrecht, Zielexistenz) und fuehrt erst
## dann aus - "Server is Truth".

const LOOT_PICKUP_RANGE: float = 2.0

signal command_rejected(peer_id: int, reason: String)
signal command_accepted(peer_id: int, network_id: int)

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
	var stone: int = container.inventory.get_total_amount(GameEnums.ItemType.STONE)
	container.inventory.remove_item(GameEnums.ItemType.STONE, stone)
	collector.inventory.add_item(GameEnums.ItemType.STONE, stone)
	NetworkSpawner.despawn_networked(container)
	command_accepted.emit(peer_id, container_network_id)

func _reject(peer_id: int, reason: String) -> void:
	push_warning("Command abgelehnt: %s" % reason)
	command_rejected.emit(peer_id, reason)
