extends CanvasLayer

## Diegetisches Client-UI, kein schwebendes HUD im eigentlichen Sinn:
## - DetailsPanel: kurze Einblendung nach einem WorldPicker-Klick (Fog-of-War-
##   gefiltert ueber CommandBridge.request_entity_details).
## - God-View: Taste T wechselt NUR die Kamera in eine frei bewegliche
##   Top-Down-Ansicht (WASD/Pfeiltasten + Maus-Randscrollen). Kein
##   get_tree().paused - die Simulation laeuft server-seitig ohnehin weiter.
## - RegisterPanel ("Burg-Register"): oeffnet NICHT automatisch mit T, sondern
##   nur wenn der Spieler waehrend der God-View auf ein eigenes Gebaeude
##   (Structure, Fraktion DEFENDER) klickt - siehe _try_pick_building().
## - FogOfWar (fog_of_war.gd) ist von oben aus automatisch die Gefahrenkarte;
##   dieses Skript zeichnet keine eigene Karte, sondern liest nur denselben
##   TacticalIntelHub-Client-Spiegel.
##
## Kein Spieler-Avatar in diesem Projekt, daher Tastendruck statt "an den
## Tisch herangehen" - ein spaeterer Schritt, sobald es eine steuerbare
## Spielfigur gibt.

const GOD_VIEW_HEIGHT: float = 45.0
const DETAILS_DISPLAY_SECONDS: float = 5.0
const MACRO_RECRUIT_COUNT: int = 5

## "Meine" Fraktion ist client-seitig nicht dynamisch bekannt (kein eigenes
## Login/Lobby-System) - PlayerManager weist serverseitig ohnehin jedem Peer
## DEFENDER zu (siehe player_manager.gd), daher hier bewusst dieselbe
## Annahme statt einer neuen Server-Anfrage nur fuer diese UI-Entscheidung.
const MY_FACTION: GameEnums.Faction = GameEnums.Faction.DEFENDER

const CAMERA_PAN_SPEED: float = 30.0
const CAMERA_EDGE_SCROLL_MARGIN: float = 24.0
const CAMERA_PAN_BOUNDS_MIN: Vector2 = Vector2(-80.0, -80.0)
const CAMERA_PAN_BOUNDS_MAX: Vector2 = Vector2(80.0, 80.0)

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
var _is_god_view_active: bool = false
var _is_register_open: bool = false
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
	_close_button.pressed.connect(close_register)

func _process(delta: float) -> void:
	if _details_panel.visible:
		_details_timer -= delta
		if _details_timer <= 0.0:
			_details_panel.visible = false
	if _is_god_view_active:
		_process_camera_pan(delta)

func _unhandled_input(event: InputEvent) -> void:
	# Hartcodiert statt ueber die Input-Map (project.godot definiert keine
	# eigene Aktion dafuer) - so bleibt der Toggle unabhaengig davon, ob je
	# eine Aktion "toggle_tactical_view" konfiguriert wird oder nicht.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		print("T key pressed - Toggling God View")
		toggle_god_view()
		return
	if _is_god_view_active and event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_try_pick_building(event.position)

## --- God-View: Kamera-Toggle + freies Schwenken ---------------------------

func toggle_god_view() -> void:
	_is_god_view_active = not _is_god_view_active
	print("toggle_god_view -> is_god_view_active=%s (camera=%s)" % [_is_god_view_active, _world_camera])
	if _is_god_view_active:
		_enter_god_view()
	else:
		if _is_register_open:
			close_register()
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

## Reine Kamerabewegung in X/Z, Hoehe bleibt fix - kein get_tree().paused,
## die Server-Simulation laeuft unveraendert im Hintergrund weiter.
func _process_camera_pan(delta: float) -> void:
	if _world_camera == null:
		return
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0

	# Maus-an-den-Rand-Scrollen als Alternative zu WASD/Pfeiltasten.
	var viewport := _world_camera.get_viewport()
	if viewport:
		var mouse_pos := viewport.get_mouse_position()
		var size := viewport.get_visible_rect().size
		if size.x > 0.0 and size.y > 0.0:
			if mouse_pos.x <= CAMERA_EDGE_SCROLL_MARGIN:
				move.x -= 1.0
			elif mouse_pos.x >= size.x - CAMERA_EDGE_SCROLL_MARGIN:
				move.x += 1.0
			if mouse_pos.y <= CAMERA_EDGE_SCROLL_MARGIN:
				move.y -= 1.0
			elif mouse_pos.y >= size.y - CAMERA_EDGE_SCROLL_MARGIN:
				move.y += 1.0

	if move.length() <= 0.0:
		return
	move = move.normalized() * CAMERA_PAN_SPEED * delta
	var pos := _world_camera.global_position
	pos.x = clampf(pos.x + move.x, CAMERA_PAN_BOUNDS_MIN.x, CAMERA_PAN_BOUNDS_MAX.x)
	pos.z = clampf(pos.z + move.y, CAMERA_PAN_BOUNDS_MIN.y, CAMERA_PAN_BOUNDS_MAX.y)
	_world_camera.global_position = pos

## --- Burg-Register: oeffnet nur per Klick auf ein eigenes Gebaeude -------

func _try_pick_building(screen_position: Vector2) -> void:
	var picked_id := WorldPicker.pick_network_id(_world_camera, screen_position)
	if picked_id == -1:
		return
	var entity: Variant = GameState.get_entity(picked_id)
	if entity == null or not (entity is Structure):
		return
	if entity.faction != MY_FACTION:
		print("Gebaeude #%d gehoert nicht der eigenen Fraktion - Register bleibt zu." % picked_id)
		return
	print("Eigenes Gebaeude #%d angeklickt - oeffne Burg-Register." % picked_id)
	open_register()

func open_register() -> void:
	if _is_register_open:
		return
	_is_register_open = true
	_dimmer.visible = true
	_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	_register_panel.visible = true
	CommandBridge.request_guild_roster()

func close_register() -> void:
	if not _is_register_open:
		return
	_is_register_open = false
	_dimmer.visible = false
	_dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_register_panel.visible = false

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
