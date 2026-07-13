extends Node

## Serverseitiges Spawnen dynamisch erzeugter Entities (aktuell: Loot;
## architektonisch offen fuer Projektile/temporaere Effekte) mit
## synchronisierter network_id. Clients bekommen dafuer NIE die echte
## Gameplay-Szene, sondern einen generischen EntityProxy - siehe entity_proxy.gd.

## entity_type -> Szene, die der SERVER instanziert (die echte Entity mit
## voller Logik). Der Client bekommt stattdessen immer PROXY_SCENE.
const SERVER_SCENES := {
	"loot_container": preload("res://scenes/entities/loot_container.tscn"),
	"npc": preload("res://scenes/entities/npc.tscn"),
	"resource_node": preload("res://scenes/entities/resource_node.tscn"),
	"stockpile": preload("res://scenes/entities/resource_stockpile.tscn"),
}
const PROXY_SCENE: PackedScene = preload("res://scenes/entities/entity_proxy.tscn")

var _spawned_types: Dictionary = {} # network_id -> entity_type (nur Server, fuer Late-Join-Replay)

func spawn_networked(entity_type: String, position: Vector3, properties: Dictionary = {}) -> SiegeEntity:
	if not NetworkManager.is_server():
		return null
	var scene: PackedScene = SERVER_SCENES.get(entity_type)
	if scene == null:
		push_error("NetworkSpawner: unbekannter entity_type '%s'" % entity_type)
		return null
	var instance: SiegeEntity = scene.instantiate()
	_apply_spawn_properties(instance, properties)
	var id := GameState.reserve_next_id()
	instance._network_assigned_id = id
	get_tree().current_scene.add_child(instance)
	instance.global_position = position
	_spawned_types[id] = entity_type
	_spawn_on_clients.rpc(entity_type, id, position)
	return instance

func spawn_entity(entity_type: String, position: Vector3, properties: Dictionary = {}) -> SiegeEntity:
	return spawn_networked(entity_type, position, properties)

func _apply_spawn_properties(instance: SiegeEntity, properties: Dictionary) -> void:
	for key in properties.keys():
		if _has_property(instance, key):
			instance.set(key, properties[key])

func _has_property(instance: Object, property_name: String) -> bool:
	for property in instance.get_property_list():
		if property.get("name", "") == property_name:
			return true
	return false

func despawn_networked(entity: SiegeEntity) -> void:
	if not NetworkManager.is_server() or entity == null:
		return
	entity.queue_free() # SiegeEntity._exit_tree() uebernimmt den Despawn-Broadcast.

## Informiert Clients, dass eine Entity verschwunden ist - unabhaengig davon,
## ob sie ueber NetworkSpawner gespawnt wurde oder vorab in der Szene lag.
## Wird von SiegeEntity._exit_tree() fuer JEDE Entity aufgerufen, die auf dem
## Server den Baum verlaesst, damit keine "Zombie"-Proxys auf Clients
## zurueckbleiben (z.B. ein vorab platzierter NPC, der im Kampf stirbt).
func broadcast_despawn(network_id: int) -> void:
	_spawned_types.erase(network_id)
	_despawn_on_clients.rpc(network_id)

## Wird VOR EntitySync/TacticalIntelHub fuer neu verbundene Peers aufgerufen,
## damit die Proxy-Nodes existieren, bevor die erste Zustands-Synchronisation
## fuer sie eintrifft.
func send_active_spawns_to(peer_id: int) -> void:
	for id in _spawned_types.keys():
		var entity := GameState.get_entity(id)
		if entity:
			_spawn_on_clients.rpc_id(peer_id, _spawned_types[id], id, entity.global_position)

@rpc("authority", "call_remote", "reliable")
func _spawn_on_clients(entity_type: String, network_id: int, position: Vector3) -> void:
	if NetworkManager.is_server():
		return
	if GameState.get_entity(network_id) != null:
		return # Bereits vorhanden (z.B. doppelte Replay-Nachricht).
	var proxy: EntityProxy = PROXY_SCENE.instantiate()
	proxy.entity_type = entity_type
	proxy._network_assigned_id = network_id
	get_tree().current_scene.add_child(proxy)
	proxy.global_position = position

@rpc("authority", "call_remote", "reliable")
func _despawn_on_clients(network_id: int) -> void:
	if NetworkManager.is_server():
		return
	var entity := GameState.get_entity(network_id)
	if entity:
		entity.queue_free()
