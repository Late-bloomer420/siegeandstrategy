extends Node

## Ordnet verbundene Peers einer Fraktion zu - Grundlage fuer die
## Command-Validierung ("Darf dieser Spieler diesen NPC steuern?").
## Laeuft nur sinnvoll auf dem Server; Clients fragen nie andere Peers ab.

var _peer_factions: Dictionary = {} # peer_id -> GameEnums.Faction

func _ready() -> void:
	NetworkManager.player_connected.connect(_on_player_connected)
	NetworkManager.player_disconnected.connect(_on_player_disconnected)

func _on_player_connected(peer_id: int) -> void:
	if not NetworkManager.is_server():
		return
	# Vereinfachung fuer diesen vertikalen Slice: jeder Client kommandiert die
	# Verteidiger. Eine echte Lobby/Fraktionswahl ist ein spaeterer Schritt.
	_peer_factions[peer_id] = GameEnums.Faction.DEFENDER

func _on_player_disconnected(peer_id: int) -> void:
	_peer_factions.erase(peer_id)

func get_faction_for_peer(peer_id: int) -> GameEnums.Faction:
	return _peer_factions.get(peer_id, GameEnums.Faction.NEUTRAL)

func can_control(peer_id: int, faction: GameEnums.Faction) -> bool:
	if faction == GameEnums.Faction.NEUTRAL:
		return false
	return get_faction_for_peer(peer_id) == faction
