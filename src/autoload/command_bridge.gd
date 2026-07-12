extends Node

## Command-Pattern ueber RPC: Clients senden Intents, nie Zustandsaenderungen
## direkt. Der Server validiert (Fraktionsrecht, Zielexistenz) und fuehrt erst
## dann aus - "Server is Truth".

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

func _reject(peer_id: int, reason: String) -> void:
	push_warning("Command abgelehnt: %s" % reason)
	command_rejected.emit(peer_id, reason)
