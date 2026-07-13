extends Node

## Server-autoritative Netzwerk-Grundlage (ENet). Die Simulation laeuft nur
## auf dem Server; Clients bekommen synchronisierten Zustand ueber EntitySync
## und TacticalIntelHub, nie durch eigene lokale Berechnung.

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 16

enum Role { NONE, SERVER, CLIENT }

signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal server_started
signal connection_failed

var role: Role = Role.NONE

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)

func host_game(port: int = DEFAULT_PORT) -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(port, MAX_PLAYERS)
	if error != OK:
		push_error("Server konnte nicht gestartet werden: %s" % error)
		return
	multiplayer.multiplayer_peer = peer
	role = Role.SERVER
	server_started.emit()
	print("Server gestartet auf Port %d" % port)

func join_game(address: String, port: int = DEFAULT_PORT) -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		push_error("Verbindung fehlgeschlagen: %s" % error)
		return
	multiplayer.multiplayer_peer = peer
	role = Role.CLIENT

func is_server() -> bool:
	return multiplayer.is_server()

func is_client() -> bool:
	return role == Role.CLIENT

func _on_peer_connected(peer_id: int) -> void:
	player_connected.emit(peer_id)
	if is_server():
		# Reihenfolge zaehlt: dynamisch gespawnte Entities muessen als Proxy
		# existieren, BEVOR ihr erster Zustands-Snapshot eintrifft.
		NetworkSpawner.send_active_spawns_to(peer_id)
		EntitySync.send_full_snapshot_to(peer_id)
		TacticalIntelHub.send_full_intel_to(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	player_disconnected.emit(peer_id)

func _on_connected_to_server() -> void:
	print("Mit Server verbunden.")

func _on_connection_failed() -> void:
	connection_failed.emit()
	push_error("Verbindung zum Server fehlgeschlagen.")
