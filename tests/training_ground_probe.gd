extends Node3D

## Isolierter Regressionstest: TrainingGround in einer Szene OHNE Feinde,
## damit kein Alarm ausgeloest wird und die TRAINEE-Rolle nicht durch
## NPC._consider_role_switch() ueberschrieben wird (im vollen main.tscn
## triggert die staendige Belagerung sonst fast immer Alarm). Aufruf:
## godot --headless res://tests/training_ground_probe.tscn --fixed-fps 60

var _npc: NPC
var _log_timer: float = 0.0

func _ready() -> void:
	NetworkManager.host_game(7778)
	var scene: PackedScene = load("res://scenes/entities/npc.tscn")
	_npc = scene.instantiate()
	_npc.faction = GameEnums.Faction.DEFENDER
	_npc.home_role = GameEnums.Role.TRAINEE
	add_child(_npc)
	_npc.role = GameEnums.Role.TRAINEE
	print("=== TrainingGround-Probe gestartet ===")

func _process(delta: float) -> void:
	_log_timer -= delta
	if _log_timer <= 0.0:
		_log_timer = 5.0
		print("[probe] t=%.0f Rolle=%s Staerke=%.2f" % [
			Engine.get_process_frames() / 60.0,
			GameEnums.Role.keys()[_npc.role],
			_npc.stats.strength,
		])
