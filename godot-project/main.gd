extends Node2D
## ==========================================================================
##  SHADOW HEIST v3  -  online co-op campaign + 2-team versus
##  Godot 4.2 or newer.  ONE script.  No image / sound files needed.
##
##  STORY CAMPAIGN (1-4 players, one crew vs the guards)
##    12 missions in 4 acts: the Manor, the Docks, the Casino, the Freighter.
##    More crew members = MORE guards and tougher guards.
##  TEAM VERSUS (Red vs Blue, up to 2 per team) on all 4 maps.
##
##  CONTROLS
##    WASD / Arrows .. move            Shift ......... sneak (guards see less)
##    Mouse .......... aim             Left click .... attack (hold)
##    1 / 2 / 3 ...... Pistol / Knife / Shotgun (Gunner only)
##    R .............. reload          Space / RMB ... throw a noise decoy
##    E (hold) ....... hack terminal / revive a downed teammate
##    F .............. grab / drop a body. Drag it into a LOCKER to hide it!
##    Host, after a round:  R = replay    N = next mission / next arena
##
##  BUFFS: every player rolls a random UNIQUE buff each round (Hacker, Sprinter,
##  Marksman, Ghost). Add more in the BUFFS table.
##  TOWN GETAWAY: after the shard is secured you walk to a parked car/bike (F), then drive
##  through a whole town. Police only chase what they SEE: shake them in the hidden alleys,
##  then park in your own garage (the door stays locked while anyone is chasing you).
##  (old note) GETAWAY: in the campaign, delivering the shard starts a car chase. One player
##  drives (WASD), the rest shoot the police out of the windows. T = take the wheel.
##  Dead guards stay dead.
##  LOOT: walk over valuables to put them in YOUR BAG (weight limited). Bring the bag
##  to the exit to secure it. The Aurora Shard ends the mission. Hacking is a
##  timing minigame: press E at a terminal, press E again in the green zone.
##  STEALTH: knife from behind = silent takedown. Guards who SEE a body raise
##  the alarm (more vision, more patrols). Hide the body in a locker first.
##  NETWORK: ENet, UDP port 9999.  Host = authoritative server.
## ==========================================================================

class DrawLayer extends Node2D:
	var cb: Callable
	func _draw() -> void:
		if cb.is_valid():
			cb.call(self)

# ------------------------------------------------------------------ constants
const PORT := 9999
const MAX_PLAYERS := 4
const TILE := 32
const COLS := 96
const LEVEL_OFFSET := 12   # level data is written for the 72-wide building; the lots sit in the side strips
const ROWS := 40
const MAP_W := COLS * TILE
const MAP_H := ROWS * TILE
const VIEW := Vector2i(1280, 704)
const LEVEL_COUNT := 4
const CAMPAIGN_LEN := 12
const SAVE_PATH := "user://shadowheist.cfg"

enum Phase { MENU, LOBBY, PLAYING, WON, GETAWAY, LOST }
enum GState { PATROL, CHASE, INVESTIGATE, DOWN }
enum ItemState { FLOOR, BAG, SECURED, USED }

const PLAYER_R := 9.0
const PLAYER_SPEED := 150.0
const SNEAK_MULT := 0.5
const NOISE_THROW := 280.0
const HACK_RANGE := 38.0
const RESCUE_RANGE := 42.0
const PICKUP_R := 22.0
const MAX_HP := 100.0
const BULLET_SPEED := 560.0
const DOWN_TIME := 12.0
const GRAB_R := 34.0
const HIDE_R := 30.0
const KNIFE_RANGE := 30.0

const SIGHT_RANGE := 230.0
const SIGHT_HALF := 0.66
const CLOSE_SIGHT := 38.0
const PATROL_SPEED := 70.0
const INVESTIGATE_SPEED := 95.0
const CHASE_SPEED := 124.0
const GUARD_HP := 60.0
const GUARD_DMG := 10.0
const GUARD_SHOOT_RANGE := 240.0
const GUARD_STOP_DIST := 120.0
const BAG_CAP := 8
const HACK_NAMES := ["SIGNAL LOCK", "DIAL LOCK", "CODE SEQUENCE", "WIRE CUT", "BINARY LOCK", "ANTIVIRUS"]
const WIRE_COLS := [Color(0.95, 0.25, 0.25), Color(0.3, 0.5, 1.0), Color(0.3, 0.9, 0.4), Color(1.0, 0.85, 0.2)]
const ITEM_TYPES := [
	{"name": "Aurora Shard", "value": 10000, "weight": 2, "col": Color(0.4, 0.95, 1.0)},
	{"name": "Cash Stack", "value": 800, "weight": 1, "col": Color(0.4, 0.9, 0.4)},
	{"name": "Gold Bar", "value": 2500, "weight": 2, "col": Color(1.0, 0.82, 0.2)},
	{"name": "Jewel Case", "value": 4000, "weight": 1, "col": Color(0.6, 0.5, 1.0)},
	{"name": "Painting", "value": 6000, "weight": 3, "col": Color(0.9, 0.5, 0.3)},
	{"name": "Diamond", "value": 9000, "weight": 1, "col": Color(0.85, 0.95, 1.0)},
	{"name": "Silencer", "value": 0, "weight": 0, "col": Color(0.6, 0.65, 0.75), "uses": 1},
	{"name": "Cigarettes", "value": 0, "weight": 0, "col": Color(0.95, 0.9, 0.8), "uses": 6},
	{"name": "Lighter", "value": 0, "weight": 0, "col": Color(1.0, 0.6, 0.2), "uses": 1},
	{"name": "Medkit", "value": 0, "weight": 0, "col": Color(0.95, 0.3, 0.35), "uses": 1},
]

const TEAM_COL := [Color(0.95, 0.28, 0.28), Color(0.3, 0.55, 1.0)]
const TEAM_NAME := ["RED", "BLUE"]
const CREW_NAMES := ["Maya", "Jax", "Tess", "Rook"]
const WEAPON_NAMES := ["Pistol", "Knife", "Shotgun", "Lighter"]
# Every player rolls ONE of these at the start of a round (unique per player).
# To add a buff: add a line here. "look" = sprite style (0 visor, 1 vest).
const BUFFS := [
	{"name": "Hacker", "desc": "Easier hacking (wider window, slower sweep, +1 life), quick decoys", "col": Color(0.4, 0.9, 1.0), "look": 0, "hack": 1.35, "hack_slow": 0.85, "hack_lives": 1, "speed": 1.0, "dmg": 1.0, "spread": 1.0, "mag": 0, "reload": 1.0, "vision": 1.0, "decoy_cd": 3.5, "car": 1.0, "silenced": false, "shotgun": false},
	{"name": "Sprinter", "desc": "Runs 25% faster and drives the car faster", "col": Color(1.0, 0.9, 0.3), "look": 1, "hack": 1.0, "hack_slow": 1.0, "hack_lives": 0, "speed": 1.25, "dmg": 1.0, "spread": 1.0, "mag": 0, "reload": 1.0, "vision": 1.0, "decoy_cd": 7.0, "car": 1.12, "silenced": false, "shotgun": false},
	{"name": "Marksman", "desc": "+40% damage, tight aim, big mag, SHOTGUN (key 3)", "col": Color(1.0, 0.45, 0.3), "look": 1, "hack": 1.0, "hack_slow": 1.0, "hack_lives": 0, "speed": 1.0, "dmg": 1.4, "spread": 0.5, "mag": 6, "reload": 0.7, "vision": 1.0, "decoy_cd": 7.0, "car": 1.0, "silenced": false, "shotgun": true},
	{"name": "Ghost", "desc": "Guards see you 35% less, SILENCED pistol", "col": Color(0.75, 0.55, 1.0), "look": 0, "hack": 1.0, "hack_slow": 1.0, "hack_lives": 0, "speed": 1.0, "dmg": 1.0, "spread": 1.0, "mag": 0, "reload": 1.0, "vision": 0.65, "decoy_cd": 7.0, "car": 1.0, "silenced": true, "shotgun": false},
]
const GW_INTRO := "Sirens everywhere. Home is across town, and the only way into your garage is a hidden back lane. The police only chase what they can SEE: break their line of sight in the alleys, then drive in. The garage door stays locked while anyone is chasing you. If they watch you turn in, they follow."
const LEVEL_NAMES := ["The Mansion", "The Docks", "The Casino", "The Freighter"]

const CAMP_TITLES := [
	"ACT I - The Manor: First Night", "ACT I - The Manor: Doubled Guard", "ACT I - The Manor: Last Shard Here",
	"ACT II - The Docks: Home Waters", "ACT II - The Docks: The Old Foreman", "ACT II - The Docks: Fire Sale",
	"ACT III - The Casino: Dress Code", "ACT III - The Casino: Double Down", "ACT III - The Casino: Face in the Crowd",
	"ACT IV - The Freighter: Boarding Night", "ACT IV - The Freighter: Below Decks", "ACT IV - The Freighter: Take the Helm",
]
const CAMP_INTRO := [
	"Port Hallow, ten years ago: four kids swore nobody would take their harbor. Tonight Maya, Jax, Tess and Rook are back to steal the first Aurora shard from Dr. Voss's manor. Jax: 'Try not to get us arrested before dessert.'",
	"Voss doubled his patrols after your visit. Maya found a brand-new laser gate and is thrilled about it. Tess: 'Slow is smooth, smooth is quiet. Use the knife, not the noise.'",
	"The manor's last shard. Voss has cameras in places you didn't know had walls. Rook: 'Quiet hands, loud friendships. Hide anything you drop in the lockers.'",
	"Voss ships his shards through the docks where your parents once worked. Jax grew up on these piers. 'I know every hiding spot here. Follow me and keep low.'",
	"An old foreman who remembers your families slipped Maya the shift schedule. It won't help with the cranes, only the people. Containers make great cover.",
	"Voss torches a warehouse to bury the evidence. Tess: 'Fire alarms mean everyone runs toward us.' Take the shard before the roof falls in.",
	"Voss's casino: marble, mirrors and guards in tuxedos. Maya: 'It's just an expensive maze.' Rook: 'With lasers.' Jax: 'I hate mazes.'",
	"Voss watches the vault from a balcony. He wants you to take the shard so he can follow you home. Rook: 'Then we take the long way. Together.'",
	"The last casino shard. A guard recognises Jax from school. 'Hey, Jax!' Everyone freezes. Keep it quiet, keep it moving, and keep him asleep.",
	"Voss is fleeing on his freighter, the Black Heron, with the Aurora Core on board. Rook: 'Tonight we steal the whole ship. Nobody sleeps, nobody gets left behind.'",
	"Engine room, cargo holds, lockers everywhere. Tess: 'Perfect for tucking guards in for a nap.' Maya: 'Please never say that again.'",
	"The bridge. Voss's last stand. Take the helm, take the ship, and sail it home to Port Hallow. Friends first, always.",
]
const CAMP_OUTRO := [
	"Shard one is yours. The manor never saw it coming.",
	"Two down. Voss is rattled and it shows.",
	"The manor is done. Voss moves everything to the harbor.",
	"Shard four. Jax found the old pier where he carved his name as a kid.",
	"The foreman gets his pension back. Voss gets a bad week.",
	"You are out before the roof comes down. Voss loses his warehouse.",
	"Shard seven. The alarms are screaming and nobody is stopping you.",
	"Shard eight. Voss's balcony is empty. Where did he go?",
	"Shard nine. Jax's old classmate wakes up with a headache and a great story.",
	"You are aboard the Black Heron. Voss does not know yet.",
	"The engines are yours. The crew sleeps. The harbor lights get closer.",
	"The Aurora Core is whole and the Black Heron sails into Port Hallow at dawn. Voss is finished. THE END.",
]

# --------------------------------------------------------------------- state
var phase: int = Phase.MENU
var is_host := false
var dedicated_server := false
var lobby_owner_id := -1
var my_id := 1
var players := {}
var guards: Array = []
var bullets: Array = []
var noises: Array = []
var fx: Array = []
var feed: Array = []
var items: Array = []
var team_value := [0, 0]
var hack_lock: Array = []
var hk_active := false
var hk_door := -1
var hk_stage := 0
var hk_stages := 4
var hk_lives := 3
var hk_strikes := 0
var hk_zone_mul := 1.0
var hk_slow := 1.0
var hk_pos := 0.0
var hk_dir := 1.0
var hk_zone_c := 0.5
var hk_zone_w := 0.15
var hk_speed := 0.8
var hk_flash := 0.0
var hk_flash_ok := true
var hk_method := 0
var hk_last := -1
var hk_seq: Array = []
var hk_seq_i := 0
var hk_seq_show := 0.0
var hk_time_left := 0.0
var hk_time_max := 1.0
var hk_wires: Array = []
var hk_targets: Array = []
var hk_cut: Array = []
var hk_cut_i := 0
var hk_bits := 4
var hk_target_num := 0
var hk_cur_num := 0
var hk_node := Vector2.ZERO
var hk_node_r := 24.0
var door_defs: Array = []
var door_open: Array = []
var hack_prog: Array = []
var door_tiles := {}
var hide_spots: Array = []
var solid := PackedByteArray()
var astar: AStarGrid2D
var exit_rects: Array = []
var spawn_tiles: Array = []
var guard_routes: Array = []
var decor: Array = []
var loot_home := Vector2.ZERO
var theme_id := 0
var lot_mask := PackedByteArray()
var lot_defs: Array = []
var tex_lot: Array = []
var tex_hedge_top: Image
var tex_hedge_face: Image
var town_lamps: Array = []
var town_junctions: Array = []
var glow: DrawLayer
var lot_gates: Array = []
var lot_facade: Array = []
var props: Array = []

var mode := 1                # 0 = versus, 1 = campaign
var mission := 0
var level_idx := 0
var best_mission := 0
var winner := -1
var tick := 0
var time_elapsed := 0.0
var story_t := 0.0
var alarm_t := 0.0
var my_sneak := false
var gw_active := false
var gw_veh := {}
var gw_vdata: Array = []
var veh_map: Array = []
var escape_active := false
var escape_t := 0.0
var lost_kind := 0
var gw_police := {}
var gw_traffic := {}
var gw_traffic_seq := 0
var gw_t0 := 0.0
var gw_tr_t := 0.0
var gw_obs: Array = []
var gw_dist := 0.0
var gw_kills := 0
var gw_steer := 0.0
var gw_throttle := 0.0
var gw_spawn_t := 0.0
var gw_id_seq := 0
var font: Font = ThemeDB.fallback_font

var tex_floor: Array = []
var tex_wall_top: Image
var tex_wall_face: Image
var tex_water: Image
var bg_tex: ImageTexture
var sprites := {}
var sounds := {}
var snd_players: Array = []
var snd_next := 0

var cam: Camera2D
var bg: DrawLayer
var fg: DrawLayer
var hud: DrawLayer
var hud_layer: CanvasLayer
var ui: CanvasLayer
var panel: PanelContainer
var menu_box: VBoxContainer
var lobby_box: VBoxContainer
var ip_edit: LineEdit
var status_lbl: Label
var host_btn: Button
var join_btn: Button
var start_btn: Button
var mode_btn: Button
var level_btn: Button
var team_btn: Button
var lobby_info: Label
var lobby_red: Label
var lobby_blue: Label



# =========================================================================
#  MOBILE TOUCH CONTROLS
# =========================================================================
var touch_enabled := false
var touch_joy_id := -1
var touch_joy_origin := Vector2.ZERO
var touch_joy_pos := Vector2.ZERO
var touch_aim_id := -1
var touch_aim_pos := Vector2.ZERO
var touch_buttons: Dictionary = {}
var touch_button_rects: Dictionary = {}
var touch_joy_vector := Vector2.ZERO

func _setup_touch_controls() -> void:
	touch_enabled = OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios") or (OS.has_feature("web") and DisplayServer.is_touchscreen_available())
	if touch_enabled:
		set_process_input(true)

func _touch_button_layout() -> Dictionary:
	var y := VIEW.y - 82.0
	return {
		"interact": Rect2(VIEW.x - 300.0, y - 76.0, 68.0, 62.0),
		"reload": Rect2(VIEW.x - 220.0, y - 76.0, 68.0, 62.0),
		"sneak": Rect2(VIEW.x - 140.0, y - 76.0, 68.0, 62.0),
		"noise": Rect2(VIEW.x - 300.0, y, 68.0, 62.0),
		"use_smoke": Rect2(VIEW.x - 220.0, y, 68.0, 62.0),
		"use_med": Rect2(VIEW.x - 140.0, y, 68.0, 62.0),
		"grab": Rect2(VIEW.x - 60.0, y, 54.0, 62.0)
	}

func _touch_hack_tap(p: Vector2) -> void:
	var cx := VIEW.x * 0.5
	var cy := VIEW.y * 0.5 - 40.0
	if hk_method == 2:
		var delta := p - Vector2(cx, cy + 18.0)
		if absf(delta.x) > absf(delta.y):
			_hack_seq_input(1 if delta.x > 0.0 else 3)
		else:
			_hack_seq_input(2 if delta.y > 0.0 else 0)
	elif hk_method == 3:
		var row := int(round((p.y - (cy - 30.0)) / 26.0))
		if row >= 0 and row < 4:
			_hack_wire(row)
	elif hk_method == 4:
		var gx := cx - float(hk_bits) * 34.0 + 4.0
		var idx := int(floor((p.x - gx) / 68.0))
		if p.y >= cy - 34.0 and p.y <= cy + 24.0 and idx >= 0 and idx < hk_bits:
			_hack_bit(idx)
	elif hk_method == 5:
		if p.distance_to(hk_node) <= hk_node_r:
			_hack_stage_ok()
		else:
			_hack_strike()

func _touch_action_tap(action: String) -> void:
	if phase == Phase.PLAYING:
		if action == "interact":
			if hk_active:
				_hack_lock_press()
			elif not _hack_try_start():
				_request_pickup()
		elif action == "noise":
			_try_noise()
		elif action == "grab":
			if is_host:
				_toggle_grab(my_id)
			else:
				rpc_grab.rpc_id(1)
		elif action == "use_smoke":
			if is_host:
				_use_item(my_id, 0)
			else:
				rpc_use.rpc_id(1, 0)
		elif action == "use_med":
			if is_host:
				_use_item(my_id, 1)
			else:
				rpc_use.rpc_id(1, 1)
	elif phase == Phase.GETAWAY and action == "grab":
		if is_host:
			_take_wheel(my_id)
		else:
			rpc_take_wheel.rpc_id(1)

func _input(event: InputEvent) -> void:
	if not touch_enabled:
		return
	var layout := _touch_button_layout()
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			var p := e.position
			var found := false
			if phase == Phase.PLAYING and hk_active:
				_touch_hack_tap(p)
				found = true
			for action in layout:
				if found:
					break
				var button_rect: Rect2 = layout[action]
				if button_rect.has_point(p):
					touch_buttons[e.index] = action
					if action == "sneak" or action == "reload":
						Input.action_press(action)
					else:
						_touch_action_tap(action)
					found = true
					break
			if not found and p.x < VIEW.x * 0.42 and p.y > VIEW.y * 0.48 and touch_joy_id == -1:
				touch_joy_id = e.index
				touch_joy_origin = p
				touch_joy_pos = p
				found = true
			elif not found and p.x > VIEW.x * 0.52 and p.y < VIEW.y - 165.0 and touch_aim_id == -1:
				touch_aim_id = e.index
				touch_aim_pos = p
				Input.action_press("fire")
				found = true
			if found:
				get_viewport().set_input_as_handled()
		else:
			if e.index == touch_joy_id:
				touch_joy_id = -1
				touch_joy_vector = Vector2.ZERO
			if e.index == touch_aim_id:
				touch_aim_id = -1
				Input.action_release("fire")
			if touch_buttons.has(e.index):
				var action: String = touch_buttons[e.index]
				if action == "sneak" or action == "reload":
					Input.action_release(action)
				touch_buttons.erase(e.index)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		if e.index == touch_joy_id:
			touch_joy_pos = e.position
			var delta := touch_joy_pos - touch_joy_origin
			touch_joy_vector = delta.limit_length(68.0) / 68.0
			get_viewport().set_input_as_handled()
		elif e.index == touch_aim_id:
			touch_aim_pos = e.position
			get_viewport().set_input_as_handled()

func _draw_touch_controls(c: Node2D) -> void:
	if not touch_enabled or phase == Phase.MENU or phase == Phase.LOBBY:
		return
	var joy_center := Vector2(130.0, VIEW.y - 130.0)
	c.draw_circle(joy_center, 76.0, Color(0.05, 0.08, 0.12, 0.42))
	c.draw_arc(joy_center, 76.0, 0.0, TAU, 48, Color(0.75, 0.85, 1.0, 0.55), 3.0)
	var knob := joy_center + touch_joy_vector * 52.0
	c.draw_circle(knob, 29.0, Color(0.35, 0.65, 0.95, 0.58))
	c.draw_arc(knob, 29.0, 0.0, TAU, 32, Color(0.9, 0.95, 1.0, 0.8), 2.0)
	for action in _touch_button_layout():
		var r: Rect2 = _touch_button_layout()[action]
		var active := touch_buttons.values().has(action)
		c.draw_rect(r, Color(0.08, 0.13, 0.2, 0.78) if not active else Color(0.18, 0.42, 0.55, 0.9), true)
		c.draw_rect(r, Color(0.65, 0.82, 1.0, 0.75), false, 2.0)
		var labels := {"interact":"USE", "reload":"RLD", "sneak":"SNEAK", "noise":"DECOY", "use_smoke":"SMOKE", "use_med":"MED", "grab":"F"}
		_txt_c(c, r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5 + 5.0, labels[action], 13, Color.WHITE, r.size.x)
	if touch_aim_id != -1:
		c.draw_circle(touch_aim_pos, 24.0, Color(1.0, 0.35, 0.2, 0.35))
		c.draw_arc(touch_aim_pos, 24.0, 0.0, TAU, 32, Color(1.0, 0.8, 0.65, 0.8), 2.0)

# =========================================================================
#  SETUP
# =========================================================================
func _ready() -> void:
	dedicated_server = OS.get_cmdline_user_args().has("--dedicated-server")
	randomize()
	_setup_window()
	_setup_input()
	_setup_touch_controls()
	_load_progress()
	bg = DrawLayer.new()
	bg.cb = _draw_bg
	bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(bg)
	fg = DrawLayer.new()
	fg.cb = _draw_fg
	fg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(fg)
	glow = DrawLayer.new()
	glow.cb = _draw_glow
	var gmat := CanvasItemMaterial.new()
	gmat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = gmat
	add_child(glow)
	hud_layer = CanvasLayer.new()
	hud_layer.layer = 2
	add_child(hud_layer)
	hud = DrawLayer.new()
	hud.cb = _draw_hud_layer
	hud_layer.add_child(hud)
	cam = Camera2D.new()
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = MAP_W
	cam.limit_bottom = MAP_H
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 14.0
	add_child(cam)
	cam.make_current()
	cam.position = Vector2(MAP_W * 0.5, MAP_H * 0.5)
	_build_sprites()
	_build_sounds()
	_load_level(0)
	_build_ui()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_set_phase(Phase.MENU)
	if dedicated_server:
		_start_dedicated_server()


func _start_dedicated_server() -> void:
	var port_text := OS.get_environment("GODOT_WS_PORT")
    var server_port := int(port_text) if port_text.is_valid_int() else 9081
	var ws_peer := WebSocketMultiplayerPeer.new()
	var err := ws_peer.create_server(server_port, "0.0.0.0")
	if err != OK:
		push_error("Shadow Heist dedicated server could not listen on port %d (error %d)." % [server_port, err])
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = ws_peer
	is_host = true
	lobby_owner_id = -1
	my_id = 1
	players.clear()
	mode = 1
	mission = 0
	level_idx = 0
	_set_phase(Phase.LOBBY)
	if ui != null:
		ui.visible = false
	print("SHADOW_HEIST_GAME_SERVER_READY port=%d max_players=%d" % [server_port, MAX_PLAYERS])


func _setup_window() -> void:
	var w := get_window()
	w.title = "Shadow Heist"
	w.content_scale_size = VIEW
	w.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	w.size = Vector2i(1152, 634)


func _setup_input() -> void:
	_add_key_action("left", [KEY_A, KEY_LEFT])
	_add_key_action("right", [KEY_D, KEY_RIGHT])
	_add_key_action("up", [KEY_W, KEY_UP])
	_add_key_action("down", [KEY_S, KEY_DOWN])
	_add_key_action("interact", [KEY_E])
	_add_key_action("sneak", [KEY_SHIFT])
	_add_key_action("noise", [KEY_SPACE])
	_add_key_action("reload", [KEY_R])
	_add_key_action("next_level", [KEY_N])
	_add_key_action("grab", [KEY_F])
	_add_key_action("wheel", [KEY_T])
	_add_key_action("hack_cancel", [KEY_X])
	_add_key_action("use_smoke", [KEY_Q])
	_add_key_action("use_med", [KEY_H])
	_add_key_action("w1", [KEY_1])
	_add_key_action("w2", [KEY_2])
	_add_key_action("w3", [KEY_3])
	_add_key_action("w4", [KEY_4])
	if not InputMap.has_action("fire"):
		InputMap.add_action("fire")
	var lmb := InputEventMouseButton.new()
	lmb.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("fire", lmb)
	var rmb := InputEventMouseButton.new()
	rmb.button_index = MOUSE_BUTTON_RIGHT
	InputMap.action_add_event("noise", rmb)


func _add_key_action(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k as Key
		InputMap.action_add_event(action, e)


func _load_progress() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		best_mission = clampi(int(cf.get_value("campaign", "best_mission", 0)), 0, CAMPAIGN_LEN - 1)


func _save_progress() -> void:
	var cf := ConfigFile.new()
	cf.set_value("campaign", "best_mission", best_mission)
	cf.save(SAVE_PATH)


# =========================================================================
#  SOUNDS (synthesised, no files)
# =========================================================================
func _build_sounds() -> void:
	for s in ["shot", "hit", "unlock", "alert", "pickup", "down", "click", "win", "slash"]:
		sounds[s] = _synth(s)
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		snd_players.append(p)


func _synth(kind: String) -> AudioStreamWAV:
	var rate := 22050
	var dur := 0.25
	if kind == "unlock" or kind == "alert":
		dur = 0.45
	elif kind == "pickup" or kind == "down":
		dur = 0.35
	elif kind == "click":
		dur = 0.06
	elif kind == "win":
		dur = 0.8
	elif kind == "hit":
		dur = 0.15
	elif kind == "slash":
		dur = 0.12
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / float(rate)
		var v := 0.0
		if kind == "shot":
			v = (randf() * 2.0 - 1.0) * exp(-t * 26.0) * 0.8 + sin(t * TAU * 85.0) * exp(-t * 18.0) * 0.5
		elif kind == "hit":
			v = sin(t * TAU * 150.0) * exp(-t * 22.0) * 0.7 + (randf() * 2.0 - 1.0) * exp(-t * 40.0) * 0.3
		elif kind == "unlock":
			var f := 520.0 if t < 0.15 else (780.0 if t < 0.3 else 1040.0)
			v = signf(sin(t * TAU * f)) * 0.22 * exp(-fmod(t, 0.15) * 5.0)
		elif kind == "alert":
			v = signf(sin(t * TAU * (880.0 if fmod(t, 0.2) < 0.1 else 660.0))) * 0.2 * (1.0 - t / dur)
		elif kind == "pickup":
			v = sin(t * TAU * (660.0 + t * 1400.0)) * exp(-t * 6.0) * 0.6
		elif kind == "down":
			v = (randf() * 2.0 - 1.0) * exp(-t * 9.0) * 0.4 + sin(t * TAU * 70.0) * exp(-t * 6.0) * 0.6
		elif kind == "click":
			v = sin(t * TAU * 1800.0) * exp(-t * 90.0) * 0.5
		elif kind == "slash":
			v = (randf() * 2.0 - 1.0) * sin(t / dur * PI) * 0.35
		elif kind == "win":
			var notes := [523.0, 659.0, 784.0, 1047.0]
			var idx := mini(int(t / 0.2), 3)
			v = sin(t * TAU * notes[idx]) * 0.4 * exp(-fmod(t, 0.2) * 4.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w


func _play(sname: String, vol: float = -6.0) -> void:
	if snd_players.is_empty() or not sounds.has(sname):
		return
	var p: AudioStreamPlayer = snd_players[snd_next % snd_players.size()]
	snd_next += 1
	p.stream = sounds[sname]
	p.volume_db = vol
	p.play()


# =========================================================================
#  CHARACTER SPRITES (generated pixel art)
# =========================================================================
func _box(img: Image, x: int, y: int, w: int, h: int, col: Color) -> void:
	img.fill_rect(Rect2i(x, y, w, h), col)
	if w >= 3 and h >= 3:
		img.fill_rect(Rect2i(x, y, w, 1), col.lightened(0.2))
		img.fill_rect(Rect2i(x, y + h - 1, w, 1), col.darkened(0.25))


func _rect(img: Image, x: int, y: int, w: int, h: int, col: Color) -> void:
	img.fill_rect(Rect2i(x, y, w, h), col)


func _outline(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var src: Image = img.duplicate()
	var oc := Color(0.04, 0.04, 0.07)
	for y in h:
		for x in w:
			if src.get_pixel(x, y).a > 0.0:
				continue
			var near := false
			if x > 0 and src.get_pixel(x - 1, y).a > 0.0:
				near = true
			elif x < w - 1 and src.get_pixel(x + 1, y).a > 0.0:
				near = true
			elif y > 0 and src.get_pixel(x, y - 1).a > 0.0:
				near = true
			elif y < h - 1 and src.get_pixel(x, y + 1).a > 0.0:
				near = true
			if near:
				img.set_pixel(x, y, oc)


func _palette(key: int) -> Dictionary:
	if key == 4:
		return {
			"kind": 1, "role": 0, "skin": Color(0.88, 0.7, 0.55), "torso": Color(0.13, 0.19, 0.38),
			"sleeve": Color(0.1, 0.15, 0.3), "pants": Color(0.07, 0.09, 0.17), "shoes": Color(0.05, 0.05, 0.06),
			"belt": Color(0.45, 0.35, 0.1), "hat": Color(0.1, 0.14, 0.28), "gold": Color(0.95, 0.8, 0.2),
			"hair": Color(0.25, 0.15, 0.08), "accent": Color.WHITE, "mask": Color.BLACK,
		}
	var team := key >> 1
	var role := key & 1
	var tc: Color = TEAM_COL[team]
	return {
		"kind": 0, "role": role, "skin": Color(0.9, 0.72, 0.56), "torso": tc.darkened(0.1),
		"sleeve": tc.darkened(0.3), "pants": Color(0.16, 0.17, 0.22), "shoes": Color(0.07, 0.07, 0.09),
		"belt": Color(0.08, 0.08, 0.1), "mask": Color(0.1, 0.1, 0.13), "accent": tc.lightened(0.25),
		"hat": Color.BLACK, "gold": Color.WHITE, "hair": Color.BLACK,
	}


func _char_fb(img: Image, back: bool, frame: int, pal: Dictionary) -> void:
	var ll := 0
	var rl := 0
	var la := 0
	var ra := 0
	if frame == 1:
		ll = -1
		rl = 1
		la = 1
		ra = -1
	elif frame == 2:
		ll = 1
		rl = -1
		la = -1
		ra = 1
	var skin: Color = pal.skin
	var kind: int = pal.kind
	var role: int = pal.role
	_box(img, 8, 21, 4, 7 + ll, pal.pants)
	_box(img, 13, 21, 4, 7 + rl, pal.pants)
	_box(img, 7, 28 + ll, 5, 2, pal.shoes)
	_box(img, 13, 28 + rl, 5, 2, pal.shoes)
	_box(img, 7, 12, 10, 10, pal.torso)
	_rect(img, 7, 19, 10, 1, pal.belt)
	_box(img, 4, 13 + la, 3, 7, pal.sleeve)
	_box(img, 17, 13 + ra, 3, 7, pal.sleeve)
	_box(img, 4, 20 + la, 3, 2, skin)
	_box(img, 17, 20 + ra, 3, 2, skin)
	if kind == 0:
		if role == 1 and not back:
			var vest := Color(0.22, 0.24, 0.28)
			_box(img, 8, 13, 8, 7, vest)
			_rect(img, 9, 17, 2, 2, vest.lightened(0.18))
			_rect(img, 13, 17, 2, 2, vest.lightened(0.18))
		if role == 0 and back:
			_box(img, 8, 13, 8, 7, Color(0.3, 0.34, 0.4))
			_rect(img, 11, 14, 2, 1, Color(0.4, 0.95, 1.0))
		_box(img, 7, 3, 10, 9, pal.mask)
		_rect(img, 7, 3, 10, 2, pal.accent)
		if not back:
			_rect(img, 8, 6, 8, 3, skin)
			_rect(img, 9, 7, 2, 1, Color(0.05, 0.05, 0.08))
			_rect(img, 13, 7, 2, 1, Color(0.05, 0.05, 0.08))
			if role == 0:
				_rect(img, 8, 6, 8, 2, Color(0.35, 0.9, 1.0))
				_rect(img, 9, 6, 2, 1, Color(0.85, 1.0, 1.0))
	else:
		if not back:
			_rect(img, 4, 16 + la, 3, 1, pal.gold)
			_rect(img, 17, 16 + ra, 3, 1, pal.gold)
			_rect(img, 13, 14, 2, 2, pal.gold)
			_rect(img, 11, 12, 2, 5, Color(0.05, 0.05, 0.1))
			_box(img, 7, 3, 10, 9, skin)
			_box(img, 7, 2, 10, 4, pal.hat)
			_rect(img, 6, 6, 12, 1, Color(0.05, 0.07, 0.15))
			_rect(img, 11, 3, 2, 2, pal.gold)
			_rect(img, 8, 7, 8, 2, Color(0.04, 0.04, 0.06))
			_rect(img, 9, 7, 2, 1, Color(0.4, 0.5, 0.7))
			_rect(img, 11, 10, 2, 1, skin.darkened(0.35))
		else:
			_box(img, 7, 3, 10, 9, pal.hair)
			_box(img, 7, 2, 10, 5, pal.hat)
			_rect(img, 7, 6, 10, 1, Color(0.05, 0.07, 0.15))


func _char_side(img: Image, frame: int, pal: Dictionary) -> void:
	var bx := 8
	var fx_ := 12
	var sh := 0
	if frame == 1:
		bx = 7
		fx_ = 13
		sh = 1
	elif frame == 2:
		bx = 9
		fx_ = 11
		sh = -1
	var skin: Color = pal.skin
	var kind: int = pal.kind
	var role: int = pal.role
	_box(img, bx, 21, 4, 7, (pal.pants as Color).darkened(0.15))
	_box(img, bx, 28, 5, 2, pal.shoes)
	_box(img, fx_, 21, 4, 7, pal.pants)
	_box(img, fx_, 28, 5, 2, pal.shoes)
	_box(img, 8, 12, 8, 10, pal.torso)
	_rect(img, 8, 19, 8, 1, pal.belt)
	_box(img, 9, 13, 3, 7, (pal.sleeve as Color).darkened(0.2))
	if kind == 0:
		if role == 1:
			_box(img, 9, 13, 6, 6, Color(0.22, 0.24, 0.28))
		else:
			_box(img, 7, 13, 3, 6, Color(0.3, 0.34, 0.4))
		_box(img, 8, 3, 9, 9, pal.mask)
		_rect(img, 8, 3, 9, 2, pal.accent)
		_rect(img, 12, 6, 5, 3, skin)
		_rect(img, 14, 7, 2, 1, Color(0.05, 0.05, 0.08))
		if role == 0:
			_rect(img, 12, 6, 5, 2, Color(0.35, 0.9, 1.0))
	else:
		_box(img, 8, 3, 9, 9, skin)
		_rect(img, 8, 6, 3, 5, pal.hair)
		_box(img, 8, 2, 9, 4, pal.hat)
		_rect(img, 8, 6, 11, 1, Color(0.05, 0.07, 0.15))
		_rect(img, 14, 3, 2, 2, pal.gold)
		_rect(img, 12, 7, 5, 2, Color(0.04, 0.04, 0.06))
		_rect(img, 14, 10, 2, 1, skin.darkened(0.35))
		_rect(img, 10, 16 + sh, 3, 1, pal.gold)
	_box(img, 11, 13 + sh, 4, 6, pal.sleeve)
	_box(img, 14, 19 + sh, 3, 2, skin)


func _build_sprites() -> void:
	for key in 5:
		var pal := _palette(key)
		var dirs: Array = []
		for dir in 3:
			var frames: Array = []
			for f in 3:
				var img := Image.create(24, 32, false, Image.FORMAT_RGBA8)
				img.fill(Color(0, 0, 0, 0))
				if dir == 2:
					_char_side(img, f, pal)
				else:
					_char_fb(img, dir == 1, f, pal)
				_outline(img)
				frames.append(ImageTexture.create_from_image(img))
			dirs.append(frames)
		sprites[key] = dirs


# =========================================================================
#  LEVELS  (72 x 40 tiles each, mirrored left <-> right)
# =========================================================================
func _level_data(i: int) -> Dictionary:
	if i == 0:
		return {
			"theme": 0,
			"ops": [
				["c", 1, 1, 12, 9], ["c", 14, 1, 14, 9], ["c", 29, 1, 14, 9], ["c", 13, 4, 1, 3], ["c", 28, 4, 1, 3],
				["c", 1, 11, 70, 3], ["c", 5, 10, 3, 1], ["c", 19, 10, 3, 1], ["c", 34, 10, 4, 1],
				["c", 1, 15, 14, 10], ["c", 16, 15, 12, 10], ["c", 29, 15, 14, 10], ["c", 15, 19, 1, 3], ["c", 28, 19, 1, 3],
				["c", 6, 14, 3, 1], ["c", 20, 14, 3, 1], ["c", 34, 14, 4, 1],
				["c", 1, 26, 70, 3], ["c", 6, 25, 3, 1], ["c", 20, 25, 3, 1], ["c", 34, 25, 4, 1],
				["c", 1, 30, 16, 9], ["c", 18, 30, 5, 9], ["c", 24, 30, 24, 9], ["c", 17, 33, 1, 3], ["c", 23, 33, 1, 3],
				["c", 7, 29, 3, 1], ["c", 19, 29, 3, 1],
				["b", 6, 4, 2, 2], ["b", 17, 3, 2, 2], ["b", 22, 6, 2, 2], ["b", 33, 3, 2, 2],
				["b", 4, 18, 3, 2], ["b", 9, 21, 2, 2], ["b", 19, 18, 6, 3], ["b", 32, 18, 2, 2], ["b", 35, 21, 2, 2],
				["b", 4, 33, 4, 2], ["b", 10, 35, 3, 2], ["b", 30, 32, 2, 2], ["b", 35, 35, 2, 2],
			],
			"doors": [{"tiles": [[23, 33], [23, 34], [23, 35]], "term": [16, 7]}],
			"guards": [
				{"pts": [[2, 12], [36, 12], [69, 12], [36, 12]], "mirror": false},
				{"pts": [[15, 2], [26, 2], [26, 8], [15, 8]], "mirror": true},
				{"pts": [[30, 2], [41, 2], [41, 8], [30, 8]], "mirror": false},
				{"pts": [[2, 16], [13, 16], [13, 23], [2, 23]], "mirror": true},
				{"pts": [[17, 16], [26, 16], [26, 23], [17, 23]], "mirror": true},
				{"pts": [[30, 16], [41, 16], [41, 23], [30, 23]], "mirror": false},
				{"pts": [[2, 27], [36, 27], [69, 27], [36, 27]], "mirror": false},
				{"pts": [[2, 31], [15, 31], [15, 37], [2, 37]], "mirror": true},
				{"pts": [[25, 31], [46, 31], [46, 37], [25, 37]], "mirror": false},
				{"pts": [[19, 31], [21, 37]], "mirror": true},
			],
			"hides": [[27, 1], [14, 9], [1, 16], [27, 16], [1, 37], [16, 31], [29, 9]],
			"spawns": [[3, 7], [4, 7]], "exit": [1, 1, 5, 4], "lot": [1, 1, 11, 9], "lot_gate": [12, 4, 1, 3], "vehicles": [[6, 3, 0], [3, 7, 1], [8, 7, 1]], "loot": Vector2(1152, 1104),
			"items": [[26, 31, 2, true], [26, 37, 2, true], [29, 35, 3, true], [36, 31, 5, false], [33, 37, 4, true], [20, 2, 4, true], [3, 22, 3, true], [26, 23, 1, true], [2, 35, 1, true], [36, 17, 2, false], [36, 5, 3, false], [20, 34, 5, true], [14, 8, 6, true], [2, 16, 7, true], [27, 22, 8, true], [3, 36, 9, true]],
			"decor": [[15, 2, 12, 7, Color(0.4, 0.1, 0.14)], [30, 15, 12, 9, Color(0.3, 0.14, 0.3)], [26, 31, 20, 7, Color(0.35, 0.28, 0.08)]],
		}
	if i == 1:
		return {
			"theme": 1,
			"ops": [
				["c", 1, 1, 10, 10], ["c", 1, 12, 10, 12], ["c", 1, 25, 10, 14], ["c", 4, 11, 3, 1], ["c", 4, 24, 3, 1],
				["c", 11, 4, 1, 3], ["c", 11, 16, 1, 3], ["c", 11, 30, 1, 3],
				["c", 12, 1, 48, 38],
				["b", 15, 3, 6, 2], ["b", 15, 8, 6, 2], ["b", 24, 3, 2, 7], ["b", 15, 14, 2, 8], ["b", 20, 14, 6, 2],
				["b", 20, 19, 2, 5], ["b", 15, 26, 6, 2], ["b", 24, 24, 2, 8], ["b", 15, 32, 6, 2], ["b", 19, 35, 6, 2],
				["b", 28, 14, 16, 12], ["c", 29, 15, 14, 10], ["c", 28, 19, 1, 3], ["b", 33, 17, 2, 2], ["b", 35, 22, 2, 2],
			],
			"doors": [{"tiles": [[28, 19], [28, 20], [28, 21]], "term": [3, 20]}],
			"guards": [
				{"pts": [[13, 2], [36, 2], [58, 2], [36, 2]], "mirror": false},
				{"pts": [[13, 37], [36, 37], [58, 37], [36, 37]], "mirror": false},
				{"pts": [[26, 13], [45, 13], [45, 26], [26, 26]], "mirror": false},
				{"pts": [[30, 16], [41, 16], [41, 23], [30, 23]], "mirror": false},
				{"pts": [[13, 6], [13, 31]], "mirror": true},
				{"pts": [[17, 11], [27, 11], [27, 12], [17, 12]], "mirror": true},
				{"pts": [[2, 13], [9, 13], [9, 22], [2, 22]], "mirror": true},
				{"pts": [[2, 26], [9, 26], [9, 37], [2, 37]], "mirror": true},
				{"pts": [[17, 29], [22, 29], [22, 34], [17, 34]], "mirror": true},
			],
			"hides": [[14, 12], [14, 22], [12, 2], [12, 37], [10, 2], [2, 14], [2, 27]],
			"spawns": [[3, 8], [4, 8]], "exit": [1, 1, 4, 4], "lot": [1, 1, 11, 10], "lot_gate": [12, 5, 1, 3], "vehicles": [[6, 3, 0], [3, 8, 1], [9, 8, 1]], "loot": Vector2(1152, 656),
			"items": [[30, 16, 2, true], [30, 23, 2, true], [31, 20, 3, true], [36, 16, 5, false], [33, 22, 4, true], [3, 15, 1, true], [8, 22, 3, true], [3, 30, 2, true], [8, 36, 1, true], [14, 6, 1, true], [22, 11, 4, true], [18, 30, 3, true], [22, 34, 2, true], [14, 20, 6, true], [2, 13, 7, true], [9, 14, 8, true], [9, 37, 9, true]],
			"decor": [[29, 15, 14, 10, Color(0.3, 0.26, 0.08)]],
		}
	if i == 2:
		return {
			"theme": 2,
			"ops": [
				["c", 1, 1, 70, 3], ["c", 1, 36, 70, 3], ["c", 1, 4, 3, 32],
				["c", 5, 5, 16, 14], ["c", 5, 21, 16, 14], ["c", 11, 19, 3, 2], ["c", 4, 10, 1, 3], ["c", 4, 26, 1, 3],
				["c", 22, 5, 28, 29], ["c", 21, 9, 1, 3], ["c", 21, 28, 1, 3], ["c", 34, 4, 4, 1], ["c", 34, 34, 4, 2],
				["b", 29, 13, 14, 12], ["c", 30, 14, 12, 10], ["c", 29, 18, 1, 3], ["b", 35, 16, 2, 2],
				["b", 8, 8, 2, 6], ["b", 12, 8, 2, 6], ["b", 16, 8, 2, 6],
				["b", 8, 24, 3, 3], ["b", 14, 24, 3, 3], ["b", 8, 30, 3, 3], ["b", 14, 30, 3, 3],
				["b", 25, 8, 2, 2], ["b", 25, 28, 2, 2], ["b", 35, 7, 2, 2], ["b", 35, 31, 2, 2],
			],
			"doors": [{"tiles": [[29, 18], [29, 19], [29, 20]], "term": [7, 16]}],
			"guards": [
				{"pts": [[8, 2], [36, 2], [63, 2], [36, 2]], "mirror": false},
				{"pts": [[8, 37], [36, 37], [63, 37], [36, 37]], "mirror": false},
				{"pts": [[23, 6], [48, 6], [48, 11], [23, 11]], "mirror": false},
				{"pts": [[23, 27], [48, 27], [48, 32], [23, 32]], "mirror": false},
				{"pts": [[6, 6], [19, 6], [19, 17], [6, 17]], "mirror": true},
				{"pts": [[6, 22], [19, 22], [19, 33], [6, 33]], "mirror": true},
				{"pts": [[31, 15], [40, 15], [40, 22], [31, 22]], "mirror": false},
				{"pts": [[24, 14], [24, 24]], "mirror": true},
				{"pts": [[2, 10], [2, 32]], "mirror": true},
			],
			"hides": [[5, 5], [20, 18], [5, 22], [20, 33], [22, 12], [22, 29], [2, 20]],
			"spawns": [[2, 6], [3, 6]], "exit": [1, 1, 5, 3], "lot": [1, 1, 11, 10], "lot_gate": [12, 1, 1, 3], "vehicles": [[6, 3, 0], [3, 8, 1], [9, 8, 1]], "loot": Vector2(1152, 624),
			"items": [[31, 15, 2, true], [31, 22, 2, true], [36, 22, 5, false], [34, 19, 3, true], [6, 10, 1, true], [19, 12, 3, true], [6, 26, 1, true], [18, 31, 4, true], [24, 20, 2, true], [36, 12, 4, false], [36, 28, 5, false], [30, 2, 1, true], [6, 8, 7, true], [19, 16, 8, true], [19, 22, 6, true], [6, 33, 9, true]],
			"decor": [[30, 14, 12, 10, Color(0.5, 0.07, 0.12)], [5, 5, 16, 14, Color(0.15, 0.18, 0.4)], [5, 21, 16, 14, Color(0.1, 0.3, 0.2)]],
		}
	return {
		"theme": 3,
		"ops": [
			["c", 4, 14, 64, 12], ["c", 1, 16, 3, 8],
			["c", 6, 5, 12, 7], ["c", 19, 5, 10, 7], ["c", 30, 4, 12, 8], ["c", 18, 7, 1, 3], ["c", 29, 7, 1, 3],
			["c", 10, 12, 3, 2], ["c", 22, 12, 3, 2],
			["c", 6, 28, 12, 7], ["c", 19, 28, 10, 7], ["c", 30, 27, 12, 9], ["c", 18, 30, 1, 3], ["c", 29, 30, 1, 3],
			["c", 10, 26, 3, 2], ["c", 22, 26, 3, 2], ["c", 34, 26, 4, 1],
			["b", 9, 15, 4, 2], ["b", 9, 23, 4, 2], ["b", 15, 17, 2, 6], ["b", 20, 15, 5, 2], ["b", 20, 23, 5, 2], ["b", 26, 19, 3, 2],
			["b", 9, 8, 2, 2], ["b", 13, 6, 2, 2], ["b", 21, 8, 5, 2], ["b", 35, 9, 2, 2],
			["b", 8, 30, 6, 2], ["b", 21, 30, 2, 2], ["b", 25, 32, 2, 2], ["b", 33, 29, 2, 2], ["b", 35, 32, 2, 2],
		],
		"doors": [{"tiles": [[29, 7], [29, 8], [29, 9]], "term": [8, 32]}],
		"guards": [
			{"pts": [[5, 14], [36, 14], [66, 14], [36, 14]], "mirror": false},
			{"pts": [[5, 25], [36, 25], [66, 25], [36, 25]], "mirror": false},
			{"pts": [[31, 5], [40, 5], [40, 10], [31, 10]], "mirror": false},
			{"pts": [[31, 28], [40, 28], [40, 34], [31, 34]], "mirror": false},
			{"pts": [[6, 20], [30, 20]], "mirror": true},
			{"pts": [[7, 6], [16, 6], [16, 10], [7, 10]], "mirror": true},
			{"pts": [[20, 6], [27, 6], [27, 10], [20, 10]], "mirror": true},
			{"pts": [[7, 29], [16, 29], [16, 33], [7, 33]], "mirror": true},
			{"pts": [[20, 29], [27, 29], [27, 33], [20, 33]], "mirror": true},
		],
		"hides": [[4, 14], [4, 25], [6, 5], [17, 11], [19, 5], [28, 11], [6, 34], [17, 34], [19, 34], [28, 28]],
		"spawns": [[3, 18], [3, 21]], "exit": [1, 16, 4, 8], "lot": [1, 14, 11, 12], "lot_gate": [12, 18, 1, 4], "vehicles": [[6, 17, 0], [3, 22, 1], [9, 22, 1]], "loot": Vector2(1152, 240),
		"items": [[31, 5, 2, true], [31, 10, 3, true], [36, 5, 5, false], [33, 8, 4, true], [7, 9, 3, true], [16, 8, 1, true], [27, 8, 1, true], [12, 20, 2, true], [36, 17, 4, false], [16, 31, 1, true], [27, 30, 3, true], [32, 33, 2, true], [36, 28, 5, false], [8, 6, 7, true], [17, 6, 8, true], [28, 6, 6, true], [7, 33, 9, true]],
		"decor": [[31, 5, 10, 6, Color(0.12, 0.2, 0.35)]],
	}


func _mt(t: Vector2i) -> Vector2i:
	return Vector2i(COLS - 1 - t.x, t.y)


func _carve(x: int, y: int, w: int, h: int) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			solid[yy * COLS + xx] = 0


func _block(x: int, y: int, w: int, h: int) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			solid[yy * COLS + xx] = 1


func _apply_op(kind: String, x: int, y: int, w: int, h: int) -> void:
	var mx := COLS - x - w
	if kind == "c":
		_carve(x, y, w, h)
		_carve(mx, y, w, h)
	else:
		_block(x, y, w, h)
		_block(mx, y, w, h)
		if w * h <= 20:
			props.append([x, y, w, h])
			if mx != x:
				props.append([mx, y, w, h])


func _load_level(idx: int) -> void:
	level_idx = idx
	var d := _level_data(idx)
	theme_id = d["theme"]
	solid.resize(COLS * ROWS)
	solid.fill(1)
	props.clear()
	for op in d["ops"]:
		_apply_op(op[0], op[1] + LEVEL_OFFSET, op[2], op[3], op[4])
	# the parking lot outside the building (left strip, mirrored to the right strip)
	lot_mask.resize(COLS * ROWS)
	lot_mask.fill(0)
	lot_gates.clear()
	lot_facade.clear()
	var lt: Array = d["lot"]
	var lg: Array = d["lot_gate"]
	_apply_op("c", lt[0], lt[1], lt[2], lt[3])
	_apply_op("c", lg[0], lg[1], lg[2], lg[3])
	for ly in range(lt[1], lt[1] + lt[3]):
		for lx in range(lt[0], lt[0] + lt[2]):
			lot_mask[ly * COLS + lx] = 1
			lot_mask[ly * COLS + (COLS - 1 - lx)] = 1
	lot_gates.append(Rect2(lg[0] * TILE, lg[1] * TILE, lg[2] * TILE, lg[3] * TILE))
	lot_gates.append(Rect2((COLS - lg[0] - lg[2]) * TILE, lg[1] * TILE, lg[2] * TILE, lg[3] * TILE))
	lot_facade = [lt[0] + lt[2], COLS - 1 - (lt[0] + lt[2])]
	lot_defs.clear()
	lot_defs.append([lt[0], lt[1], lt[2], lt[3]])
	lot_defs.append([COLS - lt[0] - lt[2], lt[1], lt[2], lt[3]])

	door_defs.clear()
	door_tiles.clear()
	door_open.clear()
	hack_prog.clear()
	hack_lock.clear()
	for team in 2:
		for dd in d["doors"]:
			var tiles: Array = []
			for t in dd["tiles"]:
				var tv := Vector2i(t[0] + LEVEL_OFFSET, t[1])
				tiles.append(tv if team == 0 else _mt(tv))
			var term := Vector2i(dd["term"][0] + LEVEL_OFFSET, dd["term"][1])
			if team == 1:
				term = _mt(term)
			var di := door_defs.size()
			door_defs.append({"tiles": tiles, "term": term, "team": team, "name": "%s gate" % TEAM_NAME[team]})
			door_open.append(false)
			hack_prog.append(0.0)
			hack_lock.append(0.0)
			for t2 in tiles:
				door_tiles[t2] = di

	guard_routes.clear()
	for e in d["guards"]:
		var pts: Array = []
		for p in e["pts"]:
			pts.append(Vector2i(p[0] + LEVEL_OFFSET, p[1]))
		guard_routes.append(pts)
		if e["mirror"]:
			var mp: Array = []
			for p2 in pts:
				mp.append(_mt(p2))
			guard_routes.append(mp)

	hide_spots.clear()
	for h in d["hides"]:
		var ht := Vector2i(h[0] + LEVEL_OFFSET, h[1])
		hide_spots.append(tile_center(ht))
		hide_spots.append(tile_center(_mt(ht)))

	var s0: Array = []
	var s1: Array = []
	for s in d["spawns"]:
		s0.append(Vector2i(s[0] + LEVEL_OFFSET, s[1]))
		s1.append(_mt(Vector2i(s[0] + LEVEL_OFFSET, s[1])))
	spawn_tiles = [s0, s1]
	var ex: Array = d["exit"]
	var exx: int = ex[0] + LEVEL_OFFSET
	exit_rects = [
		Rect2(exx * TILE, ex[1] * TILE, ex[2] * TILE, ex[3] * TILE),
		Rect2((COLS - exx - ex[2]) * TILE, ex[1] * TILE, ex[2] * TILE, ex[3] * TILE),
	]
	loot_home = (d["loot"] as Vector2) + Vector2(LEVEL_OFFSET * TILE, 0)
	items.clear()
	items.append({"kind": 0, "pos": loot_home, "home": loot_home, "state": ItemState.FLOOR, "carrier": -1, "uses": 1})
	for it in d["items"]:
		var itile := Vector2i(it[0] + LEVEL_OFFSET, it[1])
		var ipos := tile_center(itile)
		items.append({"kind": it[2], "pos": ipos, "home": ipos, "state": ItemState.FLOOR, "carrier": -1, "uses": int(ITEM_TYPES[it[2]].get("uses", 1))})
		if it[3]:
			var mpos := tile_center(_mt(itile))
			items.append({"kind": it[2], "pos": mpos, "home": mpos, "state": ItemState.FLOOR, "carrier": -1, "uses": int(ITEM_TYPES[it[2]].get("uses", 1))})
	veh_map.clear()
	for vd in d["vehicles"]:
		var vt := Vector2i(vd[0], vd[1])
		var seat_n := 4 if vd[2] == 0 else 2
		var seat_list := []
		for s_i in seat_n:
			seat_list.append(-1)
		veh_map.append({"kind": vd[2], "pos": tile_center(vt), "seats": seat_list})
	team_value = [0, 0]
	decor.clear()
	for r in d["decor"]:
		var rx: int = r[0] + LEVEL_OFFSET
		decor.append([rx, r[1], r[2], r[3], r[4]])
		decor.append([COLS - rx - r[2], r[1], r[2], r[3], r[4]])
	_build_astar()
	_make_tiles(theme_id)
	_render_bg()
	if bg != null:
		bg.queue_redraw()


func _build_astar() -> void:
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, COLS, ROWS)
	astar.cell_size = Vector2(TILE, TILE)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.update()
	for y in ROWS:
		for x in COLS:
			if solid[y * COLS + x] == 1:
				astar.set_point_solid(Vector2i(x, y), true)
	for d in door_defs:
		for t in d["tiles"]:
			astar.set_point_solid(t, true)


func tile_center(t: Vector2i) -> Vector2:
	return Vector2(t.x * TILE + TILE * 0.5, t.y * TILE + TILE * 0.5)


func world_to_tile(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / TILE)), int(floor(p.y / TILE)))


func _base_solid(tx: int, ty: int) -> bool:
	if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS:
		return true
	return solid[ty * COLS + tx] == 1


func _is_solid(tx: int, ty: int) -> bool:
	if _base_solid(tx, ty):
		return true
	var key := Vector2i(tx, ty)
	if door_tiles.has(key):
		return not door_open[door_tiles[key]]
	return false


func _collides(p: Vector2) -> bool:
	var x0 := int(floor((p.x - PLAYER_R) / TILE))
	var x1 := int(floor((p.x + PLAYER_R) / TILE))
	var y0 := int(floor((p.y - PLAYER_R) / TILE))
	var y1 := int(floor((p.y + PLAYER_R) / TILE))
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if _is_solid(tx, ty):
				return true
	return false


func _move(pos: Vector2, d: Vector2) -> Vector2:
	var np := pos
	np.x += d.x
	if _collides(np):
		np.x = pos.x
	np.y += d.y
	if _collides(np):
		np.y = pos.y
	return np


func _wall_px(p: Vector2) -> bool:
	var t := world_to_tile(p)
	return _base_solid(t.x, t.y)


func _los(a: Vector2, b: Vector2) -> bool:
	var n := int(a.distance_to(b) / 8.0)
	for i in range(1, n + 1):
		if _wall_px(a.lerp(b, float(i) / float(n))):
			return false
	return true


func _ray_len(from: Vector2, dir: Vector2, max_len: float) -> float:
	var d := 6.0
	while d < max_len:
		if _wall_px(from + dir * d):
			return d - 3.0
		d += 6.0
	return max_len


func _nearest_open_tile(t: Vector2i) -> Vector2i:
	if not _is_solid(t.x, t.y):
		return t
	for r in range(1, 6):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var n := Vector2i(t.x + dx, t.y + dy)
				if not _is_solid(n.x, n.y):
					return n
	return t


# ------------------------------------------------------------ background art
func _floor_pixel(th: int, v: int, x: int, y: int, rng: RandomNumberGenerator) -> Color:
	var n := rng.randf_range(-0.018, 0.018)
	if th == 0:
		var plank := y >> 3
		var off := ((plank + v) % 2) * 8
		var base := 0.30 + float((plank * 3 + v * 5) % 5) * 0.012
		var wc := Color(base * 1.25, base * 0.78, base * 0.5)
		if y % 8 == 0 or (x + off) % 16 == 0:
			wc = wc.darkened(0.35)
		elif y % 8 == 1:
			wc = wc.lightened(0.06)
		return Color(wc.r + n, wc.g + n, wc.b + n)
	if th == 1:
		var g := 0.31 + n
		if x == 0 or y == 0:
			g -= 0.07
		elif x == 1 or y == 1:
			g += 0.03
		if rng.randf() < 0.015:
			g -= 0.08
		return Color(g, g * 1.02, g * 1.06)
	if th == 2:
		var chk := ((x >> 4) + (y >> 4) + v) % 2
		var m := 0.5 if chk == 0 else 0.4
		var mc := Color(m, m * 0.97, m * 1.1)
		if x % 16 == 0 or y % 16 == 0:
			mc = mc.darkened(0.3)
		if (x + y * 2 + v * 7) % 23 == 0:
			mc = mc.lightened(0.12)
		return Color(mc.r + n, mc.g + n, mc.b + n)
	var sg := 0.27 + n
	if x % 16 == 0 or y % 16 == 0:
		sg -= 0.07
	if (x % 16 == 2 or x % 16 == 13) and (y % 16 == 2 or y % 16 == 13):
		sg += 0.13
	if (x + v * 5) % 32 < 2:
		sg += 0.02
	return Color(sg * 0.92, sg, sg * 1.16)


func _wall_pixel(th: int, face: bool, x: int, y: int, rng: RandomNumberGenerator) -> Color:
	var n := rng.randf_range(-0.012, 0.012)
	var col := Color(0.2, 0.2, 0.25)
	if th == 0:
		col = Color(0.24, 0.13, 0.2)
		if face:
			var row := y >> 3
			var off := (row % 2) * 8
			if y % 8 == 0 or (x + off) % 16 == 0:
				col = Color(0.12, 0.07, 0.11)
			else:
				col = col.darkened(0.15)
		else:
			if x % 8 < 2:
				col = col.lightened(0.08)
			if y < 2:
				col = col.lightened(0.18)
	elif th == 1:
		col = Color(0.36, 0.38, 0.42)
		if x % 6 < 2:
			col = col.darkened(0.15)
		if face:
			col = col.darkened(0.3)
			if y > 26:
				col = col.darkened(0.3)
	elif th == 2:
		col = Color(0.14, 0.1, 0.17)
		if face:
			col = col.darkened(0.2)
			if y == 3 or y == 28:
				col = Color(0.75, 0.6, 0.2)
			elif y % 8 == 0:
				col = col.lightened(0.08)
		else:
			if y < 2 or x < 1:
				col = Color(0.75, 0.6, 0.2)
	else:
		col = Color(0.3, 0.24, 0.22)
		if (x % 16 == 3 or x % 16 == 12) and (y % 16 == 3 or y % 16 == 12):
			col = col.lightened(0.25)
		if x % 16 == 0 or y % 16 == 0:
			col = col.darkened(0.3)
		if face:
			col = col.darkened(0.3)
			if (x * 3 + y) % 11 == 0:
				col = Color(0.4, 0.2, 0.1)
	return Color(col.r + n, col.g + n, col.b + n)


func _paint_rug(img: Image, r: Array) -> void:
	var rc := Rect2i(int(r[0]) * TILE, int(r[1]) * TILE, int(r[2]) * TILE, int(r[3]) * TILE)
	var col: Color = r[4]
	img.fill_rect(rc, col.darkened(0.35))
	img.fill_rect(Rect2i(rc.position + Vector2i(4, 4), rc.size - Vector2i(8, 8)), col)
	img.fill_rect(Rect2i(rc.position + Vector2i(8, 8), rc.size - Vector2i(16, 16)), col.darkened(0.15))
	var sx := rc.position.x + 12
	while sx < rc.position.x + rc.size.x - 12:
		img.fill_rect(Rect2i(sx, rc.position.y + 12, 2, rc.size.y - 24), col.lightened(0.12))
		sx += 8


func _any_open_near(x: int, y: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := x + dx
			var ny := y + dy
			if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS and solid[ny * COLS + nx] == 0:
				return true
	return false


# =========================================================================
#  UI (menu + lobby)
# =========================================================================
func _mk_label(t: String, size: int = 16, centered: bool = true) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	if centered:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _mk_button(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.pressed.connect(cb)
	return b


func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 5
	add_child(ui)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(center)
	panel = PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 26)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(540, 0)
	box.add_theme_constant_override("separation", 9)
	margin.add_child(box)
	box.add_child(_mk_label("SHADOW HEIST", 46))
	box.add_child(_mk_label("Four friends. One stolen harbor. A 12-mission story + 2-team versus.", 14))
	box.add_child(HSeparator.new())

	menu_box = VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 9)
	box.add_child(menu_box)
	var story := _mk_label("Maya, Jax, Tess and Rook grew up in Port Hallow. Dr. Voss took their harbor and hid the nine pieces of his Aurora Core across the coast. The crew is taking them all back.", 14)
	story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_box.add_child(story)
	host_btn = _mk_button("HOST A GAME", _on_host_pressed)
	menu_box.add_child(host_btn)
	menu_box.add_child(HSeparator.new())
	menu_box.add_child(_mk_label("Server address (PC: IP, browser: WebSocket URL):", 14))
	ip_edit = LineEdit.new()
	ip_edit.text = "" if OS.has_feature("web") else "127.0.0.1"
	ip_edit.placeholder_text = "wss://your-multiplayer-server.example" if OS.has_feature("web") else "127.0.0.1"
	ip_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_box.add_child(ip_edit)
	join_btn = _mk_button("JOIN ONLINE GAME", _on_join_pressed)
	menu_box.add_child(join_btn)
	if OS.has_feature("web"):
		host_btn.text = "PLAY OFFLINE CAMPAIGN"
		join_btn.disabled = false
		join_btn.text = "JOIN ONLINE GAME"
	status_lbl = _mk_label("", 14)
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_box.add_child(status_lbl)
	var help := _mk_label("WASD move | mouse aim | click attack | 1/2/3 weapon | R reload | Shift sneak\nE hack / pick up / revive | F drag a body | Q smoke | H medkit | 4 lighter | Space decoy", 13)
	help.modulate = Color(1, 1, 1, 0.65)
	menu_box.add_child(help)

	lobby_box = VBoxContainer.new()
	lobby_box.add_theme_constant_override("separation", 9)
	box.add_child(lobby_box)
	lobby_info = _mk_label("", 14)
	lobby_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lobby_box.add_child(lobby_info)
	mode_btn = _mk_button("", _on_mode_pressed)
	lobby_box.add_child(mode_btn)
	level_btn = _mk_button("", _on_level_pressed)
	lobby_box.add_child(level_btn)
	team_btn = _mk_button("Switch team", _on_team_pressed)
	lobby_box.add_child(team_btn)
	lobby_box.add_child(HSeparator.new())
	lobby_red = _mk_label("", 15, false)
	lobby_red.modulate = Color(1.0, 0.55, 0.55)
	lobby_box.add_child(lobby_red)
	lobby_blue = _mk_label("", 15, false)
	lobby_blue.modulate = Color(0.55, 0.75, 1.0)
	lobby_box.add_child(lobby_blue)
	lobby_box.add_child(HSeparator.new())
	start_btn = _mk_button("START", _on_start_pressed)
	lobby_box.add_child(start_btn)
	lobby_box.add_child(_mk_button("Leave", func(): _to_menu("")))


func _set_phase(p: int) -> void:
	phase = p
	panel.visible = (p == Phase.MENU or p == Phase.LOBBY)
	menu_box.visible = (p == Phase.MENU)
	lobby_box.visible = (p == Phase.LOBBY)
	if p == Phase.PLAYING or p == Phase.GETAWAY:
		get_viewport().gui_release_focus()
	var road := gw_active and (p == Phase.GETAWAY or p == Phase.LOST or p == Phase.WON)
	if bg != null:
		bg.visible = not road
	if cam != null:
		if road:
			cam.limit_left = 0
			cam.limit_right = TOWN_W
			cam.limit_top = 0
			cam.limit_bottom = TOWN_H
			cam.zoom = Vector2(0.6, 0.6)
		else:
			cam.limit_left = 0
			cam.limit_top = 0
			cam.limit_right = MAP_W
			cam.limit_bottom = MAP_H
			cam.zoom = Vector2.ONE


func _local_ips() -> String:
	var out := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	return ", ".join(out)


func _cur_level() -> int:
	return int(floor(mission / 3.0)) if mode == 1 else level_idx


func _tier() -> int:
	return int(floor(mission / 3.0)) if mode == 1 else 1


func _sub() -> int:
	return (mission % 3) if mode == 1 else 0


func _refresh_lobby() -> void:
	var camp := mode == 1
	var head := "LOBBY (%d/%d)  -  more players = more guards. Everyone rolls a random buff at the start.\n" % [players.size(), MAX_PLAYERS]
	if is_host:
		if OS.has_feature("web"):
			head += "Offline browser campaign. Online rooms are joined through the WebSocket server URL."
		else:
			head += "Friends join with: %s   (UDP port %d)" % [_local_ips(), PORT]
	else:
		if my_id == lobby_owner_id:
			head += "You are the room leader. Start the mission when everyone is ready."
		else:
			head += "Connected. Waiting for the room leader to start..."
	lobby_info.text = head
	mode_btn.visible = is_host
	mode_btn.text = "Mode: STORY CAMPAIGN (co-op vs guards)" if camp else "Mode: TEAM VERSUS (Red vs Blue)"
	level_btn.visible = is_host
	if camp:
		level_btn.text = "Mission %d/%d: %s  (click to change)" % [mission + 1, CAMPAIGN_LEN, CAMP_TITLES[mission]]
	else:
		level_btn.text = "Arena: %s  (click to change)" % LEVEL_NAMES[level_idx]
	team_btn.visible = not camp
	start_btn.visible = is_host or my_id == lobby_owner_id
	start_btn.text = "START MISSION" if camp else "START MATCH"
	var ids := players.keys()
	ids.sort_custom(func(a, b): return players[a].idx < players[b].idx)
	var red := PackedStringArray([("CREW" if camp else "RED TEAM")])
	var blue := PackedStringArray(["BLUE TEAM"])
	for id in ids:
		var p = players[id]
		var you := "  (you)" if id == my_id else ""
		var line := "   %s - buff rolled at start%s" % [_pname(id), you]
		if p.team == 0:
			red.append(line)
		else:
			blue.append(line)
	lobby_red.text = "\n".join(red)
	lobby_blue.text = "\n".join(blue)
	lobby_blue.visible = not camp


func _on_host_pressed() -> void:
	if OS.has_feature("web"):
		# Browsers cannot use ENet/UDP. Run the single-player campaign locally.
		var offline_peer := OfflineMultiplayerPeer.new()
		multiplayer.multiplayer_peer = offline_peer
		is_host = true
		lobby_owner_id = 1
		my_id = 1
		players.clear()
		players[1] = _new_player(0)
		_assign_roles()
		_set_phase(Phase.LOBBY)
		_refresh_lobby()
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		status_lbl.text = "Could not host (error %d). Is port %d already in use?" % [err, PORT]
		return
	multiplayer.multiplayer_peer = peer
	is_host = true
	lobby_owner_id = 1
	my_id = 1
	players.clear()
	players[1] = _new_player(0)
	_assign_roles()
	_set_phase(Phase.LOBBY)
	_refresh_lobby()

func _on_join_pressed() -> void:
	var address := ip_edit.text.strip_edges()

	if address == "":
		if OS.has_feature("web"):
			status_lbl.text = "Enter the multiplayer server URL (wss://...)."
			return
		address = "127.0.0.1"

	if not address.begins_with("wss://") and not address.begins_with("ws://"):
		status_lbl.text = "Enter a valid WebSocket URL."
		return

	if OS.has_feature("web") and address.begins_with("ws://"):
		status_lbl.text = "Browser multiplayer requires a secure wss:// URL."
		return

	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(address)

	if err != OK:
		status_lbl.text = "Could not start WebSocket connection (error %d)." % err
		return

	multiplayer.multiplayer_peer = peer
	is_host = false
	host_btn.disabled = true
	join_btn.disabled = true
	status_lbl.text = "Connecting to %s ..." % address


func _on_start_pressed() -> void:
	if phase != Phase.LOBBY:
		return
	if is_host:
		_server_start_round()
	elif my_id == lobby_owner_id:
		rpc_request_start.rpc_id(1)


func _on_mode_pressed() -> void:
	if not is_host:
		return
	mode = 1 - mode
	_rebalance_teams()
	_load_level(_cur_level())
	_broadcast_lobby()


func _on_level_pressed() -> void:
	if not is_host:
		return
	if mode == 1:
		mission = (mission + 1) % (best_mission + 1)
	else:
		level_idx = (level_idx + 1) % LEVEL_COUNT
	_load_level(_cur_level())
	_broadcast_lobby()


func _on_team_pressed() -> void:
	if is_host:
		_switch_team(1)
	else:
		rpc_switch_team.rpc_id(1)


func _to_menu(text: String) -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	is_host = false
	lobby_owner_id = -1
	players.clear()
	guards.clear()
	noises.clear()
	bullets.clear()
	status_lbl.text = text
	host_btn.disabled = false
	join_btn.disabled = false
	_set_phase(Phase.MENU)


# =========================================================================
#  TEAMS / PLAYERS
# =========================================================================
func _new_player(team: int) -> Dictionary:
	return {
		"team": team, "idx": 0, "role": 0, "buff": 0, "silencer": false, "cigs": 0, "lighter": false, "fuel": 0.0, "meds": 0, "flame_t": 0.0, "calm": 0.0, "seated": -1, "seat": -1, "veh": -1, "out": false, "pos": Vector2.ZERO, "rpos": Vector2.ZERO,
		"aim": PI * 0.5, "raim": PI * 0.5, "hp": MAX_HP, "caught": false, "imm": 0.0,
		"interact": false, "sneak": false, "fire": false, "want_reload": false,
		"weapon": 0, "last_weapon": 0, "ammo": 10, "ammo2": 4, "drag": -1,
		"cd": 0.0, "rescue": 0.0, "reload": 0.0, "fire_cd": 0.0,
		"kills": 0, "down_t": 0.0, "since_hit": 99.0,
		"anim": 0.0, "moving": false, "hurt": 0.0,
	}


func _assign_roles() -> void:
	for t in 2:
		var ids := []
		for id in players:
			if players[id].team == t:
				ids.append(id)
		ids.sort()
		for i in ids.size():
			players[ids[i]].idx = i


func _team_count(t: int) -> int:
	var n := 0
	for id in players:
		if players[id].team == t:
			n += 1
	return n


func _rebalance_teams() -> void:
	var ids := players.keys()
	ids.sort()
	for i in ids.size():
		players[ids[i]].team = 0 if mode == 1 else (i % 2)
	_assign_roles()


func _switch_team(id: int) -> void:
	if mode == 1 or not players.has(id):
		return
	var other: int = 1 - int(players[id].team)
	if _team_count(other) >= 2:
		return
	players[id].team = other
	_assign_roles()
	_broadcast_lobby()


func _pname(id: int) -> String:
	if not players.has(id):
		return "Someone"
	var p = players[id]
	if mode == 1:
		return CREW_NAMES[mini(p.idx, 3)]
	return "%s %d" % [TEAM_NAME[p.team], p.idx + 1]


func _spawn_world(team: int, idx: int) -> Vector2:
	var tiles: Array = spawn_tiles[team]
	var base := tile_center(tiles[mini(idx, 1)])
	return base + Vector2(0, (idx >> 1) * 24.0)


func _wep_mag(p: Dictionary) -> int:
	if p.weapon == 2:
		return 4
	return 10 + int(BUFFS[p.buff].mag)


func _reload_time(p: Dictionary) -> float:
	if p.weapon == 2:
		return 1.8 * float(BUFFS[p.buff].reload)
	return 1.4 * float(BUFFS[p.buff].reload)


func _bullet_dmg(p: Dictionary) -> float:
	return 18.0 * float(BUFFS[p.buff].dmg)


func _has_weapon(p: Dictionary, w: int) -> bool:
	if w == 2:
		return bool(BUFFS[p.buff].shotgun)
	if w == 3:
		return bool(p.lighter) and p.fuel > 0.0
	return true


func _wep_name(p: Dictionary, w: int) -> String:
	if w == 0 and (bool(BUFFS[p.buff].silenced) or p.silencer):
		return "Silenced"
	return WEAPON_NAMES[w]


# =========================================================================
#  NETWORK EVENTS
# =========================================================================
func _on_peer_connected(id: int) -> void:
	if not is_host:
		return
	if phase != Phase.LOBBY or players.size() >= MAX_PLAYERS:
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	var team := 0
	if mode == 0:
		team = 0 if _team_count(0) <= _team_count(1) else 1
		if _team_count(team) >= 2:
			team = 1 - team
	players[id] = _new_player(team)
	if lobby_owner_id == -1:
		lobby_owner_id = id
	_assign_roles()
	_broadcast_lobby()


func _release_bodies_of(id: int) -> void:
	for g in guards:
		if g.state == GState.DOWN and g.carrier == id:
			g.carrier = -1


func _on_peer_disconnected(id: int) -> void:
	if not is_host:
		return
	if players.has(id):
		_drop_bag(id)
		_unseat(id)
		_release_bodies_of(id)
		var nm := _pname(id)
		players.erase(id)
		_assign_roles()
		if phase == Phase.GETAWAY:
			for vid in gw_veh:
				var gv: Dictionary = gw_veh[vid]
				if (gv.seats as Array).has(id):
					(gv.seats as Array).erase(id)
					if (gv.seats as Array).is_empty():
						gv.dead = true
					else:
						gv.driver = gv.seats[0]
		if phase == Phase.LOBBY:
			if id == lobby_owner_id:
				var remaining_ids: Array = players.keys()
				remaining_ids.sort()
				lobby_owner_id = int(remaining_ids[0]) if not remaining_ids.is_empty() else -1
			_broadcast_lobby()
		elif phase == Phase.PLAYING:
			_announce("%s left the heist." % nm)


func _on_connected_to_server() -> void:
	my_id = multiplayer.get_unique_id()
	status_lbl.text = "Connected! Waiting for lobby..."


func _on_connection_failed() -> void:
	if OS.has_feature("web"):
		_to_menu("Could not connect to the WebSocket server. Check the wss:// URL, server status and browser security settings.")
	else:
		_to_menu("Could not connect. Check the IP, the host's firewall and port %d (UDP)." % PORT)


func _on_server_disconnected() -> void:
	_to_menu("Disconnected from the host (or the lobby is full / the game already started).")


func _broadcast_lobby() -> void:
	if not is_host:
		return

	if multiplayer.multiplayer_peer == null:
		return

	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return

	var info := {}
	for id in players:
		info[id] = players[id].team

	rpc_lobby.rpc(info, mode, mission, level_idx, lobby_owner_id)
	_refresh_lobby()


# =========================================================================
#  RPCs
# =========================================================================
@rpc("any_peer", "call_remote", "reliable")
func rpc_request_start() -> void:
	if not is_host or phase != Phase.LOBBY:
		return
	if multiplayer.get_remote_sender_id() != lobby_owner_id:
		return
	_server_start_round()


@rpc("authority", "call_remote", "reliable")
func rpc_lobby(info: Dictionary, p_mode: int, p_mission: int, p_level: int, p_owner_id: int) -> void:
	for id in players.keys():
		if not info.has(id):
			players.erase(id)
	for id in info:
		if not players.has(id):
			players[id] = _new_player(info[id])
		else:
			players[id].team = info[id]
	mode = p_mode
	mission = p_mission
	lobby_owner_id = p_owner_id
	my_id = multiplayer.get_unique_id()
	_assign_roles()
	var want := int(floor(p_mission / 3.0)) if p_mode == 1 else p_level
	if want != level_idx:
		_load_level(want)
	if phase == Phase.MENU:
		_set_phase(Phase.LOBBY)
	_refresh_lobby()


@rpc("authority", "call_remote", "reliable")
func rpc_start(p_level: int, p_mode: int, p_mission: int, spawns: Dictionary, buffs: Dictionary) -> void:
	mode = p_mode
	mission = p_mission
	_assign_roles()
	_apply_buffs(buffs)
	_load_level(p_level)
	_reset_round_state(spawns)
	_set_phase(Phase.PLAYING)


@rpc("authority", "call_remote", "reliable")
func rpc_end(team: int) -> void:
	winner = team
	_set_phase(Phase.WON)


@rpc("authority", "call_local", "reliable")
func rpc_msg(text: String) -> void:
	feed.append({"text": text, "ttl": 7.0})
	if feed.size() > 5:
		feed.pop_front()


@rpc("authority", "call_local", "unreliable")
func rpc_fx(kind: int, pos: Vector2, ang: float) -> void:
	var life := 0.35
	if kind == 0:
		life = 0.07
		_play("shot", -10.0)
	elif kind == 10:
		life = 0.05
		_play("shot", -24.0)
	elif kind == 1:
		life = 0.25
	elif kind == 2:
		life = 0.3
		_play("hit", -8.0)
	elif kind == 3:
		_play("unlock")
	elif kind == 4:
		_play("alert", -9.0)
	elif kind == 5:
		_play("pickup")
	elif kind == 6:
		life = 0.5
		_play("down")
	elif kind == 7:
		_play("click")
	elif kind == 8:
		_play("win")
	elif kind == 9:
		life = 0.18
		_play("slash", -8.0)
	elif kind == 11:
		life = 0.45
		_play("down", -20.0)
	elif kind == 12:
		life = 0.3
		_play("click", -4.0)
	elif kind == 13:
		life = 1.1
		_play("pickup")
	elif kind == 14:
		life = 0.9
		_play("click", -16.0)
	elif kind == 15:
		life = 0.35
		_play("slash", -22.0)
	fx.append({"kind": kind, "pos": pos, "ang": ang, "ttl": life, "max": life})


@rpc("authority", "call_remote", "unreliable")
func rpc_state(s: Dictionary) -> void:
	if phase != Phase.PLAYING:
		return
	var ps: Dictionary = s["p"]
	for id in ps:
		if not players.has(id):
			continue
		var a: Array = ps[id]
		var p = players[id]
		if id != my_id or a[1]:
			p.pos = a[0]
		if id != my_id:
			p.aim = a[5]
			p.weapon = a[11]
		var newhp: float = a[6]
		if newhp < p.hp - 0.5:
			p.hurt = 0.18
		p.hp = newhp
		p.caught = a[1]
		p.rescue = a[2]
		p.cd = a[3]
		p.imm = a[4]
		p.ammo = a[7]
		p.reload = a[8]
		p.down_t = a[9]
		p.kills = a[10]
		p.ammo2 = a[12]
		p.seated = a[13]
		p.silencer = a[14]
		p.calm = a[15]
		p.cigs = a[16]
		p.fuel = a[17]
		p.meds = a[18]
		if id != my_id:
			p.fire = a[19]
	for id in players.keys():
		if not ps.has(id):
			players.erase(id)
	var gs: Array = s["g"]
	while guards.size() > gs.size():
		guards.pop_back()
	while guards.size() < gs.size():
		var na: Array = gs[guards.size()]
		guards.append({"pos": na[0], "rpos": na[0], "angle": na[1], "rangle": na[1], "state": na[2], "alert": na[3], "hp": na[4], "maxhp": na[4], "hidden": na[5], "carrier": na[6], "anim": 0.0, "moving": false, "hurt": 0.0})
	for i in gs.size():
		var ga: Array = gs[i]
		var g: Dictionary = guards[i]
		g.pos = ga[0]
		g.angle = ga[1]
		g.state = ga[2]
		g.alert = ga[3]
		if ga[4] < g.hp - 0.5:
			g.hurt = 0.18
		g.hp = ga[4]
		g.maxhp = maxf(g.maxhp, g.hp)
		g.hidden = ga[5]
		g.carrier = ga[6]
	door_open = s["d"]
	hack_prog = s["h"]
	var its: Array = s["l"]
	for i in mini(its.size(), items.size()):
		var ia: Array = its[i]
		var item: Dictionary = items[i]
		item.pos = ia[0]
		item.state = ia[1]
		item.carrier = ia[2]
		item.uses = ia[3]
	team_value = s["tv"]
	hack_lock = s["hl"]
	noises.clear()
	for n in s["n"]:
		noises.append({"pos": n[0], "ttl": n[1], "r": n[2]})
	bullets.clear()
	for b in s["b"]:
		bullets.append({"pos": b[0], "vel": b[1], "team": b[2]})
	time_elapsed = s["t"]
	alarm_t = s["a"]
	escape_t = s["et"]
	escape_active = s["ea"]
	var vms: Array = s["vm"]
	for i in mini(vms.size(), veh_map.size()):
		veh_map[i].seats = vms[i]


@rpc("any_peer", "call_remote", "unreliable_ordered")
func rpc_input(pos: Vector2, aim: float, fire: bool, reload: bool, interact: bool, sneak: bool, weapon: int) -> void:
	if not is_host or phase != Phase.PLAYING:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	var p = players[id]
	if p.caught:
		p.interact = false
		p.fire = false
		return
	p.pos = pos
	p.aim = aim
	p.fire = fire
	p.want_reload = reload
	p.interact = interact
	p.sneak = sneak
	if weapon >= 0 and weapon <= 3 and _has_weapon(p, weapon):
		p.weapon = weapon


@rpc("any_peer", "call_remote", "reliable")
func rpc_noise(target: Vector2) -> void:
	if not is_host or phase != Phase.PLAYING:
		return
	_do_noise(multiplayer.get_remote_sender_id(), target)


@rpc("any_peer", "call_remote", "reliable")
func rpc_grab() -> void:
	if not is_host or phase != Phase.PLAYING:
		return
	_toggle_grab(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func rpc_switch_team() -> void:
	if is_host and phase == Phase.LOBBY:
		_switch_team(multiplayer.get_remote_sender_id())


func _announce(text: String) -> void:
	rpc_msg.rpc(text)


# =========================================================================
#  ROUND CONTROL
# =========================================================================
func _server_start_round() -> void:
	if players.is_empty():
		return
	_assign_roles()
	var buffs := _roll_buffs()
	_apply_buffs(buffs)
	_load_level(_cur_level())
	var spawns := {}
	for id in players:
		spawns[id] = _spawn_world(players[id].team, players[id].idx)
	_reset_round_state(spawns)
	_spawn_guards()
	_set_phase(Phase.PLAYING)
	rpc_start.rpc(level_idx, mode, mission, spawns, buffs)
	if mode == 1:
		_announce("Mission %d: take the shard to the EXIT!" % (mission + 1))
	else:
		_announce("First team to bring the shard home wins!")
	for bid in players:
		_announce("%s rolled %s!" % [_pname(bid), BUFFS[players[bid].buff].name])


func _reset_round_state(spawns: Dictionary) -> void:
	for i in door_defs.size():
		door_open[i] = false
		hack_prog[i] = 0.0
		hack_lock[i] = 0.0
	_reset_items()
	_reset_vehicles()
	hk_active = false
	hk_door = -1
	noises.clear()
	guards.clear()
	bullets.clear()
	fx.clear()
	feed.clear()
	for id in players:
		var p = players[id]
		var sp: Vector2 = spawns[id]
		p.pos = sp
		p.rpos = sp
		p.aim = PI * 0.5
		p.raim = PI * 0.5
		p.hp = MAX_HP
		p.caught = false
		p.imm = 2.5
		p.interact = false
		p.sneak = false
		p.fire = false
		p.want_reload = false
		p.weapon = 0
		p.last_weapon = 0
		p.drag = -1
		p.cd = 0.0
		p.rescue = 0.0
		p.ammo = 10 + int(BUFFS[p.buff].mag)
		p.ammo2 = 4
		p.reload = 0.0
		p.fire_cd = 0.0
		p.kills = 0
		p.down_t = 0.0
		p.since_hit = 99.0
		p.hurt = 0.0
		p.silencer = false
		p.cigs = 0
		p.lighter = false
		p.fuel = 0.0
		p.meds = 0
		p.calm = 0.0
		p.seated = -1
		p.seat = -1
		p.veh = -1
		p.out = false
	winner = -1
	gw_active = false
	gw_police.clear()
	gw_traffic.clear()
	time_elapsed = 0.0
	story_t = 9.0
	alarm_t = 0.0
	tick = 0


func _spawn_guards() -> void:
	guards.clear()
	var tier := _tier()
	var sub := _sub()
	var np := players.size()
	var n := mini(guard_routes.size(), 2 + np * 2 + tier + sub)
	var scale := 1.0 + 0.15 * float(np - 1) + 0.1 * float(sub) + 0.12 * float(tier)
	for i in n:
		var route: Array = guard_routes[i]
		var start := tile_center(route[0])
		var hp := GUARD_HP * scale
		guards.append({
			"pos": start, "rpos": start, "home": start, "angle": 0.0, "rangle": 0.0,
			"state": GState.PATROL, "route": route, "wp": 0, "path": [],
			"wait": 0.5, "target": -1, "last_seen": start, "lost": 0.0,
			"repath": 0.0, "scan": randf() * 6.0, "alert": 0.0,
			"hp": hp, "maxhp": hp, "down_t": 0.0, "fire_cd": 0.8,
			"hidden": false, "carrier": -1, "found": false,
			"dmg": (GUARD_DMG + 2.0 * float(tier)) * (1.0 + 0.08 * float(np - 1)),
			"cspeed": CHASE_SPEED + 6.0 * float(tier),
			"anim": 0.0, "moving": false, "hurt": 0.0,
		})


func _end_round(team: int) -> void:
	if phase != Phase.PLAYING and phase != Phase.GETAWAY:
		return
	winner = team
	if mode == 1:
		best_mission = maxi(best_mission, mini(mission + 1, CAMPAIGN_LEN - 1))
		_save_progress()
	if not gw_active:
		_broadcast()
	_set_phase(Phase.WON)
	rpc_end.rpc(team)
	rpc_fx.rpc(8, Vector2.ZERO, 0.0)


# =========================================================================
#  MAIN LOOPS
# =========================================================================
func _unhandled_input(event: InputEvent) -> void:
	if phase == Phase.PLAYING:
		if hk_active:
			_hack_event(event)
			return
		if event.is_action_pressed("noise"):
			_try_noise()
		elif event.is_action_pressed("grab"):
			if is_host:
				_toggle_grab(my_id)
			else:
				rpc_grab.rpc_id(1)
		elif event.is_action_pressed("interact"):
			if hk_active:
				_hack_lock_press()
			else:
				if not _hack_try_start():
					_request_pickup()
		elif event.is_action_pressed("hack_cancel") and hk_active:
			_hack_cancel()
		elif event.is_action_pressed("use_smoke"):
			if is_host:
				_use_item(my_id, 0)
			else:
				rpc_use.rpc_id(1, 0)
		elif event.is_action_pressed("use_med"):
			if is_host:
				_use_item(my_id, 1)
			else:
				rpc_use.rpc_id(1, 1)
	elif phase == Phase.GETAWAY:
		if event.is_action_pressed("wheel"):
			if is_host:
				_take_wheel(my_id)
			else:
				rpc_take_wheel.rpc_id(1)
	elif phase == Phase.LOST and is_host:
		if event.is_action_pressed("reload"):
			if lost_kind == 1:
				_server_start_round()
			else:
				_gw_launch(gw_vdata)
	elif phase == Phase.WON and is_host:
		if event.is_action_pressed("reload"):
			_server_start_round()
		elif event.is_action_pressed("next_level"):
			if mode == 1:
				mission = mini(mission + 1, CAMPAIGN_LEN - 1)
			else:
				level_idx = (level_idx + 1) % LEVEL_COUNT
			_server_start_round()


func _process(delta: float) -> void:
	story_t = maxf(0.0, story_t - delta)
	_hack_update(delta)
	for i in range(feed.size() - 1, -1, -1):
		var f: Dictionary = feed[i]
		f.ttl -= delta
		if f.ttl <= 0.0:
			feed.remove_at(i)
	for i in range(fx.size() - 1, -1, -1):
		var e: Dictionary = fx[i]
		e.ttl -= delta
		if e.ttl <= 0.0:
			fx.remove_at(i)
	var k := 1.0 if is_host else minf(1.0, delta * 14.0)
	for g in guards:
		var gold: Vector2 = g.rpos
		g.rpos = gold.lerp(g.pos, k)
		var gmv: float = gold.distance_to(g.rpos)
		g.moving = gmv > 0.3
		g.anim += gmv * 0.2
		g.rangle = lerp_angle(g.rangle, g.angle, minf(1.0, delta * 14.0))
		g.hurt = maxf(0.0, g.hurt - delta)
	for id in players:
		var p = players[id]
		var old: Vector2 = p.rpos
		if id == my_id:
			p.rpos = p.pos
			p.raim = p.aim
		else:
			p.rpos = old.lerp(p.pos, k)
			p.raim = lerp_angle(p.raim, p.aim, minf(1.0, delta * 14.0))
		var mv: float = old.distance_to(p.rpos)
		p.moving = mv > 0.3
		p.anim += mv * 0.2
		p.hurt = maxf(0.0, p.hurt - delta)
	if not is_host:
		for b in bullets:
			b.pos += b.vel * delta
	if gw_active:
		var kk := 1.0 if is_host else minf(1.0, delta * 14.0)
		for vid in gw_veh:
			var gv: Dictionary = gw_veh[vid]
			var vold: Vector2 = gv.rpos
			gv.rpos = vold.lerp(gv.pos, kk)
			gv.rangle = lerp_angle(gv.rangle, gv.angle, kk)
		for pid in gw_police:
			var pc: Dictionary = gw_police[pid]
			var pold: Vector2 = pc.rpos
			pc.rpos = pold.lerp(pc.pos, kk)
			pc.rangle = lerp_angle(pc.rangle, pc.angle, kk)
		for tid in gw_traffic:
			var tv: Dictionary = gw_traffic[tid]
			var told: Vector2 = tv.rpos
			tv.rpos = told.lerp(tv.pos, kk)
			tv.rangle = lerp_angle(tv.rangle, tv.angle, kk)
	if gw_active and (phase == Phase.GETAWAY or phase == Phase.LOST or phase == Phase.WON):
		var cpos: Vector2 = _gw_cam_target()
		cam.position = cpos + Vector2(0, -240)
	elif phase == Phase.PLAYING or phase == Phase.WON:
		var me = players.get(my_id)
		if me != null:
			cam.position = me.pos
	else:
		cam.position = Vector2(MAP_W * 0.5, MAP_H * 0.5)
	fg.queue_redraw()
	glow.queue_redraw()
	hud.queue_redraw()


func _physics_process(delta: float) -> void:
	if phase == Phase.GETAWAY:
		_gw_local_update(delta)
		if is_host:
			_gw_tick(delta)
		return
	if phase != Phase.PLAYING:
		return
	_local_update(delta)
	if is_host:
		_server_tick(delta)


func _local_update(delta: float) -> void:
	var me = players.get(my_id)
	if me == null:
		return
	var interact := false
	var sneak := false
	var fire := false
	var reload := false
	if not me.caught:
		interact = Input.is_action_pressed("interact")
		sneak = Input.is_action_pressed("sneak")
		fire = Input.is_action_pressed("fire")
		reload = Input.is_action_pressed("reload")
		if touch_enabled and touch_aim_id != -1:
			var aim_world := get_viewport().get_canvas_transform().affine_inverse() * touch_aim_pos
			me.aim = (aim_world - me.pos).angle()
		else:
			me.aim = (get_global_mouse_position() - me.pos).angle()
		for w in 4:
			if Input.is_action_just_pressed("w%d" % (w + 1)) and _has_weapon(me, w):
				me.weapon = w
		var dir := Input.get_vector("left", "right", "up", "down")
		if touch_enabled and touch_joy_id != -1:
			dir = touch_joy_vector
		if hk_active:
			dir = Vector2.ZERO
			fire = false
			interact = false
		if me.seated != -1 and me.seated < veh_map.size():
			dir = Vector2.ZERO
			me.pos = veh_map[me.seated].pos
		var spd := PLAYER_SPEED * float(BUFFS[me.buff].speed)
		spd *= 1.0 - 0.35 * float(_bag_weight(my_id)) / float(BAG_CAP)
		for g in guards:
			if g.state == GState.DOWN and g.carrier == my_id:
				spd *= 0.6
				break
		if sneak:
			spd *= SNEAK_MULT
		me.pos = _move(me.pos, dir * spd * delta)
	my_sneak = sneak
	if is_host:
		me.interact = interact
		me.sneak = sneak
		me.fire = fire
		me.want_reload = reload
	else:
		rpc_input.rpc_id(1, me.pos, me.aim, fire, reload, interact, sneak, me.weapon)


func _try_noise() -> void:
	var me = players.get(my_id)
	if me == null or me.caught or me.cd > 0.0:
		return
	var target: Vector2 = me.pos + (get_global_mouse_position() - me.pos).limit_length(NOISE_THROW)
	if is_host:
		_do_noise(my_id, target)
	else:
		rpc_noise.rpc_id(1, target)


# =========================================================================
#  SERVER SIMULATION
# =========================================================================
func _server_tick(dt: float) -> void:
	time_elapsed += dt
	alarm_t = maxf(0.0, alarm_t - dt)
	_tick_players(dt)
	_tick_hack_locks(dt)
	_tick_rescue(dt)
	_tick_items()
	_tick_escape(dt)
	if phase != Phase.PLAYING:
		return
	for i in guards.size():
		_update_guard(i, dt)
	_tick_bodies()
	_tick_bullets(dt)
	for i in range(noises.size() - 1, -1, -1):
		noises[i].ttl -= dt
		if noises[i].ttl <= 0.0:
			noises.remove_at(i)
	tick += 1
	if tick % 2 == 0:
		_broadcast()


func _tick_players(dt: float) -> void:
	for id in players.keys():
		var p = players[id]
		p.imm = maxf(0.0, p.imm - dt)
		p.cd = maxf(0.0, p.cd - dt)
		p.fire_cd = maxf(0.0, p.fire_cd - dt)
		p.since_hit += dt
		p.calm = maxf(0.0, p.calm - dt)
		if p.caught:
			p.down_t -= dt
			if p.down_t <= 0.0:
				_respawn_player(id)
			continue
		if p.since_hit > 5.0 and p.hp < MAX_HP:
			p.hp = minf(MAX_HP, p.hp + 8.0 * dt)
		if p.weapon != p.last_weapon:
			p.last_weapon = p.weapon
			p.reload = 0.0
			p.fire_cd = maxf(p.fire_cd, 0.3)
		if p.weapon == 3:
			if not p.lighter or p.fuel <= 0.0:
				p.weapon = 0
			elif p.fire:
				_flame(id, dt)
			continue
		if p.weapon == 1:
			if p.fire and p.fire_cd <= 0.0:
				_knife_attack(id)
			continue
		var mag := _wep_mag(p)
		var cur: int = p.ammo if p.weapon == 0 else p.ammo2
		if p.reload > 0.0:
			p.reload -= dt
			if p.reload <= 0.0:
				p.reload = 0.0
				if p.weapon == 0:
					p.ammo = mag
				else:
					p.ammo2 = mag
		elif (p.want_reload and cur < mag) or cur <= 0:
			p.reload = _reload_time(p)
			rpc_fx.rpc(7, p.pos, 0.0)
		elif p.fire and p.fire_cd <= 0.0:
			_shoot(id)


func _shoot(id: int) -> void:
	var p = players[id]
	var w: int = p.weapon
	if w == 0:
		p.ammo -= 1
	else:
		p.ammo2 -= 1
	var pellets := 1
	var spread := 0.03 * float(BUFFS[p.buff].spread) * (0.7 if p.calm > 0.0 else 1.0)
	var life := 1.2
	var dmg := _bullet_dmg(p)
	var silenced: bool = (w == 0 and (bool(BUFFS[p.buff].silenced) or p.silencer))
	var heard := 100.0 if silenced else 320.0
	p.fire_cd = 0.22
	if w == 2:
		pellets = 6
		spread = 0.22
		life = 0.35
		dmg = 11.0 * float(BUFFS[p.buff].dmg)
		heard = 480.0
		p.fire_cd = 0.85
	var dir0 := Vector2.from_angle(p.aim)
	var origin: Vector2 = p.pos + Vector2(0, -2) + dir0 * 14.0
	var ot := world_to_tile(origin)
	if _is_solid(ot.x, ot.y):
		origin = p.pos
	for i in pellets:
		var ang: float = p.aim + randf_range(-spread, spread)
		var dir := Vector2.from_angle(ang)
		bullets.append({"pos": origin, "vel": dir * BULLET_SPEED, "team": p.team, "owner": id, "dmg": dmg, "life": life})
	rpc_fx.rpc(10 if silenced else 0, origin, p.aim)
	for g in guards:
		if g.state != GState.CHASE and g.state != GState.DOWN and g.pos.distance_to(p.pos) < heard:
			_investigate(g, p.pos, 3.0)


func _knife_attack(id: int) -> void:
	var p = players[id]
	p.fire_cd = 0.55
	var dir := Vector2.from_angle(p.aim)
	rpc_fx.rpc(9, p.pos + dir * 16.0, p.aim)
	var best_g := -1
	var best_d := KNIFE_RANGE + 1.0
	for i in guards.size():
		var g: Dictionary = guards[i]
		if g.state == GState.DOWN:
			continue
		var to: Vector2 = g.pos - p.pos
		var d := to.length()
		if d <= KNIFE_RANGE and d < best_d and absf(angle_difference(p.aim, to.angle())) < 1.0:
			best_g = i
			best_d = d
	if best_g != -1:
		var g2: Dictionary = guards[best_g]
		var attacker_dir: float = (p.pos - g2.pos).angle()
		var behind: bool = absf(angle_difference(g2.angle, attacker_dir)) > 1.9
		if g2.state != GState.CHASE and behind:
			_silent_takedown(g2)
		else:
			_damage_guard(g2, 35.0, id)
		return
	for oid in players:
		if oid == id:
			continue
		var q = players[oid]
		if q.caught or q.imm > 0.0 or q.team == p.team:
			continue
		var to2: Vector2 = q.pos - p.pos
		if to2.length() <= KNIFE_RANGE and absf(angle_difference(p.aim, to2.angle())) < 1.0:
			var back: bool = absf(angle_difference(q.aim, (p.pos - q.pos).angle())) > 1.9
			_damage_player(oid, 100.0 if back else 35.0, id)
			return


func _make_body(g: Dictionary) -> void:
	g.state = GState.DOWN
	g.hp = 0.0
	g.down_t = 0.0
	g.path = []
	g.hidden = false
	g.carrier = -1
	g.found = false


func _silent_takedown(g: Dictionary) -> void:
	_make_body(g)
	rpc_fx.rpc(11, g.pos, 0.0)


func _toggle_grab(id: int) -> void:
	if not players.has(id):
		return
	if escape_active or players[id].seated != -1:
		_toggle_vehicle(id)
		return
	var p = players[id]
	if p.caught:
		return
	if p.drag != -1:
		var held: Dictionary = guards[p.drag]
		held.carrier = -1
		p.drag = -1
		return
	var best := -1
	var bd := GRAB_R
	for i in guards.size():
		var g: Dictionary = guards[i]
		if g.state != GState.DOWN or g.hidden or g.carrier != -1:
			continue
		var d: float = g.pos.distance_to(p.pos)
		if d < bd:
			bd = d
			best = i
	if best != -1:
		guards[best].carrier = id
		p.drag = best


func _tick_bodies() -> void:
	for i in guards.size():
		var g: Dictionary = guards[i]
		if g.state != GState.DOWN or g.carrier == -1:
			continue
		var p = players.get(g.carrier)
		if p == null or p.caught:
			g.carrier = -1
			continue
		g.pos = p.pos - Vector2.from_angle(p.aim) * 14.0
		g.angle = p.aim
		for h in hide_spots:
			if h.distance_to(p.pos) <= HIDE_R:
				g.hidden = true
				g.carrier = -1
				p.drag = -1
				rpc_fx.rpc(12, h, 0.0)
				break


func _guard_shoot(g: Dictionary, target: Vector2) -> void:
	var ang: float = (target - g.pos).angle() + randf_range(-0.1, 0.1)
	var dir := Vector2.from_angle(ang)
	var origin: Vector2 = g.pos + Vector2(0, -2) + dir * 14.0
	bullets.append({"pos": origin, "vel": dir * (BULLET_SPEED * 0.7), "team": -1, "owner": -1, "dmg": g.dmg, "life": 1.0})
	rpc_fx.rpc(0, origin, ang)


func _tick_bullets(dt: float) -> void:
	for i in range(bullets.size() - 1, -1, -1):
		var b: Dictionary = bullets[i]
		b.life -= dt
		var dead: bool = b.life <= 0.0
		for s in 2:
			if dead:
				break
			b.pos += b.vel * (dt * 0.5)
			var t := world_to_tile(b.pos)
			if _is_solid(t.x, t.y):
				rpc_fx.rpc(1, b.pos, 0.0)
				dead = true
				break
			for id in players:
				var p = players[id]
				if p.caught or p.imm > 0.0 or b.owner == id:
					continue
				if b.team != -1 and p.team == b.team:
					continue
				if p.pos.distance_to(b.pos) < PLAYER_R + 3.0:
					_damage_player(id, b.dmg, b.owner)
					dead = true
					break
			if dead:
				break
			if b.team != -1:
				for g in guards:
					if g.state == GState.DOWN:
						continue
					if g.pos.distance_to(b.pos) < 13.0:
						_damage_guard(g, b.dmg, b.owner)
						dead = true
						break
		if dead:
			bullets.remove_at(i)


func _damage_player(id: int, dmg: float, killer: int) -> void:
	var p = players[id]
	p.hp -= dmg
	p.since_hit = 0.0
	p.hurt = 0.18
	rpc_fx.rpc(2, p.pos, 0.0)
	if p.hp <= 0.0:
		_down_player(id, killer)


func _down_player(id: int, killer: int) -> void:
	var p = players[id]
	p.hp = 0.0
	p.caught = true
	p.down_t = DOWN_TIME
	p.rescue = 0.0
	p.interact = false
	p.fire = false
	p.drag = -1
	_unseat(id)
	_release_bodies_of(id)
	_drop_bag(id)
	var by := "a guard"
	if killer != -1 and players.has(killer):
		players[killer].kills += 1
		by = _pname(killer)
	_announce("%s was downed by %s. Hold E to revive." % [_pname(id), by])
	rpc_fx.rpc(6, p.pos, 0.0)


func _respawn_player(id: int) -> void:
	var p = players[id]
	var sp := _spawn_world(p.team, p.idx)
	p.pos = sp
	p.caught = false
	p.hp = MAX_HP
	p.imm = 3.0
	p.ammo = 10 + int(BUFFS[p.buff].mag)
	p.ammo2 = 4
	p.reload = 0.0
	p.rescue = 0.0
	p.down_t = 0.0
	_announce("%s respawned at base." % _pname(id))


func _damage_guard(g: Dictionary, dmg: float, owner: int) -> void:
	g.hp -= dmg
	rpc_fx.rpc(2, g.pos, 0.0)
	if g.hp <= 0.0:
		_make_body(g)
		rpc_fx.rpc(6, g.pos, 0.0)
	elif g.state != GState.CHASE and players.has(owner):
		g.state = GState.CHASE
		g.target = owner
		g.last_seen = players[owner].pos
		g.lost = 0.0
		g.path = []


func _tick_hacking_unused(_dt: float) -> void:
	pass


func _open_door(i: int) -> void:
	door_open[i] = true
	hack_prog[i] = 1.0
	for t in door_defs[i].tiles:
		astar.set_point_solid(t, false)
	rpc_fx.rpc(3, tile_center(door_defs[i].term), 0.0)
	_announce("%s unlocked!" % door_defs[i].name)


func _tick_rescue(dt: float) -> void:
	for id in players:
		var c = players[id]
		if not c.caught:
			continue
		var helped := false
		for oid in players:
			if oid == id:
				continue
			var o = players[oid]
			if o.caught or not o.interact or o.team != c.team:
				continue
			if o.pos.distance_to(c.pos) <= RESCUE_RANGE:
				helped = true
				c.rescue += dt / 1.5
		if not helped:
			c.rescue = maxf(0.0, c.rescue - dt * 0.8)
		if c.rescue >= 1.0:
			c.caught = false
			c.rescue = 0.0
			c.hp = 50.0
			c.imm = 2.5
			c.down_t = 0.0
			_announce("%s was revived!" % _pname(id))


func _tick_loot_unused() -> void:
	pass


func _do_noise(id: int, target: Vector2) -> void:
	if not players.has(id):
		return
	var p = players[id]
	if p.caught or p.cd > 0.0:
		return
	p.cd = float(BUFFS[p.buff].decoy_cd)
	var reach: Vector2 = (target - p.pos).limit_length(NOISE_THROW + 20.0)
	var tt := _nearest_open_tile(world_to_tile(p.pos + reach))
	var tpos := tile_center(tt)
	var radius := 380.0
	noises.append({"pos": tpos, "ttl": 1.0, "r": radius})
	for g in guards:
		if g.state != GState.CHASE and g.state != GState.DOWN and g.pos.distance_to(tpos) <= radius:
			_investigate(g, tpos, 3.0)


func _broadcast() -> void:
	var ps := {}
	for id in players:
		var p = players[id]
		ps[id] = [p.pos, p.caught, p.rescue, p.cd, p.imm, p.aim, p.hp, p.ammo, p.reload, p.down_t, p.kills, p.weapon, p.ammo2, p.seated, p.silencer, p.calm, p.cigs, p.fuel, p.meds, p.fire]
	var gs := []
	for g in guards:
		gs.append([g.pos, g.angle, g.state, g.alert, g.hp, g.hidden, g.carrier])
	var ns := []
	for n in noises:
		ns.append([n.pos, n.ttl, n.r])
	var bs := []
	for b in bullets:
		bs.append([b.pos, b.vel, b.team])
	rpc_state.rpc({
		"p": ps, "g": gs, "d": door_open, "h": hack_prog,
		"l": _items_snapshot(), "tv": team_value, "hl": hack_lock, "n": ns, "b": bs, "t": time_elapsed, "a": alarm_t, "et": escape_t, "ea": escape_active, "vm": _veh_seats_snapshot(),
	})


# ----------------------------------------------------------------- guard AI
func _path_to(g: Dictionary, tile: Vector2i) -> void:
	var from := world_to_tile(g.pos)
	if not astar.is_in_boundsv(tile) or not astar.is_in_boundsv(from):
		g.path = []
		return
	var path: Array[Vector2i] = astar.get_id_path(from, tile)
	if path.size() > 1:
		path.remove_at(0)
	g.path = path


func _follow(g: Dictionary, speed: float, dt: float) -> bool:
	var step := speed * dt
	var last_dir := Vector2.ZERO
	while step > 0.0 and not g.path.is_empty():
		var tgt := tile_center(g.path[0])
		var to: Vector2 = tgt - g.pos
		var d := to.length()
		if d <= step:
			g.pos = tgt
			step -= d
			g.path.remove_at(0)
			if d > 0.001:
				last_dir = to / d
		else:
			last_dir = to / d
			g.pos += last_dir * step
			step = 0.0
	if last_dir != Vector2.ZERO:
		g.angle = lerp_angle(g.angle, last_dir.angle(), minf(1.0, dt * 10.0))
	return g.path.is_empty()


func _scan(g: Dictionary, dt: float) -> void:
	g.scan += dt
	g.angle += cos(g.scan * 2.0) * dt * 0.9


func _investigate(g: Dictionary, wpos: Vector2, wait_time: float) -> void:
	g.state = GState.INVESTIGATE
	g.wait = wait_time
	_path_to(g, _nearest_open_tile(world_to_tile(wpos)))


func _return_to_patrol(g: Dictionary) -> void:
	g.state = GState.PATROL
	g.path = []
	g.wait = 0.0
	g.target = -1
	var n: int = g.route.size()
	g.wp = (g.wp - 1 + n) % n


func _update_guard(idx: int, dt: float) -> void:
	var g: Dictionary = guards[idx]
	g.alert = maxf(0.0, g.alert - dt)
	if g.state == GState.DOWN:
		return
	g.fire_cd = maxf(0.0, g.fire_cd - dt)
	var sight_mul := 1.3 if alarm_t > 0.0 else 1.0

	# ---- spotting bodies raises the alarm
	for j in guards.size():
		var bd: Dictionary = guards[j]
		if j == idx or bd.state != GState.DOWN or bd.hidden or bd.found:
			continue
		var tob: Vector2 = bd.pos - g.pos
		var db := tob.length()
		if db > SIGHT_RANGE * sight_mul:
			continue
		if db > CLOSE_SIGHT and absf(angle_difference(g.angle, tob.angle())) > SIGHT_HALF:
			continue
		if not _los(g.pos, bd.pos):
			continue
		bd.found = true
		alarm_t = 30.0
		rpc_fx.rpc(4, g.pos, 0.0)
		_announce("BODY FOUND! The guards are on alert!")
		for og in guards:
			if og.state == GState.PATROL or og.state == GState.INVESTIGATE:
				_investigate(og, bd.pos, 4.0)
		break

	# ---- vision of players
	var seen := -1
	var seen_d := INF
	for id in players:
		var p = players[id]
		if p.caught or p.imm > 0.0:
			continue
		var to: Vector2 = p.pos - g.pos
		var d := to.length()
		var k := (0.5 if p.sneak else 1.0) * float(BUFFS[p.buff].vision) * (1.15 if p.calm > 0.0 else 1.0)
		var can_see := false
		if d <= CLOSE_SIGHT * k:
			can_see = true
		elif d <= SIGHT_RANGE * k * sight_mul:
			can_see = absf(angle_difference(g.angle, to.angle())) <= SIGHT_HALF
		if can_see and d < seen_d and _los(g.pos, p.pos):
			seen = id
			seen_d = d
	if seen != -1:
		if g.state != GState.CHASE:
			g.alert = 1.2
			rpc_fx.rpc(4, g.pos, 0.0)
			for j in guards.size():
				var og2: Dictionary = guards[j]
				if j != idx and og2.state == GState.PATROL and og2.pos.distance_to(g.pos) < 260.0:
					_investigate(og2, players[seen].pos, 3.0)
		g.state = GState.CHASE
		g.target = seen
		g.lost = 0.0
		g.last_seen = players[seen].pos

	var pspeed := PATROL_SPEED * (1.2 if alarm_t > 0.0 else 1.0)
	match g.state:
		GState.CHASE:
			var tp = players.get(g.target)
			if tp == null or tp.caught:
				_return_to_patrol(g)
				return
			if seen != -1:
				var dist: float = g.pos.distance_to(tp.pos)
				if dist > GUARD_STOP_DIST:
					g.repath -= dt
					if g.repath <= 0.0 or g.path.is_empty():
						g.repath = 0.25
						_path_to(g, world_to_tile(tp.pos))
					_follow(g, g.cspeed, dt)
				else:
					g.path = []
				g.angle = lerp_angle(g.angle, (tp.pos - g.pos).angle(), minf(1.0, dt * 12.0))
				if dist <= GUARD_SHOOT_RANGE and g.fire_cd <= 0.0:
					g.fire_cd = randf_range(0.8, 1.1)
					_guard_shoot(g, tp.pos)
			else:
				g.lost += dt
				if g.lost > 2.5 or g.path.is_empty():
					_investigate(g, g.last_seen, 2.5)
					return
				_follow(g, g.cspeed, dt)
		GState.INVESTIGATE:
			if not g.path.is_empty():
				_follow(g, INVESTIGATE_SPEED, dt)
			else:
				g.wait -= dt
				_scan(g, dt)
				if g.wait <= 0.0:
					_return_to_patrol(g)
		_:
			if g.path.is_empty():
				g.wait -= dt
				_scan(g, dt)
				if g.wait <= 0.0:
					g.wp = (g.wp + 1) % g.route.size()
					_path_to(g, g.route[g.wp])
					if g.path.is_empty():
						g.wait = 0.3
			else:
				if _follow(g, pspeed, dt):
					g.wait = 0.7


# =========================================================================
#  VALUABLES + BAG
#  Every item you walk over goes into YOUR bag (weight limited). Bring the bag
#  to the exit to secure it. Carrying the SHARD to the exit ends the mission.
# =========================================================================
func _item_value(kind: int) -> int:
	var base := float(ITEM_TYPES[kind].value)
	if mode == 1:
		base *= 1.0 + 0.25 * float(_tier())
	return int(base)


func _bag_weight(id: int) -> int:
	var w := 0
	for it in items:
		if it.state == ItemState.BAG and it.carrier == id:
			w += int(ITEM_TYPES[it.kind].weight)
	return w


func _bag_value(id: int) -> int:
	var v := 0
	for it in items:
		if it.state == ItemState.BAG and it.carrier == id:
			v += _item_value(it.kind)
	return v


func _bag_count(id: int) -> int:
	var n := 0
	for it in items:
		if it.state == ItemState.BAG and it.carrier == id:
			n += 1
	return n


func _bag_has_shard(id: int) -> bool:
	for it in items:
		if it.kind == 0 and it.state == ItemState.BAG and it.carrier == id:
			return true
	return false


func _shard_holder() -> int:
	for it in items:
		if it.kind == 0 and it.state == ItemState.BAG:
			return it.carrier
	return -1


func _total_value() -> int:
	var v := 0
	for it in items:
		v += _item_value(it.kind)
	return v


func _rank_letter() -> String:
	var total := _total_value()
	if total <= 0:
		return "-"
	var pct := float(team_value[0]) / float(total)
	if pct >= 0.9:
		return "S"
	if pct >= 0.65:
		return "A"
	if pct >= 0.4:
		return "B"
	return "C"


func _reset_items() -> void:
	for it in items:
		it.pos = it.home
		it.state = ItemState.FLOOR
		it.carrier = -1
		it.uses = int(ITEM_TYPES[it.kind].get("uses", 1))
	team_value = [0, 0]


func _items_snapshot() -> Array:
	var out := []
	for it in items:
		out.append([it.pos, it.state, it.carrier, it.uses])
	return out


func _drop_bag(id: int) -> void:
	if not players.has(id):
		return
	var pos: Vector2 = players[id].pos
	var dropped := 0
	for it in items:
		if it.state == ItemState.BAG and it.carrier == id:
			it.state = ItemState.FLOOR
			it.carrier = -1
			it.pos = pos + Vector2.from_angle(randf() * TAU) * randf_range(0.0, 14.0)
			dropped += 1
	if dropped > 0:
		_announce("%s dropped the bag! (%d items)" % [_pname(id), dropped])


func _tick_items() -> void:
	for it in items:
		if it.state != ItemState.FLOOR or it.kind >= 6:
			continue
		var w: int = int(ITEM_TYPES[it.kind].weight)
		for id in players:
			var p = players[id]
			if p.caught or p.pos.distance_to(it.pos) > PICKUP_R:
				continue
			if _bag_weight(id) + w > BAG_CAP:
				continue
			if it.kind == 6 and p.silencer:
				continue
			rpc_fx.rpc(13, it.pos, float(_item_value(it.kind)))
			if it.kind == 6:
				it.state = ItemState.USED
				it.carrier = -1
				p.silencer = true
				_announce("%s fitted a SILENCER to the pistol!" % _pname(id))
				break
			it.state = ItemState.BAG
			it.carrier = id
			if it.kind == 0:
				_announce("%s grabbed the AURORA SHARD!" % _pname(id))
			break
	for id in players:
		var p2 = players[id]
		if p2.caught:
			continue
		var r: Rect2 = exit_rects[p2.team]
		if r.has_point(p2.pos) and _bag_weight(id) > 0:
			_deposit(id)
			if phase != Phase.PLAYING:
				return


func _deposit(id: int) -> void:
	var p = players[id]
	var total := 0
	var shard := false
	for it in items:
		if it.state == ItemState.BAG and it.carrier == id:
			it.state = ItemState.SECURED
			total += _item_value(it.kind)
			if it.kind == 0:
				shard = true
	team_value[p.team] += total
	rpc_fx.rpc(5, p.pos, 0.0)
	_announce("%s secured $%d from the bag!" % [_pname(id), total])
	if shard:
		if mode == 1:
			_begin_escape(id)
		else:
			_end_round(p.team)


# =========================================================================
#  HACKING MINIGAME  (press E at a terminal; press E again to lock the signal)
#  Runs on your own screen. A bad hack locks the terminal and alerts guards.
# =========================================================================
func _hack_try_start() -> bool:
	var me = players.get(my_id)
	if me == null or me.caught or hk_active:
		return true
	for i in door_defs.size():
		if door_open[i]:
			continue
		if me.pos.distance_to(tile_center(door_defs[i].term)) > HACK_RANGE + 6.0:
			continue
		if hack_lock[i] > 0.0:
			return true
		_hack_start(i, me)
		return true
	return false


func _hack_start(i: int, me: Dictionary) -> void:
	var b: Dictionary = BUFFS[me.buff]
	hk_active = true
	hk_door = i
	hk_stage = 0
	hk_lives = 3 + int(b.hack_lives)
	hk_strikes = 0
	hk_zone_mul = float(b.hack)
	hk_slow = float(b.hack_slow)
	if me.calm > 0.0:
		hk_zone_mul *= 1.3
		hk_slow *= 0.9
		hk_lives += 1
	hk_flash = 0.0
	hk_flash_ok = true
	var n := HACK_NAMES.size()
	var m := randi() % n
	if m == hk_last:
		m = (m + 1 + randi() % (n - 1)) % n
	hk_last = m
	hk_method = m
	var tier := _tier()
	hk_stages = 4 + tier
	if m == 2 or m == 3 or m == 4:
		hk_stages = 3 + tier
	elif m == 5:
		hk_stages = 5 + tier
	hk_pos = 0.0
	hk_dir = 1.0
	_hack_new_stage()
	_hack_send_progress(i, 0.01)


func _hack_judge(ok: bool) -> void:
	if ok:
		_hack_stage_ok()
	else:
		_hack_strike()


func _hack_stage_ok() -> void:
	hk_flash = 0.35
	hk_flash_ok = true
	hk_stage += 1
	_play("click")
	if hk_stage >= hk_stages:
		_hack_finish(true)
	else:
		_hack_send_progress(hk_door, float(hk_stage) / float(hk_stages))
		_hack_new_stage()


func _hack_strike() -> void:
	hk_flash = 0.35
	hk_flash_ok = false
	hk_strikes += 1
	_play("hit", -10.0)
	if hk_strikes >= hk_lives:
		_hack_finish(false)
	elif hk_method >= 2:
		_hack_new_stage()


func _hack_seq_input(d: int) -> void:
	if hk_seq_i >= hk_seq.size():
		return
	if d == hk_seq[hk_seq_i]:
		hk_seq_i += 1
		_play("click", -12.0)
		if hk_seq_i >= hk_seq.size():
			_hack_stage_ok()
	else:
		_hack_strike()


func _hack_wire(idx: int) -> void:
	if hk_cut[idx]:
		return
	hk_cut[idx] = true
	if hk_wires[idx] == hk_targets[hk_cut_i]:
		hk_cut_i += 1
		_play("click", -10.0)
		if hk_cut_i >= hk_targets.size():
			_hack_stage_ok()
	else:
		_hack_strike()


func _hack_bit(idx: int) -> void:
	hk_cur_num = hk_cur_num ^ (1 << (hk_bits - 1 - idx))
	_play("click", -14.0)


func _hack_click() -> void:
	var mp := hud.get_local_mouse_position()
	if mp.distance_to(hk_node) <= hk_node_r:
		_hack_stage_ok()
	else:
		_hack_strike()


func _hack_event(event: InputEvent) -> void:
	if event.is_action_pressed("hack_cancel"):
		_hack_cancel()
		return
	if hk_method <= 1:
		if event.is_action_pressed("interact"):
			_hack_lock_press()
	elif hk_method == 2:
		if hk_seq_show > 0.0:
			return
		var d := -1
		if event.is_action_pressed("up"):
			d = 0
		elif event.is_action_pressed("right"):
			d = 1
		elif event.is_action_pressed("down"):
			d = 2
		elif event.is_action_pressed("left"):
			d = 3
		if d != -1:
			_hack_seq_input(d)
	elif hk_method == 3 or hk_method == 4:
		if event is InputEventKey and event.pressed and not event.echo:
			var idx: int = int(event.physical_keycode) - int(KEY_1)
			var limit := 4 if hk_method == 3 else hk_bits
			if idx >= 0 and idx < limit:
				if hk_method == 3:
					_hack_wire(idx)
				else:
					_hack_bit(idx)
		if hk_method == 4 and event.is_action_pressed("interact"):
			_hack_lock_press()
	else:
		if event.is_action_pressed("fire"):
			_hack_click()


func _hack_new_stage() -> void:
	var tier := _tier()
	var s := hk_stage
	var cx := VIEW.x * 0.5
	var cy := VIEW.y * 0.5 - 40.0
	if hk_method == 0:
		var base_w := maxf(0.09, 0.17 - 0.015 * float(s) - 0.006 * float(tier))
		hk_zone_w = minf(0.5, base_w * hk_zone_mul)
		hk_zone_c = randf_range(0.12 + hk_zone_w * 0.5, 0.88 - hk_zone_w * 0.5)
		hk_speed = minf(1.4, 0.7 + 0.12 * float(s) + 0.03 * float(tier)) * hk_slow
	elif hk_method == 1:
		var base_dw := maxf(0.08, 0.15 - 0.012 * float(s) - 0.005 * float(tier))
		hk_zone_w = minf(0.4, base_dw * hk_zone_mul)
		hk_zone_c = randf()
		hk_speed = minf(0.85, 0.35 + 0.07 * float(s) + 0.02 * float(tier)) * hk_slow
		hk_pos = randf()
	elif hk_method == 2:
		hk_seq = []
		for k in 3 + s:
			hk_seq.append(randi() % 4)
		hk_seq_i = 0
		hk_seq_show = (1.0 + 0.55 * float(hk_seq.size())) / hk_slow
	elif hk_method == 3:
		var order := [0, 1, 2, 3]
		order.shuffle()
		hk_wires = order
		var targ := [0, 1, 2, 3]
		targ.shuffle()
		hk_targets = targ.slice(0, mini(4, 2 + s))
		hk_cut = [false, false, false, false]
		hk_cut_i = 0
		hk_time_max = maxf(4.0, 8.0 - 0.5 * float(s)) / hk_slow
		hk_time_left = hk_time_max
	elif hk_method == 4:
		hk_bits = 4 if s < 2 else 5
		hk_target_num = randi_range(3, (1 << hk_bits) - 2)
		hk_cur_num = 0
		hk_time_max = maxf(7.0, 12.0 - 0.6 * float(s)) / hk_slow
		hk_time_left = hk_time_max
	else:
		hk_node_r = maxf(15.0, 32.0 - 2.5 * float(s)) * (1.0 + (hk_zone_mul - 1.0) * 0.8)
		hk_node = Vector2(randf_range(cx - 270.0, cx + 270.0), randf_range(cy - 5.0, cy + 70.0))
		hk_time_max = maxf(0.9, 2.2 - 0.12 * float(s) - 0.05 * float(tier)) / hk_slow
		hk_time_left = hk_time_max


func _hack_lock_press() -> void:
	if not hk_active:
		return
	if hk_method == 0:
		_hack_judge(absf(hk_pos - hk_zone_c) <= hk_zone_w * 0.5)
	elif hk_method == 1:
		var d := absf(fposmod(hk_pos - hk_zone_c + 0.5, 1.0) - 0.5)
		_hack_judge(d <= hk_zone_w * 0.5)
	elif hk_method == 4:
		_hack_judge(hk_cur_num == hk_target_num)


func _hack_finish(success: bool) -> void:
	var d := hk_door
	hk_active = false
	hk_door = -1
	if d < 0:
		return
	if is_host:
		_hack_result(d, success, my_id)
	else:
		rpc_hack_result.rpc_id(1, d, success)


func _hack_cancel() -> void:
	var d := hk_door
	hk_active = false
	hk_door = -1
	if d >= 0:
		_hack_send_progress(d, 0.0)


func _hack_update(delta: float) -> void:
	if not hk_active:
		return
	var me = players.get(my_id)
	if me == null or me.caught or me.hurt > 0.0 or phase != Phase.PLAYING:
		_hack_cancel()
		return
	if hk_door < 0 or door_open[hk_door] or me.pos.distance_to(tile_center(door_defs[hk_door].term)) > HACK_RANGE + 20.0:
		_hack_cancel()
		return
	hk_flash = maxf(0.0, hk_flash - delta)
	if hk_method == 0:
		hk_pos += hk_dir * hk_speed * delta
		if hk_pos >= 1.0:
			hk_pos = 1.0
			hk_dir = -1.0
		elif hk_pos <= 0.0:
			hk_pos = 0.0
			hk_dir = 1.0
	elif hk_method == 1:
		hk_pos = fposmod(hk_pos + hk_speed * delta, 1.0)
	elif hk_method == 2:
		hk_seq_show = maxf(0.0, hk_seq_show - delta)
	else:
		hk_time_left -= delta
		if hk_time_left <= 0.0:
			_hack_strike()


func _hack_send_progress(door: int, frac: float) -> void:
	if is_host:
		_hack_set_progress(door, frac)
	else:
		rpc_hack_progress.rpc_id(1, door, frac)


func _hack_set_progress(door: int, frac: float) -> void:
	if door >= 0 and door < door_defs.size() and not door_open[door]:
		hack_prog[door] = clampf(frac, 0.0, 1.0)


func _hack_result(door: int, ok: bool, id: int) -> void:
	if door < 0 or door >= door_defs.size() or door_open[door] or not players.has(id):
		return
	var p = players[id]
	var tp := tile_center(door_defs[door].term)
	if p.caught or p.pos.distance_to(tp) > HACK_RANGE + 40.0 or hack_lock[door] > 0.0:
		return
	if ok:
		_open_door(door)
		return
	hack_prog[door] = 0.0
	hack_lock[door] = 8.0
	noises.append({"pos": tp, "ttl": 1.0, "r": 360.0})
	for g in guards:
		if g.state != GState.CHASE and g.state != GState.DOWN and g.pos.distance_to(tp) <= 360.0:
			_investigate(g, tp, 4.0)
	rpc_fx.rpc(4, tp, 0.0)
	_announce("%s failed the hack! The terminal locked out and guards are coming." % _pname(id))


func _tick_hack_locks(dt: float) -> void:
	for i in hack_lock.size():
		hack_lock[i] = maxf(0.0, hack_lock[i] - dt)


@rpc("any_peer", "call_remote", "reliable")
func rpc_hack_result(door: int, ok: bool) -> void:
	if is_host and phase == Phase.PLAYING:
		_hack_result(door, ok, multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func rpc_hack_progress(door: int, frac: float) -> void:
	if is_host and phase == Phase.PLAYING:
		_hack_set_progress(door, frac)


# ----------------------------------------------------------- drawing helpers
func _draw_items(c: Node2D, t: float) -> void:
	for it in items:
		if it.state != ItemState.FLOOR:
			continue
		if int(it.kind) >= 6:
			_draw_gear_item(c, it, t)
			continue
		var kind: int = it.kind
		var col: Color = ITEM_TYPES[kind].col
		var ip: Vector2 = it.pos
		var p := ip + Vector2(0, sin(t * 3.0 + ip.x * 0.05) * 2.0)
		c.draw_circle(p, 17.0, Color(col.r, col.g, col.b, 0.13))
		if kind == 0:
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -13), p + Vector2(8, 0), p + Vector2(0, 13), p + Vector2(-8, 0)]), col)
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -13), p + Vector2(8, 0), p + Vector2(0, 0)]), col.lightened(0.5))
			c.draw_circle(p, 20.0 + sin(t * 4.0) * 2.0, Color(col.r, col.g, col.b, 0.1))
		elif kind == 1:
			c.draw_rect(Rect2(p.x - 10.0, p.y - 6.0, 20.0, 12.0), col.darkened(0.3))
			c.draw_rect(Rect2(p.x - 8.0, p.y - 4.0, 16.0, 8.0), col)
			c.draw_rect(Rect2(p.x - 2.0, p.y - 6.0, 4.0, 12.0), Color(0.9, 0.9, 0.6))
		elif kind == 2:
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-10, 5), p + Vector2(10, 5), p + Vector2(7, -5), p + Vector2(-7, -5)]), col.darkened(0.2))
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-7, -5), p + Vector2(7, -5), p + Vector2(5, -8), p + Vector2(-5, -8)]), col.lightened(0.4))
		elif kind == 3:
			c.draw_rect(Rect2(p.x - 9.0, p.y - 6.0, 18.0, 12.0), Color(0.18, 0.12, 0.3))
			c.draw_rect(Rect2(p.x - 9.0, p.y - 6.0, 18.0, 12.0), col, false, 1.5)
			c.draw_circle(p, 3.5, col.lightened(0.3))
		elif kind == 4:
			c.draw_rect(Rect2(p.x - 11.0, p.y - 9.0, 22.0, 18.0), Color(0.5, 0.32, 0.12))
			c.draw_rect(Rect2(p.x - 8.0, p.y - 6.0, 16.0, 12.0), col)
			c.draw_circle(p + Vector2(-2, -1), 3.0, Color(1, 0.9, 0.5))
		elif kind == 5:
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-9, -2), p + Vector2(-4, -8), p + Vector2(4, -8), p + Vector2(9, -2), p + Vector2(0, 10)]), col)
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(-4, -8), p + Vector2(4, -8), p + Vector2(0, -2)]), Color(1, 1, 1, 0.8))
		elif kind == 6:
			c.draw_rect(Rect2(p.x - 10.0, p.y - 3.0, 20.0, 6.0), Color(0.45, 0.48, 0.55))
			c.draw_rect(Rect2(p.x - 10.0, p.y - 3.0, 20.0, 2.0), Color(0.75, 0.78, 0.85))
			c.draw_rect(Rect2(p.x + 6.0, p.y - 4.0, 4.0, 8.0), Color(0.2, 0.2, 0.24))
		elif kind == 7:
			c.draw_rect(Rect2(p.x - 7.0, p.y - 9.0, 14.0, 18.0), Color(0.95, 0.93, 0.85))
			c.draw_rect(Rect2(p.x - 7.0, p.y - 3.0, 14.0, 6.0), Color(0.8, 0.15, 0.15))
			c.draw_rect(Rect2(p.x - 3.0, p.y - 12.0, 2.0, 5.0), Color(0.95, 0.9, 0.8))
			c.draw_rect(Rect2(p.x + 1.0, p.y - 13.0, 2.0, 6.0), Color(0.95, 0.9, 0.8))
		elif kind == 8:
			c.draw_rect(Rect2(p.x - 5.0, p.y - 7.0, 10.0, 14.0), Color(0.85, 0.5, 0.15))
			c.draw_rect(Rect2(p.x - 5.0, p.y - 7.0, 10.0, 4.0), Color(0.7, 0.7, 0.75))
			c.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -16), p + Vector2(-3, -9), p + Vector2(3, -9)]), Color(1.0, 0.7, 0.2))
		elif kind == 9:
			c.draw_rect(Rect2(p.x - 10.0, p.y - 7.0, 20.0, 14.0), Color(0.95, 0.95, 0.95))
			c.draw_rect(Rect2(p.x - 2.0, p.y - 5.0, 4.0, 10.0), Color(0.9, 0.2, 0.25))
			c.draw_rect(Rect2(p.x - 5.0, p.y - 2.0, 10.0, 4.0), Color(0.9, 0.2, 0.25))
		var a := t * 2.0 + ip.x
		c.draw_line(p + Vector2.from_angle(a) * 12.0, p + Vector2.from_angle(a) * 17.0, Color(1, 1, 0.8, 0.8), 1.5)


func _draw_bag_hud(c: Node2D, me: Dictionary) -> void:
	var w := _bag_weight(my_id)
	var x := VIEW.x - 320.0
	var y := VIEW.y - 150.0
	c.draw_rect(Rect2(x, y, 308.0, 138.0), Color(0, 0, 0, 0.6))
	_txt(c, Vector2(x + 10.0, y + 22.0), "BAG  %d / %d   $%d" % [w, BAG_CAP, _bag_value(my_id)], 16, Color(1, 0.9, 0.4) if w < BAG_CAP else Color(1, 0.4, 0.3))
	var ix := x + 10.0
	var iy := y + 34.0
	var n := 0
	for it in items:
		if it.state == ItemState.BAG and it.carrier == my_id:
			var col: Color = ITEM_TYPES[it.kind].col
			c.draw_rect(Rect2(ix, iy, 22.0, 22.0), col.darkened(0.3))
			c.draw_rect(Rect2(ix + 2.0, iy + 2.0, 18.0, 18.0), col)
			ix += 26.0
			n += 1
			if n % 11 == 0:
				ix = x + 10.0
				iy += 26.0
	var status := ""
	if me.silencer:
		status += "SILENCER fitted   "
	if me.calm > 0.0:
		status += "STEADY %ds" % int(ceil(me.calm))
	if status != "":
		_txt(c, Vector2(x + 10.0, y + 64.0), status, 12, Color(0.7, 0.9, 1.0))
	var uses := ""
	if me.cigs > 0:
		uses += "Q smoke x%d%s   " % [me.cigs, ("" if me.lighter else " (needs lighter)")]
	if me.lighter:
		uses += "4 lighter %d%%   " % int(me.fuel)
	if me.meds > 0:
		uses += "H medkit x%d" % me.meds
	if uses != "":
		_txt(c, Vector2(x + 10.0, y + 82.0), uses, 12, Color(1.0, 0.9, 0.6))
	_txt(c, Vector2(x + 10.0, y + 100.0), "Secured: $%d" % team_value[me.team], 15, Color(0.5, 1.0, 0.6))
	_txt(c, Vector2(x + 10.0, y + 120.0), "In this level: $%d  (full bag = can't pick up)" % _total_value(), 11, Color(1, 1, 1, 0.6))


func _draw_dir_glyph(c: Node2D, center: Vector2, d: int, size: float, col: Color) -> void:
	var angs := [-PI * 0.5, 0.0, PI * 0.5, PI]
	var dir := Vector2.from_angle(angs[d])
	var perp := Vector2(-dir.y, dir.x)
	c.draw_colored_polygon(PackedVector2Array([center + dir * size, center - dir * size * 0.6 + perp * size * 0.75, center - dir * size * 0.2, center - dir * size * 0.6 - perp * size * 0.75]), col)


func _draw_hack_overlay(c: Node2D, _t: float) -> void:
	if not hk_active or hk_door < 0:
		return
	var cx := VIEW.x * 0.5
	var cy := VIEW.y * 0.5 - 40.0
	var border := Color(0.3, 0.9, 1.0)
	if hk_flash > 0.0:
		border = Color(0.3, 1.0, 0.4) if hk_flash_ok else Color(1.0, 0.3, 0.3)
	c.draw_rect(Rect2(cx - 330.0, cy - 110.0, 660.0, 250.0), Color(0.02, 0.05, 0.08, 0.93))
	c.draw_rect(Rect2(cx - 330.0, cy - 110.0, 660.0, 250.0), border, false, 3.0)
	_txt_c(c, cx, cy - 80.0, "HACKING: %s   [%s]" % [String(door_defs[hk_door].name), HACK_NAMES[hk_method]], 20, Color(0.5, 1.0, 1.0), 640.0)
	var bx := cx - 280.0
	for i in hk_stages:
		var scol := Color(0.3, 1.0, 0.5) if i < hk_stage else Color(0.15, 0.25, 0.3)
		c.draw_rect(Rect2(bx + float(i) * 30.0, cy - 58.0, 24.0, 10.0), scol)
	for i in hk_lives:
		var lcol := Color(1.0, 0.3, 0.3) if i < hk_lives - hk_strikes else Color(0.25, 0.1, 0.1)
		c.draw_circle(Vector2(bx + 560.0 - 10.0 - float(i) * 24.0, cy - 53.0), 8.0, lcol)
	var line1 := ""
	var line2 := "Fail too often and the terminal locks out and alerts the guards.   X = cancel"
	if hk_method == 0:
		c.draw_rect(Rect2(bx, cy - 20.0, 560.0, 34.0), Color(0.05, 0.1, 0.14))
		c.draw_rect(Rect2(bx + (hk_zone_c - hk_zone_w * 0.5) * 560.0, cy - 20.0, hk_zone_w * 560.0, 34.0), Color(0.2, 0.9, 0.4, 0.75))
		c.draw_rect(Rect2(bx + hk_pos * 560.0 - 3.0, cy - 26.0, 6.0, 46.0), Color.WHITE)
		line1 = "Press E when the marker is inside the GREEN zone"
	elif hk_method == 1:
		var ctr := Vector2(cx, cy + 22.0)
		c.draw_arc(ctr, 62.0, 0, TAU, 48, Color(0.1, 0.2, 0.28), 14.0)
		var a0 := hk_zone_c * TAU - PI * 0.5 - hk_zone_w * PI
		c.draw_arc(ctr, 62.0, a0, a0 + hk_zone_w * TAU, 16, Color(0.2, 0.9, 0.4, 0.85), 14.0)
		var ap := hk_pos * TAU - PI * 0.5
		c.draw_line(ctr, ctr + Vector2.from_angle(ap) * 70.0, Color.WHITE, 4.0)
		c.draw_circle(ctr, 6.0, Color.WHITE)
		line1 = "Press E when the arm points into the GREEN arc"
	elif hk_method == 2:
		var n := hk_seq.size()
		var x0 := cx - float(n) * 24.0 + 24.0
		if hk_seq_show > 0.0:
			for k in n:
				_draw_dir_glyph(c, Vector2(x0 + float(k) * 48.0, cy + 15.0), hk_seq[k], 16.0, Color(1.0, 0.9, 0.3))
			c.draw_rect(Rect2(bx, cy + 54.0, 560.0 * hk_seq_show / ((1.0 + 0.55 * float(n)) / hk_slow), 6.0), Color(1.0, 0.9, 0.3))
			line1 = "MEMORIZE THE CODE!"
		else:
			for k in n:
				if k < hk_seq_i:
					_draw_dir_glyph(c, Vector2(x0 + float(k) * 48.0, cy + 15.0), hk_seq[k], 16.0, Color(0.3, 1.0, 0.5))
				else:
					c.draw_rect(Rect2(x0 + float(k) * 48.0 - 14.0, cy + 1.0, 28.0, 28.0), Color(0.12, 0.2, 0.26))
			line1 = "Repeat the code with WASD / arrow keys"
	elif hk_method == 3:
		for i in 4:
			var wy := cy - 30.0 + float(i) * 26.0
			var wc: Color = WIRE_COLS[hk_wires[i]]
			_txt(c, Vector2(bx, wy + 6.0), "[%d]" % (i + 1), 14, Color.WHITE)
			if hk_cut[i]:
				c.draw_line(Vector2(bx + 40.0, wy), Vector2(bx + 230.0, wy), wc.darkened(0.5), 7.0)
				c.draw_line(Vector2(bx + 300.0, wy), Vector2(bx + 520.0, wy), wc.darkened(0.5), 7.0)
				c.draw_circle(Vector2(bx + 265.0, wy), 5.0, Color(1, 0.9, 0.3))
			else:
				c.draw_line(Vector2(bx + 40.0, wy), Vector2(bx + 520.0, wy), wc, 7.0)
		var tx := cx - float(hk_targets.size()) * 15.0
		_txt(c, Vector2(bx, cy + 92.0), "Cut in this order:", 14, Color.WHITE)
		for k in hk_targets.size():
			var tc: Color = WIRE_COLS[hk_targets[k]]
			if k < hk_cut_i:
				tc = tc.darkened(0.6)
			c.draw_rect(Rect2(tx + 100.0 + float(k) * 32.0, cy + 78.0, 26.0, 20.0), tc)
		c.draw_rect(Rect2(bx, cy + 106.0, 560.0, 6.0), Color(0.1, 0.15, 0.2))
		c.draw_rect(Rect2(bx, cy + 106.0, 560.0 * clampf(hk_time_left / hk_time_max, 0.0, 1.0), 6.0), Color(1.0, 0.8, 0.3))
		line1 = "Press the number keys to cut wires in the order shown"
	elif hk_method == 4:
		var nb := hk_bits
		var gx := cx - float(nb) * 34.0 + 4.0
		for k in nb:
			var on := ((hk_cur_num >> (nb - 1 - k)) & 1) == 1
			c.draw_rect(Rect2(gx + float(k) * 68.0, cy - 30.0, 56.0, 50.0), Color(0.2, 0.7, 0.35) if on else Color(0.1, 0.16, 0.2))
			_txt_c(c, gx + float(k) * 68.0 + 28.0, cy + 6.0, "1" if on else "0", 26, Color.WHITE, 56.0)
			_txt_c(c, gx + float(k) * 68.0 + 28.0, cy + 36.0, "[%d] = %d" % [k + 1, 1 << (nb - 1 - k)], 12, Color(0.8, 0.9, 1.0), 80.0)
		_txt(c, Vector2(bx, cy + 70.0), "TARGET: %d     NOW: %d" % [hk_target_num, hk_cur_num], 18, Color(1.0, 0.9, 0.4))
		c.draw_rect(Rect2(bx, cy + 106.0, 560.0, 6.0), Color(0.1, 0.15, 0.2))
		c.draw_rect(Rect2(bx, cy + 106.0, 560.0 * clampf(hk_time_left / hk_time_max, 0.0, 1.0), 6.0), Color(1.0, 0.8, 0.3))
		line1 = "Toggle bits with the number keys so NOW equals TARGET, then press E"
	else:
		var frac := clampf(hk_time_left / hk_time_max, 0.0, 1.0)
		c.draw_circle(hk_node, hk_node_r, Color(1.0, 0.2, 0.25, 0.85))
		c.draw_arc(hk_node, hk_node_r + 6.0, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, Color(1, 1, 0.6), 3.0)
		c.draw_circle(hk_node, hk_node_r * 0.35, Color(1, 0.8, 0.8))
		var mp := hud.get_local_mouse_position()
		c.draw_line(mp + Vector2(-10, 0), mp + Vector2(10, 0), Color.WHITE, 2.0)
		c.draw_line(mp + Vector2(0, -10), mp + Vector2(0, 10), Color.WHITE, 2.0)
		line1 = "Click the red virus node before it expires!"
	_txt_c(c, cx, cy + 124.0, line1, 16, Color(1, 1, 0.8), 640.0)
	_txt_c(c, cx, cy + 142.0 - 4.0, line2, 12, Color(0.8, 0.9, 1.0), 640.0)
	if hk_zone_mul > 1.0:
		_txt_c(c, cx, cy - 98.0, "Hacker buff: easier windows, more time, +1 life", 12, Color(0.5, 1.0, 1.0), 640.0)


# =========================================================================
#  BUFFS (rolled at random for every player when a round starts)
# =========================================================================
func _roll_buffs() -> Dictionary:
	var pool := []
	for i in BUFFS.size():
		pool.append(i)
	pool.shuffle()
	var out := {}
	var n := 0
	for id in players:
		out[id] = pool[n % pool.size()]
		n += 1
	return out


func _apply_buffs(buffs: Dictionary) -> void:
	for id in buffs:
		if players.has(id):
			var b: int = buffs[id]
			players[id].buff = b
			players[id].role = int(BUFFS[b].look)


# =========================================================================
#  ESCAPE  (campaign): the shard is secured, now WALK to a parked car or bike
#  and climb in yourselves (F). The chase only starts once everyone is seated,
#  or when the 45 s countdown runs out.
# =========================================================================
func _veh_seats_snapshot() -> Array:
	var out := []
	for vm in veh_map:
		out.append(vm.seats)
	return out


func _begin_escape(_id: int) -> void:
	escape_active = true
	escape_t = 45.0
	alarm_t = 45.0
	var ex: Rect2 = exit_rects[0]
	for g in guards:
		if g.state != GState.DOWN:
			_investigate(g, ex.get_center(), 6.0)
	rpc_fx.rpc(4, ex.get_center(), 0.0)
	_announce("SHARD SECURED! Get in a car or bike (F) before the police arrive!")


func _tick_escape(dt: float) -> void:
	if not escape_active:
		return
	escape_t -= dt
	alarm_t = maxf(alarm_t, 5.0)
	var anyone := false
	var all_in := true
	for id in players:
		var p = players[id]
		if p.seated != -1 and p.seated < veh_map.size():
			anyone = true
			p.pos = veh_map[p.seated].pos
		elif not p.caught:
			all_in = false
	if anyone and (all_in or escape_t <= 0.0):
		_start_getaway()
	elif escape_t <= 0.0:
		_escape_fail()


func _escape_fail() -> void:
	escape_active = false
	lost_kind = 1
	_announce("The police arrived before anyone got away!")
	_set_phase(Phase.LOST)
	rpc_gw_fail.rpc(1)


func _unseat(id: int) -> void:
	if not players.has(id):
		return
	var p = players[id]
	if p.seated != -1 and p.seated < veh_map.size() and p.seat != -1:
		veh_map[p.seated].seats[p.seat] = -1
	p.seated = -1
	p.seat = -1


func _toggle_vehicle(id: int) -> void:
	if not players.has(id):
		return
	var p = players[id]
	if p.caught:
		return
	if p.seated != -1:
		var vm: Dictionary = veh_map[p.seated]
		_unseat(id)
		p.pos = tile_center(_nearest_open_tile(world_to_tile((vm.pos as Vector2) + Vector2(0, 40))))
		return
	if not escape_active:
		_announce("Secure the shard at the EXIT first, then take a car or bike!")
		return
	var best := -1
	var bd := 60.0
	for i in veh_map.size():
		var vm2: Dictionary = veh_map[i]
		var d: float = p.pos.distance_to(vm2.pos)
		if d < bd and (vm2.seats as Array).has(-1):
			bd = d
			best = i
	if best == -1:
		return
	var vmb: Dictionary = veh_map[best]
	var si: int = (vmb.seats as Array).find(-1)
	vmb.seats[si] = id
	p.seated = best
	p.seat = si
	p.pos = vmb.pos
	rpc_fx.rpc(12, vmb.pos, 0.0)
	_announce("%s got in the %s%s." % [_pname(id), ("car" if vmb.kind == 0 else "bike"), (" as the DRIVER" if si == 0 else "")])


func _reset_vehicles() -> void:
	for vm in veh_map:
		var n := 4 if vm.kind == 0 else 2
		var s := []
		for k in n:
			s.append(-1)
		vm.seats = s
	escape_active = false
	escape_t = 0.0
	lost_kind = 0


# =========================================================================
#  GEAR COLLECTABLES  (silencer, cigarettes, lighter, medkit)
#  They are NOT valuables: no value, no bag space. They lie flat on the floor
#  (with a glint about every 10 s). Walk up and press E to pick them up.
#  Cigarettes (+ a lighter) -> Q steady hands.  Lighter -> key 4 = flame weapon.
# =========================================================================
func _request_pickup() -> void:
	if is_host:
		_pickup_gear(my_id)
	else:
		rpc_pickup.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func rpc_pickup() -> void:
	if is_host and phase == Phase.PLAYING:
		_pickup_gear(multiplayer.get_remote_sender_id())


func _pickup_gear(id: int) -> void:
	if not players.has(id):
		return
	var p = players[id]
	if p.caught or p.seated != -1:
		return
	var best := -1
	var bd := 46.0
	for i in items.size():
		var it: Dictionary = items[i]
		if it.state != ItemState.FLOOR or it.kind < 6:
			continue
		var d: float = p.pos.distance_to(it.pos)
		if d < bd:
			bd = d
			best = i
	if best == -1:
		return
	var it2: Dictionary = items[best]
	var k: int = it2.kind
	if k == 6:
		if p.silencer:
			_announce("%s already has a silencer fitted." % _pname(id))
			return
		p.silencer = true
		_announce("%s fitted a SILENCER to the pistol!" % _pname(id))
	elif k == 7:
		p.cigs += 6
		_announce("%s picked up cigarettes (%d)." % [_pname(id), p.cigs])
	elif k == 8:
		p.lighter = true
		p.fuel = minf(100.0, p.fuel + 100.0)
		_announce("%s picked up a lighter. Press 4 for the flame!" % _pname(id))
	else:
		p.meds += 1
		_announce("%s picked up a medkit (%d)." % [_pname(id), p.meds])
	it2.state = ItemState.USED
	it2.carrier = -1
	rpc_fx.rpc(5, it2.pos, 0.0)


func _flame(id: int, dt: float) -> void:
	var p = players[id]
	p.fuel = maxf(0.0, p.fuel - 20.0 * dt)
	p.flame_t += dt
	var pulse: bool = p.flame_t >= 0.25
	if pulse:
		p.flame_t = 0.0
	for g in guards:
		if g.state == GState.DOWN:
			continue
		var to: Vector2 = g.pos - p.pos
		if to.length() < 74.0 and absf(angle_difference(p.aim, to.angle())) < 0.55:
			g.hp -= 50.0 * dt
			if pulse:
				rpc_fx.rpc(15, g.pos, 0.0)
			if g.hp <= 0.0:
				_make_body(g)
				rpc_fx.rpc(6, g.pos, 0.0)
			elif g.state != GState.CHASE:
				g.state = GState.CHASE
				g.target = id
				g.last_seen = p.pos
				g.lost = 0.0
				g.path = []
	for oid in players:
		if oid == id:
			continue
		var q = players[oid]
		if q.caught or q.imm > 0.0 or q.team == p.team:
			continue
		var to2: Vector2 = q.pos - p.pos
		if to2.length() < 74.0 and absf(angle_difference(p.aim, to2.angle())) < 0.55:
			q.hp -= 30.0 * dt
			q.since_hit = 0.0
			q.hurt = 0.18
			if q.hp <= 0.0:
				_down_player(oid, id)
	if pulse:
		rpc_fx.rpc(15, p.pos + Vector2.from_angle(p.aim) * 40.0, 0.0)
		for g2 in guards:
			if g2.state != GState.CHASE and g2.state != GState.DOWN and g2.pos.distance_to(p.pos) < 200.0:
				_investigate(g2, p.pos, 2.0)


func _draw_gear_item(c: Node2D, it: Dictionary, t: float) -> void:
	var kind: int = it.kind
	var p: Vector2 = it.pos
	var hsh := absi(int(p.x) * 73856093 ^ int(p.y) * 19349663) % 1000
	var rot := float(hsh % 628) / 100.0 - 3.14
	c.draw_set_transform(p + Vector2(2, 3), 0.0, Vector2(1.0, 0.6))
	c.draw_circle(Vector2.ZERO, 11.0, Color(0, 0, 0, 0.3))
	c.draw_set_transform(p, rot, Vector2.ONE)
	if kind == 6:
		c.draw_rect(Rect2(-11, -3.5, 22, 7), Color(0.4, 0.43, 0.5))
		c.draw_rect(Rect2(-11, -3.5, 22, 2), Color(0.78, 0.8, 0.86))
		c.draw_rect(Rect2(-11, -3.5, 22, 7), Color(0.12, 0.12, 0.15), false, 1.0)
		c.draw_rect(Rect2(7, -4.5, 4, 9), Color(0.18, 0.18, 0.22))
		c.draw_rect(Rect2(-6, -3.5, 2, 7), Color(0.25, 0.27, 0.32))
	elif kind == 7:
		c.draw_rect(Rect2(-6, -9, 12, 18), Color(0.95, 0.93, 0.85))
		c.draw_rect(Rect2(-6, -2, 12, 5), Color(0.8, 0.15, 0.15))
		c.draw_rect(Rect2(-6, -9, 12, 18), Color(0.25, 0.2, 0.15), false, 1.0)
		c.draw_rect(Rect2(8, -6, 12, 3), Color(0.96, 0.96, 0.94))
		c.draw_rect(Rect2(18, -6, 2, 3), Color(1.0, 0.55, 0.15))
		c.draw_rect(Rect2(9, 2, 11, 3), Color(0.96, 0.96, 0.94))
		c.draw_rect(Rect2(18, 2, 2, 3), Color(1.0, 0.55, 0.15))
	elif kind == 8:
		c.draw_rect(Rect2(-5, -8, 10, 16), Color(0.85, 0.5, 0.15))
		c.draw_rect(Rect2(-5, -8, 10, 4), Color(0.78, 0.8, 0.86))
		c.draw_rect(Rect2(-5, -8, 10, 16), Color(0.25, 0.15, 0.05), false, 1.0)
		c.draw_circle(Vector2(0, -6), 1.5, Color(0.3, 0.3, 0.33))
	else:
		c.draw_rect(Rect2(-10, -7, 20, 14), Color(0.94, 0.94, 0.94))
		c.draw_rect(Rect2(-10, -7, 20, 14), Color(0.4, 0.4, 0.42), false, 1.0)
		c.draw_rect(Rect2(-2, -5, 4, 10), Color(0.88, 0.2, 0.25))
		c.draw_rect(Rect2(-5, -2, 10, 4), Color(0.88, 0.2, 0.25))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# a quick glint about once every 10 seconds
	var ph := fmod(t + float(hsh % 100) * 0.1, 10.0)
	if ph < 0.8:
		var a := sin(ph / 0.8 * PI)
		var r := 5.0 + 11.0 * a
		var gc := Color(1.0, 1.0, 0.85, a)
		c.draw_line(p + Vector2(-r, 0), p + Vector2(r, 0), gc, 2.0)
		c.draw_line(p + Vector2(0, -r), p + Vector2(0, r), gc, 2.0)
		c.draw_line(p + Vector2(-r * 0.6, -r * 0.6), p + Vector2(r * 0.6, r * 0.6), Color(1, 1, 0.85, a * 0.7), 1.5)
		c.draw_line(p + Vector2(-r * 0.6, r * 0.6), p + Vector2(r * 0.6, -r * 0.6), Color(1, 1, 0.85, a * 0.7), 1.5)
		c.draw_circle(p, 3.5 * a, Color(1, 1, 1, a * 0.85))


# =========================================================================
#  USABLE ITEMS:  Q = smoke a cigarette (needs a LIGHTER),  H = medkit
#  The silencer is fitted to your pistol the moment you pick it up.
# =========================================================================
func _find_bag_item(id: int, kind: int) -> int:
	for i in items.size():
		var it: Dictionary = items[i]
		if it.kind == kind and it.state == ItemState.BAG and it.carrier == id:
			return i
	return -1


func _use_item(id: int, what: int) -> void:
	if not players.has(id):
		return
	var p = players[id]
	if p.caught:
		return
	if what == 0:
		if p.cigs <= 0:
			return
		if not p.lighter or p.fuel <= 0.0:
			_announce("%s needs a LIGHTER to smoke!" % _pname(id))
			return
		p.cigs -= 1
		p.fuel = maxf(0.0, p.fuel - 4.0)
		p.calm = 30.0
		rpc_fx.rpc(14, p.pos, 0.0)
		_announce("%s lights up: steady hands for 30 s (but guards spot you easier)." % _pname(id))
	else:
		if p.meds <= 0:
			return
		if p.hp >= MAX_HP:
			_announce("%s is already at full health." % _pname(id))
			return
		p.meds -= 1
		p.hp = minf(MAX_HP, p.hp + 60.0)
		rpc_fx.rpc(5, p.pos, 0.0)
		_announce("%s patched up with a medkit." % _pname(id))


@rpc("any_peer", "call_remote", "reliable")
func rpc_use(what: int) -> void:
	if is_host and phase == Phase.PLAYING:
		_use_item(multiplayer.get_remote_sender_id(), what)


# ------------------------------------------------------------ map vehicles
func _draw_map_vehicles(c: Node2D, t: float) -> void:
	for i in veh_map.size():
		var vm: Dictionary = veh_map[i]
		var pos: Vector2 = vm.pos
		var free: bool = (vm.seats as Array).has(-1)
		if vm.kind == 0:
			_draw_car(c, pos, 0.0, TEAM_COL[0], false, t)
		else:
			_draw_bike(c, pos, 0.0, Color(1.0, 0.6, 0.2), t)
		_draw_vehicle_riders(c, pos, 0.0, vm.kind, vm.seats)
		if escape_active and free:
			var pulse := 0.5 + 0.5 * sin(t * 6.0)
			c.draw_arc(pos, 50.0, 0, TAU, 32, Color(0.4, 1.0, 0.6, 0.3 + 0.4 * pulse), 2.0)
			_txt_c(c, pos.x, pos.y - 36.0, "F: get in (%s)" % ("CAR" if vm.kind == 0 else "BIKE"), 12, Color(0.6, 1.0, 0.7), 200.0)
		elif not escape_active:
			_txt_c(c, pos.x, pos.y - 32.0, "Getaway " + ("car" if vm.kind == 0 else "bike"), 11, Color(1, 1, 1, 0.55), 200.0)


# =========================================================================
#  GETAWAY CHASE: A WHOLE TOWN  (campaign finale)
#  Drive free through town streets (turns everywhere). Police only chase what
#  they can SEE. Break their line of sight using the hidden back alleys, then
#  park in YOUR OWN GARAGE. The garage door only opens while nobody is chasing.
#  If the police see you go into an alley they follow you through it.
# =========================================================================
const TT := 40
const TCOLS := 96
const TROWS := 64
const TOWN_W := TCOLS * TT
const TOWN_H := TROWS * TT
const GARAGE_DOOR_X := 68
const TOWN_ROADS := [
	[6, 4, 76, 4], [6, 20, 28, 4], [54, 20, 28, 4], [6, 36, 76, 4], [6, 52, 28, 4], [58, 52, 24, 4],
	[6, 4, 4, 52], [30, 4, 4, 20], [30, 36, 4, 20], [54, 4, 4, 20], [54, 36, 4, 20], [78, 4, 4, 52],
	# outer stubs: roads that lead out of town and end in a blockade (see TOWN_BLOCKS)
	[3, 20, 3, 4], [3, 36, 3, 4], [82, 4, 6, 4], [82, 20, 6, 4], [82, 36, 6, 4],
	[30, 2, 4, 2], [54, 2, 4, 2], [30, 56, 4, 2], [54, 56, 4, 2], [78, 56, 4, 2],
]
const MAIN_ROADS := 12
# [x, y, w, h, type]  type: 0 police road block, 1 under construction, 2 bridge construction
const TOWN_BLOCKS := [
	[1, 20, 2, 4, 0], [1, 36, 2, 4, 1],
	[88, 4, 3, 4, 0], [88, 20, 3, 4, 2], [88, 36, 3, 4, 1],
	[30, 0, 4, 2, 1], [54, 0, 4, 2, 0],
	[30, 58, 4, 3, 2], [54, 58, 4, 3, 1], [78, 58, 4, 3, 0],
]
const TOWN_RIVERS := [[91, 0, 5, 64], [0, 61, 96, 3]]
const TOWN_ALLEYS := [
	[34, 13, 11, 2], [43, 13, 2, 12], [43, 23, 11, 2],
	[18, 24, 2, 6], [18, 29, 12, 2], [28, 29, 2, 7],
	[70, 24, 2, 5], [60, 28, 12, 2], [60, 28, 2, 8],
	[24, 40, 2, 5], [16, 44, 10, 2], [16, 44, 2, 8],
	[70, 8, 2, 5], [62, 12, 10, 2], [62, 12, 2, 8],
	[60, 40, 2, 10], [60, 48, 8, 2],
]
const GARAGE_POCKET := [69, 46, 5, 5]
const GARAGE_ZONE := [70, 47, 3, 3]
const HOME_RECT := [62, 41, 15, 5]
const PARK_RECT := [35, 8, 18, 28]
const GW_START := [[420.0, 205.0], [340.0, 275.0], [260.0, 205.0]]
const TRAFFIC_COLS := [Color(0.65, 0.2, 0.2), Color(0.2, 0.4, 0.65), Color(0.25, 0.55, 0.3), Color(0.8, 0.65, 0.2), Color(0.5, 0.5, 0.55), Color(0.55, 0.3, 0.6)]
const BUILDING_COLS := [Color(0.55, 0.3, 0.25), Color(0.5, 0.5, 0.55), Color(0.65, 0.55, 0.4), Color(0.35, 0.45, 0.55), Color(0.7, 0.65, 0.55), Color(0.3, 0.42, 0.34), Color(0.5, 0.35, 0.45), Color(0.6, 0.45, 0.3)]
const CAR_SEATS := [Vector2(8, -7), Vector2(-4, 7), Vector2(-4, -7), Vector2(8, 7)]
const BIKE_SEATS := [Vector2(2, 0), Vector2(-9, 0)]

var town_grid := PackedByteArray()
var town_kind := PackedByteArray()      # 0 solid, 1 road, 2 alley, 3 garage floor
var town_cover := PackedByteArray()     # 1 building, 2 park
var town_built := false
var town_buildings: Array = []
var town_trees: Array = []
var town_mouths: Array = []
var town_nodes: Array = []
var town_astar_roads: AStarGrid2D
var town_astar_all: AStarGrid2D
var garage_open := true
var town_aware := true
var gw_initial := 2


# ------------------------------------------------------------- town building
func _town_carve(r: Array, kind: int) -> void:
	for y in range(r[1], r[1] + r[3]):
		for x in range(r[0], r[0] + r[2]):
			var i: int = y * TCOLS + x
			town_grid[i] = 0
			town_kind[i] = kind


func _town_mark(r: Array, v: int) -> void:
	for y in range(r[1], r[1] + r[3]):
		for x in range(r[0], r[0] + r[2]):
			town_cover[y * TCOLS + x] = v


func _town_rect_free(x: int, y: int, w: int, h: int) -> bool:
	for yy in range(y - 1, y + h + 1):
		for xx in range(x - 1, x + w + 1):
			if xx < 0 or yy < 0 or xx >= TCOLS or yy >= TROWS:
				continue
			var i := yy * TCOLS + xx
			var inside := xx >= x and xx < x + w and yy >= y and yy < y + h
			if town_grid[i] == 0:
				return false
			if inside and town_cover[i] != 0:
				return false
			if not inside and town_cover[i] == 1:
				return false
	return true


func _town_center(t: Vector2i) -> Vector2:
	return Vector2((float(t.x) + 0.5) * TT, (float(t.y) + 0.5) * TT)


func _town_tile(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(floor(p.x / TT)), 0, TCOLS - 1), clampi(int(floor(p.y / TT)), 0, TROWS - 1))


func _build_town() -> void:
	if town_built:
		return
	town_built = true
	town_grid.resize(TCOLS * TROWS)
	town_grid.fill(1)
	town_kind.resize(TCOLS * TROWS)
	town_kind.fill(0)
	town_cover.resize(TCOLS * TROWS)
	town_cover.fill(0)
	for r in TOWN_ROADS:
		_town_carve(r, 1)
	for r in TOWN_ALLEYS:
		_town_carve(r, 2)
	_town_carve(GARAGE_POCKET, 3)
	# alley mouths (where an alley meets a road) get ground markings
	town_mouths.clear()
	for r in TOWN_ALLEYS:
		for y in range(r[1], r[1] + r[3]):
			for x in range(r[0], r[0] + r[2]):
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx: int = x + d.x
					var ny: int = y + d.y
					if nx >= 0 and ny >= 0 and nx < TCOLS and ny < TROWS and town_kind[ny * TCOLS + nx] == 1:
						town_mouths.append([_town_center(Vector2i(x, y)), Vector2(-d.x, -d.y)])
	# intersections used as patrol nodes
	town_nodes.clear()
	for nx in [8, 32, 56, 80]:
		for ny in [6, 22, 38, 54]:
			if town_kind[ny * TCOLS + nx] == 1:
				town_nodes.append(Vector2i(nx, ny))
	# buildings
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	town_buildings.clear()
	town_buildings.append([HOME_RECT[0], HOME_RECT[1], HOME_RECT[2], HOME_RECT[3], 99])
	_town_mark(HOME_RECT, 1)
	_town_mark(PARK_RECT, 2)
	for tb in TOWN_BLOCKS:
		_town_mark([tb[0], tb[1], tb[2], tb[3]], 3)
	for rv in TOWN_RIVERS:
		_town_mark(rv, 4)
	var y := 1
	while y < TROWS - 3:
		var depth := rng.randi_range(4, 6)
		var x := 1
		while x < TCOLS - 3:
			var w := rng.randi_range(4, 8)
			if _town_rect_free(x, y, w, depth):
				town_buildings.append([x, y, w, depth, rng.randi_range(0, 7)])
				_town_mark([x, y, w, depth], 1)
				x += w + 1
			else:
				x += 1
		y += 1
	# trees on every free solid tile (more in the park)
	town_trees.clear()
	for ty in TROWS:
		for tx in TCOLS:
			var i := ty * TCOLS + tx
			if town_grid[i] == 1 and (town_cover[i] == 0 or town_cover[i] == 2):
				var hsh := absi(tx * 73856093 ^ ty * 19349663) % 1000
				var chance := 330 if town_cover[i] == 2 else 140
				if hsh < chance:
					town_trees.append([float(tx * TT) + 8.0 + float(hsh % 24), float(ty * TT) + 8.0 + float((hsh / 7) % 24), 12.0 + float(hsh % 9)])
	_town_extras()
	town_astar_roads = _town_make_astar(false)
	town_astar_all = _town_make_astar(true)


func _town_make_astar(include_alleys: bool) -> AStarGrid2D:
	var a := AStarGrid2D.new()
	a.region = Rect2i(0, 0, TCOLS, TROWS)
	a.cell_size = Vector2(TT, TT)
	a.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	a.update()
	for y in TROWS:
		for x in TCOLS:
			var k: int = town_kind[y * TCOLS + x]
			var ok := (k == 1) or (include_alleys and k == 2)
			if not ok:
				a.set_point_solid(Vector2i(x, y), true)
				continue
			var near := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nx := x + dx
					var ny := y + dy
					if nx < 0 or ny < 0 or nx >= TCOLS or ny >= TROWS or town_grid[ny * TCOLS + nx] == 1:
						near = true
			if near:
				a.set_point_weight_scale(Vector2i(x, y), 3.0)
	return a


func _town_open_tile(a: AStarGrid2D, t: Vector2i) -> Vector2i:
	if not a.is_point_solid(t):
		return t
	for r in range(1, 4):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var n := Vector2i(t.x + dx, t.y + dy)
				if a.is_in_boundsv(n) and not a.is_point_solid(n):
					return n
	return t


func _town_path(a: AStarGrid2D, from_px: Vector2, to_px: Vector2) -> Array:
	var s := _town_open_tile(a, _town_tile(from_px))
	var e := _town_open_tile(a, _town_tile(to_px))
	if a.is_point_solid(s) or a.is_point_solid(e):
		return []
	var path: Array[Vector2i] = a.get_id_path(s, e)
	return path


func _town_solid(tx: int, ty: int) -> bool:
	if tx < 0 or ty < 0 or tx >= TCOLS or ty >= TROWS:
		return true
	if tx == GARAGE_DOOR_X and (ty == 48 or ty == 49):
		return not garage_open
	return town_grid[ty * TCOLS + tx] == 1


func _town_solid_px(p: Vector2) -> bool:
	return _town_solid(int(floor(p.x / TT)), int(floor(p.y / TT)))


func _town_los(a: Vector2, b: Vector2) -> bool:
	var n := int(a.distance_to(b) / 16.0)
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / float(n))
		var tx := int(floor(p.x / TT))
		var ty := int(floor(p.y / TT))
		if tx < 0 or ty < 0 or tx >= TCOLS or ty >= TROWS:
			return false
		if town_grid[ty * TCOLS + tx] == 1:
			return false
	return true


func _town_random_road_point(near: Vector2, dmin: float, dmax: float) -> Dictionary:
	for attempt in 30:
		var r: Array = TOWN_ROADS[randi() % MAIN_ROADS]
		var horiz: bool = r[2] > r[3]
		var lane := 40.0 if randf() < 0.5 else -40.0
		var p: Vector2
		var dirv: Vector2
		if horiz:
			var yc := (float(r[1]) + float(r[3]) * 0.5) * TT
			p = Vector2(randf_range(float(r[0] * TT) + 60.0, float((r[0] + r[2]) * TT) - 60.0), yc + lane)
			dirv = Vector2(1, 0) if lane > 0.0 else Vector2(-1, 0)
		else:
			var xc := (float(r[0]) + float(r[2]) * 0.5) * TT
			p = Vector2(xc - lane, randf_range(float(r[1] * TT) + 60.0, float((r[1] + r[3]) * TT) - 60.0))
			dirv = Vector2(0, 1) if lane > 0.0 else Vector2(0, -1)
		var d := p.distance_to(near)
		if d >= dmin and d <= dmax and not _town_solid_px(p):
			return {"pos": p, "dir": dirv}
	return {}


func _garage_zone_rect() -> Rect2:
	return Rect2(float(GARAGE_ZONE[0] * TT), float(GARAGE_ZONE[1] * TT), float(GARAGE_ZONE[2] * TT), float(GARAGE_ZONE[3] * TT))


func _garage_center() -> Vector2:
	return _garage_zone_rect().get_center()


# ----------------------------------------------------------------- vehicles
func _my_veh():
	var me = players.get(my_id)
	if me == null or me.veh == -1:
		return null
	return gw_veh.get(me.veh)


func _gw_active_list() -> Array:
	var out := []
	for vid in gw_veh:
		var v: Dictionary = gw_veh[vid]
		if not v.finished and not v.dead:
			out.append(v)
	return out


func _gw_cam_target() -> Vector2:
	var mv = _my_veh()
	if mv != null and not mv.dead:
		return mv.rpos
	var best := Vector2.ZERO
	var found := false
	for vid in gw_veh:
		var v: Dictionary = gw_veh[vid]
		if not v.dead and not found:
			best = v.rpos
			found = true
	if found:
		return best
	for vid in gw_veh:
		return gw_veh[vid].rpos
	return Vector2(420, 205)


func _gw_make_vehicle(vid: int, kind: int, pos: Vector2, occ: Array) -> Dictionary:
	var np := float(players.size() - 1)
	var hp := (300.0 + 40.0 * np) if kind == 0 else (120.0 + 20.0 * np)
	return {
		"id": vid, "kind": kind, "pos": pos, "rpos": pos, "angle": 0.0, "rangle": 0.0,
		"speed": 0.0, "hp": hp, "maxhp": hp, "vp": Vector2.ZERO, "hit_cd": 0.0,
		"mass": 1.0 if kind == 0 else 0.5, "rad": 16.0 if kind == 0 else 10.0,
		"driver": (occ[0] if not occ.is_empty() else -1), "seats": occ, "steer": 0.0, "throttle": 0.0, "finished": false, "dead": false,
	}


func _gw_reset_local() -> void:
	_build_town()
	gw_active = true
	gw_veh.clear()
	gw_police.clear()
	gw_traffic.clear()
	gw_traffic_seq = 0
	gw_kills = 0
	town_aware = true
	garage_open = false
	bullets.clear()
	noises.clear()
	guards.clear()
	fx.clear()
	story_t = 8.0
	for id in players:
		var p = players[id]
		p.fire = false
		p.fire_cd = 0.0
		p.caught = false
		p.hp = MAX_HP
		p.veh = -1
		p.out = false


func _gw_apply_start(vdata: Array) -> void:
	_gw_reset_local()
	for e in vdata:
		var occ: Array = e[3]
		gw_veh[e[0]] = _gw_make_vehicle(e[0], e[1], e[2], occ)
		for sid in occ:
			if players.has(sid):
				players[sid].veh = e[0]
	for id in players:
		if players[id].veh == -1:
			players[id].out = true


func _start_getaway() -> void:
	escape_active = false
	var vdata := []
	var li := 0
	for i in veh_map.size():
		var vm: Dictionary = veh_map[i]
		var occ := []
		for sid in vm.seats:
			if sid != -1:
				occ.append(sid)
		if occ.is_empty():
			continue
		var sp: Array = GW_START[li % 3]
		vdata.append([i, vm.kind, Vector2(float(sp[0]), float(sp[1])), occ])
		li += 1
	for id in players:
		players[id].seated = -1
		players[id].seat = -1
	_gw_launch(vdata)


func _gw_launch(vdata: Array) -> void:
	gw_vdata = vdata
	gw_obs = []
	_gw_apply_start(vdata)
	gw_t0 = time_elapsed
	gw_spawn_t = 1.0
	gw_tr_t = 0.0
	gw_id_seq = 0
	gw_initial = 2
	lost_kind = 0
	_set_phase(Phase.GETAWAY)
	rpc_gw_start.rpc(vdata)
	_announce("GETAWAY! Lose the police in the back alleys, then park in YOUR garage!")


func _gw_fail() -> void:
	lost_kind = 0
	_announce("Every vehicle is wrecked! The police got you.")
	_set_phase(Phase.LOST)
	rpc_gw_fail.rpc(0)


func _take_wheel(id: int) -> void:
	if phase != Phase.GETAWAY or not players.has(id):
		return
	var p = players[id]
	if p.veh == -1 or not gw_veh.has(p.veh):
		return
	var v: Dictionary = gw_veh[p.veh]
	if v.dead or v.finished or v.driver == id:
		return
	var seats: Array = v.seats
	seats.erase(id)
	seats.insert(0, id)
	v.driver = id
	v.steer = 0.0
	v.throttle = 0.0
	_announce("%s takes the wheel!" % _pname(id))


func _gw_kill_police(pid: int, killer: int) -> void:
	if not gw_police.has(pid):
		return
	var pc: Dictionary = gw_police[pid]
	rpc_fx.rpc(6, pc.pos, 0.0)
	gw_police.erase(pid)
	gw_kills += 1
	if killer != -1 and players.has(killer):
		players[killer].kills += 1


func _gw_local_update(_delta: float) -> void:
	var me = players.get(my_id)
	var v = _my_veh()
	if me == null or v == null or v.dead or v.finished:
		return
	var steer := Input.get_axis("left", "right")
	var thr := Input.get_axis("down", "up")
	if touch_enabled and touch_joy_id != -1:
		steer = touch_joy_vector.x
		thr = -touch_joy_vector.y
	var aim_world := get_viewport().get_canvas_transform().affine_inverse() * touch_aim_pos if touch_enabled and touch_aim_id != -1 else get_global_mouse_position()
	var aim := (aim_world - (v.rpos as Vector2)).angle()
	var fire := Input.is_action_pressed("fire")
	me.aim = aim
	me.fire = fire
	if is_host:
		if v.driver == my_id:
			v.steer = steer
			v.throttle = thr
	else:
		rpc_gw_input.rpc_id(1, steer, thr, aim, fire)


# ----------------------------------------------------------- vehicle physics
func _gw_move(v: Dictionary, dt: float) -> void:
	var f := Vector2.from_angle(v.angle)
	v.pos = (v.pos as Vector2) + f * v.speed * dt + (v.vp as Vector2) * dt
	v.vp = (v.vp as Vector2) * maxf(0.0, 1.0 - 3.5 * dt)
	v.hit_cd = maxf(0.0, v.hit_cd - dt)


func _gw_circles(v: Dictionary) -> Array:
	var f := Vector2.from_angle(v.angle)
	var p: Vector2 = v.pos
	if v.rad < 12.0:
		return [p - f * 10.0, p + f * 10.0]
	return [p - f * 22.0, p, p + f * 22.0]


func _gw_hurt(v: Dictionary, dmg: float) -> void:
	v.hit_cd = 0.25
	if v.has("hp"):
		v.hp -= dmg


func _town_collide(v: Dictionary) -> void:
	var push := Vector2.ZERO
	var count := 0
	var rad: float = v.rad
	for cp in _gw_circles(v):
		var tx0 := int(floor((cp.x - rad) / TT))
		var tx1 := int(floor((cp.x + rad) / TT))
		var ty0 := int(floor((cp.y - rad) / TT))
		var ty1 := int(floor((cp.y + rad) / TT))
		for ty in range(ty0, ty1 + 1):
			for tx in range(tx0, tx1 + 1):
				if not _town_solid(tx, ty):
					continue
				var rx := clampf(cp.x, float(tx * TT), float(tx * TT + TT))
				var ry := clampf(cp.y, float(ty * TT), float(ty * TT + TT))
				var d: Vector2 = cp - Vector2(rx, ry)
				var dist := d.length()
				if dist < rad:
					var n: Vector2
					if dist > 0.001:
						n = d / dist
					else:
						n = (cp - Vector2(float(tx * TT) + TT * 0.5, float(ty * TT) + TT * 0.5)).normalized()
					push += n * (rad - dist)
					count += 1
	if count == 0:
		return
	var avg := push / float(count)
	v.pos = (v.pos as Vector2) + avg
	var nrm := avg.normalized()
	var vel: Vector2 = Vector2.from_angle(v.angle) * v.speed + (v.vp as Vector2)
	var into := vel.dot(nrm)
	if into < 0.0:
		v.speed *= 0.82
		v.vp = (v.vp as Vector2) + nrm * absf(into) * 0.35
		if absf(into) > 140.0 and v.hit_cd <= 0.0:
			_gw_hurt(v, clampf((absf(into) - 120.0) * 0.05, 1.0, 12.0))
			rpc_fx.rpc(1, v.pos, 0.0)


func _gw_collide(a: Dictionary, b: Dictionary) -> void:
	var pa: Vector2 = a.pos
	var pb: Vector2 = b.pos
	if pa.distance_to(pb) > 84.0:
		return
	var ca := _gw_circles(a)
	var cb := _gw_circles(b)
	var rsum: float = float(a.rad) + float(b.rad)
	var push := Vector2.ZERO
	var count := 0
	for p1 in ca:
		for p2 in cb:
			var d: Vector2 = p1 - p2
			var dist := d.length()
			var pen := rsum - dist
			if pen > 0.0:
				var n := d / dist if dist > 0.001 else Vector2(0, 1)
				push += n * pen
				count += 1
	if count == 0:
		return
	var avg := push / float(count)
	var pen_avg := avg.length()
	var nrm := avg / pen_avg if pen_avg > 0.001 else Vector2(0, 1)
	var ma: float = a.mass
	var mb: float = b.mass
	var sa := mb / (ma + mb)
	a.pos = pa + nrm * pen_avg * sa
	b.pos = pb - nrm * pen_avg * (1.0 - sa)
	var fa := Vector2.from_angle(a.angle)
	var fb := Vector2.from_angle(b.angle)
	var va: Vector2 = fa * a.speed + (a.vp as Vector2)
	var vb: Vector2 = fb * b.speed + (b.vp as Vector2)
	var rel := (va - vb).dot(nrm)
	if rel >= 0.0:
		return
	var j := -1.15 * rel / (1.0 / ma + 1.0 / mb)
	var ja := nrm * (j / ma)
	var jb := -nrm * (j / mb)
	a.speed = clampf(a.speed + ja.dot(fa), -150.0, 520.0)
	a.vp = (a.vp as Vector2) + (ja - fa * ja.dot(fa))
	b.speed = clampf(b.speed + jb.dot(fb), -150.0, 520.0)
	b.vp = (b.vp as Vector2) + (jb - fb * jb.dot(fb))
	if a.has("bump_t"):
		a.bump_t = 1.5
	if b.has("bump_t"):
		b.bump_t = 1.5
	var impact := -rel
	if impact > 70.0:
		var dmg := clampf((impact - 60.0) * 0.06, 1.0, 14.0)
		if a.hit_cd <= 0.0:
			_gw_hurt(a, dmg)
		if b.hit_cd <= 0.0:
			_gw_hurt(b, dmg)
		rpc_fx.rpc(2, (pa + pb) * 0.5, 0.0)


# ------------------------------------------------------------------- police
func _gw_spawn_police(near: Vector2, tier: int) -> void:
	var sp := _town_random_road_point(near, 900.0, 1500.0)
	if sp.is_empty():
		return
	gw_id_seq += 1
	var pos: Vector2 = sp.pos
	var ang: float = (sp.dir as Vector2).angle()
	gw_police[gw_id_seq] = {
		"pos": pos, "rpos": pos, "angle": ang, "rangle": ang,
		"hp": 70.0 + 12.0 * float(tier), "type": (1 if randf() < 0.4 else 0),
		"fire_cd": 1.5, "speed": 200.0, "vp": Vector2.ZERO, "hit_cd": 0.0, "mass": 1.0, "rad": 16.0,
		"state": 1, "last_seen": near, "lost_t": 0.0, "search_t": 0.0, "goal": Vector2.ZERO,
		"path": [], "repath": 0.0, "stuck_t": 0.0, "rev_t": 0.0,
	}


func _gw_police_ai(pc: Dictionary, act: Array, dt: float, tier: int) -> void:
	var pp: Vector2 = pc.pos
	var seen: Dictionary = {}
	var seen_d := 1.0e9
	for v in act:
		var vp: Vector2 = v.pos
		var d := pp.distance_to(vp)
		if d < 640.0 and d < seen_d and _town_los(pp, vp):
			seen = v
			seen_d = d
	var sees := not seen.is_empty()
	if sees:
		pc.state = 1
		pc.last_seen = seen.pos
		pc.lost_t = 0.0
	else:
		pc.lost_t += dt
		if pc.state == 1 and pc.lost_t > 6.0:
			pc.state = 2
			pc.search_t = 20.0
			pc.goal = pc.last_seen
			pc.path = []
		elif pc.state == 2:
			pc.search_t -= dt
			if pc.search_t <= 0.0:
				pc.state = 0
				pc.goal = Vector2.ZERO
				pc.path = []
	var grid: AStarGrid2D = town_astar_all if pc.state == 1 else town_astar_roads
	var goal: Vector2 = pc.last_seen
	var spd := 215.0
	if pc.state == 1:
		var sspeed := 300.0
		if sees:
			sspeed = float(seen.speed)
		spd = clampf(sspeed + 60.0, 230.0, 440.0)
	else:
		var cur_goal: Vector2 = pc.goal
		if cur_goal == Vector2.ZERO or pp.distance_to(cur_goal) < 130.0:
			var nd: Vector2i = town_nodes[randi() % town_nodes.size()]
			pc.goal = _town_center(nd)
			pc.path = []
		goal = pc.goal
	pc.repath -= dt
	if pc.repath <= 0.0 or (pc.path as Array).is_empty():
		pc.repath = 0.6
		pc.path = _town_path(grid, pp, goal)
	var path: Array = pc.path
	while path.size() > 1 and pp.distance_to(_town_center(path[0])) < 56.0:
		path.remove_at(0)
	var look := goal
	if not path.is_empty():
		look = _town_center(path[mini(2, path.size() - 1)])
	var want := (look - pp).angle()
	var diff := absf(angle_difference(pc.angle, want))
	pc.angle = lerp_angle(pc.angle, want, minf(1.0, 3.4 * dt))
	if diff > 0.7:
		spd *= 0.55
	if pc.rev_t > 0.0:
		pc.rev_t -= dt
		pc.speed = lerpf(pc.speed, -110.0, minf(1.0, 4.0 * dt))
	else:
		pc.speed = lerpf(pc.speed, spd, minf(1.0, 2.0 * dt))
		if absf(pc.speed) < 40.0 and pp.distance_to(goal) > 120.0:
			pc.stuck_t += dt
			if pc.stuck_t > 1.4:
				pc.stuck_t = 0.0
				pc.rev_t = 0.8
		else:
			pc.stuck_t = 0.0
	pc.fire_cd -= dt
	if pc.state == 1 and sees and pc.type == 1 and seen_d < 300.0 and pc.fire_cd <= 0.0:
		pc.fire_cd = 1.3
		var ang := ((seen.pos as Vector2) - pp).angle() + randf_range(-0.12, 0.12)
		bullets.append({"pos": pp, "vel": Vector2.from_angle(ang) * 460.0, "team": -1, "owner": -1, "dmg": 4.0 + 0.5 * float(tier), "life": 1.0})
		rpc_fx.rpc(0, pp, ang)
	if sees and seen_d < 90.0:
		seen.hp -= (2.0 + 0.4 * float(tier)) * dt


# ------------------------------------------------------------------ traffic
func _gw_spawn_traffic(near: Vector2) -> void:
	var sp := _town_random_road_point(near, 800.0, 1500.0)
	if sp.is_empty():
		return
	var pos: Vector2 = sp.pos
	for tid in gw_traffic:
		if ((gw_traffic[tid].pos as Vector2)).distance_to(pos) < 120.0:
			return
	var dirv: Vector2 = sp.dir
	gw_traffic_seq += 1
	var base := randf_range(110.0, 210.0)
	var ang := dirv.angle()
	var horiz: bool = absf(dirv.x) > 0.5
	gw_traffic[gw_traffic_seq] = {
		"pos": pos, "rpos": pos, "angle": ang, "rangle": ang, "bang": ang, "speed": base, "base": base,
		"lane": (pos.y if horiz else pos.x), "horiz": horiz, "kind": randi_range(0, 5),
		"vp": Vector2.ZERO, "hit_cd": 0.0, "mass": 1.3, "bump_t": 0.0, "rad": 16.0,
	}


func _gw_tick(dt: float) -> void:
	time_elapsed += dt
	var tier := _tier()
	var np_count := players.size()
	var act := _gw_active_list()
	if act.is_empty():
		var any_ok := false
		for vid in gw_veh:
			if gw_veh[vid].finished:
				any_ok = true
		if any_ok:
			_announce("You are home safe!")
			_end_round(0)
		else:
			_gw_fail()
		return
	var ref: Dictionary = act[0]
	garage_open = not town_aware

	# ---- your vehicles
	var gz := _garage_zone_rect()
	for v in act:
		var drv = players.get(v.driver)
		var is_car: bool = (v.kind == 0)
		var top := 420.0 if is_car else 520.0
		var acc := 300.0 if is_car else 380.0
		var srate := 2.4 if is_car else 3.4
		if drv != null:
			top *= float(BUFFS[drv.buff].car)
		if v.throttle > 0.0:
			v.speed = minf(top, v.speed + acc * dt)
		elif v.throttle < 0.0:
			v.speed = maxf(-120.0, v.speed - 520.0 * dt)
		else:
			v.speed = move_toward(v.speed, 0.0, 70.0 * dt)
		if v.speed > top:
			v.speed = move_toward(v.speed, top, 200.0 * dt)
		var grip := clampf(absf(v.speed) / 180.0, 0.0, 1.0)
		var dirn := 1.0 if v.speed >= 0.0 else -1.0
		v.angle = wrapf(v.angle + v.steer * srate * grip * dirn * dt, -PI, PI)
		_gw_move(v, dt)
		_town_collide(v)

	# ---- police: sight, chase, search, patrol
	var spawn_ok := gw_police.size() < mini(9, 3 + np_count + tier + act.size())
	gw_spawn_t -= dt
	if gw_spawn_t <= 0.0 and spawn_ok:
		if gw_initial > 0:
			gw_initial -= 1
			gw_spawn_t = 0.8
			_gw_spawn_police((ref.pos as Vector2), tier)
		elif town_aware:
			gw_spawn_t = maxf(4.0, 9.0 - 0.8 * float(tier))
			_gw_spawn_police((ref.pos as Vector2), tier)
		else:
			gw_spawn_t = 2.0
	for pid in gw_police:
		var pc: Dictionary = gw_police[pid]
		_gw_police_ai(pc, act, dt, tier)
		_gw_move(pc, dt)
		_town_collide(pc)
	# radio: units that know where you are tell their neighbours
	var aware := false
	for pid in gw_police:
		var pc2: Dictionary = gw_police[pid]
		if pc2.state == 1 and pc2.lost_t < 4.0:
			aware = true
			for oid in gw_police:
				var oc: Dictionary = gw_police[oid]
				if oc.state != 1 and (oc.pos as Vector2).distance_to(pc2.pos) < 800.0:
					oc.state = 1
					oc.last_seen = pc2.last_seen
					oc.lost_t = 2.0
					oc.path = []
	if gw_initial > 0:
		aware = true
	town_aware = aware

	# ---- traffic
	if time_elapsed - gw_t0 > 2.0:
		gw_tr_t -= dt
		if gw_tr_t <= 0.0:
			gw_tr_t = 0.4
			if gw_traffic.size() < 8 + 2 * tier + np_count + act.size() * 2:
				_gw_spawn_traffic((ref.pos as Vector2))
	var gone := []
	for tid in gw_traffic:
		var tv: Dictionary = gw_traffic[tid]
		var tf := Vector2.from_angle(tv.angle)
		var tperp := Vector2(-tf.y, tf.x)
		var blocked := false
		for oid in gw_traffic:
			if oid == tid:
				continue
			var rel: Vector2 = (gw_traffic[oid].pos as Vector2) - (tv.pos as Vector2)
			var al := rel.dot(tf)
			if al > 0.0 and al < 110.0 and absf(rel.dot(tperp)) < 34.0:
				blocked = true
				break
		if blocked:
			tv.speed = move_toward(tv.speed, 20.0, 260.0 * dt)
		else:
			tv.speed = move_toward(tv.speed, tv.base, 120.0 * dt)
		tv.bump_t = maxf(0.0, tv.bump_t - dt)
		if tv.bump_t <= 0.0:
			var tp: Vector2 = tv.pos
			if tv.horiz:
				tp.y = lerpf(tp.y, tv.lane, minf(1.0, 1.5 * dt))
			else:
				tp.x = lerpf(tp.x, tv.lane, minf(1.0, 1.5 * dt))
			tv.pos = tp
			tv.angle = move_toward(tv.angle, tv.bang, 1.2 * dt)
		_gw_move(tv, dt)
		var tpos: Vector2 = tv.pos
		var tt := _town_tile(tpos)
		var far := true
		for v in act:
			if tpos.distance_to(v.pos) < 1900.0:
				far = false
		if far or town_kind[tt.y * TCOLS + tt.x] != 1:
			gone.append(tid)
	for tid in gone:
		gw_traffic.erase(tid)

	# ---- solid vehicles: everything bumps everything
	var veh := []
	for v in act:
		veh.append(v)
	for pid in gw_police:
		veh.append(gw_police[pid])
	for tid in gw_traffic:
		veh.append(gw_traffic[tid])
	for i in veh.size():
		for j in range(i + 1, veh.size()):
			_gw_collide(veh[i], veh[j])
	for v in act:
		_town_collide(v)
	for pid in gw_police:
		_town_collide(gw_police[pid])
	var dead_ids := []
	for pid in gw_police:
		if gw_police[pid].hp <= 0.0:
			dead_ids.append(pid)
	for pid in dead_ids:
		_gw_kill_police(pid, -1)

	# ---- parking in the garage / wrecks
	var fin := 0
	for vid in gw_veh:
		if gw_veh[vid].finished:
			fin += 1
	for v in act:
		if v.hp <= 0.0:
			v.dead = true
			v.speed = 0.0
			rpc_fx.rpc(6, v.pos, 0.0)
			_announce("%s was destroyed!" % ("The car" if v.kind == 0 else "A bike"))
			for sid in v.seats:
				if players.has(sid):
					players[sid].out = true
		elif gz.has_point(v.pos) and absf(v.speed) < 100.0:
			v.finished = true
			v.speed = 0.0
			var slots := [Vector2(0, 0), Vector2(0, -42), Vector2(0, 42)]
			v.pos = gz.get_center() + (slots[fin % 3] as Vector2)
			v.angle = 0.0
			v.vp = Vector2.ZERO
			fin += 1
			_announce("%s is parked safe in the garage!" % ("The car" if v.kind == 0 else "A bike"))
			rpc_fx.rpc(12, v.pos, 0.0)

	# ---- shooting out of the windows
	for id in players:
		var p = players[id]
		p.fire_cd = maxf(0.0, p.fire_cd - dt)
		if p.out or p.veh == -1 or not gw_veh.has(p.veh):
			continue
		var pv: Dictionary = gw_veh[p.veh]
		if pv.dead or pv.finished:
			continue
		if p.fire and p.fire_cd <= 0.0:
			var is_drv: bool = (id == pv.driver)
			p.fire_cd = 0.36 if is_drv else 0.18
			var dir := Vector2.from_angle(p.aim)
			var dmg := 18.0 * float(BUFFS[p.buff].dmg) * (0.7 if is_drv else 1.0)
			var origin: Vector2 = (pv.pos as Vector2) + dir * 26.0
			bullets.append({"pos": origin, "vel": dir * (BULLET_SPEED * 1.1), "team": 0, "owner": id, "dmg": dmg, "life": 0.9})
			var quiet: bool = bool(BUFFS[p.buff].silenced) or p.silencer
			rpc_fx.rpc(10 if quiet else 0, origin, p.aim)

	# ---- bullets (stopped by buildings and traffic)
	for i in range(bullets.size() - 1, -1, -1):
		var b: Dictionary = bullets[i]
		b.life -= dt
		var dead: bool = b.life <= 0.0
		for s in 2:
			if dead:
				break
			b.pos += b.vel * (dt * 0.5)
			if _town_solid_px(b.pos):
				rpc_fx.rpc(1, b.pos, 0.0)
				dead = true
				break
			for tid in gw_traffic:
				if ((gw_traffic[tid].pos as Vector2)).distance_to(b.pos) < 22.0:
					rpc_fx.rpc(1, b.pos, 0.0)
					dead = true
					break
			if dead:
				break
			if b.team == 0:
				for pid in gw_police.keys():
					var pc3: Dictionary = gw_police[pid]
					if (pc3.pos as Vector2).distance_to(b.pos) < 22.0:
						pc3.hp -= b.dmg
						pc3.state = 1
						pc3.last_seen = ref.pos
						pc3.lost_t = 0.0
						rpc_fx.rpc(2, b.pos, 0.0)
						if pc3.hp <= 0.0:
							_gw_kill_police(pid, b.owner)
						dead = true
						break
			else:
				for v in act:
					if v.dead or v.finished:
						continue
					if (v.pos as Vector2).distance_to(b.pos) < float(v.rad) + 8.0:
						v.hp -= b.dmg
						rpc_fx.rpc(2, b.pos, 0.0)
						dead = true
						break
		if dead:
			bullets.remove_at(i)

	tick += 1
	if tick % 2 == 0:
		_gw_broadcast()


func _gw_broadcast() -> void:
	var vs := []
	for vid in gw_veh:
		var v: Dictionary = gw_veh[vid]
		vs.append([vid, v.kind, v.pos, v.angle, v.speed, v.hp, v.maxhp, v.finished, v.dead, v.driver, v.seats])
	var ps := []
	for pid in gw_police:
		var pc: Dictionary = gw_police[pid]
		ps.append([pid, pc.pos, pc.angle, pc.hp, pc.type, pc.state])
	var trs := []
	for tid in gw_traffic:
		var tv: Dictionary = gw_traffic[tid]
		trs.append([tid, tv.pos, tv.angle, tv.kind])
	var bs := []
	for b in bullets:
		bs.append([b.pos, b.vel, b.team])
	var aims := {}
	for id in players:
		aims[id] = [players[id].aim, players[id].fire]
	rpc_gw_state.rpc({"v": vs, "p": ps, "tr": trs, "b": bs, "k": gw_kills, "t": time_elapsed, "a": aims, "tv": team_value, "aw": town_aware, "go": garage_open})


@rpc("authority", "call_remote", "reliable")
func rpc_gw_start(vdata: Array) -> void:
	gw_vdata = vdata
	gw_obs = []
	_gw_apply_start(vdata)
	_set_phase(Phase.GETAWAY)


@rpc("authority", "call_remote", "reliable")
func rpc_gw_fail(kind: int) -> void:
	lost_kind = kind
	_set_phase(Phase.LOST)


@rpc("authority", "call_remote", "unreliable")
func rpc_gw_state(s: Dictionary) -> void:
	if phase != Phase.GETAWAY:
		return
	for e in s["v"]:
		var vid: int = e[0]
		if not gw_veh.has(vid):
			var occ: Array = e[10]
			gw_veh[vid] = _gw_make_vehicle(vid, e[1], e[2], occ)
		var v: Dictionary = gw_veh[vid]
		v.pos = e[2]
		v.angle = e[3]
		v.speed = e[4]
		v.hp = e[5]
		v.maxhp = e[6]
		v.finished = e[7]
		v.dead = e[8]
		v.driver = e[9]
		v.seats = e[10]
		for sid in v.seats:
			if players.has(sid):
				players[sid].veh = vid
				players[sid].out = v.dead
	var seen := {}
	for e in s["p"]:
		var pid: int = e[0]
		seen[pid] = true
		if not gw_police.has(pid):
			gw_police[pid] = {"pos": e[1], "rpos": e[1], "angle": e[2], "rangle": e[2], "hp": e[3], "type": e[4], "state": e[5]}
		var pc: Dictionary = gw_police[pid]
		pc.pos = e[1]
		pc.angle = e[2]
		pc.hp = e[3]
		pc.state = e[5]
	for pid in gw_police.keys():
		if not seen.has(pid):
			gw_police.erase(pid)
	var seen_t := {}
	for e in s["tr"]:
		var tid: int = e[0]
		seen_t[tid] = true
		if not gw_traffic.has(tid):
			gw_traffic[tid] = {"pos": e[1], "rpos": e[1], "angle": e[2], "rangle": e[2], "kind": e[3]}
		var tv: Dictionary = gw_traffic[tid]
		tv.pos = e[1]
		tv.angle = e[2]
	for tid in gw_traffic.keys():
		if not seen_t.has(tid):
			gw_traffic.erase(tid)
	bullets.clear()
	for b in s["b"]:
		bullets.append({"pos": b[0], "vel": b[1], "team": b[2]})
	gw_kills = s["k"]
	team_value = s["tv"]
	time_elapsed = s["t"]
	town_aware = s["aw"]
	garage_open = s["go"]
	var aims: Dictionary = s["a"]
	for id in aims:
		if players.has(id):
			var ap = players[id]
			if id != my_id:
				ap.aim = aims[id][0]
			ap.fire = aims[id][1]


@rpc("any_peer", "call_remote", "unreliable_ordered")
func rpc_gw_input(steer: float, thr: float, aim: float, fire: bool) -> void:
	if not is_host or phase != Phase.GETAWAY:
		return
	var id := multiplayer.get_remote_sender_id()
	if not players.has(id):
		return
	var p = players[id]
	p.aim = aim
	p.fire = fire
	if p.veh != -1 and gw_veh.has(p.veh):
		var v: Dictionary = gw_veh[p.veh]
		if v.driver == id:
			v.steer = clampf(steer, -1.0, 1.0)
			v.throttle = clampf(thr, -1.0, 1.0)


@rpc("any_peer", "call_remote", "reliable")
func rpc_take_wheel() -> void:
	if is_host:
		_take_wheel(multiplayer.get_remote_sender_id())


# ------------------------------------------------------------ vehicle drawing
func _draw_car(c: Node2D, pos: Vector2, ang: float, col: Color, police: bool, t: float) -> void:
	c.draw_set_transform(pos + Vector2(3, 5), ang, Vector2.ONE)
	c.draw_rect(Rect2(-33, -16, 66, 32), Color(0, 0, 0, 0.35))
	c.draw_set_transform(pos, ang, Vector2.ONE)
	for wx in [-22.0, 14.0]:
		c.draw_rect(Rect2(wx, -19, 10, 5), Color(0.05, 0.05, 0.06))
		c.draw_rect(Rect2(wx, 14, 10, 5), Color(0.05, 0.05, 0.06))
	c.draw_rect(Rect2(-32, -15, 64, 30), col)
	c.draw_rect(Rect2(-32, -15, 64, 30), col.darkened(0.45), false, 2.0)
	if police:
		c.draw_rect(Rect2(-32, -4, 64, 8), Color(0.1, 0.1, 0.15))
	c.draw_rect(Rect2(2, -12, 16, 24), Color(0.15, 0.25, 0.4))
	c.draw_rect(Rect2(-22, -12, 8, 24), Color(0.12, 0.2, 0.32))
	c.draw_rect(Rect2(-12, -12, 14, 24), col.lightened(0.15))
	c.draw_rect(Rect2(30, -13, 3, 6), Color(1, 1, 0.7))
	c.draw_rect(Rect2(30, 7, 3, 6), Color(1, 1, 0.7))
	c.draw_rect(Rect2(-33, -13, 2, 6), Color(0.9, 0.1, 0.1))
	c.draw_rect(Rect2(-33, 7, 2, 6), Color(0.9, 0.1, 0.1))
	if police:
		var flip := sin(t * 14.0) > 0.0
		c.draw_rect(Rect2(-6, -12, 6, 12), Color(1, 0.15, 0.15) if flip else Color(0.4, 0.05, 0.05))
		c.draw_rect(Rect2(-6, 0, 6, 12), Color(0.2, 0.3, 1.0) if not flip else Color(0.05, 0.08, 0.35))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_bike(c: Node2D, pos: Vector2, ang: float, col: Color, _t: float) -> void:
	c.draw_set_transform(pos + Vector2(2, 4), ang, Vector2.ONE)
	c.draw_rect(Rect2(-23, -5, 46, 10), Color(0, 0, 0, 0.3))
	c.draw_set_transform(pos, ang, Vector2.ONE)
	c.draw_rect(Rect2(-24, -3, 14, 6), Color(0.05, 0.05, 0.06))
	c.draw_rect(Rect2(10, -3, 14, 6), Color(0.05, 0.05, 0.06))
	c.draw_rect(Rect2(-12, -4, 24, 8), col)
	c.draw_rect(Rect2(-12, -4, 24, 8), col.darkened(0.45), false, 1.5)
	c.draw_rect(Rect2(8, -9, 3, 18), Color(0.15, 0.15, 0.18))
	c.draw_rect(Rect2(-2, -3, 10, 6), col.lightened(0.25))
	c.draw_rect(Rect2(23, -2, 2, 4), Color(1, 1, 0.7))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_vehicle_riders(c: Node2D, pos: Vector2, ang: float, kind: int, seats: Array) -> void:
	for k in seats.size():
		var sid: int = seats[k]
		if sid == -1 or not players.has(sid):
			continue
		var p = players[sid]
		var off: Vector2 = CAR_SEATS[mini(k, 3)] if kind == 0 else BIKE_SEATS[mini(k, 1)]
		var wp := pos + off.rotated(ang)
		var bc: Color = BUFFS[p.buff].col
		c.draw_circle(wp, 5.5, Color(0.9, 0.72, 0.56))
		c.draw_arc(wp, 5.5, 0, TAU, 12, bc, 2.0)
		var d := Vector2.from_angle(p.aim)
		c.draw_line(wp + d * 5.0, wp + d * 17.0, Color(0.05, 0.05, 0.07), 3.0)


# ---------------------------------------------------------------- town drawing
func _tile_rect(r: Array) -> Rect2:
	return Rect2(float(r[0] * TT), float(r[1] * TT), float(r[2] * TT), float(r[3] * TT))


func _draw_getaway(c: Node2D, t: float) -> void:
	var focus: Vector2 = _gw_cam_target()
	var view := Rect2(focus - Vector2(1250.0, 720.0), Vector2(2500.0, 1440.0))
	c.draw_rect(view.intersection(Rect2(-200.0, -200.0, TOWN_W + 400.0, TOWN_H + 400.0)), Color(0.2, 0.34, 0.18))
	# central park
	_draw_park(c, view, t)
	_draw_rivers(c, view, t)
	# roads
	for r in TOWN_ROADS:
		var rr := _tile_rect(r)
		if not view.intersects(rr):
			continue
		c.draw_rect(rr.grow(14.0), Color(0.58, 0.58, 0.55))
	for r in TOWN_ROADS:
		var rr2 := _tile_rect(r)
		if not view.intersects(rr2):
			continue
		c.draw_rect(rr2, Color(0.2, 0.2, 0.23))
	for r in TOWN_ROADS:
		var rr3 := _tile_rect(r)
		if not view.intersects(rr3):
			continue
		var horiz: bool = r[2] > r[3]
		if horiz:
			var yc := rr3.position.y + rr3.size.y * 0.5
			var xa := maxf(rr3.position.x, view.position.x)
			var xb := minf(rr3.end.x, view.end.x)
			c.draw_line(Vector2(xa, yc - 3.0), Vector2(xb, yc - 3.0), Color(1, 0.8, 0.1), 3.0)
			c.draw_line(Vector2(xa, yc + 3.0), Vector2(xb, yc + 3.0), Color(1, 0.8, 0.1), 3.0)
			c.draw_line(Vector2(xa, rr3.position.y + 6.0), Vector2(xb, rr3.position.y + 6.0), Color(1, 1, 1, 0.55), 2.0)
			c.draw_line(Vector2(xa, rr3.end.y - 6.0), Vector2(xb, rr3.end.y - 6.0), Color(1, 1, 1, 0.55), 2.0)
		else:
			var xc := rr3.position.x + rr3.size.x * 0.5
			var ya := maxf(rr3.position.y, view.position.y)
			var yb := minf(rr3.end.y, view.end.y)
			c.draw_line(Vector2(xc - 3.0, ya), Vector2(xc - 3.0, yb), Color(1, 0.8, 0.1), 3.0)
			c.draw_line(Vector2(xc + 3.0, ya), Vector2(xc + 3.0, yb), Color(1, 0.8, 0.1), 3.0)
			c.draw_line(Vector2(rr3.position.x + 6.0, ya), Vector2(rr3.position.x + 6.0, yb), Color(1, 1, 1, 0.55), 2.0)
			c.draw_line(Vector2(rr3.end.x - 6.0, ya), Vector2(rr3.end.x - 6.0, yb), Color(1, 1, 1, 0.55), 2.0)
	# back alleys (narrow, darker, with markings at the mouth)
	for r in TOWN_ALLEYS:
		var ar := _tile_rect(r)
		if view.intersects(ar):
			c.draw_rect(ar, Color(0.15, 0.15, 0.17))
	for m in town_mouths:
		var mp: Vector2 = m[0]
		if view.has_point(mp):
			var md: Vector2 = m[1]
			var perp := Vector2(-md.y, md.x)
			for k in 2:
				var base := mp + md * (6.0 + float(k) * 12.0)
				c.draw_colored_polygon(PackedVector2Array([base + md * 8.0, base - md * 3.0 + perp * 9.0, base - md * 3.0 - perp * 9.0]), Color(1, 0.85, 0.2, 0.28))
	_draw_town_roadwork(c, view, t)
	# trees
	for tr in town_trees:
		var tp := Vector2(tr[0], tr[1])
		if view.has_point(tp):
			c.draw_circle(tp + Vector2(3, 4), float(tr[2]), Color(0, 0, 0, 0.25))
			c.draw_circle(tp, float(tr[2]), Color(0.08, 0.28, 0.12))
			c.draw_circle(tp + Vector2(-4, -3), float(tr[2]) * 0.78, Color(0.12, 0.38, 0.16))
			c.draw_circle(tp + Vector2(-5, -6), float(tr[2]) * 0.46, Color(0.2, 0.5, 0.24))
			c.draw_circle(tp + Vector2(3, 2), float(tr[2]) * 0.3, Color(0.1, 0.32, 0.14))
	# buildings (rooftops)
	_draw_town_buildings(c, view)
	for tb in TOWN_BLOCKS:
		var tbr := _tile_rect([tb[0], tb[1], tb[2], tb[3]])
		if view.intersects(tbr.grow(160.0)):
			_draw_blockade(c, tb, t)
	# the garage
	var gp := _tile_rect(GARAGE_POCKET)
	if view.intersects(gp.grow(60.0)):
		c.draw_rect(gp.grow(10.0), Color(0.3, 0.3, 0.32))
		c.draw_rect(gp, Color(0.36, 0.36, 0.4))
		var gz := _garage_zone_rect()
		c.draw_rect(gz, Color(0.5, 0.5, 0.2, 0.25))
		c.draw_rect(gz, Color(1, 0.9, 0.3, 0.6), false, 2.0)
		_txt_c(c, gz.get_center().x, gz.position.y - 10.0, "GARAGE", 14, Color(1, 0.95, 0.5), 200.0)
		var dr := Rect2(float(GARAGE_DOOR_X * TT), float(48 * TT), float(TT), float(2 * TT))
		if garage_open:
			c.draw_rect(dr, Color(0.1, 0.1, 0.12))
			c.draw_rect(dr, Color(0.3, 1.0, 0.5, 0.8), false, 3.0)
		else:
			c.draw_rect(dr, Color(0.7, 0.2, 0.2))
			for k in 4:
				c.draw_line(dr.position + Vector2(0, 10.0 + float(k) * 18.0), dr.position + Vector2(TT, 10.0 + float(k) * 18.0), Color(0.4, 0.1, 0.1), 3.0)
	c.draw_rect(view, Color(0.03, 0.04, 0.1, 0.26))
	# arrow to home
	var mv = _my_veh()
	if mv != null and not mv.dead and not mv.finished:
		_draw_arrow(c, mv.rpos, _garage_center(), Color(1, 0.9, 0.3, 0.8))
	for tid in gw_traffic:
		var tv: Dictionary = gw_traffic[tid]
		var tpos: Vector2 = tv.rpos
		if view.has_point(tpos):
			_draw_car(c, tpos, tv.rangle, TRAFFIC_COLS[tv.kind], false, t)
	for pid in gw_police:
		var pc: Dictionary = gw_police[pid]
		var ppos: Vector2 = pc.rpos
		if not view.has_point(ppos):
			continue
		_draw_car(c, ppos, pc.rangle, Color(0.92, 0.93, 0.97), true, t)
		c.draw_rect(Rect2(ppos.x - 14.0, ppos.y - 32.0, 28.0, 4.0), Color(0, 0, 0, 0.7))
		c.draw_rect(Rect2(ppos.x - 13.0, ppos.y - 31.0, 26.0 * clampf(pc.hp / 100.0, 0.0, 1.0), 2.0), Color(1.0, 0.4, 0.3))
		if pc.state == 1:
			_txt_c(c, ppos.x, ppos.y - 44.0, "!", 22, Color(1, 0.2, 0.2), 60.0)
		elif pc.state == 2:
			_txt_c(c, ppos.x, ppos.y - 42.0, "?", 20, Color(1, 0.75, 0.2), 60.0)
	for vid in gw_veh:
		var v: Dictionary = gw_veh[vid]
		if v.dead:
			continue
		var vp: Vector2 = v.rpos
		var va: float = v.rangle
		if v.hp < float(v.maxhp) * 0.4:
			for k in 3:
				c.draw_circle(vp - Vector2.from_angle(va) * (34.0 + float(k) * 10.0) + Vector2(sin(t * 8.0 + float(k)) * 4.0, 0.0), 6.0 + float(k) * 3.0, Color(0.2, 0.2, 0.2, 0.4))
		if v.kind == 0:
			_draw_car(c, vp, va, TEAM_COL[0], false, t)
		else:
			_draw_bike(c, vp, va, Color(1.0, 0.6, 0.2), t)
		_draw_vehicle_riders(c, vp, va, v.kind, v.seats)
		var hpw := 30.0 if v.kind == 0 else 22.0
		c.draw_rect(Rect2(vp.x - hpw * 0.5, vp.y - 36.0, hpw, 4.0), Color(0, 0, 0, 0.7))
		c.draw_rect(Rect2(vp.x - hpw * 0.5 + 1.0, vp.y - 35.0, (hpw - 2.0) * clampf(v.hp / v.maxhp, 0.0, 1.0), 2.0), Color(0.4, 1.0, 0.4))
	_draw_bullets_fx(c)


# =========================================================================
#  MAP LIMITS: the roads that lead out of town end in solid blockades
#   0 = POLICE ROAD BLOCK    1 = UNDER CONSTRUCTION    2 = BRIDGE CONSTRUCTION
#  (the blockade tiles are solid in the town grid, so no vehicle can pass)
# =========================================================================
func _draw_rivers(c: Node2D, view: Rect2, t: float) -> void:
	for r in TOWN_RIVERS:
		var rr := _tile_rect(r)
		if not view.intersects(rr):
			continue
		var horiz: bool = rr.size.x > rr.size.y
		c.draw_rect(rr, Color(0.1, 0.26, 0.45))
		c.draw_rect(rr.grow(-8.0), Color(0.15, 0.36, 0.58))
		var span: float = rr.size.x if horiz else rr.size.y
		var n := int(span / 70.0)
		for k in n:
			var off := fmod(t * 14.0 + float(k) * 41.0, 70.0)
			var along := float(k) * 70.0 + off
			if horiz:
				var wx := rr.position.x + along
				if wx > view.position.x - 40.0 and wx < view.end.x:
					c.draw_line(Vector2(wx, rr.position.y + 36.0), Vector2(wx + 28.0, rr.position.y + 36.0), Color(0.75, 0.88, 1.0, 0.35), 2.0)
					c.draw_line(Vector2(wx + 30.0, rr.position.y + 84.0), Vector2(wx + 56.0, rr.position.y + 84.0), Color(0.75, 0.88, 1.0, 0.3), 2.0)
			else:
				var wy := rr.position.y + along
				if wy > view.position.y - 40.0 and wy < view.end.y:
					c.draw_line(Vector2(rr.position.x + 36.0, wy), Vector2(rr.position.x + 36.0, wy + 28.0), Color(0.75, 0.88, 1.0, 0.35), 2.0)
					c.draw_line(Vector2(rr.position.x + 84.0, wy + 30.0), Vector2(rr.position.x + 84.0, wy + 56.0), Color(0.75, 0.88, 1.0, 0.3), 2.0)
		# concrete bank
		if horiz:
			c.draw_line(rr.position, Vector2(rr.end.x, rr.position.y), Color(0.6, 0.6, 0.62), 6.0)
		else:
			c.draw_line(rr.position, Vector2(rr.position.x, rr.end.y), Color(0.6, 0.6, 0.62), 6.0)


func _draw_blockade(c: Node2D, b: Array, t: float) -> void:
	var rect := _tile_rect([b[0], b[1], b[2], b[3]])
	var kind: int = b[4]
	var out_ang := 0.0
	var thick := rect.size.x
	if b[0] < 10:
		out_ang = PI
	elif b[0] > 80:
		out_ang = 0.0
	elif b[1] < 10:
		out_ang = -PI * 0.5
		thick = rect.size.y
	else:
		out_ang = PI * 0.5
		thick = rect.size.y
	var ctr := rect.get_center()
	var outward := Vector2.from_angle(out_ang)
	var perp := Vector2(-outward.y, outward.x)
	var hw := 80.0
	var hl := thick * 0.5
	var blink := sin(t * 9.0) > 0.0

	# ---- drawn in a frame where +x points OUT of town
	c.draw_set_transform(ctr, out_ang, Vector2.ONE)
	c.draw_rect(Rect2(-hl, -hw, thick, hw * 2.0), Color(0.2, 0.2, 0.23))
	if kind == 0:
		for row in 2:
			var bx := -hl + 6.0 + float(row) * (thick - 34.0)
			var yy := -hw + 4.0
			var seg := 0
			while yy < hw - 6.0:
				c.draw_rect(Rect2(bx, yy, 26.0, 20.0), Color(0.9, 0.15, 0.15) if seg % 2 == 0 else Color(0.95, 0.95, 0.95))
				c.draw_rect(Rect2(bx, yy, 26.0, 20.0), Color(0, 0, 0, 0.35), false, 1.0)
				yy += 20.0
				seg += 1
		for k in 4:
			var cy := -hw + 22.0 + float(k) * ((hw * 2.0 - 44.0) / 3.0)
			c.draw_colored_polygon(PackedVector2Array([Vector2(-hl + 38.0, cy - 7.0), Vector2(-hl + 38.0, cy + 7.0), Vector2(-hl + 26.0, cy)]), Color(1.0, 0.5, 0.1))
	elif kind == 1:
		for k in 6:
			var by := -hw + 14.0 + float(k) * ((hw * 2.0 - 28.0) / 5.0)
			c.draw_circle(Vector2(-hl + 14.0, by), 11.0, Color(0.95, 0.45, 0.1))
			c.draw_circle(Vector2(-hl + 14.0, by), 6.0, Color(0.96, 0.96, 0.96))
			c.draw_circle(Vector2(-hl + 14.0, by), 3.5, Color(0.95, 0.45, 0.1))
		# dirt pile + trench
		c.draw_colored_polygon(PackedVector2Array([Vector2(hl - 6.0, -hw + 6.0), Vector2(hl - 6.0, -10.0), Vector2(hl - 44.0, -28.0), Vector2(hl - 30.0, -hw + 6.0)]), Color(0.45, 0.32, 0.2))
		c.draw_rect(Rect2(-hl + 34.0, 20.0, thick - 50.0, 38.0), Color(0.12, 0.1, 0.1))
		# excavator
		c.draw_rect(Rect2(-14.0, -62.0, 66.0, 40.0), Color(0.95, 0.75, 0.1))
		c.draw_rect(Rect2(-14.0, -62.0, 66.0, 40.0), Color(0.3, 0.22, 0.0), false, 2.0)
		c.draw_rect(Rect2(-14.0, -68.0, 66.0, 8.0), Color(0.08, 0.08, 0.08))
		c.draw_rect(Rect2(-14.0, -24.0, 66.0, 8.0), Color(0.08, 0.08, 0.08))
		c.draw_rect(Rect2(8.0, -56.0, 22.0, 26.0), Color(0.3, 0.5, 0.65))
		c.draw_line(Vector2(34.0, -42.0), Vector2(hl + 12.0, -14.0), Color(0.85, 0.65, 0.05), 7.0)
		c.draw_colored_polygon(PackedVector2Array([Vector2(hl + 6.0, -22.0), Vector2(hl + 26.0, -8.0), Vector2(hl + 8.0, 2.0)]), Color(0.4, 0.4, 0.42))
		# hazard board
		var hx := hl - 12.0
		var hy := -hw + 4.0
		var hs := 0
		while hy < hw - 6.0:
			c.draw_rect(Rect2(hx, hy, 12.0, 14.0), Color(0.95, 0.8, 0.1) if hs % 2 == 0 else Color(0.1, 0.1, 0.1))
			hy += 14.0
			hs += 1
	else:
		# heavy concrete barrier
		c.draw_rect(Rect2(-hl + 4.0, -hw + 2.0, 22.0, hw * 2.0 - 4.0), Color(0.62, 0.62, 0.64))
		c.draw_rect(Rect2(-hl + 4.0, -hw + 2.0, 22.0, hw * 2.0 - 4.0), Color(0.3, 0.3, 0.32), false, 2.0)
		for k in 5:
			var sy := -hw + 14.0 + float(k) * ((hw * 2.0 - 28.0) / 4.0)
			c.draw_rect(Rect2(-hl + 6.0, sy - 5.0, 18.0, 10.0), Color(0.9, 0.15, 0.15) if k % 2 == 0 else Color(0.95, 0.95, 0.95))
		# scaffolding
		for k in 3:
			var px := -hl + 40.0 + float(k) * 26.0
			c.draw_rect(Rect2(px, -hw + 8.0, 5.0, 52.0), Color(0.55, 0.45, 0.35))
			c.draw_line(Vector2(px, -hw + 10.0), Vector2(px + 26.0, -hw + 58.0), Color(0.55, 0.45, 0.35), 3.0)
		# half-built bridge deck reaching out over the water, rebar sticking out
		c.draw_rect(Rect2(hl - 20.0, -hw + 10.0, 120.0, hw * 2.0 - 20.0), Color(0.5, 0.5, 0.52))
		for k in 8:
			var ry := -hw + 20.0 + float(k) * ((hw * 2.0 - 40.0) / 7.0)
			c.draw_line(Vector2(hl + 70.0, ry), Vector2(hl + 104.0, ry), Color(0.55, 0.3, 0.15), 2.0)
		c.draw_rect(Rect2(hl + 20.0, -hw + 4.0, 22.0, 26.0), Color(0.42, 0.42, 0.44))
		c.draw_rect(Rect2(hl + 20.0, hw - 30.0, 22.0, 26.0), Color(0.42, 0.42, 0.44))
		# crane
		c.draw_circle(Vector2(-6.0, 40.0), 14.0, Color(0.9, 0.55, 0.1))
		c.draw_line(Vector2(-6.0, 40.0), Vector2(hl + 70.0, 10.0), Color(0.95, 0.6, 0.1), 6.0)
		c.draw_line(Vector2(hl + 60.0, 12.0), Vector2(hl + 60.0, 44.0), Color(0.3, 0.3, 0.3), 2.0)
		c.draw_rect(Rect2(hl + 52.0, 44.0, 16.0, 12.0), Color(0.6, 0.6, 0.62))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# ---- flashing lights and a warning sign (world space, always readable)
	for s in [-1.0, 1.0]:
		var lp: Vector2 = ctr - outward * (hl - 10.0) + perp * s * (hw - 6.0)
		var on := blink if s > 0.0 else not blink
		c.draw_circle(lp, 6.0, Color(1.0, 0.25, 0.2) if on else Color(0.35, 0.08, 0.08))
		if on:
			c.draw_circle(lp, 12.0, Color(1.0, 0.3, 0.2, 0.25))
	var sp: Vector2 = ctr - outward * (hl + 50.0)
	var label := "ROAD CLOSED"
	var bcol := Color(0.75, 0.1, 0.1)
	var tcol := Color.WHITE
	if kind == 1:
		label = "UNDER CONSTRUCTION"
		bcol = Color(0.95, 0.6, 0.1)
		tcol = Color(0.1, 0.1, 0.1)
	elif kind == 2:
		label = "BRIDGE CONSTRUCTION"
		bcol = Color(0.2, 0.25, 0.35)
	c.draw_rect(Rect2(sp.x - 82.0, sp.y - 14.0, 164.0, 28.0), bcol)
	c.draw_rect(Rect2(sp.x - 82.0, sp.y - 14.0, 164.0, 28.0), Color(1, 1, 1, 0.8), false, 2.0)
	c.draw_string(font, Vector2(sp.x - 78.0, sp.y + 5.0), label, HORIZONTAL_ALIGNMENT_CENTER, 156.0, 13, tcol)
	_txt_c(c, sp.x, sp.y + 28.0, "NO THROUGH ROAD", 11, Color(1, 1, 1, 0.8), 200.0)


# =========================================================================
#  GRAPHICS PASS
# =========================================================================
func _make_tiles(th: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777 + th
	tex_floor.clear()
	for v in 3:
		var im := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
		for y in TILE:
			for x in TILE:
				im.set_pixel(x, y, _floor_pixel(th, v, x, y, rng))
		tex_floor.append(im)
	tex_wall_top = Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	tex_wall_face = Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	tex_water = Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	tex_hedge_top = Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	tex_hedge_face = Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	for y in TILE:
		for x in TILE:
			tex_wall_top.set_pixel(x, y, _wall_pixel(th, false, x, y, rng))
			tex_wall_face.set_pixel(x, y, _wall_pixel(th, true, x, y, rng))
			var wv := 0.5 + 0.5 * sin(float(x) * 0.4 + float(y) * 0.9)
			tex_water.set_pixel(x, y, Color(0.04 + 0.03 * wv, 0.13 + 0.05 * wv, 0.26 + 0.08 * wv))
			var hn := rng.randf_range(-0.03, 0.03)
			var leaf := ((x * 5 + y * 3) % 9 == 0) or ((x * 2 + y * 7) % 11 == 0)
			tex_hedge_top.set_pixel(x, y, Color(0.1 + hn * 0.5, 0.3 + hn + (0.09 if leaf else 0.0), 0.11 + hn * 0.5))
			var shade := 0.75 - float(y) / float(TILE) * 0.3
			tex_hedge_face.set_pixel(x, y, Color(0.07, 0.24 * shade + hn * 0.5, 0.08))
	tex_lot.clear()
	for v in 2:
		var lim := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
		for y in TILE:
			for x in TILE:
				var g := 0.21 + rng.randf_range(-0.02, 0.02)
				if rng.randf() < 0.02:
					g -= 0.06
				lim.set_pixel(x, y, Color(g, g, g * 1.05))
		tex_lot.append(lim)


func _is_hedge_tile(x: int, y: int) -> bool:
	if lot_facade.has(x):
		return false
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + d.x
		var ny: int = y + d.y
		if nx >= 0 and ny >= 0 and nx < COLS and ny < ROWS and lot_mask[ny * COLS + nx] == 1:
			return true
	return false


func _render_bg() -> void:
	var img := Image.create(MAP_W, MAP_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.03, 0.03, 0.05))
	var full := Rect2i(0, 0, TILE, TILE)
	var pmask := PackedByteArray()
	pmask.resize(COLS * ROWS)
	pmask.fill(0)
	var good_props := []
	for p in props:
		var ok := true
		for yy in range(p[1], p[1] + p[3]):
			for xx in range(p[0], p[0] + p[2]):
				if solid[yy * COLS + xx] == 0:
					ok = false
		if ok:
			good_props.append(p)
			for yy in range(p[1], p[1] + p[3]):
				for xx in range(p[0], p[0] + p[2]):
					pmask[yy * COLS + xx] = 1
	for y in ROWS:
		for x in COLS:
			var i := y * COLS + x
			if solid[i] == 0 and lot_mask[i] == 1:
				img.blit_rect(tex_lot[(x + y) % 2], full, Vector2i(x * TILE, y * TILE))
			elif solid[i] == 0 or pmask[i] == 1:
				var v := (x * 7 + y * 13) % tex_floor.size()
				img.blit_rect(tex_floor[v], full, Vector2i(x * TILE, y * TILE))
	for r in decor:
		_paint_rug(img, r)
	for p in good_props:
		_paint_prop(img, p)
	_paint_lots(img)
	for y in ROWS:
		for x in COLS:
			var i := y * COLS + x
			if solid[i] == 1 and pmask[i] == 0:
				var dest := Vector2i(x * TILE, y * TILE)
				if theme_id == 3 and not _any_open_near(x, y):
					img.blit_rect(tex_water, full, dest)
					continue
				var below_open := y + 1 < ROWS and solid[(y + 1) * COLS + x] == 0
				if _is_hedge_tile(x, y):
					img.blit_rect(tex_hedge_face if below_open else tex_hedge_top, full, dest)
				else:
					img.blit_rect(tex_wall_face if below_open else tex_wall_top, full, dest)
	_paint_door_frames(img)
	bg_tex = ImageTexture.create_from_image(img)


func _paint_lots(img: Image) -> void:
	for ld in lot_defs:
		var x0: int = ld[0] * TILE
		var y0: int = ld[1] * TILE
		var w: int = ld[2] * TILE
		var h: int = ld[3] * TILE
		var curb := Color(0.62, 0.62, 0.6)
		_rect(img, x0, y0, w, 4, curb)
		_rect(img, x0, y0 + h - 4, w, 4, curb)
		_rect(img, x0, y0, 4, h, curb)
		_rect(img, x0 + w - 4, y0, 4, h, curb)
		var line := Color(0.9, 0.9, 0.88)
		var sx := x0 + 28
		while sx < x0 + w - 24:
			_rect(img, sx, y0 + 8, 3, 58, line)
			_rect(img, sx, y0 + h - 66, 3, 58, line)
			sx += 64
		_rect(img, x0 + 28, y0 + 8, w - 56, 3, line)
		_rect(img, x0 + 28, y0 + h - 11, w - 56, 3, line)
		var dx := x0 + 20
		var my := y0 + int(h / 2)
		while dx < x0 + w - 40:
			_rect(img, dx, my - 1, 20, 3, Color(0.95, 0.8, 0.15))
			dx += 40


func _paint_door_frames(img: Image) -> void:
	for d in door_defs:
		var tiles: Array = d.tiles
		var first: Vector2i = tiles[0]
		var last: Vector2i = tiles[tiles.size() - 1]
		for ty in [first.y - 1, last.y + 1]:
			var px: int = first.x * TILE
			var py: int = ty * TILE
			_box(img, px, py, TILE, TILE, Color(0.42, 0.44, 0.5))
			for rv in [Vector2i(4, 4), Vector2i(TILE - 8, 4), Vector2i(4, TILE - 8), Vector2i(TILE - 8, TILE - 8)]:
				_rect(img, px + rv.x, py + rv.y, 4, 4, Color(0.78, 0.8, 0.88))
			var ey: int = (py + TILE - 7) if ty < first.y else py
			var k := 0
			while k < TILE:
				_rect(img, px + k, ey, 8, 7, Color(0.95, 0.8, 0.1) if (k / 8) % 2 == 0 else Color(0.1, 0.1, 0.1))
				k += 8


func _paint_prop(img: Image, p: Array) -> void:
	var px: int = p[0] * TILE
	var py: int = p[1] * TILE
	var pw: int = p[2] * TILE
	var ph: int = p[3] * TILE
	var hsh := absi(int(p[0]) * 73856093 ^ int(p[1]) * 19349663) % 1000
	var sh := Image.create(pw, ph, false, Image.FORMAT_RGBA8)
	sh.fill(Color(0, 0, 0, 0.35))
	img.blend_rect(sh, Rect2i(0, 0, pw, ph), Vector2i(px + 4, py + 5))
	var x := px + 2
	var y := py + 2
	var w := pw - 4
	var h := ph - 4
	var long_h := w >= h
	var small: bool = (int(p[2]) == 2 and int(p[3]) == 2)
	if theme_id == 0:
		if small:
			_box(img, x, y, w, h, Color(0.8, 0.78, 0.74))
			_rect(img, x + 6, y + 6, w - 12, h - 12, Color(0.9, 0.88, 0.84))
			_rect(img, x + 14, y + 14, w - 28, h - 28, Color(0.7, 0.68, 0.64))
		elif hsh % 2 == 0:
			_box(img, x, y, w, h, Color(0.33, 0.19, 0.09))
			_rect(img, x + 5, y + 5, w - 10, h - 10, Color(0.88, 0.85, 0.78))
			var step := 24
			var k := 14
			var span: int = w if long_h else h
			while k < span - 10:
				if long_h:
					_rect(img, x + k, y + 9, 9, 9, Color(0.75, 0.75, 0.78))
					_rect(img, x + k, y + h - 18, 9, 9, Color(0.75, 0.75, 0.78))
				else:
					_rect(img, x + 9, y + k, 9, 9, Color(0.75, 0.75, 0.78))
					_rect(img, x + w - 18, y + k, 9, 9, Color(0.75, 0.75, 0.78))
				k += step
		else:
			_box(img, x, y, w, h, Color(0.3, 0.17, 0.08))
			var spine := [Color(0.7, 0.15, 0.15), Color(0.15, 0.3, 0.6), Color(0.2, 0.5, 0.25), Color(0.8, 0.65, 0.15), Color(0.5, 0.25, 0.55)]
			var span2: int = w if long_h else h
			var kk := 5
			while kk < span2 - 5:
				var sc: Color = spine[(kk / 5 + hsh) % 5]
				if long_h:
					_rect(img, x + kk, y + 4, 4, h - 8, sc)
				else:
					_rect(img, x + 4, y + kk, w - 8, 4, sc)
				kk += 5
	elif theme_id == 1 or theme_id == 3:
		var pal := [Color(0.7, 0.18, 0.15), Color(0.15, 0.35, 0.65), Color(0.2, 0.5, 0.3), Color(0.85, 0.55, 0.12), Color(0.45, 0.45, 0.5), Color(0.6, 0.5, 0.2)]
		var col: Color = pal[hsh % 6]
		if theme_id == 3:
			col = Color(0.52, 0.32, 0.2) if hsh % 2 == 0 else Color(0.4, 0.42, 0.46)
		if small:
			_box(img, x, y, w, h, Color(0.55, 0.38, 0.2))
			_rect(img, x + 4, y + 4, w - 8, 3, Color(0.35, 0.22, 0.1))
			_rect(img, x + 4, y + h - 7, w - 8, 3, Color(0.35, 0.22, 0.1))
			_rect(img, x + 4, y + 4, 3, h - 8, Color(0.35, 0.22, 0.1))
			_rect(img, x + w - 7, y + 4, 3, h - 8, Color(0.35, 0.22, 0.1))
			_rect(img, x + 4, y + int(h / 2) - 1, w - 8, 3, Color(0.35, 0.22, 0.1))
		else:
			_box(img, x, y, w, h, col)
			if long_h:
				var cx := x + 8
				while cx < x + w - 8:
					_rect(img, cx, y + 3, 1, h - 6, col.darkened(0.3))
					cx += 6
				_rect(img, x + w - 7, y + 3, 4, h - 6, col.darkened(0.5))
				_rect(img, x + int(w / 2) - 10, y + int(h / 2) - 3, 20, 6, Color(0.95, 0.95, 0.92))
			else:
				var cy := y + 8
				while cy < y + h - 8:
					_rect(img, x + 3, cy, w - 6, 1, col.darkened(0.3))
					cy += 6
				_rect(img, x + 3, y + h - 7, w - 6, 4, col.darkened(0.5))
				_rect(img, x + int(w / 2) - 3, y + int(h / 2) - 10, 6, 20, Color(0.95, 0.95, 0.92))
			if theme_id == 3:
				var hz := 0
				while hz < (w if long_h else h) - 10:
					var hc := Color(0.95, 0.8, 0.1) if (hz / 6) % 2 == 0 else Color(0.1, 0.1, 0.1)
					if long_h:
						_rect(img, x + 4 + hz, y + 3, 6, 3, hc)
					else:
						_rect(img, x + 3, y + 4 + hz, 3, 6, hc)
					hz += 6
	else:
		var bank: bool = (int(p[2]) == 2 and int(p[3]) >= 4) or (int(p[3]) == 2 and int(p[2]) >= 4)
		var table: bool = int(p[2]) >= 3 and int(p[3]) >= 3
		if small:
			_box(img, x, y, w, h, Color(0.8, 0.65, 0.2))
			_rect(img, x + 8, y + 8, w - 16, h - 16, Color(0.95, 0.85, 0.4))
			_rect(img, x + 16, y + 16, w - 32, h - 32, Color(0.75, 0.6, 0.15))
		elif table:
			_box(img, x, y, w, h, Color(0.3, 0.18, 0.08))
			_rect(img, x + 6, y + 6, w - 12, h - 12, Color(0.05, 0.36, 0.18))
			_rect(img, x + 10, y + 10, w - 20, 2, Color(0.9, 0.8, 0.3))
			_rect(img, x + int(w / 2) - 10, y + int(h / 2) - 6, 7, 7, Color(0.85, 0.15, 0.15))
			_rect(img, x + int(w / 2) + 4, y + int(h / 2) - 2, 7, 7, Color(0.15, 0.3, 0.85))
			_rect(img, x + int(w / 2) - 4, y + int(h / 2) + 8, 7, 7, Color(0.95, 0.95, 0.95))
		elif bank:
			_box(img, x, y, w, h, Color(0.12, 0.1, 0.18))
			var neon := [Color(0.2, 0.9, 1.0), Color(1.0, 0.3, 0.8), Color(1.0, 0.85, 0.2), Color(0.4, 1.0, 0.4)]
			var span3: int = w if long_h else h
			var kn := 8
			while kn < span3 - 14:
				var nc: Color = neon[(kn / 8 + hsh) % 4]
				if long_h:
					_rect(img, x + kn, y + 6, 14, 9, nc)
					_rect(img, x + kn, y + h - 15, 14, 9, nc)
				else:
					_rect(img, x + 6, y + kn, 9, 14, nc)
					_rect(img, x + w - 15, y + kn, 9, 14, nc)
				kn += 18
		else:
			_box(img, x, y, w, h, Color(0.25, 0.15, 0.3))


func _glow(c: Node2D, pos: Vector2, radius: float, col: Color) -> void:
	for k in 5:
		var f := 1.0 - float(k) * 0.2
		c.draw_circle(pos, radius * f, Color(col.r, col.g, col.b, col.a * 0.1))


func _draw_facade(c: Node2D, t: float) -> void:
	for gi in lot_gates.size():
		var gt: Rect2 = lot_gates[gi]
		var left: bool = gt.position.x < MAP_W * 0.5
		var dirx := -1.0 if left else 1.0
		var depth := 58.0
		var cx0: float = gt.position.x + (-depth if left else float(TILE))
		var canopy := Rect2(cx0, gt.position.y - 12.0, depth, gt.size.y + 24.0)
		c.draw_rect(Rect2(canopy.position + Vector2(5, 6), canopy.size), Color(0, 0, 0, 0.3))
		var sy := canopy.position.y
		var si := 0
		while sy < canopy.end.y - 1.0:
			var sh := minf(14.0, canopy.end.y - sy)
			c.draw_rect(Rect2(canopy.position.x, sy, depth, sh), Color(0.75, 0.15, 0.18) if si % 2 == 0 else Color(0.95, 0.94, 0.9))
			sy += 14.0
			si += 1
		c.draw_rect(canopy, Color(0.2, 0.1, 0.1), false, 2.0)
		# glass doors + posts
		var gx := gt.position.x + (TILE - 10.0 if left else 2.0)
		c.draw_rect(Rect2(gx, gt.position.y, 8.0, gt.size.y), Color(0.45, 0.7, 0.9, 0.55))
		c.draw_line(Vector2(gx + 4.0, gt.position.y), Vector2(gx + 4.0, gt.end.y), Color(1, 1, 1, 0.5), 1.0)
		for py in [gt.position.y - 8.0, gt.end.y]:
			c.draw_rect(Rect2(gt.position.x + 2.0, py, TILE - 4.0, 8.0), Color(0.35, 0.36, 0.4))
			c.draw_circle(Vector2(canopy.position.x + (6.0 if left else depth - 6.0), py + 4.0), 6.0, Color(0.8, 0.8, 0.78))
		var sx := canopy.get_center().x
		_txt_c(c, sx, canopy.position.y - 26.0, "BANK ENTRANCE", 15, Color(1, 0.92, 0.55), 220.0)
		_txt_c(c, sx, canopy.position.y - 10.0, String(LEVEL_NAMES[level_idx]), 11, Color(1, 1, 1, 0.7), 220.0)
	for ld in lot_defs:
		var lc := Vector2((float(ld[0]) + float(ld[2]) * 0.5) * TILE, (float(ld[1]) + float(ld[3]) * 0.5) * TILE)
		_txt_c(c, lc.x, lc.y + 8.0, "PARKING", 24, Color(1, 1, 1, 0.22), 300.0)


func _draw_doors(c: Node2D, t: float) -> void:
	for i in door_defs.size():
		var tiles: Array = door_defs[i].tiles
		var first: Vector2i = tiles[0]
		var last: Vector2i = tiles[tiles.size() - 1]
		var lab_x := float(first.x * TILE + 16)
		if door_open[i]:
			_txt_c(c, lab_x, float(first.y * TILE) - 22.0, "VAULT GATE - OPEN", 10, Color(0.4, 1.0, 0.6, 0.8), 180.0)
			continue
		for tile in tiles:
			var r := Rect2(tile.x * TILE, tile.y * TILE, TILE, TILE)
			c.draw_rect(r, Color(1, 0.1, 0.15, 0.18))
			var flick := 0.7 + 0.3 * sin(t * 20.0 + tile.y)
			for k in 3:
				var y := r.position.y + 5.0 + k * 11.0
				c.draw_line(Vector2(r.position.x, y), Vector2(r.position.x + TILE, y), Color(1, 0.2, 0.25, flick), 2.0)
		c.draw_rect(Rect2(first.x * TILE, first.y * TILE - 4, TILE, 6), Color(0.3, 0.3, 0.35))
		c.draw_rect(Rect2(last.x * TILE, last.y * TILE + TILE - 2, TILE, 6), Color(0.3, 0.3, 0.35))
		c.draw_circle(Vector2(first.x * TILE + 16, first.y * TILE - 1), 2.5, Color(1, 0.2, 0.2))
		c.draw_circle(Vector2(last.x * TILE + 16, last.y * TILE + TILE + 1), 2.5, Color(1, 0.2, 0.2))
		_txt_c(c, lab_x, float(first.y * TILE) - 22.0, "VAULT GATE", 11, Color(1, 0.55, 0.55), 180.0)


# ------------------------------------------------------------ lighting layer
func _draw_glow(c: Node2D) -> void:
	if phase == Phase.MENU or phase == Phase.LOBBY:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var view := Rect2(cam.position - Vector2(1400.0, 800.0), Vector2(2800.0, 1600.0))
	if gw_active and (phase == Phase.GETAWAY or phase == Phase.LOST or phase == Phase.WON):
		_draw_glow_town(c, view, t)
	else:
		_draw_glow_heist(c, view, t)


func _cone(c: Node2D, pos: Vector2, ang: float, length: float, spread: float, col: Color) -> void:
	var d := Vector2.from_angle(ang)
	var perp := Vector2(-d.y, d.x)
	c.draw_colored_polygon(PackedVector2Array([pos, pos + d * length + perp * spread, pos + d * length - perp * spread]), col)


func _draw_glow_heist(c: Node2D, view: Rect2, t: float) -> void:
	for i in door_defs.size():
		var d: Dictionary = door_defs[i]
		var tp := tile_center(d.term)
		if view.has_point(tp):
			_glow(c, tp, 80.0, Color(0.3, 0.9, 1.0, 0.8) if not door_open[i] else Color(0.4, 1.0, 0.5, 0.6))
		if not door_open[i]:
			for tile in d.tiles:
				_glow(c, tile_center(tile), 56.0, Color(1.0, 0.2, 0.25, 0.8))
	for team in 2:
		if _team_count(team) == 0:
			continue
		var r: Rect2 = exit_rects[team]
		var col: Color = TEAM_COL[team]
		_glow(c, r.get_center(), 110.0, Color(col.r, col.g, col.b, 0.55))
	for ld in lot_defs:
		var x0: float = float(ld[0] * TILE)
		var y0: float = float(ld[1] * TILE)
		var w: float = float(ld[2] * TILE)
		var h: float = float(ld[3] * TILE)
		for lp in [Vector2(x0 + 40.0, y0 + 40.0), Vector2(x0 + w - 40.0, y0 + 40.0), Vector2(x0 + 40.0, y0 + h - 40.0), Vector2(x0 + w - 40.0, y0 + h - 40.0)]:
			_glow(c, lp, 150.0, Color(1.0, 0.85, 0.5, 0.75))
	for gt in lot_gates:
		_glow(c, gt.get_center(), 100.0, Color(1.0, 0.9, 0.6, 0.8))
	for vm in veh_map:
		var vp: Vector2 = vm.pos
		_cone(c, vp + Vector2(30, 0), 0.0, 150.0, 52.0, Color(1.0, 0.95, 0.75, 0.1))
		_glow(c, vp + Vector2(32, 0), 36.0, Color(1.0, 0.95, 0.75, 0.6))
	for id in players:
		var p = players[id]
		if p.seated != -1:
			continue
		var pp: Vector2 = p.pos if id == my_id else p.rpos
		_glow(c, pp, 90.0, Color(1.0, 0.97, 0.9, 0.5))
		if p.weapon == 3 and p.fire:
			_glow(c, pp + Vector2.from_angle(p.raim) * 40.0, 100.0, Color(1.0, 0.55, 0.15, 0.9))
	for g in guards:
		if g.state != GState.DOWN:
			_glow(c, g.rpos, 46.0, Color(1.0, 0.9, 0.6, 0.35))
	for b in bullets:
		_glow(c, b.pos, 16.0, Color(1.0, 0.9, 0.5, 0.9))
	for f in fx:
		if f.kind == 0:
			_glow(c, f.pos, 64.0 * (f.ttl / f.max), Color(1.0, 0.85, 0.4, 0.9))


func _draw_glow_town(c: Node2D, view: Rect2, t: float) -> void:
	for lp in town_lamps:
		var lv: Vector2 = lp
		if view.has_point(lv):
			_glow(c, lv, 150.0, Color(1.0, 0.85, 0.5, 0.85))
	for b in town_buildings:
		if b.size() > 5 and b[5] != 0:
			var br := _tile_rect([b[0], b[1], b[2], b[3]])
			if view.intersects(br):
				var edge := br.get_center()
				if b[5] == 1:
					edge = Vector2(br.position.x - 8.0, br.get_center().y)
				elif b[5] == 2:
					edge = Vector2(br.end.x + 8.0, br.get_center().y)
				elif b[5] == 3:
					edge = Vector2(br.get_center().x, br.position.y - 8.0)
				else:
					edge = Vector2(br.get_center().x, br.end.y + 8.0)
				_glow(c, edge, 70.0, Color(1.0, 0.8, 0.45, 0.45))
	for m in town_mouths:
		var mp: Vector2 = m[0]
		if view.has_point(mp):
			_glow(c, mp, 34.0, Color(1.0, 0.85, 0.3, 0.25))
	var gzc := _garage_center()
	_glow(c, gzc, 130.0, Color(0.4, 1.0, 0.55, 0.55) if garage_open else Color(1.0, 0.25, 0.2, 0.5))
	for tb in TOWN_BLOCKS:
		var tbr := _tile_rect([tb[0], tb[1], tb[2], tb[3]])
		if view.intersects(tbr):
			_glow(c, tbr.get_center(), 90.0, Color(1.0, 0.3, 0.2, 0.55) if sin(t * 9.0) > 0.0 else Color(1.0, 0.6, 0.2, 0.3))
	for tid in gw_traffic:
		var tv: Dictionary = gw_traffic[tid]
		var tp: Vector2 = tv.rpos
		if view.has_point(tp):
			_cone(c, tp + Vector2.from_angle(tv.rangle) * 30.0, tv.rangle, 120.0, 40.0, Color(1.0, 0.95, 0.75, 0.08))
	for pid in gw_police:
		var pc: Dictionary = gw_police[pid]
		var pp: Vector2 = pc.rpos
		if not view.has_point(pp):
			continue
		_cone(c, pp + Vector2.from_angle(pc.rangle) * 30.0, pc.rangle, 150.0, 50.0, Color(1.0, 0.95, 0.8, 0.1))
		var fl := sin(t * 14.0) > 0.0
		_glow(c, pp, 110.0, Color(1.0, 0.15, 0.15, 0.8) if fl else Color(0.2, 0.3, 1.0, 0.8))
	for vid in gw_veh:
		var v: Dictionary = gw_veh[vid]
		if v.dead:
			continue
		var vp: Vector2 = v.rpos
		_cone(c, vp + Vector2.from_angle(v.rangle) * 30.0, v.rangle, 190.0, 62.0, Color(1.0, 0.95, 0.75, 0.13))
		_glow(c, vp + Vector2.from_angle(v.rangle) * 32.0, 46.0, Color(1.0, 0.95, 0.75, 0.6))
	for b in bullets:
		_glow(c, b.pos, 16.0, Color(1.0, 0.9, 0.5, 0.9))
	for f in fx:
		if f.kind == 0:
			_glow(c, f.pos, 64.0 * (f.ttl / f.max), Color(1.0, 0.85, 0.4, 0.9))


# --------------------------------------------------------------- town visuals
func _town_extras() -> void:
	# which edge of each building faces a street (for awnings and shop lights)
	for b in town_buildings:
		var side := 0
		var mx: int = b[0] + int(b[2] / 2)
		var my: int = b[1] + int(b[3] / 2)
		for dd in [1, 2]:
			if side == 0 and b[0] - dd >= 0 and town_kind[my * TCOLS + (b[0] - dd)] == 1:
				side = 1
			if side == 0 and b[0] + b[2] - 1 + dd < TCOLS and town_kind[my * TCOLS + (b[0] + b[2] - 1 + dd)] == 1:
				side = 2
			if side == 0 and b[1] - dd >= 0 and town_kind[(b[1] - dd) * TCOLS + mx] == 1:
				side = 3
			if side == 0 and b[1] + b[3] - 1 + dd < TROWS and town_kind[(b[1] + b[3] - 1 + dd) * TCOLS + mx] == 1:
				side = 4
		b.append(side)
	# street lamps along both sidewalks of every main road
	town_lamps.clear()
	for i in MAIN_ROADS:
		var r: Array = TOWN_ROADS[i]
		var horiz: bool = r[2] > r[3]
		if horiz:
			var x := float(r[0] * TT) + 140.0
			while x < float((r[0] + r[2]) * TT) - 60.0:
				town_lamps.append(Vector2(x, float(r[1] * TT) - 10.0))
				town_lamps.append(Vector2(x + 140.0, float((r[1] + r[3]) * TT) + 10.0))
				x += 280.0
		else:
			var y := float(r[1] * TT) + 140.0
			while y < float((r[1] + r[3]) * TT) - 60.0:
				town_lamps.append(Vector2(float(r[0] * TT) - 10.0, y))
				town_lamps.append(Vector2(float((r[0] + r[2]) * TT) + 10.0, y + 140.0))
				y += 280.0
	# road junctions (for crosswalks)
	town_junctions.clear()
	for i in MAIN_ROADS:
		var h: Array = TOWN_ROADS[i]
		if h[2] <= h[3]:
			continue
		for j in MAIN_ROADS:
			var v: Array = TOWN_ROADS[j]
			if v[3] <= v[2]:
				continue
			var ix0: int = maxi(h[0], v[0])
			var ix1: int = mini(h[0] + h[2], v[0] + v[2])
			var iy0: int = maxi(h[1], v[1])
			var iy1: int = mini(h[1] + h[3], v[1] + v[3])
			if ix1 > ix0 and iy1 > iy0:
				town_junctions.append(Rect2(float(ix0 * TT), float(iy0 * TT), float((ix1 - ix0) * TT), float((iy1 - iy0) * TT)))


func _town_road_at(px: Vector2) -> bool:
	var t := _town_tile(px)
	return town_kind[t.y * TCOLS + t.x] == 1


func _draw_town_roadwork(c: Node2D, view: Rect2, t: float) -> void:
	# worn asphalt, patches and cracks
	for i in MAIN_ROADS:
		var rr := _tile_rect(TOWN_ROADS[i])
		if not view.intersects(rr):
			continue
		var vis := view.intersection(rr)
		var x0 := floorf(vis.position.x / 80.0) * 80.0
		var y0 := floorf(vis.position.y / 80.0) * 80.0
		var x := x0
		while x < vis.end.x:
			var y := y0
			while y < vis.end.y:
				var hh := absi(int(x) * 73856093 ^ int(y) * 19349663) % 100
				if hh < 20:
					c.draw_rect(Rect2(x + float(hh % 7) * 4.0, y + float(hh % 5) * 6.0, 26.0 + float(hh % 4) * 7.0, 18.0 + float(hh % 3) * 8.0), Color(0, 0, 0, 0.1))
				elif hh < 28:
					c.draw_rect(Rect2(x + 8.0, y + 12.0, 34.0, 22.0), Color(1, 1, 1, 0.025))
				elif hh == 30:
					c.draw_line(Vector2(x + 10.0, y + 10.0), Vector2(x + 34.0, y + 26.0), Color(0, 0, 0, 0.3), 1.5)
					c.draw_line(Vector2(x + 34.0, y + 26.0), Vector2(x + 44.0, y + 24.0), Color(0, 0, 0, 0.3), 1.5)
				y += 80.0
			x += 80.0
		c.draw_rect(rr.grow(14.0), Color(0.85, 0.85, 0.8, 0.35), false, 2.0)
	# crosswalks and stop lines at every junction
	for jr in town_junctions:
		var jrect: Rect2 = jr
		if not view.intersects(jrect.grow(80.0)):
			continue
		var cxm := jrect.get_center()
		var sides := [
			[Vector2(jrect.position.x - 40.0, cxm.y), Vector2(-1, 0)],
			[Vector2(jrect.end.x + 40.0, cxm.y), Vector2(1, 0)],
			[Vector2(cxm.x, jrect.position.y - 40.0), Vector2(0, -1)],
			[Vector2(cxm.x, jrect.end.y + 40.0), Vector2(0, 1)],
		]
		for sd in sides:
			var probe: Vector2 = sd[0]
			var dirv: Vector2 = sd[1]
			if not _town_road_at(probe):
				continue
			var perp := Vector2(-dirv.y, dirv.x)
			var base := cxm + dirv * (jrect.size.x * 0.5 + 18.0 if absf(dirv.x) > 0.5 else jrect.size.y * 0.5 + 18.0)
			for k in 8:
				var off := -70.0 + float(k) * 20.0
				var sp := base + perp * off
				var half := Vector2(dirv.x * 11.0, dirv.y * 11.0)
				c.draw_line(sp - half, sp + half, Color(0.95, 0.95, 0.92, 0.8), 9.0)
			var stop := base + dirv * 26.0
			c.draw_line(stop + perp * -78.0, stop + perp * 78.0, Color(0.95, 0.95, 0.92, 0.7), 4.0)
	# street lamps and hydrants
	for lp in town_lamps:
		var lv: Vector2 = lp
		if not view.has_point(lv):
			continue
		c.draw_circle(lv + Vector2(4, 5), 8.0, Color(0, 0, 0, 0.3))
		c.draw_circle(lv, 5.0, Color(0.18, 0.18, 0.2))
		c.draw_circle(lv, 3.0, Color(1.0, 0.92, 0.65))
		if absi(int(lv.x) * 31 + int(lv.y) * 17) % 7 == 0:
			c.draw_circle(lv + Vector2(14, 0), 4.0, Color(0.8, 0.15, 0.15))


func _draw_roof(c: Node2D, br: Rect2, ci: int, hsh: int, side: int) -> void:
	var col: Color = BUILDING_COLS[ci]
	c.draw_rect(Rect2(br.position + Vector2(7, 9), br.size), Color(0, 0, 0, 0.32))
	c.draw_rect(br, col.darkened(0.4))
	var inner := br.grow(-4.0)
	c.draw_rect(inner, col)
	c.draw_line(inner.position, Vector2(inner.end.x, inner.position.y), col.lightened(0.25), 2.0)
	c.draw_line(inner.position, Vector2(inner.position.x, inner.end.y), col.lightened(0.2), 2.0)
	var style := hsh % 4
	if style == 0:
		var yy := inner.position.y + 8.0
		while yy < inner.end.y - 4.0:
			c.draw_line(Vector2(inner.position.x + 3.0, yy), Vector2(inner.end.x - 3.0, yy), col.darkened(0.22), 1.5)
			yy += 9.0
		c.draw_rect(Rect2(inner.end.x - 30.0, inner.position.y + 10.0, 14.0, 14.0), col.darkened(0.55))
		c.draw_rect(Rect2(inner.end.x - 28.0, inner.position.y + 12.0, 10.0, 10.0), Color(0.08, 0.08, 0.08))
	elif style == 1:
		c.draw_rect(inner.grow(-6.0), col.lightened(0.08), false, 2.0)
		var sky := Rect2(inner.position.x + 12.0, inner.position.y + 12.0, 28.0, 20.0)
		c.draw_rect(sky, Color(0.55, 0.75, 0.9))
		c.draw_rect(sky, Color(0.2, 0.3, 0.4), false, 2.0)
		c.draw_line(sky.position + Vector2(14, 0), sky.position + Vector2(14, 20), Color(0.2, 0.3, 0.4), 1.5)
		var ac := Rect2(inner.end.x - 44.0, inner.end.y - 42.0, 30.0, 28.0)
		c.draw_rect(ac, Color(0.62, 0.64, 0.68))
		c.draw_rect(ac, Color(0.25, 0.25, 0.3), false, 1.5)
		c.draw_circle(ac.get_center(), 9.0, Color(0.28, 0.28, 0.32))
		c.draw_line(ac.get_center() + Vector2(-8, 0), ac.get_center() + Vector2(8, 0), Color(0.6, 0.6, 0.64), 2.0)
		c.draw_line(ac.get_center() + Vector2(0, -8), ac.get_center() + Vector2(0, 8), Color(0.6, 0.6, 0.64), 2.0)
	elif style == 2:
		var mid := inner.position.y + inner.size.y * 0.5
		c.draw_rect(Rect2(inner.position.x, inner.position.y, inner.size.x, inner.size.y * 0.5), col.lightened(0.1))
		c.draw_rect(Rect2(inner.position.x, mid, inner.size.x, inner.size.y * 0.5), col.darkened(0.18))
		c.draw_line(Vector2(inner.position.x, mid), Vector2(inner.end.x, mid), col.darkened(0.45), 3.0)
	else:
		var px := inner.position.x + 10.0
		while px < inner.end.x - 30.0:
			var py := inner.position.y + 10.0
			while py < inner.end.y - 26.0:
				c.draw_rect(Rect2(px, py, 24.0, 16.0), Color(0.12, 0.2, 0.38))
				c.draw_rect(Rect2(px, py, 24.0, 16.0), Color(0.6, 0.7, 0.85, 0.7), false, 1.0)
				c.draw_line(Vector2(px + 12.0, py), Vector2(px + 12.0, py + 16.0), Color(0.4, 0.5, 0.7, 0.8), 1.0)
				py += 22.0
			px += 30.0
	if side != 0:
		var ca := Color(0.85, 0.2, 0.2) if hsh % 2 == 0 else Color(0.2, 0.45, 0.8)
		var cb := Color(0.95, 0.95, 0.9)
		var n := 0
		if side == 1 or side == 2:
			var ax := br.position.x - 14.0 if side == 1 else br.end.x
			var ay := br.position.y + 8.0
			while ay < br.end.y - 12.0:
				c.draw_rect(Rect2(ax, ay, 14.0, 12.0), ca if n % 2 == 0 else cb)
				ay += 12.0
				n += 1
		else:
			var ay2 := br.position.y - 14.0 if side == 3 else br.end.y
			var ax2 := br.position.x + 8.0
			while ax2 < br.end.x - 12.0:
				c.draw_rect(Rect2(ax2, ay2, 12.0, 14.0), ca if n % 2 == 0 else cb)
				ax2 += 12.0
				n += 1


func _draw_home(c: Node2D, br: Rect2) -> void:
	c.draw_rect(Rect2(br.position + Vector2(8, 10), br.size), Color(0, 0, 0, 0.32))
	c.draw_rect(br, Color(0.08, 0.16, 0.32))
	c.draw_rect(br.grow(-5.0), Color(0.22, 0.4, 0.68))
	var mid := br.position.y + br.size.y * 0.5
	c.draw_rect(Rect2(br.position.x + 5.0, br.position.y + 5.0, br.size.x - 10.0, br.size.y * 0.5 - 5.0), Color(0.3, 0.5, 0.78))
	c.draw_line(Vector2(br.position.x + 5.0, mid), Vector2(br.end.x - 5.0, mid), Color(0.08, 0.16, 0.32), 3.0)
	c.draw_rect(Rect2(br.position.x + 40.0, br.position.y + 20.0, 36.0, 36.0), Color(0.5, 0.22, 0.16))
	c.draw_rect(Rect2(br.position.x + 46.0, br.position.y + 26.0, 24.0, 24.0), Color(0.12, 0.1, 0.1))
	for k in 3:
		c.draw_rect(Rect2(br.end.x - 120.0 + float(k) * 36.0, br.position.y + 22.0, 24.0, 18.0), Color(0.95, 0.85, 0.5))
	_txt_c(c, br.get_center().x, br.get_center().y + 22.0, "HOME", 30, Color(1, 0.95, 0.6), 300.0)


func _draw_town_buildings(c: Node2D, view: Rect2) -> void:
	for b in town_buildings:
		var br := _tile_rect([b[0], b[1], b[2], b[3]])
		if not view.intersects(br.grow(20.0)):
			continue
		var ci: int = b[4]
		if ci == 99:
			_draw_home(c, br)
			continue
		var hsh := absi(int(b[0]) * 73856093 ^ int(b[1]) * 19349663) % 1000
		var side: int = b[5] if b.size() > 5 else 0
		_draw_roof(c, br, ci, hsh, side)


func _draw_park(c: Node2D, view: Rect2, t: float) -> void:
	var park := _tile_rect(PARK_RECT)
	if not view.intersects(park):
		return
	c.draw_rect(park, Color(0.22, 0.45, 0.2))
	for k in 40:
		var hh := (k * 7919) % 1000
		var fx_ := park.position.x + 20.0 + float((hh * 37) % int(park.size.x - 40.0))
		var fy_ := park.position.y + 20.0 + float((hh * 91) % int(park.size.y - 40.0))
		var fcol: Color = [Color(0.95, 0.4, 0.5), Color(0.98, 0.9, 0.3), Color(0.8, 0.5, 0.95), Color(1, 1, 1)][int(k) % 4]
		c.draw_circle(Vector2(fx_, fy_), 3.0, Color(fcol.r, fcol.g, fcol.b, 0.8))
	var pond := Vector2(1900.0, 1180.0)
	c.draw_circle(pond, 128.0, Color(0.55, 0.55, 0.52))
	c.draw_circle(pond, 120.0, Color(0.18, 0.38, 0.6))
	c.draw_circle(pond, 96.0 + sin(t * 1.2) * 3.0, Color(0.22, 0.45, 0.68))
	c.draw_circle(pond, 22.0, Color(0.7, 0.7, 0.68))
	c.draw_circle(pond, 16.0, Color(0.3, 0.55, 0.78))
	for k in 6:
		var a := t * 1.5 + float(k) * 1.0472
		c.draw_circle(pond + Vector2.from_angle(a) * (20.0 + 6.0 * sin(t * 3.0 + float(k))), 3.0, Color(0.8, 0.9, 1.0, 0.7))
	for bp in [Vector2(1700, 1000), Vector2(2100, 1000), Vector2(1700, 1380), Vector2(2100, 1380), Vector2(1540, 760), Vector2(1900, 560)]:
		var bv: Vector2 = bp
		c.draw_rect(Rect2(bv.x - 22.0, bv.y - 8.0, 44.0, 16.0), Color(0.45, 0.28, 0.14))
		c.draw_rect(Rect2(bv.x - 22.0, bv.y - 8.0, 44.0, 16.0), Color(0.2, 0.12, 0.05), false, 1.5)
		c.draw_rect(Rect2(bv.x - 22.0, bv.y - 12.0, 44.0, 4.0), Color(0.3, 0.18, 0.08))


func _draw_minimap(c: Node2D) -> void:
	var sc := 0.07
	var mw := TOWN_W * sc
	var mh := TOWN_H * sc
	var ox := VIEW.x - mw - 14.0
	var oy := VIEW.y - mh - 14.0
	var mv = _my_veh()
	var mypos := Vector2(-9999, -9999)
	if mv != null:
		mypos = mv.rpos
	c.draw_rect(Rect2(ox - 4.0, oy - 4.0, mw + 8.0, mh + 8.0), Color(0, 0, 0, 0.7))
	c.draw_rect(Rect2(ox, oy, mw, mh), Color(0.13, 0.22, 0.12))
	for r in TOWN_ROADS:
		var rr := _tile_rect(r)
		c.draw_rect(Rect2(ox + rr.position.x * sc, oy + rr.position.y * sc, rr.size.x * sc, rr.size.y * sc), Color(0.5, 0.5, 0.52))
	for rv in TOWN_RIVERS:
		var rvr := _tile_rect(rv)
		c.draw_rect(Rect2(ox + rvr.position.x * sc, oy + rvr.position.y * sc, rvr.size.x * sc, rvr.size.y * sc), Color(0.15, 0.3, 0.55))
	for tb in TOWN_BLOCKS:
		var tbr := _tile_rect([tb[0], tb[1], tb[2], tb[3]])
		var bcol := Color(0.9, 0.2, 0.2) if tb[4] == 0 else (Color(1.0, 0.6, 0.1) if tb[4] == 1 else Color(0.8, 0.8, 0.85))
		c.draw_rect(Rect2(ox + tbr.position.x * sc, oy + tbr.position.y * sc, maxf(tbr.size.x * sc, 3.0), maxf(tbr.size.y * sc, 3.0)), bcol)
	for r in TOWN_ALLEYS:
		var ar := _tile_rect(r)
		var ac := ar.get_center()
		if ac.distance_to(mypos) < 800.0 or (r[0] >= 60 and r[0] <= 61 and mypos.distance_to(_garage_center()) < 1400.0):
			c.draw_rect(Rect2(ox + ar.position.x * sc, oy + ar.position.y * sc, maxf(ar.size.x * sc, 2.0), maxf(ar.size.y * sc, 2.0)), Color(1, 0.85, 0.3, 0.9))
	var home := _tile_rect(HOME_RECT)
	c.draw_rect(Rect2(ox + home.position.x * sc, oy + home.position.y * sc, home.size.x * sc, home.size.y * sc), Color(0.3, 0.5, 0.9))
	_txt(c, Vector2(ox + home.position.x * sc - 6.0, oy + home.position.y * sc - 3.0), "HOME", 11, Color(1, 0.95, 0.6))
	for pid in gw_police:
		var pc: Dictionary = gw_police[pid]
		var pp: Vector2 = pc.rpos
		if pp.distance_to(mypos) < 1100.0:
			c.draw_circle(Vector2(ox + pp.x * sc, oy + pp.y * sc), 3.0, Color(1, 0.2, 0.2) if pc.state == 1 else Color(1, 0.6, 0.2))
	for vid in gw_veh:
		var v: Dictionary = gw_veh[vid]
		if v.dead:
			continue
		var vp: Vector2 = v.rpos
		var mine: bool = (mv != null and v.id == mv.id)
		c.draw_circle(Vector2(ox + vp.x * sc, oy + vp.y * sc), 4.0 if mine else 3.0, Color(0.3, 1.0, 0.6) if mine else Color(0.5, 1.0, 0.9))


func _draw_gw_hud(c: Node2D, t: float) -> void:
	var me = players.get(my_id)
	var mv = _my_veh()
	var track = mv
	if track == null or track.dead:
		var act := _gw_active_list()
		if not act.is_empty():
			track = act[0]
	c.draw_rect(Rect2(8, 8, 600, 100), Color(0, 0, 0, 0.55))
	_txt(c, Vector2(18, 30), "GETAWAY! Lose the police, then park in YOUR garage", 18, Color(1, 0.95, 0.7))
	var pulse := 0.5 + 0.5 * sin(t * 8.0)
	if town_aware:
		c.draw_rect(Rect2(18, 38, 330, 22), Color(0.7, 0.1, 0.1, 0.5 + 0.3 * pulse))
		_txt(c, Vector2(24, 55), "SPOTTED! Break line of sight - use the alleys", 14, Color.WHITE)
	else:
		c.draw_rect(Rect2(18, 38, 330, 22), Color(0.1, 0.5, 0.2, 0.7))
		_txt(c, Vector2(24, 55), "UNSEEN - head home. Garage door: OPEN", 14, Color.WHITE)
	if track != null:
		var hpf := clampf(float(track.hp) / float(track.maxhp), 0.0, 1.0)
		c.draw_rect(Rect2(18, 66, 300, 10), Color(0, 0, 0, 0.7))
		c.draw_rect(Rect2(19, 67, 298.0 * hpf, 8), Color(0.4, 1.0, 0.4) if hpf > 0.4 else Color(1.0, 0.35, 0.3))
		_txt(c, Vector2(326, 76), "%s %d" % [("CAR" if track.kind == 0 else "BIKE"), int(maxf(track.hp, 0.0))], 13, Color.WHITE)
		var dist_m := int((track.pos as Vector2).distance_to(_garage_center()) / float(TT) * 4.0)
		_txt(c, Vector2(18, 100), "Home: %d m   Police: %d   Taken out: %d   Driver: %s   %d km/h" % [dist_m, gw_police.size(), gw_kills, _pname(track.driver), int(absf(float(track.speed)) * 0.3)], 13, Color(0.8, 0.9, 1.0))
		if town_aware and (track.pos as Vector2).distance_to(_garage_center()) < 700.0:
			_txt_c(c, VIEW.x * 0.5, 150, "GARAGE DOOR LOCKED - the police are watching!", 22, Color(1, 0.4, 0.3), 900.0)
	_draw_minimap(c)
	var ids := players.keys()
	ids.sort()
	var ry := 28.0
	for id in ids:
		var p = players[id]
		var bcol: Color = BUFFS[p.buff].col
		var tag := ""
		if p.out:
			tag = "  [OUT]"
		elif p.veh != -1 and gw_veh.has(p.veh):
			var pv: Dictionary = gw_veh[p.veh]
			tag = "  [%s%s%s]" % [("CAR" if pv.kind == 0 else "BIKE"), (" DRIVER" if pv.driver == id else ""), (" PARKED" if pv.finished else "")]
		_txt(c, Vector2(VIEW.x - 360, ry), "%s  %s  K:%d%s" % [_pname(id), BUFFS[p.buff].name, p.kills, tag], 14, bcol)
		ry += 20.0
	var fy := 118.0
	for f in feed:
		_txt_c(c, VIEW.x * 0.5, fy, f.text, 16, Color(1, 1, 0.7, minf(1.0, f.ttl)), 1000.0)
		fy += 22.0
	if story_t > 0.0:
		var al := minf(1.0, story_t)
		c.draw_rect(Rect2(VIEW.x * 0.5 - 380, VIEW.y - 220, 760, 110), Color(0, 0, 0, 0.72 * al))
		_txt_c(c, VIEW.x * 0.5, VIEW.y - 194, "THE GETAWAY", 20, Color(1, 0.85, 0.3, al), 740.0)
		c.draw_multiline_string(font, Vector2(VIEW.x * 0.5 - 360, VIEW.y - 166), GW_INTRO, HORIZONTAL_ALIGNMENT_LEFT, 720.0, 15, 4, Color(1, 1, 1, al))
	if me != null:
		var hint := ""
		if me.out:
			hint = "Your vehicle is gone. Watching the rest of the crew..."
		elif mv != null and mv.finished:
			hint = "You are parked safe in the garage. Waiting for the others..."
		elif mv != null and mv.driver == my_id:
			hint = "DRIVER:  W / S speed,  A / D steer,  click = weak shot.  Police only chase what they SEE."
		elif mv != null:
			hint = "SHOOT THE POLICE: aim with the mouse, hold click.   T = take the wheel"
		else:
			hint = "You were left behind and are making your own way."
		_txt(c, Vector2(12, VIEW.y - 34), hint, 15, Color(1, 0.95, 0.6))
		_txt(c, Vector2(12, VIEW.y - 12), "Buff: %s - %s" % [BUFFS[me.buff].name, BUFFS[me.buff].desc], 13, BUFFS[me.buff].col)
	if phase == Phase.LOST:
		c.draw_rect(Rect2(0, 0, VIEW.x, VIEW.y), Color(0, 0, 0, 0.65))
		_txt_c(c, VIEW.x * 0.5, 290, "THE GETAWAY FAILED", 56, Color(1.0, 0.3, 0.3), 1200.0)
		_txt_c(c, VIEW.x * 0.5, 345, "Every vehicle is wrecked and the police have you surrounded.", 20, Color.WHITE, 1200.0)
		var again := "Host: press R to retry the escape" if is_host else "Waiting for the host..."
		_txt_c(c, VIEW.x * 0.5, 410, again, 20, Color(1, 0.95, 0.6), 1200.0)


# =========================================================================
#  DRAWING
# =========================================================================
func _txt(c: Node2D, pos: Vector2, text: String, size: int, col: Color) -> void:
	var o := 2 if size <= 12 else 4
	c.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, o, Color(0, 0, 0, 0.85))
	c.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _txt_c(c: Node2D, cx: float, y: float, text: String, size: int, col: Color, w: float = 800.0) -> void:
	var pos := Vector2(cx - w * 0.5, y)
	var o := 2 if size <= 12 else 4
	c.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, w, size, o, Color(0, 0, 0, 0.85))
	c.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, w, size, col)


func _draw_bg(c: Node2D) -> void:
	if bg_tex != null:
		c.draw_texture(bg_tex, Vector2.ZERO)
	for y in range(1, ROWS):
		for x in COLS:
			if solid[y * COLS + x] == 0 and solid[(y - 1) * COLS + x] == 1:
				c.draw_rect(Rect2(x * TILE, y * TILE, TILE, 10), Color(0, 0, 0, 0.32))
				c.draw_rect(Rect2(x * TILE, y * TILE + 10, TILE, 6), Color(0, 0, 0, 0.14))


func _draw_fg(c: Node2D) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if phase == Phase.MENU or phase == Phase.LOBBY:
		return
	if gw_active and (phase == Phase.GETAWAY or phase == Phase.LOST or phase == Phase.WON):
		_draw_getaway(c, t)
		return
	_draw_bases(c, t)
	_draw_facade(c, t)
	_draw_doors(c, t)
	_draw_terminals(c, t)
	_draw_hides(c, t)
	_draw_map_vehicles(c, t)
	_draw_items(c, t)
	c.draw_rect(Rect2(0, 0, MAP_W, MAP_H), Color(0.02, 0.03, 0.08, 0.2))
	for g in guards:
		if g.state != GState.DOWN:
			_draw_cone(c, g)
	_draw_noises(c)
	var items := []
	for id in players:
		var py: float = players[id].pos.y if id == my_id else players[id].rpos.y
		items.append([py, 0, id])
	for i in guards.size():
		if guards[i].state == GState.DOWN and guards[i].hidden:
			continue
		items.append([guards[i].rpos.y, 1, i])
	items.sort_custom(func(a, b): return a[0] < b[0])
	for it in items:
		if it[1] == 0:
			_draw_player(c, it[2], t)
		else:
			_draw_guard(c, guards[it[2]], t)
	_draw_bullets_fx(c)
	_draw_world_hints(c, t)


func _draw_bases(c: Node2D, t: float) -> void:
	for team in 2:
		if _team_count(team) == 0:
			continue
		var r: Rect2 = exit_rects[team]
		var col: Color = TEAM_COL[team]
		c.draw_rect(r, Color(col.r, col.g, col.b, 0.16))
		c.draw_rect(r, Color(col.r, col.g, col.b, 0.7), false, 2.0)
		var pulse := 0.5 + 0.5 * sin(t * 3.0)
		c.draw_rect(r.grow(-6), Color(col.r, col.g, col.b, 0.15 * pulse), false, 2.0)
		_txt_c(c, r.get_center().x, r.get_center().y + 6, "%s BASE" % TEAM_NAME[team] if mode == 0 else "EXIT", 16, col.lightened(0.3), 200.0)


func _draw_terminals(c: Node2D, t: float) -> void:
	for i in door_defs.size():
		var d: Dictionary = door_defs[i]
		var pos := tile_center(d.term)
		var open: bool = door_open[i]
		var tcol: Color = TEAM_COL[d.team]
		var col := Color(0.3, 0.85, 0.45) if open else Color(0.2, 0.9, 1.0)
		var r := Rect2(pos - Vector2(12, 12), Vector2(24, 24))
		c.draw_rect(r, Color(0.07, 0.11, 0.15))
		c.draw_rect(r, col, false, 2.0)
		c.draw_rect(Rect2(pos - Vector2(14, 14), Vector2(28, 3)), tcol)
		if not open:
			var blink := 0.4 + 0.4 * sin(t * 5.0 + i)
			c.draw_rect(Rect2(pos - Vector2(8, 8), Vector2(16, 7)), Color(col.r, col.g, col.b, blink))
		_txt_c(c, pos.x, pos.y - 20, "Terminal: " + String(d.name), 11, col, 200.0)
		if not open and hack_prog[i] > 0.0:
			c.draw_rect(Rect2(pos.x - 22, pos.y + 16, 44, 7), Color(0, 0, 0, 0.8))
			c.draw_rect(Rect2(pos.x - 21, pos.y + 17, 42.0 * hack_prog[i], 5), Color(0.3, 1.0, 1.0))
		if not open and hack_lock[i] > 0.0:
			_txt_c(c, pos.x, pos.y + 34, "LOCKED OUT %ds" % int(ceil(hack_lock[i])), 12, Color(1, 0.4, 0.4), 200.0)


func _draw_hides(c: Node2D, t: float) -> void:
	var dragging := false
	for g in guards:
		if g.state == GState.DOWN and g.carrier == my_id:
			dragging = true
			break
	for h in hide_spots:
		var r := Rect2(h - Vector2(11, 14), Vector2(22, 28))
		c.draw_rect(Rect2(r.position + Vector2(2, 3), r.size), Color(0, 0, 0, 0.35))
		c.draw_rect(r, Color(0.2, 0.26, 0.34))
		c.draw_rect(r, Color(0.08, 0.1, 0.14), false, 2.0)
		for k in 4:
			c.draw_line(Vector2(r.position.x + 4, r.position.y + 5 + k * 4), Vector2(r.position.x + 18, r.position.y + 5 + k * 4), Color(0.1, 0.13, 0.18), 1.5)
		c.draw_circle(Vector2(r.position.x + 17, r.position.y + 20), 1.8, Color(0.85, 0.75, 0.3))
		if dragging:
			var pulse := 0.5 + 0.5 * sin(t * 6.0)
			c.draw_arc(h, HIDE_R, 0, TAU, 28, Color(0.4, 1.0, 0.6, 0.3 + 0.4 * pulse), 2.0)


func _draw_bag(c: Node2D, p: Vector2, t: float) -> void:
	c.draw_circle(p, 18, Color(1, 0.85, 0.2, 0.14))
	c.draw_circle(p + Vector2(0, -8), 4.0, Color(0.85, 0.65, 0.1))
	c.draw_circle(p, 10.0, Color(0.95, 0.78, 0.15))
	c.draw_arc(p, 10.0, 0, TAU, 20, Color(0.5, 0.35, 0.0), 1.5)
	c.draw_string(font, p + Vector2(-4, 5), "$", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.35, 0.22, 0.0))
	var a := t * 2.0
	c.draw_line(p + Vector2.from_angle(a) * 13.0, p + Vector2.from_angle(a) * 19.0, Color(1, 1, 0.7, 0.8), 1.5)


func _draw_loot_unused(_c: Node2D, _t: float) -> void:
	pass


func _draw_noises(c: Node2D) -> void:
	for n in noises:
		var life: float = n.ttl
		var rad: float = n.r * (1.0 - life)
		c.draw_arc(n.pos, maxf(rad, 1.0), 0, TAU, 48, Color(0.5, 0.8, 1.0, life * 0.6), 2.0)
		c.draw_circle(n.pos, 5.0, Color(0.5, 0.8, 1.0, life))


func _draw_cone(c: Node2D, g: Dictionary) -> void:
	var pos: Vector2 = g.rpos
	var ang: float = g.rangle
	var rng_len := SIGHT_RANGE * (1.3 if alarm_t > 0.0 else 1.0)
	var col := Color(1.0, 0.95, 0.4, 0.14)
	if g.state == GState.INVESTIGATE:
		col = Color(1.0, 0.6, 0.2, 0.18)
	elif g.state == GState.CHASE:
		col = Color(1.0, 0.15, 0.15, 0.24)
	var steps := 18
	var prev := pos
	for i in range(steps + 1):
		var a := ang - SIGHT_HALF + (2.0 * SIGHT_HALF) * float(i) / float(steps)
		var dir := Vector2.from_angle(a)
		var p := pos + dir * _ray_len(pos, dir, rng_len)
		if i > 0 and absf((prev - pos).cross(p - pos)) > 1.0:
			c.draw_colored_polygon(PackedVector2Array([pos, prev, p]), col)
		prev = p


func _draw_sprite(c: Node2D, key: int, pos: Vector2, aim: float, frame: int, tint: Color, rot: float = 0.0) -> void:
	var d := Vector2.from_angle(aim)
	var dir := 2
	var flip := false
	if d.y > 0.72:
		dir = 0
	elif d.y < -0.72:
		dir = 1
	else:
		flip = d.x < 0.0
	var tex: Texture2D = sprites[key][dir][frame]
	c.draw_set_transform(pos, rot, Vector2(-1.0 if flip else 1.0, 1.0))
	c.draw_texture(tex, Vector2(-12, -24), tint)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_shadow(c: Node2D, pos: Vector2) -> void:
	c.draw_set_transform(pos + Vector2(0, 8), 0.0, Vector2(1.0, 0.45))
	c.draw_circle(Vector2.ZERO, 11.0, Color(0, 0, 0, 0.4))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_gun(c: Node2D, pos: Vector2, aim: float, weapon: int, silenced: bool, firing: bool = false) -> void:
	var d := Vector2.from_angle(aim)
	var o := pos + Vector2(0, -3)
	if weapon == 1:
		c.draw_line(o + d * 5.0, o + d * 15.0, Color(0.85, 0.9, 0.95), 2.5)
		c.draw_line(o + d * 3.0, o + d * 6.0, Color(0.2, 0.15, 0.1), 4.0)
	elif weapon == 3:
		c.draw_line(o + d * 4.0, o + d * 10.0, Color(0.85, 0.5, 0.15), 5.0)
		c.draw_line(o + d * 9.0, o + d * 12.0, Color(0.8, 0.82, 0.88), 4.0)
		var fl := 5.0
		if firing:
			fl = 30.0 + sin(float(Time.get_ticks_msec()) * 0.05) * 7.0
		var fperp := Vector2(-d.y, d.x)
		var tip := o + d * (12.0 + fl)
		var fb := o + d * 12.0
		c.draw_colored_polygon(PackedVector2Array([fb + fperp * (3.0 + fl * 0.16), tip, fb - fperp * (3.0 + fl * 0.16)]), Color(1.0, 0.45, 0.1, 0.85))
		c.draw_colored_polygon(PackedVector2Array([fb + fperp * (1.5 + fl * 0.08), o + d * (12.0 + fl * 0.7), fb - fperp * (1.5 + fl * 0.08)]), Color(1.0, 0.9, 0.4, 0.9))
	elif weapon == 2:
		c.draw_line(o + d * 3.0, o + d * 21.0, Color(0.05, 0.05, 0.07), 6.0)
		c.draw_line(o + d * 3.0, o + d * 20.0, Color(0.45, 0.32, 0.18), 3.5)
	else:
		var ln := 20.0 if silenced else 16.0
		c.draw_line(o + d * 4.0, o + d * ln, Color(0.05, 0.05, 0.07), 5.0)
		c.draw_line(o + d * 4.0, o + d * (ln - 1.0), Color(0.5, 0.52, 0.58), 2.5)


func _draw_hpbar(c: Node2D, pos: Vector2, frac: float, col: Color) -> void:
	c.draw_rect(Rect2(pos.x - 12, pos.y - 30, 24, 4), Color(0, 0, 0, 0.7))
	c.draw_rect(Rect2(pos.x - 11, pos.y - 29, 22.0 * clampf(frac, 0.0, 1.0), 2), col)


func _draw_player(c: Node2D, id: int, t: float) -> void:
	var p = players[id]
	if p.seated != -1:
		return
	var pos: Vector2 = p.pos if id == my_id else p.rpos
	var key: int = p.team * 2 + p.role
	var tcol: Color = TEAM_COL[p.team]
	_draw_shadow(c, pos)
	if p.caught:
		_draw_sprite(c, key, pos + Vector2(0, 4), p.raim, 0, Color(0.55, 0.55, 0.62, 0.95), PI * 0.5)
		c.draw_arc(pos, 19.0, 0, TAU, 28, Color(0, 0, 0, 0.5), 4.0)
		if p.rescue > 0.0:
			c.draw_arc(pos, 19.0, -PI * 0.5, -PI * 0.5 + TAU * minf(p.rescue, 1.0), 32, Color(0.3, 1.0, 0.4), 4.0)
		_txt_c(c, pos.x, pos.y - 20, "%s  DOWN %ds" % [_pname(id), int(ceil(p.down_t))], 11, Color(1, 0.7, 0.7), 220.0)
		return
	var frame := 0
	if p.moving:
		frame = 1 + (int(p.anim) % 2)
	var tint := Color(1, 1, 1, 1)
	if p.hurt > 0.0:
		tint = Color(1.0, 0.45, 0.45, 1.0)
	if p.imm > 0.0:
		tint.a = 0.55 + 0.35 * sin(t * 16.0)
	_draw_sprite(c, key, pos, p.raim, frame, tint)
	_draw_gun(c, pos, p.raim, p.weapon, bool(BUFFS[p.buff].silenced) or p.silencer, p.fire and p.weapon == 3)
	if p.calm > 0.0:
		c.draw_circle(pos + Vector2(6, -16), 1.6, Color(1.0, 0.5, 0.1))
		for k in 3:
			c.draw_circle(pos + Vector2(8.0 + sin(t * 2.0 + float(k)) * 3.0, -22.0 - float(k) * 7.0), 2.0 + float(k), Color(0.8, 0.8, 0.8, 0.35 - float(k) * 0.08))
	if id == my_id and my_sneak:
		c.draw_arc(pos, PLAYER_R + 8.0, 0, TAU, 24, Color(1, 1, 1, 0.25), 1.0)
	var top := pos.y - 38.0
	if _bag_weight(id) > 0:
		_draw_bag(c, pos + Vector2(0, -42), t)
		top -= 14.0
	var hpc := Color(0.4, 1.0, 0.4) if p.hp > 50.0 else (Color(1.0, 0.8, 0.2) if p.hp > 25.0 else Color(1.0, 0.3, 0.3))
	_draw_hpbar(c, pos + Vector2(0, -6), p.hp / MAX_HP, hpc)
	var label := "YOU" if id == my_id else _pname(id)
	_txt_c(c, pos.x, top, label, 11, tcol.lightened(0.35), 200.0)
	if id == my_id:
		c.draw_colored_polygon(PackedVector2Array([Vector2(pos.x, top + 6), Vector2(pos.x - 4, top + 1), Vector2(pos.x + 4, top + 1)]), Color(1, 1, 1))


func _draw_guard(c: Node2D, g: Dictionary, t: float) -> void:
	var pos: Vector2 = g.rpos
	_draw_shadow(c, pos)
	if g.state == GState.DOWN:
		_draw_sprite(c, 4, pos + Vector2(0, 4), g.rangle, 0, Color(0.6, 0.6, 0.66), PI * 0.5)
		_txt_c(c, pos.x, pos.y - 16, "BODY", 11, Color(1, 1, 1, 0.8), 100.0)
		return
	var frame := 0
	if g.moving:
		frame = 1 + (int(g.anim) % 2)
	var tint := Color(1, 1, 1)
	if g.hurt > 0.0:
		tint = Color(1.0, 0.45, 0.45)
	_draw_sprite(c, 4, pos, g.rangle, frame, tint)
	_draw_gun(c, pos, g.rangle, 0, false)
	if g.hp < g.maxhp:
		_draw_hpbar(c, pos + Vector2(0, -6), g.hp / g.maxhp, Color(1.0, 0.4, 0.3))
	if g.state == GState.CHASE:
		_txt_c(c, pos.x, pos.y - 40 + sin(t * 18.0) * 2.0, "!", 24, Color(1, 0.2, 0.2), 60.0)
	elif g.state == GState.INVESTIGATE:
		_txt_c(c, pos.x, pos.y - 38, "?", 20, Color(1, 0.75, 0.2), 60.0)


func _draw_bullets_fx(c: Node2D) -> void:
	for b in bullets:
		var v: Vector2 = b.vel
		var col := Color(1.0, 0.95, 0.5) if b.team != -1 else Color(1.0, 0.45, 0.25)
		c.draw_line(b.pos - v.normalized() * 12.0, b.pos, Color(col.r, col.g, col.b, 0.55), 3.0)
		c.draw_circle(b.pos, 2.5, col)
	for f in fx:
		var k: float = 1.0 - f.ttl / f.max
		var kind: int = f.kind
		var p: Vector2 = f.pos
		if kind == 0:
			c.draw_circle(p, 7.0 * (1.0 - k) + 2.0, Color(1.0, 0.9, 0.5, 0.9))
		elif kind == 10:
			c.draw_circle(p, 3.0 * (1.0 - k) + 1.0, Color(0.8, 0.9, 1.0, 0.6))
		elif kind == 1:
			for i in 4:
				var a := float(i) * PI * 0.5 + 0.6
				c.draw_line(p + Vector2.from_angle(a) * 2.0, p + Vector2.from_angle(a) * (3.0 + 8.0 * k), Color(1, 0.9, 0.5, 1.0 - k), 1.5)
		elif kind == 2:
			c.draw_circle(p, 4.0 + 10.0 * k, Color(1.0, 0.2, 0.2, 0.5 * (1.0 - k)))
		elif kind == 6 or kind == 11:
			c.draw_circle(p, 6.0 + 20.0 * k, Color(0.8, 0.8, 0.85, 0.35 * (1.0 - k)))
		elif kind == 9:
			var ang: float = f.ang
			c.draw_arc(p - Vector2.from_angle(ang) * 6.0, 14.0, ang - 0.9, ang + 0.9, 10, Color(1, 1, 1, 0.8 * (1.0 - k)), 3.0)
		elif kind == 12:
			c.draw_arc(p, 8.0 + 14.0 * k, 0, TAU, 20, Color(0.4, 1.0, 0.6, 0.7 * (1.0 - k)), 2.0)
		elif kind == 13:
			var fv: float = f.ang
			_txt_c(c, p.x, p.y - 14.0 - 22.0 * k, "+$%d" % int(fv), 15, Color(1, 0.95, 0.4, 1.0 - k), 140.0)
		elif kind == 14:
			c.draw_circle(p + Vector2(0, -18.0 * k), 6.0 + 8.0 * k, Color(0.8, 0.8, 0.8, 0.35 * (1.0 - k)))
		elif kind == 15:
			c.draw_circle(p, 5.0 + 7.0 * k, Color(1.0, 0.5, 0.1, 0.6 * (1.0 - k)))
			c.draw_circle(p + Vector2(0, -6.0 * k), 3.0 + 3.0 * k, Color(1.0, 0.85, 0.3, 0.7 * (1.0 - k)))


func _draw_arrow(c: Node2D, from: Vector2, target: Vector2, col: Color) -> void:
	var d := target - from
	if d.length() < 90.0:
		return
	var dir := d.normalized()
	var base := from + dir * 52.0
	var perp := Vector2(-dir.y, dir.x)
	c.draw_colored_polygon(PackedVector2Array([base + dir * 9.0, base - dir * 5.0 + perp * 6.0, base - dir * 5.0 - perp * 6.0]), col)


func _draw_world_hints(c: Node2D, t: float) -> void:
	var me = players.get(my_id)
	if me == null or me.caught:
		return
	for it in items:
		if it.state == ItemState.FLOOR and it.kind >= 6 and me.pos.distance_to(it.pos) <= 46.0:
			_txt_c(c, it.pos.x, it.pos.y - 22.0, "E: pick up %s" % ITEM_TYPES[it.kind].name, 12, Color(1, 1, 0.7), 220.0)
	var tgt := Vector2.ZERO
	var show := false
	if _bag_has_shard(my_id):
		var er: Rect2 = exit_rects[me.team]
		tgt = er.get_center()
		show = true
	else:
		var holder := _shard_holder()
		if holder == -1:
			for it in items:
				if it.kind == 0 and it.state == ItemState.FLOOR:
					tgt = it.pos
					show = true
		elif players.has(holder):
			var hpl = players[holder]
			if hpl.team == me.team:
				var er2: Rect2 = exit_rects[me.team]
				tgt = er2.get_center()
			else:
				tgt = hpl.rpos
			show = true
	if show:
		_draw_arrow(c, me.pos, tgt, Color(1, 0.9, 0.3, 0.7))
	if escape_active and me.seated == -1:
		var bi := -1
		var bdist := 1.0e9
		for i in veh_map.size():
			if (veh_map[i].seats as Array).has(-1):
				var dv: float = me.pos.distance_to(veh_map[i].pos)
				if dv < bdist:
					bdist = dv
					bi = i
		if bi != -1:
			_draw_arrow(c, me.pos, veh_map[bi].pos, Color(0.4, 1.0, 0.6, 0.85))
	for i in door_defs.size():
		if not door_open[i] and me.pos.distance_to(tile_center(door_defs[i].term)) <= HACK_RANGE + 12.0:
			_txt_c(c, me.pos.x, me.pos.y + 34, "Press E to hack", 13, Color(0.5, 1, 1), 200.0)
	for id in players:
		if id != my_id and players[id].caught and players[id].team == me.team and me.pos.distance_to(players[id].rpos) <= RESCUE_RANGE + 12.0:
			_txt_c(c, me.pos.x, me.pos.y + 34, "Hold E to revive", 13, Color(0.5, 1, 0.6), 200.0)
	var dragging := false
	for g in guards:
		if g.state == GState.DOWN and g.carrier == my_id:
			dragging = true
			_txt_c(c, me.pos.x, me.pos.y + 48, "Drag the body into a glowing locker (F = drop)", 13, Color(0.6, 1, 0.7), 400.0)
			break
	if not dragging:
		for g in guards:
			if g.state == GState.DOWN and not g.hidden and g.carrier == -1 and me.pos.distance_to(g.rpos) <= GRAB_R + 10.0:
				_txt_c(c, me.pos.x, me.pos.y + 48, "F: drag the body (hide it!)", 13, Color(1, 0.9, 0.6), 300.0)
				break


# ------------------------------------------------------------------ screen HUD
func _draw_hud_layer(c: Node2D) -> void:
	if phase == Phase.MENU or phase == Phase.LOBBY:
		c.draw_rect(Rect2(0, 0, VIEW.x, VIEW.y), Color(0.02, 0.02, 0.05, 0.84))
	else:
		if gw_active and (phase == Phase.GETAWAY or phase == Phase.LOST):
			_draw_gw_hud(c, Time.get_ticks_msec() / 1000.0)
		else:
			_draw_hud(c, Time.get_ticks_msec() / 1000.0)
	_draw_touch_controls(c)


func _draw_hud(c: Node2D, t: float) -> void:
	var me = players.get(my_id)
	var secs := int(time_elapsed)

	c.draw_rect(Rect2(8, 8, 640, 62), Color(0, 0, 0, 0.55))
	var goal := "the EXIT" if mode == 1 else "YOUR BASE"
	var obj := "Fill your BAG with valuables, steal the SHARD from the vault, then reach " + goal
	if me != null:
		if _bag_has_shard(my_id):
			obj = "You have the SHARD! Grab more loot or run for " + goal
		else:
			var holder := _shard_holder()
			if holder != -1 and players.has(holder):
				if players[holder].team != me.team:
					obj = "The enemy has the shard! Take them down!"
				else:
					obj = "%s has the shard. Cover them!" % _pname(holder)
	if escape_active:
		obj = "ESCAPE! Everyone get into a car or a bike (F) before the police arrive"
	_txt(c, Vector2(18, 30), obj, 16, Color(1, 0.95, 0.7))
	var gate_txt := ""
	for i in door_defs.size():
		if mode == 1 and door_defs[i].team == 1:
			continue
		gate_txt += "%s: %s      " % [door_defs[i].name, "OPEN" if door_open[i] else "LOCKED"]
	_txt(c, Vector2(18, 56), gate_txt, 14, Color(0.8, 0.9, 1.0))
	_txt_c(c, VIEW.x * 0.5, 30, "%d:%02d" % [floori(secs / 60.0), secs % 60], 20, Color(1, 1, 1, 0.9), 200.0)

	if alarm_t > 0.0:
		var pulse := 0.5 + 0.5 * sin(t * 8.0)
		c.draw_rect(Rect2(0, 0, VIEW.x, VIEW.y), Color(1, 0.1, 0.1, 0.35 + 0.3 * pulse), false, 6.0)
		if escape_active:
			_txt_c(c, VIEW.x * 0.5, 62, "POLICE ARRIVE IN %ds  -  press F next to a car or bike" % int(ceil(escape_t)), 22, Color(1, 0.85, 0.3), 1000.0)
		else:
			_txt_c(c, VIEW.x * 0.5, 62, "ALERT!  %ds" % int(ceil(alarm_t)), 22, Color(1, 0.3, 0.3), 400.0)

	var ids := players.keys()
	ids.sort_custom(func(a, b): return players[a].team * 10 + players[a].idx < players[b].team * 10 + players[b].idx)
	var ry := 28.0
	for id in ids:
		var p = players[id]
		var line := "%s  %s  HP %d  K:%d" % [_pname(id), BUFFS[p.buff].name, int(p.hp), p.kills]
		if p.caught:
			line = "%s  DOWN" % _pname(id)
		elif _bag_count(id) > 0:
			line += "  BAG $%d%s" % [_bag_value(id), (" +SHARD" if _bag_has_shard(id) else "")]
		_txt(c, Vector2(VIEW.x - 330, ry), line, 14, TEAM_COL[p.team])
		ry += 20.0

	var fy := 96.0
	for f in feed:
		_txt_c(c, VIEW.x * 0.5, fy, f.text, 16, Color(1, 1, 0.7, minf(1.0, f.ttl)), 1000.0)
		fy += 22.0

	if story_t > 0.0:
		var title := String(CAMP_TITLES[mission]) if mode == 1 else "TEAM VERSUS - " + String(LEVEL_NAMES[level_idx])
		var body := String(CAMP_INTRO[mission]) if mode == 1 else "Both teams want the same shard. Grab it, shoot anyone in your way, and carry it home to your own base."
		var al := minf(1.0, story_t)
		var mb = players.get(my_id)
		if mb != null:
			_txt_c(c, VIEW.x * 0.5, VIEW.y - 272, "YOUR BUFF: %s - %s" % [BUFFS[mb.buff].name, BUFFS[mb.buff].desc], 17, BUFFS[mb.buff].col, 900.0)
		c.draw_rect(Rect2(VIEW.x * 0.5 - 380, VIEW.y - 260, 760, 140), Color(0, 0, 0, 0.72 * al))
		_txt_c(c, VIEW.x * 0.5, VIEW.y - 234, title, 20, Color(1, 0.85, 0.3, al), 740.0)
		c.draw_multiline_string(font, Vector2(VIEW.x * 0.5 - 360, VIEW.y - 206), body, HORIZONTAL_ALIGNMENT_LEFT, 720.0, 15, 5, Color(1, 1, 1, al))

	if me != null:
		_draw_bag_hud(c, me)
		var hpf: float = me.hp / MAX_HP
		c.draw_rect(Rect2(12, VIEW.y - 82, 224, 16), Color(0, 0, 0, 0.7))
		c.draw_rect(Rect2(14, VIEW.y - 80, 220.0 * clampf(hpf, 0.0, 1.0), 12), Color(0.4, 1.0, 0.4) if hpf > 0.5 else Color(1.0, 0.4, 0.3))
		_txt(c, Vector2(16, VIEW.y - 69), "HP %d" % int(me.hp), 12, Color.WHITE)
		var wx := 12.0
		for w in 4:
			if not _has_weapon(me, w):
				continue
			var sel: bool = (me.weapon == w)
			c.draw_rect(Rect2(wx, VIEW.y - 108, 104, 20), Color(0.5, 0.4, 0.1, 0.9) if sel else Color(0.15, 0.15, 0.2, 0.85))
			_txt(c, Vector2(wx + 4, VIEW.y - 93), "%d %s" % [w + 1, _wep_name(me, w)], 12, Color.WHITE)
			wx += 108.0
		var ammo_txt := "KNIFE - stab from behind = silent takedown"
		if me.weapon == 3:
			ammo_txt = "LIGHTER FUEL %d%%  (hold click to burn)" % int(me.fuel)
		elif me.weapon != 1:
			var cur: int = me.ammo if me.weapon == 0 else me.ammo2
			ammo_txt = "AMMO %d / %d" % [cur, _wep_mag(me)]
			if me.reload > 0.0:
				ammo_txt = "RELOADING..."
		_txt(c, Vector2(12, VIEW.y - 50), ammo_txt, 16, Color(1, 0.95, 0.6))
		_txt(c, Vector2(12, VIEW.y - 30), "Buff: %s - %s" % [BUFFS[me.buff].name, BUFFS[me.buff].desc], 13, BUFFS[me.buff].col)
		_txt(c, Vector2(12, VIEW.y - 12), "WASD move | click attack | 1-4 weapon | R reload | Shift sneak | E hack/pick up/revive | F body | Q smoke | H medkit", 12, Color(1, 1, 1, 0.6))
		var maxcd: float = BUFFS[me.buff].decoy_cd
		var ratio := 1.0 - clampf(me.cd / maxcd, 0.0, 1.0)
		var bx := VIEW.x * 0.5 - 100.0
		c.draw_rect(Rect2(bx, VIEW.y - 34, 200, 12), Color(0, 0, 0, 0.7))
		c.draw_rect(Rect2(bx + 1, VIEW.y - 33, 198.0 * ratio, 10), Color(0.4, 0.8, 1.0) if ratio >= 1.0 else Color(0.35, 0.45, 0.6))
		_txt_c(c, VIEW.x * 0.5, VIEW.y - 40, "DECOY (Space / right-click)" + ("  READY" if ratio >= 1.0 else ""), 12, Color(0.8, 0.9, 1.0), 400.0)
		if me.caught:
			_txt_c(c, VIEW.x * 0.5, 200, "YOU'RE DOWN!", 36, Color(1, 0.3, 0.3), 800.0)
			_txt_c(c, VIEW.x * 0.5, 232, "A teammate can revive you with E. Respawn in %d s." % int(ceil(me.down_t)), 16, Color(1, 0.85, 0.85), 800.0)

	if phase == Phase.LOST and not gw_active:
		c.draw_rect(Rect2(0, 0, VIEW.x, VIEW.y), Color(0, 0, 0, 0.65))
		_txt_c(c, VIEW.x * 0.5, 290, "THE POLICE GOT THERE FIRST", 52, Color(1.0, 0.3, 0.3), 1200.0)
		_txt_c(c, VIEW.x * 0.5, 345, "Nobody reached a vehicle in time.", 20, Color.WHITE, 1200.0)
		_txt_c(c, VIEW.x * 0.5, 410, "Host: press R to retry the mission" if is_host else "Waiting for the host...", 20, Color(1, 0.95, 0.6), 1200.0)
	_draw_hack_overlay(c, t)

	if phase == Phase.WON:
		c.draw_rect(Rect2(0, 0, VIEW.x, VIEW.y), Color(0, 0, 0, 0.65))
		if mode == 1:
			var last := mission >= CAMPAIGN_LEN - 1
			_txt_c(c, VIEW.x * 0.5, 230, "CAMPAIGN COMPLETE!" if last else "MISSION COMPLETE!", 60, Color(0.4, 1.0, 0.5), 1200.0)
			c.draw_multiline_string(font, Vector2(VIEW.x * 0.5 - 360, 290), String(CAMP_OUTRO[mission]), HORIZONTAL_ALIGNMENT_CENTER, 720.0, 20, 4, Color.WHITE)
			_txt_c(c, VIEW.x * 0.5, 370, "Time %d:%02d" % [floori(secs / 60.0), secs % 60], 20, Color(1, 1, 1), 1200.0)
			_txt_c(c, VIEW.x * 0.5, 402, "Loot secured: $%d of $%d     RANK %s" % [team_value[0], _total_value(), _rank_letter()], 22, Color(1, 0.9, 0.4), 1200.0)
		else:
			var tc: Color = TEAM_COL[clampi(winner, 0, 1)]
			_txt_c(c, VIEW.x * 0.5, 270, "%s TEAM WINS!" % TEAM_NAME[clampi(winner, 0, 1)], 60, tc.lightened(0.2), 1200.0)
			_txt_c(c, VIEW.x * 0.5, 330, "Time %d:%02d" % [floori(secs / 60.0), secs % 60], 20, Color(1, 1, 1), 1200.0)
			_txt_c(c, VIEW.x * 0.5, 366, "Loot secured:  RED $%d    BLUE $%d" % [team_value[0], team_value[1]], 20, Color(1, 0.9, 0.4), 1200.0)
		var again := "Host: R = replay    N = next" if is_host else "Waiting for the host..."
		_txt_c(c, VIEW.x * 0.5, 430, again, 20, Color(1, 0.95, 0.6), 1200.0)
