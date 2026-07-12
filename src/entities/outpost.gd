class_name Outpost
extends SiegeEntity

## Stationaerer Wachposten ("Signalfeuer"): meldet Sichtkontakte an den
## TacticalIntelHub wie ein NPC, hat aber keine eigene Entscheidungsschleife
## und bewegt sich nicht. Faellt der Outpost (Node verlaesst den Baum), liefert
## er schlicht keine Sichtungen mehr - der abgedeckte Sektor verdunkelt sich
## von selbst, sobald seine Meldungen altern.

@export var vision_range: float = 25.0
@export var scan_interval: float = 1.0

var _scan_timer: float = 0.0

func _process(delta: float) -> void:
	if not NetworkManager.is_server():
		return
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = scan_interval
		VisionSensor.scan_and_report(self, vision_range)
