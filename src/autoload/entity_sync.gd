extends Node

## Server->Client-Zustandsreplikation. Sendet keine vollen Snapshots im Takt,
## sondern nur Felder, die sich seit der letzten Meldung veraendert haben
## (Delta-State-Sync). Neu verbundene Peers bekommen einmalig einen vollen
## Snapshot (Spawn-Sync) ueber NetworkManager._on_peer_connected.
##
## Bekannte Grenze dieses Slices: network_id == entity_id, was nur fuer
## Entities funktioniert, die in derselben Szene auf Server und Client
## vorab platziert sind (identische Node-Reihenfolge -> identische IDs).
## Zur Laufzeit serverseitig gespawnte Entities (LootContainer) werden noch
## NICHT an Clients repliziert - das braucht echtes Spawn-Sync fuer dynamisch
## erzeugte Nodes, bewusst nicht Teil dieses vertikalen Slices.

const SYNC_INTERVAL: float = 0.1
const POSITION_EPSILON: float = 0.05

var _last_sent: Dictionary = {} # network_id -> Dictionary(snapshot)
var _sync_timer: float = 0.0

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		return
	_sync_timer -= delta
	if _sync_timer > 0.0:
		return
	_sync_timer = SYNC_INTERVAL
	_broadcast_deltas()

func _broadcast_deltas() -> void:
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity == null:
			continue
		var snapshot := _build_snapshot(entity)
		var delta_fields := _diff(_last_sent.get(id, {}), snapshot)
		if delta_fields.is_empty():
			continue
		_last_sent[id] = snapshot
		_receive_entity_update.rpc(id, delta_fields)

func send_full_snapshot_to(peer_id: int) -> void:
	for id in GameState.get_all_entity_ids():
		var entity := GameState.get_entity(id)
		if entity == null:
			continue
		_receive_entity_update.rpc_id(peer_id, id, _build_snapshot(entity))

func _build_snapshot(entity: SiegeEntity) -> Dictionary:
	var snapshot := {
		"position": entity.global_position,
		"current_health": entity.stats.current_health,
	}
	if entity is Structure:
		snapshot["current_integrity"] = entity.current_integrity
		snapshot["structure_state"] = entity.structure_state
	return snapshot

func _diff(previous: Dictionary, current: Dictionary) -> Dictionary:
	var out := {}
	for key in current.keys():
		var new_value = current[key]
		if not previous.has(key):
			out[key] = new_value
			continue
		var old_value = previous[key]
		if key == "position":
			if (old_value as Vector3).distance_to(new_value) > POSITION_EPSILON:
				out[key] = new_value
		elif old_value != new_value:
			out[key] = new_value
	return out

@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_entity_update(network_id: int, fields: Dictionary) -> void:
	if NetworkManager.is_server():
		return
	var entity := GameState.get_entity(network_id)
	if entity:
		entity.apply_network_snapshot(fields)
