extends CanvasLayer

## Diegetisches Client-UI, kein schwebendes HUD im eigentlichen Sinn:
## - DetailsPanel: kurze Einblendung nach einem WorldPicker-Klick (Fog-of-War-
##   gefiltert ueber CommandBridge.request_entity_details).
## - RegisterPanel ("Burg-Register"): das eigentliche Kommandozentrum, nur
##   sichtbar wenn der Spieler den Taktik-Tisch aufruft (Taste T). Wechselt
##   die Kamera in eine Top-Down-God-View; die vorhandene IntelDebugOverlay-
##   Heatmap (rot=Live, gelb=Ghost) ist von oben aus automatisch die
##   "Gefahrenkarte" - keine separate 2D-Kartenrenderung noetig, und die
##   Sichtbarkeit bleibt dadurch strukturell an TacticalIntelHub gebunden,
##   nicht an eine eigene UI-Kopie des Lagebilds.
##
## Kein Spieler-Avatar in diesem Projekt, daher Tastendruck statt "an den
## Tisch herangehen" - ein spaeterer Schritt, sobald es eine steuerbare
## Spielfigur gibt.

const GOD_VIEW_HEIGHT: float = 45.0
const DETAILS_DISPLAY_SECONDS: float = 5.0
const MACRO_RECRUIT_COUNT: int = 5

const ROLE_LABELS := {
	GameEnums.Role.BUILDER: "Baumeister",
	GameEnums.Role.SOLDIER: "Soldat",
	GameEnums.Role.SCOUT: "Kundschafter",
	GameEnums.Role.TRAINEE: "Rekrut",
}

@onready var _dimmer: ColorRect = $Dimmer
@onready var _details_panel: PanelContainer = $DetailsPanel
@onready var _details_title: Label = $DetailsPanel/Margin/VBox/Title
@onready var _details_body: Label = $DetailsPanel/Margin/VBox/Body
@onready var _register_panel: PanelContainer = $RegisterPanel
@onready var _tabs: TabContainer = $RegisterPanel/Margin/VBox/Tabs
@onready var _roster_list: VBoxContainer = $RegisterPanel/Margin/VBox/Tabs/Personal/Scroll/RosterList
@onready var _macro_status: Label = $RegisterPanel/Margin/VBox/Tabs/Schlachtfeld/VBox/MacroStatus
@onready var _trainee_option: OptionButton = $RegisterPanel/Margin/VBox/Tabs/Uebungsplatz/VBox/TraineeCandidate
@onready var _training_status: Label = $RegisterPanel/Margin/VBox/Tabs/Uebungsplatz/VBox/TrainingStatus
@onready var _recruit_soldier_button: Button = $RegisterPanel/Margin/VBox/Tabs/Schlachtfeld/VBox/RecruitSoldier
@onready var _recruit_builder_button: Button = $RegisterPanel/Margin/VBox/Tabs/Schlachtfeld/VBox/RecruitBuilder
@onready var _retreat_button: Button = $RegisterPanel/Margin/VBox/Tabs/Schlachtfeld/VBox/Retreat
@onready var _send_training_button: Button = $RegisterPanel/Margin/VBox/Tabs/Uebungsplatz/VBox/SendToTraining
@onready var _close_button: Button = $RegisterPanel/Margin/VBox/Close

var _world_camera: Camera3D = null
var _camera_saved_transform: Transform3D
var _is_table_open: bool = false
var _details_timer: float = 0.0
var _latest_roster: Array = []

func setup(world_camera: Camera3D) -> void:
	_world_camera = world_camera
	print("GameUI.setup() erhalten, Weltkamera: %s" % _world_camera)

func _ready() -> void:
	_dimmer.visible = false
	_details_panel.visible = false
	_register_panel.visible = false
	_tabs.set_tab_title(0, "Schlachtfeld")
	_tabs.set_tab_title(1, "Personal")
	_tabs.set_tab_title(2, "Übungsplatz")

	CommandBridge.entity_details_received.connect(_on_entity_details_received)
	CommandBridge.guild_roster_received.connect(_on_guild_roster_received)
	CommandBridge.command_rejected.connect(_on_command_rejected)

	_recruit_soldier_button.pressed.connect(func(): _send_macro_recruit(GameEnums.Role.SOLDIER))
	_recruit_builder_button.pressed.connect(func(): _send_macro_recruit(GameEnums.Role.BUILDER))
	_retreat_button.pressed.connect(_send_retreat)
	_send_training_button.pressed.connect(_send_training_assignment)
	_close_button.pressed.connect(toggle_table)

func _process(delta: float) -> void:
	if _details_panel.visible:
		_details_timer -= delta
		if _details_timer <= 0.0:
			_details_panel.visible = false

func _unhandled_input(event: InputEvent) -> void:
	# Hartcodiert statt ueber die Input-Map (project.godot definiert keine
	# eigene Aktion dafuer) - so bleibt der Toggle unabhaengig davon, ob je
	# eine Aktion "toggle_tactical_view" konfiguriert wird oder nicht.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		print("T key pressed - Toggling God View")
		toggle_table()

func toggle_table() -> void:
	_is_table_open = not _is_table_open
	print("toggle_table -> is_table_open=%s (camera=%s)" % [_is_table_open, _world_camera])
	_dimmer.visible = _is_table_open
	# Waehrend geoeffnet soll der Dimmer Klicks auf die 3D-Szene abfangen
	# (STOP); unsichtbare Controls verarbeiten ohnehin keinen Input, daher
	# ist IGNORE im geschlossenen Zustand irrelevant, aber STOP beim Oeffnen
	# verhindert versehentliches WorldPicker-Clicking durch den Dimmer hindurch.
	_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP if _is_table_open else Control.MOUSE_FILTER_IGNORE
	_register_panel.visible = _is_table_open
	if _is_table_open:
		_enter_god_view()
		CommandBridge.request_guild_roster()
	else:
		_exit_god_view()

func _enter_god_view() -> void:
	if _world_camera == null:
		push_warning("GameUI: keine Weltkamera gesetzt (setup() nie aufgerufen?) - God-View kann nicht aktiviert werden.")
		return
	_camera_saved_transform = _world_camera.global_transform
	var pos := _camera_saved_transform.origin
	_world_camera.global_transform = Transform3D(
		Basis.from_euler(Vector3(-PI / 2.0, 0.0, 0.0)),
		Vector3(pos.x, GOD_VIEW_HEIGHT, pos.z)
	)
	print("God-View aktiviert, Kamera nach %s verschoben." % _world_camera.global_transform.origin)

func _exit_god_view() -> void:
	if _world_camera == null:
		return
	_world_camera.global_transform = _camera_saved_transform
	print("God-View verlassen, Kamera zurueckgesetzt auf %s." % _camera_saved_transform.origin)

## --- Einzelentity-Details (WorldPicker) -----------------------------------

func _on_entity_details_received(network_id: int, details: Dictionary) -> void:
	_details_timer = DETAILS_DISPLAY_SECONDS
	_details_panel.visible = true
	_details_title.text = "Entity #%d" % network_id
	_details_body.text = _format_details(details)

func _format_details(details: Dictionary) -> String:
	var lines: PackedStringArray = []
	lines.append("Fraktion: %s" % GameEnums.Faction.keys()[details.get("faction", 0)])
	lines.append("HP: %.0f / %.0f" % [details.get("current_health", 0.0), details.get("max_health", 0.0)])
	if details.has("role"):
		lines.append("Rolle: %s" % ROLE_LABELS.get(details["role"], "?"))
		lines.append("Risikobereitschaft: %s" % GameEnums.RiskTolerance.keys()[details["risk_tolerance"]])
		lines.append("Status: %s" % GameEnums.AIState.keys()[details["ai_state"]])
	if details.has("structure_state"):
		lines.append("Integritaet: %.0f / %.0f" % [details["current_integrity"], details["max_integrity"]])
		lines.append("Zustand: %s" % GameEnums.StructureState.keys()[details["structure_state"]])
	var inventory: Dictionary = details.get("inventory", {})
	if not inventory.is_empty():
		var inv_parts: PackedStringArray = []
		for item_type in inventory.keys():
			inv_parts.append("%s: %d" % [GameEnums.ItemType.keys()[item_type], inventory[item_type]])
		lines.append("Inventar: %s" % ", ".join(inv_parts))
	return "\n".join(lines)

## --- Tab B: Personal / Gilden-Roster ---------------------------------------

func _on_guild_roster_received(roster: Array) -> void:
	_latest_roster = roster
	_rebuild_roster_list()
	_rebuild_trainee_options()

func _rebuild_roster_list() -> void:
	for child in _roster_list.get_children():
		child.queue_free()
	for entry in _latest_roster:
		_roster_list.add_child(_build_roster_row(entry))

func _build_roster_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()

	var info := Label.new()
	info.text = "%s | HP %.0f | Staerke %.1f | %s" % [
		entry["name"], entry["current_health"], entry["strength"],
		GameEnums.RiskTolerance.keys()[entry["risk_tolerance"]],
	]
	info.custom_minimum_size = Vector2(340, 0)
	info.add_theme_color_override("font_color", Color(0.25, 0.15, 0.05, 1))
	row.add_child(info)

	var role_select := OptionButton.new()
	for role in ROLE_LABELS.keys():
		role_select.add_item(ROLE_LABELS[role], role)
	role_select.select(role_select.get_item_index(entry["home_role"]))
	var npc_id: int = entry["entity_id"]
	role_select.item_selected.connect(func(index: int):
		CommandBridge.request_assign_role(npc_id, role_select.get_item_id(index))
	)
	row.add_child(role_select)
	return row

## --- Tab C: Übungsplatz / Training ------------------------------------------

func _rebuild_trainee_options() -> void:
	_trainee_option.clear()
	for entry in _latest_roster:
		if entry["ai_state"] == GameEnums.AIState.IDLE and entry["role"] != GameEnums.Role.TRAINEE:
			_trainee_option.add_item(entry["name"], entry["entity_id"])

func _send_training_assignment() -> void:
	if _trainee_option.item_count == 0:
		_training_status.text = "Kein untaetiger Bewohner verfuegbar."
		return
	var npc_id: int = _trainee_option.get_item_id(_trainee_option.selected)
	CommandBridge.request_assign_role(npc_id, GameEnums.Role.TRAINEE)
	_training_status.text = "NPC #%d zum Uebungspfahl geschickt." % npc_id

## --- Tab A: Schlachtfeld / Notfall-Befehle ----------------------------------

func _send_macro_recruit(target_role: GameEnums.Role) -> void:
	_macro_status.text = "Rekrutiere fuer %s..." % ROLE_LABELS[target_role]
	CommandBridge.request_macro_recruit(target_role, MACRO_RECRUIT_COUNT)

func _send_retreat() -> void:
	_macro_status.text = "Rueckzugsbefehl gesendet."
	CommandBridge.request_retreat_to_keep()

func _on_command_rejected(_peer_id: int, reason: String) -> void:
	_macro_status.text = "Abgelehnt: %s" % reason
